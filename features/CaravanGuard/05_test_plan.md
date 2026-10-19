# CaravanGuard 刷新匹配测试计划（PLAN）

> 依据本轮已批准01/06和09_business_only_index.md准备。本轮QA PLAN已按root授权同步正式04/05；新增载体仍PLANNED，真实编译或定向绿不等于全部用例已验；没有executionEvidence。历史运行数量只用于追溯，不代表本轮验证。

## 功能点与状态流转

- 旧个人生命周期 `EMPTY → PREP → RUNNING → FINISHED → CLAIMING → SETTLED`；掠满、到期、领奖、删号使车退出两个版本的派生索引。跨天只重置个人计数，保留车和奖励。
- 新匹配：冻结车主 `sp` 决定品质×战力层索引；攻击方当前战力定位层；按阶段与品质配额在统一 B 次 ID 读取预算内建最多30辆候选，固定600秒寿命，最终最多12辆展示。候选不是攻击资格，只有最终显示 ID + 玩家白名单 + 同批 witness 三者相符才可掠夺。
- 启用与降级：enabled=0仍走旧规则但空桶不扫描；合法enabled=1配置直接新匹配，不需发布进度。业务同步维护最多两iv；漏写、部分或全部索引缺失及边界切换后旧车不可见均允许少/空成功，新发车自然补充。读取失败仍是错误。
- 公会车仍只保留业务空占位。正式 `doHttpRequest` 序列化会省略 null 键，线上结果不含 `guild_train`、`get("guild_train")==null`；Action 直调的原始 JSONObject 可有该键。两层结果分开断言。不测试未开放的 P2 写协议。奖励、品质产出概率、PVP 旧分发及既有胜利计次/战败不计次行为不在本轮改动范围。

## 覆盖模型与可执行路径

| 风险维度 | 状态/边界 | Case | 验证路径 |
|---|---|---|---|
| 旧行为与分发 | Arena、StarCraft 旧键；个人直接跨天写；公会 null | TC-PVP-LEGACY-ARENA、TC-PVP-LEGACY-STARCRAFT、TC-CARAVAN-MATCH-LEGACY-STATE、TC-CARAVAN-MATCH-GUILD-UNCHANGED | A；Task 1 新方法先绿、之后重跑 |
| 初始化、配置与激活 | 40层/旧5层、严格字段与数组、合法配置无进度直接启用 | TC-CARAVAN-MATCH-CONFIG、TC-CARAVAN-MATCH-DIRECT-ENABLE | A + 正式刷新 B |
| 查询与展示 | 30候选、12显示、五品质、稀缺/空、距离、软储备 | TC-CARAVAN-MATCH-QUOTAS、TC-CARAVAN-MATCH-HIGH-RESERVE、TC-CARAVAN-MATCH-BOUNDED | A；协议观察 B |
| 授权、异常与幂等 | 仅展示ID、同秒替换、冷Mongo旧名单、witness失败、重复/无效攻击 | TC-CARAVAN-MATCH-WITNESS、TC-CARAVAN-MATCH-FAULTS、TC-CARAVAN-ROB-RECOVERY | A + Redis/Mongo B |
| 缓存与降级 | 空池29/30秒补查、599/600秒、上下文改变、读失败、索引丢失空/少成功 | TC-CARAVAN-MATCH-TTL-REFILL、TC-CARAVAN-MATCH-INDEX-LOSS-DEGRADES | A + Redis/Mongo B |
| 状态变异与副作用 | START入双版、掠满/到期/CLAIM/删号出池、奖励与每日计次旧路径 | TC-CARAVAN-MATCH-INDEX-LIFECYCLE、TC-CARAVAN-MATCH-LEGACY-STATE、TC-CARAVAN-CLAIM-RECOVERY | A；完整业务 B |
| 持久化与重入 | 120秒真节流、必要写失败、末次时间元数据失败、冷读后不误回滚 | TC-CARAVAN-MATCH-SAVE-RETRY、TC-CARAVAN-START-METADATA-FAILURE | A；正式 START 冷读 |
| 兼容与并发 | 同iv去重/最多2iv、同车锁、DELETING个人过滤、派生维护故障隔离 | TC-CARAVAN-MATCH-INDEX-LIFECYCLE、TC-CARAVAN-MATCH-BUSINESS-INDEX-FAULTS、TC-CARAVAN-MATCH-DELETING-BOUNDS、TC-CARAVAN-MATCH-GLOBAL-PERSONAL | A + 业务索引 B |
| 性能与容量 | B120/600、pipeline50、40/64层、真实样本字节/耗时、零扫描 | TC-CARAVAN-MATCH-LARGE-SNAPSHOT、TC-CARAVAN-MATCH-HIGH-RESERVE、TC-CARAVAN-MATCH-INDEX-LOSS-DEGRADES | A真实依赖；保留未验容量边界 |
| 对外协议 | 列表、详情、编队、战报/回放、领奖精简包；无历史奖励差量 | TC-CARAVAN-PROTOCOL-JOURNEY、TC-CARAVAN-TARGET-FORMATION、TC-CARAVAN-MATCH-GUILD-UNCHANGED | A + 玩家业务 B |

五步状态矩阵：Fresh 用准备/发车与首次候选；Hit Limit 用掠满及每日4次边界；Cross-Day Cold Query 用旧金样和 GET_INFO 冷读；Direct Action Bypass Query 用 `TC-CARAVAN-MATCH-LEGACY-STATE`；Idempotency/Re-entry 用重复领奖、同秒刷新替换与 DAO 保存重试。每个状态副作用 Case 要核对协议、Redis/Mongo 再读、奖励/索引副作用及旧回归；纯算法/配置 Case 的玩家奖励层不适用，因为不执行玩家 mutation。没有任务/阶段/红点规则；对应维度不适用。公会 P2 业务协议未开放，只断言其不混入个人结果。

自动化载体均为 `src/test/game/caravanguard` 的 JUnit4 方法；表征与任何 `persistenceColdReload` 必须调用真实正式入口作 Act，并在方法体中执行 `findFresh`/`selectById` 等新读取。玩家可见协议与真实Redis/Mongo业务链验证在实现审计后用 feature runtime + `ai_lab_scheduler.ps1` 执行，GM 仅 Arrange/Observe/Cleanup。完整运行命令按09本轮计划与私有依赖所列定向Gradle命令，最后追加本计划新增载体；路径 B 结果必须有 `success/feature/step/expected/actual/detail`。性能 Case 还需记录环境、样本字节、反序列化与总延迟；已删除的匹配扫描不再承担explain用例。

## 历史漂移与计划边界

- `AC4_LEGACY_LOSS_COUNT_EXPECTATION_CONFLICT` 审计轨迹：先前测试计划审查记录了当时已批准 AC-4/DC-4.2 与现有实现及战败断言之间的语义冲突。该冲突已通过独立复审及人工批准的 01/06 五处文字修订解决；当前规则与既有行为一致：攻击方胜利计次 +1，战败计次 0。既有 `TestCaravanRobStateMachine#testRobDefeatDoesNotConsumeCountAndRecordsFailCount` 继续作为战败回归断言，`TC-CARAVAN-ROB-RECOVERY` 与跨天正式入口金样明确验证胜利计次。
- `PRE_EXISTING_LEGACY_SERIALIZATION`：Task 1 首轮正式 PlayerProcess 的 23 项里，新增公会占位 `containsKey` 断言失败；Action 原始结果包含 `guild_train=null`，正式 `JSON.toJSONString(...DisableCircularReferenceDetect)` 再 parse 后省略该键。旧表征与新模式正式 wire 回归都断言键缺失且 `get()==null`。这项既有差异不归因于本轮刷新实现，也不修改已批 01/06。
- 既有 `TestCaravanPvpSnapshot#testCaravanSnapshotRemainsImmutableAfterLiveUpgrade` 只做 JSON 名字深拷贝；不能证明正式发车、在线养成变化后正式掠夺。真正 AC-8 的载体改为 Task 5 的 `TestCaravanLegacyCharacterization#testFrozenSnapshotIgnoresLiveUpgrades`，需独立新跑测。既有 `TestCaravanStartAndMatching#testCandidateReadNeverExceedsConfiguredBudget` 只量旧桶公式，不证明本轮 B=120/600，因此本轮读预算指向新 `TestCaravanMatchQualitySampling`。
- 当前Task2关闭新规则的配置加载与索引生命周期已实现，Task3–5的新匹配/授权/发布完整链尚未实现；Task1金样在Task2最终联合中再次23/23通过。两条新表征的 `findFresh` 是注入的 `FakeCaravanMongoOperations` 内重读与状态复制，正式 Act 确实经 `doHttpRequest`，但没有证明真实 Mongo 落盘、跨进程冷启或真实 Redis。`05_test_coverage.json` 当前也将实有Task2载体标记IMPLEMENTED，但没有写整个功能 `executionEvidence`；真实Redis/Mongo、Tomcat业务链与大快照性能由本轮实际证据逐条核对；已取消扫描不再承担explain义务。

## TC-PVP-LEGACY-ARENA 竞技场旧分发保持不变

<!-- meta: {"id": "TC-PVP-LEGACY-ARENA", "title": "竞技场旧分发保持不变", "covers": ["AC-8", "DR-1", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanPvpLegacyCharacterization.java#testArenaLegacyNullGuardAndColdReload", "testTypes": ["CHARACTERIZATION"], "entryPointIds": ["ARENA_GET_OPPONENT", "ARENA_CHALLENGE_OPPONENT"], "variantKeys": ["竞技场_4"], "facetIds": ["QUERY", "MUTATE", "PERSIST", "RESET", "SERIALIZE"], "bypassesPriorQuery": false, "invariantIds": ["INV-PVP-LEGACY-UNTOUCHED"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-PVP-LEGACY-ARENA","protocol":[{"target":"ARENA_CHALLENGE_OPPONENT.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"arena persistence rank and daily count","operator":"UNCHANGED","expected":"legacy baseline"}],"persistenceColdReload":[{"target":"arena daily counter","operator":"EQ","expected":"response remaining count","coldReloadEntity":"arena_player"}],"sideEffects":[{"target":"battle log count","operator":"INCREASES_BY","expected":"1"}],"regression":[{"target":"protected old behavior","operator":"UNCHANGED","expected":"baseline behavior before match change"}]} -->

- Given: 正式 GM fixture 创建跨 JVM 唯一的双方玩家；防守方编队先用真实哨卫配置解析出正数 XLS ID，再移除主战哨卫实体；攻击方竞技场次数与检查时间被置为跨天旧值。
- When: 先经 `ARENA_GET_OPPONENT` 观察，再重新置入跨天旧状态并经 `ARENA_CHALLENGE_OPPONENT` 发起正式挑战；本 Case 不声明绕过首次查询。
- Then: 正式响应成功且产生战报；旧哨卫空值分支继续执行；Mongo 冷读的可用次数等于协议响应并体现懒重置后扣减一次。
- Cleanup: 在跨进程测试锁内恢复竞技场全局开关与开放时间，并删除玩家、编队、PVP 缓存、竞技场排行及回放键。
- 载体: `src/test/game/caravanguard/TestCaravanPvpLegacyCharacterization.java#testArenaLegacyNullGuardAndColdReload`

## TC-PVP-LEGACY-STARCRAFT 星际争霸旧分发保持不变

<!-- meta: {"id": "TC-PVP-LEGACY-STARCRAFT", "title": "星际争霸旧分发保持不变", "covers": ["AC-8", "DR-1", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanPvpLegacyCharacterization.java#testStarCraftLegacyBypassQueryAndColdReload", "testTypes": ["CHARACTERIZATION"], "entryPointIds": ["SC_BATTLE", "SC_BATTLE_MAIN_SCREEN", "SC_FIGHT_INFO", "SC_PLAYER_BATTLE_DETAIL"], "variantKeys": ["星际争霸_2"], "facetIds": ["QUERY", "MUTATE", "PERSIST", "SERIALIZE"], "bypassesPriorQuery": true, "invariantIds": ["INV-PVP-LEGACY-UNTOUCHED"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-PVP-LEGACY-STARCRAFT","protocol":[{"target":"SC_BATTLE.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"StarCraft atked Redis-first","operator":"EQ","expected":"1"}],"persistenceColdReload":[{"target":"StarCraft energy","operator":"EQ","expected":"defEnergy after fight","coldReloadEntity":"starcraft_player"}],"sideEffects":[{"target":"replay record count","operator":"INCREASES_BY","expected":"1"}],"regression":[{"target":"protected old behavior","operator":"UNCHANGED","expected":"baseline behavior before match change"}]} -->

- Given: 全新场景通过项目正式 fixture 创建跨 JVM 唯一的攻击方、防守方及真实备用防守玩家、活动期号与军团，并以现有 DAO 原语建立双方匹配、成员记录、101 防守编队及“XLS ID 可解析但主战实体缺失”的哨卫状态；备用成员保持存活，避免单成员全灭复活重置本次攻击状态。
- When: 场景第一条业务协议就是 `SC_BATTLE`；战后才依次经 `SC_BATTLE_MAIN_SCREEN`、`SC_FIGHT_INFO` 观察并经 `SC_PLAYER_BATTLE_DETAIL` 回放。
- Then: 战斗与回放协议成功；旧哨卫空值分支继续执行；根据正式响应 `fight.win` 锁定现有首存顺序：防守胜时 Mongo 冷读 `energy == defEnergy` 且 `1 <= energy < Arrange energy`，进攻胜时 Mongo 冷读 `energy == defEnergy == 0`，两支的 Mongo 首存均保持 `atked=0`；正式 Redis-first getter 重载的最终实体均为 `atked=1` 且 `energy == defEnergy`。
- Cleanup: 在跨进程测试锁内恢复原 StarCraft 活动，删除玩家、军团、成员、编队、PVP 缓存、战斗信息及回放键。
- 载体: `src/test/game/caravanguard/TestCaravanPvpLegacyCharacterization.java#testStarCraftLegacyBypassQueryAndColdReload`

## TC-CARAVAN-PVP-FUNCTIONAL 车队快照缺失声明哨卫时失败关闭

<!-- meta: {"id": "TC-CARAVAN-PVP-FUNCTIONAL", "title": "车队快照缺失声明哨卫时失败关闭", "covers": ["BR-6", "AC-8", "DR-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testPvpFunctionalMissingDeclaredGuardFailClosed", "testTypes": ["FUNCTIONAL"], "entryPointIds": ["PVPSimulationHelper#doSomeFights", "CARAVAN_ROB_OPPONENT"], "variantKeys": ["CARAVAN_PVP"], "facetIds": ["VALIDATE", "MUTATE", "SERIALIZE"], "invariantIds": [], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-PVP-FUNCTIONAL","protocol":[{"target":"fight.code","operator":"EQ","expected":"20923"}],"serverState":[{"target":"defender live read count","operator":"EQ","expected":"0"}],"sideEffects":[{"target":"reward grant count","operator":"EQ","expected":"0"}],"regression":[{"target":"protected old behavior","operator":"UNCHANGED","expected":"baseline behavior before match change"}]} -->

- Given: 车队战斗快照声明了哨卫 UUID，但持久化快照缺少对应哨卫实体。
- When: 通过车队正式战斗入口解析并执行快照。
- Then: 失败关闭且不产生战斗结果、奖励或状态扣减。
- Cleanup: 删除快照与测试车队数据。
- 载体: `src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testPvpFunctionalMissingDeclaredGuardFailClosed`

## TC-CARAVAN-SNAPSHOT-IMMUTABLE 发车快照不受防守方实时养成变更污染

<!-- meta: {"id": "TC-CARAVAN-SNAPSHOT-IMMUTABLE", "title": "发车快照不受防守方实时养成变更污染", "covers": ["BR-4", "AC-8", "DC-1.3", "DC-3.2", "DR-1", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanLegacyCharacterization.java#testFrozenSnapshotIgnoresLiveUpgrades", "testTypes": ["FUNCTIONAL", "INTEGRATION"], "entryPointIds": ["CARAVAN_START_ESCORT", "CARAVAN_ROB_OPPONENT", "PVPSimulationHelper#doSomeFights"], "variantKeys": ["CARAVAN_PVP"], "facetIds": ["INIT", "VALIDATE", "MUTATE", "PERSIST", "SERIALIZE"], "invariantIds": ["INV-CARAVAN-SNAPSHOT-IMMUTABLE"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-SNAPSHOT-IMMUTABLE","protocol":[{"target":"CARAVAN_ROB_OPPONENT.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"combat defense power","operator":"EQ","expected":"start frozen power"}],"persistenceColdReload":[{"target":"car.sp and car.ds","operator":"UNCHANGED","expected":"start escort snapshot","coldReloadEntity":"caravan_car"}],"sideEffects":[{"target":"defender Player update calls","operator":"EQ","expected":"0"}]} -->

- Given: 防守方通过正式发车入口固化战机、装备、哨卫与属性快照，随后大幅修改 live 战机、装备与哨卫养成。
- When: 攻击方通过正式抢夺入口执行 `CARAVAN_PVP`。
- Then: 战斗输入严格等于发车时旧快照；Mongo 冷读防守方 Player/Guard/formation 不因离线推演被写回。
- Cleanup: 删除车队、快照、战斗日志及双方玩家测试数据。
- 载体: `src/test/game/caravanguard/TestCaravanLegacyCharacterization.java#testFrozenSnapshotIgnoresLiveUpgrades`（Task 5 新增，当前尚不存在；原 `TestCaravanPvpSnapshot#testCaravanSnapshotRemainsImmutableAfterLiveUpgrade` 仅 JSON 名字序列化，不能顶替）。

## TC-CARAVAN-ROB-RECOVERY 掠夺持有车锁同步推演计次扣车发奖并写战报

<!-- meta: {"id": "TC-CARAVAN-ROB-RECOVERY", "title": "掠夺持有车锁同步推演计次扣车发奖并写战报", "covers": ["BR-6", "BR-7", "DC-3.1", "DC-4.2", "DR-1", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testRobRecoveryAndLegacyRobLimitColdResources", "testTypes": ["FUNCTIONAL", "CONCURRENCY"], "faultInjection": true, "entryPointIds": ["CARAVAN_ROB_OPPONENT"], "facetIds": ["VALIDATE", "MUTATE", "PERSIST", "COMPENSATE"], "invariantIds": ["INV-ROB-RECOVERABLE", "INV-ROB-CAR-LOCKED", "INV-ROB-DAILY-QUOTA"], "variantKeys": ["CARAVAN_CAR_LOCK"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-ROB-RECOVERY","protocol":[{"target":"CARAVAN_ROB_OPPONENT.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"car.rc","operator":"INCREASES_BY","expected":"1"}],"persistenceColdReload":[{"target":"car.rrw","operator":"DECREASES_BY","expected":"historical empty-rws fallback only: original1000 ->850 ->700, lower bound550; fixed numRob/random reward slots use their own existing tests","coldReloadEntity":"FakeCaravanMongoOperations caravan_car"},{"target":"Player diamond balance and resource grants after formal ROB/rejection","operator":"EQ","expected":"ResourceStore JSON reload1150 then1300; grants1 then2; rejected20923 leaves1300/grants2","coldReloadEntity":"ResourceStore saved Player JSON fixture (not actual PlayerMapper/ItemHelper)"}],"sideEffects":[{"target":"attacker reward grants","operator":"EQ","expected":"one success grant"}]} -->

- Given: 目标镖车处于 RUNNING 状态，攻击方今日掠夺次数未达上限，且本用例的战斗结果为攻击方胜利。
- When: 攻击方发起掠夺请求，全程持有 30 秒车锁，完成同步推演；确认胜利后计次、CAS 扣减物资并发放战利品。
- Then: 攻击方今日掠夺次数+1，镖车物资正确扣减，战利品发放成功，战报记为 SUCCESS。
- Cleanup: 释放车锁，删除抢夺与战报测试数据。
- 载体: `src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testRobRecoveryAndLegacyRobLimitColdResources`

## TC-CARAVAN-REWARD-BOUNDARY 领奖重复请求不得二次发奖且CLAIMING重试防双领

<!-- meta: {"id": "TC-CARAVAN-REWARD-BOUNDARY", "title": "领奖重复请求不得二次发奖且CLAIMING重试防双领", "covers": ["BR-7", "EX-9", "AC-12", "DC-4.3", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testRewardBoundaryRepeatedClaimColdPlayerAndSlots", "testTypes": ["RECOVERY", "FUNCTIONAL"], "faultInjection": true, "entryPointIds": ["CARAVAN_CLAIM_REWARD"], "facetIds": ["QUERY", "MUTATE", "PERSIST", "COMPENSATE", "SERIALIZE"], "invariantIds": ["INV-COMMAND-COST-ATOMIC"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-REWARD-BOUNDARY","protocol":[{"target":"repeat CLAIM.code","operator":"EQ","expected":"20924"}],"serverState":[{"target":"car.status","operator":"EQ","expected":"4"}],"persistenceColdReload":[{"target":"claim reward amount","operator":"UNCHANGED","expected":"1250/grants1 after first250 diamond CLAIM and repeated20924","coldReloadEntity":"ResourceStore saved Player JSON fixture (not actual PlayerMapper/ItemHelper)"}],"sideEffects":[{"target":"addClaimRewards retry calls","operator":"EQ","expected":"0"}]} -->

- Given: 同一辆车在领奖成功或处于 CLAIMING 状态时收到重复领奖请求。
- When: 玩家再次发起领奖请求。
- Then: 已经领奖成功的请求拒绝二次发奖；处于 CLAIMING 状态的请求跳过发奖逻辑推进终态并复位槽位，严格杜绝重复发奖。
- Cleanup: 删除测试车与玩家数据。
- 载体: `src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testRewardBoundaryRepeatedClaimColdPlayerAndSlots`

## TC-CARAVAN-CLAIM-RECOVERY 到期车正常领奖出池并结算剩余奖励

<!-- meta: {"id": "TC-CARAVAN-CLAIM-RECOVERY", "title": "到期车正常领奖出池并结算剩余奖励", "covers": ["BR-8", "DC-4.4", "DR-1", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanClaimRecovery.java#testClaimExpiredCarGrantsRewardsAndSetsStatusSettled", "testTypes": ["FUNCTIONAL"], "faultInjection": true, "entryPointIds": ["CARAVAN_CLAIM_REWARD"], "facetIds": ["QUERY", "VALIDATE", "MUTATE", "PERSIST", "COMPENSATE"], "invariantIds": ["INV-CLAIM-IDEMPOTENT"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-CLAIM-RECOVERY","protocol":[{"target":"CLAIM.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"car.status","operator":"EQ","expected":"4"}],"persistenceColdReload":[{"target":"slot.ss and slot.cid","operator":"EQ","expected":"EMPTY and null","coldReloadEntity":"caravan_player"}],"sideEffects":[{"target":"shared index membership","operator":"EQ","expected":"absent"}]} -->

- Given: 镖车运送已到期，槽位与车处于可领奖状态。
- When: 玩家发起领奖请求。
- Then: 镖车移出匹配池，剩余物资发放至玩家背包，车翻为 SETTLED 终态，槽位复位为 IDLE。
- Cleanup: 删除领奖测试数据。
- 载体: `src/test/game/caravanguard/TestCaravanClaimRecovery.java#testClaimExpiredCarGrantsRewardsAndSetsStatusSettled`

## TC-CARAVAN-DELETE-FENCE 过期删除栅栏恢复在线玩家

<!-- meta: {"id": "TC-CARAVAN-DELETE-FENCE", "title": "过期删除栅栏恢复在线玩家", "covers": ["BR-9", "DC-5.2", "DR-1", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testDeleteFenceFinishedClaimLeavesColdCarAndResources", "testTypes": ["RECOVERY"], "faultInjection": true, "entryPointIds": ["PlayerHelper#deletePlayer:CaravanGuardDeleteCoordinator.beforePlayerDelete", "CaravanGuardDeleteListener#onPlayerDelete"], "facetIds": ["PERSIST", "RESET", "COMPENSATE"], "invariantIds": ["INV-DELETE-FENCE"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-DELETE-FENCE","protocol":[{"target":"delete gate code","operator":"EQ","expected":"20927"}],"serverState":[{"target":"DELETING for live player","operator":"EQ","expected":"aborted"}],"persistenceColdReload":[{"target":"car status","operator":"UNCHANGED","expected":"RUNNING or FINISHED","coldReloadEntity":"caravan_car"}],"sideEffects":[{"target":"reward grants during fence","operator":"EQ","expected":"0"}]} -->

- Given: 在线玩家带有超过租约期限的删除中栅栏。
- When: 恢复扫描器处理该记录。
- Then: 玩家恢复为可服务状态且不会误删有效车队数据。
- Cleanup: 删除栅栏测试数据。
- 载体: `src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testDeleteFenceFinishedClaimLeavesColdCarAndResources`

## TC-CARAVAN-MATCH-BOUNDED 匹配候选读取受预算约束

<!-- meta: {"id": "TC-CARAVAN-MATCH-BOUNDED", "title": "匹配候选读取受预算约束", "covers": ["BR-5", "DC-2.2", "DC-2.4", "DR-1"], "priority": "P1", "carrier": "src/test/game/caravanguard/TestCaravanMatchQualitySampling.java#testDuplicateReadsSpendBudgetAndBoundaryLayersDoNotClamp", "testTypes": ["FUNCTIONAL", "PERFORMANCE"], "faultInjection": true, "entryPointIds": ["CARAVAN_GET_OPPONENTS", "CaravanMatchService#refresh", "CaravanCarDao#getCarModelsByIdsForMatch"], "facetIds": ["QUERY", "VALIDATE", "RESET"], "invariantIds": ["INV-MATCH-BOUNDED"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-BOUNDED","protocol":[{"target":"GET_OPPONENTS.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"actual ZSet IDs returned","operator":"LTE","expected":"B including duplicates"}],"sideEffects":[{"target":"request Mongo rebuild calls","operator":"EQ","expected":"0"}]} -->

- Given: 候选集合远大于单次配置读取预算，并包含失效候选。
- When: 通过正式发车匹配流程读取候选。
- Then: 新品质×层索引实际返回的 ID（重复也计）整次<=B；旧候选复核<=30另计，唯一车加载<=30+B，pipeline<=50，ZRANGE<=2B，请求 Mongo 重建次数0；失效候选不导致无界重试。旧桶公式测试只作为旧模式回归。
- Cleanup: 删除匹配候选测试集合。
- 载体: `src/test/game/caravanguard/TestCaravanMatchQualitySampling.java#testDuplicateReadsSpendBudgetAndBoundaryLayersDoNotClamp`

## TC-CARAVAN-PROTOCOL-JOURNEY 个人协议主链经 Action 分发

<!-- meta: {"id": "TC-CARAVAN-PROTOCOL-JOURNEY", "title": "个人协议主链经 Action 分发", "covers": ["AC-1", "AC-2", "AC-6", "AC-7", "AC-10", "DC-1", "DC-2.10", "DC-7.0", "DC-7.1", "DC-7.2", "DC-7.3", "DC-8.1", "DC-8.2", "DC-8.3", "DC-8.4", "DR-1", "DR-2", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanGuardProtocols.java#testPersonalCaravanProtocolJourney", "testTypes": ["FUNCTIONAL", "INTEGRATION"], "entryPointIds": ["CARAVAN_GET_INFO", "CARAVAN_PREPARE_CAR", "CARAVAN_REFRESH_QUALITY", "CARAVAN_START_ESCORT", "CARAVAN_GET_OPPONENTS", "CARAVAN_GET_TARGET_DETAIL", "CARAVAN_GET_TARGET_FORMATION", "CARAVAN_CLAIM_REWARD", "CARAVAN_GET_BATTLE_LOGS", "CARAVAN_GET_BATTLE_REPLAY"], "variantKeys": ["CARAVAN_PVP"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "PERSIST", "RESET", "SERIALIZE", "COMPENSATE"], "bypassesPriorQuery": false, "invariantIds": ["INV-CLAIM-IDEMPOTENT"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-PROTOCOL-JOURNEY","protocol":[{"target":"CLAIM.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"car.status","operator":"EQ","expected":"SETTLED"}],"persistenceColdReload":[{"target":"slot.ss and slot.cid","operator":"EQ","expected":"EMPTY and null","coldReloadEntity":"caravan_player"}],"sideEffects":[{"target":"guild train entries","operator":"EQ","expected":"0"}]} -->

- Given: 内存 DAO 与注入的 `CaravanGuardHelper` 绑定 `CaravanGuardAction`；槽 1 可刷新并发车。
- When: 依次调用 `CARAVAN_GET_INFO`、`CARAVAN_REFRESH_QUALITY`、`CARAVAN_START_ESCORT`、`CARAVAN_GET_OPPONENTS`，拨到期后再 `CARAVAN_CLAIM_REWARD`，并观察战报与回放。
- Then: `CARAVAN_GET_INFO` 含 `legion_name` 与 `free_refresh=1`；第一次 `CARAVAN_REFRESH_QUALITY` 不扣道具且回包 `free_refresh=0`；`CARAVAN_START_ESCORT` 不含 `legion_name`。领奖 `result=1` 且回包仅 `slot_id` 与非空奖励字段、不含顶层 slot。正式对手 wire 含 `avatar`（`avatar`/`frame`）、`fighter_id`、`skin_id`、`engine_id`、`legion_name`；品质低于 `CARAVAN_GUARD_SHOW_LEGION_QUALITY` 时 `legion_name` 为空串。`guild_train` 读取为 null，键可因 null 序列化省略。`reloadFresh("caravan_player")` 槽 EMPTY，`reloadFresh("caravan_car")` 车 SETTLED。旧方法已经覆盖主链，但本轮新增匹配配额/候选/发布不由它单独证明。
- Cleanup: 清理 Action/DAO ThreadLocal 与 PLAYER_LOCK。
- 载体: `src/test/game/caravanguard/TestCaravanGuardProtocols.java#testPersonalCaravanProtocolJourney`

## TC-CARAVAN-START-TEAM-EXCLUSIVE 发车选择基础编队与多车编队互斥占用

<!-- meta: {"id": "TC-CARAVAN-START-TEAM-EXCLUSIVE", "title": "发车选择基础编队与多车编队互斥占用", "covers": ["BR-4.2", "DC-8.3", "DC-1.3"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testStartTeamExclusiveFormalTwoSlotsColdCount", "testTypes": ["FUNCTIONAL"], "entryPointIds": ["CARAVAN_START_ESCORT"], "variantKeys": ["CARAVAN_PVP"], "facetIds": ["VALIDATE", "MUTATE", "PERSIST"], "bypassesPriorQuery": false, "invariantIds": ["INV-CARAVAN-TEAM-EXCLUSIVE"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-START-TEAM-EXCLUSIVE","protocol":[{"target":"second START.code","operator":"EQ","expected":"20928"}],"serverState":[{"target":"second car.tid","operator":"EQ","expected":"2 after legal retry"}],"persistenceColdReload":[{"target":"first car.tid","operator":"EQ","expected":"1","coldReloadEntity":"caravan_car"}],"sideEffects":[{"target":"escort count on rejected start","operator":"UNCHANGED","expected":"count after first start"}]} -->

- Given: 玩家拥有 2 个槽位且均已准备好待发镖车。
- When: 槽位 1 选择编队 1 发车成功；槽位 2 再次尝试选用已被占用的编队 1 发车；随后槽位 2 改用未被占用的编队 2 发车。
- Then: 槽位 2 选用已占用编队 1 时被拦截并返回错误码 20928 (CARAVAN_ERROR_TEAM_OCCUPIED)；改用编队 2 后发车成功，回包下发 `team_id=2`，Mongo 中车辆实体 `tid` 正确记录为 2。
- Cleanup: 删除测试镖车与玩家数据。
- 载体: `src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testStartTeamExclusiveFormalTwoSlotsColdCount`

## TC-CARAVAN-MATCH-LEGACY-STATE 旧个人商队正式入口跨天写操作与冷读金样

<!-- meta: {"id": "TC-CARAVAN-MATCH-LEGACY-STATE", "status": "IMPLEMENTED", "title": "旧个人商队正式入口跨天写操作与冷读金样", "covers": ["BR-1", "BR-4", "BR-5", "BR-6", "BR-8", "AC-1", "AC-7", "DC-2.10", "DC-5.1", "DR-3.1", "TW-2.4"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanLegacyCharacterization.java#testLegacyStateBypassQueryAndColdReload", "testTypes": ["CHARACTERIZATION"], "entryPointIds": ["CARAVAN_PREPARE_CAR", "CARAVAN_START_ESCORT", "CARAVAN_ROB_OPPONENT", "CARAVAN_CLAIM_REWARD"], "variantKeys": ["CARAVAN_PVP", "CARAVAN_PLAYER"], "facetIds": ["INIT", "VALIDATE", "MUTATE", "PERSIST", "RESET", "SERIALIZE", "COMPENSATE"], "bypassesPriorQuery": true, "invariantIds": ["INV-ROB-DAILY-QUOTA", "INV-CLAIM-IDEMPOTENT", "INV-CARAVAN-SNAPSHOT-IMMUTABLE"]} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-LEGACY-STATE","protocol":[{"target":"ROB.result and CLAIM.result","operator":"EQ","expected":"1 and 1"}],"serverState":[{"target":"car.status","operator":"EQ","expected":"SETTLED"}],"persistenceColdReload":[{"target":"player.trc and slot.ss","operator":"EQ","expected":"1 and EMPTY","coldReloadEntity":"FakeCaravanMongoOperations caravan_player"}],"sideEffects":[{"target":"car.sp and car.ds","operator":"UNCHANGED","expected":"frozen start snapshot"}],"regression":[{"target":"protected old behavior","operator":"UNCHANGED","expected":"baseline behavior before match change"}]} -->

- Given: 复用 `TestCaravanGuardProtocols.ProtocolFixture` 建立可发车的槽 1；通过正式准备、发车后从独立 DAO `findFresh` 冷读 RUNNING 车、冻结 `sp/ds` 与今日发车次数。另用已有 fixture 建可打对手，白名单仅为 Arrange；将攻击方落库日设为上一自然日、今日掠夺次数设为上限 4，清缓存以迫使读存储。
- When: 不先调用 `CARAVAN_GET_INFO` 或 `CARAVAN_GET_OPPONENTS`，直接经 `ServerEntrance.getPlayerProcess().doHttpRequest` 发 `CARAVAN_ROB_OPPONENT`；再由测试时间挂钩把己车 `endTime` 设为过去，正式 `CARAVAN_CLAIM_REWARD`。
- Then: 有效胜利掠夺响应 `result=1`，`CaravanPlayerDao.findFresh` 冷读今日掠夺次数为 1（跨天先清零后计次）；领奖响应 `result=1`；`CaravanCarDao.findFresh` 为 SETTLED、`sp/ds` 与发车冷读一致，玩家槽 1 为 EMPTY 且 `carId=null`。
- Cleanup: 清理测试车、玩家缓存/文档、Action ThreadLocal 与锁。
- 载体: `src/test/game/caravanguard/TestCaravanLegacyCharacterization.java#testLegacyStateBypassQueryAndColdReload`。Task 1 已在生产修改前连同旧21项运行 23/23 绿；`findFresh` 读取 fake Mongo 记录，后续真实依赖仍须验。

## TC-CARAVAN-MATCH-GUILD-UNCHANGED 公会占位和个人匹配协议保持原形

<!-- meta: {"id": "TC-CARAVAN-MATCH-GUILD-UNCHANGED", "status": "IMPLEMENTED", "title": "公会占位和个人匹配协议保持原形", "covers": ["BR-5", "BR-G4", "EX-7", "AC-10", "DC-2.10", "DC-6.2", "DR-3.1", "TW-2.4"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanLegacyCharacterization.java#testGuildPlaceholderUnchanged", "testTypes": ["CHARACTERIZATION"], "entryPointIds": ["CARAVAN_GET_OPPONENTS"], "variantKeys": ["TARGET_GUILD"], "facetIds": ["QUERY", "PERSIST", "SERIALIZE"], "bypassesPriorQuery": false, "invariantIds": ["INV-MATCH-PERSONAL-FILTER"]} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-GUILD-UNCHANGED","protocol":[{"target":"GET_OPPONENTS.guild_train containsKey","operator":"EQ","expected":"false"}],"serverState":[{"target":"GET_OPPONENTS.guild_train get","operator":"EQ","expected":"null"}],"persistenceColdReload":[{"target":"caravan player model","operator":"NOT_EMPTY","expected":"fresh fake DAO read","coldReloadEntity":"FakeCaravanMongoOperations caravan_player"}],"sideEffects":[{"target":"guild car IDs in opponents","operator":"EQ","expected":"0"}]} -->

- Given: 复用同一 Spring 协议 fixture，准备个人测试玩家与冷读 DAO；本期公会列车不开放业务协议。
- When: 经正式 `doHttpRequest` 请求 `CARAVAN_GET_OPPONENTS`，不调用内部匹配 Helper 当 Act。
- Then: 正式响应 `result=1`、`opponents` 为数组、`containsKey("guild_train")==false` 且 `get("guild_train")==null`，不存在公会车混入个人列表；Action 直调才可断言原始 JSONObject 键存在且值为 null。`CaravanPlayerDao.findFresh` 能冷读玩家模型，协议字段没有内部候选、witness 或奖励历史字段。后续实现前后使用相同 wire 断言。
- Cleanup: 清理玩家、候选与锁。
- 载体: `src/test/game/caravanguard/TestCaravanLegacyCharacterization.java#testGuildPlaceholderUnchanged`。Task 1 在修正旧序列化预期后，生产修改前连同旧21项运行 23/23 绿；DAO 再读是 fake，不能等同真实 Mongo 验证。

## TC-CARAVAN-MATCH-QUOTAS 品质配额与稀缺降级

<!-- meta: {"id": "TC-CARAVAN-MATCH-QUOTAS", "title": "品质配额与稀缺降级", "covers": ["BR-5", "EX-10", "AC-13", "AC-14", "DC-2.4", "DC-2.6", "DR-3.2", "TW-2.1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testOfficialRefreshRobWitness", "testTypes": ["FUNCTIONAL", "BOUNDARY"], "entryPointIds": ["CARAVAN_GET_OPPONENTS", "CaravanMatchService#commit"], "variantKeys": ["CARAVAN_MATCH_QUALITY_2", "CARAVAN_MATCH_QUALITY_3", "CARAVAN_MATCH_QUALITY_4", "CARAVAN_MATCH_QUALITY_5", "CARAVAN_MATCH_QUALITY_6"], "facetIds": ["QUERY", "VALIDATE", "SERIALIZE"], "invariantIds": ["INV-MATCH-QUALITY-CAPS", "INV-MATCH-DISPLAY-ONLY"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-QUOTAS","protocol":[{"target":"opponents length","operator":"EQ","expected":"12 when all five qualities ample"}],"serverState":[{"target":"distinct displayed car IDs","operator":"EQ","expected":"displayed length"}],"persistenceColdReload":[{"target":"targetOpponentCarIds","operator":"EQ","expected":"final displayed IDs only","coldReloadEntity":"caravan_player"}],"sideEffects":[{"target":"quality 5 and 6 counts","operator":"EQ","expected":"2 each when ample"}]} -->

- Given: 固定随机种子分别建五品质都充足、SSR 为零、只有 SR/SSR、少车与空池；IndexStore预置各品质车，使用合法enabled配置，不准备发布进度。
- When: 各场景经正式 `CARAVAN_GET_OPPONENTS` 刷新。
- Then: 充足时 12 个不同 car_id，SR/SSR 各 2，G/N/R 各至少 1；稀缺场景按实际数量降级，只有高品质最多 4，全空为 0，SR/SSR 分别始终不超过 2；正式 wire 省略 `guild_train` 键且读取值为 null。读取玩家白名单冷态只含最终展示 ID。
- Cleanup: 删除候选、witness、玩家模型及索引 fixture。
- 载体: `src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testOfficialRefreshRobWitness`

## TC-CARAVAN-MATCH-TTL-REFILL 候选固定寿命与补查限频

<!-- meta: {"id": "TC-CARAVAN-MATCH-TTL-REFILL", "title": "候选固定寿命与补查限频", "covers": ["BR-5", "EX-10", "AC-15", "DC-2.5", "DC-2.7", "DR-3.3", "TW-2.2"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchCandidateCache.java#testEmptyPoolFixedLifetimeAndFailedRefillAdmission", "testTypes": ["FUNCTIONAL", "BOUNDARY", "RECOVERY"], "entryPointIds": ["CARAVAN_GET_OPPONENTS"], "facetIds": ["QUERY", "PERSIST", "RESET"], "invariantIds": ["INV-MATCH-FIXED-TTL"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-TTL-REFILL","protocol":[{"target":"GET_OPPONENTS result at t129/t130","operator":"EQ","expected":"success"}],"serverState":[{"target":"candidate.et","operator":"EQ","expected":"ct+600 after refill"}],"sideEffects":[{"target":"index refill reads at t129/t130","operator":"EQ","expected":"0 and 1"}]} -->

- Given: 用注入的 IndexStore 秒时钟建 `ct=100,et=700,nt=130` 的空池，并准备同层不同战力、跨层、军团、cv/iv/rv 变化与失败的 Redis 写入。
- When: 在 129、130、699、700 秒分别正式刷新；对相同层与各变更上下文再刷新；模拟补查前 nt 保存失败、缓存读异常。
- Then: 129 无补查，130 恰一次，699 未延长 et，700 重新建池；同层战力变化复用，不同层/军团/cv/iv/rv 重建；nt 写失败索引读取 0 且回 5001，缓存故障不得当 miss；空池的补查也受 30 秒约束。
- Cleanup: 清理候选和索引 fixture。
- 载体: `src/test/game/caravanguard/TestCaravanMatchCandidateCache.java#testEmptyPoolFixedLifetimeAndFailedRefillAdmission`

## TC-CARAVAN-MATCH-WITNESS 最终展示白名单与冷读防复活

<!-- meta: {"id": "TC-CARAVAN-MATCH-WITNESS", "title": "最终展示白名单与冷读防复活", "covers": ["BR-5", "BR-6", "EX-4", "AC-2", "AC-13", "AC-15", "DC-2.6", "DR-3.3", "TW-2.2"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testOfficialFaultsColdMongoAndCandidateExpiry", "testTypes": ["FUNCTIONAL", "NEGATIVE", "RECOVERY"], "entryPointIds": ["CARAVAN_GET_OPPONENTS", "CARAVAN_ROB_OPPONENT", "CaravanMatchService#authorizes"], "facetIds": ["QUERY", "VALIDATE", "PERSIST", "SERIALIZE"], "invariantIds": ["INV-MATCH-DISPLAY-ONLY"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-WITNESS","protocol":[{"target":"undisplayed ROB.code","operator":"EQ","expected":"20923"}],"serverState":[{"target":"witness.ids","operator":"EQ","expected":"final display IDs"}],"persistenceColdReload":[{"target":"player.toc","operator":"EQ","expected":"final display IDs","coldReloadEntity":"caravan_player"}],"sideEffects":[{"target":"reward grants on rejected ROB","operator":"EQ","expected":"0"}]} -->

- Given: 建 30 候选、仅展示 12；指定一辆池内未展示车。以 DAO 冷读玩家名单、Redis 读取 witness；另准备同秒第二次刷新、空展示、仅删 witness、Redis 玩家丢失而 Mongo 保留旧名单、候选 600 秒到期但展示车仍在途。
- When: 每个场景用正式 `GET_OPPONENTS` 后正式 `ROB_OPPONENT` 攻击展示/未展示/旧 ID，不用 GM 作为 Act。
- Then: 未展示或旧 ID 返回 20923 且不扣次数；同秒刷新按 ids 精确比较；空展示冷读名单和 witness 都为空；witness 缺失不从 Mongo 恢复授权；候选到期不撤销有效展示车授权，非空 witness TTL=maxEnd-now+60。
- Cleanup: 删除车、玩家、候选、witness 和战报。
- 载体: `src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testOfficialFaultsColdMongoAndCandidateExpiry`

## TC-CARAVAN-MATCH-GLOBAL-PERSONAL 全局失效与个人过滤分界

<!-- meta: {"id": "TC-CARAVAN-MATCH-GLOBAL-PERSONAL", "title": "全局失效与个人过滤分界", "covers": ["BR-5", "EX-4", "EX-10", "AC-2", "AC-18", "DC-2.3", "DR-3.2", "TW-2.3"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchIndexLifecycle.java#testPersonalRobRejectionsKeepSharedIndexes", "testTypes": ["FUNCTIONAL", "NEGATIVE", "CHARACTERIZATION"], "entryPointIds": ["CARAVAN_GET_OPPONENTS", "CARAVAN_ROB_OPPONENT"], "facetIds": ["QUERY", "VALIDATE", "PERSIST"], "invariantIds": ["INV-MATCH-PERSONAL-FILTER"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-GLOBAL-PERSONAL","protocol":[{"target":"first attacker filtered car IDs","operator":"NOT_CONTAINS","expected":"self guild cooldown and DELETING"}],"serverState":[{"target":"shared index personal-only car membership","operator":"UNCHANGED","expected":"before first attacker refresh"}],"persistenceColdReload":[{"target":"car.sp and car.ds","operator":"UNCHANGED","expected":"before refresh","coldReloadEntity":"caravan_car"}],"sideEffects":[{"target":"second attacker eligible car count","operator":"GT","expected":"0"}]} -->

- Given: 同一批车中分别有自己、当前同军团、个人失败冷却、DELETING、确证 DELETED、到期、掠满以及正常车；另准备第二攻击方，与第一人不同军团且无冷却。
- When: 两人分别经正式 `GET_OPPONENTS`；第一人变更军团后重刷并尝试正式 `ROB_OPPONENT`。
- Then: 前四类只对第一人过滤，共享两版 ZSet 保持；第二人仍可见其中符合其身份条件的车；DELETED、到期、掠满只在确证后从共享索引移除；车锁内按当前军团再次拒绝。DAO `findFresh` 冷读车的 `sp/ds/rev` 未变。
- Cleanup: 清理军团、墓碑、玩家和两个版本索引。
- 载体: `src/test/game/caravanguard/TestCaravanMatchIndexLifecycle.java#testPersonalRobRejectionsKeepSharedIndexes`

## TC-CARAVAN-MATCH-LARGE-SNAPSHOT 大防守快照刷新成本

<!-- meta: {"id": "TC-CARAVAN-MATCH-LARGE-SNAPSHOT", "title": "大防守快照刷新成本", "covers": ["BR-5", "AC-16", "DC-2.4", "DR-3.2", "TW-2.1"], "priority": "P1", "carrier": "src/test/game/caravanguard/TestCaravanMatchRuntimePerformance.java#testActualFullSnapshotColdAndHotReadBudgets", "testTypes": ["PERFORMANCE", "INTEGRATION"], "entryPointIds": ["CARAVAN_GET_OPPONENTS"], "facetIds": ["QUERY", "PERSIST"], "invariantIds": ["INV-MATCH-BOUNDED"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-LARGE-SNAPSHOT","protocol":[{"target":"GET_OPPONENTS.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"unique loaded cars","operator":"LTE","expected":"30+B"}],"sideEffects":[{"target":"request Mongo rebuild queries","operator":"EQ","expected":"0"}]} -->

- Given: 真实大 `ds` 车样本、B=120 与配置上限 B=600，各样本记录数据大小和宿主环境；单请求复用对象 Map。
- When: 在可用的 Redis/Mongo 集成环境经正式 `GET_OPPONENTS` 刷新，各配置重复计量；运行时采集批量读取 bytes、反序列化和总耗时、DAO 唯一对象数。
- Then: 记录数值及样本体积，不把固定延迟阈值臆造为契约；ID 读取<=B、唯一车加载<=30+B、管线批宽<=50，请求同步重建查询=0。未连真实依赖时标为未验证，不以 fake 时间宣称性能通过。
- Cleanup: 删除本次性能测试车、缓存及其精确索引成员。
- 载体: `src/test/game/caravanguard/TestCaravanMatchRuntimePerformance.java#testActualFullSnapshotColdAndHotReadBudgets`

## TC-CARAVAN-MATCH-SAVE-RETRY 玩家模型节流与必要写失败重试

<!-- meta: {"id": "TC-CARAVAN-MATCH-SAVE-RETRY", "title": "玩家模型节流与必要写失败重试", "covers": ["BR-5", "AC-15", "DC-2.6", "DC-2.7", "DR-1", "DR-3.3", "TW-2.2", "DC-2.10"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanPlayerTimestampPersistence.java#testRealRedisReloadPreservesTimestampAndThrottlesMongo", "testTypes": ["FUNCTIONAL", "RECOVERY", "BOUNDARY", "COMPATIBILITY", "INTEGRATION"], "entryPointIds": ["CARAVAN_GET_OPPONENTS", "CaravanPlayerModel#getLastToDB", "CaravanPlayerModel#setLastToDB"], "facetIds": ["PERSIST", "COMPENSATE", "SERIALIZE"], "invariantIds": ["INV-MATCH-SAVE-RETRY"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-SAVE-RETRY","protocol":[{"target":"savePlayerModel required Redis failure result","operator":"EQ","expected":"false"}],"serverState":[{"target":"Redis lastToDB on Mongo failure","operator":"EQ","expected":"0"},{"target":"lastToDB storage ownership and JSON annotation","operator":"EQ","expected":"only PlayerMongoModel inherited int; existing two accessors delegate super with JSON name lastToDB; no new/shadow member or Mongo Field/nullObject change"},{"target":"actual ObjectUtils serialized time keys","operator":"EQ","expected":"one lastToDB with same positive DateUtil seconds; no ltdb or duplicate time field"},{"target":"required Mongo failure and final metadata-only Redis failure time","operator":"EQ","expected":"memory and persisted Redis0 retryable; required failure false, metadata-only failure true after both business writes succeeded"}],"persistenceColdReload":[{"target":"Mongo model count after retry","operator":"EQ","expected":"one business increment","coldReloadEntity":"caravan_player"},{"target":"successful DAO save then discard original object and reload actual Redis lastToDB","operator":"EQ","expected":"same nonzero success timestamp without manual setter after deserialize","coldReloadEntity":"actual Redis caravan:player:{unique pid}"},{"target":"old Redis JSON without lastToDB","operator":"EQ","expected":"default0 then one necessary Mongo save; success timestamp survives repeated actual Redis cold reloads","coldReloadEntity":"actual Redis caravan:player:{unique pid}"},{"target":"MappingMongoConverter Entry.model time keys and old field defaults","operator":"EQ","expected":"sole model.lastToDB, no ltdb; existing positive value roundtrips; missing field becomes0","coldReloadEntity":"actual Spring MappingMongoConverter CaravanPlayerModelEntry.model"},{"target":"actual Mapper save then DAO findFresh timestamp and business model","operator":"EQ","expected":"same positive timestamp and same list/count in at least one actual Mongo save/read","coldReloadEntity":"real Mongo caravan_player via CaravanPlayerMapper and CaravanPlayerDao.findFresh"}],"sideEffects":[{"target":"Mongo calls on initial Redis failure","operator":"EQ","expected":"0"},{"target":"inherited two-argument Mongo writes at timestamp delta119/120/121","operator":"EQ","expected":"0/0/1; repeat Redis cold loads within window do not force Mongo"}]} -->

- Given: 隔离唯一玩家和实际Redis键；以ProbeDao只编排首次Redis/必要Mongo/末次元数据false或异常，另用生产ObjectUtils/JSONObject、真实DAO Redis重载、实际MappingMongoConverter及真实Mapper/findFresh验证存储；准备旧缺字段、正时间及119/120/121秒边界。
- When: 调用继承两参 `savePlayerModel(pid,model)`，成功后丢弃原对象经DAO从真实Redis反复重载再保存；旧JSON缺字段0触发必要Mongo后再冷读；实际转换器验证Entry映射并以真实Mapper保存/findFresh至少一例；失败后重试，刷新正式协议另由witness Case覆盖，禁止反序列化后手工setLastToDB补值。
- Then: 首次 Redis 失败不写 Mongo；Mongo 失败内存与 Redis `lastToDB=0` 且下次重试落库；严格大于 120 秒才落 Mongo；仅末次元数据写失败时业务返回 true、两层名单相同且 Redis/内存时间0可重试，绝不把该故障转成发车回滚。
- Cleanup: 清理ProbeDao快照，并仅按唯一玩家/库/精确已知键清本次真实Redis/Mongo数据；恢复测试DAO引用，不触碰共享配置/运行时。
- 载体: `src/test/game/caravanguard/TestCaravanPlayerTimestampPersistence.java#testRealRedisReloadPreservesTimestampAndThrottlesMongo`

## TC-CARAVAN-MATCH-DELETING-BOUNDS 删除中墓碑过滤不触发恢复扫描

<!-- meta: {"id": "TC-CARAVAN-MATCH-DELETING-BOUNDS", "title": "删除中墓碑过滤不触发恢复扫描", "covers": ["BR-5", "EX-10", "AC-18", "DC-2.3", "DR-3.2", "TW-2.3"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchDeletingAcceptance.java#testMatchDeletingBoundsFormalRefreshColdSnapshotsAndSecondAttacker", "testTypes": ["FUNCTIONAL", "PERFORMANCE", "NEGATIVE"], "entryPointIds": ["CARAVAN_GET_OPPONENTS", "PlayerHelper#deletePlayer:CaravanGuardDeleteCoordinator.beforePlayerDelete", "CaravanGuardDeleteListener#onPlayerDelete"], "facetIds": ["QUERY", "VALIDATE", "COMPENSATE"], "invariantIds": ["INV-MATCH-PERSONAL-FILTER", "INV-MATCH-BOUNDED"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-DELETING-BOUNDS","protocol":[{"target":"DELETING owner shown","operator":"EQ","expected":"false"}],"serverState":[{"target":"shared index membership for DELETING","operator":"UNCHANGED","expected":"before refresh"}],"persistenceColdReload":[{"target":"car.sp and car.ds","operator":"UNCHANGED","expected":"before refresh","coldReloadEntity":"FakeCaravanMongoOperations caravan_car"}],"sideEffects":[{"target":"recover and MySQL owner loop calls","operator":"EQ","expected":"0"},{"target":"second authenticated attacker personal-only excluded target and later DELETED cars","operator":"EQ","expected":"second attacker can display first guild-only excluded car; shared index retains it; DELETED removes blocked3 cars; tripwires0"}]} -->

- Given: 多个已过期 DELETING owner，各自历史车海量；候选含其在途车与正常车，mock 记录恢复、按 owner 查车、MySQL owner 读取和索引删除次数。
- When: 正式刷新、组包，并另在确证 DELETED 后重刷。
- Then: DELETING 即使过期也只暂不可选，恢复/投递/owner 全史扫描/MySQL 循环计数全为0，索引不删；墓碑按唯一 owner 分批<=50且总 owner<=30+B；仅 DELETED 确证后删共享索引。
- Cleanup: 删除墓碑、玩家和索引 fixture。
- 载体: `src/test/game/caravanguard/TestCaravanMatchDeletingAcceptance.java#testMatchDeletingBoundsFormalRefreshColdSnapshotsAndSecondAttacker`

## TC-CARAVAN-MATCH-HIGH-RESERVE 高品质缺口跨阶段保留读取预算

<!-- meta: {"id": "TC-CARAVAN-MATCH-HIGH-RESERVE", "title": "高品质缺口跨阶段保留读取预算", "covers": ["BR-5", "EX-11", "AC-16", "AC-17", "DC-2.4", "DR-3.2", "TW-2.1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchQualitySampling.java#testStagedBudgetAndNoSoftReserveExpansion", "testTypes": ["FUNCTIONAL", "BOUNDARY", "PERFORMANCE"], "entryPointIds": ["CARAVAN_GET_OPPONENTS"], "facetIds": ["QUERY", "VALIDATE"], "invariantIds": ["INV-MATCH-BOUNDED"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-HIGH-RESERVE","protocol":[{"target":"GET_OPPONENTS.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"reserved IDs at stage zero","operator":"EQ","expected":"12 when SR and SSR absent"}],"sideEffects":[{"target":"all-stage ID reads","operator":"LTE","expected":"B including duplicates"}]} -->

- Given: 固定种子，近层低品质大量被个人过滤，远层 SR/SSR 非空；另构造近层已满展示而软储备不足、首末层与远层海量车。
- When: 经正式刷新并记录每阶段每品质索引读、重复 ID、窗口和分配名额；纯算法 `reserveForLater` 同时按 s=0..3 测边界。
- Then: 阶段 s 保留 `R=(3-s)×(max(0,2-SR)+max(0,2-SSR))`，远层高品质仍获至少缺口所需机会；满足 12 和最低品质配额后不为软储备外扩；重复读计 B，窗口<=12/每键轮数<=2、pipeline<=50、总新增ID<=B、唯一车加载<=30+B、Mongo重建=0；远层车量增大不按总车量挤占近层名额。
- Cleanup: 清索引 fake 和候选。
- 载体: `src/test/game/caravanguard/TestCaravanMatchQualitySampling.java#testStagedBudgetAndNoSoftReserveExpansion`

## TC-CARAVAN-START-METADATA-FAILURE 末次时间元数据失败不回滚正式发车

<!-- meta: {"id": "TC-CARAVAN-START-METADATA-FAILURE", "title": "末次时间元数据失败不回滚正式发车", "covers": ["BR-4", "AC-1", "DC-2.6", "DC-8.3", "DR-3.3", "TW-2.5", "DC-2.10", "TW-2.2"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanLegacyCharacterization.java#testStartMetadataFailureKeepsRunningAndColdCounts", "testTypes": ["FUNCTIONAL", "RECOVERY", "COMPATIBILITY", "INTEGRATION"], "entryPointIds": ["CARAVAN_START_ESCORT"], "facetIds": ["MUTATE", "PERSIST", "COMPENSATE", "SERIALIZE"], "invariantIds": ["INV-CARAVAN-SAVE-METADATA-NO-ROLLBACK", "INV-MATCH-SAVE-RETRY"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-START-METADATA-FAILURE","protocol":[{"target":"START.result","operator":"EQ","expected":"1"},{"target":"formal START response internal timestamp names","operator":"NOT_CONTAINS","expected":"lastToDB or ltdb, including recursively serialized response fields"}],"serverState":[{"target":"car.status","operator":"EQ","expected":"RUNNING"}],"persistenceColdReload":[{"target":"player.tec and slot.cid","operator":"EQ","expected":"previous+1 and same carId","coldReloadEntity":"caravan_player"},{"target":"metadata-failed START Redis and Mongo timestamp","operator":"EQ","expected":"actual Redis/memory0 retryable; actual successful Mongo keeps positive timestamp while business count/list match","coldReloadEntity":"actual Redis caravan player plus real Mongo caravan_player"}],"sideEffects":[{"target":"start rollback deletes","operator":"EQ","expected":"0"},{"target":"post-START inherited two-argument retry escort count and RUNNING car","operator":"UNCHANGED","expected":"the one successful START count+1, same slot/car; no PREP rollback/delete or second increment"}]} -->

- Given: 正式 PREPARE 后注入只让 CaravanPlayerDao 第三次 Redis 写（必要 Redis、必要 Mongo 已成功后的最后元数据回写）返回 false，记录原 todayEscortCount 与 carId。
- When: 经正式 `CARAVAN_START_ESCORT` 发车；从 Redis 玩家模型和 DAO `findFresh` Mongo 文档冷读，再用继承两参保存重试。
- Then: 发车 `result=1`，车 RUNNING、槽绑定未回 PREP、计数两介质恰 +1，Redis/内存 lastToDB=0，重试不再加次数；未触发失败删车/回滚索引。必要 Redis/Mongo 业务写失败则仍返回 5001。
- Cleanup: 删除车与玩家测试记录。
- 载体: `src/test/game/caravanguard/TestCaravanLegacyCharacterization.java#testStartMetadataFailureKeepsRunningAndColdCounts`

## TC-CARAVAN-MATCH-CONFIG 新旧配表隔离与强校验

<!-- meta: {"id": "TC-CARAVAN-MATCH-CONFIG", "title": "新旧配表隔离与强校验", "covers": ["BR-5", "AC-13", "AC-19", "DC-2.1", "DC-2.8", "DR-3.1", "TW-2.3"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchConfig.java#testDefaultFixtureAndFingerprints", "testTypes": ["FUNCTIONAL", "BOUNDARY", "NEGATIVE", "COMPATIBILITY"], "entryPointIds": ["XLSDataManager#loadCaravanXLSData"], "facetIds": ["INIT", "VALIDATE", "SERIALIZE"], "invariantIds": ["INV-MATCH-FROZEN-POWER"], "status": "IMPLEMENTED", "variantKeys": []} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-CONFIG","protocol":[{"target":"valid enabled configuration dependency","operator":"EQ","expected":"no release progress required; display_count=12 and same-version516=12 remain mandatory"}],"serverState":[{"target":"default match values","operator":"EQ","expected":"candidate30 ttl600 display12 budget120 and 40 layers"},{"target":"mathematically equal integer .0 .00 arrays iv rv","operator":"EQ","expected":"same fingerprints for all six arrays"},{"target":"loaded distinct iv for integer .0 .00 versions","operator":"EQ","expected":"1"}],"sideEffects":[{"target":"old five-layer table selected in new mode","operator":"EQ","expected":"false"},{"target":"original six-array VO JSON after fingerprint capture","operator":"UNCHANGED","expected":"before canonicalization"}]} -->

- Given: 同时加载新 `caravan_guard_match` 单行和新40层 `caravan_guard_power_bucket.xlsx`，旧5层 `caravan_escort_power_bucket.xlsx` 保留；对整型溢出/小数、数组长度、品质重复、min/max/reserve关系、非对称权重、错误阶段、65层/洞/重叠等逐个构造反例。
- When: 用 `XLSDataManager.loadCaravanXLSData` 与 Getter 解析各版本，并在启用点执行校验；更改 refill_interval 后重算 iv/rv。
- Then: 默认 enabled=0、30/600/12/B120，40层与旧5层不混，SSR产出率0仍合法；非法样本全部拒绝且不替换先前有效配置；仅规则参数变化 iv不变/rv变化；enabled=1需现有30/600/12及同版516=12，直接启用且不读取发布进度。
- Cleanup: 恢复 fixture 与加载版本，不改正式生产开关。
- 载体: `src/test/game/caravanguard/TestCaravanMatchConfig.java#testDefaultFixtureAndFingerprints`；R1配套 `src/test/game/caravanguard/TestCaravanMatchConfig.java#testEquivalentIntegerArraysShareFingerprints` 锁定全部六数组整数/.0/.00同iv/rv、loaded去重和VO不回写，既有五方法责任保留。

## TC-CARAVAN-MATCH-INDEX-LIFECYCLE 双版本索引入池出池与派生失败

<!-- meta: {"id": "TC-CARAVAN-MATCH-INDEX-LIFECYCLE", "title": "双版本索引入池出池与派生失败", "covers": ["BR-4", "BR-5", "BR-8", "BR-9", "AC-18", "DC-2.2", "DC-2.3", "DR-1", "TW-2.3"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchIndexLifecycle.java#testOfficialLifecycleMaintainsTwoVersions", "testTypes": ["STATE_TRANSITION", "FUNCTIONAL", "RECOVERY"], "entryPointIds": ["CARAVAN_START_ESCORT", "CARAVAN_ROB_OPPONENT", "CARAVAN_GET_INFO", "CARAVAN_CLAIM_REWARD", "CaravanClaimService#finishExpiredCar", "PlayerHelper#deletePlayer:CaravanGuardDeleteCoordinator.beforePlayerDelete", "CaravanGuardDeleteListener#onPlayerDelete"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "PERSIST", "RESET", "COMPENSATE"], "invariantIds": ["INV-MATCH-FROZEN-POWER", "INV-MATCH-NO-SYNC-REBUILD"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-INDEX-LIFECYCLE","protocol":[{"target":"START.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"RUNNING car new index version membership","operator":"EQ","expected":"two versions at most"}],"persistenceColdReload":[{"target":"car.sp and car.ds","operator":"UNCHANGED","expected":"start snapshot","coldReloadEntity":"caravan_car"}],"sideEffects":[{"target":"index membership after settled","operator":"EQ","expected":"absent"}]} -->

- Given: 两个已加载 iv、旧桶、两个个人槽位、冻结 sp/ds/rev 与可插入运行车；分别准备掠满、已到期、FINISHED、CLAIMING、SETTLED、DELETED 与派生索引写失败。
- When: 经正式 START 入池，正式 ROB 掠满，正式 GET_INFO 惰性运抵，正式 CLAIM 结算与正式删号链清理；每步冷读车真源并观察旧桶及两版品质层键。
- Then: RUNNING 仅在旧桶和至多2新版本中各一次；掠满/到期/领取/删号按已加载车出池，失败发车撤销；真源保存成功而派生写失败不重复扣费/发奖，后台恢复补索引；`sp/ds/rev` 不因索引维护变化，公会车不进个人索引。
- Cleanup: 删除全部车、玩家、墓碑、旧桶和新版索引。
- 载体: `src/test/game/caravanguard/TestCaravanMatchIndexLifecycle.java#testOfficialLifecycleMaintainsTwoVersions`

## TC-CARAVAN-MATCH-FAULTS 刷新依赖失败不得授予攻击资格

<!-- meta: {"id": "TC-CARAVAN-MATCH-FAULTS", "title": "刷新依赖失败不得授予攻击资格", "covers": ["BR-5", "EX-4", "AC-13", "DC-2.6", "DC-2.7", "DR-3.3", "TW-2.2", "DC-2.10"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testOfficialPlayerDaoFaultMatrixAndMetadataColdReload", "testTypes": ["NEGATIVE", "RECOVERY", "INTEGRATION", "COMPATIBILITY"], "entryPointIds": ["CARAVAN_GET_OPPONENTS", "CARAVAN_ROB_OPPONENT", "CaravanMatchService#commit"], "facetIds": ["QUERY", "PERSIST", "VALIDATE", "COMPENSATE", "SERIALIZE"], "invariantIds": ["INV-MATCH-SAVE-RETRY", "INV-MATCH-DISPLAY-ONLY"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-MATCH-FAULTS","protocol":[{"target":"refresh failure.code","operator":"EQ","expected":"AirParam.ERROR_CODE_SERVER_ERROR_5001_服务器响应错误 actual numeric -1"},{"target":"metadata-only DAO warning plus successful witness refresh result","operator":"EQ","expected":"success only after witness write succeeds; witness failure still5001"},{"target":"GET_OPPONENTS/ROB response internal timestamp names","operator":"NOT_CONTAINS","expected":"lastToDB or ltdb"}],"serverState":[{"target":"witness authorization on failed refresh","operator":"EQ","expected":"false"},{"target":"failed witness after business save and timestamp warning","operator":"EQ","expected":"no valid witness and no attack authorization; preserve already saved business model without false rollback"}],"persistenceColdReload":[{"target":"player.toc and lastToDB after each required/metadata write branch","operator":"UNCHANGED","expected":"conditional required-write semantics: first Redis failure does not write Mongo; due Mongo failure may retain new Redis business list with lastToDB0, but no matching witness authorizes it; final metadata warning preserves committed business list","coldReloadEntity":"caravan_player"}],"sideEffects":[{"target":"reward grants on rejected attack","operator":"EQ","expected":"0"}]} -->

- Given: 分别令候选写、删旧 witness、玩家必要 Redis/Mongo 保存、新 witness 写失败；另令仅末次 lastToDB 元数据写失败后 witness 成功或失败。
- When: 每个故障场景经正式刷新，再用正式 ROB 尝试旧 ID 与本次候选 ID；重新刷新恢复场景。
- Then: 必要依赖失败均 5001 且不成功下发、不授权攻击；成功保存模型但 witness 失败可留本次名单，冷读旧 Mongo 或 Redis 仍不能授权；仅末次元数据失败 + witness 成功可刷新成功并授权最终展示 ID，随后 witness 失败则仍 5001；不回滚已成功业务保存。
- Cleanup: 清理玩家、候选与 witness 故障注入。
- 载体: `src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testOfficialPlayerDaoFaultMatrixAndMetadataColdReload`

## TC-CARAVAN-TARGET-FORMATION 目标详情与编队使用冻结战力

<!-- meta: {"id": "TC-CARAVAN-TARGET-FORMATION", "title": "目标详情与编队使用冻结战力", "covers": ["BR-4.2", "BR-5.1", "BR-5.2", "AC-8", "DC-1.3", "DC-2.10", "DR-1", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanGuardProtocols.java#testTargetFormationMatchesFrozenPower", "testTypes": ["FUNCTIONAL", "INTEGRATION"], "entryPointIds": ["CARAVAN_START_ESCORT", "CARAVAN_GET_TARGET_DETAIL", "CARAVAN_GET_TARGET_FORMATION"], "facetIds": ["INIT", "QUERY", "SERIALIZE", "PERSIST"], "invariantIds": ["INV-CARAVAN-SNAPSHOT-IMMUTABLE"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-TARGET-FORMATION","protocol":[{"target":"DETAIL.power and FORMATION.power","operator":"EQ","expected":"frozen car.sp"}],"serverState":[{"target":"formation.team_id","operator":"EQ","expected":"2"}],"persistenceColdReload":[{"target":"car.sp and car.ds","operator":"UNCHANGED","expected":"start snapshot","coldReloadEntity":"caravan_car"}],"sideEffects":[{"target":"live owner mutations reflected in target defense","operator":"EQ","expected":"false"}]} -->

- Given: 正式发车选编队2，DAO `findFresh` 记录车 `sp/tid/ds`，随后提高车主 live 战力并切换主编队。
- When: 其他玩家经正式 `GET_TARGET_DETAIL` 和 `GET_TARGET_FORMATION` 读取该 car_id。
- Then: 两协议的 `power` 都等于冷读 `sp` 而非 live 值，阵容 `team_id=2`；详情含既定车主/剩余货物字段，编队字段符合现网面板结构；车 `sp/ds` 再冷读未变。
- Cleanup: 删除车、双方玩家与缓存。
- 载体: `src/test/game/caravanguard/TestCaravanGuardProtocols.java#testTargetFormationMatchesFrozenPower`（Task 5 新增）。

## TC-CARAVAN-START-ROLLBACK 发车必要保存失败保留准备车并退索引

<!-- meta: {"id": "TC-CARAVAN-START-ROLLBACK", "title": "发车必要保存失败保留准备车并退索引", "status": "IMPLEMENTED", "covers": ["BR-4", "EX-1", "EX-2", "EX-3", "AC-1", "DC-8.3", "DR-1", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanMatchIndexLifecycle.java#testOfficialFailedStartRemovesBothVersionsAndKeepsPrep", "testTypes": ["NEGATIVE", "RECOVERY", "STATE_TRANSITION"], "entryPointIds": ["CARAVAN_PREPARE_CAR", "CARAVAN_START_ESCORT", "CARAVAN_UNLOCK_SLOT"], "facetIds": ["VALIDATE", "MUTATE", "PERSIST", "COMPENSATE"], "invariantIds": ["INV-START-ESCORT-ROLLBACK", "INV-COMMAND-COST-ATOMIC"]} -->
<!-- qa: {"id":"TC-CARAVAN-START-ROLLBACK","protocol":[{"target":"failed START.code","operator":"EQ","expected":"5001"},{"target":"failed START.STATE","operator":"EQ","expected":"fail"}],"serverState":[{"target":"car exists after required player save failure","operator":"EQ","expected":"true"}],"persistenceColdReload":[{"target":"car.ss","operator":"EQ","expected":"STATUS_PREP","coldReloadEntity":"caravan_car"},{"target":"car.st","operator":"EQ","expected":"0","coldReloadEntity":"caravan_car"},{"target":"car.et","operator":"EQ","expected":"0","coldReloadEntity":"caravan_car"},{"target":"car.tid","operator":"EQ","expected":"0","coldReloadEntity":"caravan_car"},{"target":"player.tec","operator":"UNCHANGED","expected":"before rejected start; failed start consumes no escort count","coldReloadEntity":"caravan_player"}],"sideEffects":[{"target":"legacy index membership after failed start","operator":"EQ","expected":"absent"},{"target":"old and new derived index membership of failed car","operator":"EQ","expected":"absent after cleanup if a background worker had indexed the temporary RUNNING state"}]} -->

- Given: 正式准备已有PREP车并冻结其carId、槽位绑定、发车前计数与索引；注入玩家 DAO 必要 Redis 写或应落 Mongo 写失败（R1真实载体仅注入fixture.mongo.failNextSave，先Arrange旧桶与两个iv的成员模拟后台已看见RUNNING）。另检查功能关闭、未解锁/空槽和今日满4次的前置拒绝。解锁保留协议用现有锁槽 fixture 测成本不重复扣。PREPARE新插入车的绑定保存失败另按DC-7.0删除新车，不能套用本START保留语义。
- When: 正式 `START_ESCORT`，并对保留解锁入口正式 `UNLOCK_SLOT` 作边界调用；从独立 DAO 冷读玩家、车、索引。
- Then: START必要保存失败返回STATE=fail/code=5001，已有准备车仍存在且回到STATUS_PREP，清除发车st/et/tid（均0），保留原carId和槽位绑定；不占今日发车次数，未投放旧索引或撤销临时RUNNING被后台加入的旧/新派生索引。不是删除已有PREP车。前置拒绝不扣物资；解锁协议仅使合法锁槽转 EMPTY。与 `TC-CARAVAN-START-METADATA-FAILURE` 对照，必要业务写已成功后仅末次元数据失败不能走本回滚分支。
- Cleanup: 清理车、玩家、道具、锁槽与索引。
- 载体: `src/test/game/caravanguard/TestCaravanMatchIndexLifecycle.java#testOfficialFailedStartRemovesBothVersionsAndKeepsPrep`。R1已实跑正式PREPARE/START，断言STATE=fail/5001、Fake DAO findFresh车非null且PREP、st/et/tid均0、玩家计数未增/槽位原绑定保留、旧桶与两个iv及所有索引层成员清除、indexDaoReads=0。载体IMPLEMENTED；必要Redis失败、其它UNLOCK/前置拒绝边界及真实Mongo/Redis仍待最终VERIFY，未写整TC执行通过证据。原StartAndMatching旧方法实跑只覆盖5001/PREP/0zadd，作为历史配套保留。

## TC-CARAVAN-LEGACY-PREPARE-QUALITY 旧准备与刷新品质概率格子保持不变

<!-- meta: {"id": "TC-CARAVAN-LEGACY-PREPARE-QUALITY", "title": "旧准备与刷新品质概率格子保持不变", "covers": ["BR-2", "BR-2.1", "BR-3", "BR-4.1", "EX-2", "AC-1", "DC-1.1", "DC-1.2", "DC-4.1", "DC-4.5", "DC-7.0", "DC-7.1", "DC-7.2", "DC-7.3", "TW-1"], "priority": "P1", "carrier": "src/test/game/caravanguard/TestCaravanRefreshAndClaimReset.java#testRefreshQualityIncrementGuarantee", "testTypes": ["FUNCTIONAL", "BOUNDARY"], "entryPointIds": ["CARAVAN_PREPARE_CAR", "CARAVAN_REFRESH_QUALITY"], "facetIds": ["INIT", "VALIDATE", "MUTATE", "PERSIST", "SERIALIZE"], "invariantIds": ["INV-COMMAND-COST-ATOMIC"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-LEGACY-PREPARE-QUALITY","protocol":[{"target":"REFRESH.result","operator":"EQ","expected":"1"}],"serverState":[{"target":"car.gc","operator":"INCREASES_BY","expected":"1"}],"persistenceColdReload":[{"target":"car.q and car.rws","operator":"EQ","expected":"configured roll and regenerated 8 to 12 slots","coldReloadEntity":"caravan_car"}],"sideEffects":[{"target":"Player refresh material","operator":"DECREASES_BY","expected":"configured cost"}],"regression":[{"target":"protected old behavior","operator":"UNCHANGED","expected":"baseline behavior before match change"}]} -->

- Given: 既有准备/刷新 fixture 建空槽与足额道具；读取品质权重 1~6、随机格子 5~9、固定库及 Player 成本前值。
- When: 正式 PREPARE 后对同车连续刷新到第6次、继续第7次；道具不足、空槽/非PREP车走拒绝分支；同时运行 `TestCaravanPrepareCar`、`TestCaravanQualityRewardGenerator` 和 `TestCaravanRefreshAndClaimReset` 的相邻已有方法。
- Then: 初始品质只2..6，6次及以后按配置保底 SR 5，仍可继续刷新并重洗格子；每次成功扣道具一次并冷读车 `gc/q/rws`、Player 资源；随机+固定格数为8..12；失败不扣费、不改车。若相邻已有方法仅测内部 Service，此 Case 保留路径 B 正式协议复核责任。
- Cleanup: 删除车、玩家、资源与配置 fixture。
- 载体: `src/test/game/caravanguard/TestCaravanRefreshAndClaimReset.java#testRefreshQualityIncrementGuarantee`；完整 suite 是本 Case 的必要配套，单方法不宣称覆盖所有概率边界。

## TC-CARAVAN-LEGACY-ROB-LIMIT 胜败/互斥/日限额/掠满旧行为回归

<!-- meta: {"id": "TC-CARAVAN-LEGACY-ROB-LIMIT", "title": "胜败互斥日限额掠满旧行为回归", "covers": ["BR-6", "BR-7", "EX-3", "EX-4", "AC-3", "AC-4", "AC-5", "DC-1.6", "DC-3.1", "DC-4.2", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testRobRecoveryAndLegacyRobLimitColdResources", "testTypes": ["FUNCTIONAL", "CONCURRENCY", "BOUNDARY"], "entryPointIds": ["CARAVAN_ROB_OPPONENT"], "facetIds": ["VALIDATE", "MUTATE", "PERSIST", "RESET", "COMPENSATE"], "invariantIds": ["INV-ROB-CAR-LOCKED", "INV-ROB-DAILY-QUOTA", "INV-ROB-RECOVERABLE"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-LEGACY-ROB-LIMIT","protocol":[{"target":"ROB after N successes.code","operator":"EQ","expected":"20923"}],"serverState":[{"target":"car.rc","operator":"EQ","expected":"configured max robbed count"}],"persistenceColdReload":[{"target":"car.rrw","operator":"GTE","expected":"historical empty-rws fallback only: original1000 ->850 ->700, lower bound550; fixed numRob/random reward slots use their own existing tests","coldReloadEntity":"FakeCaravanMongoOperations caravan_car"},{"target":"Player diamond balance and resource grants after formal ROB/rejection","operator":"EQ","expected":"ResourceStore JSON reload1150 then1300; grants1 then2; rejected20923 leaves1300/grants2","coldReloadEntity":"ResourceStore saved Player JSON fixture (not actual PlayerMapper/ItemHelper)"}],"sideEffects":[{"target":"battle defeat reward grant","operator":"EQ","expected":"0"}],"regression":[{"target":"protected old behavior","operator":"UNCHANGED","expected":"baseline behavior before match change"}]} -->

- Given: RUNNING 车在0/N-1/N次被掠边界、攻击方今日0/4次，另设车锁忙、CAS冲突、战败、满包、PVP失败与发奖失败；保存旧奖励/车计次前值。
- When: 正式 ROB 协议依次触发有效胜利与各拒绝，运行既有 RobStateMachine 14 方法作旧链回归。
- Then: 满N立即出池、后续攻击20923且车主仍可领剩余；未开战拒绝不扣日次数；车忙20922、满包9001、PVP失败5001；胜利车 `rc+1`、剩余按原始15%和55%保底扣、攻击方奖一次。攻击方胜利时 `todayRobCount` 增加 1；战败时保持 0 并记录失败冷却。
- Cleanup: 删除车、日志、资源、锁和玩家。
- 载体: `src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testRobRecoveryAndLegacyRobLimitColdResources` 与同类其他边界方法；最终正式路径 B 再逐项复核。

## TC-CARAVAN-LEGACY-CLAIM-DELETE 旧领取、删号与终态存储保护

<!-- meta: {"id": "TC-CARAVAN-LEGACY-CLAIM-DELETE", "title": "旧领取删号与终态存储保护", "covers": ["BR-8", "BR-9", "EX-5", "EX-6", "AC-6", "AC-9", "DC-1.2", "DC-1.4", "DC-4.4", "DC-5.2", "DC-8.4", "DR-1", "TW-1"], "priority": "P0", "carrier": "src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testLegacyClaimDeleteFormalLifecycleExactOwnerCleanup", "testTypes": ["STATE_TRANSITION", "RECOVERY", "IDEMPOTENCY"], "entryPointIds": ["CARAVAN_GET_INFO", "CARAVAN_CLAIM_REWARD", "CaravanClaimService#finishExpiredCar", "PlayerHelper#deletePlayer:CaravanGuardDeleteCoordinator.beforePlayerDelete", "CaravanGuardDeleteListener#onPlayerDelete", "CaravanGuardDeleteCoordinator#beforePlayerDelete", "CaravanGuardDeleteCoordinator#onPlayerDelete"], "facetIds": ["QUERY", "VALIDATE", "MUTATE", "PERSIST", "RESET", "COMPENSATE"], "invariantIds": ["INV-CLAIM-IDEMPOTENT", "INV-DELETE-FENCE"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-LEGACY-CLAIM-DELETE","protocol":[{"target":"repeat CLAIM.code","operator":"EQ","expected":"20924"}],"serverState":[{"target":"car.status","operator":"EQ","expected":"SETTLED"}],"persistenceColdReload":[{"target":"slot.ss and slot.cid","operator":"EQ","expected":"EMPTY and null","coldReloadEntity":"caravan_player"},{"target":"settled car, running own car and unrelated owner after exact deletion","operator":"EQ","expected":"own model absent, RUNNING becomesCANCELLED, SETTLED staysSETTLED, unrelated car JSON unchanged; ResourceStore1250/grants1","coldReloadEntity":"FakeCaravanMongoOperations caravan_player/caravan_car plus ResourceStore saved Player JSON"}],"sideEffects":[{"target":"duplicate reward grants","operator":"EQ","expected":"0"}],"regression":[{"target":"protected old behavior","operator":"UNCHANGED","expected":"baseline behavior before match change"}]} -->

- Given: RUNNING 车到期，另有 FINISHED 未领、已 SETTLED、CLAIMING、删号 DELETING/DELETED 各状态；用测试端修改被测车 endTime，不改全局时钟。
- When: 正式 GET_INFO 惰性翻状态、CLAIM 手动领与重复领、正式删号前后链；运行现有 ClaimRecovery 和 DeleteFence 相邻方法。
- Then: FINISHED 可长期保留；一次领取发当前剩余并平铺返回、冷读 SETTLED/EMPTY/`carId=null`/30天终态TTL，重复领不二次发；DELETING 挡奖、DELETED 清车与玩家缓存/文档；删号后其他人不再匹配。无需超时邮件或自动清槽。
- Cleanup: 删除车、玩家、墓碑、邮件观察记录和索引。
- 载体: `src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testLegacyClaimDeleteFormalLifecycleExactOwnerCleanup` 与既有 DeleteFence suite；本轮索引双版变化由 `TC-CARAVAN-MATCH-INDEX-LIFECYCLE` 单独验证。

## TC-CARAVAN-GUILD-MODEL-BOUNDARY 公会模型占用唯一且协议关闭

<!-- meta: {"id": "TC-CARAVAN-GUILD-MODEL-BOUNDARY", "title": "公会模型占用唯一且协议关闭", "covers": ["BR-G1", "BR-G2", "BR-G3", "BR-G4", "EX-7", "EX-8", "AC-10", "AC-11", "DC-1.5", "DC-6.1", "DC-6.2", "DR-1"], "priority": "P1", "carrier": "src/test/game/caravanguard/TestCaravanGuildOccupancy.java#testConcurrentOccupyAllowsOnlyOne", "testTypes": ["COMPATIBILITY", "CONCURRENCY", "NEGATIVE"], "entryPointIds": ["CARAVAN_GET_OPPONENTS"], "variantKeys": ["TARGET_GUILD"], "facetIds": ["INIT", "VALIDATE", "PERSIST", "SERIALIZE"], "invariantIds": ["INV-MATCH-PERSONAL-FILTER"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-GUILD-MODEL-BOUNDARY","protocol":[{"target":"guild write protocol success count","operator":"EQ","expected":"0"}],"serverState":[{"target":"guild occupancy records per guild","operator":"LTE","expected":"1"}],"sideEffects":[{"target":"guild cars in personal opponents","operator":"EQ","expected":"0"}]} -->

- Given: 公会占用模型存在一辆 PREP/RUNNING/FINISHED 车，另一创建竞争；四车厢/乘客/暂存/独立领取字段可序列化；个人候选中混入公会键。
- When: 运行既有 `TestCaravanGuildOccupancy` 的并发占用、模型序列化、关闭协议方法，并经正式个人 GET_OPPONENTS 查询。
- Then: 同一公会占用主键最多一辆，未领 FINISHED 不释放；P2 公会写协议无成功响应，个人列表不含公会车，正式 wire 省略 null 的 `guild_train` 键、读取值为 null；模型字段保留二期形态，不能把公会抢奖公式计入本轮个人匹配通过。
- Cleanup: 清理公会占用、车、玩家与索引。
- 载体: `src/test/game/caravanguard/TestCaravanGuildOccupancy.java#testConcurrentOccupyAllowsOnlyOne`，同类其余两方法为配套。

## TC-CARAVAN-LEGACY-UNLOCK-SLOT 旧槽位解锁保留入口和初始双槽

<!-- meta: {"id": "TC-CARAVAN-LEGACY-UNLOCK-SLOT", "title": "旧槽位解锁保留入口和初始双槽", "covers": ["BR-2", "EX-1", "EX-2", "AC-1", "DC-1.1", "DC-8.1", "DC-8.2", "TW-1"], "priority": "P1", "carrier": "src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testLegacyUnlockSlotFormalRejectionsAndColdResources", "testTypes": ["FUNCTIONAL", "COMPATIBILITY", "NEGATIVE"], "entryPointIds": ["CARAVAN_GET_INFO", "CARAVAN_UNLOCK_SLOT"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "PERSIST", "SERIALIZE"], "invariantIds": ["INV-COMMAND-COST-ATOMIC"], "status": "IMPLEMENTED"} -->
<!-- qa: {"id":"TC-CARAVAN-LEGACY-UNLOCK-SLOT","protocol":[{"target":"GET_INFO empty default slot2 visible entries","operator":"EQ","expected":"0; one already RUNNING slot1 remains visible"}],"serverState":[{"target":"new player unlockedSlots","operator":"EQ","expected":"2"}],"persistenceColdReload":[{"target":"slot 1 and 2 status","operator":"EQ","expected":"EMPTY and EMPTY","coldReloadEntity":"FakeCaravanMongoOperations caravan_player"},{"target":"historical one-slot account formal UNLOCK2 conditions/materials/success balance","operator":"EQ","expected":"30008 leaves1000/deduct0;2001 leaves50/deduct0;success typed14/count75 leaves925/deduct1; current new account default two slots unchanged","coldReloadEntity":"ResourceStore saved Player JSON fixture (not actual PlayerMapper/ItemHelper)"}],"sideEffects":[{"target":"material on rejected unlock","operator":"UNCHANGED","expected":"before unlock"}],"regression":[{"target":"protected old behavior","operator":"UNCHANGED","expected":"baseline behavior before match change"}]} -->

- Given: 新玩家初次打开押镖、另一个 fixture 有锁槽与解锁材料，配置等级/VIP未达与达标各一。
- When: 经正式 GET_INFO/UNLOCK_SLOT 执行；并运行既有 PlayerSlotHealing 的双槽初始化方法。
- Then: 新模型槽1/2均 EMPTY、carId=null、unlockedSlots=2，GET_INFO 省略空槽与 unlocked_slots；保留的解锁入口只对合格 LOCKED 扣材料一次并创建 EMPTY，失败不改变 Player 或模型冷态。
- Cleanup: 清理玩家与道具 fixture。
- 载体: `src/test/game/caravanguard/TestCaravanRefreshAcceptance.java#testLegacyUnlockSlotFormalRejectionsAndColdResources`；正式保留协议需配合旧 Action 测试/路径 B，不能用初始化单测代替协议结果。

## 加载补充覆盖模型（2026-10-13，PLAN 增量）

本节追加 9 条 TC，保留前述 35 条 ID、步骤、断言和金样载体。依据正式批准 DC-2.11～2.13/DR-3.4/TW-2.6 与 04；编制时新增载体均为PLANNED；Task2实现后九条已映射到TestCaravanConfigLoading真实方法并标IMPLEMENTED。QA本次仅同步记录，未写Java/执行测试/启动运行时，未生成整个功能executionEvidence。解析/引用/启动用例走路径 A；旧选源表征走路径 A 正式协议与 Mongo 冷读，最终仍需路径 B 真实依赖链。Task1 23金样与Task2原六生命周期已在初次最终联合重跑，R1新增正式失败发车后七生命周期再次通过；其成功范围以下节证据为准，不能代替缺失子场景与最终业务验证。

| 覆盖维度与方法 | 输入或状态边 | Case 与载体方法 |
|---|---|---|
| 原值等价类、边界值 | NUMBER/STRING 精确整数、缺列/缺值、小数/溢出/公式/错误、重复 ID、JSON 数组 | TC-CARAVAN-CONFIG-RAW / TestCaravanConfigLoading#testStrictOriginalCells |
| 控制元数据与正反对照 | CtrlCol/Keyword 空、Begin、Over 先终止、全空尾/中间空行、真实40层/旧5层 | TC-CARAVAN-CONFIG-CONTROL / TestCaravanConfigLoading#testRealFortyBucketsControlRow |
| 热更失败补偿与旧保护 | 坏规则/依赖/已声明缺页、default 原四页零发布、多版本旧选源不变 | TC-CARAVAN-CONFIG-HOT-REJECT / TestCaravanConfigLoading#testInvalidReloadKeepsWorkbook |
| 热更合法迁移、重入 | cache 冷/热、新 Map 替换、旧引用不 clear、rv-only 与 iv 边界变化、重复加载 | TC-CARAVAN-CONFIG-HOT-ACCEPT / TestCaravanConfigLoading#testValidReloadReplacesNewReferences |
| 版本选择决策表 | default + 两版本、明确目录/客户端选版、同版 quality/516、缺依赖拒绝不补洞 | TC-CARAVAN-CONFIG-VERSIONS / TestCaravanConfigLoading#testResolvedVersionIsolation |
| 并发与顺序 | 同版 rule/power/capture latch 双顺序；异版本交错；锁外解析需发布前重验 | TC-CARAVAN-CONFIG-CONCURRENT / TestCaravanConfigLoading#testConcurrentReloadAndCapture |
| 未标注回归 | 旧四页/escort/其他 VO 数值与公式原行为；同实例多页 header 不残留 | TC-EXCEL-LEGACY-PARSING / TestCaravanConfigLoading#testLegacyParserCharacterization |
| 旧来源表征与状态副作用 | default/版本概率、奖励、时长刻意不同；enabled=0 与 cache 冷/热；正式准备→刷新→发车，冷读 | TC-CARAVAN-CONFIG-LEGACY-SOURCE / TestCaravanConfigLoading#testLegacySourceSelectionByOfficialProtocol |
| 初始化状态/决策表 | 无三文件、旧四页、有历史power无match、完整disabled/enabled、声明而非法；串/并行末检查 | TC-CARAVAN-CONFIG-STARTUP-STATES / TestCaravanConfigLoading#testStartupPresenceAndLoadOrdering |

新配置状态为 `LEGACY_UNAVAILABLE → BUCKET_PRELOADED(no rule) → COMPLETE_DISABLED/COMPLETE_ENABLED`；前两态不授予新模式使用权限。已发布完整配置的非法热更保持原态和原引用，删除 match 页也不能退为 unavailable；同版 capture 只能读一组已校验引用。完整 enabled=1 还需同版516=12，新匹配无需任何发布进度；配置加载不访问Redis，正式刷新由本轮DIRECT-ENABLE用例核验。

测试 fixture 只写临时目录中的真实 xlsx，复制正式 workbook 的控制行/原页作为输入；不得改正式40层/旧5层或现行来源规避缺陷。每个非法子场景从全新合法基线只变一个维度；断言文件/sheet/行/列/原值的异常证据，不仅断言抛了异常。可能 System.exit 的**启动外层**失败政策用子 JVM 和 exit/log 捕获，严格解析器及热更必须在服务进程中拒绝且进程存活。并发用 latch 明确 happens-before、保存引用 identity 与内容快照，不靠 sleep 猜顺序；记录 capture/加载耗时，禁止加入未经契约批准的固定性能阈值。纯加载 Case 没有玩家协议、业务落库、奖励或邮件，以下 N_A 均说明原因；旧来源 Case 则必须协议/资源/冷读三层具备。

**配表输入定位**：`TestCaravanConfigLoading` 通过 `ConfiguredExcelTestSource` 从当前工程 `AirExcelConfig.json` 的平台字段选定最大数字版本，同次读取固定该版本。最新表缺失直接失败，不回退默认目录、旧数字版本或仓库 `resource/data`。控制行对照的旧五层表、旧选源用例的 escort 时长表使用显式 `legacyTable` 入口读取配置根下 `default_version` 的历史夹具，日志标记 `LEGACY_FIXTURE`；需要修改时仅写入隔离副本。临时目录中名为 `default_version` 的场景仍保留，用来验证生产兼容行为，不代表真实最新配置来源。`TestConfiguredExcelTestSource` 使用临时工程验证数字选版及版本固定、最新缺表不回退、历史来源显式选择、缺失/损坏配置、平台字段隔离以及缺根目录/数字版本；这些定位单测不启动 Spring 或 Tomcat。

**冷启动显式来源**：`TestCaravanLegacyOnlineStartup` 的 `caravan.legacy.source` 只在未指定时解析工程默认配置；显式目录优先、允许目录名含空格，空值/非法路径/文件/缺失目录均报错而不回退。`TestConfiguredExcelTestSource` 覆盖显式来源不触发默认解析、未指定时按工程配置选版，以及无效显式值不回退。常用 `caravan-config` Profile 同时执行真实配表与路径回归；`caravan-startup-smoke` 仅按需验证 fresh 单场景，不代表完整启动矩阵，不作为 T2 默认步骤。

## TC-CARAVAN-CONFIG-RAW 真实 xlsx 原始业务值严格解析

<!-- meta: {"id": "TC-CARAVAN-CONFIG-RAW", "title": "真实xlsx原始业务值严格解析", "covers": ["BR-5", "AC-18", "AC-19", "DC-2.8", "DC-2.11", "DR-3.4", "TW-2.6"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanConfigLoading.java#testStrictOriginalCells", "testTypes": ["FUNCTIONAL", "NEGATIVE", "BOUNDARY"], "entryPointIds": ["ExcelX2Bean#loadRecords", "ExcelX2Bean#loadStrictRecords"], "variantKeys": ["XLS_STRICT_CARAVAN_MATCH", "XLS_STRICT_CARAVAN_POWER"], "facetIds": ["VALIDATE", "SERIALIZE"], "invariantIds": ["INV-XLS-EXACT-SOURCE"]} -->
<!-- qa: {"id":"TC-CARAVAN-CONFIG-RAW","serverState":[{"target":"strict valid numeric/text integer value","operator":"EQ","expected":"original BigDecimal exact integer including mathematical integer 1.0"},{"target":"invalid rows accepted count","operator":"EQ","expected":"0 across ID fractional/nonpositive/duplicate, required header/value absent, overflow, invalid types and arrays"},{"target":"strict failure diagnostic","operator":"CONTAINS","expected":"source file sheet row column original value"}],"sideEffects":[{"target":"strict parser exits JVM","operator":"EQ","expected":"false"},{"target":"active configuration publish count","operator":"EQ","expected":"0; loadRecords returns candidate maps only"}]} -->

- 无此层义务（保留原因，非待执行占位）: protocol: loadRecords directly parses temporary xlsx without a player request；persistenceColdReload: temporary parser candidates do not write Redis or Mongo。Schema省略对应无玩家协议/无玩家存储断言类别；下列真实配置/副作用/并发断言及其它Case正式冷读义务保持。

- Given: 用 POI 创建两种新 VO 的临时真实 xlsx；match现行17列和power完整5列，按06的 #/! 规范化及 #[] 数组列；合法业务行的 CtrlCol/Keyword 空、enabled=0，已退休发布列不属于现行requiredColumns。按表逐项复制基线，分别设置 id 首列 numeric/text 1.5、id=0/-1/重复1、int最大/最大+1/最小-1、long最大/最大+1/最小-1、业务单元格 missing/BLANK/空白、每个现行业务与控制必需列缺失、布尔/错误/公式/NaN/Infinity、数组非JSON/不完整括号/非整数/溢出；业务合法范围与类型范围分开断言，不把精确合法但业务负值当正例。
- When: 每个子场景均由真实文件调用 `ExcelX2Bean#loadRecords` 对应 VO，实际走 strict 分发而非手工new VO；列/值原始错误检查不通过时记录完整异常。合法 1.0 和文本整数应成功，非整数或越界在缩窄前拒绝；同一合法业务表可解析enabled=1且无发布字段；仍校验同版516及30/600/12业务约束。
- Then: 两VO严格分支保留数学整数原值；所有非法子场景无候选返回、无重复ID覆盖、无补数组括号、无double/intValue截断；异常含文件/sheet/行/列/原值。CtrlCol/Keyword 普通行空值正例不误拒；Keyword不能免除缺业务值校验；parser不System.exit、不发布活动引用。
- Cleanup: 关闭workbook/流，删除测试临时目录并恢复隔离实例；无玩家、Redis/Mongo测试数据。
- 载体: `src/test/game/caravanguard/TestCaravanConfigLoading.java#testStrictOriginalCells`（IMPLEMENTED；仅载体实现并实跑，完整TC待最终VERIFY）。

## TC-CARAVAN-CONFIG-CONTROL 控制行先终止与合法 long 精确保留

<!-- meta: {"id": "TC-CARAVAN-CONFIG-CONTROL", "title": "控制行先终止与合法long精确保留", "covers": ["BR-5", "AC-18", "AC-19", "DC-2.11", "DR-3.4", "TW-2.6"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanConfigLoading.java#testRealFortyBucketsControlRow", "testTypes": ["FUNCTIONAL", "BOUNDARY", "COMPATIBILITY"], "entryPointIds": ["ExcelX2Bean#loadRecords", "ExcelX2Bean#loadStrictRecords"], "variantKeys": ["XLS_STRICT_CARAVAN_POWER", "XLS_STRICT_CARAVAN_MATCH", "XLS_LEGACY_ESCORT_BUCKET"], "facetIds": ["INIT", "VALIDATE", "SERIALIZE"], "invariantIds": ["INV-XLS-EXACT-SOURCE"]} -->
<!-- qa: {"id":"TC-CARAVAN-CONFIG-CONTROL","serverState":[{"target":"formal power bucket candidate count","operator":"EQ","expected":"40"},{"target":"unannotated escort bucket count","operator":"EQ","expected":"5"},{"target":"long parsed values","operator":"EQ","expected":"2147483648 and text 9223372036854775807 exactly"},{"target":"Over parsed business rows","operator":"EQ","expected":"0 including empty/invalid numeric cells and following rows"},{"target":"Begin or blank controls with missing business field accepted","operator":"EQ","expected":"false"}],"sideEffects":[{"target":"formal source workbook modification count","operator":"EQ","expected":"0"}]} -->

- 无此层义务（保留原因，非待执行占位）: protocol: xlsx parser regression has no player request；persistenceColdReload: parser reads temporary xlsx only。Schema省略对应无玩家协议/无玩家存储断言类别；下列真实配置/副作用/并发断言及其它Case正式冷读义务保持。

- Given: 原样复制正式40层power（末行Over空long）及旧escort5层；额外临时power用合法numeric原始2147483648和文本Long.MAX_VALUE；两个新VO分别构造CtrlCol/Keyword空、Begin、有业务值、Over/over带空或故意非法id/long/数组及其后有效行，全空尾行；另构造中间空行后有业务行的反例。
- When: 经 `loadRecords` 解析实际文件，两个新VO走strict、escort走未标注原分支；同样空业务字段分别搭配Begin/空CtrlCol与Over作正反对照。
- Then: 真实40层返回40，旧表返回5；超int合法long与文本Long.MAX_VALUE精确保留；Over不建VO也不转换任意业务值、后续行不消费。Begin不是终止，普通空控制字段合法但业务缺值必须失败；仅现行业务/控制必需列须存在，不要求发布字段；全空尾行可结束，中间空行后有业务行拒绝。不能删Over或改正式边界让测试通过。
- Cleanup: 关闭流/workbook并删临时文件，核对正式源/fixture校验和未变化。
- 载体: `src/test/game/caravanguard/TestCaravanConfigLoading.java#testRealFortyBucketsControlRow`（IMPLEMENTED；仅载体实现并实跑，完整TC待最终VERIFY）。

## TC-CARAVAN-CONFIG-HOT-REJECT 正式非法热更零发布

<!-- meta: {"id": "TC-CARAVAN-CONFIG-HOT-REJECT", "title": "正式非法热更零发布", "covers": ["BR-5", "AC-18", "AC-19", "DC-2.11", "DC-2.12", "DC-2.13", "DR-3.4", "TW-2.6"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanConfigLoading.java#testInvalidReloadKeepsWorkbook", "testTypes": ["NEGATIVE", "RECOVERY", "INTEGRATION"], "entryPointIds": ["MultipleDataManager#loadFileByVersion", "ExcelInfo#loadExcelData", "XLSDataManager#loadCaravanXLSData", "CaravanMatchConfig#resolve"], "variantKeys": ["XLS_STRICT_CARAVAN_MATCH", "XLS_STRICT_CARAVAN_POWER", "XLS_CARAVAN_SAME_VERSION_QUALITY_VIEW", "XLS_LEGACY_CARAVAN_SHEETS"], "facetIds": ["VALIDATE", "MUTATE", "QUERY", "RESET", "COMPENSATE"], "invariantIds": ["INV-XLS-INVALID-KEEPS-ACTIVE", "INV-XLS-LEGACY-SOURCE", "INV-XLS-VERSION-REFERENCE"]} -->
<!-- qa: {"id":"TC-CARAVAN-CONFIG-HOT-REJECT","serverState":[{"target":"active rule bucket dedicatedQuality identity and contents","operator":"UNCHANGED","expected":"captured valid references before rejected reload"},{"target":"old and fresh contexts iv rv","operator":"UNCHANGED","expected":"pre-reload fingerprints"},{"target":"default original four containers identity and contents","operator":"UNCHANGED","expected":"before same-workbook invalid new sheet reload"}],"sideEffects":[{"target":"new or default old page publication count","operator":"EQ","expected":"0"},{"target":"reload service JVM remains alive","operator":"EQ","expected":"true"}],"regression":[{"target":"multi-version original four Getter outputs","operator":"UNCHANGED","expected":"original fallback source before failure including cache warmup"}]} -->

- 无此层义务（保留原因，非待执行占位）: protocol: configuration management loadFileByVersion is the Act, without player mutation；persistenceColdReload: loader publishes in-memory configuration and writes no player persistence。Schema省略对应无玩家协议/无玩家存储断言类别；下列真实配置/副作用/并发断言及其它Case正式冷读义务保持。

- Given: default和版本目录都有合法旧来源；先完整加载合法rule/bucket/专用品质/516并保存各Map identity、内容与context iv/rv，分别cache冷/预热。临时guard的旧四页故意改变概率/奖励/时长，而新页分别设置小数/坏表头/空业务值/重复ID、错误品质依赖、enabled1但516=15；power分别缺范围/断层/>64/原值溢出；已有效rule后删除match页或坏页也作独立反例。
- When: 多版本所有反例调用正式 `MultipleDataManager#loadFileByVersion(version, excelName)` → `ExcelInfo#loadExcelData`；默认路径调用正式 `XLSDataManager#loadCaravanXLSData`，且使用本次workbook候选验证，不手调setter模拟热更。失败后再次 resolve 并读旧四Getter。
- Then: 每个已声明非法场景拒绝，服务继续；旧rule/bucket/专用品质 identity、值及iv/rv不变，已有context可继续读取；默认原四页在新候选校验之前零写入、也保持原identity/值。多版本不会新写旧四页或新增注册，旧Getter/fallback/cache来源不变；删match不能隐式关闭，坏页不能当未配置。记录异常而不做成功回包猜测，不要求跨文件事务。
- Cleanup: 还原临时目录和fixture管理器全部捕获引用、仅fixture cache；不清全局生产cache、不删除正式文件。
- 载体: `src/test/game/caravanguard/TestCaravanConfigLoading.java#testInvalidReloadKeepsWorkbook`（IMPLEMENTED；仅载体实现并实跑，完整TC待最终VERIFY）。

## TC-CARAVAN-CONFIG-HOT-ACCEPT 正式合法热更新旧引用隔离

<!-- meta: {"id": "TC-CARAVAN-CONFIG-HOT-ACCEPT", "title": "正式合法热更新旧引用隔离", "covers": ["BR-5", "AC-18", "AC-19", "DC-2.8", "DC-2.12", "DC-2.13", "DR-3.4", "TW-2.6"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanConfigLoading.java#testValidReloadReplacesNewReferences", "testTypes": ["FUNCTIONAL", "STATE_TRANSITION", "IDEMPOTENCY", "COMPATIBILITY"], "entryPointIds": ["MultipleDataManager#loadFileByVersion", "ExcelInfo#loadExcelData", "XLSDataManager#loadCaravanXLSData", "XLSDataManager#getCaravanGuardMatch", "XLSDataManager#getCaravanGuardPowerBuckets", "CaravanMatchConfig#resolve"], "variantKeys": ["XLS_STRICT_CARAVAN_MATCH", "XLS_STRICT_CARAVAN_POWER", "XLS_CARAVAN_SAME_VERSION_QUALITY_VIEW"], "facetIds": ["QUERY", "VALIDATE", "MUTATE", "RESET", "SERIALIZE"], "invariantIds": ["INV-XLS-VERSION-REFERENCE", "INV-XLS-INVALID-KEEPS-ACTIVE"]} -->
<!-- qa: {"id":"TC-CARAVAN-CONFIG-HOT-ACCEPT","serverState":[{"target":"new capture references","operator":"NE","expected":"old loaded Map references after valid publication"},{"target":"old context references values iv rv","operator":"UNCHANGED","expected":"snapshot before reload"},{"target":"rv-only edit iv","operator":"UNCHANGED","expected":"old iv"},{"target":"rv-only edit rv and bucket-boundary edit iv","operator":"NE","expected":"fingerprint before their respective edits"}],"sideEffects":[{"target":"old published Map clear or VO backwrite count","operator":"EQ","expected":"0"},{"target":"global old cache invalidation count","operator":"EQ","expected":"0"}]} -->

- 无此层义务（保留原因，非待执行占位）: protocol: formal configuration reload exercises no player protocol；persistenceColdReload: no player persistence side effect in configuration reload。Schema省略对应无玩家协议/无玩家存储断言类别；下列真实配置/副作用/并发断言及其它Case正式冷读义务保持。

- Given: 建有效disabled同版配置与旧context，旧/新Getter分别cache冷/热；临时真实guard只修改合规匹配参数（如refill_interval=31）及专用品质，临时power修改合法连续边界；独立准备完整enabled1+51612，以及enabled0+51615。所有配置修改维持已批30/600/12强约束。
- When: 对版本正式loadFileByVersion分别热更guard/power，默认正式loader覆盖相同合法组合；每步读新Getter并capture，保留之前context；重复加载完全相同内容一次检查指纹幂等。
- Then: 合法候选发布新的Map引用；旧context和其Map内容未clear/回写，下一capture看到新值。只改rule参数仅rv改变、iv不变；合法边界改动iv改变；相同内容重复加载iv/rv不变。专用品质及516从当前同版实际容器取值，不受旧cache预热影响，enabled0+15可交付，enabled1+12通过配置检查；实际正式刷新直接启用由本轮DIRECT-ENABLE用例核验。无全局cache清理。
- Cleanup: 还原fixture引用、配置文件和测试cache；关闭所有workbook/流。
- 载体: `src/test/game/caravanguard/TestCaravanConfigLoading.java#testValidReloadReplacesNewReferences`（IMPLEMENTED；仅载体实现并实跑，完整TC待最终VERIFY）。

## TC-CARAVAN-CONFIG-VERSIONS 双版本与同版依赖精确选源

<!-- meta: {"id": "TC-CARAVAN-CONFIG-VERSIONS", "title": "双版本与同版依赖精确选源", "covers": ["BR-5", "AC-18", "AC-19", "DC-2.8", "DC-2.13", "DR-3.4", "TW-2.6"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanConfigLoading.java#testResolvedVersionIsolation", "testTypes": ["FUNCTIONAL", "COMPATIBILITY", "NEGATIVE"], "entryPointIds": ["MultipleDataManager#loadFileByVersion", "XLSDataManager#getCaravanGuardMatch", "XLSDataManager#getCaravanGuardPowerBuckets", "CaravanMatchConfig#resolve", "CaravanMatchConfig#loaded"], "variantKeys": ["XLS_STRICT_CARAVAN_MATCH", "XLS_STRICT_CARAVAN_POWER", "XLS_CARAVAN_SAME_VERSION_QUALITY_VIEW", "XLS_CARAVAN_UNCONFIGURED_DIRECTORY"], "facetIds": ["INIT", "QUERY", "VALIDATE", "SERIALIZE"], "invariantIds": ["INV-XLS-VERSION-REFERENCE", "INV-XLS-LEGACY-SOURCE", "INV-XLS-UNCONFIGURED-STARTUP"]} -->
<!-- qa: {"id":"TC-CARAVAN-CONFIG-VERSIONS","serverState":[{"target":"capture rule bucket dedicatedQuality and 516 reference owners","operator":"EQ","expected":"one resolved ExcelData selected by existing version rules"},{"target":"missing same-version dependency accepted","operator":"EQ","expected":"false even with default or escort replacement available"},{"target":"loaded distinct iv count","operator":"LTE","expected":"2; third distinct iv rejected"}],"sideEffects":[{"target":"filesystem Redis Mongo operations in capture","operator":"EQ","expected":"0"},{"target":"other version reference replacements","operator":"EQ","expected":"0 during a single-version reload"}]} -->

- 无此层义务（保留原因，非待执行占位）: protocol: version selection is tested through configuration APIs；persistenceColdReload: version capture is read-only in-memory configuration。Schema省略对应无玩家协议/无玩家存储断言类别；下列真实配置/副作用/并发断言及其它Case正式冷读义务保持。

- Given: 三个真实临时目录default和两个受现有contentVersion规则识别的版本，设置有区别的合法rule、power边界、专用品质时长/库ID、516；先记录 `getExcelInfo(directory)` 与 `getExcelData(clientVersion)` 当前选版结果作为oracle，并预热旧Map/系统参数cache。两新版本合计最多2个iv，default按同iv复用；另设未配置目录与第三iv反例。
- When: 经正式加载入口建立两个版本，分别用明确目录名及客户端版本调用两新Getter/resolve/loaded；删除fixture某同版依赖后仍保留default/escort候选再capture（不改正式来源）。
- Then: 新配置引用全部来自oracle选定同一ExcelData，包括无注解caravanMatchQualityMap与516原引用，不走旧getMap/二级cache、不跨版/default/escort补洞；显式目录名不会被当客户端版本错误解析。一个版本热更不改另一版引用/指纹；缺本版依赖明确失败。loaded仅跳明确无rule/预加载桶的未配置目录，已声明坏配置不得吞；既有去重iv最多2及第三iv拒绝保留。
- Cleanup: 还原fixture注册目录/版本选择/cache及容器，删临时目录。
- 载体: `src/test/game/caravanguard/TestCaravanConfigLoading.java#testResolvedVersionIsolation`（IMPLEMENTED；仅载体实现并实跑，完整TC待最终VERIFY）。

## TC-CARAVAN-CONFIG-CONCURRENT 同版发布与 capture 串行

<!-- meta: {"id": "TC-CARAVAN-CONFIG-CONCURRENT", "title": "同版发布与capture串行", "covers": ["BR-5", "AC-18", "AC-19", "DC-2.12", "DC-2.13", "DR-3.4", "TW-2.6"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanConfigLoading.java#testConcurrentReloadAndCapture", "testTypes": ["CONCURRENCY", "COMPATIBILITY", "RECOVERY"], "entryPointIds": ["MultipleDataManager#loadFileByVersion", "ExcelInfo#loadExcelData", "CaravanMatchConfig#resolve", "XLSDataManager#loadCaravanXLSData"], "variantKeys": ["XLS_STRICT_CARAVAN_MATCH", "XLS_STRICT_CARAVAN_POWER", "XLS_CARAVAN_SAME_VERSION_QUALITY_VIEW"], "facetIds": ["QUERY", "VALIDATE", "MUTATE", "RESET", "COMPENSATE"], "invariantIds": ["INV-XLS-VERSION-REFERENCE", "INV-XLS-INVALID-KEEPS-ACTIVE"]} -->
<!-- qa: {"id":"TC-CARAVAN-CONFIG-CONCURRENT","serverState":[{"target":"same-version concurrent publication critical section count","operator":"LTE","expected":"1"},{"target":"captured dependency tuples","operator":"EQ","expected":"one fully validated published tuple before or after a serialized reload"},{"target":"old contexts after overlapping reload","operator":"UNCHANGED","expected":"their original references and contents"},{"target":"guard-first intermediate capture","operator":"EQ","expected":"new rule31 old bucket boundary and new dedicated quality references; iv rv equal that complete tuple"},{"target":"power-first intermediate capture","operator":"EQ","expected":"old rule30 new bucket boundary and old dedicated quality references; iv rv equal that complete tuple"},{"target":"default completed reload concurrent capture","operator":"EQ","expected":"rule TTL601 new bucket boundary and exact references iv rv from actual default containers"}],"sideEffects":[{"target":"cross-version static filename/version/sheet contamination","operator":"EQ","expected":"0"},{"target":"capture filesystem Redis Mongo operation count","operator":"EQ","expected":"0"}]} -->

- 无此层义务（保留原因，非待执行占位）: protocol: concurrent configuration reload and capture have no player Act；persistenceColdReload: configuration capture does not read or write business storage。Schema省略对应无玩家协议/无玩家存储断言类别；下列真实配置/副作用/并发断言及其它Case正式冷读义务保持。

- Given: 两版合法rule/bucket/专用品质/516和default私有monitor场景；latch记录同版guard、power解析进入/发布完成/capture进入顺序；两种合法更新顺序均准备当前依赖可检查输入，另准备候选依赖在等待期间失效的反例。钩子仅测试fixture/已有可注入解析器，不新增生产运维入口。
- When: 同版正式guard/power loadFileByVersion与resolve并发，分别guard先和power先；锁内hold期间capture必须等待，释放后capture取完整引用；不同版本交错加载，default路径也与default capture交错。若实现锁外解析，则latch使另一热更先发布依赖，再检查原候选在锁内重验。
- Then: 同版monitor令加载/发布/capture串行，合法capture只见每次独立校验通过的前/后元组（不声称跨文件事务），非法候选拒绝而原引用保留；锁外候选不能按陈旧依赖盲发。旧context始终稳定，不同版无static文件名/版本/sheet串扰；capture无文件/Redis/Mongo I/O；记录阻塞和加载耗时，不编造性能绿结论。
- Cleanup: finally释放全部latch、join工作线程、恢复fixture引用与临时目录，不能残留阻塞线程。
- 载体: `src/test/game/caravanguard/TestCaravanConfigLoading.java#testConcurrentReloadAndCapture`；R1配套 `src/test/game/caravanguard/TestCaravanConfigLoading.java#testDefaultConcurrentReloadAndCapture` 校验default正式loader完成后的精确新tuple及旧引用；resolve等待同monitor仍须直接阻塞观测，不能用loaded/firstDone前置latch替代。（IMPLEMENTED；仅载体实现并实跑，完整TC待最终VERIFY）。

## TC-EXCEL-LEGACY-PARSING 未标注旧解析与多页 header 回归

<!-- meta: {"id": "TC-EXCEL-LEGACY-PARSING", "title": "未标注旧解析与多页header回归", "covers": ["BR-3", "BR-4", "BR-4.1", "BR-5", "AC-18", "AC-19", "DC-2.11", "DR-3.4", "TW-2.6"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanConfigLoading.java#testLegacyParserCharacterization", "testTypes": ["COMPATIBILITY", "FUNCTIONAL", "BOUNDARY"], "entryPointIds": ["ExcelX2Bean#loadRecords"], "variantKeys": ["XLS_LEGACY_CARAVAN_SHEETS", "XLS_LEGACY_ESCORT_BUCKET", "XLS_OTHER_UNANNOTATED"], "facetIds": ["INIT", "VALIDATE", "SERIALIZE"], "invariantIds": ["INV-XLS-EXACT-SOURCE", "INV-XLS-LEGACY-SOURCE"]} -->
<!-- qa: {"id":"TC-EXCEL-LEGACY-PARSING","serverState":[{"target":"unannotated numeric textual and formula outputs","operator":"UNCHANGED","expected":"captured baseline getCellFormatValue/setValue behavior"},{"target":"strict annotation count on original four caravan VOs and escort","operator":"EQ","expected":"0"},{"target":"second sheet stale header mapping count","operator":"EQ","expected":"0"}],"sideEffects":[{"target":"existing source workbook edits","operator":"EQ","expected":"0"}],"regression":[{"target":"original parser protected outputs","operator":"UNCHANGED","expected":"baseline snapshots including existing numeric narrowing and formula behavior"}]} -->

- 无此层义务（保留原因，非待执行占位）: protocol: legacy parser regression is isolated from player protocols；persistenceColdReload: parser regression has no stateful player mutation; formal source cold reload has its own TC。Schema省略对应无玩家协议/无玩家存储断言类别；下列真实配置/副作用/并发断言及其它Case正式冷读义务保持。

- Given: 用实现前未标注路径的实际输出保存baseline表（数值第一列、数学整数/非整数、文本与公式的合法旧行为），临时复制原四页及escort5层；另选实际存在且未标注的普通int/String VO作共享解析代表。准备同workbook两个不同列序/列集合sheet，第二页缺上一页业务列的反例。
- When: 用同一ExcelX2Bean实例先后经正式loadRecords解析每一原页及代表VO，严格页与未标注页交错；对原已允许的数值/公式输入比对baseline，再解析列序不同的第二页。
- Then: 未标注VO仍旧getCellFormatValue/setValue转换，不能因strict新增而拒旧公式/改旧截断；原四VO和escort不增加StrictExcelRecord，原四VO不增ExcelBeanInfo。每次解析清实例headerMap，第二页不能继承上一页列映射、错读列或用残留header补缺列。纯解析回归不承担旧业务来源/冷读证据，后者由下一TC落实。
- Cleanup: 删除临时文件、恢复独立parser状态；baseline输出作为后续执行报告证据，不更改正式数据。
- 载体: `src/test/game/caravanguard/TestCaravanConfigLoading.java#testLegacyParserCharacterization`（IMPLEMENTED；仅载体实现并实跑，完整TC待最终VERIFY）。

## TC-CARAVAN-CONFIG-LEGACY-SOURCE 旧 Getter 与正式准备刷新发车来源表征

<!-- meta: {"id": "TC-CARAVAN-CONFIG-LEGACY-SOURCE", "title": "旧Getter与正式准备刷新发车来源表征", "covers": ["BR-2.1", "BR-3", "BR-4", "BR-4.1", "BR-5", "AC-18", "AC-19", "DC-2.12", "DC-2.13", "DR-3.4", "TW-2.6", "DC-2.14", "DC-2.15", "DC-2.16", "TW-2.7"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanConfigLoading.java#testLegacySourceSelectionByOfficialProtocol", "testTypes": ["CHARACTERIZATION", "COMPATIBILITY", "INTEGRATION"], "entryPointIds": ["MultipleDataManager#loadFileByVersion", "XLSDataManager#loadCaravanXLSData", "CARAVAN_PREPARE_CAR", "CARAVAN_REFRESH_QUALITY", "CARAVAN_START_ESCORT", "XLSDataManager#getXLSCaravanGuardQualityRateMap", "XLSDataManager#getXLSCaravanGuardQualityMap", "XLSDataManager#getXLSCaravanGuardStoreMap", "XLSDataManager#getXLSCaravanGuardStoreSonMap", "CARAVAN_ROB_OPPONENT", "CARAVAN_CLAIM_REWARD", "CARAVAN_GET_TARGET_DETAIL"], "variantKeys": ["XLS_LEGACY_CARAVAN_SHEETS", "XLS_CARAVAN_SAME_VERSION_QUALITY_VIEW", "TARGET_PERSONAL"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "PERSIST", "RESET", "SERIALIZE", "COMPENSATE"], "bypassesPriorQuery": true, "invariantIds": ["INV-XLS-LEGACY-SOURCE", "INV-XLS-INVALID-KEEPS-ACTIVE", "INV-XLS-VERSION-REFERENCE", "INV-COMMAND-COST-ATOMIC", "INV-CARAVAN-SNAPSHOT-IMMUTABLE", "INV-XLS-LEGACY-GLOBAL-FROZEN"]} -->
<!-- qa: {"id":"TC-CARAVAN-CONFIG-LEGACY-SOURCE","protocol":[{"target":"PREPARE_CAR REFRESH_QUALITY START_ESCORT result","operator":"EQ","expected":"1 on each valid Act"},{"target":"returned quality original_rewards and end_time-start_time","operator":"EQ","expected":"old source deterministic roll reward expansion and configured duration"}],"serverState":[{"target":"four original Getter identities and values before/after cache warmup","operator":"UNCHANGED","expected":"original getMap fallback/cache baseline for the same selected caller"},{"target":"new dedicated quality identity","operator":"NE","expected":"old source identity when deliberately different version dependency is loaded"},{"target":"PREP bypass-query cross-day reset counters","operator":"EQ","expected":"todayEscortCount=0 todayRobCount=0 lastDailyResetDate=today"}],"persistenceColdReload":[{"target":"cold caravan_car q gc rws status sp ds startTime endTime","operator":"EQ","expected":"old source roll and rewards; refreshed gc+1; RUNNING with old configured duration and frozen snapshot","coldReloadEntity":"caravan_car"},{"target":"cold caravan_player escort count and slot binding","operator":"EQ","expected":"one successful start and occupied carId; defensive cross-day reset","coldReloadEntity":"caravan_player"},{"target":"isolated persisted cold Player inventory item411","operator":"EQ","expected":"100 to 99 once per independent journey, after deserialize from saved JSON; real Mapper/Mongo remains unverified","coldReloadEntity":"isolated serialized Player persistence fixture (not real Mongo)"},{"target":"cold caravan_car snapshotPower","operator":"EQ","expected":"1000 from explicit team-power oracle","coldReloadEntity":"FakeCaravanMongoOperations caravan_car"},{"target":"first cold car sp ds after rejected guard reload","operator":"UNCHANGED","expected":"first successful journey frozen snapshot","coldReloadEntity":"FakeCaravanMongoOperations caravan_car"}],"sideEffects":[{"target":"reward slots item type uid num and count","operator":"EQ","expected":"old store/storeSon deterministic source before and after refresh"},{"target":"rejected hot reload extra costs or grants","operator":"EQ","expected":"0"}],"regression":[{"target":"old probability duration reward-source and cache/fallback selection","operator":"UNCHANGED","expected":"pre-fix baseline despite enabled=0 and new version configuration"}]} -->

- Given: default与版本guard旧四页**故意不同**：合法实际品质2..6中用单一正权重使default抽品质2、版本抽品质3；对应时长600/900及随机/固定库奖励UID/数量也不同且各自完整合法，刷新成本从实际旧Getter读取。先以未改四Getter的现行getMap/fallback/cache路径记录每个调用的来源/identity作为oracle，不能假设旧Getter已经改为同版。新match enabled0、旧51615；版本专用品质另读同workbook sheet1且无注解。玩家fixture有两个EMPTY槽、足额材料、合法编队和跨天满额旧计数；按cache冷/热两组重建独立玩家。此前Task1金样保持不变。
- When: 依次读取四旧Getter，正式loadFileByVersion建立/热更新rule与专用品质（default正式loader亦按原路径更新），再次读取cache预热前后Getter。业务第一条请求为 `CARAVAN_PREPARE_CAR`（不先GET_INFO），随后 `CARAVAN_REFRESH_QUALITY`、`CARAVAN_START_ESCORT` 均经 `ServerEntrance.getPlayerProcess().doHttpRequest(message)`；每步独立DAO `findFresh`/玩家Mapper `selectById`，必要时清仅测试玩家Redis并从Mongo再读。再注入非法热更拒绝后用另一个干净玩家重复旅程。
- Then: 四旧Getter原来源/fallback/cache行为等于oracle；新专用品质容器可与旧Getter来源不同却不改变旧概率、奖励或时长。协议品质、刷新扣费、rewardSlots展开、发车duration均使用oracle旧来源；冷读q/gc/rws、Player资源、今日发车计数、OCCUPIED绑定、RUNNING的时间与sp/ds一致，不只看响应。直接写跨天防卫重置、非法热更不扣费/发奖、旧快照不漂移。方法体必须字面绑定variantKeys/正式entryPointIds并实际存储重读；如仅fake Mongo重读须单独标明，最终真实Mongo落盘与路径B尚须执行。
- Cleanup: fixture范围恢复捕获Map/cache/开关/目录；删除唯一测试玩家、车辆、Redis候选/witness/索引及物资；不清生产全局cache，不污染Task1金样。
- 载体: `src/test/game/caravanguard/TestCaravanConfigLoading.java#testLegacySourceSelectionByOfficialProtocol`（IMPLEMENTED；仅载体实现并实跑，完整TC待最终VERIFY，路径A正式协议+冷重载；实现后路径B负责真实依赖链，不能用loadRecords单测替代）。

## TC-CARAVAN-CONFIG-STARTUP-STATES 启动分阶段与独立桶预加载状态矩阵

<!-- meta: {"id": "TC-CARAVAN-CONFIG-STARTUP-STATES", "title": "启动分阶段与独立桶预加载状态矩阵", "covers": ["BR-5", "AC-18", "AC-19", "DC-2.12", "DC-2.13", "DR-3.4", "TW-2.6"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanConfigLoading.java#testStartupPresenceAndLoadOrdering", "testTypes": ["STATE_TRANSITION", "NEGATIVE", "COMPATIBILITY", "CONCURRENCY"], "entryPointIds": ["XLSDataManager#loadStaticData", "XLSDataManager#loadCaravanXLSData", "ExcelInfo#initOneExcelData", "ExcelInfo#checkExcelDataDependent", "MultipleDataManager#loadFileByVersion", "CaravanMatchConfig#resolve", "CaravanMatchConfig#loaded"], "variantKeys": ["XLS_CARAVAN_UNCONFIGURED_DIRECTORY", "XLS_STRICT_CARAVAN_MATCH", "XLS_STRICT_CARAVAN_POWER", "XLS_CARAVAN_SAME_VERSION_QUALITY_VIEW"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "RESET", "COMPENSATE"], "invariantIds": ["INV-XLS-UNCONFIGURED-STARTUP", "INV-XLS-INVALID-KEEPS-ACTIVE", "INV-XLS-VERSION-REFERENCE"]} -->
<!-- qa: {"id":"TC-CARAVAN-CONFIG-STARTUP-STATES","serverState":[{"target":"absent match startup new rule and implicit disabled rules","operator":"EQ","expected":"null rule and zero synthesized rules"},{"target":"full dependency checks before serial completion or pool join","operator":"EQ","expected":"0"},{"target":"declared invalid configuration accepted or skipped by loaded","operator":"EQ","expected":"false"},{"target":"power-only preload new mode usable","operator":"EQ","expected":"false until subsequent valid guard creates complete rule"}],"sideEffects":[{"target":"sheet4 reflection attempts when match absent","operator":"EQ","expected":"0"},{"target":"retired publication progress access during config startup","operator":"EQ","expected":"0"},{"target":"active references after invalid reload","operator":"UNCHANGED","expected":"last complete valid set"}]} -->

- 无此层义务（保留原因，非待执行占位）: protocol: startup matrix and management reload run without player mutation；persistenceColdReload: startup classification has no player persistence operation。Schema省略对应无玩家协议/无玩家存储断言类别；下列真实配置/副作用/并发断言及其它Case正式冷读义务保持。

- Given: 在不缺其它项目启动必需fixture的隔离环境，仅改变商队三文件组合：S0 default无guard/power/game_base_param新依赖；S1 guard只有旧四页无power；S2旧四页+历史power无match（再用历史非法power证明启动不主动消费）；S3完整enabled0+51615；S4完整enabled1+51612且epoch合法；S5 match声明但power缺/空/断层/非法；S6 match页空/坏表头/坏业务值；S7enabled1+51615或epoch空。S3/S4提供同版quality2..6。每组分别串行/线程池join、rule先/power先/516最后的可控字段完成顺序；默认首次先清新静态容器，防止上次运行补洞。
- When: 经正式 `XLSDataManager#loadStaticData`/默认 `loadCaravanXLSData` 或真实ExcelInfo初始化完成后 `checkExcelDataDependent`；可能退出的启动外层置于子JVM捕获exit/log，strict解析异常单独留在进程内。S0/S1/S2后调用resolve/loaded；无rule时正式power热更先独立加载，再guard热更建立完整规则；有rule后坏power或删除match热更再读活动引用。
- Then: S0/S1/S2为LEGACY_UNAVAILABLE，继续既有旧加载，无sheet4越界/no exit/无implicit enabled0，启动不消费历史power；resolve不能用新模式，loaded只跳明确无rule目录。power显式合法预加载只存桶不造rule，随后guard完整校验才建立规则。S3/S4在收齐本次依赖后通过，默认首次无需另新表已先发布；各初始化顺序结果一致，完整检查必须在串行全部结束/线程池join后。S5/S6/S7已声明非法明确失败且loaded不得吞，不降级未配置；热更不System.exit且旧引用稳定。有rule后的power必须验完整同版依赖，缺页不能隐式关闭。无需READY/epoch批准，合法配置直接启用；加载不读Redis。
- Cleanup: 终止并等待仅本fixture子JVM，恢复全部测试引用/目录/初始化开关，关闭线程池与文件流。
- 载体: `src/test/game/caravanguard/TestCaravanConfigLoading.java#testStartupPresenceAndLoadOrdering`（IMPLEMENTED；仅载体实现并实跑，完整TC待最终VERIFY）。



## Task2真实载体与结果同步（2026-10-13，IMPLEMENTED范围说明）

来源为 `.superpowers/sdd/08_refresh_implementation_plan/task-2-report.md`、`task-2-final-results.json`、`task-2-final-green.log` 及实际Java方法，代码审查检查点 `90b355b6310e09de9af6c225fca808dc93b1597a`。最终联合命令为 `./gradlew.bat compileJava compileTestJava test --tests test.game.caravanguard.TestCaravanConfigLoading --tests test.game.caravanguard.TestCaravanMatchConfig --tests test.game.caravanguard.TestCaravanMatchIndexLifecycle --tests test.game.caravanguard.TestCaravanLegacyCharacterization --tests test.game.caravanguard.TestCaravanPvpLegacyCharacterization --tests test.game.caravanguard.TestCaravanGuardProtocols --tests test.game.caravanguard.TestCaravanRefreshAndClaimReset --tests test.game.caravanguard.TestCaravanStartAndMatching`；report记录exit0，日志尾 `BUILD SUCCESSFUL in 1m 52s`；JSON八类62 tests、0 failures/errors/skipped。loading17、config5、lifecycle6合计28方法；Task1的Legacy2+Pvp2+Guard10+RefreshReset9合计23，另Start11。**62个JUnit方法不等于44个TC全部覆盖**。

IMPLEMENTED只表示对应真实载体已实现且有上述实跑，不是VERIFY/PASSED。原35责任与全部九条设计要求/断言不缩减；状态未升到VERIFIED。新九TC统一载体为TestCaravanConfigLoading，另TC-MATCH-CONFIG配套TestCaravanMatchConfig全部5方法，TC-MATCH-INDEX-LIFECYCLE配套同类6方法；原两个PVP与旧品质刷新载体有本轮实际运行后同步IMPLEMENTED。Task3–5未实现的匹配配额/TTL/授权witness/DAO元数据/本历史时点性能等继续PLANNED；正式发布资格已在本轮退休。

| TC/真实方法（均在TestCaravanConfigLoading） | 本轮方法实证范围 | 仍保留的最终VERIFY责任（不删上文断言） |
|---|---|---|
| RAW / testStrictOriginalCells | 真实xlsx普通空控制/Begin、8类坏行：小数ID/空enabled/缺enabled列/int溢出/坏数组/公式/布尔/重复ID，异常含文件名 | 全必需列与业务值、正负int/long边界、空白/错误/NaN/Infinity/中间空行等全部承诺输入及完整行列原值诊断尚未逐项穷举 |
| CONTROL / testRealFortyBucketsControlRow | 原40层末Over可读、旧5层、文本/NUMBER 2147483648、文本Long.MAX_VALUE、long溢出 | 大小写Over含故意非法业务值/后续行、尾空/中间空、两个VO全部控制正反矩阵仍需补验 |
| HOT-REJECT / testInvalidReloadKeepsWorkbook | 正式版本热更非法enabled/品质依赖/删match拒绝，新引用identity保持；default非法rule不改旧四页内容 | 全部非法规则/桶/依赖组合、default原Map identity、无rule独立power预加载及旧cache冷热全矩阵仍须兑现 |
| HOT-ACCEPT / testValidReloadReplacesNewReferences | cache预热，disabled TTL600→601正式合法热更rv变iv不变；power连续边界改iv，旧context稳定，新Map不能clear | default合法路径、重复同内容幂等、冷热所有依赖及enabled组合完整验证仍需补验；关闭模式TTL601不作为已启用30/600/12的证明 |
| VERSIONS / testResolvedVersionIsolation | 两版refill30/31隔离，目录名/客户端选版，新rule不补default/未知版；516旧cache15与实际12隔离且enabled1候选通过 | 专用品质/桶/516所有同版原引用组合、缺各依赖不补洞与loaded第三iv组合需配套config类并保留最终复核 |
| CONCURRENT / testConcurrentReloadAndCapture | 外持同版ExcelData monitor，rule/power/capture三个Future阻塞；释放后热更成功，旧context/另一版稳定 | 未强制枚举两个完成顺序/异版交错发布/default monitor/锁外候选重验；耗时与capture I/O计数仍待验证 |
| LEGACY-PARSING / testLegacyParserCharacterization | escort两页同实例解析，setValue数值舍入，旧未计算公式缓存转换0.0 | 旧四页逐页/其它VO更广输入及不同列集合/序、缺列与header残留反例尚待补验 |
| LEGACY-SOURCE / testLegacySourceSelectionByOfficialProtocol | default品质2/奖励每格7000与版本品质6/9000刻意不同，旧四Getteridentity保持，专用品质randomNum20对旧5隔离；正式PREPARE/REFRESH/START成功，费用Proxy记录1次，Fake DAO findFresh读车q2/gc2/8格及玩家发车1；时长按原escort来源为版本999秒（default432） | deduct为Proxy记录并返回，不证明Player实际扣费/落库；Fake Mongo重读不证明真实Mongo；未完整测试跨天旧满额、非法热更后再旅程、两套冷/热独立玩家、sp/ds等完整断言；方法尚无XLS_* variantKeys字面量，最终表征方法体门禁需落实 |
| STARTUP-STATES / testStartupPresenceAndLoadOrdering | 空default、旧四页+坏历史power跳新VO，完整disabled前/逆序与三线程字段加载后dependency检查；enabled1+51615拒、12过、声明缺power拒 | runStartupFields反射调用实际存在性/字段初始化并用Executor模拟join，不是完整loadStaticData子JVM启动；状态表全部缺/坏页、默认首次候选与显式power→guard预加载/loaded跳与拒还需最终证据 |

TC-CARAVAN-MATCH-INDEX-LIFECYCLE的六配套方法覆盖正式START/GET_INFO/CLAIM/ROB与协调器删号、派生失败、冻结sp/ds与个人过滤。索引为fake MatchIndexStore，Mongo为FakeCaravanMongoOperations门面；不是实际Jedis pipeline/count/sample及真实Mongo大型快照/解释计划/延迟验证。删号协调器直接调用不替代完整PlayerHelper/监听器运行时链。最终审计通过后仍须QA VERIFY与必要路径B。

TC-CARAVAN-START-ROLLBACK已由独立审计确认原“删除已有车”是测试追溯误述；当前04/05按既有START恢复PREP并退索引纠正，真实载体仍为 `TestCaravanStartAndMatching#testStartEscortSavePlayerModelFailureRollsBackCarAndReturns5001`。**保留PLANNED**：实跑仅证明5001/STATE=fail、Fake冷读原车PREP仍存在与0次zadd；其余计数/时间/双版退索引/正式入口与真实持久化责任仍须补验。PREPARE新车绑定保存失败仍删除刚插入车（DC-7.0），不可改成保留。原协议旅程与旧刷新其它通过方法是回归证据，其不足以覆盖新匹配/所有业务边界；未落实部分由controller按独立审计结果补齐，不能减少测试责任。


## Task2 R1局部载体增量（2026-10-13，仍待独立复审与最终VERIFY）

本节以task-2-repair-r1-report.md、task-2-repair-r1-results.json、task-2-repair-r1-source-evidence.json及真实Java断言为准，代码检查点0993a44。最终同八类联合为65 tests、failures/errors/skipped均0，loading18/config6/lifecycle7=31方法，旧23金样+Start11=34；final-green尾BUILD SUCCESSFUL in 1m54s/report自然exit0，未由QA再跑。65方法不等于44TC全部要求。原Task2失败/TEST_ERROR轨迹及62结果继续保留，R1新增sp期望1000而实得0的TEST_ERROR已按带team的fixture重载接线修正，不能把临时0 oracle排查绿算最终非零证明。

START-ROLLBACK主载体已切到TestCaravanMatchIndexLifecycle#testOfficialFailedStartRemovesBothVersionsAndKeepsPrep，标IMPLEMENTED；正式PREPARE/START与Fake冷读验证PREP、清时间/编队、计数未增、绑定未丢、旧桶及两iv全层撤销，索引DAO重复读0；此实现范围不扩到真实存储/必要Redis写失败/所有UNLOCK前置边界。原旧方法与错误05删除误述的历史仍在报告，当前期待始终保留PREP，PREPARE新插入保存失败仍删新车。

M1新增testEquivalentIntegerArraysShareFingerprints是配置TC的准确配套：所有6数组整数/.0/.00同iv/rv、loaded3内容版本仅1iv、原VO JSON未变，权重真变仅rv、边界真变iv。实际修复和red/green属于R1report，不将该纯fromLoaded方法当真实xlsx完整覆盖。

M2当前testConcurrentReloadAndCapture明确guard→capture→power及power→capture→guard两顺序，capture以实际rule/bucket/专用品质引用构造完整oracle并断言规则/每层identity及iv/rv；default新增方法在正式加载完成后也核对精确新tuple、旧context稳定。这些补齐原NotNull断言不足。**独立R1复审指出等待断言仍被firstDone/loaded latch前置挡住，尚不能证明resolve自身等待monitor**；05的同版/default锁义务保留，需直接进入resolve线程的锁阻塞证据/后续修复，当前不宣称全部并发义务已证明。异版交错发布、I/O计数/耗时等剩余范围也不省略。

M3表征已字面绑定XLS_*代表键与TARGET_PERSONAL，在兩个独立fixture旅程（第二个非法guard拒绝后）正式PREP/REFRESH/START并冷读：PREP绕QUERY清旧发车3/掠夺4；隔离Player库存411真实变异100→99，save序列化后反序列化出非原对象冷Player断言99；资源费用不再只是charged列表。奖励按旧storeSon逐条独立聚合type/uid/num，8格每格7000、q2/gc2、999秒时长；正式带team冻结sp明确1000，重复冷车和非法后首车sp/ds稳定。**这是测试隔离Player持久化和Fake Mongo冷读，不是实际Mapper/Mongo落盘或真实Redis负载验证**。cold/暖cache更多组合、其它非法输入与最终路径B仍保留。

N1 RAW现加规范化重复表头、Excel ERROR、中间全空行后业务三反例；旧parser第二页实际交换power_min/power_max列序，不再把同列序当残留覆盖。原逐条所有列/数值边界/控制反例责任仍不宣称全覆盖。startup仍反射字段/Executor模拟join，无完整子JVMloadStaticData证据；真实Mongo/Jedis pipeline/count/sample、解释计划、大snapshot容量/延迟、Task3–5业务与发布仍待最终QA。


04兄弟声明增补（2026-10-13）：CARAVAN_CAR_LOCK/CARAVAN_PLAYER按Task2起点5c16502794de69af526e1aa895064c6cecf94256中已存在且未改的锁/存储通道登记IDENTICAL_TO_LEGACY，分别关联ROB-RECOVERY、MATCH-LEGACY-STATE原TC；重建锁声明在本轮取消。元数据绑定仅为追溯声明，不是新运行结果；相关PLANNED/真实依赖未跑状态保留，未新增executionEvidence。未改且不属于本次配置/索引路由的新旧enum兄弟、枚举参数token、注释或测试fixture键逐个在04.excludedWithReason记录具体来源。


## Task4 timestamp批准后的最小测试补充（PLAN，2026-10-13）

依据正式06批准SHA d0a132ca31ea820ac5de2eba95cee7de96dec789293c3672c09b2062e16eaf4b的DC-2.6/DC-2.10/TW-2.2及原TW-2.5，已读task4-timestamp-draft/proposal.md、design.diff及task-4-report.md。仅现有MATCH-SAVE-RETRY、START-METADATA-FAILURE、MATCH-FAULTS三TC扩展meta/qa，均PLANNED，无新TC或executionEvidence。原44TC与所有其余范围保持；该精确长键AUDIT-EXEMPT仅lastToDB一个继承元数据，不能扩到其它字段。

| 子场景 | 原TC | 实施后必须断言（当前均PLANNED） |
|---|---|---|
| TS-01 唯一字段/开放访问器 | SAVE-RETRY | 现有get/setLastToDB只委托super；父类唯一int，没有新同名/同义字段、ltdb、影子Map或Mongo@Field；nullObject访问器及公共框架/Entry/Mapper结构不改 |
| TS-02 生产JSON往返 | SAVE-RETRY | ObjectUtils.toJSONString→JSONObject.parseObject，时间非0且同值，JSON仅lastToDB一个时间键；禁止反序列化后手工set时间 |
| TS-03 实际Redis跨请求 | SAVE-RETRY | DAO实际Redis写成功后丢弃原对象，通过getPlayerModel重载并两参保存多次；时间跨请求保持，窗口内Mongo次数不逐次增加 |
| TS-04 旧缺字段与120边界 | SAVE-RETRY | 旧Redis缺字段默认0，补必要Mongo成功后JSON带时间；119/120 Redis-only，121写Mongo，显式强制save仍强制；稳定测试秒时钟避免边界漂移，不等待120秒 |
| TS-05 实际Mongo映射/存储 | SAVE-RETRY | 项目MappingMongoConverter写/读CaravanPlayerModelEntry，model.lastToDB唯一；有值同值、缺值0、无ltdb；真实Mapper保存及DAO findFresh至少一例。FakeMapper/FastJSON Probe不证明Mongo映射 |
| TS-06 必要写失败 | SAVE-RETRY/FAULTS | 首Redis false/异常立即false且Mongo0；Mongo false/异常内存及已写Redis时间0、下次两参必重试；相关刷新必要保存失败5001无授权 |
| TS-07 末次元数据失败 | SAVE-RETRY/FAULTS | 两必要业务写成功后仅末Redis false/异常，含pid告警、DAOtrue、内存/原Redis0，不立即额外补写；witness成功刷新才能成功，witness失败5001无有效授权 |
| TS-08 正式START全链 | START-METADATA-FAILURE | 正式CARAVAN_START_ESCORT命中仅末元数据故障，success/RUNNING/同槽绑定/Redis与Mongo计数各+1；无PREP回退/删车/退索引；后续两参幂等保存不重复计数，Redis0与Mongo正时间区别允许 |
| TS-09 协议不泄漏 | 三TC/原witness正式旅程 | 实际正式协议wire递归无lastToDB/ltdb；业务opponents、today_rob_count、START结果及资源/奖励/状态原语义不改 |
| TS-10 旧节点/部署界限 | SAVE-RETRY/正式发布验收 | 旧节点禁序列化再次保存会丢时间，新节点缺值0保守重试且不多计业务；不承诺跨旧节点写后的120秒节流。全量升级后启用沿原DR-3.1，不能把混跑限制当新模式节流豁免 |

当前Task4报告是PARTIAL_NEEDS_DESIGN历史：53 tests、50通过/3失败，2个Probe与1个正式START在Mongo正时间断言失败，后续断言未执行；不将50绿或隔离TimestampMappingProbe候选映射PASS外推为修复已绿。既有TestCaravanPlayerDaoSaveSemantics和正式START方法为实施落点，但三TC新增真实Redis/转换器/Mapper/协议断言仍待实施和实跑，载体状态不提升。SAVE-RETRY原聚合方法名仍属计划，后续以实际方法证据准确映射，不用不存在的方法伪造运行。环境执行遵循client-test路径A/B与唯一玩家/精确键清理；本次仅元数据不启动依赖/运行时。


## Task4 最终真实载体同步（2026-10-13，独立审查中）

整体冻结3588dd16be166b872cd34da4c7105427b10cd6b4，FULL BASE5c21f44afeb04813bccbc5333506db307956bfe2。来源为最终task-4-report.md、task-4-final-test-summary.json、task-4-final-green.log、task-4-source-sha256.json、task-4-final-mongo-evidence.log、实际19方法与XML。最终八类联合报告exit0，BUILD SUCCESSFUL in2m6s，60 tests且failures/errors/skipped均0=新增19+既有41；编译实际执行证据见timestamp-core-green和最终测试编译。QA只读核对5源码SHA全MATCH、Save11/Timestamp7/Legacy3的源码方法与XML集合一致；未重新运行测试。**60不等于44TC全覆盖。**

仅SAVE-RETRY与START-METADATA-FAILURE两条状态IMPLEMENTED，44TC=22 IMPLEMENTED/22 PLANNED；主载体分别TestCaravanPlayerTimestampPersistence#testRealRedisReloadPreservesTimestampAndThrottlesMongo与TestCaravanLegacyCharacterization#testStartMetadataFailureKeepsRunningAndColdCounts。FAULTS保持PLANNED，Task5witness/正式新匹配协议故障链尚未实施；此前时间补充的PLANNED与50/53记录属于历史阶段，失败/RED不删除，最终存储证据不冒充该协议链通过。IMPLEMENTED仍仅表示载体存在且实跑，原qa/Given/When/Then和最终QA义务保持，无executionEvidence。

以下前18方法均关联原SAVE-RETRY，最后1方法关联原START-METADATA-FAILURE。源文件前缀src/test/game/caravanguard/，不新增TC；每方法实际范围如下。

| 源文件#方法 | 本轮真实断言范围 |
|---|---|
| TestCaravanPlayerDaoSaveSemantics.java#testRequiredRedisFailureStopsMongo | Probe首次Redis false→false、Mongo0/内存0、无Redis快照，下一两参重试Mongo1 |
| TestCaravanPlayerDaoSaveSemantics.java#testRequiredRedisExceptionStopsMongo | Probe首次Redis异常→false、Mongo0/内存0，下一两参重试成功 |
| TestCaravanPlayerDaoSaveSemantics.java#testMongoFailureRetriesThroughInheritedTwoArguments | Probe Mongo false保Redis序列化0/内存0、仅Redis1；下一两参Mongo再调用 |
| TestCaravanPlayerDaoSaveSemantics.java#testMongoExceptionRetriesThroughInheritedTwoArguments | Probe Mongo异常同false重试规则、零时间，不外抛 |
| TestCaravanPlayerDaoSaveSemantics.java#testMetadataOnlyFailureIsBusinessSuccess | Probe第2次Redis false；两必要业务快照成功、DAOtrue/内存Redis0/Mongo正时间/业务计数1；重试不加计数 |
| TestCaravanPlayerDaoSaveSemantics.java#testMetadataOnlyExceptionIsBusinessSuccess | Probe第2次Redis异常同元数据告警true与幂等重试断言 |
| TestCaravanPlayerDaoSaveSemantics.java#testFreshTimestampUsesRedisOnly | 新鲜时间两参只Redis1/Mongo0、原时间不改 |
| TestCaravanPlayerDaoSaveSemantics.java#testRedisOnlyFailureAndExceptionReturnFalse | 未到点Redis-only false/异常返回false、不写Mongo、内存原时间保持 |
| TestCaravanPlayerDaoSaveSemantics.java#testStrict120And121SecondThrottleBoundary | 同秒稳定样本120 Redis1/Mongo0，121 Redis2/Mongo1及当前时间，跨秒有限重取 |
| TestCaravanPlayerDaoSaveSemantics.java#testNullArgumentsDoNotTouchStorage | null pid/model返回false，Redis/Mongo0 |
| TestCaravanPlayerDaoSaveSemantics.java#testBusinessShortcutAlwaysForcesMongo | 新鲜时间快捷save仍强制Mongo1/Redis2 |
| TestCaravanPlayerTimestampPersistence.java#testActualJsonRoundTripAndLegacyMissingTimestamp | 生产ObjectUtils/JSONObject非同对象时间同值、lastToDB无ltdb、业务pid/tec/toc/ogt保持；缺字段0 |
| TestCaravanPlayerTimestampPersistence.java#testActualMongoConverterRoundTripAndLegacyMissingTimestamp | 实际MappingMongoConverter真实Entry.model.lastToDB、无ltdb/根级时间，往返同值与业务相同；物理去字段读0 |
| TestCaravanPlayerTimestampPersistence.java#testRealRedisReloadPreservesTimestampAndThrottlesMongo | 真实Redis生产DAO，三次丢弃对象重新加载，时间非0同值/JSON正确、两参Mongo调用仍1；Mongo仅转换器快照观测替身 |
| TestCaravanPlayerTimestampPersistence.java#testInheritedThrottleAt119120121Seconds | 真实Redis119/120/121冷读后两参Mongo0/0/1，时间保持/更新；同秒稳定样本最多8次重取，非改生产时钟 |
| TestCaravanPlayerTimestampPersistence.java#testLegacyMissingTimestampRetriesOnce | 真实Redis旧JSON缺时间0，首次补Mongo1，下一冷读有时间不再加Mongo调用、tec1 |
| TestCaravanPlayerTimestampPersistence.java#testFailureColdReloadRetriesWithoutDuplicateCount | 实际Redis冷读Mongo false/异常与元数据false/异常四态0；两参恢复正时间/Mongo总2、tec1，再次保存无额外Mongo；故障Mongo是实际转换器快照替身 |
| TestCaravanPlayerTimestampPersistence.java#testActualMapperSaveAndFindFresh | 项目XML真实RepositoryFactoryBean→SimpleMongoRepository及MappingMongoConverter，唯一实际Mongo库保存/findFresh；清Redis后Mongo冷读回填同时间/业务；物理unset时间0后恢复保存/tec1，精确drop验证不存在 |
| TestCaravanLegacyCharacterization.java#testStartMetadataFailureKeepsRunningAndColdCounts | PlayerProcess正式PREPARE/START，第2次元数据故障准确命中，真实Redis/FakeMapper业务计数+1/槽绑定/0与正时间；RUNNING/CAS1/删除0/索引保留，重试计数不增；GET_INFO/GET_OPPONENTS/START JSON无两时间名字 |


实际Mongo证据最终唯一库caravan_task4_07cbcf055a594d8ba043b67e24dea828，生产DAO+项目XML注册Mapper并仅切独立MongoDbFactory；task-4-final-mongo-evidence.log保全真实Repository目标/转换器/model.lastToDB/legacyMissing0/coldRefill与精确库删除。该独立持久化用例不是完整正式业务Mongo链：正式START故障方法仍FakeCaravanPlayerMapper与fixture车型Mongo。11个Probe纯JSON快照及故障CountingDao转换器快照不冒充实际Mongo，各证据层分别记录。

此前TS-01～10保留原要求；存储JSON/旧缺值/119120121/失败重试等已有对应实跑。TS-07中的witness成功/失败授权仍Task5待办，TS-08要求正式业务真实Mongo全链部分与TS-09新匹配/ROB完整响应、TS-10旧节点混跑/正式部署仍待最终QA；原源码保护检查证明两个旧金样与非时间访问器Model原文不变，不等同运行时所有nullObject行为已经穷举。路径B/运行时全链/运维/性能/新授权拒绝仍未验证；不因19或60绿而减少断言/切PLANNED为VERIFY。


## Task5 冻结后的真实载体同步（2026-10-14，PLAN）

冻结checkpoint02387721b153d784a4341bd0409ae044e881b623；依据task-5-report.md、task-5-final-test-summary.json及实际方法。最终联合221/221、failure/error/skipped均0来自实现者真实命令与XML，QA本轮不重跑、不编译。17源码SHA逐一核对。IMPLEMENTED仅表示实有载体及实跑，不是整TC或路径B VERIFY。原44TC、原断言与历史RED/TEST_ERROR保留；本轮不写executionEvidence。

| 原TC | 实有载体/配套方法（src/test/game/caravanguard/） | 已实跑断言与限制 |
|---|---|---|
| MATCH-BOUNDED | TestCaravanMatchQualitySampling#testDuplicateReadsSpendBudgetAndBoundaryLayersDoNotClamp / testBoundedLiveRankWrapAndStrictCount / testStrictDaoRejectsReadFailureAndOversizedBatch / testMissingMongoDependencyCannotReturnMissingCars | 首末层重复ID计预算、每车仅读一次、计数键上界；跨尾两窗口；51批拒绝、读失败和缺Mongo失败。不是正式HTTP预算测量。 |
| MATCH-QUOTAS | TestCaravanMatchWitnessProtocols#testOfficialRefreshRobWitness；TestCaravanMatchQualitySampling#testDisplayHighCapsAndLowFallback / testBucketQuotaIgnoresPopulation | 正式GET_OPPONENTS显示12且名单冷读；纯算法五品质配额、唯一、only高4及低稀缺降级，权重整数名额1/2/4/2/1。不证明全部随机分布或缺品质组合端到端。 |
| MATCH-TTL-REFILL | TestCaravanMatchCandidateCache#testEmptyPoolFixedLifetimeAndFailedRefillAdmission / testFixedExpiryAndContextInvalidation / testContextChangesAndMalformedCandidatesRebuild | 129不补/130补、699复用/700重建；et不延期；补查nt先写失败零新索引读；同层复用、层/军团/cv/iv/rv和格式失效。计量夹具而非真实时间等待。 |
| MATCH-WITNESS | TestCaravanMatchWitnessProtocols#testOfficialFaultsColdMongoAndCandidateExpiry / testOfficialRefreshRobWitness / testSameSecondDifferentIdsCannotAuthorizeOldList / testCommitFinalDisplayAndNecessaryFailures | 正式隐藏ID/缺witness20923；旧Mongo列表冷回填后拒绝；候选清空模拟过期仍可ROB；空刷新清单；精确有序ids/gt同秒不等拒绝；witness end TTL4960、空600。Mongo是Fake业务快照、witness注入store，不证明真实Redis跨节点TTL或等待600秒。 |
| MATCH-GLOBAL-PERSONAL | TestCaravanMatchIndexLifecycle#testPersonalRobRejectionsKeepSharedIndexes；TestCaravanMatchQualitySampling#testCandidateLocalBatchAndPersonalFiltering | 实有正式ROB车冷读/共享索引保护，加候选自车/军团/冷却/DELETING过滤、30车一批/owner复用、共享索引不变。第二攻击者能匹配与所有全局失效组合仍需最终QA。 |
| MATCH-DELETING-BOUNDS | TestCaravanMatchQualitySampling#testManyExpiredDeletingOwnersNeverEnterRecovery（配套）；主聚合载体仍PLANNED | 64层320个过期DELETING全空、B600、共享索引不变、owner计数及批宽上界；此方法没有car.findFresh冷读，不能代替原TC的sp/ds冷读和正式删号入口责任。 |
| MATCH-HIGH-RESERVE | TestCaravanMatchQualitySampling#testStagedBudgetAndNoSoftReserveExpansion / testLaterStagesRetainHighQualityBudget | 四阶段都访问、R逐阶段由fixture断言，近层低品质全过滤后远层SR/SSR各2；已满足12时不读far-soft；budget<=120和批宽<=50。 |
| MATCH-LARGE-SNAPSHOT | TestCaravanMatchRuntimePerformance#testActualFullSnapshotColdAndHotReadBudgets | 真Redis16385/真Mongo唯一库、完整CaravanCarModel960车、64层、B120/600热冷、实际ID/唯一车/完整字节/调用批宽与耗时。ds标准JSON的256/2048装备是容量填充，非合法最大快照；结果为空（自车过滤），并非正式GET_OPPONENTS响应或线上SLA/全服压测。 |
| MATCH-FAULTS / MATCH-SAVE-RETRY | TestCaravanMatchWitnessProtocols#testOfficialPlayerDaoFaultMatrixAndMetadataColdReload / testOfficialFaultsColdMongoAndCandidateExpiry / testCommitFinalDisplayAndNecessaryFailures；TestCaravanMatchCandidateCache#testRequiredDependencyFailuresStayClosed | 正式必要Redis/Mongo失败-1、末次metadata失败true+witness成功展示、metadata+witness失败无授权；实际DAO编排、Redis冷取0、FakeMongo.findFresh及计数；缓存/计数/采样/车/owner故障-1，原历史READY断言已退休；当前合法配置无需进度。Redis false/异常各层及guild故障配套不等于真实业务存储故障全矩阵。 |
| TARGET-FORMATION | TestCaravanGuardProtocols#testTargetFormationMatchesFrozenPower | 正式DETAIL.power与FORMATION.power等冻结sp、FORMATION.team_id2、findFresh sp/ds不变、协议无lastToDB；DETAIL契约不含编队，不新增该字段。FORMATION的实时养成展示不等于防守战斗输入，禁止用此方法宣称所有展示编队字段冻结。 |
| SNAPSHOT-IMMUTABLE | TestCaravanLegacyCharacterization#testFrozenSnapshotIgnoresLiveUpgrades | 正式START后升级live等级/装备，正式ROB适配器super真实PVP引擎读取冻结等级/equipList、车findFresh sp/ds不变、胜利计次或失败冷却。该方法将matchConfig设null走旧匹配资格，不能证明新witness链结合真实PVP全链；玩家/业务Mongo夹具边界保留。 |

MATCH-FAULTS原“必要保存失败冷读名单总保持旧值”的期待过强：批准DC-2.6明确必要Mongo失败可能保留首次已写Redis的新业务模型/lastToDB0，且没有witness不得授权；纯metadata失败不回滚成功业务写。本轮只修期待为各分支真实合同，不修改生产或批准文件，仍需真实存储故障全链断言。错误码5001是常量名称，AirParam现行数值-1；历史错误断言/RED不删除。

PRE_EXISTING_LEGACY：FunctionIndex及外部function_unlock均63，旧06第16行62为原规格漂移；本轮不改01/06，不据此宣称批准冲突已消失。原Task1/4及15旧方法正文保护证据见task-5-golden-body-evidence.json。

本轮10条从原PLANNED/未标状态提升IMPLEMENTED，DELETING-BOUNDS维持PLANNED并登记真实配套；最终44TC=32 IMPLEMENTED /12 PLANNED。尚未完成：独立Tomcat标准JSON路径B、真实业务玩家Mapper故障全矩阵/跨进程旅程、本轮已取消的管理资格不再验；未改通用管理安全不在本轮范围、跨节点witness TTL/滚更、合法最大ds及并发性能、第二攻击者共享索引可用、未落实冷读与原TC余下断言。后续QA必须逐项实跑；221不是44TC全覆盖。


### Task5既有载体逐项复核（最终状态更正）

上节32/12是初次同步时点。按controller要求复核既有方法正文而非只看Task5新增方法后，再将CLAIM-RECOVERY、PROTOCOL-JOURNEY、GUILD-MODEL-BOUNDARY三条标IMPLEMENTED，当前44TC=35 IMPLEMENTED /9 PLANNED；不是将原全部责任判VERIFY。

- CLAIM-RECOVERY主testClaimExpiredCarGrantsRewardsAndSetsStatusSettled实断金额/EMPTY/SETTLED/出池；已实跑配套TestCaravanLegacyCharacterization#testLegacyStateBypassQueryAndColdReload经正式CLAIM并findFresh确认EMPTY/null cid及车SETTLED。testGetInfoHealsSettledStuckSlot另断null/empty。足以登记现有载体已实施，不需重复编写相同A用例；真实Mapper/B旅程仍未验。
- PROTOCOL-JOURNEY原Given明确Action绑定夹具，testPersonalCaravanProtocolJourney的主结构化断言CLAIM成功/SETTLED/slot EMPTY/null/guild占位均实际满足，不能因fixture.call直接Action或不是Task5新方法就保留PLANNED；正式wire/成功战报回放/FORMATION配套分别记录，未宣称主方法覆盖所有PlayerProcess/Tomcat入口。
- GUILD-MODEL-BOUNDARY绑定TestCaravanGuildOccupancy全三方法（testConcurrentOccupyAllowsOnlyOne、testGuildTrainModelSerializesHeadCarsPassengersAndClaims、testGuildWriteProtocolsClosedAndMatchGuildTrainNull）及已实施testGuildPlaceholderUnchanged正式wire公会车排除。确无P2写协议注册，不为验证其关闭发明新协议；顺序重复插入拒绝/oneOccupancy冷读及模型JSON已实施，但不把名为Concurrent的顺序测试宣称真正多线程争用实跑。

其余9条PLANNED的缺口详见task-5-coverage-sync.md逐项表；有些实有方法只缺特定断言/配套绑定，后续应最小补齐而非重写旧金样或机械扩张legacy。MATCH-DELETING-BOUNDS缺原聚合载体与正式刷新/精确零调用计数/冷sp ds/确证DELETED重刷；这是本轮新匹配覆盖缺口，不能只归为以后路径B。


## Task5 R1 最后九条载体补齐（2026-10-14，PLAN）

冻结696fe6fc52a0ba9604d42bd6b91b929012eccf0c，FIX_BASE02387721b153d784a4341bd0409ae044e881b623。依据task-5-r1-report.md、task-5-r1-test-summary.json、两个新增测试完整方法体及真实XML，Acceptance7/Deleting1/Quality新1共9方法已实跑，联合230/230、失败/错误/跳过0。19源码SHA实际MATCH。QA本轮不重跑、不编译，无executionEvidence。

原9条PLANNED已绑定以下实有载体并全部标IMPLEMENTED；44TC最终44 IMPLEMENTED /0 PLANNED。只是载体实施状态，不等于44TC所有断言VERIFY或整体路径B完成，原RED/TEST_ERROR/35-9历史保留。

| TC-CARAVAN-后缀 | 新主方法（src/test/game/caravanguard/） | 实断与配套 |
|---|---|---|
| PVP-FUNCTIONAL | TestCaravanRefreshAcceptance#testPvpFunctionalMissingDeclaredGuardFailClosed | 正式ROB20923，adapter0/reward0，冷car.rc0/个人计次0及Player钻石JSON复制不变；原PvpSnapshot missingGuard方法继续绑定liveRead0。这里coldPlayer复制当前对象，不是持久化PlayerMapper冷读。 |
| ROB-RECOVERY / LEGACY-ROB-LIMIT | TestCaravanRefreshAcceptance#testRobRecoveryAndLegacyRobLimitColdResources | 正式GET_OPPONENTS→ROB两胜，历史无rws货物1000，冷rrw850/700、冷JSON钻石1150/1300、grant1/2、rc2和后续20923不重复资源计次；每日上限及slot固定/随机扣量继续绑定TestCaravanRobStateMachine14原回归，不能将15%/55%外推全部槽规则。 |
| REWARD-BOUNDARY | TestCaravanRefreshAcceptance#testRewardBoundaryRepeatedClaimColdPlayerAndSlots | 正式GET_INFO惰性FINISHED→CLAIM250→重复20924，冷JSON1250/grant1、cold车SETTLED/槽EMPTY/cid null；既有CLAIMING旁支保留。 |
| DELETE-FENCE | TestCaravanRefreshAcceptance#testDeleteFenceFinishedClaimLeavesColdCarAndResources | FINISHED正式CLAIM20927/reward0，FakeMongo冷车全JSON不变、Player当前对象JSON复制不变；fence结果明确注入，原TestCaravanDeleteFence#testExpiredDeletingFenceRestoresLivePlayer的真实coordinator逻辑/假存储恢复仍作配套，不以注入fail证明恢复算法。 |
| START-TEAM-EXCLUSIVE | TestCaravanRefreshAcceptance#testStartTeamExclusiveFormalTwoSlotsColdCount | 正式槽2 PREP→同team1拒绝，冷count不变/首车team1；改team2成功，冷第二车team2及count+1。 |
| MATCH-DELETING-BOUNDS | TestCaravanMatchDeletingAcceptance#testMatchDeletingBoundsFormalRefreshColdSnapshotsAndSecondAttacker | 3过期DELETING各50历史车+17正常车，正式刷新三独立recover/history/ownerMySQL tripwire0、FakeMongo冷sp/ds不变/共享索引不变；第二真实认证playerID可用第一人的同军团过滤车，DELETED再刷移除3车且他人可用；64层/B600仍绑定原testManyExpiredDeletingOwnersNeverEnterRecovery。 |
| LEGACY-CLAIM-DELETE | TestCaravanRefreshAcceptance#testLegacyClaimDeleteFormalLifecycleExactOwnerCleanup | 正式GET_INFO/CLAIM/重复，冷槽车/JSON资源；正式发槽2车后实际coordinator.beforePlayerDelete/onPlayerDelete，精确owner查询1/移除2，模型删除/RUNNING取消/SETTLED保持/他人车不变；旧桶+双iv为隔离Set适配器，真实Redis删除由本轮业务索引路径B承担。 |
| LEGACY-UNLOCK-SLOT | TestCaravanRefreshAcceptance#testLegacyUnlockSlotFormalRejectionsAndColdResources | GET_INFO仅已运行槽1，空槽2不展示；历史单槽账户UNLOCK2条件30008/材料2001不扣，成功typed14/count75→coldJSON925/deduct1/cold槽2EMPTY。当前新账户默认两槽不变；槽3测试错误已保留，不更改业务上限。 |

LA5-1配套追加在HIGH-RESERVE/QUOTAS：TestCaravanMatchQualitySampling#testIncompleteHighOnlyDisplayDoesNotReadSoftReserves明确展示4/candidate4/read4/loaded4，禁止展示不足的最终阶段读多余软储备；对应真实RED展示4候选12后修复GREEN，原四阶段R和预算等断言不删。

ResourceStore从保存的Player JSON字符串重新反序列化，真实DropHelper按现行XLS diamond定义解析type14；并非真实ItemHelper加扣或PlayerMapper业务持久化。假Mongo冷车/个人模型、注入match/index store、注入FINISHED fence/Player资源运行时边界均保留，未冒称生产存储全链。ROB15%/55%只合法历史empty-rws fallback；固定numRob/随机槽独立回归保留，不能改业务规则。UNLOCK条件/cost是明确测试Runtime输入而非线上配表全部验证。

最终QA仍必须实跑独立Tomcat标准JSON路径B、真实ItemHelper/PlayerMapper及业务存储故障旅程、既有未改管理入口安全保护（本轮不新增匹配运维入口）、跨节点witness TTL/滚更、实际pipeline预算观测、合法最大ds与并发性能。容量填充ds不是合法最大快照。44载体与230方法均不能替代上述义务，不写executionEvidence，也不新增人工门禁。


## 最终证据预检后的纯配置metadata兼容（2026-10-14）

经controller授权，只对CONFIG-RAW/CONTROL/HOT-REJECT/HOT-ACCEPT/VERSIONS/CONCURRENT/STARTUP-STATES和TC-EXCEL-LEGACY-PARSING八Case省略没有玩家协议/玩家存储义务的protocol、persistenceColdReload类别（原16个N_A说明逐条移到其正文），其真实serverState/sideEffects/regression断言逐字保持。不是把N_A改虚假EQ，也不删除CONFIG-LEGACY-SOURCE的正式协议冷读或任何其它真实冷读契约。44TC/IMPLEMENTED状态和所有主carrier不变；SyncCoverage后从qa生成，无executionEvidence。

历史恢复专属final-review-repair载体随本轮三条退休TC取消，旧证据保存在08目录。throws/findFresh工具兼容与CHAR绑定由controller派engine处理，本轮不改测试/SOP或根据变化中方法重绑；最后testsource冻结/真实B完成后才运行完整VERIFY与写执行证据。


## 在线旧四页补充覆盖矩阵（PLAN，2026-10-14）

依据已批准06规范化SHA `7a43fa40ff47748e5cb9db5fdff99170280b72543150df914adfc2a06276cfbf`的DC-2.14～16/TW-2.7。本节只新增必要5TC，原44TC、26条真实冷读声明、6CHARACTERIZATION、历史RED/TEST_ERROR及既有断言保留。新增5TC统一PLANNED，没有编译/测试/运行时执行证据；既有232/232历史成功与路径B四资格成功不能替代本次cold启动和完整正式journey。诊断确认外部实际四表合法无需改表，PREP30009根因是online旧global未初始化。

| 风险/状态 | Case及测试方法 | 路径 |
|---|---|---|
| fresh全空→唯一候选global | ONLINE-FRESH / testFreshSelectedOnlyOnlineStartup | A独立fresh JVM，正式loadStaticData |
| 同语义样式/对象键差异→成功；业务/数组差异→拒绝 | ONLINE-SOURCE-COMPARE / testEquivalentManagedSources + testConflictingManagedSourcesRejected | A真实多目录xlsx |
| 全无源→unavailable；坏源即使旁有合法源→失败 | ONLINE-UNAVAILABLE-INVALID / testNoLegacySourceOnlineStartup + testIncompleteOrInvalidSourcesRejected | A独立fresh JVM退出/零提交观测 |
| 既有global完整→保源；部分/非法→拒绝 | ONLINE-EXISTING-GLOBAL / testExistingGlobalSourcePreserved + testPartialGlobalSourceRejected | A独立JVM，single正式loader仅Arrange |
| 冻结global→合法/非法热更；误旧loader拒绝；null/blank/冷热cache | ONLINE-FROZEN-RELOAD / testOnlineReloadKeepsLegacySource + testNullAndBlankVersionsUseSameGlobalSource + testOnlineLegacyReloadEntryRejected | A正式loadFileByVersion及single对照 |
| 真实奖励同源、资源/状态/次数全链 | 既有CONFIG-LEGACY-SOURCE及PROTOCOL-JOURNEY/LEGACY-PREPARE-QUALITY/ROB-RECOVERY/REWARD-BOUNDARY | A既有金样 + B真实Mongo/PlayerMapper正式协议旅程 |

旧CONFIG-LEGACY-SOURCE故意default/版本不同的历史fixture只证明已有global oracle保源，不是fresh online多源任择许可；DC-2.14新增cold全空多目录冲突测试必须拒绝不同旧四页。旧四Getter原文不变的历史描述由DC-2.15限定为nonblank原路径保持及null/blank等结果短路；不删除历史证据，不据旧文阻止已批准补充。

完整B尚待：正式cold启动后PREPARE_CAR第一写（不先QUERY）→REFRESH_QUALITY→START_ESCORT→GET_TARGET_DETAIL→ROB→GET_INFO惰性到达→CLAIM，保留旧originalRewards缺失兼容子场景。源标签从实际加载证据核对，车ds/orw/rrw/rws、库ID/subId及奖励type/uid/quality/numRob必须同源，不能凭某次随机相同证明概率。每次资源/状态副作用经真实PlayerMapper/车辆Mapper/Mongo冷读，费用、保底、次数、时长与原oracle逐项不变；合法新match热更前后旧奖励不变，非法match新旧引用均不变。GM只Arrange/Observe/Cleanup，不能代替核心Act；真实标准JSON路径B完整journey与四资格场景仍由controller执行并记录，不用纯解析/Probe/FakeMongo代替。

## TC-CARAVAN-ONLINE-FRESH 正式online真实冷启动建立旧四表

<!-- meta: {"id": "TC-CARAVAN-ONLINE-FRESH", "title": "正式online真实冷启动建立旧四表", "covers": ["BR-3", "BR-4", "BR-4.1", "AC-1", "DC-2.14", "TW-2.7"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testFreshSelectedOnlyOnlineStartup", "testTypes": ["INTEGRATION", "FUNCTIONAL", "COMPATIBILITY"], "entryPointIds": ["XLSDataManager#loadStaticData", "ExcelInfo#readCaravanLegacyCandidate", "XLSDataManager#getXLSCaravanGuardQualityRateMap", "XLSDataManager#getXLSCaravanGuardQualityMap", "XLSDataManager#getXLSCaravanGuardStoreMap", "XLSDataManager#getXLSCaravanGuardStoreSonMap"], "variantKeys": ["XLS_LEGACY_CARAVAN_SHEETS"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE"], "invariantIds": ["INV-XLS-LEGACY-GLOBAL-ATOMIC", "INV-XLS-LEGACY-SOURCE"]} -->
<!-- qa: {"id":"TC-CARAVAN-ONLINE-FRESH","serverState":[{"target":"fresh online child exitCode","operator":"EQ","expected":"0"},{"target":"legacy source and four table values","operator":"EQ","expected":"single managed legal guard candidate; maps were empty before formal loadStaticData"},{"target":"four original container identity","operator":"UNCHANGED","expected":"fresh pre-service container identity"}],"sideEffects":[{"target":"global commits before complete candidate validation","operator":"EQ","expected":"0"},{"target":"test injection or old-loader prewarm calls","operator":"EQ","expected":"0"}]} -->

- Given: 每个子场景独立fresh JVM；真实临时部署树有default目录但无guard，只有一个不写死名称的selected目录具有合法旧四页（含Over）；初始四Map自然为空，不能旧loader预热、反射注入Map或setXlsDataManagerForTest。最小真实Spring容器只提供生产查找bean并拒绝网络。
- When: 真实XLSDataManager.loadStaticData online分支加载MultipleDataManager全部目录，加载完成后读取源标签与四Map；四Getter分别按目录contentVersion/客户端版本/null/空白读取，并将这些已加载数据交既有generator读取。
- Then: exitCode=0，源标签为唯一合法目录，四Map非空且来自该文件；以原静态容器identity为准，没有新副本。旧库ID/奖励字段可解引用，不使用classpath/escort/default补洞。纯生成器可用性不冒充正式业务旅程通过。
- Cleanup: 子JVM完成后关闭workbook/流并精确删除唯一临时部署树；不修改真实部署表，不清生产缓存，不在同进程清空global假装重启。
- 载体: `src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testFreshSelectedOnlyOnlineStartup`（PLANNED，未执行）；配套：正式成功证据只来自该fresh子JVM；旧JVM诊断Probe不作成功证据。
- 无此层义务: 本TC配置初始化/读取没有玩家写协议或Redis/Mongo业务落库；省略protocol和persistenceColdReload元数据，完整业务冷读保留在CONFIG-LEGACY-SOURCE及既有协议TC。

## TC-CARAVAN-ONLINE-SOURCE-COMPARE 多目录业务同源比较与冲突拒绝

<!-- meta: {"id": "TC-CARAVAN-ONLINE-SOURCE-COMPARE", "title": "多目录业务同源比较与冲突拒绝", "covers": ["BR-3", "BR-4", "BR-4.1", "AC-1", "AC-19", "DC-2.14", "TW-2.7"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testEquivalentManagedSources", "testTypes": ["INTEGRATION", "NEGATIVE", "COMPATIBILITY"], "entryPointIds": ["XLSDataManager#loadStaticData", "ExcelInfo#readCaravanLegacyCandidate"], "variantKeys": ["XLS_LEGACY_CARAVAN_SHEETS"], "facetIds": ["INIT", "VALIDATE", "MUTATE", "COMPENSATE"], "invariantIds": ["INV-XLS-LEGACY-GLOBAL-ATOMIC"]} -->
<!-- qa: {"id":"TC-CARAVAN-ONLINE-SOURCE-COMPARE","serverState":[{"target":"equivalent source child exitCode","operator":"EQ","expected":"0"},{"target":"source audit label","operator":"EQ","expected":"default_version if present else lexicographically smallest equivalent directory"},{"target":"business semantic conflict child exitCode","operator":"NE","expected":"0"}],"sideEffects":[{"target":"conflict original four maps and source","operator":"UNCHANGED","expected":"pre-call empty values and unset source"},{"target":"conflict diagnostic","operator":"CONTAINS","expected":"managed directories and differing table/row ID"}]} -->

- Given: fresh JVM真实default+两个版本候选均合法；分别制造仅xlsx样式/注释/控制元数据、Map行输入顺序、JSON对象键顺序/数学等值数字差异的正例，再每次只改概率weight、品质库ID、奖励type/uid/num/numRob/quality、子条目id/权重或content数组顺序一维反例。
- When: 每个部署树经正式loadStaticData，成功后读取四Map/源标签；冲突失败捕获非0退出、差异目录/表/行ID及退出前四Map/源观测。另用无default guard的两个相等版本验证标签为String字典序最小目录，不把字典序当数值选源。
- Then: 语义相同正例exit0、default优先作标签；无default则字典序标签。任一业务字段或数组次序不同必须失败，不能挑最高/最低版本、只告警或跳坏源；失败零提交。JSON键次序/样式可异，数组次序必须保留。
- Cleanup: 子JVM完成后关闭workbook/流并精确删除唯一临时部署树；不修改真实部署表，不清生产缓存，不在同进程清空global假装重启。
- 载体: `src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testEquivalentManagedSources`（PLANNED，未执行）；配套：`src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testConflictingManagedSourcesRejected`（PLANNED）。
- 无此层义务: 本TC配置初始化/读取没有玩家写协议或Redis/Mongo业务落库；省略protocol和persistenceColdReload元数据，完整业务冷读保留在CONFIG-LEGACY-SOURCE及既有协议TC。

## TC-CARAVAN-ONLINE-UNAVAILABLE-INVALID 无旧源可启动与坏候选失败零发布

<!-- meta: {"id": "TC-CARAVAN-ONLINE-UNAVAILABLE-INVALID", "title": "无旧源可启动与坏候选失败零发布", "covers": ["BR-3", "BR-4", "BR-4.1", "AC-1", "AC-18", "AC-19", "DC-2.14", "TW-2.7"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testIncompleteOrInvalidSourcesRejected", "testTypes": ["INTEGRATION", "NEGATIVE", "RECOVERY"], "entryPointIds": ["XLSDataManager#loadStaticData", "ExcelInfo#readCaravanLegacyCandidate"], "variantKeys": ["XLS_LEGACY_CARAVAN_SHEETS"], "facetIds": ["INIT", "VALIDATE", "COMPENSATE"], "invariantIds": ["INV-XLS-LEGACY-GLOBAL-ATOMIC", "INV-XLS-UNCONFIGURED-STARTUP"]} -->
<!-- qa: {"id":"TC-CARAVAN-ONLINE-UNAVAILABLE-INVALID","serverState":[{"target":"all absent guard child exitCode","operator":"EQ","expected":"0"},{"target":"all absent legacy maps/source","operator":"EQ","expected":"four empty maps and unavailable source"},{"target":"malformed guard child exitCode","operator":"NE","expected":"0"}],"sideEffects":[{"target":"malformed candidate legacy table writes","operator":"EQ","expected":"0"},{"target":"synthesized defaults or reward rows","operator":"EQ","expected":"0"}]} -->

- Given: fresh JVM各自真实部署树：全部目录无guard；一个guard少于四页；某旧页空；旧VO解析错误；品质引用/库引用/子ID坏。每个坏目录场景同时保留另一合法目录，验证不能跳过坏候选。其它项目必需配置合法。
- When: 每组正式loadStaticData，捕获exitCode、配置错误来源、源标记和四Map提交前后。无guard成功后走四Getter及既有旧入口可用性检查，完整旧协议30009观察归入独立B正式业务步骤。
- Then: 无任何guard时服务启动exit0，四Map为空、source未设置、新规则无伪造enabled0/奖励，旧入口仍30009。任何已存在但缺页/空页/解析或关联错误guard必须启动非0、四Map/源完全保持调用前值，不选合法邻居救场。
- Cleanup: 子JVM完成后关闭workbook/流并精确删除唯一临时部署树；不修改真实部署表，不清生产缓存，不在同进程清空global假装重启。
- 载体: `src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testIncompleteOrInvalidSourcesRejected`（PLANNED，未执行）；配套：`src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testNoLegacySourceOnlineStartup`（PLANNED）。
- 无此层义务: 本TC配置初始化/读取没有玩家写协议或Redis/Mongo业务落库；省略protocol和persistenceColdReload元数据，完整业务冷读保留在CONFIG-LEGACY-SOURCE及既有协议TC。

## TC-CARAVAN-ONLINE-EXISTING-GLOBAL 已有global保源与不完整既有状态拒绝

<!-- meta: {"id": "TC-CARAVAN-ONLINE-EXISTING-GLOBAL", "title": "已有global保源与不完整既有状态拒绝", "covers": ["BR-3", "BR-4", "BR-4.1", "AC-1", "DC-2.14", "DC-2.15", "TW-2.7"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testExistingGlobalSourcePreserved", "testTypes": ["INTEGRATION", "COMPATIBILITY", "NEGATIVE"], "entryPointIds": ["XLSDataManager#loadStaticData", "XLSDataManager#loadCaravanXLSData", "XLSDataManager#getXLSCaravanGuardQualityRateMap", "XLSDataManager#getXLSCaravanGuardQualityMap", "XLSDataManager#getXLSCaravanGuardStoreMap", "XLSDataManager#getXLSCaravanGuardStoreSonMap"], "variantKeys": ["XLS_LEGACY_CARAVAN_SHEETS"], "facetIds": ["INIT", "QUERY", "VALIDATE", "COMPENSATE"], "invariantIds": ["INV-XLS-LEGACY-GLOBAL-ATOMIC", "INV-XLS-LEGACY-GLOBAL-FROZEN"]} -->
<!-- qa: {"id":"TC-CARAVAN-ONLINE-EXISTING-GLOBAL","serverState":[{"target":"valid existing global maps and source","operator":"UNCHANGED","expected":"captured A identity values and source despite B directory"},{"target":"partial or invalid existing global child exitCode","operator":"NE","expected":"0"}],"sideEffects":[{"target":"existing globals cleared/replaced before rejection","operator":"EQ","expected":"0"}]} -->

- Given: 独立子JVM通过single正式旧loader作为Arrange建立四表global A，捕获identity/值/来源；切真实online部署树为不同但自身合法B。另以真实旧候选解析/公开fixture流程准备部分非空或完整非法global，明确不是fresh online成功证明。
- When: 正式online loadStaticData后读取四Getter与源标记；既有global合法场景比对A，partial/illegal场景捕获启动失败和所有调用前内容。
- Then: 合法完整A保持identity/值/来源，不用B目录替换、不重新选玩家版本；partial/illegal必须失败，不清空后重新挑B，四表与源逐项保持原值。该旧loader Arrange证据必须与fresh自然全空证据分开。
- Cleanup: 子JVM完成后关闭workbook/流并精确删除唯一临时部署树；不修改真实部署表，不清生产缓存，不在同进程清空global假装重启。
- 载体: `src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testExistingGlobalSourcePreserved`（PLANNED，未执行）；配套：`src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testPartialGlobalSourceRejected`（PLANNED）。
- 无此层义务: 本TC配置初始化/读取没有玩家写协议或Redis/Mongo业务落库；省略protocol和persistenceColdReload元数据，完整业务冷读保留在CONFIG-LEGACY-SOURCE及既有协议TC。

## TC-CARAVAN-ONLINE-FROZEN-RELOAD online四表冻结空版本读取与误加载拒绝

<!-- meta: {"id": "TC-CARAVAN-ONLINE-FROZEN-RELOAD", "title": "online四表冻结空版本读取与误加载拒绝", "covers": ["BR-3", "BR-4", "BR-6", "BR-8", "AC-1", "AC-6", "DC-2.15", "DC-2.16", "TW-2.7"], "priority": "P0", "status": "IMPLEMENTED", "carrier": "src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testOnlineReloadKeepsLegacySource", "testTypes": ["INTEGRATION", "COMPATIBILITY", "NEGATIVE", "STATE_TRANSITION"], "entryPointIds": ["MultipleDataManager#loadFileByVersion", "ExcelInfo#loadExcelData", "XLSDataManager#loadCaravanXLSData", "CaravanMatchConfig#resolve", "XLSDataManager#getXLSCaravanGuardQualityRateMap", "XLSDataManager#getXLSCaravanGuardQualityMap", "XLSDataManager#getXLSCaravanGuardStoreMap", "XLSDataManager#getXLSCaravanGuardStoreSonMap"], "variantKeys": ["XLS_LEGACY_CARAVAN_SHEETS"], "facetIds": ["QUERY", "VALIDATE", "MUTATE", "RESET", "COMPENSATE"], "invariantIds": ["INV-XLS-LEGACY-GLOBAL-FROZEN", "INV-XLS-LEGACY-SOURCE", "INV-XLS-INVALID-KEEPS-ACTIVE", "INV-XLS-VERSION-REFERENCE"]} -->
<!-- qa: {"id":"TC-CARAVAN-ONLINE-FROZEN-RELOAD","serverState":[{"target":"old four map identity values source across reloads/versions","operator":"UNCHANGED","expected":"startup snapshot"},{"target":"null/blank Getter references","operator":"EQ","expected":"original global objects"},{"target":"legal new matching reload dedicated references","operator":"NE","expected":"old rule and dedicated quality references"},{"target":"illegal new matching references","operator":"UNCHANGED","expected":"last valid rule bucket and dedicated quality"}],"sideEffects":[{"target":"online old-loader rewrite","operator":"EQ","expected":"explicit rejection and zero original table writes"},{"target":"old page only reload diagnostic","operator":"CONTAINS","expected":"startup snapshot; restart required"}],"regression":[{"target":"single original loader and nonblank fallback/cache","operator":"UNCHANGED","expected":"existing source behavior"}]} -->

- Given: 正式fresh online启动完成并保存四global引用和值；管理目录新match/power完整合法，两个合法enabled0/1配置、cache冷/热、多个非空contentVersion/null/空白版本。热更workbook只改旧四页及另组合法match/非法match依赖作为不同场景。
- When: 用正式loadFileByVersion热更guard/power并capture新match；分别仅改旧页、合法新规则、非法新规则，反复读四Getter；调用公开loadCaravanXLSData检查误调用拒绝。退出后另fresh JVM加载刚才已改旧页目录，执行同源/冲突判定，不在当前JVM清global模拟重启。
- Then: 当前进程四global identity/值/来源全部不变；null/空白直接相同Map，非空保原fallback/cache。合法match发布仅新rule+专用品质，非法match零发布；只改旧页不会动态生效且返回/日志明确需重启，online旧loader误调用明确拒绝并保Map。single原路径作为对照保持，正式滚更节点本次必须同语义，不承诺后续改旧奖励ID跨重启安全。
- Cleanup: 子JVM完成后关闭workbook/流并精确删除唯一临时部署树；不修改真实部署表，不清生产缓存，不在同进程清空global假装重启。
- 载体: `src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testOnlineReloadKeepsLegacySource`（PLANNED，未执行）；配套：`src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testNullAndBlankVersionsUseSameGlobalSource`、`src/test/game/caravanguard/TestCaravanLegacyOnlineStartup.java#testOnlineLegacyReloadEntryRejected`（PLANNED）。
- 无此层义务: 本TC配置初始化/读取没有玩家写协议或Redis/Mongo业务落库；省略protocol和persistenceColdReload元数据，完整业务冷读保留在CONFIG-LEGACY-SOURCE及既有协议TC。


## 在线旧四页冻结后载体状态同步（2026-10-14，PLAN）

本节更新前述5个ONLINE TC为IMPLEMENTED，仅表示准确载体已落实且有真实运行记录。之前PLANNED历史、缺口与失败记录保留；没有将任何TC标VERIFIED，也没有缩减05原断言或TW-2.7完整旅程义务。原44TC元数据与全部49条qa逐对象保持，原26cold/6CHAR保持。

来源为legacy-config-loading-repair/final-source-hashes.json、final-aggregate-first-xml、failed-classes-retest-xml、final-latest-per-class-results.json及实际冻结源。11源码SHA全部MATCH；TestCaravanLegacyOnlineStartup.java SHA `93b5405eb1a4f2953703140ff932d44935f6dc7781d02b816befc721f77ebf14`，10个@Test和XML方法集合完全一致，补强版10/10、failures/errors/skipped0。生产XLSDataManager `aed70f90ef33c59ee8ea564003a9956c1bf33a907388a084091a73a6f7d0ca2e`、ExcelInfo `fffc6e7ac084fb85c8ef4b915f9dab53f2c6b294ce035f26646371e5a9fc5462`。QA本次没有重新运行Gradle或业务。

首次聚合实际168tests/13失败、exit1，来自旧fixture/私有配置前置不适配，原失败日志保留。旧@BeforeClass模式修复与私有目录补齐后，13类重跑实际92/92、exit0、BUILD SUCCESSFUL in1m48s；逐类最新合并32类242/0fail/error/skip，是两次命令按类取最新的结果，不是单条242联合exit0，更不是全仓run-all-tests通过。

| 更新TC | 真实方法/实际断言 | 保留限制 |
|---|---|---|
| ONLINE-FRESH | testFreshSelectedOnlyOnlineStartup；fresh自然四空、真实online loadStaticData、四Map原identity与源candidate四表序列化值一致、selected标签；生产generator可用 | generator可用性不等于正式PREP或真实Mongo完整journey |
| ONLINE-SOURCE-COMPARE | testEquivalentManagedSources（equivalent/equivalent-default两个fresh JVM）、testConflictingManagedSourcesRejected（rate/数组次序）；reload另fresh重启拒绝son.num业务差异 | 数学等值/JSON对象键与样式代表已跑；未把每个奖励字段、每种行顺序组合宣称逐项穷举 |
| ONLINE-UNAVAILABLE-INVALID | testNoLegacySourceOnlineStartup；testIncompleteOrInvalidSourcesRejected的missing-sheet/empty-sheet/bad-reference/bad-sub-id，坏源旁有合法邻居，source与四表失败零提交 | 无源旧正式30009观察与全部VO解析坏值矩阵仍由既有配置/最终B承担 |
| ONLINE-EXISTING-GLOBAL | testExistingGlobalSourcePreserved/testPartialGlobalSourceRejected；single正式loader单独Arrange、合法既有值/identity保留、partial拒绝且源/四表调用前状态保持 | 不冒称已单独实跑“完整但非法既有global”全部组合；source诊断标签语义按批准与实现审查记录 |
| ONLINE-FROZEN-RELOAD | testOnlineReloadKeepsLegacySource、testNullAndBlankVersionsUseSameGlobalSource、testOnlineLegacyReloadEntryRejected；only-old son.num变化的match业务值/四Map保持与真实重启提示日志、合法rule引用替换、enabled0/1与非空cache、非法rule原引用保持、第二fresh JVM拒奖励冲突 | 仍缺热更source标签单独等值断言（R2-I01 MINOR），power分支/完整依赖由既有CONFIG热更回归承担，不能仅凭新主方法替代全部矩阵 |

A-01归档child logs的真实SHA及必需markers核对成功：fresh（2026-10-14T04:01:19.2271018Z）的SOURCE_VALUES_AND_IDENTITIES/FRESH_EMPTY、bad-sub-id（04:09:43.4115728Z）的missing positive id/FAILED_SOURCE_UNPUBLISHED、reload（04:20:47.9641208Z）的ONLY_OLD_RELOAD/ENABLED_CACHE_IDENTITIES/FRESH_RESTART_REJECTED/LEGAL_MATCH_RELOAD/INVALID_MATCH_REJECTED/LEGACY_FROZEN；各SOCKET_ATTEMPTS=0。reload归档restart.log另含fresh空、son行差异及零提交，未用源码断言代替补强版实跑。

实现审计R2 PASS_WITH_RISKS与logic冻结生产PASS_WITH_RISKS已读，剩余R2-I01为非阻塞诊断标签证据精度，保留。归档/唯一资源清理由engine/controller记录，QA没有运行清理。正式路径B完整journey尚未重跑，不写顶层或per-case executionEvidence。04 digest保持前次值；controller等待run-all-tests -IncludeCompile收齐后统一算最终真实digest/workingTreeDigest并进入最终VERIFY。本次只有元数据同步与PLAN追溯验证。

## 本轮仅业务索引补充覆盖（QA PLAN）

本轮正式06已批准，旧恢复三TC及Task3专属矩阵退休；所有无关PVP/witness/奖励/日重置/旧四表表征仍保留。新增四TC均为PLANNED，已据engine回报和当前方法体绑定准确方法，但仍未冻结且不标IMPLEMENTED；本轮已获root正式同步指令，由官方SyncCoverage生成coverage；不执行审批或写运行通过证据。路径A基线25项是修改前证据，依赖状态在09/private-regression，不能代替新实现验证。

## TC-CARAVAN-MATCH-BUSINESS-INDEX-FAULTS 成功业务后的同步索引维护故障不回滚

<!-- meta: {"id": "TC-CARAVAN-MATCH-BUSINESS-INDEX-FAULTS", "title": "成功业务后的同步索引维护故障不回滚", "covers": ["BR-5", "AC-14", "AC-18", "DC-2.2", "DC-2.3", "DC-2.7", "DC-2.9", "DR-1", "TW-2.3"], "priority": "P0", "status": "PLANNED", "testTypes": ["FUNCTIONAL", "NEGATIVE", "STATE_TRANSITION"], "entryPointIds": ["CARAVAN_START_ESCORT", "CARAVAN_GET_INFO", "CARAVAN_ROB_OPPONENT", "CARAVAN_CLAIM_REWARD", "CaravanGuardDeleteCoordinator#onPlayerDelete"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "PERSIST", "RESET", "SERIALIZE", "COMPENSATE"], "invariantIds": ["INV-MATCH-BUSINESS-INDEX-FAULTS", "INV-MATCH-FROZEN-POWER"], "variantKeys": ["CARAVAN_MATCH_QUALITY_2", "CARAVAN_MATCH_QUALITY_3", "CARAVAN_MATCH_QUALITY_4", "CARAVAN_MATCH_QUALITY_5", "CARAVAN_MATCH_QUALITY_6"], "carrier": "src/test/game/caravanguard/TestCaravanMatchIndexLifecycle.java#testDerivedIndexFailureKeepsSuccessfulStart"} -->
<!-- qa: {"id": "TC-CARAVAN-MATCH-BUSINESS-INDEX-FAULTS", "protocol": [{"target": "START/GET_INFO/ROB/CLAIM success after derived maintenance fault", "operator": "EQ", "expected": "result=1 for each valid business Act"}], "serverState": [{"target": "cold car status after each business Act", "operator": "EQ", "expected": "RUNNING after START; FINISHED after arrival; SETTLED after CLAIM; CANCELLED after delete; robbedCount reaches configured max after ROB"}, {"target": "cold car snapshotPower/defenseSnapshot", "operator": "UNCHANGED", "expected": "frozen values captured at START"}, {"target": "cold player counts/resources/slot", "operator": "EQ", "expected": "each business Act commits its existing single increment/grant/release exactly once despite the derived fault"}, {"target": "subsequent loaded iv attempt after first iv maintenance failure", "operator": "EQ", "expected": "attempted independently"}], "sideEffects": [{"target": "Mongo index-scan query count / scheduled worker registrations", "operator": "EQ", "expected": "0; no recovery tasks or progress state"}], "persistenceColdReload": [{"target": "car persisted state/sp/ds", "operator": "EQ", "expected": "the intended post-Act RUNNING/FINISHED/SETTLED/CANCELLED or robbed-count state with original frozen sp/ds; no derived-fault rollback", "coldReloadEntity": "caravan_car"}, {"target": "player persisted counts/resources/slot", "operator": "EQ", "expected": "the ordinary post-Act single increment/grant/release, unaffected by derived-index failure", "coldReloadEntity": "caravan_player"}]} -->

- Given: 正式协议fixture与已加载两iv；分别注入旧桶/一个iv的add或remove故障，保留另一iv可写。
- When: 正式START、GET_INFO运抵、ROB掠满、CLAIM与删号真实收口；每次Act后再读存储并观察日志/各iv尝试。
- Then: 成功业务仍成功；RUNNING/FINISHED/SETTLED/CANCELLED及资源/槽/次数以各正式Act合同冷读，sp/ds不变；各iv独立尝试，日志包含pid/carId/操作与iv或bid；失败索引可以漏写/残留，不自动补偿。
- Cleanup: 恢复本用例局部故障注入，只清本次唯一玩家/车/候选/witness/精确索引成员，不扫描共享数据。
- 载体: `src/test/game/caravanguard/TestCaravanMatchIndexLifecycle.java#testDerivedIndexFailureKeepsSuccessfulStart`（PLANNED，待实现冻结与真实执行） 准确配套：同类#testDerivedRemoveFailureKeepsTerminalBusinessState、#testDerivedRemoveFailureKeepsRobMaxBusinessState、#testDerivedRemoveFailureKeepsDeleteBusinessState；当前仍待最终冻结与真实回归，不标IMPLEMENTED。
- 路径B: 一次私有runtime的bootstrap/journey/business-index（新增阶段待实现与审计）补真实协议及存储链；不以路径A注入存储冒称真实Mongo全链。

## TC-CARAVAN-MATCH-INVALID-REMOVE-FAULTS 无效候选删除失败仍过滤与少显示

<!-- meta: {"id": "TC-CARAVAN-MATCH-INVALID-REMOVE-FAULTS", "title": "无效候选删除失败仍过滤与少显示", "covers": ["BR-5", "AC-14", "AC-18", "DC-2.2", "DC-2.3", "DC-2.7", "DC-2.9", "DR-1", "TW-2.3"], "priority": "P0", "status": "PLANNED", "testTypes": ["FUNCTIONAL", "NEGATIVE", "STATE_TRANSITION"], "entryPointIds": ["CARAVAN_GET_OPPONENTS", "CARAVAN_ROB_OPPONENT", "CaravanMatchService#refresh"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "PERSIST", "RESET", "SERIALIZE", "COMPENSATE"], "invariantIds": ["INV-MATCH-INVALID-REMOVE-FILTER", "INV-MATCH-DISPLAY-ONLY"], "variantKeys": ["CARAVAN_MATCH_QUALITY_2", "CARAVAN_MATCH_QUALITY_3", "CARAVAN_MATCH_QUALITY_4", "CARAVAN_MATCH_QUALITY_5", "CARAVAN_MATCH_QUALITY_6"], "carrier": "src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testInvalidIndexMemberRemovalFailureStillFilters"} -->
<!-- qa: {"id": "TC-CARAVAN-MATCH-INVALID-REMOVE-FAULTS", "protocol": [{"target": "formal GET_OPPONENTS after confirmed invalid member removal failure", "operator": "EQ", "expected": "result=1 with no invalid IDs"}, {"target": "formal ROB of invalid former member", "operator": "EQ", "expected": "code=20923 with no rob count or reward increment"}], "serverState": [{"target": "display and candidate IDs", "operator": "NOT_CONTAINS", "expected": "the confirmed globally invalid carId"}, {"target": "injected derived removal exception observed", "operator": "EQ", "expected": "true for hitKey null and non-null sources"}, {"target": "refresh result after derived removal failure", "operator": "EQ", "expected": "successful real fewer/empty display"}, {"target": "count/sample/car/owner read failure handling", "operator": "EQ", "expected": "existing5001; never interpreted as confirmed absence"}], "sideEffects": [{"target": "Mongo index-scan query count / scheduled worker registrations", "operator": "EQ", "expected": "0; no recovery tasks or progress state"}]} -->

- Given: 同一有效配置中构造已确认缺车、终态、过期、掠满、已删车主；分别从新索引抽样(hitKey非null)及旧候选(hitKey=null)进入，removeInvalid注入失败。
- When: 执行refresh及正式GET_OPPONENTS/ROB配套；连续两次刷新观察残留项仍被排除。
- Then: hitKey两个来源的删除调用被实际观察；展示/候选/白名单/witness均不含非法车；派生删除失败仅日志，刷新少/空成功；真正count/sample/car/owner读取异常仍失败，不作确认缺车。
- Cleanup: 恢复本用例局部故障注入，只清本次唯一玩家/车/候选/witness/精确索引成员，不扫描共享数据。
- 载体: `src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testInvalidIndexMemberRemovalFailureStillFilters`（PLANNED，待实现冻结与真实执行） 局部配套：`src/test/game/caravanguard/TestCaravanMatchCandidateCache.java#testInvalidSampleRemovalFailureStillFilters`与#testInvalidCachedRemovalFailureStillFilters；正式主方法覆盖两来源×terminal/full/expired/deleted-owner/missing，仍不当作已冻结或已通过。
- 路径B: 一次私有runtime的bootstrap/journey/business-index（新增阶段待实现与审计）补真实协议及存储链；不以路径A注入存储冒称真实Mongo全链。

## TC-CARAVAN-MATCH-DIRECT-ENABLE 合法新匹配不需发布进度直接启用

<!-- meta: {"id": "TC-CARAVAN-MATCH-DIRECT-ENABLE", "title": "合法新匹配不需发布进度直接启用", "covers": ["BR-5", "AC-14", "AC-18", "DC-2.2", "DC-2.3", "DC-2.7", "DC-2.9", "DR-1", "TW-2.3"], "priority": "P0", "status": "PLANNED", "testTypes": ["FUNCTIONAL", "NEGATIVE", "STATE_TRANSITION"], "entryPointIds": ["CARAVAN_GET_OPPONENTS", "CaravanMatchService#refresh"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "PERSIST", "RESET", "SERIALIZE", "COMPENSATE"], "invariantIds": ["INV-MATCH-DIRECT-ENABLE", "INV-MATCH-NO-SYNC-REBUILD"], "variantKeys": ["CARAVAN_MATCH_QUALITY_2", "CARAVAN_MATCH_QUALITY_3", "CARAVAN_MATCH_QUALITY_4", "CARAVAN_MATCH_QUALITY_5", "CARAVAN_MATCH_QUALITY_6"], "carrier": "src/test/game/caravanguard/TestCaravanMatchCandidateCache.java#testEnabledRefreshRequiresNoReleaseQualification"} -->
<!-- qa: {"id": "TC-CARAVAN-MATCH-DIRECT-ENABLE", "protocol": [{"target": "formal refresh result", "operator": "EQ", "expected": "1 for valid fewer/empty results; actual required-read faults still return AirParam5001"}], "serverState": [{"target": "configuration enabled and same-version516", "operator": "EQ", "expected": "1 and12"}, {"target": "index qualification/progress required for successful refresh", "operator": "EQ", "expected": "false"}, {"target": "display IDs", "operator": "EQ", "expected": "only real business-maintained valid cars; empty indexes yield empty success"}], "sideEffects": [{"target": "Mongo index-scan query count / scheduled worker registrations", "operator": "EQ", "expected": "0; no recovery tasks or progress state"}]} -->

- Given: 合法enabled1、30/600/12、同版51612、合法战力和品质；没有任何退休progress/READY；另有效业务索引含真实合法车。
- When: 无需前置管理动作或查询，直接正式GET_OPPONENTS；配置正反与无任务Spring接线分别用现有配置/生命周期载体核对。
- Then: 有效配置直接成功，可显示业务入池车或正常空；不返回退休资格30401，不读写扫描进度、不注册任务；缺配置或非法业务值仍30009，真实读取异常仍5001。
- Cleanup: 恢复本用例局部故障注入，只清本次唯一玩家/车/候选/witness/精确索引成员，不扫描共享数据。
- 载体: `src/test/game/caravanguard/TestCaravanMatchCandidateCache.java#testEnabledRefreshRequiresNoReleaseQualification`（PLANNED，待实现冻结与真实执行） 配套：TestCaravanMatchConfig#testBusinessIndexHasNoScanOrTaskWiring；正式刷新由WitnessProtocols#testMissingIndexKeepsRunningCarsInvisibleWithoutScan与路径B bootstrap补足，不将纯fixture刷新冒称Tomcat验证。
- 路径B: 一次私有runtime的bootstrap/journey/business-index（新增阶段待实现与审计）补真实协议及存储链；不以路径A注入存储冒称真实Mongo全链。

## TC-CARAVAN-MATCH-INDEX-LOSS-DEGRADES 部分全部索引丢失正常降级且新业务自然补充

<!-- meta: {"id": "TC-CARAVAN-MATCH-INDEX-LOSS-DEGRADES", "title": "部分全部索引丢失正常降级且新业务自然补充", "covers": ["BR-5", "AC-14", "AC-18", "DC-2.2", "DC-2.3", "DC-2.7", "DC-2.9", "DR-1", "TW-2.3"], "priority": "P0", "status": "PLANNED", "testTypes": ["FUNCTIONAL", "NEGATIVE", "STATE_TRANSITION"], "entryPointIds": ["CARAVAN_GET_OPPONENTS", "CaravanMatchService#refresh"], "facetIds": ["INIT", "QUERY", "VALIDATE", "MUTATE", "PERSIST", "RESET", "SERIALIZE", "COMPENSATE"], "invariantIds": ["INV-MATCH-INDEX-LOSS-DEGRADES", "INV-MATCH-NO-SYNC-REBUILD"], "variantKeys": ["CARAVAN_MATCH_QUALITY_2", "CARAVAN_MATCH_QUALITY_3", "CARAVAN_MATCH_QUALITY_4", "CARAVAN_MATCH_QUALITY_5", "CARAVAN_MATCH_QUALITY_6"], "carrier": "src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testMissingIndexKeepsRunningCarsInvisibleWithoutScan"} -->
<!-- qa: {"id": "TC-CARAVAN-MATCH-INDEX-LOSS-DEGRADES", "protocol": [{"target": "formal refresh result", "operator": "EQ", "expected": "1 for valid fewer/empty results; actual required-read faults still return AirParam5001"}], "serverState": [{"target": "display after partial or all index membership loss", "operator": "EQ", "expected": "actual fewer or empty results"}, {"target": "old missed-index car truth", "operator": "UNCHANGED", "expected": "RUNNING with original frozen snapshot and rewards"}, {"target": "new formally started car index membership and visibility", "operator": "EQ", "expected": "present after ordinary business maintenance"}, {"target": "old missed-index car automatically restored membership", "operator": "EQ", "expected": "false"}, {"target": "final whitelist and witness IDs", "operator": "EQ", "expected": "the exact successful fewer/empty display only"}], "sideEffects": [{"target": "Mongo index-scan query count / scheduled worker registrations", "operator": "EQ", "expected": "0; no recovery tasks or progress state"}], "persistenceColdReload": [{"target": "old missed-index car persisted ss/sp/ds/rewards", "operator": "UNCHANGED", "expected": "captured legitimate RUNNING truth despite index loss and successful sparse refresh", "coldReloadEntity": "caravan_car"}, {"target": "player final whitelist", "operator": "EQ", "expected": "the successful sparse/empty final display; independent witness agrees", "coldReloadEntity": "caravan_player"}]} -->

- Given: 先经正式业务发车并冷读合法RUNNING，再只删本run一个品质层/全部索引成员并清本玩家候选；Mongo真源仍保留。旧模式空桶与新模式空品质索引各一代表。
- When: 直接正式GET_OPPONENTS，再冷读；对另一车正式PREP/START后再次刷新。扫描调用tripwire与无后台接线核对，路径B真实Redis/Mongo重复最小场景。
- Then: 第一次成功少/空、真源老车仍RUNNING、白名单与witness匹配本次空/少展示；无请求/启动/后台/管理扫描；只有正常新发车自然入池可见，旧漏索引车不被扫描补入；原固定TTL与读取预算不变。
- Cleanup: 恢复本用例局部故障注入，只清本次唯一玩家/车/候选/witness/精确索引成员，不扫描共享数据。
- 载体: `src/test/game/caravanguard/TestCaravanMatchWitnessProtocols.java#testMissingIndexKeepsRunningCarsInvisibleWithoutScan`（PLANNED，待实现冻结与真实执行） 旧模式配套TestCaravanStartAndMatching#testEmptyBucketKeepsRunningCarsInvisibleWithoutScan；新增车正式START及真实索引自然补充由JSP QaRun#businessIndex承担，主A方法目前不独占该运行时责任。
- 路径B: 一次私有runtime的bootstrap/journey/business-index（新增阶段待实现与审计）补真实协议及存储链；不以路径A注入存储冒称真实Mongo全链。
