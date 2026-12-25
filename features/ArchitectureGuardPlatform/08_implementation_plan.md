# 实现计划：`ArchitectureGuardPlatform`（第一阶段：编译期静态硬约束与运行时框架自检断言）

- **Feature**: `ArchitectureGuardPlatform`
- **TaskId**: `phase1-compile-and-runtime-guards`
- **Tier**: `T3`（`LEGACY_EXTENSION` 顺序：先在未改生产代码基线上跑绿 `TC-AGP-07` 表征金样，再按独立可审切片逐 Task 实现、编译通过、双内审）
- **基线依据**：[01_server_rules.md](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/01_server_rules.md)（`APPROVED`）、[06_design_contract.md](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/06_design_contract.md)（`APPROVED`）、[07_design_review.md](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/07_design_review.md)（`PASS_WITH_WARNINGS`）、[05_test_plan.md](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/05_test_plan.md)（`TEST_PLAN_AUDIT_PASSED`）、[05_test_coverage.json](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/05_test_coverage.json)

---

## 工程红线（全部 Task 强制遵守）
1. 严禁修改已批准的 `01_server_rules.md` 与 `06_design_contract.md`。
2. 零 `import static`、零违规时钟（业务诊断用 `DateUtil.currentTimeMillis()`，限频节流用 `System.nanoTime()`）、零裸 `System.out`/`printStackTrace`、每个 `catch` 至少 `log.warn(..., e)` 传异常对象。
3. 全中文注释（What + Local Why），零 AI 工具水印，零连续数字步骤编号注释，零日期注释。
4. 不新增/修改 `.proto`、不新增 DB 表/Redis Key、不向 `PlayerData`/`BasePlayerModule` 新增持久化字段、不修改 `hotupdate-agent` 模块。
5. **每个 Task 严格先编译通过（交【编译证据】）→ 再派发独立 `implementation-auditor` 与 `logic-auditor` → 发现阻断项回派修复再编再审 → 通过后才进下一 Task**。

---

## Task 拆分（5 个独立可审交付切片）

### Task 1：旧分发代表协议表征金样（`TC-AGP-07`，改生产代码前先绿）
- **目标**：在**零生产代码改动**的当前基线上锁住旧分发代表协议行为。
- **修改文件（仅新增测试文件）**：
  - `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java`
- **具体内容**：
  - 实现 `testLegacyProtocolCharacterizationBypassQueryAndColdReload()`（对应 `TC-AGP-07`）；
  - 方法体**字面包含**并真实驱动：`ShopItemListRequest_15000001`、`ShopItemBuyRequest_15000003`、`GuildDonateRequest_40000067`、`MailListRequest_12000001`、`GameBaseHandler`、`ModuleAcceptanceEngine` 及 `CborSnappyUtil.decompress(`；
  - 真实断言流程：① 准备隔离沙盒玩家与有限购商品/公会/邮件前置数据（使用 `InProcessAcceptanceKit`/`ModuleAcceptanceEngine` 注册 `ShopHandler`/`GuildHandler`/`MailHandler`）；② 先调用 `ShopItemListRequest_15000001` 与 `ShopItemBuyRequest_15000003` 买满限额，断言未触发 `NewDay` 时再购精确返回 `ErrorMsgEnum.shop_item_buy_count_max`；③ 推进 `DateUtil` 虚拟时钟至次日自然日 `00:00` 后显式触发 `EventTypeEnum.NewDay`（`PlayerHelper.refreshDay` 或 `player.fireAndHandleEvent(EventTypeEnum.NewDay)`），**不先发 `ShopItemListRequest_15000001`** 直接调用 `ShopItemBuyRequest_15000003` 验证 `errorCode == 0`；④ 调用 `GuildDonateRequest_40000067` 与 `MailListRequest_12000001` 验证无异常返回；⑤ 用 `CborSnappyUtil.compress(player.getModules())` -> `CborSnappyUtil.decompress(...)` 重建冷读 `PlayerData` 模块映射并核对 `ShopModule` 与 `GuildModule` 状态与内存一致；⑥ `finally` 复位 `DateUtil` 虚拟时钟偏移并释放沙盒玩家。
  - **严禁引用尚未创建的守卫类**，保证本 Task 在未改生产代码时直接编过跑绿。
- **验证命令**：
  - `mvn -B -DskipTests compile test-compile`
  - `./.ai-stack/scripts/run-jvm-tests.ps1 -Project game -Test RuntimeArchitectureGuardTest#testLegacyProtocolCharacterizationBypassQueryAndColdReload`

---

### Task 2：`core` 模块通用守卫契约与邮箱/分发最小挂钩
- **目标**：完成 `DC-04`（core 侧）、`DC-05`（`ServerContext` 与 `GuardEnforcementMode`）、`DC-07`（`BaseHandler` 钩子）、`DC-10.2`（`MailboxProcessor` 禁重试）。
- **新增文件**：
  1. `core/src/main/java/cn/game/core/guard/ArchitectureInvariantError.java`（继承 `AssertionError`，含 `invariantCode`、`playerId`、`contextSummary` 与防环 `findInChain(Throwable)`）
  2. `core/src/main/java/cn/game/core/guard/ArchitectureGuardExempt.java`（`@Retention(RetentionPolicy.RUNTIME)`，`rules()`、`reason()`）
  3. `core/src/main/java/cn/game/core/guard/ExemptionReason.java`（枚举：`INIT_AND_LOAD`、`SAVE_SNAPSHOT`、`GM_AND_INSPECT`）
  4. `core/src/main/java/cn/game/core/guard/GuardEnforcementMode.java`（枚举：`DISABLED`、`WARN_ONLY`、`FAIL_FAST`；实现 `PRODUCTION`/`PRESSURE` 硬返 `DISABLED` > 细粒度属性 > 全局 `game.guard.enforcement`［且绝不降级非生产 `PUTFIELD`］> `RunMode` 默认）
  5. `core/src/main/java/cn/game/core/guard/MailboxExecutionScope.java`（JDK 25 `ScopedValue`：`CURRENT_ENTITY_ID`、`ACTIVE_EXEMPTION`、`runWithEntity`/`callWithEntity`/`supplyUnbound`/`runWithExemption`/`callWithExemption`/`currentEntityId`/`currentExemption`）
  6. `core/src/main/java/cn/game/core/guard/DynamicGuardAgentBridge.java`（零依赖 `agentmain(String, Instrumentation)` + `getInstrumentation()`）
- **最小修改文件**：
  1. `core/src/main/java/cn/game/core/base/ServerContext.java`：`volatile runMode`、`volatile boolean runModeInitialized`、`setRunMode()` 中 `mode.trim()` 且 **`!mode.isBlank()`（`INFO-1`）** 再转大写解析、`getRunMode()` 双检懒初始化（未配置默认 `RunMode.PRODUCTION`）
  2. `core/src/main/java/cn/game/core/execute/MailboxProcessor.java`：`run()` 包裹 `MailboxExecutionScope.callWithEntity(entityId, this::processMailboxTasks)`；`processTask` 捕获命中 `ArchitectureInvariantError.findInChain(e)` 时记 `LOGGER.error` 并跳过重试直接 `failTask`
  3. `core/src/main/java/cn/game/core/net/socket/handler/BaseHandler.java`：新增 `protected void beforeInvokerInvoke(NetClient client, IProtocol<?> protocol) {}` 并在 `needProcess && checkExt` 后、`invoker.invoke` 前调用
- **验证命令**：
  - `mvn -B -DskipTests compile test-compile`

---

### Task 3：`game` 模块运行时守卫、双域快照、奖励守恒、全边界防吞与 `game/pom.xml` 配置
- **目标**：完整落地 `DC-04`~`DC-10`、`DR-01`~`DR-05` 及 `07_design_review.md` **`MINOR-1`、`INFO-2`、`INFO-3`、`INFO-5`**。
- **新增文件**：
  1. `game/src/main/java/cn/game/games/core/guard/ModuleFieldAccessGuard.java`（`beforeWrite`、`beforeRead`、`verifyExplicitMutationOwnership`、`DEV` 限频 `System.nanoTime()` + `AtomicLong`）
  2. `game/src/main/java/cn/game/games/core/guard/ModuleFieldAccessTransformer.java`（JDK 25 `java.lang.classfile`；禁 `Class.forName`，用 `ClassLoader#getResource`，`null` 缓存为 `UNKNOWN` 返回 `false`；跳过 `BasePlayerModule` 本体、`<init>`、`<clinit>`、`ACC_BRIDGE`，**必织入 `ACC_SYNTHETIC` `lambda$*`**；沿父类链解析实际声明类跳过基类全部 7 框架字段 `log`/`player`/`playerId`/`defaultDbMapperClass`/`defaultSelectMethodName`/`tableCount`/`initial`；`PUTFIELD` 处理 Category-2 双槽位栈平衡）
  3. `game/src/main/java/cn/game/games/core/guard/ModuleMailboxGuardInstaller.java`（优先 `HotUpdateInstrumentationBridge.probeAgent()`，否则 `VirtualMachine.attach` 加载动态临时 Manifest Agent JAR［置于按用户哈希隔离的私有目录，POSIX 下 `0700`，不使用 `deleteOnExit`］；`synchronized (INSTALL_LOCK)` + `volatile attempted/instrumented`；逐类 `isModifiableClass` + 单类 `try/catch` `log.warn(..., t)` 隔离）
  4. `game/src/main/java/cn/game/games/core/guard/PersistenceAuditSnapshotter.java`（双域反射快照；主表 CBOR 域 `depth == 0` 含子类 `transient`/`@JsonIgnore`、排除 4 类：句柄/`@Deprecated + @JsonIgnore`/备案豁免+精确 14 项 `LEGACY_TRANSIENT_RUNTIME_FIELDS`/6 个独立表字段；`depth >= 1` 遵守 `MAX_DEPTH=8`、`IdentityHashMap` 环检测、`MAX_ELEMENTS=200` 无序容器排序切片、**先处理 `Date`/`UUID`/`TemporalAccessor`/`AtomicBoolean`/`Optional` 值类型再落入 `<opaque:...>`（`INFO-3`）**、`Protobuf Message` 叶子、跳过 `transient`/`@JsonIgnore`/`Player`/`Logger`；独立分表 `DbEntity` 域按 `Mapper` 分组采集）
  5. `game/src/main/java/cn/game/games/core/guard/RewardLedgerNormalizer.java`（对齐 `RewardMsg.proto` 全部 20 个 `RewardInfo` 子字段）
  6. `game/src/main/java/cn/game/games/core/guard/RequestInvariantAuditor.java`（`ThreadLocal<RequestAuditSession>`、系统/内部协议豁免含 `0x7d`/`0x77`/`0x6f` 与 4 生命周期协议、嵌套重入保护、`invokerEntered`/`writeGuardEntered`/`eventDispatchDepth`/`lastErrorCode`、主表 CBOR 冷读往返 + 独立表 `Mapper` `DAO` 写意图核验 + 奖励双向守恒［`RewardPush_55000501`/`RewardShowPush_55002501` 仅在 `eventDispatchDepth == 0` 抵扣］）
- **最小修改文件**：
  1. `BasePlayerModule.java`（`isInitializedForGuard`、`getOwnerPlayerId`、`getConfiguredDbMapperClasses` 防御性克隆、`initDefault`/`loadFromDb` 包 `INIT_AND_LOAD`、`resetForTest` 未绑定时包 `callWithEntity`）
  2. `Player.java`（`initPlayerModule`/`initModule`/`initModuleCheck` 包 `INIT_AND_LOAD`、`toGmProto` 包 `GM_AND_INSPECT`、两个 `fireAndHandleEvent` 维护 `eventDispatchDepth`、`handleFail(Message, Throwable)` 顶部检测 `ArchitectureInvariantError.findInChain(t)` 记 `log.error` 并重抛）
  3. `SimplePlayer.java`（`SimplePlayer(Player)` 构造器包 `SAVE_SNAPSHOT`）
  4. `PlayerWriteGuard.java`（`begin(Player)` 调用 `verifyExplicitMutationOwnership`）
  5. `PlayerDataSnapshot.java`（`capture(Player)` 包 `SAVE_SNAPSHOT`）
  6. `PlayerInspectService.java`（`captureModulesSnapshot` / `inspectSnapshot` 只读遍历包 `GM_AND_INSPECT`）
  7. `GameBaseHandler.java`（接入 `installIfEligible()` + `beginRequest` / `endRequestAndVerify` + `beforeInvokerInvoke` 调 `markInvokerEntered(stack.size() > depth)` + `finally` 无条件清理）
  8. `GameClient.java`（**`MINOR-1` 硬要求**：在 `sendProtocol(int, int, byte[], int, boolean)` 非生产分支顶部、**`if (session != null && session.matchesClient(this))` / `!session.isMirrorToRealClient() { return true; }` 之前**调用 `RequestInvariantAuditor.recordOutboundPacket(...)`）
  9. `PlayerHelper.java`（`addResources(Player, int, int, OpType, boolean)` 与 `delResources(Player, int, long, OpType, boolean)` 调用 `verifyExplicitMutationOwnership`；`addResources` 成功后调 `recordCreditedRewards`；`debugModuleSize` 包 `SAVE_SNAPSHOT`）
  10. `DAO.java`（`execute`、`executeDbTaskList`、`invoke` 最顶部、沙盒短路之前回调 `recordDaoOperation`）
  11. `FuncModule.java`（`gmUnlockAllFuncs` 的 `catch (Throwable t)` 顶部检测 `ArchitectureInvariantError.findInChain(t)` 记 `log.error` 并重抛）
  12. `SandboxExecutionGuard.java`、`CostProvisioner.java`、`ConditionSatisfier.java`、`SandboxResetter.java`（未绑定邮箱时包裹 `MailboxExecutionScope.runWithEntity`）
  13. `InProcessAcceptanceKit.java`（`InlineSandboxProcessor` 所有带 `long objectId` 的 `process` 重载包裹 `MailboxExecutionScope`）
  14. `ProtocolSimulationService.java`（`invoke()` 回调保留首个根因 **`invariantError`（`INFO-2`）**、`beforeSnapshot` 触发时跳过 `dispatch`、`finally` 后 `completeExceptionally` 跳过 `complete`、外层 `catch (ExecutionException)` 置于 `catch (Exception)` 前解包重抛；`invokeConcurrent()` 用 `AtomicReference` 捕获并在 `doneLatch.await` 后重抛；`captureSnapshotSafe()` 检出后重抛）
  15. `AcceptanceContext.java`（单线程阶段包 `runWithEntity`、`SUT_ACT` 非邮箱线程用 `supplyUnbound`、微环捕获 `ArchitectureInvariantError` 硬判 `ASSERTION_FAILED` + `[ARCHITECTURE_INVARIANT_VIOLATION]`）
  16. `ModuleAcceptanceEngine.java`（`runSuite` 未绑定时包 `callWithEntity`、`runContractCases`/`runMatrixScan` 外层 `catch` 命中 `ArchitectureInvariantError` 记 `log.error` 直接重抛）
  17. `ModuleAcceptancePlatformTest.java`（`TC-MAP-03` JUnit 主线程调用段包 `runWithEntity(sandboxPlayerId, ...)`）
  18. `game/pom.xml`（声明 `maven-surefire-plugin:3.5.2`，`<argLine>-XX:+EnableDynamicAgentLoading -Djdk.attach.allowAttachSelf=true -Dserver.run.mode=TEST</argLine>`）
- **验证命令**：
  - `mvn -B -DskipTests compile test-compile`

---

### Task 4：静态字节码架构门禁、冻结基线与 SOP `arch-guard` 工具链
- **目标**：完整落地 `DC-01`~`DC-03`、`DR-06`、`TW-01`（对应 `TC-AGP-01`）。
- **新增/修改文件**：
  1. `game/src/test/java/cn/game/games/core/guard/arch/GuardRuleId.java`
  2. `game/src/test/java/cn/game/games/core/guard/arch/ArchViolation.java`
  3. `game/src/test/java/cn/game/games/core/guard/arch/ArchitectureBytecodeScanner.java`
  4. `game/src/test/java/cn/game/games/core/guard/arch/FrozenBaselineStore.java`
  5. `game/src/test/resources/arch-guard-baseline.json`（精确按当前 5 模块真实扫描结果固化，不含通配符）
  6. `game/src/test/java/cn/game/games/core/guard/arch/ArchitectureGuardSuiteTest.java`（实现 `testFiveStaticRulesBaselineRatchetAndFailClosed` 覆盖 `TC-AGP-01` 全子规则、棘轮正反例、Fail-Closed 缺失/空目录、非法豁免与损坏基线）
  7. `.ai-workspace/scripts/run-arch-guard.ps1`（先 `mvn -B -DskipTests compile` 再调 `run-jvm-tests.ps1`）
  8. `.ai-workspace/context/test-suites/arch-guard.json`（精确枚举 `ArchitectureGuardSuiteTest` 与 `RuntimeArchitectureGuardTest` 全部测试方法）
  9. `.ai-workspace/context/verification-commands.json`（注册 `arch-guard` Profile）
  10. `.ai-workspace/context/project-tooling.md`（同步文档说明 `arch-guard` Profile）
- **验证命令**：
  - `mvn -B -DskipTests compile test-compile`
  - `pwsh -NoProfile -File ./.ai-workspace/scripts/run-arch-guard.ps1`

---

### Task 5：补全 `RuntimeArchitectureGuardTest`（`TC-AGP-02`~`TC-AGP-06`、`TC-AGP-08`）并保持 `TC-AGP-07` 绿灯
- **目标**：完整落地 `TW-02`~`TW-05`，确保 `05_test_coverage.json` 全部 8 条 `TC-AGP-01`~`TC-AGP-08` 真实可执行且方法体字面包含各自 `entryPointIds`/`variantKeys` 与 `CborSnappyUtil.decompress(`。
- **修改文件**：
  - `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java`
  - `.ai-workspace/context/test-suites/arch-guard.json`（核对方法全名清单 100% 精确一致）
- **实现测试方法**：
  - `testMailboxScopeDynamicAttachLambdaWeavingAndExemptions`（`TC-AGP-02`）
  - `testDualDomainPersistenceClosureFrozenWhitelistAndStandaloneMapper`（`TC-AGP-03`）
  - `testRewardLedgerConservationPushDeductionErrorPushAndReplay`（`TC-AGP-04`，含 `ServerHandler`/`GmBaseHandler`/`TestHandler`、4 生命周期豁免协议、嵌套 `beginRequest`、`RewardShowPush_55002501`、`!isMirrorToRealClient()` 早退）
  - `testArchitectureInvariantErrorNeverSwallowedAcrossAllFiveBoundaries`（`TC-AGP-05`，含双错保留首个根因）
  - `testProductionAndPressureShortCircuitAndPutfieldHardBlock`（`TC-AGP-06`，含空白 `server.run.mode` 保护）
  - `testLegacyProtocolCharacterizationBypassQueryAndColdReload`（`TC-AGP-07`，保持原表征金样语义绿灯）
  - `testRegisteredAcceptanceSuitesUnderFailFast`（`TC-AGP-08`）
- **验证命令**：
  - `mvn -B -DskipTests compile test-compile`
  - `pwsh -NoProfile -File ./.ai-workspace/scripts/run-arch-guard.ps1`
