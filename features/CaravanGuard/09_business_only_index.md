# CaravanGuard 仅业务维护索引实施计划

> REQUIRED SUB-SKILL: superpowers:subagent-driven-development。单Task原子交付；先实现编译，再独立implementation-auditor/logic-auditor，随后requesting-code-review与verification-before-completion。SVN工作副本原地开发，禁止git worktree/还原他人工作，禁止自动SVN提交。

**Goal:** 删除自动索引扫描恢复及发布资格，保留业务同步索引与真实过滤，接受漏索引可见性损失。
**Spec:** .ai-workspace/specs/features/CaravanGuard/01_server_rules.md 与06_design_contract.md（normalized SHA4592be3782142c19a68ca098a79a97b14099b5aa34f2bcc915032a2ec735a349）。
**Tech:** Java8/Spring/Jedis/Mongo/JUnit4/Gradle，既有JSP业务验证，原Excel严格加载。
**精确文件清单:** .superpowers/sdd/09_business_only_index/scope.md（作为本计划组成部分）；QA范围qa-scope.md。所有路径相对D:/svn/server_new。

## 全局约束

保持30/600/12、品质2–6、SR/SSR各2上限、分层权重和预算；业务车状态/奖励/次数/锁/witness/真实读取异常保护不变。取消历史索引搬迁、后台任务及旧桶请求扫描；不新增补偿、任务、清理游标或额外100ID预算。现有旧桶cleanupExpired保留。外部与resource源表只删release_epoch列，enabled/516和全部其他值保持。任何本次修改的注释不写AI署名。源文件/配置修改前备份到09/before，不覆盖用户外部配置。

## Task 1：移除重建依赖并闭合业务维护

接口输入继续是CaravanMatchService.refresh(Player,CaravanPlayerModel,CaravanMatchConfig,int)与CaravanBucketPoolHelper.maintainLoadedCar(CaravanCarModel,boolean)。输出仍是原MatchResult与协议，不新增接口。

### Step 1 基线和RED

QA已在当前源码真实运行baseline-command.json，exit0；保留baseline XML，不把它作为新实现验证。实现者先新增明确取消资格测试与派生删除失败测试，在旧源码实际跑出失败。可先用现有fixture ready=false证明原30401，改完删除ready接口再改成缺进度/无任务的等价正式验证。

新增核心断言（放TestCaravanMatchCandidateCache，同包复用现有MatchFixture）：
```java
@Test public void testInvalidSampleRemovalFailureStillFilters() {
    MatchFixture f = new MatchFixture(40);
    CaravanCarModel car = f.seed(6, 5, "invalid", "owner");
    car.setStatus(CaravanCarModel.STATUS_FINISHED);
    f.fail = "removeInvalid";
    Assert.assertTrue(f.refresh(100).getDisplayedCars().isEmpty());
    Assert.assertTrue(f.candidate.getCarIds().isEmpty());
}
@Test public void testInvalidCachedRemovalFailureStillFilters() {
    MatchFixture f = new MatchFixture(40);
    CaravanCarModel car = f.seed(6, 5, "cached", "owner");
    Assert.assertEquals(1, f.refresh(100).getDisplayedCars().size());
    car.setStatus(CaravanCarModel.STATUS_FINISHED);
    f.fail = "removeInvalid";
    Assert.assertTrue(f.refresh(110).getDisplayedCars().isEmpty());
    Assert.assertTrue(f.candidate.getCarIds().isEmpty());
}
```
Fixture.removeInvalid先调用fault("removeInvalid")，然后保留原精确移除。补充断言删除请求分别hitKey=null/non-null、无效车从未入display，不能只catch异常让测试假绿。依赖count/sample/cars/owners/guild的原失败矩阵保留。

### Step 2 删除生产专属代码

按scope完整删除Task类、Spring bean、管理JSP表单/import/分支；删除releaseReady接口/生产实现及refresh中资格检查，stage初始为context。删除loadedForRelease，保留loaded正常去重/最多2iv。删除旧桶rebuildBucketFromMongo/handleEmptyBucket/RebuildPage、锁/哨兵/扫描接口与实现/专用字段。删除DAO两扫描方法和仅扫描用复合索引声明，保留按ID批量load、matchMongoTemplate、owner删号、CAS、ttl_ea。删除对应GameParam/Redis枚举/锁及孤立VO rebuild_batch_size。

Request.accept仅对“已判定全局无效后的派生删除”做以下处理，不包读链/白名单提交：
```java
try {
    store.removeInvalid(car, id, hitKey, config);
} catch (Exception ex) {
    logger.error("caravan invalid index removal failed pid={} carId={} md=p iv={} key={}",
            player.getPlayerID(), id, config.getIndexVersion(), hitKey, ex);
}
return;
```
默认removeInvalid的hitKey精确ZREM独立try/catch并日志，随后仍调用现有多iv退池；各iv独立失败语义保留。不恢复无效car，不清除整桶，不吞count/sample/loadCars/军团读取故障。维护日志含operation/pid/carId/md/iv或bid。

### Step 3 配置、旧测试和JSP同步

按scope删除XLSCaravanGuardMatch.release_epoch及其requiredColumns/allowBlankCells/check条件。用spreadsheets技能修改外部及resource两本workbook，先备份，逐单元格核验原四页、余下匹配列的值/公式/页序/样式不变。两个power表与game_base_param不动。

删除三个专属IndexRebuild/Release/SharedRelease测试类，删除无再用辅助；保留通用第三iv/同iv/非法配置保护到现有MatchConfig测试。旧桶测试改为空桶不回填、正常add可见；既有发车/状态冷读金样不削弱。所有ready/epoch专用fixture赋值删净。补无progress合法配置可刷及空index成功，保留witness故障拒绝。

QA JSP取消qualification/background扫描phase及运维控制，增加business-index正式场景：新配置无需进度即刷新；精确删除本run索引成员后刷新少/空，真源车仍RUNNING；经过正式PREP/START的新车正常入索引并可见。保持真实协议Act和冷读，不能以Fake代替路径B。更新对应本轮09运行脚本Phase集合/冻结SHA来源，不改08历史证据文件。编译JSP使用既有Compile-QaCarrier原语的本轮副本。

### Step 4 编译与全新回归

复用09/private-regression/active-dependencies.json同run隔离依赖；配置作者修改resource后同步精确私有fixture，不覆盖外部源。实际命令：
```powershell
.\gradlew.bat compileJava compileTestJava --console=plain
$state=Get-Content .superpowers/sdd/09_business_only_index/private-regression/active-dependencies.json -Raw|ConvertFrom-Json
.\gradlew.bat ('-Dcaravan.regression.config='+$state.configRoot) --init-script .superpowers/sdd/09_business_only_index/private-regression/private-regression.init.gradle test --tests 'test.game.caravanguard.*' --rerun-tasks --console=plain
```
保存command/exit/time/XML真实证据。若失败先复现判责，不放宽阈值。测试数因删除旧恢复用例会变化，按实际新XML统计，不写旧243。同源Jasper必须成功。只读静态搜索scope列出的已删符号不能有活动引用。

### Step 5 检查点与内审

保留真实HEAD/index；用临时GIT_INDEX_FILE的read-tree/commit-tree/update-ref方式生成仅本任务精确文件的私有检查点，不普通git add/commit、不checkout/reset。SVN新增/删除即时登记；删除前有09备份，A文件按实际SVN状态处理，不能丢用户未保存修改。交回编译证据块及文件SHA、before/after差异，由controller派两类独立内审。任何后续生产/测试变动须重编重审。

## 后续收口

QA按实际载体更新04（取消旧entry/variant/invariant）及05meta，SyncCoverage生成并检查，不造不存在的方法。运行本轮隔离路径B的bootstrap/正式业务与business-index/cleanup；历史预算仍由本轮A回归，不声称未做的线上容量验证。精确清理09测试run。最终requesting-code-review与verification-before-completion；旧SOP摘要问题不得伪造通过，若仍存在如实记录，不混改SOP。方案内动作已获用户授权，不增设实现计划或测试批准。
