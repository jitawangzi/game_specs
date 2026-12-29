# 测试计划：`ZeroBugEngineKit`（第七章 Wave 1 / S2：模块内生不变量、S8 轻量 SPI 预留与客户端三态视图全等预言机）

- **Feature**: `ZeroBugEngineKit`
- **TaskId**: `wave1-s2-client-view-oracle`
- **Tier**: `T3`（纯底座完整流程：测试计划与覆盖矩阵经 `test-plan-auditor` 独立审计）
- **依据需求**: [01_server_rules.md](01_server_rules.md)（`BR-01`~`BR-04`、`EX-01`~`EX-05`、`AC-01`~`AC-04`）
- **依据设计**: [06_design_contract.md](06_design_contract.md)（`DC-01`~`DC-07`、`DR-01`~`DR-04`、`TW-01`~`TW-03`、`STM-01`~`STM-12`、`INV-01`~`INV-08`、`PFS-01`~`PFS-03`）
- **设计审查**: [07_design_review.md](07_design_review.md)（第 2 轮 `PASS`）

---

## 一、 覆盖矩阵与自动化载体映射

| Case ID | 覆盖需求条款 (`01`) | 覆盖设计条款 (`06`) | 优先级 | 测试类型 | 自动化载体 (`automationCarrier`) |
|---|---|---|---|---|---|
| `TC-ZBK-01` | `BR-01`, `BR-03`, `BR-04`, `EX-03`, `EX-05`, `AC-04` | `DC-01`, `DC-04`, `DC-06`, `DC-07`, `DR-04`, `TW-01`, `TW-02` | P0 | `FUNCTIONAL`, `STATE_TRANSITION`, `COMPATIBILITY` | `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testShopMultiStepTriStateEquivalencePositive` |
| `TC-ZBK-02` | `BR-03`, `BR-04`, `EX-02`, `AC-04` | `DC-06`, `DC-07`, `TW-01`, `TW-02` | P0 | `NEGATIVE`, `FUNCTIONAL` | `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testDroppedGoodsUpdatePushDetectedAsViewAVsBMismatch` |
| `TC-ZBK-03` | `BR-03`, `BR-04`, `EX-02`, `AC-04` | `DC-06`, `DC-07`, `TW-01`, `TW-02` | P0 | `NEGATIVE`, `FUNCTIONAL` | `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testReloginMissingFieldDetectedAsTriStateMismatch` |
| `TC-ZBK-04` | `BR-03`, `BR-04`, `EX-02`, `EX-03`, `AC-04` | `DC-06`, `DC-07`, `TW-01`, `TW-02` | P0 | `NEGATIVE`, `RECOVERY` | `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testColdReloadDroppedFieldDetectedAsViewBVsCMismatch` |
| `TC-ZBK-05` | `BR-01`, `BR-04`, `EX-02`, `EX-03`, `AC-02`, `AC-04` | `DC-01`, `DC-02`, `DC-03`, `DC-04`, `TW-01`, `TW-02` | P0 | `NEGATIVE`, `BOUNDARY`, `FUNCTIONAL` | `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testShopModuleInvariantViolationsCaughtAtAllThreeTriggers` |
| `TC-ZBK-06` | `BR-01`, `BR-02`, `EX-01`, `EX-05`, `AC-01`, `AC-02` | `DC-02`, `DC-03`, `DC-07`, `DR-01`, `DR-03`, `DR-04`, `TW-01`, `TW-03` | P0 | `NEGATIVE`, `COMPATIBILITY`, `PERFORMANCE` | `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testProductionAndPressureShortCircuitAndHostFailClosed` |
| `TC-ZBK-07` | `BR-02`, `EX-04`, `AC-01`, `AC-03` | `DC-05`, `DC-06`, `DC-07`, `DR-02`, `DR-03`, `TW-01`, `TW-03` | P0 | `COMPATIBILITY`, `CONCURRENCY` | `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testSpiAndViewPackageZeroBusinessCoupling` |

### 任务级 SOP `Task Run` 回归门禁清单

全部实现完成后，由 controller 依次通过 `Task -Operation Run` 执行留证：
1. `compile`（全模块生产编译）
2. `compile-tests`（全模块生产+测试编译）
3. 定向 `ClientViewOraclePlatformTest`（经 `.ai-stack/scripts/run-jvm-tests.ps1 -Project game -Test ClientViewOraclePlatformTest`，校验真实 JUnit 5 XML 全 7 个方法 100% 通过）
4. `arch-guard`（静态字节码门禁 + 运行时架构守卫，验证零新增违例、`arch-guard-baseline.json` 零扩容）
5. `stateful-pbt`（第三阶段有状态属性测试基座与商店长序列回归）
6. `state-integrity`（玩家保存快照与支付幂等回归）
7. `module-acceptance-platform`（模块双轨验收平台回归）

---

## 二、 详细测试用例定义（`TC-ZBK-01` ~ `TC-ZBK-07`）

### TC-ZBK-01 商店模块 `0x15` 多步协议流正例三态视图全等校验（含跨天折算、日切清零与合法空通行证列表）
<!-- meta: { "id": "TC-ZBK-01", "title": "商店模块 0x15 多步协议流正例三态视图全等校验（含跨天折算、日切清零与合法空通行证列表）", "covers": ["BR-01", "BR-03", "BR-04", "EX-03", "EX-05", "AC-04", "DC-01", "DC-04", "DC-06", "DC-07", "DR-04", "TW-01", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testShopMultiStepTriStateEquivalencePositive" } -->
- **Setup**:
  - 创建隔离沙盒 `PlayerStatefulContext`（锚定单一虚拟时钟与可控随机种子），显式注册 `ShopHandler` 并触发 `FuncOpen(Shop)`、`FuncOpen(Passport)` 与 `LoginFinish`；
  - 动态从正式配表管理器挑选有效资源付费限购商品、黑市商店与通行证配置；造数货币控制在正 `int` 范围内（`< Integer.MAX_VALUE`）；
  - 绑定 `HostProtocolAndViewAdapter<ShopClientView>` 与 `ClientViewEquivalenceOracle<ShopClientView>`，通过 `initializeFromRelogin` 建立初始 `View A`（含合法 `fundPassRewardsMap` 空列表 `[]` 状态）。
- **When**:
  - 依次通过 `ClientViewEquivalenceOracle#dispatchAndVerify` 执行：`ShopItemBuyRequest_15000003`（购买资源付费商品）→ `ShopHeishiRefreshRequest_15000005`（刷新黑市）→ `ShopBoxOpenRequest_15000040(watchAds=true)`（广告开箱）→ `ShopFundPassRewardRequest_15000032`（存在可领档位时补齐经验后领奖）；
  - 执行 `PlayerStatefulContext#advanceAcrossMidnight(true)` 跨自然日 `NewDay`，按推进秒数 `Δt` 折算 `View A.nextFreeOpenBoxTime`、清零 `heishiFreshTimes` 与 `Asset.dailyIntegral`/`Asset.DailyPoint` 并同步新日商店列表，调用 `verifyTriStateEquivalence()`。
- **Then**:
  - protocol: 全部业务协议返回 `errorCode == 0`，原始 Protobuf `Message` 响应与推送（`GoodsUpdatePush_55003501`、`PlayerExpLevelPush_01100050`、`RewardPush_55000501`）无损解析且经验类资产零双重累加
  - serverState: 每步及跨天后 `View A == View B == View C` 严格全等，`ShopModule#checkModuleInvariants()`（含合法空列表 `[]`）全程零违背
  - persistenceColdReload: 每次 `verifyTriStateEquivalence()` 均经 `CborSnappyUtil.compress`/`decompress` 重建全新 `Player` 实例（`reloaded != oldPlayer`）并核对 `View C`
  - sideEffects: 测试退出 `try-with-resources` 与 `@AfterEach` 无条件释放沙盒玩家、虚拟时钟与随机状态

### TC-ZBK-02 商店模块 `0x15` 漏推增量 Push 反例校准（精确检出 `VIEW_A_VS_B_MISMATCH`）
<!-- meta: { "id": "TC-ZBK-02", "title": "商店模块 0x15 漏推增量 Push 反例校准（精确检出 VIEW_A_VS_B_MISMATCH）", "covers": ["BR-03", "BR-04", "EX-02", "AC-04", "DC-06", "DC-07", "TW-01", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testDroppedGoodsUpdatePushDetectedAsViewAVsBMismatch" } -->
- **Setup**:
  - 初始化沙盒玩家并动态选取资源付费商品（`PurchaseParameter.length >= 3 && PurchaseParameter[0] == 1 && PurchaseParameter[2] > 0`），补齐正 `int` 货币；
  - 配置 `HostProtocolAndViewAdapter` 的 `dispatchResultFilter` 精确丢弃 `GoodsUpdatePush_55003501` 推送包，建立初始 `View A`。
- **When**:
  - 调用 `ClientViewEquivalenceOracle#dispatchAndVerify` 发送 `ShopItemBuyRequest_15000003`。
- **Then**:
  - protocol: 协议本身执行成功（`errorCode == 0`），服务端已真实扣费，但模拟客户端缺少 `GoodsUpdatePush_55003501` 增量通知
  - serverState: 100% 抛出 `ArchitectureInvariantError`，`invariantCode == "CLIENT_VIEW_TRI_STATE_MISMATCH"`，诊断摘要包含 `VIEW_A_VS_B_MISMATCH` 且不包含 `VIEW_B_VS_C_MISMATCH`，并准确指出差异货币 ID
  - sideEffects: 异常原样穿透不被吞没，退出清理零残留

### TC-ZBK-03 商店模块 `0x15` 重登全量 `buildPlayerAllInfo` 漏填字段反例校准
<!-- meta: { "id": "TC-ZBK-03", "title": "商店模块 0x15 重登全量 buildPlayerAllInfo 漏填字段反例校准", "covers": ["BR-03", "BR-04", "EX-02", "AC-04", "DC-06", "DC-07", "TW-01", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testReloginMissingFieldDetectedAsTriStateMismatch" } -->
- **Setup**:
  - 初始化沙盒玩家与 `ShopClientView` 预言机；分别构造三个缺陷 `allInfoBuilder` 变体，在 `PbBuilder.buildPlayerInfo(player)` 结果中分别清除 `heishiFreshTimes`、`fundPass`、`nextFreeOpenBoxTime` 字段。
- **When**:
  - 分别执行对应变更操作（黑市刷新 `ShopHeishiRefreshRequest_15000005`、通行证领奖 `ShopFundPassRewardRequest_15000032`、广告开箱 `ShopBoxOpenRequest_15000040(watchAds=true)`）后，切换至缺陷 `allInfoBuilder` 调用 `verifyTriStateEquivalence()`。
- **Then**:
  - protocol: 业务请求均正常完成（`errorCode == 0`）
  - serverState: 三组漏填场景 100% 抛出 `ArchitectureInvariantError("CLIENT_VIEW_TRI_STATE_MISMATCH", ...)`，诊断均含 `VIEW_A_VS_B_MISMATCH` 并精确定位缺失字段名（`heishiFreshTimes` / `fundPass` / `nextFreeOpenBoxTime`）
  - sideEffects: 异常原样穿透，资源无条件还原

### TC-ZBK-04 商店模块 `0x15` 冷重载丢字段与真 `transient` 模块持久化反例校准（精确检出 `VIEW_B_VS_C_MISMATCH`）
<!-- meta: { "id": "TC-ZBK-04", "title": "商店模块 0x15 冷重载丢字段与真 transient 模块持久化反例校准（精确检出 VIEW_B_VS_C_MISMATCH）", "covers": ["BR-03", "BR-04", "EX-02", "EX-03", "AC-04", "DC-06", "DC-07", "TW-01", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testColdReloadDroppedFieldDetectedAsViewBVsCMismatch" } -->
- **Setup**:
  - 场景 A：初始化沙盒玩家，配置 `HostProtocolAndViewAdapter#postColdReloadHook` 在真 CBOR 冷重载产生的新实例（`reloaded != oldPlayer`）上分别模拟丢失 `heishiRefreshTimesMap` 与 `lastFreeOpenBoxTime`；
  - 场景 B：注册自定义含真实 `transient` 业务字段的测试 `BasePlayerModule` 子类至 `PlayerStatefulContext#registerExtraModule`，确保走真实 `CborSnappyUtil.compress` → `decompress` 冷重载。
- **When**:
  - 场景 A：执行黑市刷新或看广告开箱后调用 `verifyTriStateEquivalence()`；
  - 场景 B：直接在 `runInMailbox` 内修改自定义模块的 `transient` 字段并更新 `View A`（避开协议分发期 `RequestInvariantAuditor` 抢先拦成 `PERSISTENCE_ROUNDTRIP_MISMATCH`），调用 `verifyTriStateEquivalence()`。
- **Then**:
  - protocol: 内存态 `View A == View B`，但冷重载新实例 `View B != View C`
  - serverState: 全部子场景 100% 抛出 `ArchitectureInvariantError("CLIENT_VIEW_TRI_STATE_MISMATCH", ...)`，诊断包含 `VIEW_B_VS_C_MISMATCH` 且不包含 `VIEW_A_VS_B_MISMATCH`
  - persistenceColdReload: 均执行真实 `CborSnappyUtil.compress` → `decompress` 且严格验证 `reloaded != oldPlayer`

### TC-ZBK-05 `BasePlayerModule#checkModuleInvariants()` 与 `ShopModule` 四项不变量三触发点及异常策略校准
<!-- meta: { "id": "TC-ZBK-05", "title": "BasePlayerModule#checkModuleInvariants() 与 ShopModule 四项不变量三触发点及异常策略校准", "covers": ["BR-01", "BR-04", "EX-02", "EX-03", "AC-02", "AC-04", "DC-01", "DC-02", "DC-03", "DC-04", "TW-01", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testShopModuleInvariantViolationsCaughtAtAllThreeTriggers" } -->
- **Setup**:
  - 在 `RunMode.TEST`（`FAIL_FAST`）下构造隔离沙盒玩家，依次向 `ShopModule` 注入全部 8 类非法态：`itemBuyTimes < 0`、`itemBuyTimes > ShopItemQuota`、`freeOpenBoxCount < 0`、`freeOpenBoxCount > BoxAdvertNum`、`lastFreeOpenBoxTime < 0`、`heishiRefreshTimes < 0`、`fundPassRewardsMap` 含 `null` 列表引用、列表含 `null` 元素及重复已领奖励 ID；
  - 另构造自定义测试模块分别抛出 `AssertionError`、`IllegalStateException`（验证封装为 `MODULE_INVARIANT_VIOLATION`）、自定义 `ArchitectureInvariantError`（验证原错穿透不二次包装）以及未初始化模块（`isInitializedForGuard() == false`，验证跳过）；
  - 构造双违背模块组合并在 `RunMode.DEV`（`WARN_ONLY`）下测试（含请求收尾与 `PlayerDataSnapshot#capture`）。
- **When**:
  - 分别通过三大触发点驱动校验：① `RequestInvariantAuditor#endRequestAndVerify`（含正常完成触发 + `LogicException`/非零码跳过校验）；② `PlayerDataSnapshot#capture`（经受控测试桥接调用并验证违背时 `source.getModules()` 未被提前清空）；③ `ProtocolAndViewSpi#assertEntityInvariants`。
- **Then**:
  - protocol: 失败业务请求（非零错误码或 `LogicException`）跳过无关模块自检；成功请求与保存快照/SPI 主动断言 100% 拦截全部违背
  - serverState: `FAIL_FAST` 模式下全部 `ShopModule` 越界与普通异常均抛出 `ArchitectureInvariantError("MODULE_INVARIANT_VIOLATION", ...)`，自定义 `ArchitectureInvariantError` 保留原错误码与对象；`WARN_ONLY`（`DEV`）模式遍历全部违背模块不抛异常且逐一限频记录 `ERROR` 日志；未初始化模块零误触发
  - sideEffects: `PlayerDataSnapshot#capture` 在压缩前阻断，不产生损坏快照

### TC-ZBK-06 生产、压测与未初始化模式绝对零调用短路与本服薄适配 Fail-Closed 验证
<!-- meta: { "id": "TC-ZBK-06", "title": "生产、压测与未初始化模式绝对零调用短路与本服薄适配 Fail-Closed 验证", "covers": ["BR-01", "BR-02", "EX-01", "EX-05", "AC-01", "AC-02", "DC-02", "DC-03", "DC-07", "DR-01", "DR-03", "DR-04", "TW-01", "TW-03"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testProductionAndPressureShortCircuitAndHostFailClosed" } -->
- **Setup**:
  - 准备带 `AtomicInteger` 调用计数器的探针 `BasePlayerModule`（已初始化）挂入玩家；记录原始 `ServerContext` `RunMode` 以便 `finally` 无条件恢复。
- **When**:
  - 分别切换至 `RunMode.PRODUCTION`、`RunMode.PRESSURE` 与 `runMode == null`（通过受控测试入口覆盖未初始化/空模式分支并在 `finally` 还原）：
    1. 触发 `RequestInvariantAuditor#beginRequest`/`endRequestAndVerify` 与 `RequestInvariantAuditor#verifyModuleInvariants`；
    2. 触发 `PlayerDataSnapshot#capture`；
    3. 依次调用 `HostClockAndRngAdapter`、`HostActorScopeAdapter`、`HostProtocolAndViewAdapter` 全部公开方法（`nowMillis`、`advanceMillis`、`setFixedTimeMillis`、`clearFixedTime`、`resetSeed`、`callInEntityScope`、`evictEntity`、`sendProtocol`、`sendProtocolConcurrent`、`captureReloginFullView`、`coldReloadAndCaptureFullView`、`assertEntityInvariants`）。
- **Then**:
  - protocol: 无业务副作用
  - serverState: 探针模块 `checkModuleInvariants()` 在 `PRODUCTION`、`PRESSURE` 与 `null` 模式下调用计数严格为 `0`；本服薄适配层全部公开入口 100% 在首行抛出 `IllegalStateException`（含 `HOST_GUARD_MODE_FORBIDDEN`）
  - sideEffects: `finally` 无条件还原原始 `RunMode`，零跨用例污染

### TC-ZBK-07 S8 五大轻量 SPI 签名、包零业务耦合红线、时钟/并发与差分边界自检
<!-- meta: { "id": "TC-ZBK-07", "title": "S8 五大轻量 SPI 签名、包零业务耦合红线、时钟/并发与差分边界自检", "covers": ["BR-02", "EX-04", "AC-01", "AC-03", "DC-05", "DC-06", "DC-07", "DR-02", "DR-03", "TW-01", "TW-03"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java#testSpiAndViewPackageZeroBusinessCoupling" } -->
- **Setup**:
  - 兼容仓库根与 `game/` 子模块双路径定位 `cn/game/games/core/guard/spi/` 与 `cn/game/games/core/guard/view/` 源码目录。
- **When**:
  - 扫描 `spi/` 与 `view/` 下全部非测试引擎 `.java` 源码（排除 `ClientViewOraclePlatformTest.java`）的 `import` 语句与非注释/非 `package` 代码中的全限定名前缀内联引用；
  - 通过反射核验 `ClockAndRngSpi`、`ActorScopeSpi`、`ProtocolDispatchResult`、`ProtocolAndViewSpi`、`PersistenceAndFaultSpi`、`SwarmConfigSpi` 全部方法签名与参数类型；
  - 验证 `ProtocolDispatchResult` 拒绝含 `null` 元素的 `pushes` 列表；验证 `DefaultStructuralViewDiffer` 异构键排序（`Integer(1)` vs `String("1")`）、Protobuf `map` 字段无序等价、循环引用与 `MAX_DIFF_DEPTH=32` 保护，及 `ClientViewEquivalenceOracle` 双差标记（`A != B && B != C`）与 `VIEW_A_VS_C_MISMATCH` 兜底分支；验证 `HostClockAndRngAdapter` 固定时钟（`setFixedTimeMillis`/`advanceMillis`/`clearFixedTime`）、`HostProtocolAndViewAdapter#sendProtocolConcurrent`（并发度 `4`）串行化及 `HostActorScopeAdapter#evictEntity` 幂等释放。
- **Then**:
  - protocol: 并发度为 `4` 的并发发送全部返回有效 `ProtocolDispatchResult`（`results.size() == 4`）且无串扰
  - serverState: 受禁前缀（`cn.game.games.*` 除 `spi`/`view` 自身、`cn.game.protocol.*`、`cn.game.util.*`、`org.slf4j.*`）与 `import static` 检出数严格为 `0`；5 大 SPI 与 `ProtocolDispatchResult` 方法签名 100% 匹配握手约定；差分器与适配器边界契约全部绿灯
  - sideEffects: `finally` 精确卸载 `activeFixedClock` 并清理沙盒玩家，零残留
