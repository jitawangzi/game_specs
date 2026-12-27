# Brainstorm Scratchpad: `DeterministicSimulationPlatform`（第四步：确定性仿真底座 DST）

## 1. 任务身份与已确认共识
- **Feature**: `DeterministicSimulationPlatform`
- **TaskId**: `phase4-deterministic-simulation-platform`
- **Tier**: `T3`（用户明确选择：`T3 完整流程：先产出需求规则与结构化三表设计契约并经设计审核交由你确认，确认后再分步实现与独立审查`）
- **技术范围（用户已确认 A2）**：完整第四步 = 零核心运行期外部依赖的进程内 DST 底座 + 实测接入 Lincheck（test scope，若 JDK 25 不兼容则留证并启用等价确定性交错模型检查器） + Quint 跨服协议模板/参考模型与校验脚本门禁。
- **工作区前置同步（用户已确认 A3）**：已执行 `git -C .ai-workspace pull --ff-only`（`ea7f139..0f83f65`），当前基于第一步 `ArchitectureGuardPlatform`（Round 27）+ 第二步 `CleanRoomMutationPlatform`（Round 6）完整工具链之上。

## 2. 源码探查关键发现（制约架构设计）
1. **模块依赖单向链**：`util` → `core` → `game` / `login` / `simulationclient`。
   - `DateUtil`、`Rnd`、`LockUtil` 位于 `util`（不可依赖 `core`）；
   - `AsyncUtils`、`RpcFactory`、`RpcClient`、`MailboxProcessor`、`TaskExecutorService`、`IdVirtualThreadProcessor`、`ServerContext` 位于 `core`；
   - `ServerHelper`、`PlayerSaveCoordinator`、`PlayerSnapshotWriter`、`DAO` 位于 `game`。
   - 结论：各层拦截 SPI 必须按所属模块最小化放置（`cn.game.util.dst.*` / `cn.game.core.dst.*` / `cn.game.games.core.dst.*`），且生产模块严禁引入测试库或违反第一阶段 `arch-guard` 五大规则。
2. **时间零漂移要点**：当前 `DateUtil.currentTimeMillis()` 为 `System.currentTimeMillis() + offsetMillis.get()`，会随墙钟自然滴答漂移。DST 必须引入非生产固定时钟覆盖（`LongSupplier` 或 `AtomicLong` 冻结时间），否则同 `seed` 跨运行会出现毫秒级时钟漂移。
3. **保存协调器天然接缝**：`PlayerSaveCoordinator` 已有 package-private 构造器接收 `Writer`、`Timer`、`LongSupplier clock`、`RiskPolicy`，且生产业务统一走 `PlayerSaveCoordinator.shared()`；在 `PlayerSaveCoordinator` 提供非生产受控覆写/拦截接缝即可零侵入覆盖全服保存链路。
4. **本地工具探测**：本机已安装 JDK 25 (`25.0.5.0.2`)、Maven、`node` / `npm` / `npx`，未预装全局 `quint` CLI。因此 Quint 门禁脚本必须支持“在线检测到 `quint`/`npx` 时执行真实模型检验 + 离线/未安装时执行静态结构校验并明确标注 `CLI_NOT_INSTALLED`（`-RequireCli` 严格阻断）”。
5. **排除方案**：
   - 不采用真实多进程/真实网络延迟做混沌压测（速度慢、不可确定性重放）；
   - 不把 `DeterministicClusterSim` 重型仿真调度引擎放进生产打包域，生产模块仅放最薄的无状态 SPI 钩子，调度器/混沌引擎/模拟存储/测试夹具归属测试域或清晰边界，严守 `PRODUCTION`/`PRESSURE` 物理短路。

## 3. 当前阶段
- 已完成任务启动与底座探查，正在产出 `01_server_rules.md` 并等待需求门禁（`requirement`）人工确认。
