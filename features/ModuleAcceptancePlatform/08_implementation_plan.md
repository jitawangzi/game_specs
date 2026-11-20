# T3 实施计划：`ModuleAcceptancePlatform`（供接管模型直接执行）

- **Feature**: `ModuleAcceptancePlatform`
- **TaskId**: `module-acceptance-v1`
- **Tier**: `T3`
- **前置门禁状态**：
  - `requirement` (`01_server_rules.md`): **APPROVED** (`3f7cab83ac5354012bfea17272fd21239375ddd31afd93ec5a7951c5c90334aa`)
  - `design` (`06_design_contract.md`): **APPROVED** (`fa713b6b95c75b1ca4dc6cdc40c61646530aec1f7bffc41795f801664149c599`)
  - `design-reviewer` (`07_design_review.md`): **PASS**
  - `SetCaseScope`: 已绑定 `TC-MAP-01` ~ `TC-MAP-05`
  - 项目自建独立 Skill 真源：[.ai-workspace/skills/module-acceptance-tester/SKILL.md](file:///d:/work-all/game/server/.ai-workspace/skills/module-acceptance-tester/SKILL.md)（**已完成落盘，无需再改**）

---

## 一、 接管模型执行纪律（必读）

1. **接管任务**：
   - 若在同一会话切换模型，当前会话已绑定 `ModuleAcceptancePlatform/module-acceptance-v1`，可直接开始；
   - 若在新会话接管，先运行：
     ```powershell
     & ./ai-sop.ps1 Task -Operation Resume -Feature ModuleAcceptancePlatform -TaskId module-acceptance-v1 -Agent ANTIGRAVITY -NativeSessionId '<当前会话ID>'
     ```
2. **严禁修改已批准的 `01_server_rules.md`、`06_design_contract.md`、`07_design_review.md` 与 `.ai-workspace/skills/module-acceptance-tester/SKILL.md`**：
   - 这些文件的 SHA-256 已锁定在 `00_workflow_state.json` 与 `05_test_coverage.json` 中，修改它们会导致门禁 `hashMatch=DRIFT`。
3. **编码规范硬约束（`coding-style.md`）**：
   - 严禁使用 `import static`（含测试类 `ModuleAcceptancePlatformTest.java`，所有断言使用 `Assertions.assertEquals(...)` / `Assertions.assertTrue(...)`）；
   - 严禁使用 `System.currentTimeMillis()`（统一使用 `DateUtil.currentTimeMillis()` 或 `System.nanoTime()` 计算耗时）与 `System.out.println`（统一使用 `Logger`）；
   - 所有 `catch` 块必须至少记录 `log.warn("...", t)` 并传入异常对象 `t`；
   - 全部新增类与 `public` 方法必须包含中文 JavaDoc，注释中严禁出现任何 AI 模型/工具名称水印与连续数字编号（如 `// 1.`）。
4. **T3 审查铁律**：
   - 每个 Task 编码完成后，**必须先通过 `Task Run` 执行编译并拿到 `exitCode=0` 的【编译证据】**，再派发独立 `implementation-auditor` 与 `logic-auditor` 子代理内审。

---

## 二、 Task 切分与详细步骤（共 2 个 Task）

### Task 1：沙盒免落盘底座、进程内验收引擎与道具(`0x0b`)/商店(`0x15`)两大标杆套件

#### Step 1.1：修改 5 个底层基础设施类（精确代码见 `06_design_contract.md` §四 Step 1.1）
1. [PlayerSaveCoordinator.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/helper/PlayerSaveCoordinator.java)：
   - 新增 `SANDBOX_PLAYER_ID_MIN = 900_000_000_000L` 与 `isSandboxPlayerId(long playerId)`；
   - 在 `Mutation#close`、`markDirty`、`preparing`、`submit` 中对沙盒玩家号段执行内存虚拟确认（`confirmedVersion = version`，清空 `changes`/`dirtyAt`/`snapshotAt`，直接返回已完成 `Receipt` 的 `Submission`，不调用 `writer.write`）。
2. [DAO.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/util/DAO.java)：
   - 在 `executeDbTaskList` 与 `execute` 入口检查 `SandboxExecutionGuard.isSandboxThreadMuted()` / `shouldBypassDaoMethod(method)`，写操作短路返回成功空 `Future`。
3. [PushService.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/core/push/PushService.java)：
   - 在两个 `pushMessage` 入口检查 `SandboxExecutionGuard.isSandboxThreadMuted() || messageQueue == null`，静默返回。
4. [RankService.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/module/rank/RankService.java)：
   - 在 `setScore`、`setScoreAsyncInternal`、`updateScore`、`updateScoreAsync` 入口检查 `PlayerSaveCoordinator.isSandboxPlayerId(playerId) || SandboxExecutionGuard.isSandboxThreadMuted()`，短路跳过 Redis 写入。
5. [PlayerHelper.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java)：
   - 在 `checkCondition(Player player, int condition)` 入口检查 `SandboxExecutionGuard.isConditionBypassEnabled(player.getPlayerId())`。

#### Step 1.2：新增 `cn.game.games.net.game.gm.acceptance` 核心包（13 个类）
按 `06_design_contract.md` §一.3 与 `DC-01`~`DC-06` 创建：
- `AcceptanceRunMode.java`
- `AcceptanceCaseStatus.java`
- `AcceptanceFixtureException.java`
- `AcceptanceCaseResult.java`
- `ModuleAcceptanceReport.java`
- `SandboxExecutionGuard.java`
- `SandboxResetter.java`
- `CostProvisioner.java`
- `ConditionSatisfier.java`
- `InProcessAcceptanceKit.java`（内置 `InlineSandboxProcessor` 兜底，支持无容器单测直跑 `ProtocolSimulationService` 并确保目标模块 `GameBaseHandler` 已注册到 `Dispatcher`）
- `AcceptanceContext.java`
- `ModuleAcceptanceSuite.java`
- `ModuleAcceptanceEngine.java`

#### Step 1.3：新增 `cn.game.games.net.game.gm.acceptance.suites` 两大标杆套件（2 个类）
按 `06_design_contract.md` `DC-07` 与 `DC-08` 创建：
- `ItemModuleAcceptanceSuite.java`（`0x0b` 道具使用 `ItemUse` 多态分支与 `ItemSell` 分解出售全表扫描）
- `ShopModuleAcceptanceSuite.java`（`0x15` 商店各协议契约与 `ShopItemManager`、`MonthCardManager`、`ChapterPacksManager`、`RechargeManager` 全配表购买扫描）

#### Step 1.4：编译验证与 Task 1 内审
- 运行编译留证：
  ```powershell
  & ./ai-sop.ps1 Task -Operation Run -Feature ModuleAcceptancePlatform -TaskId module-acceptance-v1 -Agent ANTIGRAVITY -NativeSessionId '<会话ID>' -Profile compile
  ```
- 编译成功后派发 `implementation-auditor` 与 `logic-auditor` 完成 Task 1 内审。

---

### Task 2：GM Web 工作台 API、前端诊断看板与 `ModuleAcceptancePlatformTest` 全量闭环验证

#### Step 2.1：扩展 Web 控制台服务与前端 `workbench.js`
1. [FeatureWorkbenchService.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/web/FeatureWorkbenchService.java)：
   - 在 `ModuleBuilder#toMap()` 中添加 `map.put("acceptanceSuite", ModuleAcceptanceEngine.getInstance().getSuiteSummary(this.moduleId));`。
2. [GmWebConsoleServer.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/web/GmWebConsoleServer.java)：
   - 在 `buildRouter` 中新增 `GET /gm-console/api/workbench/acceptance/suites` 与 `POST /gm-console/api/workbench/acceptance/run`（非生产使用 `Thread.startVirtualThread` 异步执行，生产模式硬阻断返回 `ErrorMsgEnum.production_gm_not_allow`）。
3. [workbench.js](file:///d:/work-all/game/server/game/src/main/resources/gm-console/workbench.js)：
   - 在模块卡片与模块详情页新增「🧪 功能契约验收 (CONTRACT)」、「📊 多态全量配表扫描 (MATRIX_SCAN)」、「🚀 一键全量验收 (ALL)」按钮、`runAcceptance` 方法、`branchCoverage` 徽章矩阵、失败诊断卡片与「🔄 单条重试」按钮。

#### Step 2.2：编写 `ModuleAcceptancePlatformTest.java` 单元测试
在 `game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java` 中实现 5 个 `@Test` 方法（方法名与 `05_test_coverage.json` 的 `automationCarrier` 严格一致）：
1. `testSkillSourceOfTruthAndDualSourceRules`（对应 `TC-MAP-01`）
2. `testSandboxPlayerVirtualConfirmSideEffectMuteAndLegacySaveCharacterization`（对应 `TC-MAP-02`，注意方法体内包含 `normalPlayerSaveAndBroadcast`、`MUTATE:POST /gm-console/api/workbench/acceptance/run` 字面量与 `reloadFresh` / `selectById` 存储再读验证，满足 T3 `CHARACTERIZATION` 门禁）
3. `testFiveStageMicroLoopFourStateAttributionCircuitBreakerAndProvisioners`（对应 `TC-MAP-03`）
4. `testItemAndShopAcceptanceSuitesDualTrackAndSingleCaseRetry`（对应 `TC-MAP-04`）
5. `testWorkbenchAcceptanceHttpApiProductionHardBlockAndLegacyCatalogCharacterization`（对应 `TC-MAP-05`，注意方法体内包含 `legacyProtoInvokeAndWorkbench`、`QUERY:GET /gm-console/api/workbench/modules` 字面量与 `reloadFresh` / `selectById` 存储再读验证，满足 T3 `CHARACTERIZATION` 门禁）

#### Step 2.3：执行测试、刷新 `04_change_impact.json` 摘要、完成审计与 `Task Complete`
1. 通过 `Task Run` 运行 `compile-tests` 与 `ModuleAcceptancePlatformTest`（携带 `-CaseIds @('TC-MAP-01','TC-MAP-02','TC-MAP-03','TC-MAP-04','TC-MAP-05')`）；
2. 将 `05_test_coverage.json` 中 5 个用例的 `status` 更新为 `"VERIFIED"`，运行 `ValidateTestCoverage`；
3. 运行 `Task -Operation Changes` 与 `Task -Operation ReviewImpact` 同步 `04_change_impact.json` 的 `changedFiles` 与 `changeSetDigest`；
4. 派发 Task 2 内审与收尾 `requesting-code-review`，通过后执行 `Task -Operation Complete`。
