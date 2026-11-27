# CrossWorldBoss Brainstorming 共识草稿

## 任务元信息
- Feature: `CrossWorldBoss`
- TaskId: `cross-world-boss-activity`
- Tier: `T3`（用户显式指定）
- 阶段目标：完成 `01_server_rules.md` + `06_design_contract.md`（及适用 `04_change_impact.json`、`07_design_review.md`）两道人工门禁确认后暂停，交由后续 AI 实现。

## 第 1 轮已确认决策（用户回复：`1A 2A 3B`）
1. **1A（完整服务端闭环含 `protocol` 扩展）**：
   - `ActivityTypeEnum` 新增 `CrossWorldBoss(17)`（预留 `18` 给方案二 `CrossGuildWar`）；
   - `Activity.xml` 新增试点配置 `ID=51`（预留 `ID=52` 给方案二）；
   - `ActivityMsg.proto` 在 `11000401~11000420` 段定义查询/挑战/领奖协议（预留 `11000501~11000520` 给方案二）；
   - 配套业务静态配置结构与 Live 集群验收方案。
2. **2A（轻量数值共斗模型）**：
   - Game 侧校验并消耗每日免费/购买挑战次数（含伤害上限防作弊校验），单向 RPC 调 Cross 扣减战区 Boss 血量并累计个人伤害；
   - 三类奖励：战区血量阶段里程碑奖、唯一“最后一击”击杀奖、`CLOSE` 期个人伤害榜结算奖。
3. **3B（按战区/分组拆分 `scopeKey`）**：
   - 扩展 `ActivityScopeResolver` 按服务器战区分组拆分 `scopeKey`（`group_<id>`），每个战区独立一个 Boss 实例。

## 第 2 轮已确认决策（用户回复：`1A 2A 3A`）
1. **1A（战区分组规则：`VirtualServerView.seq` 自动分桶 + 可选静态覆盖）**：
   - 默认按 `groupId = (seq - 1) / groupSize + 1` 自动映射 `scopeKey = "group_" + groupId`（测试/缺失 `seq` 时兜底 `"group_1"`），并支持通过静态映射配置覆盖指定 `serverId -> groupId`；零改 `core/VirtualServerRegistry` 与 ZK 结构，新服开服（`VirtualServerOpen`）自动归组。
2. **2A（三类奖励闭环：里程碑/击杀玩家侧直发 + 排行奖 `onEnd` 异步邮件）**：
   - 阶段里程碑奖：玩家在 `START`/`CLOSE` 期主动领，Game 侧 `PlayerHelper.addResources` 发奖并记个人已领集合；
   - 最后一击击杀奖：击杀当次 RPC 返回 `isKillShot=true` 由 Game 当场发奖；若极端掉线未领，Cross 持久化 `killerPlayerId` + `killRewardClaimed`，支持玩家在 `START`/`CLOSE` 期补领；
   - 个人伤害榜结算奖：进入 `CLOSE` 期时 Cross 锁定最终排名并通过 `MailHelper.sendMail` 异步发放（不阻塞 `await`，遵守 `EX-04`），并持久化 `rankSettled=true` 防重启重发；邮件模板 ID 使用 `44`（预留 `45` 给方案二）。
3. **3A（单 Boss 击杀封盘）**：
   - Boss 血量归 0 后标记 `killed=true`、锁定唯一 `killerPlayerId`，拒绝后续攻打（不扣玩家次数，返回明确错误码），解锁全部血量里程碑供玩家领取，待 `endTime` 进入 `CLOSE` 期统一结算个人伤害榜（保持里程碑/击杀补领可领至 `destroyTime`）。

## 设计定稿与交接说明（供接管 AI 直接进入实现）
- **门禁状态**：`requirement`（`01_server_rules.md`）与 `design`（`06_design_contract.md`，SHA-256: `d1856026a148671e1c4b89c757e710dc53f91319847ed437416b30505bbb77d8`）均已人工确认并锁定 `APPROVED`；`07_design_review.md` 第 2 轮结论为 `PASS_WITH_WARNINGS`（0 BLOCKER / 0 MAJOR）；`04_change_impact.json` 已齐全；**生产代码尚未修改（干净基线）**。
- **接管顺序**：
  1. `Task -Operation Resume -Feature CrossWorldBoss -TaskId cross-world-boss-activity`（自动继承 T3 档位，无需重做 01/06/04/07）；
  2. 进入 `quality-assurance(PLAN)` → `test-plan-auditor`（产出 `05_test_plan.md` 与 `SyncCoverage` 生成 `05_test_coverage.json`，并通过 `SetCaseScope` 登记必测用例）；
  3. 进入 `superpowers:writing-plans` → `superpowers:subagent-driven-development`（先跑绿既有旧行为表征回归，再分 Task 实现、每 Task 先编过再过 `implementation-auditor` + `logic-auditor` 双审）；
  4. 按 `TW-01~TW-06` 用 `Task Run` 留证全量编译、`CrossWorldBossActivityTest` 及全部 TW-06 既有回归（并落地 `CrossWorldBossModuleAcceptanceSuite`）；
  5. 跑 `ValidateTestCoverage`、`Task ReviewImpact`、`requesting-code-review`、`Task Complete`。
- **第 2 轮 `07_design_review.md` 给实现者的 4 条贴心提示（非阻断，建议一并做好）**：
  1. `CrossWorldBossActivity#afterLoadFromDb()` 中若检测到 `state == ActivityState.CLOSE_VALUE && !rankSettled`，记录 `warn` 并在合适时机补触发结算，增强极端 DB 抖动重启自愈；
  2. `CrossWorldBossConfigValidator#isValidRewardId(int itemId)` 覆盖 `GoodsTypeEnum` 下的全资源表（含 `Asset`、`ItemManager`、`HeadBox`、`Pet`、`Title` 等），勿仅依赖 `@Deprecated ItemHelper.checkConfig`；
  3. `CrossWorldBossModuleAcceptanceSuite#ensureSandboxCrossBoss` 暂切沙盒区服请使用 `player.getData().setServerId("sandbox_cwb")`（`Player` 无 `setServerId`）；
  4. `ActivityCrossWorldBossConfig` 严格保持 17 个原始表字段（遵循已批 `[AUDIT-EXEMPT]`），严禁塞入衍生业务字段；修改 `ActivityMsg.proto` 后务必执行 `protocol.bat` 生成 `ActivityMsg.java`/`PbProtocol.java` 与 `ActivityHandler` 桩体。
