# CrossWorldBoss 测试计划（cross-world-boss-activity）

- **Feature**: `CrossWorldBoss`
- **TaskId**: `cross-world-boss-activity`（T3，`LEGACY_EXTENSION`）
- **需求基线**: `.ai-workspace/specs/features/CrossWorldBoss/01_server_rules.md`（`BR-01`~`BR-06`、`EX-01`~`EX-06`、`AC-01`~`AC-06`）
- **设计契约**: `.ai-workspace/specs/features/CrossWorldBoss/06_design_contract.md`（`DC-01`~`DC-19`、`DR-01`~`DR-05`、`TW-01`~`TW-06`）
- **行为影响**: `.ai-workspace/specs/features/CrossWorldBoss/04_change_impact.json`

---

## 1. 功能点清单与状态流转说明

### 1.1 功能点清单
1. **号段隔离与一表双类双桶注册**：`ActivityTypeEnum.CrossWorldBoss(17)`、`Activity.xml(ID=51)`、`Mail.xml(ID=44)`、`OpType.CrossWorldBoss(310)`、`ErrorMsgEnum(455, 456)`、`ActivityCrossWorldBoss` 静态表及 `CrossWorldBossConfigValidator` 启动/热重载校验；`ClassManager` 双桶注册 `CrossWorldBossActivity` 与 `CrossWorldBossPlayerActivity`。
2. **战区分组解析与多战区调度**：`ActivityScopeResolver#resolveActiveScopeKeys` 与 `DefaultActivityScopeResolver` 按 `sandbox_cwb -> group_9999`、静态 `zoneOverrides`、`VirtualServerView.seq` 分桶、缺 `seq` 兜底 `group_1` 解析；`CrossActivityService` 多战区创建、`VIEW` 期不提前创建、新服 `VirtualServerOpen` 动态归并/新开。
3. **跨服邮箱原子扣血与并发防双杀**：`CrossWorldBossActivity#executePlayerAction` 在 `activityUid` 邮箱串行扣血、累加 `damageMap`、解锁血量里程碑、原子判定唯一 `isKillShot` 并在击杀瞬间立即 `flushActivityInMailbox` 落盘；Game 侧仅在 Cross 返回有效扣血后递增 `dailyUsedCount`。
4. **每日次数重置、阶梯买次与三类领奖闭环**：`ensureDailyReset()` 与 `NewDay` 刷新；阶梯消耗买次与死 Boss / 超限拦截；里程碑奖主动领取、`isKillShot` 当场直发 + `11000405(rewardType=2)` 断线兜底补领、`onEnd()` 锁定排名 + `saveOrThrow` 先持久化 `rankSettled=true` 后异步发邮件 `44`（异常回滚 `rankSettled=false`）。
5. **跨期豁免、冷重载与路由自愈**：`PlayerActivityManager#canOpen`/`afterActivityOpen` 对 `isCross && isMultiplayer` 豁免 `disposableIds`；`onCrossPeriodChanged` 重置上期状态与 `state`、`onCrossActivityExpired` 在真销毁时归零 `crossActivityUid`；`handleCrossRouteFailure` 同 `uid` 迁移单次重试与换期读/写分流；`ActivityHandler#list`/`redPoint` 零同步跨服 RPC。
6. **Live 双进程集群双轨验收套件**：`CrossWorldBossModuleAcceptanceSuite`（`0x11`）在沙盒战区 `group_9999` 覆盖 `CONTRACT` 与 `MATRIX_SCAN`。

### 1.2 状态流转说明
- **Boss 活动期流转**：`NONE -> VIEW(2026-01-01, 不创建战斗实例) -> START(各战区独立 CrossWorldBossActivity, currentHp=maxHp, killed=false) -> [任意玩家扣血至 0: killed=true, 锁唯一 killerPlayerId, 解锁全部里程碑, 拒续打] -> endTime 触发 onEnd() -> CLOSE(锁 finalRankList, 先 saveOrThrow 固化 rankSettled=true 再异步发邮 44; 允许领里程碑/补领击杀奖/查榜) -> destroyTime 触发 onDestroy() -> NONE(CAS 摘除 Redis 目录并删库)`。
- **玩家周期与每日次数流转**：首次访问/登录按 `ensureDailyReset()` 对齐 `DateUtil.getDay()`；跨期绑定 `uid2 != crossActivityUid` 触发 `onCrossPeriodChanged` 清零 `claimedMilestoneIds`、`myTotalDamage`、`myRank`、`killRewardClaimed` 并同步实时 `state`；彻底销毁无新期触发 `onCrossActivityExpired` 清零 `crossActivityUid = 0L`。

---

## 2. 测试范围与覆盖矩阵

### 2.1 九维覆盖模型检查
| 维度 | 覆盖情况 | 对应 Case |
|---|---|---|
| 初始化与开启 | 覆盖 `ClassManager` 双桶、配置启动/热重载校验、`onStart()`、多战区开启与 `VIEW` 阻断 | `TC-CWB-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`, `TC-CWB-CONFIG-PROTO-AND-LEGACY-REGRESSION` |
| 主流程 | 覆盖 5 条协议 `11000401~1100040a`、攻打扣血、买次、领里程碑、击杀、结算 | `TC-CWB-CONCURRENT-KILLSHOT-AND-NO-WASTE`, `TC-CWB-DAILY-RESET-BUY-AND-REWARD-GUARDS`, `TC-CWB-END-SETTLE-MAIL-IDEMPOTENCY` |
| 状态流转 | 覆盖 `VIEW -> START -> killed -> CLOSE -> DESTROY`、`joinActivity` 只读准入与多周期 `uid1 -> uid2` 重开 | `TC-CWB-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`, `TC-CWB-END-SETTLE-MAIL-IDEMPOTENCY`, `TC-CWB-RECOVERY-COLD-RELOAD-AND-MIGRATION` |
| 阶段或分组推进 | 覆盖 `milestoneThresholds` 四档逐级解锁、击杀全解锁、`zoneOverrides` 正向覆盖、`group_1`/`group_2`/`group_3` 分组与 `VirtualServerOpen` | `TC-CWB-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`, `TC-CWB-CONCURRENT-KILLSHOT-AND-NO-WASTE`, `TC-CWB-LIVE-CLUSTER-ACCEPTANCE-SUITE` |
| 追补或补偿 | 覆盖 `11000405(rewardType=2)` 掉线补领、停服跨 `endTime` 重载补结算、路由迁移单次重试、跨期只读切新与彻底到期归零 | `TC-CWB-DAILY-RESET-BUY-AND-REWARD-GUARDS`, `TC-CWB-END-SETTLE-MAIL-IDEMPOTENCY`, `TC-CWB-RECOVERY-COLD-RELOAD-AND-MIGRATION` |
| 显示与协议一致性 | 覆盖 `buildActivityInfo()` 状态同步、`list` 去重 1 条、`redPoint` 零 RPC、显式 `RewardInfo` 与隐式扣费 | `TC-CWB-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`, `TC-CWB-CONFIG-PROTO-AND-LEGACY-REGRESSION` |
| 副作用与联动（含跨服） | 覆盖 `InMemoryCrossActivityStore#saveOrThrow`、Redis 目录、玩家快照 `CborSnappyUtil`、异步邮件 `44` | `TC-CWB-END-SETTLE-MAIL-IDEMPOTENCY`, `TC-CWB-RECOVERY-COLD-RELOAD-AND-MIGRATION` |
| 边界与异常 | 覆盖 `EX-01`~`EX-05`、`<=0`/超上限伤害、低等级、非击杀者、重复领、DB 失败回滚 | `TC-CWB-CONCURRENT-KILLSHOT-AND-NO-WASTE`, `TC-CWB-DAILY-RESET-BUY-AND-REWARD-GUARDS`, `TC-CWB-END-SETTLE-MAIL-IDEMPOTENCY` |
| 回归保护 | 覆盖旧活动 `FirstCharge`、`SevenDaysSignin`、`ServerOpenRank` 与单服 `WorldBossBattle` 零退化（含表征冷重载） | `TC-CWB-CONFIG-PROTO-AND-LEGACY-REGRESSION` |

### 2.2 通用五步状态矩阵与特殊约束检查
- **通用五步状态矩阵**（由 `TC-CWB-DAILY-RESET-BUY-AND-REWARD-GUARDS` 与 `TC-CWB-RECOVERY-COLD-RELOAD-AND-MIGRATION` 联合覆盖）：
  1. 全新初始态：初始可用 `dailyFreeTimes=3`，`dailyBoughtCount=0`；
  2. 达到上限/终态：用完次数报 `times_limit(61)`、买满报 `buy_over_limit(108)`、已领里程碑报 `repeat_request(51)`、Boss 击杀拒打报 `cross_world_boss_killed(455)`；
  3. 历史满额跨周期冷重载查询：保存后通过 `CborSnappyUtil.decompress` 与 `JsonUtil.parseObjectWithType` 冷重载，跨天/跨期查询反映重置后状态；
  4. 绕过查询直接写操作（`bypassesPriorQuery=true`）：不先调用 `11000401` 或 `list`，直接发起 `11000403`/`11000405`/`11000407`/`11000409` 完成防卫性跨天重置与跨服绑定；
  5. 幂等与重入保护：并发击杀仅 1 人得 `isKillShot=true`；当场击杀发奖后补领返回 `51`；`onEnd()` 重复调用或重载不重发邮件 `44`。
- **路径决策**：所有 `CHARACTERIZATION` 与持久化冷重载断言全部采用**路径 A**（JUnit 进程内自动化测试方法 + `CborSnappyUtil.decompress` / `JsonUtil.parseObjectWithType`）；同时通过 `CrossWorldBossModuleAcceptanceSuite` 提供路径 A 离线沙盒验证与 Live 双进程集群双轨验收入口。

---

## 3. Case -> 自动化载体映射

| Case ID | 优先级 | 测试类型 | 自动化载体 |
|---|---|---|---|
| `TC-CWB-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE` | P0 | `FUNCTIONAL`, `COMPATIBILITY`, `INTEGRATION` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testTypeDualRegistryAndZoneScope` |
| `TC-CWB-CONCURRENT-KILLSHOT-AND-NO-WASTE` | P0 | `FUNCTIONAL`, `CONCURRENCY`, `NEGATIVE`, `BOUNDARY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testConcurrentKillshotAndNoWaste` |
| `TC-CWB-DAILY-RESET-BUY-AND-REWARD-GUARDS` | P0 | `FUNCTIONAL`, `STATE_TRANSITION`, `NEGATIVE`, `IDEMPOTENCY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testDailyResetBuyAndRewardGuards` |
| `TC-CWB-END-SETTLE-MAIL-IDEMPOTENCY` | P0 | `FUNCTIONAL`, `STATE_TRANSITION`, `IDEMPOTENCY`, `RECOVERY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testEndSettleMailIdempotency` |
| `TC-CWB-RECOVERY-COLD-RELOAD-AND-MIGRATION` | P0 | `FUNCTIONAL`, `RECOVERY`, `STATE_TRANSITION` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testRecoveryColdReloadAndMigration` |
| `TC-CWB-CONFIG-PROTO-AND-LEGACY-REGRESSION` | P0 | `COMPATIBILITY`, `CHARACTERIZATION`, `NEGATIVE` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testConfigProtoAndLegacyRegression` |
| `TC-CWB-LIVE-CLUSTER-ACCEPTANCE-SUITE` | P1 | `FUNCTIONAL`, `INTEGRATION`, `SECURITY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testLiveClusterAcceptanceSuite` |

---

## 4. 详细测试用例（TC-*）

### TC-CWB-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE: 双桶注册、多战区隔离、VirtualServerOpen 与零 RPC 红点/列表
<!-- meta: { "id": "TC-CWB-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE", "title": "双桶注册、多战区隔离、VirtualServerOpen 与零 RPC 红点/列表", "priority": "P0", "covers": ["BR-01", "BR-05", "EX-05", "AC-02", "DC-01", "DC-02", "DC-08", "DC-09", "DC-13", "DC-18", "DC-19", "DR-01", "TW-01"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testTypeDualRegistryAndZoneScope" } -->

**Given** (前置):
- 初始化 `ClassManager`、`ManagerHelper`（含 `ActivityManager`、`ActivityCrossWorldBossManager`、`MailManager`）及 `InMemoryCrossActivityStore`；
- 构造测试逻辑区服 `S1(seq=1)`、`S2(seq=2)`、`S3(seq=5)` 与缺 `seq` 服 `S_NO_SEQ`；同时准备一个 `zoneOverrides="S3:1"` 覆盖配置分支用于验证静态战区覆盖优先于 `seq` 分桶；
- 初始化 `ActivityStateManager` 为 `START`（及先验证 `VIEW` 期），准备 `>= 10` 级玩家与 `< 10` 级玩家。

**When** (触发):
- 在 `VIEW` 期与 `START` 期分别触发 `CrossActivityService#onLeaderScheduleCheck` 与 `onActivityOpenEvent(51)`；
- 在 `zoneOverrides="S3:1"` 下调用 `DefaultActivityScopeResolver#resolveScopeKey` 与 `resolveActiveScopeKeys(config, [S1, S2, S3])`；
- 动态触发 `CrossActivityService#onVirtualServerOpen("S4_seq3")` 与 `onVirtualServerOpen("S5_seq9")`；
- 分别以 `S1`、`S2`、`S3` 玩家请求 `ActivityHandler#list`（`11000001`）、`ActivityHandler#redPoint`（`11000003`）、`ActivityHandler#crossWorldBossInfo`（`11000401`）与 `CrossActivityService#queryActivitySnapshot`；
- 显式调用 `CrossActivityService#joinActivity(uid1, playerId, "S1", null)` 在 `START`、`CLOSE` 与非开放（`VIEW`）状态校验只读准入与脏标。

**Then** (断言):
- `ClassManager` 双桶正确注册 `CrossWorldBoss(17)` 对应的 `CrossWorldBossActivity` 与 `CrossWorldBossPlayerActivity`；
- `VIEW` 期不提前创建战斗实例；`START` 期后 `S1`/`S2` 共享同一 `group_1` `uid1`，`S3` 持有独立 `group_2` `uid2`，`S_NO_SEQ` 兜底 `group_1`；配置 `zoneOverrides="S3:1"` 时 `S3` 优先归入 `group_1` 且 `resolveActiveScopeKeys` 去重合并为 `["group_1"]`；`VirtualServerOpen` 使 `S4` 复用 `uid1`、`S5` 新建 `group_3`；
- `queryActivitySnapshot` 的 `extra` 包含 `maxHp`、`currentHp`、`killed`、`killerPlayerId`、`rankSettled`、`participantCount`；
- `joinActivity` 在 `START`/`CLOSE` 返回非空快照、在非开放态拒绝返回 `null`，且调用前后 `CrossWorldBossActivity.isDirty()` 保持 `false`；
- `ActivityHandler#list` 去重仅返回 1 条 `ID=51` 且 `state` 与 `ActivityStateManager` 一致；`redPoint` 与 `list` 零 Cross RPC；低于 10 级玩家 `hasRed()` 为 `false` 且 `11000401` 返回 `level_not_enough(57)`。

**Cleanup** (清理):
- 清理测试玩家、`RedisCrossActivityDirectory`、`CrossActivityService` 与虚拟服映射。

---

### TC-CWB-CONCURRENT-KILLSHOT-AND-NO-WASTE: 多线程并发攻打、唯一最后一击、不白扣次数与反作弊拦截
<!-- meta: { "id": "TC-CWB-CONCURRENT-KILLSHOT-AND-NO-WASTE", "title": "多线程并发攻打、唯一最后一击、不白扣次数与反作弊拦截", "priority": "P0", "covers": ["BR-02", "EX-01", "EX-02", "AC-03", "DC-10", "DC-11", "DC-12", "DC-16", "DC-19", "DR-03", "TW-02"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testConcurrentKillshotAndNoWaste" } -->

**Given** (前置):
- 开启 `group_1` 的 `CrossWorldBossActivity` 并预置低剩余血量（例如 `1000`），准备 16 个不同玩家（均 `>= 10` 级、有免费挑战次数）；
- 另外准备处于 `VIEW` 期、`CLOSE` 期、低等级及非法伤害（`0`、`-1`、`maxSingleDamage + 1`）场景的测试请求。

**When** (触发):
- 使用 `CountDownLatch` 同步释放 16 个线程并发通过 `ActivityHandler` 发起 `ActivityCrossWorldBossAttackRequest_11000403`（每人上报合法单次伤害 `500`）；
- 对已被击杀 Boss 再次发起攻打，以及对 `<=0`、超 `maxSingleDamage`、`VIEW`/`CLOSE` 期、低等级玩家发起攻打；
- 通过 `InMemoryCrossActivityStore` 重新加载落库后的 `CrossWorldBossActivity` 验证击杀态持久化。

**Then** (断言):
- Boss `currentHp == 0`、`killed == true`、`totalDamage` 增量之和严格等于击杀前剩余血量，无负血量；
- 16 次并发请求中严格仅有 1 名玩家获得 `isKillShot == true` 且当场收到 `killRewards`（资产真实增加）；其余 15 名玩家中未命中有效扣血者收到 `cross_world_boss_killed(455)` 且 `dailyUsedCount == 0`（绝不白扣次数）；
- 重载后的 `CrossWorldBossActivity` 保留 `killed == true` 与唯一 `killerPlayerId > 0`；
- 非法伤害返回 `request_parameter_error(52)`、`VIEW`/`CLOSE` 返回 `not_open(58)`、低等级返回 `level_not_enough(57)`，均不发 RPC、不扣次数。

**Cleanup** (清理):
- 关闭测试线程池并清理玩家与内存 Cross 实例。

---

### TC-CWB-DAILY-RESET-BUY-AND-REWARD-GUARDS: bypassPriorQuery、防卫跨天重置、买次与三类领奖防重闭环
<!-- meta: { "id": "TC-CWB-DAILY-RESET-BUY-AND-REWARD-GUARDS", "title": "bypassPriorQuery、防卫跨天重置、买次与三类领奖防重闭环", "priority": "P0", "covers": ["BR-03", "BR-04", "EX-01", "AC-04", "DC-06", "DC-12", "DC-15", "DC-16", "DC-17", "DR-03", "TW-03"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testDailyResetBuyAndRewardGuards" } -->

**Given** (前置):
- 玩家昨日已用满免费与购买次数（`lastResetDay = yesterday`、`dailyUsedCount = 6`、`dailyBoughtCount = 3`），今日未曾调用 `11000401` 或 `list`；
- 准备阶梯买次所需钻石与不足钻石两个分支；准备已解锁/未解锁里程碑与断线未直发击杀奖场景（Cross `killerPlayerId=A, killRewardClaimed=false` 而玩家 A 本地 `killRewardClaimed=false`）。

**When** (触发):
- **不先发查询协议**（`bypassesPriorQuery=true`），直接发起 `11000403`（攻打）、`11000407`（买次）、`11000405`（领奖）；
- 验证资源不足买次、逐档买次扣费、超 `dailyBuyLimit` 买次、Boss 已死买次；
- 验证未达门槛领里程碑、正常领里程碑、重复领里程碑；
- 触发 `NewDay` 事件，验证非击杀者 B 补领击杀奖、击杀者 A 掉线补领 `11000405(rewardType=2)` 及补领后再重领。

**Then** (断言):
- 绕过查询直接写操作成功触发 `ensureDailyReset()` 与 `ensureCrossActivityBinding()`，昨日已用次数清零并扣减今日第 1 次；
- 买次缺资源返回 `resource_not_enough(60)`、正常买次按阶梯扣除钻石且返回更新后 `dailyBoughtCount`/`remainingTimes`、超限返回 `buy_over_limit(108)`、死 Boss 返回 `455` 且零扣费；
- 里程碑未解锁/不够伤害返回 `condition_check_error(55)`、成功领取显式返回 `rewards` 且资产真实增加、重领返回 `repeat_request(51)`；
- 非击杀者补领返回 `cross_world_boss_not_killer(456)`、击杀者 A 补领成功 1 次且资产入账，再领返回 `51`。

**Cleanup** (清理):
- 清理玩家、Cross 实例与虚拟时间偏移。

---

### TC-CWB-END-SETTLE-MAIL-IDEMPOTENCY: onEnd 排名锁定、saveOrThrow 回滚守卫与异步邮件结算幂等
<!-- meta: { "id": "TC-CWB-END-SETTLE-MAIL-IDEMPOTENCY", "title": "onEnd 排名锁定、saveOrThrow 回滚守卫与异步邮件结算幂等", "priority": "P0", "covers": ["BR-04", "BR-05", "EX-04", "AC-04", "DC-10", "DC-14", "DC-16", "DR-04", "TW-04"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testEndSettleMailIdempotency" } -->

**Given** (前置):
- 创建 `CrossWorldBossActivity` 并固定录入 **3 名玩家**样本：玩家 P1 与玩家 P2 造成相同达标伤害（如 `1000 >= minParticipateDamage`），其中 P1 `updateTime` 早于 P2；玩家 P3 伤害低于门槛（如 `0 < minParticipateDamage`），共 **2 名**达标玩家应收到排名邮件；
- 注入 `CrossWorldBossMailSender` 测试桩记录发邮参数与每位玩家收邮计数，并使用 `InMemoryCrossActivityStore`。

**When** (触发):
- 先开启 `memStore.setFailNextSave(true)` 模拟 DB 故障，在 `activityUid` 邮箱内调用 `act.end()`；
- 关闭故障注入（`setFailNextSave(false)`）后再次触发 `act.end()`；
- 结算完成后再次重复调用 `act.end()`，并在 `CLOSE` 期通过 `ActivityHandler` 发起 `11000409`（查榜）、`11000405`（领里程碑）、`11000403`（攻打）与 `11000407`（买次）。

**Then** (断言):
- DB 失败那次 `onEnd()` 捕获异常并回滚 `rankSettled == false`，`mailSender` 发送次数严格为 `0`；
- DB 恢复后再次 `onEnd()` 先持久化 `rankSettled == true`，再向 P1、P2 异步发送共 `2` 封 `mailId=44` 结算邮件（P3 收到 `0` 封，且 P1 在 `finalRankList` 中排第 1 名、P2 排第 2 名）；
- 重复 `onEnd()` 幂等跳过，总发邮次数严格保持 `2`；`CLOSE` 期可查榜领奖，但攻打与买次返回 `not_open(58)`。

**Cleanup** (清理):
- 调用 `CrossWorldBossActivity.resetMailSender()` 并复位 `InMemoryCrossActivityStore`。

---

### TC-CWB-RECOVERY-COLD-RELOAD-AND-MIGRATION: 停服保存、JSON/CBOR 冷重载、路由迁移重试与换期重置
<!-- meta: { "id": "TC-CWB-RECOVERY-COLD-RELOAD-AND-MIGRATION", "title": "停服保存、JSON/CBOR 冷重载、路由迁移重试与换期重置", "priority": "P0", "covers": ["BR-05", "EX-03", "EX-04", "AC-05", "DC-02", "DC-10", "DC-11", "DC-15", "DC-16", "DR-05", "TW-05"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testRecoveryColdReloadAndMigration" } -->

**Given** (前置):
- Cross 侧运行 `CrossWorldBossActivity(uid1)` 并累积伤害、里程碑与击杀者状态；玩家侧 `CrossWorldBossPlayerActivity` 已绑定 `uid1`、消耗次数并领取里程碑；
- 准备 `CborSnappyUtil` 玩家快照与 `InMemoryCrossActivityStore` Cross 快照。

**When** (触发):
- 执行 `CrossActivityService#saveAll(true)` 并清空内存重建 Cross 实例（含模拟停服跨过 `endTime` 重载场景）；
- 通过 `CborSnappyUtil.compress` + `CborSnappyUtil.decompress` 对玩家 `ActivityModule` 执行冷重载；
- 模拟同 `uid1` 节点迁移失效 `IdCache` 后调用 `11000403`；
- 模拟第 1 期销毁后开启第 2 期 `uid2`（`onDestroy` CAS 摘除目录 + 新建 `uid2`）：分别测试 (a) 离线跨期登录恢复、`onCrossPeriodChanged` 重置状态与 `disposableIds` 豁免重开；(b) 换期瞬间写动作 `11000403` 拒跨期错打（`397`）；(c) 换期瞬间只读动作 `11000401` 切新期 `uid2` 刷新成功；
- 再模拟 `uid2` 彻底销毁且无新一期（`afterUid <= 0L`），触发 `handleCrossRouteFailure` 调用 `onCrossActivityExpired`。

**Then** (断言):
- Cross 重载恢复后 `currentHp`、`killed`、`killerPlayerId`、`unlockedMilestoneIds`、`damageMap` 及排名索引 100% 保留；停服跨过 `endTime` 时自动补结算且 `rankSettled == true` 不重发；
- 玩家 `ActivityModule` 冷重载新实例（`assertNotSame`）完整保留 `crossActivityUid`、`dailyUsedCount`、`claimedMilestoneIds`、`myTotalDamage` 与 `killRewardClaimed`；
- 同 `uid1` 迁移失效本地 `IdCache` 后自动单次重试成功；第 2 期 `uid2` 开启后 `PlayerActivityManager` 因豁免 `disposableIds` 成功重开，`onCrossPeriodChanged` 清空旧期领奖/累计伤害并同步 `state`；换期瞬间写请求返回 `activity_not_found(397)` 而只读 `11000401` 成功返回 `uid2` 详情；
- 无新一期彻底销毁后 `onCrossActivityExpired` 将 `crossActivityUid` 归零为 `0L`，请求返回 `397`。

**Cleanup** (清理):
- 清理 Cross 内存、Redis 目录与测试玩家。

---

### TC-CWB-CONFIG-PROTO-AND-LEGACY-REGRESSION: 配置校验、Proto 生成校验与既有活动/单服 WorldBoss 旧行为表征回归
<!-- meta: { "id": "TC-CWB-CONFIG-PROTO-AND-LEGACY-REGRESSION", "title": "配置校验、Proto 生成校验与既有活动/单服 WorldBoss 旧行为表征回归", "priority": "P0", "covers": ["BR-06", "EX-06", "AC-01", "DC-01", "DC-03", "DC-04", "DC-05", "DC-06", "DC-07", "DR-02", "TW-06"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testConfigProtoAndLegacyRegression" } -->

**Given** (前置):
- 加载 `ActivityCrossWorldBossManager`、`ActivityManager`、`MailManager`、`WorldBossRewardManager`、`FirstChargeManager`、`SevenDaysSigninManager`、`ActivityServerOpenRankManager`；
- 准备合法测试玩家，并在调用代表性旧活动写操作前不先请求 `ActivityHandler#list`。

**When** (触发):
- **配置与协议校验段**：执行 `CrossWorldBossConfigValidator#validateAll()`、验证 `ActivityCrossWorldBossManager.instance()` 通过 `ResourceListener` 热重载触发回调校验，以及针对坏配表（非递增 `milestoneThresholds`、越界阈值、缺失 `rankMailId`、`maxSingleDamage > maxHp`、非法 `zoneOverrides`、无效奖励 `itemId`）抛出 `IllegalStateException`；校验 `ActivityCrossWorldBossConfig` 严格 17 个原始字段、`PbProtocol` 注册 `11000401~1100040a` 成对协议及 `OpType.CrossWorldBoss(310)` / `ErrorMsgEnum(455, 456)`；
- **旧行为表征段（`bypassesPriorQuery=true` + 冷重载）**：先跳过 `ActivityHandler#list` 直接开启并调用代表性纯玩家旧活动与双端活动正式入口（`FirstChargeActivity#buy(1)`、`SevenDaysSignin#receive(0)`、`ServerOpenRankPlayerActivity#receive(41)`），触发 `NewDay`，随后用 `CborSnappyUtil.decompress` 冷重载 ActivityModule；显式调用 `ActivityHandler` 的 `ActivityListRequest_11000001` 与 `ActivityRedPointRequest_11000003` 入口验证三源去重下发 `ID=41`/`ID=51` 且零 Cross RPC，并核对单服 `WorldBossBattle`（协议 `13000301~13000304`、`OpType.WorldBoss(171)`、`WorldBossRewardManager.instance().list()`）未受任何修改。

**Then** (断言):
- 合法配置全量校验与热重载回调通过，构造的 6 类坏配表均抛出包含表名/行 ID/字段名的 `IllegalStateException`；
- `PbProtocol.ActivityCrossWorldBossInfoRequest_11000401` 等 10 个新消息 ID 与 `ActivityHandler` 5 个新入口均非零注册；
- 冷重载后的 `FirstChargeActivity(10)` `hasRed() == true`、`SevenDaysSignin(12)` `getId() == 12`、`ServerOpenRankPlayerActivity(41)` `hasRed() == false`；`ActivityHandler#list`（`11000001`）与 `ActivityHandler#redPoint`（`11000003`）正常响应且 `ID=41`/`ID=51` 严格去重；单服 `WorldBossRewardManager` 非空且 `OpType.WorldBoss.ID == 171`、`PbProtocol.BattleWorldBossInfoRequest_13000301 != 0` 保持不变。

**Cleanup** (清理):
- 清理测试玩家与临时配置夹具。

---

### TC-CWB-LIVE-CLUSTER-ACCEPTANCE-SUITE: 双轨模块验收套件（CrossWorldBossModuleAcceptanceSuite）沙盒隔离与离线契约/矩阵闭环
<!-- meta: { "id": "TC-CWB-LIVE-CLUSTER-ACCEPTANCE-SUITE", "title": "双轨模块验收套件（CrossWorldBossModuleAcceptanceSuite）沙盒隔离与离线契约/矩阵闭环", "priority": "P1", "covers": ["BR-06", "AC-06", "DC-01", "DC-06", "DC-08", "DC-12", "DC-13", "DC-16"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java#testLiveClusterAcceptanceSuite" } -->

**Given** (前置):
- 初始化 `ModuleAcceptanceEngine`（已注册 `CrossWorldBossModuleAcceptanceSuite`，`MODULE_ID = 0x11`）；
- 确保处于非生产环境（`RunMode.DEV`），准备 `InMemoryCrossActivityStore` 与本地 Cross 调度环境，且分别测试非生产与生产模式下 `ACTION_ACCEPTANCE_RESET`。

**When** (触发):
- 校验 `DefaultActivityScopeResolver` 将 `"sandbox_cwb"` 固定映射为 `"group_9999"` 且与 `"group_1"` 物理隔离；
- 调用 `ModuleAcceptanceEngine.getInstance().runSuite(0x11, AcceptanceRunMode.ALL, null, 100, false)` 执行 `CONTRACT` 与 `MATRIX_SCAN`；
- 切换 `RunMode.PRODUCTION` 调用 `ACTION_ACCEPTANCE_RESET` 验证生产硬阻断。

**Then** (断言):
- `ModuleAcceptanceEngine.getSuite(0x11)` 返回 `CrossWorldBossModuleAcceptanceSuite`，`getRequiredServerTypes()` 包含 `Game` 与 `Cross`；
- `CONTRACT` 与 `MATRIX_SCAN` 全部通过（0 failed），`group_1` 真实战区实例零污染；
- `RunMode.PRODUCTION` 下调用 `ACTION_ACCEPTANCE_RESET` 立即被拒绝并返回 `ErrorMsgEnum.production_gm_not_allow.ID`。

**Cleanup** (清理):
- 恢复 `RunMode.DEV` 并清理沙盒玩家与 `group_9999` 测试实例。
