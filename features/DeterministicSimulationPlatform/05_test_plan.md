# 测试计划：`DeterministicSimulationPlatform`（零缺陷质量铁笼 — 第四步：单 JVM 确定性仿真底座 DST、并发模型检查与跨服形式化协议门禁）

- **Feature**: `DeterministicSimulationPlatform`
- **TaskId**: `phase4-deterministic-simulation-platform`
- **Tier**: `T3`
- **依据需求**: [01_server_rules.md](01_server_rules.md)（`BR-01`~`BR-06`、`EX-01`~`EX-05`、`AC-01`~`AC-06`）
- **依据设计**: [06_design_contract.md](06_design_contract.md)（`DC-01`~`DC-08`、`DR-01`~`DR-03`、`TW-01`~`TW-02`、`STM-01`~`STM-09`、`INV-01`~`INV-06`、`PFS-01`~`PFS-04`）
- **设计审查**: [07_design_review.md](07_design_review.md)（`PASS_WITH_WARNINGS`，含 3 项实现期顺手吸纳 `MINOR`）

---

## 一、 测试范围与自动化载体映射

| Case ID | 覆盖条款 (`01` + `06`) | 优先级 | 测试类型 | 自动化载体 (`automationCarrier`) |
|---|---|---|---|---|
| `TC-DST-01` | `BR-01`, `BR-02`, `AC-01`, `DC-01`, `DC-03`, `TW-01` | P0 | `FUNCTIONAL`, `BOUNDARY`, `STATE_TRANSITION` | `game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testDeterministicSameSeedReplayAndCrossSeedExploration` |
| `TC-DST-02` | `BR-02`, `BR-03`, `AC-02`, `DC-03`, `TW-01` | P0 | `FUNCTIONAL`, `NEGATIVE`, `CONCURRENCY`, `STATE_TRANSITION` | `game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testAsyncAwaitAndLockSuspensionChaosCalibration` |
| `TC-DST-03` | `BR-02`, `BR-03`, `AC-03`, `DC-04`, `DR-03`, `TW-01` | P0 | `FUNCTIONAL`, `NEGATIVE`, `IDEMPOTENCY`, `CONCURRENCY` | `game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testCrossServerRpcCommittedButTimeoutAndPartitionChaos` |
| `TC-DST-04` | `BR-02`, `BR-03`, `AC-03`, `DC-05`, `TW-01` | P0 | `FUNCTIONAL`, `RECOVERY`, `NEGATIVE`, `STATE_TRANSITION` | `game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testFiveCutpointPowerLossCrashAndColdReloadRecovery` |
| `TC-DST-05` | `BR-04`, `EX-05`, `AC-04`, `DC-06`, `TW-01` | P0 | `CONCURRENCY`, `NEGATIVE`, `BOUNDARY` | `game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testSharedMemoryConcurrencyModelCheckingCalibration` |
| `TC-DST-06` | `BR-06`, `EX-01`, `EX-02`, `EX-03`, `EX-04`, `AC-06`, `DC-02`, `DC-08`, `DR-01`, `DR-02`, `TW-01` | P0 | `NEGATIVE`, `COMPATIBILITY`, `RECOVERY` | `game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testFailClosedProdShortCircuitDeadlockInvariantPassthroughAndCleanup` |
| `TC-DST-07` | `BR-05`, `BR-06`, `EX-05`, `AC-05`, `AC-06`, `DC-07`, `DC-08`, `TW-02` | P0 | `FUNCTIONAL`, `NEGATIVE`, `COMPATIBILITY` | `.ai-workspace/scripts/dst-contract.tests.ps1#Invoke-DstContractRegressionTests` |

---

## 二、 详细测试用例定义（`TC-DST-01` ~ `TC-DST-07`）

### TC-DST-01 同 `seed` 连续三次比特级确定性重放与跨 `seed` 分支差异性证明
<!-- meta: { "id": "TC-DST-01", "title": "同 seed 连续三次比特级确定性重放与跨 seed 分支差异性证明", "covers": ["BR-01", "BR-02", "AC-01", "DC-01", "DC-03", "TW-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testDeterministicSameSeedReplayAndCrossSeedExploration" } -->
- **Setup**:
  - 构造包含 `Login`、`GameServer-1`、`GameServer-2`、`CrossServer-1`、`SimulatedDB` 与 `SimulatedLockManager` 的单 JVM `DeterministicClusterSim` 拓扑；
  - 配置固定初始虚拟时间基准（如 `2026-01-15 23:59:50`）、启用 `DateUtil` 固定时钟覆盖、`Rnd` 受控随机流、分布式锁租约过期、跨服 RPC 延迟与乱序混沌策略；
  - 准备固定种子 `seedA = 20261227L` 与差异种子 `seedB = 948271L`。
- **When**:
  - 使用同一 `seedA` 连续执行 3 次完整多节点混沌仿真（每次各自打开全新 `DeterministicClusterSim` 并在 `try-with-resources` 中关闭）；
  - 再使用 `seedB` 执行 1 次相同工作负载仿真；
  - 采集每次运行的 `SimTraceRecorder#traceDigest()`、虚拟时间戳序列、锁租约到期记录与终态序列化快照。
- **Then**:
  - protocol: 内部仿真引擎测试，不涉及对外 Protobuf 新增协议（`N_A`）
  - serverState: `seedA` 三次运行的 `traceDigest()`、`virtualTimestampSequence`、锁竞争结果与节点终态快照完全相等（`run1 == run2 == run3`）；`DateUtil.currentTimeMillis()` 在未显式推进虚拟时钟期间零漂移；`seedB` 的轨迹摘要与 `seedA` 不同（证明多种子探索有效）
  - sideEffects: 全程未调用真实 `Thread.sleep` 或真实网络/Redis，总耗时在数秒内；每次仿真结束后 `DateUtil.isFixedClockActive() == false` 且 `Rnd.isControlledRandomEnabled() == false`
  - regression: `LockUtil#initLock`、`tryLockSync`、`tryLockNoWait`、`acquire`、`lockAsync`、`lockAndRunAsync`（含无 Redis 模拟 KV 批读）与 `unlock(null)` 均按虚拟时钟语义正确工作

### TC-DST-02 异步 `AsyncUtils.await` 与 `LockUtil` 挂起窗口重入/跨日/保存混沌双边校准
<!-- meta: { "id": "TC-DST-02", "title": "异步 AsyncUtils.await 与 LockUtil 挂起窗口重入/跨日/保存混沌双边校准", "covers": ["BR-02", "BR-03", "AC-02", "DC-03", "TW-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testAsyncAwaitAndLockSuspensionChaosCalibration" } -->
- **Setup**:
  - 构造业务对照夹具（使用非沙盒真实号段玩家 ID，如 `10001L`）：
    1. **缺陷样本**：在 `AsyncUtils.await` / `LockUtil` 挂起前读取玩家货币与每日限购计数，挂起恢复后未重检前置状态与周期锚点即直接发奖扣费；
    2. **修复样本**：挂起恢复后在玩家串行域内重新校验余额、周期锚点（`00:00` 自然日 `NewDay` 与 `05:00` 业务日 `NewDay5`）与幂等占位状态后再提交变更；
  - 配置混沌策略：在 `AsyncUtils.await` 与 `LockUtil` 挂起窗口注入并发重复请求、`00:00`/`05:00` 跨天时钟跃迁事件、后台保存快照捕获与断线重登事件。
- **When**:
  - 对缺陷样本运行多 `seed` 混沌搜索直至捕获首个守恒不变量违背（`INV-02`），记录失败 `seed` 并单独重放该 `seed` 验证 100% 必现；
  - 对修复样本连续执行 `>= 500` 个不同 `seed`（当 `-Ddst.replay.seed` 指定时优先精确重放该单种子）。
- **Then**:
  - protocol: 内部仿真引擎对照夹具测试，无新增对外协议（`N_A`）
  - serverState: 缺陷样本在搜索窗口内必被捕获（`CONCURRENT_REENTRANCY` / `STALE_SNAPSHOT_ACROSS_LOCK` / 跨日计数越界），且失败诊断包含 `seed`、虚拟时间事件轨迹与一键重放命令，单独重放该 `seed` 100% 稳定复现同一违背；修复样本在连续 `>= 500` 个 `seed` 下全部满足 `INV-02`（`扣减净额 == 单价 × 发奖次数` 且 `0 <= 周期计数 <= 周期上限`）
  - sideEffects: 挂起窗口虚拟超时确定性触发 `TimeoutException`，不阻塞真实物理时钟；后台保存与断线重登事件均在虚拟时钟推进中完成
  - regression: `DateUtil.getDay()`（自然日）与 `DateUtil.getDayCustom()`（05:00 业务日）在仿真虚拟时钟跃迁下严格区分，零串轨

### TC-DST-03 单 JVM 多节点跨服 RPC `COMMITTED_BUT_TIMEOUT`、乱序与分区混沌校验
<!-- meta: { "id": "TC-DST-03", "title": "单 JVM 多节点跨服 RPC COMMITTED_BUT_TIMEOUT、乱序与分区混沌校验", "covers": ["BR-02", "BR-03", "AC-03", "DC-04", "DR-03", "TW-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testCrossServerRpcCommittedButTimeoutAndPartitionChaos" } -->
- **Setup**:
  - 在 `DeterministicClusterSim` 内注册 `Login-1`、`GameServer-1`、`GameServer-2`、`CrossServer-1` 四逻辑节点及对象路由表，通过 `ServerHelper`（`getCrossActivityProxy`、`getGuildProxy`、`getPlayerProxy`、`getPlayerNodeProxy`、`getGameServerProxy`、`getRemoteLoginInterfaceProxy`、`getAllServerInterface`）与 `RpcFactory.getImpl` 发起跨服调用；
  - 准备两组跨服资产转移/交易协议实现：① 缺幂等键的反例实现（超时后盲目重试导致远端重复入账双花）；② 带 `txId` 幂等键、超时未知态核对与安全补偿的正例实现。
- **When**:
  - 启用跨服 RPC 混沌矩阵（可控虚拟延迟、消息乱序、单/双向网络分区丢包与 `COMMITTED_BUT_TIMEOUT`——远端真实执行提交至 `SimulatedDB` 但向调用方返回 `TimeoutException`）；
  - 对非幂等反例运行混沌探索验证必现双花告警；对幂等正例连续执行 `>= 300` 个混沌 `seed`，并额外验证 `ServerHelper` 自调拒绝（`getGameServerProxy(self)`）、非法 `activityUid <= 0` 与路由缺失抛 `CrossActivityRouteMissingException`。
- **Then**:
  - protocol: 复用既有内部 RPC 接口代理，不修改 `.proto`（`N_A`）
  - serverState: 非幂等反例稳定检出 `INV-03` 违背（双花/总账失衡）；幂等正例在 `>= 300` 个混沌 `seed` 下全部保持全服资产总账严格守恒（`sum(GameNode) + sum(CrossNode) == initialTotal` 且每笔 `txId` 至多入账一次）；单 JVM 内不同 `SimNode` 经 `ScopedValue<SimNodeIdentity>` 正确识别调用方身份，不误回退 `isSandboxWithoutRpc` 本地单例
  - sideEffects: `COMMITTED_BUT_TIMEOUT` 场景下远端 `SimulatedDB` 确切提交记录且调用方收到 `TimeoutException`；`ServerHelper` 边界参数校验与既有生产语义一致
  - regression: 关闭 DST 会话后 `RpcSimulationHooks.current() == null`，`ServerHelper` 100% 恢复原有解析路径

### TC-DST-04 五切点“拔电源”崩溃与 `CborSnappyUtil` 主表 / `DAO` 独立表冷重载恢复验证
<!-- meta: { "id": "TC-DST-04", "title": "五切点拔电源崩溃与 CborSnappyUtil 主表 / DAO 独立表冷重载恢复验证", "covers": ["BR-02", "BR-03", "AC-03", "DC-05", "TW-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testFiveCutpointPowerLossCrashAndColdReloadRecovery" } -->
- **Setup**:
  - 构造使用真实非沙盒玩家号段（如 `20001L`，验证登记沙盒号段 `>= 900_000_000_000L` 或 `MEMORY_ONLY_SANDBOX_IDS` 时 `DeterministicClusterSim` 立即抛 `IllegalArgumentException`）的仿真集群；
  - 通过 `PlayerSaveSimulationBridge`（同包 `cn.game.games.net.game.helper`）将 `PlayerSaveCoordinator` 覆写桥接至 `SimulatedDB`（主表走真实 `CborSnappyUtil.compress`/`decompress`）与 `DeterministicScheduler` 确定性通知器；将 `DAO`（写/读/批量/自定义任务/`flushAsync`/`flushSync`/`flushAllAsync`/`flushAll`）经 `DaoSimulationHooks` 接入 `SimulatedDB` 独立表区。
- **When**:
  - 依次在 5 个关键副作用切点触发 `crashAndColdBoot("GameServer-1")`：① `AFTER_DEDUCT`（扣费后未落库）、② `AFTER_REWARD`（发奖后未落库）、③ `BEFORE_MAIN_SAVE`（主表快照暂存未提交）、④ `BEFORE_STANDALONE_DAO`（主表已提交但独立表写未落盘）、⑤ `AFTER_COMMIT_BEFORE_RESPONSE`（主表与独立表均已 `COMMIT` 但协议回包前崩溃）；
  - 每次崩溃后销毁旧节点全部内存对象与暂存写，创建全新节点仅从 `SimulatedDB` 已提交字节经 `CborSnappyUtil.decompress` 与独立表冷读恢复玩家状态，随后重放同一幂等业务请求并执行 `DAO.flushAll`。
- **Then**:
  - protocol: 内部保存与独立表恢复仿真，无新增对外协议（`N_A`）
  - serverState: 切点 ①②③ 未提交内存修改 100% 随崩溃丢弃，冷启恢复为上次已提交快照；切点 ④ 冷启后重放/补偿路径幂等补齐独立表行且不重复扣费发奖；切点 ⑤ 冷启后已提交状态 100% 完整保留（`CborSnappyUtil.decompress` 反序列化字段与提交前完全一致），重放同一幂等请求不产生双倍发奖；沙盒玩家号段尝试注册必抛 `IllegalArgumentException`
  - sideEffects: 仿真期间 `PlayerSaveCoordinator` 与 `DAO` 未产生真实数据库/Spring 容器访问与逃逸虚拟线程，`PaymentCapacityMonitor` 未被唤醒；`DAO.flushAsync`/`flushAll` 精确排空模拟 FIFO 写队列
  - regression: `RequestInvariantAuditor` 仍先于 `DaoSimulationHooks` 记录全部 DAO 写操作；`close()` 后 `PlayerSaveCoordinator.shared()` 恢复原单例

### TC-DST-05 底层共享内存并发组件模型检查双边校准（`PlayerSaveCoordinator` 与 `ActorMailbox`）
<!-- meta: { "id": "TC-DST-05", "title": "底层共享内存并发组件模型检查双边校准（PlayerSaveCoordinator 与 ActorMailbox）", "covers": ["BR-04", "EX-05", "AC-04", "DC-06", "TW-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testSharedMemoryConcurrencyModelCheckingCalibration" } -->
- **Setup**:
  - 加载同包并发规约 `PlayerSaveCoordinatorConcurrencySpec`（`game/src/test/java/cn/game/games/net/game/helper/`）与 `ActorMailboxConcurrencySpec`（`game/src/test/java/cn/game/core/execute/`）；
  - 按 `DC-06` 实测结果确定模型检查引擎模式（Lincheck 兼容时启用 Lincheck，若 JDK 25 classfile 69 不兼容则留存实测诊断并启用等价确定性并发交错模型检查器 `ConcurrencyModelCheckHarness`）；
  - 为两个目标组件各自准备：① 生产真实实现正例；② 故意注入并发竞态缺陷（如缺少代次校验允许旧消费者覆盖新代次、或忽略活动 `Mutation` 提前释放/覆盖 `UNKNOWN`）的对照反例。
- **When**:
  - 对 `PlayerSaveCoordinator` 并发交错执行 `beginMutation` / `submit` / `finish(COMMITTED/UNKNOWN/NOT_WRITTEN)` / `release` / `status` 操作序列，校验线性一致性与状态机不变量（`INV-05`）；
  - 对 `ActorMailbox` 并发交错执行 `offerTask` / `pollTask` / `compareAndSetProcessing` / `enterProcessing` / `finishProcessing` / `retireIfIdle`，校验同刻至多 1 消费者、消费权代次单调递增与退役后拒新任务；
  - 对两组故意注入竞态的反例运行同一模型检查器。
- **Then**:
  - protocol: 纯共享内存并发原语检查，无对外协议（`N_A`）
  - serverState: `PlayerSaveCoordinator` 与 `ActorMailbox` 生产实现 100% 通过全部交错组合与线性一致性预言机校验；两组故意竞态反例均 100% 被模型检查器抓出违例并输出最小反例交错轨迹与复现 `seed`
  - sideEffects: 模型检查器诚实输出当前运行引擎模式（`LINCHECK` 或 `JDK25_DETERMINISTIC_INTERLEAVING` + JDK 25 兼容诊断），绝不静默跳过
  - regression: `PlayerSaveCoordinator` 与 `ActorMailbox` 生产类 `public` API 零不必要扩容，既有 `state-integrity` 与 `java-unit-smoke` 不受影响

### TC-DST-06 Fail-Closed 安全门禁（`PRODUCTION`/`PRESSURE` 硬拒、防嵌套、虚拟死锁、`ArchitectureInvariantError` 透传与零残留）
<!-- meta: { "id": "TC-DST-06", "title": "Fail-Closed 安全门禁（PRODUCTION/PRESSURE 硬拒、防嵌套、虚拟死锁、ArchitectureInvariantError 透传与零残留）", "covers": ["BR-06", "EX-01", "EX-02", "EX-03", "EX-04", "AC-06", "DC-02", "DC-08", "DR-01", "DR-02", "TW-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/dst/DeterministicSimulationPlatformTest.java#testFailClosedProdShortCircuitDeadlockInvariantPassthroughAndCleanup" } -->
- **Setup**:
  - 记录并保留当前 `server.run.mode` 属性（`TEST`），确保测试在 `finally` 还原 `TEST` 并调用 `ServerContext.getInstance().setRunMode()`；
  - 构造以下 5 类安全门禁探针场景：
    1. 将 `server.run.mode` 依次切换为 `PRODUCTION`、`PRESSURE` 与非法值 `INVALID_MODE` 并调用无参 `ServerContext.getInstance().setRunMode()`；
    2. 尝试嵌套打开第二个 `DeterministicClusterSim`，以及在外层已激活 `DateUtil.setFixedClock` 或 `Rnd.setControlledRandomSeed` 时打开 `DeterministicClusterSim`；
    3. 构造相互等待永不完成的两个 `Promise` 触发虚拟死锁，以及构造无限循环定时事件触发 `maxSteps` 上限；
    4. 分别在 `AsyncUtils.await`（`Future.failedFuture`）、`AsyncUtils.join`、`RpcFactory` 代理调用、`PlayerSaveCoordinator#start`（同步抛出与异步失败 `Future` 双路径）以及 `SimulatedLockManager` 异步回调中触发第一阶段 `ArchitectureInvariantError`；
    5. 校验异常退出与正常 `close()` 后的全量全局状态还原。
- **When**:
  - 逐一执行上述 5 组安全门禁探针并采集抛出异常类型、异常消息与清理后句柄状态。
- **Then**:
  - protocol: 内部安全门禁探针，无对外协议（`N_A`）
  - serverState: ① `PRODUCTION`/`PRESSURE`/非法模式下调用 `DateUtil.setFixedClock`、4 大 `*SimulationHooks.install`、`PlayerSaveCoordinator.installSimulationOverride` 与 `DeterministicClusterSim#open` 全部抛出 `IllegalStateException("DST_FORBIDDEN_IN_PROD")` 且静态句柄保持 `null`，同时 `DateUtil.isFixedClockActive()` 无异常返回 `false`；② 嵌套或外层时钟/随机占用时全部抛出 `IllegalStateException("DST_SESSION_ALREADY_ACTIVE")`；③ 虚拟死锁与步数超限均秒级抛出携带 `seed` 与挂起明细的 `DeterministicDeadlockException`；④ 五条路径的 `ArchitectureInvariantError` 全部原样透传零吞没、零降级为 `TimeoutException`/`UNKNOWN`；⑤ `close()` 后全部 4 大 SPI、`PlayerSaveCoordinator` 覆写、`DateUtil.isFixedClockActive()` 与 `Rnd.isControlledRandomEnabled()` 全部归零恢复
  - sideEffects: 无遗留后台线程、无跨测试全局状态污染；生产模式未修改任何系统状态
  - regression: 第一阶段 `arch-guard` 扫描 5 模块生产类零新增基线违例

### TC-DST-07 Quint 形式化规约双模式门禁与 `check-design-contract.ps1`（`dst-target`/`quint-spec`）正反例回归
<!-- meta: { "id": "TC-DST-07", "title": "Quint 形式化规约双模式门禁与 check-design-contract.ps1（dst-target/quint-spec）正反例回归", "covers": ["BR-05", "BR-06", "EX-05", "AC-05", "AC-06", "DC-07", "DC-08", "TW-02"], "priority": "P0", "carrier": ".ai-workspace/scripts/dst-contract.tests.ps1#Invoke-DstContractRegressionTests" } -->
- **Setup**:
  - 准备真实规约文件 `.ai-workspace/templates/quint-protocol-starter.qnt` 与 `.ai-specs/features/DeterministicSimulationPlatform/models/cross_server_idempotent_transfer.qnt`；
  - 在临时目录构造 Quint 反例夹具（缺 `module` 声明、括号不匹配、缺声明不变量、`val InvX = true` 空壳占位）与 `06_design_contract.md` 元数据正反例夹具（合法 `dst-target`/`quint-spec`、重复块、非法 FQCN、`defaultSeeds <= 0`、`specFiles` 含 `..` 路径逃逸、残留 `TODO_CONTRACT_` 占位符）。
- **When**:
  - 对模板与正式 Quint 模型运行 `.ai-workspace/scripts/check-quint-spec.ps1`；对反例运行并核验非零退出；在无 CLI 条件下验证 `-RequireCli` 严格 Fail-Closed 非零退出且普通模式输出 `CLI_NOT_INSTALLED`；
  - 对合法与非法 `dst-target`/`quint-spec` 夹具及当前仓库全部真实 `06_design_contract.md` 运行 `check-design-contract.ps1`。
- **Then**:
  - protocol: 离线/CLI 工具脚本契约测试，无对外协议（`N_A`）
  - serverState: 正式 Quint 模型与模板校验通过（有 CLI 时真实模型检验通过，无 CLI 时静态结构校验通过并显式标注 `CLI_NOT_INSTALLED`）；全部 4 类 Quint 反例与 6 类 `dst-target`/`quint-spec` 非法元数据夹具 100% 被非零拦截；既有 `CleanRoomMutationPlatform` 与 `ArchitectureGuardPlatform` 契约 100% 向后兼容通过
  - sideEffects: 临时夹具目录在 `finally` 中完整清理，不污染宿主或子仓工作树
  - regression: `workspace-syntax`、`workspace-contract` 与 `workspace-script-tests`（集成 `dst-contract.tests.ps1`）全部通过

---

## 三、 任务级 SOP 全链路验证清单（10 Profiles）

全部实现与单任务双内审完成后，通过 `ai-sop.ps1 Task -Operation Run` 执行并留证：
1. `compile`
2. `compile-tests`
3. `dst-gate`（覆盖 `TC-DST-01`~`TC-DST-06` 与 Quint 核验）
4. `arch-guard`（确保零新增生产基线违例）
5. `mutation-gate`（确保第二阶段变异门禁兼容）
6. `state-integrity`（确保 `PlayerSaveCoordinator` 与支付幂等零回归）
7. `module-acceptance-platform`（确保 `ServerHelper`/`DAO` 改动零影响双轨验收套件）
8. `workspace-syntax`
9. `workspace-contract`
10. `workspace-script-tests`（覆盖 `TC-DST-07`）
