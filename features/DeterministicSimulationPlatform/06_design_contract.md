# 技术设计契约：`DeterministicSimulationPlatform`（零缺陷质量铁笼 — 第四步：单 JVM 确定性仿真底座 DST、并发模型检查与跨服形式化协议门禁）

<!-- dst-target: {"suiteClass":"cn.game.games.core.dst.DeterministicSimulationPlatformTest","defaultSeeds":500,"crossRpcSeeds":300,"lincheckTargetClasses":["cn.game.games.net.game.helper.PlayerSaveCoordinator","cn.game.core.execute.ActorMailbox"],"replayProperty":"dst.replay.seed"} -->
<!-- quint-spec: {"specFiles":[".ai-specs/features/DeterministicSimulationPlatform/models/cross_server_idempotent_transfer.qnt"],"invariants":["InvGlobalAssetConservation","InvNoDoubleSpend","InvTerminalConsistency","InvNoLateCommitAfterRefund","InvNoDeadlock"]} -->

> **依据需求**：[01_server_rules.md](01_server_rules.md)（已通过 `requirement` 门禁确认，含 `BR-01`~`BR-06`、`EX-01`~`EX-05`、`AC-01`~`AC-06`）。  
> **调用模式**：`INCREMENTAL`（在既有 JDK 25 虚拟线程邮箱 `MailboxProcessor`/`ActorMailbox`、可控时钟 `DateUtil`、可控随机源 `Rnd`、异步等待 `AsyncUtils`、分布式锁 `LockUtil`、跨服代理 `ServerHelper`/`RpcFactory`、玩家保存协调器 `PlayerSaveCoordinator`、独立表门面 `DAO`、以及第一阶段 `ArchitectureGuardPlatform` 与第二阶段 `CleanRoomMutationPlatform` 之上，以生产零开销 SPI 接缝 + 测试域全量确定性仿真引擎的方式无损扩展）。  
> **非目标**：不新增或修改任何 `.proto` 协议文件；不新增任何 MySQL 表或 `PlayerData`/`BasePlayerModule` 持久化字段；不修改 `.ai-sop/`、`.ai-stack/` 只读治理层与 `hotupdate-agent/` 模块；不向生产打包域引入任何测试框架依赖；不在此阶段实现第三步 `jqwik` 业务属性随机序列测试基座。

---

## 一、 人工把关核心：可执行结构化契约三表（Executable Contract Tables）

### 表 1：状态机转换矩阵（State Transition Matrix, `STM-*`）

| 编号 (`STM-*`) | 当前状态 | 触发协议 / 系统事件 | 前置条件与参数约束 | 目标状态 | 预期回包 / 错误码或异常语义 | 关联条款 (`BR`/`EX`) |
|---|---|---|---|---|---|---|
| `STM-01` | `DST_IDLE` | `DeterministicClusterSim#open`（构造激活） | `RunMode` 非 `PRODUCTION`/`PRESSURE`；全局无活跃仿真会话；`!DateUtil.isFixedClockActive()` 且 `!Rnd.isControlledRandomEnabled()` | `DST_ACTIVE` | 按固定顺序接管 `DateUtil` 固定时钟、`Rnd` 种子及 4 大非生产 SPI + `PlayerSaveCoordinator` 覆写；记录初始化轨迹 | `BR-01`, `BR-02`, `EX-01`, `EX-03` |
| `STM-02` | `DST_IDLE` | `DeterministicClusterSim#open` 或任意 `*SimulationHooks#install` / `DateUtil#setFixedClock` | `RunMode` 为 `PRODUCTION`、`PRESSURE` 或未显式配置（Fail-Closed 默认生产态） | `DST_IDLE`（零副作用） | 立即抛出 `IllegalStateException("DST_FORBIDDEN_IN_PROD")`；全部静态句柄维持 `null` | `EX-01` |
| `STM-03` | `DST_ACTIVE` | 嵌套调用 `DeterministicClusterSim#open` 或重复 `install`（或外层已启用 `DateUtil` 固定时钟 / `Rnd` 受控随机） | 全局已存在活跃仿真会话、非空钩子或外层时钟/随机源占用 | `DST_ACTIVE`（原会话不受损） | 立即抛出 `IllegalStateException("DST_SESSION_ALREADY_ACTIVE")` | `EX-02`, `EX-03` |
| `STM-04` | `TASK_RUNNING` | 业务执行 `AsyncUtils.await` / `AsyncUtils.join` / `LockUtil.tryLockSync` | 目标 `Future` 或锁尚未就绪；存在待执行事件或混沌注入策略 | `TASK_SUSPENDED` → `TASK_RESUMED` | 虚拟时间瞬移推进并按 `seed` 确定性注入并发重入/跨天/保存事件；超时到期确定性抛出 `TimeoutException` | `BR-01`, `BR-02`, `BR-03` |
| `STM-05` | `TASK_SUSPENDED` | 调度循环单步推进 | 所有挂起任务均在等待且离散事件队列为空，或超过 `maxSteps`/`maxVirtualMillis` 上限 | `SIM_ABORTED` | 立即 Fail-Closed 抛出 `DeterministicDeadlockException`（含 `seed`、虚拟时钟与挂起栈摘要），绝不挂死 JVM | `EX-03` |
| `STM-06` | `RPC_IN_FLIGHT` | `DeterministicRpcTransport` 派发跨服请求 | 命中 `COMMITTED_BUT_TIMEOUT` 混沌策略 | `REMOTE_COMMITTED_CALLER_TIMED_OUT` | 远端节点真实执行并落盘至 `SimulatedDB`，调用方收到 `TimeoutException`；后续重试凭幂等键收敛 | `BR-03` |
| `STM-07` | `NODE_ONLINE` | 触发副作用切点“拔电源”崩溃（`crashAndColdBoot`） | 命中指定 `PowerLossCutPoint`（扣费后/发奖后/主表落库前/独立表落库前/提交后回包前） | `NODE_CRASHED` → `NODE_COLD_BOOTED` | 销毁节点全部内存态与未提交写操作，仅从 `SimulatedDB` 已提交 CBOR+Snappy 字节与独立表行冷读恢复新节点 | `BR-03` |
| `STM-08` | `DST_ACTIVE` | 任意执行路径触发 `ArchitectureInvariantError` | 第一阶段串行域/请求审计捕获不变量违背 | `SIM_ABORTED` | 经 `AsyncUtils`/`RpcFactory`/`PlayerSaveCoordinator#start`/`DeterministicScheduler`/`SimulatedLockManager` 全链路原样透传（绝不降级为超时或 `UNKNOWN`），经 `close()` 还原全局钩子 | `EX-04` |
| `STM-09` | `DST_ACTIVE` / `SIM_ABORTED` | `DeterministicClusterSim#close`（`try-with-resources` / `finally`） | 无条件执行 | `DST_IDLE` | 严格逆序 CAS 卸载 4 大 SPI、`PlayerSaveCoordinator` 覆写、`Rnd` 随机源与 `DateUtil.clearFixedClock(expected)`，零跨测试残留 | `EX-02` |

### 表 2：全局业务守恒不变量清单（Global Conservation Invariants, `INV-*`）

| 不变量 ID (`INV-*`) | 守恒域（确定性/资产/并发/清理） | 数学恒等式 / 永真谓词 | 观测与断言入口 | 违背判定级别 |
|---|---|---|---|---|
| `INV-01` | 同 `seed` 比特级确定性守恒 | $\forall s \in \mathbb{Z}_{64},\ \text{Run}_1(s) \equiv \text{Run}_2(s) \equiv \text{Run}_3(s)$（事件轨迹 SHA-256、虚拟时间戳序列、崩溃切点与终态快照完全相等） | `SimTraceRecorder#traceDigest()` + 终态序列化快照全等比对 | `FATAL` |
| `INV-02` | 异步重入与跨日状态守恒 | 跨 `AsyncUtils.await` / `LockUtil` 挂起窗口注入重入与 `00:00`/`05:00` 跨天后：$\text{已扣减货币} == \text{单价} \times \text{实际发奖次数} \land 0 \le \text{周期计数} \le \text{周期上限}$ | `DeterministicClusterSim` 不变量检查器 + `SimTraceRecorder` | `FATAL` |
| `INV-03` | 跨服分布式总账守恒 | 任意 RPC 延迟/乱序/分区/`COMMITTED_BUT_TIMEOUT` 与重复投递后：$\sum \text{GameNode 玩家余额} + \sum \text{CrossNode 权威账本} == \text{初始总资产}$ 且同一 `txId` 至多入账一次（零双花、零蒸发） | `SimulatedDB` 全局账本核对 + Quint `InvGlobalAssetConservation` / `InvNoDoubleSpend` | `FATAL` |
| `INV-04` | 断电冷重载持久化等价守恒 | 任意切点 `crashAndColdBoot` 后（仿真玩家 ID 严格满足 `!PlayerSaveCoordinator.isSandboxPlayerId(id)`）：新节点从 `SimulatedDB` 经 `CborSnappyUtil.decompress` 与独立表冷读恢复的状态，100% 等于崩溃前已 `COMMITTED` 事务集合，零脏内存泄露、零已提交丢失 | `SimulatedDB#committedSnapshot` + `CborSnappyUtil.decompress` 冷重载比对 | `FATAL` |
| `INV-05` | 底层共享内存线性一致性守恒 | `PlayerSaveCoordinator` 任意并发 `submit`/`beginMutation`/`finish`/`release` 交错满足 FIFO 写入权独占、`UNKNOWN` 永不自动覆盖、活动作用域不提前释放；`ActorMailbox` 消费权代次单调递增且同刻至多 1 消费者 | Lincheck（或 JDK 25 实证等价 `ConcurrencyModelCheckHarness`）线性一致性预言机 | `FATAL` |
| `INV-06` | 生产隔离与测试零残留守恒 | 生产/压测下所有 4 大 SPI 句柄恒为 `null`；仿真 `close()` 后 `DateUtil.isFixedClockActive() == false`（无异常只读查询）、`Rnd.isControlledRandomEnabled() == false` 且全部 SPI 句柄为 `null` | `DeterministicSimulationPlatformTest` 隔离与收尾断言 + `arch-guard` | `FATAL` |

### 表 3：持久化与故障恢复语义声明表（Persistence & Failure Semantics, `PFS-*`）

| 编号 (`PFS-*`) | 持久化 / 状态单元 | 存储与生命周期模式 | 跨天口径 | 查询 / 扫描副作用约束 | 超时 / 崩溃窗口语义 | 验证方式 |
|---|---|---|---|---|---|---|
| `PFS-01` | 生产玩家主表与独立表 Schema | **零落库变更**（不改 `PlayerData`、不改 `BasePlayerModule`、不改 MySQL 表或 Redis Key；生产端仅增加 `volatile`/CAS 静态 SPI 引用） | `N/A` | 生产态仅 1 次 `volatile` 判空短路，零对象分配 | `RunMode.PRODUCTION`/`PRESSURE` 硬拒绝注册任何拦截器 | `arch-guard` + `state-integrity` + `TC-DST-06` |
| `PFS-02` | `SimulatedDB` 主表 CBOR 快照区 | 测试域内存持久介质，按真实号段 `playerId`（严格禁止 `>= 900_000_000_000L` 及 `MEMORY_ONLY_SANDBOX_IDS`）存储 `CborSnappyUtil.compress` 真实压缩字节数组与提交代次 | 支持 `00:00`（`NewDay`）与 `05:00`（`NewDay5`）零漂移固定虚拟时钟跳转 | 未 `COMMITTED` 写入驻留暂存区，冷读仅可见已提交字节 | 节点断电时清空全部节点内存态与未提交暂存写，新节点仅凭已提交字节经 `CborSnappyUtil.decompress` 还原 | `TC-DST-04`（5 切点断电冷重载） |
| `PFS-03` | `SimulatedDB` 独立表 `DbEntity` 区 | 测试域内存持久介质，按 `(mapperClass, primaryKey)` 存储深拷贝独立表行记录（禁用沙盒号段绕过），保留 `DAO` 单实体 FIFO 有序写语义 | 随 `DeterministicSimClock` 推进 | `DAO` 拦截置于 `RequestInvariantAuditor.recordDaoOperation` 之后、`SandboxExecutionGuard` 与 `submitAsync` 之前，零逃逸虚拟线程 | `BEFORE_STANDALONE_DAO` 切点崩溃时未落盘独立表行丢失，重放/补偿路径必须幂等补齐或安全止损 | `TC-DST-03`, `TC-DST-04` |
| `PFS-04` | `SimulatedLockManager` 锁与租约表 | 测试域内存锁表（附带轻量模拟 KV 供批量锁回调使用，零真实 `RedisUtil` 访问），租约过期严格绑定 `DeterministicSimClock` 虚拟时间 | `N/A` | 锁查询/加锁完全在内存确定性完成，不依赖 Redis 连接 | 节点断电可按配置立即释放节点持锁或等待虚拟租约到期，检验租约过期后过期持锁者写入防护 | `TC-DST-01`, `TC-DST-02` |

---

## 二、 架构分层、能力复用与受影响文件清单

### 1. 既有基础设施能力复用表（Reuse Mapping）

| 能力领域 | 复用的既有组件 | 复用方式与无损扩展接缝 |
|---|---|---|
| 虚拟时间与可控随机 | [`DateUtil`](../../../util/src/main/java/cn/game/util/DateUtil.java)、[`Rnd`](../../../util/src/main/java/cn/game/util/Rnd.java) | `DateUtil` 新增受非生产门禁保护的固定虚拟时钟 `LongSupplier` 覆写（零墙钟漂移，`clearFixedClock(expected)` CAS 卸载，`isFixedClockActive()` 无异常只读），`Rnd` 复用 `setControlledRandomSeed` / `resetControlledRandom` 且打开仿真前校验未冲突。 |
| 运行模式与架构守卫 | [`ServerContext`](../../../core/src/main/java/cn/game/core/base/ServerContext.java)、[`ArchitectureInvariantError`](../../../core/src/main/java/cn/game/core/guard/ArchitectureInvariantError.java)、[`MailboxExecutionScope`](../../../core/src/main/java/cn/game/core/guard/MailboxExecutionScope.java) | `ServerContext` 静态初始化（置于 `instance` 字段之后，`<clinit>` 内不调用 `getRunMode()`）通过只增不删的 `CopyOnWriteArrayList<BooleanSupplier>` 向 `DstNonProdGuard` 注册生产态检测回调；全链路异常出口优先调用 `ArchitectureInvariantError.findInChain` 原样重抛。 |
| 异步等待与 RPC 路由 | [`AsyncUtils`](../../../core/src/main/java/cn/game/core/util/AsyncUtils.java)、[`RpcFactory`](../../../core/src/main/java/cn/game/core/net/rpc/RpcFactory.java)、[`ServerHelper`](../../../game/src/main/java/cn/game/games/net/game/helper/ServerHelper.java) | 在 `AsyncUtils#awaitWithException`/`join`、`RpcFactory#getImpl`、`ServerHelper` 全量代理入口植入单 `volatile` 判空 SPI；单 JVM 多节点通过 `ScopedValue` 绑定调用方节点身份，由 `RpcSimulationHook` 统一接管对象路由与节点列表解析。 |
| 分布式锁入口 | [`LockUtil`](../../../util/src/main/java/cn/game/util/LockUtil.java) | 在 `LockUtil` 全部公开入口（含 `initLock` 与双重载 `lockAndRunAsync`）首行检查 `LockSimulationHooks.current()`，零侵入接管至 `SimulatedLockManager`。 |
| 玩家保存协调器与独立表门面 | [`PlayerSaveCoordinator`](../../../game/src/main/java/cn/game/games/net/game/helper/PlayerSaveCoordinator.java)、[`DAO`](../../../game/src/main/java/cn/game/games/util/DAO.java)、[`CborSnappyUtil`](../../../util/src/main/java/cn/game/util/CborSnappyUtil.java) | 复用 `PlayerSaveCoordinator` 既有 7 参构造并新增 8 参 package-private 重载（接收可空 `Executor notifier`；`timeout`/`finish` 原方法签名不变，仅 `notifier == null` 时保留原基线 `Thread.startVirtualThread`，零新增 `arch-guard` 违例），仿真态注入无副作用 `capacityObserver` 防止逃逸至 `PaymentCapacityMonitor` 后台线程；测试桥接类放同包 `game/src/test/java/cn/game/games/net/game/helper/`。 |
| 契约校验与 JVM 测试执行器 | [`.ai-workspace/scripts/check-design-contract.ps1`](../../../.ai-workspace/scripts/check-design-contract.ps1)、[`.ai-stack/scripts/run-jvm-tests.ps1`](../../../.ai-stack/scripts/run-jvm-tests.ps1) | 复用既有 JUnit 5 XML 报告强核验框架注册 `dst-gate` Profile；在 `check-design-contract.ps1` 按与 `mutation-target` 同等严格度扩展 `dst-target` 与 `quint-spec` 校验。 |

### 2. 受影响文件清单（按多仓归属）

#### A. 宿主主仓生产模块（`server.git`，严守 `util → core → game` 单向依赖与 `arch-guard` 零新增违例）
1. **`util` 模块**：
   - `util/src/main/java/cn/game/util/dst/DstNonProdGuard.java`（新增）：Fail-Closed 非生产门禁工具类；使用只增不删的 `CopyOnWriteArrayList<BooleanSupplier>`（`addIfAbsent`）收集 `ServerContext` 等权威运行模式检测回调（任一判定受保护或异常即阻断），兜底按与 `ServerContext` 完全一致的 3 级键序（`System.getProperty("server.run.mode")` → `System.getenv("SERVER_RUN_MODE")` → `System.getenv("server.run.mode")`）解析，缺失、空值或非法值均 Fail-Closed 按生产态拒绝。
   - `util/src/main/java/cn/game/util/dst/LockSimulationHook.java`（新增）：`LockUtil` 全公开入口非生产仿真 SPI 接口（含 `acquire`、`acquireAsync`、`tryLockSync`、`tryLockNoWait`、`tryLockNoExpiredNoWaitSync`、`lockAsync`、`lockAndRunAsync`、`lockAndRunAsyncBatch`、`unlock`、`initLock`）。
   - `util/src/main/java/cn/game/util/dst/LockSimulationHooks.java`（新增）：基于 `AtomicReference` CAS 防嵌套、受 `DstNonProdGuard` 保护的轻量钩子注册表。
   - [`util/src/main/java/cn/game/util/DateUtil.java`](../../../util/src/main/java/cn/game/util/DateUtil.java)（最小修改）：新增 `setFixedClock(LongSupplier)`（受 `DstNonProdGuard` 保护且 CAS 防覆盖）、`clearFixedClock(LongSupplier expected)`（CAS 卸载）与 `isFixedClockActive()`（无异常只读查询），`currentTimeMillis()` 首行优先读 `fixedClockSupplier`。
   - [`util/src/main/java/cn/game/util/LockUtil.java`](../../../util/src/main/java/cn/game/util/LockUtil.java)（最小修改）：全部公开入口（含 `initLock`）首行增加 `LockSimulationHook` 判空转发。
2. **`core` 模块**：
   - `core/src/main/java/cn/game/core/dst/AsyncSimulationHook.java` & `AsyncSimulationHooks.java`（新增）：`AsyncUtils` 非生产仿真 SPI 与防嵌套注册表。
   - `core/src/main/java/cn/game/core/dst/RpcSimulationHook.java` & `RpcSimulationHooks.java`（新增）：跨服/跨节点 RPC 代理与单 JVM 节点身份/路由解析 SPI 及防嵌套注册表。
   - [`core/src/main/java/cn/game/core/base/ServerContext.java`](../../../core/src/main/java/cn/game/core/base/ServerContext.java)（最小修改）：在 `instance` 字段之后的静态块注册惰性 `DstNonProdGuard.registerProductionChecker(...)`（`<clinit>` 内不调用 `getRunMode()`，无类初始化死锁）。
   - [`core/src/main/java/cn/game/core/util/AsyncUtils.java`](../../../core/src/main/java/cn/game/core/util/AsyncUtils.java)（最小修改）：`awaitWithException` 与 `join` 首行接入 `AsyncSimulationHooks`；`await` 全 catch 分支与 `join` 异常出口均检测 `ArchitectureInvariantError.findInChain` 并原样重抛。
   - [`core/src/main/java/cn/game/core/net/rpc/RpcFactory.java`](../../../core/src/main/java/cn/game/core/net/rpc/RpcFactory.java)（最小修改）：`getImpl` 在 `PointToPoint` blank `serverId` 校验之后、`VxHolder.rpcServiceAddr` 之前接入 `RpcSimulationHooks`；`Invocation#invoke` 与 `ByteBuddyInterceptor#intercept` 的 `catch (Throwable)` 首行检测 `ArchitectureInvariantError.findInChain` 原样重抛。
3. **`game` 模块（生产最小 SPI 接缝）**：
   - `game/src/main/java/cn/game/games/core/dst/DaoSimulationHook.java` & `DaoSimulationHooks.java`（新增）：`DAO` 全量读写/批量/自定义任务/排空栅栏非生产仿真 SPI 与防嵌套注册表。
   - [`game/src/main/java/cn/game/games/net/game/helper/ServerHelper.java`](../../../game/src/main/java/cn/game/games/net/game/helper/ServerHelper.java)（最小修改）：全量代理方法（`getAllServerInterface`、`getRemoteInterfaceProxy`、`getRemoteLoginInterfaceProxy`、`getCrossActivityProxy`、`getCrossActivityBalanceProxy`、`getPlayerNodeProxy`、`getGameServerProxy`）在参数校验后、读取 `ActiveServerListManager`/`IdCache`/`isSandboxWithoutRpc` 之前接入 `RpcSimulationHooks`，并结合 `currentCallerServerId` 执行自调保护。
   - [`game/src/main/java/cn/game/games/net/game/helper/PlayerSaveCoordinator.java`](../../../game/src/main/java/cn/game/games/net/game/helper/PlayerSaveCoordinator.java)（最小修改）：① 新增受 `DstNonProdGuard` 保护的 `installSimulationOverride` / `uninstallSimulationOverride`（CAS）及 `shared()` 优先返回覆写实例；② 新增 package-private 8 参构造重载接受可空 `Executor notifier`（既有 5/6/7 参构造传 `null`），**严格保持 `timeout`、`finish` 原方法签名不变**，仅在 `timeout`/`finish` 内按 `notifier != null ? notifier.execute(r) : Thread.startVirtualThread(r)` 分流（零新增 `arch-guard` 基线违例）；③ 在 `start` 的 `catch (Throwable failure)` 首行检测 `ArchitectureInvariantError.findInChain` 原样重抛，绝不降级为 `Outcome.UNKNOWN`。
   - [`game/src/main/java/cn/game/games/util/DAO.java`](../../../game/src/main/java/cn/game/games/util/DAO.java)（最小修改）：在全部公开入口（`insert`、`insertOrUpdate`、`update`、`delete`、`insertBatch`、`deleteBatch`、`execute(Class,...)`、`execute(long,Class,...)`、`execute(Callable)`、`execute(long,Callable)`、`executeSync(Class,...)`、`executeSync(Callable)`、`executeSyncAfterFlush` 双重载、`executeDbTaskList`、`executeDbTaskListSync`、`invoke`/`invokeInternal`、`flushAsync`、`flushSync`、`flushAllAsync`、`flushAll`）中，**严格保持 `RequestInvariantAuditor.recordDaoOperation` 在前、`DaoSimulationHooks` 置于 `SandboxExecutionGuard` 与 `submitAsync` 之前**，且保持 `submitAsync`/`enqueueToOwnerLane` 原方法签名不变（零新增 `arch-guard` 违例）。

#### B. 宿主主仓测试域（`server.git`，全部位于 `game/src/test/java` 与 `game/pom.xml`，零生产打包侵入）
1. [`game/pom.xml`](../../../game/pom.xml)（按实测决定）：先在 `test` scope 实测 `org.jetbrains.lincheck:lincheck` 与 JDK 25（classfile 69）兼容性；若兼容则保留 `test` 依赖运行真实 Lincheck 模型检查；若实测不兼容则移除不兼容依赖、留存实测诊断并启用同包 JDK 25 等价确定性并发交错模型检查器（`BR-04`/`EX-05`）。
2. `game/src/test/java/cn/game/games/core/dst/`（DST 确定性运行时与混沌仿真底座）：
   - `DeterministicSimClock.java`、`DeterministicRandomStream.java`、`SimTraceEvent.java`、`SimTraceRecorder.java`、`DeterministicDeadlockException.java`
   - `ChaosFaultKind.java`、`PowerLossCutPoint.java`、`SimChaosPolicy.java`
   - `DeterministicScheduler.java`（单 `seed` 优先队列事件泵 + 协作挂起/恢复协调 + 步数/时间/虚拟死锁 Fail-Closed 保护 + `ArchitectureInvariantError` 透传）
   - `SimulatedDB.java`（主表 CBOR+Snappy 字节提交库 + 独立表行库 + 跨服账本 + 切点崩溃屏障）
   - `SimulatedLockManager.java`（实现 `LockSimulationHook`，提供 `RLock`/`RFuture` 仿真适配、虚拟时钟租约、竞争、重入、模拟 KV 批读与 `unlock(null)` 安全空操作）
   - `DeterministicRpcTransport.java`（实现 `RpcSimulationHook`，维护单 JVM `SimNode` 拓扑、对象路由表、`ScopedValue<SimNodeIdentity>` 调用方节点上下文、JDK Proxy + ByteBuddy 类代理支持及延迟/乱序/分区/`COMMITTED_BUT_TIMEOUT` 注入）
   - `SimulatedDaoBackend.java`（实现 `DaoSimulationHook`，单实体 FIFO 虚拟队列 + `flushAsync`/`flushSync`/`flushAllAsync`/`flushAll` 确定性排空 + 衔接 `SimulatedDB`）
   - `SimNode.java`、`DeterministicClusterSim.java`（`AutoCloseable` 顶层编排器，含沙盒号段 Fail-Closed 拒绝与 `crashAndColdBoot`）
   - `DeterministicSimulationPlatformTest.java`（JUnit 5 门禁套件，覆盖 `TC-DST-01` ~ `TC-DST-06`，支持 `-Ddst.replay.seed=<long>`）
3. **测试同包桥接与并发模型检查（零反射、零扩大生产 `public` 面）**：
   - `game/src/test/java/cn/game/games/net/game/helper/PlayerSaveSimulationBridge.java`（同包访问 `PlayerSaveCoordinator` package-private `Outcome`/`WriteResult`/`Writer`/`Timer`/`RiskPolicy` 与 8 参构造器，注入 `DeterministicScheduler::enqueueImmediate` 通知器与无副作用 `capacityObserver = sample -> {}`）。
   - `game/src/test/java/cn/game/games/net/game/helper/PlayerSaveCoordinatorConcurrencySpec.java`（同包并发模型检查规约，含生产正例与故意竞态反例）。
   - `game/src/test/java/cn/game/core/execute/ActorMailboxConcurrencySpec.java`（同包直接访问 `ActorMailbox` package-private `processingGeneration`/`enterProcessing`/`finishProcessing`/`ownsProcessing`/`retireIfIdle`/`beginTaskExecution`/`endTaskExecution`，含生产正例与故意竞态反例）。
   - `game/src/test/java/cn/game/games/core/dst/concurrency/ConcurrencyModelCheckHarness.java`（Lincheck 适配器或 JDK 25 实证等价确定性并发交错模型检查器 + 线性一致性顺序预言机）。

#### C. 第 3 层工作区知识与工具仓（`ai-workspace.git`）
1. `.ai-workspace/templates/quint-protocol-starter.qnt`（新增）：跨服/多节点协议 Quint 形式化规约标准骨架模板。
2. `.ai-workspace/scripts/check-quint-spec.ps1`（新增）：Quint 规约校验脚本（在线 CLI 模型检验 / 离线静态结构与不变量完备性门禁并标 `CLI_NOT_INSTALLED` / `-RequireCli` 硬阻断）。
3. `.ai-workspace/scripts/run-dst-gate.ps1`（新增）：SOP `dst-gate` 验证执行脚本（支持默认全量平台自检 + `-Seed <long>` 单种子重放 + 联动 `check-quint-spec.ps1`）。
4. `.ai-workspace/context/test-suites/dst-gate.json`（新增）：精确 JUnit 方法期望清单。
5. `.ai-workspace/scripts/dst-contract.tests.ps1`（新增）：`check-quint-spec.ps1` 与 `check-design-contract.ps1`（`dst-target`/`quint-spec`）正反例脚本测试。
6. 更新 [`.ai-workspace/scripts/check-design-contract.ps1`](../../../.ai-workspace/scripts/check-design-contract.ps1)、[`.ai-workspace/scripts/tooling.tests.ps1`](../../../.ai-workspace/scripts/tooling.tests.ps1)、[`.ai-workspace/context/verification-commands.json`](../../../.ai-workspace/context/verification-commands.json)、[`.ai-workspace/context/project-tooling.md`](../../../.ai-workspace/context/project-tooling.md)、[`.ai-workspace/context/state-integrity-testing.md`](../../../.ai-workspace/context/state-integrity-testing.md) 与 [`.ai-workspace/context/README.md`](../../../.ai-workspace/context/README.md)。

#### D. 功能规格与形式化模型仓（`game_specs.git`）
1. `.ai-specs/features/DeterministicSimulationPlatform/models/cross_server_idempotent_transfer.qnt`（新增）：可独立验证的跨服资产原子转移与 `COMMITTED_BUT_TIMEOUT` 幂等对账正式 Quint 模型。
2. 本目录 `01_server_rules.md`、`06_design_contract.md`、`07_design_review.md`、`05_test_plan.md`、`05_test_coverage.json` 及更新 `.ai-specs/README.md`。

---

## 三、 对外协议与兼容性核对（对照 `proto-rules.md`）

- **对外 Protobuf 协议变更结论**：**无新增、无修改 `.proto` 文件**，所有客户端/服务端协议消息编号、字段与二进制兼容性 100% 保持原状。
- **既有存档与灰度混跑兼容结论**：不改动 `PlayerData` 或任何 `BasePlayerModule` 的序列化字段，线上 CBOR+Snappy 存档二进制结构零变化。

---

## 四、 下游可验证技术契约条款（`DC-*` / `DR-*` / `TW-*`）

### 1. 确定性运行时与四大核心拦截缝契约（`DC-01` ~ `DC-05`）

- **DC-01 零漂移固定虚拟时钟、CAS 卸载与 `Rnd` 嵌套防冲突契约（依据：`BR-01`, `EX-01`, `EX-02`, `EX-03`, `AC-01`）**：
  - `DateUtil` 新增：`setFixedClock(LongSupplier clock)`（首行 `DstNonProdGuard.requireNonProduction("DateUtil#setFixedClock")`，校验 `clock != null`，经 `AtomicReference#compareAndSet(null, clock)` 安装，非空则抛 `IllegalStateException("DST_SESSION_ALREADY_ACTIVE")`）；`clearFixedClock(LongSupplier expected)`（CAS `compareAndSet(expected, null)` 精准卸载）；`isFixedClockActive()`（无异常只读查询 `fixedClockSupplier.get() != null`，生产态安全返回 `false`）；`currentTimeMillis()` 在 `fixedClockSupplier != null` 时直接返回 `fixedClockSupplier.getAsLong()`（完全不读 `System.currentTimeMillis()`，消除仿真期间物理墙钟漂移），否则沿用既有 `System.currentTimeMillis() + offsetMillis.get()`；
  - `DeterministicClusterSim#open` 激活前显式校验 `!DateUtil.isFixedClockActive()` 且 `!Rnd.isControlledRandomEnabled()`，若外层已有活跃受控时钟/随机源立即抛出 `IllegalStateException("DST_SESSION_ALREADY_ACTIVE")` 拒绝嵌套覆盖；由唯一 64 位 `seed` 派生独立确定性子随机流并绑定至 `DateUtil.setFixedClock` 与 `Rnd.setControlledRandomSeed`，保证同 `seed` 连续 3 次执行产出 100% 一致的 `SimTraceRecorder#traceDigest()` 与终态快照。

- **DC-02 生产零开销 Fail-Closed 门禁与四大非生产 SPI 防嵌套契约（依据：`BR-02`, `EX-01`, `EX-02`, `EX-03`, `AC-06`）**：
  - `cn.game.util.dst.DstNonProdGuard` 在 `util` 模块实现双重 Fail-Closed 判定：① 使用只增不删的 `CopyOnWriteArrayList<BooleanSupplier>`（`addIfAbsent`）收集由 `ServerContext` 静态块（置于 `instance` 字段之后且 `<clinit>` 不触发 `getRunMode()`）注册的实时生产/压测检测回调，任一回调判定受保护或异常即阻断，防止抢先注册空回调屏蔽权威检测；② 未注册回调或测试单独验证 `util` 时，严格按与 `ServerContext#setRunMode()` 相同的 3 级键序（`System.getProperty("server.run.mode")` → `System.getenv("SERVER_RUN_MODE")` → `System.getenv("server.run.mode")`）解析，缺失、空值、非法枚举值或 `PRODUCTION`/`PRESSURE` 一律抛出 `IllegalStateException("DST_FORBIDDEN_IN_PROD")`；`TC-DST-06` 测试运行模式切换时通过修改系统属性并调用既有无参 `ServerContext.getInstance().setRunMode()` 验证；
  - `LockSimulationHooks`、`AsyncSimulationHooks`、`RpcSimulationHooks`、`DaoSimulationHooks` 与 `PlayerSaveCoordinator` 仿真覆写均使用 `AtomicReference` 实现 `install`（CAS `null → hook`，非空抛 `IllegalStateException("DST_SESSION_ALREADY_ACTIVE")`）与 `uninstall(expected)`（CAS `expected → null`），生产热路径仅做单次 `volatile` 判空短路；
  - 全部新增生产类不以 `Manager`/`Service` 结尾、无 Spring 单例注解、不调用禁用时间/随机/线程 API、不引用测试包，严格遵守第一阶段 `arch-guard` 零新增基线违例红线。

- **DC-03 `AsyncUtils` 与 `LockUtil` 全入口拦截、无 Redis 仿真与 `ArchitectureInvariantError` 全链路透传契约（依据：`BR-02`, `BR-03`, `EX-03`, `EX-04`, `AC-02`）**：
  - `AsyncUtils#awaitWithException` 与 `#join` 首行委托 `AsyncSimulationHooks.current()`；当 `Future` 尚未完成时，`DeterministicScheduler` 在虚拟时间上推进事件队列并按 `seed` 在挂起窗口执行混沌注入（并发重入请求、跨 `00:00`/`05:00` 跨天事件、后台保存快照与断线重登），虚拟时钟达到 `start + timeoutMillis` 确定性抛出 `TimeoutException`（零真实 `Thread.sleep`）；
  - `AsyncUtils#await` 全 catch 分支（`InterruptedException`/`TimeoutException`/`ExecutionException`/`Exception`）与 `AsyncUtils#join` 异常出口均优先检查 `ArchitectureInvariantError.findInChain(t)`，命中即原样重抛；`DeterministicScheduler` 任何任务/回调出口均禁止吞没 `ArchitectureInvariantError`；
  - `LockUtil` 全部公开入口（含 `acquire`、`acquireAsync`、`tryLockSync`、`tryLockNoWait`、`tryLockNoExpiredNoWaitSync`、`lockAsync`、`lockAndRunAsync` 双重载、`unlock` 以及 `initLock`）首行委托 `LockSimulationHooks.current()` 路由至 `SimulatedLockManager`：
    1. `SimulatedLockManager` 提供轻量仿真 `RLock`（支持 `tryLock`/`tryLockAsync`/`unlock`/`unlockAsync`/`isLocked`/`isHeldByCurrentThread`/`getName`，租约严格按入参 `TimeUnit` 与 `DeterministicSimClock` 虚拟时间判定；生产 `LockUtil#tryLockSync(long,long,TimeUnit,String...)` 与 `lockAndRunAsync(batch)` 已同步对齐真实 `unit` 与单层 `LOCK_` 前缀）与 `RFuture<Boolean>` 适配；
    2. `unlock(null)` 保持安全空操作；`lockAndRunAsync(Consumer<List<?>>, Consumer<?>, String...)` 在 DST 态通过 `lockAndRunAsyncBatch` 从 `SimulatedLockManager` 内置模拟 KV 读值后触发回调，绝不触碰真实 `RedisUtil`，且回调内抛出 `ArchitectureInvariantError` 直接向上透传不吞没。

- **DC-04 `ServerHelper` / `RpcFactory` 多节点身份接管、`DeterministicRpcTransport` 混沌注入与异常保真契约（依据：`BR-02`, `BR-03`, `EX-04`, `AC-03`）**：
  - `RpcSimulationHook` 定义单 JVM 多节点仿真路由与身份协议：`currentCallerServerId()`、`resolveObjectServerId(DistributedObjectType, long)`、`resolveProxy(Class, CallType, String, ServerType, long)` 与 `resolveAllProxies(ServerType, Class)`；`DeterministicClusterSim` / `DeterministicRpcTransport` 经 JDK 25 `ScopedValue<SimNodeIdentity>` 绑定当前执行节点身份 `(ServerType, serverId)`，使 `Login`、`GameServer-1`、`GameServer-2`、`CrossServer-1` 在共享单 JVM 下彼此精确区分呼叫源与目标节点；
  - `ServerHelper` 全量代理入口在参数前置校验之后、读取 `ActiveServerListManager`/`IdCache`/`isSandboxWithoutRpc` 之前接入 `RpcSimulationHooks.current()`：
    - `getAllServerInterface` 直接委托 `dst.resolveAllProxies(serverType, clazz)`；
    - `getRemoteInterfaceProxy` 与 `getPlayerNodeProxy` 经 `dst.resolveObjectServerId(...)` 寻址并委托 `dst.resolveProxy(...)`；
    - `getCrossActivityProxy(long activityUid)` 保留 `activityUid <= 0` 校验在前，随后经 `dst.resolveObjectServerId(CROSS_ACTIVITY, activityUid)` 寻址，若缺失仍抛出 `CrossActivityRouteMissingException(activityUid, ErrorMsgEnum.activity_not_found.ID)`；
    - `getCrossActivityBalanceProxy` 与 `getRemoteLoginInterfaceProxy` 均直接委托 `dst.resolveProxy(...)`；
    - `getGameServerProxy(String serverId)` 保留 `StringUtils.isBlank(serverId)` 校验在前，随后与 `dst.currentCallerServerId()` 比对（禁止自调抛 `IllegalArgumentException`）并委托 `dst.resolveProxy(...)`；
  - `RpcFactory#getImpl` 在 `PointToPoint` blank `serverId` 校验之后、`VxHolder.rpcServiceAddr` 之前接入 `RpcSimulationHooks`；`DeterministicRpcTransport` 支持接口代理（JDK `Proxy`）与具体类代理（ByteBuddy 子类代理，与 `RpcFactory` 对齐），按 `seed` 注入可控虚拟延迟、消息乱序、网络分区丢包与 **`COMMITTED_BUT_TIMEOUT`**（先在目标节点真实执行并提交 `SimulatedDB`，再向调用方 Future 注入 `TimeoutException`）；
  - `RpcFactory.Invocation#invoke` 与 `RpcFactory.ByteBuddyInterceptor#intercept` 的 `catch (Throwable e)` 首行检测 `ArchitectureInvariantError.findInChain(e)` 原样重抛。

- **DC-05 `PlayerSaveCoordinator` / `DAO` 全量仿真接缝、沙盒号段禁用与五切点“拔电源”冷重载契约（依据：`BR-02`, `BR-03`, `EX-02`, `EX-04`, `PFS-02`, `PFS-03`, `AC-03`）**：
  - **`PlayerSaveCoordinator` 零基线违例改造**：新增 package-private 8 参构造重载追加可空 `Executor notifier`（既有 5/6/7 参构造器传 `null`），**严格保持 `timeout`、`finish` 原方法签名不变**，仅在 `timeout` 与 `finish` 内部按 `if (notifier != null) { notifier.execute(task); } else { Thread.startVirtualThread(task); }` 分流（绝不在 `<init>`/`<clinit>` 引入 `Thread::startVirtualThread`）；在 `start` 的 `catch (Throwable failure)` 首行检测 `ArchitectureInvariantError.findInChain` 原样重抛，严禁降级为 `Outcome.UNKNOWN`；`PlayerSaveSimulationBridge` 置于同包 `game/src/test/java/cn/game/games/net/game/helper/` 构造仿真协调器并注入无副作用 `capacityObserver = sample -> {}`（杜绝 `PaymentCapacityMonitor` 后台平台线程逃逸）；
  - **`DAO` 全量防逃逸拦截与审计次序**：覆盖 `insert`、`insertOrUpdate`、`update`、`delete`、`insertBatch`、`deleteBatch`、`execute`（含 `execute(Callable)`/`execute(long, Callable)`）、`executeSync`（含 `executeSync(Callable)`）、`executeSyncAfterFlush` 双重载、`executeDbTaskList`、`executeDbTaskListSync`、`invoke`/`invokeInternal`、`flushAsync`、`flushSync`、`flushAllAsync` 与 `flushAll`；固定执行次序为：① `RequestInvariantAuditor.recordDaoOperation` 在最前；② `DaoSimulationHooks.current()` 置于 `SandboxExecutionGuard` 与 `submitAsync` 之前（杜绝启动真实 `dao-lane-*`/`dao-async-*` 虚拟线程，且排空栅栏走确定性调度推进而非 `System.nanoTime()`）；保持 `submitAsync`/`enqueueToOwnerLane` 原签名不变；
  - **严格禁用沙盒玩家号段防伪持久化**：`DeterministicClusterSim` 注册任意仿真玩家时 Fail-Closed 校验 `playerId > 0L && !PlayerSaveCoordinator.isSandboxPlayerId(playerId)`（即严格小于 `900_000_000_000L` 且未登记 `MEMORY_ONLY_SANDBOX_IDS`），违者抛出 `IllegalArgumentException`，确保所有写盘真实经过 `PlayerSaveCoordinator` 与 `SimulatedDB`；
  - **`SimulatedDB` 与五切点断电冷重载**：`SimulatedDB` 主表存储真实 `CborSnappyUtil.compress` 压缩字节并严格区分 `STAGED` / `COMMITTED` 屏障；`DeterministicClusterSim#crashAndColdBoot(nodeId)` 支持在 `AFTER_DEDUCT`、`AFTER_REWARD`、`BEFORE_MAIN_SAVE`、`BEFORE_STANDALONE_DAO`、`AFTER_COMMIT_BEFORE_RESPONSE` 五类切点销毁目标节点全部内存、暂存写与在途 Future，再仅凭 `SimulatedDB` 已提交字节经 `CborSnappyUtil.decompress` 与独立表冷读冷启全新节点实例。

### 2. 并发模型检查、Quint 形式化门禁与 SOP 集成契约（`DC-06` ~ `DC-08`）

- **DC-06 底层共享内存并发组件模型检查与 JDK 25 诚实实测兜底契约（依据：`BR-04`, `EX-05`, `AC-04`）**：
  - 并发模型检查规约按同包编译落地：`PlayerSaveCoordinatorConcurrencySpec` 位于 `game/src/test/java/cn/game/games/net/game/helper/`，`ActorMailboxConcurrencySpec` 位于 `game/src/test/java/cn/game/core/execute/`（零反射、零扩大生产 `public` 面）；
  - 优先在 `game/pom.xml` 的 `test` scope 实测 JetBrains Lincheck（`org.jetbrains.lincheck:lincheck`）与 JDK 25（classfile 69）的真实编译与执行兼容性；若实测确认上游 Lincheck 字节码器在 JDK 25 下失败，则移除不兼容依赖、在验证证据与文档如实留存报错摘要，并激活同包 JDK 25 确定性并发交错模型检查器 `ConcurrencyModelCheckHarness`（多调度器交错 + 屏障排列 + 线性一致性顺序预言机 + 最小反例 `seed` 输出），对 `PlayerSaveCoordinator` 与 `ActorMailbox` 的生产正确实现（100% 通过）与故意竞态缺陷对照反例（100% 捕获违例）完成双边校准。

- **DC-07 Quint 跨服形式化规约模板、参考模型与双模式校验脚本契约（依据：`BR-05`, `EX-05`, `AC-05`）**：
  - `.ai-workspace/templates/quint-protocol-starter.qnt` 与 `.ai-specs/features/DeterministicSimulationPlatform/models/cross_server_idempotent_transfer.qnt` 遵循标准 Quint 语法，显式声明多节点状态变量、`pendingMsgs` 在途消息袋、`cancelledTxs` 取消墓碑、`init`、`step`、`COMMITTED_BUT_TIMEOUT` 超时重试/对账动作以及五大数学不变量（`InvGlobalAssetConservation`、`InvNoDoubleSpend`、`InvTerminalConsistency`、`InvNoLateCommitAfterRefund`、`InvNoDeadlock`）；
  - `.ai-workspace/scripts/check-quint-spec.ps1` 自动探测 `quint` 与 `npx`：当检测到可用 Quint CLI 时运行真实 `quint typecheck` + `quint run`（验证全部声明不变量）；当本机离线或未安装 CLI 时，执行确定性静态校验（核验 `module` 声明、括号平衡、`init`/`step` 动作、全部预期不变量定义存在且非空壳 `true` 恒等占位）并输出 `QUINT_CHECK_PASS mode=STATIC_OFFLINE cliStatus=CLI_NOT_INSTALLED`；传入 `-RequireCli` 而 CLI 缺失时非零 Fail-Closed 退出；
  - `.ai-workspace/scripts/check-design-contract.ps1` 按与 `mutation-target` 同等严格度扩展校验可选单行 JSON 元数据块（均最多允许 1 块，禁止 `TODO_CONTRACT_` 占位符，存在任一块自动联动三表完整性强校验）：
    - `<!-- dst-target: {...} -->`：校验 `suiteClass` 为合法 Java FQCN、`defaultSeeds > 0`、`crossRpcSeeds > 0`、`lincheckTargetClasses` 为非空合法 Java FQCN 数组、`replayProperty` 为非空字符串；
    - `<!-- quint-spec: {...} -->`：校验 `specFiles` 为非空相对路径数组（禁止 `..` 路径逃逸、绝对路径与驱动器前缀，且须以 `.qnt` 结尾、在宿主仓根存在）、`invariants` 为非空合法标识符数组。

- **DC-08 SOP `dst-gate` 命名 Profile、单 `seed` 精确重放与结构化失败诊断契约（依据：`BR-06`, `AC-06`）**：
  - `.ai-workspace/scripts/run-dst-gate.ps1` 先执行全工程生产编译 `mvn -B -DskipTests compile`，随后调用 `./.ai-stack/scripts/run-jvm-tests.ps1` 运行 `DeterministicSimulationPlatformTest` 并核对 `.ai-workspace/context/test-suites/dst-gate.json`（支持 `-Seed <long>` 透传 `-Ddst.replay.seed=<long>` 精确单种子重放），并串联执行 `check-quint-spec.ps1` 核验本功能 Quint 规约；
  - 在 `.ai-workspace/context/verification-commands.json` 注册 `dst-gate` Profile，并同步 `.ai-workspace/context/project-tooling.md`、`.ai-workspace/context/state-integrity-testing.md`、`.ai-workspace/context/README.md` 与 `.ai-specs/README.md`。

### 3. 风险约束与可测性挂钩（`DR-*` / `TW-*`）

- **DR-01 协作调度虚拟死锁与无限循环防挂死约束（依据：`EX-03`）**：
  - `DeterministicScheduler` 强制配置有界 `maxSteps`（默认 `50_000`）与 `maxVirtualMillis`（默认 `30 * 86_400_000L`），当无就绪事件但仍存在挂起任务时立刻判定虚拟死锁并抛出 `DeterministicDeadlockException`（携带 `seed`、当前虚拟时间与各挂起等待标签），严禁测试线程无限阻塞。
- **DR-02 跨测试全局状态污染与第一阶段运行时守卫共存约束（依据：`EX-02`, `EX-04`）**：
  - `DeterministicClusterSim#close()` 采用独立分步 `try/catch` 链确保即便某一步清理抛错，其余 4 大 SPI、`PlayerSaveCoordinator`、`Rnd` 与 `DateUtil.clearFixedClock(expected)` 仍全部逆序还原；仿真执行期间保持第一阶段 `ModuleMailboxGuardInstaller` 与 `RequestInvariantAuditor` 激活态，验证任何未回投邮箱的跨线程写入均会原地炸出 `ArchitectureInvariantError` 且不被仿真层吞没。
- **DR-03 `ServerHelper` 本地单例回退绕过风险防护（依据：`BR-02`, `BR-03`）**：
  - 既有 `ServerHelper` 在无 Vert.x 测试环境下会命中 `isSandboxWithoutRpc` 直接返回本地单例；本次将 `RpcSimulationHooks` 置于读取 `ActiveServerListManager`/`IdCache`/`isSandboxWithoutRpc` 之前，同时保持 `RpcSimulationHooks.current() == null` 时 100% 沿用既有行为，不影响存量 `module-acceptance-platform` 与 `arch-guard` 测试。
- **TW-01 确定性仿真标杆校准套件与 `TC-DST-01` ~ `TC-DST-06` 映射表（依据：`AC-01` ~ `AC-06`）**：
  - `DeterministicSimulationPlatformTest` 固定包含以下 6 组独立 JUnit 5 用例，任何失败异常消息均直接输出 `seed`、不变量编号、虚拟时间事件轨迹与 `pwsh -NoProfile -File ./.ai-workspace/scripts/run-dst-gate.ps1 -Seed <seed>` 一键复现命令：

| 用例 ID | 测试主题与双边校准范围 | 覆盖标准 (`AC`/`INV`/`EX`) |
|---|---|---|
| `TC-DST-01` | 同 `seed` 连续 3 次多节点混沌仿真比特级一致重放（时钟/随机/锁租约/RPC）+ 跨 `seed` 分支差异性 | `AC-01`, `INV-01` |
| `TC-DST-02` | `AsyncUtils.await` / `LockUtil` 挂起窗口混沌（并发重入、`00:00`/`05:00` 跨天、后台保存）：缺陷样本捕获 + 单 `seed` 复现 + 修复样本 `>= 500` 种子全绿 | `AC-02`, `INV-02` |
| `TC-DST-03` | 单 JVM 多节点跨服 RPC `COMMITTED_BUT_TIMEOUT` / 乱序 / 分区混沌：非幂等反例捕获双花 + 幂等对账正例 `>= 300` 种子全服总账守恒 | `AC-03`, `INV-03` |
| `TC-DST-04` | 五切点（扣费后/发奖后/主表落库前/独立表落库前/提交后回包前）节点“拔电源”崩溃 + `CborSnappyUtil` 主表与 `DAO` 独立表冷重载恢复（校验禁用沙盒号段） | `AC-03`, `INV-04`, `PFS-02`, `PFS-03` |
| `TC-DST-05` | `PlayerSaveCoordinator` 与 `ActorMailbox` 底层共享内存并发模型检查（正例通过 + 故意竞态反例必现捕获） | `AC-04`, `INV-05` |
| `TC-DST-06` | Fail-Closed 安全门禁（`PRODUCTION`/`PRESSURE` 硬拒、嵌套冲突拒、虚拟死锁检测、`ArchitectureInvariantError` 全链路零吞没透传、`close()` 逆序零残留） | `AC-06`, `INV-06`, `EX-01`~`EX-04` |

- **TW-02 脚本契约回归与全阶段 10 Profile 联合验证（依据：`AC-05`, `AC-06`）**：
  - 新增 `.ai-workspace/scripts/dst-contract.tests.ps1` 并挂入 `tooling.tests.ps1`（`workspace-script-tests`），验证 `check-quint-spec.ps1` 与 `check-design-contract.ps1`（`dst-target`/`quint-spec`）正反例；收尾阶段必须通过 `Task Run` 完整验证 `compile`、`compile-tests`、`dst-gate`、`arch-guard`、`mutation-gate`、`state-integrity`、`module-acceptance-platform`、`workspace-syntax`、`workspace-contract` 与 `workspace-script-tests` 全部绿灯。
