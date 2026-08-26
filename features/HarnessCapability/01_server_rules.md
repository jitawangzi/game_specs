# HarnessCapability 需求规则

## 目标
建立 per-harness 能力探测与准入判定机制：逐 runtime 探测其 Skill 发现、subagent、阻断 hook、OS、workspace、暂停恢复、证据能力，只有关键能力全满足才标记 STRICT（可跑 T3 完整流程）；未知或缺失能力默认 BLOCKED（不允许静默降级跑 T3）。

## 背景
当前"Pi 先跑 T2、扩展认证前不跑 T3""Cursor/Antigravity 适配后候选 STRICT"等只是文档约束，无可执行判定。换工具时无法自动判断"这个工具能跑 T3 还是只能 T2"，靠人记忆，易出错。P1 把它变成可探测、可判定的能力准入。

## 需求（BR）
- BR-1：定义 `harness-capability.schema.json`，声明每个 harness 的能力项：skillDiscovery、subagent、blockingHook、os、workspace、pauseResume、evidence（session 隔离 + 审查证据）。
- BR-2：实现 `harness-capability.ps1`，逐 runtime 探测上述能力，输出 capability 记录（per-agent + per-runtime：CLI/App/SDK/Cloud 分别）。
- BR-3：准入判定：关键能力（skillDiscovery + blockingHook + sessionPauseResume + evidence）全满足 → STRICT；任一缺失/未知 → BLOCKED。STRICT 可跑 T3；BLOCKED 只能 T2（设计+人工实现，不跑自动 T3 实现+审查）。
- BR-4：未知能力默认 BLOCKED（不静默降级；明确输出缺口与允许层级 T2）。
- BR-5：输出 `distribution/harness-capability.json`（可分发准入清单），绑定 harness 版本 + 探测时间 + 各能力证据。
- BR-6：不修改已批准 spec；不碰游戏代码。能力探测不依赖真机（可基于工具文档/配置静态判定 + 可选真机补充）。
- BR-7：与 P3 真机认证衔接：capability 是"声明能力"，P3 是"验证能力真的能跑"。capability BLOCKED 的 harness 不进入 P3 认证。

## 验收（AC）
- AC-1：schema 合法，capability 记录含 5 端（CLAUDE_CODE/COPILOT/ANTIGRAVITY/CURSOR/PI）+ 各 runtime。
- AC-2：判定器对 Claude Code（有 subagent+阻断hook+session）→ STRICT；对 Pi（核心无 subagent）→ BLOCKED（只能 T2）。
- AC-3：未知 runtime/能力 → BLOCKED + 明确缺口输出。
- AC-4：测试覆盖判定逻辑（STRICT/BLOCKED 各场景）。
