# 本服功能规格与任务仓库 (`.ai-specs`)

本目录为独立 Git 仓库（`game_specs.git`，分支 `main`），平铺于宿主根目录，已由宿主根 `.gitignore` 隔离。

- **定位**：**仅保存本游戏服务端已有/开发中业务功能、研发测试平台与长期大类专项**的设计文档（`01_server_rules.md`、`06_design_contract.md`、`05_test_plan.md` 等）、任务记录（`tasks/`）、跨任务发现（`findings/`）及输入/变更证据（`.artifacts/`）。
- **目录治理原则**：
  - **独立业务功能 / 核心平台**：使用 `PascalCase` 新建功能目录（如 `Dragon`、`GmAndTestPlatform`）；
  - **零星 Bug 修复、环境/构建排查、小专项优化**：**复用既有大类 Feature**（如 `ServerArchitectureAndAgentReadiness`、`ProjectDocumentation`、`GmAndTestPlatform`）并分配独立 `-TaskId`，不再为单次小任务新建零散顶层目录。
- **边界**：目录存在不代表功能已完成上线或已批准，实际进度以对应 `tasks/` 与当前源码为准。
- **全景入口**：[项目根 README](../README.md) · [工作区说明](../.ai-workspace/README.md) · [知识索引](../.ai-workspace/context/README.md)

---

## 现存功能与大类专项索引 (`features/`)

### 1. 本服业务与研发测试平台
| 目录 | 定位与核心内容 |
|---|---|
| [ActivitySystem](features/ActivitySystem/) | 跨服活动体系（`CrossActivity` 生命周期、Redis 目录路由、存储 SPI、双轨绑定与跨服 RPC） |
| [ArchitectureGuardPlatform](features/ArchitectureGuardPlatform/) | 零缺陷第一阶段：基于 JDK 25 `java.lang.classfile` 的五大静态字节码架构门禁、`ScopedValue` 串行域越界织入与七段请求持久化/奖励账本守恒对账 |
| [CleanRoomMutationPlatform](features/CleanRoomMutationPlatform/) | 零缺陷第二阶段：可执行三表设计契约模板与静态门禁、外部物理净室双盲测试隔离沙盒、JavaParser AST 越界门禁及 JDK 25 同进程内存热变异反证引擎 |
| [StatefulPropertyPlatform](features/StatefulPropertyPlatform/) | 零缺陷第三阶段：基于 JDK 25 的有状态属性测试基座（`PlayerStatefulTestBase`）、极简影子参考模型、内置跨天/冷重载/重登/重发恶魔动作与 Delta-Debugging 自动路径坍缩引擎 |
| [CrossGuildWar](features/CrossGuildWar/) | 跨服公会战活动设计契约、测试覆盖与验收记录 |
| [CrossMine](features/CrossMine/) | 跨服矿区活动设计契约、测试覆盖与验收记录 |
| [CrossWorldBoss](features/CrossWorldBoss/) | 跨服世界 Boss 活动设计契约、测试覆盖与真服验收记录 |
| [DeterministicSimulationPlatform](features/DeterministicSimulationPlatform/) | 零缺陷第四阶段：单 JVM 确定性仿真底座（DST）、异步/锁/跨服 RPC/5 切点断电冷重载混沌、共享内存并发模型检查（`JDK25_DETERMINISTIC_INTERLEAVING`）与 Quint 跨服形式化协议门禁 |
| [GmAndTestPlatform](features/GmAndTestPlatform/) | 注解自描述 GM 内核、`RunMode` 安全矩阵、`0x6f` 结构化测试协议、虚拟时钟、`gm.inspect`/`gm.trace`/快照与 `simulationclient` 白盒 SDK |
| [GmCodeHotUpdate](features/GmCodeHotUpdate/) | JVM 零依赖热更新 Agent（`hotupdate-agent`）与在线代码热更闭环 |
| [MiniClientGmWorkbench](features/MiniClientGmWorkbench/) | GM 主页模块自动发现、单功能专属工作台、Protobuf 动态表单发包、回包/Push/Trace/Diff 观测 |
| [ModuleAcceptancePlatform](features/ModuleAcceptancePlatform/) | 进程内模块级双轨自动化验收（`CONTRACT` + `MATRIX_SCAN` 全量配表矩阵扫描）与沙盒虚拟存盘 |
| [OpsRepairHotPatch](features/OpsRepairHotPatch/) | 在线修数与隔离补丁工作台（M1/M2/M3）及配置隔离修复任务 |

### 2. 长期大类专项（小改造 / 排查优先复用）
| 目录 | 定位与核心内容 |
|---|---|
| [ServerArchitectureAndAgentReadiness](features/ServerArchitectureAndAgentReadiness/) | 服务端架构、存储/保存快照、支付幂等/归档/去重、工具链/构建与排查类任务汇总及 `findings/` |
| [ProjectDocumentation](features/ProjectDocumentation/) | `doc/` 架构与研发主文档、根全景导航、知识库与文档校验治理 |

---

## 使用与独立同步约定

- 在宿主项目根使用 `pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Discover`（或加 `-Feature <目标功能>`）查看任务状态。
- 批准、状态、任务、会话与验证证据须由 SOP 引擎写入，不要手改状态 JSON。
- `.artifacts/` 随本仓库保存；本机 Session/Grant/owner、`.lock` 与宿主 `.runtime/` 不作为可迁移权限。
- 同步前先审阅暂存 diff，不要默认 `git add .`：
  ```powershell
  git -C .ai-specs status
  git -C .ai-specs add -- <本任务文件>
  git -C .ai-specs diff --cached
  # 随后在 .ai-specs 目录内执行 ./commit.cmd -Message "说明" 或普通 git commit / push；拉取执行 ./pull.cmd
  ```
