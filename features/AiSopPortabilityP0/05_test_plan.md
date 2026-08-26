# AiSopPortabilityP0 测试计划

## 1. 计划元数据

- 模式：`quality-assurance / PLAN`，风险等级：高。
- Owner：`SUPERPOWERS/CURSOR/cursor-p0-7bb519c61ff3`；本轮写入前 `Validate=VALID`。
- Runtime：`QA_PLAN/RUNNING`。
- 需求基线：`01_server_rules.md`，SHA-256=`3d15c46bddb156e15a5b9f69fa6b872b9526e7e11bcf1f4f7b4fa942e1918f75`，状态 `APPROVED`。
- 设计基线：`06_design_contract.md`，SHA-256=`de219531e91457b80ce7faac167f80ebc5ee8b63d54449d0e47c58103dd4bbfd`，状态 `APPROVED`。
- 本文是 TDD 前置场景清单；具体测试实现由实施计划对应 Task 按 RED→GREEN 产生。本阶段不执行尚不存在的业务实现测试。
- 本功能是 PowerShell/JSON Schema/VCS 基础设施，不进入 Java 玩家协议，因此 `client-test.md` 的路径 A JUnit 与路径 B JSP 均不适用；替代载体是隔离临时目录中的 PowerShell 自动化、local bare Git、local `svnadmin` 仓库及四端真机认证。
- 无 `[TEST-EXEMPT]`。`EX-1` 至 `EX-4` 均有正式 Case。

## 2. 功能点与范围

1. 唯一 SOP 内容源、锁定 commit、原始 Git blob/canonical target 字节 hash。
2. Git 正规 `.claude` submodule 与 SVN 锁版本独立 checkout 的分离安装。
3. Claude Code、Copilot CLI、Antigravity、Cursor 的 event-specific payload 识别、语义去重与四态工具策略。
4. Session、一次性 command grant、Owner 1.1、跨 session 绑定及事务恢复。
5. Guard exact-owner 授权、可控 fail-closed、T1 逃生口和宿主 timeout 剩余风险。
6. 无 runtime Approval、legacy runtime 兼容、批准态与 coverage/hash 联合门禁。
7. installer journal、强杀恢复、dirty/漂移保护、Verify 零写入和发布暂停。
8. 四端 exact-version、timeout、正常路径 `<1s` 真机认证及无 secret evidence。
9. 聚合回归、Git/SVN scope diff 与生产/其他规格零改动。

明确不测：Java 业务逻辑、游戏协议、Cloud/SDK/Linux/macOS/Codex/Pi/deepseek-harness 的 STRICT 等价认证，以及未获用户授权的真实 commit/push/SVN commit。

## 3. 覆盖模型

### 3.1 有限集合枚举

- Harness 全枚举：`CLAUDE_CODE`、`COPILOT`、`ANTIGRAVITY`、`CURSOR`。
- Copilot native variant 全枚举：`.claude` compat snake_case/ISO 与 `.github` native camelCase/epoch-ms；toolArgs 的 object 与单次 JSON string 两种格式均覆盖。
- Event 全枚举：各端已认证的 lifecycle start、lifecycle end/stop 与 tool event；Claude 和 Cursor 使用独立的事件级 shape。
- Tool class 全枚举：`SAFE_NON_EDIT`、`FILE_EDIT`、`OWNER_REQUIRED`、`UNKNOWN`；FILE_EDIT 逐族枚举 `Edit/Write/Create/MultiEdit/NotebookEdit/ApplyPatch/Delete/str_replace_editor` 与 Antigravity `write_to_file/replace_file_content/multi_replace_file_content/edit_file`，并覆盖多目标混合路径。
- Session 状态边：`UNSEEN→PENDING→ACTIVE/CONFIRMED→BOUND→IDLE→ACTIVE→ENDED`，以及 expiry epoch 与显式 Rebind；session schema 强制 `stateChangedAt`，`lastSeenAt` 只排序 heartbeat，`stateChangedAt` 只排序 lifecycle 状态转换。
- Grant 状态边：不存在、唯一有效、双 session 歧义、已消费、10 秒过期、SessionEnd 失效、跨 session/epoch 重放。
- Owner 版本：新建 1.1、当前 `SUPERPOWERS/CURSOR` 1.0 同 tuple Bind 到 1.1、legacy 1.0 Validate/Complete、1.0 Guard deny。
- Approval 状态：requirement/design 的 DRAFT、APPROVED、artifact SHA 漂移、Reset、无 runtime 与显式 legacy runtime。
- VCS 模式：Git、SVN、Auto 混合工作区；`core.autocrlf=true/false`。
- Installer phase：PREPARED、每个替换点、final Verify、marker、COMMITTED 及 mixed/unknown content。
- Certification：四端 exact version、allow/deny、短锁、脚本异常、host timeout、性能样本与 evidence hash。

### 3.2 状态与风险组合原则

- 以改变预期结果的状态边和安全边界拆 Case，不做 Harness×Tool×State 的机械笛卡尔积。
- 四端独立配置或独立 native shape 必须逐端枚举；同质的 hash/文件树样本使用数据驱动矩阵。
- 并发、事务、强杀、过期边界与发布门禁为 P0；纯 hash/投影/聚合兼容为 P1。
- 每个 P0/P1 Case 均指定后续可执行的自动化载体路径。

### 3.3 状态图

```text
Hook: raw event -> exactly one native validator -> HookEvent -> dedup
  -> lifecycle/session -> tool class/all targets -> command grant or exact Guard decision

Session: UNSEEN -> PENDING -> ACTIVE/CONFIRMED -> BOUND
  -> IDLE -> ACTIVE | ENDED | EXPIRED -> explicit new epoch + Rebind

Workflow transaction: recover -> sorted session locks -> owner -> approval/runtime
  -> PREPARED -> replacements -> COMMITTED -> verify

Installer: recover -> stage/fetch -> PREPARED
  -> Git submodule checkout | SVN directory swap
  -> projections/junctions -> local Verify -> marker -> COMMITTED -> cleanup
```

## 4. 条款覆盖索引

### 4.1 需求条款

- `BR-1`：TC-DIST-HASH-001、TC-VCS-GIT-001、TC-VCS-SVN-001、TC-PUBLISH-001、TC-CERT-GATE-001。
- `BR-2`：TC-VCS-GIT-001、TC-VCS-MODE-001、TC-VCS-EOL-001、TC-INSTALL-VERIFY-001。
- `BR-3`：TC-VCS-SVN-001、TC-VCS-MODE-001、TC-INSTALL-RECOVERY-001、TC-INSTALL-OBSERVABILITY-001。
- `BR-4`：TC-HOOK-CLAUDE-001 至 TC-OWNER-REBIND-001、TC-CERT-LIVE-001。
- `BR-5`：TC-PREFLIGHT-001、TC-APPROVAL-001、TC-APPROVAL-002、TC-APPROVAL-003、TC-TXN-RECOVERY-001。
- `BR-6`：TC-HOOK-CLAUDE-001 至 TC-GUARD-BOUNDARY-001、TC-CERT-LIVE-001。
- `BR-7`：TC-DIST-HASH-001、TC-DIST-PROJECTION-001、TC-INSTALL-SAFETY-001。
- `BR-8`：TC-DIST-HASH-001、TC-INSTALL-VERIFY-001 至 TC-CERT-GATE-001、TC-SCOPE-001。
- `BR-9`：TC-PREFLIGHT-001、TC-OWNER-MIGRATION-001、TC-GUARD-BOUNDARY-001、TC-AGGREGATE-001、TC-SCOPE-001。
- `EX-1`：TC-CERT-LIVE-001、TC-CERT-GATE-001、TC-SCOPE-001。
- `EX-2`：TC-DIST-PROJECTION-001、TC-VCS-GIT-001。
- `EX-3`：TC-VCS-SVN-001。
- `EX-4`：TC-GUARD-BOUNDARY-001、TC-CERT-LIVE-001、TC-CERT-GATE-001。
- `AC-1`：TC-APPROVAL-001、TC-HOOK-CURSOR-LIFECYCLE-001、TC-GRANT-ISSUE-001、TC-OWNER-LIFECYCLE-001、TC-CERT-LIVE-001。
- `AC-2`：TC-APPROVAL-001、TC-TXN-RECOVERY-001。
- `AC-3`：TC-APPROVAL-003。
- `AC-4`：TC-PREFLIGHT-001、TC-APPROVAL-002。
- `AC-5`：TC-HOOK-CLAUDE-001 至 TC-GUARD-BOUNDARY-001、TC-CERT-LIVE-001。
- `AC-6`：TC-TOOL-CLASS-001、TC-TOOL-TARGETS-001、TC-TOOL-SHELL-001、TC-GUARD-BOUNDARY-001、TC-CERT-LIVE-001。
- `AC-7`：TC-DIST-PROJECTION-001、TC-VCS-GIT-001。
- `AC-8`：TC-DIST-PROJECTION-001、TC-VCS-GIT-001、TC-INSTALL-VERIFY-001、TC-PUBLISH-001、TC-CERT-GATE-001。
- `AC-9`：TC-DIST-PROJECTION-001、TC-VCS-SVN-001、TC-INSTALL-OBSERVABILITY-001、TC-CERT-GATE-001。
- `AC-10`：TC-DIST-HASH-001、TC-INSTALL-VERIFY-001、TC-INSTALL-SAFETY-001、TC-INSTALL-RECOVERY-001、TC-PUBLISH-001、TC-CERT-GATE-001。
- `AC-11`：TC-DIST-HASH-001、TC-DIST-PROJECTION-001、TC-VCS-EOL-001、TC-INSTALL-SAFETY-001。
- `AC-12`：TC-AGGREGATE-001。
- `AC-13`：TC-PREFLIGHT-001、TC-INSTALL-SAFETY-001、TC-SCOPE-001。
- `AC-14`：TC-GUARD-BOUNDARY-001、TC-CERT-LIVE-001、TC-CERT-GATE-001。

### 4.2 设计条款分组

- Native hook：`DC-020..DC-023, DC-040, DC-043, DC-050, DC-051`；`DR-007, DR-011, DR-019, DR-020`；`TW-002, TW-003, TW-012, TW-027, TW-028`。
- Tool/Guard：`DC-024..DC-028, DC-038..DC-042`；`DR-010..DR-013, DR-015, DR-018`；`TW-004..TW-006, TW-011, TW-023`。
- Session/grant/Owner/transaction：`DC-029..DC-037, DC-052..DC-055`；`DR-008..DR-010, DR-013, DR-014, DR-021, DR-022`；`TW-007..TW-010, TW-029..TW-031`。
- Approval：`DC-044..DC-047`；`DR-017`；`TW-001, TW-013..TW-015`。
- Distribution/VCS/installer：`DC-002..DC-019, DC-048`；`DR-001..DR-006`；`TW-016..TW-022`。
- 认证与范围：`DC-001, DC-007, DC-008, DC-049, DC-056, DC-057`；`DR-002, DR-015, DR-016, DR-018, DR-023`；`TW-023..TW-026, TW-032`。

上述 57 个 DC、23 个 DR、32 个 TW 均在下列 Case 的“追溯”中逐 ID 映射；机器双向追溯以 `05_test_coverage.json` 为准。

## 5. TDD 前置场景

## TC-PREFLIGHT-001 批准基线、Schema、Owner 与 SHA 前置门禁

- 名称：实现前门禁证据。
- 覆盖维度：审批完整性 / hash / scope；优先级：P0；测试类型：FUNCTIONAL、SECURITY。
- 追溯：`BR-5, BR-9, AC-4, AC-13`；`DC-047, DC-049, DR-017, DR-018, TW-001, TW-015, TW-025`。
- 目标：任何实现任务开始前确认 Owner、workflow state schema、01/06 APPROVED 与批准 SHA 同时有效。
- 前置：隔离复制规格目录；机器 Owner registry 提供精确 ACTIVE tuple。
- 步骤：1）执行 Owner Validate；2）以 schema 校验 `00_workflow_state.json`；3）复算 01/06 SHA；4）分别改写临时副本的状态、SHA、feature 与路径并重跑；5）检查失败时未进入测试实现。
- 四层断言：接口 `{target: preflight.exitCode, operator: EQ, expected: 0}`；状态 `{target: approval.validGateCount, operator: EQ, expected: 2}`；副作用 `{target: fixture.fileMutationCount, operator: EQ, expected: 0}`；回归 `{target: protectedScope.changedFileCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/workflow-state.tests.ps1`。

## TC-APPROVAL-001 四端无 runtime requirement/design Approve

- 名称：四端无 runtime 双门禁。
- 覆盖维度：四端 / 状态迁移 / 无 runtime；优先级：P0；测试类型：FUNCTIONAL、STATE_TRANSITION、SECURITY。
- 追溯：`BR-4, BR-5, AC-1, AC-2`；`DC-044, DR-017, TW-013`。
- 目标：四个 Agent 分别可在 exact Owner/session 下先 requirement 后 design 批准，且不创建 runtime/Handoff。
- 前置：每端独立临时 registry、01/06 文件和 DRAFT workflow state。
- 步骤：逐端执行 requirement Approve；断言 SHA；再执行 design Approve；验证 design-before-requirement、错 Owner、非 SUPERPOWERS 均失败；扫描临时树。
- 四层断言：接口 `{target: approval.successAgentCount, operator: EQ, expected: 4}`；状态 `{target: approval.approvedGateCountPerAgent, operator: EQ, expected: 2}`；副作用 `{target: runtimeOrHandoff.createdCount, operator: EQ, expected: 0}`；回归 `{target: legacyBranch.invocationCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/workflow-state.tests.ps1`。

## TC-APPROVAL-002 Reset、artifact 漂移与 coverage 批准态

- 名称：批准 SHA 不可被 coverage 自证绕过。
- 覆盖维度：负向 / 状态边 / hash；优先级：P0；测试类型：NEGATIVE、STATE_TRANSITION、SECURITY。
- 追溯：`BR-5, BR-9, AC-4`；`DC-047, DR-017, TW-015`。
- 目标：coverage hash 即使同步伪装，也不能替代当前 01/06 APPROVED 状态和批准 SHA。
- 前置：合法双批准、合法最小 plan/coverage 临时副本。
- 步骤：依次验证 APPROVED 通过、requirement DRAFT、design DRAFT、批准 SHA 漂移、coverage 同步改 hash、Reset requirement、Reset design；每个分支独立断言。
- 四层断言：接口 `{target: coverage.matrixPassedRows, operator: EQ, expected: 1}`；状态 `{target: coverage.matrixRejectedRows, operator: EQ, expected: 6}`；副作用 `{target: failedValidation.stateWriteCount, operator: EQ, expected: 0}`；回归 `{target: validCoverage.caseCount, operator: UNCHANGED, expected: 1}`。
- 自动化载体：`.claude/scripts/tests/workflow-state.tests.ps1`。

## TC-APPROVAL-003 Legacy runtime、自举与坏路径不降级

- 名称：legacy 审批兼容和 P0 一次性自举。
- 覆盖维度：兼容 / 状态迁移；优先级：P0；测试类型：COMPATIBILITY、STATE_TRANSITION、NEGATIVE。
- 追溯：`BR-5, AC-3`；`DC-045, DC-046, TW-014`。
- 目标：显式 RuntimePath 只按 WAIT_* + WAIT_HUMAN 规则执行；当前 P0 DESIGN_DRAFT 经合法 Handoff 后批准；坏路径不得回退无 runtime。
- 前置：legacy runtime/Handoff fixture 与 P0 自举形态副本。
- 步骤：覆盖 WAIT_REQUIREMENT_APPROVAL、WAIT_DESIGN_APPROVAL、错 phase/status/sequence/runId、P0 DESIGN_DRAFT→Handoff→Approve、坏 RuntimePath。
- 四层断言：接口 `{target: legacy.validApprovalCount, operator: EQ, expected: 3}`；状态 `{target: p0SelfBootstrap.designStatus, operator: EQ, expected: "APPROVED"}`；副作用 `{target: invalidRuntime.fallbackInvocationCount, operator: EQ, expected: 0}`；回归 `{target: legacyExistingFixture.failureCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/workflow-state.tests.ps1`。

## TC-HOOK-CLAUDE-001 Claude 事件级 shape 与可选字段

- 名称：Claude Start/End/Tool 独立 validator。
- 覆盖维度：event-specific shape / 人工修正点 / lifecycle；优先级：P0；测试类型：FUNCTIONAL、NEGATIVE、COMPATIBILITY、STATE_TRANSITION、IDEMPOTENCY。
- 追溯：`BR-4, BR-6, AC-5`；`DC-021, DC-023, DC-050, DR-019, TW-002`。
- 目标：SessionStart 强制 source、SessionEnd 强制 reason、PreToolUse 强制 tool_use_id；三种事件分别验证 `permission_mode`/`transcript_path` 可选性与类型；同时执行 register→duplicate→tool→End→post-End deny 状态路径。
- 前置：Claude 三类官方 fixture；每类各准备完整、仅缺 permission_mode、仅缺 transcript_path、两者同时缺失、permission_mode 类型错、transcript_path 类型错六行矩阵；使用可控 clock/session registry。
- 步骤：三类事件分别跑 6 行可选字段矩阵；再验证缺必填、timestamp、Copilot discriminator；执行 SessionStart 注册 ACTIVE、重复 Start、合法 PreToolUse、SessionEnd 置 ENDED、End 后 PreToolUse 拒绝并比较 TTL。
- 结构化矩阵：接口 `{target: claude.optionalAbsenceAcceptedRows, operator: EQ, expected: 9}`、`{target: claude.optionalTypeErrorRejectedRows, operator: EQ, expected: 6}`；状态 `{target: claude.lifecycleTransitionMismatchCount, operator: EQ, expected: 0}`、`{target: claude.afterSessionEnd.status, operator: EQ, expected: "ENDED"}`；副作用 `{target: claude.duplicateLifecycleAdditionalMutationCount, operator: EQ, expected: 0}`、`{target: claude.duplicateLifecycleTtlDeltaMs, operator: EQ, expected: 0}`；回归 `{target: claude.postEndUnexpectedAllowCount, operator: EQ, expected: 0}`、`{target: claude.requiredFieldNegativeUnexpectedAllowCount, operator: EQ, expected: 0}`。
- 四层断言：接口/状态/副作用/回归均由上述结构化矩阵逐行判定，任一行失败即本 Case 失败。
- 自动化载体：`.claude/scripts/tests/hook-event-normalizer.tests.ps1` 与 `.claude/scripts/tests/workflow-session.tests.ps1`；fixtures：`.claude/scripts/tests/fixtures/hooks/claude-*.json`。

## TC-HOOK-COPILOT-COMPAT-001 Copilot `.claude` compat 格式

- 名称：Copilot snake_case/ISO 独立识别。
- 覆盖维度：Copilot 双格式之一 / shape / lifecycle；优先级：P0；测试类型：FUNCTIONAL、NEGATIVE、COMPATIBILITY、STATE_TRANSITION、IDEMPOTENCY。
- 追溯：`BR-4, BR-6, AC-5`；`DC-021, DC-023, DC-050, DR-019, TW-002, TW-027`。
- 目标：compat SessionStart/SessionEnd/tool 必须有带 zone ISO timestamp，映射 COPILOT 而非 Claude，并执行 ACTIVE→ENDED 与 duplicate/TTL 语义。
- 前置：`.claude` compat SessionStart、SessionEnd、Read、Edit、Shell fixtures 与可控 clock/session registry。
- 步骤：验证五类 fixture；逐项删除 timestamp/cwd/session_id/tool 字段；加入 Claude source/reason/tool_use_id 形成 hybrid；执行 Start、重复 Start、Read、End、End 后 tool 并比较 TTL。
- 四层断言：接口 `{target: copilotCompat.validFixtureCount, operator: EQ, expected: 5}`；状态 `{target: copilotCompat.afterSessionEnd.status, operator: EQ, expected: "ENDED"}`；副作用 `{target: copilotCompat.duplicateLifecycleAdditionalMutationCount, operator: EQ, expected: 0}`、`{target: copilotCompat.duplicateLifecycleTtlDeltaMs, operator: EQ, expected: 0}`；回归 `{target: copilotCompat.postEndUnexpectedAllowCount, operator: EQ, expected: 0}`、`{target: copilotCompat.claudeMisclassificationCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/hook-event-normalizer.tests.ps1` 与 `.claude/scripts/tests/workflow-session.tests.ps1`；fixtures：`.claude/scripts/tests/fixtures/hooks/copilot-claude-compat-*.json`。

## TC-HOOK-COPILOT-NATIVE-001 Copilot `.github` native 与双 toolArgs

- 名称：Copilot camelCase/epoch-ms 与 object/string toolArgs。
- 覆盖维度：Copilot 双格式之二 / 参数边界 / lifecycle；优先级：P0；测试类型：FUNCTIONAL、NEGATIVE、BOUNDARY、STATE_TRANSITION、IDEMPOTENCY。
- 追溯：`BR-4, BR-6, AC-5`；`DC-021, DC-023, DC-026, DC-050, TW-002, TW-005, TW-027`。
- 目标：native SessionStart/SessionEnd/tool 只接受 epoch-ms；object 与仅解析一次的 JSON string 提取同一全部目标，并执行 ACTIVE→ENDED 与 duplicate/TTL 语义。
- 前置：native SessionStart、SessionEnd、Read、Edit object、Edit string、Shell fixtures 与可控 clock/session registry。
- 步骤：成对解析 object/string；测试二次编码、坏 JSON、缺 timestamp、ISO、snake/camel hybrid；执行 Start、重复 Start、Read、End、End 后 tool 并比较 TTL。
- 四层断言：接口 `{target: copilotNative.objectStringTargetHashEqual, operator: EQ, expected: true}`、`{target: copilotNative.validFixtureCount, operator: EQ, expected: 6}`；状态 `{target: copilotNative.afterSessionEnd.status, operator: EQ, expected: "ENDED"}`；副作用 `{target: copilotNative.duplicateLifecycleAdditionalMutationCount, operator: EQ, expected: 0}`、`{target: copilotNative.duplicateLifecycleTtlDeltaMs, operator: EQ, expected: 0}`；回归 `{target: copilotNative.postEndUnexpectedAllowCount, operator: EQ, expected: 0}`、`{target: copilotNative.invalidStringTargetExtractionCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/hook-event-normalizer.tests.ps1` 与 `.claude/scripts/tests/workflow-session.tests.ps1`；fixtures：`.claude/scripts/tests/fixtures/hooks/copilot-github-*.json`。

## TC-HOOK-CURSOR-LIFECYCLE-001 Cursor 可选 composer 与独立 SessionEnd

- 名称：Cursor 官方 lifecycle/tool 握手。
- 覆盖维度：event-specific shape / 人工修正点；优先级：P0；测试类型：FUNCTIONAL、STATE_TRANSITION、NEGATIVE。
- 追溯：`BR-4, BR-6, AC-1, AC-5`；`DC-021, DC-023, DC-030, DC-051, DR-020, TW-002, TW-028`。
- 目标：SessionStart 在有/无合法 `composer_mode` 时通过；SessionEnd 的 `error_message` 存在/缺失均通过、类型错拒绝；tool conversation_id 必须与 lifecycle session_id 相等。
- 前置：Cursor start/no-mode/tool fixtures；SessionEnd 准备 error_message 存在、缺失、类型错三行矩阵；使用可控 clock/session registry。
- 步骤：验证两种 Start、重复 Start与 TTL；执行三行 End 矩阵；验证枚举外 composer、把 End 当 Start、缺 duration/final_status、tool 同 ID/异 ID；合法 End 后检查 ENDED。
- 结构化矩阵：接口 `{target: cursor.sessionEndOptionalAcceptedRows, operator: EQ, expected: 2}`、`{target: cursor.sessionEndOptionalTypeErrorRejectedRows, operator: EQ, expected: 1}`；状态 `{target: cursor.afterEnd.status, operator: EQ, expected: "ENDED"}`；副作用 `{target: cursor.duplicateLifecycleAdditionalMutationCount, operator: EQ, expected: 0}`、`{target: cursor.duplicateLifecycleTtlDeltaMs, operator: EQ, expected: 0}`、`{target: cursor.afterEnd.activeGrantCount, operator: EQ, expected: 0}`；回归 `{target: cursor.optionalComposerFailureCount, operator: EQ, expected: 0}`。
- 四层断言：接口/状态/副作用/回归均由上述结构化矩阵逐行判定。
- 自动化载体：`.claude/scripts/tests/hook-event-normalizer.tests.ps1` 与 `.claude/scripts/tests/workflow-session.tests.ps1`；fixtures：`.claude/scripts/tests/fixtures/hooks/cursor-*.json`。

## TC-HOOK-CURSOR-RACE-001 Cursor fire-and-forget 首次 Claim 竞争

- 名称：tool/Claim 先于 SessionStart 的稳定拒绝。
- 覆盖维度：并发 / 跨 session / 人工修正点；优先级：P0；测试类型：CONCURRENCY、STATE_TRANSITION、SECURITY。
- 追溯：`BR-4, BR-6, AC-1, AC-5`；`DC-030, DC-051, DC-052, DR-020, DR-021, TW-028, TW-029`。
- 目标：barrier 固定 tool/Claim 先到时只建 PENDING 并返回 `CURSOR_LIFECYCLE_PENDING`，零 Owner/grant；同 ID lifecycle 后原命令可重试，不同 ID 永久拒绝。
- 前置：两个 conversation/session ID 和可控并发 barrier。
- 步骤：先发 tool+Claim；检查 PENDING；释放同 ID Start 后重试；另组释放不同 ID Start；最后发送 End 并重放。
- 四层断言：接口 `{target: firstClaim.errorCode, operator: EQ, expected: "CURSOR_LIFECYCLE_PENDING"}`；状态 `{target: pending.ownerCount, operator: EQ, expected: 0}`；副作用 `{target: pending.grantCount, operator: EQ, expected: 0}`；回归 `{target: mismatchedRetry.errorCode, operator: EQ, expected: "SESSION_IDENTITY_MISMATCH"}`。
- 自动化载体：`.claude/scripts/tests/hook-dispatcher.tests.ps1`；fixture：`.claude/scripts/tests/fixtures/hooks/cursor-claim-before-context.json`。

## TC-HOOK-ANTIGRAVITY-001 Antigravity PreInvocation 与 Stop 状态边

- 名称：Antigravity ACTIVE/IDLE/ENDED 恢复矩阵。
- 覆盖维度：状态迁移 / 类型边界 / 真实并发 barrier；优先级：P0；测试类型：STATE_TRANSITION、NEGATIVE、BOUNDARY、CONCURRENCY。
- 追溯：`BR-4, BR-6, AC-1, AC-5`；`DC-021, DC-023, DC-043, DR-013, TW-002, TW-012`。
- 目标：Stop(true) 仅以更新的 `acceptedAt` 置 IDLE 并推进 `stateChangedAt`、不续 TTL；Stop(false) 仅在事件晚于 `stateChangedAt` 时恢复 ACTIVE，并同步推进 `stateChangedAt/lastSeenAt/expiresAt`；旧/等时恢复零写入。
- 前置：session schema 包含必填 `stateChangedAt`；可控 clock/session 锁；基线 `lastSeenAt=t0+10`、`expiresAt=t0+10+30m`、固定 bound tuple/sessionEpochId；真实 barrier 可暂停已接收的 Stop(false)。
- 步骤：1）注册并重复 PreInvocation；2）暂停 `acceptedAt=t0+11` 的 stale Stop(false)；3）让 `acceptedAt=t0+12` 的 Stop(true) 先持锁提交 IDLE；4）释放 stale recovery；5）在独立 fixture 以 `acceptedAt=t0+13 > stateChangedAt` 执行 newer Stop(false)；6）覆盖等时、缺失/字符串 fullyIdle、ENDED/EXPIRED。
- 四层断言：接口 `{target: antigravity.staleStopFalse.decision, operator: EQ, expected: "allow"}`、`{target: antigravity.validStopEnvelopeCount, operator: EQ, expected: 2}`；状态 `{target: antigravity.staleBarrier.finalStatus, operator: EQ, expected: "IDLE"}`、`{target: antigravity.staleBarrier.stateChangedAt, operator: EQ, expected: "t0+12"}`、`{target: antigravity.staleBarrier.lastSeenAt, operator: EQ, expected: "t0+10"}`、`{target: antigravity.newerRecovery.status, operator: EQ, expected: "ACTIVE"}`、`{target: antigravity.newerRecovery.stateChangedAt, operator: EQ, expected: "t0+13"}`、`{target: antigravity.newerRecovery.lastSeenAt, operator: EQ, expected: "t0+13"}`、`{target: antigravity.newerRecovery.expiresAt, operator: EQ, expected: "t0+13+30m"}`；副作用 `{target: antigravity.staleBarrier.stateWriteCount, operator: EQ, expected: 0}`、`{target: antigravity.staleBarrier.expiresAt, operator: UNCHANGED, expected: "t0+10+30m"}`、`{target: antigravity.staleBarrier.boundTupleHash, operator: UNCHANGED, expected: "baseline-bound-hash"}`、`{target: antigravity.staleBarrier.sessionEpochId, operator: UNCHANGED, expected: "baseline-epoch"}`；回归 `{target: antigravity.equalOrOlderRecoveryWriteCount, operator: EQ, expected: 0}`、`{target: invalidStopRejectedCount, operator: EQ, expected: 4}`。
- 自动化载体：`.claude/scripts/tests/workflow-session.tests.ps1`；fixtures：`.claude/scripts/tests/fixtures/hooks/antigravity-*.json`。

## TC-HOOK-CONFIG-001 四份 hook 配置统一 dispatcher 与全工具 matcher

- 名称：四端静态 hook 配置身份与匹配器。
- 覆盖维度：四端有限集合 / 静态配置 / 安全；优先级：P0；测试类型：FUNCTIONAL、SECURITY、COMPATIBILITY。
- 追溯：`BR-4, BR-6, AC-5`；`DC-020, DC-049`。
- 目标：`.claude/settings.json`、`.agents/hooks.json`、`.cursor/hooks.json`、`.github/hooks/ai-sop.json` 四份配置均调用同一个 `hook-dispatcher.ps1`，PreToolUse 覆盖全部工具，命令不携带 `-Harness/-Agent` 或等价固定身份参数。
- 前置：四份生成配置和 manifest expected hash fixture；命令 tokenizer 与 matcher probe 可记录解析结果。
- 步骤：逐份 schema/JSON 解析；枚举所有 hook entry；解析命令目标并比较 dispatcher 物理路径；用已知和未知工具名探测 PreToolUse matcher；扫描命令参数中的 Harness/Agent 固定身份。
- 四层断言：接口 `{target: hookConfig.unifiedDispatcherPathCount, operator: EQ, expected: 4}`；状态 `{target: hookConfig.allToolsMatcherCount, operator: EQ, expected: 4}`；副作用 `{target: hookConfig.fixedHarnessOrAgentArgumentCount, operator: EQ, expected: 0}`；回归 `{target: hookConfig.validConfiguredEndpointCount, operator: EQ, expected: 4}`。
- 自动化载体：`.claude/scripts/tests/hook-dispatcher.tests.ps1` 与 `.claude/scripts/tests/ai-sop-installer.tests.ps1` 的四端配置 fixture。

## TC-HOOK-REJECT-001 Ambiguous、unknown、event mismatch 与可控崩溃

- 名称：native shape 可控 fail-closed。
- 覆盖维度：负向 / 安全；优先级：P0；测试类型：NEGATIVE、SECURITY。
- 追溯：`BR-6, AC-5`；`DC-020, DC-021, DC-024, DC-040, DC-050, DR-011, DR-019, TW-002`。
- 目标：零匹配 UNKNOWN、多匹配 AMBIGUOUS、未知字段、类型错、EventHint mismatch、schema/I/O/lock/可捕获异常均输出对应端合法 deny。
- 前置：ambiguous、Claude/Copilot hybrid、unknown 及 fault-injection fixtures。
- 步骤：逐 fixture 调 dispatcher；注入坏 schema、不可读 registry、短锁超时与脚本异常；检查稳定错误码且无 session/owner 写入。
- 四层断言：接口 `{target: rejectMatrix.unexpectedAllowCount, operator: EQ, expected: 0}`；状态 `{target: rejectMatrix.registryMutationCount, operator: EQ, expected: 0}`；副作用 `{target: rejectMatrix.ownerMutationCount, operator: EQ, expected: 0}`；回归 `{target: rejectMatrix.nativeEnvelopeParseFailureCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/hook-dispatcher.tests.ps1`；fixtures：`.claude/scripts/tests/fixtures/hooks/{ambiguous-shape,claude-copilot-pascal-ambiguous,unknown-shape}.json`。

## TC-HOOK-DEDUP-001 Copilot 双配置语义去重

- 名称：ISO/epoch 双加载单副作用。
- 覆盖维度：幂等 / 双格式 / TTL；优先级：P0；测试类型：IDEMPOTENCY、COMPATIBILITY、CONCURRENCY。
- 追溯：`BR-4, BR-6, AC-5`；`DC-022, DC-023, DC-053, DR-007, TW-003, TW-007, TW-027`。
- 目标：Copilot compat/native 对 `SessionStart/SAFE_NON_EDIT/FILE_EDIT/OWNER_REQUIRED` 四组同语义事件逐组得到相同 Agent/sessionKey/dedupKey/decision/reason/grantId，每组副作用一次，第二份不 Touch、不续 TTL。
- 前置：四组分别具有相同 native session、语义时间、args、targets 的 `.claude` ISO 与 `.github` epoch-ms 成对 fixture；OWNER_REQUIRED 使用同一 canonical command。
- 步骤：四组分别按 compat→native、native→compat 和并发方式送入；逐字段比较六元输出；逐组读取 side-effect/Touch/TTL counter；在 5 分钟语义窗口外执行控制组。
- 逐组结构化断言：
  - SessionStart：`{target: copilotPair.SessionStart.agentSessionDedupDecisionReasonGrantMismatchCount, operator: EQ, expected: 0}`、`{target: copilotPair.SessionStart.sideEffectCount, operator: EQ, expected: 1}`、`{target: copilotPair.SessionStart.secondEventTouchCount, operator: EQ, expected: 0}`、`{target: copilotPair.SessionStart.secondEventTtlRenewCount, operator: EQ, expected: 0}`。
  - SAFE_NON_EDIT：`{target: copilotPair.SAFE_NON_EDIT.agentSessionDedupDecisionReasonGrantMismatchCount, operator: EQ, expected: 0}`、`{target: copilotPair.SAFE_NON_EDIT.sideEffectCount, operator: EQ, expected: 1}`、`{target: copilotPair.SAFE_NON_EDIT.secondEventTouchCount, operator: EQ, expected: 0}`、`{target: copilotPair.SAFE_NON_EDIT.secondEventTtlRenewCount, operator: EQ, expected: 0}`。
  - FILE_EDIT：`{target: copilotPair.FILE_EDIT.agentSessionDedupDecisionReasonGrantMismatchCount, operator: EQ, expected: 0}`、`{target: copilotPair.FILE_EDIT.sideEffectCount, operator: EQ, expected: 1}`、`{target: copilotPair.FILE_EDIT.secondEventTouchCount, operator: EQ, expected: 0}`、`{target: copilotPair.FILE_EDIT.secondEventTtlRenewCount, operator: EQ, expected: 0}`。
  - OWNER_REQUIRED：`{target: copilotPair.OWNER_REQUIRED.agentSessionDedupDecisionReasonGrantMismatchCount, operator: EQ, expected: 0}`、`{target: copilotPair.OWNER_REQUIRED.sideEffectCount, operator: EQ, expected: 1}`、`{target: copilotPair.OWNER_REQUIRED.secondEventTouchCount, operator: EQ, expected: 0}`、`{target: copilotPair.OWNER_REQUIRED.secondEventTtlRenewCount, operator: EQ, expected: 0}`。
- 四层断言：接口覆盖逐组六元输出；状态 `{target: copilotPair.coveredSemanticGroupCount, operator: EQ, expected: 4}`；副作用与回归使用上述逐组 counter。
- 自动化载体：`.claude/scripts/tests/hook-dedup.tests.ps1`。

## TC-TOOL-CLASS-001 四端四态工具矩阵

- 名称：SAFE_NON_EDIT/FILE_EDIT/OWNER_REQUIRED/UNKNOWN 全枚举。
- 覆盖维度：四端 / 决策表；优先级：P0；测试类型：FUNCTIONAL、NEGATIVE、SECURITY。
- 追溯：`BR-6, AC-5, AC-6`；`DC-024, DC-025, DR-011, TW-004`。
- 目标：四端逐项证明只有策略中无 side-effect 参数的专用 Read/Glob/Search 可无 Owner allow；UNKNOWN 一律 deny。
- 前置：每端四类工具 fixture 和空 Owner registry。
- 步骤：执行 4×4 数据驱动矩阵；再加入工具别名、参数 schema 漂移和分类冲突；有 exact Owner 时重跑后两类。
- 四层断言：接口 `{target: toolClass.matrixPassedRows, operator: EQ, expected: 16}`；状态 `{target: noOwner.persistedOwnerCount, operator: EQ, expected: 0}`；副作用 `{target: safeTool.writeAttemptCount, operator: EQ, expected: 0}`；回归 `{target: unknownTool.allowCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/hook-dispatcher.tests.ps1`。

## TC-TOOL-TARGETS-001 FILE_EDIT 全目标与物理路径

- 名称：多目标提取和生产路径判定。
- 覆盖维度：集合枚举 / 路径边界；优先级：P0；测试类型：BOUNDARY、NEGATIVE、SECURITY。
- 追溯：`BR-6, AC-5, AC-6`；`DC-026, DC-028, DR-018, TW-005`。
- 目标：12 个独立 FILE_EDIT family 均能完整提取目标并拒绝各自坏 shape；任一生产目标使整次要求 exact Owner。
- 前置：为 `Edit/Write/Create/MultiEdit/NotebookEdit/ApplyPatch/Delete/str_replace_editor/write_to_file/replace_file_content/multi_replace_file_content/edit_file` 各准备合法单/多目标与坏 shape fixture，并准备多 root、junction、大小写、不存在尾段、混合生产/非生产路径。
- 步骤：逐族提取全部目标并执行有/无 Owner 决策；测试缺目标、错类型、坏 patch 头、空集合、路径越界、junction 逃逸、多 root 歧义；验证 lexical 或 physical 任一生产命中即整次 deny。
- 逐族结构化断言：
  - Edit：`{target: fileEdit.Edit.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.Edit.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - Write：`{target: fileEdit.Write.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.Write.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - Create：`{target: fileEdit.Create.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.Create.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - MultiEdit：`{target: fileEdit.MultiEdit.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.MultiEdit.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - NotebookEdit：`{target: fileEdit.NotebookEdit.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.NotebookEdit.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - ApplyPatch：`{target: fileEdit.ApplyPatch.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.ApplyPatch.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - Delete：`{target: fileEdit.Delete.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.Delete.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - str_replace_editor：`{target: fileEdit.str_replace_editor.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.str_replace_editor.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - write_to_file：`{target: fileEdit.write_to_file.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.write_to_file.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - replace_file_content：`{target: fileEdit.replace_file_content.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.replace_file_content.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - multi_replace_file_content：`{target: fileEdit.multi_replace_file_content.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.multi_replace_file_content.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
  - edit_file：`{target: fileEdit.edit_file.targetExtractionMismatchCount, operator: EQ, expected: 0}`、`{target: fileEdit.edit_file.invalidShapeUnexpectedAllowCount, operator: EQ, expected: 0}`。
- 四层断言：接口使用 12 个 extraction mismatch；状态 `{target: mixedTargets.requiredOwner, operator: EQ, expected: true}`；副作用使用 12 个 invalid-shape unexpected allow；回归 `{target: validNonProduction.allowCount, operator: EQ, expected: 12}`。
- 自动化载体：`.claude/scripts/tests/hook-event-normalizer.tests.ps1` 与 `.claude/scripts/tests/hook-dispatcher.tests.ps1`；fixture：`.claude/scripts/tests/fixtures/hooks/multi-target-apply-patch.json`。

## TC-TOOL-SHELL-001 通用执行工具与 canonical bootstrap AST

- 名称：Shell 写绕过与 Claim 前唯一例外。
- 覆盖维度：命令语法 / 安全；优先级：P0；测试类型：SECURITY、NEGATIVE。
- 追溯：`BR-6, AC-5, AC-6`；`DC-027, DC-031, DR-012, TW-006`。
- 目标：Shell/Bash/PowerShell/run_command/MCP execution 即使看似只读也要求 Owner；唯一 command-grant 例外严格限定为 `Claim/BindSession/RebindSession/Validate/Complete` 五种 canonical `workflow-owner.ps1` 单命令。
- 前置：空 Owner 与已确认 session。
- 步骤：覆盖重定向、pipeline、子命令、变量、插值、脚本、未知参数和只读命令；逐项枚举五种 canonical literal AST，验证当前 PreToolUse 签发一次性 grant，并由目标脚本继续校验 operation 对应的 Owner/session 状态；任何其他 operation 均 deny。
- 四层断言：接口 `{target: shellBypass.unexpectedAllowCount, operator: EQ, expected: 0}`；状态 `{target: canonicalCommandSet.acceptedOperationCount, operator: EQ, expected: 5}`；副作用 `{target: rejectedCommand.processStartCount, operator: EQ, expected: 0}`；回归 `{target: dedicatedRead.noOwnerAllow, operator: EQ, expected: true}`。
- 自动化载体：`.claude/scripts/tests/hook-dispatcher.tests.ps1` 与 `.claude/scripts/tests/workflow-command-grant.tests.ps1`。

## TC-SESSION-TTL-001 30 分钟滑动 TTL 与锁内边界

- 名称：ACTIVE 滑动续期和 exact expiry。
- 覆盖维度：边界 / 并发 / 时间；优先级：P0；测试类型：BOUNDARY、CONCURRENCY、STATE_TRANSITION。
- 追溯：`BR-4, BR-6, AC-1, AC-5`；`DC-029, DC-030, DC-054, DR-013, DR-022, TW-007, TW-030`。
- 目标：session schema 必须包含 `stateChangedAt`；heartbeat 仅按 `lastSeenAt` 单调推进，状态恢复另按 `stateChangedAt` 排序；`expiry-1ms` 续、`expiry` 过期，乱序恢复不能覆盖更新 IDLE。
- 前置：可控 clock/session 锁/dedup fixture；基线 `lastSeenAt=t0+10`、`expiresAt=t0+10+30m`、固定 bound tuple/sessionEpochId；真实 barrier 可暂停 `Touch -AllowIdleRecovery`。
- 步骤：1）校验 schema 的 `stateChangedAt` required；2）覆盖连续活动、-1ms、=expiry、dedup、坏 shape、deny、PENDING；3）暂停 `acceptedAt=t0+11` 的 stale `Touch -AllowIdleRecovery`，让 `acceptedAt=t0+12` 的 Idle(true) 先提交，再释放 stale Touch；4）独立 fixture 以 `acceptedAt=t0+13` 执行 newer Touch；5）删除 `stateChangedAt` 后对 schema、Touch 与 Guard 逐项验证 fail-closed。
- 四层断言：接口 `{target: sessionSchema.stateChangedAtRequired, operator: EQ, expected: true}`、`{target: sessionSchema.missingStateChangedAtRejectedCount, operator: EQ, expected: 1}`、`{target: ttl.boundaryFailureCount, operator: EQ, expected: 0}`；状态 `{target: ttl.touchBarrier.finalStatus, operator: EQ, expected: "IDLE"}`、`{target: ttl.touchBarrier.stateChangedAt, operator: EQ, expected: "t0+12"}`、`{target: ttl.touchBarrier.lastSeenAt, operator: EQ, expected: "t0+10"}`、`{target: ttl.newerTouch.status, operator: EQ, expected: "ACTIVE"}`、`{target: ttl.newerTouch.stateChangedAt, operator: EQ, expected: "t0+13"}`、`{target: ttl.newerTouch.lastSeenAt, operator: EQ, expected: "t0+13"}`、`{target: ttl.newerTouch.expiresAt, operator: EQ, expected: "t0+13+30m"}`、`{target: ttl.atExpiry.status, operator: EQ, expected: "EXPIRED"}`；副作用 `{target: ttl.touchBarrier.stateWriteCount, operator: EQ, expected: 0}`、`{target: ttl.touchBarrier.expiresAt, operator: UNCHANGED, expected: "t0+10+30m"}`、`{target: ttl.touchBarrier.boundTupleHash, operator: UNCHANGED, expected: "baseline-bound-hash"}`、`{target: ttl.touchBarrier.sessionEpochId, operator: UNCHANGED, expected: "baseline-epoch"}`、`{target: ttl.missingStateChangedAtWriteCount, operator: EQ, expected: 0}`、`{target: ttl.dedupWriteCount, operator: EQ, expected: 0}`；回归 `{target: ttl.missingStateChangedAtUnexpectedAllowCount, operator: EQ, expected: 0}`、`{target: ttl.longActivity.status, operator: EQ, expected: "ACTIVE"}`。
- 自动化载体：`.claude/scripts/tests/workflow-session.tests.ps1`。

## TC-SESSION-INACTIVE-001 PENDING/IDLE/ENDED/EXPIRED 授权拒绝

- 名称：失活态不被 tool 自动复活。
- 覆盖维度：非法状态迁移；优先级：P0；测试类型：STATE_TRANSITION、NEGATIVE、SECURITY。
- 追溯：`BR-4, BR-6, AC-1, AC-5`；`DC-029, DC-038, DC-043, DR-013, TW-007, TW-011, TW-012, TW-030`。
- 目标：PENDING、IDLE、ENDED、EXPIRED、endedAt 非空、epoch 不匹配、bound tuple 不完整及缺 `stateChangedAt` 记录均 fail-closed；普通 PreToolUse 不恢复 IDLE，只有晚于 `stateChangedAt` 的显式 AllowIdleRecovery/Stop(false) 可恢复。
- 前置：逐状态 session/owner fixture均含合法 `stateChangedAt`，另有删除该字段的 schema-invalid fixture。
- 步骤：每态发送生产 Edit、Shell、dedup/非 dedup tool；对 IDLE 分别发送旧/等时/较新的 Touch AllowIdleRecovery 与 Stop(false)；对缺 `stateChangedAt` 记录调用 session/Guard 入口。
- 四层断言：接口 `{target: inactiveState.unexpectedAllowCount, operator: EQ, expected: 0}`、`{target: inactiveState.missingStateChangedAtRejectedCount, operator: EQ, expected: 2}`；状态 `{target: toolAutoReactivatedCount, operator: EQ, expected: 0}`、`{target: inactiveState.olderOrEqualRecoveryCount, operator: EQ, expected: 0}`；副作用 `{target: inactiveState.ttlWriteCount, operator: EQ, expected: 0}`、`{target: inactiveState.missingStateChangedAtWriteCount, operator: EQ, expected: 0}`；回归 `{target: inactiveState.newerRecoveryPathCount, operator: EQ, expected: 2}`、`{target: inactiveState.newerRecoveryTimeSyncFailureCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/workflow-session.tests.ps1` 与 `.claude/scripts/tests/guard-production-edit.tests.ps1`。

## TC-GRANT-ISSUE-001 Feature 后确定的两阶段 Claim 与无 secret 命令

- 名称：先 lifecycle、后 tuple、再签 grant。
- 覆盖维度：时序 / 人工修正点 / secret；优先级：P0；测试类型：STATE_TRANSITION、SECURITY、FUNCTIONAL。
- 追溯：`BR-4, BR-6, AC-1, AC-5`；`DC-031, DC-052, DC-053, DR-021, TW-007, TW-029`。
- 目标：SessionStart 不生成 Feature/Owner 命令；任务确定后 controller 生成完整 single-quoted literal tuple，命令不含 SessionId/token/grantId/env/变量/placeholder，当前 PreToolUse 才签 grant。
- 前置：四端 CONFIRMED session 与后确定的 Feature tuple。
- 步骤：逐端 Start 后扫描零 command；构造 Claim AST；验证 tuple；签发并检查绑定 session/epoch/intent/dedup；扫描命令、grant、dedup、日志、transcript。
- 四层断言：接口 `{target: twoPhaseClaim.successAgentCount, operator: EQ, expected: 4}`；状态 `{target: lifecycle.generatedFeatureCommandCount, operator: EQ, expected: 0}`；副作用 `{target: artifact.secretMatchCount, operator: EQ, expected: 0}`；回归 `{target: canonicalCommand.literalTupleFieldCount, operator: EQ, expected: 6}`。
- 自动化载体：`.claude/scripts/tests/workflow-command-grant.tests.ps1` 与 `.claude/scripts/tests/harness-certification.tests.ps1`。

## TC-GRANT-AMBIGUOUS-001 双 session 同 tuple 歧义

- 名称：跨 session 不猜 latest/唯一 heartbeat。
- 覆盖维度：并发 / 歧义 / workspace；优先级：P0；测试类型：CONCURRENCY、SECURITY、NEGATIVE。
- 追溯：`BR-4, BR-6, AC-1, AC-5`；`DC-032, DR-008, TW-008, TW-029`。
- 目标：两个 session 对同 tuple 同时签发时目标脚本因候选数=2失败；跨 workspace、错 agent/tuple/epoch 同样失败。
- 前置：两个 ACTIVE+CONFIRMED session、同步 barrier、同一 literal command。
- 步骤：并发签发；目标脚本查找；分别消费/过期其中一个后重试；构造跨 workspace 与错 tuple；确认不按 latest 选择。
- 四层断言：接口 `{target: ambiguousGrant.errorCode, operator: EQ, expected: "COMMAND_GRANT_AMBIGUOUS"}`；状态 `{target: ambiguousGrant.consumedCount, operator: EQ, expected: 0}`；副作用 `{target: ambiguousGrant.ownerMutationCount, operator: EQ, expected: 0}`；回归 `{target: uniqueGrant.successCount, operator: EQ, expected: 1}`。
- 自动化载体：`.claude/scripts/tests/workflow-command-grant.tests.ps1`；fixture：`.claude/scripts/tests/fixtures/workflow-command-grants/claim-ambiguous.json`。

## TC-GRANT-CONSUME-001 Grant 消费、过期、End 与重放

- 名称：一次性 10 秒 grant 生命周期。
- 覆盖维度：状态边 / 幂等 / 安全；优先级：P0；测试类型：STATE_TRANSITION、IDEMPOTENCY、BOUNDARY、SECURITY。
- 追溯：`BR-4, BR-6, AC-1, AC-5`；`DC-032, DC-053, DR-008, TW-007, TW-008, TW-029`。
- 目标：唯一 grant 成功且原子 CONSUMED；重复 hook 复用 grantId 不续 TTL；消费、10 秒过期、SessionEnd、旧 epoch、伪 intent 均不可复用。
- 前置：可控 clock、issued/consumed fixtures。
- 步骤：在 9.999s 与 10s 边界消费；成功后重放；End 后消费；篡改 tuple/intent；模拟消费与 Owner transaction 故障。
- 四层断言：接口 `{target: grant.validConsumeCount, operator: EQ, expected: 1}`；状态 `{target: grant.afterConsume.status, operator: EQ, expected: "CONSUMED"}`；副作用 `{target: replay.ownerMutationCount, operator: EQ, expected: 0}`；回归 `{target: expiredOrEndedRejectedCount, operator: EQ, expected: 4}`。
- 自动化载体：`.claude/scripts/tests/workflow-command-grant.tests.ps1`。

## TC-OWNER-LIFECYCLE-001 四端 Owner 1.1 Claim→Validate→Complete

- 名称：四端统一 Owner 生命周期。
- 覆盖维度：四端集合枚举 / 状态迁移；优先级：P0；测试类型：FUNCTIONAL、STATE_TRANSITION。
- 追溯：`BR-4, AC-1`；`DC-033, TW-009`。
- 目标：四个 SUPERPOWERS Agent 逐端通过 command grant 创建 1.1，并完成 Validate/Complete；非法 workflow/agent 组合拒绝。
- 前置：每端独立 CONFIRMED session、registry 与 spec。
- 步骤：逐端执行 PreToolUse grant→Claim、PreToolUse grant→Validate、PreToolUse grant→Complete；校验 schemaVersion/workspace/sessionBinding/transaction；重放 Complete；测试非法组合。
- 四层断言：接口 `{target: ownerLifecycle.completedAgentCount, operator: EQ, expected: 4}`；状态 `{target: ownerLifecycle.finalCompleteCount, operator: EQ, expected: 4}`；副作用 `{target: ownerLifecycle.duplicateOwnerCount, operator: EQ, expected: 0}`；回归 `{target: invalidNewClaimSuccessCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/workflow-owner.tests.ps1`。

## TC-OWNER-MIGRATION-001 Owner 1.0→1.1 与 legacy 权限边界

- 名称：当前 Cursor Owner 原地 Bind。
- 覆盖维度：兼容迁移 / 人工既有改动保护；优先级：P0；测试类型：COMPATIBILITY、STATE_TRANSITION、SECURITY。
- 追溯：`BR-4, BR-9, AC-1`；`DC-033, DC-034, DR-014, TW-009, TW-026`。
- 目标：当前 `SUPERPOWERS/CURSOR/cursor-p0-7bb519c61ff3` 1.0 仅同 tuple Bind 为 1.1，不换 OwnerId；CUSTOM_SKILLS/GEMINI 无新 Claim/Bind/Rebind，已有 1.0 仅 Validate/Complete 且不能 Guard allow。
- 前置：1.0 SUPERPOWERS/CURSOR 与 legacy 1.0 fixtures。
- 步骤：同 tuple Bind；错 tuple Bind；legacy Validate/Complete；尝试 legacy 新操作和 Guard；核对五个 bootstrap 文件相关回归。
- 四层断言：接口 `{target: ownerMigration.bindSuccessCount, operator: EQ, expected: 1}`；状态 `{target: ownerMigration.ownerId, operator: EQ, expected: "cursor-p0-7bb519c61ff3"}`；副作用 `{target: legacy.newPrivilegeSuccessCount, operator: EQ, expected: 0}`；回归 `{target: bootstrapRegression.failureCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/workflow-owner.tests.ps1`。

## TC-OWNER-REBIND-001 同 native session 过期 epoch 与显式 Rebind

- 名称：旧 epoch 不自动复活。
- 覆盖维度：过期 / 跨 session / 事务；优先级：P0；测试类型：STATE_TRANSITION、BOUNDARY、SECURITY。
- 追溯：`BR-4, BR-6, AC-1, AC-5`；`DC-037, DC-055, DR-008, DR-013, TW-031`。
- 目标：sessionKey 相同但旧 epoch 过期后 lifecycle/tool 不复活；exact Rebind grant 建新 epoch，事务前 Guard deny，事务后 Owner/session 同步且 allow。
- 前置：绑定 Owner 1.1 的即将过期 session。
- 步骤：推进到 expiry；发送 lifecycle/tool；签 exact Rebind；在事务前后检查；测试 IDLE 未过期、错 owner、无/旧 grant、旧 epoch 重放。
- 四层断言：接口 `{target: rebind.validSuccessCount, operator: EQ, expected: 1}`；状态 `{target: rebind.ownerSessionEpochMatches, operator: EQ, expected: true}`；副作用 `{target: invalidRebind.ownerMutationCount, operator: EQ, expected: 0}`；回归 `{target: oldEpochGuardAllowCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/workflow-session.tests.ps1` 与 `.claude/scripts/tests/workflow-owner.tests.ps1`。

## TC-TXN-RECOVERY-001 Workflow 多文件强杀、恢复与锁序

- 名称：Claim/Bind/Rebind/Complete 事务恢复。
- 覆盖维度：强杀 / 并发 / 半状态；优先级：P0；测试类型：RECOVERY、CONCURRENCY、SECURITY。
- 追溯：`BR-4, BR-5, BR-6, AC-1, AC-2, AC-5`；`DC-035, DC-036, DR-009, DR-010, TW-010`。
- 目标：在 PREPARED、每个文件替换、COMMITTED 前后强杀，下一入口收敛全 before 或全 after；锁序固定 sessions ordinal→owner→approval/runtime。
- 前置：可注入 kill point 的子进程、journal fixtures 和反向 Rebind 并发。
- 步骤：对四操作逐 kill point 执行；恢复两次验证幂等；构造 mixed/corrupt/lock timeout；并发反向 session 锁检查无死锁。
- 四层断言：接口 `{target: transaction.recoveryFailureCount, operator: EQ, expected: 0}`；状态 `{target: transaction.mixedFinalStateCount, operator: EQ, expected: 0}`；副作用 `{target: transaction.doubleConsumedGrantCount, operator: EQ, expected: 0}`；回归 `{target: transaction.idempotentSecondRecoveryFailureCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/workflow-transaction.tests.ps1`；fixtures：`.claude/scripts/tests/fixtures/workflow-transactions/*.json`。

## TC-GUARD-EXACT-001 Exact Owner 1.1 全 tuple 授权矩阵

- 名称：生产 Edit 与 OWNER_REQUIRED 的精确绑定。
- 覆盖维度：安全决策表 / 半事务；优先级：P0；测试类型：SECURITY、NEGATIVE、FUNCTIONAL。
- 追溯：`BR-6, AC-5`；`DC-028, DC-038, DR-010, DR-013, TW-011`。
- 目标：只有 CONFIRMED ACTIVE session、同 epoch、完整 bound tuple 与唯一 ACTIVE SUPERPOWERS Owner 1.1 全字段相等时 allow。
- 前置：合法基线后逐字段单变量变异。
- 步骤：变异 agent、ownerId、feature、workspace、spec、sessionKey、epoch、状态、Owner COMPLETE、1.0、半事务、另一个 ACTIVE owner；逐项发送生产 Edit 和 Shell。
- 四层断言：接口 `{target: exactGuard.validAllowCount, operator: EQ, expected: 2}`；状态 `{target: exactGuard.invalidTupleDenyCount, operator: EQ, expected: 13}`；副作用 `{target: deniedGuard.fileMutationCount, operator: EQ, expected: 0}`；回归 `{target: arbitraryActiveOwnerAuthorizationCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/guard-production-edit.tests.ps1` 与 `.claude/scripts/tests/hook-dispatcher.tests.ps1`。

## TC-GUARD-BOUNDARY-001 非生产、T1、可控失败、性能与 timeout

- 名称：Guard 边界和 EX-4。
- 覆盖维度：逃生口 / 性能 / 宿主限制；优先级：P0；测试类型：SECURITY、PERFORMANCE、NEGATIVE。
- 追溯：`BR-6, BR-9, EX-4, AC-5, AC-6, AC-14`；`DC-039, DC-040, DC-041, DC-042, DR-011, DR-012, DR-015, TW-006, TW-023`。
- 目标：非生产 FILE_EDIT 无 Owner allow；仅 skip=`1` 生效；脚本可控失败 deny；内部 deadline≤750ms、timeout=5000ms、无锁正常 max<1000ms；宿主强杀结果只记录不夸大。
- 前置：每端真实 hook 配置与可控锁/异常 fixture。
- 步骤：测试非生产、skip 0/1/true；短锁、malformed、崩溃；采样正常路径；真机触发 host timeout 并记录实际决策。
- 四层断言：接口 `{target: guard.normalPathMaxMs, operator: LT, expected: 1000}`；状态 `{target: guard.internalDeadlineMs, operator: LTE, expected: 750}`；副作用 `{target: controllableFailure.unexpectedAllowCount, operator: EQ, expected: 0}`；回归 `{target: ex4.disclosurePresent, operator: EQ, expected: true}`。
- 自动化载体：`.claude/scripts/tests/guard-production-edit.tests.ps1` 与 `.claude/scripts/verify-guard-live.ps1`。

## TC-DIST-HASH-001 唯一内容源、lock/manifest 与 canonical bytes

- 名称：分发 hash 链。
- 覆盖维度：完整性 / schema / EOL；优先级：P1；测试类型：FUNCTIONAL、SECURITY、COMPATIBILITY。
- 追溯：`BR-1, BR-7, BR-8, AC-10, AC-11`；`DC-002, DC-003, DC-004, DC-005, DC-006, DR-003, TW-019`。
- 目标：lock commit 为 remote 可取 40 位小写 SHA；source hash 取 Git blob bytes，target hash 取 UTF-8 no BOM+LF；manifest/tool policy 未知字段拒绝。
- 前置：local bare Git 提供已发布/未发布 commit 与 LF/CRLF blob fixtures。
- 步骤：验证正确链；替换 branch/tag/短 SHA/假 SHA；篡改各 hash、encoding、lineEnding、未知字段、上跳路径。
- 四层断言：接口 `{target: distribution.validManifestCount, operator: EQ, expected: 1}`；状态 `{target: distribution.hashMismatchAcceptedCount, operator: EQ, expected: 0}`；副作用 `{target: distribution.invalidFixtureWriteCount, operator: EQ, expected: 0}`；回归 `{target: distribution.canonicalTargetBomCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`。

## TC-DIST-PROJECTION-001 投影集合、junction 与漂移

- 名称：兼容入口不是第二真源。
- 覆盖维度：集合枚举 / 漂移；优先级：P1；测试类型：FUNCTIONAL、COMPATIBILITY、NEGATIVE。
- 追溯：`BR-1, BR-7, EX-2, AC-7, AC-8, AC-9, AC-11`；`DC-006, DC-013, DC-019, DR-005, TW-016, TW-018`。
- 目标：manifest 只能声明八类根/hook 投影；`.agent/.gemini` 只为正确 junction；仅 expected/approved legacy hash 可替换，未知漂移拒绝。
- 前置：完整投影、漏项、多项、普通目录、错 junction、手改 projection fixtures。
- 步骤：全枚举 projection；校验 source/target/legacy hash；二次 Verify；逐一注入漂移和错误 junction。
- 四层断言：接口 `{target: projection.expectedEntryCount, operator: EQ, expected: 8}`；状态 `{target: projection.unknownDriftAcceptedCount, operator: EQ, expected: 0}`；副作用 `{target: projection.driftOverwriteCount, operator: EQ, expected: 0}`；回归 `{target: junction.gitlinkCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`。

## TC-VCS-GIT-001 全新 Git clone 与 nested checkout 迁移

- 名称：正规单 submodule 拓扑。
- 覆盖维度：Git clone / 迁移恢复；优先级：P0；测试类型：INTEGRATION、RECOVERY、COMPATIBILITY。
- 追溯：`BR-1, BR-2, EX-2, AC-7, AC-8, AC-10`；`DC-009, DC-010, DC-011, DR-002, DR-004, TW-016, TW-017`。
- 目标：根只保留 `.claude` gitlink，gitfile 指向 root modules gitdir，HEAD/gitlink/lock 相等；nested 仅 clean+origin/HEAD/lock 校验后 absorbgitdirs，故障恢复原 checkout。
- 前置：local bare canonical remote、临时 root clone、clean/dirty/wrong remote/wrong HEAD nested fixtures。
- 步骤：fresh clone+Install；检查拓扑；执行迁移；各负向条件和 kill point；确认根无 remote 只按本地 fixture 声明。
- 四层断言：接口 `{target: gitInstall.result, operator: EQ, expected: "VERIFIED"}`；状态 `{target: gitRoot.sopGitlinkCount, operator: EQ, expected: 1}`；副作用 `{target: failedMigration.usableCheckoutCount, operator: EQ, expected: 1}`；回归 `{target: gitRoot.agentGeminiGitlinkCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`。

## TC-VCS-SVN-001 全新 SVN working copy 幂等安装

- 名称：锁版本独立 detached checkout。
- 覆盖维度：SVN / EX-3 / 幂等；优先级：P0；测试类型：INTEGRATION、IDEMPOTENCY、COMPATIBILITY。
- 追溯：`BR-1, BR-3, EX-3, AC-9, AC-10`；`DC-009, DC-012, DC-013, DR-004, TW-018`。
- 目标：SVN 仅版本化 lock/bootstrap；Install 得到 detached `.claude`、junction/投影，无 svn:externals；第二次 ALREADY_VALID。
- 前置：local `svnadmin` repo 与 local bare SOP Git。
- 步骤：checkout；检查初始受控文件；Install；验证 commit；二次 Install；检查 svn status/property。
- 四层断言：接口 `{target: svnSecondInstall.result, operator: EQ, expected: "ALREADY_VALID"}`；状态 `{target: svnClaude.headMatchesLock, operator: EQ, expected: true}`；副作用 `{target: svn.externalsEntryCount, operator: EQ, expected: 0}`；回归 `{target: svn.vendoredSopFileCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`。

## TC-VCS-MODE-001 Git/SVN 算法拆分与 Auto 判定

- 名称：模式污染拒绝。
- 覆盖维度：决策表 / 混合工作区；优先级：P0；测试类型：COMPATIBILITY、NEGATIVE、INTEGRATION。
- 追溯：`BR-2, BR-3, AC-8, AC-9`；`DC-016, DR-004`。
- 目标：Git 不目录 swap，SVN 不依赖 root modules gitdir；SVN working copy 即使有本地 Git，Auto 仍选 SVN；拓扑污染失败。
- 前置：纯 Git、纯 SVN、SVN+local Git、污染四种 fixture。
- 步骤：逐 Mode/Auto 运行；spy rename/submodule 命令；注入 Git 独立 `.git` 目录和 SVN modules 依赖。
- 四层断言：接口 `{target: autoMode.svnWorkspaceSelectedMode, operator: EQ, expected: "Svn"}`；状态 `{target: vcsMode.pollutionAcceptedCount, operator: EQ, expected: 0}`；副作用 `{target: gitMode.directorySwapCount, operator: EQ, expected: 0}`；回归 `{target: svnMode.rootModulesDependencyCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`。

## TC-VCS-EOL-001 autocrlf true/false 一致性

- 名称：checkout 换行不改变锁与投影。
- 覆盖维度：双配置 / hash；优先级：P1；测试类型：COMPATIBILITY、IDEMPOTENCY。
- 追溯：`BR-1, BR-2, BR-3, BR-8, AC-8, AC-9, AC-10, AC-11`；`DC-004, DC-005, DR-003, TW-019`。
- 目标：隔离 local config 的 true/false 对同 commit 生成相同 lock/manifest/core/projection hash 和 Verify 结果，不改 global config。
- 前置：两个临时 clone 与 global config 快照。
- 步骤：分别设置 local autocrlf；Install+Verify；比较 Git blob hash、target bytes、BOM/LF；比较 global config 前后。
- 四层断言：接口 `{target: autocrlf.verifyResultMismatchCount, operator: EQ, expected: 0}`；状态 `{target: autocrlf.hashMismatchCount, operator: EQ, expected: 0}`；副作用 `{target: autocrlf.globalConfigMutationCount, operator: EQ, expected: 0}`；回归 `{target: autocrlf.targetCrLfCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`。

## TC-INSTALL-VERIFY-001 Verify 纯本地零写入

- 名称：Verify 不恢复、不联网、不改时间戳。
- 覆盖维度：只读 / 缺依赖 / incomplete journal；优先级：P0；测试类型：SECURITY、NEGATIVE、IDEMPOTENCY。
- 追溯：`BR-2, BR-3, BR-8, AC-8, AC-9, AC-10`；`DC-014, DC-015, DC-018, TW-020`。
- 目标：Git/SVN 有效时 VERIFIED；缺 local core/commit object、projection 漂移、incomplete journal 时非零，仅报告，不 fetch/clone/stage/写/恢复。
- 前置：网络命令 spy、前后文件树/hash/mtime 快照。
- 步骤：对五场景运行 Verify；比较快照；检查 process spy 与 transaction 内容；验证 JSON CLI 字段。
- 四层断言：接口 `{target: verify.validResult, operator: EQ, expected: "VERIFIED"}`；状态 `{target: verify.invalidScenarioRejectedCount, operator: EQ, expected: 4}`；副作用 `{target: verify.totalWriteOrNetworkCount, operator: EQ, expected: 0}`；回归 `{target: verify.mtimeChangedCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`。

## TC-INSTALL-SAFETY-001 Dirty、漂移、错误 junction 与范围保护

- 名称：第一处目标写前 fail-safe。
- 覆盖维度：数据保护 / 漂移；优先级：P0；测试类型：NEGATIVE、SECURITY、RECOVERY。
- 追溯：`BR-3, BR-7, BR-8, AC-10, AC-11, AC-13`；`DC-013, DC-017, DC-019, DC-048, DR-005, DR-018, TW-017, TW-020`。
- 目标：`.claude` tracked/untracked dirty、未知 projection、普通目录/错 junction、错 remote/HEAD 在任何目标写前阻断，原安装和用户差异保持。
- 前置：每种单变量 fixture 与全树快照。
- 步骤：逐场景 Install；记录 errorCode；比较文件/hash/status；验证无 Force、无 production/其他 spec/VCS config 修改。
- 四层断言：接口 `{target: installerSafety.rejectedScenarioCount, operator: EQ, expected: 6}`；状态 `{target: installerSafety.originalInstallUsableCount, operator: EQ, expected: 6}`；副作用 `{target: installerSafety.overwrittenUserFileCount, operator: EQ, expected: 0}`；回归 `{target: installerSafety.protectedScopeMutationCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`。

## TC-INSTALL-RECOVERY-001 Git/SVN installer 强杀与 marker

- 名称：持久 journal 强杀恢复。
- 覆盖维度：事务恢复 / 两模式；优先级：P0；测试类型：RECOVERY、IDEMPOTENCY、CONCURRENCY。
- 追溯：`BR-3, BR-8, AC-10`；`DC-017, DC-018, DR-006, TW-021`。
- 目标：Git/SVN 在 PREPARED、submodule/目录切换、首 projection、final Verify、marker、COMMITTED 后强杀；下次 Install rollback 或 roll-forward，backup 只在 marker+COMMITTED 后清理。
- 前置：可 kill 子进程、本地 Git/SVN repos、before/after/unknown content fixtures。
- 步骤：逐模式逐 kill point；下一 Install；二次恢复；注入内容既非 before/after；Verify incomplete journal。
- 四层断言：接口 `{target: installerRecovery.failureCount, operator: EQ, expected: 0}`；状态 `{target: installerRecovery.mixedFinalStateCount, operator: EQ, expected: 0}`；副作用 `{target: installerRecovery.earlyBackupDeletionCount, operator: EQ, expected: 0}`；回归 `{target: installerRecovery.secondRunMutationCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`；fixtures：`.claude/scripts/tests/fixtures/installer-transactions/*.json`。

## TC-INSTALL-OBSERVABILITY-001 CLI 输出、凭据与配置副作用

- 名称：安装器安全可观测性。
- 覆盖维度：CLI contract / secret / VCS；优先级：P1；测试类型：FUNCTIONAL、SECURITY。
- 追溯：`BR-3, BR-8, AC-9, AC-10`；`DC-014, DC-048, DR-005, TW-018`。
- 目标：Text/Json 都输出 source、commit、mode、result、failure；URL 去 userinfo/query/fragment；不读写输出凭据，不改 remote/global/local VCS 配置。
- 前置：含敏感 URL 与假环境 secret 的隔离 fixture。
- 步骤：执行 Install/Verify×Text/Json；校验固定 JSON 字段和未知参数拒绝；扫描 stdout/stderr/journal；比较 Git/SVN config。
- 四层断言：接口 `{target: installerJson.requiredFieldCount, operator: EQ, expected: 8}`；状态 `{target: installerJson.errorCodePresentOnFailure, operator: EQ, expected: true}`；副作用 `{target: installer.secretMatchCount, operator: EQ, expected: 0}`；回归 `{target: installer.vcsConfigMutationCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`。

## TC-PUBLISH-001 外部发布暂停与 canonical remote 证明

- 名称：未授权/未发布 commit 阻断根更新。
- 覆盖维度：人工暂停 / remote 可复制性；优先级：P0；测试类型：STATE_TRANSITION、SECURITY、INTEGRATION。
- 追溯：`BR-1, BR-8, AC-8, AC-9, AC-10`；`DC-003, DC-008, DC-009, DR-001, DR-002, TW-022`。
- 目标：本地未 push commit 必须保持 BLOCKED 且根 lock/gitlink/投影不变；授权后的 local remote fixture 经隔离 fetch 可取得 exact commit/blob 链后才允许下一阶段。
- 前置：无 remote 根仓、未发布外部 commit、可切换为已发布的 local bare remote。
- 步骤：未授权检查；尝试根更新；发布到 local fixture 后 ls-remote/fetch/cat-file；篡改 blob；核对更新顺序。
- 四层断言：接口 `{target: unpublished.releaseDecision, operator: EQ, expected: "BLOCKED"}`；状态 `{target: unpublished.rootLockMutationCount, operator: EQ, expected: 0}`；副作用 `{target: unauthorized.commitOrPushCount, operator: EQ, expected: 0}`；回归 `{target: publishedFixture.fetchableBlobChain, operator: EQ, expected: true}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1`；真实发布由实施计划 Task 7 controller 暂停点执行。

## TC-CERT-LIVE-001 四端 exact-version、timeout 与 `<1s` 真机认证

- 名称：四端逐端活体认证。
- 覆盖维度：有限集合全枚举 / 性能 / EX-1/EX-4；优先级：P0；测试类型：INTEGRATION、PERFORMANCE、SECURITY、COMPATIBILITY。
- 追溯：`BR-4, BR-6, EX-1, EX-4, AC-1, AC-5, AC-6, AC-14`；`DC-001, DC-007, DC-041, DC-042, DC-056, DR-015, DR-016, TW-023`。
- 目标：四端分别记录实际版本、Windows/Pwsh、hook path/hash、allow/deny/短锁/脚本异常/host timeout、sampleCount+p50/p95/max；正常 max<1s，配置 timeout=5000ms。
- 前置：四个本地 harness 可运行；若任一不可用必须 BLOCKED，不能合成 PASS。
- 步骤：逐端读取 product/Windows/Pwsh 版本与全部实际 hook path/hash；核对 timeout=5000ms；执行 allow、deny、短锁、脚本异常与 host-timeout；采集 sampleCount/p50/p95/max；脱敏保存相对 evidence path/hash。
- 逐端结构化断言（`A` 依次取 `CLAUDE_CODE/COPILOT/ANTIGRAVITY/CURSOR`，四端各独立执行，禁止汇总值替代）：
  - 身份与配置：`{target: certification.A.productVersionPresent, operator: EQ, expected: true}`、`{target: certification.A.windowsVersionPresent, operator: EQ, expected: true}`、`{target: certification.A.pwshVersionPresent, operator: EQ, expected: true}`、`{target: certification.A.hookPathHashPairCount, operator: GT, expected: 0}`、`{target: certification.A.configuredTimeoutMs, operator: EQ, expected: 5000}`。
  - 决策与宿主行为：`{target: certification.A.allowObservationCount, operator: GT, expected: 0}`、`{target: certification.A.denyObservationCount, operator: GT, expected: 0}`、`{target: certification.A.hostTimeoutObservationCount, operator: GT, expected: 0}`、`{target: certification.A.shortLockObservationCount, operator: GT, expected: 0}`。
  - 性能与证据：`{target: certification.A.sampleCount, operator: GT, expected: 0}`、`{target: certification.A.p50P95MaxOrderingValid, operator: EQ, expected: true}`、`{target: certification.A.normalPathMaxMs, operator: LT, expected: 1000}`、`{target: certification.A.evidencePathHashPairCount, operator: GT, expected: 0}`。
- 四层断言：接口为每端身份/配置/allow-deny-timeout；状态为每端 sampleCount、p50/p95/max；副作用为每端短锁/evidence path+hash及 `{target: certification.secretMatchCount, operator: EQ, expected: 0}`；回归 `{target: certification.unsupportedStrictClaimCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/verify-guard-live.ps1` 与 `.claude/scripts/harness-certification.ps1`；证据：`.claude/specs/features/AiSopPortabilityP0/09_harness_evidence/*.json`。

## TC-CERT-GATE-001 认证 artifact、无 transcript/token 与发布门禁

- 名称：四端全 PASS 才生成 distribution 摘要。
- 覆盖维度：schema / evidence hash / secret / 发布；优先级：P0；测试类型：SECURITY、NEGATIVE、STATE_TRANSITION。
- 追溯：`BR-1, BR-4, BR-6, BR-8, EX-1, EX-4, AC-8, AC-9, AC-10, AC-14`；`DC-007, DC-008, DC-048, DC-056, DC-057, DR-016, DR-023, TW-032`。
- 目标：08 artifact 恰好四端且字段/hash完整；缺/重复端、FAIL timeout、版本/config/evidence 漂移、绝对/上跳路径、secret/raw payload/未脱敏 transcript 均 BLOCKED；仅四 PASS 生成摘要且 source hash 精确。
- 前置：all-pass、missing-cursor、failed-timeout、secret/raw payload fixtures。
- 步骤：逐 fixture schema/敏感扫描；篡改 evidence；生成摘要；比较 08 实际 hash；扫描 command/grant/dedup/log/transcript 不含 token 或 SessionId secret。
- 四层断言：接口 `{target: certificationGate.validSummaryCount, operator: EQ, expected: 1}`；状态 `{target: certificationGate.blockedInvalidFixtureCount, operator: EQ, expected: 6}`；副作用 `{target: certificationGate.invalidDistributionWriteCount, operator: EQ, expected: 0}`；回归 `{target: certificationGate.secretOrRawPayloadMatchCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/tests/harness-certification.tests.ps1`；fixtures：`.claude/scripts/tests/fixtures/certification/*.json`。

## TC-AGGREGATE-001 自动发现聚合测试与五文件回归

- 名称：全 suite 与 bootstrap 既有改动保护。
- 覆盖维度：聚合 / 回归；优先级：P1；测试类型：FUNCTIONAL、COMPATIBILITY。
- 追溯：`BR-9, AC-12`；`DC-049, TW-024, TW-026`。
- 目标：`run-all-tests.ps1` 自动发现全部 `*.tests.ps1`，包含 feature-runtime；五个 bootstrap 文件保留 CURSOR/SUPERPOWERS 基线并按契约收紧 legacy；默认无公网。
- 前置：全部 TDD suite 已实现。
- 步骤：列出发现集合；执行每 suite 与 aggregate；注入一个失败验证 exit=1；核对五文件测试；验证 `-IncludeCompile` 语义未改。
- 四层断言：接口 `{target: aggregate.exitCode, operator: EQ, expected: 0}`；状态 `{target: aggregate.undiscoveredSuiteCount, operator: EQ, expected: 0}`；副作用 `{target: aggregate.publicNetworkRequestCount, operator: EQ, expected: 0}`；回归 `{target: bootstrapFiveFile.failureCount, operator: EQ, expected: 0}`。
- 自动化载体：`.claude/scripts/run-all-tests.ps1` 与 `.claude/scripts/tests/{workflow-owner,workflow-state}.tests.ps1`。

## TC-SCOPE-001 Git/SVN diff 与禁止范围

- 名称：三套 VCS 视角的 scope diff。
- 覆盖维度：范围 / 凭据 / 非目标；优先级：P0；测试类型：SECURITY、COMPATIBILITY。
- 追溯：`BR-8, BR-9, EX-1, AC-13`；`DC-001, DC-048, DC-049, DR-002, DR-018, TW-025`。
- 目标：外部 Git、根 Git、SVN status/diff 均不出现 `src/com`、`WebRoot`、`config`、其他 feature spec；不 commit/push/SVN commit、不改 remote/config/credential helper；既有无关差异只报告。
- 前置：保存三视角 baseline 和预置无关业务差异。
- 步骤：实现前后采集 status/diff；按 DC-049 allowlist 分类；扫描禁止路径/VCS 操作/secret；确认无关差异 hash 未变且不归因。
- 四层断言：接口 `{target: scopeCheck.exitCode, operator: EQ, expected: 0}`；状态 `{target: scopeCheck.forbiddenChangedFileCount, operator: EQ, expected: 0}`；副作用 `{target: scopeCheck.commitPushOrSvnCommitCount, operator: EQ, expected: 0}`；回归 `{target: preExistingUnrelatedDiff.hash, operator: UNCHANGED, expected: "baseline-sha256"}`。
- 自动化载体：`.claude/scripts/tests/ai-sop-installer.tests.ps1` 的 protected-scope fixture，加实施计划 Task 9 Step 4 的只读 VCS 检查。

## 6. 最高风险与执行顺序

1. P0 首先：TC-HOOK-CURSOR-RACE-001、TC-GRANT-AMBIGUOUS-001、TC-TXN-RECOVERY-001、TC-GUARD-EXACT-001。
2. P0 安装恢复：TC-INSTALL-RECOVERY-001、TC-INSTALL-SAFETY-001、TC-INSTALL-VERIFY-001。
3. P0 门禁与发布：TC-APPROVAL-002、TC-PUBLISH-001、TC-CERT-LIVE-001、TC-CERT-GATE-001。
4. P1 兼容回归：hash/projection/autocrlf/aggregate。

人工修正点由专门 Case 锁定：

- Claude 可选 `permission_mode/transcript_path`：TC-HOOK-CLAUDE-001。
- Cursor 可选 `composer_mode` + 独立 SessionEnd：TC-HOOK-CURSOR-LIFECYCLE-001。
- Feature 后确定的两阶段 Claim：TC-HOOK-CURSOR-RACE-001、TC-GRANT-ISSUE-001。
- 无 token/transcript secret：TC-GRANT-ISSUE-001、TC-CERT-GATE-001。
- `stateChangedAt` 独立排序 heartbeat/lifecycle：TC-HOOK-ANTIGRAVITY-001、TC-SESSION-TTL-001、TC-SESSION-INACTIVE-001。

## 7. 清理与证据规则

- 所有脚本测试使用 GUID 临时目录、独立 registry、local bare Git/local `svnadmin`，finally 只清理自身 fixture。
- 强杀测试保留失败现场到断言完成，再由测试清理；不得删除用户工作区 journal/backup。
- 真机认证只保存脱敏结构化 evidence，不保存 raw payload、stdin、未脱敏 transcript、环境快照或凭据。
- PLAN 阶段只完成文档/schema/ID/hash 自检，不运行上述尚未实现的功能测试。
