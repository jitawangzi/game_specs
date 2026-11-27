# 服务端业务规则：`CrossGuildWar`（跨服宗门争霸活动）

> **功能定位与架构背景**：
> - `CrossGuildWar` 是基于已完成改造的 `CrossActivityBase` + `PlayerActivityBase`“一表双类”跨服活动底座落地的**第二套正式业务跨服活动（方案二）**，与方案一 `CrossWorldBoss` 并行验证跨服活动底座的多实体协作、宗门维聚合记账与零冲突共存能力。
> - 本活动不复用全注释历史雏形 [GuildWarActivity.java](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/module/activity/impl/global/GuildWarActivity.java)，严格遵循**零冲突预留号段**与**双邮箱零互锁红线**（Cross 活动邮箱按 `activityUid` 独立以 `guildId` 记账，全程严禁同步或阻塞调用 Cross `Guild` 邮箱）。

---

## 1. 业务需求（BR-*）

### BR-01 预留零冲突号段、一表双类注册与战区分组作用域（`scopeKey`）
1. **严格沿用预留零冲突号段（与 `CrossWorldBoss` 物理隔离）**：
   - Feature 目录：`CrossGuildWar`；
   - `ActivityTypeEnum` 新增 `CrossGuildWar(18, "CrossGuildWar", "跨服宗门争霸")`（与 `CrossWorldBoss(17)` 隔离）；
   - `Activity.xml` 新增配置 `ID="52"`（`type="18"`, `openType="0"`, `resetType="0"`, `isCross="true"`, `isMultiplayer="true"`, `isServerOnly="false"`, `levelLimit="10"`，复用多周期跨服活动 `disposableIds` 豁免）；
   - `ActivityMsg.proto`（模块 `0x11`）占用 `11000501 ~ 11000520`（首期启用 `11000501 ~ 11000512`，预留 `11000513 ~ 11000520` 扩展）；
   - `Mail.xml` 新增 `ID="45"` 作为跨服宗门争霸终榜结算邮件模板；
   - `OpType.java` 新增 `CrossGuildWar(311, "跨服宗门争霸")` 专用资源流水操作类型；
   - `ErrorMsgEnum.java` 占用 `457 ~ 460` 号段定义跨服宗门争霸专属错误码（如锁定宗门不匹配/换宗门受限、非法据点 ID、未参与或未锁定宗门不可领宗门奖等），其余通用校验复用既有精确错误码（如 `zong_men_not_exist`、`level_not_enough`、`times_limit`、`buy_over_limit`、`resource_not_enough`、`repeat_request`、`not_open`、`activity_not_found`、`request_parameter_error`、`condition_check_error`）。
2. **一表双类双桶自动注册**：
   - Cross 侧实现 `CrossGuildWarActivity extends CrossActivityBase`（标注 `@ActivityType(type = ActivityTypeEnum.CrossGuildWar)`），自动注册至 `ClassManager` 服务端桶（`serverActivityClass`）；
   - Game 侧实现 `CrossGuildWarPlayerActivity extends PlayerActivityBase`（标注 `@ActivityType(type = ActivityTypeEnum.CrossGuildWar)`），自动注册至 `ClassManager` 玩家侧桶（`playerActivityClass`）；
   - 由同一条 `ActivityConfig(ID=52)` 同时驱动 Cross 战区争霸实例与 Game 玩家个人参与实例。
3. **战区分组作用域（`scopeKey = "group_<groupId>"`）**：
   - 在不修改 `core/VirtualServerRegistry` 与 ZK 节点结构的前提下，与 `CrossWorldBoss` 共享 `ActivityScopeResolver` 战区分组能力：
     - 优先读取 `ActivityCrossGuildWar` 配置的静态分组覆盖映射（`zoneOverrides`：`serverId:groupId;...`）；
     - 未命中静态覆盖时按 `VirtualServerView.seq` 自动分桶：`groupId = (seq - 1) / groupSize + 1`（`groupSize` 可配置，默认 `4`），输出 `scopeKey = "group_" + groupId`；
     - 缺少区服视图或 `seq <= 0` 时兜底归入 `"group_1"` 并记录 `warn` 日志；
   - Cross Leader 在启动巡检、`ActivityOpenTime` 与 `VirtualServerOpen` 时按当前所有有效逻辑区服计算出**去重后的战区 `scopeKey` 集合**，为每个活跃战区唯一创建 1 个 `CrossGuildWarActivity` 实例（同战区多服宗门同场争霸，不同战区完全隔离）。

### BR-02 双邮箱零互锁架构、战区据点争夺与双维积分记账
1. **Cross 双邮箱解耦与单向透传原则**：
   - 严禁在 Cross `CrossGuildWarActivity`（`activityUid` 邮箱）内同步或阻塞调用 `Guild`（`guildId` 邮箱）/`GuildManager`/`GuildServiceInterface`，严禁 `CrossServer -> GameServer` 反向同步 RPC；
   - GameServer 在发起 `executePlayerAction` 前，直接读取本地 `player.getGuildId()`（`GuildModule`，O(1) 无 RPC），并优先从 `RedisLocalCache`（`CacheType.ZONG_MEN_SIMPLE_DATA` / `GuildHelper`）无锁读取 `SimpleGuild` 的 `guildName`、`guildIcon`、`guildServerId`（缓存缺失时兜底 `"宗门#" + guildId` / `icon=0` / `player.getServerId()`），随请求 payload 透传给 Cross；
   - Cross `CrossGuildWarActivity` 在 `activityUid` 单邮箱内按 `guildId` 独立维护宗门档案、据点进度、成员贡献与双维排行榜，100% 自治记账。
2. **据点争夺与实时霸主判定**：
   - 战区固定配置若干座可争夺据点（默认如 3 座：青龙要塞、朱雀关隘、玄武皇城，每座配 `strongholdId`、`name`、`occupyMinScore` 占领最低门槛、`bonusScore` 终场霸主加分）；
   - 活动 `START` 期间，玩家选定合法 `strongholdId` 发起出征并上报战功 `score`（双侧校验 `0 < score <= maxSingleScore`）：
     - 在 `activityUid` 邮箱内串行执行：累加玩家个人战功 `playerScore`、累加所属宗门基础战功 `baseScore`、累加所属宗门在该据点的累计分 `strongholdScore`；
     - 同步刷新所属宗门的展示元数据（`guildName`、`guildIcon`、`guildServerId`）与最近达分时间 `updateTime`；
     - **实时霸主抢夺规则**：当该宗门在此据点的累计分 `>= stronghold.occupyMinScore` 且**严格大于**当前占领宗门在此据点的积分（无人占领视为 `0`；**同分先达成者优先保留占领权**）时，实时切换该据点归属 `ownerGuildId = guildId`（记录 `ownerScore` 与 `occupyTime`），并在回包中标记 `captured = true`（若本次导致易主或首次占领）。
3. **双维排行榜与宗门内成员贡献统计**：
   - **战区宗门榜**：按宗门总分（`START` 期为 `baseScore`；`CLOSE` 期为 `baseScore + 终场占领据点 bonusScore 之和`）降序排列，同分按先达成 `updateTime` 升序、再按 `guildId` 升序；
   - **宗门内成员贡献榜**：按指定 `guildId` 聚合该宗门全部锁定参与成员，按个人 `score` 降序、同分按先达成 `updateTime` 升序、再按 `playerId` 升序分页展示。

### BR-03 宗门归属锁定、退会/换会规则与每日出征次数管理
1. **单期锁定首个参赛宗门（`lockedGuildId`）与退会/换会边界**：
   - 玩家出征与购买次数均必须当前已加入宗门（`player.getGuildId() > 0`，否则返回 `zong_men_not_exist`）；
   - 本期首次有效出征成功后，Game 与 Cross 双侧持久化锁定 `lockedGuildId = currentGuildId`（直至换期 `onCrossPeriodChanged` 清空）；
   - **中途更换宗门（`currentGuildId > 0 && lockedGuildId > 0 && currentGuildId != lockedGuildId`）**：
     - 玩家历史战功永久保留在原 `lockedGuildId` 宗门，不回扣也不迁移；
     - 禁止在新宗门继续出征或购买次数（返回专用错误码 `457`），禁止领取新宗门的宗门战功阶段奖，彻底杜绝跳槽刷多份阶段奖或赛末蹭榜一宗门奖励；
   - **中途退会或被踢（`currentGuildId == 0 && lockedGuildId > 0`）**：
     - 禁止继续出征或购买次数（返回 `zong_men_not_exist`）；
     - 保留原 `lockedGuildId` 历史参与资格：玩家仍可在 `START`/`CLOSE` 期主动领取已达标的**个人战功目标奖**与**原锁定宗门战功阶段奖**，且 `onEnd()` 仍按原锁定宗门为其发放宗门排行结算邮件（防止宗主赛末恶意踢人克扣成员奖励，且全程零查 Cross `Guild` 邮箱）。
2. **每日免费次数刷新与阶梯购买**：
   - 玩家每日拥有配置 `dailyFreeTimes` 次免费出征次数，并可每日额外购买最多 `dailyBuyLimit` 次（`buyCosts` 支持阶梯消耗）；
   - 自然日 `00:00`（`DateUtil.getDay()`）经 `NewDay` 事件重置 `dailyUsedCount = 0`、`dailyBoughtCount = 0`；
   - 全部业务入口（查询详情、出征、领奖、买次、查榜）均前置执行防卫性 `ensureDailyReset()` 与 `ensureCrossActivityBinding()`，确保“跳过查询直接写（`bypassPriorQuery`）”不会残留昨日次数或旧期绑定；
   - **失败绝不白扣**：仅当 Cross 邮箱返回有效出征记分成功时才递增 `dailyUsedCount`；前置校验失败、活动非 `START`、换会受限、非法据点或跨服不可达均不扣减次数；购买次数先校验上限、宗门资格、锁定一致性与资源余额，再经 `PlayerHelper.delResources(..., OpType.CrossGuildWar)` 扣费（隐式推送 `GoodsUpdatePush_55003501`）并递增 `dailyBoughtCount`。

### BR-04 三类奖励发放与防重领闭环
1. **个人战功目标奖（玩家主动直发）**：
   - 当玩家本期个人累计战功 `myScore >= personalMilestoneThresholds[i]` 时，可在 `START` 与 `CLOSE` 期主动领取；
   - Game 侧校验 `!claimedPersonalMilestoneIds.contains(milestoneId)` 后，单向调用 Cross 核验个人权威累计战功确实达标，通过后写入 `claimedPersonalMilestoneIds` 并经 `PlayerHelper.addResources(..., OpType.CrossGuildWar, false)` 发放，响应显式返回 `repeated RewardInfo rewards`。
2. **宗门战功阶段奖（玩家主动直发）**：
   - 当玩家已锁定 `lockedGuildId > 0`、原锁定宗门总战功（含 `CLOSE` 期已结算的据点加分）`>= guildMilestoneThresholds[i]`、且本人满足最低参与战功门槛 `myScore >= minParticipateScore`（防零贡献白嫖）时，可在 `START` 与 `CLOSE` 期主动领取；
   - Game 侧校验 `!claimedGuildMilestoneIds.contains(milestoneId)`（换会/重进绝不可重领）后，单向调用 Cross 按 `lockedGuildId` 核验宗门总战功与本人参与门槛，通过后写入 `claimedGuildMilestoneIds` 并直发奖励，响应显式返回 `repeated RewardInfo rewards`。
3. **宗门排行终榜结算奖（`CLOSE` 期 `onEnd` 异步邮件 `ID=45`）**：
   - 活动到达 `endTime` 触发 `CrossGuildWarActivity#onEnd()` 进入 `CLOSE` 期：
     1. **终场据点霸主加分**：遍历全部据点，若 `ownerGuildId > 0` 且对应宗门档案存在，将该据点 `bonusScore` 累加至该宗门 `strongholdBonusScore` 并计入终场总分 `finalTotalScore = baseScore + strongholdBonusScore`；
     2. **锁定最终宗门榜**：按 `finalTotalScore` 降序、同分按先达成 `updateTime` 升序、再按 `guildId` 升序构建并冻结 `finalGuildRankList`；
     3. **先持久化后发邮（含异常回滚守卫）**：严格检查 `if (rankSettled) return;`；先置 `rankSettled = true`、`markDirty()` 并立即调用 `CrossActivityService#flushActivityInMailbox(this)`（走 `store.saveOrThrow` 同步写库；若落库异常则立即回滚 `rankSettled = false`、记 `error` 日志并中止发邮）；
     4. **单向异步发邮（零双邮箱互锁）**：遍历 `finalGuildRankList` 匹配 `rankRanges`/`rankRewards`，直接读取活动邮箱内该宗门记录的锁定成员表，对每位满足 `member.score >= minParticipateScore` 的玩家独立 `try/catch` 调用 `MailHelper.sendMail(member.playerId, 45, goods, true)` 异步发邮（严禁 `AsyncUtils.await` 阻塞，严禁反查 Cross `Guild` 邮箱）。

### BR-05 三段周期、换期自愈与零 RPC 红点/列表集成
1. **三段生命周期**：
   - `VIEW`（预告期）：仅列表展示预告状态，拒绝详情/出征/买次/领奖/查榜（返回 `not_open`）；
   - `START`（争霸期）：全协议开放；
   - `CLOSE`（停战领奖展示期）：拒绝出征与购买次数（返回 `not_open`），保留详情查询、据点最终归属展示、终榜与宗门成员榜查询、以及未领的个人战功目标奖与宗门战功阶段奖领取；
   - `DESTROY`（彻底销毁）：Cross 侧 CAS 摘除 Redis 目录、清 `IdCache` 路由并按 `uid` 删除 `t_game_activity` 主键行，客户端列表下架。
2. **换期自愈（`onCrossPeriodChanged`）与到期清理（`onCrossActivityExpired`）**：
   - 新一期开启生成 `uid2` 时，玩家侧通过 `ensureCrossActivityBinding()` 检测到 `crossActivityUid != uid2` 并触发 `onCrossPeriodChanged(oldUid, uid2)`：自动清空上期 `lockedGuildId = 0L`、`myScore = 0L`、`myGuildTotalScore = 0L`、`myGuildRank = 0`、`claimedPersonalMilestoneIds.clear()`、`claimedGuildMilestoneIds.clear()` 及瞬态缓存，同步刷新 `state` 与新期起止时间（`dailyUsedCount`/`dailyBoughtCount` 仍按自然日独立维护）；
   - 老玩家经历旧期 `destroyTime` 清理后，依托多周期跨服活动 `disposableIds` 豁免可正常重开新一期活动；
   - 活动彻底销毁且无新期时，`onCrossActivityExpired` 清空瞬态缓存与绑定 `uid`。
3. **纯本地零 RPC 红点与列表去重**：
   - `CrossGuildWarPlayerActivity#hasRed()` 严格只读本地字段与本地缓存，**绝不发起任何跨服 RPC（既不调 CrossActivity 也不调 Cross Guild）**：
     - 满足 `levelLimit`、当前有效状态为 `START` 或 `CLOSE`；
     - 存在按本地缓存已达标但未领的个人目标奖，或（`lockedGuildId > 0 && myScore >= minParticipateScore` 时）存在已达标但未领的宗门阶段奖 -> 返回 `true`；
     - 或 `START` 期、玩家当前有宗门（`player.getGuildId() > 0`）、未触发换会锁定冲突（`lockedGuildId == 0 || lockedGuildId == player.getGuildId()`）且今日仍有剩余可用出征次数 -> 返回 `true`；
   - `ActivityHandler#list`（`11000001`）三源合并去重仅下发 1 条 `ID=52`，全链路零同步跨服 RPC。

### BR-06 客户端 Protobuf 协议与静态业务配置
1. **对外 Protobuf 协议（位于 `ActivityMsg.proto`，占用 `11000501 ~ 11000512`，预留 `11000513 ~ 11000520`，严格禁止裸 `map`）**：
   - `11000501 / 11000502`：查询跨服宗门争霸详情（战区键、活动状态与倒计时、全部据点归属与分值、本宗门/锁定宗门概要与排名、个人战功/锁定宗门 ID/今日已用与已购与剩余次数、个人与宗门已解锁及已领里程碑列表）；
   - `11000503 / 11000504`：发起据点出征（入参 `activityId`, `strongholdId`, `score`；回包有效战功、个人最新战功、锁定宗门 ID 与宗门最新总分/排名、据点最新积分/霸主宗门/是否本次占领易主、最新已用与剩余次数、最新已解锁里程碑）；
   - `11000505 / 11000506`：领取阶段奖励（入参 `activityId`, `rewardType` [1=个人战功目标奖, 2=宗门战功阶段奖], `milestoneId`；回包显式 `repeated RewardInfo rewards` 与最新已领集合）；
   - `11000507 / 11000508`：购买今日额外出征次数（回包更新后已购次数与剩余可用次数，扣费走通用推送）；
   - `11000509 / 11000510`：分页查询本战区宗门排行榜（`page >= 1`, `1 <= pageSize <= 100`，回包宗门排名列表含据点占领数/加分明细与本宗门条目）；
   - `11000511 / 11000512`：分页查询指定宗门（传 `0` 默认查本锁定宗门或当前宗门）成员战功贡献榜（`page >= 1`, `1 <= pageSize <= 100`，回包成员贡献列表与本人条目）。
2. **静态业务配置（`ActivityCrossGuildWar`）**：
   - 独立静态表 `ActivityCrossGuildWar`（`ID="52"`，含 `generate_excel.py` 源定义、XML 与标准生成类脚手架），承载：`warName`、`groupSize`、`zoneOverrides`、`dailyFreeTimes`、`dailyBuyLimit`、`buyCosts`、`maxSingleScore`、`minParticipateScore`、据点配置（`strongholdIds`、`strongholdNames`、`strongholdOccupyMinScores`、`strongholdBonusScores`）、个人目标里程碑（`personalMilestoneThresholds`、`personalMilestoneRewards`）、宗门阶段里程碑（`guildMilestoneThresholds`、`guildMilestoneRewards`）、宗门排行分段奖励（`rankRanges`、`rankRewards`）及结算邮件 ID（默认 `45`）；
   - 启动期与热重载阶段执行全量结构、数值范围、数组长度对齐、连续无重叠分段、奖励资源存在性及邮件模板存在性强校验。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 并发据点争夺与同分保权原子性**：
  - 同战区多服多宗门成员并发攻打同一据点时，在 `activityUid` 邮箱内严格串行执行：个人战功、宗门基础分与据点累计分精确守恒无丢分；同分时先达成宗门保留霸主权，严格超越才易主；任何失败路径绝不白扣出征次数。
- **EX-02 无宗门、换宗门、非法据点与越界战功防作弊拦截**：
  - 无宗门出征/买次返回 `zong_men_not_exist`；已锁定宗门后更换至新宗门出征/买次返回专用错误码（`457`）；非法 `strongholdId` 返回专用错误码（`458`）；`score <= 0` 或 `score > maxSingleScore` 返回 `request_parameter_error`；未参与/未锁宗门领取宗门阶段奖返回专用错误码（`459`）；上述拦截均不扣次数、不扣货币。
- **EX-03 Cross 双邮箱零互锁与缓存降级兜底**：
  - Cross `CrossGuildWarActivity` 邮箱内严禁访问 Cross `Guild` 邮箱或同步 RPC 回调 Game；Game 侧从 `RedisLocalCache` 读取 `SimpleGuild` 失败或返回 `null` 时，自动降级为 `"宗门#" + guildId` / `icon = 0` / `player.getServerId()` 继续执行，绝不因展示缓存缺失阻断出征。
- **EX-04 路由迁移单次重试与换期写操作防错打**：
  - 调用 Cross 遭遇 `CrossActivityRouteMissingException` 或远端 `activity_not_found` 时，Game 侧调用既有 `handleCrossRouteFailure(e)` 驱逐本地 L1 缓存并复查目录：仅同 `uid` 迁移时单次重试；若已换期生成 `newUid`，仅只读查询（详情/宗门榜/成员榜）切新期重查，写/领奖请求直接报错提示刷新周期，绝不将旧期出征/领奖错打到新期，全程绝不降级 `CallType.LoadBalancer`。
- **EX-05 Cross 重启恢复、跨过 `endTime` 补结算与 `rankSettled` 落盘回滚守卫**：
  - Cross 优雅停服或宕机重启经 `CrossActivityDataLoader` 恢复后，据点归属与分值、宗门档案、成员贡献与锁定关系、终榜快照必须 100% 保留；停服跨过 `endTime` 重载自动补结算；`onEnd()` 置 `rankSettled = true` 经 `saveOrThrow` 落库失败时立即回滚 `rankSettled = false` 并中止发邮，落库成功后重复 `end()` 或重启绝不重发 `Mail 45`。
- **EX-06 多战区隔离、新服动态归组与既有系统零回归（`IDENTICAL_TO_LEGACY`）**：
  - 不同战区（如 `group_1` 与 `group_2`）的活动实例、据点归属、宗门榜与 Redis 目录完全隔离；`VirtualServerOpen` 新服自动按 `scopeKey` 归入已有战区或新开战区；既有 `Guild`（`0x40`）业务、`CrossWorldBoss` 预留号段、`ServerOpenRank(11)`、`DaShengLeiTai(15)` 及全部纯玩家活动零回归。

---

## 3. 验收标准（AC-*）

- **AC-01 编译、协议生成与零回归基线**：
  - 执行 `protocol.bat` 后全工程 `compile` 与 `test-compile` 零错误通过；
  - 既有跨服底座及核心回归基线（`CrossActivityAndDualBindingTest`、`FirstChargeCalibrationTest`、`PaymentFailureResponseTest`、`PaymentDeliveryLifecycleTest`、`PlayerModuleResetTest` 等）全部零回归通过。
- **AC-02 战区分组隔离、双桶注册与零 RPC 列表/红点验证**：
  - 验证 `ClassManager` 双桶注册 `type=18`、`CrossGuildWarConfigValidator` 正/负向配置强校验；
  - 验证至少 2 个不同战区（`group_1` 含 2 服、`group_2` 含 1 服）并存隔离、`VirtualServerOpen` 归并/新开及缺 `seq` 兜底 `group_1`；验证 `ActivityListRequest` 去重下发 1 条 `ID=52` 且 `hasRed()` 全链路零跨服 RPC。
- **AC-03 多宗门并发争霸、据点易主与防作弊拦截验证**：
  - 多线程多宗门并发攻打同一据点，验证总战功与据点积分精确守恒、达门槛首次占领、同分先达成保权、严格超越易主；
  - 验证无宗门、换宗门（`457`）、非法据点（`458`）、越界/非正战功、低等级、`VIEW`/`CLOSE` 出征均被拒绝且不扣减次数。
- **AC-04 `bypassPriorQuery`、三类奖励防重与退会保权验证**：
  - 跳过详情直接发起出征/买次/领奖，验证防卫性跨天重置与自动跨服绑定生效；
  - 验证阶梯买次扣费与超上限拦截；验证个人战功目标奖与宗门战功阶段奖的门槛校验、直发与防重领；
  - 验证锁定宗门后退会/被踢仍可领原锁定宗门已达标阶段奖且在 `onEnd()` 收到 `Mail 45`，而换会不可在新宗门重打或重领；
  - 验证 `onEnd()` 正确叠加据点霸主 `bonusScore`、锁榜、先 `saveOrThrow` 落库 `rankSettled=true` 后异步发 `Mail 45`（且落库失败回滚不发邮、成功后重启/重复 `end()` 不重发）。
- **AC-05 停服保存、冷重载、迁移重试与换期解绑验证**：
  - 验证 Cross `saveAll(true)` + `JsonUtil` 恢复与 Game `CborSnappyUtil` 玩家冷重载后状态 100% 完整；
  - 验证同 `uid` 节点迁移驱逐 `IdCache` 单次重试成功；验证销毁换期 `uid2` 后老玩家自动触发 `onCrossPeriodChanged` 解绑 `lockedGuildId`、清空上期战功与领奖记录并可重开参与新期。
- **AC-06 Live 双进程集群验收方案完备**：
  - 设计中包含接入项目既有 `ModuleAcceptanceEngine` / Live `GameServer + CrossServer` 双进程集群验收套件（`CrossGuildWarModuleAcceptanceSuite`，含非生产沙盒隔离战区 `group_9998` 零污染线上战区）的完整蓝图，供后续实现 AI 直接落地并跑通集群联调。
