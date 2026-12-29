# 服务端业务与平台规则：`ZeroBugEngineKit`（第七章 Wave 1 / S2：模块内生不变量、S8 轻量 SPI 预留与客户端三态视图全等预言机）

> **功能定位与架构背景**：
> - 承接《代码质量保障体系与零缺陷工程专题文档》（第七、八章）与《第七章双轨并行与 S8 SPI 接口握手约定》的工作区 B（Java 引擎轨）**Wave 1 / S2** 任务。
> - 闭合“服务端内存/落库正确但漏推增量 Push 或重登全量包 `buildPlayerAllInfo` 漏填字段导致客户端视图错乱”及“模块内部业务状态突破不变量边界未能原地自检拦截”两类高发盲区；同时按 S8 跨项目抽离方向，从第一天起在测试层预留 `cn.game.games.core.guard.spi` 五大轻量宿主适配 SPI 与 `cn.game.games.core.guard.host` 薄适配边界。
> - **多仓并行边界**：本需求独占写入 `server.git` 与 `.ai-specs/features/ZeroBugEngineKit/`，严禁修改 `.ai-workspace/`、`.ai-sop/` 与 `.ai-stack/`（Wave 1 合流由工作区 A 统一将 `ClientViewOraclePlatformTest` 挂载至 `arch-guard`）。

---

## 1. 业务与平台需求（BR-*）

### BR-01 `BasePlayerModule#checkModuleInvariants()` 内生不变量自检接口与双框架自动触发点
1. **基类默认空钩子与零存档格式侵入**：
   - 在 `cn.game.games.core.BasePlayerModule` 新增默认空实现方法 `public void checkModuleInvariants() {}`，不向 `BasePlayerModule` 或 `PlayerData` 新增任何实例或持久化字段，保证线上 CBOR+Snappy 二进制存档结构与 59 个既有模块 100% 零破坏兼容；
   - 模块子类可按设计契约 `INV-*` 覆写 `checkModuleInvariants()`，在违背内生不变量时抛出标准 `ArchitectureInvariantError`（不变量码固定为 `MODULE_INVARIANT_VIOLATION`）或断言错误。
2. **两大非生产态框架自动触发入口**：
   - **请求收尾触发点（`RequestInvariantAuditor#endRequestAndVerify`）**：在非生产/非压测模式且业务请求正常完成（`thrown == null && lastErrorCode == 0`）时，在所属玩家邮箱作用域内遍历玩家全部已初始化模块并调用 `checkModuleInvariants()`；在 `FAIL_FAST` 模式下任何违背必须以 `ArchitectureInvariantError(code = "MODULE_INVARIANT_VIOLATION", playerId, context)` 原地抛错阻断；在 `WARN_ONLY`（`DEV`）模式下复用分桶限频输出 `ERROR` 日志不中断连接；
   - **保存快照前置触发点（`PlayerDataSnapshot#capture`）**：在非生产/非压测模式执行 `CborSnappyUtil.compress(player.getModules())` 序列化前触发模块内生不变量自检（遵循 `GuardEnforcementMode` 解析规则），阻止已损坏的模块内存态静默刷入快照；
   - 提供统一的公开入口供运行时审计器、保存快照与测试 SPI（`ProtocolAndViewSpi#assertEntityInvariants`）共享单一口径，避免多套重复校验逻辑漂移。
3. **标杆业务模块接入（商店模块 `ShopModule`）**：
   - 在 `cn.game.games.net.game.module.shop.ShopModule` 覆写 `checkModuleInvariants()`，核验核心内生不变量：
     1. 商店商品购买次数非负（`itemBuyTimes >= 0`），且当对应 `ShopItemConfig` 存在且 `ShopItemQuota > 0` 时不得超过配表上限（`itemBuyTimes <= ShopItemQuota`）；
     2. 每日免费看广告开箱次数非负且不超过 `GlobalConst.BoxAdvertNum`（配表正数时），上次免费开箱时间戳 `lastFreeOpenBoxTime >= 0`；
     3. 黑市刷新次数表 `heishiRefreshTimesMap` 中全部商店刷新计数非负；
     4. 通行证已领奖励表 `fundPassRewardsMap` 中每个通行证对应的奖励列表非空引用且不含重复已领奖励 ID。

### BR-02 S8 预留：五大轻量 `HostQualitySpi` 接口边界与本服薄适配层
1. **五大轻量 SPI 接口（`game/src/test/java/cn/game/games/core/guard/spi/`）**：
   - 严格对齐双轨并行握手约定，在 `cn.game.games.core.guard.spi` 包下定义以下接口与值对象：
     - `ClockAndRngSpi`：虚拟时钟查询、相对推进、固定时间设定/清除与可控随机种子重置；
     - `ActorScopeSpi`：单实体串行域执行（`callInEntityScope`）与实体内存驱逐（`evictEntity`）；
     - `ProtocolDispatchResult`（Java `record`）：携带 `requestMsgId`、`errorCode`、原始 Protobuf `Message response` 与 `List<Message> pushes`；
     - `ProtocolAndViewSpi<TView>`：单次/并发协议发送（`sendProtocol`、`sendProtocolConcurrent`）、断线重登内存全量视图提取（`captureReloginFullView`）、真实持久化冷重载全量视图提取（`coldReloadAndCaptureFullView`）与实体内生不变量主动触发（`assertEntityInvariants`）；
     - `PersistenceAndFaultSpi`：快照编码、历史/当前快照冷反序列化验证、第 $k$ 切点录制与定向注入接口（预留供 S6/S7 消费）；
     - `SwarmConfigSpi`：返回 `AutoCloseable` 的极小容量配置变异接口（预留供 S6 消费）。
2. **包隔离铁律（零业务耦合）**：
   - `cn.game.games.core.guard.spi` 与 `cn.game.games.core.guard.view` 中的所有引擎与接口类（排除位于 `view` 包的握手集成测试入口 `ClientViewOraclePlatformTest`）**严禁 `import cn.game.games.*` 下的具体游戏玩法模块、Handler 或配表类**，仅允许依赖 JDK 25 标准库、JUnit 5、Protobuf 标准 `Message`/`Descriptors`、`cn.game.core.guard.ArchitectureInvariantError` 及 `spi`/`view` 包内部类型。
3. **本服薄适配桥接层（`game/src/test/java/cn/game/games/core/guard/host/`）**：
   - 集中落地 `ClockAndRngSpi`、`ActorScopeSpi` 与 `ProtocolAndViewSpi<TView>` 的本服实现，桥接 `DateUtil`、`Rnd`、`MailboxExecutionScope`、`PlayerManager`、`GameClient` 捕获会话、`PbBuilder.buildPlayerInfo`、`CborSnappyUtil` 与 `RequestInvariantAuditor`；
   - 协议分发适配必须经真实协议分发链路并解析原始捕获字节流为标准 Protobuf `Message`（响应与推送列表完整无损），严禁仅凭 JSON Map 近似替代或绕过 `RequestInvariantAuditor`。

### BR-03 客户端三态视图全等预言机（`ClientViewEquivalenceOracle`）
1. **三态视图定义与折叠契约**：
   - 提供模块可插拔的客户端视图折叠接口（Reducer/Folder），输入初始全量视图（登录快照），并在每次协议发送后依据 `(requestMsgId, request, ProtocolDispatchResult)` 增量更新模拟客户端本地视图 **`View A`**；
   - 支持从 `ProtocolAndViewSpi<TView>` 采集两份独立权威全量对照视图：
     - **`View B`（断线重登内存全量视图）**：触发内存态重登全量下发（不走磁盘 CBOR 冷反序列化）生成的全量视图；
     - **`View C`（真实持久化冷重载全量视图）**：执行真实 `CborSnappyUtil.compress` → `decompress` 构建全新实体实例（`reloaded != old`）并完成冷加载重建后下发的全量视图。
2. **三态全等裁决与精准差异诊断**：
   - 预言机支持单步联动验证（`dispatchAndVerify`）以及多步连续操作后按需/逐步核验（`dispatchOnly` + `verifyTriStateEquivalence`）；
   - 核验过程依次执行：① 实体内生不变量校验（`assertEntityInvariants`）；② 采集 `View B`；③ 采集 `View C`；④ 校验 `View A == View B == View C`；
   - 一旦检测到任一对视图不等，立即抛出标准 `ArchitectureInvariantError`（不变量码固定为 `CLIENT_VIEW_TRI_STATE_MISMATCH`），诊断摘要清晰标注违背模式（如 `VIEW_A_VS_B_MISMATCH` 指向漏推 Push / 重登漏填，`VIEW_B_VS_C_MISMATCH` 指向持久化漏存）以及具体字段级差异。

### BR-04 商店模块 `0x15` 标杆正反例校准与 Wave 1 合流测试入口
1. **握手锁定测试入口类**：
   - 在 `game/src/test/java/cn/game/games/core/guard/view/ClientViewOraclePlatformTest.java` 落地完整 JUnit 5 回归与校准套件（类名与双轨并行握手文档 2.3 节 100% 一致，供 Wave 1 合流时由 A 轨直接挂入 `arch-guard`）。
2. **商店模块 `0x15` 正反例全覆盖校准**：
   - **正例多步流水线**：在真实 `ShopHandler` + `ShopModule` + `CurrencyModule` + `ItemModule` 上连续执行商店购买（`ShopItemBuyRequest_15000003`）、黑市刷新（`ShopHeishiRefreshRequest_15000005`）、广告开箱（`ShopBoxOpenRequest_15000040`）、通行证相关操作及跨天重置，验证模拟客户端增量折叠视图 `View A`、断线重登全量视图 `View B` 与真 CBOR 冷重载全量视图 `View C` 严格三态全等，且 `ShopModule#checkModuleInvariants()` 全程零违背；
   - **反例 1（漏推增量 Push / 增量折叠漂移）**：故意丢弃或遗漏扣费/状态增量通知（如吞掉 `GoodsUpdatePush_55003501` 或增量响应），预言机 100% 抛出 `CLIENT_VIEW_TRI_STATE_MISMATCH` 并准确定位 `View A != View B`；
   - **反例 2（重登 `buildPlayerAllInfo` 漏填字段）**：模拟重登全量视图构造遗漏同步字段（如漏填 `heishiFreshTimes`、`fundPass` 或 `nextFreeOpenBoxTime`），预言机 100% 抛出 `CLIENT_VIEW_TRI_STATE_MISMATCH`；
   - **反例 3（持久化冷重载丢字段）**：模拟模块字段误标 `transient` 或未进入持久化快照导致冷重载回退，预言机 100% 捕获 `View A == View B` 但 `View B != View C`，抛出 `CLIENT_VIEW_TRI_STATE_MISMATCH`；
   - **反例 4（模块内生不变量违背）**：向 `ShopModule` 注入越界状态（已购次数超过配表上限 `ShopItemQuota`、负已购次数、负黑市刷新次数或通行证重复领奖），验证 `RequestInvariantAuditor#endRequestAndVerify`、`PlayerDataSnapshot#capture` 与 `ProtocolAndViewSpi#assertEntityInvariants` 三处均 100% 拦截并抛出 `MODULE_INVARIANT_VIOLATION`。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 生产与压测环境绝对零开销与 Fail-Closed 保护**：
  - 在 `RunMode.PRODUCTION`、`RunMode.PRESSURE` 或未配置运行模式（`runMode == null`）下：
    1. `RequestInvariantAuditor` 与 `PlayerDataSnapshot#capture` 绝对不调用任何模块的 `BasePlayerModule#checkModuleInvariants()`；
    2. 本服薄适配层（`cn.game.games.core.guard.host.*`）全部入口首行强制校验非生产/非压测模式，违背立即抛出 `IllegalStateException`（Fail-Closed）。
- **EX-02 `ArchitectureInvariantError` 全链路穿透与不变量码标准化**：
  - 若业务模块覆写的 `checkModuleInvariants()` 抛出自定义 `ArchitectureInvariantError`，保持原错穿透；若抛出非 `ArchitectureInvariantError` 的 `AssertionError` 或其他 `RuntimeException`，框架必须统一封装为 `ArchitectureInvariantError("MODULE_INVARIANT_VIOLATION", playerId, summary, cause)`，严禁被 `catch (Exception)` 静默吞没或降级为业务错误码；
  - `ClientViewEquivalenceOracle` 检出三态不等时，统一抛出 `ArchitectureInvariantError("CLIENT_VIEW_TRI_STATE_MISMATCH", entityId, diffSummary)`。
- **EX-03 失败业务请求与未初始化模块边界保护**：
  - 协议执行抛出 `LogicException` 或返回非零错误码时，仍按第一阶段既有规则校验半截发奖与出站奖励上限，不因未进入业务 `Invoker` 或业务拦截前置返回而误触发无关模块检查；仅对已完成初始化（`isInitializedForGuard() == true`）的模块触发 `checkModuleInvariants()`；
  - 冷重载捕获 `View C` 时必须遵循既有沙盒上下文生命周期，并在测试结束 `finally` 中无条件恢复全局虚拟时钟、随机源与沙盒玩家资源，确保零跨测试状态残留。
- **EX-04 多仓物理隔离红线**：
  - 本任务严禁新增、修改或删除 `.ai-workspace/`、`.ai-sop/`、`.ai-stack/` 及 `protocol/` 下的任何文件，不新增任何第三方 Maven 依赖。
- **EX-05 存量业务与既有质量门禁零破坏**：
  - `ShopModule#checkModuleInvariants()` 与 `BasePlayerModule` / `RequestInvariantAuditor` / `PlayerDataSnapshot` 改动不得在 `arch-guard`、`stateful-pbt`、`state-integrity`、`module-acceptance-platform` 任一既有回归套件中引发新增违例或误杀；`ShopModule#buildPlayerAllInfo` 既有协议展示语义保持无损兼容。

---

## 3. 验收标准（AC-*）

- **AC-01 全工程编译与零架构基线新增违例**：
  - `mvn -B -DskipTests compile` 与 `mvn -B -DskipTests test-compile` 全部零错误通过；
  - 既有 `-Profile arch-guard`、`stateful-pbt`、`state-integrity`、`module-acceptance-platform` 全量绿灯通过，且 `arch-guard-baseline.json` 零扩容。
- **AC-02 `BasePlayerModule#checkModuleInvariants()` 双触发点与生产短路验证**：
  - 单元测试验证 `ShopModule` 与自定义测试模块在违背不变量时，于 `RequestInvariantAuditor#endRequestAndVerify`、`PlayerDataSnapshot#capture` 与 `ProtocolAndViewSpi#assertEntityInvariants` 三处均 100% 抛出 `ArchitectureInvariantError("MODULE_INVARIANT_VIOLATION", ...)`；
  - 单元测试验证切换 `RunMode.PRODUCTION` 与 `RunMode.PRESSURE` 后，`RequestInvariantAuditor` 与 `PlayerDataSnapshot#capture` 均零次调用 `checkModuleInvariants()`（计数断言为 `0`），且本服薄适配层入口触发 Fail-Closed 拒绝。
- **AC-03 S8 轻量 SPI 预留与包隔离红线机器校验**：
  - `cn.game.games.core.guard.spi` 完整落地 5 大 SPI 接口与 `ProtocolDispatchResult`；
  - 自动化测试校验 `cn.game.games.core.guard.spi` 与 `cn.game.games.core.guard.view` 下全部非测试引擎类对 `cn.game.games.*` 业务/Handler/配表包 `import` 数量为 `0`。
- **AC-04 `ClientViewEquivalenceOracle` 与商店 `0x15` 正反例全量校准通过**：
  - 定向运行 `cn.game.games.core.guard.view.ClientViewOraclePlatformTest`（经 `.ai-stack/scripts/run-jvm-tests.ps1` 真实 JUnit 5 XML 核验）全部用例 100% 通过：
    1. 真实商店 `0x15` 多步协议流（购买/黑市刷新/开箱/通行证/跨天）三态全等（`View A == View B == View C`）绿灯；
    2. 漏推增量 Push 反例 100% 检出 `CLIENT_VIEW_TRI_STATE_MISMATCH`（`View A != View B`）；
    3. 重登 `buildPlayerAllInfo` 漏填字段反例 100% 检出 `CLIENT_VIEW_TRI_STATE_MISMATCH`；
    4. 冷重载丢字段反例 100% 检出 `CLIENT_VIEW_TRI_STATE_MISMATCH`（`View A == View B && View B != View C`）；
    5. `ShopModule` 越界状态反例 100% 检出 `MODULE_INVARIANT_VIOLATION`。
