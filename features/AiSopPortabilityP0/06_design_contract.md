# AiSopPortabilityP0 正式技术设计契约

## 0. 契约元数据

- Feature：`AiSopPortabilityP0`
- InvocationMode：`REVALIDATE`
- 设计审查闭环：3 轮机器审查达到熔断上限后，由用户选择人工介入修正
- 唯一需求依据：`01_server_rules.md`
- 需求状态：`APPROVED`
- 已复算需求 SHA-256：`3d15c46bddb156e15a5b9f69fa6b872b9526e7e11bcf1f4f7b4fa942e1918f75`
- 活动归属：`Workflow=SUPERPOWERS, Agent=CURSOR, OwnerId=cursor-p0-7bb519c61ff3`；本轮编辑前 Validate=`VALID`
- 当前自举 runtime：`00_runtime.json`，`runId=cursor-p0-7bb519c61ff3`，`phase=DESIGN_DRAFT`
- 本文件是 implementation、audit 与 QA 的唯一技术依据；`02/03/04` 只作设计溯源

稳定 ID 使用 `DC-001..DC-057`、`DR-001..DR-023`、`TW-001..TW-032`。每个顶层 ID 表达一个独立可验证结论。本设计无 `[TEST-EXEMPT]`；仅 `DC-046` 声明一次性自举 `[AUDIT-EXEMPT]`。

### 0.1 设计审查证据

- 第 1 轮：`NEEDS_FIX`，`8 BLOCKER / 7 MAJOR / 3 MINOR`。
- 第 2 轮：`NEEDS_FIX`，`2 BLOCKER / 3 MAJOR / 0 MINOR`。
- 第 3 轮：`NEEDS_FIX`，`4 BLOCKER / 0 MAJOR / 0 MINOR`；按规则停止机器闭环并交人工裁决。
- 用户裁决：选择人工介入，将 lifecycle validator 改为事件级官方 shape，并用 PreToolUse 一次性 command grant 替代 model-visible SessionToken。
- Task 3 五轮熔断裁决：用户选择人工介入，为 session 增加独立 `stateChangedAt`，分离 heartbeat 与 lifecycle 状态转换的单调顺序。
- 人工修正后机械证据：112 个顶层 DC/DR/TW 唯一、27 个需求 ID 全覆盖、占位符扫描为 0、Owner 与 requirement approval 均为 `VALID`。因三轮熔断，不再伪造第 4 轮机器 PASS；最终正确性由本次人工设计门禁确认。

## 1. 数据、协议与逻辑契约

## DC-001 P0 认证范围

依据：`BR-9`、`EX-1`、`AC-13`。

只认证 Windows 10/11 + PowerShell 7 上的 Claude Code、Copilot CLI、Antigravity、Cursor 四个本地 harness；Cloud、SDK、Linux/macOS、Codex、Pi、deepseek-harness不因本功能获得 STRICT/T3 等价声明。

## DC-002 唯一内容源

依据：`BR-1`、`BR-7`、`EX-2`。

`gameserver_sop_skill` 独立 Git 仓库是 SOP 正文、脚本、schema、manifest、模板与认证记录的唯一可编辑权威源；游戏项目根只保存版本锁、bootstrap、正规 submodule元数据与生成投影。

## DC-003 锁定 commit

依据：`BR-1`、`AC-8`、`AC-9`、`AC-10`。

`tools/ai-sop/ai-sop.lock.json` 的 `commit` 必须是 canonical remote 已可取得的完整 40 位小写 SHA；禁止 branch、tag、短 SHA、latest语义与尚未发布的未来 SHA。

## DC-004 锁与 manifest 的 hash 字节语义

依据：`BR-1`、`BR-8`、`AC-10`。

lock中的 manifest/core/bootstrap/certification hash及manifest中的 source hash都对 `git cat-file blob <commit>:<path>` 的原始 byte stream计算 SHA-256；rendered target hash对确定性 UTF-8 无 BOM + LF bytes计算，禁止用受 checkout换行影响的工作树文本替代 Git blob bytes。

## DC-005 两仓 `.gitattributes`

依据：`BR-1`、`BR-2`、`BR-3`、`AC-8`、`AC-9`。

外部 SOP 仓库和游戏项目根都新增 `.gitattributes`：JSON/PS1/MD/YAML/`.gitmodules` 固定 `text eol=lf`，二进制明确 `-text`；该规则与 DC-004共同保证 `core.autocrlf=true/false` 结果一致。

## DC-006 外部 manifest

依据：`BR-1`、`BR-7`、`BR-8`、`AC-11`。

`distribution/project-manifest.json` 必须通过专用 schema，并完整声明 tool policy、certification及每个 projection的 `sourceBlobSha256/targetSha256/legacySha256/encoding=utf8-no-bom/lineEnding=lf`；tool policy另通过 `hook-tool-policy.schema.json`，两者未知字段都拒绝。

## DC-007 四端认证记录

依据：`BR-4`、`BR-6`、`EX-1`、`EX-4`、`AC-1`、`AC-14`。

`distribution/harness-certification.json` 只保存由规格目录权威认证artifact确定性生成的可分发exact-version allowlist，并绑定source artifact path/hash；不得手工写入PASS。已知Claude Code `2.1.220`、Copilot CLI `1.0.80`只作为待重测候选，Cursor/Antigravity必须读取真机具体版本，未测试的更高版本不得泛化为通过。

## DC-008 外部发布暂停

依据：`BR-1`、`BR-8`、`AC-8`、`AC-9`、`AC-10`。

外部 SOP实现与全部测试完成后必须暂停，等待用户显式授权或人工 commit+push；canonical remote经隔离 fetch证明可取得该 commit及其 blob链后，controller才可更新根 lock/gitlink/投影。该暂停是发布依赖，不新增需求/设计批准门禁。

## DC-009 根更新顺序

依据：`BR-1`、`BR-2`、`BR-3`、`AC-7`、`AC-8`、`AC-9`。

根更新固定顺序为“已发布外部 commit → lock真实 SHA/blob hash → 唯一 `.claude` gitlink → 投影”；任一步未满足即保持阻塞，禁止以假值越级。

## DC-010 Git 正规 submodule 完成态

依据：`BR-2`、`EX-2`、`AC-7`、`AC-8`。

Git完成态要求 `.gitmodules` 只声明 `.claude`，根索引只保留 `.claude` 一个 SOP gitlink，`.claude/.git` 为解析到根 `.git/modules/.claude` 的 gitfile，且 gitlink=lock commit=`.claude` HEAD；`.agent/.gemini`不得是 gitlink。

## DC-011 当前 nested checkout 迁移

依据：`BR-2`、`BR-8`、`AC-7`、`AC-10`。

当前独立 `.claude/.git` 目录只可在 clean、origin/HEAD/lock/gitlink均已验证并保存恢复备份后，通过 `git submodule absorbgitdirs -- .claude` 迁为正规 submodule；失败按备份恢复，Git模式禁止用目录 rename冒充该迁移。

## DC-012 SVN 安装拓扑

依据：`BR-3`、`EX-3`、`AC-9`。

SVN只版本化 lock/bootstrap；安装出的 `.claude` 是 detached到lock commit的独立 clean Git checkout，允许同卷 staging/backup/目录 rename，不创建 `svn:externals`，不 vendor完整 SOP。

## DC-013 `.agent/.gemini` 兼容形态

依据：`BR-2`、`BR-3`、`BR-7`、`AC-7`、`AC-8`、`AC-9`。

Windows下 `.agent/.gemini` 只能是指向物理 `.claude` 的本地 junction；正确 junction幂等保留，普通目录、文件、错误 junction或gitlink均阻断安装。

## DC-014 安装器 CLI

依据：`BR-2`、`BR-3`、`BR-8`、`AC-8`、`AC-9`。

唯一根入口为 `tools/ai-sop/install-ai-sop.ps1`，参数固定 `Mode=Auto|Git|Svn`、`Action=Install|Verify`、`WorkspaceRoot`、`SourceUrl`、`OutputFormat=Text|Json`；JSON结果字段固定为 `schemaVersion/action/mode/sourceUrl/commit/result/changedProjections/errorCode/errorMessage`。

## DC-015 Verify 纯本地只读

依据：`BR-2`、`BR-3`、`BR-8`、`AC-8`、`AC-9`、`AC-10`。

`Action=Verify` 只验证现有 checkout、local Git objects、lock、verified core、manifest、certification、projection与拓扑；不得 fetch、clone、submodule update、stage、创建 staging/journal、恢复事务或更新时间戳，任何本地依赖缺失都非零失败。

## DC-016 Git/SVN Install 算法分离

依据：`BR-2`、`BR-3`、`AC-8`、`AC-9`。

Git Install只使用正规 submodule update/checkout并保持 `.claude` 路径不做目录交换；SVN Install才使用独立 clone与同卷目录 rename。两种模式不得共享“替换整个 `.claude`”算法。

## DC-017 Installer transaction journal

依据：`BR-3`、`BR-8`、`AC-10`。

Install在 `.ai-sop-staging/transactions/<transactionId>/` 持久化 schema有效 journal，phase只用 `PREPARED|COMMITTED`，逐项记录 submodule/SVN目录/projection/junction的before/after hash与backup；final local Verify后才写 `commit.marker(transactionId,finalStateSha256)`并标COMMITTED，backup在此之前不得删除。

## DC-018 Installer 强杀恢复

依据：`BR-3`、`BR-8`、`AC-10`。

下次 Install必须先恢复：无有效 marker的PREPARED按before/after判定后逆序rollback；有效marker或COMMITTED幂等roll-forward并清理；实际内容既非before也非after时保留journal/backup并失败。Verify只读报告 `INSTALL_TRANSACTION_INCOMPLETE`。

## DC-019 投影集合

依据：`BR-2`、`BR-3`、`BR-7`、`AC-8`、`AC-9`、`AC-11`。

manifest投影必须且只能覆盖根 `CLAUDE.md/AGENTS.md/ANTIGRAVITY.md/GEMINI.md`、`.agents/hooks.json`、`.cursor/hooks.json`、`.github/hooks/ai-sop.json` 与原位验证的 `.claude/settings.json`；只替换expected或已批准legacy hash，未知漂移禁止Force覆盖。

## DC-020 单一无固定身份 dispatcher

依据：`BR-4`、`BR-6`、`BR-7`、`AC-5`。

四个 hook配置及任何兼容重复入口都调用同一个 `hook-dispatcher.ps1`，PreToolUse matcher覆盖全部工具，命令不得携带 `-Harness/-Agent`；配置来源和环境自报身份不参与授权。

## DC-021 payload 互斥 shape 识别

依据：`BR-4`、`BR-6`、`AC-5`。

dispatcher按EventHint选择lifecycle/tool validator集，对Claude、Copilot `.claude` compat、Copilot `.github` native、Cursor lifecycle、Cursor tool和Antigravity执行独立required/type/allowed/forbidden校验；恰好一个native variant匹配才映射Agent，零匹配deny UNKNOWN，多匹配或混合互斥discriminator deny AMBIGUOUS，配置来源和环境自报身份不参与。

## DC-022 重复 hook 幂等

依据：`BR-4`、`BR-6`、`AC-5`。

`dedupKey=SHA256(agent,sessionKey,event,normalizedTimestampEpochMs,toolClass,canonicalSemanticArgsSha256,canonicalTargetsSha256)`；Copilot原生时间先归一UTC epoch-ms并校验acceptedAt前后5分钟，raw/canonical raw payload hash、native variant和配置来源不得进入key。无原生时间只可用认证唯一occurrence ID，或对lifecycle在5秒语义窗口复用首份acceptedAt；无安全ID的tool不得强行合并。副本原样重放首次decision/reason；bootstrap副本引用同一grantId，side effect只执行一次且不Touch/续TTL。

## DC-023 HookEvent schema

依据：`BR-4`、`BR-6`、`AC-5`。

统一HookEvent必须包含 `agent,nativeShape,event,nativeSessionId,generationId,workspacePath,workspaceRoots,cwd,normalizedTimestampEpochMs,timestampSource,toolName,toolClass,targetPaths,canonicalSemanticArgsSha256,canonicalTargetsSha256,rawPayloadSha256,dedupKey`；nativeShape/raw hash只诊断，Cursor generation只观测，三者均不进入授权身份。

## DC-024 四类工具分类

依据：`BR-6`、`AC-5`、`AC-6`。

每个工具必须唯一分类为 `SAFE_NON_EDIT|FILE_EDIT|OWNER_REQUIRED|UNKNOWN`；分类冲突与UNKNOWN一律deny，不再采用“不是已知编辑工具即allow”。

## DC-025 SAFE_NON_EDIT allowlist

依据：`BR-6`、`AC-6`。

无Owner只允许认证策略中参数schema不含command/write/delete/patch/side-effect能力的专用Read/Glob/Search；尚未真机确认的工具名不进入allowlist。

## DC-026 FILE_EDIT 全目标提取

依据：`BR-6`、`AC-5`、`AC-6`。

FILE_EDIT必须覆盖Edit/Write/Create/MultiEdit/NotebookEdit/ApplyPatch/Delete/str_replace_editor及Antigravity编辑族，Copilot `toolArgs`支持object或只解析一次的JSON string，并完整收集所有目标；任一目标缺失、坏patch头、类型错或歧义使整次deny。

## DC-027 通用执行工具要求 Owner

依据：`BR-6`、`AC-5`、`AC-6`。

Shell/Bash/PowerShell/run_command与任意通用进程/MCP执行入口固定为OWNER_REQUIRED，即使命令看似只读；无Owner审计使用专用Read/Search，确需Shell必须先Claim。唯一command-grant例外只接受无pipeline/重定向/串联/替换的canonical Claim/BindSession/RebindSession/Validate/Complete单命令AST。

## DC-028 路径与生产分类

依据：`BR-6`、`AC-5`、`AC-6`。

全部目标相对已验证cwd解析并通过 `Resolve-PhysicalPathIdentity` 处理junction、大小写与不存在尾段；目标必须位于当前physical workspace，lexical或physical任一命中 `src\com/**`、`WebRoot/**`、`config/**` 即生产，多目标任一生产则整次要求exact owner。

## DC-029 Session registry

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

sessionKey固定为 `SHA256(agent+NUL+nativeSessionId+NUL+physicalWorkspace)`；session记录sessionEpochId、`PENDING|CONFIRMED` lifecycle proof、`ACTIVE|IDLE|ENDED`状态、`firstSeenAt/lastSeenAt/stateChangedAt/expiresAt/endedAt`、lastGrantId/intentSha256、完整bound tuple与lastTransactionId。`lastSeenAt`只表示heartbeat，`stateChangedAt`只表示lifecycle状态转换。Session不保存或签发token。

## DC-030 Lifecycle 注册幂等

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

首次有效SessionStart/PreInvocation只注册或续期session，不生成Feature相关命令或凭据。重复lifecycle通过语义dedup执行一次副作用；Cursor tool先到只建lifecycle PENDING并deny，匹配sessionStart后才CONFIRMED。

## DC-031 Command grant schema 与签发

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

新增 `workflow-command-grant.schema.json` 与机器级 command-grant registry。当前PreToolUse只对单一canonical `workflow-owner.ps1 Claim|BindSession|RebindSession|Validate|Complete` AST签发10秒grant；命令必须带完整literal tuple且不含SessionId/token/secret/变量/管道/重定向。grant绑定sessionKey、epoch、Agent、workspace、operation、完整tuple、intentSha256与dedupKey，重复hook复用同一grantId。

## DC-032 Owner 操作必须消费唯一 grant

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

目标脚本依据自身参数重算intent，在同workspace/agent下要求恰好一条未过期、未消费且tuple完全一致的grant；零条、多条、不同session并发、过期或重放均失败。Claim/Bind/Rebind/Complete在workflow事务中消费grant，Validate原子消费grant后只读；禁止按latest、唯一heartbeat、短时间候选或任意ACTIVE owner选择session。

## DC-033 Owner 1.1 新权限边界

依据：`BR-4`、`BR-9`、`AC-1`。

新Claim只允许 `SUPERPOWERS` + `CLAUDE_CODE|COPILOT|ANTIGRAVITY|CURSOR` 并写Owner 1.1（workspacePath、sessionBinding、lastTransactionId）；`CUSTOM_SKILLS`与`GEMINI`仅已有1.0 Validate/Complete历史恢复，不能新Claim、Bind或Rebind。

## DC-034 当前 CURSOR 1.0 升级

依据：`BR-4`、`BR-9`、`AC-1`、`AC-5`。

已有ACTIVE `SUPERPOWERS` 1.0可在完整tuple不变时BindSession升级1.1；当前 `SUPERPOWERS/CURSOR/cursor-p0-7bb519c61ff3` 必须走此路径，不另建Owner、不更换OwnerId。其他1.0不能直接授权Guard。

## DC-035 Workflow 多文件事务

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

Claim/Bind/Rebind/Complete使用含transactionId、PREPARED/COMMITTED、before/after canonical JSON/hash的持久journal；锁顺序为所有sessionKey按ordinal排序并去重→feature owner→approval/runtime，after记录相同lastTransactionId和sessionEpochId。对应command grant作为事务目标并原子置CONSUMED；journal不含命令正文、原payload或secret。

## DC-036 Workflow 事务恢复

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

dispatcher/session/owner/workflow-state所有入口读状态前先恢复：PREPARED全after则commit，否则全rollback到before；COMMITTED全roll-forward；恢复幂等且最终逐文件schema/hash校验。无法恢复、锁超时或半状态不明时Guard deny。

## DC-037 Rebind 条件

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

Rebind只允许Owner 1.1 ACTIVE、旧session ENDED或过期、当前新session ACTIVE+CONFIRMED+未绑定，且PreToolUse为同一完整workflow/agent/ownerId/feature/spec/workspace tuple签发唯一Rebind grant；Owner binding在同一transaction消费grant并切换sessionKey+sessionEpochId，IDLE未过期不可被接管。

## DC-038 Guard exact 授权

依据：`BR-6`、`AC-5`。

生产FILE_EDIT与全部OWNER_REQUIRED仅当session `ACTIVE+CONFIRMED`、未ENDED、未过期、bound tuple完整、session epoch等于Owner binding epoch，且唯一对应Owner 1.1 `ACTIVE/SUPERPOWERS`的agent/ownerId/feature/workspace/spec/sessionKey全部相等且无半事务时allow；不得扫描其他owner或读取mirror授权。

## DC-039 T1 逃生口

依据：`BR-6`、`BR-9`、`AC-6`。

仅环境变量精确 `SERVER_NEW_SKIP_OWNER_GUARD=1` 在dispatcher前置分支allow，保持既有T1/非功能一次性语义；其他值无效，模板与文档不得扩大使用范围。

## DC-040 脚本可控失败 deny

依据：`BR-6`、`EX-4`、`AC-5`。

在hook进程获得执行机会且未被宿主timeout终止时，malformed JSON、shape歧义/未知、缺字段、UNKNOWN工具、路径错误、session/owner不匹配、schema/I/O/lock错误、脚本可捕获崩溃与非timeout异常都必须输出该harness合法deny envelope和稳定错误码。

## DC-041 Guard 性能预算

依据：`BR-6`、`EX-4`、`AC-14`。

dispatcher/Guard全程无网络，内部累计lock/recovery deadline≤750ms，四端无锁竞争正常路径<1s，生成配置规范timeout=5000ms；每端记录版本、配置值与实测时延。

## DC-042 宿主 timeout 披露

依据：`BR-6`、`EX-4`、`AC-5`、`AC-14`。

Claude/Copilot及其他宿主强杀hook后的决策只按认证版本实测并披露，脚本不得宣称能在进程来不及返回决策的窗口绝对fail-closed；该例外不覆盖DC-040中的脚本可控失败。

## DC-043 Antigravity Stop

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

Antigravity `Stop fullyIdle=true` 仅在 `acceptedAt > stateChangedAt` 时置IDLE并推进stateChangedAt，不续TTL；`fullyIdle=false` 仅在未过期且事件晚于stateChangedAt时保持/恢复ACTIVE，并在同锁内推进stateChangedAt与heartbeat。旧/等时冲突事件零状态写入。两者输出合法 `{"decision":"allow"}`；缺失/非boolean及ENDED/EXPIRED恢复请求deny。IDLE期间普通PreToolUse不恢复。

## DC-044 Superpowers no-runtime Approve

依据：`BR-5`、`AC-2`、`AC-4`。

未传RuntimePath的Approve只接受SUPERPOWERS四端，从canonical `00_workflow_state.json` 推导feature/spec，恢复transaction并校验exact owner/session；requirement写当前01 SHA，design先验证requirement仍APPROVED且SHA匹配再写当前06 SHA，全程不创建runtime/Handoff。

## DC-045 Legacy runtime Approve

依据：`BR-5`、`AC-3`。

显式RuntimePath完整保留既有runtime schema、runId、owner、spec、lock、Handoff sequence及 `WAIT_REQUIREMENT_APPROVAL|WAIT_DESIGN_APPROVAL + WAIT_HUMAN` 校验；坏RuntimePath不得回退no-runtime分支。

## DC-046 [AUDIT-EXEMPT: P0 不能先使用尚未实现的 no-runtime Approve 批准自身；例外只限现有 runId=cursor-p0-7bb519c61ff3 的本次 design gate] P0 设计批准一次性自举

依据：`BR-5`、`BR-9`、`AC-3`。

本设计审查通过后，controller使用已经存在且当前为DESIGN_DRAFT的 `00_runtime.json` 与下一合法sequence Handoff推进到WAIT_DESIGN_APPROVAL，再调用legacy Approve；不得先实现脚本再反向批准设计。完成P0后未来Superpowers主流程切no-runtime，legacy只保留历史恢复。

## DC-047 no-runtime ValidateTestCoverage

依据：`BR-5`、`BR-9`、`AC-4`、`AC-12`。

ValidateTestCoverage无论有无RuntimePath都必须加载coverage同目录 `00_workflow_state.json`，要求01/06均APPROVED且批准SHA等于当前文件，再校验coverage中的01/06/05 hash和ID覆盖；coverage hash一致不能替代人工批准状态。

## DC-048 VCS 与凭据副作用

依据：`BR-8`、`AC-10`、`AC-13`。

运行时hook、bootstrap、installer与验证脚本不得执行commit/push/SVN commit，不改global/local Git/SVN配置、已有remote或credential helper，不读取/输出API Key/OAuth token/数据库密码；URL日志移除userinfo/query/fragment，外部进程使用参数数组。

## DC-049 精确实现文件边界

依据：`BR-1`至`BR-9`、`EX-1`至`EX-4`、`AC-1`至`AC-14`。

后续实现只允许修改/新增下列已知文件与元数据；发现额外必需文件必须回到设计门禁。`02/03/04/06`是本轮已修改设计产物，`01_server_rules.md`禁止修改。

### 外部 SOP：代码、schema、策略

| 操作 | 精确路径 |
|---|---|
| 新增 | `.gitattributes` |
| 修改 | `settings.json` |
| 修改 | `schemas/workflow-owner.schema.json` |
| 新增 | `schemas/workflow-session.schema.json` |
| 新增 | `schemas/workflow-command-grant.schema.json` |
| 新增 | `schemas/workflow-transaction.schema.json` |
| 新增 | `schemas/hook-event.schema.json` |
| 新增 | `schemas/hook-dedup.schema.json` |
| 新增 | `schemas/ai-sop-project-manifest.schema.json` |
| 新增 | `schemas/ai-sop-install-transaction.schema.json` |
| 新增 | `schemas/harness-certification.schema.json` |
| 新增 | `schemas/hook-tool-policy.schema.json` |
| 新增 | `config/hook-tool-policy.json` |
| 修改 | `scripts/workflow-owner.ps1` |
| 修改 | `scripts/workflow-state.ps1` |
| 修改 | `scripts/guard-production-edit.ps1` |
| 修改 | `scripts/verify-guard-live.ps1` |
| 新增 | `scripts/hook-dispatcher.ps1` |
| 新增 | `scripts/hook-event-normalizer.ps1` |
| 新增 | `scripts/hook-dedup.ps1` |
| 新增 | `scripts/workflow-session.ps1` |
| 新增 | `scripts/workflow-command-grant.ps1` |
| 新增 | `scripts/workflow-transaction.ps1` |
| 新增 | `scripts/harness-certification.ps1` |

`scripts/path-identity.ps1` 与 `scripts/run-all-tests.ps1` 作为复用项保持不改；其行为由新增测试覆盖。

### 外部 SOP：测试与 fixture

| 操作 | 精确路径 |
|---|---|
| 修改 | `scripts/tests/workflow-owner.tests.ps1` |
| 修改 | `scripts/tests/workflow-state.tests.ps1` |
| 修改 | `scripts/tests/guard-production-edit.tests.ps1` |
| 修改 | `scripts/tests/feature-runtime.tests.ps1` |
| 新增 | `scripts/tests/hook-dispatcher.tests.ps1` |
| 新增 | `scripts/tests/hook-event-normalizer.tests.ps1` |
| 新增 | `scripts/tests/hook-dedup.tests.ps1` |
| 新增 | `scripts/tests/workflow-session.tests.ps1` |
| 新增 | `scripts/tests/workflow-command-grant.tests.ps1` |
| 新增 | `scripts/tests/workflow-transaction.tests.ps1` |
| 新增 | `scripts/tests/ai-sop-installer.tests.ps1` |
| 新增 | `scripts/tests/harness-certification.tests.ps1` |
| 新增 | `scripts/tests/fixtures/hooks/claude-session-start.json` |
| 新增 | `scripts/tests/fixtures/hooks/claude-session-end.json` |
| 新增 | `scripts/tests/fixtures/hooks/claude-pre-tool-edit.json` |
| 新增 | `scripts/tests/fixtures/hooks/cursor-session-start.json` |
| 新增 | `scripts/tests/fixtures/hooks/cursor-session-start-no-mode.json` |
| 新增 | `scripts/tests/fixtures/hooks/cursor-session-end.json` |
| 新增 | `scripts/tests/fixtures/hooks/cursor-pre-tool-edit.json` |
| 新增 | `scripts/tests/fixtures/hooks/cursor-claim-before-context.json` |
| 新增 | `scripts/tests/fixtures/hooks/cursor-pre-tool-session-mismatch.json` |
| 新增 | `scripts/tests/fixtures/hooks/copilot-claude-compat-session-start.json` |
| 新增 | `scripts/tests/fixtures/hooks/copilot-claude-compat-pre-tool-read.json` |
| 新增 | `scripts/tests/fixtures/hooks/copilot-claude-compat-pre-tool-edit.json` |
| 新增 | `scripts/tests/fixtures/hooks/copilot-claude-compat-pre-tool-shell.json` |
| 新增 | `scripts/tests/fixtures/hooks/copilot-github-session-start.json` |
| 新增 | `scripts/tests/fixtures/hooks/copilot-github-pre-tool-read.json` |
| 新增 | `scripts/tests/fixtures/hooks/copilot-github-pre-tool-edit-object-args.json` |
| 新增 | `scripts/tests/fixtures/hooks/copilot-github-pre-tool-edit-string-args.json` |
| 新增 | `scripts/tests/fixtures/hooks/copilot-github-pre-tool-shell.json` |
| 新增 | `scripts/tests/fixtures/hooks/antigravity-pre-invocation.json` |
| 新增 | `scripts/tests/fixtures/hooks/antigravity-pre-tool-edit.json` |
| 新增 | `scripts/tests/fixtures/hooks/antigravity-stop-idle.json` |
| 新增 | `scripts/tests/fixtures/hooks/antigravity-stop-busy.json` |
| 新增 | `scripts/tests/fixtures/hooks/ambiguous-shape.json` |
| 新增 | `scripts/tests/fixtures/hooks/claude-copilot-pascal-ambiguous.json` |
| 新增 | `scripts/tests/fixtures/hooks/unknown-shape.json` |
| 新增 | `scripts/tests/fixtures/hooks/multi-target-apply-patch.json` |
| 新增 | `scripts/tests/fixtures/hooks/str-replace-editor.json` |
| 新增 | `scripts/tests/fixtures/hooks/delete-target.json` |
| 新增 | `scripts/tests/fixtures/workflow-transactions/claim-prepared.json` |
| 新增 | `scripts/tests/fixtures/workflow-command-grants/claim-issued.json` |
| 新增 | `scripts/tests/fixtures/workflow-command-grants/claim-ambiguous.json` |
| 新增 | `scripts/tests/fixtures/workflow-command-grants/claim-consumed.json` |
| 新增 | `scripts/tests/fixtures/workflow-transactions/rebind-prepared.json` |
| 新增 | `scripts/tests/fixtures/workflow-transactions/rebind-committed.json` |
| 新增 | `scripts/tests/fixtures/installer-transactions/git-prepared.json` |
| 新增 | `scripts/tests/fixtures/installer-transactions/svn-prepared.json` |
| 新增 | `scripts/tests/fixtures/installer-transactions/committed.json` |
| 新增 | `scripts/tests/fixtures/certification/all-four-pass.json` |
| 新增 | `scripts/tests/fixtures/certification/missing-cursor.json` |
| 新增 | `scripts/tests/fixtures/certification/failed-timeout.json` |
| 新增 | `scripts/tests/fixtures/certification/secret-or-raw-payload.json` |

### 外部 SOP：分发与文档

| 操作 | 精确路径 |
|---|---|
| 新增 | `distribution/project-manifest.json` |
| 新增 | `distribution/harness-certification.json` |
| 新增 | `distribution/install-ai-sop-core.ps1` |
| 新增 | `distribution/bootstrap/install-ai-sop.ps1` |
| rename+修改 | `项目根目录冗余备份/CLAUDE.md` → `distribution/templates/root/CLAUDE.md` |
| rename+修改 | `项目根目录冗余备份/AGENTS.md` → `distribution/templates/root/AGENTS.md` |
| rename+修改 | `项目根目录冗余备份/ANTIGRAVITY.md` → `distribution/templates/root/ANTIGRAVITY.md` |
| rename+修改 | `项目根目录冗余备份/GEMINI.md` → `distribution/templates/root/GEMINI.md` |
| 新增 | `distribution/templates/hooks/agents-hooks.json` |
| 新增 | `distribution/templates/hooks/cursor-hooks.json` |
| 新增 | `distribution/templates/hooks/copilot-hooks.json` |
| 修改 | `README.md` |
| 修改 | `SUPERPOWERS_MANUAL.md` |
| 修改 | `SUPERPOWERS_VERIFICATION.md` |
| 修改 | `context/README.md` |
| 修改 | `context/ai-automation-workflow.md` |
| 修改 | `context/project-summary.md` |
| 修改 | `context/project-tooling.md` |
| 修改 | `workflows/agent-routing.md` |
| 修改 | `workflows/shared-artifacts.md` |
| 修改 | `workflows/superpowers-adapter.md` |
| 修改 | `workflows/parallel-development.md` |
| 修改 | `skills/workflow-orchestrator/SKILL.md` |

### 游戏项目根：VCS、bootstrap与投影

| 操作 | 精确路径/元数据 |
|---|---|
| 新增 | `.gitattributes` |
| 新增 | `.gitmodules` |
| 修改 | `.gitignore` |
| Git index | 删除 `.agent` gitlink |
| Git index | 删除 `.gemini` gitlink |
| Git index | 更新唯一 `.claude` gitlink |
| 新增 | `tools/ai-sop/ai-sop.lock.json` |
| 新增 | `tools/ai-sop/install-ai-sop.ps1` |
| 生成/校验 | `CLAUDE.md` |
| 生成/校验 | `AGENTS.md` |
| 生成/校验 | `ANTIGRAVITY.md` |
| 生成/校验 | `GEMINI.md` |
| 生成/校验 | `.agents/hooks.json` |
| 生成/校验 | `.cursor/hooks.json` |
| 生成/校验 | `.github/hooks/ai-sop.json` |
| SVN property | 根 `svn:ignore` 增量加入 `.claude/.agent/.gemini/.ai-sop-staging` 及未入SVN的生成投影名，保留原值 |

### 本功能设计产物

| 状态 | 精确路径 |
|---|---|
| 本轮修改 | `.claude/specs/features/AiSopPortabilityP0/02_data_model.md` |
| 本轮修改 | `.claude/specs/features/AiSopPortabilityP0/03_protocol_design.md` |
| 本轮修改 | `.claude/specs/features/AiSopPortabilityP0/04_logic_instructions.md` |
| 本轮修改 | `.claude/specs/features/AiSopPortabilityP0/06_design_contract.md` |
| 禁止修改 | `.claude/specs/features/AiSopPortabilityP0/01_server_rules.md` |
| 后续 QA 新增 | `.claude/specs/features/AiSopPortabilityP0/05_test_plan.md` |
| 后续 QA 新增 | `.claude/specs/features/AiSopPortabilityP0/05_test_coverage.json` |
| 认证阶段新增 | `.claude/specs/features/AiSopPortabilityP0/08_harness_certification.json` |
| 认证阶段新增 | `.claude/specs/features/AiSopPortabilityP0/09_harness_evidence/CLAUDE_CODE.json` |
| 认证阶段新增 | `.claude/specs/features/AiSopPortabilityP0/09_harness_evidence/COPILOT.json` |
| 认证阶段新增 | `.claude/specs/features/AiSopPortabilityP0/09_harness_evidence/ANTIGRAVITY.json` |
| 认证阶段新增 | `.claude/specs/features/AiSopPortabilityP0/09_harness_evidence/CURSOR.json` |

## DC-050 Copilot 双格式与 Claude Pascal 边界

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

Copilot `.claude` validator强制 `hook_event_name/session_id/timestamp(ISO with zone)/cwd`，tool另强制`tool_name/tool_input`；Copilot `.github` validator强制 `sessionId/timestamp(epoch-ms)/cwd`，tool另强制`toolName/toolArgs`。Claude SessionStart/SessionEnd分别强制`source/reason`且禁止timestamp，Claude PreToolUse强制`tool_use_id`且禁止timestamp；`permission_mode/transcript_path`仅为可选字段。hybrid一律AMBIGUOUS，两种Copilot variant都只归一 `COPILOT`。

## DC-051 Cursor lifecycle 与 tool 身份握手

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

Cursor SessionStart validator强制`session_id:string,is_background_agent:boolean`，`composer_mode`可选枚举；SessionEnd validator独立强制`session_id,reason,duration_ms,is_background_agent,final_status`且`error_message`可选；tool validator独立接受`conversation_id/generation_id/workspace_roots/cwd/tool_name/tool_input`。workspace只取受信adapter根。第一次PreToolUse必须证明`conversation_id == lifecycle session_id`；fire-and-forget下tool先到只能建PENDING并deny，合法End使grant过期并置ENDED。

## DC-052 两阶段 Claim intent

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

SessionStart/PreInvocation只注册session，不可能也不得生成尚未知的Feature/OwnerId。controller在用户任务确定后构造不含SessionId/token/secret的完整canonical Owner命令；当前PreToolUse从HookEvent取得session并严格校验AST、Agent、spec/feature/workspace与完整tuple后签发command grant。Cursor fire-and-forget未CONFIRMED时稳定deny，controller在lifecycle完成后原样重试。

## DC-053 Grant 幂等与无 secret 传输

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

grantId由sessionKey、epoch、intentSha256与dedupKey确定；双加载/重复PreToolUse返回同一decision与grantId，只执行一次写入且不Touch/续TTL。Owner脚本要求同tuple恰好一个候选并原子消费；消费、10秒过期或SessionEnd后不可复用。命令、grant、dedup、日志和认证evidence均不含SessionId secret、token、DPAPI blob或原payload；宿主可记录canonical命令，因为其中没有秘密。

## DC-054 Session 滑动 TTL

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

TTL固定30分钟。锁内仅当事件合法、非dedup、最终ACTIVE、`acceptedAt < expiresAt`、`acceptedAt > lastSeenAt`且`acceptedAt >= stateChangedAt`时，才单调写`lastSeenAt=acceptedAt,expiresAt=acceptedAt+30m`。ACTIVE/IDLE/ENDED转换仅在`acceptedAt > stateChangedAt`时生效并推进stateChangedAt；等时同目标幂等，等时冲突或更旧事件零状态写入。Idle(true)推进stateChangedAt但不续TTL。dedup副本、失败事件、PENDING、IDLE、ENDED、derived EXPIRED不续期。

## DC-055 同 native session 过期恢复

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

过期epoch永不由迟到lifecycle/PreToolUse自动复活。相同nativeSessionId仍复用sessionKey：无Owner时下一次合法lifecycle创建新未绑定epoch；有ACTIVE Owner时，当前session对完整literal Rebind命令的PreToolUse必须证明Owner仍绑定旧expired epoch并签发唯一grant。Owner继续指向旧epoch并deny，直到Rebind事务消费grant并同步切换Owner/session epoch。

## DC-056 规格目录认证 artifact

依据：`BR-4`、`BR-6`、`BR-8`、`EX-1`、`EX-4`、`AC-1`、`AC-5`、`AC-14`。

权威交付证据固定为 `specs/features/AiSopPortabilityP0/08_harness_certification.json`，由 `schemas/harness-certification.schema.json` 校验。schema要求四个Agent恰好各一条，且每条绑定产品版本、Windows/Pwsh版本、全部实际hook配置path/hash、fixture/live命令及exit、allow/deny/timeout实测、sampleCount+p50/p95/max或hash绑定的明确样本、脱敏evidence相对路径+sha256、result与certifiedAt；未知字段、绝对/上跳路径拒绝。

## DC-057 四端认证发布阻断

依据：`BR-1`、`BR-4`、`BR-6`、`BR-8`、`EX-1`、`EX-4`、`AC-8`、`AC-9`、`AC-10`、`AC-14`。

`08_harness_certification.json` 必须通过schema/hash/敏感信息扫描，四端记录全部PASS且总`releaseDecision=PASS`后，才可确定性生成带source artifact hash的`distribution/harness-certification.json`。任一端缺失/FAIL、版本或配置hash缺失、allow/deny/timeout未实测、性能不达标、evidence缺失/漂移，均阻断外部发布、根lock更新和P0完成声明；artifact/evidence禁止secret、凭据、环境快照、原始payload/stdin和未脱敏transcript。

## 2. 风险、兼容与故障契约

## DR-001 未发布 commit 风险

依据：`BR-1`、`AC-8`、`AC-9`、`AC-10`。

本地存在commit不等于可复制；canonical remote未验证可取得时必须阻断根lock更新与交付声明。

## DR-002 根 Git 无 remote 边界

依据：`BR-1`、`BR-2`、`AC-8`、`AC-13`。

当前根Git无remote，只能作本地checkpoint与临时clone fixture，不能冒充团队Git分发源；团队真源仍是SVN，除非用户未来另行授权根Git发布。

## DR-003 autocrlf 漂移

依据：`BR-1`、`BR-8`、`AC-10`、`AC-11`。

任何以工作树文本而非Git blob/canonical target bytes计算hash的实现都必须审计失败；两仓gitattributes与true/false测试是强制证据。

## DR-004 Git/SVN 拓扑混用

依据：`BR-2`、`BR-3`、`AC-8`、`AC-9`。

Git模式出现独立 `.git`目录或`.claude`目录swap、SVN模式出现root `.git/modules/.claude`依赖，均视为模式污染并失败。

## DR-005 Dirty 内容保护

依据：`BR-3`、`BR-8`、`AC-10`、`AC-13`。

已有 `.claude` tracked/untracked任一dirty、未知projection hash或错误junction都在第一处目标写之前阻断；当前五个bootstrap文件、本功能spec与无关业务改动不得被覆盖。

## DR-006 Installer 强杀一致性

依据：`BR-3`、`BR-8`、`AC-10`。

finally回滚不足以覆盖进程强杀；缺持久PREPARED/COMMITTED、before/after、backup、marker任一要素即BLOCKER。

## DR-007 双 hook 一致性

依据：`BR-4`、`BR-6`、`AC-5`。

Copilot兼容/专用配置可产生字段名与timestamp表示不同的两个payload；不得因此产生不同Agent、sessionKey、grantId、decision/reason或重复Claim side effect。dedup必须在不信配置来源、不依赖raw payload hash的前提下按归一语义合并。

## DR-008 Session command grant 防误绑定

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

latest/唯一/短时间heartbeat都不构成session proof；grant必须由当前HookEvent绑定sessionKey、epoch、exact command tuple与dedupKey。不同session对同tuple同时签发导致目标脚本看到多候选并失败，跨workspace、过期与重放均失败。

## DR-009 Workflow 锁死锁

依据：`BR-4`、`BR-5`、`BR-6`、`AC-1`、`AC-2`、`AC-5`。

Rebind等多session操作若不按sessionKey排序，可能与反向操作死锁；所有入口必须复用同一排序与sessions→owner→approval/runtime顺序。

## DR-010 Workflow 半状态

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

任一PREPARED/mixed/corrupt transaction未恢复时Guard必须deny，不能以owner或session单文件“看起来有效”放行。

## DR-011 UNKNOWN 工具漂移

依据：`BR-6`、`AC-5`。

宿主新增工具或参数shape在进入exact policy与fixture前均deny；不得把UNKNOWN当SAFE_NON_EDIT。

## DR-012 Shell 审计影响

依据：`BR-6`、`AC-5`、`AC-6`。

通用Shell要求Owner会使无Owner的命令行只读审计被拒绝，这是防重定向/脚本写绕过的有意权衡；专用Read/Glob/Search保持无Owner可用。

## DR-013 Session 失活

依据：`BR-6`、`AC-5`。

PENDING、IDLE、ENDED、过期、endedAt非空、epoch不匹配或bound tuple不完整任一状态都不得Guard授权；dedup/失败事件不续TTL。heartbeat与状态转换分别按lastSeenAt/stateChangedAt单调排序，旧事件不得恢复更新的IDLE。同native session旧epoch只允许受exact command grant保护的Rebind，不自动Complete或恢复ACTIVE。

## DR-014 Legacy Owner 扩权

依据：`BR-4`、`BR-9`、`AC-1`、`AC-5`。

CUSTOM_SKILLS/GEMINI若获得新Claim/Bind/Rebind，或任意1.0直接Guard allow，均为安全回归；仅SUPERPOWERS四端同tuple 1.0 Bind是允许迁移。

## DR-015 宿主 timeout 剩余风险

依据：`BR-6`、`EX-4`、`AC-5`、`AC-14`。

Claude/Copilot command PreToolUse及其他宿主被强制timeout终止后的决策不受脚本控制；只能用无网络、<1s、≤750ms锁预算、5s配置、告警与真机版本证据压缩并披露窗口，禁止绝对fail-closed表述。

## DR-016 认证版本漂移

依据：`EX-1`、`EX-4`、`AC-14`。

实际版本不在exact certified set时只能报告未认证；minimum版本字段不能被解释为“所有更高版本自动通过”。版本匹配但hook配置hash、Windows/Pwsh环境或evidence hash不同同样不是已认证环境。

## DR-017 Approval 与 coverage 绕过

依据：`BR-5`、`AC-2`、`AC-3`、`AC-4`。

no-runtime Coverage只比较coverage hash或no-runtime Approve放宽legacy phase，都会绕过人工门禁；两个分支必须共享artifact SHA但保持各自前置条件。

## DR-018 无关范围保护

依据：`BR-9`、`EX-1`、`AC-13`。

实现、installer、迁移与验证均不得修改 `src\com/**`、`WebRoot/**`、`config/**`、其他功能规格或清理用户现有业务差异。

## DR-019 Pascal shape 误分类

依据：`BR-4`、`BR-6`、`AC-5`。

仅看到`session_id/tool_name/tool_input`就判Claude会把Copilot `.claude` compat误授权；必须同时执行timestamp与Claude专属字段的正反discriminator。混合字段若被“优先匹配”而不是AMBIGUOUS deny，视为BLOCKER。

## DR-020 Cursor fire-and-forget 竞争

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

Cursor sessionStart不等待完成时，首次PreToolUse/Claim可能先到；若PENDING记录被当ACTIVE+CONFIRMED、按workspace唯一session或heartbeat猜绑，会跨conversation授权。该窗口必须稳定deny并提示等待lifecycle完成后原样重试Claim，lifecycle ID相等后才可推进。

## DR-021 Claim intent 时序与无 secret 运输

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

SessionStart时Feature/OwnerId尚未知，禁止生成完整Claim命令。controller确定tuple后才构造无secret的literal命令；PreToolUse从当前HookEvent签发grant。双加载必须复用同一grantId，且命令可以被宿主记录，因为不含SessionId/token/secret。

## DR-022 滑动 TTL 边界

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

TTL资格若按未受信payload timestamp、到达队列时间或dedup副本计算，可在边界错误复活/无限续命；必须在session锁内以单次可信UTC acceptedAt判定，首份合法ACTIVE事件续期，副本与失活态零写入。

## DR-023 认证证据完整性与泄密

依据：`BR-4`、`BR-6`、`BR-8`、`EX-1`、`EX-4`、`AC-14`。

只有distribution版本摘要、缺任一端实测或evidence未hash绑定时不能证明认证；反之保存原始payload、secret、凭据或未脱敏transcript会泄密。发布必须同时要求08 artifact schema完整、四端PASS、相对证据hash匹配与敏感信息扫描通过。

## 3. 测试性契约

## TW-001 门禁证据

依据：`BR-5`、`AC-4`。

实现前重跑workflow-state schema、01 APPROVED与SHA复算、owner Validate；三者输出均作为证据，任一失败停止。

## TW-002 四端互斥 shape fixture

依据：`BR-4`、`BR-6`、`AC-5`。

按native variant覆盖Claude SessionStart/SessionEnd/PreToolUse（含permission_mode缺省正例）、Copilot `.claude` lifecycle/tool、Copilot `.github` lifecycle/tool、Cursor含/不含composer_mode的SessionStart、独立SessionEnd/tool及Antigravity；每个断言唯一Agent。另用Claude/Copilot Pascal hybrid、ambiguous、unknown、event mismatch、未知字段和类型错断言稳定deny。

## TW-003 双加载 fixture

依据：`BR-4`、`BR-6`、`AC-5`。

同一Copilot语义事件分别构造`.claude` ISO与`.github` epoch-ms payload，经两入口调用后断言Agent/sessionKey/dedupKey/decision/reason/grantId一致、session/transaction side effect一次、第二份不Touch/续TTL，且不需关闭任一配置。

## TW-004 四类工具矩阵

依据：`BR-6`、`AC-5`、`AC-6`。

每端逐项覆盖SAFE_NON_EDIT、FILE_EDIT、OWNER_REQUIRED、UNKNOWN；只有policy中的专用Read/Search无Owner allow，UNKNOWN deny。

## TW-005 全目标与参数 fixture

依据：`BR-6`、`AC-5`、`AC-6`。

覆盖Delete、MultiEdit、ApplyPatch、str_replace_editor、Copilot object/JSON-string toolArgs、混合生产/非生产目标、坏patch头、空/越界/多root路径，断言无目标漏检。

## TW-006 Shell 写绕过

依据：`BR-6`、`AC-5`、`AC-6`。

Shell/PowerShell/run_command用重定向、脚本、子命令、pipeline与看似只读命令分别测试：无bound owner均deny；仅canonical exact bootstrap命令与有效grant可在Claim前通过。

## TW-007 Lifecycle 与 grant 幂等

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

每端覆盖首次register、重复register、End/Idle/session TTL及lastSeenAt/stateChangedAt乱序；lifecycle不生成Feature命令或secret。bootstrap双hook覆盖同一grantId、单次写入、消费与过期，PENDING/ENDED/IDLE/expired Guard deny。

## TW-008 Command grant 拒绝矩阵

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

四端分别断言无grant、env/变量/插值/placeholder AST、错Agent/workspace/tuple、两个session同tuple多grant、过期grant、已消费grant与伪造intent全部失败；单一当前session exact grant成功。命令和grant均通过secret扫描。

## TW-009 Owner 权限矩阵

依据：`BR-4`、`BR-9`、`AC-1`。

四个SUPERPOWERS Agent逐端跑Claim→Validate→Complete；CUSTOM_SKILLS/GEMINI新Claim/Bind/Rebind失败但已有1.0 Validate/Complete通过；SUPERPOWERS 1.0同tuple Bind升级通过。

## TW-010 Workflow transaction 强杀

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

Claim/Bind/Rebind/Complete在PREPARED、每个文件替换、COMMITTED前后强杀子进程；下次所有入口恢复到全before或全after，重复恢复幂等。

## TW-011 Guard exact owner矩阵

依据：`BR-6`、`AC-5`。

合法CONFIRMED session+epoch-bound Owner 1.1放行；错agent/ownerId/feature/workspace/spec/sessionKey/sessionEpoch、PENDING/IDLE/ENDED/expired、COMPLETE、1.0、半事务及另一个任意ACTIVE owner逐项deny。

## TW-012 Antigravity Stop

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

`fullyIdle=true/false/缺失/字符串`真实shape分别断言状态迁移和合法allow/deny envelope；覆盖旧recovery已接收但新Idle(true)先提交的barrier，最终必须保持IDLE。另断言IDLE PreToolUse不恢复、只有事件时间晚于stateChangedAt的非dedupPreInvocation/Stop(false)才能恢复、ENDED/EXPIRED不能恢复。

## TW-013 no-runtime Approval

依据：`BR-5`、`AC-2`、`AC-4`。

四端各跑无RuntimePath requirement/design Approve，断言不创建runtime/Handoff、记录真实SHA；错Owner、design先于requirement、artifact漂移、Reset语义逐项失败/通过。

## TW-014 Legacy Approval 与自举

依据：`BR-5`、`AC-3`。

现有WAIT_* legacy测试保持；增加当前P0的DESIGN_DRAFT→合法Handoff→WAIT_DESIGN_APPROVAL→legacy Approve演练，显式坏RuntimePath不得回退no-runtime。

## TW-015 ValidateTestCoverage 批准态

依据：`BR-5`、`BR-9`、`AC-4`、`AC-12`。

无RuntimePath覆盖APPROVED通过、requirement DRAFT、design DRAFT、批准SHA漂移、coverage hash同步伪装五种场景；后四种必须失败。

## TW-016 全新 Git clone

依据：`BR-2`、`AC-7`、`AC-8`。

临时root Git clone断言唯一 `.claude` gitlink、正规 `.gitmodules`、`.claude/.git` gitfile→root modules gitdir、HEAD/gitlink/lock相等、junction非gitlink、投影正确。

## TW-017 nested checkout 迁移

依据：`BR-2`、`BR-8`、`AC-7`、`AC-10`。

临时独立nested checkout按clean+backup+absorbgitdirs流程迁移并验证；dirty、错remote、错HEAD与故障恢复逐项阻断且原checkout可用。

## TW-018 全新 SVN working copy

依据：`BR-3`、`EX-3`、`AC-9`。

本地svnadmin fixture只版本化lock/bootstrap，Install得到独立detached `.claude`、正确junction/投影、无externals；第二次ALREADY_VALID。

## TW-019 autocrlf 双配置

依据：`BR-1`、`BR-2`、`BR-3`、`AC-8`、`AC-9`、`AC-11`。

在隔离临时Git配置分别设 `core.autocrlf=true/false`，同commit的lock/manifest/core/projection hash与Verify结果必须完全相同，且不改用户global config。

## TW-020 Verify 零写入

依据：`BR-2`、`BR-3`、`BR-8`、`AC-8`、`AC-9`、`AC-10`。

对Git/SVN有效、缺local core、缺commit object、projection漂移、incomplete journal场景采集前后文件树/hash/mtime与网络命令spy；Verify不得写/fetch/stage，失败只报告。

## TW-021 Installer 强杀与 marker

依据：`BR-3`、`BR-8`、`AC-10`。

Git与SVN分别在PREPARED、submodule/目录切换、首个projection、final Verify、marker、COMMITTED后强杀；下次Install恢复，backup只在marker+COMMITTED后清理。

## TW-022 外部发布边界

依据：`BR-1`、`BR-8`、`AC-8`、`AC-9`、`AC-10`。

本地未push commit必须阻断根lock；授权发布后用canonical remote隔离fetch证明exact commit/blob链可取，随后根lock不得含假SHA。根无remote事实单独披露。

## TW-023 四端版本、性能与 timeout 真机

依据：`BR-4`、`BR-6`、`EX-1`、`EX-4`、`AC-1`、`AC-5`、`AC-6`、`AC-14`。

Claude Code 2.1.220、Copilot CLI 1.0.80及实现时读取的Cursor/Antigravity具体版本必须在本机重新取证；分别记录Windows/Pwsh版本、实际hook配置hash、无锁竞争样本及p50/p95/max(<1s)、allow/deny、短锁、脚本异常与宿主强杀timeout行为。结果写08 artifact并hash绑定脱敏evidence，未取证端不能宣称通过。

## TW-024 聚合测试

依据：`BR-9`、`AC-12`。

`run-all-tests.ps1` 自动发现并执行所有现有/新增suite，包含修改后的 `feature-runtime.tests.ps1`；默认无公网，最终exit 0，`-IncludeCompile`既有语义不变。

## TW-025 禁止范围 diff

依据：`BR-9`、`AC-13`。

交付前分别检查外部Git diff、根Git diff与SVN status/diff，断言本功能未新增Java/WebRoot/config/其他spec改动；现有无关差异只报告、不清理、不归因。

## TW-026 Bootstrap 五文件回归

依据：`BR-4`、`BR-9`、`AC-1`、`AC-12`。

最终审计逐个覆盖 `workflow-owner.schema.json`、`workflow-owner.ps1`、`workflow-state.ps1`、`workflow-owner.tests.ps1`、`workflow-state.tests.ps1`，证明用户已有CURSOR/SUPERPOWERS改动保留，并按本契约收紧CUSTOM_SKILLS/GEMINI而非回退。

## TW-027 Copilot 双格式成对认证

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

为sessionStart和至少SAFE_NON_EDIT、FILE_EDIT、OWNER_REQUIRED各建立`.claude`/`.github`成对fixture，使用相同session、语义时间与参数；断言独立validator名不同但Agent/sessionKey/dedupKey/decision/reason/grantId相同，副作用计数=1。另用缺timestamp、Claude事件字段和hybrid逐项断言UNKNOWN/AMBIGUOUS且不误认Claude。

## TW-028 Cursor 官方 lifecycle 与首次 Claim 竞争

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

使用含/不含可选`composer_mode`的官方sessionStart、独立sessionEnd和真实tool fixture；断言workspace来自adapter根、首次tool conversation_id相等才CONFIRMED、End后grant失效且状态ENDED。用barrier固定“tool/Claim先到→lifecycle后到”，首次Claim必须 `CURSOR_LIFECYCLE_PENDING` 且零Owner/grant side effect，后续同ID原命令重试可Claim；不同ID永远`SESSION_IDENTITY_MISMATCH`。

## TW-029 四端两阶段 Claim command grant

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

逐端解析controller构造的完整Claim AST，断言tuple值为single-quoted literal且无SessionId/token/grantId/env/变量/placeholder。PreToolUse签发的grant绑定当前session与tuple；双加载得到同grantId，owner脚本恰好一条时成功。零条、多条、消费、过期、SessionEnd和跨session重放失败；context/tool transcript/artifact/log/dedup扫描无secret。

## TW-030 滑动 TTL 与边界竞争

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

可控clock覆盖连续合法活动超过30分钟仍ACTIVE、`acceptedAt=expiresAt-1ms`续期、`acceptedAt=expiresAt`过期、两线程边界锁竞争、同dedupKey副本不续期、非法shape/deny不续期。分别构造`lastSeenAt < staleRecovery.acceptedAt < newerIdle.stateChangedAt`的Touch与Stop(false)barrier，断言旧recovery零状态/TTL写入；较新PreInvocation/Stop(false)才可恢复，ENDED/EXPIRED不恢复。

## TW-031 同 native session 过期 epoch

依据：`BR-4`、`BR-6`、`AC-1`、`AC-5`。

保持同Agent/nativeSessionId/workspace使sessionKey不变，推进旧epoch过期；后续lifecycle/PreToolUse不得复活。exact Rebind命令的PreToolUse产生新epoch grant，Owner在事务前仍绑定旧epoch且Guard deny，事务后绑定新epoch并allow；错Owner tuple、无grant、旧grant与旧epoch重放均失败。

## TW-032 认证 artifact 与发布门禁

依据：`BR-1`、`BR-4`、`BR-6`、`BR-8`、`EX-1`、`EX-4`、`AC-8`、`AC-9`、`AC-10`、`AC-14`。

schema正例要求08 artifact四Agent恰好各一条且包含版本、Windows/Pwsh、hook hash、commands、allow/deny/timeout、性能与evidence hash；缺Cursor、重复Agent、FAIL timeout、绝对/上跳evidence、hash漂移和secret/raw-payload fixture全部失败并保持releaseDecision BLOCKED。仅四端PASS时生成distribution摘要，其source artifact hash必须等于08真实blob hash。

## 4. 状态与数据流

### Session/Owner

```text
UNSEEN
  -> PENDING (Cursor tool before lifecycle; Guard deny)
  -> ACTIVE/CONFIRMED epoch N (valid lifecycle)
  -> ACTIVE/BOUND (Claim/Bind transaction consumes command grant)
  -> IDLE (newer Antigravity fullyIdle=true; stateChangedAt advances; Guard deny)
  -> ACTIVE (newer fullyIdle=false/next PreInvocation before expiry)
  -> ENDED (SessionEnd)
  -> EXPIRED (derived from expiresAt)
  -> ACTIVE/CONFIRMED epoch N+1 (exact Rebind command grant)

Owner NONE -> ACTIVE 1.1 -> COMPLETE
Owner ACTIVE 1.0 SUPERPOWERS -> ACTIVE 1.1 (same tuple Bind)
Owner ACTIVE 1.1 old session/epoch -> ACTIVE 1.1 new session/epoch (eligible Rebind)
```

### Workflow transaction

```text
recover
  -> sorted session locks
  -> owner lock
  -> PREPARED(before/after)
  -> file replacements
  -> COMMITTED
  -> verify/cleanup

PREPARED partial -> all before
PREPARED all after -> COMMITTED
COMMITTED -> all after
```

### Installer

```text
Verify -> local read-only checks -> VERIFIED or failure

Install -> recover old journal -> fetch/stage -> PREPARED
  Git: regular submodule checkout (no directory swap)
  SVN: independent checkout + directory swap
  -> projections/junctions -> final local Verify
  -> commit.marker -> COMMITTED -> cleanup
```

### Approval

```text
Current P0 only:
  existing legacy DESIGN_DRAFT runtime
    -> Handoff WAIT_DESIGN_APPROVAL
    -> legacy Approve

After P0:
  no RuntimePath -> exact Owner + local state -> Approve artifact SHA
  explicit RuntimePath -> unchanged legacy branch
```

## 5. 已确认决策与非目标

已确认：

1. native variant shape决定Agent，配置来源不决定；Copilot双格式独立验证后统一COPILOT。
2. dedup基于归一timestamp和语义args/targets，不用raw payload hash。
3. Claude Start/End/Tool与Cursor Start/End/Tool分别使用事件级validator；Cursor composer_mode可选并执行session_id/conversation_id握手。
4. controller在tuple确定后构造无secret的literal Owner命令；当前PreToolUse签发一次性command grant。
5. 30分钟滑动TTL只由合法非dedup ACTIVE事件续期，过期epoch通过exact Rebind grant恢复。
6. Owner操作只认恰好一条同session/tuple grant，不认token、heartbeat或latest候选。
7. Shell默认要求Owner，专用Read/Search保留无Owner。
8. workflow与installer都采用可恢复持久journal。
9. Git正规submodule与SVN独立checkout完全拆分。
10. blob hash与target canonical bytes解决autocrlf。
11. 外部真实发布验证后才更新根锁。
12. 当前P0用legacy runtime一次性自举批准。
13. EX-4只豁免宿主强杀timeout窗口，不豁免脚本可控错误。
14. 08认证artifact四端全PASS是发布与完成声明硬门禁。

非目标：

- Cloud/Linux/macOS/Codex/Pi/SDK认证。
- Java、业务配置、游戏协议、既有功能规格修改。
- 根Git remote建设或未经授权的任何发布。
- 自动commit/push/SVN commit。
- 抵御已取得当前Windows用户权限的恶意本地进程。

## 6. 遗留风险

- Cursor/Antigravity具体版本与timeout行为只能在实现真机取得；取得前该端认证状态为未完成，不能发布四端通过结论。
- Claude/Copilot历史已知版本也必须在本机按当前hook配置重新取证，版本字符串本身不构成PASS。
- 当前根Git无remote，Git clone验收只证明标准拓扑可复制；团队分发仍由SVN承担。
- 宿主强杀hook的EX-4窗口无法由脚本消除，只能通过时延预算、告警与版本化证据管理。
