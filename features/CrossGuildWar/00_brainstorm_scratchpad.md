# CrossGuildWar Brainstorming 共识草稿

## 任务元信息
- Feature: `CrossGuildWar`
- TaskId: `cross-guild-war-activity`
- Tier: `T3`（用户显式指定）
- 阶段目标：完成 `01_server_rules.md`（Gate 1 批准）+ `06_design_contract.md` & `04_change_impact.json` & `07_design_review.md`（Gate 2 批准）后执行 `Task Suspend` 挂起，交由后续 AI 实现（本次不做业务代码落地）。

## 硬约束与预留零冲突号段
- Feature 目录：`CrossGuildWar`
- `ActivityTypeEnum`：`18`（`CrossGuildWar`）
- `Activity.xml`：`ID="52"`（`type="18"`, `isCross="true"`, `isMultiplayer="true"`）
- `ActivityMsg.proto`（模块 `0x11`）：`11000501 ~ 11000520`
- `Mail.xml`：`ID="45"`
- `OpType.java`：`311`
- `ErrorMsgEnum.java`：`457 ~ 460`
- 并发与邮箱红线：规避 CrossServer 上 `CrossActivity`（按 `activityUid`）与 `Guild`（按 `guildId`）双邮箱同步互锁/阻塞调用；优先由 GameServer 透传 `guildId`（及 Redis `SimpleGuild` 缓存元信息），在活动邮箱内按 `guildId` 独立记账。

## 源码考古要点（写设计前已核实）
1. **GameServer 公会归属读取**：`player.getGuildId()`（`GuildModule#getGuildId()`，基于 `GuildJoin` 独立表 + `player.getData().getUnionId()`）可直接 O(1) 读取 `long guildId`（无宗门为 `0`），无需跨服 RPC。
2. **宗门基础展示信息无锁缓存**：`GuildHelper#getSimpleGuildAsync(long)` 读取 `RedisLocalCache` 中的 `CacheType.ZONG_MEN_SIMPLE_DATA`（`SimpleGuild` 含 `id/name/icon/lv/serverId/num`），无需进入 Cross `Guild` 邮箱；缓存缺失时可安全兜底（如 `"宗门#" + guildId`）。
3. **跨服底座现状**：`CrossWorldBoss/cross-world-boss-activity` 当前处于 `[PAUSED]`（仅完成设计定稿，业务代码尚未合入主树）；`ActivityTypeEnum` 当前最大 `16`、`Activity.xml` 最大 `1600`、`Mail.xml` 最大 `43`、`DefaultActivityScopeResolver` 仅含 `OPENTYPE_DATE -> "all"` 与 `OPENTYPE_SERVER_OPEN_DAY -> serverId`。因此 `CrossGuildWar` 需与 `CrossWorldBoss` 保持底座共享扩展点（战区 `group_<id>`、`saveOrThrow`、`flushActivityInMailbox`、`disposableIds` 豁免）口径完全一致，确保两套方案无论先后落地均可无冲突合并。
4. **遗留雏形**：`GuildWarActivity.java` 全文件被注释（`@ActivityType(type = ActivityTypeEnum.Test)` 继承旧 `MultiPlayerActivityBase`），不复用其注释残骸，按新跨服活动底座“一表双类”（Cross `CrossGuildWarActivity extends CrossActivityBase` + Game `CrossGuildWarPlayerActivity extends PlayerActivityBase`）落地。

## 第 1 轮已确认决策（用户回复：`1A 2A 3A`）
1. **1A（战区据点争夺 + 宗门/个人双维积分争霸）**：
   - 同战区多宗门共同争夺若干固定配置据点；玩家消耗每日免费/可购出征次数攻打指定据点并上报战功，同步累加个人战功、所属宗门总战功与宗门在该据点的占领进度；
   - 全程严格 `Game -> Cross` 单向 RPC，无实时 PVP 匹配房间，在 `activityUid` 邮箱内按 `guildId` 独立记账（含宗门榜 + 宗门内成员贡献榜），零调用 Cross `Guild` 邮箱。
2. **2A（战区分组 `group_<id>` + 固定时间戳三段周期）**：
   - 与 `CrossWorldBoss` 共用 `ActivityScopeResolver` 战区分组策略（`VirtualServerView.seq` 自动分桶 + 静态覆盖，缺省兜底 `group_1`），零改 `core/VirtualServerRegistry` 与 ZK；
   - `Activity.xml` 配置 `ID=52, type=18, openType=0, resetType=0, isCross=true, isMultiplayer=true`，采用明确时间戳三段周期（`VIEW`/`START`/`CLOSE`）并复用多周期 `disposableIds` 豁免。
3. **3A（单期锁定首个参赛宗门 `lockedGuildId` + 贡献留原宗门）**：
   - 必须有宗门（`player.getGuildId() > 0`）才能出征；首次有效出征时 Game/Cross 双侧锁定 `lockedGuildId = currentGuildId`（换期 `onCrossPeriodChanged` 清空）；
   - 中途退会禁出征，更换至新宗门后历史战功留原宗门且禁止在新宗门重复出征或重复领取宗门阶段奖（返回 `457~460` 专用错误码）；
   - `onEnd()` 直接遍历活动邮箱内各宗门已记录的达标参与成员列表异步发邮（`Mail ID=45`），100% 规避双邮箱互锁。

## 第 2 轮已确认决策（用户回复：`全按照推荐来` → `1A 2A 3A`）
1. **1A（实时最高分占领 + 终场据点霸主加分）**：
   - 配置固定数量据点（默认 3 座，含 `strongholdId`、`occupyMinScore`、`bonusScore`）；
   - 玩家攻打指定据点累加宗门据点分与宗门基础总分；宗门据点分 `>= occupyMinScore` 且严格大于当前占领宗门（同分先达成者保权）时实时夺取归属权；
   - `onEnd()` 结算时当前占领宗门自动获得对应据点 `bonusScore` 并入终场宗门总分，随后锁定宗门终榜并结算邮件。
2. **2A（三类奖励体系：个人目标直发 + 宗门阶段直发 + 宗门终榜 `onEnd` 异步邮件 `ID=45`）**：
   - 个人战功目标奖：个人累计战功达档后 `START`/`CLOSE` 期主动直发，个人已领集合防重；
   - 宗门战功阶段奖：锁定宗门总战功达档且本人 `myScore >= minParticipateScore` 时 `START`/`CLOSE` 期主动直发，个人已领集合防重；
   - 宗门排行终榜奖：`onEnd()` 锁榜后先 `rankSettled = true` + `flushActivityInMailbox`（`saveOrThrow`），再向各上榜宗门中满足 `score >= minParticipateScore` 的锁定参与成员异步发邮（`Mail ID=45`，禁 `await` 阻塞、禁查 Cross `Guild` 邮箱）。
3. **3A（每日免费 + 阶梯购次 + 战功上限校验 + 退会/被踢保留原锁定宗门领奖权）**：
   - 自然日 `00:00`（`DateUtil.getDay()`）防卫性重置 `dailyUsedCount`/`dailyBoughtCount`；仅 Cross 有效记分返回后才递增 `dailyUsedCount`（失败绝不白扣）；
   - 双侧校验 `0 < score <= maxSingleScore`；
   - 已锁定 `lockedGuildId` 后退会/被踢：禁止继续出征或买次，但保留原 `lockedGuildId` 资格，仍可主动领个人目标奖与原锁定宗门阶段奖，且 `onEnd()` 仍发原宗门排行邮件（防赛末恶意踢人克扣奖励）。

## 设计定稿与交接说明（供接管 AI 直接进入实现）
- **门禁状态**：`requirement`（`01_server_rules.md`，SHA-256: `f34f98dc25b2957bb792c61cb078395674d8804f98c27c8177a82a6960be5c1c`）与 `design`（`06_design_contract.md`，SHA-256: `9124e3a0fa90c9a582c6ac979740ab5bd3430f097df8351be32fce96532004ee`）均已人工确认并锁定 `APPROVED`；`07_design_review.md` 第 2 轮独立审查结论为 `PASS_WITH_WARNINGS`（0 BLOCKER / 0 MAJOR / 1 MINOR / 1 INFO）；`04_change_impact.json` 已齐全；**本任务未修改任何业务/生产代码**。
- **接管顺序**：
  1. `Task -Operation Resume -Feature CrossGuildWar -TaskId cross-guild-war-activity`（自动继承 T3 档位，直接复用已批准的 `01`/`06`/`04`/`07` 产物，无需重做需求与设计）；
  2. 进入 `quality-assurance(PLAN)` → `test-plan-auditor`（产出 `05_test_plan.md` 与 `SyncCoverage` 生成 `05_test_coverage.json`，并通过 `SetCaseScope` 登记必测用例 `TC-CGW-*`）；
  3. 进入 `superpowers:writing-plans` → `superpowers:subagent-driven-development`（先跑绿既有旧行为表征回归，再按 Task 实现、每 Task 先编过再过 `implementation-auditor` + `logic-auditor` 双审；注意与方案一 `CrossWorldBoss` 共享底座点按幂等无冲突方式合并，保留已存在的 `CrossWorldBoss(17)` 载体）；
  4. 按 `TW-01~TW-06` 用 `Task Run` 留证全量编译、`CrossGuildWarActivityTest` 及全部 TW-06 既有回归（并落地 `CrossGuildWarModuleAcceptanceSuite`，`MODULE_ID=0x1152`，沙盒 `sandbox_cgw -> group_9998`）；
  5. 跑 `ValidateTestCoverage`、`Task ReviewImpact`、`requesting-code-review`、`verification-before-completion`、`Task Complete`。

## 给后续实现 AI 的 2 条贴心提示（源自第 2 轮 `07_design_review.md` 非阻断建议）
1. `CrossGuildWarModuleAcceptanceSuite#ensureSandboxCrossGuildWar` 清理失效路由时（仅当 `uid > 0`），按宿主真实签名调用实例方法 + 删除 Redis 键：
   - `RedisCrossActivityDirectory.getInstance().removeIfMatch(52, "group_9998", uid);`
   - `var idManager = IdCache.getManager(DistributedObjectType.CROSS_ACTIVITY); if (idManager != null) { idManager.clearServerId(uid); idManager.invalidateServerId(uid); }`
   - `if (RedisUtil.getRedis() != null) { RedisUtil.delete(IdCache.generateRedisKey(DistributedObjectType.CROSS_ACTIVITY, uid)); }`
2. `CrossGuildWarActivity` 中 `rankSettled` 与 `nextSettleRetryTime` 建议加 `volatile` 以保证 `periodicDirtySave()` 调度线程无锁预检可见性；且 `periodicDirtySave()` 邮箱内若 `compensateEndSettlement()` 失败保持 `CLOSE_VALUE && !isRankSettled()` 时跳过紧随的普通 `saveActivityToDb`，避免同周期重复 DB 报错日志。
