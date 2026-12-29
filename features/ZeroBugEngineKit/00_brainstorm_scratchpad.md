# Brainstorm 草稿：`ZeroBugEngineKit`（Wave 1 / S2 — 模块内生不变量、S8 轻量 SPI 预留与客户端三态视图全等预言机）

> 模式：外部已收敛方案直通导入（上游真源：`doc/03_代码质量保障体系专题文档.md` 第七/八章、`doc/03_第七章双轨并行与SPI握手约定.md`）。  
> 轨道归属：工作区 B（Java 引擎轨），独占 `server.git` 与 `.ai-specs/features/ZeroBugEngineKit/`，严禁修改 `.ai-workspace/`、`.ai-sop/`、`.ai-stack/`。

## 已收敛关键决策与源码核对结论

1. **执行档位与范围边界**：
   - S2 触及生产核心基类 `BasePlayerModule`、`RequestInvariantAuditor`、`PlayerDataSnapshot` 及标杆模块 `ShopModule`，按 **T3** 完整流程执行；
   - 不修改 `.ai-workspace/` 下任何脚本、Profile 或 `test-suites/*.json`（Wave 1 合流由工作区 A 统一将 `cn.game.games.core.guard.view.ClientViewOraclePlatformTest` 挂入 `run-arch-guard.ps1` 与 `test-suites/arch-guard.json`）。
2. **标准不变量码（沿用 `ArchitectureInvariantError` 继承 `AssertionError` 穿透纪律）**：
   - `MODULE_INVARIANT_VIOLATION`：`BasePlayerModule#checkModuleInvariants()` 自检违背；
   - `CLIENT_VIEW_TRI_STATE_MISMATCH`：`ClientViewEquivalenceOracle` 检出三态视图（`View A` 增量折叠、`View B` 断线重登内存全量、`View C` 真实持久化冷重载全量）不等。
3. **生产端最小无损接入点核对**：
   - `BasePlayerModule`：新增默认空钩子 `public void checkModuleInvariants() {}`（不新增任何字段，不改变 CBOR 存档结构）；
   - `RequestInvariantAuditor#endRequestAndVerify`：在非生产态且请求成功完成时，遍历玩家全部已初始化模块触发 `checkModuleInvariants()`；在 `FAIL_FAST` 模式下抛 `ArchitectureInvariantError("MODULE_INVARIANT_VIOLATION", ...)`，在 `DEV`/`WARN_ONLY` 模式下复用分桶限频输出 `ERROR` 日志，生产/压测模式首行短路不调用；
   - `PlayerDataSnapshot#capture`：在非生产/非压测态序列化模块快照前触发一次模块内生不变量自检，确保任何待落盘的损坏内存状态无法静默刷库；生产/压测模式绝对不调用；
   - `ShopModule`：覆写 `checkModuleInvariants()`，核验商品购买次数非负且不超过配表限购上限 `ShopItemQuota`、免费开箱次数非负且不超过 `GlobalConst.BoxAdvertNum`、上次免费开箱时间戳非负、黑市刷新次数非负、通行证已领奖励列表非空且无重复 ID。
4. **S8 轻量 SPI 预留与包隔离红线**：
   - `game/src/test/java/cn/game/games/core/guard/spi/`：落地 `ClockAndRngSpi`、`ActorScopeSpi`、`ProtocolDispatchResult`（record）、`ProtocolAndViewSpi<TView>`、`PersistenceAndFaultSpi`、`SwarmConfigSpi`；
   - `game/src/test/java/cn/game/games/core/guard/view/`：落地无业务耦合通用引擎内核 `ClientViewEquivalenceOracle` 与视图折叠器接口，以及握手入口测试类 `ClientViewOraclePlatformTest`；
   - `game/src/test/java/cn/game/games/core/guard/host/`：集中存放本服薄适配实现，首行强制校验 `RunMode != PRODUCTION && RunMode != PRESSURE`；
   - 通用 SPI 与预言机引擎类（排除测试入口 `ClientViewOraclePlatformTest`）严禁 `import cn.game.games.*` 下的任何业务玩法模块、Handler 或配表类，仅允许依赖 JDK 25、JUnit 5、Protobuf 标准 `Message`/`Descriptors`、`ArchitectureInvariantError` 及 `spi`/`view` 自身。
5. **商店模块 `0x15` 客户端视图核对结论**：
   - 核对 `ShopModule#buildPlayerAllInfo` 与 `ShopHandler` 源码：`PlayerAllInfo` 下发 `fundPass`、`heishiFreshTimes`、`nextFreeOpenBoxTime`，资产/道具同步经 `CurrencyModule`（`assets`）与 `ItemModule`（`items`），扣费推送走 `GoodsUpdatePush_55003501`，发奖走业务 `Response.rewards` / `RewardPush_55000501`，商店商品限购列表走按需查询 `ShopItemListRequest_15000001`（`ShopModule#buildPlayerAllInfo` 末尾循环未调用 `addShopGroupItems`，属历史合并游戏代码，不擅自改动其旧协议展示行为）。
   - 因此商店 `0x15` 视图模型覆盖登录全量字段（`assets`、`items`、`fundPass`、`heishiFreshTimes`、`nextFreeOpenBoxTime`）及商店商品购买次数视图，通过 `ShopItemBuyRequest_15000003`、`ShopHeishiRefreshRequest_15000005`、`ShopBoxOpenRequest_15000040`、`ShopFundPassRewardRequest_15000032` 完成完整正反例校准。
