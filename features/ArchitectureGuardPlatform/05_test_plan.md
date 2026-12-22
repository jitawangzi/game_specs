# 测试计划：`ArchitectureGuardPlatform`（零缺陷架构守卫平台 — 第一阶段：编译期静态硬约束与运行时框架自检断言）

- **Feature**: `ArchitectureGuardPlatform`
- **TaskId**: `phase1-compile-and-runtime-guards`
- **Tier**: `T3`（TDD 与旧系统扩展前置测试计划与覆盖矩阵契约）
- **依据需求**: [01_server_rules.md](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/01_server_rules.md)（`BR-01`~`BR-05`、`EX-01`~`EX-05`、`AC-01`~`AC-04`）
- **依据设计**: [06_design_contract.md](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/06_design_contract.md)（`DC-01`~`DC-10`、`DR-01`~`DR-06`、`TW-01`~`TW-05`）
- **影响契约**: [04_change_impact.json](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/04_change_impact.json)
- **设计审查**: [07_design_review.md](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/07_design_review.md)（`PASS_WITH_WARNINGS`，含 `MINOR-1` 实现期防早退挂钩注意点）

---

## 一、 功能点清单

1. **JDK 25 原生 `java.lang.classfile` 静态架构门禁与冻结基线棘轮（`BR-01`、`BR-02`、`EX-04`、`AC-01`、`DC-01`~`DC-03`、`DR-06`、`TW-01`、`INV-ARCH-STATIC-RATCHET`）**：
   - 扫描 `util`、`core`、`game`、`login`、`hotupdate-agent` 五个模块 `target/classes`（缺失或空目录 Fail-Closed 抛 `IllegalStateException`）；
   - 五大确定性规则：`ARCH_FORBIDDEN_API`、`ARCH_STATELESS_SINGLETON`（精确区分单例与 `PlayerActivityManager` 多例）、`ARCH_CROSS_BOUNDARY`（排除 `gm.acceptance` 验收包，放行接口/枚举/Record/纯 DTO）、`ARCH_PERSISTENCE_WIRING`（无参构造、显式非空 `DbEntity#getMapperClass`、独立表字段 `transient`/`@JsonIgnore` 隔离）、`ARCH_PROD_TEST_ISOLATION`；
   - `arch-guard-baseline.json` 精确符号指纹冻结基线（只减不增：`actualCount > maxAllowedCount` 必败、`actualCount < maxAllowedCount` 放行并输出 `[ARCH_BASELINE_SHRINKABLE]`、禁通配符、非法 `@ArchitectureGuardExempt` 阻断）与 `arch-guard` SOP Profile（先全量编译再跑套件）。
2. **`MailboxExecutionScope`（`ScopedValue`）串行域上下文、动态自挂载与字段字节码织入守卫（`BR-03`、`BR-04`、`EX-05`、`AC-02`、`DC-04`~`DC-06`、`DR-01`、`TW-02`、`INV-MAILBOX-SERIAL-OWNERSHIP`）**：
   - 覆盖 `MailboxProcessor`、`InlineSandboxProcessor`、沙盒创建/释放/造数/复位与双轨验收驱动阶段；
   - 优先复用 `HotUpdateInstrumentationBridge`，未预挂载时经 JDK 25 `jdk.attach` 动态自挂载 `DynamicGuardAgentBridge`（`synchronized (INSTALL_LOCK)` + `volatile` 门闩，逐类校验 `isModifiableClass` 并隔离单类异常）；
   - 织入 `BasePlayerModule` 子类（跳过本体、`<init>`、`<clinit>`、`ACC_BRIDGE`，必须织入 `lambda$*`，按声明类完整跳过 7 个基类框架字段）的 `int`/`long`/`double`/`Object` 字段 `PUTFIELD`（硬阻断不可降级）与 `GETFIELD`（`TEST`/`CHECK` 抛错、`DEV` 限频 `ERROR`）；
   - 覆盖无代理降级时的显式写入口归属核验（`PlayerWriteGuard#begin`、`PlayerHelper#addResources`/`delResources`）；
   - 三类框架豁免域：`INIT_AND_LOAD`、`SAVE_SNAPSHOT`（含 `PlayerDataSnapshot`、`SimplePlayer`）、`GM_AND_INSPECT`（含 `PlayerInspectService`、`Player#toGmProto`）。
3. **七段请求链路双域持久化往返闭环对账（`BR-05`、`EX-03`、`AC-03`、`DC-07`、`DC-08`、`DR-02`、`DR-03`、`TW-03`、`INV-REQUEST-PERSISTENCE-AND-REWARD-CLOSURE`）**：
   - 主表 CBOR 域在 `depth == 0` 强制包含子类 `transient`/`@JsonIgnore` 字段，排除框架句柄、`@Deprecated + @JsonIgnore`、备案豁免及 14 项 `LEGACY_TRANSIENT_RUNTIME_FIELDS`、6 个独立表字段；`depth >= 1` 遵守 `MAX_DEPTH=8`、`IdentityHashMap` 环检测、`MAX_ELEMENTS=200` 确定性排序切片、先处理 `Date`/`UUID`/`TemporalAccessor`/`AtomicBoolean`/`Optional` 值类型再兜底 `<opaque:...>` 及跳过 `transient`/`@JsonIgnore`；
   - 主表变更发生在 `PlayerWriteGuard` 之外（`session.isWriteGuardEntered() == false`）时触发拦截；
   - 独立分表 `DbEntity` 域按 `defaultDbMapperClass()` 对应 `Mapper` 精准比对 `DAO` 写意图（含沙盒号段玩家，兼容混合模块与纯只读查询）。
4. **回包 `RewardInfo` 账本守恒、`RewardPush` 作用域抵扣、系统/内部协议豁免、嵌套重入与早退错误码（`BR-05`、`EX-03`、`AC-03`、`DC-07`、`DC-09`、`DR-04`、`TW-04`、`INV-REQUEST-PERSISTENCE-AND-REWARD-CLOSURE`）**：
   - `RewardMsg.proto` 全部 20 个 `RewardInfo` 字段归一化；
   - `GameClient#sendProtocol` 在早退 `return true` 之前记录非零 `errorCode`（含 `PlayerErrorPush_01000099`）；
   - 仅在 `eventDispatchDepth == 0` 时用 `RewardPush_55000501` 与 `RewardShowPush_55002501` 抵扣 `unnotifiedDirectLedger`；
   - 重复 `seq` 缓存重放由 `invokerEntered == false` 精准放行；
   - 真实验证 4 个生命周期协议（`PlayerLoginRequest_01000001`、`PlayerReconnecRequest_01000065`、`PlayerHeartbeatRequest_01000005`、`PlayerLogoutRequest_01000003`）、3 类内部/管理处理器（`0x7d` `ServerHandler`、`0x77` `GmBaseHandler`、`0x6f` `TestHandler`）豁免及嵌套分发重入保护（`ACTIVE_SESSION.get() != null` 时返回 `null`）。
5. **`ArchitectureInvariantError` 五大执行边界零盲区防吞（`EX-02`、`AC-02`、`AC-03`、`DC-10`、`TW-04`）**：
   - `BaseHandler`/`GameBaseHandler`、`MailboxProcessor#processTask`（禁重试）、`ProtocolSimulationService#invoke`（`completeExceptionally` + `ExecutionException` 解包 + 保留首个根因 `invariantError`）/`#invokeConcurrent`（`AtomicReference` 回抛）/`#captureSnapshotSafe`、`AcceptanceContext`/`ModuleAcceptanceEngine`、`Player#handleFail`（护住 `GuildHandler` 10 处 `catch (Throwable)`）与 `FuncModule#gmUnlockAllFuncs`。
6. **`PRODUCTION`/`PRESSURE` 物理短路、空白 `server.run.mode` 防护与存量协议/验收套件回归（`EX-01`、`AC-03`、`AC-04`、`DC-05`、`DC-07`、`DR-05`、`TW-05`、`INV-PROD-PRESSURE-ZERO-OVERHEAD`）**：
   - 生产/压测态首行物理短路（零系统属性绕过），空白字符串 `server.run.mode` 不抛 `IllegalArgumentException`，`WARN_ONLY` 不降级非生产态 `PUTFIELD` 硬阻断；
   - 旧分发代表协议表征回归（`TC-AGP-07`，改生产代码前先绿，遵循 `ShopModule` 监听自然日 `EventTypeEnum.NewDay` 的真实旧行为，不先查 `ShopItemListRequest_15000001` 直写 `ShopItemBuyRequest_15000003` + `GuildDonateRequest_40000067` + `MailListRequest_12000001` + `CborSnappyUtil.decompress` 冷重载）；
   - `FAIL_FAST` 激活态下已注册存量双轨验收套件进程内回归（`TC-AGP-08`），以及任务级 8 个 SOP Profile 门禁核对。

---

## 二、 覆盖矩阵与任务级门禁说明

### 2.1 状态流转与关键保护链路

```mermaid
flowchart TD
    Entry["GameBaseHandler#dispatch / ProtocolSimulationService#invoke"] --> ModeGate{"RunMode == PRODUCTION/PRESSURE?"}
    ModeGate -->|Yes| ShortCircuit["物理短路: DISABLED, 零织入/零快照/零开销"]
    ModeGate -->|No| Scope["MailboxExecutionScope.CURRENT_ENTITY_ID 绑定"]
    Scope --> Before["beforeMain + beforeStandalone 快照 (GM_AND_INSPECT)"]
    Before --> InvokeCheck{"needProcess && checkExt?"}
    InvokeCheck -->|No (dup seq)| ReplayExit["invokerEntered=false, 直接放行清理"]
    InvokeCheck -->|Yes| Invoker["markInvokerEntered + invoker.invoke (PUTFIELD/GETFIELD 守卫)"]
    Invoker --> Outbound["GameClient#sendProtocol (早退前记录 errorCode / Push 抵扣 / Response 奖励)"]
    Outbound --> Verify{"errorCode == 0 且非异常?"}
    Verify -->|Yes| DualCheck["主表 CBOR 冷读往返 + 独立表 Mapper DAO 核验 + RewardInfo 双向守恒"]
    Verify -->|No| Clean["finally: 清理 ACTIVE_SESSION, 若命中 ArchitectureInvariantError 原样穿透"]
    DualCheck -->|违背| Enforce["FAIL_FAST 抛 ArchitectureInvariantError / DEV 限频 ERROR"]
    Enforce --> Clean
    DualCheck -->|通过| Clean
```

### 2.2 覆盖矩阵与自动化载体映射

| Case ID | 覆盖需求条款 (`01`) | 覆盖设计条款 (`06`) | 不变量 (`04`) | 优先级 | 测试类型 | 自动化载体 (`automationCarrier`) |
|---|---|---|---|---|---|---|
| `TC-AGP-01` | `BR-01`, `BR-02`, `EX-04`, `AC-01` | `DC-01`, `DC-02`, `DC-03`, `DR-06`, `TW-01` | `INV-ARCH-STATIC-RATCHET` | P0 | `FUNCTIONAL`, `NEGATIVE`, `BOUNDARY` | `game/src/test/java/cn/game/games/core/guard/arch/ArchitectureGuardSuiteTest.java#testFiveStaticRulesBaselineRatchetAndFailClosed` |
| `TC-AGP-02` | `BR-03`, `BR-04`, `EX-05`, `AC-02` | `DC-04`, `DC-05`, `DC-06`, `DR-01`, `TW-02` | `INV-MAILBOX-SERIAL-OWNERSHIP` | P0 | `FUNCTIONAL`, `NEGATIVE`, `BOUNDARY`, `CONCURRENCY` | `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testMailboxScopeDynamicAttachLambdaWeavingAndExemptions` |
| `TC-AGP-03` | `BR-05`, `EX-03`, `AC-03` | `DC-07`, `DC-08`, `DR-02`, `DR-03`, `TW-03` | `INV-REQUEST-PERSISTENCE-AND-REWARD-CLOSURE` | P0 | `FUNCTIONAL`, `NEGATIVE`, `BOUNDARY`, `COMPATIBILITY` | `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testDualDomainPersistenceClosureFrozenWhitelistAndStandaloneMapper` |
| `TC-AGP-04` | `BR-05`, `EX-03`, `AC-03` | `DC-07`, `DC-09`, `DR-04`, `TW-04` | `INV-REQUEST-PERSISTENCE-AND-REWARD-CLOSURE` | P0 | `FUNCTIONAL`, `NEGATIVE`, `BOUNDARY`, `IDEMPOTENCY` | `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testRewardLedgerConservationPushDeductionErrorPushAndReplay` |
| `TC-AGP-05` | `EX-02`, `AC-02`, `AC-03` | `DC-10`, `TW-04` | `INV-MAILBOX-SERIAL-OWNERSHIP`, `INV-REQUEST-PERSISTENCE-AND-REWARD-CLOSURE` | P0 | `NEGATIVE`, `CONCURRENCY`, `RECOVERY` | `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testArchitectureInvariantErrorNeverSwallowedAcrossAllFiveBoundaries` |
| `TC-AGP-06` | `BR-04`, `BR-05`, `EX-01`, `AC-04` | `DC-05`, `DC-06`, `DC-07`, `DR-05`, `TW-05` | `INV-PROD-PRESSURE-ZERO-OVERHEAD`, `INV-MAILBOX-SERIAL-OWNERSHIP` | P0 | `COMPATIBILITY`, `NEGATIVE`, `PERFORMANCE` | `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testProductionAndPressureShortCircuitAndPutfieldHardBlock` |
| `TC-AGP-07` | `BR-05`, `EX-03`, `AC-03` | `DC-08`, `DR-03`, `DR-05`, `TW-05` | `INV-REQUEST-PERSISTENCE-AND-REWARD-CLOSURE` | P0 | `CHARACTERIZATION`, `FUNCTIONAL`, `COMPATIBILITY`, `STATE_TRANSITION` | `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testLegacyProtocolCharacterizationBypassQueryAndColdReload` |
| `TC-AGP-08` | `BR-01`, `BR-05`, `AC-01`, `AC-03`, `AC-04` | `DC-03`, `DR-05`, `TW-05` | `INV-REQUEST-PERSISTENCE-AND-REWARD-CLOSURE`, `INV-MAILBOX-SERIAL-OWNERSHIP` | P0 | `INTEGRATION`, `COMPATIBILITY` | `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testRegisteredAcceptanceSuitesUnderFailFast` |

### 2.3 任务级 SOP `Task Run` 验证门禁清单（独立于单个 JUnit 方法载体）

以下 8 个 Profile 在全部代码实现完毕后由 controller 通过 `ai-sop.ps1 Task -Operation Run` 依次执行留证（含核实 `game/pom.xml` 全局 `-Dserver.run.mode=TEST` 对既有 suites 的影响），不在单个 JUnit 方法内递归断言：

1. `compile`（生产代码全模块编译）
2. `compile-tests`（测试代码全模块编译）
3. `arch-guard`（经 `.ai-workspace/scripts/run-arch-guard.ps1` 先全量编译再跑 `ArchitectureGuardSuiteTest,RuntimeArchitectureGuardTest`）
4. `module-acceptance-platform`（双轨验收平台既有回归）
5. `state-integrity`（玩家保存快照与支付幂等回归）
6. `first-charge-calibration`（在线首充分支校准回归）
7. `workspace-syntax`（脚本与 Profile Schema 语法校验）
8. `workspace-contract`（工作区文档/锚点/契约校验）

> **集合枚举与路径说明**：本阶段为静态与运行时架构守卫基础设施（不新增业务配表商品/任务集合）。`TC-AGP-01`~`TC-AGP-08` 全部为路径 A 进程内 JUnit 5 方法；路径 B 真服联调不适用于本纯底层 `T3` 任务（未改动业务协议/配表/GM 测试台）。

---

## 三、 详细测试用例定义（`TC-AGP-01` ~ `TC-AGP-08`）

### TC-AGP-01 静态字节码架构门禁五大确定性规则、缺失目录 Fail-Closed 与冻结基线棘轮正反例验证
<!-- meta: { "id": "TC-AGP-01", "title": "静态字节码架构门禁五大确定性规则、缺失目录 Fail-Closed 与冻结基线棘轮正反例验证", "covers": ["BR-01", "BR-02", "EX-04", "AC-01", "DC-01", "DC-02", "DC-03", "DR-06", "TW-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/arch/ArchitectureGuardSuiteTest.java#testFiveStaticRulesBaselineRatchetAndFailClosed" } -->
- **覆盖维度**：静态门禁规则精度、子规则全覆盖、缺失目录 Fail-Closed、冻结基线棘轮比对与非法豁免拦截
- **Setup**:
  - 确认 `util`、`core`、`game`、`login`、`hotupdate-agent` 五个模块已完成生产类编译（`target/classes` 非空）；
  - 加载受控冻结基线 `game/src/test/resources/arch-guard-baseline.json`；
  - 使用 JDK 25 `java.lang.classfile.ClassFile.of().build(...)` 在临时目录合成覆盖五大规则及关键子规则的样本：
    1. `ARCH_FORBIDDEN_API`（`System.currentTimeMillis`、`new Date()`、`System.out`、`printStackTrace`、`new Thread`、`CompletableFuture.thenAccept` 违规样本）；
    2. `ARCH_STATELESS_SINGLETON`（可变非 `final` 实例字段单例违规样本 + 模拟 `PlayerActivityManager` 非单例多例合规样本）；
    3. `ARCH_CROSS_BOUNDARY`（`cn.game.games.net.game..` 引用有状态跨服管理器违规样本 + 接口/枚举/Record/纯 DTO 与 `gm.acceptance..` 排除合规样本）；
    4. `ARCH_PERSISTENCE_WIRING`（缺无参构造的 `BasePlayerModule`、未覆写或恒返 `null` 的 `DbEntity#getMapperClass`、以及独立表模块未标 `transient`/`@JsonIgnore` 的 `DbEntity` 字段违规样本）；
    5. `ARCH_PROD_TEST_ISOLATION`（非 `gm` 包引用 `GmDispatcher`/`TestHelper` 违规样本）；
    6. 空白/未备案 `@ArchitectureGuardExempt` 注解样本与带 `*` 通配符的损坏基线 JSON；
    7. 棘轮正反例基线（`actualCount > maxAllowedCount` 超限场景与 `actualCount < maxAllowedCount` 可收紧场景）。
- **When**:
  - 对全工程 5 模块真实 `target/classes` 执行 `ArchitectureBytecodeScanner` 与 `FrozenBaselineStore` 棘轮比对；
  - 对缺失/空 `target/classes` 目录执行扫描；
  - 对上述合成违规/合规样本、棘轮超限/可收紧场景、空白豁免类与损坏基线逐一执行扫描与加载校验。
- **Then**:
  - protocol: 纯静态字节码扫描，无对外网络协议（`N_A`）
  - serverState: 5 模块真实扫描新增违规数为 `0`；5 个 `GuardRuleId` 及其子规则合成违规检出率 100% 且输出精确 `ownerClass`、`memberSignature`、`targetSymbol` 与修复提示；多例 `PlayerActivityManager`、`gm.acceptance..` 与接口/枚举/Record/纯 DTO 样本零误报
  - sideEffects: 缺失或空目录必抛 `IllegalStateException`；`actualCount > maxAllowedCount` 必失败；`actualCount < maxAllowedCount` 放行并产生 `[ARCH_BASELINE_SHRINKABLE]` 提示；空白/未备案 `@ArchitectureGuardExempt` 与含 `*` 通配符基线必 Fail-Closed 失败；冻结基线不会被运行期自动扩容写回
  - regression: `arch-guard-baseline.json` 全部记录 `maxAllowedCount >= 1` 且不含通配符
- **Cleanup**:
  - 清理临时目录中的合成 `.class` 文件与临时 JSON 文件

### TC-AGP-02 `MailboxExecutionScope` 动态自挂载强自检、`lambda$*` 闭包、无代理降级与三类豁免域验证
<!-- meta: { "id": "TC-AGP-02", "title": "MailboxExecutionScope 动态自挂载强自检、lambda$* 闭包、无代理降级与三类豁免域验证", "covers": ["BR-03", "BR-04", "EX-05", "AC-02", "DC-04", "DC-05", "DC-06", "DR-01", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testMailboxScopeDynamicAttachLambdaWeavingAndExemptions" } -->
- **覆盖维度**：`ScopedValue` 绑定、动态自挂载并发安全、`lambda$*` 与 Category-2 双槽位栈平衡、读写分级、显式写入口降级保护与框架豁免域
- **Setup**:
  - 在 `RuntimeArchitectureGuardTest` 首行调用 `ModuleMailboxGuardInstaller.installIfEligible()` 并断言 `isBytecodeGuardInstrumented() == true`；
  - 构建包含 `int`、`long`、`double`、`String` 字段及内部 `lambda$*` 修改方法的合成 `BasePlayerModule` 子类（已完成初始化 `initial=true`、`playerId > 0`）；
  - 准备所属玩家邮箱线程、另一玩家邮箱线程、未绑定线程以及 `INIT_AND_LOAD` / `SAVE_SNAPSHOT` / `GM_AND_INSPECT` 三类豁免域（覆盖 `PlayerDataSnapshot`、`SimplePlayer`、`PlayerInspectService`、`Player#toGmProto`）。
- **When**:
  - 并发多线程调用 `ModuleMailboxGuardInstaller.installIfEligible()` 验证幂等门闩；
  - 在所属邮箱、`MailboxProcessor` 虚拟线程邮箱及 `InlineSandboxProcessor` 下读写四类型字段与 `lambda$*`；
  - 在未绑定线程与跨玩家邮箱内分别执行普通方法与 `lambda$*` 对四类型字段的 `PUTFIELD`/`GETFIELD`；
  - 在 `TEST`、`CHECK`、`DEV` 模式下对比 `GETFIELD` 与 `PUTFIELD` 裁决行为；
  - 验证无代理降级显式写入口核验 `ModuleFieldAccessGuard.verifyExplicitMutationOwnership`（经 `PlayerWriteGuard#begin`、`PlayerHelper#addResources`/`delResources`）在跨玩家/未绑定线程下正确拦阻；
  - 分别在 `INIT_AND_LOAD`、`SAVE_SNAPSHOT`、`GM_AND_INSPECT` 豁免域内执行跨线程访问并访问基类 7 个框架字段（`log`/`player`/`playerId`/`defaultDbMapperClass`/`defaultSelectMethodName`/`tableCount`/`initial`）。
- **Then**:
  - protocol: 纯串行域与字节码守卫测试，不涉及业务协议回包（`N_A`）
  - serverState: `isBytecodeGuardInstrumented() == true`；所属邮箱与并发挂载下 `int`/`long`/`double`/`String` 读写值与栈平衡 100% 正确；基类 7 框架字段不触发误报
  - sideEffects: 跨线程/跨玩家 `PUTFIELD`（含 `lambda$*`）在 `TEST`/`CHECK`/`DEV` 下 100% 抛出 `ArchitectureInvariantError("MAILBOX_WRITE_VIOLATION", ...)`；跨线程/跨玩家 `GETFIELD` 在 `TEST`/`CHECK` 下抛 `MAILBOX_READ_VIOLATION`，在 `DEV` 下仅记限频 `ERROR` 日志；显式写入口 `verifyExplicitMutationOwnership` 在越界时抛错；三类豁免域内零误报
  - regression: `ScopedValue` 词法退栈后 `currentEntityId()` 与 `currentExemption()` 立即恢复 `null`
- **Cleanup**:
  - `finally` 复位系统属性 `game.guard.enforcement` 与 `ServerContext` `RunMode`

### TC-AGP-03 双域持久化往返闭环、14 项冻结白名单、嵌套遍历边界、写保护门禁与独立表 Mapper 核验
<!-- meta: { "id": "TC-AGP-03", "title": "双域持久化往返闭环、14 项冻结白名单、嵌套遍历边界、写保护门禁与独立表 Mapper 核验", "covers": ["BR-05", "EX-03", "AC-03", "DC-07", "DC-08", "DR-02", "DR-03", "TW-03"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testDualDomainPersistenceClosureFrozenWhitelistAndStandaloneMapper" } -->
- **覆盖维度**：主表 CBOR 冷读往返、误标 `transient`/`@JsonIgnore` 拦截、冻结白名单、`MAX_DEPTH=8`/环检测/`MAX_ELEMENTS=200`/值类型保真、非 `PlayerWriteGuard` 主表修改拦截、混合模块与独立表核验
- **Setup**:
  - 构造：① 修改未备案 `transient`/`@JsonIgnore` 字段的测试常规模块与混合模块；② 含 `LEGACY_TRANSIENT_RUNTIME_FIELDS` 字段（`AbstractItemNoStackModule#id_items`、`BattleModule` 单局字段、`FriendModule#myApplications`）与嵌套 POJO `transient` 字段（`PlayerActivityManager#player`、`Mail#attachmentList`）的模块；③ 含深度 `>8` 链条、自引用环、超过 `200` 元素的无序 `Map`/`Set` 以及 `Date`/`UUID`/`TemporalAccessor`/`AtomicBoolean`/`Optional` 值对象的测试模块；④ 模拟 `GuildModule` 混合模块（仅改主表字段不改 `guildJoin`）；⑤ 修改独立表 `DbEntity` 字段的测试模块（含沙盒号段 `playerId >= 900_000_000_000L`）；⑥ 不开启 `PlayerWriteGuard` 的主表修改反例与纯只读 `MailListRequest_12000001`/`GuildInfoRequest_40000021` 正例。
- **When**:
  - 经 `GameBaseHandler` / `RequestInvariantAuditor` 触发 `invokerEntered=true` 且 `errorCode=0` 的双域审计；
  - 对主表变更模块执行 `CborSnappyUtil.compress` -> `CborSnappyUtil.decompress` 冷读对比；
  - 分别验证无 `PlayerWriteGuard`（`isWriteGuardEntered() == false`）的主表变更、独立表漏调 `DAO` 写方法、以及已调 `DAO`（含沙盒短路前登记）的独立表修改。
- **Then**:
  - protocol: 合规请求（`MailListRequest_12000001`、`MailReceiveRequest_12000005`、`GuildInfoRequest_40000021`、`GuildDonateRequest_40000067`）正常返回无异常
  - serverState: 未备案 `transient`/`@JsonIgnore` 业务字段修改触发 `PERSISTENCE_ROUNDTRIP_MISMATCH`；`isWriteGuardEntered() == false` 的主表修改被拦截；独立表 `DbEntity` 修改且未调关联 `Mapper` 的 `DAO` 写方法触发 `STANDALONE_TABLE_UNPERSISTED_MUTATION`；`depth >= 1` 嵌套遍历正确产出 `<maxDepth>`、`<circular:...>`、`_truncated` 确定性切片，且 `Date`/`UUID`/`TemporalAccessor`/`AtomicBoolean`/`Optional` 未被误标 `<opaque:...>`
  - persistenceColdReload: 对合规主表变更模块执行 `CborSnappyUtil.decompress` 冷读重建后状态快照与内存一致；`LEGACY_TRANSIENT_RUNTIME_FIELDS`、嵌套 POJO `transient` 字段、混合模块纯主表变更及只读 `MailListRequest_12000001`（含 `Mail#getAttachmentList()` 懒解析）零误报
  - sideEffects: `RequestAuditSession` 在 `finally` 彻底移除，沙盒写库意图在短路前正确记录且真实落库为 0
  - regression: 不破坏 `BasePlayerModule#inspectState` 原有 GM 探查行为
- **Cleanup**:
  - 清理临时沙盒玩家与线程会话

### TC-AGP-04 回包 `RewardInfo` 守恒、两类推送抵扣、早退错误码、系统/内部协议豁免、嵌套重入与重复 `seq` 防误报
<!-- meta: { "id": "TC-AGP-04", "title": "回包 RewardInfo 守恒、两类推送抵扣、早退错误码、系统/内部协议豁免、嵌套重入与重复 seq 防误报", "covers": ["BR-05", "EX-03", "AC-03", "DC-07", "DC-09", "DR-04", "TW-04"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testRewardLedgerConservationPushDeductionErrorPushAndReplay" } -->
- **覆盖维度**：20 字段奖励归一化、伪造/超额/漏填双向校验、两类推送抵扣、事件深度隔离、`MINOR-1` 早退前捕获、系统/内部协议豁免、嵌套分发重入与重复 `seq` 重放
- **Setup**:
  - 准备覆盖 `ItemUseRequest_0b000003`、`ItemSellRequest_0b000007`、`ShopHeishiRefreshRequest_15000005` 及含 `!isMirrorToRealClient()` 早退分支的 `GameClient` 模拟夹具；
  - 准备 4 个生命周期豁免协议（`PlayerLoginRequest_01000001`、`PlayerReconnecRequest_01000065`、`PlayerHeartbeatRequest_01000005`、`PlayerLogoutRequest_01000003`）与 3 类内部/管理处理器（`0x7d` `ServerHandler`、`0x77` `GmBaseHandler`、`0x6f` `TestHandler`）。
- **When**:
  - 场景 A：未调 `PlayerHelper.addResources` 直接在 `Response` 填入伪造或超额 `RewardInfo`；
  - 场景 B：`addResources(..., notify=false)` 发奖后未推送且漏填定义了 `RewardInfo` 字段的 `Response`；
  - 场景 C：批量 `addResources(..., notify=true)` 触发 `eventDispatchDepth == 0` 的 `RewardPush_55000501` 以及 `RewardShowPush_55002501`；
  - 场景 D：`eventDispatchDepth > 0` 期间推送同物品 ID 的 `RewardPush_55000501`，但主链路 `notify=false` 奖励未填入主响应；
  - 场景 E：Handler 调用 `client.sendProtocol(PlayerErrorPush_01000099, errCode)` 非零早退（未抛 `LogicException`）；
  - 场景 F：重复 `seq` 触发 `GameClient#needProcess` 缓存重放（`invokerEntered == false`）；
  - 场景 G：对 4 个生命周期协议及 `0x7d`（`ServerHandler`）、`0x77`（`GmBaseHandler`）、`0x6f`（`TestHandler`）调用 `RequestInvariantAuditor.beginRequest`，并在活跃外层会话内嵌套再次调用 `beginRequest`。
- **Then**:
  - protocol: 场景 A 抛 `REWARD_RESPONSE_EXCEEDS_LEDGER`；场景 B 与场景 D 抛 `REWARD_RESPONSE_OMITTED`；场景 C（两类推送）、E、F 均零误报放行
  - serverState: `!isMirrorToRealClient()` 早退路径下 `session.lastErrorCode`、`RewardPush`/`RewardShowPush` 抵扣与业务 `Response` 奖励仍 100% 准确采集；`RewardMsg.proto` 20 项 `RewardInfo` 子字段归一化无遗漏；场景 G 中 4 个生命周期协议、`0x7d`/`0x77`/`0x6f` 处理器及嵌套重入 `beginRequest` 全部返回 `null`
  - sideEffects: `eventDispatchDepth` 在 `try ... finally` 精确复位为 `0`；外层会话仅在最外层退出时清理；`DEV`/`WARN_ONLY` 下仅输出结构化 `ERROR` 日志不中断
  - regression: `PlayerHelper.addResources` 真实入账行为与原版 100% 一致
- **Cleanup**:
  - 复位 `ACTIVE_CAPTURE`、`ACTIVE_SESSION`、`eventDispatchDepth`、`DEV`/`TEST` 运行模式

### TC-AGP-05 `ArchitectureInvariantError` 五大执行边界零盲区防吞验证
<!-- meta: { "id": "TC-AGP-05", "title": "ArchitectureInvariantError 五大执行边界零盲区防吞验证", "covers": ["EX-02", "AC-02", "AC-03", "DC-10", "TW-04"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testArchitectureInvariantErrorNeverSwallowedAcrossAllFiveBoundaries" } -->
- **覆盖维度**：异常穿透、禁重试、异步 `completeExceptionally`（保留首个根因 `invariantError`）、并发 `AtomicReference` 与 `catch (Throwable)` 防吞
- **Setup**:
  - 准备主动抛出 `ArchitectureInvariantError`（含直接抛出与原因链包装）的受控测试桩；
  - 搭建覆盖全部 5 大边界的测试夹具：`BaseHandler`/`GameBaseHandler`、`MailboxProcessor#processTask`（配带重试 `ErrorHandler`）、`ProtocolSimulationService#invoke`（真实异步邮箱，含前置快照与后置快照均抛错时验证保留首个根因）、`#invokeConcurrent`（多虚拟线程）、`#captureSnapshotSafe`、`AcceptanceContext`/`ModuleAcceptanceEngine`、`Player#handleFail(Message, Throwable)`（模拟 `GuildHandler` `catch (Throwable)`）以及 `FuncModule#gmUnlockAllFuncs`。
- **When**:
  - 依次经五大执行边界触发 `ArchitectureInvariantError` 并捕获抛出异常、日志及任务/报告状态。
- **Then**:
  - protocol: `BaseHandler`/`GameBaseHandler` 不将 `ArchitectureInvariantError` 转换为业务错误码；`ProtocolSimulationService#invoke` 在 `completeExceptionally` 后立即解包重抛首个 `invariantError` 绝不挂起超时
  - serverState: `MailboxProcessor` 跳过重试策略直接 `failTask`；`ProtocolSimulationService#invokeConcurrent` 绝不返回 `ok: true` 而是原样重抛首个不变量错误；`AcceptanceContext` 硬归因 `ASSERTION_FAILED`（含 `[ARCHITECTURE_INVARIANT_VIOLATION]`）；`ModuleAcceptanceEngine` 向上重抛绝不吞入 `warnings`
  - sideEffects: `Player#handleFail` 与 `FuncModule#gmUnlockAllFuncs` 记录含 `playerId` 的 `ERROR` 完整堆栈并原样重抛
  - regression: 普通 `LogicException` 仍由 `BaseHandler` 正常转换为业务错误码，不影响原有重试与错误码语义
- **Cleanup**:
  - 关闭临时邮箱处理器与并发虚拟线程夹具

### TC-AGP-06 `RunMode.PRODUCTION` 与 `RunMode.PRESSURE` 物理短路、空白模式串防护与 `PUTFIELD` 不可降级回归验证
<!-- meta: { "id": "TC-AGP-06", "title": "RunMode.PRODUCTION 与 RunMode.PRESSURE 物理短路、空白模式串防护与 PUTFIELD 不可降级回归验证", "covers": ["BR-04", "BR-05", "EX-01", "AC-04", "DC-05", "DC-06", "DC-07", "DR-05", "TW-05"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testProductionAndPressureShortCircuitAndPutfieldHardBlock" } -->
- **覆盖维度**：生产/压测态物理短路、防系统属性绕过、空白 `server.run.mode` 容错、`WARN_ONLY` 不降级 `PUTFIELD` 写阻断
- **Setup**:
  - 记录当前 `ServerContext#getRunMode()`、`server.run.mode` 与 `game.guard.enforcement` 初始值。
- **When**:
  - 分别切换至 `RunMode.PRODUCTION` 与 `RunMode.PRESSURE`（同时尝试设置 `game.guard.enforcement=FAIL_FAST`），调用模式解析、`ModuleFieldAccessGuard.beforeWrite/beforeRead` 与 `RequestInvariantAuditor.beginRequest`；
  - 将 `server.run.mode` 临时设为空白字符串 `"   "` 调用 `ServerContext#setRunMode()` 验证不抛 `IllegalArgumentException`；
  - 切换至 `RunMode.DEV` 与 `RunMode.TEST` 并设置 `game.guard.enforcement=WARN_ONLY`，验证跨线程 `PUTFIELD` 仍为 `FAIL_FAST` 硬抛错而 `GETFIELD`/请求对账按 `WARN_ONLY` 记录告警。
- **Then**:
  - protocol: `PRODUCTION` 与 `PRESSURE` 下 `RequestInvariantAuditor.beginRequest` 返回 `null`（首行短路），协议分发零快照分配与零 CBOR 往返开销
  - serverState: 无论系统属性为何值，`PRODUCTION`/`PRESSURE` 下 `GuardEnforcementMode` 硬解析为 `DISABLED`；空白 `server.run.mode` 不抛 `IllegalArgumentException`；非生产态 `WARN_ONLY` 下 `PUTFIELD` 仍抛 `MAILBOX_WRITE_VIOLATION`
  - sideEffects: `PRODUCTION`/`PRESSURE` 下不触发 `ClassFileTransformer` 织入注册、不执行 `beforeWrite`/`beforeRead` 拦截
  - regression: `finally` 块恢复原 `RunMode` 与全部系统属性，不影响后续用例
- **Cleanup**:
  - `finally` 无条件恢复 `ServerContext` `RunMode` 与全部系统属性

### TC-AGP-07 旧分发代表协议表征回归验证（跨自然日 `NewDay` 后不先查直写与冷重载，`CHARACTERIZATION`）
<!-- meta: { "id": "TC-AGP-07", "title": "旧分发代表协议表征回归验证（跨自然日 NewDay 后不先查直写与冷重载）", "covers": ["BR-05", "EX-03", "AC-03", "DC-08", "DR-03", "DR-05", "TW-05"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testLegacyProtocolCharacterizationBypassQueryAndColdReload" } -->
- **覆盖维度**：`LEGACY_EXTENSION` 共享分发旧行为表征金样（在未修改生产代码基线上必先跑绿，接入守卫后仍绿）
- **Setup**:
  - 在未修改生产代码的基线上创建隔离沙盒玩家，准备有限购商店商品、公会与邮件前置夹具（经 `GameBaseHandler` 与 `ModuleAcceptanceEngine` 既有正式分发链路）。
- **When**:
  - 发送 `ShopItemListRequest_15000001` 查询并购买 `ShopItemBuyRequest_15000003` 至限购满额（先锁定不触发 `NewDay` 时再购返回 `shop_item_buy_count_max` 的旧行为，且零 `ArchitectureInvariantError`）；
  - 将 `DateUtil` 虚拟时钟推进至次日自然日 `00:00` 后，按 `ShopModule` 真实事件机制显式触发自然日跨天（`EventTypeEnum.NewDay` / `PlayerHelper.refreshDay`），随后**不先发 `ShopItemListRequest_15000001` 查询（`bypassesPriorQuery = true`）**，直接发起 `ShopItemBuyRequest_15000003` 写操作；
  - 执行混合模块写操作 `GuildDonateRequest_40000067` 与独立表只读查询 `MailListRequest_12000001`；
  - 执行 `CborSnappyUtil.compress` 后经 `CborSnappyUtil.decompress(...)` 从二进制字节冷读重建 `PlayerData` 模块实例并比对持久化状态。
- **Then**:
  - protocol: `ShopItemListRequest_15000001`、跨自然日 `NewDay` 后直写的 `ShopItemBuyRequest_15000003`、`GuildDonateRequest_40000067`、`MailListRequest_12000001` 均返回 `errorCode == 0`，无误报 `ArchitectureInvariantError`；未触发 `NewDay` 时满额复购精确返回 `shop_item_buy_count_max`
  - serverState: 跨自然日 `NewDay` 后不先查直写 `ShopItemBuyRequest_15000003` 成功购买并精确扣费发奖；`GuildDonateRequest_40000067` 主表变更正确更新；`MailListRequest_12000001` 只读无副作用
  - persistenceColdReload:
    - target: `CborSnappyUtil.decompress` 重建的 `ShopModule` 与 `GuildModule` 持久化状态与内存状态一致
    - operator: `EQ`
    - expected: true
    - coldReloadEntity: `cn.game.games.cache.entity.PlayerData`
  - sideEffects: 无真实数据库污染（沙盒写入为 0）
  - regression: 与未接入运行时守卫前的基线行为 100% 一致
- **Cleanup**:
  - 复位 `DateUtil` 虚拟时钟偏移并释放隔离沙盒玩家

### TC-AGP-08 `FAIL_FAST` 激活态下已注册存量双轨验收套件进程内回归验证
<!-- meta: { "id": "TC-AGP-08", "title": "FAIL_FAST 激活态下已注册存量双轨验收套件进程内回归验证", "covers": ["BR-01", "BR-05", "AC-01", "AC-03", "AC-04", "DC-03", "DR-05", "TW-05"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java#testRegisteredAcceptanceSuitesUnderFailFast" } -->
- **覆盖维度**：进程内集成兼容性（外部 8 个 SOP Profile 见本文 2.3 节独立任务级门禁清单）
- **Setup**:
  - 确保 `ModuleMailboxGuardInstaller.isBytecodeGuardInstrumented() == true` 且 `game.guard.enforcement=FAIL_FAST`。
- **When**:
  - 在 `RuntimeArchitectureGuardTest` 内直接驱动 `ModuleAcceptanceEngine` 已注册的存量双轨验收套件（涵盖 `Item`/`Shop`/`Guild` 等，经过 `ProtocolSimulationService` 与 `GameBaseHandler`）。
- **Then**:
  - protocol: 存量已注册模块验收套件在 `FAIL_FAST` 守卫全开下 100% 通过无误杀
  - serverState: `ShopItemListRequest_15000001`、`ShopItemBuyRequest_15000003`、`ItemUseRequest_0b000003`、`GuildDonateRequest_40000067`、`MailListRequest_12000001` 等正式协议全部零 `ArchitectureInvariantError`
  - sideEffects: 测试期间沙盒玩家无真实 DB 写入，无未清理 `ACTIVE_SESSION` 或 `ScopedValue`
  - regression: 与关闭守卫前的既有套件执行报告结果一致（`failedCases == 0`）
- **Cleanup**:
  - 释放测试期间创建的沙盒玩家并恢复系统属性
