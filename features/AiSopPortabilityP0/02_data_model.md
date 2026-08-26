# AiSopPortabilityP0 数据模型与复用映射

## 1. 设计基线

- InvocationMode：`REVALIDATE`（需求新增 `EX-4/AC-14`，且本次为设计审查第 2→3 轮最终修正）。
- 唯一需求契约：`01_server_rules.md`。
- 需求门禁：`APPROVED`。
- 已复算需求 SHA-256：`3d15c46bddb156e15a5b9f69fa6b872b9526e7e11bcf1f4f7b4fa942e1918f75`，与 `00_workflow_state.json` 一致。
- 当前活动归属：`SUPERPOWERS/CURSOR/cursor-p0-7bb519c61ff3`，编辑前 `workflow-owner Validate` 已返回 `VALID`。
- 当前一次性自举运行：`00_runtime.json` 的 `runId=cursor-p0-7bb519c61ff3`、`phase=DESIGN_DRAFT`；本功能设计批准继续使用已存在的 legacy runtime/Handoff 链，未来功能才切换到本期实现的 no-runtime 链。
- 范围保持为 Windows + PowerShell 7 与四个本地 harness；不扩展到 Cloud、Linux/macOS、Codex、Pi 或 SDK。

## 2. Infrastructure Audit

### 2.1 当前可复用事实

| 区域 | 已核实事实 | 安全扩展结论 |
|---|---|---|
| 外部 SOP | `.claude` 是独立 Git checkout，HEAD=`c964493cffb65abdf3ec592e54f216b90df8051d`，origin 为 canonical `gameserver_sop_skill` | 保留为唯一可编辑内容源；发布必须先形成并推送真实 commit |
| 根 Git | 无 remote；索引把 `.agent/.claude/.gemini` 都记录为同一旧 gitlink，且没有 `.gitmodules` | 只能作为本地隔离/检查点，不得宣称团队 Git 分发源；迁为唯一正规 `.claude` submodule |
| 嵌套 Git | 当前 `.claude/.git` 是目录，不是 submodule gitfile | 一次性迁移必须使用 `git submodule absorbgitdirs -- .claude` 的安全步骤；Git 安装禁止目录替换 |
| 兼容入口 | `.agent/.gemini` 当前为指向 `.claude` 的 Windows junction | 保留为本地投影；从根 Git 索引删除重复 gitlink |
| SVN | 当前为 SVN working copy，revision 56960，无 `svn:externals` | SVN 模式独立 checkout exact commit，并允许同卷目录 rename；不 vendor SOP |
| Owner | 已有机器级 registry、feature lock、原子 JSON 与物理路径解析 | 在原 Owner 上增量加入 session binding 与跨文件事务，不另造归属系统 |
| Approval | 已有 `00_workflow_state.json`、SHA 校验、legacy runtime/Handoff | 在同一脚本增加 no-runtime 分支；本功能自身批准先走 legacy 自举 |
| Guard | 当前 malformed/缺路径会放行，且扫描任意 ACTIVE owner | 保留生产目录与 T1 逃生口；替换为 dispatcher、严格分类与 exact bound tuple |
| Hook | `.claude/settings.json` 与 `.agents/hooks.json` 已存在；Cursor/Copilot 专用 hook 尚未生成 | 四个入口都调用同一无 `-Harness` dispatcher；配置来源不再决定 Agent |
| 测试聚合 | `run-all-tests.ps1` 自动发现 `scripts/tests/*.tests.ps1` | 新测试仍放现有目录；同时修正受 Owner 语义影响的 `feature-runtime.tests.ps1` |

### 2.2 已提前落地且必须保留的五个文件

当前外部 SOP checkout 已有用户业务改动：

1. `schemas/workflow-owner.schema.json`
2. `scripts/workflow-owner.ps1`
3. `scripts/workflow-state.ps1`
4. `scripts/tests/workflow-owner.tests.ps1`
5. `scripts/tests/workflow-state.tests.ps1`

它们目前只完成 `CURSOR` 与四端 `SUPERPOWERS` 的 1.0 最小接入。本轮设计要求在其上无损扩展；不得丢弃、reset 或以生成文件覆盖。

## 3. 复用映射与数据所有权

| 能力 | 复用点 | 扩展方式 |
|---|---|---|
| 物理路径身份 | `scripts/path-identity.ps1` | dispatcher、Owner、安装器统一复用 |
| Owner 原子文件 | `workflow-owner.ps1` 的 atomic replace | 增加 1.1 schema 与 transaction coordinator |
| Approval SHA | `Validate-ApprovalState` | no-runtime Approval 与 Coverage 都复用同目录 state |
| legacy 审批 | runtime/Handoff schema、锁与 phase 校验 | 原样保留；仅显式 `RuntimePath` 进入 |
| 生产目录集合 | `src\com`、`WebRoot`、`config` | 对全部规范化目标执行 lexical+physical 双判定 |
| 测试聚合 | `scripts/run-all-tests.ps1` | 不修改发现机制，新增/更新 `*.tests.ps1` |
| Git 精确对象 | Git object database | manifest/core/template hash 按 commit 中 blob bytes 计算 |
| 本地原子 rename | 同卷 rename / `File.Replace` | 仅 SVN 内容切换与投影安装使用 |

数据归属固定为：

- 根锁、根 bootstrap、`.gitmodules`、根 `.gitattributes` 属于游戏项目 VCS。
- manifest、模板、dispatcher、Owner/session/transaction、schema 与外部 `.gitattributes` 属于 `gameserver_sop_skill`。
- session、hook dedup、workflow transaction registry 属于当前 Windows 用户机器本地状态，不进入 Git/SVN。
- installer transaction、backup、commit marker 位于项目根 `.ai-sop-staging/transactions/`，只在安装恢复期间存在。
- `.workflow-owner.json` 继续是可读镜像，不是 Guard 授权源。

## 4. 分发与字节一致性模型

### 4.1 根锁 `tools/ai-sop/ai-sop.lock.json`

锁 schemaVersion 固定 `1.0`，拒绝未知字段，字段为：

| 字段 | 约束 |
|---|---|
| `source.canonicalUrl` | 不含凭据的 canonical Git URL |
| `commit` | canonical remote 已可获取的 40 位小写 commit |
| `manifest.path` | `distribution/project-manifest.json` |
| `manifest.blobSha256` | commit 中该路径 Git blob 原始字节的 SHA-256 |
| `installerCore.path` | `distribution/install-ai-sop-core.ps1` |
| `installerCore.blobSha256` | commit 中该路径 Git blob 原始字节的 SHA-256 |
| `bootstrap.path` | `distribution/bootstrap/install-ai-sop.ps1` |
| `bootstrap.blobSha256` | commit 中 bootstrap Git blob 原始字节的 SHA-256 |
| `certification.path` | `distribution/harness-certification.json` |
| `certification.blobSha256` | commit 中认证记录 Git blob 原始字节的 SHA-256 |
| `certification.evidencePath` | `specs/features/AiSopPortabilityP0/08_harness_certification.json` |
| `certification.evidenceBlobSha256` | commit 中四端交付认证 artifact 的 Git blob 原始字节 SHA-256 |

锁不接受 branch、tag、短 SHA、`latest` 或未来假 SHA。镜像只替换获取地址，不改变 commit 与 blob hash。

### 4.2 Git blob 与规范化投影字节

- `*.blobSha256` 对 `git cat-file blob <commit>:<path>` 返回的原始 byte stream 求 SHA-256，不对 working tree 文本求 hash。
- source projection 的 `sourceBlobSha256` 同样基于 Git blob bytes。
- rendered projection 的 `targetSha256` 基于确定性渲染后的 UTF-8 无 BOM + LF bytes。
- `direct-file` 同时验证 blob hash与本地工作树规范化 bytes；二者任一不符均失败。
- PowerShell 必须从 stdout base stream 读取 Git blob，禁止先解码成字符串再 hash。
- 根与外部仓库都新增 `.gitattributes`，对 JSON/PS1/MD/YAML/gitmodules 固定 `text eol=lf`；二进制项显式 `-text`。
- `core.autocrlf=true/false` 都不能改变 lock/manifest 的 blob hash解释。

### 4.3 外部 manifest

`distribution/project-manifest.json` 由 `schemas/ai-sop-project-manifest.schema.json` 校验；其 `toolPolicyPath` 指向的文件另由 `schemas/hook-tool-policy.schema.json` 校验。核心字段：

| 字段 | 语义 |
|---|---|
| `schemaVersion` | `1.0` |
| `minimumPowerShellVersion` | `7.0` |
| `toolPolicyPath` / `toolPolicyBlobSha256` | 严格工具分类策略及其 blob hash |
| `certificationPath` / `certificationBlobSha256` | 由交付认证 artifact 确定性生成的分发 allowlist 及其 blob hash |
| `certificationEvidencePath` / `certificationEvidenceBlobSha256` | `08_harness_certification.json` 及其 blob hash |
| `projections[]` | `id/source/target/kind/sourceBlobSha256/targetSha256/legacySha256/encoding/lineEnding` |
| `junctions[]` | `.agent/.gemini -> .claude` |

投影集合为根四个 Markdown、`.agents/hooks.json`、`.cursor/hooks.json`、`.github/hooks/ai-sop.json`，以及原位验证的 `.claude/settings.json`。所有 hook 模板调用同一个 `scripts/hook-dispatcher.ps1`，不得配置固定 Harness/Agent。

### 4.4 四端认证 artifact 与分发记录

规格目录中的权威交付证据固定为 `specs/features/AiSopPortabilityP0/08_harness_certification.json`，必须通过外部唯一内容源中的 `schemas/harness-certification.schema.json`。根对象固定包含 `schemaVersion=1.0`、`feature`、`requirementSha256`、`designSha256`、`certifiedAt`、`certifications[4]` 与 `releaseDecision`；四条记录按 Agent 唯一绑定 `CLAUDE_CODE/COPILOT/ANTIGRAVITY/CURSOR`，schema 以四个 `contains + minContains=1 + maxContains=1` 和数组 `minItems=maxItems=4` 禁止缺端或重复端。

每端记录强制包含：

- `agent`、`productName`、`productVersion`、`versionPolicy=EXACT_CERTIFIED_SET`；
- `windows.caption/version/build/architecture` 与 `powerShell.version/edition`；
- 实际加载的每个 hook 配置 `relativePath + sha256`，并记录合并后的 `hookConfigurationSha256`；
- 可复制的 `fixtureCommands[]`、`liveCommands[]` 与每条命令的 exit code；
- `measurements.allow/deny/timeout` 的 expected、actual、reasonCode、hostBehavior 与 PASS/FAIL；
- `performance.sampleCount/p50Ms/p95Ms/maxMs`，且保留非敏感 `samplesMs[]` 或指向样本文件的 hash；
- `evidence[]` 的规格目录相对路径、SHA-256、redaction=`REDACTED` 与采集时间；
- `result=PASS|FAIL` 和 `certifiedAt`。

schema 拒绝未知字段、绝对路径和含 `..` 的 evidence path。认证采集器在写 artifact 前执行敏感字段/高熵扫描；artifact 与 evidence 禁止保存 token、DPAPI blob、凭据、环境快照、原始 hook payload、stdin 或 transcript，只保存脱敏后的断言结果、稳定 reasonCode、时延样本和配置 hash。`distribution/harness-certification.json` 只能由该 artifact 的四条 PASS 记录确定性生成，记录 source artifact path/hash，不是第二个可手工编辑的证据源。

已知版本只可预置为“待真机重测”的候选：Claude Code `2.1.220`、Copilot CLI `1.0.80`；不得把历史版本号本身当 PASS。Cursor 与 Antigravity同样必须读取本机实际版本。四端任一记录缺失、FAIL、schema/hash/证据不一致、性能上限不满足或 timeout 未实测时，`releaseDecision` 必须为 `BLOCKED`，外部 P0 commit、根 lock 更新、P0 完成声明均被阻断；未测试的更高版本不得泛化为通过。

## 5. Git 与 SVN 拓扑模型

### 5.1 Git

正规 Git 完成态同时满足：

- 根 `.gitmodules` 只有 path `.claude` 的 SOP submodule；
- 根索引只有 `.claude` 一个 SOP gitlink；
- gitlink、lock commit、`.claude` HEAD 相等；
- `.claude/.git` 是 gitfile；
- gitfile 解析到根 `.git/modules/.claude`；
- `.agent/.gemini` 不是 gitlink。

当前独立 nested checkout 迁移前必须 clean、remote/HEAD 已验证、根 `.gitmodules` 与 gitlink 已准备且指向同一已发布 commit；保存可恢复备份后执行 `git submodule absorbgitdirs -- .claude`，验证通过后才删除备份。Git Install/Verify 都禁止以目录 rename 替换 `.claude`。

### 5.2 SVN

SVN 只版本化锁与 bootstrap。SVN Install 把 exact commit 独立 checkout 到同卷 staging，校验后才允许旧 `.claude`→backup、staged→`.claude` 的目录 rename；不创建 `svn:externals`，不执行 `svn add/propset/commit`。

## 6. Dispatcher 与 HookEvent 数据模型

### 6.1 按事件、按原生变体严格识别

所有 hook 配置调用无 `-Harness` 的同一 dispatcher。dispatcher 先按 `EventHint` 选择生命周期或工具 validator 集，再运行原生变体 validator；恰好一个原生变体通过才映射 Agent。零匹配返回 `PAYLOAD_SHAPE_UNKNOWN`，多匹配或混合了互斥 discriminator 返回 `PAYLOAD_SHAPE_AMBIGUOUS`，均 deny。配置路径、命令来源和环境自报 Agent 不参与识别。

原生变体不是“一端一个宽松 validator”，而是下列独立 validator：

| validator | 必需字段与类型 | 互斥/禁止字段 | 归一 Agent |
|---|---|---|---|
| Claude `SessionStart` | `hook_event_name=SessionStart,session_id,cwd,source`；`transcript_path/permission_mode/model/agent_type/session_title` 仅按认证版本作为可选字段 | `timestamp,sessionId,conversation_id,conversationId,is_background_agent,composer_mode` | `CLAUDE_CODE` |
| Claude `SessionEnd` | `hook_event_name=SessionEnd,session_id,cwd,reason`；其余公共字段仅按认证版本作为可选字段 | 同上及 `tool_name,tool_input` | `CLAUDE_CODE` |
| Claude `PreToolUse` | `hook_event_name=PreToolUse,session_id,cwd,tool_use_id,tool_name,tool_input:object`；`permission_mode/transcript_path` 可选 | 同上及 `toolName,toolArgs` | `CLAUDE_CODE` |
| Copilot `.claude` lifecycle | `hook_event_name,session_id,timestamp:string,cwd`，`timestamp` 必须是带时区 ISO-8601 | `tool_use_id,permission_mode,transcript_path,sessionId,conversation_id,conversationId` | `COPILOT` |
| Copilot `.claude` tool | 上行字段 + `tool_name:string,tool_input:object` | 同上及 `toolName,toolArgs` | `COPILOT` |
| Copilot `.github` lifecycle | `sessionId:string,timestamp:integer,cwd:string`，timestamp 为 epoch-ms | `session_id,hook_event_name,tool_use_id,permission_mode,transcript_path` | `COPILOT` |
| Copilot `.github` tool | 上行字段 + `toolName:string,toolArgs:(object|string)` | 同上及 `tool_name,tool_input` | `COPILOT` |
| Cursor `sessionStart` | `session_id:string,is_background_agent:boolean`；`composer_mode` 可选且若存在只能为 `agent|ask|edit` | 所有 Claude/Copilot tool 字段、`conversation_id,workspace_roots,timestamp,transcript_path,permission_mode` | `CURSOR` |
| Cursor `sessionEnd` | `session_id:string,reason:string,duration_ms:number,is_background_agent:boolean,final_status:string`；`error_message` 可选 | 所有 tool 字段、`composer_mode,conversation_id,workspace_roots` | `CURSOR` |
| Cursor tool | `conversation_id:string,generation_id:string,workspace_roots:array,cwd:string,tool_name:string,tool_input:object` | `session_id,is_background_agent,composer_mode,sessionId,conversationId,toolCall` | `CURSOR` |
| Antigravity lifecycle/tool | `conversationId:string,workspacePaths:array`，工具事件另需 `toolCall:{name,args}` | snake session/tool 字段、`sessionId,conversation_id` | `ANTIGRAVITY` |

完整 allowed 字段集由对应版本真实 fixture 固化，未知字段默认拒绝到重新认证。Claude 与 Copilot `.claude` 的决定性边界是：Copilot 强制 `timestamp`；Claude lifecycle 以事件专属 `source/reason` 且无 `timestamp` 区分，Claude tool 以 `tool_use_id` 且无 `timestamp` 区分，`permission_mode/transcript_path` 仅为可选字段。混合两组信号必须得到 `PAYLOAD_SHAPE_AMBIGUOUS`；两个 Copilot validator 都只归一为 `COPILOT`。

### 6.2 HookEvent

`schemas/hook-event.schema.json` 的成功对象包含：

| 字段 | 语义 |
|---|---|
| `schemaVersion` | `1.0` |
| `agent` | 四端之一，由唯一原生变体映射 |
| `nativeShape` | 如 `COPILOT_CLAUDE_COMPAT` / `COPILOT_GITHUB_NATIVE`，只用于审计，不参与授权身份 |
| `event` | `SESSION_START/PRE_INVOCATION/PRE_TOOL_USE/SESSION_END/STOP` |
| `nativeSessionId` | 原生 session/conversation ID |
| `generationId` | Cursor 观测字段，不进入 sessionKey |
| `workspacePath` | dispatcher 安装根的物理路径 |
| `workspaceRoots[]` | payload 物理归一化后的 roots |
| `cwd` | 已验证工作目录 |
| `toolName` | 原生工具名 |
| `toolClass` | `SAFE_NON_EDIT/FILE_EDIT/OWNER_REQUIRED/UNKNOWN` |
| `targetPaths[]` | FILE_EDIT 的全部物理目标 |
| `normalizedTimestampEpochMs` | ISO-8601 或 epoch-ms 统一换算的 UTC epoch-ms；无原生时间时由安全 occurrence correlator 为首份事件分配acceptedAt并让可证明副本复用 |
| `timestampSource` / `nativeOccurrenceId` | `NATIVE|CORRELATED_ACCEPTED_AT`；occurrence ID只用于相关首份/副本，不进入授权身份 |
| `canonicalSemanticArgsSha256` | `{tool:policyCanonicalName,args:normalizedObject}` 递归排序 key 后的 UTF-8/LF hash |
| `canonicalTargetsSha256` | physical target 去重并按 ordinal 排序后的 hash；无目标为空数组 hash |
| `rawPayloadSha256` | 仅用于诊断原生差异，不参与 dedup/授权且不保存原 payload |
| `dedupKey` | 归一语义事件组合 hash，禁止基于 raw/canonical raw payload |

## 7. 工具策略与 dedup 数据

### 7.1 工具策略

`config/hook-tool-policy.json` 只允许四类：

- `SAFE_NON_EDIT`：只有经认证、参数 schema 不具备 command/write/delete/patch/side-effect 的专用 Read/Glob/Search 工具。
- `FILE_EDIT`：显式文件编辑、创建、删除、patch、notebook 工具。
- `OWNER_REQUIRED`：Shell、Bash、PowerShell、run_command、任意通用进程/MCP 执行入口；不因命令文本看似只读而降级。
- `UNKNOWN`：策略中不存在、shape 不符或参数 schema 漂移的工具；一律 deny。

Copilot `toolArgs` 可为 object 或 JSON string；string 只解析一次且结果必须是 object。`MultiEdit/ApplyPatch/Delete/str_replace_editor` 必须枚举全部目标。

### 7.2 Hook dedup registry

权威目录 `%LOCALAPPDATA%\AIWorkflowHookDedup\server_new\<sessionKey>\`，测试可用环境变量重定向。每条记录由 `schemas/hook-dedup.schema.json` 校验：

- `dedupKey`
- `agent/event/sessionKey/normalizedTimestampEpochMs/toolClass`
- `canonicalSemanticArgsSha256/canonicalTargetsSha256`
- `decision` 与稳定 `reasonCode`
- `authorizationSnapshotSha256`
- `sideEffectsApplied`
- `bootstrapGrantId/intentSha256`（非 bootstrap 事件为空；不保存命令正文）
- `createdAt/expiresAt`

`dedupKey=SHA256(agent + NUL + sessionKey + NUL + event + NUL + normalizedTimestampEpochMs + NUL + toolClass + NUL + canonicalSemanticArgsSha256 + NUL + canonicalTargetsSha256)`。Copilot ISO时间必须严格解析并无损归一到epoch-ms，且原生时间必须在dispatcher acceptedAt前后5分钟内；两端canonical tool/args/targets相同才允许配对。无原生时间时，Claude tool用`tool_use_id`、其他端用认证fixture中存在的原生occurrence ID关联首份acceptedAt；无ID的lifecycle只在同agent/session/event/semantics的5秒窗口内复用首份acceptedAt。无时间且无安全occurrence discriminator的tool事件不得强行合并，每份使用自身acceptedAt。raw payload hash、nativeShape、配置来源不进入key。

同一 Copilot 原生事件从 `.claude` 与 `.github` 两种配置到达时，两个独立 validator 都映射 `COPILOT`，并得到相同 sessionKey/dedupKey/decision/reason。首次事件执行 session/transaction side effect；5 秒窗口内的副本原样重放 decision/reason，但**不 Touch、不续 TTL、不重复签发 command grant**。bootstrap 副本引用同一 grantId；authorization snapshot 只作审计，不允许副本重新授权。

## 8. Session 与 Owner 模型

### 8.1 Session registry

目录 `%LOCALAPPDATA%\AIWorkflowSessions\server_new`；`sessionKey=SHA256(agent + NUL + nativeSessionId + NUL + physicalWorkspacePath)`。`workflow-session.schema.json` 字段包括：

- 身份：`schemaVersion/sessionKey/sessionEpochId/agent/nativeSessionIdSha256/workspacePath`
- lifecycle proof：`lifecycleProof=PENDING|CONFIRMED`、`lifecycleNativeSessionIdSha256`；非 Cursor 首次合法 lifecycle 直接 CONFIRMED
- 生命周期：`status=ACTIVE|IDLE|ENDED`、`firstSeenAt/lastSeenAt/stateChangedAt/expiresAt/endedAt`
- command grant 关联：`lastGrantId/lastGrantIntentSha256`；grant 正文独立存储，不在 session 中复制
- 绑定：`boundFeature/boundWorkflow/boundOwnerId/boundSessionEpochId`
- 恢复：`lastTransactionId`

Session 不保存或签发任何明文/密文 token。`ACTIVE`、`lifecycleProof=CONFIRMED`、未到 `expiresAt`、`endedAt` 为空且 epoch与Owner相等才可授权；IDLE/ENDED/过期/PENDING均不能通过 Guard。

### 8.2 一次性 command grant

权威目录为 `%LOCALAPPDATA%\AIWorkflowCommandGrants\server_new`，测试由 `SERVER_NEW_WORKFLOW_COMMAND_GRANT_REGISTRY` 重定向。`workflow-command-grant.schema.json` 固定字段为：

- `schemaVersion/grantId/status=ISSUED|CONSUMED|EXPIRED`
- `sessionKey/sessionEpochId/agent/workspacePath`
- `operation=Claim|BindSession|RebindSession|Validate|Complete`
- `feature/specDirectory/workflow/ownerId`
- `intentSha256/dedupKey`
- `issuedAt/expiresAt/consumedAt/transactionId`

controller 在功能 tuple 已确定后构造不含 SessionId 或 secret 的 canonical 命令。当前 session 的 PreToolUse dispatcher 对 Shell AST 做严格静态验证：只允许单个本地 `workflow-owner.ps1` 调用、批准 operation、完整 single-quoted literal tuple、无 pipeline/重定向/串联/变量/插值/未知参数。dispatcher 从 HookEvent 取得 session 身份，写入 `expiresAt=issuedAt+10秒` 的一次性 grant；`grantId=SHA256(sessionKey+NUL+sessionEpochId+NUL+intentSha256+NUL+dedupKey)`，重复 hook 得到同一 grant。

`workflow-owner.ps1` 根据自身 literal 参数重算 intentSha256，在同 workspace/agent 下查找未过期且 tuple 完全相同的 grant：恰好一条才允许原子消费并进入 Owner 事务；零条或多条都失败。第二个 session 对同 tuple 同时签发会产生多条候选，目标脚本 fail-closed，不按时间选择。grant 不含 secret、命令正文、原 payload 或 transcript，消费/过期后不可复用。

### 8.3 Cursor lifecycle/tool 身份握手

Cursor `sessionStart` 不含 workspace和conversation字段：workspace只取“当前正在执行且已由manifest/hash验证的adapter脚本”所在受信安装根的physical identity；payload不得覆盖，`composer_mode` 可缺省。lifecycle以官方 `session_id`计算sessionKey并写 `lifecycleProof=CONFIRMED`。后续tool以 `conversation_id`计算同一key，第一次PreToolUse在任何Touch、grant、Owner检查或allow前，必须验证 `conversation_id == lifecycle session_id`；不等即 `SESSION_IDENTITY_MISMATCH` deny。

Cursor `sessionEnd` 使用独立 validator，要求 `session_id/reason/duration_ms/is_background_agent/final_status`，`error_message` 可选；合法结束使未消费 grant 过期并置 `ENDED`。`sessionStart` 为 fire-and-forget 时，tool可能先到：它只能创建同key的 `PENDING` 临时记录并返回 `CURSOR_LIFECYCLE_PENDING`，不能签发 grant、allow Claim或生产工具。稍后同 ID lifecycle 原子确认；controller 原样重试 canonical Claim，PreToolUse 才可签发 exact command grant。

### 8.4 30 分钟滑动 TTL

- TTL固定30分钟，`expiresAt = lastSeenAt + 30m`；`acceptedAt` 是 dispatcher 接收原生事件时记录的可信本机UTC时间。
- `lastSeenAt` 只表达 heartbeat；只有当前未过期、最终状态ACTIVE、合法非dedup事件且 `acceptedAt > lastSeenAt`、`acceptedAt >= stateChangedAt` 时才单调推进 `lastSeenAt/expiresAt`。
- `stateChangedAt` 独立表达最后一次 lifecycle 状态转换。状态转换只有 `acceptedAt > stateChangedAt` 时生效；等时同目标是幂等重放，等时冲突或更旧事件零状态写入。
- `fullyIdle=true` 只在事件较新时写 `status=IDLE,stateChangedAt=acceptedAt`，不更新 `lastSeenAt/expiresAt`。IDLE→ACTIVE 的 PreInvocation/`fullyIdle=false` 只有事件晚于 `stateChangedAt` 才恢复，并在同一锁内推进 stateChangedAt 与 heartbeat。
- IDLE、ENDED、derived EXPIRED、Cursor PENDING、shape/owner/工具校验失败事件不续期。IDLE中的普通PreToolUse只deny、不恢复；ENDED或到期后任何普通 lifecycle/PreToolUse不得自动复活。
- 同一 native session 即使继续发事件，只要 `acceptedAt >= expiresAt` 就进入derived EXPIRED；必须走受 exact command grant 保护的 Rebind，不允许一次迟到事件把旧epoch重新ACTIVE。连续合法活动跨越30分钟时，每次首份事件续期，故可持续ACTIVE。

### 8.5 同 native session 的过期 epoch 恢复

sessionKey保持稳定，但session记录和Owner binding都携带 `sessionEpochId`。过期后，当前 session 对完整 literal `RebindSession` 命令的 PreToolUse 只能在旧 expired epoch 与仍绑定它的 ACTIVE Owner tuple完全相符时签发 grant；Rebind事务原子创建新 ACTIVE epoch并把Owner/session binding切换到新epoch。无Owner的过期session在下一次合法 lifecycle 中创建新epoch，但仍需后续 Claim command grant。此路径不按native id搜索其他记录，不把旧epoch复活。

P0 尚未发布任何旧 session schema。`stateChangedAt` 缺失的机器记录视为 schema-invalid并 fail closed，由新的合法 lifecycle 重新注册；不得用 `lastSeenAt` 猜补状态转换时间。

### 8.6 Owner 1.1

Owner schema 同时读取 1.0/1.1；1.1 在原字段外强制：

- `workspacePath`
- `sessionBinding.sessionKey`
- `sessionBinding.sessionEpochId`
- `sessionBinding.boundAt`
- `lastTransactionId`

新 Claim 只能是 `Workflow=SUPERPOWERS` + 四个 P0 Agent，并写 1.1。`CUSTOM_SKILLS` 与 `GEMINI` 只允许已有 1.0 的 Validate/Complete，不能新 Claim、Bind 或 Rebind。已有 `SUPERPOWERS` 1.0 可同完整 tuple Bind 升级；当前 `SUPERPOWERS/CURSOR/cursor-p0-7bb519c61ff3` 属于该唯一升级路径。

## 9. Workflow 跨文件事务模型

### 9.1 Journal

目录 `%LOCALAPPDATA%\AIWorkflowTransactions\server_new`；每个 `workflow-transaction.schema.json` journal 包含：

- `transactionId`
- `operation=CLAIM|BIND_SESSION|REBIND_SESSION|COMPLETE`
- `phase=PREPARED|COMMITTED`
- `feature/ownerPath/sessionKeys[]`
- `targets[]` 的 path、before/after exists、SHA-256 与 base64 canonical JSON
- `createdAt/committedAt`

after JSON 写入相同 `lastTransactionId`。Claim/Bind/Rebind事务把对应 command grant 作为目标之一并原子标记 `CONSUMED`；journal不含secret或命令正文。

### 9.2 锁顺序与恢复

锁顺序固定为：

1. 所有 session lock 按小写 `sessionKey` ordinal 排序；
2. feature owner lock；
3. approval/runtime lock（仅审批操作）。

所有 dispatcher、session、Owner、workflow-state 入口在读取权威状态前先恢复未完成事务。恢复算法：

- `PREPARED` 且全部目标已是 after：写 `COMMITTED` 后幂等清理；
- `PREPARED` 且任一目标不是 after：全部恢复 before；
- `COMMITTED`：全部 roll-forward 到 after；
- 恢复后逐文件 schema/hash 校验，再删除 journal；
- 无论被重复执行多少次，结果一致。

Guard 发现恢复失败、未能取得短锁、目标处于无法判定的半状态时必须 deny。进程强杀点覆盖 PREPARED 后、每个目标替换后、COMMITTED 写入前后。

## 10. Installer 持久事务模型

`schemas/ai-sop-install-transaction.schema.json` 的 journal 位于 `.ai-sop-staging/transactions/<transactionId>/journal.json`，包含 mode、old/new commit、所有 projection/junction/submodule/SVN directory 操作的 before/after hash、backup path、逐动作状态，以及 `phase=PREPARED|COMMITTED`。最终本地 Verify 通过后才原子写 `commit.marker`（transactionId + finalStateSha256），再把 journal 标为 COMMITTED。

- backup 在 commit marker 与 COMMITTED 都落盘前不得删除。
- 下次 `Install` 必须先恢复：无有效 marker 的 PREPARED 逆序 rollback；有效 marker 或 COMMITTED 则 roll-forward/完成清理。
- Git mode 记录旧/新 submodule HEAD，但不 rename `.claude`；SVN mode 记录目录 swap。
- `Verify` 不恢复、不清理、不创建目录；发现任一未完成 journal/marker 时只读返回 `INSTALL_TRANSACTION_INCOMPLETE`。

## 11. Safe Change Gate

- 公共基础设施修改是本功能直接目标，但只增量扩展已有 Owner/approval/path/test 链。
- normalizer 之外不传播原生 payload 差异。
- dispatcher 之外不相信配置来源或自报 Agent。
- 不修改 Java、业务配置、既有功能规格、全局 Git/SVN 配置或凭据。
- 外部发布与根锁更新分两阶段，未验证 canonical remote 可取得 commit 时保持阻塞。
- 根 Git 无 remote 的事实必须保留在交付披露中，不能用本地 checkpoint 冒充团队 Git 分发。
