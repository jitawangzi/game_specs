# 服务端业务与平台规则：`ModuleAcceptancePlatform`（全服功能模块双轨自动化验收与多态配表矩阵扫描平台）

> **功能定位与架构背景**：
> - 在 `GmAndTestPlatform`（批次 A~D）已交付的 `GmDispatcher`、`ProtocolSimulationService`、`VirtualGameClient`、`RequestTraceService`、`PlayerSnapshotService`、`VirtualClockService` 与 `GmWebConsoleServer` 底座之上，构建**运行于 `game` 服务端进程内的模块级双轨自动化验收平台（`ModuleAcceptancePlatform`）**。
> - 解决传统开发中“仅抽单条数据写单测导致多态策略分支漏测”、“策划配表后半段配置错误在线上运行时才触发 NPE/报错”以及“已有黑白盒测试无法在 GM 控制台按模块一键调用和汇总失败卡片”三大痛点。
> - 同时沉淀项目自建独立 Skill 真源（`.ai-workspace/skills/module-acceptance-tester/SKILL.md`），与日常开发主流程（`.ai-sop`）解耦，支持在模块开发完成后按需生成并注册模块专属验收套件，并以**道具模块（`0x0b`）**与**商店模块（`0x15`）**作为首批标杆落地。

---

## 1. 业务需求（BR-*）

### BR-01 进程内双轨模块验收体系与统一套件注册内核（`ModuleAcceptanceEngine` & `InProcessAcceptanceKit`）
1. **双轨测试模型定义**：每个已接入的功能模块在服务端验收引擎与 GM Web 工作台中提供两个正交维度的自动化验收入口（支持单独运行或一键合并运行）：
   - **轨道一：🧪 功能链路契约验收（`CONTRACT` 模式）**：
     - 聚焦**代码逻辑、状态流转与异常边界拦截**：覆盖正向主流程、资源/条件不足拦截、限购/次数/冷却上限拦截、虚拟时钟跨周期（跨天/跨周）重置恢复、以及连续重复请求幂等拦截；
     - 采用少量确定性代表配置，严禁在此模式下自动破除正被测试的业务限制门槛。
   - **轨道二：📊 多态策略 × 配表全集矩阵扫描（`MATRIX_SCAN` 模式）**：
     - 聚焦**纵向多态业务代码分支全覆盖**与**横向正式配置表（`XxxManager.instance().list()`）100% 实例遍历**；
     - 在单条配置的独立沙盒微环内，自动补齐前置资源/道具/代金券、自动满足解锁/购买条件、自动重置限购与冷却门槛，驱动正式协议执行并校验服务端零未预期异常、零 `ERROR` 日志及资源产出/消耗流水守恒。
2. **进程内黑白盒一体化工具包（`InProcessAcceptanceKit`）**：
   - 在 `game` 模块内提供与 `simulationclient` `WhiteBoxTestKit` 语义对齐的进程内验收 API（不反向依赖 `simulationclient` 模块）：支持 `invokeProto`（委托 `ProtocolSimulationService` 捕获回包、推送、Trace 资源流水、错误事件与状态 Diff）、`gm`（委托 `GmDispatcher`）、`resetModules`（调用 `BasePlayerModule#resetForTest`）、`saveSnapshot`/`restoreSnapshot`（委托 `PlayerSnapshotService`）、`inspectModuleField`/`assertModuleFieldEquals`（委托 `PlayerInspectService`）以及虚拟时钟与可控随机源控制。
3. **套件自动发现与注册（`ModuleAcceptanceSuite`）**：
   - 定义标准接口 `ModuleAcceptanceSuite`，声明所属十六进制模块号 `moduleId`（与 `//@MessageModule` 对齐，如 `0x0b`、`0x15`）、模块标识 `moduleKey`、中文名称 `title`、声明的多态分支集合 `declaredBranches`、关联的配置表名集合 `relatedTables`，以及契约用例集与矩阵扫描执行入口；
   - `ModuleAcceptanceEngine` 支持通过 Spring 容器自动扫描发现所有 `@Component` 验收套件，同时支持编程式手动注册以便无 Spring 容器的轻量 JUnit 单元测试直接运行。

### BR-02 沙盒测试角色免落盘虚拟确认与全局副作用静默隔离（`SandboxExecutionGuard`）
1. **专属沙盒玩家号段与内存沙盒角色构造**：
   - 规定自动化验收与配表矩阵扫描固定使用专属沙盒玩家号段：`playerId >= 900_000_000_000L`（`SANDBOX_PLAYER_ID_MIN`）；
   - 自动创建沙盒 `Player` 时，必须完整初始化 `PlayerData`、默认 `Account` 对象（含默认 `sdkPayChannel = "0010"`、`platform = 1`、`version = ""` 等非空属性，防止支付/渠道校验逻辑空指针）、挂载 `VirtualGameClient`，并开启全功能解锁（或按用例动态控制功能开关）。
2. **`PlayerSaveCoordinator` 沙盒虚拟确认与零落盘防死锁机制**：
   - 在 [`PlayerSaveCoordinator`](game/src/main/java/cn/game/games/net/game/helper/PlayerSaveCoordinator.java) 中识别沙盒玩家号段（`playerId >= 900_000_000_000L`）：
     - 沙盒玩家在 `Mutation#close`、`markDirty` 及 `submit` 时，**物理切断向底层 `Writer`（MySQL / Redis）的持久化投递**，并立即在内存临界区内将 `confirmedVersion` 同步推进至最新 `version`、清空 `changes` 与 `dirtyAt`；
     - 确保沙盒玩家无论连续执行多少千条测试、存活多久，均**绝不触发队列满（`QUEUE_FULL`）、绝不触发 5 分钟写保护冻结（`WRITE_PROTECTED`），且在测试收尾调用 `PlayerManager.deletePlayer` -> `PlayerSaveCoordinator.release` 时 `lane.risky()` 恒为 `false`，能够被 100% 干净驱逐释放，零内存泄漏**。
3. **独立分表、全服广播与全局排行榜副作用静默旁路**：
   - **独立分表写库旁路**：在 [`DAO`](game/src/main/java/cn/game/games/util/DAO.java) 异步数据库操作入口识别沙盒玩家实体（如 `Mail`、`Friend` 等 `DbEntity` 或沙盒作用域），在沙盒测试作用域内短路跳过 MySQL 落盘，直接返回成功 Future；
   - **全服跑马灯与跨玩家推送静默**：在 [`PushService`](game/src/main/java/cn/game/games/core/push/PushService.java) 全服广播入口识别沙盒测试作用域（或沙盒触发者），抑制向其他在线玩家下发全服跑马灯；
   - **全局排行榜污染拦截**：在 [`RankService`](game/src/main/java/cn/game/games/net/game/module/rank/RankService.java) 榜单分数更新入口识别沙盒玩家号段（`playerId >= 900_000_000_000L`），直接短路跳过 Redis `ZSET` 写入，严防测试账号虚假高战力污染测试服排行榜。

### BR-03 单用例原子沙盒微环、通用造数破障器与四态精准归因
1. **五阶段单用例原子执行微环（Hermetic Per-Case Micro-Loop）**：
   - 每一条契约用例或每一行配表扫描均独立经历以下 5 个阶段：
     1. **`ARRANGE`（状态基线与造数破障）**：保存/恢复模块基准快照或执行 `SandboxResetter` 轻量模块重置，按需注入资源、道具、条件进度或清零限购/冷却计数；
     2. **`PRE_CHECK`（前置自检）**：校验造数与破障动作本身返回成功且前置状态已就绪；
     3. **`SUT_ACT`（正式业务协议触发）**：通过 `ProtocolSimulationService` 向目标 `Handler` 发送正式 Protobuf 请求，全程开启强制 `Trace` 录制与状态 `Diff` 采集；
     4. **`SUT_VERIFY`（多层语义断言）**：校验协议响应错误码、服务端 `Trace` `errorEvents`、资源增减流水净额（`resourceEvents`）以及服务端模块内存状态字段；
     5. **`TEARDOWN`（强制状态复位）**：在 `finally` 块中无条件回滚/重置受影响模块状态并恢复虚拟时钟与随机源偏移，彻底杜绝前序条目（如塞满背包、升级 VIP、扣光货币）对后续条目的“滚雪球”级联污染。
2. **三大通用造数与破障原语**：
   - **通用消耗补齐器（`CostProvisioner`）**：支持自动解析项目的单维消耗数组 `int[]`（`{id, count, ...}`）、二维阶梯/混合消耗数组 `int[][]`、`ConsumeConfig` ID 以及商店三元组购买参数 `{costType, itemId, count}`：
     - 当 `costType == 1`（或常规资源/道具 ID）时，自动调用 `PlayerHelper.addResources` 补足所需数量；
     - 当 `costType == 2`（RMB 现金直购）时，自动按 `cost[1]` 金额调用 `PlayerHelper.addResources` 注入足额 **`Asset.Vouchers`（代金券，ID=`100023`）**，使 `Player#pay` 走同步代金券抵扣并立即执行 `PaymentCompletion.reward` 发奖，无需外部充值回调。
   - **通用条件满足器（`ConditionSatisfier`）**：给定 `ConditionConfig` ID（或数组），自动读取 `ConditionManager` 并为沙盒玩家满足常见门槛（包括但不限于：提升角色等级 `Asset.playerExp`、提升 VIP 等级 `Asset.VIPExp`、设置主线最高关卡进度 `BattleModule#setMainBattleHighest`、开启全部 `InitialUI` 功能、为需要公会的场景设置沙盒虚拟公会 ID 等）。
   - **分层沙盒重置器（`SandboxResetter`）**：支持毫秒级定向模块反射重置（调用 `BasePlayerModule#resetForTest()` 重置指定模块如 `ShopModule`、`ItemModule`、`CurrencyModule`）与 `PlayerSnapshotService` 命名快照回滚两种模式。
3. **四态结果精准归因（杜绝工具故障混淆为业务 Bug）**：
   - 每个用例或配表行的执行结果状态（`AcceptanceCaseStatus`）严格划分为 5 种（1 种通过 + 4 种失败归因）：
     - **`PASSED`**：前置就绪、协议执行符合预期且全部断言通过；
     - **`PROVISION_FAILED`**：`ARRANGE` 阶段调用 GM 或造数破障器自身报错/抛异常（测试夹具故障）；
     - **`FIXTURE_DEFECT`**：造数指令返回成功，但 `PRE_CHECK` 自检发现状态未生效（测试工具缺陷）；
     - **`SUT_FAILURE`**：前置条件 100% 达标，但 `SUT_ACT` 业务协议抛出未预期异常、产生服务端 `ERROR` 日志事件或返回非预期错误码（**确凿的业务代码或配表数据缺陷**）；
     - **`ASSERTION_FAILED`**：协议返回成功，但 `SUT_VERIFY` 发现资源流水净额不守恒、奖励未发放、实体未销毁或内存状态字段与预期不符（**业务逻辑语义缺陷**）。
   - 自动缺陷类型提示（`defectCategory`）：针对 `SUT_FAILURE` 与 `ASSERTION_FAILED`，根据错误码（如 `config_data_not_found`）与异常堆栈特征自动标注 `[CONFIG_DEFECT]`（疑似配表缺失/引用错误）或 `[CODE_DEFECT]`（疑似代码逻辑/空指针错误）。

### BR-04 多态策略分支覆盖追踪、全量配表汇总报告与单条一键重试
1. **多态策略分支命中追踪（Polymorphic Branch Coverage）**：
   - 验收套件声明本模块包含的多态策略分支清单（例如道具模块的 `ItemUse` 各枚举分支 + `Decompose` 分解分支；商店模块的各 `ShopConfig.Type` 商店类型与直购礼包分支）；
   - 在执行 `MATRIX_SCAN` 遍历全量配表时，记录每条配置实际命中的多态分支键（`branchKey`）；
   - 扫描结束时自动输出各多态分支的命中配置条数、通过数与失败数；若某个已声明的多态分支在遍历完全部正式配表后命中数为 `0`，自动在报告 `warnings` 与分支统计中生成 **`UNCOVERED_BRANCH`（未覆盖多态分支）** 显式告警。
2. **结构化验收报告与单条重试（Single-Case / Single-Row Retry）**：
   - 每次执行输出完整的 `ModuleAcceptanceReport`：包含 `moduleId`、`moduleKey`、`title`、`mode`、`sandboxPlayerId`、`totalCases`、`passedCases`、`failedCases`（按四态失败分类统计）、`branchCoverage`（多态分支命中表）、`failedItems`（失败详情列表，含 `caseId`、`category`、`configTable`、`configId`、`branchKey`、`status`、`defectCategory`、`errorCode`、`errorName`、`message`、`stackExcerpt`、`traceErrors`、`resourceEvents`、`diff`）以及 `elapsedMs`；
   - 支持传入指定 `caseId`（如 `"MATRIX:ItemConfig:20105"` 或 `"CONTRACT:shop_buy_quota_limit"`）单独重跑该条用例或单行配表，实现“修改代码或配表后 1 秒单点复测”。

### BR-05 GM Web 工作台双轨验收 API 与可视化诊断看板
1. **Web 控制台后端 API 扩展（[`GmWebConsoleServer`](game/src/main/java/cn/game/games/net/game/gm/web/GmWebConsoleServer.java) & [`FeatureWorkbenchService`](game/src/main/java/cn/game/games/net/game/gm/web/FeatureWorkbenchService.java)）**：
   - 在 `FeatureWorkbenchService#buildCatalog` 返回的每个模块节点中，附加 `acceptanceSuite` 元数据（`available`、`declaredBranches`、`relatedTables`、`contractCaseCount`），使前端知晓哪些模块已挂载自动化验收套件；
   - 新增 `GET /gm-console/api/workbench/acceptance/suites`：列出全服所有已注册的 `ModuleAcceptanceSuite` 摘要清单；
   - 新增 `POST /gm-console/api/workbench/acceptance/run`：接收 `{"moduleId": 21, "mode": "CONTRACT" | "MATRIX_SCAN" | "ALL", "caseId": "可选单条重试ID", "maxMatrixRows": 0}`，在独立虚拟线程（非阻塞 Vert.x EventLoop）中调度沙盒玩家执行对应验收套件并返回结构化 `ModuleAcceptanceReport` JSON。
2. **Web 工作台前端交互看板（[`workbench.js`](game/src/main/resources/gm-console/workbench.js)）**：
   - 在模块列表卡片与模块工作台详情页顶部，对已注册验收套件的模块展示醒目的 **「🧪 功能契约验收」**、**「📊 全量配表扫描」** 与 **「🚀 一键全量验收」** 按钮；
   - 执行完成后在工作台渲染**可视化验收诊断看板**：
     - 顶部汇总卡片：总用例/配表行数、通过数、业务/配表失败数（`SUT_FAILURE` / `ASSERTION_FAILED`）、夹具异常数（`PROVISION_FAILED` / `FIXTURE_DEFECT`）、总耗时；
     - 多态分支覆盖矩阵条：展示每个多态分支的命中条数与绿/红/黄（0命中告警）状态徽章；
     - 失败条目诊断列表：每张失败卡片展示 `caseId`、配表名与配置 ID、归因标签（`[CONFIG_DEFECT]` / `[CODE_DEFECT]`）、错误码、异常堆栈首帧、Trace 流水摘要，并提供 **「🔄 单条重试」** 按钮。

### BR-06 项目自建独立验收测试生成 Skill（`.ai-workspace/skills/module-acceptance-tester/SKILL.md`）
1. **存储真源与工程边界约束**：
   - 项目自建 Skill 的唯一真源必须存放在 **`.ai-workspace/skills/module-acceptance-tester/SKILL.md`**（随 `.ai-workspace.git` 独立版本控制）；
   - **严禁直接手改 `.agents/` 或 `.ai-sop/` 投影生成目录**，且**不将该 Skill 耦合进 `.ai-sop` 的日常功能开发主流程**，确保日常开发流程不增加任何额外耗时。
2. **Spec 设计文档 + 源码 + 配表“双源交叉比对”与冲突三级裁决机制**：
   - **避免“仅看代码写测试”的同义反复盲区**：若仅按现有源码写断言，当代码漏写某个业务校验或算错公式时，测试会把错误实现当成预期行为放过。因此 Skill 必须规定在读源码前**优先检索 `.ai-workspace/specs/features/` 下与目标模块关联的规格文档**（`01_server_rules.md`、`06_design_contract.md`、`05_test_plan.md`，支持一个模块关联多个主功能或增量维护目录）：
     - 从规格文档提取**“设计意图与业务应该是什么（Why & Should-Be）”**：业务规则（`BR-*`）、边界拦截（`EX-*`）、行为不变量（`INV-*`）、跨天/懒重置设计初衷；
     - 从源码与配表提取**“物理实现目前是什么（As-Is）”**：`*Msg.proto`、`*Handler.java`、`*Module.java`、`*Config.java` / `*Manager.java`。
   - **文档与代码不匹配（Spec-Code Drift）时的三级裁决规则**：
     1. **裁决 A（疑似代码漏实现 / 业务语义违背）**：若文档明确规定了某项业务约束、限购/重置规则或异常拦截（如 `BR-*` / `EX-*`），但代码中缺失或逻辑相反——**测试用例必须坚持按文档的正确业务预期编写断言**，让验收测试在运行时真实暴露 `SUT_FAILURE` / `ASSERTION_FAILED`，并在用例描述中标注 `[SPEC_CODE_MISMATCH: 依据 <Feature>/01_server_rules.md#...]"`，禁止顺从错误代码篡改测试预期；
     2. **裁决 B（技术符号演进 / 历史文档滞后）**：若代码因后续合法技术重构或 T1/T2 维护导致类名、方法签名、协议字段名或配表字段名与旧文档不一致，且最新代码与 `.proto`/配表自洽——**编译调用层面以当前源码与 `.proto` 物理签名为准**（保证测试可编译、可发包），同时在生成报告与代码注释中输出 **`[DOC_DRIFT_WARNING]`（文档漂移提示）**，列明滞后的文档位置与实际代码差异；
     3. **裁决 C（无规格文档的存量老模块）**：若 `.ai-workspace/specs/features/` 下尚无该模块的历史规格文档，自动采用“源码 + 配表 + `.ai-workspace/context/business-logic-pattern.md` 通用业务规范”推导生成用例，不因缺少历史文档而阻塞。
3. **Skill 标准化生成契约**：
   - Skill 文档必须完整定义 AI 为任意游戏功能模块编写 `ModuleAcceptanceSuite` 的四步标准作业程序（SOP）：
     1. **四维上下文盘点（Spec 规格文档 + Proto 协议 + Java 源码 + Excel/XML 配表）**：先匹配 `.ai-workspace/specs/features/` 下相关规格并执行上述“双源交叉比对”，再扫描 `*Msg.proto`、`*Handler.java`、`*Module.java` 与 `*Config.java` / `*Manager.java`，输出《模块验收覆盖与文档差异分析表》；
     2. **轨道一（`CONTRACT`）编写规范**：结合文档 `BR/EX/INV` 与代码分支，基于 `InProcessAcceptanceKit` 编写核心协议的正向闭环、前置条件/余额不足拦截、限购/冷却上限拦截、跨周期重置与幂等校验用例；
     3. **轨道二（`MATRIX_SCAN`）编写规范**：遍历关联 `*Manager.instance().list()` 全量配表，调用 `CostProvisioner`、`ConditionSatisfier` 与模块特定前置准备完成造数破障，发包并断言零服务端错误与资源流水守恒，登记多态分支命中；
     4. **编译与自检验证闭环**：编写配套 JUnit 验证测试并调用 `ModuleAcceptanceEngine` 实测输出报告（含发现的 `[SPEC_CODE_MISMATCH]` 业务缺陷与 `[DOC_DRIFT_WARNING]` 文档漂移清单）。

### BR-07 道具模块（`0x0b`）与商店模块（`0x15`）两大标杆验收套件落地
1. **道具模块验收套件（`ItemModuleAcceptanceSuite`，模块号 `0x0b`）**：
   - **功能契约验收（`CONTRACT`）**：覆盖 `ItemUseRequest_0b000003`（正常使用道具、道具数量不足返回 `resource_not_enough`、非法负数/超限数量参数拦截）与 `ItemSellRequest_0b000007`（正常出售分解可分解道具并获得对应分解产物、道具不足拦截）；
   - **多态配表全集扫描（`MATRIX_SCAN`）**：
     - 遍历 `ItemManager.instance().list()` 全量道具配置；
     - 追踪并覆盖 `ItemUse` 多态枚举分支与 `Decompose` 分解分支：对配置了有效 `ItemUse` 类型的道具，自动注入该道具并发起 `ItemUseRequest_0b000003`；对配置了 `Decompose.length > 0` 的道具，自动注入该道具并发起 `ItemSellRequest_0b000007`，断言无未捕获异常（如 `Decompose.length > 2` 抛出的 `IllegalArgumentException` 或未实现 `ItemType` 抛出的 `LogicException` 被精准捕获并归因为具体配置 ID 的缺陷）且分解产出资源流水净额与 `item.Decompose[0]` / `item.Decompose[1]` 完全一致。
2. **商店模块验收套件（`ShopModuleAcceptanceSuite`，模块号 `0x15`）**：
   - **功能契约验收（`CONTRACT`）**：覆盖 `ShopItemListRequest_15000001`（查询商店商品列表）、`ShopItemBuyRequest_15000003`（正常购买、货币不足拦截、达到 `ShopItemQuota` 限购上限返回 `shop_item_buy_count_max`、重置限购后恢复购买）、`ShopHeishiRefreshRequest_15000005`（黑市免费刷新与超上限拦截）、`MonthCardBuyRequest_15000010`（月卡购买与重复购买 `month_card_repeated` 拦截）、`ShopChapterPacksBuyRequest_15000020`（章节礼包条件满足购买与重复购买 `shop_gift_repeated` 拦截）、`ShopFundPassBuyRequest_15000030` & `ShopFundPassRewardRequest_15000032`（通行证购买与领奖）；
   - **多态配表全集扫描（`MATRIX_SCAN`）**：
     - 遍历 `ShopItemManager.instance().list()` 全量商品配置（以及 `MonthCardManager`、`ChapterPacksManager`、`RechargeManager` 全量配置）；
     - 在单条沙盒微环内：自动将该 `ShopItem` 挂载至沙盒玩家 `ShopModule` 对应商店列表、清零 `itemBuyTimes`、通过 `ConditionSatisfier` 满足 `UnlockCondition` 与 `BuyCondition`（若 `shopId == 17` 自动设置沙盒虚拟公会 ID）、通过 `CostProvisioner` 补足 `PurchaseParameter` 所需货币或 `Asset.Vouchers` 代金券，随后发送 `ShopItemBuyRequest_15000003`（以及月卡/章节礼包/充值购买协议），断言回包 `errorCode == 0`、服务端零 `ERROR` 日志，且当 `ShopItemConfig.Item` 非空时玩家实际获得的奖励资源流水与配表一致。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 生产环境（`RunMode.PRODUCTION`）物理级双重硬阻断**：
  - 在 `RunMode.PRODUCTION` 下，`ModuleAcceptanceEngine` 的所有执行入口（`runSuite`、`runCase`）、`SandboxExecutionGuard` 沙盒创建入口以及 `GmWebConsoleServer` 的 `/gm-console/api/workbench/acceptance/*` 路由必须第一行硬编码阻断，立即返回或抛出 `ErrorMsgEnum.production_gm_not_allow`（错误码 `24`）；
  - 严禁读取任何外部配置开关或参数在生产环境豁免放行。
- **EX-02 非沙盒真实玩家保护与沙盒号段强制隔离**：
  - `ModuleAcceptanceEngine` 执行破坏性重置（`resetModules`）、自动造数或矩阵扫描时，强制校验目标玩家 ID 必须属于沙盒专属号段（`playerId >= 900_000_000_000L`）；
  - 若调用方未传 `playerId` 或传入了 `< 900_000_000_000L` 的常规玩家 ID，引擎必须自动分配/复用专属沙盒玩家实例（如 `900_000_000_001L + moduleId`）执行测试，严禁在常规联调玩家身上清空模块或刷入海量测试道具。
- **EX-03 造数夹具故障隔离与连续 3 次夹具失败熔断器**：
  - 当 `ARRANGE` 阶段发生异常或 `PRE_CHECK` 前置校验未通过时，引擎必须将该用例归因为 `PROVISION_FAILED` 或 `FIXTURE_DEFECT`，停止执行该条目的 `SUT_ACT`，严禁将其误报为业务代码缺陷（`SUT_FAILURE`）；
  - 在 `MATRIX_SCAN` 批量扫描中，若连续 **3 条**配置均发生 `PROVISION_FAILED` 或 `FIXTURE_DEFECT`（说明底层造数工具或公共环境异常），引擎立即触发熔断中止后续条目扫描，并在报告 `warnings` 中明确提示“造数夹具连续 3 次失败触发熔断”，避免产生上千条无效误报。
- **EX-04 单条配置运行时异常隔离与 `finally` 强制沙盒回滚**：
  - 在遍历配表执行 `SUT_ACT` 时，若某行配置触发服务端 `NullPointerException`、`IllegalArgumentException`、`ArrayIndexOutOfBoundsException` 或 `LogicException`，引擎必须完整捕获异常类型、消息、业务代码首帧堆栈（过滤框架反射栈）及 `RequestTraceService` 录制的 `errorEvents`，将该行记为 `SUT_FAILURE`，**继续扫描剩余配表行，绝不中断整次扫描**；
  - 无论单条用例成功、失败或抛出异常，`finally` 块必须无条件执行沙盒状态复位、关闭强制 `Trace` 录制并复位虚拟时钟/随机源。
- **EX-05 未知模块、未知用例 ID 与单次扫描条数上限保护**：
  - 请求未注册验收套件的 `moduleId`、非法 `mode` 或不存在的 `caseId` 时，立即返回 `GmResult.fail(ErrorMsgEnum.request_parameter_error, ...)`；
  - 支持 `maxMatrixRows` 安全上限（默认 `2000` 条），防止异常死循环或超大笛卡尔积耗尽内存；单批次每执行完一个分片（如 50 条）检查中断标志，确保响应迅速、不阻塞 Vert.x EventLoop。

---

## 3. 验收标准（AC-*）

- **AC-01 全工程编译与项目自建 Skill 真源落位验证**：
  - 全工程 `mvn -B -DskipTests compile` 与 `mvn -B -DskipTests test-compile` 编译零错误；
  - `.ai-workspace/skills/module-acceptance-tester/SKILL.md` 已创建且内容完整包含四步生成 SOP、**`.ai-workspace/specs/features/` 规格文档与源码双源交叉比对及三级冲突裁决规则（`[SPEC_CODE_MISMATCH]` vs `[DOC_DRIFT_WARNING]`）**、双轨代码模板与断言规范；`.agents/` 与 `.ai-sop/` 目录下无违规手改文件。
- **AC-02 沙盒玩家免落盘虚拟确认与副作用静默验证**：
  - 单元测试验证沙盒号段玩家（`playerId >= 900_000_000_000L`）在 `PlayerSaveCoordinator` 中连续触发 `beginMutation` 与 `submit` 超过 50 次后：底层数据库 `Writer` 调用次数为 `0`、`status.observedDirty()` 为 `false`、`status.writeProtected()` 为 `false`，且调用 `PlayerManager.deletePlayer(sandboxPlayer)` 可成功返回被删实例并从 `PlayerSaveCoordinator` 彻底释放；
  - 验证沙盒作用域下 `PushService` 全服广播与 `RankService` Redis 排行榜写入被安全静默旁路。
- **AC-03 五阶段微环、通用造数破障器与四态归因熔断验证**：
  - 单元测试验证 `CostProvisioner` 对普通资源及 RMB 直购（自动补 `Asset.Vouchers` 代金券）均能正确补齐并使 `Player#pay` 同步完成；验证 `ConditionSatisfier` 能自动满足等级/关卡/功能开启条件；
  - 验证模拟夹具报错、前置未生效、业务抛 NPE/错误码、以及回包成功但未发奖励四种场景时，引擎分别精准归因为 `PROVISION_FAILED`、`FIXTURE_DEFECT`、`SUT_FAILURE`、`ASSERTION_FAILED`，且连续 3 次夹具失败时准确触发熔断中止后续扫描。
- **AC-04 道具模块（`0x0b`）与商店模块（`0x15`）双轨验收套件实测验证**：
  - 运行 `ItemModuleAcceptanceSuite` 的 `CONTRACT` 与 `MATRIX_SCAN` 模式：验证道具使用与出售契约用例全部通过；验证遍历 `ItemManager` 正式配表时，`ItemUse` 各多态分支与 `Decompose` 分解分支均被扫描覆盖，若正式配表中存在未实现 `ItemType` 或异常配置行能被精准捕获到 `failedItems` 列表中（含具体 `configId` 与错误原因），且前后条目互不污染；
  - 运行 `ShopModuleAcceptanceSuite` 的 `CONTRACT` 与 `MATRIX_SCAN` 模式：验证普通购买、限购拦截、黑市刷新、月卡、章节礼包、通行证契约用例通过；验证遍历 `ShopItemManager` 正式配表购买时所有可购商品均完成微环测试并输出多态分支覆盖统计，支持对任意单条 `caseId` 一键重跑。
- **AC-05 GM Web 控制台验收 API、生产态硬阻断与前端看板验证**：
  - 启动 `GmWebConsoleServer` 集成测试，验证 `GET /gm-console/api/workbench/modules` 包含 `acceptanceSuite` 元数据，`GET /gm-console/api/workbench/acceptance/suites` 返回已注册的 `0x0b` 与 `0x15` 套件，`POST /gm-console/api/workbench/acceptance/run` 可驱动 `CONTRACT`、`MATRIX_SCAN` 及单条 `caseId` 重试并返回完整 `ModuleAcceptanceReport` JSON；
  - 验证在 `RunMode.PRODUCTION` 下调用上述验收 API 或 `ModuleAcceptanceEngine` 均被硬阻断并返回 `ErrorMsgEnum.production_gm_not_allow`；
  - 验证 `workbench.js` 包含双轨验收按钮、多态分支覆盖度徽章、失败详情诊断卡片与单条重试交互逻辑。
