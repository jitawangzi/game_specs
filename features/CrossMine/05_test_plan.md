# CrossMine 测试计划（cross-mine-v1）

- **Feature**: `CrossMine`
- **TaskId**: `cross-mine-v1`（T4，`LEGACY_EXTENSION`）
- **需求基线**: `.ai-workspace/specs/features/CrossMine/01_server_rules.md`（`BR-01`~`BR-06`、`EX-01`~`EX-05`、`AC-01`~`AC-04`）
- **设计契约**: `.ai-workspace/specs/features/CrossMine/06_design_contract.md`（`DC-01`~`DC-08`、`DR-01`~`DR-02`、`TW-01`~`TW-02`）
- **行为影响**: `.ai-workspace/specs/features/CrossMine/04_change_impact.json`

---

## 1. 测试范围与 Case 映射

| Case ID | 优先级 | 测试类型 | 自动化载体 |
|---|---|---|---|
| `TC-CM-TYPE-REGISTRY-AND-ZONE-SCOPE` | P0 | `FUNCTIONAL`, `COMPATIBILITY`, `INTEGRATION` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testTypeRegistryAndZoneScope` |
| `TC-CM-OCCUPY-PROTECT-SINGLE-MINE` | P0 | `FUNCTIONAL`, `CONCURRENCY`, `NEGATIVE`, `BOUNDARY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testOccupyProtectAndSingleMine` |
| `TC-CM-CLAIM-PLUNDER-AND-DAILY-BUY` | P0 | `FUNCTIONAL`, `STATE_TRANSITION`, `NEGATIVE`, `IDEMPOTENCY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testClaimPlunderAndDailyBuy` |
| `TC-CM-END-SETTLE-MAIL-IDEMPOTENCY` | P0 | `FUNCTIONAL`, `STATE_TRANSITION`, `IDEMPOTENCY`, `RECOVERY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testEndSettleMailIdempotency` |
| `TC-CM-RECOVERY-COLD-RELOAD-AND-PERIOD` | P0 | `FUNCTIONAL`, `RECOVERY`, `STATE_TRANSITION` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testRecoveryColdReloadAndPeriod` |
| `TC-CM-CONFIG-PROTO-AND-LEGACY-REGRESSION` | P0 | `COMPATIBILITY`, `CHARACTERIZATION`, `NEGATIVE` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testConfigProtoAndLegacyRegression` |
| `TC-CM-LIVE-CLUSTER-ACCEPTANCE-SUITE` | P1 | `FUNCTIONAL`, `INTEGRATION`, `SECURITY` | `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testLiveClusterAcceptanceSuite` |

---

## 2. 详细测试用例（TC-*）

### TC-CM-TYPE-REGISTRY-AND-ZONE-SCOPE: 双桶注册、战区隔离、等级门禁与零 RPC 红点/列表
<!-- meta: { "id": "TC-CM-TYPE-REGISTRY-AND-ZONE-SCOPE", "title": "双桶注册、战区隔离、等级门禁与零 RPC 红点/列表", "priority": "P0", "covers": ["BR-01", "BR-05", "AC-01", "DC-01", "DC-02", "DC-05", "DR-02", "TW-01", "INV-CM-05"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testTypeRegistryAndZoneScope" } -->

- **Given**: 初始化 `ClassManager`、`ActivityManager`、`ActivityCrossMineManager`、`MailManager`、`InMemoryCrossActivityStore` 及多战区区服视图（`S1(seq=1)`、`S2(seq=5)`、`sandbox_cm`），准备 `< 10` 级玩家与 `>= 10` 级玩家。
- **When**: 触发 `CrossActivityService#onLeaderScheduleCheckForConfig` 创建 `Activity ID=53` 战区实例；调用 `DefaultActivityScopeResolver#resolveScopeKey`；调用 `ActivityHandler#list`（`11000001`）、`ActivityHandler#redPoint`（`11000003`）、跨天未写入时的 `hasRed()` 归一化检查、以及 `< 10` 级玩家发起 `11000601`。
- **Then**:
  - `ClassManager` 双桶分别存在 `CrossMineActivity` 与 `CrossMinePlayerActivity`；
  - `S1` 归入 `group_1`，`S2` 归入 `group_2`，`sandbox_cm` 归入 `group_9997`（与 `CrossWorldBoss` `group_9999` 隔离）；
  - 列表去重仅展示 1 条 `ID=53` 记录，红点跨天纯本地只读归一化且不发阻塞 RPC，`< 10` 级玩家被 `level_not_enough(57)` 拦截。
- **载体**: `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testTypeRegistryAndZoneScope`

### TC-CM-OCCUPY-PROTECT-SINGLE-MINE: 并发抢占、保护期拦截、单人单矿切换、战力相等与战败扣次
<!-- meta: { "id": "TC-CM-OCCUPY-PROTECT-SINGLE-MINE", "title": "并发抢占、保护期拦截、单人单矿切换、战力相等与战败扣次", "priority": "P0", "covers": ["BR-02", "BR-03", "EX-01", "EX-02", "AC-02", "DC-03", "DC-06", "DC-07", "INV-CM-01", "INV-CM-02"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testOccupyProtectAndSingleMine" } -->

- **Given**: 战区 `CrossMineActivity` 处于 `START` 期，准备玩家 A（高战力）、B（中战力）、C（低战力）、D（与 B 战力相等）。
- **When**:
  - B 传入非法 `mineId=999` 调 `11000603`；B 抢占无主矿 `1` 后再次挑战矿 `1`；
  - 保护期内 A 挑战矿 `1`；过保护期后 C（战败）挑战矿 `1`；D（战力等于 B）挑战矿 `1`；
  - 多线程并发挑战同一矿脉（以及同玩家重入抢占不同矿脉）；A 抢占矿 `1`（零产出被抢不发空邮 vs 有产出被抢按 `plunderPermille` 掠夺并发保底邮 `46`）后再抢占无主矿 `2`；
  - 对玩家数据执行 `CborSnappyUtil.decompress` 冷重载。
- **Then**:
  - 非法 `mineId` 报 `461`、自占报 `462`、保护期报 `463` 均不扣次；C 战败扣 1 次且矿主仍为 B；`attackerPower == targetPower` 时 D 胜出；
  - 并发下无双占与双花；零产出被抢不发空邮，有产出被抢 `11000604` 显式返回 `RewardInfo`（`notify=false`）且原矿主收保底邮 `46`；
  - A 占矿 `2` 后矿 `1` 自动释放（`INV-CM-01`），战报 `11000609` 倒序且上限 50 条，冷重载后次数与积分一致。
- **载体**: `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testOccupyProtectAndSingleMine`

### TC-CM-CLAIM-PLUNDER-AND-DAILY-BUY: 绕过查询直接写、线性收获/撤离、464/465/52边界、跨天刷新与阶梯买次
<!-- meta: { "id": "TC-CM-CLAIM-PLUNDER-AND-DAILY-BUY", "title": "绕过查询直接写、线性收获/撤离、464/465/52边界、跨天刷新与阶梯买次", "priority": "P0", "covers": ["BR-04", "BR-05", "EX-01", "EX-03", "AC-02", "DC-03", "DC-06", "DC-07", "INV-CM-04"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testClaimPlunderAndDailyBuy" } -->

- **Given**: 玩家带有昨日满额已用/已购次数跨天，且不先调 `11000601` 直接发起写操作（`bypassesPriorQuery=true`）。
- **When**:
  - 直接发起 `11000603` 占矿并验证跨天自动重置；未占矿调 `11000605`；占矿不满 1 分钟调 `11000605(actionType=1)` 与 `actionType=2`（零产出撤离）及非法 `actionType=99`；
  - 推进 10 分钟收获（`actionType=1`），再推进超过 `maxHoldMinutes` 调 `actionType=1` 验证自动释放矿位；连续二次撤离；
  - 耗尽免费+已购次数后继续挑战；买次验证 3 档阶梯消耗（`50/100/150` 元宝 `100001`）、余额不足拦截、超限 `108`；执行 `CborSnappyUtil.decompress` 冷重载与 `receive(1)` 拦截。
- **Then**:
  - 未占矿报 `464`、零产出收获报 `465`、非法 `actionType` 报 `52`、二次撤离报 `464`；零产出撤离允许释放矿位且不发空邮；满 `maxHoldMinutes` 收获后自动释放矿位；
  - `PlayerHelper.addResources(..., false)` 入账且 `11000606` 显式返回 `RewardInfo`；买次阶梯扣费与限购拦截精确，冷重载后状态完整。
- **载体**: `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testClaimPlunderAndDailyBuy`

### TC-CM-END-SETTLE-MAIL-IDEMPOTENCY: CLOSE只读/拒写、惰性期满释放、onEnd强刷回滚、幂等发邮与排行Tie-breaker
<!-- meta: { "id": "TC-CM-END-SETTLE-MAIL-IDEMPOTENCY", "title": "CLOSE只读/拒写、惰性期满释放、onEnd强刷回滚、幂等发邮与排行Tie-breaker", "priority": "P0", "covers": ["BR-04", "EX-01", "EX-04", "AC-03", "DC-03", "DC-06", "DR-01", "INV-CM-03", "INV-CM-05"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testEndSettleMailIdempotency" } -->

- **Given**: 战区矿脉有多名玩家占领并产生同分与不同分采集积分；注入测试 `CrossMineMailSender` 与 `InMemoryCrossActivityStore`。
- **When**:
  - 推进时间超过 `maxHoldMinutes` 触发惰性释放；
  - 注入 `setFailNextSave(true)` 触发 `onEnd()`，检查 `periodicDirtySave` 在 `CLOSE && !finalSettled` 期间不误清脏标；随后恢复存储并调用 `compensateEndSettlement()` 与重复 `onEnd()`；
  - 在 `CLOSE` 期发起 `11000603`/`11000605`/`11000607`（拒写）与 `11000601`/`11000609`/`1100060b`（只读查榜，含 `page<1`/`pageSize` 钳位、越界尾页、未上榜 `rank=0` 及同分按 `updateTime` 升序 Tie-breaker）；检查 JSON 持久化冷重载。
- **Then**:
  - `onEnd()` 落库失败回滚 `finalSettled=false` 且保留 `pendingEndNodeRewards` 不发邮；补偿重试落库成功后异步发放矿脉收益与排行邮件 `ID=46` 仅一次；
  - `CLOSE` 期写请求全部拒绝，查榜只读 `finalRankList` 且排序 Tie-breaker 与分页钳位精确，JSON 冷重载后 `finalSettled=true` 保持幂等。
- **载体**: `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testEndSettleMailIdempotency`

### TC-CM-RECOVERY-COLD-RELOAD-AND-PERIOD: 快照冷重载、跨期/空窗重绑、旧uid防错打397与路由缺失不降级
<!-- meta: { "id": "TC-CM-RECOVERY-COLD-RELOAD-AND-PERIOD", "title": "快照冷重载、跨期/空窗重绑、旧uid防错打397与路由缺失不降级", "priority": "P0", "covers": ["BR-05", "EX-05", "AC-03", "DC-06", "DC-07", "DR-02", "INV-CM-05"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testRecoveryColdReloadAndPeriod" } -->

- **Given**: 玩家已绑定第 1 期 `uid1` 并累积 `myTotalScore` 与 `dailyUsedCount`。
- **When**:
  - 执行 `PlayerHelper.saveClientCache` 并通过 `CborSnappyUtil.decompress` + `JsonUtil.parseObjectWithType` 冷重载玩家快照；
  - 执行 `CrossMineActivity` JSON 冷重载与 `afterLoadFromDb()`（含配置增删矿脉兼容及 `CLOSE && !finalSettled` 仅打 warn 不在锁外主动结算）；
  - 模拟同 `uid` 节点迁移路由失效（重试 1 次成功）、路由彻底缺失（抛 `CrossActivityRouteMissingException` 不降级 `LoadBalancer` 不扣次）、持旧 `uid1` 向换期实例写操作（报 `397` 不污染 `uid2`），以及 `onCrossPeriodChanged` 与 `onCrossActivityExpired -> onCrossActivityBound` 空窗重绑。
- **Then**:
  - 冷重载后玩家与矿脉状态完整恢复；路由彻底缺失抛异常不降级不扣次；旧 `uid1` 拒写不污染 `uid2`；换期与空窗重绑均正确清空上期 `myTotalScore` 并同步新期时间窗口。
- **载体**: `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testRecoveryColdReloadAndPeriod`

### TC-CM-CONFIG-PROTO-AND-LEGACY-REGRESSION: 配置校验、热重载注册与旧活动表征冷重载回归
<!-- meta: { "id": "TC-CM-CONFIG-PROTO-AND-LEGACY-REGRESSION", "title": "配置校验、热重载注册与旧活动表征冷重载回归", "priority": "P0", "covers": ["BR-01", "AC-01", "DC-01", "DC-04", "INV-CM-04"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testConfigProtoAndLegacyRegression" } -->

- **Given**: 加载 `ActivityCrossMineManager`、`ActivityManager`、`MailManager` 及既有代表旧活动 `FirstCharge`、`CrossWorldBoss`（`ID=51`）。
- **When**:
  - 执行 `CrossMineConfigValidator.validateAll()` 并验证热重载回调注册，构造含自动开箱道具 `200001`、跨服公会资产 `100701`、溢出 `outputPerMinutes * maxHoldMinutes` 的非法配置验证拦截；
  - 对 `FirstCharge` 执行不先查询直接触发写入口并经 `CborSnappyUtil.decompress` 冷重载表征测试；同时触发 `CrossWorldBoss`（`ID=51`）查询/作用域校验与 `ModuleAcceptanceEngine` `0x11` 套件存在性检查。
- **Then**:
  - 合法全表校验通过，非法配置全部被明确异常拦截；
  - 既有 `FirstCharge` 写入口与冷重载表征通过，`CrossWorldBoss`（`ID=51`, `group_9999`, `0x11`）与 `CrossGuildWar`（`ID=52`, `group_9998`, `0x1152`）行为与号段零退化。
- **载体**: `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testConfigProtoAndLegacyRegression`

### TC-CM-LIVE-CLUSTER-ACCEPTANCE-SUITE: 双轨验收套件（CONTRACT + MATRIX_SCAN）与面板检查
<!-- meta: { "id": "TC-CM-LIVE-CLUSTER-ACCEPTANCE-SUITE", "title": "双轨验收套件（CONTRACT + MATRIX_SCAN）与面板检查", "priority": "P1", "covers": ["BR-06", "AC-04", "DC-08", "TW-02", "INV-CM-01", "INV-CM-02"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testLiveClusterAcceptanceSuite" } -->

- **Given**: 注册 `CrossMineModuleAcceptanceSuite`（`0x1153`）至 `ModuleAcceptanceEngine`；存在 `gm-console/panels/cross_mine.html`。
- **When**: 以 `AcceptanceRunMode.ALL` 运行 `crossMine` 套件，覆盖 6 座矿脉（`mineIds=1..6`）、3 档买次消耗（`50/100/150`）、4 档排行区间与全量 `ActivityCrossMineConfig` `MATRIX_SCAN`；另通过 `gm-panel-check` 校验 `cross_mine.html` 元数据与三主题语法。
- **Then**: 全部分支与矩阵行返回 `PASSED`，沙盒战区 `group_9997` 清理干净不污染真实战区。
- **载体**: `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java#testLiveClusterAcceptanceSuite`
