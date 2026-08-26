# PiAdapterP1 需求规则

## 目标
让 Pi（pi-coding-agent）成为本 SOP 的合法执行体之一，使其能以 `Workflow=SUPERPOWERS, Agent=PI` 身份 Claim/Validate/Complete 功能归属，并具备与其它四端等价的 Guard 拦截能力。

## 背景
Pi 通过其 extensions 的 `session_start` 与 `tool_call`（可 block）生命周期事件，能提供 session 注册与工具拦截，等价于其它四端的原生 hook。当前 owner/schema 枚举不含 `PI`，Pi 无法 Claim。

## 需求（BR）
- BR-1：在 `workflow-owner.schema.json`、`workflow-session.schema.json`、`workflow-command-grant.schema.json`、`hook-event.schema.json`、`hook-dedup.schema.json` 及对应 ps1 的 agent 枚举中加入 `PI`。
- BR-2：Pi 的 session 必须经与其它端等价的 session 注册（`Invoke-AiSopWorkflowSession Register`）+ AST 校验的 command grant（`Invoke-AiSopWorkflowCommandGrant Issue`）后才能 Claim，不得绕过。
- BR-3：提供一个最小 bootstrap 脚本 `pi-adapter/bootstrap-pi-session.ps1`，接收 Pi 的 native session id，驱动 session 注册并为指定的 canonical owner 命令签发 grant，使后续 `workflow-owner.ps1 Claim` 能合法消费该 grant。
- BR-4：Pi 的 Guard 拦截通过 `tool_call` extension 事件调用 `hook-dispatcher.ps1` 实现，复用现有 normalizer/dedup/policy/classification 流水线；本 P1 阶段先落地 bootstrap + 枚举，完整 `tool_call` adapter 留 P2。
- BR-5：不修改任何已批准功能（AiSopPortabilityP0 等）的 spec；不碰 `src/com/**`、`WebRoot/**`、`config/**`。

## 约束
- 安全模型零降级：PI 的 Claim 仍需 ACTIVE session + 匹配 grant，grant 绑定 AST 校验的 canonical 命令文本，不含密钥/raw payload。
- 本 spec 经人工授权 B 方案落地，跳过双人工批准；落地后仍需回归测试全绿。
