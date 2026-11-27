# ActivitySystem Brainstorm 草稿与交接摘要

- **Feature**: `ActivitySystem`
- **TaskId**: `cross-activity-and-dual-binding`
- **Tier**: `T3`（人工明确指定，跨 Agent 接管须保留 T3）
- **Work Kind**: `LEGACY_EXTENSION`

## 已确认决策（`1A 2B 3A`）
1. **1A（作用域与零协议/DDL 改动）**：不改 `protocol/` 与 `t_game_activity` 表结构；内置 `ActivityScopeResolver` 支持 `OPENTYPE_DATE -> "all"`、`OPENTYPE_SERVER_OPEN_DAY -> serverId`，复用 `t_game_activity.server_id` 存 `scopeKey`，预留战区分组扩展点。
2. **2B（一表双类彻底并轨）**：`ClassManager` 拆分为 `playerActivityClass` / `serverActivityClass` 双注册表；`ServerOpenRankPlayerActivity` 改绑 `ActivityTypeEnum.ServerOpenRank(11)` 与 `ServerOpenRankActivity` 共用单配置；不再兼容 `ServerOpenRankPlayer(12)`（老配表告警跳过，老存档 `ID=42` 在 `ActivityModule#initFromDbAfter` 剔除隔离）。
3. **3A（无状态 Game + 分布式 Cross 底座 + 零外部依赖 JUnit 验证）**：
   - `GameGlobalActivityManager` 彻底去 `t_game_activity` 读写，修复 `GlobalActivityManager#delete` 误传 `configId` 的 Bug，补齐到期/跨天推进；
   - `CrossActivityService` + `CrossGlobalActivityManager`（主容器与定时器均以 `activityUid` 为键）+ `CrossActivityBase` + `CrossActivityDirectory`（`StringCodec.INSTANCE` + `delete_if_match.lua` CAS）+ `IdCache(CROSS_ACTIVITY)` + `ServerHelper#getCrossActivityProxy`（严格点对点、禁降级 `LoadBalancer`）+ `CrossActivityDataLoader` + `CrossServer` 启停序修复 + `ServerContext` 选主回调 + `PlayerActivityBase#crossActivityUid` 绑定/迁移失效缓存/防卫绑定；
   - 通过 6 个轻量 SPI 接口在 `game` 模块 JUnit 零外部依赖完成端到端契约验收。

## 已完成门禁与产物（可直接复用，无需重做）
- `01_server_rules.md`：**已人工批准**（`gate=requirement status=APPROVED`）
- `06_design_contract.md`：**已通过 `design-reviewer` 2 轮闭环审查并人工批准**（`gate=design status=APPROVED`，SHA-256=`ddebf22922050aecd434b5cd338cd2aca472a22b2d2180c8891ae12935514a82`）
- `04_change_impact.json`：已通过 JSON Schema 校验（含全部 14 个 `ActivityTypeEnum` + 2 类 Cross 变体、8 切面、`legacyPaths`、`invariants` 与 10 条 `requiredRegressionCases`；实现完成后须按实际 `Task Changes` 刷新 `changedFiles`/`changeSetDigest` 并执行 `Task ReviewImpact`）
- `07_design_review.md`：第 2 轮独立审查报告，状态 `PASS_WITH_WARNINGS`（0 BLOCKER / 0 MAJOR；含 1 条 MINOR 实现提醒：`ServerContext` 实际方法名为 `startLeaderTask()`，实现时直接在该方法挂 `leaderStateListeners`；以及 2 条 INFO：`CrossActivityServiceImpl` `@Bean` 建议标 `@Primary` 消解 Spring 歧义、对 `< 900_000_000_000L` 真实 `GenericDistributedIDManager` 补充本地缓存失效测试）。

## 接管后下一步（严守 T3 `LEGACY_EXTENSION` 顺序）
1. 执行 `Task -Operation Resume -Feature ActivitySystem -TaskId cross-activity-and-dual-binding -Agent <工具> -NativeSessionId <会话ID>`（继承 T3 档位，核对已有批准均有效并直接复用）。
2. 调用 `superpowers:writing-plans` 编写实现计划（合理划分 Task，注意 `LEGACY_EXTENSION` 强制要求：**先单独做 Task 1 编写并跑绿代表性旧行为表征测试 `CHARACTERIZATION`（覆盖冷重载与 `bypassPriorQuery`），锁定当前基线后再改生产代码**）。
3. 按 `quality-assurance(PLAN)` 规划覆盖范围并登记 `Task SetCaseScope`（须覆盖 `04` 全部 10 条 `requiredRegressionCases`）。
4. 按 `superpowers:subagent-driven-development` 逐 Task 执行：`implementation-engine` 实现 + 编译证据（`exitCode=0`）→ `implementation-auditor` + `logic-auditor` 双审 → 通过后推进下一 Task。
5. 实现完成后产出/更新 `05_test_plan.md` 与 `SyncCoverage` 生成 `05_test_coverage.json` → `ValidateTestCoverage` → 按实际 `Task Changes` 同步 `04_change_impact.json` 并运行 `Task ReviewImpact` → `superpowers:requesting-code-review`（带协议追踪表）→ `superpowers:verification-before-completion`（`Task Run` 留证）→ `Task Complete`。
