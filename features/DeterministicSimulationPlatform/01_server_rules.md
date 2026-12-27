# 服务端业务与平台规则：`DeterministicSimulationPlatform`（零缺陷质量铁笼 — 第四步：单 JVM 确定性仿真底座 DST、并发模型检查与跨服形式化协议门禁）

> **功能定位与架构背景**：
> - 在第一阶段 [`ArchitectureGuardPlatform`](../ArchitectureGuardPlatform/06_design_contract.md)（编译期静态字节码门禁 + 运行时 `ScopedValue` 串行域越界织入 + 七段链路持久化与奖励守恒对账）与第二阶段 [`CleanRoomMutationPlatform`](../CleanRoomMutationPlatform/06_design_contract.md)（可执行三表设计契约 + 物理净室双盲隔离 + JDK 25 内存热变异门禁）基础之上，推进零缺陷黑盒交付路线图**第四步**改造。
> - 攻克传统多线程压测与固定剧本测试无法稳定抓捕的**异步重入竞态、跨服 RPC 超时/乱序/双花、任意副作用点断电崩溃恢复以及底层共享内存并发线性一致性**难题，构建单 `seed` 100% 可确定性重放的游戏服仿真铁笼与高危跨服协议形式化门禁。

---

## 1. 业务与平台需求（BR-*）

### BR-01 单 JVM 确定性仿真调度运行时（`DeterministicClusterSim`）与零漂移虚拟时钟/随机源接管
1. **单 64 位 `seed` 驱动的离散事件确定性运行时**：
   - 构建运行于单 JVM 进程内的确定性集群仿真运行时 `DeterministicClusterSim`，支持在同一测试会话内编排逻辑多节点拓扑（`Login`、多个 `GameServer` 节点、`CrossServer` 节点、`SimulatedDB` 持久化存储引擎与 `SimulatedLockManager` 模拟分布式锁服务）。
   - 全程不依赖真实网络 I/O 与真实 `Thread.sleep` 等待：所有网络延迟、锁等待、保存超时与跨天时间跃迁均由确定性虚拟时钟与离散事件优先队列瞬移推进。
2. **零墙钟漂移虚拟时间与每 `seed` 可控随机流**：
   - 在 `DateUtil` 扩展非生产受控固定虚拟时钟覆写能力（消除既有 `System.currentTimeMillis() + offsetMillis` 在仿真期间随物理墙钟自然滴答导致的非确定性漂移），并与 `Rnd` 固定种子随机流统一由 `DeterministicClusterSim` 按当前 `seed` 接管和复位。
   - 在相同 `seed` 与相同初始输入条件下，重复执行多次仿真必须产出 100% 一致的虚拟时间序列、事件调度顺序、故障注入轨迹与终态状态快照。

### BR-02 四大核心基础设施非生产确定性拦截缝（生产零侵入短路）
1. **异步等待拦截缝（`AsyncUtils`）**：
   - 在 `core` 模块 `AsyncUtils`（`awaitWithException`、`await`、`join`）接入非生产仿真拦截钩子（`cn.game.core.dst.AsyncSimulationHooks`）；当 DST 激活时，业务调用 `AsyncUtils.await(future, timeout, unit)` 不再阻塞等待真实物理时钟，而是将控制权交由确定性调度器推进待决事件、执行挂起窗口混沌注入，并在虚拟时间达到 `timeout` 时确定性抛出 `TimeoutException`。
2. **分布式锁拦截缝（`LockUtil`）**：
   - 在 `util` 模块 `LockUtil`（`acquire`、`acquireAsync`、`tryLockSync`、`tryLockNoWait`、`tryLockNoExpiredNoWaitSync`、`lockAsync`、`lockAndRunAsync`、`unlock`）接入非生产仿真拦截钩子（`cn.game.util.dst.LockSimulationHooks`）；当 DST 激活时，所有分布式锁与租约请求确定性路由至进程内 `SimulatedLockManager`，支持基于虚拟时间的租约到期自动释放、互斥竞争、重入与抢锁等待窗口故障注入。
3. **跨服与跨节点 RPC 拦截缝（`ServerHelper` & `RpcFactory`）**：
   - 在 `core` 模块 `RpcFactory` / `RpcSimulationHooks` 与 `game` 模块 `ServerHelper`（`getGuildProxy`、`getCrossActivityProxy`、`getCrossActivityBalanceProxy`、`getPlayerProxy`、`getPlayerNodeProxy`、`getGameServerProxy`、`getRemoteLoginInterfaceProxy`、`getAllServerInterface`、`getRemoteInterfaceProxy`）接入非生产仿真拦截钩子；当 DST 激活时，跨节点代理调用全部经进程内 `DeterministicRpcTransport` 投递至对应仿真目标节点，避免回退为绕过网络的直调单例或依赖真实 Vert.x 集群。
4. **保存协调器与独立表持久化拦截缝（`PlayerSaveCoordinator` & `DAO`）**：
   - 在 `game` 模块 `PlayerSaveCoordinator` 与 `DAO` 接入非生产仿真拦截钩子：将主表 `PlayerData`（CBOR+Snappy 快照）保存请求与独立分表 `DbEntity` 增删改查请求统一路由至进程内 `SimulatedDB`，并由确定性调度器驱动保存超时计时器与提交确认屏障，同时完整兼容第一阶段 `MailboxExecutionScope` 与 `RequestInvariantAuditor`。

### BR-03 异步挂起窗口混沌交错、跨服 RPC 故障与任意副作用点“拔电源”崩溃冷启恢复仿真
1. **异步挂起窗口确定性重入与时序穿插**：
   - 每当玩家逻辑在 `AsyncUtils.await(...)` 或 `LockUtil` 获取锁期间挂起，仿真调度器根据当前 `seed` 与策略在恢复前确定性注入并发交错事件：包括同一玩家并发重复协议请求、推进虚拟时钟跨 `00:00` 自然日（触发 `NewDay`）或 `05:00` 业务日（触发 `NewDay5`）、后台保存快照捕获以及断线重登流程，精准暴露 `STALE_SNAPSHOT_ACROSS_LOCK` 与 `CONCURRENT_REENTRANCY` 缺陷。
2. **跨服 RPC 混沌故障矩阵**：
   - `DeterministicRpcTransport` 按 `seed` 与故障配置确定性注入：可控虚拟网络延迟、同源/跨源消息乱序、单向/双向节点网络分区丢包，以及分布式最致命场景 **`COMMITTED_BUT_TIMEOUT`**（远端 `CrossServer`/`GameServer`/`Login` 节点已真实执行完毕并将状态提交至 `SimulatedDB`，但传输层向调用方返回 `TimeoutException`），强制验证调用方幂等键、超时未知态保护与补偿对账逻辑。
3. **任意副作用切点“拔电源”崩溃与冷重载恢复**：
   - 支持在任意已登记副作用切点（如扣费后、发奖后、主表 `PlayerData` 落库前、独立表 `DbEntity` 落库前、数据库已 `COMMIT` 但协议回包前）执行节点级强制断电崩溃：立即销毁该仿真节点全部内存态（玩家内存对象、模块缓存、未确认在途 Future 与节点临时状态），随后仅依据 `SimulatedDB` 中已提交持久化字节（经 `CborSnappyUtil.decompress` 与独立表冷读）冷启动全新节点实例并执行重放/恢复与总账守恒校验。

### BR-04 底层共享内存并发组件模型检查（Lincheck 兼容实测与 JDK 25 确定性兜底）
1. **核心共享内存并发组件线性一致性校验**：
   - 面向存在真实多线程共享内存访问的底层框架组件（重点覆盖 `PlayerSaveCoordinator` 单玩家保存通道状态机及 `ActorMailbox`/邮箱消费权代次并发状态转换），引入 JetBrains Lincheck（仅限 `test` scope，零生产依赖）执行并发交错与线性一致性模型检查。
2. **JDK 25 兼容实测与零假绿等价兜底契约**：
   - 在本工程 JDK 25（classfile major 69）下必须实测 Lincheck 真实编译与运行能力；若实测确认上游 Lincheck 字节码转换器在 JDK 25 存在不可绕过的版本兼容性故障，**严禁跳过或弱化校验**，必须留存真实失败诊断并在测试域激活基于 JDK 25 的等价确定性并发交错模型检查器（可复现 `seed` + 受控线程屏障/操作交错穷举 + 线性一致性顺序预言机），对同一批底层并发组件完成正反例验证。

### BR-05 高危跨服/交易协议 Quint 形式化模型检验集成与契约门禁
1. **标准 Quint 协议规约模板与本服参考模型**：
   - 在 `.ai-workspace/templates/quint-protocol-starter.qnt` 提供面向本服跨服/多节点协议的标准 Quint 规约模板（包含节点状态、网络通道消息集、节点崩溃/超时动作与全局守恒不变量模板）；
   - 在本功能规格目录下沉淀至少 1 份可独立验证的典型跨服原子交互与 `COMMITTED_BUT_TIMEOUT` 幂等对账正式 Quint 模型（`.qnt`），清晰表达无死锁、无双花、无资产蒸发的协议级数学不变量。
2. **Quint 校验脚本与 `06_design_contract.md` 契约元数据集成**：
   - 提供 `.ai-workspace/scripts/check-quint-spec.ps1`，支持自动探测本机 `quint` CLI（或 `npx @informalsystems/quint`）：存在可用 CLI 时执行真实 `quint typecheck` + `quint run`（或 `quint verify`）模型检验；在离线/未安装 CLI 环境下执行确定性静态结构与不变量完备性检查并显式输出 `CLI_NOT_INSTALLED` 状态（传入 `-RequireCli` 时严格 Fail-Closed 报错）。
   - 在 `.ai-workspace/scripts/check-design-contract.ps1` 扩展支持可选单行 JSON 元数据块 `<!-- dst-target: {...} -->` 与 `<!-- quint-spec: {...} -->` 的 Schema 校验（不破坏存量契约兼容性）。

### BR-06 SOP `dst-gate` 验证入口、失败确定性复现报告与 L3 知识闭环
1. **SOP 命名 Profile 与单 `seed` 精确重放**：
   - 在 `.ai-workspace/context/verification-commands.json` 注册 `dst-gate` 验证 Profile，绑定 `.ai-workspace/scripts/run-dst-gate.ps1` 与精确期望测试方法清单 `.ai-workspace/context/test-suites/dst-gate.json`；脚本支持默认全量 DST 平台回归模式，以及传入 `-Seed <long>` 对单个失败种子进行毫秒级精确重放。
2. **面向 AI 自动修复的结构化反例诊断报告**：
   - 任何仿真不变量违背必须产出包含失败 `seed`、触发不变量 ID、按虚拟时间排序的完整事件/混沌/RPC/崩溃轨迹、受影响节点状态差异以及一键重放命令的结构化诊断摘要。
3. **三层知识体系同步与全阶段协同**：
   - 同步更新 `.ai-workspace/context/project-tooling.md`、`.ai-workspace/context/state-integrity-testing.md`、`.ai-workspace/context/README.md` 与 `.ai-specs/README.md`，并确保与第一阶段 `arch-guard`、第二阶段 `mutation-gate`、`state-integrity` 及 `module-acceptance-platform` 100% 兼容共存。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 生产/压测态零开销短路与零外部依赖污染红线**：
  - 生产模块（`util`、`core`、`game`）中所有 DST 拦截点默认句柄为 `null`，生产热路径仅产生一次 `volatile` 空引用判空开销；当 `ServerContext.getInstance().getRunMode()` 为 `PRODUCTION`、`PRESSURE` 或未显式配置（Fail-Closed 默认 `PRODUCTION`）时，任何尝试注册或激活 DST 仿真拦截钩子的调用必须首行抛出 `IllegalStateException` 拒绝执行（`util` 模块拦截器同步校验非生产门禁谓词或显式受控测试状态，防止绕过 `core` 直接在生产态误开）；
  - 严禁向任何生产编译范围引入测试框架依赖（Lincheck/JUnit 等仅限 `test` scope）；严禁修改 `.proto` 协议、MySQL 表结构或 `PlayerData`/`BasePlayerModule` 持久化字段。
- **EX-02 第一阶段 `arch-guard` 零新增违例与跨测试零残留污染**：
  - 本次全部生产源码变更必须 100% 通过第一阶段 `arch-guard` 五大静态规则校验，严禁扩容 `arch-guard-baseline.json` 或滥用 `@ArchitectureGuardExempt`；
  - 所有全局静态钩子（`DateUtil` 固定时钟、`Rnd` 随机源、`LockSimulationHooks`、`AsyncSimulationHooks`、`RpcSimulationHooks`、`PlayerSaveCoordinator` 与 `DAO` 仿真钩子）必须由 `DeterministicClusterSim#close()` 在 `finally` 中按逆序无条件卸载还原，确保测试方法之间零状态串扰。
- **EX-03 仿真会话互斥防嵌套与虚拟死锁/无限推进 Fail-Closed 保护**：
  - 单 JVM 内禁止两个 `DeterministicClusterSim` 同时绑定全局拦截点（重入或并发重复激活立即抛出 `IllegalStateException`）；
  - 仿真调度器必须强制设置最大事件步数上限与最大虚拟时间推进上限，并在所有工作任务均挂起且事件队列为空（虚拟死锁）时立即 Fail-Closed 抛出携带 `seed` 与挂起等待点明细的异常，绝不允许测试线程永久挂起。
- **EX-04 第一阶段 `ArchitectureInvariantError` 禁止吞没与异常保真透传**：
  - 仿真运行期间，若业务逻辑或异步回调触发第一阶段 `ArchitectureInvariantError`（如未回投邮箱的跨线程模块读写），`DeterministicClusterSim`、`DeterministicRpcTransport` 与 `AsyncSimulationHooks` 必须原样立即向上透传并终止当前仿真，严禁将其降级为网络超时或普通业务失败吞掉。
- **EX-05 外部工具与上游兼容性诚实披露红线**：
  - 对 Lincheck 的 JDK 25 兼容状态与本机 Quint CLI 安装状态均须如实留证披露：禁止用空壳 `@Test`、`@Disabled` 或“未安装即静默当通过”掩盖未执行的验证项；离线 Quint 检查仅可宣称静态结构与不变量语法门禁通过，并在日志显式标注 `CLI_NOT_INSTALLED`。

---

## 3. 验收标准（AC-*）

- **AC-01 单 `seed` 确定性重放证明（Same Seed = Identical Trace & State）**：
  - 使用同一 64 位 `seed` 连续执行至少 3 次完整多节点混沌仿真（同时涵盖 `DateUtil` 虚拟时间推进、`Rnd` 随机决策、`LockUtil` 锁竞争与租约过期、`AsyncUtils.await` 挂起与跨服 RPC 延迟乱序），验证每次运行的事件轨迹哈希、虚拟时间戳序列与最终内存/持久化状态快照 100% 完全一致；验证不同 `seed` 能覆盖显著不同的调度分支与故障组合。
- **AC-02 异步挂起窗口重入与跨天穿插缺陷抓捕校准**：
  - 构建典型业务对照夹具（含跨 `AsyncUtils.await` / `LockUtil` 挂起窗口）：
    - **缺陷样本**（挂起前读余额/状态，挂起恢复后未重检直接发奖或被跨 `05:00` 业务日/后台保存快照穿插破坏守恒）：DST 在默认种子搜索空间内毫秒级稳定捕获不变量违背并输出失败 `seed`，使用该 `seed` 单独重放 100% 必现复现；
    - **修复样本**（挂起恢复后在玩家串行域内重检前置状态并正确处理跨日重置与幂等键）：连续执行 `>= 500` 个不同 `seed`（涵盖重入、跨 `00:00`/`05:00` 跨天与后台保存穿插）100% 通过零违例。
- **AC-03 跨服 RPC `COMMITTED_BUT_TIMEOUT` 混沌与任意切点“拔电源”崩溃冷重载恢复验证**：
  - 在单 JVM 多节点（`GameServer` + `CrossServer` + `SimulatedDB`）仿真中，针对跨服资源/交易交互验证：
    - 注入 `COMMITTED_BUT_TIMEOUT`、乱序重传与网络分区时，缺幂等保护的反例样本被稳定捕获“双花/资产不守恒”缺陷；具备幂等键与超时对账修复的样本在 `>= 300` 个混沌 `seed` 下保持“跨节点资产总账严格守恒”；
    - 在扣费后、发奖后、主表落库前、独立表落库前、数据库已提交但回包前 5 个典型切点执行节点“拔电源”崩溃并仅从 `SimulatedDB` 已提交字节经 `CborSnappyUtil.decompress` 与独立表冷读重启新节点，验证未提交内存态全部按契约回滚、已提交态 100% 恢复且重放幂等。
- **AC-04 底层共享内存并发组件模型检查校准**：
  - 对 `PlayerSaveCoordinator` 单玩家保存通道状态机（及核心邮箱/锁并发原语）执行 Lincheck（或按 `BR-04`/`EX-05` 实测留证后启用的等价 JDK 25 确定性并发交错模型检查器）校验：生产正确实现 100% 通过线性一致性检查，故意注入并发竞态缺陷的对照反例 100% 被模型检查器抓出最小交错反例。
- **AC-05 Quint 形式化规约模板、参考模型与脚本门禁正反例验证**：
  - `.ai-workspace/templates/quint-protocol-starter.qnt` 与本功能参考跨服幂等 Quint 规约通过 `check-quint-spec.ps1` 校验；缺少关键 `val`/`inv` 不变量或语法畸形的反例被 `check-quint-spec.ps1` 非零拦截；`check-design-contract.ps1` 对包含合法/非法 `dst-target` 与 `quint-spec` 的契约文件均给出精确正反例裁决。
- **AC-06 SOP 全链路门禁与 `PRODUCTION` 物理短路验证**：
  - 显式验证 `RunMode.PRODUCTION` 与 `RunMode.PRESSURE` 下注册任意 DST 钩子均抛出 `IllegalStateException` 且不污染静态句柄；
  - 通过 `Task Run` 完整运行 `compile`、`compile-tests`、`dst-gate`、`arch-guard`、`mutation-gate`、`state-integrity`、`module-acceptance-platform`、`workspace-syntax`、`workspace-contract`、`workspace-script-tests` 全部绿灯通过。
