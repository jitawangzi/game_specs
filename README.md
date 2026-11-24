# 本服功能规格与任务仓库 (`specs`)

本目录为独立 Git 仓库（`game_specs.git`，分支 `main`），已由外层 `.ai-workspace/.gitignore` 隔离。

- **定位**：**仅保存本游戏服务端已有/开发中业务功能、研发测试平台与长期大类专项**的设计文档（`01_server_rules.md`、`06_design_contract.md`、`05_test_plan.md` 等）、任务记录（`tasks/`）、跨任务发现（`findings/`）及输入/变更证据（`.artifacts/`）。
- **目录治理原则**：
  - **独立业务功能 / 核心平台**：使用 `PascalCase` 新建功能目录（如 `Dragon`、`GmAndTestPlatform`）；
  - **零星 Bug 修复、环境/构建排查、小专项优化**：**复用既有大类 Feature**（如 `ServerArchitectureAndAgentReadiness`、`ProjectDocumentation`、`GmAndTestPlatform`）并分配独立 `-TaskId`，不再为单次小任务新建零散顶层目录。
- **边界**：目录存在不代表功能已完成上线或已批准，实际进度以对应 `tasks/` 与当前源码为准。
- **全景入口**：[项目根 README](../../README.md) · [工作区说明](../README.md) · [知识索引](../context/README.md)

---

## 现存功能与大类专项索引 (`features/`)

### 1. 本服业务与研发测试平台
| 目录 | 定位与核心内容 |
|---|---|
| [ActivitySystem](features/ActivitySystem/) | 跨服活动体系（`CrossActivity` 生命周期、Redis 目录路由、存储 SPI、双轨绑定与跨服 RPC） |
| [GmAndTestPlatform](features/GmAndTestPlatform/) | 注解自描述 GM 内核、`RunMode` 安全矩阵、`0x6f` 结构化测试协议、虚拟时钟、`gm.inspect`/`gm.trace`/快照与 `simulationclient` 白盒 SDK |
| [MiniClientGmWorkbench](features/MiniClientGmWorkbench/) | GM 主页模块自动发现、单功能专属工作台、Protobuf 动态表单发包、回包/Push/Trace/Diff 观测 |
| [ModuleAcceptancePlatform](features/ModuleAcceptancePlatform/) | 进程内模块级双轨自动化验收（`CONTRACT` + `MATRIX_SCAN` 全量配表矩阵扫描）与沙盒虚拟存盘 |
| [Dragon](features/Dragon/README.md) | 神龙功能历史需求草案（`SERVER_RULES.md`，尚未开发与批准，开展前须按源码重审） |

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
  git -C .ai-workspace/specs status
  git -C .ai-workspace/specs add -- <本任务文件>
  git -C .ai-workspace/specs diff --cached
  # 随后在 specs 目录内执行 ./commit.cmd -Message "说明" 或普通 git commit / push；拉取执行 ./pull.cmd
  ```
