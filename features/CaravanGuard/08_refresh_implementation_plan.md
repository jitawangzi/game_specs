# CaravanGuard 刷新匹配实施计划

> REQUIRED SUB-SKILL: superpowers:subagent-driven-development。由 controller 顺序调度，每 Task 一个 implementation-engine；每 Task 编译及测试通过并完成 implementation-auditor 与 logic-auditor 双审后，才开始下一 Task。禁用 executing-plans、Git worktree。本文是实施计划，不替代 01/06 技术契约。

## Goal

实现已批准的个人商队 30 候选/600 秒、12 展示、品质配额与有界匹配，补齐索引生命周期、后台恢复发布及最终展示授权保护。保持旧 PVP、费用、品质生成概率、奖励和实际每日计次行为。交付配置保持 enabled=0，真实发布切换由运维执行，不在实施或测试中操作生产。

## Architecture

沿用 Action → CaravanGuardHelper → 现有 Service/DAO。XLSDataManager 是配置真源；新增功能 VO 和 Getter。CaravanBucketPoolHelper 收口旧桶与新品质×战力索引，候选/witness 仅在 Redis 派生，白名单仍在 CaravanPlayerModel。CaravanMatchIndexRebuildTask 使用现有 ScheduleManager、Redis 分布式锁和功能内 Lua 完成分页与正式发布轮次，配置基础设施仅实施已批DC-2.11至2.13的ExcelX2Bean/ExcelInfo opt-in补充，不改通用DAO/锁框架或全局cache。新匹配只在配置合法且正式 gn=rg=release_epoch/READY 时启用。

## Tech Stack

Java、JUnit 4、Spring Test、现有 Spring Data Mongo Query/Criteria、Jedis（经 RedisUtils）、Fastjson、Gradle、XLSDataManager/ExcelBeanInfo、spreadsheets 技能的 artifact-tool JavaScript 与 bundled runtime。时间使用 DateUtil。所有路径均相对于工作区 D:/svn/server_new；另列的 D:/project 路径为已授权正式配置源。

## Global Constraints

- 契约版本：06 规范化 SHA-256=d0a132ca31ea820ac5de2eba95cee7de96dec789293c3672c09b2062e16eaf4b；01=0d52e73c3ecca823ad4af6ec3cf3e5d801714341498160bbb17bfbb8c0befe39。门禁哈希按 workflow-state.ps1 规范化，不能用原始文件哈希误报漂移。
- 每批编辑前执行下面 Owner Validate；失败交 controller，禁止 Transfer/Rebind 冒充父会话。实施中不修改批准的 01/06；发现实质契约缺口先交 controller。
- 保留现有工作副本修改。controller 提供每 Task 的明确 SVN 基线/审查 diff。禁止 git add -A、整仓 git commit、提交当前索引全部暂存、任何 svn commit。任务完成只提交证据与定向 diff 给 controller；本计划无提交仓库步骤。
- 新增类/方法按 coding-style 写职责、参数、返回值、失败语义注释；无静态 import。下列代码块为关键方法/可执行用例，不免除这些注释和显式 import。
- 不改公共AbsSinglePlayerModelMongoDao、MultipleDataManager、GameXLSDataUtil和JSP；配置共享源码白名单仅为已批ExcelX2Bean/ExcelInfo受控补充。四旧配置Getter原文不改，不给旧四VO新增ExcelBeanInfo；新专用品质容器无注解。无match页合法目录不阻启动，不生成隐式规则。不新增单玩家Mongo表或配置影子Map。方法表中标“新增”的 API 是本 Task 要创建的接口，绝非假设仓库已有。
- Task4按已批DC-2.6仅允许CaravanPlayerModel现有getLastToDB/setLastToDB开放JSON读写（lastToDB同名键、super唯一字段）；其它Model/公共Model/PlayerMongoModel/Entry/Mapper/MongoDBUtils/RedisUtils不改，不碰nullObject。仅该历史元数据长键有明确AUDIT-EXEMPT；不得新增影子时间字段/Map、ltdb或客户端字段。真实JSON/Redis跨请求与真实Mongo映射/Mapper验证必须区分Fake证据。
- Task1 是旧行为表征，必须改生产前绿；其失败不能作为改变旧行为的许可。Task2–5 新行为先运行新增用例取得缺失接口/断言 RED，再实现 GREEN。
- 既有基线：controller 已跑 compileJava + TestCaravanPvpLegacyCharacterization、TestCaravanGuardProtocols、TestCaravanRefreshAndClaimReset，21/21，exit 0，证据 refresh-preimplementation-regression.log。旧 PVP 金样原文不改。历史“战败是否扣 rob 次数”文档漂移已由用户明确合并确认五行纠错并分别批准01/06：仅胜利计次、战败不计。保护当前代码，不扩大为奖励/PVP改造。Task1 R1金样已23/23绿且独立双审PASS，后续原文不改。
- 每 Step 目标 2–5 分钟；长命令启动与收集结果各为一步，运行期间报告进度。表内多输入参数化用例可分成多次 2–5 分钟小步，但不得跳过列出的断言。
- 每 Task 维护对应 05 TC 元数据并由 controller SyncCoverage，不手写 coverage JSON；沿用 QA 本轮新增 TC，不重写历史全量计划。完整 QA 由独立单元维护。

~~~powershell
& .ai-sop/scripts/workflow-owner.ps1 -Operation Validate -SpecDirectory .ai-workspace/specs/features/CaravanGuard -Feature CaravanGuard -Workflow SUPERPOWERS -Agent CODEX -OwnerId antigravity-caravan-t3 -Tier T3
~~~

## Task 1 — 锁住旧个人商队入口、冷读与公会占位

覆盖 TW-2.4、04 旧 QUERY/MUTATE/RESET/PERSIST/SERIALIZE 路径；交付纯测试，可独立在当前生产基线上运行。

PRE_EXISTING_LEGACY_SERIALIZATION：Task1 实际基线 23 个测试仅原示例的 guild_train containsKey 断言失败。Helper/Action 直调结果含 guild_train=null；正式 doHttpRequest 经 PlayerProcessImpl.dispatchType 的统一 Fastjson stringify/parse 后省略 null 键，因此旧 wire 不含 guild_train，读取该键仍为 null。正式入口表征锁定此现状，Action 直调旧断言保持不变；依据代码真源与 DR-3.1，不修改统一序列化或已批准 01/06。

文件：
- 新增 src/test/game/caravanguard/TestCaravanLegacyCharacterization.java。
- 仅必要时扩展 src/test/game/caravanguard/CaravanProtocolTestFixture.java 的 Arrange/Observe；不更改已有 PVP 金样。
- 复用 src/test/game/caravanguard/TestCaravanGuardProtocols.java 的包可见 ProtocolFixture、TestCaravanStartAndMatching.StartFixture。不要复制一套通用数据库替身。

步骤：

1. 读取 ProtocolFixture.seed/baseRequest/seedOpponentCar/advanceCarEndTime 和正式 CaravanGuardAction 映射，核对上述基线；记录 Task 前定向状态。
2. 新增下列类。Act 一律经过 doHttpRequest；DAO 只 Arrange/Observe；不要使用 fixture.call/callWrite 代替正式调度。
3. 运行本 Task 命令。预期 2 个新增测试在未改生产时全绿；若统一入口校验暴露夹具不足，只补游戏 ID/token/Player 缓存/清理，不能绕开正式入口。
4. 检查第一个用例直接跨天 ROB 的正式入口日志与冷读；确认预设日期0确实触发服务器日重置，胜利次数从0到1。不把失败计次的旧文档漂移改成生产需求。覆盖矩阵绑定该方法的CARAVAN_PVP及入口字面量。
5. 重跑本 Task 与三条旧金样，交双审：正式 Act、冷读是真读取、旧行为未被测试替身重写。

完整用例（prepare/start/claim 与直接跨天 ROB 均经过正式入口）：

~~~java
package test.game.caravanguard;

import com.alibaba.fastjson.JSONObject;
import com.joyfort.minigame.game.ServerEntrance;
import com.joyfort.minigame.game.caravanguard.model.CaravanCarModel;
import com.joyfort.minigame.game.caravanguard.model.CaravanPlayerModel;
import com.joyfort.minigame.game.caravanguard.model.CaravanSlot;
import com.joyfort.minigame.game.caravanguard.service.CaravanGuardHelper;
import com.joyfort.minigame.game.helper.PlayerHelper;
import org.junit.After;
import org.junit.AfterClass;
import org.junit.Assert;
import org.junit.Before;
import org.junit.BeforeClass;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.springframework.test.context.ContextConfiguration;
import org.springframework.test.context.junit4.SpringJUnit4ClassRunner;

@RunWith(SpringJUnit4ClassRunner.class)
@ContextConfiguration({"classpath:spring/*"})
public class TestCaravanLegacyCharacterization {
    private TestCaravanGuardProtocols.ProtocolFixture f;

    @BeforeClass
    public static void beforeClass() throws Exception {
        TestCaravanGuardProtocols.setUpClass();
    }

    @AfterClass
    public static void afterClass() {
        TestCaravanGuardProtocols.tearDownClass();
    }

    @Before
    public void before() {
        f = new TestCaravanGuardProtocols.ProtocolFixture();
        f.seed();
    }

    @After
    public void after() {
        CaravanGuardHelper.clearProductionForTest();
        CaravanProtocolTestFixture.clearCaravanDaos();
        if (f != null) {
            PlayerHelper.deletePlayer(f.player.getPlayerID());
        }
    }

    private JSONObject act(String op) {
        JSONObject request = f.baseRequest();
        request.put("opType", op);
        request.put("slot_id", 1);
        request.put("team_id", 1);
        return ServerEntrance.getPlayerProcess().doHttpRequest(request);
    }

    @Test
    public void testLegacyStateBypassQueryAndColdReload() {
        JSONObject prepared = act("CARAVAN_PREPARE_CAR");
        Assert.assertEquals(prepared.toJSONString(), 1, prepared.getIntValue("result"));
        String carId = prepared.getString("car_id");
        JSONObject started = act("CARAVAN_START_ESCORT");
        Assert.assertEquals(started.toJSONString(), 1, started.getIntValue("result"));
        CaravanCarModel running = f.carDao.findFresh(carId);
        Assert.assertEquals(CaravanCarModel.STATUS_RUNNING, running.getStatus());
        Assert.assertNotNull(running.getDefenseSnapshot());
        long frozenPower = running.getSnapshotPower();
        CaravanPlayerModel playerCold = f.playerDao.findFresh("p1");
        Assert.assertEquals(1, playerCold.getTodayEscortCount());
        Assert.assertEquals(carId, playerCold.getSlots().get(1).getCarId());
        String opponent = f.seedOpponentCar(carId);
        f.whitelist(opponent);
        CaravanPlayerModel yesterday = f.playerDao.findFresh("p1");
        yesterday.setLastDailyResetDate(0);
        yesterday.setTodayRobCount(4);
        Assert.assertTrue(f.playerDao.save("p1", yesterday));
        JSONObject robRequest = f.baseRequest();
        robRequest.put("opType", "CARAVAN_ROB_OPPONENT");
        robRequest.put("car_id", opponent);
        JSONObject robbed = ServerEntrance.getPlayerProcess().doHttpRequest(robRequest);
        Assert.assertEquals(robbed.toJSONString(), 1, robbed.getIntValue("result"));
        Assert.assertEquals("CARAVAN_PVP cold rob count", 1,
                f.playerDao.findFresh("p1").getTodayRobCount());
        f.advanceCarEndTime();
        JSONObject claimed = act("CARAVAN_CLAIM_REWARD");
        Assert.assertEquals(claimed.toJSONString(), 1, claimed.getIntValue("result"));
        CaravanCarModel settled = f.carDao.findFresh(carId);
        Assert.assertEquals(CaravanCarModel.STATUS_SETTLED, settled.getStatus());
        Assert.assertEquals(frozenPower, settled.getSnapshotPower());
        Assert.assertEquals(CaravanSlot.STATUS_EMPTY,
                f.playerDao.findFresh("p1").getSlots().get(1).getStatus());
    }

    @Test
    public void testGuildPlaceholderUnchanged() {
        JSONObject result = act("CARAVAN_GET_OPPONENTS");
        Assert.assertEquals(result.toJSONString(), 1, result.getIntValue("result"));
        Assert.assertFalse("TARGET_GUILD legacy wire omits null placeholder",
                result.containsKey("guild_train"));
        Assert.assertNull("TARGET_GUILD legacy wire placeholder reads null",
                result.get("guild_train"));
        Assert.assertNotNull(result.getJSONArray("opponents"));
        Assert.assertNotNull(f.playerDao.findFresh("p1"));
    }
}
~~~

~~~powershell
.\gradlew.bat compileJava test --tests test.game.caravanguard.TestCaravanLegacyCharacterization --tests test.game.caravanguard.TestCaravanPvpLegacyCharacterization --tests test.game.caravanguard.TestCaravanGuardProtocols --tests test.game.caravanguard.TestCaravanRefreshAndClaimReset
~~~

## Task 2 — 可部署但关闭新规则的配置与索引生命周期

覆盖 DC-2.1/2.2/2.3/2.8/2.10/2.11/2.12/2.13、DR-3.1/3.4、TW-2.3/2.4/2.6。此切片完成后 enabled=0 仍走旧匹配，所有新代码发车/退池已维护新版索引。

精确文件：
- 新增 src/com/joyfort/minigame/common/vo/xls/XLSCaravanGuardMatch.java、XLSCaravanGuardPowerBucket.java。
- 修改 src/com/joyfort/minigame/game/manager/ExcelData.java、XLSDataManager.java（功能注册/加载/Getter/check及批准的同版本取值；四个旧Getter原文不变）。
- 新增 src/com/joyfort/minigame/common/extend/StrictExcelRecord.java；修改 src/com/joyfort/minigame/common/extend/ExcelX2Bean.java、src/com/joyfort/minigame/game/manager/ExcelInfo.java，仅实现DC-2.11至2.13已批opt-in加载补充。
- 扩展 src/test/game/caravanguard/TestCaravanConfigLoading.java；复用 src/test/game/caravanguard/CaravanProtocolTestFixture.java、TestCaravanGuardProtocols.java的Arrange/Observe支持来源表征，不改金样正文。
- 修改 src/com/joyfort/minigame/param/GameParam.java、RedisKeyEnum.java。
- 修改 src/com/joyfort/minigame/game/caravanguard/service/CaravanBucketPoolHelper.java、CaravanCommandService.java、CaravanRobService.java、CaravanClaimService.java、CaravanGuardDeleteCoordinator.java。
- 新增同 service 目录 CaravanMatchConfig.java（每调用持有 XLS 原引用及指纹的局部上下文，不是长期配置容器）。
- 修改 src/com/joyfort/minigame/game/caravanguard/dao/CaravanPlayerDao.java：本 Task 仅删号候选/witness清理；保存逻辑留 Task4。
- 新增 src/test/game/caravanguard/TestCaravanMatchConfig.java、TestCaravanMatchIndexLifecycle.java。
- 配置写入：D:/project/aircraft/data/server-data/data/haiwai/v2026_1_16/caravan_guard.xlsx；resource/data/default_version/caravan_guard.xlsx；resource/data/default_version/caravan_guard_power_bucket.xlsx。正式同目录 caravan_guard_power_bucket.xlsx 是现有40层只读真源，本轮不改边界。resource/data/default_version/caravan_escort_power_bucket.xlsx 保留旧5层。

新增 API（原有入口保持）：

| 所在类 | 签名/输入输出 |
|---|---|
| XLSDataManager | XLSCaravanGuardMatch getCaravanGuardMatch(String contentVersion)；Map<Integer,XLSCaravanGuardPowerBucket> getCaravanGuardPowerBuckets(String contentVersion) |
| CaravanMatchConfig | static CaravanMatchConfig resolve(XLSDataManager manager,String contentVersion)；getIndexVersion/getRuleVersion/getRule/getBuckets；static int bucketOf(long power,List<XLSCaravanGuardPowerBucket> buckets) |
| CaravanMatchConfig | static List<CaravanMatchConfig> loaded(XLSDataManager manager)：用已有 getVersions()，默认模式用 default_version；每次经resolve捕获同版引用；跳过明确无match的LEGACY_UNAVAILABLE/仅桶预加载目录，不吞已声明配置错误；按iv去重最多2，超限报配置错误，不另维护静态配置Map |
| CaravanBucketPoolHelper | void addCar(CaravanCarModel car,List<CaravanMatchConfig> versions)；void removeCar(CaravanCarModel car,List<CaravanMatchConfig> versions)。参数均已加载，不重复 DAO/玩家读取 |
| IndexStore 扩展 | 新增功能私有 MatchIndexStore 子接口/组合接口，批量 count/sample/add/remove；保留旧 IndexStore 和旧测试构造器，无默认“假成功”写入 |

步骤：

1. 接续9971af5部分实现检查点，不重做已完成代码和配表。Task2已有真实40层Over空long导致exit1的RED证据，见task-2-config-green-progress.log/task-2-report.md；补下方加载用例并先记录针对性失败，不能把既有四项纯VO绿当真实加载已通过。保留旧5层和新40层同时加载断言。
2. 新增两 VO。数组列使用现有 JSONArray 接入规范，解析时检查 Number 为整数且无溢出，不直接 getIntValue 静默截断。实现06全部 checkInitData、同版本 checkDependentData；开关检查必须在业务启用点实际拒绝，不能只记录FATAL。
3. 注册 ExcelData 两 Map：caravan_guard.xlsx sheetIndex=4、caravan_guard_power_bucket.xlsx sheetIndex=0、primaryKey=id；XLSDataManager 同时添加默认容器、loadCaravanXLSData及传 contentVersion Getter。新Getter不走getMap缓存，直接同resolved ExcelData；不回退旧escort/default。按下方3A至3N补齐严格解析、存在性分流、候选发布和同版capture，完成后才做索引生命周期GREEN。
4. 实现指纹与边界方法；固定字段顺序，以 UTF-8 + MessageDigest SHA-256 输出小写hex。iv仅品质IDs和按id排序后的 id/min/max；rv包含 iv 和06列出的全部匹配业务参数，排除 enabled/release_epoch。调整TTL/权重必须仅改变rv。
5. 已完成配表时只验证现存文件和task-2-config-preservation.json，不重复追加页或覆盖。当前controller已按用户授权恢复正式guard与fixture至5页，SHA=0C3197DB966261FA58508DDA8DD1345DC48B366D0B9B7E03F7C1E13C8A8DD3B8；若发现又有外部变化，先报告，不自动覆盖。尚未完成的配表步骤仍按以下方式执行：调用spreadsheets技能，读取完整技能和bundled runtime路径。以 artifact-tool JS 导入正式 caravan_guard.xlsx，追加第5页；将06表中全部列、控制行按现有格式写入。enabled=0、release_epoch空；源品质概率不改。导出到临时文件比较旧4页的单元格值/公式/类型/样式、页序、控制行；若工具重写旧页，使用授权新增sheet的OOXML部件合并，保留原包已有页数据，不直接覆盖接受无关差异。再同步本地fixture；正式40层文件原样复制至新名称fixture，校验40层边界值一致。
6. 注册4个 GameParam/RedisKeyEnum 前缀。添加新版索引 add/remove（最多2iv），旧桶仍按历史bid双写，新桶按冻结sp派生；q不在2..6、非个人车不进新索引。派生索引失败日志不改成功业务结果。
7. 逐一替换 Command 成功发车/失败撤销、Rob 掠满、Claim 运抵与领奖、GET_INFO共用运抵、DeleteCoordinator 已加载车出池。Runtime 增加接收 car 的 overload；旧 int/string 兼容方法仅供旧模式与旧fixture，生产实现接收完整车，禁止新方法内部再 findFresh。
8. 按生命周期矩阵补 TestCaravanMatchIndexLifecycle：正式START入两iv；掠满、惰性运抵、CLAIM、删号出两iv；sp/ds/rev不因索引改变。自己的车/同军团/冷却/DELETING只个人过滤；DELETED才全局清理。断言 refresh 不调删号恢复链。
9. 运行 GREEN 和 Task1 金样；检查新增索引键都来自枚举、共享变更仅为已批ExcelX2Bean/ExcelInfo opt-in补充；MultipleDataManager/GameXLSDataUtil/JSP/通用DAO未改；提交配置旧页差异检查证据和双审。

下列既有测试继续绑定本Task Getter；对VO的临时修改仅限隔离测试并finally恢复，生产不得修改已发布VO。真实重载引用验证见下方补充，不能用该内存变更测试代替：

~~~java
package test.game.caravanguard;

import com.joyfort.minigame.game.manager.XLSDataManager;
import com.joyfort.minigame.common.vo.xls.XLSCaravanGuardMatch;
import com.joyfort.minigame.game.caravanguard.service.CaravanMatchConfig;
import org.junit.Assert;
import org.junit.Test;

public class TestCaravanMatchConfig {
    @Test
    public void testDefaultFixtureAndFingerprints() {
        XLSDataManager.loadCaravanXLSData();
        XLSDataManager manager = new XLSDataManager();
        XLSCaravanGuardMatch rule = manager.getCaravanGuardMatch("default_version");
        Assert.assertNotNull(rule);
        Assert.assertEquals(0, rule.enabled);
        Assert.assertEquals(30, rule.candidate_count);
        Assert.assertEquals(600, rule.candidate_ttl);
        Assert.assertEquals(12, rule.display_count);
        Assert.assertEquals(120, rule.read_budget);
        Assert.assertEquals(40, manager.getCaravanGuardPowerBuckets("default_version").size());
        Assert.assertTrue(rule.checkInitData());
        CaravanMatchConfig c = CaravanMatchConfig.resolve(manager, "default_version");
        String iv = c.getIndexVersion();
        String rv = c.getRuleVersion();
        int previous = rule.refill_interval;
        try {
            rule.refill_interval = previous + 1;
            CaravanMatchConfig changed = CaravanMatchConfig.resolve(manager, "default_version");
            Assert.assertEquals(iv, changed.getIndexVersion());
            Assert.assertNotEquals(rv, changed.getRuleVersion());
        } finally {
            rule.refill_interval = previous;
        }
        int rounds = rule.sample_rounds;
        try {
            rule.sample_rounds = 3;
            Assert.assertFalse(rule.checkInitData());
        } finally {
            rule.sample_rounds = rounds;
        }
    }
}
~~~

边界定位完整关键方法（新 VO 用 public id/power_min/power_max，与旧 VO 风格一致）：

~~~java
public static int bucketOf(long power, List<XLSCaravanGuardPowerBucket> buckets) {
    if (power < 0L || buckets == null || buckets.isEmpty()) {
        throw new IllegalArgumentException("invalid caravan power/buckets");
    }
    for (XLSCaravanGuardPowerBucket bucket : buckets) {
        if (power >= bucket.power_min
                && (bucket.power_max == 0L || power < bucket.power_max)) {
            return bucket.id;
        }
    }
    throw new IllegalArgumentException("caravan power outside validated buckets");
}
~~~

配置参数化反例必须覆盖：缺列/小数/溢出、非法enabled/epoch、数组长度/重复品质/min>max/reserve不足或总和超限、read_budget边界、窗口12/13、轮数2/3、非对称权重、错误阶段、缺品质、65层/洞/重叠/负边界、enabled1且516不为12；正常SSR生成率0不报错。正式激活前不得把默认 GameBaseParam516 从15提前改12；后续运维 enabled1 与516=12一并发布。

~~~powershell
.\gradlew.bat compileJava test --tests test.game.caravanguard.TestCaravanMatchConfig --tests test.game.caravanguard.TestCaravanMatchIndexLifecycle --tests test.game.caravanguard.TestCaravanLegacyCharacterization --tests test.game.caravanguard.TestCaravanStartAndMatching
~~~


### Task2 已批准加载补充：在步骤3后顺序执行

正式06 SHA为9396c9344004e4a8ada1a4887f8f0fd8aad8c369439117a0687670af5bb39df2；本节落实DC-2.11～2.13，不另设计。每小步目标2–5分钟；长测试启动和收集结果分两步。保留其它Task边界，尤其Task4保存/M4逻辑不在这里修改。

精确新增接口（类型导入均显式，无静态import）：

```java
package com.joyfort.minigame.common.extend;

import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;

/** 显式启用原始配置值检查；未标注的旧VO保持原解析。 */
@Retention(RetentionPolicy.RUNTIME)
@Target(ElementType.TYPE)
public @interface StrictExcelRecord {
    /** 规范化后的必需表头，包含业务列和控制列。 */
    String[] requiredColumns();
    /** 允许数据行单元格为空的列；表头仍必须存在。 */
    String[] allowBlankCells() default {};
}
```

| 所在文件 | 接口/完成条件 |
|---|---|
| `src/com/joyfort/minigame/common/extend/ExcelX2Bean.java` | `<T> Map<Integer,T> loadStrictRecords(Class<T> type,String primaryKey,int sheetIndex)`；loadRecords注解分派，严格分支返回完整候选再写目标；同workbook多页解析前清实例headerMap。 |
| `src/com/joyfort/minigame/game/manager/ExcelData.java` | 无ExcelBeanInfo的`Map<Integer,XLSCaravanGuardQuality> caravanMatchQualityMap`及正常getter/setter，仅新同版依赖；禁止添加旧四VO注解。 |
| `src/com/joyfort/minigame/game/manager/ExcelInfo.java` | 私有`initCaravanMatchPresence()`在字段循环前探测；initOneExcelData跳过无match的两新VO；末尾join后check；私有`boolean loadCaravanMatchWorkbook(String excelName)`处理受控单文件候选。 |
| `src/com/joyfort/minigame/game/manager/XLSDataManager.java` | `CaravanMatchConfig resolveCaravanMatchConfig(String contentVersion)`；`static boolean checkCaravanMatchConfig(Map<Integer,XLSCaravanGuardMatch> rules,Map<Integer,XLSCaravanGuardPowerBucket> buckets,Map<Integer,XLSCaravanGuardQuality> qualities,XLSGameBaseParam display516,String version)`，纯校验无外部读取；允许从fromLoaded复用纯校验但禁止形成递归调用。 |
| `src/com/joyfort/minigame/game/caravanguard/service/CaravanMatchConfig.java` | `static CaravanMatchConfig fromLoaded(XLSCaravanGuardMatch rule,Map<Integer,XLSCaravanGuardPowerBucket> buckets,Map<Integer,XLSCaravanGuardQuality> qualities,XLSGameBaseParam display516,String version)`；resolve委托manager短锁捕获，loaded只跳过明确未配置目录。 |

3A. 在`TestCaravanConfigLoading.java`增加真实临时xlsx方法`testStrictOriginalCells`、`testRealFortyBucketsControlRow`；使用现有POI造副本，原fixture只读。首列1.5、缺业务值/列、重复id、int溢出为反例，空CtrlCol/Keyword和Begin为正例。保留已有Over失败日志作为初始RED，不循环运行会退出的旧全启动流程。

3B. 写上面的StrictExcelRecord完整注解。两新VO的requiredColumns按06精确列表声明；match allowBlankCells为CtrlCol/Keyword/release_epoch，power为CtrlCol/Keyword。非业务控制元数据不参与VO业务必填检查。

3C. 在ExcelX2Bean实现严格表头及行控制：规范化#和!、拒重复/缺列；行先认Over后实例化，Begin/空控制列继续；尾空行可结束，中间空行后有业务行拒绝。所有诊断用实例源路径、显式sheet、行列和原值，不读ExcelInfo共享static上下文。

3D. 实现严格数值/数组与主键入Map：XSSF原始十进制和字符串走BigDecimal exact；数学整数1.0允许，非整数/溢出/布尔/错误/公式拒绝；数组只接受完整JSON，元素用现有精确整数方法；正int主键先拒重复，后入Map；checkInitData=false抛异常。旧getCellFormatValue/setValue不改；strict分支不System.exit。

3E. 补真实40层、合法大于int的long、文本Long.MAX_VALUE/溢出、控制行及旧5层断言，运行第一条定向命令。失败只修严格分支，不改Over或正式战力边界。

3F. 在ExcelData增加无注解的caravanMatchQualityMap。核对四旧Getter和旧四VO注解状态：Getter原文不改且不新增注解。匹配加载从同workbook sheet1用旧Quality VO解析至该同版唯一容器；不复制已注册Map，不影响旧fallback。

3G. 在ExcelInfo初始化前探测match页。无文件或无sheet4为LEGACY_UNAVAILABLE，即使power文件存在也跳过两新VO，避免sheet4越界；存在但坏页不得当不存在。串行所有字段结束/并行join后才完整依赖检查；default无三文件可正常继续原加载。增加`testStartupPresenceAndLoadOrdering`覆盖不同字段顺序及串/并行。

3H. 在XLSDataManager默认loader先收集本次rule/bucket/quality/可用516候选，完整检查后再发布；首次不得读尚未加载的兄弟静态容器。无match首次跳过新表检查，重复加载不能把已有效规则隐式删除。new Map换只读引用，不clear调用者已持有的旧new-map；默认旧四页任何写入都在新校验之后。

3I. 实现ExcelInfo单文件候选热更：同一打开workbook内rule+quality读完校验再setter；power若无rule可显式独立预加载，但不可启用/不造rule；已有rule时校验同版完整依赖。新非法返回false且进程不退出；原旧页自身失败政策不扩大。多版本不新增旧四页setter。用同版ExcelData monitor串行热更；若锁外解析，发布前锁内重验当前依赖。

3J. 实现新Getter/resolve的同版引用捕获：明确目录名getExcelInfo、客户端版本getExcelData既有选版，直接取新字段、专用品质和516；不经过旧Map/系统参数二级cache。捕获锁内无文件/Redis/Mongo I/O；fromLoaded纯检查/指纹；loaded跳过明确无rule，不吞声明非法。参数接口变更同步更新当前Task2调用和测试，所有业务数值保持。

3K. 补`testInvalidReloadKeepsWorkbook`和`testValidReloadReplacesNewReferences`：正式loadFileByVersion，先预热旧cache，再非法原值/依赖热更，断言新Map identity/内容/iv/rv不变；默认旧四页也不改。合法TTL热更新rv同iv、旧context不变；边界变更新iv。不得仅new VO测试。

3L. 补`testResolvedVersionIsolation`、`testConcurrentReloadAndCapture`：两个真实目录、无三文件default、缺match且power独立存在、match存在但缺power/非法、不同版本隔离、latch控制同版发布/capture；依赖516实际容器值与预热二级cache故意不同，必须读取实际同版值。

3M. 补`testLegacyParserCharacterization`、`testLegacySourceSelectionByOfficialProtocol`：default和版本文件故意不同概率/奖励/时长；enabled=0及cache预热前后旧四Getter选择原来源。复用现有协议fixture的Arrange/Observe，正式PREPARE_CAR/REFRESH_QUALITY/START_ESCORT作Act，读Mongo新对象核对品质/费用/计数及奖励配置选择；不能把解析测试标CHARACTERIZATION代替正式冷读。

3N. 执行第二条定向命令和原Task2回归命令，收集编译、JUnit数量、原/新配置引用与加载日志；检查已批源码白名单、旧四Getter无diff、无旧四表注解、无全局cache/解析重写。交controller同步05元数据和04实际digest，再按原Task要求独立双审；不得把审查通过当实现完成。

新增TC与上述方法一一绑定：RAW、CONTROL、HOT-REJECT、HOT-ACCEPT、VERSIONS、CONCURRENT、STARTUP-STATES、LEGACY-PARSING、LEGACY-SOURCE。完整ID为正式06 TW-2.6表中的TC-CARAVAN-CONFIG-*与TC-EXCEL-LEGACY-PARSING；后续05由QA/controller追加与SyncCoverage，本任务不手写coverage JSON。

```powershell
.\gradlew.bat compileJava compileTestJava test --tests test.game.caravanguard.TestCaravanConfigLoading.testStrictOriginalCells --tests test.game.caravanguard.TestCaravanConfigLoading.testRealFortyBucketsControlRow
.\gradlew.bat compileJava compileTestJava test --tests test.game.caravanguard.TestCaravanConfigLoading --tests test.game.caravanguard.TestCaravanMatchConfig --tests test.game.caravanguard.TestCaravanMatchIndexLifecycle
.\gradlew.bat test --tests test.game.caravanguard.TestCaravanLegacyCharacterization --tests test.game.caravanguard.TestCaravanPvpLegacyCharacterization --tests test.game.caravanguard.TestCaravanGuardProtocols --tests test.game.caravanguard.TestCaravanRefreshAndClaimReset --tests test.game.caravanguard.TestCaravanStartAndMatching
```

此处只规定应运行的命令，不声称已执行或已绿。TestCaravanConfigLoading既有BeforeClass会加载默认fixture，因此第一条只应在3B～3D严格分支完成后执行；之前RED使用已保存真实失败和独立原值用例编译/断言证据，不让反复System.exit吞掉其它测试。若必须额外隔离测试入口，只改测试夹具，不为测试篡改生产加载策略。

## Task 3 — 有界后台恢复与可识别正式发布轮次

覆盖 DC-2.9、DR-3.1/3.2、TW-2.3。已批06规范化SHA-256=10d10fc9d8552668ba6a52a320fcccc38e964d04c0610ab8bd07bac1fd619f6e（含dn巡检补充）。交付启动即恢复、运维可 prepare/status、旧规则仍开启的独立切片；本 Task 不打开 enabled。

文件：
- 新增 src/com/joyfort/minigame/game/caravanguard/service/CaravanMatchIndexRebuildTask.java。
- 修改 src/com/joyfort/minigame/game/caravanguard/dao/CaravanCarDao.java。
- 修改 config/spring/applicationContext-service.xml：仅新增本功能 eager bean，depends-on=xLSDataManager/scheduleManager；DAO经构造器或注入，不依赖首次请求。
- 修改 WebRoot/air/air_server_manager.jsp：两个受现有服务器端 IP 检查保护的 POST 动作。
- 新增 src/test/game/caravanguard/TestCaravanMatchIndexRebuild.java、TestCaravanMatchRelease.java。

新增 API：

| 类 | 签名及边界 |
|---|---|
| CaravanCarDao | List<CaravanCarModel> findRunningForMatch(int beginSecond,int cursorEnd,String cursorId,int limit)：只允许1..200；返回投影车，不向请求车缓存回填 |
| CaravanMatchIndexRebuildTask | void start()；void tick()；JSONObject prepareRelease(String md,String iv)；JSONObject getReleaseStatus(String md,String iv) |
| 同类 | static boolean isReleaseReady(String epoch,String generation,String readyGeneration,String state)：纯资格判断 |
| 同类 | 包可见/测试注入构造器(CaravanCarDao,CaravanBucketPoolHelper,ScheduleManager,XLSDataManager)；时钟经既有 IndexStore.nowSeconds 注入；生产用DateUtil |
| 同类 Lua | ADMIT_SCRIPT、START_PATROL_SCRIPT、COMMIT_SCRIPT 常量仅功能内部；测试通过同包测试或反射读取实际脚本，禁止测试另抄一份算法 |

步骤：

1. 新增 TestCaravanMatchRelease 资格测试（下方完整用例），先 RED；新增 DAO 查询测试捕获 Query，断言 et>bs、(et,_id)游标、limit、投影和3000ms。
2. 增加 Mongo 索引 {tt:1,ss:1,et:1,_id:1} 与下面分页方法。确认项目锁定 Spring Data Query.maxTimeMsec 可用；若依赖暴露的是 Meta，则只在本功能Query调用等价API，不改公共Mongo接口。
3. 实现进度读取和每大服单一 nx 准入 Lua；所有版本共享同一个md锁/nx，不使用每iv节流。每次加锁唯一token、租约5000ms；failed query同样消耗本秒准入。锁后重读共享进度，不用节点缓存推断完成；已有合法进度仅缺dn时，BUILDING解释0、READY解释1，正常提交或巡检开始自然补入。
4. 实现一页读取、墓碑批量过滤、按sp映射最多2iv、400 ZADD上限；非空页按原始末行推进游标（即使全页被过滤），空页沿用进入本页前游标。调用原子COMMIT Lua核对token和gn后提交所有本页ZADD及hb/ce/ci/dn；hb取提交阶段now，dn=done且done仅由原始页不足200决定；恰好200须再读一页。超过锁租期或新prepare替换gn时旧批丢弃，不覆盖新游标。
5. 实现初次/Redis丢失/巡检状态：enabled0自动预建不写rg；enabled1缺进度按配置epoch恢复；新建进度初始化dn=0/hb=0。dn=0按nx至少1秒续页，不检查300秒；dn=1且READY仅在now-hb>=300时调用下面START_PATROL_SCRIPT，原子重置bs/ce/ci/dn=0，保留hb/gn/rg/st及nx。巡检页formal固定0；开始/失败不刷新hb，失败不标完成，开始成功后首查询失败仍续本轮bs，不重新开始。单节点重启续已有dn及游标，不改gn/rg；旧READY仅缺dn按1等hb满300秒再全轮巡检，不支持不认识dn的重建worker混写。每tick仅清理一个已知索引键至多100个到期ID，无KEYS。
6. 新增eager bean与start调度：ScheduleManager.schedule(this::tick,1)，每次finally调度下一tick，单节点防重复注册；异常仍继续。默认延迟确保XLS/DAO就绪，启动无需用户请求。
7. 增加prepareRelease与status。prepare仅目标enabled0、已加载iv且md=p；锁内UUID去连字符、清rg、写gn/BUILDING/bs、空游标、dn=0/hb=0，保留md.nx；返回epoch。JSP复用IPCheckHelper.isPublicIPIllegal(request)，服务器校验POST/参数，既有访问保护不变；不提供公网新业务API。
8. 补完整恢复矩阵：200/201车、相同et分页、过期RUNNING历史、并发发车、旧worker token/gn失效、两个iv每秒总1页、查询超时、Redis写失败/全丢、预建READY不可启用、同iv正式强制重建、重启不重置gn、正式READY仍在而部分ZSet缺失允许少显示、资格丢失30401。追加共享进度的双实例测试：正式末页后299秒不查/300秒开始；巡检非末页下一秒续页；末页/200行后空页原始游标保留；全过滤页仍续页；巡检开始及失败hb不变、dn不误标1；巡检中与等待期重启；BUILDING/READY缺dn；同iv竞争只开始一次且共享nx；同gn旧token及新prepare旧gn拒绝。全过程断言巡检st/gn/rg不变、formal=0不补rg、请求资格不读dn。
9. 真实Mongo用explain观察大量过期RUNNING数据：索引命中、无阻塞SORT、keys/docs examined，记录而不声称limit200等于仅扫描200条。无真实Mongo时该项记尚未验证并交QA，不能以fake替代性能结论。
10. GREEN、Task1回归、双审。提交prepare→status→启用/撤回操作说明与精确epoch校验，实际环境保持enabled0。

分页核心代码：

~~~java
public List<CaravanCarModel> findRunningForMatch(int beginSecond, int cursorEnd,
        String cursorId, int limit) {
    if (limit < 1 || limit > 200 || beginSecond < 0) {
        throw new IllegalArgumentException("invalid match rebuild page");
    }
    Criteria base = Criteria.where("tt").is(CaravanCarModel.TARGET_PERSONAL)
            .and("ss").is(CaravanCarModel.STATUS_RUNNING).and("et").gt(beginSecond);
    Criteria criteria = base;
    if (cursorId != null && !cursorId.isEmpty()) {
        Criteria next = new Criteria().orOperator(Criteria.where("et").gt(cursorEnd),
                new Criteria().andOperator(Criteria.where("et").is(cursorEnd),
                        Criteria.where("_id").gt(cursorId)));
        criteria = new Criteria().andOperator(base, next);
    }
    Query query = new Query(criteria)
            .with(new Sort(Sort.Direction.ASC, "et", "_id")).limit(limit);
    query.maxTimeMsec(3000L);
    for (String field : java.util.Arrays.asList("_id", "ow", "tt", "ss", "et", "rc", "sp", "q")) {
        query.fields().include(field);
    }
    return mongoOperations.find(query, CaravanCarModel.class, COLLECTION);
}
~~~

ADMIT_SCRIPT 完整内容：KEYS[1]=md锁，KEYS[2]=md进度；ARGV=token,now。锁获取仍使用 RedisUtils.tryGetDistributedLock/releaseDistributedLock，不另造锁设施。

~~~lua
if redis.call('GET',KEYS[1]) ~= ARGV[1] then return 0 end
local now=tonumber(ARGV[2])
local nx=tonumber(redis.call('HGET',KEYS[2],'nx') or '0')
if now < nx then return 0 end
redis.call('HSET',KEYS[2],'nx',now+1)
return 1
~~~

START_PATROL_SCRIPT 完整内容：KEYS[1]=md锁，KEYS[2]=本iv进度；ARGV=token,gn,now。仅对锁后重读的READY进度启动巡检；不新增查询名额，不更新hb或发布资格。ce=0、ci为空串表示空联合游标。脚本成功后同tick查询仍须经过md级ADMIT；若查询失败，下一tick续该扫描。

~~~lua
if redis.call('GET',KEYS[1]) ~= ARGV[1] then return 0 end
if redis.call('HGET',KEYS[2],'gn') ~= ARGV[2] then return 0 end
if redis.call('HGET',KEYS[2],'st') ~= 'READY' then return 0 end
local dn=redis.call('HGET',KEYS[2],'dn')
if not dn then dn='1' end
if dn ~= '1' then return 0 end
local hb=tonumber(redis.call('HGET',KEYS[2],'hb'))
local now=tonumber(ARGV[3])
if not hb or not now or now-hb < 300 then return 0 end
redis.call('HMSET',KEYS[2],'bs',ARGV[3],'ce','0','ci','','dn','0')
return 1
~~~

COMMIT_SCRIPT 完整内容：KEYS[1]=md锁，KEYS[2]=本iv进度，后续KEYS为本页有界索引键；ARGV依次token/gn/now/ce/ci/done/formal/n及n组(keyIndex,score,carId)。formal仅正式发布或enabled1丢失恢复为1；巡检为0且不得改正式资格；投影原始页不足200才done=1（正好200必须多读一页）。now在提交阶段经IndexStore.nowSeconds/DateUtil获取；非空页ce/ci取原始末行，空页沿用前游标；成功提交同时写dn=done。

~~~lua
if redis.call('GET',KEYS[1]) ~= ARGV[1] then return 0 end
if redis.call('HGET',KEYS[2],'gn') ~= ARGV[2] then return 0 end
local n=tonumber(ARGV[8])
if not n or n < 0 or n > 400 then return redis.error_reply('bad page') end
for i=0,n-1 do
  local a=9+i*3
  local k=tonumber(ARGV[a])
  if not k or k < 3 or k > #KEYS then return redis.error_reply('bad key') end
end
for i=0,n-1 do
  local a=9+i*3
  redis.call('ZADD',KEYS[tonumber(ARGV[a])],ARGV[a+1],ARGV[a+2])
end
redis.call('HMSET',KEYS[2],'hb',ARGV[3],'ce',ARGV[4],'ci',ARGV[5],'dn',ARGV[6])
if ARGV[6]=='1' then
  redis.call('HSET',KEYS[2],'st','READY')
  if ARGV[7]=='1' then redis.call('HSET',KEYS[2],'rg',ARGV[2]) end
end
return 1
~~~

在Java组装前验证全部score和keyIndex、页长度；禁止Lua已写一半才遇类型错误。索引键只来自枚举+配置，须在prepare/tick发现WRONGTYPE时失败告警，不推进游标。两版索引原子写入只在同一Redis大服空间执行。

资格判断及测试（新增public静态方法，供请求和测试复用）：

~~~java
public static boolean isReleaseReady(String epoch, String generation,
        String readyGeneration, String state) {
    return epoch != null && epoch.matches("[0-9a-f]{32}")
            && epoch.equals(generation) && epoch.equals(readyGeneration)
            && "READY".equals(state);
}
~~~

~~~java
package test.game.caravanguard;

import com.joyfort.minigame.game.caravanguard.service.CaravanMatchIndexRebuildTask;
import org.junit.Assert;
import org.junit.Test;

public class TestCaravanMatchRelease {
    @Test
    public void testPrebuildAndLostQualificationCannotActivate() {
        String epoch = "0123456789abcdef0123456789abcdef";
        Assert.assertFalse(CaravanMatchIndexRebuildTask.isReleaseReady(epoch, epoch, "", "READY"));
        Assert.assertFalse(CaravanMatchIndexRebuildTask.isReleaseReady(epoch, epoch, epoch, "BUILDING"));
        Assert.assertFalse(CaravanMatchIndexRebuildTask.isReleaseReady(epoch, null, null, null));
        Assert.assertTrue(CaravanMatchIndexRebuildTask.isReleaseReady(epoch, epoch, epoch, "READY"));
        Assert.assertFalse(CaravanMatchIndexRebuildTask.isReleaseReady(
                "1123456789abcdef0123456789abcdef", epoch, epoch, "READY"));
    }
}
~~~

~~~powershell
.\gradlew.bat compileJava test --tests test.game.caravanguard.TestCaravanMatchIndexRebuild --tests test.game.caravanguard.TestCaravanMatchRelease --tests test.game.caravanguard.TestCaravanLegacyCharacterization
~~~

## Task 4 — 保存结果可重试且不误回滚既有发车

覆盖 DC-2.6 保存分支及已批时间元数据合同、DC-2.10边界、DR-3.3、TW-2.2/2.5。当前06规范化SHA-256=d0a132ca31ea820ac5de2eba95cee7de96dec789293c3672c09b2062e16eaf4b。继续本Task既有实现与RED证据，不重启设计；独立交付本功能DAO和Model两个现有访问器修正，不修改公共基类，不改业务奖励补偿。

文件：
- 修改 src/com/joyfort/minigame/game/caravanguard/dao/CaravanPlayerDao.java。
- 修改 src/com/joyfort/minigame/game/caravanguard/model/CaravanPlayerModel.java：仅getLastToDB/setLastToDB的JSONField注解及必要说明，仍委托super唯一字段；不改nullObject或其它业务字段。
- 继续 src/test/game/caravanguard/TestCaravanPlayerDaoSaveSemantics.java；新增 src/test/game/caravanguard/TestCaravanPlayerTimestampPersistence.java，承载实际JSON/Redis/Mongo映射及真实Mapper冷读验证（与Fake故障编排分开）。
- 扩展 Task1 TestCaravanLegacyCharacterization.java 一个正式START_ESCORT故障用例；只注入DAO失败，不改生产发车状态机。

步骤：

1. 保留task-4-red/start-red/green及真实Redis序列化复现证据。现DAO三参实现已在工作区；上一轮53例50通过、3失败是未开放JSON访问器的已知阶段结果，不重新覆盖为旧代码。先新增下面“时间元数据验证步骤”的JSON/Redis断言运行RED，实际失败应为时间丢失，不以编译失败代替逻辑证据。
2. 核对并保留CaravanPlayerDao三参override下方已实现策略、继承两参方法及强制save；只按下方Model代码开放两个现有访问器JSON读写。Redis/Mongo均用lastToDB；已批准AUDIT-EXEMPT仅豁免这一个继承框架元数据长键，不允许ltdb、影子字段/Map或修改公共类。
3. 增加Mongo抛异常、首次Redis抛异常、元数据Redis抛异常用例；业务失败false，最后元数据失败true。断言首次失败不写Mongo、Mongo失败后内存及已写Redis时间0、两参下次重试。
4. 在正式协议夹具内用同mongo构造FailureDao，重建CommandService并替换注入helper（签名见下）；成功PREPARE后才arm第二次Redis失败。正式START_ESCORT返回成功，carDao.findFresh为RUNNING，槽绑定、计次+1，Redis模型与findFresh一致；后续两参保存不重复计次。
5. 按下方步骤完成实际JSON、真实Redis跨请求、120秒边界、实际MappingMongoConverter与真实Mapper验证后GREEN；重跑Task1全量表征，双审特别检查时间跨请求不丢、末次元数据失败不会触发Command的false→PREP回退。真实Mapper环境不可用须立即报controller环境阻塞，不能改用Fake并标记该项通过。

### 已批准Model最小改动与时间元数据验证步骤

Model两个方法替换如下，其余属性与方法不动；不加Mongo @Field，不新声明lastToDB或同义字段：

~~~java
@Override
@JSONField(name = "lastToDB", serialize = true, deserialize = true)
public int getLastToDB() {
    return super.getLastToDB();
}

@Override
@JSONField(name = "lastToDB", serialize = true, deserialize = true)
public void setLastToDB(int lastToDB) {
    super.setLastToDB(lastToDB);
}
~~~

以下为同一Task内2–5分钟验证小步；必须分别保留真实序列化/映射与存储故障编排证据：

1. 在TestCaravanPlayerTimestampPersistence增加testActualJsonRoundTripAndLegacyMissingTimestamp。使用生产ObjectUtils.toJSONString(model)和JSONObject.parseObject(text, CaravanPlayerModel.class)，初始时间使用DateUtil秒且非0；断言lastToDB同值、JSON有且仅有该时间键而无ltdb，业务tec/toc/ogt等原值不变。删去JSON中的lastToDB模拟旧缓存后反序列化为0。先在现Model禁读写注解下跑RED，再改两个访问器跑GREEN；禁止反序列化后手工setLastToDB、定制JSON serializer或保存原对象引用“修复”快照。
2. 增加testActualMongoConverterRoundTripAndLegacyMissingTimestamp。使用项目实际MongoMappingContext及MappingMongoConverter，写入真正CaravanPlayerModelEntry而非自定义子类；检查嵌套model.lastToDB是唯一时间键，无ltdb、无根级打平；再converter.read回同值。去掉物理文档model.lastToDB后read默认0。DbRefResolver可用不允许调用的代理（该模型不含DBRef），不依赖Mongo网络；参考隔离证据task4-timestamp-draft/TimestampMappingProbe.java的实际库构造，但正式测试须改用真实CaravanPlayerModel，不能把候选子类当生产通过证据。
3. 增加testRealRedisReloadPreservesTimestampAndThrottlesMongo。复用测试Redis环境与现DAO真正savePlayerModel2Redis/getPlayerModel路径，使用唯一测试playerId；仅覆写Mongo保存入口做调用计数及实际转换器独立快照，不覆写Redis路径。完成一次必要保存后丢弃原引用，通过getPlayerModel多次加载不同实例，每次断言时间非0且相同，再两参保存；窗口内Mongo计数不增加。记录实际Redis JSON中lastToDB；finally仅清该测试playerId的缓存键，不清共享索引/进度。此项证明真实Redis跨请求节流，明确Mongo仍是观测替身，不替代下一项真实Mapper。
4. 增加testInheritedThrottleAt119120121Seconds与testLegacyMissingTimestampRetriesOnce。针对119/120/121秒差分别准备模型并通过真实Redis保存、重新读取后调用继承两参保存；119与120不写Mongo，121写一次；旧JSON去字段后直接加载为0，首次两参保存写Mongo，成功再冷读时间非0且下次不写Mongo。测试安排时间必须稳定：若没有既有时间控制钩子，记录调用前后DateUtil秒且仅在同秒样本断言，跨秒样本用新的唯一测试pid重试并有有限上限，不能让不稳定样本假红/假绿，也不为测试改生产时间框架。
5. 增加testActualMapperSaveAndFindFresh。通过实际Spring Mongo配置提供CaravanPlayerMapper（确认不是Fake代理），用唯一测试playerId由CaravanPlayerDao必要保存，丢弃对象后findFresh重读；断言业务字段与成功lastToDB非0，同Entry真实映射一致，清该测试Redis键后getPlayerModel冷读回填仍保留时间。记录连接目标为测试环境及Mapper证据；只清本用例创建的数据。实际Mapper环境缺失或连接失败报controller，不把MappingMongoConverter或Fake findFresh作为真实存储已验证。
6. 扩展原DAO故障测试保留首次Redisfalse/异常阻止Mongo、Mongofalse/异常后内存及Redis0可重试、末次元数据false/异常仍true且可重试。重试必须至少一例使用从真实Redis重新取出的对象，不能仅复用内存；Mongo重试成功后再读Redis时间非0，且业务计数不重复增加。Probe/Fake的FastJSON快照只用于调用编排断言，测试不得手工补timestamp。
7. 保留正式START用例已有真实Redis+Fake业务夹具的证据定位：协议成功、RUNNING、槽绑定、todayEscortCount只+1、无失败删除/回滚、再次两参保存不重复计次；实际Mongo时间由前两项转换器/真实Mapper另证。增加GET_INFO/GET_OPPONENTS/START响应字段检查，不得新增lastToDB/ltdb。既有Task1金样正文不改，只扩展Task4自己的故障和元数据断言。
8. 运行本节末尾定向命令，保存编译exitCode、每类结果与真实存储验证日志；双审通过后交controller SyncCoverage。此前53例/3失败不算GREEN，不能仅删除失败断言完成任务。

混跑约束：旧节点仍可能按旧注解丢Redis时间，新节点读0只会保守重试；不能承诺旧节点仍写时已完整节流。沿用DR-3.1全量部署后启新模式，不增加存储迁移、业务计次或客户端字段。

完整关键override：

~~~java
@Override
public boolean savePlayerModel(String playerId, CaravanPlayerModel model, boolean updateDB) {
    if (playerId == null || model == null) {
        return false;
    }
    if (!updateDB) {
        try {
            return savePlayerModel2Redis(playerId, model);
        } catch (RuntimeException ex) {
            log.error("caravan player redis save failed, pid:{}", playerId, ex);
            return false;
        }
    }
    model.setLastToDB(0);
    try {
        if (!savePlayerModel2Redis(playerId, model)) {
            return false;
        }
        model.setLastToDB(DateUtil.getSecond());
        if (!savePlayerModel2Mongo(playerId, model)) {
            model.setLastToDB(0);
            return false;
        }
    } catch (RuntimeException ex) {
        model.setLastToDB(0);
        log.error("caravan player required save failed, pid:{}", playerId, ex);
        return false;
    }
    boolean metadataSaved = false;
    try {
        metadataSaved = savePlayerModel2Redis(playerId, model);
    } catch (RuntimeException ex) {
        log.warn("caravan lastToDB cache refresh failed, pid:{}", playerId, ex);
    }
    if (!metadataSaved) {
        model.setLastToDB(0);
        log.warn("caravan lastToDB remains retryable, pid:{}", playerId);
    }
    return true;
}
~~~

可直接运行的保存分支测试（JSON序列化复制表示真正快照，不能把同一model引用当Redis保存）：

~~~java
package test.game.caravanguard;

import com.alibaba.fastjson.JSON;
import com.joyfort.minigame.game.caravanguard.dao.CaravanPlayerDao;
import com.joyfort.minigame.game.caravanguard.model.CaravanPlayerModel;
import com.joyfort.minigame.utils.DateUtil;
import org.junit.Assert;
import org.junit.Test;

public class TestCaravanPlayerDaoSaveSemantics {
    static class ProbeDao extends CaravanPlayerDao {
        int redisCalls;
        int mongoCalls;
        int failRedisAt;
        boolean failMongo;
        CaravanPlayerModel redis;
        CaravanPlayerModel mongo;

        @Override
        public boolean savePlayerModel2Redis(String pid, CaravanPlayerModel value) {
            redisCalls++;
            if (redisCalls == failRedisAt) {
                return false;
            }
            redis = JSON.parseObject(JSON.toJSONString(value), CaravanPlayerModel.class);
            return true;
        }

        @Override
        public boolean savePlayerModel2Mongo(String pid, CaravanPlayerModel value) {
            mongoCalls++;
            if (failMongo) {
                return false;
            }
            mongo = JSON.parseObject(JSON.toJSONString(value), CaravanPlayerModel.class);
            return true;
        }
    }

    @Test
    public void testRequiredRedisFailureStopsMongo() {
        ProbeDao dao = new ProbeDao();
        dao.failRedisAt = 1;
        Assert.assertFalse(dao.savePlayerModel("p1", new CaravanPlayerModel("p1"), true));
        Assert.assertEquals(0, dao.mongoCalls);
    }

    @Test
    public void testMongoFailureRetriesThroughInheritedTwoArguments() {
        ProbeDao dao = new ProbeDao();
        CaravanPlayerModel model = new CaravanPlayerModel("p1");
        dao.failMongo = true;
        Assert.assertFalse(dao.savePlayerModel("p1", model));
        Assert.assertEquals(0, model.getLastToDB());
        Assert.assertEquals(0, dao.redis.getLastToDB());
        dao.failMongo = false;
        Assert.assertTrue(dao.savePlayerModel("p1", model));
        Assert.assertEquals(2, dao.mongoCalls);
    }

    @Test
    public void testMetadataOnlyFailureIsBusinessSuccess() {
        ProbeDao dao = new ProbeDao();
        dao.failRedisAt = 2;
        CaravanPlayerModel model = new CaravanPlayerModel("p1");
        model.setTodayEscortCount(1);
        Assert.assertTrue(dao.savePlayerModel("p1", model, true));
        Assert.assertEquals(1, dao.redis.getTodayEscortCount());
        Assert.assertEquals(1, dao.mongo.getTodayEscortCount());
        Assert.assertEquals(0, model.getLastToDB());
        Assert.assertEquals(0, dao.redis.getLastToDB());
        Assert.assertTrue(dao.mongo.getLastToDB() > 0);
        Assert.assertTrue(dao.savePlayerModel("p1", model));
        Assert.assertEquals(1, dao.mongo.getTodayEscortCount());
    }

    @Test
    public void testFreshTimestampUsesRedisOnly() {
        ProbeDao dao = new ProbeDao();
        CaravanPlayerModel model = new CaravanPlayerModel("p1");
        model.setLastToDB(DateUtil.getSecond());
        Assert.assertTrue(dao.savePlayerModel("p1", model));
        Assert.assertEquals(1, dao.redisCalls);
        Assert.assertEquals(0, dao.mongoCalls);
    }
}
~~~

正式START故障注入使用现有完整构造器，不改final夹具字段：

~~~java
CaravanCommandService command = new CaravanCommandService(failingDao, f.carDao, f,
        f.snapshotFactory, f.bucketHelper);
CaravanGuardHelper replacement = new CaravanGuardHelper(command, f.claimService,
        f.robService, f.battleLogService, f.bucketHelper,
        new TestCaravanGuardProtocols.StubCaravanPvpAdapter(),
        failingDao, f.carDao, f.battleLogDao);
CaravanGuardHelper.setProductionForTest(replacement);
~~~

正式故障测试完整方法，加入 Task1 类（用全称类型避免缺少import）；准备完成后才安装故障DAO，第二次写正是本次发车元数据回写：

~~~java
@Test
public void testStartMetadataFailureKeepsRunningAndColdCounts() {
    JSONObject prepared = act("CARAVAN_PREPARE_CAR");
    Assert.assertEquals(prepared.toJSONString(), 1, prepared.getIntValue("result"));
    final String carId = prepared.getString("car_id");
    final int[] calls = {0};
    com.joyfort.minigame.game.caravanguard.dao.CaravanPlayerDao failingDao =
            new com.joyfort.minigame.game.caravanguard.dao.CaravanPlayerDao() {
        @Override
        public boolean savePlayerModel2Redis(String pid, CaravanPlayerModel model) {
            calls[0]++;
            if (calls[0] == 2) { return false; }
            return super.savePlayerModel2Redis(pid, model);
        }
    };
    int before = failingDao.findFresh("p1").getTodayEscortCount();
    com.joyfort.minigame.game.caravanguard.service.CaravanCommandService command =
            new com.joyfort.minigame.game.caravanguard.service.CaravanCommandService(
                    failingDao, f.carDao, f, f.snapshotFactory, f.bucketHelper);
    CaravanGuardHelper replacement = new CaravanGuardHelper(command, f.claimService,
            f.robService, f.battleLogService, f.bucketHelper,
            new TestCaravanGuardProtocols.StubCaravanPvpAdapter(),
            failingDao, f.carDao, f.battleLogDao);
    CaravanGuardHelper.setProductionForTest(replacement);
    JSONObject started = act("CARAVAN_START_ESCORT");
    Assert.assertEquals(started.toJSONString(), 1, started.getIntValue("result"));
    Assert.assertEquals(CaravanCarModel.STATUS_RUNNING, f.carDao.findFresh(carId).getStatus());
    CaravanPlayerModel redis = failingDao.getPlayerModel("p1");
    CaravanPlayerModel mongo = failingDao.findFresh("p1");
    Assert.assertEquals(before + 1, redis.getTodayEscortCount());
    Assert.assertEquals(before + 1, mongo.getTodayEscortCount());
    Assert.assertEquals(carId, redis.getSlots().get(1).getCarId());
    Assert.assertEquals(carId, mongo.getSlots().get(1).getCarId());
    Assert.assertEquals(0, redis.getLastToDB());
    Assert.assertTrue(failingDao.savePlayerModel("p1", redis));
    Assert.assertEquals(before + 1, failingDao.findFresh("p1").getTodayEscortCount());
}
~~~

另断言fixture索引/车删除计数未进入发车失败回滚。该正式协议用例通过现有DAO的真实Redis和FakeCaravanPlayerMapper/MongoEntry冷读，只证明业务回滚与夹具快照；实际Mongo映射和真实存储时间分别由上述转换器与真实Mapper用例证明，不将Fake冷读标成真实Mongo。

~~~powershell
.\gradlew.bat compileJava test --tests test.game.caravanguard.TestCaravanPlayerDaoSaveSemantics --tests test.game.caravanguard.TestCaravanPlayerTimestampPersistence --tests test.game.caravanguard.TestCaravanLegacyCharacterization --tests test.game.caravanguard.TestCaravanGuardProtocols
~~~

## Task 5 — 有界匹配、固定寿命候选与最终展示授权集成

覆盖 DC-2.3–2.7/2.10、DR-3.2/3.3、TW-2.1–2.5；依赖前4Task全部完成。

协议兼容沿用 Task1 的 PRE_EXISTING_LEGACY_SERIALIZATION：Helper/Action 保持 guild_train=null，正式 wire 继续省略该 null 键；不得为新匹配强行补键或改变公共 Fastjson 序列化。

文件：
- 新增 src/com/joyfort/minigame/game/caravanguard/model/CaravanMatchCandidate.java、CaravanMatchWitness.java。
- 新增 src/com/joyfort/minigame/game/caravanguard/service/CaravanMatchPolicy.java（纯算法）、CaravanMatchService.java（候选/索引/批量对象/过滤的单请求编排）。
- 修改同 service 目录 CaravanBucketPoolHelper.java、CaravanGuardHelper.java、CaravanRobService.java。
- 修改 src/com/joyfort/minigame/game/caravanguard/dao/CaravanCarDao.java：新增严格批量读取入口，复用现有Redis/Mongo批量路径；查询异常与确证missing区分。
- 新增 src/test/game/caravanguard/TestCaravanMatchQualitySampling.java、TestCaravanMatchCandidateCache.java、TestCaravanMatchWitnessProtocols.java、TestCaravanMatchRuntimePerformance.java。
- 复用/按需扩展 TestCaravanMatchIndexLifecycle、TestCaravanPlayerDaoSaveSemantics 的故障夹具，不更改Task1金样断言。

本 Task 新增接口：

| 所在类 | 输入/输出 |
|---|---|
| CaravanMatchService | MatchResult refresh(Player player,CaravanPlayerModel model,CaravanMatchConfig config,int now)：MatchResult含最终候选、已加载车Map和选出的展示车List；不在内部再次取player/model；必要依赖异常抛功能私有MatchException(code,stage,cause) |
| CaravanMatchService | 构造器注入CaravanCarDao、BucketPoolHelper、MatchStore、Random；生产使用真实适配器，测试使用计数fake |
| MatchStore（功能私有） | CaravanMatchCandidate readCandidate(String pid)；boolean writeCandidate(String pid,CaravanMatchCandidate candidate,int ttl)；boolean deleteWitness(String pid)；boolean writeWitness(String pid,CaravanMatchWitness witness,int ttl)；CaravanMatchWitness readWitness(String pid)；Map<String,CaravanDeleteTombstone> loadOwnerStates(Set<String> ownerIds)。md为构造上下文；异常抛出，false不得当成功，正常无墓碑的owner缺席Map |
| CaravanCarDao | Map<String,CaravanCarModel> getCarModelsByIdsForMatch(List<String> ids)：每批最多50；仅确证查无记录的ID缺席Map，必要依赖失败抛错；不将空响应/连接错当不存在 |
| BucketPoolHelper/MatchIndexStore | Map<String,long[]> count(List<String> keys,int now)，每项[expiredPrefix,liveCount]；List<String> sample(String key,long startRank,int maxCount)。返回实际ID，复用MatchIndexStore，不调用旧handleEmptyBucket |
| CaravanMatchPolicy | reserveForLater(stage,sr,ssr)、grant(stage,sr,ssr,remaining,need)、allocate(weights,seats,random)、display(qualityIds,random)；完整算法见下 |
| CaravanGuardHelper | 新模式getOpponents分支复用已读model，MatchResult组包后才保存名单；旧模式保留旧采样；按06错误码返回 |
| CaravanRobService | 车锁内、战斗前新增witness名单比较；只对新模式执行。次数/冷却/实时同军团/PVP/奖励原顺序保持 |

步骤（第3–9项中的不同操作各按a/b/c子步独立执行、记录，每子步2–5分钟；下面列出顺序，不将整个集成一次性编码）：

1. 创建算法、候选、witness测试，执行RED；先写高品质缺口、仅高品质最多4、低品质不足、stage预算预留等确定性断言。
2. 实现下方纯算法与候选DTO，随机通过构造器注入；生产使用项目既有随机来源适配Random或统一random方法，不固定种子。
3. 扩展IndexStore实现有界双ZCOUNT与有限rank窗口：每批<=50命令；跨尾最多2条ZRANGE；发出前预留maxCount，返回后按实际ID数消耗（重复也计）；每key窗口次数<=配置2；40层最多400count、硬64层640，不查询另一个iv。
4. 实现严格批量加载与请求局部Map：已有候选<=30复核另计，新增ZSet实际返回<=B，unique车加载<=30+B；同ID只加载一次。墓碑owner去重pipeline<=50；一次攻击方军团读取取members；禁止每车查完整Player、MySQL或触发删号恢复。组包使用车快照不额外查owner。
5. 实现阶段循环：s=0..3，层集合分别<=2、3..4、5..6、剩余；只访问尚缺品质；每阶段顺序SR、SSR、G/N/R最低数、低品质总数，逐轮更新H/R和实际缺口；最多每key两窗口。满足展示后停止外扩，仅在已访问层软储备。按配额替换候选低品质余量，候选永不超过30。
6. 实现cache read/validate/create/refill：上下文cv/iv/rv/bi/lg变更或过期重建；et固定，nt在补查之前先写now+30，失败不读索引；空池仍保存；只有软储备缺失不补查；依赖异常5001。配置错误30009；非正式READY30401；正式READY部分索引丢失按少显示成功。
7. 实现最终展示与pack：先选择，组包过滤必要字段时仅从已加载候选补一次；取得最终有序ids。先保存候选、删除旧witness，再更新model名单/gt、调用两参savePlayerModel；必要失败5001；写witness成功才回包。空展示也替换为空。不得为了原子性强制每刷新Mongo。
8. 在Rob车锁内核对witness全部ids/gt与model精确一致且carId在其中；缺失/mismatch拒绝20923。witnessTTL=maxend-now+60（空600），候选600到期不撤销名单；不要从冷Mongo或候选补写witness。
9. 增加正式 GET_OPPONENTS→ROB 协议用例和下方故障矩阵；真实接口走doHttpRequest。MatchStore仅Arrange可注入结果/故障，业务Act不走GM。
10. 增加真实大ds计量；同批对象不得二次反序列化/DAO读取。输出读取字节、序列化/反序列化耗时、刷新耗时与运行环境，120只是初始预算，不能凭fake性能宣称线上通过。
11. 按QA映射分两个步骤补正式入口验证：TestCaravanLegacyCharacterization#testFrozenSnapshotIgnoresLiveUpgrades 使用正式START_ESCORT后修改车主live装备/属性，正式ROB走真实PVP适配并冷读sp/ds不变；TestCaravanGuardProtocols#testTargetFormationMatchesFrozenPower 保留现有源码检查之外，新增正式GET_TARGET_DETAIL与GET_TARGET_FORMATION断言power均等于冻结sp、FORMATION.team_id等于发车编队；DAO冷读sp/ds保持发车快照。DETAIL不含编队字段，FORMATION其余部件沿用现有通用展示协议，不扩大为冻结展示改造。两条未来验证不得冒充基线已有通过；只补测试，不重构PVP。
12. 跑GREEN、全体本轮载体和旧PVP/押镖金样。双审按04所有入口与8切面跟踪，不只看新Helper；controller继续requesting-code-review与最终QA。

纯算法关键实现（置于CaravanMatchPolicy，显式import java.util集合/Random/Collections）：

~~~java
public static int reserveForLater(int stage, int sr, int ssr) {
    if (stage < 0 || stage > 3) {
        throw new IllegalArgumentException("invalid stage");
    }
    return (3 - stage) * (Math.max(0, 2 - sr) + Math.max(0, 2 - ssr));
}

public static int grant(int stage, int sr, int ssr, int remaining, int need) {
    return Math.max(0, Math.min(need, remaining - reserveForLater(stage, sr, ssr)));
}

public static Map<Integer, Integer> allocate(Map<Integer, Double> weights,
        int seats, Random random) {
    Map<Integer, Integer> quotas = new LinkedHashMap<Integer, Integer>();
    Map<Integer, Double> fractions = new LinkedHashMap<Integer, Double>();
    if (seats <= 0 || weights.isEmpty()) {
        return quotas;
    }
    double sum = 0D;
    for (double weight : weights.values()) {
        if (!Double.isFinite(weight) || weight <= 0D) {
            throw new IllegalArgumentException("invalid weight");
        }
        sum += weight;
    }
    int assigned = 0;
    for (Map.Entry<Integer, Double> entry : weights.entrySet()) {
        double exact = seats * entry.getValue() / sum;
        int floor = (int) Math.floor(exact);
        quotas.put(entry.getKey(), floor);
        fractions.put(entry.getKey(), exact - floor);
        assigned += floor;
    }
    while (assigned < seats) {
        double remainingWeight = 0D;
        for (double fraction : fractions.values()) {
            remainingWeight += fraction;
        }
        if (remainingWeight <= 0D) {
            throw new IllegalStateException("invalid allocation remainder");
        }
        double ticket = random.nextDouble() * remainingWeight;
        Integer selected = null;
        for (Map.Entry<Integer, Double> entry : fractions.entrySet()) {
            if (entry.getValue() <= 0D) {
                continue;
            }
            selected = entry.getKey();
            ticket -= entry.getValue();
            if (ticket < 0D) {
                break;
            }
        }
        quotas.put(selected, quotas.get(selected) + 1);
        fractions.remove(selected);
        assigned++;
    }
    return quotas;
}

public static List<String> display(Map<Integer, List<String>> byQuality, Random random) {
    List<String> result = new ArrayList<String>();
    List<String> lowRemainder = new ArrayList<String>();
    Set<String> seen = new HashSet<String>();
    for (int quality = 2; quality <= 6; quality++) {
        List<String> input = byQuality.get(quality);
        List<String> values = new ArrayList<String>();
        if (input != null) {
            for (String id : input) {
                if (id != null && seen.add(id)) {
                    values.add(id);
                }
            }
        }
        Collections.shuffle(values, random);
        int take = Math.min(quality >= 5 ? 2 : 1, values.size());
        result.addAll(values.subList(0, take));
        if (quality < 5) {
            lowRemainder.addAll(values.subList(take, values.size()));
        }
    }
    Collections.shuffle(lowRemainder, random);
    result.addAll(lowRemainder.subList(0, Math.min(12 - result.size(), lowRemainder.size())));
    Collections.shuffle(result, random);
    return result;
}
~~~

display使用已批准enabled1硬约束12及SR/SSR=2；配置校验阻断其他组合，不能把未启用的未来数值当已经支持。桶权重来源配置，外圈10/(abs(distance)-1)；上述allocate仅接收已计数非空且当前仍可读的桶，窗口耗尽的桶先移除。

候选DTO完整字段和失效检查（实现中补类/方法注释）：

~~~java
package com.joyfort.minigame.game.caravanguard.model;

import com.alibaba.fastjson.annotation.JSONField;
import java.util.ArrayList;
import java.util.List;
import java.util.Objects;
import lombok.Getter;
import lombok.Setter;

@Getter
@Setter
public class CaravanMatchCandidate {
    @JSONField(name="cv") private String contentVersion;
    @JSONField(name="iv") private String indexVersion;
    @JSONField(name="rv") private String ruleVersion;
    @JSONField(name="bi") private int bucketId;
    @JSONField(name="lg") private String legionId;
    @JSONField(name="ct") private int createdSecond;
    @JSONField(name="et") private int expiresSecond;
    @JSONField(name="nt") private int nextRefillSecond;
    @JSONField(name="ids") private List<String> carIds = new ArrayList<String>();

    public boolean isUsable(String cv, String iv, String rv, int bi, String lg, int now) {
        return now >= createdSecond && now < expiresSecond
                && expiresSecond > createdSecond && carIds != null && carIds.size() <= 30
                && new java.util.HashSet<String>(carIds).size() == carIds.size()
                && !carIds.contains(null)
                && Objects.equals(contentVersion, cv) && Objects.equals(indexVersion, iv)
                && Objects.equals(ruleVersion, rv) && bucketId == bi
                && Objects.equals(legionId, lg);
    }
}
~~~

解析后还校验et-ct=配置ttl、nt范围及ID非空；错误JSON当损坏淘汰，Redis访问异常不是损坏。nextRefillSecond先持久化成功才继续补查。

witness新增DTO字段（@Getter/@Setter、@JSONField）：List<String> carIds→ids、int generatedSecond→gt、int lastCarEndSecond→et。以下完整方法供锁内调用，调用前已有model/car/witness；不在方法里读取任何存储：

~~~java
public boolean authorizes(CaravanPlayerModel model, String carId) {
    return model != null && carId != null && carIds != null
            && generatedSecond == model.getOpponentsGenerateTime()
            && carIds.equals(model.getTargetOpponentCarIds())
            && carIds.contains(carId);
}
~~~

可执行算法测试：

~~~java
package test.game.caravanguard;

import com.joyfort.minigame.game.caravanguard.service.CaravanMatchPolicy;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import org.junit.Assert;
import org.junit.Test;

public class TestCaravanMatchQualitySampling {
    @Test
    public void testLaterStagesRetainHighQualityBudget() {
        Assert.assertEquals(12, CaravanMatchPolicy.reserveForLater(0, 0, 0));
        Assert.assertEquals(8, CaravanMatchPolicy.reserveForLater(1, 0, 0));
        Assert.assertEquals(4, CaravanMatchPolicy.reserveForLater(2, 0, 0));
        Assert.assertEquals(0, CaravanMatchPolicy.grant(0, 0, 0, 12, 8));
        Assert.assertEquals(2, CaravanMatchPolicy.grant(2, 0, 0, 6, 2));
        Assert.assertEquals(4, CaravanMatchPolicy.grant(3, 0, 0, 4, 8));
    }

    @Test
    public void testDisplayHighCapsAndLowFallback() {
        Map<Integer, List<String>> ids = new HashMap<Integer, List<String>>();
        for (int q = 2; q <= 6; q++) {
            List<String> values = new ArrayList<String>();
            for (int i = 0; i < 10; i++) {
                values.add(q + "-" + i);
            }
            ids.put(q, values);
        }
        List<String> shown = CaravanMatchPolicy.display(ids, new Random(17));
        Assert.assertEquals(12, shown.size());
        Assert.assertEquals(12, new HashSet<String>(shown).size());
        for (int q = 2; q <= 6; q++) {
            int count = 0;
            for (String id : shown) {
                if (id.startsWith(q + "-")) { count++; }
            }
            if (q >= 5) { Assert.assertEquals(2, count); }
            else { Assert.assertTrue(count >= 1); }
        }
        ids.remove(2);
        ids.remove(3);
        ids.remove(4);
        Assert.assertEquals(4, CaravanMatchPolicy.display(ids, new Random(17)).size());
        ids.clear();
        ids.put(2, Arrays.asList("g1", "g2"));
        Assert.assertEquals(2, CaravanMatchPolicy.display(ids, new Random(17)).size());
    }

    @Test
    public void testBucketQuotaIgnoresPopulation() {
        Map<Integer, Double> weights = new LinkedHashMap<Integer, Double>();
        weights.put(-2, 10D); weights.put(-1, 20D); weights.put(0, 40D);
        weights.put(1, 20D); weights.put(2, 10D);
        Map<Integer, Integer> quota = CaravanMatchPolicy.allocate(weights, 10, new Random(4));
        Assert.assertEquals(Arrays.asList(1, 2, 4, 2, 1), new ArrayList<Integer>(quota.values()));
    }
}
~~~

可执行候选边界用例：

~~~java
package test.game.caravanguard;

import com.alibaba.fastjson.JSON;
import com.joyfort.minigame.game.caravanguard.model.CaravanMatchCandidate;
import org.junit.Assert;
import org.junit.Test;

public class TestCaravanMatchCandidateCache {
    @Test
    public void testFixedExpiryAndContextInvalidation() {
        CaravanMatchCandidate c = JSON.parseObject(
                "{\"cv\":\"v1\",\"iv\":\"i\",\"rv\":\"r\",\"bi\":1,\"lg\":\"\","
                + "\"ct\":100,\"et\":700,\"nt\":130,\"ids\":[]}",
                CaravanMatchCandidate.class);
        Assert.assertTrue(c.isUsable("v1", "i", "r", 1, "", 699));
        c.setNextRefillSecond(680);
        Assert.assertEquals(700, c.getExpiresSecond());
        Assert.assertFalse(c.isUsable("v1", "i", "r", 1, "", 700));
        Assert.assertFalse(c.isUsable("v2", "i", "r", 1, "", 200));
        Assert.assertFalse(c.isUsable("v1", "i2", "r", 1, "", 200));
        Assert.assertFalse(c.isUsable("v1", "i", "r2", 1, "", 200));
        Assert.assertFalse(c.isUsable("v1", "i", "r", 2, "", 200));
        Assert.assertFalse(c.isUsable("v1", "i", "r", 1, "new-legion", 200));
    }
}
~~~

witness精确比较可执行测试（加在新TestCaravanMatchWitnessProtocols；正式协议测试再复用Task1的Spring夹具初始化）：

~~~java
@Test
public void testSameSecondDifferentIdsCannotAuthorizeOldList() {
    CaravanPlayerModel model = new CaravanPlayerModel("p1");
    model.setOpponentsGenerateTime(100);
    model.setTargetOpponentCarIds(java.util.Arrays.asList("new-car"));
    CaravanMatchWitness witness = new CaravanMatchWitness();
    witness.setGeneratedSecond(100);
    witness.setCarIds(java.util.Arrays.asList("old-car"));
    org.junit.Assert.assertFalse(witness.authorizes(model, "old-car"));
    witness.setCarIds(java.util.Arrays.asList("new-car"));
    org.junit.Assert.assertTrue(witness.authorizes(model, "new-car"));
    org.junit.Assert.assertFalse(witness.authorizes(model, "candidate-only"));
}
~~~

集成矩阵（每行必须在指定载体落可执行断言；并发/故障通过现有功能注入接口，不加客户端测试协议）：

| 载体 | Arrange → 正式Act → 明确断言 |
|---|---|
| TestCaravanMatchQualitySampling | 近层大量被个人过滤低品质、外层SR/SSR → GET_OPPONENTS → 每阶段预算仍留下R，外层高品质获得读取；全部阶段重复ID计B；<=30+B车加载；pipeline<=50；Mongo rebuild调用0 |
| 同上 | 全空、SSR0、仅高品质、缺某低品质、首末层、远层海量 → 实际少显示/低品质补位；不重复；最多SR2/SSR2；不clamp重复层；软储备不导致外扩 |
| TestCaravanMatchCandidateCache | 首次空池→29秒刷新→30秒刷新→599秒→600秒 → 29秒无补查、30秒一次；补查不延et；600秒新池；相同层战力变化复用；不同层/军团/cv/iv/rv重建 |
| 同上 | nt写失败、cache读失败、count/read/批车失败 → 5001；nt失败索引读取0；不能当正常miss/查无车；已成功写nt但查无车仍等30秒 |
| TestCaravanMatchWitnessProtocols | 池30展示12 → 攻击池内未展示ID → 20923；再次刷新/同秒刷新替换ids → 旧ID拒绝；空展示清空model和witness |
| 同上 | 候选600秒到期但车在途 → 仍可攻击已展示ID；witnessTTL按最晚车end+60；不是600 |
| 同上 | 删玩家Redis使Mongo旧名单冷读、仅删witness、整体Redis丢失 → 不重建witness，拒绝旧授权；正式READY丢失刷新30401 |
| 同上 | 首业务Redis失败、应落Mongo失败、删旧witness失败、写新witness失败 → 不成功下发；保存成功witness失败不回滚model；无有效witness不能攻击 |
| 同上 | 仅lastToDB元数据失败 → DAOtrue且witness成功时刷新成功；随后witness失败仍5001；两路径冷读业务名单一致性分别核验 |
| TestCaravanMatchIndexLifecycle | 多个过期DELETING、每owner历史车海量 → GET_OPPONENTS → 不调用/投递recoverExpiredDeleting、findPersonalCarsByOwner、逐owner MySQL；不删共享索引；owner墓碑批量<=30+B |
| 同上 | 实时军团变更、个人冷却 → 另一攻击者仍能匹配；实际掠夺车锁内再检军团；DELETED确证才全局移除 |
| TestCaravanMatchRelease | 新模式未READY/gn不符/丢进度 → 30401；正式READY完整仅删除一个索引键 → 允许少显示、后台恢复；不混用两个分支 |
| TestCaravanMatchRuntimePerformance | 真实大ds大小样本、B=120与上限600 → 记录bytes/deserialize/latency/DAO唯一对象数；不得构造或维护影子轻量实体 |

~~~powershell
.\gradlew.bat compileJava test --tests test.game.caravanguard.TestCaravanMatchQualitySampling --tests test.game.caravanguard.TestCaravanMatchCandidateCache --tests test.game.caravanguard.TestCaravanMatchWitnessProtocols --tests test.game.caravanguard.TestCaravanMatchIndexLifecycle --tests test.game.caravanguard.TestCaravanMatchRuntimePerformance --tests test.game.caravanguard.TestCaravanPlayerDaoSaveSemantics --tests test.game.caravanguard.TestCaravanLegacyCharacterization --tests test.game.caravanguard.TestCaravanPvpLegacyCharacterization --tests test.game.caravanguard.TestCaravanGuardProtocols --tests test.game.caravanguard.TestCaravanRefreshAndClaimReset
~~~

## 交付验证与映射

| 契约 | 实施Task | 主要可执行证据 |
|---|---|---|
| DC-2.1/2.2 | 2、3 | Config、IndexLifecycle、IndexRebuild |
| DC-2.3/2.4 | 2、5 | QualitySampling、IndexLifecycle、RuntimePerformance |
| DC-2.5 | 5 | CandidateCache |
| DC-2.6/2.7 | 4、5 | PlayerDaoSaveSemantics、WitnessProtocols、Release |
| DC-2.8 | 2 | Config + 源/fixture旧页完整性报告 |
| DC-2.9 | 3 | IndexRebuild、Release、真实Mongo explain |
| DC-2.10 | 1、2、5 | 正式协议shape和全部旧金样 |
| DR-3.1/3.2/3.3 | 2–5 | Release、RuntimePerformance、WitnessProtocols |
| TW-2.1/2.2/2.3 | 2–5 | 算法计数fake、正式协议、受控后台 |
| TW-2.4/2.5 | 1、4、5 | 旧表征先绿、START元数据故障正式协议 |

每 Task 汇报：精确变更文件、RED/GREEN命令和实际结果、对应TC及04入口、双审发现/修复、未验证的真实依赖；不把计划中的预期伪装为已通过。controller按新Task实际基线生成定向diff，收口05覆盖/04摘要，调用最终代码审查及verification-before-completion。新配置仍enabled0；不得在任务完成时自动执行正式prepare或启用生产。

