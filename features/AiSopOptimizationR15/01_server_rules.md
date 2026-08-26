# AiSopOptimizationR15 需求规则

## 目标
根据第 15 轮评审反馈，对 AI SOP 流程进行体系化优化：消除非 Hook 环境下 `workflow-owner.ps1` 的 Grant 依赖死锁（实现进程内自愈自动注册），明确 Complete 与 SVN 提交的时序与生命周期边界，统一澄清 brainstorming 与审查规范，补充端到端实操演练与错误码速查，并在保持 `AGENTS.md` 现有整体结构的前提下完成契约消歧。

## 背景
经过 14 轮迭代，SOP 核心架构已基本完备。第 15 轮评审识别出跨工具执行中的隐式依赖假设（非 Claude Code 环境直接调脚本会抛 `COMMAND_GRANT_NOT_FOUND`）、文档间时序与表述微小漂移（brainstorming 呈现形式、完成定义重复、Git worktree 残留）、以及新用户缺少端到端实操样例等问题。

## 需求条款（BR）

### BR-1：workflow-owner.ps1 智能自愈与零摩擦执行
- 当 `workflow-owner.ps1` 的 `Get-ExactGrant` 无法从本地注册表中找到外部 Hook 预发的 `CommandGrant` 时，只要命令参数与工作区通过 AST/路径合法性校验，脚本应在进程内自动注册/获取活跃 Session 并生成合法即时 CommandGrant 立即消费。
- 保证在 Antigravity、Cursor、普通命令行终端或人工手动执行时，标准命令 `pwsh -File workflow-owner.ps1 ...` 均可零配置直接成功执行，彻底消除 `COMMAND_GRANT_NOT_FOUND` 阻塞。
- 完整保留 Schema 1.1 的 Session / Transaction / Grant 审计轨迹与防冲突锁机制，不降级为 1.0。

### BR-2：明确 Complete 与 SVN Commit 的时序与职责边界
- 在规范与完成定义中明确生命周期时序：开发与测试完成 $\rightarrow$ `VerifyCompletion` (硬门禁机检 100% 通过) $\rightarrow$ `workflow-owner.ps1 -Operation Complete` (释放工作流开发锁) $\rightarrow$ 人工在 SVN 工作副本中进行 `svn status/diff` 核对、`svn add/delete` 并执行 `svn commit`。
- 彻底清理 `SUPERPOWERS_MANUAL.md` 中残留的 `Git worktree` 字眼，统一为独立 SVN 工作副本。

### BR-3：统一 brainstorming 与审查表述
- 统一 `superpowers-adapter.md` 与相关文档中关于 brainstorming 的表述为：*“需求与设计在同一轮 `brainstorming` skill 调用中连续产出，但分两次独立呈递人工确认（先确认 01 需求再确认 06 设计，不可合并确认）。”*

### BR-4：完成定义与三层审查单一真源化
- `SUPERPOWERS_MANUAL.md` 中的完成定义精简并明确链接引用 `AGENTS.md`「完成定义」，杜绝多处表格参数漂移。
- 消除 `superpowers-adapter.md` 和 `SUPERPOWERS_MANUAL.md` 中三层审查职责表的逐字重复，改为摘要并指向 `AGENTS.md`。

### BR-5：明确 05_test_coverage.json 占位字段责任人与填充时机
- 明确规定：`setup`/`trigger`/`assertions` 由 `implementation-engine` 在 TDD 实现编写测试时同步回填，说明 `ValidateTestCoverage` 对 P0/P1 用例占位的阻断规则。

### BR-6：量化 T2 单命令直达边界
- 在 `AGENTS.md` 中明确 T2 单命令直达若因输出截断自动续跑不超过 3 轮，编译失败自动修复重试最多 2 次。

### BR-7：新增端到端实操演练教程与错误码速查表
- 在 `SUPERPOWERS_MANUAL.md` 中补充“30 分钟从零完成一个功能”对话演练教程（ShopBuyLimit 案例）以及常见错误码自愈速查表。

### BR-8：CLI 易用性增强与参数对齐
- 在 `SUPERPOWERS_MANUAL.md` Complete 命令中对齐 Agent 参数（包含 CURSOR 与 PI）。
- 在 `ai-sop.ps1 Install` 成功后输出明确的下一步使用指引。

## 例外与约束（EX）
- EX-1：根据用户指令，保持 `AGENTS.md` 现有整体结构不变，不拆分为子文件。
- EX-2：不修改任何业务生产代码（`src/com/**`、`WebRoot/**`、`config/**`），仅优化 SOP 文档与 `.ai-sop/scripts/` 工作流脚本。

## 验收标准（AC）
- AC-1：在无 PreToolUse Hook 的独立 PowerShell 终端中，直接运行 `workflow-owner.ps1 -Operation Claim/Validate/Complete` 均可直接成功执行并正确记录归属。
- AC-2：`SUPERPOWERS_MANUAL.md` 中彻底无 `Git worktree` 残留，完成定义与时序表述严谨一致。
- AC-3：修改后本地运行 `.\.ai-sop\scripts\run-all-tests.ps1`，所有测试套件 100% PASS。
- AC-4：修改后配置代理 `http://127.0.0.1:10809` 成功提交到 git。
