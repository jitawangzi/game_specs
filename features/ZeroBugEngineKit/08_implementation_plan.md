# 实现计划：`ZeroBugEngineKit`（第七章 Wave 1 / S2）

- **Feature**: `ZeroBugEngineKit`
- **TaskId**: `wave1-s2-client-view-oracle`
- **Tier**: `T3`（SDD 分 Task 串行推进：每 Task 实现 → 编译证据 → `implementation-auditor` + `logic-auditor` 双独立内审 → 通过后推进下一 Task）
- **依据契约**：[01_server_rules.md](01_server_rules.md) · [06_design_contract.md](06_design_contract.md)（`PASS`：[07_design_review.md](07_design_review.md)） · [05_test_plan.md](05_test_plan.md) · [05_test_coverage.json](05_test_coverage.json)
- **多仓红线**：独占 `server.git` 与 `.ai-specs/features/ZeroBugEngineKit/`；严禁修改 `.ai-workspace/`、`.ai-sop/`、`.ai-stack/`、`protocol/`、`pom.xml` 或 `arch-guard-baseline.json`。

---

## Task 1：生产基类内生不变量钩子、双框架触发点与 `ShopModule` 标杆接入

- **目标条款**：`DC-01`、`DC-02`、`DC-03`、`DC-04`、`DR-01`、`DR-03`、`DR-04`
- **独占修改文件（4 个生产文件）**：
  1. `game/src/main/java/cn/game/games/core/BasePlayerModule.java`
  2. `game/src/main/java/cn/game/games/core/guard/RequestInvariantAuditor.java`
  3. `game/src/main/java/cn/game/games/net/game/helper/PlayerDataSnapshot.java`
  4. `game/src/main/java/cn/game/games/net/game/module/shop/ShopModule.java`
- **执行 Steps**：
  1. 在 `BasePlayerModule` 新增默认空钩子 `public void checkModuleInvariants() {}`（零新增字段，补齐中文 JavaDoc 说明只读契约与非生产触发时机）。
  2. 在 `RequestInvariantAuditor` 新增常量 `CODE_MODULE_INVARIANT_VIOLATION = "MODULE_INVARIANT_VIOLATION"`，提取共用 `logRateLimitedDevViolation(String bucketKey, String invariantCode, long playerId, String summary, Throwable error)`（保留 `Throwable` 堆栈），落地 `verifyModuleInvariants(Player, String)` 与 `verifyModuleInvariants(Player, GuardEnforcementMode, String, int)`（首行 `PRODUCTION`/`PRESSURE`/`null`/`DISABLED` 短路；`GM_AND_INSPECT` 只读豁免；仅遍历 `isInitializedForGuard() == true`；`VirtualMachineError` 原样重抛；`ArchitectureInvariantError.findInChain` 原错穿透；其他异常封装为 `MODULE_INVARIANT_VIOLATION`；`FAIL_FAST` 记 `error` 后抛，`WARN_ONLY` 遍历全部违背模块逐一限频记 `error` 不中断）；并在 `endRequestAndVerify` 的 `verifyDualDomainPersistence(session)` 之后调用 `verifyModuleInvariants(session.player, session.enforcementMode, "REQUEST_END", session.msgId)`。
  3. 在 `PlayerDataSnapshot#captureInternal` 中 `source.beforeSave()` 之后、`CborSnappyUtil.compress(player.getModules())` 之前，仅当 `runMode != null && !runMode.isProduction() && !runMode.isPressure()` 时调用 `RequestInvariantAuditor.verifyModuleInvariants(player, GuardEnforcementMode.resolveRequestMode(runMode), "PLAYER_DATA_SNAPSHOT", 0)`，确保违背时阻断压缩且不执行 `source.setModules(null)`。
  4. 在 `ShopModule` 覆写 `checkModuleInvariants()`，依次只读校验：① `shopItemsMap` 非空条目、`itemBuyTimes >= 0`、`ShopItemManager.instance() != null` 时核验 `ShopItemQuota` 上界；② `freeOpenBoxCount >= 0`、`GlobalConst.BoxAdvertNum > 0` 时核验上界、`lastFreeOpenBoxTime >= 0`；③ `heishiRefreshTimesMap` 全部条目非空且 `>= 0`；④ `fundPassRewardsMap` 全部列表引用非空、元素非空且无重复 ID（合法空列表 `[]` 零误报）。
  5. 运行宿主生产编译 `mvn -B -DskipTests compile` 留存【编译证据】，并通过独立 `implementation-auditor` 与 `logic-auditor` 双重内审。

---

## Task 2：S8 轻量 SPI 预留、通用三态视图预言机、本服薄适配与商店 `0x15` 正反例校准

- **目标条款**：`DC-05`、`DC-06`、`DC-07`、`DR-01`、`DR-02`、`DR-03`、`DR-04`、`TW-01`、`TW-02`、`TW-03`
- **独占新增文件（15 个测试文件）**：
  - `spi/`（6 文件，零业务依赖）：
    1. `game/src/test/java/cn/game/games/core/guard/spi/ClockAndRngSpi.java`
    2. `game/src/test/java/cn/game/games/core/guard/spi/ActorScopeSpi.java`
    3. `game/src/test/java/cn/game/games/core/guard/spi/ProtocolDispatchResult.java`
    4. `game/src/test/java/cn/game/games/core/guard/spi/ProtocolAndViewSpi.java`
    5. `game/src/test/java/cn/game/games/core/guard/spi/PersistenceAndFaultSpi.java`
    6. `game/src/test/java/cn/game/games/core/guard/spi/SwarmConfigSpi.java`
  - `view/` 通用引擎（4 文件，零业务依赖）：
    7. `game/src/test/java/cn/game/games/core/guard/view/ClientViewFolder.java`
    8. `game/src/test/java/cn/game/games/core/guard/view/ClientViewDiffer.java`
    9. `game/src/test/java/cn/game/games/core/guard/view/TriStateComparisonReport.java`
    10. `game/src/test/java/cn/game/games/core/guard/view/ClientViewEquivalenceOracle.java`
  - `host/` 本服薄适配（4 文件，全部入口首行 Fail-Closed）：
    11. `game/src/test/java/cn/game/games/core/guard/host/HostGuardPreconditions.java`
    12. `game/src/test/java/cn/game/games/core/guard/host/HostClockAndRngAdapter.java`
    13. `game/src/test/java/cn/game/games/core/guard/host/HostActorScopeAdapter.java`
    14. `game/src/test/java/cn/game/games/core/guard/host/HostProtocolAndViewAdapter.java`
  - 握手锁定校准入口（1 文件）：
    15. `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java`
- **执行 Steps**：
  1. 严格按握手文档第三节与 `DC-05` 落地 `spi/` 6 个文件（`ProtocolDispatchResult` 显式校验 `pushes` 无 `null` 元素再 `List.copyOf`；零 `import static`；零业务/协议/util/slf4j 依赖）。
  2. 按 `DC-06` 落地 `view/` 4 个引擎文件（`DefaultStructuralViewDiffer` 支持 `MAX_DIFF_DEPTH=32`、环检测、带类型键排序与 Protobuf `map` 字段展开比对；`ClientViewEquivalenceOracle` 严格按 `assertEntityInvariants` → `View B` → `View C` 核验并精确标记 `VIEW_A_VS_B_MISMATCH` / `VIEW_B_VS_C_MISMATCH` / `VIEW_A_VS_C_MISMATCH`）。
  3. 按 `DC-07` 与 `DR-01` 落地 `host/` 4 个薄适配文件（全部入口首行 `HostGuardPreconditions`；`HostClockAndRngAdapter` 复用 `DateUtil.addTimeOffsetMillis` / `setFixedClock` / `clearFixedClock` 与唯一时钟真源；`HostActorScopeAdapter#evictEntity` 与 `PlayerStatefulContext#close()` 双向幂等；`HostProtocolAndViewAdapter` Fail-Fast 要求 `player.getGameClient() != null`，经单实体锁 `entityDispatchLocks` + 真实 `Dispatcher` + `GameClient.pushThreadLocalCapture` + `PbProtocol.parsersMap` 还原原始 Protobuf `Message`，`sendProtocolConcurrent` 在门闩前单次对齐时钟并设 3s/15s 有界超时，冷重载强校验 `reloaded != oldPlayer`）。
  4. 按 `TW-01`/`TW-02` 落地 `ClientViewOraclePlatformTest` 全部 7 个 `@Test` 用例（含 `ShopClientView` 对 `PlayerExpLevelPush_01100050` 判空跳过经验累加、`RewardShowPush_55002501` 忽略、`GoodsUpdatePush_55003501` 归零 `items` 移键/`assets` 留 `0L`、`NewDay` 冷却折算与无条件 `dailyIntegral`/`DailyPoint` 置 `0L`、兼容仓库根与 `game/` 双路径零耦合扫描）。
  5. 运行 `mvn -B -DskipTests test-compile` 与定向 `ClientViewOraclePlatformTest`（经 `.ai-stack/scripts/run-jvm-tests.ps1`）留存【编译证据】，并通过独立 `implementation-auditor` 与 `logic-auditor` 双重内审。

---

## 收尾验证与分仓交付顺序

1. 通过 `ai-sop.ps1 Task -Operation Run` 依次执行留证：`compile`、`compile-tests`、定向 `ClientViewOraclePlatformTest`（绑定 `TC-ZBK-01`~`TC-ZBK-07`）、`arch-guard`、`stateful-pbt`、`state-integrity`、`module-acceptance-platform`。
2. 执行 `workflow-state.ps1 -Operation ValidateTestCoverage -TaskId wave1-s2-client-view-oracle` 确认 `VALID`。
3. 派发独立 `requesting-code-review` 终审整体实现与规范一致性。
4. 核对 `git status` 确认 `.ai-workspace/`、`.ai-sop/`、`.ai-stack/`、`protocol/` 零改动；在 ACTIVE 会话内分别对 `server.git`（分支 `0bugB`）与 `.ai-specs.git`（仅 `.ai-specs/features/ZeroBugEngineKit/`）完成 `commit` & `push`（遵循 `vcsDeliveryPolicy: auto-push`），再执行 `ai-sop.ps1 Task -Operation Complete`。
