## 设计方案审查结论

审查对象：`.ai-specs/features/ZeroBugEngineKit/06_design_contract.md`
审查对象 sha256：de0d2e46da000314ee0e96f3d73efdfdfa843e4bc15c607e7a2a67f5561f1599
审查轮次：2
审查状态：PASS

> 已与 `00_workflow_state.json` 规范换行归一 SHA-256（`de0d2e46da000314ee0e96f3d73efdfdfa843e4bc15c607e7a2a67f5561f1599`）及工作区原字节 `Get-FileHash -Algorithm SHA256`（`8C811F1F32538CB08767BC2018B66DB7354635041B734425A43D0FA8DDFFD3DF`）核对一致。本次复审仅执行只读文件读取与核验，未修改任何文件。

### 第 1 轮问题复核矩阵

| 轮次 1 级别 | 问题摘要 | 第 2 轮核实状态 | 依据位置 |
|---|---|---|---|
| `MAJOR-1` | `HostClockAndRngAdapter` 与 `PlayerStatefulContext#syncVirtualClockToDateUtil()` 时钟真源分裂/静默覆盖、非原子偏移更新及未复用 `DateUtil.setFixedClock` | **已闭合** | §2.4.2、§2.4.4 `alignClockOnceIfOffsetMode`、`DC-07`、`TW-02`（复用 `DateUtil.addTimeOffsetMillis`、`setFixedClock`/`clearFixedClock`、`isFixedClockActive`；并发门闩前单次对齐） |
| `MAJOR-2` | `ShopClientView` 对 `Asset.Type == 2` 经验资产同时应用 `PlayerExpLevelPush_01100050` 覆写与 `response.rewards` 累加导致双重累加 | **已闭合** | §2.5 `ShopClientView.assets`（记录 `expOverwrittenAssetIds` 并跳过 `expOverwrittenAssetIds.contains(assetId) \|\| Asset.get(assetId).Type == 2`） |
| `MAJOR-3` | `ShopClientView` 跨天 `NewDay` 遗漏 `nextFreeOpenBoxTime` 冷却扣减及 `CurrencyModule` 日切清零项 | **已闭合** | `STM-09`、§2.5 `NewDay 跨天折算锚点`（按 `Δt` 折算剩余秒数并同步 `dailyIntegral` / `DailyPoint`） |
| `MAJOR-4` | `HostProtocolAndViewAdapter#sendProtocolConcurrent` 在存在 Spring `Processor` 时跳过单实体锁却直调 `dispatcher.dispatch`，且缺 Latch 有界超时/中断恢复 | **已闭合** | §2.4.4、`DC-07`（直调 `dispatcher.dispatch` 时一律经 `entityDispatchLocks` 按 `entityId` 串行；`readyLatch` 3s / `doneLatch` 15s 有界超时 + 中断恢复与日志） |
| `MAJOR-5` | §2.5 第 5 条“`fundPassRewardsMap` 空列表”与 `01_server_rules.md`、`DC-04` 及生产源码自相矛盾 | **已闭合** | `STM-09`、§2.5 第 1/5 条、`TW-01`（修正为 `null` 列表引用、含 `null` 元素及重复奖励 ID；正例覆盖合法空列表 `[]`） |
| `MINOR-1` | `ShopModule#checkModuleInvariants` 缺 `ShopItemManager.instance() != null` 判空保护 | **已闭合** | §2.1.4、`DC-04` |
| `MINOR-2` | `RequestInvariantAuditor#verifyModuleInvariants` 未明确 `WARN_ONLY` 多模块遍历、自定义异常在 `WARN_ONLY` 下不中断及 `synchronized (session)` 禁跨线程等待 | **已闭合** | `STM-03`、§2.1.2 第 5～6 条、`DC-02` |
| `MINOR-3` | `HostProtocolAndViewAdapter#sendProtocol` 兜底新建 `VirtualGameClient` 未登记 `GameClientManager` | **已闭合** | §2.4.4、`DC-07`（改为 Fail-Fast 校验 `player.getGameClient() != null`） |
| `MINOR-4` | `FuncOpen`/`LoginFinish` 测试前置、反例 1 资源付费限定、`heishiRefresh` 过滤差异与真 `transient` 模块避开 `RequestInvariantAuditor` 抢先拦截 | **已闭合** | `STM-09`、§2.5、§2.5 第 1/2/4 条、`TW-01`、`TW-02` |
| `MINOR-5` | `DefaultStructuralViewDiffer` 深度/环/带类型键排序/Protobuf `map` 展开排序，及 `ProtocolDispatchResult` 显式拒绝 `null` 元素 | **已闭合** | §2.2、§2.3、`DC-05`、`DC-06` |
| `MINOR-6` | 包隔离测试仅扫 `import` 漏掉 FQN 内联引用、未统一 `org.slf4j.*`、未兼容仓库根与 `game/` 双 cwd | **已闭合** | `INV-05`、§2.2、§2.5 第 7 条、`DR-02`、`TW-01` |
| `MINOR-7` | `PFS-02` 列出 `RewardShowPush_55002501` 且未声明 `GoodsUpdatePush_55003501` 归 `0` 时 `items` 移键 / `assets` 留 `0L` | **已闭合** | 表 3 `PFS-02`、§2.5 `ShopClientView` |

### 发现（按级别）

BLOCKER:
- 无。

MAJOR:
- 无。

MINOR:
- 无。

INFO:
- [§2.5 `NewDay` 跨天折算锚点 / `CurrencyModule.java:53-56`] `CurrencyModule#handleEvent(NewDay)` 无条件调用 `setCount(Asset.dailyIntegral.ID, 0)` 与 `setCount(Asset.DailyPoint.ID, 0)`（会在 `currencyMap` 中写入 `0L` 键，即使此前不存在）。实现 `ShopClientView` 日切折叠时建议直接无条件 `assets.put(Asset.dailyIntegral.ID, 0L)` 与 `assets.put(Asset.DailyPoint.ID, 0L)`（而非先判断 `containsKey`），保证与 `View B` / `View C` 100% 字节级一致。
- [§2.4.2 `HostClockAndRngAdapter` / §2.4.4 `HostProtocolAndViewAdapter`] 若未来 S5/S6 场景同时绑定 `PlayerStatefulContext` 并仅调用偏移式 `HostClockAndRngAdapter#advanceMillis`（未调用 `setFixedTimeMillis`），`alignClockOnceIfOffsetMode()` 仍会按 `statefulContext.virtualClockMillis` 重置 `DateUtil.offsetMillis`。当前契约已明确“严禁混用两套独立真源”并给出固定时钟模式推荐；后续 S5/S6 接入时应按该契约选用单一真源（传 `statefulContext = null`、或用 `setFixedTimeMillis`、或经 `statefulContext.advanceClockTo` 推进）。
- [§2.5 `ShopClientView.assets`] 在跳过经验类资产时，建议对 `Asset.get(assetId)` 判空防极端非法配置 ID 触发异常（常规经 `CurrencyModule#checkConfig` 已保证存在，属实现期稳健性提醒）。
- [沿用第 1 轮环境备注] `PbBuilder.buildGoodsInfo(int, long)`（`PbBuilder.java:170`）强转 `(int)` 与 `PlayerModule#buildPlayerAllInfo`（`PlayerModule.java:310-311`）写 `isFirstLoign = false` 均属历史既有行为；第 2 轮已将货币造数正 `int` 约束写入 §2.5 与 `TW-02`，`ShopClientView` 不含 `firstLogin`，对本任务无影响。

### 专项检查覆盖

- **A1 架构分层与职责边界**：已复核。生产端 4 文件落点最小无损；测试端 `spi/`、`view/`、`host/` 分层清晰，无越层依赖。
- **A2 存储选型、保存模型与命名规范**：已复核。`BasePlayerModule` 零新增字段，CBOR+Snappy 格式零破坏。
- **A3 静态配置、代码生成物与时间/随机源**：已复核。`HostClockAndRngAdapter` 已精确对齐 `DateUtil.java:48-153`（`setFixedClock`/`clearFixedClock`/`isFixedClockActive`/`addTimeOffsetMillis`/`resetTimeOffset`）与 `Rnd.setControlledRandomSeed`；`ShopItemManager.instance()` 已增加判空；未手改生成类。
- **A4 缓存/存储键与命名空间规范**：**N/A**（无新增 Redis/缓存/锁/队列 Key 或表前缀）。
- **A5 协议规范（`proto-rules.md`）**：**N/A（无协议变更）+ 已复核同步契约**。零新增/修改 `.proto`；`PFS-02` `客户端同步契约` 与 `ShopClientView` 已精确对齐 `ShopMsg.proto`、`PlayerMsg.proto`、`RewardMsg.proto`、`CurrencyModule`、`ItemModule` / `AbstractItemModule`。
- **A6 跨模块与多节点/跨服务边界**：已复核。`sendProtocolConcurrent` 单实体锁串行与门闩前单次对齐时钟已闭合；多节点/跨服 RPC 边界 **N/A**（纯单玩家底座）。
- **A7 无损扩展（OCP）与基础设施保护**：已复核。默认空钩子零破坏，`verifyModuleInvariants` 后置于 `verifyDualDomainPersistence`，`GameBaseHandler` / `ShopModule#buildPlayerAllInfo` / `arch-guard-baseline.json` 零修改。
- **B1 契约条款完整性**：已复核。`STM-01..12`、`INV-01..08`、`PFS-01..03`（含非空 `客户端同步契约` 列）、`DC-01..07`、`DR-01..04`、`TW-01..03` 全部完整、相互一致且无占位符，完整覆盖 `01_server_rules.md`（`BR-01..04`、`EX-01..05`、`AC-01..04`）及跨轨握手文档 2.1/2.2/2.3/第 3 节。
- **B2 状态清理覆盖**：已复核。`activeFixedClock` 精确 CAS 卸载、`@AfterEach` / `try-with-resources` 全量还原、`evictEntity` 与 `PlayerStatefulContext#close()` 双向幂等。
- **B3 边界与异常处理**：已复核。全部边界、异常封装/穿透、`WARN_ONLY` 遍历全部违背模块、Latch 超时与中断恢复、`ProtocolDispatchResult` 拒 `null` 元素、`DefaultStructuralViewDiffer` 深度/环/键类型与 Protobuf `map` 展开均已明确且无新引入矛盾。
- **B4 受影响范围明确性**：已复核。4 个生产修改文件 + 15 个测试新增文件均在 `server.git`，零跨仓违规。
- **B5 测试性**：已复核。`TW-01..03` 与 7 类校准用例可执行、可冷重载（`reloaded != oldPlayer`）且规避了既有框架抢先拦截与初始化缺口。
- **B6 类型/策略扩展完成度**：**N/A**（绿场平台底座增强与只读不变量钩子接入，未新增业务类型/枚举/策略处理器或改公共分发路由）。
- **C 通用设计期缺陷模式与 L2/L3 17 项缺陷模式核对**：第 1 轮命中的 `CONCURRENT_REENTRANCY`、`CYCLE_BOUNDARY_MISMATCH`、`REWARD_RESPONSE_MISMATCH`、虚拟时钟真源分裂与 `fundPassRewardsMap` 空列表矛盾全部清零，复审未发现新引入的缺陷模式违背；`CLUSTER/CROSS_SERVICE`、`ROLLING_UPGRADE_OVERWRITE`、`UNTRUSTED_INPUT_OR_CROSS_ACCOUNT` 维持 **N/A**。

### 结论

- **PASS**：无 `BLOCKER`、无 `MAJOR`、无 `MINOR`；第 1 轮全部 5 项 `MAJOR` 与 7 项 `MINOR` 已彻底闭合且未引入新缺陷，仅含 4 条非阻塞 `INFO` 实现期提醒。可进入人工确认 `06_design_contract.md` 环节。

### 独立派发证据（STRICT 工具跑 T3/T4 时必填，防自审冒充独立审查）

- subagent_type：`design-reviewer`（独立只读研究子代理，≠ controller 会话）
- subagent session/run id：`6e454032-85e6-41fe-be01-7caad9ab924a`
- transcript 路径或证据引用：独立子代理工作区目录 `E:\AntigravityProfiles\pro2\.gemini\antigravity\brain\6e454032-85e6-41fe-be01-7caad9ab924a`（由父会话 `74dd4dff-2a44-4726-8b04-9b51d3327e9a` 派发执行第 2 轮复审）
