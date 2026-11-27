# CrossGuildWar 测试计划（cross-guild-war-activity）

- **Feature**: `CrossGuildWar`
- **TaskId**: `cross-guild-war-activity`（T3，`LEGACY_EXTENSION`）
- **需求基线**: `.ai-workspace/specs/features/CrossGuildWar/01_server_rules.md`（`BR-01`~`BR-06`、`EX-01`~`EX-06`、`AC-01`~`AC-06`）
- **设计契约**: `.ai-workspace/specs/features/CrossGuildWar/06_design_contract.md`（`DC-01`~`DC-19`、`DR-01`~`DR-05`、`TW-01`~`TW-06`）
- **行为影响**: `.ai-workspace/specs/features/CrossGuildWar/04_change_impact.json`

---

## 1. 功能点清单与状态流转说明

### 1.1 功能点清单
1. **零冲突号段与一表双类双桶注册**：`ActivityTypeEnum.CrossGuildWar(18)`、`Activity.xml(ID=52)`、`Mail.xml(ID=45)`、`OpType.CrossGuildWar(311)`、`ErrorMsgEnum(457~459)`、`ActivityCrossGuildWar` 静态表及 `CrossGuildWarConfigValidator` 启动/热重载强校验（复用 `CrossWorldBossConfigValidator#isValidRewardId`，阻断 `100701~100703`）；`ClassManager` 双桶注册 `CrossGuildWarActivity` 与 `CrossGuildWarPlayerActivity`。
2. **战区分组解析与多战区调度**：`ActivityScopeResolver#resolveActiveScopeKeys` 与 `DefaultActivityScopeResolver` 按 `sandbox_cgw -> group_9998`、静态 `zoneOverrides`、`VirtualServerView.seq` 分桶、缺 `seq` 兜底 `group_1` 解析，并保持既有 `OPENTYPE_DATE -> "all"` 与 `OPENTYPE_SERVER_OPEN_DAY -> serverId` 不变；`CrossActivityService` 多战区创建、`VIEW` 期不提前创建、新服 `VirtualServerOpen` 动态归并/新开。
3. **双邮箱零互锁架构、据点争夺与双维排行榜**：Game 侧直读 `player.getGuildId()` 与 `RedisLocalCache(ZONG_MEN_SIMPLE_DATA)` 单向透传（缓存缺失安全降级）；Cross `CrossGuildWarActivity` 在 `activityUid` 单邮箱串行记账、严格大于易主与同分保权、实时刷新战区宗门榜（`totalScore` 降序/`updateTime` 升序/`guildId` 升序）与宗门内成员贡献榜（`score` 降序/`updateTime` 升序/`playerId` 升序），支持分页校验与极大页码空列表不溢出；Game 仅在 Cross 成功记分后递增 `dailyUsedCount`。
4. **宗门锁定、退会/换会边界与三类奖励闭环**：首次有效出征双侧锁定 `lockedGuildId`；换会返 `457` 禁打/禁买/禁领新宗门阶段奖且不因剩余次数亮红点；退会/被踢返 `411` 禁打/禁买但保留原锁定宗门阶段奖与终榜 `Mail 45` 资格；防卫性 `ensureDailyReset()` 与 `NewDay` 刷新；阶梯买次与个人/宗门阶段奖防重；`onEnd()` 归零重算据点 `bonusScore`、锁榜、先 `saveOrThrow` 固化 `rankSettled=true` 再异步发 `Mail 45`（失败回滚并设 30 秒冷却，在线 `periodicDirtySave`/`onNewDay` 与重启自动补结算）；`CLOSE` 期禁打/禁买（`58`），允许查详情/双榜与领阶段奖。
5. **跨期豁免、冷重载与路由自愈**：`PlayerActivityManager` 对 `isCross && isMultiplayer` 豁免 `disposableIds`；`onCrossPeriodChanged` 解绑 `lockedGuildId` 与重置上期状态、`onCrossActivityExpired` 彻底销毁清理；`handleCrossRouteFailure` 同 `uid` 迁移 1 次重试与换期读/写分流；`ActivityHandler#list`/`redPoint` 零同步跨服 RPC。
6. **Live 双进程集群双轨验收套件**：`CrossGuildWarModuleAcceptanceSuite`（`0x1152`）在沙盒战区 `group_9998` 覆盖 `CONTRACT` 与 `MATRIX_SCAN`。

### 1.2 状态流转说明
- **战区活动期流转**：`NONE -> VIEW(不创建 CrossGuildWarActivity 实例) -> START(各战区独立 CrossGuildWarActivity，初始化据点、宗门档、成员表) -> endTime 触发 onEnd() -> CLOSE(归零重算据点 bonusScore、锁 finalGuildRankList、先 saveOrThrow 固化 rankSettled=true 后异步发 Mail 45；失败回滚 rankSettled=false 并置 30 秒冷却，在线/重启补偿；保留查详情/双榜与领个人/宗门阶段奖) -> destroyTime 触发 onDestroy() -> NONE(CAS 摘除 Redis 目录并删库)`。
- **玩家周期与每日次数流转**：全入口前置 `ensureDailyReset()` 对齐 `DateUtil.getDay()` 与 `ensureCrossActivityBinding()`；首次有效出征锁定 `lockedGuildId` 直至 `onCrossPeriodChanged` 换期清空；彻底销毁无新期触发 `onCrossActivityExpired`。

---

## 2. 测试范围与覆盖矩阵

### 2.1 九维覆盖模型检查
| 维度 | 覆盖情况 | 对应 Case |
|---|---|---|
| 初始化与开启 | 覆盖 `ClassManager` 双桶、配置启动/热重载校验、`onStart()`、多战区开启与 `VIEW` 阻断 | `TC-CGW-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`, `TC-CGW-CONFIG-PROTO-AND-LEGACY-REGRESSION` |
| 主流程 | 覆盖 6 条协议 `11000501~11000512`、出征记分抢据点、双榜分页排序、买次、领个人/宗门阶段奖、终榜结算 | `TC-CGW-CONCURRENT-STRONGHOLD-AND-TIE-HOLD`, `TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS`, `TC-CGW-END-BONUS-FLUSH-AND-MAIL-IDEMPOTENCY` |
| 状态流转 | 覆盖 `VIEW -> START -> CLOSE -> DESTROY`、`CLOSE` 期各接口分流、`joinActivity` 只读准入与多周期 `uid1 -> uid2` 重开 | `TC-CGW-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`, `TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS`, `TC-CGW-END-BONUS-FLUSH-AND-MAIL-IDEMPOTENCY`, `TC-CGW-RECOVERY-COLD-RELOAD-AND-MIGRATION` |
| 阶段或分组推进 | 覆盖个人/宗门里程碑逐档解锁、据点占领门槛与霸主加分、`zoneOverrides`、`group_1`/`group_2`/`group_3` 分组与 `VirtualServerOpen` | `TC-CGW-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`, `TC-CGW-CONCURRENT-STRONGHOLD-AND-TIE-HOLD`, `TC-CGW-LIVE-CLUSTER-ACCEPTANCE-SUITE` |
| 追补或补偿 | 覆盖 `saveOrThrow` 失败 30 秒冷却后在线 `periodicDirtySave`/`onNewDay` 与重启跨 `endTime` 补结算、路由迁移 1 次重试、换期只读切新与写拒错打 | `TC-CGW-END-BONUS-FLUSH-AND-MAIL-IDEMPOTENCY`, `TC-CGW-RECOVERY-COLD-RELOAD-AND-MIGRATION` |
| 显示与协议一致性 | 覆盖 `buildActivityInfo()` 状态同步、`list` 去重 1 条 `ID=52`、`redPoint`（含 `CLOSE` 期与换会分支）零 RPC、显式 `RewardInfo` 与 `GoodsUpdatePush` 扣费 | `TC-CGW-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`, `TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS`, `TC-CGW-CONFIG-PROTO-AND-LEGACY-REGRESSION` |
| 副作用与联动（含跨服） | 覆盖 `InMemoryCrossActivityStore#saveOrThrow`、Redis 目录与 `IdCache`、玩家快照 `CborSnappyUtil` 与 `JsonUtil` 冷重载、异步邮件 `45`（零访问 Cross `Guild`） | `TC-CGW-CONCURRENT-STRONGHOLD-AND-TIE-HOLD`, `TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS`, `TC-CGW-END-BONUS-FLUSH-AND-MAIL-IDEMPOTENCY`, `TC-CGW-RECOVERY-COLD-RELOAD-AND-MIGRATION` |
| 边界与异常 | 覆盖 `EX-01`~`EX-06`、无宗门 `411`、换会 `457`、非法据点 `458`、未锁定领宗门奖/查自身成员榜 `459`、分页参数越界 `52`、次数上限 `61`、余额不足 `60`、条件未达 `55`、低等级 `57`、`VIEW`/`CLOSE` `58`、DB 失败回滚 | `TC-CGW-CONCURRENT-STRONGHOLD-AND-TIE-HOLD`, `TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS`, `TC-CGW-END-BONUS-FLUSH-AND-MAIL-IDEMPOTENCY` |
| 回归保护 | 覆盖既有 `Guild(0x40)` 正式查询入口、`OPENTYPE_SERVER_OPEN_DAY`、`CrossWorldBoss(17)` 载体、`FirstCharge`、`SevenDaysSignin`、`ServerOpenRank`、`DaShengLeiTai` 零退化（含路径 A 表征冷重载） | `TC-CGW-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`, `TC-CGW-CONFIG-PROTO-AND-LEGACY-REGRESSION` |

### 2.2 通用五步状态矩阵与特殊约束检查
- **通用五步状态矩阵**（由 `TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS` 与 `TC-CGW-RECOVERY-COLD-RELOAD-AND-MIGRATION` 联合覆盖）：
  1. 全新初始态：初始可用 `dailyFreeTimes=3`，`dailyBoughtCount=0`，`lockedGuildId=0`；
  2. 达到上限/终态：用完次数报 `times_limit(61)`、买满报 `buy_over_limit(108)`、已领里程碑报 `repeat_request(51)`、`CLOSE` 期禁打/禁买报 `not_open(58)`；
  3. 历史满额跨周期冷重载查询：保存后通过 `CborSnappyUtil.decompress` 与 `JsonUtil.parseObjectWithType` 冷重载，跨天/跨期查询反映重置后状态；
  4. 绕过查询直接写操作（`bypassesPriorQuery=true`）：不先调用 `11000501` 或 `list`，直接发起 `11000503`/`11000505`/`11000507` 完成防卫性跨天重置与跨服绑定；
  5. 幂等与重入保护：重复领个人/宗门阶段奖返回 `51`；`onEnd()` 重复调用或重启重载不重发 `Mail 45`。
- **路径决策**：所有 `CHARACTERIZATION` 与持久化冷重载断言全部采用**路径 A**（JUnit 进程内自动化测试方法 + `CborSnappyUtil.decompress` / `JsonUtil.parseObjectWithType`）；同时通过 `CrossGuildWarModuleAcceptanceSuite` 提供路径 A 离线沙盒验证与 Live 双进程集群双轨验收入口。

---

## 3. Case -> 自动化载体映射

| Case ID | 优先级 | 测试类型 | 自动化载体 |
|---|---|---|---|
| `TC-CGW-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE` | P0 | `FUNCTIONAL`, `COMPATIBILITY`, `INTEGRATION` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testTypeDualRegistryAndZoneScope` |
| `TC-CGW-CONCURRENT-STRONGHOLD-AND-TIE-HOLD` | P0 | `FUNCTIONAL`, `CONCURRENCY`, `NEGATIVE`, `BOUNDARY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testConcurrentStrongholdAndTieHold` |
| `TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS` | P0 | `FUNCTIONAL`, `STATE_TRANSITION`, `NEGATIVE`, `IDEMPOTENCY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testGuildLockQuitAndQuotaGuards` |
| `TC-CGW-END-BONUS-FLUSH-AND-MAIL-IDEMPOTENCY` | P0 | `FUNCTIONAL`, `STATE_TRANSITION`, `IDEMPOTENCY`, `RECOVERY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testEndBonusFlushAndMailIdempotency` |
| `TC-CGW-RECOVERY-COLD-RELOAD-AND-MIGRATION` | P0 | `FUNCTIONAL`, `RECOVERY`, `STATE_TRANSITION` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testRecoveryColdReloadAndMigration` |
| `TC-CGW-CONFIG-PROTO-AND-LEGACY-REGRESSION` | P0 | `COMPATIBILITY`, `CHARACTERIZATION`, `NEGATIVE` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testConfigProtoAndLegacyRegression` |
| `TC-CGW-LIVE-CLUSTER-ACCEPTANCE-SUITE` | P1 | `FUNCTIONAL`, `INTEGRATION`, `SECURITY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testLiveClusterAcceptanceSuite` |

---

## 4. 详细测试用例（TC-*）

### TC-CGW-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE: 双桶注册、多战区隔离、VirtualServerOpen 与零 RPC 红点/列表
<!-- meta: { "id": "TC-CGW-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE", "title": "双桶注册、多战区隔离、VirtualServerOpen 与零 RPC 红点/列表", "priority": "P0", "covers": ["BR-01", "BR-05", "EX-06", "AC-02", "DC-01", "DC-02", "DC-08", "DC-09", "DC-15", "DC-18", "DC-19", "DR-01", "DR-02", "TW-01"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testTypeDualRegistryAndZoneScope" } -->

**Given** (前置):
- 初始化 `ClassManager`、`ManagerHelper`（含 `ActivityManager`、`ActivityCrossGuildWarManager`、`MailManager`）及 `InMemoryCrossActivityStore`；
- 构造测试逻辑区服 `S1(seq=1)`、`S2(seq=2)`、`S3(seq=5)` 与缺 `seq` 服 `S_NO_SEQ`，以及 `zoneOverrides="S3:1"` 覆盖分支；构造 `OPENTYPE_DATE` 与 `OPENTYPE_SERVER_OPEN_DAY` 对照配置；
- 初始化 `ActivityStateManager` 为 `START`（及先验证 `VIEW` 期），准备 `>= 10` 级玩家与 `< 10` 级玩家。

**When** (触发):
- 在 `VIEW` 期与 `START` 期分别触发 `CrossActivityService#onLeaderScheduleCheck` 与 `onActivityOpenEvent(52)`；
- 在 `zoneOverrides="S3:1"` 下调用 `DefaultActivityScopeResolver#resolveScopeKey` 与 `resolveActiveScopeKeys`，并对 `OPENTYPE_DATE` 与 `OPENTYPE_SERVER_OPEN_DAY` 配置调用 `resolveScopeKey(cfg, "S1")`；
- 触发 `CrossActivityService#onVirtualServerOpen("S4_seq3")` 与 `onVirtualServerOpen("S5_seq9")`；
- 分别以 `S1`、`S2`、`S3` 玩家请求 `ActivityHandler#list`（`11000001`）、`ActivityHandler#redPoint`（`11000003`）、`ActivityHandler#crossGuildWarInfo`（`11000501`）与 `CrossActivityService#queryActivitySnapshot`；
- 调用 `CrossActivityService#joinActivity` 在 `START`、`CLOSE`、`VIEW` 校验只读准入与脏标。

**Then** (断言):
- `ClassManager` 双桶注册 `CrossGuildWar(18)` 对应的 `CrossGuildWarActivity` 与 `CrossGuildWarPlayerActivity`；
- `VIEW` 期不提前创建活动实例；`START` 期后 `S1`/`S2` 共享同一 `group_1` `uid1`，`S3` 持有独立 `group_2` `uid2`，`S_NO_SEQ` 兜底 `group_1`；配置 `zoneOverrides="S3:1"` 时 `S3` 归入 `group_1`；`VirtualServerOpen` 使 `S4` 复用 `uid1`、`S5` 新建 `group_3`；
- `OPENTYPE_DATE` 映射 `"all"`、`OPENTYPE_SERVER_OPEN_DAY` 映射 `"S1"` 保持不变；
- `joinActivity` 在 `START`/`CLOSE` 返回非空快照、在 `VIEW` 返回 `null` 且不触发 `markDirty()`；
- `ActivityHandler#list` 去重仅返回 1 条 `ID=52` 且 `state` 与 `ActivityStateManager` 一致；`redPoint` 与 `list` 零 Cross RPC；低于 10 级玩家 `hasRed()` 为 `false` 且 `11000501` 返回 `level_not_enough(57)`。

**Cleanup** (清理):
- 清理测试玩家、`RedisCrossActivityDirectory`、`CrossActivityService` 与虚拟服映射。

---

### TC-CGW-CONCURRENT-STRONGHOLD-AND-TIE-HOLD: 多宗门并发攻打据点、同分保权、缓存降级与防作弊拦截
<!-- meta: { "id": "TC-CGW-CONCURRENT-STRONGHOLD-AND-TIE-HOLD", "title": "多宗门并发攻打据点、同分保权、缓存降级与防作弊拦截", "priority": "P0", "covers": ["BR-02", "EX-01", "EX-02", "EX-03", "AC-03", "DC-11", "DC-12", "DC-13", "DC-16", "DC-19", "DR-01", "DR-03", "TW-02"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testConcurrentStrongholdAndTieHold" } -->

**Given** (前置):
- 开启 `group_1` 的 `CrossGuildWarActivity`，准备 2 个宗门共 16 名达标玩家并发攻打据点 `1`；
- 准备 `SimpleGuild` Redis 缓存缺失的玩家、无宗门玩家、非法 `strongholdId`、非法战功（`0`、`-1`、`maxSingleScore + 1`）、低等级玩家及 `VIEW`/`CLOSE` 期状态；
- 准备分页边界参数（`page=0`、`pageSize=101`、超大 `page=999`）及 `11000511` `guildId=0`（有锁定/无锁定）请求。

**When** (触发):
- 使用 `CountDownLatch` 同步释放 16 线程并发通过 `ActivityHandler#crossGuildWarAttack`（`11000503`）攻打据点 `1`；
- 构造同分追平与严格超越场景，并对落库后的 `CrossGuildWarActivity` 经 `JsonUtil.parseObjectWithType` 执行存储重载核对；
- 对 `SimpleGuild` 缓存缺失、无宗门、非法据点、`<=0`/超上限战功、低等级、`VIEW`/`CLOSE` 发起 `11000503`；
- 查询 `11000509` 宗门榜与 `11000511` 成员榜（含排序验证、分页边界 `page=0`/`pageSize=101`/`page=999` 与 `guildId=0` 场景）。

**Then** (断言):
- 个人战功、宗门 `baseScore` 与据点 `strongholdScore` 严格守恒无丢分；达 `occupyMinScore` 首次占领 `captured=true`，同分先达成宗门保权，严格超越才易主；重载后 `CrossGuildWarActivity` 据点霸主与积分一致；
- `SimpleGuild` 缓存缺失自动降级 `"宗门#" + guildId` 正常记分；
- 无宗门返回 `zong_men_not_exist(411)`、非法据点返回 `cross_guild_war_stronghold_invalid(458)`、越界战功返回 `request_parameter_error(52)`、低等级返回 `level_not_enough(57)`、`VIEW`/`CLOSE` 返回 `not_open(58)`，且均不扣 `dailyUsedCount`；
- `11000509` 首条为最高 `totalScore`（同分先达成者在前）、`11000511` 首条为最高个人 `score`（`guildId=0` 默认查锁定/当前宗门，均无时返 `459`），`page<=0` 或 `pageSize>100` 返 `52`，超大 `page` 返回空列表不溢出。

**Cleanup** (清理):
- 关闭线程池并清理玩家与内存 Cross 实例。

---

### TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS: 宗门锁定、换会/退会保权、bypassPriorQuery、阶梯买次、CLOSE 期分流与阶段奖防重
<!-- meta: { "id": "TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS", "title": "宗门锁定、换会/退会保权、bypassPriorQuery、阶梯买次、CLOSE 期分流与阶段奖防重", "priority": "P0", "covers": ["BR-03", "BR-04", "BR-05", "EX-02", "AC-04", "DC-12", "DC-15", "DC-16", "DC-17", "DC-18", "DC-19", "DR-03", "TW-03"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testGuildLockQuitAndQuotaGuards" } -->

**Given** (前置):
- 玩家初始隶属宗门 A，配置跨天旧计数或直接跳过 `11000501`；准备未锁宗门玩家、换至宗门 B 玩家、退会（`guildId=0`）玩家、零贡献玩家及足够/不足购买货币；
- 准备 `CLOSE` 期活动状态及 `hasRed()` 判定夹具（`START` 换会冲突、`CLOSE` 有/无未领阶段奖）。

**When** (触发):
- 跳过 11000501 直接发起 `11000503` / `11000507` / `11000505` 验证 `bypassesPriorQuery` 防卫性重置与绑定；
- 宗门 A 首次出征锁定 `lockedGuildId=A`，随后分别模拟更换至宗门 B（检验出征/买次与 `hasRed()`）与退会；
- 测试阶梯买次（余额不足 `60`、连续买满验证 `GoodsUpdatePush` 净扣费、超上限 `108`）、耗尽次数再打 `61`；
- 测试未锁定领宗门奖 `459`、未达标领个人/宗门奖 `55`、达标领取个人奖(`rewardType=1`)与宗门奖(`rewardType=2`)显式 `rewards` 及重复领取 `51`；
- 切换至 `CLOSE` 期：验证 `11000507` 买次拒 `58`、`11000501`（含 `strongholdBonusScore`）/`11000505`/`11000509`/`11000511` 放行，以及 `hasRed()` 在 `CLOSE` 期有/无未领阶段奖的亮灭；
- 强制保存并通过 `CborSnappyUtil.decompress` 冷重载 `CrossGuildWarPlayerActivity` 校验持久化字段。

**Then** (断言):
- `bypassesPriorQuery` 自动完成跨天重置与跨服绑定；
- 换至宗门 B 后出征/买次返回 `457`、不可领新宗门阶段奖且 `hasRed()` 不因剩余次数亮红点；
- 退会后出征/买次返回 `411`，但仍可成功领取个人战功目标奖与原锁定宗门 A 已达标阶段奖；
- `times_limit(61)`、`resource_not_enough(60)`、`condition_check_error(55)`、`buy_over_limit(108)`、`repeat_request(51)`、`459`、`CLOSE` 期 `11000507` `not_open(58)` 精确匹配；`11000506` 返回非空 `rewards`，`11000508` 净扣费匹配 `buyCosts`；
- `CborSnappyUtil.decompress` 冷重载后 `lastResetDay`、`dailyUsedCount`、`dailyBoughtCount`、`lockedGuildId`、`claimedPersonalMilestoneIds`、`claimedGuildMilestoneIds` 与货币净变完全一致。

**Cleanup** (清理):
- 清理测试玩家与内存 Cross 实例。

---

### TC-CGW-END-BONUS-FLUSH-AND-MAIL-IDEMPOTENCY: onEnd() 霸主加分、锁榜、saveOrThrow 回滚、在线/重启补偿与异步 Mail(45) 幂等
<!-- meta: { "id": "TC-CGW-END-BONUS-FLUSH-AND-MAIL-IDEMPOTENCY", "title": "onEnd() 霸主加分、锁榜、saveOrThrow 回滚、在线/重启补偿与异步 Mail(45) 幂等", "priority": "P0", "covers": ["BR-04", "BR-05", "EX-05", "AC-04", "DC-10", "DC-11", "DC-14", "DC-19", "DR-04", "TW-04"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testEndBonusFlushAndMailIdempotency" } -->

**Given** (前置):
- 构建占领据点的宗门 A、B（含正常达标成员、已退会达标成员与低贡献成员），注入捕获 `CrossGuildWarMailSender` 与 `InMemoryCrossActivityStore`。

**When** (触发):
- 先置 `store.setFailNextSave(true)` 并触发 `onEnd()`；
- 恢复 `store.setFailNextSave(false)`，先在 30 秒冷却期内触发 `periodicDirtySave()`，再推进虚拟时间跨过 30 秒冷却分别验证在线 `periodicDirtySave()` / `onNewDay()` 自动调用 `compensateEndSettlement()`，以及重启重载跨过 `endTime` 路径；
- 对持久化后的 `t_game_activity` 数据通过 `JsonUtil.parseObjectWithType` 冷重载 `CrossGuildWarActivity`，再重复触发 `onEnd()` 与 `compensateEndSettlement()`。

**Then** (断言):
- `onEnd()` 失败时回滚 `rankSettled == false`、设置 `nextSettleRetryTime` 且发送 `0` 封邮件；
- 冷却期内不重复刷库；冷却到期后 `compensateEndSettlement()` 仅加 1 次据点 `bonusScore`、按 `finalTotalScore` 锁定 `finalGuildRankList`、`rankSettled == true` 落盘；
- 仅向满足 `score >= minParticipateScore` 的锁定成员（含已退会成员）异步各发 1 封 `Mail(45)`，零访问 Cross `Guild`；重复 `onEnd()` 或重载不重发邮件；
- `JsonUtil.parseObjectWithType` 冷重载后 `rankSettled == true`、`finalGuildRankList` 与 `strongholdBonusScore` 完整保留。

**Cleanup** (清理):
- 恢复虚拟时间与内存存储。

---

### TC-CGW-RECOVERY-COLD-RELOAD-AND-MIGRATION: 停服保存、JSON/CBOR 冷重载、路由迁移重试与换期解绑
<!-- meta: { "id": "TC-CGW-RECOVERY-COLD-RELOAD-AND-MIGRATION", "title": "停服保存、JSON/CBOR 冷重载、路由迁移重试与换期解绑", "priority": "P0", "covers": ["BR-05", "EX-04", "EX-05", "AC-05", "DC-02", "DC-11", "DC-15", "DC-16", "DC-19", "TW-05"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testRecoveryColdReloadAndMigration" } -->

**Given** (前置):
- 玩家已完成出征锁定 `lockedGuildId`、累计战功与领奖；Cross 侧已记录据点占领与宗门/成员排行；
- 准备 `CborSnappyUtil` 与 `JsonUtil` 冷重载路径，以及节点迁移 `IdCache` 失效夹具与新周期 `uid2`。

**When** (触发):
- 执行 `CrossActivityService#saveAll(true)` 并经 `JsonUtil.parseObjectWithType` 冷重载 `CrossGuildWarActivity`；对玩家快照执行 `CborSnappyUtil.decompress` 冷重载 `CrossGuildWarPlayerActivity`；
- 模拟同 `uid1` 节点迁移抛出 `CrossActivityRouteMissingException` 发起协议请求；
- 销毁 `uid1` 并开启新周期 `uid2`（先验证 `disposableIds` 豁免），先不刷新详情直接发写请求与只读请求。

**Then** (断言):
- `JsonUtil` 冷重载后 `strongholds`、`guilds`、榜单索引完整且 `nextSettleRetryTime == 0`；`CborSnappyUtil` 冷重载后 `lockedGuildId`、`claimedPersonalMilestoneIds`、`claimedGuildMilestoneIds` 与出征次数精确保留；
- 同 `uid1` 迁移驱逐局部 `IdCache` 并单次重试成功；
- 换期生成 `uid2` 后，只读查询切新期成功，写请求拒绝跨期错打，随后触发 `onCrossPeriodChanged` 解绑 `lockedGuildId=0`、清空上期战功与领奖记录且老玩家可正常重开新期；彻底销毁无新期时 `onCrossActivityExpired` 清空绑定。

**Cleanup** (清理):
- 清理测试玩家、Redis 目录与虚拟服映射。

---

### TC-CGW-CONFIG-PROTO-AND-LEGACY-REGRESSION: 配置/协议强校验与既有系统表征冷重载回归（CHARACTERIZATION）
<!-- meta: { "id": "TC-CGW-CONFIG-PROTO-AND-LEGACY-REGRESSION", "title": "配置/协议强校验与既有系统表征冷重载回归（CHARACTERIZATION）", "priority": "P0", "covers": ["BR-06", "EX-06", "AC-01", "DC-01", "DC-03", "DC-04", "DC-05", "DC-06", "DC-07", "DC-19", "DR-02", "DR-05", "TW-06"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testConfigProtoAndLegacyRegression" } -->

**Given** (前置):
- 加载 `ActivityCrossGuildWarManager`、`ActivityManager`、`MailManager` 与既有 `FirstCharge(10)`、`SevenDaysSignin(12)`、`ServerOpenRank(41)`、`GuildSystem_0x40`、`CrossWorldBoss(17)` 载体；
- 构造无效配置分支（`buyCosts` 长度不足、`100701` 公会资产、越界分段、非法奖励 ID）。

**When** (触发):
- 校验 `PbProtocol` 注册 `11000501~11000512`、`ActivityCrossGuildWarConfig` 20 字段、`Activity(52)` 与 `Mail(45)` 存在性，并执行 `CrossGuildWarConfigValidator#validateAll()` 正/负向校验与热重载回调；
- 不先调用 `ActivityHandler#list`（`bypassesPriorQuery=true`），直接触发既有活动写/重置入口（`FirstCharge`/`SevenDaysSignin` 购买或领取、`NewDay`），再调用 `ActivityHandler#list(11000001)` 与 `ActivityHandler#redPoint(11000003)`，随后经 `CborSnappyUtil.decompress` 冷重载验证既有活动状态；
- 通过 `GuildHandler(0x40)` 正式查询入口（如公会列表/信息查询）验证 `GuildSystem_0x40` 在 `CrossGuildWar` 启用下零阻塞、零异常；核对 `CrossWorldBoss(17)` 枚举/XML/号段保持原样。

**Then** (断言):
- `CrossGuildWarConfigValidator` 正向通过、负向精准抛 `IllegalStateException` 拦截；`11000501~11000512`、`Activity(52)`、`Mail(45)` 与 `ActivityCrossGuildWarConfig` 20 字段就绪；
- 既有 `FirstCharge`、`SevenDaysSignin`、`ServerOpenRank` 经 `CborSnappyUtil.decompress` 冷重载后行为与基线完全一致（`UNCHANGED`）；
- `GuildSystem_0x40` 正式查询回包正常、`CrossWorldBoss(17)` 号段及行为零回归；配合 `Task Run` 回归既有 `CrossActivityAndDualBindingTest` 等基线套件。

**Cleanup** (清理):
- 清理测试玩家与临时配置夹具。

---

### TC-CGW-LIVE-CLUSTER-ACCEPTANCE-SUITE: 双轨模块验收套件（CrossGuildWarModuleAcceptanceSuite）沙盒隔离与离线契约/矩阵闭环
<!-- meta: { "id": "TC-CGW-LIVE-CLUSTER-ACCEPTANCE-SUITE", "title": "双轨模块验收套件（CrossGuildWarModuleAcceptanceSuite）沙盒隔离与离线契约/矩阵闭环", "priority": "P1", "covers": ["BR-06", "AC-06", "DC-01", "DC-06", "DC-08", "DC-12", "DC-13", "DC-16", "DC-19"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java#testLiveClusterAcceptanceSuite" } -->

**Given** (前置):
- 初始化 `ModuleAcceptanceEngine`（`0x1152`）并设置为 `RunMode.DEV` 与 `InMemoryCrossActivityStore`。

**When** (触发):
- 执行 `ModuleAcceptanceEngine.getInstance().runSuite(0x1152, AcceptanceRunMode.ALL, null, 100, false)`；
- 切换至 `RunMode.PRODUCTION` 调用 `ACTION_ACCEPTANCE_RESET` 验证硬阻断。

**Then** (断言):
- `DefaultActivityScopeResolver.resolveScopeKey(52, "sandbox_cgw")` 固定返回 `"group_9998"`；
- `ModuleAcceptanceReport.failedCount == 0`、`contractPassedCount > 0`、`matrixPassedCount > 0`；
- `RunMode.PRODUCTION` 下 `ACTION_ACCEPTANCE_RESET` 返回 `50`（`not_open` / 生产硬阻断）。

**Cleanup** (清理):
- 恢复 `RunMode.DEV` 并清理沙盒玩家与 `group_9998` 实例。
