# 本服功能规格与任务仓库 (`specs`)

本目录为独立 Git 仓库（`game_specs.git`，分支 `main`），已由外层 `.ai-workspace/.gitignore` 隔离。

- **定位**：**仅保存本游戏服务端已有/开发中业务功能、研发测试平台与架构专项**的设计文档（`01_server_rules.md`、`06_design_contract.md`、`05_test_plan.md` 等）、任务记录（`tasks/`）、跨任务发现（`findings/`）及输入/变更证据（`.artifacts/`）。
- **边界**：通用 SOP 引擎已独立演进，参考项目历史目录已清理；**目录存在不代表功能已完成上线或已批准**，实际进度以对应 `tasks/` 与当前源码为准。
- **全景入口**：[项目根 README](../../README.md) · [工作区说明](../README.md) · [知识索引](../context/README.md)

---

## 现存功能与专项索引 (`features/`)

### 1. 本服业务与研发测试平台
| 目录 | 定位与核心内容 |
|---|---|
| [GmAndTestPlatform](features/GmAndTestPlatform/) | 注解自描述 GM 内核、`RunMode` 安全矩阵、`0x6f` 结构化测试协议、虚拟时钟、`gm.inspect`/`gm.trace`/快照与 `simulationclient` 白盒 SDK |
| [MiniClientGmWorkbench](features/MiniClientGmWorkbench/) | GM 主页模块自动发现、单功能专属工作台、Protobuf 动态表单发包、回包/Push/Trace/Diff 观测 |
| [ModuleAcceptancePlatform](features/ModuleAcceptancePlatform/) | 进程内模块级双轨自动化验收（`CONTRACT` + `MATRIX_SCAN` 全量配表矩阵扫描）与沙盒虚拟存盘 |
| [Dragon](features/Dragon/README.md) | 神龙功能历史需求草案（`SERVER_RULES.md`，尚未开发与批准，开展前须按源码重审） |

### 2. 服务端架构、存储与项目文档专项
| 目录 | 定位与核心内容 |
|---|---|
| [ServerArchitectureAndAgentReadiness](features/ServerArchitectureAndAgentReadiness/) | 邮箱生命周期、RPC 语义、保存快照/写保护、支付幂等/可信归档/持久去重与验证基础设施任务与 `findings/` |
| [ProjectDocumentation](features/ProjectDocumentation/) | `doc/` 架构与研发主文档迁移刷新、根全景导航与知识库体系治理 |
| [PlayerDataCompression](features/PlayerDataCompression/) | 玩家模块 CBOR + Snappy 压缩专项任务 |
| [PlayerSaveSnapshot](features/PlayerSaveSnapshot/) | 玩家保存快照专项修复任务 |

### 3. 开发环境、工具与定向测试专项
| 目录 | 定位与核心内容 |
|---|---|
| [SimulationClient](features/SimulationClient/) | 模拟客户端工程与构建适配任务 |
| [MailScenarioTest](features/MailScenarioTest/) | 邮件协议场景测试任务 |
| [MultiAccountDevEnv](features/MultiAccountDevEnv/) | 多账号本地开发启动环境与脚本测试任务 |
| [MyBatisGenerator](features/MyBatisGenerator/) | MyBatis 生成器插件与适配任务 |
| [BuildTroubleshoot](features/BuildTroubleshoot/) | 本地构建与文件锁排查任务 |

---

## 使用与独立同步约定

- 在宿主项目根使用 `pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Discover`（或加 `-Feature <目标功能>`）查看任务状态；新功能统一使用 `PascalCase` 目录名。
- 批准、状态、任务、会话与验证证据须由 SOP 引擎写入，不要手改状态 JSON。
- `.artifacts/` 随本仓库保存；本机 Session/Grant/owner 与宿主 `.runtime/` 不作为可迁移权限。
- 同步前先审阅暂存 diff，不要默认 `git add .`：
  ```powershell
  git -C .ai-workspace/specs status
  git -C .ai-workspace/specs add -- <本任务文件>
  git -C .ai-workspace/specs diff --cached
  # 随后在 specs 目录内执行 ./commit.cmd -Message "说明" 或普通 git commit / push；拉取执行 ./pull.cmd
  ```
