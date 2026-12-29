# 技术设计契约：`ZeroBugEngineKit`（第七章 Wave 1 / S2：模块内生不变量、S8 轻量 SPI 预留与客户端三态视图全等预言机）

> **依据需求**：[01_server_rules.md](01_server_rules.md)（参考草稿：[00_brainstorm_scratchpad.md](00_brainstorm_scratchpad.md)、跨轨真源：`doc/03_第七章双轨并行与SPI握手约定.md`）。  
> **调用模式**：`NEW`（平台底座增强与既有 `ShopModule` 非行为性不变量接入；不新增业务类型/枚举/协议分支，不涉及 `04_change_impact.json` 遗留类型扩展矩阵）。  
> **轨道与执行档位**：工作区 B（Java 引擎轨），**T3** 完整流程；独占写入 `server.git` 与 `.ai-specs/features/ZeroBugEngineKit/`，严禁修改 `.ai-workspace/`、`.ai-sop/`、`.ai-stack/`、`protocol/`；不新增任何第三方 Maven 依赖。  
> **非目标**：不修改 `ShopModule#buildPlayerAllInfo` 既有合并游戏历史展示逻辑（不补写 `addShopGroupItems`）；不修改 `ShopHandler` 业务流程与扣费/发奖语义；不修改 `GameBaseHandler#dispatch` 主流程；不修改 `arch-guard-baseline.json`；不实现 S5 `ProtocolExploitFuzzer`、S6 `SwarmConfigMutator`/穷举故障循环、S7 驱逐在途对撞/历史存档兼容语料库（仅在 `spi` 包预留 `PersistenceAndFaultSpi` 与 `SwarmConfigSpi` 接口）；不把 `ClientViewOraclePlatformTest` 写入 `.ai-workspace/context/test-suites/arch-guard.json` 或 `run-arch-guard.ps1`（留待 Wave 1 合流由工作区 A 挂载）。

---

## 一、 人工把关核心：可执行结构化契约三表（Executable Contract Tables）

> **纯底座说明**：本功能无独立前端业务测试页与独立业务模块开发，按 `design-contract-starter.md` 省略 `acceptance-target` 与 `mutation-target` 元数据块，不保留任何占位符；表 3 按跨轨握手文档 2.2 节强制包含非空的 **`客户端同步契约`** 列。

### 表 1：状态机转换矩阵（State Transition Matrix, `STM-*`）

| 编号 (`STM-*`) | 当前状态 | 触发协议 / 系统事件 | 前置条件与参数约束 | 目标状态 | 预期回包 / 错误码 / 异常 (`ErrorMsgEnum` / `ArchitectureInvariantError`) | 关联条款 (`BR`/`EX`) |
|---|---|---|---|---|---|---|
| `STM-01` | 非生产态（`TEST` / `CHECK` / `DEV`），存在已初始化 `BasePlayerModule` | `RequestInvariantAuditor#endRequestAndVerify(session, null)` | `thrown == null && session.lastErrorCode == 0`，前置奖励守恒与双域持久化校验通过，全部已初始化模块满足 `checkModuleInvariants()` | 会话 `closed = true`，`ACTIVE_SESSION` 清理完毕，状态无脏改 | 正常返回，零异常、零告警 | `BR-01`, `EX-03` |
| `STM-02` | 非生产态（`FAIL_FAST`），某已初始化模块状态违背不变量 | `RequestInvariantAuditor#endRequestAndVerify(session, null)` | `thrown == null && session.lastErrorCode == 0`，前置守恒校验通过，某模块 `checkModuleInvariants()` 抛出断言错误或运行期异常 | 会话 `closed = true`、`ACTIVE_SESSION` 清理完毕；违背原样阻断请求 | 抛出 `ArchitectureInvariantError`（自定义原错保留；非 `ArchitectureInvariantError` 统一封装为 `MODULE_INVARIANT_VIOLATION`） | `BR-01`, `EX-02` |
| `STM-03` | 非生产态 `DEV`（默认 `WARN_ONLY`），一个或多个已初始化模块违背不变量 | `RequestInvariantAuditor#endRequestAndVerify(session, null)` 或 `PlayerDataSnapshot#capture(player)` | 解析模式为 `WARN_ONLY`（未通过系统属性升为 `FAIL_FAST`） | 遍历全部已初始化模块逐一核验不提前中断；不中断当前请求/保存，按 `invariantCode:msgId\|trigger` 分桶限频输出 `ERROR` 日志（含自定义 `ArchitectureInvariantError`） | 无异常抛出，保留完整异常对象与 `playerId` 日志上下文 | `BR-01`, `EX-02` |
| `STM-04` | 非生产态（`TEST` / `CHECK` / `FAIL_FAST`），某已初始化模块违背不变量 | `PlayerDataSnapshot#capture(player)` | 即将执行 `CborSnappyUtil.compress(player.getModules())` | 序列化前中断，`source.setModules(null)` 不执行，损坏快照不生成 | 抛出 `ArchitectureInvariantError("MODULE_INVARIANT_VIOLATION", playerId, ...)` | `BR-01`, `EX-02` |
| `STM-05` | 非生产态，某模块违背不变量或测试显式断言 | `ProtocolAndViewSpi#assertEntityInvariants(entityId)` | `RunMode != PRODUCTION && RunMode != PRESSURE` 且实体存在 | 实体邮箱作用域内强制按 `FAIL_FAST` 执行全量已初始化模块自检 | 抛出 `ArchitectureInvariantError("MODULE_INVARIANT_VIOLATION", entityId, ...)` | `BR-01`, `BR-02`, `EX-02` |
| `STM-06` | `RunMode.PRODUCTION` / `RunMode.PRESSURE` / `runMode == null` | `RequestInvariantAuditor#endRequestAndVerify` 或 `PlayerDataSnapshot#capture` | 生产/压测/未初始化运行模式 | 物理短路，**零次**遍历模块且**零次**调用 `checkModuleInvariants()` | 零异常、零新增开销 | `EX-01` |
| `STM-07` | `RunMode.PRODUCTION` / `RunMode.PRESSURE` / `runMode == null` | `cn.game.games.core.guard.host.*` 任意公开入口 | Fail-Closed 前置校验命中禁止模式 | 拒绝进入适配逻辑，零副作用 | 抛出 `IllegalStateException("HOST_GUARD_MODE_FORBIDDEN: ...")` | `EX-01` |
| `STM-08` | 非生产态，业务请求返回非零错误码或抛出 `LogicException` | `RequestInvariantAuditor#endRequestAndVerify(session, thrown)` | `thrown != null \|\| session.lastErrorCode != 0` | 仅执行既有的半截发奖与出站奖励上限校验，不触发无关模块 `checkModuleInvariants()` | 保留原业务错误码或既有半截事务守卫错误 | `EX-03` |
| `STM-09` | 商店 `0x15` 初始干净沙盒态（显式触发 `FuncOpen(Shop)`/`FuncOpen(Passport)`/`LoginFinish` 或 `SandboxResetter.resetModules(player, "shop")` 后），已同步唯一虚拟时钟锚点 `View A` | 连续发送 `ShopItemBuyRequest_15000003` → `ShopHeishiRefreshRequest_15000005` → `ShopBoxOpenRequest_15000040(watchAds=true)` → `ShopFundPassRewardRequest_15000032`（存在可领档位时）→ `NewDay` 跨自然日重置 | 配置动态选取有效条目（资源付费商品满足 `PurchaseParameter.length >= 3 && PurchaseParameter[0] == 1 && PurchaseParameter[2] > 0`），货币置于正 `int` 范围内，功能已开启；跨天按推进秒数 `Δt` 折算 `nextFreeOpenBoxTime` 并同步 `CurrencyModule` 日切清零项 | 模拟客户端增量折叠 `View A` 同步推进，内存与 CBOR 冷重载实例均保持一致 | 各业务回包 `errorCode = 0`；`verifyTriStateEquivalence()` 通过（`View A == View B == View C`）且 `ShopModule#checkModuleInvariants()` 零违背 | `BR-03`, `BR-04` |
| `STM-10` | 商店 `0x15` 已执行购买扣费但 `GoodsUpdatePush_55003501` 被丢弃 | `ClientViewEquivalenceOracle#verifyTriStateEquivalence()` | 服务端内存与冷重载已真实扣费，`View A` 缺失扣费更新 | `View A != View B`，且 `View B == View C` | 抛出 `ArchitectureInvariantError("CLIENT_VIEW_TRI_STATE_MISMATCH", ...)`，诊断含 `VIEW_A_VS_B_MISMATCH` 且不含 `VIEW_B_VS_C_MISMATCH` | `BR-03`, `BR-04` |
| `STM-11` | 商店 `0x15` 变更后重登 `PlayerAllInfo` 构造漏填 `heishiFreshTimes` / `fundPass` / `nextFreeOpenBoxTime` | `ClientViewEquivalenceOracle#verifyTriStateEquivalence()` | `View A` 含完整折叠值，重登与冷重载经缺陷 `allInfoBuilder` 遗漏字段 | `View A != View B`，且 `View B == View C` | 抛出 `ArchitectureInvariantError("CLIENT_VIEW_TRI_STATE_MISMATCH", ...)`，诊断含 `VIEW_A_VS_B_MISMATCH` 与缺失字段路径 | `BR-03`, `BR-04` |
| `STM-12` | 商店 `0x15` 变更后冷重载路径丢失字段（模拟 `transient` 漏存） | `ClientViewEquivalenceOracle#verifyTriStateEquivalence()` | `View A == View B`（内存重登正常），CBOR 冷重载新实例（`reloaded != oldPlayer`）丢失字段 | `View A == View B && View B != View C` | 抛出 `ArchitectureInvariantError("CLIENT_VIEW_TRI_STATE_MISMATCH", ...)`，诊断含 `VIEW_B_VS_C_MISMATCH` 且不含 `VIEW_A_VS_B_MISMATCH` | `BR-03`, `BR-04` |

### 表 2：全局业务守恒不变量清单（Global Conservation Invariants, `INV-*`）

| 不变量 ID (`INV-*`) | 守恒域（资产/计数/状态/包隔离） | 数学恒等式 / 永真谓词 | 观测与断言入口（Protocol / WhiteBox / ColdReload） | 违背判定级别 |
|---|---|---|---|---|
| `INV-01` | `BasePlayerModule` 存档结构兼容域 | `BasePlayerModule` 新增字段数 `== 0`；全部 59 个既有模块默认空实现无副作用，CBOR+Snappy 二进制存档格式 100% 不变 | `BasePlayerModule` 字节码/源码审查 + `CborSnappyUtil.compress`/`decompress` + `state-integrity` | `FATAL` |
| `INV-02` | 模块内生不变量异常穿透与标准化域 | 若 `module.checkModuleInvariants()` 抛出 `t`：当 `ArchitectureInvariantError.findInChain(t) != null` 时原错穿透不二次包装；当 `t` 为非 `VirtualMachineError` 的其他 `AssertionError` / `RuntimeException` 时，封装为 `ArchitectureInvariantError("MODULE_INVARIANT_VIOLATION", playerId, summary, t)`；严禁被静默吞没或降级为业务错误码 | `RequestInvariantAuditor#verifyModuleInvariants`、`PlayerDataSnapshot#capture`、`ProtocolAndViewSpi#assertEntityInvariants` | `FATAL` |
| `INV-03` | 商店模块 `ShopModule` 四项内生不变量 | 对已初始化 `ShopModule` 恒成立：① `∀(shopId, shopItem) ∈ shopItemsMap: shopItem != null ∧ shopItem.itemBuyTimes >= 0 ∧ (config(itemId) != null ∧ config.ShopItemQuota > 0 ⇒ shopItem.itemBuyTimes <= config.ShopItemQuota)`；② `freeOpenBoxCount >= 0 ∧ (GlobalConst.BoxAdvertNum > 0 ⇒ freeOpenBoxCount <= GlobalConst.BoxAdvertNum) ∧ lastFreeOpenBoxTime >= 0`；③ `∀(shopId, times) ∈ heishiRefreshTimesMap: times != null ∧ times >= 0`；④ `∀(passId, list) ∈ fundPassRewardsMap: list != null ∧ ∀id ∈ list: id != null ∧ |set(list)| == |list|` | `ShopModule#checkModuleInvariants()`（由三大触发点统一驱动） | `FATAL` |
| `INV-04` | 生产/压测零开销与薄适配 Fail-Closed 域 | 当 `runMode ∈ {PRODUCTION, PRESSURE, null}` 时：`checkModuleInvariants()` 被 `RequestInvariantAuditor` 与 `PlayerDataSnapshot#capture` 调用次数 `== 0`；`cn.game.games.core.guard.host.*` 任意入口调用 100% 抛出 `IllegalStateException` | `ClientViewOraclePlatformTest#testProductionAndPressureShortCircuitAndHostFailClosed`（计数探针模块） | `FATAL` |
| `INV-05` | S8 SPI 与通用视图预言机零业务耦合域 | `cn.game.games.core.guard.spi.*` 与 `cn.game.games.core.guard.view.*`（排除测试入口 `ClientViewOraclePlatformTest.java`）中：引用 `cn.game.games.*`（除 `spi`/`view` 自身）、`cn.game.protocol.*`、`cn.game.util.*`、`org.slf4j.*` 的 `import` 及非注释/非 `package` 代码中的全限定名前缀内联引用数量 `== 0`，且 `import static` 数量 `== 0` | `ClientViewOraclePlatformTest#testSpiAndViewPackageZeroBusinessCoupling` 源码静态扫描（兼容仓库根与 `game/` 子模块双路径）+ 反射签名校验 | `FATAL` |
| `INV-06` | 客户端三态视图全等与诊断精度域 | 每次校验时刻恒成立 `View A == View B == View C`；一旦违背必抛 `ArchitectureInvariantError("CLIENT_VIEW_TRI_STATE_MISMATCH", entityId, diffSummary)`，且 `A != B && B == C ⇒ 含 VIEW_A_VS_B_MISMATCH`，`A == B && B != C ⇒ 含 VIEW_B_VS_C_MISMATCH`，`A != B && B != C ⇒ 同时含两标记` | `ClientViewEquivalenceOracle#verifyTriStateEquivalence` | `FATAL` |
| `INV-07` | 冷重载真实例隔离与零状态残留域 | `coldReloadAndCaptureFullView` 必经 `CborSnappyUtil.compress` → `decompress` 且返回的新玩家实例严格满足 `reloaded != oldPlayer`；测试退出 `finally` 无条件恢复 `DateUtil` 偏移、`Rnd` 随机状态、`RunMode`、系统属性与沙盒玩家资源 | `PlayerStatefulContext#flushAndColdReload` + `ClientViewOraclePlatformTest` `@AfterEach` / `try-with-resources` | `FATAL` |
| `INV-08` | 既有门禁与业务兼容性域 | 存量 `arch-guard`、`stateful-pbt`、`state-integrity`、`module-acceptance-platform` 零新增失败，`arch-guard-baseline.json` 零扩容 | Maven 编译与四大存量验证 Profile 回归 | `FATAL` |

### 表 3：持久化与故障恢复语义声明表（Persistence & Failure Semantics, `PFS-*`）

| 编号 (`PFS-*`) | 持久化单元 / 模块类 | 存储模式（`BasePlayerModule` 定时快照 / `DbEntity` 独立表 / 跨服 Redis+DB） | 跨天口径（`00:00` 自然日 `NewDay` / `05:00` 业务日 `NewDay5` / 无） | 查询懒重置落库闭环 | 超时 / 崩溃窗口语义（幂等重放 / 挂起止损待核对 / 快照回滚） | 客户端同步契约 | 冷重载验证方式 |
|---|---|---|---|---|---|---|---|
| `PFS-01` | `BasePlayerModule`（基类钩子） | 无新增持久字段（维持各子类既有 `BasePlayerModule` 主表 CBOR+Snappy 或独立表存储模式） | 无 | 无查询副作用（仅提供默认空方法 `checkModuleInvariants()`） | `PlayerDataSnapshot#capture` 在非生产态序列化前阻断违背不变量的损坏快照，保留线上内存态不提前清 `source.setModules(null)` | `无前端视图` | `CborSnappyUtil.compress` → `decompress` 验证既有存档二进制结构零变更 |
| `PFS-02` | `ShopModule`（商店模块 `0x15` 标杆校准） | `BasePlayerModule` 主表 CBOR+Snappy 定时全量快照（`shopItemsMap`、`fundPassRewardsMap`、`heishiRefreshTimesMap`、`lastFreeOpenBoxTime`、`freeOpenBoxCount` 均非 `transient`；`ShopItemMapper` 当前未启用） | `00:00` 自然日（`EventTypeEnum.NewDay` 重置 `freeOpenBoxCount`、清空 `heishiRefreshTimesMap`、按 `RefreshType=1` 刷新商店/限购次数；另响应 `NewWeek` / `NewMonth`） | `ShopItemListRequest_15000001` 为纯只读查询无懒重置副作用；`buildPlayerAllInfo` 实时计算 `nextFreeOpenBoxTime` 剩余秒数不写状态 | 单玩家邮箱内原子内存推进；未落盘前崩溃随上一完整快照整体回滚；本次仅接入只读自检不改变写链路与支付幂等 | `PlayerAllInfo全量`（`fundPass` / `heishiFreshTimes` / `nextFreeOpenBoxTime`；资产与道具由 `CurrencyModule.assets` / `ItemModule.items` 全量下发）+ `按需Response`（`ShopItemListResponse_15000002`、`ShopHeishiRefreshResponse_15000006`、`ShopItemBuyResponse_15000004.rewards`、`ShopBoxOpenResponse_15000041.rewards`、`ShopFundPassRewardResponse_15000033.rewards`）+ `主动*Push`（扣费 `GoodsUpdatePush_55003501`[数量归 `0` 时 `items` 移除键、`assets` 保留 `0L`]、实际入账奖励 `RewardPush_55000501`、仅展示不入账 `RewardShowPush_55002501`、经验覆盖 `PlayerExpLevelPush_01100050`） | `PlayerStatefulContext#flushAndColdReload()` 经 `CborSnappyUtil.compress` → `decompress` 重建新 `Player` 实例（`reloaded != old`）并重采 `View C` |
| `PFS-03` | `RequestInvariantAuditor` / `PlayerDataSnapshot` / `spi` / `view` / `host` | 纯内存运行态守卫与 `src/test` 测试引擎组件，零数据库表、零持久字段 | 无（测试层 `HostClockAndRngAdapter` 仅在非生产态操纵 `DateUtil` 偏移或固定时钟并在 `finally` 还原） | 无 | 守卫异常穿透不降级；`RequestInvariantAuditor` 在 `finally` 无条件释放 `ACTIVE_SESSION`；测试层 `try-with-resources` 无条件释放沙盒玩家、虚拟时钟与可控随机源 | `无前端视图`（`ProtocolAndViewSpi` 直接解析原始 Protobuf 字节流为 `Message`） | 无需独立落库；`HostProtocolAndViewAdapter#coldReloadAndCaptureFullView` 复用 `PFS-02` 真实 CBOR 冷重载路径 |

---

## 二、 详细架构设计与模块落点

### 2.1 `BasePlayerModule#checkModuleInvariants()` 与双框架自动触发点

1. **基类默认空钩子（`game/src/main/java/cn/game/games/core/BasePlayerModule.java`）**：
   - 新增方法（不添加任何实例字段或静态可变字段）：
     ```java
     /**
      * 模块内生业务不变量只读自检钩子，默认空实现以确保全部存量模块与存档格式零破坏兼容。
      * 仅在非生产、非压测模式下由运行时审计器、保存快照及测试 SPI 在受控作用域内触发；
      * 实现方不得在此方法内修改任何业务状态、触发发奖/扣费或执行 IO 操作。
      * 违背不变量时应抛出 {@link cn.game.core.guard.ArchitectureInvariantError}（不变量码推荐使用
      * {@code MODULE_INVARIANT_VIOLATION}），其他断言或运行期异常将由框架统一标准化封装。
      */
     public void checkModuleInvariants() {
     }
     ```
2. **单一口径校验入口（`game/src/main/java/cn/game/games/core/guard/RequestInvariantAuditor.java`）**：
   - 新增标准不变量码常量：
     ```java
     /** 模块内生不变量自检违背不变量码 */
     public static final String CODE_MODULE_INVARIANT_VIOLATION = "MODULE_INVARIANT_VIOLATION";
     ```
   - 新增两个公开静态方法（供 `endRequestAndVerify`、`PlayerDataSnapshot#capture` 与 `HostProtocolAndViewAdapter#assertEntityInvariants` 共享单一口径，杜绝逻辑漂移）：
     - `public static void verifyModuleInvariants(Player player, String triggerSource)`：按 `GuardEnforcementMode.resolveRequestMode(ServerContext.getInstance().getRunMode())` 解析强度后委托四参重载（`msgId = 0`）。
     - `public static void verifyModuleInvariants(Player player, GuardEnforcementMode enforcementMode, String triggerSource, int msgId)`：
       1. **首行绝对短路（EX-01）**：读取 `RunMode runMode = ServerContext.getInstance().getRunMode();` 若 `runMode == null || runMode.isProduction() || runMode.isPressure() || enforcementMode == null || enforcementMode == GuardEnforcementMode.DISABLED || player == null`，立即返回，零模块遍历、零分配。
       2. 取 `Map<String, BasePlayerModule> modules = player.getModules();` 若为空立即返回。
       3. 在 `MailboxExecutionScope.runWithExemption(ExemptionReason.GM_AND_INSPECT, () -> { ... })` 内遍历全部模块：
          - 局部原因（Local Why）：使用 `GM_AND_INSPECT` 只读豁免确保 `checkModuleInvariants()` 读取字段时不会因外层 `SAVE_SNAPSHOT` 或测试入口误报 `MAILBOX_READ_VIOLATION`；同时 `ModuleFieldAccessGuard#beforeWrite` 不豁免 `GM_AND_INSPECT`，仍可在非邮箱路径拦截意外写操作。
          - 仅对 `module != null && module.isInitializedForGuard()` 的模块调用 `module.checkModuleInvariants()`（保护未调用 `initDefault` 的存量桩模块，如 `PaymentCapacityMonitorTest.FixturePlayer` 与 `PaymentCapacityReviewFixTest.FixturePlayer`）。
       4. **异常标准化与穿透（EX-02）**：
          - 若抛出 `VirtualMachineError` 直接原样重抛，不包装 JVM 致命错误；
          - 调用 `ArchitectureInvariantError existing = ArchitectureInvariantError.findInChain(t);`：
            - 若 `existing != null`：保留原错（含自定义 `invariantCode`、原上下文与原因链），交给 `handleModuleInvariantViolation(...)`；
            - 若 `existing == null`：构建 `ArchitectureInvariantError(CODE_MODULE_INVARIANT_VIOLATION, playerId, summary, t)`（`summary` 含 `trigger`、`module`、`msg`、`cause` 类型与消息），交给 `handleModuleInvariantViolation(...)`。
       5. **`handleModuleInvariantViolation` 分模式裁决**：
          - `FAIL_FAST`：先调用 `log.error("[ARCHITECTURE_INVARIANT_VIOLATION] code={}, playerId={}, trigger={}, module={}, context={}", error.getInvariantCode(), playerId, triggerSource, module.getClass().getSimpleName(), error.getContextSummary(), error)` 留痕，再直接 `throw error;`；
          - `WARN_ONLY`（`DEV` 默认）：对**全部**违背模块（包括抛出自定义 `ArchitectureInvariantError` 的模块）逐一复用 `DEV_LOG_BUCKETS`、`DEV_LOG_INTERVAL_NANOS`、`MAX_DEV_LOG_BUCKETS` 与 `DEV_LOG_OVERFLOW_BUCKET`（提取共用私有方法 `logRateLimitedDevViolation(String bucketKey, String invariantCode, long playerId, String summary, Throwable error)`，桶键为 `error.getInvariantCode() + ":" + (msgId != 0 ? HexUtil.toHexString(msgId) : triggerSource)`），输出 `log.error(..., error)`，**不提前中断循环、不中断当前请求或保存**。
       6. **重入与锁序契约**：`checkModuleInvariants()` 仅允许执行本模块内存字段只读断言，**严禁**在其中派发异步任务或跨线程等待当前 `RequestAuditSession` 锁，以防在 `endRequestAndVerify` 持 `synchronized (session)` 期间引发死锁。
   - **触发点 A — `RequestInvariantAuditor#endRequestAndVerify(RequestAuditSession session, Throwable thrown)`**：
     - 保持 `thrown != null || session.lastErrorCode != 0` 分支不变（失败请求提前返回，不触发模块不变量自检，符合 EX-03）。
     - 在 `verifyRewardConservation(session)` 与 `verifyDualDomainPersistence(session)` **之后**调用：
       `verifyModuleInvariants(session.player, session.enforcementMode, "REQUEST_END", session.msgId);`
     - 局部原因（Local Why）：后置于双域持久化检查确保 `RuntimeArchitectureGuardTest` 场景 B（未进 `PlayerWriteGuard` 修改 `ShopModule#freeOpenBoxCount`）仍优先抛出 `PERSISTENCE_ROUNDTRIP_MISMATCH`，与存量测试 100% 零冲突；且一旦业务请求导致模块越界但通过了 CBOR 往返，必被 `verifyModuleInvariants` 拦截。
     - `GameBaseHandler#dispatch` 已有 `ArchitectureInvariantError` 优先重抛逻辑，无需改动 `GameBaseHandler.java`。
3. **触发点 B — `PlayerDataSnapshot#captureInternal(Player player)`（`game/src/main/java/cn/game/games/net/game/helper/PlayerDataSnapshot.java`）**：
   - 在执行 `CborSnappyUtil.compress(player.getModules())` **之前**追加非生产前置校验：
     ```java
     // 在序列化压缩之前拦截损坏的模块内存态，避免脏状态静默刷入快照且不提前释放 source.modules
     cn.game.core.base.RunMode runMode = cn.game.core.base.ServerContext.getInstance().getRunMode();
     if (runMode != null && !runMode.isProduction() && !runMode.isPressure()) {
         cn.game.games.core.guard.RequestInvariantAuditor.verifyModuleInvariants(
                 player,
                 cn.game.core.guard.GuardEnforcementMode.resolveRequestMode(runMode),
                 "PLAYER_DATA_SNAPSHOT",
                 0);
     }
     ```
   - `PRODUCTION` / `PRESSURE` / `runMode == null` 下零调用 `verifyModuleInvariants`、零调用 `resolveRequestMode`、零分配；`capture(Player)` 已将 `RuntimeException | Error` 原样重抛，不吞 `ArchitectureInvariantError`。
   - 位置说明：`source.beforeSave()` 之后、`CborSnappyUtil.compress(...)` 之前，既覆盖 `beforeSave()` 副作用，又确保违背时 `source.setModules(null)` 不执行。
4. **标杆业务模块接入 — `ShopModule#checkModuleInvariants()`（`game/src/main/java/cn/game/games/net/game/module/shop/ShopModule.java`）**：
   - 逐项只读校验（违背时统一经私有辅助方法 `failShopInvariant(String detail)` 抛出 `new ArchitectureInvariantError(RequestInvariantAuditor.CODE_MODULE_INVARIANT_VIOLATION, this.playerId, "ShopModule: " + detail)`）：
     1. **商品购买次数**：若 `shopItemsMap != null`，先取 `ShopItemManager shopItemManager = ShopItemManager.instance();`（允许 `shopItemManager == null` 时仅跳过配表上限校验，仍保留条目非空与购买次数非负校验）；遍历 `shopItemsMap.entries()`；条目值 `shopItem == null` 抛违背；`shopItem.getItemBuyTimes() < 0` 抛违背；当 `shopItemManager != null` 时查询 `ShopItemConfig config = shopItemManager.getNullable(shopItem.getItemId())`，若 `config != null && config.ShopItemQuota > 0 && shopItem.getItemBuyTimes() > config.ShopItemQuota` 抛违背（配表缺失时仅跳过上限核对，不跳过负数核对）。
     2. **每日免费看广告开箱与时间戳**：`freeOpenBoxCount < 0` 抛违背；`GlobalConst.BoxAdvertNum > 0 && freeOpenBoxCount > GlobalConst.BoxAdvertNum` 抛违背；`lastFreeOpenBoxTime < 0` 抛违背。
     3. **黑市刷新次数**：若 `heishiRefreshTimesMap != null && heishiRefreshTimesMap.getMap() != null`，遍历全部条目 `(shopId, times)`；`times == null || times < 0` 抛违背。
     4. **通行证已领奖励表**：若 `fundPassRewardsMap != null`，遍历全部条目 `(passId, rewardIds)`；`rewardIds == null` 抛违背；使用局部 `HashSet<Integer>` 检查每个 `rewardId` 非 `null` 且无重复已领 ID。
   - **与存量测试零冲突核对**：
     - `PaymentCapacityMonitorTest` / `PaymentCapacityReviewFixTest`：`FixturePlayer` 仅装配未初始化的 `PaymentCapacityProbeModule`，`isInitializedForGuard() == false`，零触及 `ShopModule`；
     - `RuntimeArchitectureGuardTest` 场景 B：将 `freeOpenBoxCount` 从 `0` 增至 `1`（满足 `0 <= 1 <= BoxAdvertNum`），且 `verifyModuleInvariants` 后置于 `verifyDualDomainPersistence`，仍按原断言抛出 `PERSISTENCE_ROUNDTRIP_MISMATCH`；
     - 其他 `stateful-pbt` / `state-integrity` / `module-acceptance-platform` 用例均在合法配置与业务推进下满足上述 4 项永真不变量（不涉及 `ShopModule` 的历史未初始化桩模块均被跳过）。

### 2.2 S8 轻量 SPI 边界（`game/src/test/java/cn/game/games/core/guard/spi/`）

严格逐字对齐 `doc/03_第七章双轨并行与SPI握手约定.md` 第三节签名（禁止 `import static`，禁止引用任何 `cn.game.games.*` 业务/Handler/配表包、`cn.game.protocol.*`、`cn.game.util.*` 及 `org.slf4j.*`；同时禁止在非注释/非 `package` 代码中以内联全限定名方式引用上述受禁前缀）：

- `ClockAndRngSpi`：`long nowMillis()`、`void advanceMillis(long deltaMillis)`、`void setFixedTimeMillis(long epochMillis)`、`void clearFixedTime()`、`void resetSeed(long seed)`。
- `ActorScopeSpi`：`<T> T callInEntityScope(long entityId, Callable<T> action) throws Exception`、`void evictEntity(long entityId)`。
- `ProtocolDispatchResult`（Java `record`）：`(int requestMsgId, int errorCode, Message response, List<Message> pushes)`；紧凑构造器在 `pushes != null` 时逐元素判空（发现 `null` 立即抛出 `IllegalArgumentException("ProtocolDispatchResult.pushes 不允许包含 null 元素")`），随后执行 `pushes = pushes == null ? List.of() : List.copyOf(pushes)`，确保不可变快照且失败信息明确。
- `ProtocolAndViewSpi<TView>`：`ProtocolDispatchResult sendProtocol(long entityId, int msgId, Message request)`、`List<ProtocolDispatchResult> sendProtocolConcurrent(long entityId, int msgId, Message request, int concurrency)`、`TView captureReloginFullView(long entityId)`、`TView coldReloadAndCaptureFullView(long entityId)`、`void assertEntityInvariants(long entityId)`。
- `PersistenceAndFaultSpi`（预留供 S6/S7）：`byte[] encodeSnapshot(long entityId)`、`void decodeAndVerifySnapshot(long entityId, byte[] rawBytes)`、`int recordFaultCutPoints(Runnable scenario)`、`void runWithFaultAt(int cutPointIndex, String faultKind, Runnable scenario)`。
- `SwarmConfigSpi`（预留供 S6）：`AutoCloseable applyMinimalLimits(long seed, Map<String, Integer> overrides)`。

> 包隔离铁律：`cn.game.games.core.guard.spi.*` 与 `cn.game.games.core.guard.view.*`（唯一例外为集成测试入口 `ClientViewOraclePlatformTest`）仅允许依赖 JDK 25 标准库、JUnit 5、Protobuf 标准 `Message`/`Descriptors`、`cn.game.core.guard.ArchitectureInvariantError` 及 `spi`/`view` 内部类型，严禁依赖 `org.slf4j.*`、`cn.game.protocol.*`、`cn.game.util.*` 或其他 `cn.game.games.*` 包。

### 2.3 通用客户端三态视图全等预言机（`game/src/test/java/cn/game/games/core/guard/view/`）

1. **`ClientViewFolder<TView>`**（`@FunctionalInterface`）：
   - `TView fold(TView currentView, int requestMsgId, Message request, ProtocolDispatchResult result);`
   - 契约：基于 `(currentView, requestMsgId, request, result)` 计算增量折叠后的全新或无别名副作用 `View A`；非零错误码时通常原样返回 `currentView`。
2. **`ClientViewDiffer<TView>`**（`@FunctionalInterface`）：
   - `List<String> diff(TView expected, TView actual);`
   - 默认内置 `DefaultStructuralViewDiffer`：
     - **递归深度上限**：`MAX_DIFF_DEPTH = 32`，超限时记录路径 `<maxDepth>` 差分条目而不引发 `StackOverflowError`（同时使用基于对象身份的 `IdentityHashMap` 防止循环引用）。
     - **`Map<?, ?>` 带类型键排序**：排序键采用 `(key == null ? "<null>" : key.getClass().getName() + ":" + key)`，避免 `Integer(1)` 与 `String("1")` 等异构键在字符串化后发生碰撞或掩盖差异；比较时按原始键精确 lookup 与键集合差分，并标注键类型。
     - **`List<?>` 与 `Set<?>`**：`List<?>` 按长度与索引递归比对；`Set<?>` 计算缺失/多余元素并按带类型字符串排序输出。
     - **Protobuf `Message`**：按 `Descriptor.getFields()` 逐字段比对；对于 `field.isMapField() == true` 的 Protobuf `map` 字段，先将 repeated `MapEntry` 列表展开为以 `key` 子字段为键、`value` 子字段为值的 `Map`，再按上述带类型键排序规则执行语义比对，避免因 wire/序列化顺序差异产生假阴性或假阳性；其他标量/POJO 使用 `Objects.equals`，产出可读路径差分（例如 `assets[Integer:100001]: expected=900, actual=1000`、`heishiFreshTimes[Integer:2]: expected=1, actual=0`、`nextFreeOpenBoxTime: expected=3600, actual=0`）。
3. **`TriStateComparisonReport<TView>`**（Java `record`）：
   - `(long entityId, int stepsFolded, TView viewA, TView viewB, TView viewC)`，用于校验通过时供调用方检查三态快照。
4. **`ClientViewEquivalenceOracle<TView>`**：
   - 常量：`CODE_CLIENT_VIEW_TRI_STATE_MISMATCH = "CLIENT_VIEW_TRI_STATE_MISMATCH"`、`MISMATCH_A_VS_B = "VIEW_A_VS_B_MISMATCH"`、`MISMATCH_B_VS_C = "VIEW_B_VS_C_MISMATCH"`、`MISMATCH_A_VS_C = "VIEW_A_VS_C_MISMATCH"`；单段差分输出上限 `MAX_REPORTED_DIFFS = 50`（超限追加 `...(+N more)`）。
   - 核心方法：
     - `public void initialize(long entityId, TView initialView)`：校验 `entityId > 0` 与 `initialView != null`，设定初始 `View A` 并将 `stepCount` 归零。
     - `public TView initializeFromRelogin(long entityId)`：调用 `protocolSpi.captureReloginFullView(entityId)` 采集登录初始快照并设定为 `View A`。
     - `public ProtocolDispatchResult dispatchOnly(int msgId, Message request)`：校验已初始化 → 调用 `protocolSpi.sendProtocol(entityId, msgId, request)` → 更新 `viewA = folder.fold(viewA, msgId, request, result)` → `stepCount++` → 返回 `result`（`ArchitectureInvariantError` 原样穿透）。
     - `public ProtocolDispatchResult dispatchAndVerify(int msgId, Message request)`：先执行 `dispatchOnly`，紧接执行 `verifyTriStateEquivalence()`，返回 `result`。
     - `public TriStateComparisonReport<TView> verifyTriStateEquivalence()`：
       1. 校验已初始化；
       2. 执行 `protocolSpi.assertEntityInvariants(entityId)`（若内生不变量已破损优先抛 `MODULE_INVARIANT_VIOLATION`）；
       3. 采集 `viewB = protocolSpi.captureReloginFullView(entityId)`；
       4. 采集 `viewC = protocolSpi.coldReloadAndCaptureFullView(entityId)`；
       5. 分别计算 `diffsAB = differ.diff(viewA, viewB)`、`diffsBC = differ.diff(viewB, viewC)`；仅当两者皆空时再兜底核验 `diffsAC = differ.diff(viewA, viewC)`（防范自定义非传递 `differ` 漏洞）；
       6. 诊断精确分类：
          - `!diffsAB.isEmpty() && diffsBC.isEmpty()` → 仅标记 `VIEW_A_VS_B_MISMATCH`（直指漏推增量 Push / 客户端折叠漂移 / 重登 `buildPlayerAllInfo` 漏填）；
          - `diffsAB.isEmpty() && !diffsBC.isEmpty()` → 仅标记 `VIEW_B_VS_C_MISMATCH`（直指持久化漏存 / `transient` 误标 / 冷重载恢复缺失）；
          - `!diffsAB.isEmpty() && !diffsBC.isEmpty()` → 同时标记 `VIEW_A_VS_B_MISMATCH` 与 `VIEW_B_VS_C_MISMATCH` 并分别列明差异（必要时补充 `diffsAC`）；
          - 兜底仅 `!diffsAC.isEmpty()` → 标记 `VIEW_A_VS_C_MISMATCH`；
       7. 任一差分非空时抛出 `new ArchitectureInvariantError(CODE_CLIENT_VIEW_TRI_STATE_MISMATCH, entityId, diagnosticSummary)`；全等则返回 `TriStateComparisonReport`。
   - 观测 Getter：`public TView currentViewA()`、`public int getStepCount()`。

### 2.4 本服薄适配桥接层（`game/src/test/java/cn/game/games/core/guard/host/`）

所有类均禁止 `import static`；每个对外公开方法**首行**强制调用 `HostGuardPreconditions.requireNonProdNonPressure(...)`：

1. **`HostGuardPreconditions`**：
   - 读取 `ServerContext.getInstance().getRunMode()`；当 `runMode == null || runMode.isProduction() || runMode.isPressure()` 时立即抛出 `IllegalStateException("HOST_GUARD_MODE_FORBIDDEN: ...")`。
2. **`HostClockAndRngAdapter implements ClockAndRngSpi`（唯一虚拟时钟真源协同）**：
   - 桥接 `DateUtil` 与 `Rnd`；内部维护 `private final AtomicLong fixedEpochMillis = new AtomicLong();` 与 `private volatile LongSupplier activeFixedClock;`；所有公开方法首行 Fail-Closed。
   - `nowMillis()` → `DateUtil.currentTimeMillis()`。
   - `advanceMillis(long deltaMillis)` → 若 `activeFixedClock != null`，原子执行 `fixedEpochMillis.addAndGet(deltaMillis)`；否则直接调用 **`DateUtil.addTimeOffsetMillis(deltaMillis)`**（原子累加偏移量，消除先读后写丢更新）。
   - `setFixedTimeMillis(long epochMillis)` → 优先复用 **`DateUtil.setFixedClock(LongSupplier)`**：首次安装时写入 `fixedEpochMillis.set(epochMillis)`，构造 `LongSupplier supplier = fixedEpochMillis::get` 并调用 `DateUtil.setFixedClock(supplier)`，成功后记录至 `activeFixedClock`；若本实例已持有活跃 `activeFixedClock`，直接 `fixedEpochMillis.set(epochMillis)` 原地更新（不重复 CAS 触发 `SESSION_ALREADY_ACTIVE`）。若外部已安装其他 `fixedClock`，原样透传 `DateUtil.setFixedClock` 抛出的 `IllegalStateException`。
   - `clearFixedTime()` → 若 `activeFixedClock != null`，调用 **`DateUtil.clearFixedClock(activeFixedClock)`** 精准 CAS 卸载并清空句柄；否则调用 `DateUtil.resetTimeOffset()`（同时不干扰其他组件安装的 `fixedClock`）。
   - `resetSeed(long seed)` → `Rnd.setControlledRandomSeed(seed)`。
   - **唯一虚拟时钟真源规则**：`DateUtil#currentTimeMillis()` 在 `fixedClockSupplier != null` 时优先返回固定时钟并忽略 `offsetMillis`。因此当 `HostProtocolAndViewAdapter` 绑定 `PlayerStatefulContext` 时，**严禁**同时启用两套独立真源：仅当 `!DateUtil.isFixedClockActive()` 时允许调用 `statefulContext.syncVirtualClockToDateUtil()`；若测试启用了 `HostClockAndRngAdapter#setFixedTimeMillis`，则跳过 `syncVirtualClockToDateUtil()` 并以 `fixedEpochMillis` 为唯一真源（推荐 `ClientViewOraclePlatformTest` 中若使用 `PlayerStatefulContext#advanceAcrossMidnight` 则全程走偏移真源而不叠加 `setFixedTimeMillis`；单独验证固定时钟契约时在 `try/finally` 内安装并 `clearFixedTime()`）。
3. **`HostActorScopeAdapter implements ActorScopeSpi`**：
   - `callInEntityScope(long entityId, Callable<T> action)`：首行 Fail-Closed，校验 `action != null`，委托 `MailboxExecutionScope.callWithEntity(entityId, action)`。
   - `evictEntity(long entityId)`：首行 Fail-Closed，校验 `entityId >= PlayerSaveCoordinator.SANDBOX_PLAYER_ID_MIN`（禁止误驱逐非沙盒玩家），通过 `PlayerManager.getInstance().getPlayer(entityId)` 获取实例；**幂等保护**：若已为 `null`（已被驱逐或未加载）直接静默返回，否则调用 `SandboxExecutionGuard.releaseSandboxPlayer(player)`；与 `PlayerStatefulContext#close()`（内部判断 `currentPlayer != null` 后调同一释放方法）双向幂等安全，无二次释放异常。
4. **`HostProtocolAndViewAdapter<TView> implements ProtocolAndViewSpi<TView>`**：
   - 核心构造协作（无全局可变状态，仅持有单实体互斥锁表 `private final ConcurrentHashMap<Long, Object> entityDispatchLocks = new ConcurrentHashMap<>();`）：
     - `PlayerStatefulContext statefulContext`（可选但默认推荐：复用其真实 `flushAndColdReload()` 与受控时钟协同）；
     - `ActorScopeSpi actorScopeSpi`；
     - `Dispatcher dispatcher`（默认 `new DispatcherImpl()`）；
     - `Function<Player, PlayerAllInfo> allInfoBuilder`（默认 `PbBuilder::buildPlayerInfo`，供反例 2 精准注入漏填字段故障）；
     - `BiFunction<PlayerAllInfo, ProtocolAndViewSpi<TView>, TView> fullViewExtractor`（将权威 `PlayerAllInfo` 与必要按需查询协议组合为 `TView`）；
     - `Consumer<Player> postColdReloadHook`（默认无操作，仅用于反例 3 在 CBOR 冷重载产生的新 `reloaded` 实例上模拟 `transient` 字段丢失）；
     - `UnaryOperator<ProtocolDispatchResult> dispatchResultFilter`（默认恒等函数，仅用于反例 1 精准丢弃 `GoodsUpdatePush_55003501` 推送，不侵入生产 `PlayerHelper`）。
   - **单一时钟对齐辅助**：私有方法 `alignClockOnceIfOffsetMode()` 在 `!DateUtil.isFixedClockActive() && statefulContext != null` 时调用 `statefulContext.syncVirtualClockToDateUtil()`，否则跳过。
   - **原始 Protobuf 字节流捕获解析（`sendProtocol`）**：
     1. 首行 Fail-Closed；调用 `alignClockOnceIfOffsetMode()`（并发子路径跳过该调用，改由起跑门闩前统一对齐一次）。
     2. 校验 `entityId > 0`、`request != null`、`player = PlayerManager.getInstance().getPlayer(entityId)` 在线且未登出；**`GameClient` 生命周期定型为 Fail-Fast**：校验 `player.getGameClient() != null`（否则立即抛出 `IllegalStateException("PLAYER_GAME_CLIENT_MISSING: entityId=" + entityId)`，不临时兜底创建未清理的 `VirtualGameClient`，直接复用 `PlayerStatefulContext` 创建时已登记进 `GameClientManager` 的客户端实例，杜绝连接泄漏）。
     3. 在 `synchronized (entityDispatchLocks.computeIfAbsent(entityId, ignored -> new Object()))` 单实体互斥锁与 `actorScopeSpi.callInEntityScope(entityId, ...)` 内执行分发（确保只要直调 `dispatcher.dispatch`，无论是否存在 Spring `Processor` 都严格串行化保护单玩家状态；若后续扩展为有真实 `Processor` 时真正投递 `processor.process(entityId, ...)`，则改由邮箱线程串行保证）：
        - 沙盒玩家进入 `SandboxExecutionGuard.setSandboxThreadMuted(true)`（`finally` 还原原状态）；
        - 创建 `ProtocolCaptureSession captureSession = new ProtocolCaptureSession(entityId, client, false)` 并通过 `GameClient.pushThreadLocalCapture(captureSession)` 压栈（`finally` 执行 `popThreadLocalCapture`）；
        - 构造 `new ProtobufProtocol(msgId, request, nextSeq)` 并调用 `dispatcher.dispatch(client, protocol)`（**完整经过 `GameBaseHandler`、`PlayerWriteGuard` 与 `RequestInvariantAuditor`**，严禁绕过）；
        - 对捕获到的每个 `CapturedPacket` 使用 `PbProtocol.parsersMap.get(packet.getMsgId())` 解析**原始 `byte[] data`** 为真实 `com.google.protobuf.Message`（零 JSON Map 近似转换）；解析器缺失或反序列化失败时记录 `log.warn(..., e)` 并对配对主响应抛出 `IllegalStateException`（禁止静默丢包）；
        - 错误码判定对齐 `ProtocolSimulationService#assembleOutcome` 优先级：显式 `LogicException.getErrorCode()` > `PlayerErrorPush_01000099` 非零码 > 配对响应非零码 > 其他捕获包非零码；
        - 配对主响应（经 `ProtoCatalogService.resolvePairedResponseId(msgId, PbProtocol.idNameMap)` 或首个包含 `"Response"` 的包）填入 `response`；其余非 `PlayerErrorPush_01000099` 包按到达顺序填入 `pushes`；
        - 异常穿透：命中 `ArchitectureInvariantError.findInChain(t)` 时记录 `log.error(..., invariant)` 并**原样重抛**；非 `LogicException` 的其他异常记录 `log.error(..., t)` 并重抛，不伪装成业务成功或普通错误码；
        - 最后应用 `dispatchResultFilter.apply(rawResult)` 并返回。
   - **并发协议发送（`sendProtocolConcurrent`）**：
     - 首行 Fail-Closed；校验 `concurrency >= 1 && concurrency <= 64`；
     - 在 `startLatch.countDown()` **之前**调用一次 `alignClockOnceIfOffsetMode()`，**严禁**各工作线程重复写全局 `DateUtil` 偏移；
     - 启动 `concurrency` 个虚拟线程经 `readyLatch` / `startLatch` / `doneLatch` 齐射内部 `sendProtocolWithoutClockSync(entityId, msgId, request, nextSeq)`；
     - **串行语义与有界超时**：由于直调 `dispatcher.dispatch`，所有工作线程统一受 `entityDispatchLocks` 按 `entityId` 单实体锁串行化（无视是否存在 Spring `Processor`，后续若投递真实 `Processor` 则交由其邮箱串行）；`readyLatch.await(3, TimeUnit.SECONDS)` 与 `doneLatch.await(15, TimeUnit.SECONDS)` 均采用有界超时，超时记录 `log.error` 并抛 `IllegalStateException("CONCURRENT_DISPATCH_TIMEOUT: ...")`；捕获 `InterruptedException` 时恢复中断标记 `Thread.currentThread().interrupt()`、记录 `log.warn(..., e)` 并抛出 `IllegalStateException`；
     - 若任一线程捕获 `ArchitectureInvariantError`，聚合后续异常到 `suppressed` 后在全部结束时原样重抛。
   - **内存态全量 `View B`（`captureReloginFullView`）**：
     - 首行 Fail-Closed；调用 `alignClockOnceIfOffsetMode()`；在 `actorScopeSpi.callInEntityScope(entityId, ...)` 内：
       - 以 `MailboxExecutionScope.callWithExemption(ExemptionReason.GM_AND_INSPECT, () -> allInfoBuilder.apply(player))` 生成内存态 `PlayerAllInfo`（**绝不触发 CBOR 压缩/解压**）；
       - 调用 `fullViewExtractor.apply(allInfo, this)` 生成 `View B`（商店适配器在此处按需发 `ShopItemListRequest_15000001` 协议补齐商品购买次数，全程走协议输出无白盒偷窥）。
   - **真 CBOR 冷重载全量 `View C`（`coldReloadAndCaptureFullView`）**：
     - 首行 Fail-Closed；校验 `entityId >= PlayerSaveCoordinator.SANDBOX_PLAYER_ID_MIN` 与 `statefulContext != null`；
     - 调用 `alignClockOnceIfOffsetMode()`，记录 `Player oldPlayer`，调用 `Player reloaded = statefulContext.flushAndColdReload()`（真实 `CborSnappyUtil.compress` → `decompress` + 替换 `PlayerManager` 实例）；
     - 强断言 `reloaded != oldPlayer`（否则抛 `IllegalStateException("COLD_RELOAD_INSTANCE_NOT_REPLACED")`）；
     - 若配置了 `postColdReloadHook`，在 `actorScopeSpi.callInEntityScope(entityId, ...)`（含 `INIT_AND_LOAD` 豁免）内执行以支持反例 3；
     - 在同一冷重载新实例上调用与 `View B` 完全一致的 `allInfoBuilder` + `fullViewExtractor` 生成 `View C`。
   - **主动实体不变量断言（`assertEntityInvariants`）**：
     - 首行 Fail-Closed；在 `actorScopeSpi.callInEntityScope(entityId, ...)` 内调用 `RequestInvariantAuditor.verifyModuleInvariants(player, GuardEnforcementMode.FAIL_FAST, "SPI_ASSERT", 0)`。

### 2.5 商店模块 `0x15` 视图模型与正反例校准设计（`ClientViewOraclePlatformTest`）

测试类全限定名（与握手文档 2.3 节 100% 锁定）：  
`game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java`

- **沙盒初始化与货币造数约定**：
  - 新建沙盒玩家后显式触发 `FuncOpen(InitialUI.Shop)`、`FuncOpen(InitialUI.Passport)` 与 `LoginFinish`（或复用 `SandboxResetter.resetModules(player, "shop")`），确保 `shopItemsMap` 与免费通行证键位完整初始化；
  - 测试造数货币统一控制在正 `int` 范围内（如 `100_000`，严格小于 `Integer.MAX_VALUE`），规避既有 `PbBuilder.buildGoodsInfo(int, long)` 强转 `(int)` 溢出引发假红。
- **商店规范化视图 `ShopClientView`（私有静态 `record`，存放于测试类内，避免污染 `view/` 引擎依赖）**：
  - `Map<Integer, Long> assets`（`TreeMap` 按 ID 排序）：取自 `PlayerAllInfo.getAssetsMap()`。折叠顺序固定为先处理 `pushes`、再处理 `response.rewards`（与服务端 `PlayerHelper.delResources` 先于 `addResources` 时序一致）：
    - `GoodsUpdatePush_55003501`：对 Asset ID 执行 `assets.put(id, (long) count)`（与 `MapWrapper#del` 一致，**数量归 `0` 时保留 `0L` 键**）；
    - `PlayerExpLevelPush_01100050`：记录 `assetId = push.getExpLevel().getId()` 至本回包 `expOverwrittenAssetIds`，并绝对覆写 `assets.put(assetId, (long) push.getExpLevel().getExp())`（匹配 `CurrencyModule#addExp` 的 `currencyMap.setValue(id, curExp)`）；
    - `RewardPush_55000501` 与 `response.rewards`：对 `RewardInfo.asset`，**凡 `expOverwrittenAssetIds.contains(assetId)` 或 `Asset.get(assetId).Type == 2`（经验类资产）一律跳过增量累加**，仅保留 `PlayerExpLevelPush_01100050` 的绝对覆写语义，彻底防止普通发奖与事件衍生（如 `ShopModule#handleEvent(CostItem)` 发放 `Asset.FundPass`）发生双重累加；其余非经验资产执行增量累加；
    - **`RewardShowPush_55002501`**：按 `RewardMsg.proto` 契约仅作前端展示，**严禁**累加至本地 `assets` / `items`。
  - `Map<Integer, Long> items`（`TreeMap` 按 ID 排序）：取自 `PlayerAllInfo.getItemsList()`（汇总同 ID 数量，仅保留 `> 0` 项）；`GoodsUpdatePush_55003501` 对 Item ID 当 `count > 0` 时覆写 `items.put(id, (long) count)`，当 **`count == 0` 时执行 `items.remove(id)`**（与 `AbstractItemModule#del` 归零移出缓存语义一致）；`RewardPush_55000501` 与 `response.rewards` 的 `RewardInfo.item` 执行增量累加（忽略 `RewardShowPush_55002501`）。
  - `Map<Integer, List<Integer>> fundPass`（`TreeMap`，value 为已排序列表）：取自 `PlayerAllInfo.getFundPassList()`；`ShopFundPassBuyResponse_15000031` 成功时补空列表，`ShopFundPassRewardResponse_15000033` 成功时按 `FundPassRewardsManager.instance().get(id).Index` 追加并排序。
  - `Map<Integer, Integer> heishiFreshTimes`（`TreeMap`，仅保留 `> 0` 项）：取自 `PlayerAllInfo.getHeishiFreshTimesMap()`；`ShopHeishiRefreshResponse_15000006` 成功时对 `req.getShopId()` 计数 `+1`。
  - `int nextFreeOpenBoxTime`：取自 `PlayerAllInfo.getNextFreeOpenBoxTime()`；`ShopBoxOpenResponse_15000041`（`req.getWatchAds() == true`）成功时设为 `GlobalConst.BoxAdvertTime * 60 * 60`。
  - `Map<Integer, Map<Integer, Integer>> shopItemBuyTimes`（受控监控 `shopId` 集合，双层 `TreeMap`）：`View B`/`View C` 通过真实发包 `ShopItemListRequest_15000001` 填充（零白盒读字段）；`View A` 在 `ShopItemBuyResponse_15000004` 成功时按 `max(1, req.getCount())` 递增对应 `(shopId, itemId)` 购买次数。
    - **`heishiRefresh` 与 `ShopItemListRequest_15000001` 的 `UnlockCondition` 过滤差异说明**：`ShopHandler#heishiRefresh` 直接返回黑市全量 `shopItems` 而 `ShopHandler#shopItemList` 会跳过不满足 `UnlockCondition` 的条目；因此 `View A` 折叠 `ShopHeishiRefreshResponse_15000006` 刷新该 `shopId` 视图时，必须按同一规则对齐（或在测试选取无额外未满足 `UnlockCondition` 的黑市商店并断言响应与列表过滤口径一致），避免因过滤语义差异引发假红。
  - **动态配表选样**：在测试启动时遍历 `ShopManager`、`ShopItemManager`、`HeishiManager`、`FundPassManager`、`FundPassRewardsManager` 动态挑选有效配置条目；购买反例 1 必须限定选取资源付费商品（`PurchaseParameter.length >= 3 && PurchaseParameter[0] == 1 && PurchaseParameter[2] > 0`），确保真实触发 `GoodsUpdatePush_55003501` 扣费推送。
  - **`NewDay` 跨天折算锚点**：记录推进前后虚拟秒时间戳（`deltaSeconds = Math.max(0L, newSec - oldSec)`），在调用 `PlayerStatefulContext#advanceAcrossMidnight(true)` 后：① 按 `Δt` 折算 `nextFreeOpenBoxTime = Math.max(0, nextFreeOpenBoxTime - (int) Math.min(Integer.MAX_VALUE, deltaSeconds))`（匹配 `ShopModule#buildPlayerAllInfo` 实时计算口径）；② 清空 `heishiFreshTimes`；③ 同步 `CurrencyModule` 在 `NewDay` 时清零 `Asset.dailyIntegral.ID` 与 `Asset.DailyPoint.ID`（若此前存在键或直接写入 `0L`）；④ 按 `ShopItemListRequest_15000001` 同步新日商店列表，再核验 `View A == View B == View C`。

- **校准用例矩阵**：
  1. `testShopMultiStepTriStateEquivalencePositive`：覆盖购买商品、黑市刷新、看广告开箱、通行证领奖与跨天 `NewDay`（含 `Δt` 折算 `nextFreeOpenBoxTime` 与日切清零项），并包含合法 `fundPassRewardsMap` 空列表 `[]` 场景零误报，验证全程 `View A == View B == View C` 与 `ShopModule#checkModuleInvariants()` 零违背。
  2. `testDroppedGoodsUpdatePushDetectedAsViewAVsBMismatch`：动态选取资源付费商品（`PurchaseParameter.length >= 3 && PurchaseParameter[0] == 1 && PurchaseParameter[2] > 0`），通过 `dispatchResultFilter` 丢弃 `GoodsUpdatePush_55003501`，断言抛出 `CLIENT_VIEW_TRI_STATE_MISMATCH` 且诊断含 `VIEW_A_VS_B_MISMATCH`、不含 `VIEW_B_VS_C_MISMATCH`。
  3. `testReloginMissingFieldDetectedAsTriStateMismatch`：分别遗漏 `PlayerAllInfo` 的 `heishiFreshTimes`、`fundPass`、`nextFreeOpenBoxTime` 三类字段，断言均抛出 `CLIENT_VIEW_TRI_STATE_MISMATCH` 且含 `VIEW_A_VS_B_MISMATCH` 与对应字段名。
  4. `testColdReloadDroppedFieldDetectedAsViewBVsCMismatch`：在冷重载新实例（`reloaded != oldPlayer`）上分别模拟丢失 `heishiRefreshTimesMap`、`lastFreeOpenBoxTime`，断言 `View A == View B && View B != View C`、抛出 `CLIENT_VIEW_TRI_STATE_MISMATCH` 且含 `VIEW_B_VS_C_MISMATCH`、不含 `VIEW_A_VS_B_MISMATCH`；另附自定义含真 `transient` 字段的测试 `BasePlayerModule` 经真实 `CborSnappyUtil` 冷重载丢字段佐证——**该佐证直接在 `runInMailbox` 内修改 `transient` 字段后立即调用 `verifyTriStateEquivalence()`**，避免走协议分发被 `RequestInvariantAuditor` 抢先拦成 `PERSISTENCE_ROUNDTRIP_MISMATCH`。
  5. `testShopModuleInvariantViolationsCaughtAtAllThreeTriggers`：注入 `itemBuyTimes < 0`、`itemBuyTimes > ShopItemQuota`、`freeOpenBoxCount < 0`、`freeOpenBoxCount > BoxAdvertNum`、`lastFreeOpenBoxTime < 0`、`heishiRefreshTimes < 0`、`fundPassRewardsMap` **`null` 列表引用（`value == null`）、列表内含 `null` 元素及重复奖励 ID**（合法空列表 `[]` 不违背，已在正例验证），以及自定义模块抛出 `AssertionError`/`RuntimeException`（验证包装为 `MODULE_INVARIANT_VIOLATION`）与自定义 `ArchitectureInvariantError`（验证原错穿透）；在 `RequestInvariantAuditor#endRequestAndVerify`、`PlayerDataSnapshot#capture` 与 `ProtocolAndViewSpi#assertEntityInvariants` 三处全部 100% 拦截；同时验证 `DEV`（`WARN_ONLY`）模式遍历全部违背模块不抛异常而逐一限频记录 `ERROR` 日志。
  6. `testProductionAndPressureShortCircuitAndHostFailClosed`：切换 `RunMode.PRODUCTION` 与 `RunMode.PRESSURE`（`finally` 恢复），用计数探针模块断言 `RequestInvariantAuditor#endRequestAndVerify` 与 `PlayerDataSnapshot#capture` 均 **0 次**调用 `checkModuleInvariants()`；断言 `HostClockAndRngAdapter`、`HostActorScopeAdapter`、`HostProtocolAndViewAdapter` 全部公开入口均抛 `IllegalStateException`。
  7. `testSpiAndViewPackageZeroBusinessCoupling`：兼容仓库根（`game/src/test/java/...`）与 `game/` 子模块（`src/test/java/...`）双路径解析，扫描 `spi/` 与 `view/`（排除 `ClientViewOraclePlatformTest.java`）所有 `.java` 文件的 `import` 语句与非注释/非 `package` 代码中的全限定名前缀内联引用，断言零 `cn.game.games.*` 业务引用（除 `spi`/`view` 自身）、零 `cn.game.protocol.*`、零 `cn.game.util.*`、零 `org.slf4j.*`、零 `import static`；并经反射核验 5 大 SPI 接口与 `ProtocolDispatchResult` 方法签名与握手文档一致。

### 2.6 既有能力复用表与受影响文件清单

- **既有能力复用表**：
  - `ArchitectureInvariantError`（错误穿透与 `findInChain`）
  - `GuardEnforcementMode`（模式裁决优先级与生产/压测硬禁用）
  - `MailboxExecutionScope` & `ExemptionReason`（词法邮箱作用域与 `GM_AND_INSPECT` / `SAVE_SNAPSHOT` / `INIT_AND_LOAD` 豁免）
  - `RequestInvariantAuditor`（`DEV_LOG_BUCKETS` 限频机制与 `endRequestAndVerify` 收口生命周期）
  - `PlayerDataSnapshot`（主表快照封存前置门禁）
  - `PlayerStatefulContext`（沙盒玩家创建/释放、`flushAndColdReload`、`advanceAcrossMidnight`、`syncVirtualClockToDateUtil`）
  - `ProtocolCaptureSession` / `GameClient.pushThreadLocalCapture` / `VirtualGameClient` / `ProtoCatalogService.resolvePairedResponseId` / `PbProtocol.parsersMap`（原始 Protobuf 字节流无损捕获与解析）
  - `PbBuilder.buildPlayerInfo`（权威全量登录视图构建）
  - `InProcessAcceptanceKit.ensureHandlerRegistered`（`ShopHandler` 协议注册）
  - `DateUtil`（`addTimeOffsetMillis` / `setFixedClock` / `clearFixedClock` / `isFixedClockActive`）/ `Rnd` / `CborSnappyUtil`（虚拟时钟、可控随机、真实二进制冷重载）
  - `ShopItemManager` / `GlobalConst` / `ShopManager` / `HeishiManager` / `FundPassManager` / `FundPassRewardsManager`（只读配表约束校验与动态选样）

- **受影响文件清单（全部位于 `server.git`）**：
  - **修改（生产源码，4 个文件）**：
    1. `game/src/main/java/cn/game/games/core/BasePlayerModule.java`
    2. `game/src/main/java/cn/game/games/core/guard/RequestInvariantAuditor.java`
    3. `game/src/main/java/cn/game/games/net/game/helper/PlayerDataSnapshot.java`
    4. `game/src/main/java/cn/game/games/net/game/module/shop/ShopModule.java`
  - **新增（测试层 SPI / 引擎 / 适配 / 校准套件，无生产代码引用）**：
    1. `game/src/test/java/cn/game/games/core/guard/spi/ClockAndRngSpi.java`
    2. `game/src/test/java/cn/game/games/core/guard/spi/ActorScopeSpi.java`
    3. `game/src/test/java/cn/game/games/core/guard/spi/ProtocolDispatchResult.java`
    4. `game/src/test/java/cn/game/games/core/guard/spi/ProtocolAndViewSpi.java`
    5. `game/src/test/java/cn/game/games/core/guard/spi/PersistenceAndFaultSpi.java`
    6. `game/src/test/java/cn/game/games/core/guard/spi/SwarmConfigSpi.java`
    7. `game/src/test/java/cn/game/games/core/guard/view/ClientViewFolder.java`
    8. `game/src/test/java/cn/game/games/core/guard/view/ClientViewDiffer.java`
    9. `game/src/test/java/cn/game/games/core/guard/view/TriStateComparisonReport.java`
    10. `game/src/test/java/cn/game/games/core/guard/view/ClientViewEquivalenceOracle.java`
    11. `game/src/test/java/cn/game/games/core/guard/host/HostGuardPreconditions.java`
    12. `game/src/test/java/cn/game/games/core/guard/host/HostClockAndRngAdapter.java`
    13. `game/src/test/java/cn/game/games/core/guard/host/HostActorScopeAdapter.java`
    14. `game/src/test/java/cn/game/games/core/guard/host/HostProtocolAndViewAdapter.java`
    15. `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java`
  - **对外协议字段设计核对表**：无新增、无修改 `.proto` 文件与协议生成类（严格遵守多仓红线 `EX-04`）。

### 2.7 关键决策汇总（Decision Log）

- **为何将 `verifyModuleInvariants` 置于 `RequestInvariantAuditor#endRequestAndVerify` 内且后置于双域持久化检查**：复用现有会话生命周期与 `GameBaseHandler` 不变量优先重抛通道，零侵入 `GameBaseHandler`，且保证 `RuntimeArchitectureGuardTest` 场景 B 原断言 `PERSISTENCE_ROUNDTRIP_MISMATCH` 不被抢占。
- **为何跳过 `!module.isInitializedForGuard()` 的模块**：保护存量单测（如 `PaymentCapacityMonitorTest.FixturePlayer`）中直接写入 `player.getModules()` 且未执行 `initDefault` 的轻量桩模块，避免误杀。
- **为何 `ShopClientView` 的 `shopItemBuyTimes` 经 `ShopItemListRequest_15000001` 而非 `PlayerAllInfo` 获取**：经源码核实 `ShopModule#buildPlayerAllInfo` 末尾循环未调用 `addShopGroupItems`（历史合并游戏遗留代码），本任务不擅自改动旧协议展示语义，通过真实按需查询协议补齐限购视图实现零白盒、零入侵校准。
- **为何不修改 `arch-guard.json` / `run-arch-guard.ps1`**：遵守双轨并行所有权矩阵（`.ai-workspace/` 由工作区 A 独占，Wave 1 合流时挂载 `ClientViewOraclePlatformTest`）。
- **遗留与推迟决策**：`PersistenceAndFaultSpi` 与 `SwarmConfigSpi` 的本服实现推迟至 S6/S7；`DomainBytecodeSemantics.json` 与 Phase 1～4 既有引擎迁移至 `zero-bug-game-kit` 推迟至 S8。

---

## 三、 下游可验证技术契约条款（`DC-*` / `DR-*` / `TW-*`）

- **DC-01 基类默认空钩子与零存档侵入（依据：`BR-01`, `INV-01`, `PFS-01`）**：`BasePlayerModule` 仅新增默认空实现方法 `public void checkModuleInvariants() {}`，不新增任何实例或持久化字段，不改变 CBOR+Snappy 存档格式与 59 个既有模块行为。
- **DC-02 统一不变量校验入口与标准码（依据：`BR-01`, `EX-02`, `STM-01`, `STM-02`, `STM-03`, `INV-02`）**：`RequestInvariantAuditor` 新增常量 `CODE_MODULE_INVARIANT_VIOLATION = "MODULE_INVARIANT_VIOLATION"` 及公开静态方法 `verifyModuleInvariants`，在 `GM_AND_INSPECT` 只读豁免作用域内仅遍历 `isInitializedForGuard() == true` 的模块，将非 `ArchitectureInvariantError`（非 `VirtualMachineError`）统一封装为 `MODULE_INVARIANT_VIOLATION`，保留自定义 `ArchitectureInvariantError` 原错穿透；`FAIL_FAST` 记录 `error` 日志并原样抛出，`WARN_ONLY` 遍历全部违背模块逐一复用 `DEV_LOG_BUCKETS` 限频输出 `error` 日志（含自定义 `ArchitectureInvariantError`）且不中断流程。
- **DC-03 请求收尾与保存快照双自动触发点（依据：`BR-01`, `EX-03`, `STM-01`, `STM-02`, `STM-04`）**：`RequestInvariantAuditor#endRequestAndVerify` 仅在 `thrown == null && session.lastErrorCode == 0` 且前置奖励守恒与双域持久化校验通过后调用 `verifyModuleInvariants`；`PlayerDataSnapshot#captureInternal` 在 `CborSnappyUtil.compress(player.getModules())` 之前（非生产/非压测态）调用 `verifyModuleInvariants`，违背时阻断压缩且不执行 `source.setModules(null)`。
- **DC-04 商店模块 `ShopModule` 四项内生不变量实现（依据：`BR-01`, `INV-03`, `PFS-02`）**：`ShopModule#checkModuleInvariants()` 依次只读校验：① `shopItemsMap` 条目非空、`itemBuyTimes >= 0`，当 `ShopItemManager.instance() != null` 且 `getNullable(itemId)` 存在且 `ShopItemQuota > 0` 时 `itemBuyTimes <= ShopItemQuota`；② `freeOpenBoxCount >= 0`、当 `GlobalConst.BoxAdvertNum > 0` 时 `freeOpenBoxCount <= GlobalConst.BoxAdvertNum` 且 `lastFreeOpenBoxTime >= 0`；③ `heishiRefreshTimesMap` 全部条目非空且值 `>= 0`；④ `fundPassRewardsMap` 全部列表引用非空、元素非空且无重复已领 ID。
- **DC-05 S8 五大轻量 SPI 精确签名落地（依据：`BR-02`, `AC-03`）**：在 `game/src/test/java/cn/game/games/core/guard/spi/` 完整创建 `ClockAndRngSpi`、`ActorScopeSpi`、`ProtocolDispatchResult`（Java `record`，紧凑构造显式校验 `pushes` 无 `null` 元素后执行 `List.copyOf` 不可变复制）、`ProtocolAndViewSpi<TView>`、`PersistenceAndFaultSpi` 与 `SwarmConfigSpi`，签名与 `doc/03_第七章双轨并行与SPI握手约定.md` 第三节完全一致。
- **DC-06 通用三态视图预言机与精准差分分类（依据：`BR-03`, `STM-10`, `STM-11`, `STM-12`, `INV-06`）**：`cn.game.games.core.guard.view.ClientViewEquivalenceOracle<TView>` 维护经 `ClientViewFolder` 增量折叠的 `View A`，内置带类型键排序、`MAX_DIFF_DEPTH = 32` 深度上限、环检测及 Protobuf `map` 字段语义排序比对的 `DefaultStructuralViewDiffer`；核验顺序固定为 `assertEntityInvariants` → 采集 `View B` → 采集 `View C` → 差分比较；不等时统一抛出 `ArchitectureInvariantError("CLIENT_VIEW_TRI_STATE_MISMATCH", entityId, summary)` 并精确区分 `VIEW_A_VS_B_MISMATCH`、`VIEW_B_VS_C_MISMATCH`（或同时标注 / `VIEW_A_VS_C_MISMATCH` 兜底）。
- **DC-07 本服薄适配原始 Protobuf 捕获、单一时钟真源与隔离冷重载（依据：`BR-02`, `BR-03`, `INV-07`, `PFS-03`）**：`HostClockAndRngAdapter` 复用 `DateUtil.addTimeOffsetMillis`、`DateUtil.setFixedClock` / `clearFixedClock` 与 `Rnd.setControlledRandomSeed` 并遵循唯一虚拟时钟真源规则；`HostProtocolAndViewAdapter<TView>` 要求 `player.getGameClient() != null`（Fail-Fast），经 `entityDispatchLocks` 单实体锁 + 真实 `Dispatcher` + `GameClient.pushThreadLocalCapture` + `RequestInvariantAuditor` 执行分发，仅使用 `PbProtocol.parsersMap` 将捕获的原始 `byte[] data` 无损解析为标准 Protobuf `Message`；`sendProtocolConcurrent` 在起跑门闩前对齐一次时钟、按单实体锁串行化并具备有界超时与中断恢复；`captureReloginFullView`（`View B`）仅从内存构建全量视图；`coldReloadAndCaptureFullView`（`View C`）强制经 `PlayerStatefulContext#flushAndColdReload()` 完成真实 CBOR 压缩/解压并校验 `reloaded != oldPlayer`；`HostActorScopeAdapter#evictEntity` 与 `PlayerStatefulContext#close()` 双向幂等。
- **DR-01 生产与压测环境绝对短路及 Fail-Closed（依据：`EX-01`, `AC-02`, `STM-06`, `STM-07`, `INV-04`）**：`RunMode` 为 `PRODUCTION`、`PRESSURE` 或 `null` 时，`RequestInvariantAuditor#verifyModuleInvariants` 与 `PlayerDataSnapshot#captureInternal` 必须零次调用任何模块的 `checkModuleInvariants()`；`cn.game.games.core.guard.host.*` 全部公开入口首行必须校验 `HostGuardPreconditions.requireNonProdNonPressure(...)` 违背立即抛 `IllegalStateException`。
- **DR-02 SPI 与通用视图引擎零业务包耦合红线（依据：`BR-02`, `AC-03`, `INV-05`）**：`cn.game.games.core.guard.spi.*` 与 `cn.game.games.core.guard.view.*` 下除测试入口 `ClientViewOraclePlatformTest` 外的所有类严禁在 `import` 或非注释/非 `package` 代码内联全限定名中引用 `cn.game.games.*` 业务/Handler/配表包、`cn.game.protocol.*`、`cn.game.util.*`、`org.slf4j.*` 及 `import static`，确保后续 S8 可无损打包上浮至 `zero-bug-game-kit`。
- **DR-03 工程编码规范与跨仓物理隔离（依据：`EX-04`, `EX-05`, `INV-08`）**：全部新增及直接修改 Java 文件严禁 `import static`、严禁 `System.currentTimeMillis()`/`new Date()` 业务直调（`HostClockAndRngAdapter` 复用 `DateUtil.setFixedClock` / `clearFixedClock` / `addTimeOffsetMillis`）、严禁静默吞异常（所有 `catch` 至少 `log.warn(..., e)`/`log.error(..., e)` 并传异常对象）、使用中文 What + Local Why 注释且无 AI 水印/日期/连续数字编号；零改动 `.ai-workspace/`、`.ai-sop/`、`.ai-stack/`、`protocol/` 及 `pom.xml` 依赖。
- **DR-04 存量回归与基线零扩容（依据：`EX-05`, `AC-01`, `INV-08`）**：不得破坏既有 `ShopModule#buildPlayerAllInfo` 协议语义；不得引发 `arch-guard`、`stateful-pbt`、`state-integrity`、`module-acceptance-platform` 任何新增违例或扩容 `arch-guard-baseline.json`。
- **TW-01 握手锁定校准套件与全量正反例验证（依据：`BR-04`, `AC-04`, `STM-09`, `STM-10`, `STM-11`, `STM-12`）**：交付全限定名测试类 `cn.game.games.core.guard.view.ClientViewOraclePlatformTest`，经 `.ai-stack/scripts/run-jvm-tests.ps1` 产出真实 JUnit 5 XML 并 100% 通过 7 类用例：商店 `0x15` 多步正例（购买/黑市刷新/开箱/通行证/跨天 `NewDay` 折算与日切清零、`fundPassRewardsMap` 合法空列表 `[]`）、资源付费商品漏推 `GoodsUpdatePush_55003501` 反例、重登漏填 `heishiFreshTimes`/`fundPass`/`nextFreeOpenBoxTime` 反例、冷重载丢字段反例（含在 `runInMailbox` 内触发的真 `transient` 字段模块佐证）、`ShopModule` 四项不变量（`fundPassRewardsMap` 为 `null` 列表/含 `null` 元素/重复 ID）三触发点与异常封装/穿透及 `WARN_ONLY` 逐模块限频反例、生产/压测短路与薄适配 Fail-Closed 校验、兼容双路径的 SPI/view 零耦合及签名反射自检。
- **TW-02 沙盒资源确定性与跨用例零残留（依据：`EX-03`, `INV-07`）**：测试通过 `PlayerStatefulContext` 锚定单一虚拟时钟真源（货币造数控制在正 `int` 范围内，显式触发 `FuncOpen(Shop)`/`FuncOpen(Passport)`/`LoginFinish`）与可控随机种子，动态从正式配表管理器选取有效配置；`@AfterEach` 与 `try-with-resources` 无条件恢复 `RunMode`、系统属性、`DateUtil` 偏移/固定时钟句柄、`Rnd` 状态、`GameClient` 捕获槽与沙盒玩家实例。
- **TW-03 全工程编译与存量门禁回归验证（依据：`AC-01`, `AC-02`, `AC-03`, `AC-04`）**：实现完成后须通过 `mvn -B -DskipTests compile`、`mvn -B -DskipTests test-compile`、定向 `ClientViewOraclePlatformTest` 以及既有 `-Profile arch-guard`、`stateful-pbt`、`state-integrity`、`module-acceptance-platform` 全量绿灯验收。
