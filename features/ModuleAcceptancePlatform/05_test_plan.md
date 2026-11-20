# 测试计划：`ModuleAcceptancePlatform`（全服功能模块双轨自动化验收与多态配表矩阵扫描平台）

- **Feature**: `ModuleAcceptancePlatform`
- **TaskId**: `module-acceptance-v1`
- **Tier**: `T3`（TDD 前置测试计划与覆盖矩阵契约）
- **依据需求**: [01_server_rules.md](file:///d:/work-all/game/server/.ai-workspace/specs/features/ModuleAcceptancePlatform/01_server_rules.md)（`BR-01`~`BR-07`、`EX-01`~`EX-05`、`AC-01`~`AC-05`）
- **依据设计**: [06_design_contract.md](file:///d:/work-all/game/server/.ai-workspace/specs/features/ModuleAcceptancePlatform/06_design_contract.md)（`DC-01`~`DC-10`、`DR-01`~`DR-06`、`TW-01`~`TW-05`）
- **影响契约**: [04_change_impact.json](file:///d:/work-all/game/server/.ai-workspace/specs/features/ModuleAcceptancePlatform/04_change_impact.json)

---

## 一、 功能点清单

1. **项目自建独立 Skill 真源与 Spec-Code 双源交叉比对规范（`BR-06` / `AC-01` / `DR-06` / `TW-01`）**：
   - `.ai-workspace/skills/module-acceptance-tester/SKILL.md` 真源落位、四步生成 SOP、`.ai-workspace/specs/features/` 规格文档与源码双源交叉比对及三级冲突裁决规则（`[SPEC_CODE_MISMATCH]`、`[DOC_DRIFT_WARNING]`、`[LEGACY_CODE_INFERRED]`）。
2. **沙盒玩家免落盘虚拟确认、副作用静默与常规玩家持久化表征保护（`BR-02` / `EX-02` / `AC-02` / `DC-02` / `DC-03` / `DR-01` / `DR-03` / `TW-02` / `INV-SANDBOX-ZERO-PERSISTENCE-AND-RELEASABLE`）**：
   - `playerId >= 900_000_000_000L` 沙盒号段在 `PlayerSaveCoordinator` 中自动虚拟确认（`confirmedVersion = version`，零 `Writer` 调用，`observedDirty == false`，`writeProtected == false`，`PlayerManager#deletePlayer` 100% 可释放）；
   - `DAO` 独立表写操作、`PushService` 全服广播、`RankService` Redis 排行榜写入在沙盒作用域下静默旁路；
   - 常规玩家（`playerId < 900_000_000_000L`）在 `PlayerSaveCoordinator` 中的脏跟踪、写库投递与冷重载恢复 100% 保持原行为（`CHARACTERIZATION`）。
3. **五阶段单用例微环、三大通用造数破障器、四态归因与连续 3 次夹具失败熔断（`BR-01` / `BR-03` / `EX-03` / `EX-04` / `AC-03` / `DC-04` / `DC-05` / `DC-06` / `DR-02` / `DR-05` / `TW-03` / `INV-PER-CASE-HERMETIC-ROLLBACK`）**：
   - `CostProvisioner` 普通消耗与 RMB 直购（`costType == 2` 自动注入 `Asset.Vouchers` 代金券）同步完成；
   - `ConditionSatisfier` 等级/VIP/关卡/功能开启/虚拟公会上下文设置与 `SandboxResetter` 毫秒级复位；
   - `PASSED`、`PROVISION_FAILED`、`FIXTURE_DEFECT`、`SUT_FAILURE`、`ASSERTION_FAILED` 四态失败精准归因、单条坏配置异常隔离及连续 3 次夹具失败触发熔断器。
4. **道具模块（`0x0b`）与商店模块（`0x15`）双轨验收套件、多态分支覆盖追踪与单条重试（`BR-04` / `BR-07` / `AC-04` / `DC-07` / `DC-08` / `TW-04`）**：
   - `ItemModuleAcceptanceSuite`（`0x0b`）功能契约（正向使用/分解、数量不足拦截、非法数量拦截）与 `ItemManager` 全配表多态扫描（`ItemUse` 各分支与 `Decompose` 分解分支）；
   - `ShopModuleAcceptanceSuite`（`0x15`）功能契约（商品列表、普通购买、余额不足拦截、限购上限与重置恢复、黑市刷新上限、月卡/章节礼包/基金通行证购买与重复拦截）与 `ShopItemManager`/`MonthCardManager`/`ChapterPacksManager`/`RechargeManager` 全配表扫描；
   - 多态分支覆盖统计（0 命中 `UNCOVERED_BRANCH` 告警）与按 `caseId` 单条重试。
5. **GM Web 工作台验收 API、前端看板与生产环境双重硬阻断（`BR-05` / `EX-01` / `EX-05` / `AC-05` / `DC-01` / `DC-09` / `DC-10` / `DR-04` / `TW-05` / `INV-PROD-ACCEPTANCE-BLOCKED`）**：
   - `GET /gm-console/api/workbench/modules` 保留既有字段（`CHARACTERIZATION`）并增量挂载 `acceptanceSuite` 元数据；
   - `GET /gm-console/api/workbench/acceptance/suites` 与 `POST /gm-console/api/workbench/acceptance/run` 虚拟线程非阻塞调度、未知模块参数校验、以及 `RunMode.PRODUCTION` 物理级双重硬阻断（返回 `ErrorMsgEnum.production_gm_not_allow`）；
   - `workbench.js` 双轨验收按钮、多态分支覆盖度徽章、失败详情卡片与单条重试交互。

---

## 二、 状态流转与五阶段沙盒微环说明

```mermaid
flowchart TD
    Entry["ModuleAcceptanceEngine.runSuite / POST /api/workbench/acceptance/run"] --> ProdGate{"RunMode.PRODUCTION?"}
    ProdGate -->|Yes| DenyProd["硬阻断: 返回 production_gm_not_allow (24) (INV-PROD-ACCEPTANCE-BLOCKED)"]
    ProdGate -->|No| SandboxAcquire["SandboxExecutionGuard.acquireSandboxPlayer (playerId >= 900_000_000_000L, 默认 Account + VirtualGameClient)"]
    SandboxAcquire --> LoopStart["单条契约用例 / 单行配表微环开始"]
    LoopStart --> CircuitCheck{"consecutiveFixtureFailures >= 3?"}
    CircuitCheck -->|Yes| CircuitBreak["触发熔断器中止后续扫描, 记录 warnings"]
    CircuitCheck -->|No| Stage1["1. ARRANGE & PRE_CHECK: SandboxResetter + ConditionSatisfier + CostProvisioner(含代金券)"]
    Stage1 -->|抛异常| AttrProvision["记为 PROVISION_FAILED, consecutiveFixtureFailures++"]
    Stage1 -->|自检未生效| AttrFixture["记为 FIXTURE_DEFECT, consecutiveFixtureFailures++"]
    Stage1 -->|前置就绪| Stage2["2. SUT_ACT: InProcessAcceptanceKit.invokeProto (开启强制 Trace + Diff)"]
    Stage2 -->|抛异常 / errorCode!=0 / trace.errorEvents非空| AttrSut["记为 SUT_FAILURE ([CONFIG_DEFECT] / [CODE_DEFECT])"]
    Stage2 -->|协议执行成功| Stage3["3. SUT_VERIFY: 校验资源流水守恒 assertResourceDelta 与模块内存状态"]
    Stage3 -->|断言不符| AttrAssert["记为 ASSERTION_FAILED"]
    Stage3 -->|断言通过| AttrPass["记为 PASSED, 记录 branchKey 命中"]
    AttrProvision --> Teardown["4. TEARDOWN (finally): 强制重置模块/公会上下文/随机源, PlayerSaveCoordinator 沙盒虚拟确认零落盘"]
    AttrFixture --> Teardown
    AttrSut --> Teardown
    AttrAssert --> Teardown
    AttrPass --> Teardown
```

---

## 三、 覆盖矩阵与 Case -> 自动化载体映射

| Case ID | 覆盖需求条款 (`01`) | 覆盖设计条款 (`06`) | 覆盖不变量 (`04`) | 优先级 | 自动化载体 (`automationCarrier`) |
|---|---|---|---|---|---|
| `TC-MAP-01` | `BR-06`, `AC-01` | `DR-06`, `TW-01` | `INV-PROD-ACCEPTANCE-BLOCKED` | P0 | `game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testSkillSourceOfTruthAndDualSourceRules` |
| `TC-MAP-02` | `BR-02`, `EX-02`, `AC-02` | `DC-02`, `DC-03`, `DR-01`, `DR-03`, `TW-02` | `INV-SANDBOX-ZERO-PERSISTENCE-AND-RELEASABLE` | P0 | `game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testSandboxPlayerVirtualConfirmSideEffectMuteAndLegacySaveCharacterization` |
| `TC-MAP-03` | `BR-01`, `BR-03`, `EX-03`, `EX-04`, `AC-03` | `DC-04`, `DC-05`, `DC-06`, `DR-02`, `DR-05`, `TW-03` | `INV-PER-CASE-HERMETIC-ROLLBACK` | P0 | `game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testFiveStageMicroLoopFourStateAttributionCircuitBreakerAndProvisioners` |
| `TC-MAP-04` | `BR-04`, `BR-07`, `AC-04` | `DC-07`, `DC-08`, `TW-04` | `INV-PER-CASE-HERMETIC-ROLLBACK` | P0 | `game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testItemAndShopAcceptanceSuitesDualTrackAndSingleCaseRetry` |
| `TC-MAP-05` | `BR-05`, `EX-01`, `EX-05`, `AC-05` | `DC-01`, `DC-09`, `DC-10`, `DR-04`, `TW-05` | `INV-PROD-ACCEPTANCE-BLOCKED` | P0 | `game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testWorkbenchAcceptanceHttpApiProductionHardBlockAndLegacyCatalogCharacterization` |

---

## 四、 详细测试用例定义（TC-MAP-01 ~ TC-MAP-05）

### TC-MAP-01 项目自建独立 Skill 真源落位、Spec-Code 双源交叉比对与三级冲突裁决规范验证
<!-- meta: { "id": "TC-MAP-01", "title": "项目自建独立 Skill 真源落位、Spec-Code 双源交叉比对与三级冲突裁决规范验证", "covers": ["BR-06", "AC-01", "DR-06", "TW-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testSkillSourceOfTruthAndDualSourceRules" } -->
- **覆盖维度**：工程规范与自建 Skill 完整性
- **测试目标**：验证 `.ai-workspace/skills/module-acceptance-tester/SKILL.md` 真源已创建且完整包含 `.ai-workspace/specs/features/` 规格文档与源码双源交叉比对、三级冲突裁决规则（`SPEC_CODE_MISMATCH`、`DOC_DRIFT_WARNING`、`LEGACY_CODE_INFERRED`）及四步生成 SOP。
- **Setup**:
  - 定位工作区根目录与 `.ai-workspace/skills/module-acceptance-tester/SKILL.md` 文件路径
- **When**:
  - 读取 `.ai-workspace/skills/module-acceptance-tester/SKILL.md` 全文并校验 YAML Frontmatter、双源交叉比对章节、三级冲突裁决表与四步生成 SOP
- **Then**:
  - protocol: 文件存在且 UTF-8 编码可读，非空行数大于 100 行
  - serverState: 包含 `name: module-acceptance-tester`、`.ai-workspace/specs/features/`、`SPEC_CODE_MISMATCH`、`DOC_DRIFT_WARNING`、`LEGACY_CODE_INFERRED`、`CONTRACT`、`MATRIX_SCAN` 关键规范条款
  - sideEffects: 未违规篡改 `.ai-sop/` 核心引擎脚本
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 无需清理只读文件句柄

### TC-MAP-02 沙盒玩家免落盘虚拟确认、副作用静默与常规玩家 PlayerSaveCoordinator 表征回归验证
<!-- meta: { "id": "TC-MAP-02", "title": "沙盒玩家免落盘虚拟确认、副作用静默与常规玩家 PlayerSaveCoordinator 表征回归验证", "covers": ["BR-02", "EX-02", "AC-02", "DC-02", "DC-03", "DR-01", "DR-03", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testSandboxPlayerVirtualConfirmSideEffectMuteAndLegacySaveCharacterization" } -->
- **覆盖维度**：持久化隔离、副作用静默与旧行为表征回归（`CHARACTERIZATION`）
- **测试目标**：验证沙盒号段玩家（`playerId >= 900_000_000_000L`）在 `PlayerSaveCoordinator` 中连续变更与提交 50 次均执行内存虚拟确认（零数据库 `Writer` 调用、不进入 `WRITE_PROTECTED`、可被 `PlayerManager.deletePlayer` 释放），验证 `DAO`、`PushService`、`RankService` 在沙盒作用域下静默旁路，同时表征验证常规玩家（`playerId < 900_000_000_000L`）的保存与冷重载恢复行为 100% 不变。
- **Setup**:
  - 初始化带计数桩 `Writer` 的 `PlayerSaveCoordinator`、沙盒玩家 `sandboxPlayerId = 900_000_000_015L`（通过 `SandboxExecutionGuard.acquireSandboxPlayer` 创建，校验默认 `Account` 与 `VirtualGameClient` 非空）与常规玩家 `normalPlayerId = 10001L`
- **When**:
  - 1. 对沙盒玩家连续执行 50 次 `beginMutation` -> 修改模块数据 -> `close()` 及 `submit()`；
  - 2. 检查沙盒玩家 `PlayerSaveCoordinator.status(sandboxPlayerId)`，并调用 `PlayerManager.getInstance().deletePlayer(sandboxPlayer)` 驱逐释放；
  - 3. 在 `SandboxExecutionGuard` 静默作用域内调用 `DAO.execute`（`insert` 与 `selectByPrimaryKey`）、`PushService.getInstance().pushMessage`、`RankService.getInstance().setScore` / `updateScore`；
  - 4. 对常规玩家（`normalPlayerSaveAndBroadcast`）执行 `beginMutation` 与 `submit` 持久化写入，并通过模拟存储 `reloadFresh` / `selectById` 冷读验证常规玩家落盘快照数据完整一致
- **Then**:
  - protocol: 沙盒玩家 `submit()` 返回成功 `Receipt`，`DAO.execute` 写方法在沙盒静默作用域下返回已完成空 Future
  - serverState: 沙盒玩家 50 次提交后底层 `Writer` 触发次数为 `0`、`status.observedDirty() == false`、`status.writeProtected() == false`，`PlayerManager.deletePlayer(sandboxPlayer)` 返回非 null 且从在线表与 `PlayerSaveCoordinator` 彻底移除；常规玩家 `Writer` 触发次数等于实际提交次数且 `confirmedVersion` 正常推进
  - sideEffects: `PushService` 与 `RankService` 在沙盒作用域下零广播下发、零 Redis 写入异常
  - persistenceColdReload:
    - required: true
    - coldReloadEntity: "cn.game.games.cache.entity.PlayerData"
    - verificationPattern: "reloadFresh"
    - details: "Verifies normal player PlayerSaveCoordinator#submit writes PlayerData to storage writer and reloadFresh / selectById reconstructs identical persisted modules while sandbox player writes 0 times."
- **Cleanup**:
  - 释放测试 `PlayerManager` 中的临时玩家并复位 `SandboxExecutionGuard` 作用域

### TC-MAP-03 五阶段单用例沙盒微环、三大通用造数破障器、四态精准归因与连续 3 次夹具失败熔断验证
<!-- meta: { "id": "TC-MAP-03", "title": "五阶段单用例沙盒微环、三大通用造数破障器、四态精准归因与连续 3 次夹具失败熔断验证", "covers": ["BR-01", "BR-03", "EX-03", "EX-04", "AC-03", "DC-04", "DC-05", "DC-06", "DR-02", "DR-05", "TW-03"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testFiveStageMicroLoopFourStateAttributionCircuitBreakerAndProvisioners" } -->
- **覆盖维度**：造数破障、微环隔离、异常归因与熔断防线
- **测试目标**：验证 `CostProvisioner`（含 RMB 直购自动注入 `Asset.Vouchers` 代金券使 `Player#pay` 同步完成）、`ConditionSatisfier`（等级/VIP/关卡/功能开启/虚拟公会 ID）、`SandboxResetter` 正常工作；验证 `AcceptanceContext` 对 `PASSED`、`PROVISION_FAILED`、`FIXTURE_DEFECT`、`SUT_FAILURE`（区分 `[CONFIG_DEFECT]` 与 `[CODE_DEFECT]`）、`ASSERTION_FAILED` 的精准归因、单条 NPE 后 `finally` 强制回滚、以及连续 3 次夹具失败触发熔断器。
- **Setup**:
  - 获取沙盒测试玩家 `Player`，初始化 `InProcessAcceptanceKit` 与 `AcceptanceContext`
- **When**:
  - 1. 调用 `CostProvisioner.provisionShopPayment(player, new int[]{2, 68, 1001}, 1)` 准备 RMB 直购消耗，随后调用 `player.pay(PayType.ShopItem, 1, new int[]{2, 68, 1001})`；
  - 2. 调用 `ConditionSatisfier.satisfyAllFunctionsAndBaseLevel(player, 80, 10, 1005)` 与 `ConditionSatisfier.setSandboxGuildContext(player, 99L)`；
  - 3. 在 `AcceptanceContext` 中依次执行模拟微环用例：
    - 用例 A（`ARRANGE` 抛 `AcceptanceFixtureException(true)`）$\to$ 验证 `PROVISION_FAILED`；
    - 用例 B（`PRE_CHECK` 抛 `AcceptanceFixtureException(false)`）$\to$ 验证 `FIXTURE_DEFECT`；
    - 用例 C（`SUT_ACT` 模拟业务抛出 `NullPointerException` 并污染玩家金币）$\to$ 验证 `SUT_FAILURE` 且微环结束后金币已回滚；
    - 用例 D（`SUT_ACT` 返回 `errorCode = 0` 但 `SUT_VERIFY` 断言资源流水不匹配）$\to$ 验证 `ASSERTION_FAILED`；
    - 用例 E（正常完成）$\to$ 验证 `PASSED`；
  - 4. 在新 `AcceptanceContext` 中连续执行 5 条 `FIXTURE_DEFECT` 用例，验证第 3 条后触发熔断器跳过第 4、5 条
- **Then**:
  - protocol: `player.pay` 在代金券抵扣下同步完成（`payFuture.isComplete() == true` 且 `payFuture.result() == true`）
  - serverState: 用例 A~E 状态分别精确为 `PROVISION_FAILED`、`FIXTURE_DEFECT`、`SUT_FAILURE`、`ASSERTION_FAILED`、`PASSED`；连续夹具失败测试中实际执行数为 `3`、`circuitBroken == true` 且 `warnings` 包含熔断提示
  - sideEffects: 单条用例抛 NPE 后 `TEARDOWN` 强制复位玩家模块与虚拟公会 ID（`player.getGuildId() == 0`）
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 调用 `SandboxExecutionGuard.releaseSandboxPlayer` 清理沙盒玩家

### TC-MAP-04 道具模块（0x0b）与商店模块（0x15）双轨验收套件实测、多态分支覆盖度与单条重试验证
<!-- meta: { "id": "TC-MAP-04", "title": "道具模块（0x0b）与商店模块（0x15）双轨验收套件实测、多态分支覆盖度与单条重试验证", "covers": ["BR-04", "BR-07", "AC-04", "DC-07", "DC-08", "TW-04"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testItemAndShopAcceptanceSuitesDualTrackAndSingleCaseRetry" } -->
- **覆盖维度**：业务模块双轨验收（`CONTRACT` + `MATRIX_SCAN` + `ALL`）、多态分支覆盖与单条重试
- **测试目标**：验证 `ItemModuleAcceptanceSuite`（`0x0b`）与 `ShopModuleAcceptanceSuite`（`0x15`）在真实配表（`ManagerHelper.init()`）与真实 `ItemHandler`/`ShopHandler` 下完整跑通契约验收与配表矩阵扫描，覆盖全部协议入口与多态分支，且支持指定 `caseId` 单条重试。
- **Setup**:
  - 初始化 `ManagerHelper.init()` 加载正式 XML 配置表，注册 `ItemModuleAcceptanceSuite` 与 `ShopModuleAcceptanceSuite` 至 `ModuleAcceptanceEngine`
- **When**:
  - 1. 调用 `ModuleAcceptanceEngine.getInstance().runSuite(0x0b, AcceptanceRunMode.CONTRACT, null, 500)` 执行道具模块功能契约验收（覆盖 `ItemUseRequest_0b000003` 与 `ItemSellRequest_0b000007`）；
  - 2. 调用 `ModuleAcceptanceEngine.getInstance().runSuite(0x0b, AcceptanceRunMode.MATRIX_SCAN, null, 500)` 执行道具配表全集扫描；
  - 3. 调用 `ModuleAcceptanceEngine.getInstance().runSuite(0x15, AcceptanceRunMode.CONTRACT, null, 500)` 执行商店模块功能契约验收（覆盖 `ShopItemListRequest_15000001`、`ShopItemBuyRequest_15000003`、`ShopHeishiRefreshRequest_15000005`、`MonthCardBuyRequest_15000010`、`ShopChapterPacksBuyRequest_15000020`、`ShopFundPassBuyRequest_15000030`、`ShopFundPassRewardRequest_15000032`，含不先查询直接发购买请求 `bypassesPriorQuery=true`）；
  - 4. 调用 `ModuleAcceptanceEngine.getInstance().runSuite(0x15, AcceptanceRunMode.MATRIX_SCAN, null, 500)` 执行商店配表矩阵扫描；
  - 5. 传入单个 `caseId = "CONTRACT:item_use_not_enough"` 调用 `runSuite(0x0b, AcceptanceRunMode.ALL, "CONTRACT:item_use_not_enough", 500)` 验证单条定向重试；
  - 6. 构造含未命中多态分支的测试套件，验证 `branchCoverage` 自动标记 `covered == false` 并在 `warnings` 中生成 `UNCOVERED_BRANCH` 告警
- **Then**:
  - protocol: `0x0b` 与 `0x15` 的 `CONTRACT` 模式报告中所有契约用例全部 `PASSED`（`failedCases == 0`）；`MATRIX_SCAN` 模式报告中 `totalCases > 0`、`provisionFailures == 0`、`fixtureDefects == 0`
  - serverState: `branchCoverage` 完整列出所有 `declaredBranches` 的命中计数；单条重试时 `totalCases == 1` 且精准匹配目标 `caseId`；未命中分支准确产出 `UNCOVERED_BRANCH` 告警
  - sideEffects: 扫描数百条配表后沙盒玩家无任何落库风险，常规在线玩家列表不受污染
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 清理沙盒玩家与临时注册的测试套件

### TC-MAP-05 GM Web 工作台验收 HTTP API、生产态双重硬阻断与模块目录表征回归验证
<!-- meta: { "id": "TC-MAP-05", "title": "GM Web 工作台验收 HTTP API、生产态双重硬阻断与模块目录表征回归验证", "covers": ["BR-05", "EX-01", "EX-05", "AC-05", "DC-01", "DC-09", "DC-10", "DR-04", "TW-05"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java#testWorkbenchAcceptanceHttpApiProductionHardBlockAndLegacyCatalogCharacterization" } -->
- **覆盖维度**：Web 控制台 HTTP 接口、前端看板集成、生产安全门禁与旧接口表征回归（`CHARACTERIZATION`）
- **测试目标**：验证 `GmWebConsoleServer` 的 `GET /gm-console/api/workbench/modules`（表征回归既有字段并验证新增 `acceptanceSuite` 字段）、`GET /gm-console/api/workbench/acceptance/suites`、`POST /gm-console/api/workbench/acceptance/run` 在非生产模式下正常工作，在 `RunMode.PRODUCTION` 下被物理级双重硬阻断（返回 `ErrorMsgEnum.production_gm_not_allow`），并验证 `workbench.js` 包含双轨验收与单条重试看板函数。
- **Setup**:
  - 在 `RunMode.DEV` 下启动 `GmWebConsoleServer`（绑定 `127.0.0.1`、端口 `0` 动态分配）
- **When**:
  - 1. 请求 `GET /gm-console/api/workbench/modules`，表征校验既有 `modules`、`requests`、`pushes`、`errors`、`commonActions` 结构与 `legacyProtoInvokeAndWorkbench` 完全一致，并校验 `0x0b` 与 `0x15` 节点包含 `acceptanceSuite.available == true`；
  - 2. 请求 `GET /gm-console/api/workbench/acceptance/suites`，校验返回的 `data.suites` 列表包含 `item` 与 `shop`；
  - 3. 请求 `POST /gm-console/api/workbench/acceptance/run`（传入 `{"moduleId": 11, "mode": "CONTRACT"}` 与单条重试 `caseId`），校验返回 `ok == true` 及完整 `ModuleAcceptanceReport` JSON；
  - 4. 请求 `POST /gm-console/api/workbench/acceptance/run` 传入未注册模块 `{"moduleId": 999}`，校验返回 `ErrorMsgEnum.request_parameter_error`；
  - 5. 请求 `GET /gm-console/workbench.js`，校验脚本包含 `runAcceptance`、`CONTRACT`、`MATRIX_SCAN`、`branchCoverage`、`failedItems` 看板渲染逻辑；
  - 6. 将 `ServerContext.getInstance().setRunMode(RunMode.PRODUCTION)`，分别调用 `ModuleAcceptanceEngine.getInstance().runSuite`、`GET /gm-console/api/workbench/acceptance/suites` 与 `POST /gm-console/api/workbench/acceptance/run`，并验证常规玩家持久态经 `reloadFresh` / `selectById` 不受任何影响
- **Then**:
  - protocol: 非生产模式下 `/suites` 与 `/run` 返回 HTTP 200 且 `ok == true`；未知模块返回 `request_parameter_error`；`RunMode.PRODUCTION` 下引擎与 HTTP 接口均返回 `ok == false` 且 `errorCode == ErrorMsgEnum.production_gm_not_allow.getId()`（`24`）
  - serverState: `workbench.js` 包含完整双轨验收按钮与单条重试看板代码；生产模式下没有任何沙盒玩家被创建或执行
  - sideEffects: HTTP 验收请求在独立虚拟线程执行，不阻塞 Vert.x EventLoop
  - persistenceColdReload:
    - required: true
    - coldReloadEntity: "cn.game.games.cache.entity.PlayerData"
    - verificationPattern: "reloadFresh"
    - details: "Verifies workbench catalog query and acceptance run preserve existing player persistence state on reloadFresh / selectById without side effects."
- **Cleanup**:
  - 恢复 `RunMode.DEV` 并停止测试 `GmWebConsoleServer`
