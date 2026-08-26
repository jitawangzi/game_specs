# AI SOP P0 一致性与可复制性规则

## A. 目标

修复当前 AI SOP 在流程声明、Owner/审批门禁、生产编辑 Guard 与版本分发上的不一致，使同一份 SOP 能在全新 Git clone 与全新 SVN working copy 中按锁定版本重建，并让 Claude Code、GitHub Copilot、Antigravity、Cursor 四个本地 harness 使用同一套 `SUPERPOWERS` 归属和门禁语义。

本期只修复现有流程基础设施，不迁移领域知识、Skill、规范产物或生产业务代码。

## B. 范围边界

| 项目 | 是否在 P0 范围 |
|---|---|
| `CLAUDE_CODE`、`COPILOT`、`ANTIGRAVITY`、`CURSOR` 四端 Owner 生命周期一致 | 是 |
| Superpowers 无 runtime 的需求/设计审批与 SHA 门禁 | 是 |
| 保留 legacy runtime 审批兼容路径 | 是 |
| 四端生产编辑 Guard fail-closed 与 Owner 精确匹配 | 是 |
| `gameserver_sop_skill` 独立 Git 仓库继续作为唯一 SOP 内容源 | 是 |
| Git 正规 submodule 固定 SOP 版本 | 是 |
| SVN working copy 通过锁版本的一键安装器重建 SOP | 是 |
| `.agent` / `.gemini` 本地兼容入口由安装器生成 | 是 |
| 修改 Java 生产代码、业务配置或既有功能规格 | 否 |
| 将全部 SOP 物理迁移到 `.agents/` 或 vendor 到 SVN | 否 |
| Codex、Pi、deepseek-harness、SDK、Cloud Agent 的 STRICT 认证 | 否，后续阶段处理 |
| Linux/macOS 的本地门禁与安装认证 | 否，本期只认证 Windows + PowerShell 7 |

## C. 规则

### BR-1 唯一内容源与版本锁

- `gameserver_sop_skill` 独立 Git 仓库是 SOP 内容的唯一可编辑权威源。
- 游戏服务器仓库只记录权威仓库地址、完整 commit SHA 与安装/验证入口，不维护第二份可手工编辑的 SOP 正文。
- Git 与 SVN 两种工作区安装出的 `.claude` 必须解析到同一个锁定 commit。
- 允许通过显式配置使用公司镜像地址，但镜像内容必须能解析到锁文件声明的同一 commit；不得静默改用最新分支。

### BR-2 Git clone 可复制性

- 根 Git 仓库使用正规的 `.gitmodules` 声明管理唯一 `.claude` submodule。
- `.agent` 与 `.gemini` 不再作为指向同一提交的独立 gitlink。
- 全新 Git clone 在执行标准 submodule 初始化或统一安装命令后，必须得到锁定的 `.claude` 内容和所需本地 harness 入口。
- 未初始化 submodule、提交不存在或检出提交与锁文件不一致时必须明确失败，不得继续使用半安装状态。

### BR-3 SVN working copy 可复制性

- 全新 SVN working copy 必须包含受版本控制的 SOP 锁文件与一键安装器。
- 安装器从唯一内容源取得锁定 commit，生成当前 Windows 工作区所需的根入口和本地适配入口。
- 相同版本重复执行必须幂等；已正确安装时只验证，不重复破坏性重建。
- 目标存在未提交/未同步的 SOP 修改时必须停止并报告，不得覆盖用户内容。
- 下载、检出、校验或入口生成失败时不得留下可被误认为安装成功的部分状态。

### BR-4 四端统一 Owner 身份

- 新流程统一使用 `Workflow=SUPERPOWERS`。
- 当前本地 harness 的合法 `Agent` 值为：`CLAUDE_CODE`、`COPILOT`、`ANTIGRAVITY`、`CURSOR`。
- 四个 Agent 均须支持同样的 `Claim -> Validate -> Complete` 生命周期和 workflow-state 修改门禁。
- `Agent` 表示实际 harness，不表示底层模型。
- `CUSTOM_SKILLS` 与 `GEMINI` 仅保留既有运行恢复能力；本期不得扩大其新 Claim 权限。

### BR-5 Superpowers 审批不依赖 legacy runtime

- Superpowers 主流程的需求与设计审批以 `00_workflow_state.json`、当前 Owner 身份、目标产物和 SHA-256 为依据，不要求创建 runtime 或 Handoff。
- `Approve -Gate requirement` 必须只在 `01_server_rules.md` 存在且当前 Owner 匹配时写入 `APPROVED + SHA-256`。
- `Approve -Gate design` 必须只在需求已有效批准、`06_design_contract.md` 存在且当前 Owner 匹配时写入 `APPROVED + SHA-256`。
- `ResetApproval -Gate requirement` 同时重置 requirement 与 design；`ResetApproval -Gate design` 只重置 design。
- 为恢复历史运行，显式传入 legacy runtime 时继续校验原有 `WAIT_REQUIREMENT_APPROVAL` / `WAIT_DESIGN_APPROVAL` 状态，不破坏既有行为。

### BR-6 生产编辑 Guard 的可控 fail-closed 边界

- 四个受支持 harness 的编辑事件必须先被归一为明确的目标文件路径和当前 workflow identity。
- 在 hook 进程获得执行机会且未被宿主超时终止的范围内，Guard 遇到 payload 无法解析、缺少目标路径、身份不完整、脚本异常或非超时失败时必须阻断并提示适配器错误。
- Guard 不得访问网络，正常无锁竞争执行目标小于 1 秒，内部锁等待必须有界并短于宿主 hook timeout。
- Claude Code 与 GitHub Copilot 的 command `PreToolUse` 超时由宿主强制 fail-open；Cursor/Antigravity 也只能以认证版本的实际宿主行为为准。P0 不得宣称脚本能覆盖宿主在进程被超时终止后的决策。
- 非生产路径继续允许编辑，不要求 Owner。
- `src\com\**`、`WebRoot\**`、`config\**` 仅在当前 session 提供的 `Workflow/Agent/OwnerId` 与机器注册表中的 ACTIVE Owner 完整匹配，且 Owner 的 workspace 与当前工作区一致时允许编辑。
- 其他功能、其他工作区或仅仅“机器上存在任意 ACTIVE Owner”不得为当前编辑授权。
- `SERVER_NEW_SKIP_OWNER_GUARD=1` 继续只用于已定义的 T1/非功能型一次性操作。

### BR-7 兼容入口不得成为第二真源

- `CLAUDE.md`、`AGENTS.md`、`ANTIGRAVITY.md`、`GEMINI.md` 及工具目录入口必须由唯一 SOP 内容源安装或验证。
- `.agent` / `.gemini` 可在 Windows 上生成为本地兼容 junction，但 junction 不是版本控制分发单元，也不是内容真源。
- `.agents` 仅承载跨工具适配内容；不得复制并允许独立修改完整 SOP。
- 生成入口必须可通过来源 commit 与内容校验识别漂移。

### BR-8 安装安全与可观测性

- 安装器必须输出：内容源、目标 commit、工作区模式（Git/SVN）、安装/验证结果和失败原因。
- 下载或检出先在临时位置完成校验，再切换到目标位置；失败时保留原有可用安装。
- 安装器不得读取、写入或输出 API Key、OAuth token、数据库密码等凭据。
- 安装器不得修改生产代码、业务配置、Git remote 或全局 Git/SVN 配置。

### BR-9 现有流程语义回归

- T1/T2/T3 分层、需求与设计两道人工门禁、独立 design-reviewer、Task 双审、最终审查、覆盖校验和验证规则保持不变。
- 既有功能规格及其审批 SHA 不因 P0 安装与门禁修改而改变。
- 已有 workflow 脚本测试必须继续通过，并补充四端 identity、无 runtime 审批、legacy runtime 审批、Guard payload 和安装器回归。

## D. 例外与非目标

### EX-1 [AUDIT-EXEMPT: P0 仅认证四个 Windows 本地 harness]

Codex、Pi、deepseek-harness、Cursor SDK/Cloud Agent 与 Linux/macOS 运行时不在本期 STRICT 认证范围。它们可读取公共文档或 Skill，但不得因本期完成而宣称通过 T3 等价认证。

### EX-2 [AUDIT-EXEMPT: 保留 `.claude` 兼容根]

本期不追求目录中立化，继续保留 `.claude` 作为现有脚本、spec 与 Claude Code 的兼容根，以避免一次性迁移既有规范产物和门禁路径。后续是否抽取中立核心由适配维护成本与认证结果决定。

### EX-3 [AUDIT-EXEMPT: SVN 仅保存安装入口]

完整 SOP 正文不 vendor 到游戏项目 SVN。SVN 保存锁文件和安装器，通过它们取得唯一外部源的锁定版本；这是避免双真源的有意设计。

### EX-4 [AUDIT-EXEMPT: 宿主 hook 超时决策不可由脚本覆盖]

Claude Code 与 GitHub Copilot 官方 command `PreToolUse` 在超时后由宿主继续默认权限流程，脚本无法强制 deny；其他 harness 同样不得超出其认证版本的宿主能力作保证。本例外仅覆盖“hook 进程被宿主超时终止、来不及返回决策”的窗口，不覆盖 malformed payload、缺字段、脚本崩溃、非超时异常或 Owner 不匹配。P0 必须通过无网络、正常路径小于 1 秒、有界锁等待、超时告警和真机版本记录把该窗口压缩并显式披露。

## E. 验收标准

- AC-1：四个 Agent 均能以 `SUPERPOWERS` 完成 Claim、Validate、workflow-state 修改和 Complete；非法组合继续被拒绝。
- AC-2：Superpowers 模式不创建 runtime/Handoff 即可完成 requirement/design Approve，并记录与当前文件一致的 SHA-256。
- AC-3：显式提供 legacy runtime 的历史审批路径仍按原 phase/status 规则通过或拒绝。
- AC-4：已批准的 01/06 被修改后，ValidateApproval/ValidateTestCoverage 必须阻断；ResetApproval 后状态和 SHA 字段符合 BR-5。
- AC-5：四端合法 Guard fixture 对匹配 Owner 的生产编辑放行；在 EX-4 以外的可控范围内，错误 Agent、OwnerId、workspace、非 ACTIVE owner、缺路径、畸形 payload、脚本崩溃和非超时异常全部阻断。
- AC-6：有效非生产路径编辑在无 Owner 时继续放行；T1 显式逃生口行为保持不变。
- AC-7：根 Git 只保留一个可解析的 `.claude` submodule 声明，不再把 `.agent/.gemini` 记录为重复 gitlink。
- AC-8：在临时目录模拟全新 Git clone，统一安装/验证命令能取得锁定 commit 并生成四端所需入口。
- AC-9：在临时目录模拟全新 SVN working copy，受版本控制的锁文件与安装器能取得同一锁定 commit；重复执行结果幂等。
- AC-10：目标 SOP 存在本地修改、远端 commit 不可用或内容校验失败时，安装器失败且不覆盖原安装、不留下成功标记。
- AC-11：入口漂移校验能识别被手工修改的生成文件，并给出重新安装/恢复指引。
- AC-12：`.claude/scripts/run-all-tests.ps1` 全部通过；新增安装器与适配器测试纳入聚合测试。
- AC-13：P0 不修改 `src\com\**`、`WebRoot\**`、`config\**`、既有功能 01/05/06 或用户当前业务改动。
- AC-14：四端正常 Guard 路径在无锁竞争下均小于 1 秒；每端记录认证版本、配置 timeout 与实测超时行为，并在交付结论中披露 EX-4。
