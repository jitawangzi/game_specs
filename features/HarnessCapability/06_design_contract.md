# HarnessCapability 设计契约

## DC-001 能力项定义
每个 harness runtime 探测以下能力（bool + 证据）：
- **skillDiscovery**: 能否发现项目 skills（Claude Code=.claude/skills, Pi/Codex/Antigravity=.agents/skills, Cursor=.cursor/skills）
- **subagent**: 能否派发独立上下文 subagent（Claude Code/Cursor/Antigravity/Copilot CLI 原生有；Pi 核心无）
- **blockingHook**: 能否阻断工具调用（PreToolUse hook 返回 deny；Pi tool_call 可 block）
- **os**: 支持的 OS（Windows/Linux/macOS）
- **workspace**: workspace 隔离能力（cwd 解析、junction、worktree）
- **pauseResume**: session 暂停恢复（SessionStart/End + resume）
- **evidence**: 审查证据可追溯（subagent 不同 session/run ID + transcript）

## DC-002 准入层级
- **STRICT**: skillDiscovery + blockingHook + pauseResume + evidence 全满足 → 可跑 T3（自动实现+独立审查）
- **BLOCKED**: 任一缺失/未知 → 只能 T2（设计+人工实现，不跑自动 T3）
- 不存在中间层（避免静默降级灰色地带）

## DC-003 schema
`harness-capability.schema.json`:
```
{
  schemaVersion: "1.0",
  generatedAt, releaseDecision,
  harnesses: [{
    agent: enum[CLAUDE_CODE|COPILOT|ANTIGRAVITY|CURSOR|PI],
    runtime: enum[CLI|APP|SDK_LOCAL|CLOUD],
    productVersion, os, pwshVersion,
    capabilities: { skillDiscovery, subagent, blockingHook, workspace, pauseResume, evidence },
    decision: enum[STRICT|BLOCKED],
    decisionReason, // 缺口说明
    evidence: { skillPath, hookConfig, sessionMechanism, ... },
    probedAt
  }]
}
```
additionalProperties false；未知字段拒绝。

## DC-004 判定器
`harness-capability.ps1`:
- `Test-AiSopHarnessCapability`：输入 agent+runtime+能力声明，输出 decision + reason。
- 关键能力集合 = {skillDiscovery, blockingHook, pauseResume, evidence}（subagent/workspace 为辅助，缺失不阻断但记录）。
- 全满足 → STRICT；任一关键缺失 → BLOCKED + reason 列缺口。
- 未知 agent/runtime → BLOCKED。

## DC-005 静态探测
能力判定基于"已知能力表"（per agent+runtime 的文档化能力）+ 可选真机补充。不强制真机（P3 做）。当前已知表：
- CLAUDE_CODE/CLI: skillDiscovery(.claude/skills) ✓, subagent ✓, blockingHook ✓, pauseResume ✓, evidence ✓ → STRICT
- COPILOT/CLI: skillDiscovery(.agents/skills) ✓, subagent ✓, blockingHook ✓, pauseResume ?, evidence ? → 待真机
- ANTIGRAVITY/CLI: skillDiscovery ✓, subagent ✓, blockingHook ✓ → 待真机
- CURSOR/CLI: skillDiscovery ✓, subagent ✓, blockingHook(.cursor/hooks) ✓ → STRICT(待真机确认)
- PI/CLI: skillDiscovery(.agents/skills) ✓, subagent ✗(核心无), blockingHook(tool_call) ✓, pauseResume ✓ → BLOCKED(只能T2,因无subagent)

## DC-006 不变量测试
- Claude Code/CLI → STRICT。
- Pi/CLI → BLOCKED（缺 subagent）+ reason 含 "subagent"。
- 未知 agent → BLOCKED + reason 含 "unknown agent"。
- schema 校验拒绝缺字段/未知字段。

## DC-007 范围排除
不做真机认证（P3）；不改 owner/session 流程；不改已批准 spec；不碰游戏代码。
