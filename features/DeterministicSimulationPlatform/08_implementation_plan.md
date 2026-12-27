# 实现计划：`DeterministicSimulationPlatform`（第四步：单 JVM 确定性仿真底座 DST、并发模型检查与跨服形式化协议门禁）

- **Feature**: `DeterministicSimulationPlatform`
- **TaskId**: `phase4-deterministic-simulation-platform`
- **Tier**: `T3`（SDD 串行 Task 执行：每个 Task 独立完成「实现 → `Task Run compile` + `compile-tests` 真实编译证据 → 独立 `implementation-auditor` + `logic-auditor` 双内审 → 修复复编复审 → 通过后进入下一 Task」）
- **依据契约**: [01_server_rules.md](01_server_rules.md) · [06_design_contract.md](06_design_contract.md) · [07_design_review.md](07_design_review.md)（含 3 项实现期顺手吸纳 `MINOR`） · [05_test_plan.md](05_test_plan.md)

---

## Task 1：生产零开销 DST SPI 接缝与四大核心拦截点（`util` / `core` / `game`）

- **目标**：在不引入任何生产外部依赖、不改变 `.proto`/表结构/`PlayerData`、且确保第一阶段 `arch-guard` **零新增基线违例**的前提下，按单向依赖 `util → core → game` 完成四大核心基础设施的最小无损非生产仿真接缝，同时完整吸收 `07_design_review.md` 第 2 轮 3 项 `MINOR`。
- **受影响文件**：
  1. `util/src/main/java/cn/game/util/dst/DstNonProdGuard.java`（新增）：Fail-Closed 门禁，一次性 `AtomicReference#compareAndSet(null, checker)` 注册运行模式回调 + 3 级键序（`System.getProperty("server.run.mode")` → `System.getenv("SERVER_RUN_MODE")` → `System.getenv("server.run.mode")`）兜底，缺失/非法/生产/压测统一抛出 `IllegalStateException("DST_FORBIDDEN_IN_PROD")`。
  2. `util/src/main/java/cn/game/util/dst/LockSimulationHook.java` & `LockSimulationHooks.java`（新增）：`LockUtil` 全公开入口（含 `initLock` 与双重载 `lockAndRunAsync`）非生产 SPI 与 CAS 防嵌套注册表。
  3. `util/src/main/java/cn/game/util/DateUtil.java`（修改）：新增 `setFixedClock(LongSupplier)`（受 `DstNonProdGuard` 保护 + CAS 防嵌套）、`clearFixedClock(LongSupplier expected)`（CAS 卸载）、`isFixedClockActive()`（无异常只读）；`currentTimeMillis()` 首行优先读 `fixedClockSupplier`。
  4. `util/src/main/java/cn/game/util/LockUtil.java`（修改）：全部公开入口首行增加 `LockSimulationHooks.current()` 判空转发。
  5. `core/src/main/java/cn/game/core/dst/AsyncSimulationHook.java` & `AsyncSimulationHooks.java`（新增）。
  6. `core/src/main/java/cn/game/core/dst/RpcSimulationHook.java` & `RpcSimulationHooks.java`（新增）：含 `currentCallerServerId()`、`resolveObjectServerId(DistributedObjectType, long)`、`resolveProxy(...)`、`resolveAllProxies(...)`。
  7. `core/src/main/java/cn/game/core/base/ServerContext.java`（修改）：在 `instance` 字段之后静态块注册惰性回调（`<clinit>` 不调用 `getRunMode()`；回调内捕获 `RuntimeException` 记 `warn` + 异常对象并返回 `true`，落实 Round 2 MINOR #3）。
  8. `core/src/main/java/cn/game/core/util/AsyncUtils.java`（修改）：`awaitWithException` 与 `join` 首行接入 `AsyncSimulationHooks`；`await` 全 catch 分支与 `join` 异常出口均检测 `ArchitectureInvariantError.findInChain` 原样重抛。
  9. `core/src/main/java/cn/game/core/net/rpc/RpcFactory.java`（修改）：`getImpl` 在 `PointToPoint` blank `serverId` 校验之后、`VxHolder.rpcServiceAddr` 之前接入 `RpcSimulationHooks`；`Invocation#invoke` 与 `ByteBuddyInterceptor#intercept` 首行检测 `ArchitectureInvariantError.findInChain` 原样重抛。
  10. `game/src/main/java/cn/game/games/core/dst/DaoSimulationHook.java` & `DaoSimulationHooks.java`（新增）。
  11. `game/src/main/java/cn/game/games/net/game/helper/ServerHelper.java`（修改）：全量 `get*Proxy` 与 `getAllServerInterface` 在前置校验后、读取 `ActiveServerListManager`/`IdCache`/`isSandboxWithoutRpc` 之前接入 `RpcSimulationHooks`（`getGameServerProxy` 使用 `target = serverId.trim()` 与 `currentCallerServerId()` 比对防自调）。
  12. `game/src/main/java/cn/game/games/net/game/helper/PlayerSaveCoordinator.java`（修改）：新增 CAS `installSimulationOverride`/`uninstallSimulationOverride`、`shared()` 优先返回覆写；新增 8 参 package-private 构造重载接受可空 `Executor notifier`；**锁定 `timeout`/`finish` 原签名不变**，仅内部分支 `notifier != null ? notifier.execute(r) : Thread.startVirtualThread(r)` 且在 `finish` 中当 `notifier != null` 时跳过 `PaymentCapacityMonitor.publish(...)`（落实 Round 2 MINOR #1）；`start` 同步 `catch` 与 `onComplete` 异步失败双路径均优先检测 `ArchitectureInvariantError.findInChain` 跳过 `UNKNOWN` 降级与 `freezePayment` 原样透传（落实 Round 2 MINOR #2）。
  13. `game/src/main/java/cn/game/games/util/DAO.java`（修改）：全量公开入口按 `RequestInvariantAuditor.recordDaoOperation` → `DaoSimulationHooks` → `SandboxExecutionGuard` / `submitAsync` 次序转发（`insert`/`insertOrUpdate`/`update`/`insertBatch` 在 DST 态先执行 `beforeSave()`；保持 `submitAsync`/`enqueueToOwnerLane` 原签名不变）。
- **验证与准入**：
  - `Task Run -Profile compile` + `compile-tests` + `arch-guard` + `state-integrity` 全部通过；
  - 派发独立 `implementation-auditor` + `logic-auditor` 双内审并全绿。

---

## Task 2：单 JVM 确定性仿真核心底座（`DeterministicClusterSim`）、模拟存储/锁/RPC 与标杆测试（`TC-DST-01`~`TC-DST-04`, `TC-DST-06`）

- **目标**：在 `game/src/test/java` 构建零外部运行依赖的完整 DST 引擎、混沌注入器、5 切点断电冷重载 `SimulatedDB`、同包 `PlayerSaveSimulationBridge` 与 `DeterministicSimulationPlatformTest` 核心校准套件。
- **受影响文件**：
  1. `game/src/test/java/cn/game/games/core/dst/`：
     - `DeterministicSimClock.java`、`DeterministicRandomStream.java`、`SimTraceEvent.java`、`SimTraceRecorder.java`、`DeterministicDeadlockException.java`
     - `ChaosFaultKind.java`、`PowerLossCutPoint.java`、`SimChaosPolicy.java`
     - `DeterministicScheduler.java`（单 `seed` 优先队列事件泵、协作挂起/恢复、`maxSteps`/`maxVirtualMillis`/虚拟死锁 Fail-Closed 检测、`ArchitectureInvariantError` 透传）
     - `SimulatedDB.java`（主表真实 `CborSnappyUtil.compress`/`decompress` 提交库 + 独立表行库 + 跨服账本 + 切点崩溃屏障）
     - `SimulatedLockManager.java`（实现 `LockSimulationHook`，含仿真 `RLock`（含 `unlockAsync(long)`）与 `RFuture<Boolean>` 适配、虚拟时钟租约、竞争、重入、模拟 KV 批读与 `unlock(null)` 空操作）
     - `DeterministicRpcTransport.java`（实现 `RpcSimulationHook`，JDK 25 `ScopedValue<SimNodeIdentity>` 绑定节点身份、支持 JDK Proxy + ByteBuddy 类代理、延迟/乱序/分区/`COMMITTED_BUT_TIMEOUT` 混沌）
     - `SimulatedDaoBackend.java`（实现 `DaoSimulationHook`，单实体 FIFO 虚拟队列 + 排空栅栏 + 衔接 `SimulatedDB`）
     - `SimNode.java`、`DeterministicClusterSim.java`（`AutoCloseable`，禁沙盒号段 Fail-Closed、构造中途异常局部逆序回滚、`crashAndColdBoot`、`close()` 分步逆序清理）
     - `DeterministicSimulationPlatformTest.java`（`TC-DST-01`、`TC-DST-02`、`TC-DST-03`、`TC-DST-04`、`TC-DST-06`，支持 `-Ddst.replay.seed`）
  2. `game/src/test/java/cn/game/games/net/game/helper/PlayerSaveSimulationBridge.java`（同包桥接 `PlayerSaveCoordinator` 8 参构造与 `SimulatedDB`）。
- **验证与准入**：
  - `Task Run -Profile compile` + `compile-tests` + 定向执行 `DeterministicSimulationPlatformTest` 全部通过；
  - 派发独立 `implementation-auditor` + `logic-auditor` 双内审并全绿。

---

## Task 3：底层共享内存并发模型检查（Lincheck JDK 25 兼容实测 / 等价确定性交错检查器与 `TC-DST-05`）

- **目标**：先在 `game/pom.xml` `test` scope 实测 JetBrains Lincheck 在 JDK 25（classfile 69）下的真实编译与运行能力；若兼容则以 Lincheck 运行，若实测上游不兼容则移除不兼容依赖、留存实测诊断并启用同包 JDK 25 等价确定性并发交错模型检查器 `ConcurrencyModelCheckHarness`，完成 `PlayerSaveCoordinator` 与 `ActorMailbox` 正反例双边校准并接入 `TC-DST-05`。
- **受影响文件**：
  1. `game/pom.xml`（实测 Lincheck 兼容性，仅在 JDK 25 实测兼容时保留 `test` scope 依赖）。
  2. `game/src/test/java/cn/game/games/core/dst/concurrency/ConcurrencyModelCheckHarness.java`（模型检查引擎、顺序线性一致性预言机与反例轨迹报告）。
  3. `game/src/test/java/cn/game/games/net/game/helper/PlayerSaveCoordinatorConcurrencySpec.java`（同包并发正例与故意竞态反例）。
  4. `game/src/test/java/cn/game/core/execute/ActorMailboxConcurrencySpec.java`（同包并发正例与故意竞态反例）。
  5. `game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java`（补充 `TC-DST-05` 断言）。
- **验证与准入**：
  - `Task Run -Profile compile` + `compile-tests` + 运行全量 `DeterministicSimulationPlatformTest`（6/6 通过）；
  - 派发独立 `implementation-auditor` + `logic-auditor` 双内审并全绿。

---

## Task 4：Quint 跨服形式化规约模板与参考模型、`dst-gate` Profile、契约脚本扩展与三层文档同步（`TC-DST-07`）

- **目标**：落地 Quint 形式化模板与跨服 `COMMITTED_BUT_TIMEOUT` 参考模型、双模式校验脚本、扩展 `check-design-contract.ps1`、注册 `dst-gate` Profile、编写 `dst-contract.tests.ps1` 接入 `tooling.tests.ps1`，并同步 `.ai-workspace` 与 `.ai-specs` 文档。
- **受影响文件**：
  1. `.ai-workspace/templates/quint-protocol-starter.qnt`（新增）
  2. `.ai-specs/features/DeterministicSimulationPlatform/models/cross_server_idempotent_transfer.qnt`（新增）
  3. `.ai-workspace/scripts/check-quint-spec.ps1`（新增）
  4. `.ai-workspace/scripts/check-design-contract.ps1`（修改：无损扩展 `dst-target` 与 `quint-spec` 校验）
  5. `.ai-workspace/scripts/run-dst-gate.ps1`（新增）
  6. `.ai-workspace/context/test-suites/dst-gate.json`（新增）
  7. `.ai-workspace/context/verification-commands.json`（修改：注册 `dst-gate`）
  8. `.ai-workspace/scripts/dst-contract.tests.ps1`（新增）& `.ai-workspace/scripts/tooling.tests.ps1`（修改：接入回归）
  9. `.ai-workspace/context/project-tooling.md`、`state-integrity-testing.md`、`README.md` 与 `.ai-specs/README.md`（同步更新）。
- **验证与准入**：
  - 全量 10 Profile 验证（`compile`、`compile-tests`、`dst-gate`、`arch-guard`、`mutation-gate`、`state-integrity`、`module-acceptance-platform`、`workspace-syntax`、`workspace-contract`、`workspace-script-tests`）；
  - 独立 `implementation-auditor` + 最终收尾 `requesting-code-review` → 更新 `05_test_coverage.json` 为 `VERIFIED` + `ValidateTestCoverage` → 逐仓核对分支并按 `auto-push` 策略分仓 `commit` & `push` → `Task Complete`。
