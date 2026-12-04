# CrossMine 实现计划（cross-mine-v1）

- **Feature**: `CrossMine`
- **TaskId**: `cross-mine-v1`（T4）
- **设计契约**: `.ai-workspace/specs/features/CrossMine/06_design_contract.md`
- **测试计划**: `.ai-workspace/specs/features/CrossMine/05_test_plan.md`

---

## Task 1: `protocol/` 契约、生成物与双路径 XML 配置
- **负责内容**：
  1. `protocol/src/main/java/cn/game/protocol/generated/enume/ActivityTypeEnum.java` 新增 `CrossMine(19, "CrossMine", "跨服矿脉争夺")`；
  2. `protocol/src/main/java/cn/game/protocol/manual/OpType.java` 新增 `CrossMine(312, "跨服矿脉争夺")`；
  3. `protocol/src/main/java/cn/game/protocol/manual/ErrorMsgEnum.java` 新增 `461~465`（保留 `460` 预留注释）；
  4. `protocol/src/main/proto/ActivityMsg.proto` 新增 `11000601 ~ 1100060c` 协议并运行 `protocol.bat` 生成 `ActivityMsg.java`、`PbProtocol.java`、`simulationclient/messages.csv`；
  5. 新增 `ActivityCrossMineConfig.java`、`ActivityCrossMineManager.java` 并接入 `ManagerHelper.java`；
  6. 双路径 `game/src/main/resources/xml/` 与 `protocol/src/main/resources/xml/` 同步 `Activity.xml`（`ID=53`）、`Mail.xml`（`ID=46`）、`ActivityCrossMine.xml`（`ID=53`，使用 `100001` 元宝与 `100002` 金币）。
- **验证**：`Task Run -Profile compile` 通过。

## Task 2: Cross 侧权威矿脉实体、校验器、作用域与服务端调度
- **负责内容**：
  1. 新增 `CrossMineConfigValidator.java`（含版本化 `zoneOverrides` 缓存、全表长度/范围/`int` 溢出校验、阻断 `ItemType=7/8`、`Asset.Type!=1` 及公会资产 `100701~100703`）；
  2. 更新 `DefaultActivityScopeResolver.java` 支持 `CrossMine` 战区分组与 `sandbox_cm -> group_9997`；
  3. 新增 `CrossMinePayloads.java`、`CrossMineMailSender.java`、`CrossMineActivity.java`（邮箱串行、惰性期满释放、挑战抢占、单人单矿、线性产出、被抢掠夺与异步保底发邮、`onEnd` 幂等待发保留 + `flushActivityInMailbox` + 失败回滚、`afterLoadFromDb` 仅 warn 日志、非生产 `acceptance_reset`）；
  4. 更新 `CrossActivityService.java`（`periodicDirtySave` 护栏、`loadActivitiesFromDb`/`onNewDay` 补偿、`queryActivitySnapshot`）；
  5. 更新 `GameServer.java` 与 `CrossServer.java` 注册 `CrossMineConfigValidator::validateAll` 热重载回调。
- **验证**：`Task Run -Profile compile` 通过。

## Task 3: Game 侧玩家代理与 `ActivityHandler` 协议分发
- **负责内容**：
  1. 新增 `CrossMinePlayerActivity.java`（`EMPTY_EVENTS`、`ensureDailyReset`、`clearPerPeriodState` 在 `onCrossActivityBound`/`onCrossPeriodChanged`/`onCrossActivityExpired` 三处调用、`buildActivityInfo`/`buildActivityShowInfo`/`receive`、`hasRed` 纯本地只读归一化）；
  2. 更新 `ActivityHandler.java` 注册并实现 `crossMineInfo(11000601)`、`crossMineChallenge(11000603)`、`crossMineClaim(11000605)`、`crossMineBuyCount(11000607)`、`crossMineBattleLog(11000609)`、`crossMineRank(1100060b)`（含 `calcPower()`、`PlayerHelper.addResources(..., false)`、买次 Cross 二次确认与 `delResources`）。
- **验证**：`Task Run -Profile compile` 通过。

## Task 4: T4 业务测试页、双轨验收套件与 JUnit 5 单元测试
- **负责内容**：
  1. 新增 `gm-console/panels/cross_mine.html`（含完整 `@gm-panel` 元数据与三主题 CSS 适配）；
  2. 新增 `CrossMineModuleAcceptanceSuite.java`（`MODULE_ID = 0x1153`, `MODULE_KEY = "crossMine"`）并注册到 `ModuleAcceptanceEngine.java`；
  3. 新增 `game/src/test/java/cn/game/games/net/game/module/activity/CrossMineActivityTest.java` 覆盖全部 7 个 TC（含 `CborSnappyUtil.decompress` 冷重载与 `FirstCharge` 表征回归）；
  4. 执行 `compile-tests`、定向单测、`gm-panel-check`、`live-acceptance` 与 `ValidateTestCoverage`。
