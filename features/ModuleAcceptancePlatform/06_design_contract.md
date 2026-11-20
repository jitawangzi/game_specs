# 技术设计契约：`ModuleAcceptancePlatform`（全服功能模块双轨自动化验收与多态配表矩阵扫描平台）

> **依据需求**：[01_server_rules.md](file:///d:/work-all/game/server/.ai-workspace/specs/features/ModuleAcceptancePlatform/01_server_rules.md)（已通过 `requirement` 门禁，含 `BR-01`~`BR-07`、`EX-01`~`EX-05`、`AC-01`~`AC-05`）。  
> **调用模式**：`INCREMENTAL`（在 `GmAndTestPlatform` 批次 A~D 已交付的 `GmDispatcher`、`ProtocolSimulationService`、`VirtualGameClient`、`RequestTraceService`、`PlayerSnapshotService` 与 `GmWebConsoleServer` 底座上，增量构建进程内模块级双轨自动化验收引擎、沙盒免落盘虚拟确认与副作用静默机制、三大通用造数破障器、Web 工作台可视化诊断看板、项目自建独立 Skill 真源 `.ai-workspace/skills/module-acceptance-tester/SKILL.md` 及 `0x0b` 道具与 `0x15` 商店两大标杆验收套件）。  
> **非目标**：不新增或修改 `.proto` 文件（全面复用现有业务 Protobuf 协议与 `GmWebConsoleServer` HTTP JSON 路由）；不新增数据库表或玩家持久化字段；不直接修改投影生成目录 `.agents/` 与 `.ai-sop/`。

---

## 一、 架构分层与受影响文件清单

本功能严守 `HTTP Router / Engine → AcceptanceKit / Provisioner → ProtocolSimulationService / GmDispatcher / Module` 分层：

### 1. 项目自建独立 Skill 真源（已由设计阶段定稿落盘）
1. [.ai-workspace/skills/module-acceptance-tester/SKILL.md](file:///d:/work-all/game/server/.ai-workspace/skills/module-acceptance-tester/SKILL.md)（新增）：定义“Spec 规格文档 + 源码 + 配表”双源交叉比对、文档与代码冲突三级裁决（`[SPEC_CODE_MISMATCH]` vs `[DOC_DRIFT_WARNING]` vs `[LEGACY_CODE_INFERRED]`）及四步双轨验收套件生成标准。

### 2. 沙盒免落盘虚拟确认与全局副作用静默改造（`game` 核心基础设施最小化无损挂钩）
1. [PlayerSaveCoordinator.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/helper/PlayerSaveCoordinator.java)：
   - 新增静态判定 `public static final long SANDBOX_PLAYER_ID_MIN = 900_000_000_000L;` 与 `public static boolean isSandboxPlayerId(long playerId)`；
   - 在 `Mutation#close()`、`markDirty(long, long)`、`preparing(Object, long)`、`submit(Object, PlayerData, boolean, Capture)` 中，当 `isSandboxPlayerId(id)` 为 `true` 时执行**内存虚拟确认**：不投递 `writer.write`、不入 `lane.queue`，直接在临界区内将 `lane.confirmedVersion = lane.version`、`lane.changes.clear()`、`lane.dirtyAt = null`、`lane.snapshotAt = null`，并立即返回已完成 `Receipt` 的 `Submission`；确保 `lane.risky()` 恒为 `false`，杜绝 5 分钟 `WRITE_PROTECTED` 锁死，且允许 `PlayerManager#deletePlayer` 随时释放内存。
2. [DAO.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/util/DAO.java)：
   - 在 `execute(Class<?>, String, Object...)` 与 `executeDbTaskList(List<DbTask>)` 入口检查 `SandboxExecutionGuard.shouldBypassDaoWrite(method, args)`：当处于沙盒执行作用域且方法名非查询（即非 `select*`/`get*`/`count*`/`find*`）时，直接短路返回 `Future.succeededFuture(null)`（或空列表），阻断独立分表模块（如 `Mail`、`GuildJoin`、`Friend`）向 MySQL 写入测试脏数据。
3. [PushService.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/core/push/PushService.java)：
   - 在 `pushMessage(Message, boolean, String...)` 与 `pushMessage(Message, String...)` 入口检查 `if (SandboxExecutionGuard.isSandboxThreadMuted()) { return; }`，阻断沙盒扫表期间向全服在线玩家广播跑马灯。
4. [RankService.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/module/rank/RankService.java)：
   - 在 `setScore`、`setScoreAsyncInternal`、`updateScore`、`updateScoreAsync` 入口检查 `if (PlayerSaveCoordinator.isSandboxPlayerId(playerId)) { ... }`，沙盒玩家直接短路跳过 Redis `ZSET` 写入（同步方法直接返回 `0.0`，异步方法返回 `CompletableFuture.completedFuture(true / 0.0)`）。
5. [PlayerHelper.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java)：
   - 在 `checkCondition(Player player, int condition)`（L1224）入口增加沙盒矩阵扫描条件豁免检查：`if (player != null && SandboxExecutionGuard.isConditionBypassEnabled(player.getPlayerId())) { return true; }`（仅在 `MATRIX_SCAN` 显式开启条件破障且常规状态注入后兜底放行；在 `CONTRACT` 模式下关闭，保留 100% 真实条件拦截）。

### 3. 进程内模块验收引擎与通用造数破障底座（`game/.../gm/acceptance/` 新增包）
1. `game/src/main/java/cn/game/games/net/game/gm/acceptance/AcceptanceRunMode.java`（新增枚举）：`CONTRACT`、`MATRIX_SCAN`、`ALL`。
2. `game/src/main/java/cn/game/games/net/game/gm/acceptance/AcceptanceCaseStatus.java`（新增枚举）：`PASSED`、`PROVISION_FAILED`、`FIXTURE_DEFECT`、`SUT_FAILURE`、`ASSERTION_FAILED`。
3. `game/src/main/java/cn/game/games/net/game/gm/acceptance/AcceptanceFixtureException.java`（新增异常）：标识 `ARRANGE` 造数失败（`provisionFailed = true`）或 `PRE_CHECK` 夹具自检未生效（`provisionFailed = false`）。
4. `game/src/main/java/cn/game/games/net/game/gm/acceptance/AcceptanceCaseResult.java`（新增数据类）：封装单条契约用例或单行配表扫描的完整结果与诊断载荷（含 `toMap()`）。
5. `game/src/main/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptanceReport.java`（新增数据类）：封装模块级验收汇总报告、四态计数、多态分支命中表 `branchCoverage`、失败条目详情 `failedItems` 与 `warnings`（含 `toMap()`）。
6. `game/src/main/java/cn/game/games/net/game/gm/acceptance/SandboxExecutionGuard.java`（新增核心守卫）：管理沙盒玩家号段校验、沙盒 `Player` 生命周期创建（含默认 `Account`、`VirtualGameClient`、全功能开启）与销毁、线程级副作用静默 `ThreadLocal` 标记、以及 `MATRIX_SCAN` 条件破障开关。
7. `game/src/main/java/cn/game/games/net/game/gm/acceptance/SandboxResetter.java`（新增重置器）：封装毫秒级定向模块反射重置 `resetModules(Player, String...)`（调用 `BasePlayerModule#resetForTest`）与快照恢复。
8. `game/src/main/java/cn/game/games/net/game/gm/acceptance/CostProvisioner.java`（新增造数器）：自动解析 `int[]`、`int[][]`、`ConsumeConfig` 及商店三元组 `{costType, id, count}`，为普通消耗补齐资源，为 RMB 直购（`costType == 2`）自动注入足额 `Asset.Vouchers`（代金券，ID=`100023`）。
9. `game/src/main/java/cn/game/games/net/game/gm/acceptance/ConditionSatisfier.java`（新增破障器）：读取 `ConditionConfig` 自动提升沙盒玩家等级、VIP 等级、主线关卡、`CountingModule` 计数、开启 `InitialUI` 功能及按需挂载沙盒虚拟公会 `GuildJoin`。
10. `game/src/main/java/cn/game/games/net/game/gm/acceptance/InProcessAcceptanceKit.java`（新增进程内测试工具包）：封装 `invokeProto`（委托 `ProtocolSimulationService`）、`gm`（委托 `GmDispatcher`）、`inspectModuleField`（委托 `PlayerInspectService`）及丰富断言原语（`assertOk`、`assertErrorCode`、`assertNoServerErrors`、`assertResourceDelta`、`assertModuleFieldEquals`）。
11. `game/src/main/java/cn/game/games/net/game/gm/acceptance/AcceptanceContext.java`（新增执行上下文）：实现五阶段单用例原子沙盒微环（`ARRANGE -> PRE_CHECK -> SUT_ACT -> SUT_VERIFY -> TEARDOWN`）、四态异常归因、连续 3 次夹具失败熔断器、多态分支命中计数与单条 `caseId` 过滤。
12. `game/src/main/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptanceSuite.java`（新增套件接口）：定义模块验收套件标准契约。
13. `game/src/main/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptanceEngine.java`（新增调度引擎）：管理套件注册表、生产环境硬阻断、沙盒玩家分配与回收、模块验收执行与单条重试调度。

### 4. 两大标杆模块验收套件（`game/.../gm/acceptance/suites/` 新增包）
1. `game/src/main/java/cn/game/games/net/game/gm/acceptance/suites/ItemModuleAcceptanceSuite.java`（新增）：`0x0b` 道具模块双轨验收套件（覆盖 `ItemUse` 多态分支与 `ItemSell` 分解出售全表扫描）。
2. `game/src/main/java/cn/game/games/net/game/gm/acceptance/suites/ShopModuleAcceptanceSuite.java`（新增）：`0x15` 商店模块双轨验收套件（覆盖商店各协议契约与 `ShopItemManager`、`MonthCardManager`、`ChapterPacksManager`、`RechargeManager` 全配表购买扫描）。

### 5. GM Web 控制台 API 与前端看板扩展
1. [FeatureWorkbenchService.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/web/FeatureWorkbenchService.java)：在 `ModuleBuilder#toMap()` 中附加 `acceptanceSuite` 元数据节点。
2. [GmWebConsoleServer.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/web/GmWebConsoleServer.java)：新增 `GET /gm-console/api/workbench/acceptance/suites` 与 `POST /gm-console/api/workbench/acceptance/run` 两个 HTTP JSON 路由。
3. [workbench.js](file:///d:/work-all/game/server/game/src/main/resources/gm-console/workbench.js)：在模块列表卡片与模块工作台顶部渲染「🧪 功能契约验收」、「📊 全量配表扫描」、「🚀 一键全量验收」按钮，并在页面下方渲染多态分支覆盖度徽章、失败诊断详情卡片与「🔄 单条重试」交互。

### 6. 自动化单元测试
1. `game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java`（新增）：覆盖生产态硬阻断、沙盒玩家 `PlayerSaveCoordinator` 虚拟确认与 `deletePlayer` 释放、副作用静默、四态归因与连续 3 次夹具失败熔断、代金券同步支付造数、`ItemModuleAcceptanceSuite` 与 `ShopModuleAcceptanceSuite` 双轨运行及单条重试、以及 `GmWebConsoleServer` 验收 HTTP 端点。

---

## 二、 核心设计契约条款（`DC-*` / `DR-*` / `TW-*`）

### 1. 生产硬阻断、沙盒免落盘虚拟确认与副作用静默契约（`DC-01` ~ `DC-03`）

- **DC-01 生产环境（`RunMode.PRODUCTION`）物理级双重硬阻断契约（依据：`BR-01`, `EX-01`, `AC-05`）**：
  - 在 `ModuleAcceptanceEngine#runSuite`、`SandboxExecutionGuard#acquireSandboxPlayer` 及 `GmWebConsoleServer` 的 `/gm-console/api/workbench/acceptance/*` 路由入口第一行，强制检查 `GmSecurityPolicy.currentRunMode().isProduction()`（或 `ServerContext.getInstance().getRunMode().isProduction()`）：
    - 若为 `true`，立即拒绝并返回 `GmResult.fail(ErrorMsgEnum.production_gm_not_allow, "生产环境严禁执行模块自动化验收与配表扫描")`（或抛出 `new LogicException(ErrorMsgEnum.production_gm_not_allow.ID)`）；
    - 禁止提供任何配置项或请求参数绕过该检查。

- **DC-02 专属沙盒号段与 `PlayerSaveCoordinator` 内存虚拟确认契约（依据：`BR-02`, `EX-02`, `AC-02`）**：
  - **沙盒号段常量**：在 `PlayerSaveCoordinator` 中定义 `public static final long SANDBOX_PLAYER_ID_MIN = 900_000_000_000L;` 及静态方法：
    ```java
    public static boolean isSandboxPlayerId(long playerId) {
        return playerId >= SANDBOX_PLAYER_ID_MIN;
    }
    ```
  - **`PlayerSaveCoordinator` 虚拟确认改造（核心防死锁与防泄漏代码规范）**：
    1. 在 `Mutation#close()` 中：当 `isSandboxPlayerId(id)` 为 `true` 时，移除 `this` 后直接将 `lane.confirmedVersion = lane.version; lane.changes.clear(); lane.dirtyAt = null; lane.snapshotAt = null; lane.protectedWrite = false;`，不遗留任何未确认变更段；
    2. 在 `markDirty(long id, long changedAt)` 中：若 `isSandboxPlayerId(id)` 为 `true` 则直接 `return`；
    3. 在 `preparing(Object owner, long id)` 与 `submit(Object owner, PlayerData data, boolean insert, Capture capture)` 中：若 `isSandboxPlayerId(id)` 为 `true`，在 `lanes.compute` 内更新 `lane.confirmedVersion = lane.version; lane.changes.clear(); lane.dirtyAt = null; lane.snapshotAt = null;`，构造 `Receipt receipt = new Receipt(id, generation, now(), now()); lane.confirmed = receipt;`，**不创建排队 `Job`、不调用 `writer.write`、不启动 `timer.schedule`**，直接返回 `new Submission(generation, Future.succeededFuture(receipt))`；
    4. 由此保证沙盒玩家在 `PlayerSaveCoordinator` 中 `lane.risky()` 永远为 `false`、`status.observedDirty()` 永远为 `false`、`status.writeProtected()` 永远为 `false`，且测试结束后调用 `PlayerManager.getInstance().deletePlayer(sandboxPlayer)` 时 `PlayerSaveCoordinator#release` 100% 返回 `true` 并移除 `lane`。
  - **沙盒角色完整初始化（`SandboxExecutionGuard#acquireSandboxPlayer`）**：
    - 若传入的 `preferredPlayerId < SANDBOX_PLAYER_ID_MIN`，自动分配沙盒 ID `900_000_000_000L + Math.max(1, moduleId)`；
    - 构造 `PlayerData`（设置 `playerId`、`uid`、`accountId = "sandbox_" + sandboxPlayerId`、`name = "Sandbox_" + moduleId`、`serverId`、`level = 1`、`refreshDay = DateUtil.getDay()`）；
    - 构造默认 `Account`（设置 `sdkPayChannel = "0010"`、`platform = 1`、`version = ""`、`openid = "sandbox_openid"`）并绑定 `player.setAccount(account)`，**防止 `Player#pay` 在检查 `getAccount().sdkPayChannel` 时发生 `NullPointerException`**；
    - 绑定 `VirtualGameClient` 并注册至 `PlayerManager.getInstance().initAdd(player)`，开启基础功能。

- **DC-03 独立分表 `DAO`、全服广播 `PushService` 与排行榜 `RankService` 副作用静默契约（依据：`BR-02`, `AC-02`）**：
  - `SandboxExecutionGuard` 维护线程级与玩家级作用域：
    - `private static final ThreadLocal<Boolean> SANDBOX_MUTED_SCOPE = ThreadLocal.withInitial(() -> false);`
    - `private static final Set<Long> CONDITION_BYPASS_PLAYERS = ConcurrentHashMap.newKeySet();`
  - **`DAO` 写操作短路**：在 `DAO.execute(Class<?> mapperClass, String method, Object... args)` 与 `DAO.executeDbTaskList(List<DbTask> tasks)` 入口，当 `SandboxExecutionGuard.isSandboxThreadMuted()` 为 `true` 且 `method` 不是只读查询（即不以 `"select"`、`"get"`、`"find"`、`"count"` 开头）时，直接返回 `Future.succeededFuture(null)`（`executeDbTaskList` 返回 `Future.succeededFuture(Collections.emptyList())`）；
  - **`PushService` 广播短路**：在 `PushService#pushMessage` 两个重载方法第一行，若 `SandboxExecutionGuard.isSandboxThreadMuted()` 为 `true`（或 `messageQueue == null`），直接 `return`；
  - **`RankService` 写榜短路**：在 `RankService#setScore`、`setScoreAsyncInternal`、`updateScore`、`updateScoreAsync` 第一行，若 `PlayerSaveCoordinator.isSandboxPlayerId(playerId)` 为 `true`（或 `SandboxExecutionGuard.isSandboxThreadMuted()` 为 `true`），直接短路返回（不调用 `getRankSet` / 不写 Redis）。

---

### 2. 五阶段沙盒微环、三大造数破障器与四态归因契约（`DC-04` ~ `DC-06`）

- **DC-04 三大通用造数与破障器实现契约（依据：`BR-03`, `AC-03`）**：
  1. **`CostProvisioner`（通用消耗与代金券补齐器）**：
     - `provisionCostArray(Player player, int[] cost, int multiplier)`：遍历 `{id, count, id2, count2...}` 二元组，对每个 `id > 0 && count > 0` 调用 `PlayerHelper.addResources(player, id, count * Math.max(1, multiplier), OpType.GM, false)`；
     - `provisionCostMatrix(Player player, int[][] costs, int multiplier)`：遍历二维消耗数组并委托 `provisionCostArray`；
     - `provisionShopPayment(Player player, int[] purchaseParameter, int count)`：专门适配 `Player#pay(PayType, int, int[], int...)` 的三元组格式 `{costType, param1, param2}`：
       - 若 `purchaseParameter == null || purchaseParameter.length == 0 || purchaseParameter[0] == 0`：免费商品，无需补资源；
       - 若 `purchaseParameter[0] == 1`（`ShopHelper.COST_TYPE_RESOURCE` 普通资源支付）且 `purchaseParameter.length >= 3`：调用 `PlayerHelper.addResources(player, purchaseParameter[1], purchaseParameter[2] * Math.max(1, count), OpType.GM, false)`；
       - 若 `purchaseParameter[0] == 2`（`ShopHelper.COST_TYPE_RECHARGE` RMB 现金直购）且 `purchaseParameter.length >= 2`：计算所需金额 `int rmbCost = purchaseParameter[1] * Math.max(1, count);`，调用 `PlayerHelper.addResources(player, Asset.Vouchers.ID, Math.max(1, rmbCost), OpType.GM, false)` **注入足额代金券（`Asset.Vouchers.ID = 100023`）**，从而使 `Player#pay`（L556-561）自动走同步代金券扣除并立即返回 `Future.succeededFuture(true)`；
       - 若 `purchaseParameter[0] == 3`（广告支付）：无需补货币。
  2. **`ConditionSatisfier`（通用条件与门槛破障器）**：
     - `satisfyAllFunctionsAndBaseLevel(Player player, int targetLevel, int targetVipLevel, int targetMainBattleId)`：
       - 设置 `player.getData().setLevel(targetLevel)` 并同步设置 `player.getPlayerModule().getExpLevelMap().setValue(Asset.playerExp.ID, targetLevel)`；
       - 设置 `player.getData().setVipLevel(targetVipLevel)` 并同步设置 `player.getPlayerModule().getExpLevelMap().setValue(Asset.VIPExp.ID, targetVipLevel)`；
       - 若 `targetMainBattleId > 0`，设置 `player.getBattleModule().setMainBattleHighest(targetMainBattleId)`；
       - 开启全部 `InitialUI` 功能：遍历 `InitialUI.values()`，将枚举加入 `player.getFuncModule().getFuncs()` 集合；
     - `satisfyConditions(Player player, int... conditionIds)`：
       - 先确保玩家具备基础高等级（如 `level >= 100`、`vipLevel >= 15`）与全功能开启；
       - 遍历非零 `conditionId`，通过 `ConditionManager.instance().getNullable(conditionId)` 读取 `ConditionConfig`：若 `ConditionTypeEnum.get(config.type).countType == 2`，同步在 `player.getCountingModule()` 中将对应计数提升至 `config.numParam`；
       - 在 `MATRIX_SCAN` 模式下配合 `SandboxExecutionGuard.enableConditionBypass(player.getPlayerId(), true)` 确保任何复杂/冷门组合条件在 `PlayerHelper.checkCondition` 处 100% 放行。
     - `setSandboxGuildContext(Player player, long virtualGuildId)`：
       - 当 `virtualGuildId > 0` 时，通过反射（或包内辅助）在 `player.getGuildModule()` 上挂载非空临时 `GuildJoin`（`guildId = virtualGuildId`），使 `player.getGuildId()` 返回 `virtualGuildId`（满足 `ShopHandler` L395 `shopId == 17` 公会商店检查）；当 `virtualGuildId <= 0` 时清空为 `null`。
  3. **`SandboxResetter`（分层快速状态重置器）**：
     - `resetModules(Player player, String... moduleNames)`：在当前沙盒玩家上下文中直接遍历目标 `BasePlayerModule` 并调用 `module.resetForTest()`（耗时 `< 0.1ms`），同时重置 `ConditionSatisfier.setSandboxGuildContext(player, 0L)`。

- **DC-05 `InProcessAcceptanceKit` 进程内黑白盒操作与断言契约（依据：`BR-01`, `BR-03`, `AC-03`）**：
  - `Map<String, Object> invokeProto(long playerId, int msgId, Map<String, Object> payload)`：
    - 构造 `ProtocolSimulationService.ProtoInvokeRequest`（`playerId`、`msgId`、`payload`、`withTrace = true`、`withDiff = true`、`timeoutMs = 5000`）；
    - **线程重入安全设计**：若当前线程已经处于该沙盒玩家的虚拟线程（或由 `ModuleAcceptanceEngine` 直接在沙盒上下文内调用），支持通过 `ProtocolSimulationService` 执行并返回包含 `ok`、`errorCode`、`errorName`、`errorDesc`、`response`、`pushes`、`trace`（含 `resourceEvents` 与 `errorEvents`）、`diff` 的完整结果 Map。
  - **断言辅助方法（断言失败统一抛出 `AssertionError`，由 `AcceptanceContext` 捕获并归因为 `ASSERTION_FAILED` 或 `SUT_FAILURE`）**：
    - `assertProtocolSuccess(Map<String, Object> invokeResult)`：校验 `errorCode == 0`（若 `errorCode != 0` 则抛出 `SUT_FAILURE` 级异常）且 `trace.errorEvents` 为空；
    - `assertErrorCode(Map<String, Object> invokeResult, int expectedErrorCode)`：校验返回的 `errorCode == expectedErrorCode`（用于 `CONTRACT` 模式的逆向拦截测试；若实际返回 `0` 未拦截或返回了其他错误码，抛出 `AssertionError`）；
    - `assertResourceDelta(Map<String, Object> invokeResult, int configId, long expectedSignedDelta)`：从 `invokeResult.get("trace")` 的 `resourceEvents` 中汇总指定 `configId` 的带符号净变动量（`add ? count : -count`），断言等于 `expectedSignedDelta`；
    - `assertHasRewardEvent(Map<String, Object> invokeResult)`：断言本次请求至少产生了 1 条正向资源/道具增加流水（`add == true && count > 0`）；
    - `inspectModuleField(Player player, String moduleName, String dotPath)` 与 `assertModuleFieldEquals(Player player, String moduleName, String dotPath, Object expected)`：直接调用模块 `inspectState()` 并按点分路径读取比对（支持 `Number` 跨 `Integer`/`Long` 等价比较）。

- **DC-06 五阶段单用例微环、四态精准归因与连续 3 次夹具失败熔断契约（依据：`BR-03`, `BR-04`, `EX-03`, `EX-04`, `AC-03`）**：
  - `AcceptanceContext` 提供两个核心微环执行器：
    1. `executeContractCase(String caseId, String title, Runnable caseBody)`
    2. `executeMatrixRow(String caseId, String configTable, int configId, String branchKey, Runnable arrangeAndPreCheck, Supplier<Map<String, Object>> sutAct, Consumer<Map<String, Object>> sutVerify)`
  - **严格四态归因状态机**：
    1. 在 `arrangeAndPreCheck.run()` 阶段：
       - 若抛出 `AcceptanceFixtureException(provisionFailed=true)` 或任意未预期异常 $\to$ 状态记为 **`PROVISION_FAILED`**，连续夹具失败计数 `consecutiveFixtureFailures++`；
       - 若抛出 `AcceptanceFixtureException(provisionFailed=false)` $\to$ 状态记为 **`FIXTURE_DEFECT`**，`consecutiveFixtureFailures++`；
       - **熔断检查（`EX-03`）**：当 `consecutiveFixtureFailures >= 3` 时，置 `circuitBroken = true`，向 `warnings` 写入 `"造数或夹具自检连续 3 次失败，已触发熔断器中止后续矩阵扫描"`，后续行立即跳过。
    2. 当 `arrangeAndPreCheck` 正常完成后，重置 `consecutiveFixtureFailures = 0`，进入 `sutAct.get()`：
       - 若 `sutAct` 抛出异常、或返回的 `invokeResult` 中 `errorCode != 0`、或 `trace.errorEvents` 非空 $\to$ 状态记为 **`SUT_FAILURE`**；
       - 自动诊断 `defectCategory`：若 `errorCode == ErrorMsgEnum.config_data_not_found.getId()` 或异常消息含 `"config"` / `"Decompose"` / `"not implement"`，标记为 `"[CONFIG_DEFECT]"`，否则标记为 `"[CODE_DEFECT]"`；
    3. 当 `sutAct` 成功且零服务端错误后，进入 `sutVerify.accept(invokeResult)`：
       - 若 `sutVerify` 抛出 `AssertionError` $\to$ 状态记为 **`ASSERTION_FAILED`**（标记 `"[CODE_DEFECT]"` 或 `"[CONFIG_DEFECT]"`）；
       - 若顺利完成 $\to$ 状态记为 **`PASSED`**。
    4. **阶段 5 `TEARDOWN`（`finally` 块强制复位，`EX-04`）**：
       - 无条件调用 `ConditionSatisfier.setSandboxGuildContext(sandboxPlayer, 0L)`、`Rnd.resetControlledRandom()`，确保单条配表崩溃不会污染下一条配表。

---

### 3. 两大标杆模块验收套件设计契约（`DC-07` ~ `DC-08`）

- **DC-07 道具模块双轨验收套件 `ItemModuleAcceptanceSuite`（`0x0b`）设计契约（依据：`BR-07.1`, `AC-04`）**：
  - **基础元数据**：`moduleId = 0x0b`（十进制 `11`），`moduleKey = "item"`，`title = "道具使用与出售分解"`；
  - **声明的多态分支（`declaredBranches`）**：
    - `"ITEM_USE_TYPE_4_HeroChoose"`（任选宝箱，`ItemType == 4`，见 `ItemUse.HeroChoose`）
    - `"ITEM_USE_TYPE_7_RandomItem"`（随机礼包，`ItemType == 7`，见 `ItemUse.RandomItem`）
    - `"ITEM_USE_TYPE_13_ShouCaoKa"`（手操卡，`ItemType == 13`，见 `ItemUse.ShouCaoKa`）
    - `"ITEM_SELL_DECOMPOSE"`（道具出售分解，`ItemConfig.Decompose.length == 2`，见 `ItemHandler#sell`）
  - **轨道一：功能契约用例（`runContractCases`）**：
    1. `CONTRACT:item_use_not_enough`：重置 `ItemModule`，直接发送 `ItemUseRequest_0b000003` 使用道具 $\to$ 断言返回 `ErrorMsgEnum.resource_not_enough`；
    2. `CONTRACT:item_use_invalid_count`：发送 `count = -1` 或超上限 `count` $\to$ 断言返回 `ErrorMsgEnum.request_parameter_error`；
    3. `CONTRACT:item_use_type4_hero_choose`：从 `ItemManager.instance().list()` 中选取首个 `ItemType == 4 && Para1 != null && Para1.length > 0` 的道具，注入 1 个后发送 `ItemUseRequest_0b000003(param=0)` $\to$ 断言 `errorCode == 0`、道具扣除 `-1`、获得 `Para1[0][0]` 数量为 `Para1[0][1]`；
    4. `CONTRACT:item_sell_decompose_normal`：选取首个 `Decompose != null && Decompose.length == 2` 的道具，注入 2 个后发送 `ItemSellRequest_0b000007(id, count=2)` $\to$ 断言 `errorCode == 0`、原道具扣除 `-2`、分解产物 `Decompose[0]` 增加 `Decompose[1] * 2`；
    5. `CONTRACT:item_sell_not_enough`：背包无该道具时发送 `ItemSellRequest_0b000007` $\to$ 断言返回 `ErrorMsgEnum.resource_not_enough`。
  - **轨道二：多态配表全集扫描（`runMatrixScan`）**：
    - 遍历 `ItemManager.instance().list()` 全量 `ItemConfig`：
      1. **多态使用扫描**：对所有 `ItemUse.valueOf(item.ItemType) != null` 的配置行（分支键为 `"ITEM_USE_TYPE_" + item.ItemType + "_" + ItemUse.valueOf(item.ItemType).name()`），在微环内重置 `ItemModule`/`CurrencyModule`、调用 `PlayerHelper.addResources(player, item.ID, 1, OpType.GM, false)`、`PRE_CHECK` 校验 `PlayerHelper.isEnough(player, item.ID, 1)`，随后发送 `ItemUseRequest_0b000003(id=item.ID, count=1, param=0)`，断言 `errorCode == 0` 且无服务端 `ERROR` 事件（若 `ItemType == 4` 进一步断言获得了 `Para1[0][0]` 奖励）；
      2. **全量分解出售扫描**：对所有 `item.Decompose != null && item.Decompose.length > 0` 的配置行（分支键为 `"ITEM_SELL_DECOMPOSE"`），在微环内注入 1 个该道具并发送 `ItemSellRequest_0b000007(id=item.ID, count=1)`，断言 `errorCode == 0`、无 `IllegalArgumentException` 且产出资源 `item.Decompose[0]` 净变动 `>= item.Decompose[1]`。

- **DC-08 商店模块双轨验收套件 `ShopModuleAcceptanceSuite`（`0x15`）设计契约（依据：`BR-07.2`, `AC-04`）**：
  - **基础元数据**：`moduleId = 0x15`（十进制 `21`），`moduleKey = "shop"`，`title = "全服商店、黑市、月卡与礼包"`；
  - **声明的多态分支（`declaredBranches`）**：
    - `"SHOP_ITEM_FREE"`（免费商品，`PurchaseParameter.length == 0 || PurchaseParameter[0] == 0`）
    - `"SHOP_ITEM_RESOURCE_PAY"`（普通货币购买商品，`PurchaseParameter[0] == 1`）
    - `"SHOP_ITEM_RMB_VOUCHER_PAY"`（RMB/代金券购买商品，`PurchaseParameter[0] == 2`）
    - `"SHOP_ITEM_AD_PAY"`（广告购买商品，`PurchaseParameter[0] == 3`）
    - `"MONTH_CARD_BUY"`（月卡购买，`MonthCardConfig`）
    - `"CHAPTER_PACK_BUY"`（章节礼包购买，`ChapterPacksConfig`）
    - `"RECHARGE_BUY"`（直购充值档位，`RechargeConfig`）
  - **轨道一：功能契约用例（`runContractCases`）**：
    1. `CONTRACT:shop_item_list_query`：开启功能后发送 `ShopItemListRequest_15000001(shopId)` $\to$ 断言 `errorCode == 0`；
    2. `CONTRACT:shop_buy_item_not_exist`：发送不存在的 `itemId = 99999999` 购买请求 $\to$ 断言返回 `ErrorMsgEnum.shop_item_not_exist`；
    3. `CONTRACT:shop_buy_resource_not_enough`：清空货币后购买需消耗货币的商品 $\to$ 断言返回 `ErrorMsgEnum.resource_not_enough`；
    4. `CONTRACT:shop_buy_quota_limit_and_reset`：选取带 `ShopItemQuota > 0` 的商品，先将其 `itemBuyTimes` 设为 `ShopItemQuota` 满额后发起购买 $\to$ 断言返回 `ErrorMsgEnum.shop_item_buy_count_max`；随后模拟重置 `itemBuyTimes = 0` 并补足货币再次购买 $\to$ 断言 `errorCode == 0` 且 `itemBuyTimes == 1`；
    5. `CONTRACT:shop_heishi_refresh_limit`：对黑市商店（`ShopConfig.Type == 2`）发送 `ShopHeishiRefreshRequest_15000005` 正常刷新 $\to$ 断言 `errorCode == 0`；将刷新次数设满后再次刷新 $\to$ 断言返回 `ErrorMsgEnum.times_limit`；
    6. `CONTRACT:month_card_buy_and_repeat_guard`：取首个月卡配置，补齐代金券后发送 `MonthCardBuyRequest_15000010` $\to$ 断言首次购买 `errorCode == 0`，立即重复发送同一请求 $\to$ 断言返回 `ErrorMsgEnum.month_card_repeated`；
    7. `CONTRACT:chapter_pack_buy_and_repeat_guard`：取首个章节礼包配置，满足条件并补齐资源/代金券后发送 `ShopChapterPacksBuyRequest_15000020` $\to$ 断言首次购买 `errorCode == 0`，立即重复发送 $\to$ 断言返回 `ErrorMsgEnum.shop_gift_repeated`；
    8. `CONTRACT:fund_pass_buy_and_repeat_guard`：取首个通行证配置，补齐资源/代金券后发送 `ShopFundPassBuyRequest_15000030` $\to$ 断言首次购买 `errorCode == 0`，立即重复发送 $\to$ 断言返回 `ErrorMsgEnum.repeat_request`。
  - **轨道二：多态配表全集扫描（`runMatrixScan`）**：
    1. **遍历 `ShopItemManager.instance().list()` 全量商品配置**：
       - 为每个 `ShopItemConfig` 确定测试宿主 `shopId`（优先取首个 `ShopManager.instance().list()` 的有效 `shopId` 如 `1`）；
       - 在微环 `ARRANGE` 中：重置 `ShopModule`/`CurrencyModule`/`ItemModule`，执行 `ConditionSatisfier.satisfyConditions(player, config.UnlockCondition, config.BuyCondition)`，通过 `shopModule.getShopItems(shopId)` 清空旧项并注入 `new ShopItem(config.ID)`（`itemBuyTimes = 0`），通过 `CostProvisioner.provisionShopPayment(player, config.PurchaseParameter, 1)` 补足所需货币或 `Asset.Vouchers` 代金券；
       - 在 `SUT_ACT` 中发送 `ShopItemBuyRequest_15000003(shopId, itemId=config.ID, count=1)`；
       - 在 `SUT_VERIFY` 中断言 `errorCode == 0`、无服务端 `ERROR` 事件，且 `shopItem.getItemBuyTimes() == 1`；若 `config.Item != null && config.Item.length > 0`，断言响应或 Trace 中产生了正向奖励事件；
    2. **遍历 `MonthCardManager.instance().list()` 全量月卡配置**（分支 `"MONTH_CARD_BUY"`）：微环内重置 `MonthCardModule`，调用 `CostProvisioner.provisionShopPayment(player, config.Price, 1)`，发送 `MonthCardBuyRequest_15000010(id=config.ID)`，断言 `errorCode == 0`；
    3. **遍历 `ChapterPacksManager.instance().list()` 全量章节礼包配置**（分支 `"CHAPTER_PACK_BUY"`）：微环内重置 `PlayerModule` 已购标记，调用 `ConditionSatisfier.satisfyConditions(player, config.Condition)` 与 `CostProvisioner.provisionShopPayment(player, config.PurchaseParameter, 1)`，发送 `ShopChapterPacksBuyRequest_15000020(id=config.ID)`，断言 `errorCode == 0`；
    4. **遍历 `RechargeManager.instance().list()` 全量直购充值配置**（分支 `"RECHARGE_BUY"`）：微环内调用 `CostProvisioner.provisionShopPayment(player, config.PurchaseParameter, 1)`，发送 `ShopRechargeRequest_15000022(id=config.ID)`，断言 `errorCode == 0`。

---

### 4. GM Web 工作台 API 与前端诊断看板契约（`DC-09` ~ `DC-10`）

- **DC-09 `GmWebConsoleServer` 与 `FeatureWorkbenchService` 验收接口契约（依据：`BR-05`, `EX-01`, `EX-05`, `AC-05`）**：
  1. **`FeatureWorkbenchService#buildCatalog` 扩展**：
     - 在 `ModuleBuilder#toMap()` 中查询 `ModuleAcceptanceEngine.getInstance().getSuiteSummary(this.moduleId)`（若未注册则返回 `Map.of("available", false)`；若已注册则返回包含 `"available": true`、`"moduleId"`、`"moduleKey"`、`"title"`、`"declaredBranches"`、`"relatedTables"` 的摘要 Map），挂载到模块对象的 `"acceptanceSuite"` 字段下。
  2. **`GET /gm-console/api/workbench/acceptance/suites`**：
     - 在 `RunMode.PRODUCTION` 下返回 `GmResult.fail(ErrorMsgEnum.production_gm_not_allow, "生产环境禁止访问模块验收套件")`；
     - 在非生产模式下返回 `GmResult.success("ok", Map.of("suites", ModuleAcceptanceEngine.getInstance().listSuiteSummaries()))`。
  3. **`POST /gm-console/api/workbench/acceptance/run`**：
     - 在 `RunMode.PRODUCTION` 下立即返回 `GmResult.fail(ErrorMsgEnum.production_gm_not_allow, "生产环境禁止执行模块自动化验收")`；
     - 接收 JSON 请求体：`{"moduleId": 11, "mode": "ALL", "caseId": "", "maxMatrixRows": 2000}`（支持传入十进制整数 `moduleId` 或十六进制字符串如 `"0x0b"`）；
     - 校验 `moduleId` 是否已注册 `ModuleAcceptanceSuite`（未注册则返回 `GmResult.fail(ErrorMsgEnum.request_parameter_error, "该模块尚未注册自动化验收套件: " + moduleId)`）；
     - **非阻塞虚拟线程调度**：在 `GmWebConsoleServer` 中使用 `Thread.startVirtualThread(...)`（而非占用容量有限的 Vert.x worker 线程池）调用 `ModuleAcceptanceEngine.getInstance().runSuite(moduleId, mode, caseId, maxMatrixRows)`，完成后调用 `sendJson(ctx, GmResult.success("ok", report.toMap()))`。

- **DC-10 `workbench.js` 双轨验收按钮、多态分支覆盖度徽章与单条重试看板契约（依据：`BR-05`, `AC-05`）**：
  - 在 `renderModuleCatalog()` 模块卡片底部：若 `m.acceptanceSuite && m.acceptanceSuite.available`，显示绿色徽章 `✅ 已接入自动化验收 (${m.acceptanceSuite.declaredBranches.length} 分支)`；
  - 在 `renderModuleWorkbench(moduleId)` 模块工作台顶部栏下方：若 `mod.acceptanceSuite && mod.acceptanceSuite.available`，渲染**「🛡️ 模块自动化验收与配表全集扫描中心」**面板，内含三个操作按钮：
    - `🧪 功能契约验收 (CONTRACT)`：`window.WorkbenchApp.runAcceptance(mod.moduleId, 'CONTRACT')`
    - `📊 多态全量配表扫描 (MATRIX_SCAN)`：`window.WorkbenchApp.runAcceptance(mod.moduleId, 'MATRIX_SCAN')`
    - `🚀 一键全量验收 (ALL)`：`window.WorkbenchApp.runAcceptance(mod.moduleId, 'ALL')`
  - 执行返回后，动态渲染 `renderAcceptanceReport(report)`：
    - **汇总统计条**：展示 `总执行数: totalCases | 通过: passedCases | 业务/配表缺陷: (sutFailures + assertionFailures) | 夹具异常: (provisionFailures + fixtureDefects) | 耗时: elapsedMs ms`；
    - **多态分支覆盖矩阵**：遍历 `report.branchCoverage` 列表，展示每个 `branchKey` 的 `total / passed / failed`；当 `total == 0` 时高亮黄色 `⚠️ UNCOVERED (0命中)`，当 `failed > 0` 时高亮红色 `❌ FAILED`，否则显示绿色 `✅ PASSED`；
    - **失败条目诊断卡片列表**：遍历 `report.failedItems`，每张卡片显示 `caseId`、`status`、`defectCategory`（`[CONFIG_DEFECT]` / `[CODE_DEFECT]`）、`configTable` + `configId`、`branchKey`、`errorCode` + `errorName`、`message`、`stackExcerpt`，并在右上角提供 **「🔄 单条重试」** 按钮（绑定 `window.WorkbenchApp.runAcceptance(mod.moduleId, report.mode, item.caseId)`，重跑后原地刷新该条结果）。

#### HTTP JSON API 与报告字段设计核对表（依据 `proto-rules.md` §7.2，覆盖全部新增接口字段）

| 接口 / 路径 | 字段名 | 来源与权威方 | 静态或动态 | 类型 / 单位 / 缺省含义 | 接收方与权限 | 兼容 / 发布顺序 | 验证断言 |
|---|---|---|---|---|---|---|---|
| `GET /gm-console/api/workbench/modules` | `modules[].acceptanceSuite` | `ModuleAcceptanceEngine#getSuiteSummary` | 静态注册元数据 | `object`（含 `available`, `declaredBranches`, `relatedTables`） | 非生产 Web 工作台 | 增量扩展字段，既有字段 100% 保持不变 | `0x0b` 与 `0x15` 的 `available == true` |
| `GET /gm-console/api/workbench/acceptance/suites` | `data.suites` | `ModuleAcceptanceEngine#listSuiteSummaries` | 静态注册清单 | `list<object>`（不使用裸 Map） | 仅非生产 Web 工作台（`PRODUCTION` 硬拒绝） | 新增只读接口 | 返回列表包含 `item` 与 `shop` 套件 |
| `POST /gm-console/api/workbench/acceptance/run` (Req) | `moduleId` / `mode` / `caseId` / `maxMatrixRows` | 前端工作台或测试调用方传入 | 动态执行参数 | `int(必填)` / `string("ALL")` / `string("")` / `int(2000)` | 仅非生产 Web 工作台（`PRODUCTION` 硬拒绝） | 新增测试触发接口 | 未知 `moduleId` 返回 `request_parameter_error` |
| `POST /gm-console/api/workbench/acceptance/run` (Resp) | `data.totalCases` / `passedCases` / `failedCases` / `statusCounts` | `ModuleAcceptanceReport` 统计 | 动态执行汇总 | `int` 计数与结构化四态计数对象 | 非生产 Web 工作台 | 新增响应字段 | `totalCases == passedCases + failedCases` |
| `POST /gm-console/api/workbench/acceptance/run` (Resp) | `data.branchCoverage` | `AcceptanceContext` 分支追踪器 | 动态多态覆盖表 | `list<object>`（每项含 `branchKey`, `total`, `passed`, `failed`, `covered`） | 非生产 Web 工作台 | 新增响应字段（列表结构，非裸 Map） | 覆盖全部 `declaredBranches` |
| `POST /gm-console/api/workbench/acceptance/run` (Resp) | `data.failedItems` | `AcceptanceContext` 失败收集器 | 动态失败诊断详情 | `list<object>`（每项含 `caseId`, `status`, `defectCategory`, `configTable`, `configId`, `errorCode`, `message`, `stackExcerpt`） | 非生产 Web 工作台 | 新增响应字段 | 单条失败精准包含 `caseId` 与归因分类 |

---

### 5. 风险、兼容与性能契约（`DR-*`）

- **DR-01 沙盒玩家长期驻留触发 `PlayerSaveCoordinator` 5 分钟写保护死锁与内存泄漏风险（依据：`BR-02`, `EX-02`, `AC-02`）**：
  - 根因：`PlayerSaveCoordinator` 对所有调用 `beginMutation` 的玩家记录 `dirtyAt`，若仅阻断写库而不推进 `confirmedVersion`，5 分钟后 `age >= 300_000` 会将 `protectedWrite` 置为 `true` 冻结玩家，且 `release()` 因 `lane.risky() == true` 拒绝释放；
  - 防护：在 `PlayerSaveCoordinator` 内部对 `playerId >= 900_000_000_000L` 在 `Mutation#close` 与 `submit` 时同步执行 `confirmedVersion = version; changes.clear(); dirtyAt = null;`，从根源上消除脏年龄累积与释放拒绝。
- **DR-02 RMB 现金直购商品（`costType == 2`）在模拟购买时因缺少外部 SDK 回调而挂起超时或因 `Account == null` 空指针风险（依据：`BR-02.1`, `BR-03.2`, `AC-03`）**：
  - 根因：`Player#pay` 在 `costType == 2` 时先读取 `getAccount().sdkPayChannel`，若无代金券则进入 `PaymentOrderPublisher.create` 挂起等待 LoginServer 充值回调；
  - 防护：沙盒玩家初始化时强制绑定非空默认 `Account`；`CostProvisioner#provisionShopPayment` 识别到 `costType == 2` 时自动发放足额 `Asset.Vouchers`（代金券），走 `Player#pay` 同步代金券抵扣分支，1ms 内完成购买与发奖闭环。
- **DR-03 全量配表扫描触发全服跑马灯刷屏、排行榜 Redis 脏写与独立表 MySQL 落盘风险（依据：`BR-02.3`, `AC-02`）**：
  - 防护：`SandboxExecutionGuard` 在沙盒执行期间开启 `SANDBOX_MUTED_SCOPE`，在 `PushService#pushMessage`、`RankService#setScore*`/`updateScore*` 与 `DAO#execute*` 写入口统一旁路拦截。
- **DR-04 扫描耗时阻塞 Vert.x EventLoop 或占满 `executeBlocking` 20 线程风险（依据：`BR-05.1`, `EX-05`, `AC-05`）**：
  - 防护：`POST /gm-console/api/workbench/acceptance/run` 采用 JDK 21 `Thread.startVirtualThread` 启动独立虚拟线程调度验收任务，不占用 Vert.x EventLoop 也不占用固定容量的 `executeBlocking` 平台线程池。
- **DR-05 单条坏配置（如 NPE / 数组越界）中断整表扫描或污染后续配置测试环境风险（依据：`EX-03`, `EX-04`, `AC-03`）**：
  - 防护：`AcceptanceContext` 单条微环使用 `try / catch (Throwable) / finally` 完整隔离每行配置异常，并在 `finally` 中强制重置模块状态；当造数夹具自身连续失败 3 次时触发熔断器快速止损。
- **DR-06 项目自建 Skill 被投影覆盖丢失或拖慢日常 `.ai-sop` 开发主流程风险（依据：`BR-06`, `AC-01`）**：
  - 防护：Skill 真源唯一保存在 `.ai-workspace/skills/module-acceptance-tester/SKILL.md`（纳入 `.ai-workspace.git` 版本控制），不手改 `.agents/` 与 `.ai-sop/`，也不接入 `.ai-sop` 日常开发自动路由。

---

### 6. 测试性与验收入口约束（`TW-*`）

- **TW-01 项目自建 Skill 真源与 Spec-Code 双源交叉比对规范核验（依据：`BR-06`, `AC-01`）**：
  - 验证 `.ai-workspace/skills/module-acceptance-tester/SKILL.md` 文件存在且包含双源交叉比对、三级冲突裁决（`[SPEC_CODE_MISMATCH]`、`[DOC_DRIFT_WARNING]`、`[LEGACY_CODE_INFERRED]`）及四步生成 SOP。
- **TW-02 沙盒玩家 `PlayerSaveCoordinator` 虚拟确认、零写库与 `deletePlayer` 释放单元测试（依据：`BR-02`, `EX-02`, `AC-02`）**：
  - 在 `ModuleAcceptancePlatformTest` 中验证：沙盒玩家（`playerId = 900_000_000_015L`）连续执行 50 次 `beginMutation` 与 `submit` 后，底层 `Writer` 调用计数为 `0`、`status.observedDirty() == false`、`status.writeProtected() == false`、`PlayerManager.getInstance().deletePlayer(sandboxPlayer) != null`；同时验证常规玩家（`playerId = 10001L`）在 `PlayerSaveCoordinator` 中的脏状态跟踪与 `Writer` 投递行为 100% 保持不变（表征回归）。
- **TW-03 四态归因、连续 3 次夹具失败熔断与 `CostProvisioner` / `ConditionSatisfier` 单元测试（依据：`BR-03`, `EX-03`, `EX-04`, `AC-03`）**：
  - 在 `ModuleAcceptancePlatformTest` 中构造受控测试套件，分别注入：① 造数抛异常 $\to$ 断言归因为 `PROVISION_FAILED`；② 自检未通过 $\to$ 断言归因为 `FIXTURE_DEFECT` 且连续 3 次后触发 `circuitBroken == true` 熔断；③ 业务协议返回错误码或抛 NPE $\to$ 断言归因为 `SUT_FAILURE` 且下一条用例状态不受污染；④ 协议返回成功但资源流水不守恒 $\to$ 断言归因为 `ASSERTION_FAILED`。
- **TW-04 `ItemModuleAcceptanceSuite`（`0x0b`）与 `ShopModuleAcceptanceSuite`（`0x15`）双轨实测与单条重试验证（依据：`BR-04`, `BR-07`, `AC-04`）**：
  - 在 `ModuleAcceptancePlatformTest` 中初始化配置管理器（`ManagerHelper.init()`），调用 `ModuleAcceptanceEngine.getInstance().runSuite(0x0b, ...)` 与 `runSuite(0x15, ...)`：
    - 验证 `CONTRACT` 模式下所有契约用例（正向购买/使用、余额不足拦截、限购上限拦截、重复购买拦截等）全部 `PASSED`；
    - 验证 `MATRIX_SCAN` 模式下遍历正式配表（`ItemManager`、`ShopItemManager` 等），`provisionFailures == 0`、`fixtureDefects == 0`、`branchCoverage` 非空，且传入单个 `caseId` 时仅精准重跑该单条用例（`totalCases == 1`）。
- **TW-05 `GmWebConsoleServer` 验收 HTTP 路由、生产态硬阻断与工作台目录回归验证（依据：`BR-05`, `EX-01`, `EX-05`, `AC-05`）**：
  - 在 `ModuleAcceptancePlatformTest` 中启动 `GmWebConsoleServer`（动态端口 `0`）：
    - 验证 `GET /gm-console/api/workbench/modules` 既有字段完整保留且 `0x0b`、`0x15` 模块携带 `acceptanceSuite.available == true`；
    - 验证 `GET /gm-console/api/workbench/acceptance/suites` 与 `POST /gm-console/api/workbench/acceptance/run` 在非生产模式下正常返回验收报告，对未知 `moduleId` 返回 `request_parameter_error`；
    - 验证切换至 `RunMode.PRODUCTION` 时，`ModuleAcceptanceEngine#runSuite` 与上述 HTTP 路由均立即拒绝并返回 `ErrorMsgEnum.production_gm_not_allow`（错误码 `24`）。

---

## 三、 旧行为保护与 8 维生命周期差分矩阵（`04_change_impact.json` 对齐）

| 生命周期切面 | 状态 | 定位证据与保护结论 |
|---|---|---|
| `INIT` | `TOUCHED` | `ModuleAcceptanceEngine` 注册内置 `ItemModuleAcceptanceSuite` 与 `ShopModuleAcceptanceSuite`；`SandboxExecutionGuard` 按需初始化 `playerId >= 900_000_000_000L` 的沙盒玩家、默认 `Account` 与 `VirtualGameClient`。 |
| `QUERY` | `TOUCHED` | `FeatureWorkbenchService#buildCatalog` 增量附加 `acceptanceSuite` 字段（既有字段 `IDENTICAL_TO_LEGACY`）；`GmWebConsoleServer` 新增 `GET /gm-console/api/workbench/acceptance/suites`。 |
| `VALIDATE` | `TOUCHED` | `ModuleAcceptanceEngine` 与 HTTP 路由强制校验 `!RunMode.PRODUCTION`、沙盒号段隔离、`PRE_CHECK` 夹具自检与连续 3 次夹具失败熔断；`PlayerHelper#checkCondition` 仅对显式开启条件破障的沙盒玩家放行，常规玩家 100% 不变。 |
| `MUTATE` | `TOUCHED` | `InProcessAcceptanceKit#invokeProto` 复用 `ProtocolSimulationService` 在沙盒玩家队列内分发业务协议；`CostProvisioner` 与 `ConditionSatisfier` 仅修改沙盒玩家内存状态。 |
| `PERSIST` | `TOUCHED` | `PlayerSaveCoordinator` 对 `playerId >= 900_000_000_000L` 执行内存虚拟确认（零 DB/Redis 写入），常规玩家（`playerId < 900_000_000_000L`）持久化链路 100% `IDENTICAL_TO_LEGACY`；`DAO`、`PushService`、`RankService` 对沙盒作用域静默旁路。 |
| `RESET` | `TOUCHED` | `SandboxResetter#resetModules` 调用 `BasePlayerModule#resetForTest` 在单用例 `TEARDOWN` 阶段毫秒级复位模块状态，并清理临时公会上下文与可控随机源。 |
| `SERIALIZE` | `TOUCHED` | `ModuleAcceptanceReport#toMap` 与 `AcceptanceCaseResult#toMap` 输出结构化 JSON 报告（所有集合字段均使用 `List<Map<String, Object>>` 结构，不暴露未定义裸 Map）。 |
| `COMPENSATE` | `TOUCHED` | `AcceptanceContext` 微环 `finally` 块在单条配表抛出 `NullPointerException` / `LogicException` 时强制执行状态回滚、关闭 `RequestTraceService` 强制录制并恢复环境。 |

---

## 四、 面向后续接管实现模型的“保姆级”分步施工指南（Implementation Blueprint）

后续接管的高性价比模型在执行代码实现时，请严格按以下 **2 个高内聚 Task（共 4 个子步骤）** 顺序施工：

### Task 1：沙盒免落盘底座、验收引擎核心与两大标杆套件（后端 Java 实现 + 编译验证）

#### Step 1.1：最小化修改 5 个底层类挂载沙盒守卫
1. **`PlayerSaveCoordinator.java`**：
   - 添加常量与方法：
     ```java
     /** 自动化验收沙盒玩家起始号段；该号段仅驻留内存并在变更时即时虚拟确认，不写入持久化介质。 */
     public static final long SANDBOX_PLAYER_ID_MIN = 900_000_000_000L;

     /**
      * 判断指定玩家是否为自动化验收沙盒玩家
      *
      * @param playerId 玩家ID
      * @return true表示属于沙盒免落盘号段
      */
     public static boolean isSandboxPlayerId(long playerId) {
         return playerId >= SANDBOX_PLAYER_ID_MIN;
     }
     ```
   - 在 `Mutation#close()` 的 `lanes.computeIfPresent` 中：
     ```java
     if (!closed && lane.owner == owner && lane.mutations.remove(this)) {
         if (isSandboxPlayerId(id)) {
             lane.confirmedVersion = lane.version;
             lane.changes.clear();
             lane.dirtyAt = null;
             lane.snapshotAt = null;
             lane.protectedWrite = false;
             lane.warned = false;
         } else if (lane.sealedVersion >= version) {
             changed(lane, at);
         }
         closed = true;
     }
     ```
   - 在 `markDirty(long id, long changedAt)` 第一行加：`if (isSandboxPlayerId(id)) { return; }`
   - 在 `preparing(Object owner, long id)` 的 `lanes.compute` 中：若 `isSandboxPlayerId(id)` 为 `true`，将 `lane.confirmedVersion = lane.version; lane.changes.clear(); lane.dirtyAt = null;`，返回 `new Capture(lane.version, now())`。
   - 在 `submit(Object owner, PlayerData data, boolean insert, Capture capture)` 的开头（`long generation = generations.incrementAndGet();` 之后）：
     ```java
     if (isSandboxPlayerId(id)) {
         AtomicReference<Receipt> sandboxReceipt = new AtomicReference<>();
         AtomicReference<SaveFailure> sandboxRejected = new AtomicReference<>();
         lanes.compute(id, (key, lane) -> {
             if (lane == null) { lane = new Lane(); lane.owner = owner; }
             if (lane.owner != owner) {
                 sandboxRejected.set(new SaveFailure("OWNER_CHANGED", id, generation, null));
                 return lane;
             }
             long nowMs = now();
             Receipt r = new Receipt(id, generation, capture == null ? nowMs : capture.at(), nowMs);
             lane.confirmed = r;
             lane.confirmedVersion = lane.version;
             lane.changes.clear();
             lane.dirtyAt = null;
             lane.snapshotAt = null;
             lane.protectedWrite = false;
             lane.warned = false;
             sandboxReceipt.set(r);
             return lane;
         });
         if (sandboxRejected.get() != null) {
             return new Submission(generation, Future.failedFuture(sandboxRejected.get()));
         }
         return new Submission(generation, Future.succeededFuture(sandboxReceipt.get()));
     }
     ```
2. **`DAO.java`**：
   - 在 `executeDbTaskList(List<DbTask> tasks)` 第一行：
     ```java
     if (cn.game.games.net.game.gm.acceptance.SandboxExecutionGuard.isSandboxThreadMuted()) {
         return Future.succeededFuture(java.util.Collections.emptyList());
     }
     ```
   - 在 `execute(Class<?> mapperClass, String method, Object... args)` 第一行：
     ```java
     if (cn.game.games.net.game.gm.acceptance.SandboxExecutionGuard.shouldBypassDaoMethod(method)) {
         return Future.succeededFuture(null);
     }
     ```
3. **`PushService.java`**：
   - 在两个 `pushMessage` 方法第一行：
     ```java
     if (cn.game.games.net.game.gm.acceptance.SandboxExecutionGuard.isSandboxThreadMuted() || messageQueue == null) {
         return;
     }
     ```
4. **`RankService.java`**：
   - 在 `setScore` 第一行：`if (cn.game.games.net.game.helper.PlayerSaveCoordinator.isSandboxPlayerId(playerId) || cn.game.games.net.game.gm.acceptance.SandboxExecutionGuard.isSandboxThreadMuted()) { return; }`
   - 在 `setScoreAsyncInternal` 第一行：`if (cn.game.games.net.game.helper.PlayerSaveCoordinator.isSandboxPlayerId(playerId) || cn.game.games.net.game.gm.acceptance.SandboxExecutionGuard.isSandboxThreadMuted()) { return CompletableFuture.completedFuture(true); }`
   - 在 `updateScore` 第一行：`if (cn.game.games.net.game.helper.PlayerSaveCoordinator.isSandboxPlayerId(playerId) || cn.game.games.net.game.gm.acceptance.SandboxExecutionGuard.isSandboxThreadMuted()) { return 0.0; }`
   - 在 `updateScoreAsync` 第一行：`if (cn.game.games.net.game.helper.PlayerSaveCoordinator.isSandboxPlayerId(playerId) || cn.game.games.net.game.gm.acceptance.SandboxExecutionGuard.isSandboxThreadMuted()) { return CompletableFuture.completedFuture(0.0); }`
5. **`PlayerHelper.java`**：
   - 在 `checkCondition(Player player, int condition)`（L1224）第一行：
     ```java
     if (condition == 0) {
         return true;
     }
     if (player != null && cn.game.games.net.game.gm.acceptance.SandboxExecutionGuard.isConditionBypassEnabled(player.getPlayerId())) {
         return true;
     }
     ```

#### Step 1.2：实现 `cn.game.games.net.game.gm.acceptance` 核心类
- 严格遵循 `coding-style.md`（全中文注释、禁止静态导入 `import static`、禁用 `System.currentTimeMillis()` 统一用 `DateUtil.currentTimeMillis()`、禁用 `System.out.println` 统一用 `Logger`、所有 `catch` 块至少记录 `log.warn` 并传递异常对象 `t`）。
- 重点注意 `InProcessAcceptanceKit#invokeProto`：
  - 当 `ModuleAcceptanceEngine` 在调用 `ProtocolSimulationService.getInstance().invoke(req)` 时，注意如果当前线程尚未在玩家邮箱内，`ProtocolSimulationService#invoke` 会自动通过 `processor.process(playerId, ...)` 投递；若 `ServerContext.getInstance().getProcessor()` 在纯单测环境中为 `null`，`InProcessAcceptanceKit` 应提供一个内联的同步 `Processor` 替身（`new InlineSandboxProcessor()` 实现 `cn.game.core.net.process.Processor` 接口，直接同步执行 `callable.call()` / `runnable.run()`）传给 `new ProtocolSimulationService(inlineProcessor, ...)`，这样**无论是在完整运行态 `GameServer` 还是在无 Vert.x/无 Spring 的纯 JUnit 单测中，`InProcessAcceptanceKit#invokeProto` 都能 100% 跑通！**

#### Step 1.3：实现 `ItemModuleAcceptanceSuite` 与 `ShopModuleAcceptanceSuite`
- 严格按 `DC-07` 与 `DC-08` 编写。
- 在 `ShopModuleAcceptanceSuite` 中，注意有些测试环境未开启 `ShopHandler` 全部外部依赖时，通过 `Dispatcher` 注册 `ItemHandler` 与 `ShopHandler`（若 `ProtoCatalogService.collectRegisteredHandlerCmds()` 为空，可在 `InProcessAcceptanceKit` 内对目标模块的 `GameBaseHandler` 调用 `inititialize()` 进行兜底注册），保证单测环境下同样能完整分发 `0x0b` 与 `0x15` 的所有协议。

### Task 2：GM Web 工作台路由、前端看板与 `ModuleAcceptancePlatformTest` 全量验证

#### Step 2.1：扩展 `FeatureWorkbenchService`、`GmWebConsoleServer` 与 `workbench.js`
- 按 `DC-09` 与 `DC-10` 扩展。

#### Step 2.2：编写并运行 `ModuleAcceptancePlatformTest`
- 覆盖 `TW-01` ~ `TW-05` 全部断言点，通过 `Task Run` 执行编译与测试。
