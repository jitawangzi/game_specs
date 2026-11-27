# 服务端业务规则：`CrossWorldBoss`（跨服世界 Boss 战区共斗活动）

> **功能定位与架构背景**：
> - `CrossWorldBoss` 是基于已完成改造的 `CrossActivityBase` + `PlayerActivityBase` 一表双类跨服活动底座落地的**首个正式业务跨服活动**，与既有单服副本 [WorldBossBattle](file:///d:/work-all/game/server/game/src/main/java/cn/game/games/net/game/module/battle/WorldBossBattle.java)（协议 `13000301~13000304`）完全解耦、互不影响。
> - 本功能同时为后续并行开发的方案二（`CrossGuildWar` 跨服宗门争霸）预留独立的枚举、活动配置、邮件与协议号段，确保两个跨服活动在运行时和并行开发期均零冲突。

---

## 1. 业务需求（BR-*）

### BR-01 号段预留、一表双类注册与战区分组作用域（`scopeKey`）
1. **号段分配与并行隔离**：
   - `ActivityTypeEnum` 新增 `CrossWorldBoss(17)`（预留 `18` 给 `CrossGuildWar`）；
   - `Activity.xml` 新增跨服试点配置 `ID=51`（`type=17, isCross=true, isMultiplayer=true, openType=0`，预留 `ID=52` 给 `CrossGuildWar`）；
   - `ActivityMsg.proto`（模块 `0x11`）分配 `11000401~11000420` 给 `CrossWorldBoss`（预留 `11000501~11000520` 给 `CrossGuildWar`）；
   - `Mail.xml` 分配 `ID=44` 作为跨服世界 Boss 伤害榜结算邮件模板（预留 `ID=45` 给 `CrossGuildWar`）；
   - `OpType` 新增 `CrossWorldBoss` 专用资源流水操作类型，避免与单服 `OpType.WorldBoss` 混淆。
2. **一表双类双桶自动注册**：
   - Cross 侧实现 `CrossWorldBossActivity extends CrossActivityBase`（标注 `@ActivityType(type = ActivityTypeEnum.CrossWorldBoss)`），自动注册至 `ClassManager` 服务端桶；
   - Game 侧实现 `CrossWorldBossPlayerActivity extends PlayerActivityBase`（标注 `@ActivityType(type = ActivityTypeEnum.CrossWorldBoss)`），自动注册至 `ClassManager` 玩家侧桶；
   - 由同一条 `ActivityConfig(ID=51)` 同时驱动 Cross 战区活动实例与 Game 玩家个人参与实例。
3. **战区分组解析（`scopeKey = "group_<groupId>"`）**：
   - 在不修改 `core/VirtualServerRegistry` 与 ZK 数据结构的前提下，扩展 `ActivityScopeResolver` 支持战区分组作用域：
     - 对 `CrossWorldBoss`（及未来声明按战区分组的跨服活动），优先读取静态服务器分组覆盖映射（`serverId -> groupId`）；
     - 未命中静态覆盖时，按 `VirtualServerView.seq` 自动分桶：`groupId = (seq - 1) / groupSize + 1`（`groupSize` 可配置，默认如 `4`），输出 `scopeKey = "group_" + groupId`；
     - 若测试环境或未知服缺少 `VirtualServerView`（或 `seq <= 0`），兜底归入 `"group_1"` 并记录 warn 日志。
   - Cross Leader 在启动巡检、`ActivityOpenTime` 与 `VirtualServerOpen` 时，按当前所有有效逻辑区服计算出**去重后的战区 `scopeKey` 集合**，为每个活跃战区唯一创建 1 个 `CrossWorldBossActivity` 实例（同战区多个区服共享同一 `activityUid`，不同战区完全隔离）。

### BR-02 战区 Boss 核心状态与攻打扣血规则（轻量数值共斗）
1. **Cross 侧权威共享状态（`CrossWorldBossActivity`）**：
   - 持久化维护：Boss 最大血量 `maxHp`、当前血量 `currentHp`、总受伤害 `totalDamage`、是否已击杀 `killed`、唯一击杀者信息（`killerPlayerId`、`killerName`、`killerServerId`、`killTime`）、最后一击奖励是否已发放/领取标记 `killRewardClaimed`、已解锁的全服/战区里程碑 ID 集合 `unlockedMilestoneIds`、个人伤害聚合表（`playerId -> DamageRecord(damage, name, serverId, updateTime)`）、最终排行锁定快照 `finalRankList` 与 `rankSettled` 幂等标志。
2. **Game 侧玩家状态（`CrossWorldBossPlayerActivity`）**：
   - 继承 `PlayerActivityBase#crossActivityUid`（持久化绑定当前战区 Boss 实例 `uid`）；
   - 持久化维护：今日已使用免费挑战次数 `dailyUsedCount`、今日已购买额外次数 `dailyBoughtCount`、本期已领取的战区里程碑 ID 集合 `claimedMilestoneIds`、本期个人累计伤害镜像 `myTotalDamage`（以 Cross 返回为准同步刷新）、本期是否已领取最后一击击杀奖 `killRewardClaimed`、上次跨天日期 `lastResetDay`。
3. **攻打扣血流程（严格 `Game -> Cross` 单向调用）**：
   - 仅当活动处于 `START` 状态且 `currentHp > 0`（`!killed`）时允许发起攻打；
   - **Game 侧前置校验与扣费**：先执行防卫性跨天重置与 `ensureCrossActivityBinding()`（覆盖不先查询直接攻打 `bypassPriorQuery` 场景）→ 校验等级限制 `levelLimit` 与剩余挑战次数（`dailyUsedCount < freeLimit + dailyBoughtCount`）→ 校验上报伤害合法性（`damage > 0` 且不超过配置单次安全伤害上限 `maxSingleDamage`）→ **不提前扣减次数或支持失败回滚**（仅在 Cross 返回有效扣血成功时才递增 `dailyUsedCount`，避免 Boss 刚被他人击杀或跨服不可达时白扣玩家次数）；
   - **Cross 侧邮箱串行原子扣血**：在 `activityUid` 邮箱内执行：`if (killed || currentHp <= 0)` 直接返回“Boss 已击杀”错误码；否则按 `actualDamage = Math.min(damage, currentHp)` 扣减血量、累加玩家总伤害、检查并解锁所有满足 `(maxHp - currentHp) * 10000 / maxHp >= thresholdPermille`（或 `currentHp <= thresholdHp`）的血量里程碑；若本次恰好将 `currentHp` 扣至 `0`，原子设置 `killed = true`、记录唯一 `killerPlayerId` 并解锁全部剩余里程碑，标记 `isKillShot = true` 与 `markDirty()`，同步返回扣血结果快照给 Game。

### BR-03 挑战次数每日刷新与额外次数购买
1. **每日免费次数刷新**：
   - 玩家每日拥有配置的免费挑战次数 `dailyFreeTimes`；
   - 自然日 `00:00`（`DateUtil.getDay()`）通过 `NewDay` 事件重置 `dailyUsedCount = 0`、`dailyBoughtCount = 0`；
   - 任何写操作入口（查询详情、发起攻打、购买次数）均须执行防卫性日期比对（`lastResetDay != DateUtil.getDay()` 时即时重置），确保“不先查询直接攻打/购买”不会残留昨日已用次数。
2. **购买额外挑战次数**：
   - 每日最多可购买 `dailyBuyLimit` 次（支持阶梯消耗 `int[][] buyCosts` 配置）；
   - 购买仅在活动处于 `START` 状态且 Boss 未击杀（或由 Game 校验当期有效且未超每日购买上限）时允许，先经 `PlayerHelper.delResources` 扣除货币后递增 `dailyBoughtCount`；
   - 购买接口响应符合 `proto-rules.md` 规范：资源扣除走通用资源变更通知，业务响应返回更新后的今日已购次数与剩余挑战次数。

### BR-04 三类奖励发放与防重领闭环
1. **战区血量阶段里程碑奖（玩家主动领取）**：
   - Boss 血量下降经过配置里程碑阈值（或 Boss 被击杀解锁全部里程碑）后，同战区所有符合参与门槛（如 `myTotalDamage > 0` 或配置最低参与伤害 `minParticipateDamage`）的玩家均可在 `START` 与 `CLOSE` 期主动领取；
   - 领奖入口先执行 `ensureCrossActivityBinding()`，再单向 RPC 查询/校验 Cross 该里程碑确实已解锁（且玩家满足最低伤害门槛），并在 Game 侧校验 `!claimedMilestoneIds.contains(milestoneId)` 后写入 `claimedMilestoneIds` 并通过 `PlayerHelper.addResources(..., OpType.CrossWorldBoss, true)` 发放奖励，响应显式返回 `repeated RewardInfo rewards`。
2. **唯一“最后一击”击杀奖（当场直发 + 断线补领）**：
   - 将 Boss 血量从 `> 0` 扣至 `0` 的唯一玩家触发 `isKillShot = true`；
   - Game 侧在收到攻打 RPC 成功返回 `isKillShot == true` 时，立即通过 `PlayerHelper.addResources` 当场发放最后一击击杀奖励并在攻打回包中显式携带 `killRewards`，同时同步将个人 `killRewardClaimed = true` 并通知（或由 Cross 在领奖/状态中核对）；
   - **断线兜底补领**：若攻打成功瞬间 Game 节点异常崩溃导致未当场落盘发奖，玩家重新登录后在 `START` / `CLOSE` 期可通过领奖协议查询/补领最后一击奖（Cross 侧维护 `killerPlayerId` 与 `killRewardClaimed` 双保险，单向确认后只发一次，绝不双发）。
3. **个人伤害榜结算奖（`CLOSE` 期 `onEnd` 异步邮件发放）**：
   - 活动到达 `endTime` 触发 `CrossWorldBossActivity#onEnd()` 进入 `CLOSE` 领奖展示期：
     - 在 `activityUid` 邮箱内按个人累计伤害降序（同伤害按先达成 `updateTime` 升序）锁定最终排名 `finalRankList`；
     - 严格检查 `!rankSettled`，置 `rankSettled = true` 并立即 `markDirty()`（结合持久化落盘），防止节点重启重复结算；
     - 遍历匹配排行奖励档位（如第 1 名、2~3 名、4~10 名、11~50 名、参与奖）的玩家，调用现有 `MailHelper.sendMail(playerId, 44, goods, true)` **异步发放邮件（严禁在邮箱内 `AsyncUtils.await` 阻塞等待 Game 返回，严格遵守 `EX-04` 单向防死锁红线）**。

### BR-05 完整生命周期、换期个人状态重置与红点规则
1. **三段生命周期**：
   - `START`（正式共斗期）：允许查询面板/排行、发起攻打（Boss 未死前）、购买次数、领取已解锁里程碑奖与最后一击奖；
   - `CLOSE`（停战领奖展示期）：拒绝攻打与购买次数，保留战区快照与最终伤害榜查询，允许继续领取未领的里程碑奖及补领最后一击奖；
   - `DESTROY`（彻底销毁）：Cross 侧 CAS 摘除 Redis 目录映射、清理 `IdCache` 路由、删除 `t_game_activity` 主键行，活动从客户端列表下架。
2. **换期自愈（`onCrossPeriodChanged`）与到期清理（`onCrossActivityExpired`）**：
   - 新一期开启生成新 `uid2` 时，玩家侧通过 `ensureCrossActivityBinding()` 检测到 `crossActivityUid != uid2` 并触发 `onCrossPeriodChanged(oldUid, uid2)`：自动清空 `claimedMilestoneIds`、`myTotalDamage = 0`、`killRewardClaimed = false`，刷新 `crossActivityUid = uid2`，自然隔离新旧期数据；
   - 检测到活动销毁且无新期（`onCrossActivityExpired`）时清空 `crossActivityUid = 0L`。
3. **红点与列表集成**：
   - `CrossWorldBossPlayerActivity#hasRed()` 在活动 `START` 且有剩余免费次数且未击杀，或存在可领但未领里程碑（按本地缓存/上次快照或状态判定，**严禁在 `ActivityHandler#redPoint` / `list` 中同步广播阻塞跨服 RPC**）时返回 `true`；
   - 客户端请求 `ActivityListRequest_11000001` 时通过已有 `ActivityHandler#getMergedActivityShowState` 去重仅展示 1 条 `ID=51` 记录，不触发额外同步跨服 RPC。

### BR-06 客户端协议与静态业务配置
1. **对外 Protobuf 协议（位于 `ActivityMsg.proto`，号段 `11000401~11000420`，遵守 `proto-rules.md` 禁止暴露裸 `map`）**：
   - `11000401 / 11000402`：查询跨服世界 Boss 详情（Boss 血量/状态/击杀者/已解锁里程碑、玩家剩余次数/已购次数/已领里程碑/个人累计伤害与当前排名）；
   - `11000403 / 11000404`：发起攻打跨服世界 Boss（入参活动 ID 与战报伤害，回包实际扣血、Boss 剩余血量、是否最后一击、个人累计伤害、剩余次数及击杀/参与奖励 `repeated RewardInfo`）；
   - `11000405 / 11000406`：领取跨服世界 Boss 奖励（按奖励类型/里程碑 ID 领取血量里程碑奖或补领最后一击奖，回包 `repeated RewardInfo`）；
   - `11000407 / 11000408`：购买今日额外挑战次数（回包更新后的今日已购次数与剩余挑战次数）；
   - `11000409 / 1100040a`：分页查询本战区伤害排行榜（`page` / `pageSize` <= 100，回包排名条目列表与本人排名信息）。
2. **静态业务配置**：
   - 提供结构化静态配置（如 `ActivityCrossWorldBossConfig` / XML 及对应 `tools/generate_excel.py` 源定义），承载：Boss 名称/模型标识、`maxHp`、`groupSize`（每战区区服数）、`dailyFreeTimes`、`dailyBuyLimit`、`buyCosts`、`maxSingleDamage`、`minParticipateDamage`、里程碑阈值与奖励、最后一击奖励、个人伤害榜分段奖励及结算邮件 ID（默认 `44`）；
   - 启动/加载阶段校验配置合法性（`maxHp > 0`、`groupSize > 0`、里程碑阈值严格递增且在 `(0, 10000]`、伤害上限 `> 0`、排行分段无非法区间）。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 Boss 被并发最后一击防双杀与不白扣次数**：
  - 同战区多服多名玩家并发提交足以击杀 Boss 的伤害时，经 `activityUid` 邮箱串行处理，**严格只有 1 名玩家**收到 `isKillShot = true` 并获得击杀奖；
  - 紧随其后的并发请求见 `killed == true` 返回明确业务错误码（如 Boss 已击杀/活动已结束），Game 侧绝不扣减其挑战次数。
- **EX-02 伤害数值防作弊与零/负伤害拦截**：
  - 客户端传入 `damage <= 0` 或 `damage > config.maxSingleDamage` 时，Game 侧直接拒绝返回 `request_parameter_error`（或非法请求），不发起跨服 RPC、不扣挑战次数。
- **EX-03 路由失效、节点故障迁移与无活动保护**：
  - 若调用跨服 RPC 触发 `CrossActivityRouteMissingException` 或目标节点返回 `activity_not_found`，Game 侧调用既有 `handleCrossRouteFailure(e)` 失效本地 L1 缓存并复查目录（若同 `uid` 迁移则单次重试；若换期则触发 `onCrossPeriodChanged`；若真销毁则提示活动不存在），**绝不降级 `CallType.LoadBalancer` 漂移到错误节点**，且失败路径绝不扣玩家次数。
- **EX-04 重启恢复与结算幂等防重发**：
  - Cross 节点在 `START` 期任意时刻优雅停服或宕机重启后，经 `CrossActivityDataLoader` 从 `t_game_activity` 恢复后 `currentHp`、`killed`、`killerPlayerId`、`unlockedMilestoneIds`、`damageMap` 必须 100% 保留；
  - 若停服期间跨过 `endTime`，重载自动补调 `act.end()` 触发伤害榜结算；若 `rankSettled == true` 已落库，再次重启或重复 `end()` 绝不重复发送排名邮件。
- **EX-05 战区分组隔离与新服动态加入**：
  - 战区 1（如 `seq 1~4` -> `group_1`）与战区 2（`seq 5~8` -> `group_2`）的 Boss 血量、里程碑、击杀者、伤害榜与 Redis 目录完全隔离，互不干扰；
  - 活动进行中通过 `VirtualServerOpen` 新开区服时，若其归属已有活跃战区则直接复用该战区 `activeUid`，若落入全新战区则由 Cross Leader 自动为其创建独立 Boss 实例。
- **EX-06 既有单服系统与纯玩家活动零回归（`IDENTICAL_TO_LEGACY`）**：
  - 单服 `WorldBossBattle`（`BattleHandler` `13000301~13000304`、`RankType.WorldBoss`）与既有 11 个纯玩家活动、`ServerOpenRank(11)`、`DaShengLeiTai(15)` 的行为、列表去重与冷重载均不得受任何影响。

---

## 3. 验收标准（AC-*）

- **AC-01 编译、协议生成与零回归基线**：
  - 全工程 `compile` 与 `test-compile` 零错误通过；
  - 既有 `CrossActivityAndDualBindingTest` 及 TW-06 回归基线（`FirstChargeCalibrationTest`、`PaymentFailureResponseTest`、`PaymentDeliveryLifecycleTest`、`PlayerModuleResetTest`）全部零回归通过。
- **AC-02 战区分组隔离与多实例共存验证**：
  - 验证至少 2 个不同战区（如 `group_1` 含 2 服、`group_2` 含 1 服）同时开启 `CrossWorldBoss(ID=51)`：同战区两服玩家绑定并命中同一个 `activityUid`，不同战区拥有各自独立的 `activityUid`、Boss 血量、里程碑与伤害榜；`ActivityListRequest` 去重仅下发 1 条 `ID=51`。
- **AC-03 并发攻打、唯一最后一击与不白扣次数验证**：
  - 多线程并发提交击杀伤害，验证血量精确归 `0` 不为负、严格仅 1 人获得 `isKillShot=true` 与击杀奖励、其余被拒请求挑战次数不被扣除；验证超上限/非正伤害被拦截。
- **AC-04 三类奖励、防重领与 `bypassPriorQuery` 验证**：
  - 不先发详情查询协议，直接发起攻打、购买次数、领取里程碑奖，验证防卫性跨天重置与 `ensureCrossActivityBinding()` 生效；
  - 验证重复领同一里程碑、未达标领里程碑、非击杀者领击杀奖、重复领击杀奖均被拒绝；
  - 验证 `onEnd()` 进入 `CLOSE` 期时锁定排名并异步触发邮件发放，且重复 `end()` / 重载后 `rankSettled=true` 绝不重复发邮件。
- **AC-05 停服保存、冷重载与换期重置验证**：
  - 验证 Cross 停服 `saveAll(true)` + 重启 `CrossActivityDataLoader` 恢复后血量/伤害榜/里程碑/击杀者完整保留，且玩家侧 `ActivityModule` CBOR 冷重载后个人次数/已领里程碑/`crossActivityUid` 完整保留；
  - 验证销毁后新一期生成 `uid2`，老玩家访问自动触发 `onCrossPeriodChanged` 清空旧期领奖记录与累计伤害，正常参与新期。
- **AC-06 真实双进程集群验收方案完备**：
  - 设计中包含接入项目既有 `ModuleAcceptanceEngine` / Live `GameServer + CrossServer` 集群验收套件（如 `CrossWorldBossModuleAcceptanceSuite`）的明确验收蓝图，供后续实现 AI 直接落地并跑通真实集群联调。
