# AiSopPortabilityP0 Hook、CLI 与安装协议设计

## 1. 协议范围

本功能不新增游戏客户端/服务端业务协议。本文件约束：

1. 四端原生 hook payload 的严格自动识别；
2. 统一 HookEvent 与 dedup 协议；
3. Session/Owner/Approval CLI；
4. Guard 原生 allow/deny envelope；
5. 安装器、认证记录与错误协议。

所有内部/写盘 JSON 使用 UTF-8 无 BOM；VCS 文本固定 LF。需求依据为 SHA-256 `3d15c46bddb156e15a5b9f69fa6b872b9526e7e11bcf1f4f7b4fa942e1918f75`，尤其遵守 `EX-4/AC-14`：脚本可控错误 deny，但不虚构宿主 timeout 后仍能 deny。

## 2. 单一自动识别 dispatcher

### 2.1 配置约束

`.claude/settings.json`、`.cursor/hooks.json`、`.github/hooks/ai-sop.json` 与 `.agents/hooks.json` 都调用：

```powershell
pwsh -NoProfile -File ./.claude/scripts/hook-dispatcher.ps1 -EventHint <event>
```

命令中不得出现 `-Harness`、`-Agent` 或配置来源标识。`EventHint` 只声明当前 hook 槽位，不提供身份；payload 的 event 字段若存在，必须与 hint一致。

因此 Copilot 或 Cursor 同时加载 `.claude/settings.json` 与自身 hook 时，同一 native payload 仍由 shape 得到同一 harness；不要求用户关闭兼容配置。

四端 PreToolUse matcher 必须覆盖全部工具，而不是只匹配编辑工具；否则 Shell/PowerShell/run_command 无法进入 OWNER_REQUIRED 判定。

### 2.2 事件级原生 variant validator

每个 validator 同时检查 event-specific required、type、allowed 和 forbidden discriminator。先唯一识别原生 variant，再映射 Agent；不是“四端各一个宽松 shape”：

| 原生 variant | lifecycle 必需 discriminator | tool 追加字段 | 禁止的跨端 discriminator | Agent |
|---|---|---|---|---|
| Claude `SessionStart` | `hook_event_name=SessionStart,session_id,cwd,source`；公共字段可选 | 不适用 | `timestamp,sessionId,conversation_id,conversationId,is_background_agent,composer_mode` | `CLAUDE_CODE` |
| Claude `SessionEnd` | `hook_event_name=SessionEnd,session_id,cwd,reason`；公共字段可选 | 不适用 | 同上及 tool 字段 | `CLAUDE_CODE` |
| Claude `PreToolUse` | `hook_event_name=PreToolUse,session_id,cwd`；`permission_mode/transcript_path` 可选 | `tool_use_id,tool_name,tool_input:object` | 同上及 `toolName,toolArgs` | `CLAUDE_CODE` |
| Copilot `.claude` compat | `hook_event_name,session_id,timestamp(ISO-8601 with zone),cwd` | `tool_name,tool_input:object` | `tool_use_id,permission_mode,transcript_path,sessionId,conversation_id,conversationId` | `COPILOT` |
| Copilot `.github` native | `sessionId,timestamp(epoch-ms integer),cwd` | `toolName,toolArgs:(object|string)` | `session_id,hook_event_name,tool_use_id,permission_mode,transcript_path` | `COPILOT` |
| Cursor `sessionStart` | `session_id,is_background_agent:boolean`；`composer_mode` 可选枚举 | 不适用 | `hook_event_name,timestamp,cwd,conversation_id,workspace_roots,tool_name,tool_input,transcript_path,permission_mode` | `CURSOR` |
| Cursor `sessionEnd` | `session_id,reason,duration_ms,is_background_agent,final_status`；`error_message` 可选 | 不适用 | 所有 tool 字段、`composer_mode` | `CURSOR` |
| Cursor tool | 不适用 | `conversation_id,generation_id,workspace_roots,cwd,tool_name,tool_input:object` | `session_id,is_background_agent,composer_mode,sessionId,conversationId,toolCall` | `CURSOR` |
| Antigravity | `conversationId,workspacePaths:array` | `toolCall:{name,args}` | `session_id,sessionId,conversation_id,workspace_roots,tool_name,tool_input` | `ANTIGRAVITY` |

Claude/Copilot Pascal风格边界必须靠事件级字段组合而不是来源文件判断：Copilot compat强制timestamp；Claude SessionStart/End分别强制 `source/reason` 且禁止timestamp，Claude PreToolUse强制`tool_use_id`且禁止timestamp；`permission_mode/transcript_path`不再作为必需discriminator。混合两组信号、同时命中多个variant、缺discriminator、字段类型错、未知额外字段或event/hint冲突都deny。两个Copilot variant归一到同一 `COPILOT`。

## 3. 原生输入映射

| 统一字段 | Claude Code | Cursor lifecycle/tool | Copilot `.claude` | Copilot `.github` | Antigravity |
|---|---|---|---|---|---|
| session | `session_id` | lifecycle=`session_id`；tool=`conversation_id`，两者必须相等 | `session_id` | `sessionId` | `conversationId` |
| generation | 空 | lifecycle空；tool=`generation_id` | 空 | 空 | 空 |
| roots | adapter受信根 + 已验证 `cwd` | lifecycle只取adapter受信根；tool roots必须包含且唯一归属该根 | adapter受信根 + 已验证 `cwd` | adapter受信根 + 已验证 `cwd` | `workspacePaths` |
| cwd | `cwd` | lifecycle为空；tool=`cwd` | `cwd` | `cwd` | 唯一匹配 workspace；有cwd时必须一致 |
| time | `tool_use_id`关联首份acceptedAt；lifecycle按5秒相关窗口 | 无安全tool occurrence ID时各用自身acceptedAt；lifecycle按5秒相关窗口 | ISO严格转UTC epoch-ms | epoch-ms范围校验 | 无安全ID时各用自身acceptedAt；lifecycle按5秒相关窗口 |
| tool | `tool_name` | `tool_name` | `tool_name` | `toolName` | `toolCall.name` |
| args | `tool_input` | `tool_input` | `tool_input` | `toolArgs` | `toolCall.args` |

Copilot `toolArgs` 为 string 时只执行一次 `ConvertFrom-Json`，结果必须是 object；禁止递归解析字符串或把任意字段猜成路径。

Copilot两种time表示必须归一到相同UTC epoch-ms，且位于dispatcher acceptedAt前后5分钟；超范围、无时区ISO、亚毫秒精度无法无损折算或两份配对事件时间不同均deny。无原生timestamp时，只允许Claude `tool_use_id`或经该产品版本认证为唯一的occurrence ID复用首份acceptedAt；无ID lifecycle按同agent/session/event/semantics的5秒窗口相关；无安全ID tool不强行dedup。`canonicalSemanticArgs`固定为 `{tool:<policy canonical name>,args:<递归key排序后的归一object>}`；FILE_EDIT另把physical targets去重并按ordinal排序。raw payload hash只诊断，不参与授权或dedup。

## 4. 工具分类协议

### 4.1 四类互斥结果

| 分类 | 无 Owner 行为 | 规则 |
|---|---|---|
| `SAFE_NON_EDIT` | allow | 只限认证策略中参数 schema 无写/命令能力的专用 Read/Glob/Search |
| `FILE_EDIT` | 先取全目标；全非生产可 allow，任一生产需 exact owner | 显式 create/edit/write/delete/patch/notebook |
| `OWNER_REQUIRED` | 必须 exact session-bound owner | Shell/Bash/PowerShell/run_command/通用进程或可产生任意副作用的入口 |
| `UNKNOWN` | deny | 名称未知、参数 schema漂移、分类冲突 |

通用 Shell 即使执行 `git status`、`svn status` 或只读审计命令，也不能由 Guard 安全证明不会通过重定向、子命令或脚本写文件，所以仍需 Owner。无 Owner 的审计应使用专用 Read/Glob/Search 工具；确需 Shell 时先完成 session-bound Claim。

### 4.2 FILE_EDIT 目标字段

必须覆盖以下已知族，并由真实 fixture 固化各端实际大小写：

- `Edit/Write/MultiEdit/NotebookEdit/ApplyPatch/Delete`
- `edit/write/create/apply_patch/delete`
- `str_replace_editor`
- Antigravity `write_to_file/replace_file_content/multi_replace_file_content/edit_file`

提取规则：

- `Delete` 收集被删目标；
- `MultiEdit` 收集顶层和每个 edit item 中的全部目标；
- `ApplyPatch` 解析每个 `*** Add File:` / `*** Update File:` 头，任一非法头使整体 deny；
- `str_replace_editor` 按 command 对应 schema收集全部 path；
- object/JSON-string `toolArgs` 使用同一字段映射；
- 重复目标去重，但不得只检查第一个目标；
- 空、歧义、多 root无法归属或 workspace外路径 deny。

### 4.3 Claim bootstrap 的窄例外

`OWNER_REQUIRED` 的通用规则不允许任意无 Owner Shell。为解决“Claim 前尚无 Owner”的闭环，仅允许 dispatcher 对以下 exact PowerShell AST 走 bootstrap：

1. `workflow-owner.ps1 -Operation Claim`；
2. `workflow-owner.ps1 -Operation BindSession|RebindSession`。

必须是单一 `pwsh -NoProfile -File` 调用、canonical 本地脚本路径、完整 `SpecDirectory/Feature/Workflow/Agent/OwnerId` tuple、**所有值参数均为PowerShell单引号literal**，无 SessionId/token、`$env:`、变量引用、插值、pipeline、重定向、命令替换、`;` 链、表达式或额外未知参数。dispatcher用当前 HookEvent 的 sessionKey/sessionEpochId 与命令 tuple 生成10秒一次性 command grant；目标脚本只有找到恰好一条同tuple未过期grant并在事务中消费后才执行。该例外不把Shell降为SAFE_NON_EDIT。

## 5. Lifecycle 与 command grant

### 5.1 Claude Code

- `SessionStart` 独立 validator 要求 `hook_event_name=SessionStart,session_id,cwd,source`；`permission_mode/transcript_path` 可选。
- `SessionEnd` 独立 validator 要求 `hook_event_name=SessionEnd,session_id,cwd,reason`，并把session置 `ENDED`。
- lifecycle只注册/结束session，不输出 Feature/OwnerId、Claim命令或secret。

### 5.2 Cursor

- `sessionStart` 只强制 `session_id,is_background_agent`；`composer_mode` 可选且若存在只能为 `agent|ask|edit`。workspace从已验证adapter脚本的physical安装根推导。
- `sessionEnd` 使用独立validator，要求 `session_id,reason,duration_ms,is_background_agent,final_status`，`error_message` 可选；成功后置 `ENDED`。
- tool 的 `conversation_id` 必须等于已确认 lifecycle `session_id`。
- fire-and-forget下PreToolUse先到只创建 `PENDING` 并deny；同ID lifecycle确认后，controller原样重试Claim，dispatcher才签发grant。P0仅本地IDE。

### 5.3 Copilot CLI

- `.claude` compat与 `.github` native各有独立validator并都归一 `COPILOT`。
- lifecycle只注册/结束session。双配置重复事件通过语义dedup执行一次副作用、返回同一结果，不生成凭据。

### 5.4 Antigravity

- 首次 `PreInvocation` 注册session，不输出Claim凭据。
- `Stop fullyIdle=true`：仅当 `acceptedAt > stateChangedAt` 时写 `IDLE,stateChangedAt=acceptedAt`，不续TTL；旧事件零状态写入。输出 `{"decision":"allow"}`。
- `Stop fullyIdle=false`：仅当未过期、非dedup且 `acceptedAt > stateChangedAt` 时保持/恢复 `ACTIVE`，同时推进状态时间与heartbeat；旧事件不得恢复。输出 `{"decision":"allow"}`。
- `fullyIdle` 缺失或非 boolean时deny；IDLE期间PreToolUse不恢复，ENDED/EXPIRED不能恢复。

### 5.5 两阶段 Claim/Bind/Rebind

阶段一由controller在用户任务已确定后构造完整literal命令，例如：

```powershell
pwsh -NoProfile -File '.\.claude\scripts\workflow-owner.ps1' -Operation 'Claim' -SpecDirectory '.claude\specs\features\FixtureFeature' -Feature 'FixtureFeature' -Workflow 'SUPERPOWERS' -Agent 'CURSOR' -OwnerId 'fixture-cursor-owner-0001'
```

命令不含SessionId、token、grantId或任何secret。PreToolUse dispatcher从当前HookEvent取得session，校验命令Agent等于归一Agent、spec/feature/workspace一致，并把规范化tuple写成10秒command grant后allow。重复hook通过dedup复用同一grant。

阶段二由`workflow-owner.ps1`根据参数重算intent，在同workspace/agent下要求恰好一条未过期同tuple grant；零条、多条、不同session并发、重复消费或过期均失败。grant消费与Owner/session绑定处于同一可恢复事务。Claim命令可被宿主记录，因为其中不含秘密；认证必须扫描确认context、tool input、transcript和项目日志中不存在token/凭据。

### 5.6 过期与恢复

正常Claim/Bind使用当前未过期CONFIRMED session签发grant。Rebind的PreToolUse还必须证明旧Owner仍绑定当前ENDED/expired epoch和完整tuple；事务创建新epoch并切换Owner。不存在IssueToken/RotateToken、heartbeat/latest/唯一候选或model-visible secret路径。

## 6. PreToolUse 输出协议

共享 Guard 产生 `ALLOW` 或 `DENY(code,reason)`，dispatcher 再转换。

### 6.1 Claude Code

```json
{
  "hookSpecificOutput": {
    "hookEventName": "PreToolUse",
    "permissionDecision": "deny",
    "permissionDecisionReason": "AI_SOP_GUARD_<code>: <reason>"
  }
}
```

allow 将 `permissionDecision` 改为 `allow` 并省略 reason。deny/脚本非超时异常使用合法 deny envelope 与非零 exit。

### 6.2 Cursor

```json
{
  "permission": "deny",
  "user_message": "AI SOP Guard 已阻止该操作。",
  "agent_message": "AI_SOP_GUARD_<code>: <reason>"
}
```

allow 为 `{"permission":"allow"}`。`failClosed` 配置与宿主实际 timeout行为只按认证版本记录。

### 6.3 Copilot CLI

```json
{
  "permissionDecision": "deny",
  "permissionDecisionReason": "AI_SOP_GUARD_<code>: <reason>"
}
```

allow 为 `{"permissionDecision":"allow"}`。脚本正常错误输出 deny；command PreToolUse 被宿主 timeout终止后继续默认权限流程是 `EX-4` 明示例外。

### 6.4 Antigravity

```json
{
  "decision": "deny",
  "reason": "AI_SOP_GUARD_<code>: <reason>"
}
```

allow 为 `{"decision":"allow"}`。异常在进程仍能执行 catch 时转换为 deny；宿主强杀后的行为只按认证版本披露。

## 7. Dedup 协议

`dedupKey=SHA256(agent + NUL + sessionKey + NUL + event + NUL + normalizedTimestampEpochMs + NUL + toolClass + NUL + canonicalSemanticArgsSha256 + NUL + canonicalTargetsSha256)`。

- Copilot `.claude` ISO与 `.github` epoch-ms先归一时间，再归一tool/args/targets；raw payload和native variant不进入key。
- 成对fixture必须得到同一Agent/sessionKey/dedupKey/decision/reason/grantId及相同最终副作用计数。
- 5秒window内重复PreToolUse原样重放首次decision/reason；authorization snapshot只审计，不重新授权。
- duplicate不Touch、不续滑动TTL、不重复grant/transaction；bootstrap副本引用同一未消费grant，消费/过期后不得重新签发。
- dedup TTL固定5秒；过期清理不改变Owner/session。新事件靠归一timestamp及语义参数形成新key，不依赖raw payload hash。

## 8. Session/Owner CLI

### 8.1 Claim

```powershell
pwsh -NoProfile -File .\.claude\scripts\workflow-owner.ps1 `
  -Operation Claim `
  -SpecDirectory ".claude\specs\features\<FeatureName>" `
  -Feature "<FeatureName>" `
  -Workflow SUPERPOWERS `
  -Agent "<CLAUDE_CODE|COPILOT|ANTIGRAVITY|CURSOR>" `
  -OwnerId "<immutable-run-id>"
```

实际命令的每个值参数必须是single-quoted literal；示例尖括号不是可执行语法。PreToolUse依据当前HookEvent签发同tuple command grant；Claim只在恰好一条未消费grant存在时创建Owner 1.1并记录sessionEpochId。无grant、多grant、不同session并发、env表达式、未解析占位符、重复消费或CUSTOM_SKILLS/GEMINI新Claim都失败。

### 8.2 BindSession

仅已有 ACTIVE `SUPERPOWERS` 1.0 owner可同完整 tuple升级：

```powershell
pwsh -NoProfile -File .\.claude\scripts\workflow-owner.ps1 `
  -Operation BindSession `
  -SpecDirectory "<canonical spec>" -Feature "<Feature>" `
  -Workflow SUPERPOWERS -Agent "<same Agent>" -OwnerId "<same OwnerId>"
```

当前 `SUPERPOWERS/CURSOR/cursor-p0-7bb519c61ff3` 可走此路径。CUSTOM_SKILLS/GEMINI 1.0 不能 Bind。

### 8.3 RebindSession

仅Owner 1.1、同tuple、旧session `ENDED` 或过期时允许；当前新session的PreToolUse签发包含旧Owner完整tuple的Rebind grant。相同nativeSessionId过期恢复使用同sessionKey的新sessionEpochId；Rebind比较并更新epoch，绝不把旧epochTouch复活。操作事务消费grant并更新旧/new状态与owner，不改变OwnerId。

### 8.4 Validate/Complete

- 1.1 Validate/Complete 命令同样由当前bound session的PreToolUse签发exact command grant；脚本不接收SessionId。
- Validate 只读Owner/session，但原子消费一次性grant；Complete把grant、owner和bound session纳入同一事务。
- 历史 1.0 Validate/Complete 保持原 tuple恢复能力。
- CUSTOM_SKILLS/GEMINI 没有其他新操作。

## 9. Guard exact tuple

生产 FILE_EDIT 与全部 OWNER_REQUIRED 在 allow 前必须同时成立：

1. session record schema有效；
2. `status=ACTIVE`；
3. `endedAt=""`；
4. 当前时间小于 `expiresAt`；
5. `lifecycleProof=CONFIRMED`；
6. 当前sessionEpochId等于boundSessionEpochId与Owner binding epoch；
7. `boundWorkflow=SUPERPOWERS`；
8. bound feature/owner非空；
9. 对应 Owner 1.1 schema有效且 `status=ACTIVE`；
10. owner workflow/agent/ownerId/feature/workspace/sessionKey/specDirectory全部与session/HookEvent相等；
11. 不存在不可恢复的PREPARED transaction。

任一失败 deny；不扫描其他 owner。

合法、非dedup lifecycle/PreToolUse只有在锁内确认 `acceptedAt < expiresAt`、最终ACTIVE、`acceptedAt > lastSeenAt` 且不早于 `stateChangedAt` 后，才单调写 `lastSeenAt=acceptedAt,expiresAt=acceptedAt+30m`。状态转换另以 `stateChangedAt` 单调排序：更旧事件不能覆盖更新的IDLE/ACTIVE/ENDED。重复副本、IDLE/ENDED/EXPIRED/PENDING及失败事件不续期。Antigravity仅较新的合法PreInvocation或`Stop fullyIdle=false`可从未过期IDLE恢复；同native session过期必须受grant保护的Rebind。

## 10. workflow-state CLI

### 10.1 未来 no-runtime Approve

未传 `RuntimePath` 时：

- 只接受 `OwnerWorkflow=SUPERPOWERS` + 四端；
- 从 canonical `Path` 推导 feature/spec；
- 先恢复 workflow transaction，再校验 exact owner/session；
- requirement 对当前 01 写 APPROVED+SHA；
- design 必须先验证 requirement APPROVED且 SHA匹配，再对当前 06 写 APPROVED+SHA；
- 不创建 runtime/Handoff。

### 10.2 Legacy Approve 与 P0 自举

显式传 `RuntimePath` 时完整保留 runtime schema、runId、phase/status、approval path与 Handoff sequence校验。当前 P0 的 06 审查通过后，controller 使用已有 `00_runtime.json`（DESIGN_DRAFT）与 `handoff.json` 推进到 `WAIT_DESIGN_APPROVAL`，再以 legacy `Approve -RuntimePath` 完成一次性自举；不得先改脚本再用未实现的 no-runtime路径批准本设计。

### 10.3 ValidateTestCoverage

无论是否传 RuntimePath，都必须从 coverage 同目录加载 `00_workflow_state.json`，执行完整 `Validate-ApprovalState`，要求 01/06 都 APPROVED 且 recorded SHA等于当前文件；之后才验证 coverage 内 requirement/design/test-plan hash与条款覆盖。coverage 自身 hash不能替代批准状态。

## 11. 安装器 CLI

```powershell
pwsh -NoProfile -File .\tools\ai-sop\install-ai-sop.ps1 `
  [-Mode Auto|Git|Svn] `
  [-Action Install|Verify] `
  [-WorkspaceRoot <path>] `
  [-SourceUrl <canonical-or-explicit-mirror>] `
  [-OutputFormat Text|Json]
```

### 11.1 Verify

Verify 只读取现有 checkout、local Git objects、lock、manifest、core、certification、projection与VCS拓扑：

- 不 fetch/clone/submodule update；
- 不创建 staging/journal；
- 不修复/清理 incomplete transaction；
- 不 stage；
- local core/manifest/commit缺失即失败。

### 11.2 Install

Install 可取源并持久化 transaction journal。Git 使用正规 submodule update/checkout，不目录 rename；SVN使用独立 checkout + 同卷 rename。下次 Install先恢复未完成事务。

### 11.3 JSON 结果

```json
{
  "schemaVersion": "1.0",
  "action": "Verify",
  "mode": "Git",
  "sourceUrl": "<redacted>",
  "commit": "<40-hex>",
  "result": "VERIFIED",
  "changedProjections": [],
  "errorCode": "",
  "errorMessage": ""
}
```

`result`：`INSTALLED|ALREADY_VALID|VERIFIED|FAILED_ROLLED_BACK|FAILED_NO_CHANGE|RECOVERY_REQUIRED`。

## 12. 稳定错误码

| 错误码 | 含义 |
|---|---|
| `PAYLOAD_JSON_INVALID` | stdin 非合法 JSON |
| `PAYLOAD_SHAPE_UNKNOWN` | 无 shape 匹配 |
| `PAYLOAD_SHAPE_AMBIGUOUS` | 多 shape 匹配 |
| `PAYLOAD_SHAPE_INVALID` | 唯一候选的必需字段/类型无效 |
| `EVENT_HINT_MISMATCH` | hook槽位与 payload event冲突 |
| `TOOL_UNKNOWN` | 工具不在认证策略 |
| `TOOL_ARGS_INVALID` | object/JSON string参数无效 |
| `EDIT_PATH_MISSING` | FILE_EDIT 无完整目标 |
| `EDIT_PATH_AMBIGUOUS` | patch/多 root目标歧义 |
| `EDIT_PATH_OUTSIDE_WORKSPACE` | 目标越界 |
| `SESSION_NOT_REGISTERED` | session不存在 |
| `CURSOR_LIFECYCLE_PENDING` | Cursor tool早于fire-and-forget sessionStart，尚无相等性证明 |
| `SESSION_IDENTITY_MISMATCH` | Cursor lifecycle session_id 与 tool conversation_id 不相等 |
| `COMMAND_GRANT_REQUIRED` | 当前命令没有同session、同tuple的一次性grant |
| `COMMAND_GRANT_AMBIGUOUS` | 多个session为同tuple签发grant，目标脚本拒绝猜测 |
| `COMMAND_GRANT_EXPIRED` | grant超过10秒有效期 |
| `COMMAND_GRANT_REPLAYED` | 已消费grant被重复使用 |
| `SESSION_NOT_ACTIVE` | IDLE/ENDED |
| `SESSION_EXPIRED` | TTL过期 |
| `SESSION_NOT_BOUND` | 未绑定 Owner |
| `OWNER_NOT_ACTIVE` | Owner非 ACTIVE |
| `OWNER_IDENTITY_MISMATCH` | 完整 tuple不匹配 |
| `OWNER_SCHEMA_INVALID` | Owner schema无效 |
| `TRANSACTION_RECOVERY_FAILED` | workflow半事务无法恢复 |
| `REGISTRY_LOCK_TIMEOUT` | 短锁预算耗尽 |
| `INSTALL_TRANSACTION_INCOMPLETE` | Verify发现未完成安装事务 |
| `CERTIFICATION_INCOMPLETE` | 四端认证artifact缺端、FAIL、schema/hash或证据不完整 |
| `CERTIFICATION_SECRET_DETECTED` | artifact/evidence发现secret、原payload或凭据 |
| `HOST_TIMEOUT_EXEMPT_WINDOW` | 真机记录宿主强杀窗口；不是脚本 deny结果 |

## 13. EX-4 性能与 timeout 协议

- dispatcher、Guard、Owner/session lookup 全程无网络。
- 内部累计 lock/recovery deadline 固定不超过 750ms；拿不到锁时在进程仍存活范围内立即输出 deny。
- 四端无锁竞争正常路径 P95 与最大值都必须小于 1000ms。
- 生成配置的规范化 timeout 为 5000ms；宿主字段单位由各端官方 schema序列化，并写入认证记录。
- Claude Code 2.1.220、Copilot CLI 1.0.80 必须记录实测 timeout后的宿主行为；Cursor/Antigravity按实现时实测版本记录。
- malformed、缺字段、Owner不匹配、脚本可捕获崩溃与非 timeout异常均 deny。
- 进程被宿主 timeout强杀、来不及返回决策的窗口只按 `EX-4` 披露，不宣称 fail-closed。

认证结果写入 `specs/features/AiSopPortabilityP0/08_harness_certification.json`，由 `schemas/harness-certification.schema.json` 校验。每端必须绑定Agent、产品版本、Windows/Pwsh版本、所有实际hook配置hash、fixture/live命令及exit、allow/deny/timeout实测、sampleCount+p50/p95/max（或hash绑定的明确样本）、脱敏evidence相对路径+sha256和认证时间。四端恰好各一条PASS且总 `releaseDecision=PASS` 前，不得生成可发布distribution记录、更新根lock或声明P0完成；artifact/evidence禁止secret、凭据、原始payload和未脱敏transcript。

## 14. 游戏协议核对结论

- 不新增 optionType、Action、Help、业务错误码或客户端字段。
- 不读取/下发静态配置。
- `proto-rules.md` §3.6 的游戏协议字段表不适用于 hook/CLI；本文件已逐项定义内部与宿主字段，且没有客户端可见裸 Map。
