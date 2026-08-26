# AiSopOptimizationR15 测试计划

## 测试用例列表

### TC-01: 无预发 Grant 场景下直接执行 Claim 自动自愈补签
<!-- meta: { "id": "TC-01", "title": "无预发 Grant 场景下直接执行 Claim 自动自愈补签", "covers": ["BR-1", "AC-1", "DC-001", "TW-002"], "priority": "P1" } -->
- **前置**：本地注册表中无对应命令的预发 CommandGrant。
- **操作**：直接执行 `pwsh -File workflow-owner.ps1 -Operation Claim -SpecDirectory ... -Feature ... -Workflow SUPERPOWERS -Agent ANTIGRAVITY -OwnerId ...`。
- **断言**：命令成功退出（exit 0），输出 `[INFO] Direct execution detected; auto-bootstrapped CommandGrant`，本地生成有效的 Active Session 与 Active Owner 文件。

### TC-02: 无预发 Grant 场景下直接执行 Validate/Complete/RebindSession 自愈
<!-- meta: { "id": "TC-02", "title": "无预发 Grant 场景下直接执行 Validate/Complete/RebindSession 自愈", "covers": ["BR-1", "AC-1", "DC-001", "TW-002"], "priority": "P1" } -->
- **前置**：已有活跃 Owner，且本地无对应命令的预发 CommandGrant。
- **操作**：直接执行 `workflow-owner.ps1 -Operation Validate` 和 `workflow-owner.ps1 -Operation Complete`。
- **断言**：命令均成功执行并正常流转状态。

### TC-03: 非法 AST 或非法路径在直接执行时依然严格拦截
<!-- meta: { "id": "TC-03", "title": "非法 AST 或非法路径在直接执行时依然严格拦截", "covers": ["BR-1", "DC-001", "DR-001"], "priority": "P1" } -->
- **前置**：传入包含非法字符、管道命令或越界工作区路径的参数。
- **操作**：执行 `workflow-owner.ps1`。
- **断言**：抛出参数或 AST 错误，不予补发 Grant，安全边界不破防。

### TC-04: 外部 Hook 预签发 Grant 依然优先正常消费
<!-- meta: { "id": "TC-04", "title": "外部 Hook 预签发 Grant 依然优先正常消费", "covers": ["BR-1", "DC-001", "DR-002"], "priority": "P1" } -->
- **前置**：通过 `Invoke-AiSopWorkflowCommandGrant -Operation Issue` 预发有效 Grant。
- **操作**：执行匹配的 `workflow-owner.ps1` 命令。
- **断言**：正常读取并消费预发 Grant，不触发自愈补发。

### TC-05: 规范文档表述消歧、Git worktree 清除与时序统一
<!-- meta: { "id": "TC-05", "title": "规范文档表述消歧、Git worktree 清除与时序统一", "covers": ["BR-2", "BR-3", "BR-4", "BR-6", "BR-7", "EX-1", "EX-2", "AC-2", "DC-002", "DC-003", "DC-004", "DC-006", "DC-007", "DR-003"], "priority": "P1" } -->
- **前置**：检查文档修改。
- **操作**：文本扫描 `SUPERPOWERS_MANUAL.md`、`superpowers-adapter.md`、`AGENTS.md`。
- **断言**：
  1. `SUPERPOWERS_MANUAL.md` 中无 `Git worktree` 残留；
  2. brainstorming 统一为“一轮调用，两次呈递”；
  3. 完成定义与三层审查表单一真源指向 `AGENTS.md`；
  4. 新增“30 分钟从零完成一个功能”与错误码速查表；
  5. T2 单命令直达量化上限已补充；
  6. AGENTS.md 顶层结构保持不变，不修改业务生产代码。

### TC-06: 05_test_coverage.json 占位字段回填责任明确
<!-- meta: { "id": "TC-06", "title": "05_test_coverage.json 占位字段回填责任明确", "covers": ["BR-5", "DC-005"], "priority": "P1" } -->
- **操作**：检查 `implementation-engine/SKILL.md` 与 `AGENTS.md`。
- **断言**：明确由 `implementation-engine` 在 TDD 编写测试时回填 `setup/trigger/assertions`。

### TC-07: ai-sop.ps1 安装成功后输出指引信息
<!-- meta: { "id": "TC-07", "title": "ai-sop.ps1 安装成功后输出指引信息", "covers": ["BR-8", "DC-008"], "priority": "P1" } -->
- **操作**：运行 `ai-sop.ps1 Install` 或查看其输出代码。
- **断言**：输出友好后续操作指引。

### TC-08: 全量测试套件 15/15 PASS 与代理提交
<!-- meta: { "id": "TC-08", "title": "全量测试套件 15/15 PASS 与代理提交", "covers": ["AC-3", "AC-4", "TW-001", "TW-003"], "priority": "P1" } -->
- **操作**：运行 `pwsh -NoProfile -File .\.ai-sop\scripts\run-all-tests.ps1` 并验证 Git 代理提交规范。
- **断言**：所有 15 套测试全部 PASS，exit code 0；配置代理提交成功。
