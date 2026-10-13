# CaravanGuard 测试计划

> 本文件先锁定车队类型扩展所共享的旧 PVP 分发行为，再登记后续实现任务的功能与故障注入载体。旧类型表征必须在生产代码变化前先绿，后续实现后保持不变并再次回归。

## TC-PVP-LEGACY-ARENA 竞技场旧分发保持不变

<!-- meta: { "id": "TC-PVP-LEGACY-ARENA", "title": "竞技场旧分发保持不变", "covers": ["DR-1.1", "TW-1.8"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanPvpLegacyCharacterization.java#testArenaLegacyNullGuardAndColdReload", "testTypes": ["CHARACTERIZATION"], "entryPointIds": ["ARENA_GET_OPPONENT", "ARENA_CHALLENGE_OPPONENT"], "variantKeys": ["竞技场_4"], "facetIds": ["QUERY", "MUTATE", "PERSIST", "RESET", "SERIALIZE"], "bypassesPriorQuery": false, "invariantIds": ["INV-PVP-LEGACY-UNTOUCHED"] } -->

- Given: 正式 GM fixture 创建跨 JVM 唯一的双方玩家；防守方编队先用真实哨卫配置解析出正数 XLS ID，再移除主战哨卫实体；攻击方竞技场次数与检查时间被置为跨天旧值。
- When: 先经 `ARENA_GET_OPPONENT` 观察，再重新置入跨天旧状态并经 `ARENA_CHALLENGE_OPPONENT` 发起正式挑战；本 Case 不声明绕过首次查询。
- Then: 正式响应成功且产生战报；旧哨卫空值分支继续执行；Mongo 冷读的可用次数等于协议响应并体现懒重置后扣减一次。
- Cleanup: 在跨进程测试锁内恢复竞技场全局开关与开放时间，并删除玩家、编队、PVP 缓存、竞技场排行及回放键。
- 载体: `src/test/game/caravanguard/TestCaravanPvpLegacyCharacterization.java#testArenaLegacyNullGuardAndColdReload`

## TC-PVP-LEGACY-STARCRAFT 星际争霸旧分发保持不变

<!-- meta: { "id": "TC-PVP-LEGACY-STARCRAFT", "title": "星际争霸旧分发保持不变", "covers": ["DR-1.1", "TW-1.8"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanPvpLegacyCharacterization.java#testStarCraftLegacyBypassQueryAndColdReload", "testTypes": ["CHARACTERIZATION"], "entryPointIds": ["SC_BATTLE", "SC_BATTLE_MAIN_SCREEN", "SC_FIGHT_INFO", "SC_PLAYER_BATTLE_DETAIL"], "variantKeys": ["星际争霸_2"], "facetIds": ["QUERY", "MUTATE", "PERSIST", "SERIALIZE"], "bypassesPriorQuery": true, "invariantIds": ["INV-PVP-LEGACY-UNTOUCHED"] } -->

- Given: 全新场景通过项目正式 fixture 创建跨 JVM 唯一的攻击方、防守方及真实备用防守玩家、活动期号与军团，并以现有 DAO 原语建立双方匹配、成员记录、101 防守编队及“XLS ID 可解析但主战实体缺失”的哨卫状态；备用成员保持存活，避免单成员全灭复活重置本次攻击状态。
- When: 场景第一条业务协议就是 `SC_BATTLE`；战后才依次经 `SC_BATTLE_MAIN_SCREEN`、`SC_FIGHT_INFO` 观察并经 `SC_PLAYER_BATTLE_DETAIL` 回放。
- Then: 战斗与回放协议成功；旧哨卫空值分支继续执行；根据正式响应 `fight.win` 锁定现有首存顺序：防守胜时 Mongo 冷读 `energy == defEnergy` 且 `1 <= energy < Arrange energy`，进攻胜时 Mongo 冷读 `energy == defEnergy == 0`，两支的 Mongo 首存均保持 `atked=0`；正式 Redis-first getter 重载的最终实体均为 `atked=1` 且 `energy == defEnergy`。
- Cleanup: 在跨进程测试锁内恢复原 StarCraft 活动，删除玩家、军团、成员、编队、PVP 缓存、战斗信息及回放键。
- 载体: `src/test/game/caravanguard/TestCaravanPvpLegacyCharacterization.java#testStarCraftLegacyBypassQueryAndColdReload`

## TC-CARAVAN-PVP-FUNCTIONAL 车队快照缺失声明哨卫时失败关闭

<!-- meta: { "id": "TC-CARAVAN-PVP-FUNCTIONAL", "title": "车队快照缺失声明哨卫时失败关闭", "covers": ["DR-1.1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanPvpSnapshot.java#testCaravanSnapshotMissingDeclaredGuardFailsClosed", "testTypes": ["FUNCTIONAL"], "entryPointIds": ["PVPSimulationHelper#doSomeFights"], "variantKeys": ["CARAVAN_PVP"], "facetIds": ["VALIDATE", "MUTATE", "SERIALIZE"], "invariantIds": [] } -->

- Given: 车队战斗快照声明了哨卫 UUID，但持久化快照缺少对应哨卫实体。
- When: 通过车队正式战斗入口解析并执行快照。
- Then: 失败关闭且不产生战斗结果、奖励或状态扣减。
- Cleanup: 删除快照与测试车队数据。
- 载体: `src/test/game/caravanguard/TestCaravanPvpSnapshot.java#testCaravanSnapshotMissingDeclaredGuardFailsClosed`

## TC-CARAVAN-SNAPSHOT-IMMUTABLE 发车快照不受防守方实时养成变更污染

<!-- meta: { "id": "TC-CARAVAN-SNAPSHOT-IMMUTABLE", "title": "发车快照不受防守方实时养成变更污染", "covers": ["BR-4", "AC-8", "DC-1.3", "DC-3.2", "DR-1.1", "TW-1.4"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanPvpSnapshot.java#testCaravanSnapshotRemainsImmutableAfterLiveUpgrade", "testTypes": ["FUNCTIONAL", "INTEGRATION"], "entryPointIds": ["CARAVAN_START_ESCORT", "CARAVAN_ROB_OPPONENT"], "variantKeys": ["CARAVAN_PVP"], "facetIds": ["INIT", "VALIDATE", "MUTATE", "PERSIST", "SERIALIZE"], "invariantIds": ["INV-CARAVAN-SNAPSHOT-IMMUTABLE"] } -->

- Given: 防守方通过正式发车入口固化战机、装备、哨卫与属性快照，随后大幅修改 live 战机、装备与哨卫养成。
- When: 攻击方通过正式抢夺入口执行 `CARAVAN_PVP`。
- Then: 战斗输入严格等于发车时旧快照；Mongo 冷读防守方 Player/Guard/formation 不因离线推演被写回。
- Cleanup: 删除车队、快照、战斗日志及双方玩家测试数据。
- 载体: `src/test/game/caravanguard/TestCaravanPvpSnapshot.java#testCaravanSnapshotRemainsImmutableAfterLiveUpgrade`

## TC-CARAVAN-ROB-RECOVERY 掠夺持有车锁同步推演计次扣车发奖并写战报

<!-- meta: { "id": "TC-CARAVAN-ROB-RECOVERY", "title": "掠夺持有车锁同步推演计次扣车发奖并写战报", "covers": ["BR-6", "BR-7", "DC-3.1", "DC-4.2", "DR-1.2", "DR-1.4", "TW-1.5", "TW-1.7"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanRobStateMachine.java#testRobVictoryHoldsLockDeductsCarGrantsRewardAndSavesLog", "testTypes": ["FUNCTIONAL", "CONCURRENCY"], "faultInjection": true, "entryPointIds": ["CARAVAN_ROB_OPPONENT"], "facetIds": ["VALIDATE", "MUTATE", "PERSIST", "COMPENSATE"], "invariantIds": ["INV-ROB-RECOVERABLE", "INV-ROB-CAR-LOCKED", "INV-ROB-DAILY-QUOTA"] } -->

- Given: 目标镖车处于 RUNNING 状态，攻击方今日掠夺次数未达上限。
- When: 攻击方发起掠夺请求，全程持有 30 秒车锁，完成同步推演、计次、CAS 扣减物资、发放战利品。
- Then: 攻击方今日掠夺次数+1，镖车物资正确扣减，战利品发放成功，战报记为 SUCCESS。
- Cleanup: 释放车锁，删除抢夺与战报测试数据。
- 载体: `src/test/game/caravanguard/TestCaravanRobStateMachine.java#testRobVictoryHoldsLockDeductsCarGrantsRewardAndSavesLog`

## TC-CARAVAN-REWARD-BOUNDARY 领奖重复请求不得二次发奖且CLAIMING重试防双领

<!-- meta: { "id": "TC-CARAVAN-REWARD-BOUNDARY", "title": "领奖重复请求不得二次发奖且CLAIMING重试防双领", "covers": ["BR-7", "EX-9", "AC-12", "DC-4.3", "TW-1.9"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanClaimRecovery.java#testRepeatedClaimSameCarDoesNotGrantTwice", "testTypes": ["RECOVERY", "FUNCTIONAL"], "faultInjection": true, "entryPointIds": ["CARAVAN_CLAIM_REWARD"], "facetIds": ["QUERY", "MUTATE", "PERSIST", "COMPENSATE", "SERIALIZE"], "invariantIds": ["INV-COMMAND-COST-ATOMIC"] } -->

- Given: 同一辆车在领奖成功或处于 CLAIMING 状态时收到重复领奖请求。
- When: 玩家再次发起领奖请求。
- Then: 已经领奖成功的请求拒绝二次发奖；处于 CLAIMING 状态的请求跳过发奖逻辑推进终态并复位槽位，严格杜绝重复发奖。
- Cleanup: 删除测试车与玩家数据。
- 载体: `src/test/game/caravanguard/TestCaravanClaimRecovery.java#testRepeatedClaimSameCarDoesNotGrantTwice`

## TC-CARAVAN-CLAIM-RECOVERY 到期车正常领奖出池并结算剩余奖励

<!-- meta: { "id": "TC-CARAVAN-CLAIM-RECOVERY", "title": "到期车正常领奖出池并结算剩余奖励", "covers": ["BR-8", "DC-4.4", "DR-1.4", "TW-1.5"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanClaimRecovery.java#testClaimExpiredCarGrantsRewardsAndSetsStatusSettled", "testTypes": ["FUNCTIONAL"], "faultInjection": true, "entryPointIds": ["CARAVAN_CLAIM_REWARD"], "facetIds": ["QUERY", "VALIDATE", "MUTATE", "PERSIST", "COMPENSATE"], "invariantIds": ["INV-CLAIM-IDEMPOTENT"] } -->

- Given: 镖车运送已到期，槽位与车处于可领奖状态。
- When: 玩家发起领奖请求。
- Then: 镖车移出匹配池，剩余物资发放至玩家背包，车翻为 SETTLED 终态，槽位复位为 IDLE。
- Cleanup: 删除领奖测试数据。
- 载体: `src/test/game/caravanguard/TestCaravanClaimRecovery.java#testClaimExpiredCarGrantsRewardsAndSetsStatusSettled`

## TC-CARAVAN-DELETE-FENCE 过期删除栅栏恢复在线玩家

<!-- meta: { "id": "TC-CARAVAN-DELETE-FENCE", "title": "过期删除栅栏恢复在线玩家", "covers": ["BR-9", "DC-5.2", "DR-1.5", "TW-1.3"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanDeleteFence.java#testExpiredDeletingFenceRestoresLivePlayer", "testTypes": ["RECOVERY"], "faultInjection": true, "entryPointIds": ["PlayerHelper#deletePlayer:CaravanGuardDeleteCoordinator.beforePlayerDelete", "CaravanGuardDeleteListener#onPlayerDelete"], "facetIds": ["PERSIST", "RESET", "COMPENSATE"], "invariantIds": ["INV-DELETE-FENCE"] } -->

- Given: 在线玩家带有超过租约期限的删除中栅栏。
- When: 恢复扫描器处理该记录。
- Then: 玩家恢复为可服务状态且不会误删有效车队数据。
- Cleanup: 删除栅栏测试数据。
- 载体: `src/test/game/caravanguard/TestCaravanDeleteFence.java#testExpiredDeletingFenceRestoresLivePlayer`

## TC-CARAVAN-MATCH-BOUNDED 匹配候选读取受预算约束

<!-- meta: { "id": "TC-CARAVAN-MATCH-BOUNDED", "title": "匹配候选读取受预算约束", "covers": ["BR-5", "DC-2.2", "DC-2.4", "DR-1.3"], "priority": "P1", "carrier": "src/test/game/caravanguard/TestCaravanStartAndMatching.java#testCandidateReadNeverExceedsConfiguredBudget", "testTypes": ["FUNCTIONAL", "PERFORMANCE"], "faultInjection": true, "entryPointIds": ["CARAVAN_GET_OPPONENTS"], "facetIds": ["QUERY", "VALIDATE", "RESET"], "invariantIds": ["INV-MATCH-BOUNDED"] } -->

- Given: 候选集合远大于单次配置读取预算，并包含失效候选。
- When: 通过正式发车匹配流程读取候选。
- Then: 读取数量不超过预算且失效候选不会导致无界重试。
- Cleanup: 删除匹配候选测试集合。
- 载体: `src/test/game/caravanguard/TestCaravanStartAndMatching.java#testCandidateReadNeverExceedsConfiguredBudget`

## TC-CARAVAN-PROTOCOL-JOURNEY 个人协议主链经 Action 分发

<!-- meta: { "id": "TC-CARAVAN-PROTOCOL-JOURNEY", "title": "个人协议主链经 Action 分发", "covers": ["AC-1", "AC-2", "AC-6", "AC-7", "AC-10", "DC-1", "DC-2", "DC-7", "DC-8", "DR-1", "DR-2", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanGuardProtocols.java#testPersonalCaravanProtocolJourney", "testTypes": ["FUNCTIONAL", "CHARACTERIZATION"], "entryPointIds": ["CARAVAN_GET_INFO", "CARAVAN_REFRESH_QUALITY", "CARAVAN_START_ESCORT", "CARAVAN_GET_OPPONENTS", "CARAVAN_CLAIM_REWARD", "CARAVAN_GET_BATTLE_LOGS", "CARAVAN_GET_BATTLE_REPLAY"], "variantKeys": ["CARAVAN_PVP"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "PERSIST", "RESET", "SERIALIZE", "COMPENSATE"], "bypassesPriorQuery": false, "invariantIds": ["INV-CLAIM-IDEMPOTENT", "INV-MATCH-BOUNDED"] } -->

- Given: 内存 DAO 与注入的 `CaravanGuardHelper` 绑定 `CaravanGuardAction`；槽 1 可刷新并发车。
- When: 依次调用 `CARAVAN_GET_INFO`、`CARAVAN_REFRESH_QUALITY`、`CARAVAN_START_ESCORT`、`CARAVAN_GET_OPPONENTS`，拨到期后再 `CARAVAN_CLAIM_REWARD`，并观察战报与回放。
- Then: 领奖 `result=1` 且 `slot.status=1`；对手回包含 `guild_train=null`；`reloadFresh("caravan_player")` 槽 IDLE，`reloadFresh("caravan_car")` 车 SETTLED。
- Cleanup: 清理 Action/DAO ThreadLocal 与 PLAYER_LOCK。
- 载体: `src/test/game/caravanguard/TestCaravanGuardProtocols.java#testPersonalCaravanProtocolJourney`

## TC-CARAVAN-START-TEAM-EXCLUSIVE 发车选择基础编队与多车编队互斥占用

<!-- meta: { "id": "TC-CARAVAN-START-TEAM-EXCLUSIVE", "title": "发车选择基础编队与多车编队互斥占用", "covers": ["BR-4.2", "DC-8.3", "DC-1.3"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanStartEscortRules.java#testStartEscortTeamOccupiedByAnotherCarFails", "testTypes": ["FUNCTIONAL"], "entryPointIds": ["CARAVAN_START_ESCORT"], "variantKeys": ["CARAVAN_PVP"], "facetIds": ["VALIDATE", "MUTATE", "PERSIST"], "bypassesPriorQuery": false, "invariantIds": ["INV-CARAVAN-TEAM-EXCLUSIVE"] } -->

- Given: 玩家拥有 2 个槽位且均已准备好待发镖车。
- When: 槽位 1 选择编队 1 发车成功；槽位 2 再次尝试选用已被占用的编队 1 发车；随后槽位 2 改用未被占用的编队 2 发车。
- Then: 槽位 2 选用已占用编队 1 时被拦截并返回错误码 20928 (CARAVAN_ERROR_TEAM_OCCUPIED)；改用编队 2 后发车成功，回包下发 `team_id=2`，Mongo 中车辆实体 `tid` 正确记录为 2。
- Cleanup: 删除测试镖车与玩家数据。
- 载体: `src/test/game/caravanguard/TestCaravanStartEscortRules.java#testStartEscortTeamOccupiedByAnotherCarFails`

