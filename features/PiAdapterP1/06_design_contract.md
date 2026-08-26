# PiAdapterP1 设计契约

## DC-001 范围
本功能仅扩展 agent 枚举纳入 `PI` 并提供最小 bootstrap 路径，使 Pi 能合法 Claim 功能归属。完整 `tool_call` Guard adapter 留 P2（PiAdapterP2）。

## DC-002 枚举扩展
`workflow-owner.schema.json` 的 `legacyOwner.agent` 与 `else.agent` 加 `PI`；`sessionBoundOwner.agent` 加 `PI`。`workflow-session.schema.json`、`workflow-command-grant.schema.json`、`hook-event.schema.json`、`hook-dedup.schema.json` 的 agent enum 加 `PI`。对应 ps1 的 `ValidateSet` 与 `-notin` 集合同步加 `PI`。

## DC-003 PI session 注册契约
Pi session 经 `Invoke-AiSopWorkflowSession -Operation Register -Agent PI -NativeSessionId <pi-session-id> -WorkspacePath <workspace> -LifecycleProof CONFIRMED` 注册，与其它四端等价。session key、epoch、TTL 规则不变。

## DC-004 PI command grant 契约
对 PI session 签发 grant 使用 `Invoke-AiSopWorkflowCommandGrant -Operation Issue -CommandText <canonical-owner-command> ...`，`CommandText` 必须是 AST 校验通过的单条 canonical owner 命令（如 `workflow-owner.ps1 -Operation Claim ...`），不含变量/管道/重定向。grant 10 秒过期，绑定 tuple 哈希，不含密钥/raw payload。

## DC-005 bootstrap 脚本接口
`pi-adapter/bootstrap-pi-session.ps1` 参数：`-SpecDirectory -Feature -Workflow -Agent PI -OwnerId -NativeSessionId -OwnerOperation -WorkspaceRoot`。
行为：
1. 解析 workspace 与 specDirectory 的物理路径（复用 `Resolve-PhysicalPathIdentity`）。
2. `Register` 一个 PI session（CONFIRMED）。
3. 构造 canonical owner 命令文本并 `Issue` grant。
4. 输出 JSON：`{ sessionKey, sessionEpochId, grantId, commandText }`，供调用方（Pi extension 或人工）立即执行 `workflow-owner.ps1`。

## DC-006 安全不变式
- PI 的 Claim 仍需 ACTIVE session + 匹配 grant + 正确 tuple，与四端完全等价。
- bootstrap 不写入密钥、不跳过 AST 校验、不放宽 dedup/policy。
- 任何"无 grant 直接 Claim PI"的尝试必须失败（`Get-ExactGrant` 找不到匹配 grant）。

## DC-007 与 P0 契约边界
P0（AiSopPortabilityP0）已批准的 06 把 Pi 排除在 STRICT/T3 外；本功能（PiAdapterP1）独立授权 PI 准入，不修改 P0 的 06。P0 收尾由 PI 在本功能授权后接手，其 owner tuple 为 `SUPERPOWERS/PI/<ownerId>`。

## DC-008 不变量测试
- `workflow-owner.tests.ps1`：PI 经 session+grant 能 Claim 1.1，无 grant 失败。
- `workflow-session.tests.ps1`：PI Register/Touch/End 路径与四端等价。
- bootstrap 脚本测试：构造 PI session + Claim grant 后 `workflow-owner Claim` 成功；缺任一前置失败。
