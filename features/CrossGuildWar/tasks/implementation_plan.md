# CrossGuildWar T3 实现计划（cross-guild-war-activity）

- **Feature**: `CrossGuildWar`
- **TaskId**: `cross-guild-war-activity`（T3 / `LEGACY_EXTENSION`）
- **设计真源**: `.ai-workspace/specs/features/CrossGuildWar/06_design_contract.md`
- **测试计划**: `.ai-workspace/specs/features/CrossGuildWar/05_test_plan.md`（`test-plan-auditor` 已通过 `TEST_PLAN_AUDIT_PASSED`）

---

## Task 1：既有表征回归基线 + 零冲突号段、Proto 协议、静态配置与强校验器
- **目标**：先锁既有行为基线并跑绿 `CHARACTERIZATION` 表征测试，再完成 `CrossGuildWar` 枚举、错误码、Proto 协议生成、XML 配表、`ActivityCrossGuildWarConfig/Manager` 及 `CrossGuildWarConfigValidator` 注册。
- **核心文件**：
  - `protocol/src/main/java/cn/game/protocol/generated/enume/ActivityTypeEnum.java`（追加 `CrossGuildWar(18)`）
  - `protocol/src/main/java/cn/game/protocol/manual/OpType.java`（追加 `CrossGuildWar(311)`）
  - `protocol/src/main/java/cn/game/protocol/manual/ErrorMsgEnum.java`（追加 `457~459`）
  - `protocol/src/main/proto/ActivityMsg.proto` + 执行 `protocol.bat` 生成 `ActivityMsg.java` / `PbProtocol.java`
  - `protocol/src/main/resources/xml/Activity.xml` & `game/src/main/resources/xml/Activity.xml`（追加 `ID="52"`）
  - `protocol/src/main/resources/xml/Mail.xml` & `game/src/main/resources/xml/Mail.xml`（追加 `ID="45"`）
  - `protocol/src/main/resources/xml/ActivityCrossGuildWar.xml` & `game/src/main/resources/xml/ActivityCrossGuildWar.xml`
  - `protocol/src/main/java/cn/game/protocol/generated/config/ActivityCrossGuildWarConfig.java`（严格 20 个配表字段）
  - `protocol/src/main/java/cn/game/protocol/generated/manager/ActivityCrossGuildWarManager.java`
  - `protocol/src/main/java/cn/game/protocol/generated/helper/ManagerHelper.java`
  - `game/src/main/java/cn/game/games/net/common/module/activity/CrossGuildWarConfigValidator.java`（复用 `CrossWorldBossConfigValidator#isValidRewardId`）
  - `game/src/main/java/cn/game/games/net/game/GameServer.java` & `game/src/main/java/cn/game/games/net/cross/CrossServer.java`（启动校验与热重载监听）
  - `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java`（先落地 `testConfigProtoAndLegacyRegression` 表征 + 配置/协议校验）
- **验证命令**：`Task Run -Profile compile`、`Task Run -Profile compile-tests`、定向 JUnit `CrossGuildWarActivityTest#testConfigProtoAndLegacyRegression`
- **审查**：`implementation-auditor`（合规/契约）+ `logic-auditor`（高风险配置校验与旧载体隔离）

## Task 2：Cross 侧活动状态机、战区分组调度、双邮箱解耦记账与终榜异步结算
- **目标**：实现 Cross 侧战区分组、`CrossGuildWarActivity` 自治记账与 `onEnd()` 幂等结算/30秒冷却补偿链路。
- **核心文件**：
  - `game/src/main/java/cn/game/games/net/common/module/activity/ActivityScopeResolver.java` & `DefaultActivityScopeResolver.java`（`isZoneGroupedActivity` 兼容 `CrossGuildWar(18)` 与 `sandbox_cgw -> group_9998`）
  - `game/src/main/java/cn/game/games/net/cross/activity/dto/CrossGuildWarPayloads.java`
  - `game/src/main/java/cn/game/games/net/cross/activity/impl/CrossGuildWarMailSender.java`
  - `game/src/main/java/cn/game/games/net/cross/activity/impl/CrossGuildWarActivity.java`（含 `rankSettled`/`nextSettleRetryTime` `volatile`、4 个内嵌 POJO、`onStart`/`afterLoadFromDb`/`executePlayerAction`/`join`/`onEnd`/`compensateEndSettlement`/`onDestroy`）
  - `game/src/main/java/cn/game/games/net/cross/activity/service/CrossActivityService.java`（`periodicDirtySave`/`onNewDay` 在线补偿且跳过重复 `saveActivityToDb`）
- **验证命令**：`Task Run -Profile compile`、`Task Run -Profile compile-tests`
- **审查**：`implementation-auditor` + `logic-auditor`（重点核查双邮箱零互锁、`onEnd` 失败回滚与 30s 冷却幂等）

## Task 3：Game 侧玩家活动状态、6 条协议入口、零 RPC 红点与 JUnit 全量测试闭环
- **目标**：实现 `CrossGuildWarPlayerActivity`、`ActivityHandler` 6 条协议入口及 `CrossGuildWarActivityTest` 全部 P0 用例并跑绿。
- **核心文件**：
  - `game/src/main/java/cn/game/games/net/game/module/activity/impl/player/CrossGuildWarPlayerActivity.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/ActivityHandler.java`（注册并实现 `11000501`~`11000512`）
  - `game/src/main/java/cn/game/games/net/game/module/activity/PlayerActivityManager.java`（确认/补齐 `isCross && isMultiplayer` `disposableIds` 豁免）
  - `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java`（补齐 `testTypeDualRegistryAndZoneScope`、`testConcurrentStrongholdAndTieHold`、`testGuildLockQuitAndQuotaGuards`、`testEndBonusFlushAndMailIdempotency`、`testRecoveryColdReloadAndMigration`）
- **验证命令**：`Task Run -Profile compile`、`Task Run -Profile compile-tests`、运行 `CrossGuildWarActivityTest`
- **审查**：`implementation-auditor` + `logic-auditor`（Mode E 按协议全链路走查 `11000501~11000512`、`bypassPriorQuery`、路由迁移与换期）

## Task 4：GM 双轨验收套件（`CrossGuildWarModuleAcceptanceSuite`）、工作台注册与真实集群全量验收
- **目标**：实现并注册 `CrossGuildWarModuleAcceptanceSuite(0x1152)`，完成 JUnit 平台回归，并在真实 `GameServer + CrossServer` 集群完成 GM 全量验收。
- **核心文件**：
  - `game/src/main/java/cn/game/games/net/game/gm/acceptance/suites/CrossGuildWarModuleAcceptanceSuite.java`（按 `07_design_review.md` `§9.3` 修正 `IdCache.getManager(DistributedObjectType.CROSS_ACTIVITY)` + `RedisUtil.delete(IdCache.generateRedisKey(...))`）
  - `game/src/main/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptanceEngine.java`（注册 `new CrossGuildWarModuleAcceptanceSuite()`）
  - `game/src/test/java/cn/game/games/net/game/module/activity/CrossGuildWarActivityTest.java`（补齐 `testLiveClusterAcceptanceSuite`）
  - `game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java`（补充 `0x1152` 套件元数据与链路断言）
- **验证命令**：
  - `Task Run -Profile compile`、`Task Run -Profile compile-tests`、`Task Run -Profile module-acceptance-platform`
  - 真实集群全量验收：`pwsh -NoProfile -File ./.ai-workspace/scripts/run-live-module-acceptance.ps1 -ModuleId 0x1152 -Mode ALL -AutoStartServers -ForceRestartServers`
- **审查**：`implementation-auditor` + `logic-auditor` -> `ValidateTestCoverage` -> `Task ReviewImpact` -> `requesting-code-review` -> `verification-before-completion` -> `Task Complete`
