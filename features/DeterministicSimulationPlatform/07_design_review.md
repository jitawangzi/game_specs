## 设计方案审查结论（第 2 轮复审 / 循环轮次：Round 2/2）

审查对象：`d:\work-all\game\server_0bug4\.ai-specs\features\DeterministicSimulationPlatform\06_design_contract.md`
审查对象 sha256：849d2b4a93c55e6fc6a3eec2a9c1ae104b257fef9dabb79dbb1f15f74a9efc01
审查状态：PASS_WITH_WARNINGS

> **第 1 轮审查（独立子会话 `a7c38e7c-5fe6-4a51-ae9d-7e349d50a3f7`，结论 `NEEDS_FIX`）全部发现复审核验汇总（已对照当前宿主源码逐项实证）**
> - **BLOCKER #1（已彻底修复）**：`06_design_contract.md` 保留 `PlayerSaveCoordinator#timeout`/`finish` 原方法签名不变，新增 8 参 package-private 构造重载接收可空 `Executor notifier`（既有 5/6/7 参构造传 `null`），仅在 `timeout`/`finish` 内按 `notifier != null ? notifier.execute(task) : Thread.startVirtualThread(task)` 分流，绝不迁入 `<init>`/`<clinit>`；同时锁定 `DAO#enqueueToOwnerLane`/`submitAsync` 原签名不变。对照 `game/src/test/resources/arch-guard-baseline.json`（L1636-1647 与 L4947-4958），四项冻结签名与调用计数（各 `maxAllowedCount: 1`）完全吻合，零新增基线违例。
> - **BLOCKER #2（已彻底修复）**：`PlayerSaveSimulationBridge`、`PlayerSaveCoordinatorConcurrencySpec` 位于 `game/src/test/java/cn/game/games/net/game/helper/`，`ActorMailboxConcurrencySpec` 位于 `game/src/test/java/cn/game/core/execute/`；已核实 `PlayerSaveCoordinator` 的 `Outcome`/`WriteResult`/`Writer`/`Timer`/`RiskPolicy` 与 `ActorMailbox` 全部 7 个 package-private 成员均真实存在且签名单一匹配；全仓库无 `module-info.java`（unnamed module），跨 JAR 同包编译无阻断。
> - **MAJOR #1（已彻底修复）**：`DC-04` 通过 JDK 25 `ScopedValue<SimNodeIdentity>` 绑定单 JVM 多节点身份，由 `RpcSimulationHook`（`currentCallerServerId`/`resolveObjectServerId`/`resolveProxy`/`resolveAllProxies`）统一接管 `ServerHelper` 全部代理入口，拦截点位于读取 `ActiveServerListManager`/`IdCache`/`isSandboxWithoutRpc` 之前，保留 `activityUid <= 0` 与 `serverId` blank/自调校验。
> - **MAJOR #2（已彻底修复）**：`RpcFactory#getImpl` 钩子位于 `PointToPoint` blank `serverId` 校验之后、`VxHolder.rpcServiceAddr` 与 `instanceCache` 之前；`RpcFactory.Invocation#invoke`、`RpcFactory.ByteBuddyInterceptor#intercept`、`AsyncUtils#await` 全 `catch` 分支、`AsyncUtils#join` 与 `PlayerSaveCoordinator#start` 均优先通过 `ArchitectureInvariantError.findInChain` 原样透传。
> - **MAJOR #3（已彻底修复）**：`DC-05` 覆盖 `DAO` 全部写/读/批量/自定义任务/排空公开入口（含 `flushAllAsync`/`flushAll`/`executeSync(Callable)`/`execute(long, Callable)`），严格固定次序 `RequestInvariantAuditor.recordDaoOperation` → `DaoSimulationHooks` → `SandboxExecutionGuard` / `submitAsync`，不触碰 `submitAsync`/`enqueueToOwnerLane` 原签名。
> - **MAJOR #4（已彻底修复）**：`INV-04`、`PFS-02`、`PFS-03`、`DC-05`、`TC-DST-04` 均强制校验 `playerId > 0L && !PlayerSaveCoordinator.isSandboxPlayerId(playerId)`，违规抛 `IllegalArgumentException`，彻底阻断沙盒免落盘假绿。
> - **MAJOR #5（已彻底修复）**：`DC-03` 覆盖 `LockUtil` 全部接触 Redis 的公开入口（含 `initLock` 与双重载 `lockAndRunAsync`），`lockAndRunAsyncBatch` 经 `SimulatedLockManager` 内置模拟 KV 读值零 Redis 访问，并提供轻量仿真 `RLock`/`RFuture<Boolean>` 适配与 `unlock(null)` 安全空操作。
> - **MINOR #1~5（已全部落地）**：`DateUtil.isFixedClockActive()` 无异常只读、`clearFixedClock(expected)` CAS 卸载、`ServerContext#setRunMode()` 无参调用、`DstNonProdGuard` 一次性 CAS + 3 级键序、`Rnd.isControlledRandomEnabled()` 嵌套防冲突、顶部单行 `dst-target`/`quint-spec` JSON 满足 `DC-07` Schema、`TW-01` 完整包含 `TC-DST-01~06` 映射表。

### 发现（按级别）
BLOCKER:
- 无

MAJOR:
- 无

MINOR:
- [`06_design_contract.md` §二.1/§二.2.B/`DC-05` (`PaymentCapacityMonitor` 后台线程表述偏差)] `PlayerSaveCoordinator#finish`（L435）在 `receipt.get() != null` 时无条件调用 `PaymentCapacityMonitor.publish(PlayerDataSnapshot.capacity(job.data), capacityObserver)`；若 `PlayerDataSnapshot` 生成非空 `Sample`，`PaymentCapacityMonitor#publish` 仍会投递至其后台守护平台线程执行空 lambda。 | 修复要求：实现期在 `PlayerSaveCoordinator#finish` 中当 `notifier != null`（显式仿真模式）时跳过 `PaymentCapacityMonitor.publish(...)`，实现真正零后台平台线程逃逸（不改生产行为、不改 `finish` 签名及 `arch-guard` 基线计数）。
- [`06_design_contract.md` `DC-05` / `STM-08` (`PlayerSaveCoordinator` 异步失败 `Future` 路径透传)] 若 `writer.write(...)` 返回的是异步失败 `Future` 且 `cause` 含 `ArchitectureInvariantError`，代码经 `onComplete` 进入 `finish` 时可能先被包装为 `SaveFailure("UNKNOWN", ...)` 与 `freezePayment`。 | 修复要求：实现期同步在 `PlayerSaveCoordinator#start` 的 `onComplete`（及 `finish` 入口）检测到 `ArchitectureInvariantError.findInChain(result.cause())` 时跳过 `UNKNOWN` 降级与 `freezePayment`，原样透传失败原因。
- [`06_design_contract.md` `DC-02` (`ServerContext#getRunMode` 非法枚举抛错一致性)] `ServerContext#initRunModeFromEnvironment` 遇到非法枚举字符串会抛出 `IllegalArgumentException`，若 `ServerContext` 静态块注册至 `DstNonProdGuard` 的回调未捕获 `RuntimeException` 返回 `true`，异常类型将与 `STM-02` 声明的 `IllegalStateException("DST_FORBIDDEN_IN_PROD")` 存在细微差异。 | 修复要求：实现期在 `ServerContext` 注册的回调 lambda 内捕获 `RuntimeException`（按 `coding-style-base` 记 `warn` 并传入异常对象）返回 `true`，保证缺失/非法/生产/压测统一抛出 `IllegalStateException("DST_FORBIDDEN_IN_PROD")`。

INFO:
- [`06_design_contract.md` `DC-04` (`ServerHelper` 细节对齐)] 实现期 `ServerHelper#getGameServerProxy` 中与 `dst.currentCallerServerId()` 比对前保持既有 `String target = serverId.trim();` 规范化；`getRemoteInterfaceProxy`/`getPlayerNodeProxy` 当 `dst.resolveObjectServerId(...)` 返回空值时按既有语义回退 `CallType.LoadBalancer`，且 `objectId` 分别保持 `targetId` 与 `0L`。
- [`06_design_contract.md` `DC-05` (`DAO` 无 mapper 重载与 `beforeSave` 时机)] `DAO#execute(long, Callable)` 与 `executeSync(Callable)` 无 `mapper`/`method` 入参，无需补造 `RequestInvariantAuditor.recordDaoOperation`；`insert`/`insertOrUpdate`/`update`/`insertBatch` 接入 `DaoSimulationHooks` 时保持先执行 `arg.beforeSave()` 以便 `SimulatedDB` 收到封存后的实体状态。
- [`06_design_contract.md` `DC-03` (`SimulatedLockManager` 仿真 `RLock`)] 实现仿真 `RLock` 时覆盖 `unlockAsync(long threadId)` 以兼容 `LockUtil#lockAndRunAsync` 调用习惯。
- [`06_design_contract.md` `STM-01`/`DC-01`/`TC-DST-06` (回滚与环境还原)] `DeterministicClusterSim#open` 若中途安装某钩子失败，通过局部 `try/catch` 立即逆序回滚已安装钩子；`TC-DST-06` 切换测试前后显式恢复原非空运行模式字符串（`TEST`）。

### 专项检查覆盖
- **A1 架构分层与职责边界**：已检查，严格遵守 `util → core → game` 单向依赖，无反向引用与业务层泄漏；测试域引擎全部位于 `game/src/test/java`，生产零测试依赖。
- **A2 存储选型、保存模型与命名规范**：已检查，`PFS-01` 明确零 `.proto`、零 MySQL 表、零 `PlayerData`/`BasePlayerModule` 字段变更；`SimulatedDB` 严格禁用沙盒号段并复用 `CborSnappyUtil.compress/decompress`。
- **A3 静态配置、代码生成物与时间/随机源**：已检查，不涉及静态配置修改；时间经 `DateUtil` 固定时钟零墙钟漂移接管，随机经 `Rnd` 固定种子接管。
- **A4 缓存/存储键与命名空间规范**：已检查，零新增生产 Redis Key / 锁 Key；`SimulatedLockManager` 模拟 KV 仅驻留测试域内存。
- **A5 协议规范（`proto-rules.md`）**：N/A + INFO（零新增/修改 `.proto` 文件）。
- **A6 跨模块与多节点/跨服务边界**：已检查，单 JVM 多节点通过 `ScopedValue<SimNodeIdentity>` + `RpcSimulationHook` 隔离呼叫源/目标节点与单例回退，跨服故障矩阵含 `COMMITTED_BUT_TIMEOUT`。
- **A7 无损扩展（OCP）与基础设施保护**：已检查，全部生产改造均为单 `volatile` 判空 SPI 与最小构造重载；对照 `arch-guard-baseline.json` 与 `ArchitectureBytecodeScanner.java` 五大规则确认零新增基线违例。
- **B1 契约条款完整性**：已检查，`STM-01~09`、`INV-01~06`、`PFS-01~04`、`DC-01~08`、`DR-01~03`、`TW-01~02` 全部齐备且为顶层声明，均绑定 `BR-*`/`EX-*`/`AC-*`，无 `TODO_CONTRACT_` 占位符。
- **B2 状态清理覆盖**：已检查，`DeterministicClusterSim#close()` 逆序分步 `try/catch` 卸载全部 4 大 SPI、`PlayerSaveCoordinator` 覆写、`Rnd` 与 `DateUtil.clearFixedClock(expected)`。
- **B3 边界与异常处理**：已检查，覆盖生产/压测 Fail-Closed、嵌套冲突、虚拟死锁/步数/时间上限、`ArchitectureInvariantError` 全链路透传、`unlock(null)` 及 5 切点断电恢复。
- **B4 受影响范围明确性**：已检查，按 `server.git` 生产/测试、`ai-workspace.git`、`game_specs.git` 四域列明完整清单。
- **B5 测试性**：已检查，`TC-DST-01~06` 覆盖双边校准、单 `seed` 精确重放、5 切点冷重载与 10 Profile 联合验证。
- **B6 类型/策略扩展完成度（`04_change_impact.json`）**：N/A + INFO（零新增业务类型/枚举/策略分发键，不构成 `04_change_impact.json` 缺失）。
- **C 已知通用系统设计期缺陷模式**：已逐条对照 L2 17 项缺陷模式库与本服 `defect-checkpoints.md`，无阻塞设计缺陷。

### 结论
- **PASS_WITH_WARNINGS**：第 1 轮全部 2 项 `BLOCKER`、5 项 `MAJOR` 与 5 项 `MINOR` 均已彻底修复；第 2/2 轮仅剩 3 项非阻塞 `MINOR`（已登记在实现阶段顺手吸纳）与 4 项 `INFO`，**可交人工确认**。

### 独立派发证据（STRICT 工具跑 T3/T4 时必填，防自审冒充独立审查）
- subagent_type：`design-reviewer`（独立只读 `research` subagent，≠ controller 上下文）
- subagent session/run id：
  - Round 1 (`NEEDS_FIX`): `a7c38e7c-5fe6-4a51-ae9d-7e349d50a3f7`
  - Round 2 (`PASS_WITH_WARNINGS`): `87dc5c54-1846-4488-829b-934697b6fea8`
  - Controller 会话 ID: `49289791-0318-4e9c-895b-77d33464bff7`
- transcript 路径或证据引用：
  - Round 1: `E:\AntigravityProfiles\pro1\.gemini\antigravity\brain\a7c38e7c-5fe6-4a51-ae9d-7e349d50a3f7\.system_generated\logs\transcript.jsonl`
  - Round 2: `E:\AntigravityProfiles\pro1\.gemini\antigravity\brain\87dc5c54-1846-4488-829b-934697b6fea8\.system_generated\logs\transcript.jsonl`
