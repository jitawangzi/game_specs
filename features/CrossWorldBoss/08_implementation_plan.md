# CrossWorldBoss 实施计划（cross-world-boss-activity）

- **Feature**: `CrossWorldBoss`
- **TaskId**: `cross-world-boss-activity`（T3，`LEGACY_EXTENSION`）
- **需求基线**: `.ai-workspace/specs/features/CrossWorldBoss/01_server_rules.md`
- **设计契约**: `.ai-workspace/specs/features/CrossWorldBoss/06_design_contract.md`
- **测试计划与覆盖**: `.ai-workspace/specs/features/CrossWorldBoss/05_test_plan.md`、`05_test_coverage.json`
- **行为影响**: `.ai-workspace/specs/features/CrossWorldBoss/04_change_impact.json`

> **SDD 粒度与硬约束**：
> 1. **Task 1 先锁旧行为表征回归**：在修改任何生产代码之前，先建立 `CrossWorldBossActivityTest` 并跑绿既有纯玩家活动/双端列表/单服 `WorldBossBattle` 旧行为表征回归（当前基线绿灯）。
> 2. **按交付切片拆分为 4 个 Task**（不按分层拆、禁止 `TBD`/`TODO`），每完成一个 Task 必须：**生产+测试编译通过（交【编译证据】）→ `implementation-auditor` → `logic-auditor`（按风险）→ 通过后再进下一个 Task**。
> 3. **工程红线**：禁止 `import static`、禁用 `System.currentTimeMillis()`（统一 `DateUtil`）、随机数统一 `cn.game.util.Rnd`、中文注释为主（禁 AI 工具水印/日期/流水号）、捕获异常必打 `warn`/`error` 并传 `Throwable`、禁止修改 `core/VirtualServerRegistry` 与单服 `WorldBossBattle`。

---

## Task 1：旧系统表征回归锁基线（改生产代码前先在当前基线跑绿）

### 目标与范围
- 新建 `game/src/test/java/cn/game/games/net/game/module/activity/CrossWorldBossActivityTest.java`
- 在**不修改任何生产代码**的前提下，实现并跑绿旧系统表征测试方法 `testConfigProtoAndLegacyRegression` 的旧行为表征基线部分（或拆出基线前置辅助，在 Task 2 补全 CrossWorldBoss 配置/Proto 校验段；注意方法名须保持 `05_test_coverage.json` 中的 `testConfigProtoAndLegacyRegression`）：
  1. 绑定 `variantKeys`（`"FirstCharge"`, `"SevenDaysSignin"`, `"ServerOpenRank"`, `"WorldBossBattle_SingleServer"`）与 `entryPointIds`（`"QUERY: ActivityHandler#list (ActivityListRequest_11000001)"`, `"QUERY: ActivityHandler#redPoint (ActivityRedPointRequest_11000003)"` — 字面量含尾随 `_` 以兼容正则 `\b` 边界核验）；
  2. `bypassesPriorQuery=true` 路径：不先调用 `ActivityHandler#list`，直接开启并执行 `FirstChargeActivity#buy(1)`、`SevenDaysSignin#receive(0)`、`ServerOpenRankPlayerActivity#receive(41)`，触发 `ActivityModule#handleEvent(new PlayerEvent(EventTypeEnum.NewDay))`，通过 `CborSnappyUtil.compress` + `CborSnappyUtil.decompress` 对 `ActivityModule` 执行持久化冷重载并断言新实例真实字段；
  3. 显式调用 `ActivityHandler` 入口 `ActivityListRequest_11000001` 与 `ActivityRedPointRequest_11000003`（通过本地 `VirtualGameClient` / `NetClient` 桩或 `ActivityHandler` `handle` 分发并捕获回包），校验 `ID=41` 在 `ActivityListResponse_11000002` 中去重存在且 `ActivityRedPointResponse_11000004` 正常返回；
  4. 校验单服 `WorldBossRewardManager.instance().list()` 非空、`OpType.WorldBoss.getId() == 171`、`PbProtocol.BattleWorldBossInfoRequest_13000301 != 0` 未被任何破坏。

### 精确验证命令
```powershell
pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Run -Feature CrossWorldBoss -TaskId cross-world-boss-activity -Agent ANTIGRAVITY -Kind test -Batch task1-legacy-baseline -Executable pwsh -Arguments @('-NoProfile','-File','./.ai-workspace/scripts/run-java-tests.ps1','-Project','game','-Test','CrossWorldBossActivityTest#testConfigProtoAndLegacyRegression') -TimeoutSeconds 600
```

---

## Task 2：`protocol` 号段/Proto/XML 与静态表启动/热重载校验（`DC-01`~`DC-07`）

### 改动文件清单
1. `protocol/src/main/java/cn/game/protocol/generated/enume/ActivityTypeEnum.java`
   - 新增 `CrossWorldBoss(17, "CrossWorldBoss", "跨服世界Boss")`（注释预留 `18` 给 `CrossGuildWar`，不建 18 常量）。
2. `protocol/src/main/java/cn/game/protocol/manual/OpType.java`
   - 新增 `CrossWorldBoss(310, "跨服世界Boss")`（注释预留 `311` 给 `CrossGuildWar`）。
3. `protocol/src/main/java/cn/game/protocol/manual/ErrorMsgEnum.java`
   - 新增 `cross_world_boss_killed(455, "跨服世界Boss已被击杀")`、`cross_world_boss_not_killer(456, "非跨服世界Boss最后一击击杀者")`（预留 `457~460`）。
4. `protocol/src/main/proto/ActivityMsg.proto`
   - 末尾追加 `CrossWorldBossRankEntry` 与 `11000401~1100040a` 5 对请求/响应消息（注释预留 `1100040b~11000420` 扩展与 `11000501~11000520` 给 `CrossGuildWar`）；
   - 执行 `cmd /c protocol.bat` 生成 `ActivityMsg.java`、`PbProtocol.java` 与 `ActivityHandler.java` 5 个新 `putInvoker` 及 `private void` 桩体。
5. `game/src/main/resources/xml/Activity.xml` 与 `protocol/src/main/resources/xml/Activity.xml`
   - 新增 `ID="51"` 配置行（`type="17"`, `isCross="true"`, `isMultiplayer="true"`, `isServerOnly="false"`, `openType="0"`, `resetType="0"`, `levelLimit="10"`, `startTime="2026-01-01 00:00:00"`, `endTime="2030-12-31 23:59:59"`, `destroyTime="2031-01-02 23:59:59"`，不使用 Cron）。
6. `game/src/main/resources/xml/Mail.xml` 与 `protocol/src/main/resources/xml/Mail.xml`
   - 新增 `ID="44"` 跨服世界 Boss 伤害榜结算邮件模板（预留 `ID="45"` 注释）。
7. `game/src/main/resources/xml/ActivityCrossWorldBoss.xml` 与 `protocol/src/main/resources/xml/ActivityCrossWorldBoss.xml`
   - 按 `DC-06` 写入 `ID="51"` 全量配置。
8. `protocol/src/main/java/cn/game/protocol/generated/config/ActivityCrossWorldBossConfig.java`（严格 17 个原始 `public final` 字段，遵循 `[AUDIT-EXEMPT]`，禁止新增非配表字段）。
9. `protocol/src/main/java/cn/game/protocol/generated/manager/ActivityCrossWorldBossManager.java`（标准 `ResourceListener` 单例加载模板）。
10. `protocol/src/main/java/cn/game/protocol/generated/helper/ManagerHelper.java`（在 `init()` 中补充 `ActivityCrossWorldBossManager.instance().load();`）。
11. 新增 `game/src/main/java/cn/game/games/net/common/module/activity/CrossWorldBossConfigValidator.java`：
    - `validateAll()` 校验跨表存在性、数值正负/上下界、`zoneOverrides` 解析（缓存按 `ActivityCrossWorldBossManager.instance().currentVersion()`）、`buyCosts`、`milestoneThresholds`/`milestoneRewards`、`killRewards`、`rankRanges`/`rankRewards` 与 `MailManager`；
    - `isValidRewardId(int itemId)` 覆盖 `GoodsTypeEnum` 下全部在用资源表（`Resource -> Asset`、`Item -> ItemManager`、`Hero -> HeroManager`、`HeadBox -> HeadBoxManager`、`Pet -> SoulPetBookManager`（若存在则核查）、`HeroSkin -> HeroSkinManager`、`HCHero -> HCHeroManager`、`HeadPortrait -> HeadPortraitManager`、`Figure -> FigureManager`、`DefenceSkin -> DefenceSkinManager`、`Gem -> GemManager`、`Secretscript -> SecretscriptManager`、`FairyFriend -> FairyFriendManager`、`Merge_Equip -> EquipManager`、`Title -> TitleManager`、`ChatBox -> ChatBoxManager`，实现前 grep 确认各 `Manager` 实际类名与 `getNullable` 方法），不使用 `@Deprecated ItemHelper.checkConfig`。
12. `game/src/main/java/cn/game/games/net/game/GameServer.java` 与 `game/src/main/java/cn/game/games/net/cross/CrossServer.java`
    - 在 `ManagerHelper.init()` 之后执行 `CrossWorldBossConfigValidator.validateAll()` 并注册 `ActivityCrossWorldBossManager.instance().addReloadConsumer(CrossWorldBossConfigValidator::validateAll)`。
13. 补全 `CrossWorldBossActivityTest#testConfigProtoAndLegacyRegression` 的配置校验与热重载回调 + Proto 生成断言段，并跑绿。

### 精确验证命令
```powershell
mvn -pl protocol,game -am -B '-DskipTests' test-compile
pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Run -Feature CrossWorldBoss -TaskId cross-world-boss-activity -Agent ANTIGRAVITY -Kind test -Batch task2-config-proto -Executable pwsh -Arguments @('-NoProfile','-File','./.ai-workspace/scripts/run-java-tests.ps1','-Project','game','-Test','CrossWorldBossActivityTest#testConfigProtoAndLegacyRegression') -TimeoutSeconds 600
```

---

## Task 3：战区分组 `ActivityScopeResolver`、持久化容错与 Cross 权威状态机（`DC-08`~`DC-14`）

### 改动文件清单
1. `game/src/main/java/cn/game/games/net/common/module/activity/ActivityScopeResolver.java`
   - 新增默认方法 `resolveActiveScopeKeys(ActivityConfig config, Collection<VirtualServerView> servers)`。
2. `game/src/main/java/cn/game/games/net/common/module/activity/DefaultActivityScopeResolver.java`
   - 新增 `ZONE_SCOPE_PREFIX = "group_"`、`DEFAULT_ZONE_GROUP_SIZE = 4`、`SANDBOX_SERVER_ID = "sandbox_cwb"`、`SANDBOX_SCOPE_KEY = "group_9999"`、`isZoneGroupedActivity(ActivityConfig)`；
   - 实现四级战区解析优先级（0: 非生产 `"sandbox_cwb" -> "group_9999"`；1: `CrossWorldBossConfigValidator.resolveZoneOverrides`；2: `VirtualServerView.seq` 分桶；3: 兜底 `"group_1"` + warn）与 `resolveActiveScopeKeys` 去重合并（空集合兜底 `"group_1"` + warn）。
3. `game/src/main/java/cn/game/games/net/cross/activity/CrossActivityStore.java`、`DefaultCrossActivityStore.java`、`InMemoryCrossActivityStore.java`
   - 新增 `saveOrThrow(GameActivity)`（生产重抛 `IllegalStateException`、内存桩支持 `setFailNextSave(boolean)` 故障注入）。
4. `game/src/main/java/cn/game/games/net/cross/activity/service/CrossActivityService.java`
   - `scopeResolver` 改为 `volatile` + `setScopeResolver(ActivityScopeResolver)`；
   - `onLeaderScheduleCheckForConfig` 支持 `VIEW` 期防提前创建及多战区 `resolveActiveScopeKeys` 遍历创建；
   - `onVirtualServerOpen` 支持 `isZoneGroupedActivity` 新服动态归并/新开；
   - 新增 `flushActivityInMailbox(CrossActivityBase)`（仅在 `saveOrThrow` 无异常后清脏标）；
   - `queryActivitySnapshot` 对 `CrossWorldBossActivity` 填充 `extra` 诊断字段。
5. 新增 `game/src/main/java/cn/game/games/net/cross/activity/dto/CrossWorldBossPayloads.java`
   - 定义全部 6 个动作请求/响应 DTO（均为 `public static class`、`non-final`、含无参构造与 `@JsonIgnoreProperties(ignoreUnknown = true)`）。
6. 新增 `game/src/main/java/cn/game/games/net/cross/activity/impl/CrossWorldBossMailSender.java`
   - 函数式接口 `void sendMail(long receiverId, int mailId, List<Goods> goods, boolean notify)`。
7. 新增 `game/src/main/java/cn/game/games/net/cross/activity/impl/CrossWorldBossActivity.java`
   - `@ActivityType(type = ActivityTypeEnum.CrossWorldBoss)`、`@JsonIgnoreProperties(ignoreUnknown = true)`、`public class`（`non-final`）；
   - 完整实现 `onStart()`、`afterLoadFromDb()`（含 `maxHp <= 0` 兜底与 `state == CLOSE_VALUE && !rankSettled` 自愈告警/补结算判定）、`join`（纯只读无 `markDirty`）、`executePlayerAction`（`query_detail`、`attack`、`claim_milestone`、`claim_kill_reward`、`query_rank`、`acceptance_reset` 非生产隔离门禁）与 `onEnd()`（锁榜 + 先置 `rankSettled = true` 调 `flushActivityInMailbox` 落库，异常回滚 `false` 并中止发邮，成功则无阻塞异步调 `mailSender.sendMail`）；
   - 使用 `new Goods(id, count)` 构造邮件附件，不使用有缺陷的 `Goods.valueOf(int[][])`。
8. 在 `CrossWorldBossActivityTest` 补充 `testEndSettleMailIdempotency` 等 Cross 核心逻辑单测并跑绿。

### 精确验证命令
```powershell
mvn -pl protocol,game -am -B '-DskipTests' test-compile
pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Run -Feature CrossWorldBoss -TaskId cross-world-boss-activity -Agent ANTIGRAVITY -Kind test -Batch task3-cross-boss -Executable pwsh -Arguments @('-NoProfile','-File','./.ai-workspace/scripts/run-java-tests.ps1','-Project','game','-Test','CrossWorldBossActivityTest#testEndSettleMailIdempotency') -TimeoutSeconds 600
```

---

## Task 4：Game 侧玩家活动、`disposableIds` 豁免、`ActivityHandler` 5 协议入口、`CrossWorldBossModuleAcceptanceSuite` 与全量验收（`DC-02`, `DC-15`~`DC-18`, `AC-06`）

### 改动文件清单
1. `game/src/main/java/cn/game/games/net/game/module/activity/PlayerActivityManager.java`
   - `canOpen` 与 `afterActivityOpen` 对 `config.isCross && config.isMultiplayer` 豁免 `disposableIds` 拦截与写入，确保多周期跨服活动销毁/离线跨期后可确定性重开。
2. 新增 `game/src/main/java/cn/game/games/net/game/module/activity/impl/player/CrossWorldBossPlayerActivity.java`
   - `@ActivityType(type = ActivityTypeEnum.CrossWorldBoss)`、`@JsonIgnoreProperties(ignoreUnknown = true)`、`public class`（`non-final`）；
   - 持久化 `dailyUsedCount`、`dailyBoughtCount`、`lastResetDay`、`claimedMilestoneIds`、`myTotalDamage`、`myRank`、`killRewardClaimed` 与瞬态展示缓存；
   - 实现 `ensureDailyReset()`、`newDay()`、`init()`、`buildActivityInfo()`（优先同步 `ActivityStateManager` 状态与剩余时间）、`onCrossActivityBound`、`onCrossPeriodChanged`（清空上期个人字段并同步 `state` 与起止时间）、`onCrossActivityExpired`、`hasRed()`（严格本地只读零 RPC）、`handleEvent`（空实现禁冗余转发）。
3. `game/src/main/java/cn/game/games/net/game/module/activity/ActivityHandler.java`
   - 实现 `resolveOrOpenCrossWorldBoss`（支持 `bypassPriorQuery` 懒开与状态/等级校验）、`invokeCrossBossAction`（同 `uid` 迁移最多 1 次重试，换期读切新/写拒打 `397`）与 5 个协议处理方法：`crossWorldBossInfo`、`crossWorldBossAttack`、`crossWorldBossReward`、`crossWorldBossBuyCount`、`crossWorldBossRank`（严格失败不扣次不扣钱、显式 `RewardInfo`、隐式资源扣除通知）。
4. 新增 `game/src/main/java/cn/game/games/net/game/gm/acceptance/suites/CrossWorldBossModuleAcceptanceSuite.java` 与更新 `ModuleAcceptanceEngine.java`
   - 注册 `MODULE_ID = 0x11`、`MODULE_KEY = "crossWorldBoss"`、`getRequiredServerTypes() = List.of(ServerType.Game, ServerType.Cross)`；
   - 使用 `player.getData().setServerId("sandbox_cwb")` 映射隔离战区 `"group_9999"`，实现 `runContractCases` 与 `runMatrixScan` 全量配表档位校验与清理。
5. 补全 `CrossWorldBossActivityTest.java` 全部 7 个 `@Test` 方法（`TC-CWB-*` 全覆盖），并通过 `Task Run` 跑通：
   - `compile` & `compile-tests`
   - `CrossWorldBossActivityTest`（7/7 全绿）
   - `CrossActivityAndDualBindingTest` + TW-06 全部既有回归（`FirstChargeCalibrationTest`、`PaymentFailureResponseTest`、`PaymentDeliveryLifecycleTest`、`PlayerModuleResetTest`、`ModuleAcceptancePlatformTest`、`FeatureWorkbenchServiceTest`）
   - 同步更新 `05_test_coverage.json` 状态为 `VERIFIED` 并完成 `ValidateTestCoverage` + `Task ReviewImpact` + `requesting-code-review` + `Task Complete`。
