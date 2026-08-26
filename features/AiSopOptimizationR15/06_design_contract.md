# AiSopOptimizationR15 技术设计契约

## 目标与范围
本设计契约明确第 15 轮评审中各项改进的具体实现方案，包括 `workflow-owner.ps1` 内部智能自愈补发 CommandGrant、时序规范与生命周期边界确立、文档表述消歧、实战教程与错误码速查补充，以及易用性增强。

## 设计条款（DC）

### DC-001：workflow-owner.ps1 智能自愈与即时 Grant 补签机制 [依据 BR-1]
1. 在 `workflow-owner.ps1` 的 `Get-ExactGrant` 函数中增加 try-catch 拦截：
   * 当捕获到 `COMMAND_GRANT_NOT_FOUND` 时，检查是否具备有效的命令上下文（`Feature`、`Agent`、`Workflow`、`SpecDirectory` 均非空且合法）；
   * 通过 `ConvertFrom-AiSopOwnerCommandIntent` 校验当前执行命令文本是否满足 canonical AST 规则；
   * 会话 ID 确定性回退优先级：读取 `$env:ANTIGRAVITY_SESSION_ID` -> `$env:AI_SESSION_ID` -> `cli-pid-$PID` 进程级标识；
   * 自动调用 `Invoke-AiSopWorkflowSession -Operation Register`（若已有当前工作区的 Session 则复用，没有则自动创建并写入 `%LOCALAPPDATA%`）；
   * 自动调用 `Invoke-AiSopWorkflowCommandGrant -Operation Issue` 生成单次消费的 `CommandGrant`；
   * 输出轻量提示 `[INFO] Direct execution detected; auto-bootstrapped CommandGrant for session <key>`；
   * 返回新生成的 Grant 对象，使后续原子事务（`Claim`/`Validate`/`Complete`/`Transfer`）无缝执行。
2. 保持对外部 Hook（如 Claude Code PreToolUse）预发 Grant 的优先消费与 100% 兼容。

### DC-002：Complete 与 SVN Commit 生命周期边界与时序固化 [依据 BR-2]
1. 在 `SUPERPOWERS_MANUAL.md`（L122、L508-520）与 `AGENTS.md`（L288-293）中明确时序：
   * **阶段 1（验证）**：AI 执行 `VerifyCompletion`（硬门禁 100% 校验门禁 APPROVED、SHA、测试覆盖矩阵无占位、编译产物）；
   * **阶段 2（释放锁）**：AI 执行 `workflow-owner.ps1 -Operation Complete` 释放工作流归属锁；
   * **阶段 3（提交真源）**：AI 自动执行 `svn status`/`svn diff` 核对，执行 `svn add`（新增文件）与 `svn delete`（删除文件），输出建议提交命令；
   * **阶段 4（人工提交）**：由开发者人工在终端审查变更并执行 `svn commit`。
2. 彻底清理 `SUPERPOWERS_MANUAL.md` 中所有 `Git worktree` 残留词句，统一为独立 SVN 工作副本（`svn checkout` 到独立目录）。

### DC-003：Brainstorming 表述统一定义 [依据 BR-3]
1. 在 `superpowers-adapter.md`（L31, L120）与 `SUPERPOWERS_MANUAL.md`（L26-29, L159）中统一措辞为：
   * *“需求与设计在同一轮 `brainstorming` skill 调用中连续产出，但分两次独立呈递人工确认（先确认 01 需求再确认 06 设计，不可合并确认）。”*

### DC-004：完成定义单一真源化与三层审查消重 [依据 BR-4]
1. `SUPERPOWERS_MANUAL.md` 完成定义小节简化为核心说明，并添加超链接指向 `AGENTS.md`「完成定义」表格；
2. `superpowers-adapter.md` 与 `SUPERPOWERS_MANUAL.md` 中的三层审查职责表提炼为精简摘要，明确指向 `AGENTS.md`「全功能审计」。

### DC-005：05_test_coverage.json 占位字段责任人与填充时机明确 [依据 BR-5]
1. 在 `AGENTS.md` L125 与 `.ai-sop/skills/implementation-engine/SKILL.md` 中明确：
   * `SyncCoverage` 生成的骨架中 `setup`/`trigger`/`assertions` 占位字段由 `implementation-engine` 在 TDD 编写测试代码时同步回填；
   * `ValidateTestCoverage` 与 `VerifyCompletion` 对 P0/P1 用例的占位字段报 FAIL 阻断，对 P2 报 WARN。

### DC-006：T2 单命令直达边界与重试上限量化 [依据 BR-6]
1. 在 `AGENTS.md` L62 中明确：
   * T2 单命令直达由 AI 尽量在单次响应内完成；若因输出长度或超时截断，AI 在下一轮自动继续（不等用户指令，总轮数不超过 3 轮）；
   * 编译失败自动修复重试最多 2 次，仍失败则停止并报告。

### DC-007：新增端到端实操演练教程与错误码速查表 [依据 BR-7]
1. 在 `SUPERPOWERS_MANUAL.md` 中补充“30 分钟从零完成一个功能”对话演练教程（以 `ShopBuyLimit` 限购为例，展示完整的提需求、澄清 3 问、01 确认、06 确认、实现到 SVN 准备的全真流程）；
2. 在 `SUPERPOWERS_MANUAL.md` 中补充常见错误码与自愈操作速查表（覆盖 `WORKFLOW_OWNER_ALREADY_ACTIVE`、`SESSION_INACTIVE`、`COMMAND_GRANT_NOT_FOUND` 等）。

### DC-008：CLI 参数与安装提示完善 [依据 BR-8]
1. 在 `SUPERPOWERS_MANUAL.md` L111 对齐 Complete 命令参数：`-Agent "<CLAUDE_CODE|COPILOT|ANTIGRAVITY|CURSOR|PI>"`;
2. 在 `ai-sop.ps1` 的 `Invoke-Installer` 中，安装成功且 Doctor 通过后输出友好提示：
   ```
   ✅ AI SOP 安装完成。
      下一步：在你的 AI 工具中输入 "开发新功能 <FeatureName>" 开始任务。
      文档：.ai-sop/SUPERPOWERS_MANUAL.md
      自检：pwsh -NoProfile -File ./ai-sop.ps1 Doctor
   ```

## 设计规则与风险控制（DR）
- DR-001: 安全不降级。Auto-grant 自愈补签必须经受严格的 AST 与物理路径检验，绝不放行非法路径、命令注入或跨功能伪造。
- DR-002: 兼容性。自愈机制不得破坏 `workflow-command-grant.tests.ps1` 和 `workflow-owner.tests.ps1` 中的现有测试用例。
- DR-003: 单文件真源性。`AGENTS.md` 保持单文件独立性，确保全工具 `@AGENTS.md` 语法稳定。

## 测试与工作流约定（TW）
- TW-001: 修改后运行 `pwsh -NoProfile -File .\.ai-sop\scripts\run-all-tests.ps1`，所有 15 套测试套件必须 100% 通过。
- TW-002: 新增/验证直接运行 `workflow-owner.ps1 -Operation Claim`（无 Pre-grant）的自动化测试场景。
- TW-003: 修改后配置代理 `http://127.0.0.1:10809` 提交 Git 仓库。
