# AiSopPortabilityP0 无损逻辑拆解

设计基线：`01_server_rules.md` 已 APPROVED，复算 SHA-256 为 `3d15c46bddb156e15a5b9f69fa6b872b9526e7e11bcf1f4f7b4fa942e1918f75`。本拆解显式落实 `EX-4` 与 `AC-14`，不承诺宿主强制 timeout 窗口内绝对 fail-closed。

## 1. 组合方式

采用组合而非四份复制实现：

```text
native hook payload
  -> one auto-detect dispatcher (no fixed Harness)
  -> exactly-one shape validator
  -> HookEvent normalizer
  -> transaction recovery + dedup
  -> session lifecycle
  -> SAFE_NON_EDIT / FILE_EDIT / OWNER_REQUIRED / UNKNOWN
  -> exact session-bound Owner Guard
  -> native envelope
```

分发链拆成：

```text
root lock/bootstrap
  -> local Verify (read-only)
  -> or Install (fetch + persistent journal)
  -> Git regular submodule path
  -> or SVN independent checkout path
```

基础能力复用 `path-identity.ps1`、Owner registry、Approval state、legacy runtime、测试聚合；新增模块只负责原生差异、session proof、跨文件事务与安装恢复。

## 2. Dispatcher 决策树

### 2.1 自动识别与重复入口

```text
read stdin bytes
  invalid JSON -> DENY(PAYLOAD_JSON_INVALID)
  select lifecycle/tool validator set from EventHint
  run strict native-variant validators
    match count 0 -> DENY(PAYLOAD_SHAPE_UNKNOWN)
    match count >1 -> DENY(PAYLOAD_SHAPE_AMBIGUOUS)
    hybrid discriminator groups -> DENY(PAYLOAD_SHAPE_AMBIGUOUS)
    match count 1 -> nativeVariant -> normalized Agent
  validate EventHint against payload/event fixture
  derive trusted physical workspace + sessionKey
  normalize timestamp/tool/args/targets -> semantic dedupKey
  recover workflow transactions
    cannot recover inside 750ms total budget -> DENY
  read dedup record
    same dedupKey inside 5-second duplicate window?
      yes -> replay first decision/reason and same grantId when applicable
             skip Touch/TTL/grant/transaction side effects
      no -> continue
  normalize HookEvent
  process lifecycle/tool event
  persist non-secret dedup result
  emit inferred harness envelope
```

配置来源完全不可见。Copilot `.claude` compat与`.github` native分别严格验证：前者要求 `hook_event_name/session_id/timestamp ISO/cwd`，后者要求 `sessionId/timestamp epoch-ms/cwd`；两者都归一 `COPILOT`。Claude SessionStart/SessionEnd分别要求`source/reason`且无timestamp，Claude PreToolUse要求`tool_use_id`且无timestamp；`permission_mode/transcript_path`可选。混合两组信号直接AMBIGUOUS。

`dedupKey=SHA256(agent,sessionKey,event,normalizedTimestampEpochMs,toolClass,canonicalSemanticArgsSha256,canonicalTargetsSha256)`；raw payload hash/native variant不参与。Copilot ISO和epoch-ms表示同一时刻、args/targets语义相同时得到同key。Lifecycle duplicate只重放状态结果；bootstrap PreToolUse duplicate复用同一grantId、不Touch、不续TTL。其他PreToolUse duplicate原样返回首次decision/reason且零副作用。

Cursor lifecycle与tool分开识别：sessionStart强制`session_id,is_background_agent`且`composer_mode`可选；sessionEnd强制`session_id,reason,duration_ms,is_background_agent,final_status`且`error_message`可选；tool用`conversation_id`。第一次tool必须证明conversation_id等于已确认lifecycle session_id。fire-and-forget竞态下tool先到只落PENDING并deny，稍后同ID lifecycle才确认。

### 2.2 Tool 分类

```text
tool name + args schema exact match policy?
  no -> UNKNOWN -> DENY
  SAFE_NON_EDIT -> ALLOW (session shape仍须有效)
  OWNER_REQUIRED -> exact owner check
  FILE_EDIT -> extract all paths
      extraction incomplete/invalid -> DENY
      any target outside workspace -> DENY
      all targets non-production -> ALLOW
      any production -> exact owner check
```

Shell/Bash/PowerShell/run_command永远属于 OWNER_REQUIRED。只有canonical Claim/Bind/Rebind/Validate/Complete单命令AST可进入command-grant分支；所有tuple参数必须是single-quoted literal，且命令不得携SessionId、token、grantId、`$env:`、变量、插值、未解析占位符、重定向、pipeline、串联、命令替换或未知参数。四端同规则。

### 2.3 全目标提取

1. Copilot `toolArgs` 若是 string，解析一次并要求 object。
2. 根据 harness+tool exact mapping枚举 path字段。
3. MultiEdit读取顶层与每个 item；ApplyPatch枚举每个 Add/Update头；Delete读取删除目标；str_replace_editor按 command schema处理。
4. 任一目标为空或未能解析，整体 deny。
5. 相对路径只基于已验证 cwd；多 root不能唯一归属时 deny。
6. 对不存在目标逐级解析最近存在祖先，再拼回尾段。
7. lexical 与 physical任一命中 `src\com`、`WebRoot`、`config` 即生产。

## 3. Session 与 command grant 逻辑

### 3.1 注册幂等

```text
lifecycle(sessionKey)
  acquire session lock
  absent?
    create ACTIVE + CONFIRMED + new epoch
    firstSeenAt=lastSeenAt=stateChangedAt=acceptedAt
    expiresAt=acceptedAt+30m
  existing?
    ENDED -> reject stale lifecycle
    now >= expiresAt -> reject stale epoch; require exact Rebind command
    state transition acceptedAt <= stateChangedAt?
      older -> no state write
      equal + same target -> idempotent cleanup only
      newer -> apply target status + stateChangedAt
    IDLE and newer legal Antigravity PreInvocation/Stop(false) -> ACTIVE
    non-dedup + final ACTIVE + acceptedAt > lastSeenAt
      -> lastSeenAt=acceptedAt; expiresAt=acceptedAt+30m
```

非Cursor PreToolUse遇到不存在session时可创建ACTIVE记录用于诊断，但不绑定Owner。Cursor tool先于lifecycle时只能创建PENDING，deny `CURSOR_LIFECYCLE_PENDING`；lifecycle同ID后才CONFIRMED。不存在“唯一新鲜heartbeat候选”路径。

滑动TTL与状态转换使用两个独立单调时钟：`lastSeenAt`只排序heartbeat，`stateChangedAt`只排序ACTIVE/IDLE/ENDED转换。合法非dedupACTIVE事件只有在`acceptedAt > lastSeenAt`且`acceptedAt >= stateChangedAt`时续30分钟；更旧状态事件不能覆盖更新状态。dedup、IDLE、ENDED、EXPIRED、Cursor PENDING和失败事件不续期；IDLE中的普通PreToolUse不恢复。

### 3.2 Command grant 签发

当前HookEvent看到canonical Owner命令时：

1. PowerShell AST证明只有一个本地`workflow-owner.ps1`调用，tuple参数全是single-quoted literal，无secret/env/变量/任意执行构造。
2. command Agent、spec物理workspace与当前HookEvent一致，session必须ACTIVE+CONFIRMED且未过期。
3. Claim要求session未绑定；Bind要求同tuple ACTIVE SUPERPOWERS 1.0 owner；Rebind要求旧binding ENDED/expired；Validate/Complete要求当前bound tuple。
4. dispatcher计算intentSha256与dedupKey，幂等写 `grantId + sessionKey + sessionEpochId + exact tuple + expiresAt(now+10s)`。
5. 重复hook返回同一grantId，不重复写或续TTL。
6. dispatcher allow命令。
7. 目标脚本重算intent并要求恰好一条同tuple未消费grant；零条或多条都失败。

### 3.3 Claim/Bind/Rebind 执行

- owner脚本把grant消费纳入workflow transaction；
- Claim写Owner 1.1与session bound tuple；
- Bind仅限ACTIVE `SUPERPOWERS` 1.0同tuple；
- Rebind仅限Owner 1.1旧session ENDED/expired，并原子创建/切换新epoch；
- CUSTOM_SKILLS/GEMINI不进入这三个分支；
- 不存在Issue/Rotate、token、heartbeat/latest候选或model-visible secret路径。

Bind 仅限 ACTIVE `SUPERPOWERS` 1.0 同 tuple；Rebind 仅限 Owner 1.1 的旧 session ENDED/过期。CUSTOM_SKILLS/GEMINI不进入这两个分支。

## 4. Workflow transaction

### 4.1 通用写入流程

```text
recover pending transactions
compute all affected sessionKeys and feature
acquire session locks sorted by sessionKey
acquire owner lock
re-read and validate all inputs
materialize before/after canonical JSON
write PREPARED journal atomically
replace target files one by one
validate each written schema/hash/lastTransactionId
write COMMITTED journal atomically
release locks
repair readable mirror best-effort
delete committed journal after final verification
```

command grant作为事务目标之一，journal只保存grant/session/owner的canonical before/after JSON与hash，不保存命令正文、原payload或secret。

### 4.2 恢复算法

每个入口先按 transactionId排序恢复：

```text
PREPARED:
  all targets exactly after?
    yes -> mark COMMITTED -> cleanup
    no  -> restore every before snapshot -> verify -> cleanup
COMMITTED:
  write every after snapshot idempotently -> verify -> cleanup
```

若目标既不等于 journal before也不等于 after，视为并发/外部损坏，保留 journal并失败。Guard在该状态 deny。

### 4.3 操作目标

| Operation | 事务目标 |
|---|---|
| Claim | command grant + new session binding + owner |
| BindSession | command grant + current session + existing SUPERPOWERS 1.0 owner |
| RebindSession | command grant + old/new session或同sessionKey的新epoch + owner |
| Complete | command grant + bound session + owner |

Rebind的old/new session lock按sessionKey排序并去重，不按“旧后新”排序；同native session的新epoch只取一次session锁。Approval另遵循sessions→owner→approval/runtime顺序。

### 4.4 进程强杀

故障注入位置固定为：

- PREPARED 持久化后；
- 第一个 session替换后；
- 第二个 session替换后；
- owner替换后；
- COMMITTED 前；
- COMMITTED 后、cleanup前。

每个位置终止子进程，下一个入口必须得到全 before或全 after，不得出现 Guard可放行的半状态。

## 5. Owner 生命周期

### 5.1 新 Claim

```text
SUPERPOWERS + one of four P0 agents?
  no -> reject
session ACTIVE/CONFIRMED/unbound/not expired + exact command grant?
  no -> reject
feature has ACTIVE owner?
  same full tuple and existing 1.1 -> reject duplicate Claim; use Validate
  otherwise -> reject
else -> transaction writes Owner 1.1 and session bound tuple; consume grant
```

新 OwnerId在生命周期内不可变。

### 5.2 1.0 兼容

- `CUSTOM_SKILLS` 或 `GEMINI` 1.0：只读 Validate与 Complete。
- `SUPERPOWERS` 1.0：Validate/Complete；若 Agent为四端且完整 tuple相同，可 Bind升 1.1。
- 当前 CURSOR 1.0 owner使用 Bind，不另 Claim、不改 OwnerId。
- 1.0 永不直接授权生产 Guard。

### 5.3 Rebind

```text
owner 1.1 ACTIVE?
old bound session ENDED or now >= expiresAt?
new session/new epoch ACTIVE+CONFIRMED+unbound + exact Rebind grant?
workflow/agent/ownerId/feature/spec/workspace all unchanged?
  all yes -> three-file transaction
  any no -> reject
```

IDLE且未过期不等同ENDED，不能被接管。相同nativeSessionId过期时sessionKey不变但sessionEpochId必须变化；Owner仍指向旧epoch直到Rebind提交，任何迟到事件都不能Touch复活旧epoch。

## 6. Guard 决策树

```text
SERVER_NEW_SKIP_OWNER_GUARD exactly "1"?
  yes -> native ALLOW (保留 T1)
  no -> dispatcher parse/shape/recover/dedup
        UNKNOWN -> DENY
        SAFE_NON_EDIT -> ALLOW
        FILE_EDIT invalid -> DENY
        FILE_EDIT all non-production -> ALLOW
        OWNER_REQUIRED or production FILE_EDIT
          session ACTIVE?
          lifecycleProof CONFIRMED?
          endedAt empty?
          expiresAt future?
          sessionEpochId equals bound/Owner epoch?
          complete bound tuple?
          Owner 1.1 ACTIVE?
          workflow SUPERPOWERS?
          harness/ownerId/feature/workspace/session/spec exact?
          no PREPARED half-state?
            all yes -> ALLOW
            any no -> DENY
```

Guard不读取 `.workflow-owner.json`，不枚举其他 feature owner，不使用 Agent-only或workspace-only授权。

Guard完成决策后，只有合法非dedup事件、session原本未过期、最终仍ACTIVE、`acceptedAt > lastSeenAt`且`acceptedAt >= stateChangedAt`，才在同锁内续期；dedup重放结果相同但不写TTL。Cursor PENDING/mismatch、IDLE/ENDED/EXPIRED与任一deny都不续期。

### 6.1 EX-4 边界

- JSON/shape/tool/path/session/owner/schema/lock/可捕获脚本异常与非 timeout错误：原生 deny。
- 无网络；累计内部 deadline≤750ms；无锁竞争目标<1s。
- 配置 timeout规范值为 5000ms并纳入认证记录。
- Claude Code/Copilot command hook被宿主 timeout强杀后，脚本不能返回 deny；按 EX-4披露。
- Cursor/Antigravity的 timeout决策不推测，只记录实测版本行为。
- 真机测试必须分别测正常、脚本主动异常、锁超时、宿主强杀。

## 7. Antigravity Stop 状态机

```text
Stop payload fullyIdle is boolean?
  no -> DENY(PAYLOAD_SHAPE_INVALID)
  true:
    acceptedAt > stateChangedAt?
      yes -> ACTIVE/IDLE -> IDLE; stateChangedAt=acceptedAt
      no -> keep current status
    keep existing expiresAt; no renewal
    output {"decision":"allow"}
  false:
    acceptedAt > stateChangedAt?
      yes -> ACTIVE/IDLE -> ACTIVE; stateChangedAt=acceptedAt; renew heartbeat
      no -> keep current status/TTL
    ENDED/EXPIRED -> DENY
    output {"decision":"allow"}
```

ENDED不由Stop产生。IDLE时Guard deny；只有事件时间晚于`stateChangedAt`的合法非dedupPreInvocation或Stop(false)可在未过期前恢复ACTIVE，普通PreToolUse不能恢复。

## 8. Approval 逻辑

### 8.1 分支

```text
Approve:
  RuntimePath explicitly supplied and nonblank?
    yes -> legacy branch only
    no  -> no-runtime artifact branch
```

传入不存在/错误 RuntimePath不能回退 no-runtime。

### 8.2 本功能一次性自举

本功能设计批准发生在 no-runtime能力实现之前，因此 controller必须：

1. 保留现有 `00_runtime.json` 与 `handoff.json`；
2. 由 DESIGN_DRAFT生成合法下一序列 Handoff；
3. ApplyHandoff到 WAIT_DESIGN_APPROVAL；
4. 以当前 owner和显式 RuntimePath调用 legacy Approve；
5. 不先修改 workflow-state，不用未来接口批准自身。

实现完成后，其他 Superpowers流程默认走 no-runtime；legacy仅历史恢复。

### 8.3 no-runtime Approve

1. 恢复 workflow transaction。
2. schema校验同目录 state。
3. 校验 exact ACTIVE owner；1.1要求 current session，允许历史 1.0 mutation兼容只限其原 tuple。
4. requirement直接 hash当前 01。
5. design先完整 Validate requirement approval，再 hash当前 06。
6. approval lock内原子替换 state。
7. 不创建 runtime/Handoff。

### 8.4 ValidateTestCoverage

无 RuntimePath也必须：

1. 由 canonical coverage目录定位 `00_workflow_state.json`；
2. `Validate-ApprovalState` 验证 01/06 APPROVED、artifact名与真实 SHA；
3. coverage的 requirement/design SHA必须再与 approved SHA/真实文件一致；
4. 然后才验证 05 hash、ID集合与映射。

coverage hash一致不能绕过 DRAFT或过期 approval。

## 9. 外部发布与根更新

### 9.1 发布暂停边界

```text
external implementation complete
  -> external unit/integration/live certification pass
  -> stop: wait explicit user authorization
  -> human/authorized controller commit + push external repo
  -> verify canonical remote can fetch exact commit
  -> only then update root lock/gitlink/projections
```

这是实现依赖暂停，不是新增需求/设计批准门禁。未发布时功能状态保持 BLOCKED，锁文件不得填假 SHA。

### 9.2 canonical remote 验证

不能只看本地 commit。必须使用无凭据日志的 `git ls-remote` 加隔离临时 clone/fetch证明 canonical URL可取得 exact SHA，并验证 commit内 manifest/core/bootstrap/certification blob hash。

### 9.3 根 Git 无 remote

当前根 Git只能保存本地 checkpoint与产生 review diff，不是团队分发源。Git clone验收使用临时本地 fixture证明标准拓扑；团队交付仍以 SVN为真源，除非未来用户另行授权根 Git remote。

## 10. Git 安装与迁移

### 10.1 Verify（纯读）

检查现有：

- `.gitmodules` 唯一 `.claude`；
- index gitlink；
- lock；
- `.claude/.git` gitfile；
- gitfile归属根 `.git/modules/.claude`；
- local object中 exact commit与 blobs；
- HEAD/gitlink/lock一致；
- checkout clean；
- projections/junction/certification。

不 fetch、不 submodule update、不 stage、不创建目录。

### 10.2 Install

- 未初始化：标准 `git submodule update --init --checkout -- .claude`。
- 已初始化：要求 clean，再 checkout lock commit。
- journal记录 old/new HEAD与是否由事务创建 worktree/gitdir；失败时回滚 old HEAD，首次初始化失败则只清理由该事务创建且 hash吻合的路径。
- 不 rename `.claude`，不把独立 clone目录直接替换进去。
- 不执行 `git add/commit/push`。

### 10.3 当前 nested checkout 迁移

一次性实施顺序：

1. 外部 commit已发布且 canonical remote验证通过。
2. 当前 `.claude` clean并位于目标 commit；origin canonical。
3. 根 `.gitmodules` 与 index唯一 gitlink已准备且等于目标 commit。
4. 备份 `.claude/.git` 与相关 root metadata清单。
5. 执行 `git submodule absorbgitdirs -- .claude`。
6. 断言 `.claude/.git` 为 gitfile、common gitdir为根 `.git/modules/.claude`、HEAD/gitlink/lock一致。
7. 失败按备份恢复；成功验证后才删除备份。

## 11. SVN 安装

### 11.1 Verify（纯读）

要求现有 `.claude` 是独立 Git checkout、detached exact commit、clean，且 lock/manifest/core/projection/junction有效；不 fetch、不写。

### 11.2 Install 与 journal

1. installer全局短锁。
2. 若有 transaction：先恢复。
3. staging clone/fetch exact commit并校验 blob链。
4. preflight再次确认目标未变化。
5. 写 PREPARED journal与全 backup路径。
6. rename旧 `.claude` 到 backup。
7. rename staged `.claude` 到目标。
8. 原子切换 projections、junction。
9. local final Verify。
10. 写 `commit.marker`。
11. journal置 COMMITTED。
12. 删除 backup/staging/journal。

### 11.3 强杀恢复

- PREPARED且无有效 marker：比较 before/after hash后逆序恢复 old。
- marker有效或 COMMITTED：roll-forward到 final state，再清理。
- 任一实际内容既不匹配 before也不匹配 after：停止并保留证据。
- Verify看到 transaction只报告，不恢复。

## 12. 字节与 autocrlf

```text
lock hash target
  -> git cat-file raw blob bytes
rendered target
  -> decode declared UTF-8
  -> deterministic substitutions
  -> LF
  -> UTF-8 no BOM bytes
  -> target SHA
```

测试在两个临时全局隔离配置中分别设置 `core.autocrlf=true` 与 `false`，clone同一 source，断言 lock、manifest、core、projection hash与Verify结果一致。不得修改用户真实 global config。

## 13. Installer preflight 与恢复

### 13.1 Preflight

- PowerShell 7、Git、所选模式 SVN CLI；
- lock strict schema；
- commit在获取源可达；
- blob hash链；
- certification完整且 actual version按 EXACT_CERTIFIED_SET；
- VCS模式拓扑；
- dirty tracked/untracked；
- projection expected/legacy/unknown分类；
- junction类型；
- incomplete installer transaction。

### 13.2 Verify 与 Install边界

Verify只执行本地 preflight read subset。Install才允许网络、staging、journal与恢复。缺 local core时 Verify失败，不能偷偷下载。

### 13.3 四端认证 artifact 与发布阻断

认证器把结果写入 `specs/features/AiSopPortabilityP0/08_harness_certification.json`，并用外部 `schemas/harness-certification.schema.json` 校验。每个Agent恰好一条记录，绑定产品版本、Windows/Pwsh版本、实际hook配置hash、fixture/live命令、allow/deny/timeout实测、sampleCount+p50/p95/max或明确样本、脱敏evidence相对路径+sha256与认证时间。

```text
collect redacted measurements
  -> reject secret/credential/raw payload/unredacted transcript
  -> schema validate exact four agents
  -> verify every evidence relative path + sha256
  -> verify every result PASS and performance/timeout assertions
  -> releaseDecision PASS
  -> deterministically generate distribution/harness-certification.json
otherwise
  -> releaseDecision BLOCKED
  -> no external publish / root lock update / P0-complete claim
```

## 14. Step 4：测试性与风险

### 14.1 高风险清单

- 双 hook把同 payload识别成不同 Agent；
- Copilot `.claude` Pascal shape被误认Claude；
- Copilot双格式raw bytes不同导致dedup失效；
- Claude lifecycle错误强制可选公共字段；
- Cursor sessionStart强制可选composer_mode或遗漏sessionEnd；
- Cursor fire-and-forget下首次Claim先于lifecycle而猜绑；
- duplicate hook重复签发grant或得到不同决策；
- heartbeat/latest fallback把另一 session绑定；
- Claim command grant被任意 Shell语法绕过；
- Rebind三文件半写；
- Guard在 PREPARED半状态误放行；
- Shell重定向绕过 FILE_EDIT；
- UNKNOWN工具误当非编辑；
- Delete/patch/str_replace遗漏目标；
- toolArgs JSON string解析差异；
- IDLE/ENDED/expired仍授权；
- dedup副本反复续TTL，或同native session过期后自动复活；
- Claude/Copilot timeout虚假 fail-closed；
- Git独立 clone被目录替换成伪 submodule；
- SVN与Git安装算法混用；
- Verify悄悄 fetch/修复；
- installer强杀后 backup过早删除；
- CRLF使 manifest hash在不同机器漂移；
- 外部 commit未 push就写根假锁；
- 根无 remote却宣称团队 Git分发；
- no-runtime Coverage只信 coverage hash；
- P0先用尚未实现能力批准自身。
- 四端认证缺端/缺版本/缺timeout证据仍声明P0完成。

### 14.2 状态迁移

```text
Session:
UNSEEN -> ACTIVE/CONFIRMED (first lifecycle)
UNSEEN -> PENDING (Cursor tool before lifecycle)
PENDING -> ACTIVE/CONFIRMED (matching Cursor lifecycle)
ACTIVE/CONFIRMED -> ACTIVE/BOUND (Claim/Bind consumes command grant)
ACTIVE -> IDLE (Antigravity fullyIdle=true)
IDLE -> ACTIVE (newer fullyIdle=false or next PreInvocation; only before expiry)
ACTIVE -> ENDED (supported SessionEnd)
ACTIVE --TTL--> EXPIRED (derived, not a stored status)
EXPIRED epoch N -> ACTIVE/unbound epoch N+1 (exact Rebind command grant)
ACTIVE epoch N+1 -> ACTIVE/BOUND epoch N+1 (Rebind)

Owner:
NONE -> ACTIVE 1.1 (new Claim)
ACTIVE 1.0 SUPERPOWERS -> ACTIVE 1.1 (Bind)
ACTIVE 1.1 old session -> ACTIVE 1.1 new session (Rebind)
ACTIVE -> COMPLETE

Workflow tx:
NONE -> PREPARED -> COMMITTED -> CLEANED
PREPARED partial -> ROLLED_BACK/CLEANED

Installer:
NONE -> PREPARED -> commit.marker -> COMMITTED -> CLEANED
PREPARED/no marker -> ROLLBACK -> CLEANED
```

### 14.3 测试 hooks

- registry roots与 clock只可由测试环境变量重定向。
- dispatcher/normalizer/dedup可接受 fixture文件；正式 hook只读 stdin。
- Copilot同一语义事件用`.claude` ISO与`.github` epoch-ms成对fixture；断言同Agent/sessionKey/dedup/decision/reason/grantId与一次副作用。
- Cursor用官方可选composer_mode的sessionStart、独立sessionEnd和真实tool fixture，并提供barrier复现先tool后lifecycle。
- command grant测试覆盖单一session成功、双session同tuple歧义、dedup副本、过期、重复消费和强杀恢复；认证扫描宿主transcript确认无secret。
- workflow transaction与installer提供仅测试故障点，名称固定且生产环境拒绝。
- installer source使用临时 local bare Git repo；SVN用本地 svnadmin fixture。
- host timeout必须真机，不用单测模拟替代。

### 14.4 兼容观察点

- 已有五个 bootstrap改动；
- CUSTOM_SKILLS/GEMINI 1.0恢复；
- legacy runtime/Handoff Approve；
- T1 escape；
- run-all-tests与feature-runtime旧回归；
- 当前无关 Java/config改动不得被清理或归因。

## 15. Step 4.5：决策树深挖结论

| 决策 | 采用方案 | 放弃方案与理由 |
|---|---|---|
| harness身份 | payload严格互斥 shape自动识别 | 固定 `-Harness` 在双加载时产生双身份 |
| Copilot双格式 | `.claude`/`.github`独立validator，统一COPILOT；Claude专属字段+timestamp互斥 | 按配置来源或snake字段直接判Claude |
| Claude lifecycle | SessionStart/SessionEnd/PreToolUse独立validator，可选公共字段不作身份要求 | 强制permission_mode会拒绝合法事件 |
| Cursor lifecycle | Start/End/tool独立validator，composer_mode可选，adapter受信根+ID握手 | 虚构字段、遗漏End或按Claude识别 |
| duplicate | 归一timestamp+语义args/targets的5秒dedup | raw payload hash无法合并双格式 |
| Claim session proof | PreToolUse把完整literal tuple与当前HookEvent绑定为一次性command grant | SessionStart时尚无Feature/OwnerId，无法生成完整命令 |
| secret运输 | Claim命令不含SessionId/token/secret，可安全出现在tool transcript | model-visible token无法证明不落宿主transcript |
| grant歧义 | owner脚本要求同tuple恰好一条未消费grant | heartbeat/latest或多session中选择“最新”可误绑 |
| TTL | 30m滑动；只合法非dedup ACTIVE续期；显式epoch Rebind恢复过期 | dedup续命或迟到事件自动复活 |
| Shell | 默认 OWNER_REQUIRED；仅 exact bootstrap AST例外 | 解析“看似只读”命令无法证明无写副作用 |
| Unknown工具 | deny | 非编辑默认 allow可被新工具绕过 |
| Owner格式 | 1.1只给 SUPERPOWERS四端 | CUSTOM_SKILLS/GEMINI扩权违背 BR-4 |
| 旧 Owner | legacy Validate/Complete；SUPERPOWERS同tuple可Bind | 全部1.0直接Guard缺 session proof |
| 跨文件一致性 | PREPARED/COMMITTED journal + sorted locks | 多个 atomic replace不等于跨文件事务 |
| Guard半状态 | 先恢复，失败 deny | 忽略半状态会授权错误 tuple |
| timeout | EX-4显式剩余风险 + <1s/无网络/短锁 | 声称宿主强杀后仍fail-closed不真实 |
| Git安装 | 正规 submodule/gitfile/modules gitdir | 独立 clone目录rename不是 submodule |
| 旧 nested迁移 | clean检查+备份+`absorbgitdirs` | 手工移动 `.git` 易损坏元数据 |
| SVN安装 | 独立 checkout + 同卷rename | submodule命令不适用于 SVN交付 |
| Verify | 纯本地只读 | fetch/staging会让“验证”改变证据 |
| installer恢复 | 持久journal+marker，Install恢复 | finally内临时回滚无法覆盖强杀 |
| 字节hash | commit Git blob bytes + canonical target bytes | working tree bytes受 autocrlf影响 |
| 外部发布 | 实现测试后暂停、人工授权发布、remote验证 | 未来假 SHA无法复制 |
| 根 Git | 本地checkpoint/fixture，不冒充团队源 | 无 remote不能作为分发事实 |
| P0批准 | 现有 legacy runtime一次性自举 | 先实现no-runtime再批准设计是循环依赖 |
| Coverage | 始终加载同目录 state并验证批准 | coverage hash不能证明人工批准 |
| 认证版本 | exact certified set | 只测一个版本不能泛化所有更高版本 |
| 认证证据 | spec内08 artifact+外部schema+四端release blocker | 只有distribution摘要或口头测试结论不可审计 |

## 16. 非目标

- Cloud Agent、SDK、Codex、Pi、deepseek-harness、Linux/macOS。
- Java生产代码、业务配置、游戏协议、既有功能规格。
- 修改 Git/SVN global config、已有 remote或凭据。
- 自动 commit/push/SVN commit。
- 抵御已取得当前 Windows 用户权限的恶意进程；本期防跨 session/workspace误授权与流程漂移。
