# 技术设计契约：`ArchitectureGuardPlatform`（零缺陷架构守卫平台 — 第一阶段：编译期静态硬约束与运行时框架自检断言）

> **依据需求**：[01_server_rules.md](file:///d:/work-all/game/server_0bug/.ai-specs/features/ArchitectureGuardPlatform/01_server_rules.md)（已通过 `requirement` 门禁确认，含 `BR-01`~`BR-05`、`EX-01`~`EX-05`、`AC-01`~`AC-04`）。  
> **调用模式**：`INCREMENTAL`（在既有 JDK 25 虚拟线程邮箱 `MailboxProcessor`、协议分发层 `BaseHandler`/`GameBaseHandler`/`GameClient`、玩家模块基类 `BasePlayerModule`、热更新桥接器 `HotUpdateInstrumentationBridge` 以及进程内验收底座 `ProtocolSimulationService`/`ModuleAcceptanceEngine` 之上，以最小化无损挂钩方式构建静态字节码架构门禁与非生产运行态不变量自检底座）。  
> **非目标**：不新增或修改任何 `.proto` 协议文件；不新增任何 MySQL 表、Redis Key 或 `PlayerData`/`BasePlayerModule` 持久化字段；不修改 `hotupdate-agent` 模块源码与零依赖构建边界；不在本阶段引入第二/三阶段的属性随机序列生成（`jqwik`）或跨节点确定性仿真调度器（`DST`）。

---

## 一、 架构分层、复用映射与受影响文件清单

### 1. 既有基础设施能力复用表（Reuse Mapping）

| 能力领域 | 复用的既有组件 | 复用方式与无损扩展接缝 |
|---|---|---|
| JVM `Instrumentation` 能力 | [`HotUpdateInstrumentationBridge`](file:///d:/work-all/game/server_0bug/core/src/main/java/cn/game/core/hotupdate/HotUpdateInstrumentationBridge.java) & JDK 25 `jdk.attach` | **零外部路径耦合复用**：`ModuleMailboxGuardInstaller` 优先通过 `HotUpdateInstrumentationBridge.probeAgent()` 复用已挂载 `Instrumentation`；未预挂载时通过 JDK 25 标准库 `VirtualMachine.attach` 自挂载临时目录动态生成的最小代理 JAR 激活 `DynamicGuardAgentBridge` 获取 `Instrumentation`，仅在非生产/非压测模式下注册 `ClassFileTransformer` 并 `retransformClasses`。 |
| 实体邮箱线程调度 | [`MailboxProcessor`](file:///d:/work-all/game/server_0bug/core/src/main/java/cn/game/core/execute/MailboxProcessor.java) & [`InlineSandboxProcessor`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/acceptance/InProcessAcceptanceKit.java) | 在既有邮箱执行入口统一委托 `MailboxExecutionScope.callWithEntity` / `runWithEntity` 绑定 JDK 25 `ScopedValue`，并在 `MailboxProcessor#processTask` 拦截 `ArchitectureInvariantError` 禁止重试直接失败。 |
| 双域持久化快照与 CBOR 冷读 | [`CborSnappyUtil`](file:///d:/work-all/game/server_0bug/util/src/main/java/cn/game/util/CborSnappyUtil.java) & [`BasePlayerModule`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/core/BasePlayerModule.java) | 新增专用双域反射采集器 `PersistenceAuditSnapshotter`（保留 `BasePlayerModule#inspectState` 供 GM 探查不变）：主表 CBOR 域包含子类 `transient`/`@JsonIgnore` 非豁免业务字段并走 `CborSnappyUtil.compress` -> `decompress` 冷读往返全字段比对；独立分表 `DbEntity` 域按关联 `Mapper` 精确比对子快照变更。 |
| 权威发奖、事件深度与回包捕获 | [`PlayerHelper#addResources`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java)、[`Player#fireAndHandleEvent`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/cache/entity/Player.java) & [`GameClient#sendProtocol`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/client/GameClient.java) | 在 `PlayerHelper#addResources` 登记展开后的权威 `List<RewardInfo>`；结合 `Player#fireAndHandleEvent` 事件传播深度区分直接主奖励与级联衍生奖励；在 `GameClient#sendProtocol` 捕获 `RewardPush_55000501`/`RewardShowPush_55002501` 抵扣未通知账本并提取业务 `Response` 进行奖励守恒核对。 |
| 独立表写库与沙盒旁路 | [`DAO`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/util/DAO.java) & [`SandboxExecutionGuard`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/acceptance/SandboxExecutionGuard.java) | 在 `DAO` 的 `execute` / `executeDbTaskList` / `invoke` 顶部（沙盒免落库短路 `return` 之前）按 `Mapper` 登记写库意图，兼容真实玩家与 `>= 900_000_000_000L` 沙盒验收玩家。 |
| 时间源与运行模式 | [`DateUtil`](file:///d:/work-all/game/server_0bug/util/src/main/java/cn/game/util/DateUtil.java) & [`ServerContext`](file:///d:/work-all/game/server_0bug/core/src/main/java/cn/game/core/base/ServerContext.java) | 业务诊断时间戳统一走 `DateUtil.currentTimeMillis()`，限频节流采用单调时钟 `System.nanoTime()`；`ServerContext#getRunMode()` 支持 `server.run.mode` 懒初始化回退，在 `PRODUCTION`/`PRESSURE` 下严格物理短路。 |

### 2. 数据所有权、存储选型、缓存命名空间与多节点拓扑边界

1. **数据所有权与持久化存储影响（零落库变更）**：
   - 本平台新增的所有类均为编译/测试期静态字节码扫描器或非生产运行态内存诊断上下文（`ScopedValue` 与请求期 `ThreadLocal` 会话，请求结束立即 `remove()` 销毁）；
   - **不新增任何数据库表，不修改任何 MySQL Mapper XML/接口，不向 `PlayerData` 或 `BasePlayerModule` 增加任何持久化字段（亦不新增 `transient` 实例字段，直接复用 `BasePlayerModule` 既有的 `private transient boolean initial`、`protected transient long playerId` 与 `private transient Class<?>[] defaultDbMapperClass`）**，确保线上 CBOR+Snappy 存档二进制结构 100% 零变化、灰度新旧进程混跑 100% 兼容。
2. **Redis Key 与缓存命名空间**：
   - **不涉及（`N/A`）**：本功能不读写任何 Redis Key 或分布式锁 Key。
3. **多节点 / 跨服服务拓扑边界**：
   - 静态门禁规则 `ARCH_CROSS_BOUNDARY` 直接在编译产物字节码层物理拦截 `cn.game.games.net.game..`（显式排除 `cn.game.games.net.game.gm.acceptance..` 验收套件包）直接引用 `cn.game.games.net.cross..` 下的有状态组件与本地单例管理器；
   - 运行时守卫在各 JVM 节点（`GameServer` / 测试沙盒）本地独立运行，不产生跨进程 RPC 调用。

### 3. 受影响文件与模块变更全集清单

#### A. `core` 模块新增通用守卫契约、动态自挂载桥接与邮箱/分发钩子
1. `core/src/main/java/cn/game/core/guard/ArchitectureInvariantError.java`（新增）：继承 `java.lang.AssertionError` 的致命架构不变量违背错误类，携带稳定 `invariantCode`、`playerId`、`contextSummary`，并提供 `findInChain(Throwable)` 递归解析异常链（含 `cause` 与 `suppressed` 防环），确保穿透 `BaseHandler` 的 `catch (Exception e)`。
2. `core/src/main/java/cn/game/core/guard/ArchitectureGuardExempt.java`（新增）：`@Retention(RetentionPolicy.RUNTIME)` 受控豁免注解（属性 `String[] rules()`、`String reason()`），供极少数底层特例声明并接受静态门禁冻结校验。
3. `core/src/main/java/cn/game/core/guard/ExemptionReason.java`（新增枚举）：`INIT_AND_LOAD`、`SAVE_SNAPSHOT`、`GM_AND_INSPECT`。
4. `core/src/main/java/cn/game/core/guard/GuardEnforcementMode.java`（新增枚举）：`DISABLED`、`WARN_ONLY`、`FAIL_FAST`，实现「`PRODUCTION`/`PRESSURE` 强制短路 `DISABLED` > 细粒度系统属性 > 全局系统属性 `game.guard.enforcement` > `ServerContext.getInstance().getRunMode()` 默认值」确定性优先级解析。
5. `core/src/main/java/cn/game/core/guard/MailboxExecutionScope.java`（新增核心类）：封装 JDK 25 `ScopedValue<Long> CURRENT_ENTITY_ID` 与 `ScopedValue<ExemptionReason> ACTIVE_EXEMPTION`，提供 `runWithEntity`、`callWithEntity`、`supplyUnbound`、`runWithExemption`、`callWithExemption`、`currentEntityId`、`currentExemption`。
6. `core/src/main/java/cn/game/core/guard/DynamicGuardAgentBridge.java`（新增）：提供零外部依赖的 `agentmain(String, Instrumentation)` 入口与 `getInstrumentation()` 静态持有器，供未传 `-javaagent` 的测试或本地进程通过 JDK 25 `jdk.attach` 动态自挂载最小临时 Manifest JAR 获取 `Instrumentation`。
7. [`core/src/main/java/cn/game/core/base/ServerContext.java`](file:///d:/work-all/game/server_0bug/core/src/main/java/cn/game/core/base/ServerContext.java)（最小无损修改）：新增 `private volatile boolean runModeInitialized;` 并将 `runMode` 改为 `volatile`，在 `setRunMode()` 中以 `mode.trim().toUpperCase(java.util.Locale.ROOT)` 解析并置位 `runModeInitialized = true`；在 `getRunMode()` 尚未显式初始化时通过双检懒初始化回退读取 `server.run.mode` 系统属性或环境变量（未配置时仍 Fail-Closed 默认 `RunMode.PRODUCTION`）。
8. [`core/src/main/java/cn/game/core/execute/MailboxProcessor.java`](file:///d:/work-all/game/server_0bug/core/src/main/java/cn/game/core/execute/MailboxProcessor.java)（最小无损修改）：① 在 `run()` 消费循环外层使用 `MailboxExecutionScope.callWithEntity(entityId, ...)` 同步绑定 `ScopedValue`；② 在 `processTask` 的 `catch (Throwable e)` 中若 `ArchitectureInvariantError.findInChain(e) != null`，记录 `LOGGER.error` 完整堆栈并跳过任何 `ErrorHandler` 重试策略直接 `failTask`。
9. [`core/src/main/java/cn/game/core/net/socket/handler/BaseHandler.java`](file:///d:/work-all/game/server_0bug/core/src/main/java/cn/game/core/net/socket/handler/BaseHandler.java)（最小无损修改）：新增 `protected void beforeInvokerInvoke(NetClient client, IProtocol<?> protocol) {}` 空钩子，在 `dispatch` 内通过 `client.needProcess(protocol) && this.checkExt(client, protocol)` 后、`invoker.invoke(client, message)` 前调用。

#### B. `game` 模块新增运行时字节码串行域守卫、双域快照采集器与请求守恒对账器
1. `game/src/main/java/cn/game/games/core/guard/ModuleFieldAccessGuard.java`（新增）：字节码织入目标静态钩子（`beforeWrite(Object, String, String)`、`beforeRead(Object, String, String)`）及无字节码织入降级时的显式写入口归属核验方法（`verifyExplicitMutationOwnership(Player, String)`），`DEV` 限频告警采用 `System.nanoTime()` + `AtomicLong`。
2. `game/src/main/java/cn/game/games/core/guard/ModuleFieldAccessTransformer.java`（新增）：基于 JDK 25 标准库 `java.lang.classfile` 实现的 `ClassFileTransformer`；通过 `ClassLoader#getResource` 读取 `.class` 字节流解析父类链与字段真实声明类（严禁 `Class.forName`，`getResource == null` 时安全缓存为 `UNKNOWN` 并返回 `false`），跳过 `BasePlayerModule` 本体、`<init>`、`<clinit>`、`ACC_BRIDGE` 桥接方法以及实际声明在 `BasePlayerModule` 上的全部 7 个基类框架管理字段（`log`/`player`/`playerId`/`defaultDbMapperClass`/`defaultSelectMethodName`/`tableCount`/`initial`），对 `BasePlayerModule` 子类业务方法（含 `ACC_SYNTHETIC` 的 `lambda$*` 方法）中 `owner` 属于 `BasePlayerModule` 子类体系且非基类框架字段的 `PUTFIELD` / `GETFIELD` 织入守卫调用。
3. `game/src/main/java/cn/game/games/core/guard/ModuleMailboxGuardInstaller.java`（新增）：优先经 `HotUpdateInstrumentationBridge.probeAgent()` 获取已挂载 `Instrumentation`，未预挂载时通过 `VirtualMachine.attach` 当前进程 PID 加载临时生成的最小 Manifest Agent JAR 激活 `DynamicGuardAgentBridge`；使用 `synchronized (INSTALL_LOCK)` 门闩与 `volatile boolean instrumented` / `attempted` 保证并发线程安全幂等注册 `ModuleFieldAccessTransformer`，对 `inst.getAllLoadedClasses()` 逐类校验 `inst.isModifiableClass(clazz)` 并隔离单类异常（`log.warn` 传入异常对象）后执行 `retransformClasses`，暴露 `isBytecodeGuardInstrumented()` 真实完成态自检方法。
4. `game/src/main/java/cn/game/games/core/guard/PersistenceAuditSnapshotter.java`（新增）：「主表 CBOR 域 + 独立分表 `DbEntity` 域」双域反射快照采集器（保留 `BasePlayerModule#inspectState` 供 GM 探查不变），内置受控冻结白名单 `LEGACY_TRANSIENT_RUNTIME_FIELDS`（精确 14 项 `ClassName#fieldName`）以及确定性嵌套遍历边界（`MAX_DEPTH = 8`、`IdentityHashMap` 祖先链环检测、`MAX_ELEMENTS = 200` 与确定性排序截断、`depth >= 1` 跳过 `transient`/`@JsonIgnore`/`Player`/`Logger`）。
5. `game/src/main/java/cn/game/games/core/guard/RewardLedgerNormalizer.java`（新增）：严格对齐 `RewardMsg.proto` 中 `RewardInfo` 的全部 20 个奖励子字段，将 `List<RewardInfo>`、`RewardPush_55000501`/`RewardShowPush_55002501` 及任意业务 `Response` 中的 `RewardInfo` 字段归一化为 `<RewardKey, Long>` 多重集账本。
6. `game/src/main/java/cn/game/games/core/guard/RequestInvariantAuditor.java`（新增）：管理最外层请求审计会话 `RequestAuditSession`（含 `invokerEntered`、`writeGuardEntered`、`eventDispatchDepth`），执行主表 CBOR 域 `CborSnappyUtil` 冷读往返闭环核验、独立分表 `DbEntity` 域按 `Mapper` 写意图核验及回包 `RewardInfo` 账本守恒对账。

#### C. `game` 模块既有基础设施与验收沙盒最小无损挂钩（生产态首行短路）
1. [`game/src/main/java/cn/game/games/core/BasePlayerModule.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/core/BasePlayerModule.java)：新增 `public final boolean isInitializedForGuard()`、`public final long getOwnerPlayerId()`、`public final Class<?>[] getConfiguredDbMapperClasses()`（返回 `defaultDbMapperClass == null ? null : defaultDbMapperClass.clone()` 防御性克隆数组，防止外部篡改）只读访问器；在 `initDefault` 与 `loadFromDb` 外层包裹 `ExemptionReason.INIT_AND_LOAD`；在 `resetForTest()` 当 `this.playerId > 0L && MailboxExecutionScope.currentEntityId() == null` 时包裹 `MailboxExecutionScope.callWithEntity(this.playerId, ...)`。
2. [`game/src/main/java/cn/game/games/cache/entity/Player.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/cache/entity/Player.java)：`getModule(Class<T>)` **保持纯引用查找不阻断**；在 `initPlayerModule` / `initModule` / `initModuleCheck` 模块反序列化装配外层包裹 `INIT_AND_LOAD`；在 `toGmProto()` 外层包裹 `GM_AND_INSPECT`；在两个 `fireAndHandleEvent` 重载中维护 `RequestInvariantAuditor.enterEventDispatch()` / `exitEventDispatch()`；在 `handleFail(Message, Throwable)` 方法顶部检测 `ArchitectureInvariantError.findInChain(t)`（同时覆盖委托入口 `handleFail(Throwable)` 与 `handleFailFunction(Throwable)`，护住 `GuildHandler` 10 处 `catch (Throwable t)` 及全仓 20 余处异步 `handleFail` 调用），命中时记录携带 `playerId` 与 `invariantCode` 的 `log.error` 完整堆栈并原样重抛。
3. [`game/src/main/java/cn/game/games/core/SimplePlayer.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/core/SimplePlayer.java)：在 `SimplePlayer(Player)` 只读快照构造器中包裹 `MailboxExecutionScope.runWithExemption(ExemptionReason.SAVE_SNAPSHOT, ...)`。
4. [`game/src/main/java/cn/game/games/net/game/helper/PlayerWriteGuard.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/helper/PlayerWriteGuard.java)：在 `begin(Player)` 中调用 `ModuleFieldAccessGuard.verifyExplicitMutationOwnership(player, "PlayerWriteGuard#begin")`，为无字节码代理降级模式提供显式写入口串行域保护。
5. [`game/src/main/java/cn/game/games/net/game/helper/PlayerDataSnapshot.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/helper/PlayerDataSnapshot.java)：在 `capture(Player)` 外层包裹 `ExemptionReason.SAVE_SNAPSHOT`。
6. [`game/src/main/java/cn/game/games/net/game/gm/PlayerInspectService.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/PlayerInspectService.java)：在 `captureModulesSnapshot`（及 `inspectSnapshot` 只读遍历处）外层包裹 `ExemptionReason.GM_AND_INSPECT`。
7. [`game/src/main/java/cn/game/games/net/game/handler/GameBaseHandler.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/handler/GameBaseHandler.java)：在 `dispatch` 接入 `ModuleMailboxGuardInstaller.installIfEligible()` 与 `RequestInvariantAuditor.beginRequest` / `endRequestAndVerify`（`finally` 无条件清理会话）；覆写 `beforeInvokerInvoke` 标记 `invokerEntered = true` 与 `writeGuardEntered = (scopes.get().size() > depth)`。
8. [`game/src/main/java/cn/game/games/net/client/GameClient.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/client/GameClient.java)：在 `sendProtocol(int msgId, int seq, byte[] data, int errorCode, boolean recored)` 非生产分支回调 `RequestInvariantAuditor.recordOutboundPacket(this.playerId, msgId, seq, data, errorCode)`；对任何非零 `errorCode`（含 `PlayerErrorPush_01000099`）均先记录 `session.setLastErrorCode(errorCode)` 再决定是否跳过奖励提取。
9. [`game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java)：在 `addResources(Player, int, int, OpType, boolean)` 与 `delResources(Player, int, long, OpType, boolean)` 调用无代理降级归属核验，并在 `goodsModule.addReward(...)` 成功后登记 `RequestInvariantAuditor.recordCreditedRewards(player.getPlayerId(), rewards, opType, notify)`；在 `debugModuleSize` 包裹 `ExemptionReason.SAVE_SNAPSHOT`。
10. [`game/src/main/java/cn/game/games/util/DAO.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/util/DAO.java)：在 `execute`、`executeDbTaskList` 与 `invoke` 最顶部（沙盒短路 `return` 之前）回调 `RequestInvariantAuditor.recordDaoOperation(mapperClass, method, args)`。
11. **双轨验收与沙盒底座完整闭环挂钩**：
    - [`SandboxExecutionGuard.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/acceptance/SandboxExecutionGuard.java)：`acquireSandboxPlayer`（含首次创建后造数路由注册段及已有实例复用段）与 `releaseSandboxPlayer` 在 `MailboxExecutionScope.currentEntityId() == null` 时统一包裹 `MailboxExecutionScope.runWithEntity(effectiveId, ...)`；
    - [`CostProvisioner.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/acceptance/CostProvisioner.java)、[`ConditionSatisfier.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/acceptance/ConditionSatisfier.java)、[`SandboxResetter.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/acceptance/SandboxResetter.java)：对沙盒玩家且当前线程未绑定邮箱时包裹 `MailboxExecutionScope.runWithEntity(player.getPlayerId(), ...)`；
    - [`InProcessAcceptanceKit.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/acceptance/InProcessAcceptanceKit.java)：`InlineSandboxProcessor` 所有接收 `long objectId` 的 `process` 重载在 `objectId > 0` 时包裹 `MailboxExecutionScope.runWithEntity` / `callWithEntity`；
    - [`ProtocolSimulationService.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/proto/ProtocolSimulationService.java)：`invoke()` 在邮箱回调 `beforeSnapshot`/`afterSnapshot`/业务 `catch` 命中 `ArchitectureInvariantError.findInChain(t)` 时记录 `log.error`、调用 `future.completeExceptionally(found)` 并跳过 `finally` 中的 `future.complete(outcome)`，外层 `catch (ExecutionException e)` 解包原样重抛；`invokeConcurrent()` 使用 `AtomicReference<ArchitectureInvariantError>` 在工作虚拟线程捕获首个不变量错误并在 `doneLatch.await(...)` 之后于调用线程原样重抛；`captureSnapshotSafe()` 命中不变量错误同样记 `log.error` 并重抛。
    - [`AcceptanceContext.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/acceptance/AcceptanceContext.java)：① 单线程驱动期在 `executeContractCase` 及 `executeMatrixRow` 的 `ARRANGE/PRE_CHECK`、`SUT_VERIFY`、`TEARDOWN` 阶段（未绑定邮箱时）包裹 `MailboxExecutionScope.runWithEntity(sandboxPlayerId, ...)`，在 `executeMatrixRow` 的 `SUT_ACT` 阶段若非邮箱线程则通过 `MailboxExecutionScope.supplyUnbound(sutAct)` 临时解绑驱动线程作用域以等待真实邮箱执行完成（严格串行零并发重叠）；② 微环捕获 `ArchitectureInvariantError` 时记录 `log.error`、硬判为 `ASSERTION_FAILED` 并标记 `[ARCHITECTURE_INVARIANT_VIOLATION]`；
    - [`ModuleAcceptanceEngine.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptanceEngine.java)：① `runSuite` 在单线程沙盒驱动外层（未绑定邮箱时）包裹 `MailboxExecutionScope.callWithEntity(sandboxPlayer.getPlayerId(), ...)` 覆盖套件级前后置造数清理；② `runContractCases` / `runMatrixScan` 的外层 `catch` 命中 `ArchitectureInvariantError`（或 cause 链）时记录 `log.error` 并**直接向上重抛**，严禁吞入 `warnings`；
    - [`ModuleAcceptancePlatformTest.java`](file:///d:/work-all/game/server_0bug/game/src/test/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptancePlatformTest.java)：在 `TC-MAP-03` 直接在 JUnit 主线程调用 `sandboxPlayer.pay` / `getGuildId` 的夹具自检代码段外层包裹 `MailboxExecutionScope.runWithEntity(sandboxPlayerId, ...)`。
12. [`game/src/main/java/cn/game/games/net/game/module/func/FuncModule.java`](file:///d:/work-all/game/server_0bug/game/src/main/java/cn/game/games/net/game/module/func/FuncModule.java)：在 `gmUnlockAllFuncs()` 的 `catch (Throwable t)` 分支顶部检测 `ArchitectureInvariantError.findInChain(t)`，命中时记录含 `playerId` 与 `initialUI` 的 `log.error` 并原样重抛，避免 `FuncOpen` 监听器违背架构不变量被仅记 `warn` 吞没。

#### D. 静态字节码架构门禁、测试套件与构建/SOP 工具链配置
1. `game/src/test/java/cn/game/games/core/guard/arch/GuardRuleId.java`（新增枚举）：`ARCH_FORBIDDEN_API`、`ARCH_STATELESS_SINGLETON`、`ARCH_CROSS_BOUNDARY`、`ARCH_PERSISTENCE_WIRING`、`ARCH_PROD_TEST_ISOLATION`。
2. `game/src/test/java/cn/game/games/core/guard/arch/ArchViolation.java`（新增记录类）：封装 `GuardRuleId ruleId`、`String ownerClass`、`String memberSignature`、`String targetSymbol`、`String remediationHint`。
3. `game/src/test/java/cn/game/games/core/guard/arch/ArchitectureBytecodeScanner.java`（新增核心扫描器）：基于 JDK 25 `java.lang.classfile` 扫描 5 模块 `target/classes`（缺失或 `.class` 数为 0 时 Fail-Closed 报错）并执行 100% 确定性字节码谓词校验。
4. `game/src/test/java/cn/game/games/core/guard/arch/FrozenBaselineStore.java`（新增基线治理器）：加载并强校验 `arch-guard-baseline.json` Schema、禁通配符、执行只减不增棘轮比对。
5. `game/src/test/resources/arch-guard-baseline.json`（新增受控冻结基线）：精确固化当前存量代码中的历史遗留项指纹与 `maxAllowedCount`。
6. `game/src/test/java/cn/game/games/core/guard/arch/ArchitectureGuardSuiteTest.java`（新增 JUnit 5 静态门禁套件）：全仓 5 模块扫描门禁 + 五大规则确定性谓词、缺失类目录 Fail-Closed 与非法豁免正反例单测。
7. `game/src/test/java/cn/game/games/core/guard/RuntimeArchitectureGuardTest.java`（新增 JUnit 5 运行时守卫与表征回归套件）：覆盖动态自挂载强自检、`PUTFIELD`/`GETFIELD`（含 `lambda$*` 方法与 `long`/`double` 双槽位栈平衡）、三类框架豁免域与只读视图构建、双域持久化闭环（常规/混合模块主表误标 `transient`/`@JsonIgnore` 检出 + 混合模块纯主表变更零误杀 + 独立表 `DbEntity` 漏调 `DAO` 检出）、`RewardInfo` 账本守恒（含 `RewardPush` 批量抵扣与 `eventDispatchDepth` 衍生奖励隔离）、`ArchitectureInvariantError` 全链路防吞、`PRODUCTION`/`PRESSURE` 短路、以及 `FAIL_FAST` 激活态下全量存量双轨验收套件与表征协议冷读回归。
8. [`game/pom.xml`](file:///d:/work-all/game/server_0bug/game/pom.xml)（最小配置扩展）：显式声明 `maven-surefire-plugin`（`<version>3.5.2</version>`），配置无外部路径依赖的 `<argLine>-XX:+EnableDynamicAgentLoading -Djdk.attach.allowAttachSelf=true -Dserver.run.mode=TEST</argLine>`。
9. `.ai-workspace/scripts/run-arch-guard.ps1`（新增执行脚本）、[`.ai-workspace/context/verification-commands.json`](file:///d:/work-all/game/server_0bug/.ai-workspace/context/verification-commands.json)、`.ai-workspace/context/test-suites/arch-guard.json`（新增 Profile 与方法清单）及 [`.ai-workspace/context/project-tooling.md`](file:///d:/work-all/game/server_0bug/.ai-workspace/context/project-tooling.md)（同步文档）。

---

## 二、 协议与外部接口规范核对（对照 `proto-rules.md`）

1. **对外 Protobuf 协议变更结论**：**无新增、无修改 `.proto` 文件**，所有客户端与服务端通讯协议编号、字段名与二进制兼容性 100% 保持原状。
2. **协议回包 `RewardInfo` 守恒对账与 `RewardMsg.proto` / `BaseMsg.proto` 20 项奖励字段映射核对表**：
   - 依据 [`proto-rules.md`](file:///d:/work-all/game/server_0bug/.ai-workspace/context/proto-rules.md) 第 6.2 节以及 [`RewardMsg.proto`](file:///d:/work-all/game/server_0bug/protocol/src/main/proto/RewardMsg.proto) 定义，`RewardLedgerNormalizer` 按下表精确归一化每一个 `RewardInfo` 实例：

| `RewardInfo` 字段名与编号 | Protobuf 类型 | 存在性判定条件 | 归一化账本唯一键 (`RewardKey`) | 累加数量口径 |
|---|---|---|---|---|
| `asset = 1` | `AssetInfo` | `info.hasAsset()` | `"ASSET:" + info.getAsset().getId()` | `info.getAsset().getCount()` (`long`) |
| `item = 2` | `ItemInfo` | `info.hasItem()` | `"ITEM:" + info.getItem().getId()` | `(long) info.getItem().getCount()` |
| `role = 3` | `HeroInfo` | `info.hasRole()` | `"ROLE:" + info.getRole().getConfigId()` | `1L` |
| `equip = 7` | `EquipInfo` | `info.hasEquip()` | `"EQUIP:" + info.getEquip().getConfigId()` | `1L` |
| `fashion = 8` | `HeroFashionInfo` | `info.hasFashion()` | `"FASHION:" + info.getFashion().getConfigId()` | `1L` |
| `gem = 9` | `GemInfo` | `info.hasGem()` | `"GEM:" + info.getGem().getConfigId()` | `1L` |
| `dragon = 10` | `DragonInfo` | `info.hasDragon()` | `"DRAGON:" + info.getDragon().getId()` | `1L` |
| `dragonSkill = 11` | `DragonSkillInfo` | `info.hasDragonSkill()` | `"DRAGON_SKILL:" + info.getDragonSkill().getId()` | `1L` |
| `sword = 12` | `HeroSwordInfo` | `info.hasSword()` | `"SWORD:" + info.getSword().getConfigId()` | `1L` |
| `mergeEquip = 20` | `MergeEquipmentInfo` | `info.hasMergeEquip()` | `"MERGE_EQUIP:" + info.getMergeEquip().getId()` | `1L` |
| `hcHero = 21` | `HCHeroInfo` | `info.hasHcHero()` | `"HC_HERO:" + info.getHcHero().getConfigId()` | `1L` |
| `head = 22` | `int32` | `info.getHead() > 0` | `"HEAD:" + info.getHead()` | `1L` |
| `heroSkin = 23` | `int32` | `info.getHeroSkin() > 0` | `"HERO_SKIN:" + info.getHeroSkin()` | `1L` |
| `pet = 25` | `PetInfo` | `info.hasPet()` | `"PET:" + info.getPet().getId()` | `1L` |
| `secretscript = 26` | `SecretscriptInfo` | `info.hasSecretscript()` | `"SECRETSCRIPT:" + info.getSecretscript().getId()` | `1L` |
| `headPortrait = 30` | `int32` | `info.getHeadPortrait() > 0` | `"HEAD_PORTRAIT:" + info.getHeadPortrait()` | `1L` |
| `figure = 32` | `int32` | `info.getFigure() > 0` | `"FIGURE:" + info.getFigure()` | `1L` |
| `defenceSkin = 33` | `DefenceSkinInfo` | `info.hasDefenceSkin()` | `"DEFENCE_SKIN:" + info.getDefenceSkin().getConfigId()` | `1L` |
| `title = 34` | `int32` | `info.getTitle() > 0` | `"TITLE:" + info.getTitle()` | `1L` |
| `chatBox = 35` | `int32` | `info.getChatBox() > 0` | `"CHAT_BOX:" + info.getChatBox()` | `1L` |

---

## 三、 核心设计契约条款（`DC-*` / `DR-*` / `TW-*`）

### 1. 静态字节码架构门禁与冻结基线契约（`DC-01` ~ `DC-03`）

- **DC-01 基于 JDK 25 `java.lang.classfile` 的五大静态架构规则确定性字节码谓词契约（依据：`BR-01`, `EX-04`, `AC-01`）**：
  - `ArchitectureBytecodeScanner` 使用 `java.lang.classfile.ClassFile.of().parse(Path)` 扫描 `util`、`core`、`game`、`login`、`hotupdate-agent` 五个模块的生产 `target/classes` 目录（以及单测传入的合成字节码样本）；**若上述任一模块 `target/classes` 目录不存在或其中 `.class` 文件数量为 `0`，扫描器必须立即抛出 `IllegalStateException`（Fail-Closed，杜绝 `mvn clean` 后漏扫假绿）**。先构建全量类的索引图（父类链、接口集、字段/方法表、可见注解），再执行以下 5 条 100% 确定性字节码谓词：
    1. **`ARCH_FORBIDDEN_API`**：遍历方法 `CodeModel` 中的 `InvokeInstruction`、`FieldInstruction` 与 `InvokeDynamicInstruction`（bootstrap 参数中的 `DirectMethodHandleDesc`，覆盖方法引用绕过）：
       - 禁止调用 `java/lang/System.currentTimeMillis:()J`（仅白名单放行 `cn.game.util.DateUtil`、`cn.game.hotupdate.agent.HotUpdateAgent` 及冻结基线历史条目）、`java/util/Date.<init>:()V`、`java/util/GregorianCalendar.<init>`（无参/TimeZone/Locale 隐式读时钟重载）、`java/util/Calendar.getInstance`、`java/time/{Instant,LocalDateTime,LocalDate,LocalTime,ZonedDateTime,OffsetDateTime,Year,YearMonth,MonthDay}.now`、`java/time/InstantSource.system`、`java/time/Clock.{systemDefaultZone,systemUTC,system,tickSeconds,tickMinutes,tickMillis}`、`java/util/Random.{<init>,from}`、`java/security/SecureRandom.{<init>,getInstance,getInstanceStrong}`、`java/util/SplittableRandom.<init>`、`java/util/random/RandomGenerator.{getDefault,of}`、`java/util/random/RandomGeneratorFactory.{of,getDefault}`、`java/lang/{Math,StrictMath}.random`、`java/util/concurrent/ThreadLocalRandom.current`（随机源白名单放行 `cn.game.util.Rnd` 及其内部类 `cn.game.util.Rnd$*`）；
       - 禁止访问 `java/lang/System.out`、`java/lang/System.err` 或调用 `Throwable` 及其子类上的 `printStackTrace`；
       - 禁止在非执行器基础设施包（白名单：`cn.game.core.execute..`、`cn.game.core.task..`、`cn.game.core.net..`、`cn.game.games.net.game.gm..` 及基础设施类 `PriorityThreadFactory`/`ThreadPoolManager`/`HikariReporter`/`SnowflakeService`）中调用 `java/lang/Thread.<init>`、`Thread.ofVirtual`、`Thread.ofPlatform`、`Thread.startVirtualThread`、`java/util/Timer.<init>`、`java/util/concurrent/StructuredTaskScope*{<init>,open}`、`java/util/concurrent/CompletableFuture.{delayedExecutor,orTimeout,completeOnTimeout}`、`java/util/concurrent/Executors.new*`、`ThreadPoolExecutor.<init>`、`ScheduledThreadPoolExecutor.<init>`、`ForkJoinPool.<init>`、`ForkJoinPool.commonPool` 与 `parallelStream()Ljava/util/stream/Stream;`；
       - 禁止在玩家业务层（`cn.game.games.net.game.module..`、`cn.game.games.net.game.handler..`、`cn.game.games.net.game.manager..`、`cn.game.games.net.game.helper..`）调用 `java/util/concurrent/CompletableFuture` 或 `java/util/concurrent/CompletionStage` 的 `runAsync`、`supplyAsync`、`completeAsync`、`thenAccept*`、`thenApply*`、`thenCompose*`、`thenCombine*`、`thenRun*`、`whenComplete*`、`handle*`、`exceptionally*`、`applyToEither*`、`acceptEither*`、`runAfterBoth*`、`runAfterEither*`。
    2. **`ARCH_STATELESS_SINGLETON`**：在全部 5 个扫描模块（排除 `cn.game.protocol.generated..` 生成配表类）中，精确匹配两类全局单例组件：
       - **(a) 协议与 HTTP 处理器**：继承链归属于 `cn.game.core.net.socket.handler.BaseHandler` 或 `cn.game.login.net.clientpacket.vertx.BaseVertxHandler` 的非接口类；
       - **(b) 全局业务单例 Bean / `Manager` / `Service`**：① 类上携带 Spring `@Component`/`@Service`/`@Repository`/`@Controller`/`@RestController`/`@Configuration` 注解；或 ② 简单类名以 `Manager` 或 `Service` 结尾，且声明了本类类型 `static` 字段（含 Static Holder 嵌套类）或返回本类类型的无参静态单例获取器（`getInstance`/`instance`/`shared`/`current`/`of`/`get*`，描述符精确匹配 `()L<thisInternalName>;`）；
       - 对上述匹配类检查其自身声明的全部非合成字段：除 `Logger`/`System$Logger`/`ThreadLocal`/`ScopedValue`、`serialVersionUID`、本类类型 `static` 自引用、未命中非线程安全可变容器（含 `EnumMap`/`BitSet`/`SimpleDateFormat`/`DecimalFormat`/`Date`/`Calendar`/`StringBuilder` 与 Guava `ArrayListMultimap`/`HashMultimap`/`LinkedHashMultimap`/`TreeMultimap`/`HashBiMap`/`EnumHashBiMap`/`HashBasedTable`/`TreeBasedTable`/`EvictingQueue`）或实例 `final` 数组的 `ACC_FINAL` 字段（接口型 `final` 容器需结合 `<init>`/`<clinit>` 判定是否直赋非线程安全实现，支持链式赋值与单跳字段别名回溯、同基本块死槽复用及静态方法 slot 0 回溯）、以及带 `@Autowired`/`@Resource`/`@Value` 注入注解的实例字段外，任何非 `final` 可变实例/静态字段或 `final` 非线程安全可变容器/实例数组均产出 `ARCH_STATELESS_SINGLETON` 违规。
    3. **`ARCH_CROSS_BOUNDARY`**：扫描 `cn.game.games.net.game..` 包（**显式排除 `cn.game.games.net.game.gm.acceptance..` 跨服双轨验收沙盒套件包**）下所有类的常量池 `ClassEntry`、可见/不可见注解（含类型注解、Record 组件注解及递归 `AnnotationElement` 值）与方法参数注解、字段/方法签名及指令目标：凡引用 `cn.game.games.net.cross..` 包下类型时，**仅允许**目标类型满足以下四项确定性条件之一：① `ACC_INTERFACE` 接口（如 `*ServiceInterface`）；② 无可变实例/容器/静态态的纯 `ACC_ENUM` 枚举；③ 无 Spring 单例注解、无可变静态态（含数组、`Atomic*`、`StringBuilder`、Guava 容器）且无 Holder/单例工厂的 Java `Record`；④ 不携带上述全部 Spring 单例注解、不继承 `BaseHandler`/`BaseVertxHandler`、无多层嵌套 Static Holder/本类自引用/无参静态单例工厂且无非 `final` 或可变容器/状态 `static` 字段的纯数据 DTO / 无状态辅助类。凡引用违反上述谓词的跨服有状态服务实现、跨服单例管理器、处理器或 `CrossServer` 本体，立即产出 `ARCH_CROSS_BOUNDARY` 违规（历史存量跨界引用按精确符号指纹纳入 `arch-guard-baseline.json` 冻结，严禁新增）。
    4. **`ARCH_PERSISTENCE_WIRING`**：
       - **(a) `BasePlayerModule` 构造器与字段封装校验**：所有非抽象 `BasePlayerModule` 子类必须声明非 `private` 的无参构造器 `<init>:()V`；且所有 `BasePlayerModule` 子类禁止新增非 `static`、非 `final`、非 `private` 的可变业务实例字段（`NON_PRIVATE_MODULE_FIELD`，存量冻结）；
       - **(b) `DbEntity` 有效 Mapper 绑定校验**：所有实现 `cn.game.games.cache.base.DbEntity` 的非抽象类，在其类继承链上（**排除 `DbEntity` 接口自身的默认方法**）必须显式覆写 `getMapperClass:()Ljava/lang/Class;`，且该方法字节码不得为恒返 `null`（含局部变量中转）；
       - **(c) 独立表/混合模块字段隔离校验**：沿继承链（排除 `BasePlayerModule` 本体）检查声明覆写了 `defaultDbMapperClass()` 或 `alwaysStoreDataInStandaloneTable()`（非恒返 `false`）的 `BasePlayerModule` 子类；`defaultDbMapperClass()` 提取结果仅保留已知 Mapper 或 `*Mapper` 类型（防止 `.clone()` 或辅助方法污染），为空时 Fail-Safe 回退全量 `DbEntity` 匹配；命中字段必须具备 `ACC_TRANSIENT` 修饰符或携带 `@com.fasterxml.jackson.annotation.JsonIgnore` 注解，否则产出 `ARCH_PERSISTENCE_WIRING` 违规。
    5. **`ARCH_PROD_TEST_ISOLATION`**：对 `src/main/java` 编译产物中非 `cn.game.games.net.game.gm..` 包下的类，拦截对 `GmDispatcher`、`TestHelper`、`ProtocolSimulationService`、`AcceptanceContext`、`SandboxResetter`、`InProcessAcceptanceKit`、`ModuleAcceptanceEngine` 的任何符号引用（保留 `SandboxExecutionGuard` 供生产只读沙盒态判断调用）。

- **DC-02 存量违规精确冻结基线与棘轮收敛契约（依据：`BR-02`, `EX-04`, `AC-01`）**：
  - 冻结基线存储于 `game/src/test/resources/arch-guard-baseline.json`，顶层结构固定为：
    `{ "schemaVersion": "1.0", "entries": [ { "ruleId": "...", "ownerClass": "cn.game...", "memberSignature": "methodName(Desc) or fieldName:Desc", "targetSymbol": "...", "maxAllowedCount": 1, "reason": "历史存量冻结，禁止扩容" } ], "approvedExempts": [ { "ownerClass": "...", "memberSignature": "<class> or member", "rules": ["RULE_ID"], "reason": "不少于10字的具体技术理由" } ] }`；
  - `FrozenBaselineStore` 加载基线时开启重复 JSON Key 严格检测（`STRICT_DUPLICATE_DETECTION` + `FAIL_ON_READING_DUP_TREE_KEY`）并拒绝任何未知字段，强制校验：`schemaVersion == "1.0"`、`ownerClass` 与 `memberSignature` 均不含 `*` 通配符、`targetSymbol` 严禁以 `INVALID_EXEMPT:` 开头、`maxAllowedCount >= 1`、`reason` 非空、`approvedExempts[].rules` 均为已知规则且 `reason` 不少于 10 字且非占位套话；任一校验失败直接抛出 `IllegalStateException`（Fail-Closed）；
  - 扫描比对算法：将当次实测检出的违规按 `(ruleId, ownerClass, memberSignature, targetSymbol)` 聚合计数 `actualCount`：
    - 若某键未出现在基线中，或 `actualCount > entry.maxAllowedCount` -> 判定为**新增架构违规**，测试断言失败并输出全部新增项明细与本服标准替代方案提示；
    - 若 `actualCount < entry.maxAllowedCount` -> 测试放行，并在日志输出 `[ARCH_BASELINE_SHRINKABLE]` 提示可收紧条目；
  - 对携带 `@ArchitectureGuardExempt(rules = ..., reason = ...)` 的类或成员：静态扫描器先做全局第一遍扫描收集全部合法豁免（确保抽象父类字段级豁免覆盖子类检查），强制核验 `rules` 均为已知规则且逐条包含在 `approvedExempts` 已批准集合内、`reason.trim().length() >= 10` 且不得为 `"skip"`/`"exempt"`/`"不适用"` 等占位套话，未备案或越权声明规则的豁免注解直接按 `INVALID_EXEMPT:*` 阻断；对 `approvedExempts` 中已无对应代码注解的僵尸条目输出 `[ARCH_EXEMPT_STALE]`；`main(--export=...)` 重导基线时保留既有人工 `reason`、默认拒绝扩容（需显式 `--allow-expand`）、始终输出 `approvedExempts` 数组并通过临时文件原子替换写入。

- **DC-03 SOP `arch-guard` 先编译后扫描验证 Profile 契约（依据：`BR-01`, `AC-01`, `AC-04`）**：
  - `.ai-workspace/scripts/run-arch-guard.ps1` 与 `.ai-workspace/context/test-suites/arch-guard.json` 归属独立治理子仓 `.ai-workspace`（非宿主 `server` 仓目录）；首先在工作区根目录执行全工程生产类编译 `mvn -B -DskipTests compile`（校验退出码为 `0`），确保即便在 `mvn clean` 后执行单 Profile 也能使 `util`、`core`、`game`、`login`、`hotupdate-agent` 五模块的 `target/classes` 100% 完整就绪；随后调用 `./.ai-stack/scripts/run-jvm-tests.ps1 -Project game -Test ArchitectureGuardSuiteTest,RuntimeArchitectureGuardTest -ExpectedTestsFile ./.ai-workspace/context/test-suites/arch-guard.json`；
  - 在 `.ai-workspace/context/verification-commands.json` 注册 `arch-guard` Profile（`kind: "test"`, `batch: "arch-guard"`, 调用 `./.ai-workspace/scripts/run-arch-guard.ps1`），拒绝零执行、跳过用例或过期报告假绿。

---

### 2. 串行域 `ScopedValue` 上下文与 `BasePlayerModule` 字节码织入契约（`DC-04` ~ `DC-06`）

- **DC-04 `MailboxExecutionScope`（JDK 25 `ScopedValue`）全链路绑定、沙盒验收作用域与框架豁免域契约（依据：`BR-03`, `EX-05`, `AC-02`, `AC-03`）**：
  - 在 `cn.game.core.guard.MailboxExecutionScope` 中声明：
    - `ScopedValue<Long> CURRENT_ENTITY_ID = ScopedValue.newInstance();`
    - `ScopedValue<ExemptionReason> ACTIVE_EXEMPTION = ScopedValue.newInstance();`
  - 提供词法作用域执行入口：
    - `callWithEntity(long entityId, Callable<T> task)` / `runWithEntity(long entityId, Runnable task)`：当 `entityId > 0` 时通过 `ScopedValue.where(CURRENT_ENTITY_ID, entityId)` 绑定执行；
    - `supplyUnbound(Supplier<T> action)`：通过 `ScopedValue.where(CURRENT_ENTITY_ID, null).where(ACTIVE_EXEMPTION, null)` 在当前驱动线程同步临时解除实体绑定与框架豁免（防止与外层 `INIT_AND_LOAD` 组合放行越界写入；专供单线程验收驱动器向真实异步 `MailboxProcessor` 投递协议并阻塞等待期间解除双线程重叠持有）；
    - `callWithExemption(ExemptionReason reason, Callable<T> task)` / `runWithExemption(ExemptionReason reason, Runnable task)`：绑定受控框架豁免原因；
    - `currentEntityId()`：优先返回 `CURRENT_ENTITY_ID.isBound() ? CURRENT_ENTITY_ID.get() : MailboxProcessor.currentEntityId()`；`currentExemption()` 返回当前绑定的豁免枚举或 `null`。
  - **两处正式/单测邮箱处理器与沙盒验收全阶段统一绑定**：
    1. `MailboxProcessor#run()`：在 `DeadlockGuard.enter(entityId)` 之后，将 `processMailboxTasks()` 包裹在 `MailboxExecutionScope.callWithEntity(entityId, this::processMailboxTasks)` 内；
    2. `InProcessAcceptanceKit.InlineSandboxProcessor`：所有接收 `long objectId` 的 `process(long objectId, ...)` 重载在 `objectId > 0` 时均包裹 `MailboxExecutionScope.runWithEntity` / `callWithEntity`；
    3. **沙盒角色生命周期与双轨验收单线程驱动绑定**：`SandboxExecutionGuard#acquireSandboxPlayer`（含首次创建后造数路由注册段与复用已有实例段）及 `releaseSandboxPlayer`、`BasePlayerModule#resetForTest`、`CostProvisioner`、`ConditionSatisfier`、`SandboxResetter`、以及 `ModuleAcceptanceEngine#runSuite` / `AcceptanceContext` 的 `executeContractCase` 与 `executeMatrixRow`（`ARRANGE/PRE_CHECK`、`SUT_VERIFY`、`TEARDOWN` 阶段绑定 `sandboxPlayerId`，`SUT_ACT` 阶段若非邮箱线程则使用 `supplyUnbound` 等待邮箱执行完成），确保全部 6 个存量 `ModuleAcceptanceSuite` 零误报。
  - **三类框架合法生命周期显式豁免绑定**：
    1. `INIT_AND_LOAD`：包裹 `BasePlayerModule#initDefault`、`BasePlayerModule#loadFromDb`、`Player` 模块初始化装配（`initPlayerModule`/`initModule`/`initModuleCheck`）及 `PersistenceAuditSnapshotter` 中的冷反序列化代码段；
    2. `SAVE_SNAPSHOT`：包裹 `PlayerDataSnapshot#capture`、`PlayerHelper#debugModuleSize`、`SimplePlayer(Player)` 只读离线/跨玩家快照构造器以及 `PersistenceAuditSnapshotter` 中的 `CborSnappyUtil.compress` 代码段；
    3. `GM_AND_INSPECT`：包裹 `PlayerInspectService#captureModulesSnapshot`（及 `inspectSnapshot`）、`Player#toGmProto()` 以及 `PersistenceAuditSnapshotter` 请求前后字段反射读取代码段。

- **DC-05 零外部路径耦合动态自挂载、`BasePlayerModule` 字段字节码转换器与基类 7 字段跳过契约（依据：`BR-04`, `EX-01`, `EX-05`, `AC-02`）**：
  - **`ServerContext#getRunMode()` 线程安全懒初始化与 `GuardEnforcementMode` 优先级**：
    - `ServerContext` 新增 `private volatile boolean runModeInitialized;` 并将 `runMode` 标记为 `volatile`。`setRunMode()` 使用 `mode.trim().toUpperCase(java.util.Locale.ROOT)` 解析并在完成后置位 `runModeInitialized = true`；若尚未显式调用 `setRunMode()`，首次 `getRunMode()` 在双检同步块内检查 `System.getProperty("server.run.mode")` 与环境变量 `SERVER_RUN_MODE`（未配置时仍 Fail-Closed 保持 `RunMode.PRODUCTION`）。`game/pom.xml` 的 `maven-surefire-plugin`（`3.5.2`）配置 `<argLine>@{argLine} -XX:+EnableDynamicAgentLoading -Djdk.attach.allowAttachSelf=true -Dserver.run.mode=TEST</argLine>`（并在 `<properties>` 中声明空 `<argLine></argLine>` 以兼容外部 JaCoCo/`-DargLine` 覆盖，零外部 JAR 路径依赖）；
    - `GuardEnforcementMode` 裁决优先级：① 若当前 `RunMode` 为 `PRODUCTION` 或 `PRESSURE` -> **无条件硬返回 `DISABLED`（禁止任何系统属性在生产/压测态绕过开启）**；② 细粒度系统属性（如 `game.guard.mailbox.read.mode`、`game.guard.request.mode`）；③ 全局系统属性 `game.guard.enforcement`（`FAIL_FAST` / `WARN_ONLY` / `DISABLED`），**但 `game.guard.enforcement=WARN_ONLY` 绝不降级 `PUTFIELD` 跨串行域越界写硬阻断**（与 `BR-04.2` 及 `DC-06` 保持字面一致，非生产态 `PUTFIELD` 始终为 `FAIL_FAST`）；④ 按 `RunMode` 默认值（`TEST`/`CHECK` -> 全部 `FAIL_FAST`；`DEV` -> `PUTFIELD` 为 `FAIL_FAST`，`GETFIELD` 与请求对账为 `WARN_ONLY`）。
  - **并发安全的双通道 `Instrumentation` 获取（`ModuleMailboxGuardInstaller` + `DynamicGuardAgentBridge`）**：
    - 在 `PRODUCTION` / `PRESSURE` 下第一行返回 `false`；
    - 在 `DEV` / `TEST` / `CHECK` 下，使用 `private static final Object INSTALL_LOCK = new Object();`、`private static volatile boolean attempted;` 与 `private static volatile boolean instrumented;` 构成 `synchronized (INSTALL_LOCK)` 同步门闩（严禁仅用 `AtomicBoolean.compareAndSet` 导致并发线程在 `attach` 与 `retransformClasses` 完成前提前返回未就绪态）：① 优先调用 `HotUpdateInstrumentationBridge.probeAgent()` 复用已通过 `-javaagent` 预挂载的 `Instrumentation`；② 若未预挂载，则在系统临时目录原子创建并复用按当前用户隔离的固定版本最小 Manifest JAR（`arch-guard-agent-v1-<user>.jar`，复用前校验 `!Files.isSymbolicLink` 及 `MANIFEST.MF`，不使用 `deleteOnExit` 以避免多进程并发误删），通过 JDK 25 标准库 `com.sun.tools.attach.VirtualMachine.attach(Long.toString(ProcessHandle.current().pid()))` 动态自挂载并从 `DynamicGuardAgentBridge.getInstrumentation()` 取得实例（若暂态失败则不永久锁死 `attempted` 并平滑降级为显式写入口守卫）；
    - 取得 `Instrumentation` 后幂等注册 `ModuleFieldAccessTransformer`（`canRetransform = true`，精确跳过 6 个生产守卫类及其嵌套类），筛选 `inst.getAllLoadedClasses()` 中已加载的目标类（非生产态覆盖 `cn.game.games.*` 以兜底拦截外部类读写非 `private` 模块字段，严格排除 `BasePlayerModule.class` 本体），逐类校验 `inst.isModifiableClass(clazz)` 后执行**分批 `retransformClasses`**（批大小 `64`，单批失败时二分递归隔离单类异常并记 `log.warn`）；仅当候选类未全部失败时置位 `instrumented = true` 供 `isBytecodeGuardInstrumented()` 返回真实完成态；若永久失败（如未开启 `allowAttachSelf`）则直接熔断置位 `attempted = true`，暂态失败则按 `30s -> 60s -> 300s` 指数退避并在锁外快速短路，杜绝每次请求抢占 `INSTALL_LOCK`。
  - **JDK 25 `java.lang.classfile` 安全织入与基类 7 框架字段跳过规范（`ModuleFieldAccessTransformer`）**：
    - **严禁调用 `Class.forName`**：在 `transform` 内统一通过目标 `ClassLoader#getResource(internalName + ".class")` 读取字节流解析父类链与字段声明表（带并发缓存）；当 `classLoader == null` 或 `getResource` 返回 `null`（如内存动态类、隐藏类）时，安全缓存为 `UNKNOWN` 并返回 `false`（不织入、不抛异常）；
    - **精确方法范围**：当正在转换的类内部名等于 `"cn/game/games/core/BasePlayerModule"` 时立即返回 `null`；对子类跳过 `<init>`、`<clinit>` 及携带 **`ACC_BRIDGE`（`0x0040`）** 的编译器泛型桥接方法；**必须织入携带 `ACC_SYNTHETIC`（非 `ACC_BRIDGE`）的 `lambda$*` 方法体**，确保模块内异步回调 Lambda 直改字段 100% 被拦截；
    - **精确字段范围（完整排除 `BasePlayerModule` 全部 7 个基类框架字段）**：定义常量 `BASE_MODULE_FRAMEWORK_FIELDS = Set.of("log", "player", "playerId", "defaultDbMapperClass", "defaultSelectMethodName", "tableCount", "initial")`。对每个 `PUTFIELD` / `GETFIELD` 指令，先确认 `FieldInstruction#owner()` 属于 `BasePlayerModule` 子类体系，再沿字节码父类链按 `(fieldName, fieldDescriptor)` 解析该字段的**实际声明类**（因 `javac` 对子类访问继承的 `protected` 字段 `this.player`/`this.playerId` 生成的 `owner` 是子类而非基类）：若实际声明类为 `cn/game/games/core/BasePlayerModule`（或元数据解析失败为 `null` 且字段名命中 `BASE_MODULE_FRAMEWORK_FIELDS`），一律跳过织入；否则执行：
      - `PUTFIELD`：根据字段描述符是否为 Category-2（`"J"` 或 `"D"` 双槽位）分别生成栈平衡安全的钩子调用序列，调用 `ModuleFieldAccessGuard.beforeWrite(Object, String, String)V`；
      - `GETFIELD`：织入 `DUP; LDC owner; LDC fieldName; INVOKESTATIC ModuleFieldAccessGuard.beforeRead(Object, String, String)V`。

- **DC-06 串行域越界写硬阻断、读分级裁决与无代理降级保护契约（依据：`BR-04`, `EX-01`, `EX-02`, `EX-05`, `AC-02`）**：
  - `Player#getModule(Class<T>)` 保持纯引用读取不抛错；当未激活字节码织入时，由 `PlayerWriteGuard#begin(Player)`、`PlayerHelper#addResources`、`PlayerHelper#delResources` 调用 `ModuleFieldAccessGuard.verifyExplicitMutationOwnership(player, entryName)` 提供显式写入口降级保护（校验已在线且初始化完成的 `player` 当前处于 `currentEntityId == player.getPlayerId()` 或 `INIT_AND_LOAD` 豁免域）。
  - `ModuleFieldAccessGuard.beforeWrite(Object target, String ownerClass, String fieldName)`：
    - 若 `PRODUCTION`/`PRESSURE`、或 `!(target instanceof BasePlayerModule m)`、或 `!m.isInitializedForGuard()`、或 `currentExemption() == ExemptionReason.INIT_AND_LOAD`，立即 `return`；
    - 若 `currentEntityId == null || currentEntityId.longValue() != m.getOwnerPlayerId()`，在 `DEV`/`TEST`/`CHECK` 下立即抛出 `ArchitectureInvariantError("MAILBOX_WRITE_VIOLATION", ...)`。
  - `ModuleFieldAccessGuard.beforeRead(Object target, String ownerClass, String fieldName)`：
    - 若 `PRODUCTION`/`PRESSURE`、或 `!(target instanceof BasePlayerModule m)`、或 `!m.isInitializedForGuard()`、或 `currentExemption() != null`（命中 `INIT_AND_LOAD` / `SAVE_SNAPSHOT` / `GM_AND_INSPECT`），立即 `return`；
    - 若 `currentEntityId == null || currentEntityId.longValue() != m.getOwnerPlayerId()`：按 `GuardEnforcementMode` 裁决，`FAIL_FAST`（`TEST`/`CHECK` 默认）立即抛 `ArchitectureInvariantError("MAILBOX_READ_VIOLATION", ...)`；`WARN_ONLY`（`DEV` 默认）采用 `System.nanoTime()` + 按字段分桶 `AtomicLong` 限频输出结构化 `log.error` 诊断（**边界说明**：`DEV` 模式下通过 `GETFIELD` 取出集合引用后调用 `put`/`add` 的容器内脏写仅触发限频日志而不会硬阻断，`TEST`/`CHECK` 下才会 `FAIL_FAST`）。

---

### 3. 七段请求链路双域持久化与奖励守恒对账及防吞异常契约（`DC-07` ~ `DC-10`）

- **DC-07 请求级审计会话、`invokerEntered` 防重放与豁免协议集契约（依据：`BR-05`, `EX-01`, `EX-03`, `AC-03`, `AC-04`）**：
  - `RequestInvariantAuditor` 维护 `ThreadLocal<RequestAuditSession> ACTIVE_SESSION`：
  - **首行短路与完整系统/内部协议豁免集合**：
    - `RunMode` 为 `PRODUCTION`/`PRESSURE` 或生效模式为 `DISABLED` 时立即返回 `null`；
    - `playerId <= 0`、目标 `Player` 不存在、或协议属于以下系统生命周期与内部管理集合时返回 `null`：
      - 登录、重连、心跳、登出：`PlayerLoginRequest_01000001`、`PlayerReconnecRequest_01000065`、`PlayerHeartbeatRequest_01000005`、`PlayerLogoutRequest_01000003`；
      - 内部服务器间 RPC/发货转发与 GM/测试通道：高 8 位模块号为 **`0x7d`（`ServerHandler`）**、**`0x77`（`GmBaseHandler`）**、**`0x6f`（`TestHandler`，全名 `cn.game.games.net.game.handler.TestHandler`，继承自 `GameBaseHandler`）**，或当前 Handler 实例 `instanceof GmBaseHandler` / `instanceof ServerHandler`；
      - Handler 类标注了声明对应运行时规则名（`RUNTIME_REQUEST_AUDIT` 总豁免，或 `RUNTIME_REWARD_AUDIT` 仅豁免奖励守恒）的 `@ArchitectureGuardExempt`（注：因 `Invoker` 为单方法函数式接口且 `BaseHandler#CMD_INVOKERS` 未保存目标 `Method`，阶段一运行时豁免仅支持 Handler 类级，不支持方法级）。
  - **最外层重入保护与 `invokerEntered` 真执行门禁**：
    - 若 `ACTIVE_SESSION.get() != null`（嵌套子分发），`beginRequest` 返回 `null`，仅最外层会话在 `finally` 无条件执行 `ACTIVE_SESSION.remove()`；
    - `BaseHandler#dispatch` 在通过 `if (client.needProcess(protocol) && this.checkExt(client, protocol))` 后、执行 `invoker.invoke(client, message)` 前回调 `beforeInvokerInvoke(client, protocol)`，`GameBaseHandler` 在该钩子内调用 `RequestInvariantAuditor.markInvokerEntered(scopes.get().size() > depth)`；
    - **防重复 `seq` 缓存重放误报**：若请求因重复序号被 `GameClient#needProcess` 直接重放 `recentMessages` 缓存回包并返回 `false`（或被 `checkExt` 拦截），`invokerEntered` 保持 `false`，`endRequestAndVerify` 直接清理退出，绝不将缓存重放包误判为无账本伪造发奖！

- **DC-08 双域持久化往返闭环对账、受控冻结白名单与确定性嵌套遍历契约（`PersistenceAuditSnapshotter`：主表 CBOR 域 + 独立分表 `DbEntity` 域）（依据：`BR-05.2`, `EX-03`, `AC-03`）**：
  - 仅当 `session.isInvokerEntered() == true`、请求未抛异常且 `session.getLastErrorCode() == 0`（排除 `GameClient#sendProtocol` 已发出非零错误码或 `PlayerErrorPush_01000099` 早退的失败请求）时执行持久化闭环核验。
  - **专用双域快照采集器（`PersistenceAuditSnapshotter`，在 `GM_AND_INSPECT` 豁免域内运行，替代跳过 `transient` 的 `BasePlayerModule#inspectState`）**：
    1. **主表 CBOR 域（覆盖所有未标 `@JsonIgnoreType`［如排除纯运行态派生属性缓存 `AttrModule`］且未标类级 `@ArchitectureGuardExempt` 的模块，含常规模块与 `GuildModule`/`BattleModule`/`FriendModule`/`InviteModule`/`MailModule` 混合模块）**：
       - 沿子类链（`cursor != BasePlayerModule.class && cursor != Object.class`）反射遍历声明的非 `static`、非 `synthetic` 实例字段：**在 `depth == 0` 顶层强制包含子类声明的 `transient` 与 `@JsonIgnore` 字段**，仅排除以下四类合法非主表字段：
         - (a) 框架运行态引用与异步回调句柄：类型为 `Player`、`Logger`、`PlayerEventHandler`、`io.vertx.core.Future`、`io.vertx.core.Promise`、`java.util.concurrent.Future`、`PaymentCompletion`、`PaymentDedupStore.Completion` 及其泛型容器（精准覆盖 `PlayerModule#payCallback`、`PlayerModule#payRewards`、`PlayerModule#durablePayment`）；
         - (b) 同时标注了 `@Deprecated` 与 `@JsonIgnore` 的历史废弃兼容空壳字段（精准覆盖 `BattleModule#levels`、`HeroModule#illustrationsHeroQualitys`、`HeroModule#illustrationsHeroQualitysMax`、`PlayerModule#idsMap`、`PlayerModule#payRmbs`）；
         - (c) 显式标注了合法备案 `@ArchitectureGuardExempt` 的运行态缓存字段，或命中受控不可变冻结白名单 `LEGACY_TRANSIENT_RUNTIME_FIELDS`（按 `declaringClass.getName() + "#" + field.getName()` 精确匹配，严禁通配符；**新开发业务字段严禁未经审批设计评审加入此表**，任何未备案误标 `transient`/`@JsonIgnore` 的字段仍 100% 检出 `PERSISTENCE_ROUNDTRIP_MISMATCH`）的以下 **14 项**存量合法非持久化运行态/派生索引/句柄字段：
           - `cn.game.games.net.game.module.item.AbstractItemNoStackModule#id_items`（由 `uid_items` 在 `initFromDbAfter()` 重建的 `configId` 二级派生索引，一次覆盖 `Hero`/`HCHero`/`Equip`/`Gem`/`DefenceSkin`/`Dragon`/`DragonSkill`/`Fashion`/`Sword` 9 个子类）；
           - `cn.game.games.net.game.module.battle.BattleModule#lastBattleRewards`（单局战斗临时双倍奖励缓存）；
           - `cn.game.games.net.game.module.battle.BattleModule#attackingUid`（单局战斗临时子玩法唯一 ID）；
           - `cn.game.games.net.game.module.battle.BattleModule#randomSeed`（单局战斗临时随机种子）；
           - `cn.game.games.net.game.module.battle.BattleModule#reliveCountPerBattle`（单局复活计数，`BattleStart` 清零）；
           - `cn.game.games.net.game.module.battle.BattleModule#adRogueCountPerBattle`（单局广告全肉鸽计数，`BattleStart` 清零）；
           - `cn.game.games.net.game.module.friend.FriendModule#myApplications`（登录期在 `initFromDb` 从 `FriendApplication` 行重建的派生索引）；
           - `cn.game.games.net.game.module.ginseng.GinsengTreeModule#fruitTimer`（Vert.x 果实定时器句柄，`onLogin` 重建）；
           - `cn.game.games.net.game.module.shop.limitedtimegift.LimitedTimeGiftModule#limitedTimeGiftCheck`（条件监听缓存，`onLogin`/`LevelUp`/`FuncOpen` 重建）；
           - `cn.game.games.net.game.module.currency.MoneyRecoverModule#timerTask`（Vert.x 体力恢复定时器句柄映射，`LoginFinish` 重建）；
           - `cn.game.games.net.game.module.pvp.OfflineBattleModule#usedPidList`（单次刷新已出现对手去重缓存）；
           - `cn.game.games.net.game.module.pvp.OfflineBattleModule#tempRefreshList`（单次刷新 5 个临时对手 `SimplePlayer` 视图，`initFromDbAfter`/`LoginSuccess` 清空）；
           - `cn.game.games.net.game.module.pvp.OfflineBattleModule#inBattlePlayer`（当前挑战中临时对手快照，重连/`initFromDbAfter` 清空）；
           - `cn.game.games.net.game.module.quest.QuestModule#challenges`（历史支线挑战表遗留字段，原 `QuestChallengeMapper` 与 `addChallengeScore` 已注释停用）；
         - (d) 归属于下方“独立分表 `DbEntity` 域”的 6 个独立表实体/容器字段（`BattleModule#helpData`、`FriendModule#friends`、`FriendModule#applications`、`GuildModule#guildJoin`、`MailModule#mails`、`MailModule#notice`）。
       - **确定性嵌套对象遍历边界（同时适用于主表域与独立分表域的 `depth >= 1` 子对象）**：
         - **最大递归深度**：`MAX_DEPTH = 8`（`depth = 0` 为模块直接字段；超过 `MAX_DEPTH` 返回哨兵 `"<maxDepth>"`）；
         - **祖先链环检测**：使用 `IdentityHashMap<Object, Boolean> activeAncestors` 并在 `finally` 移除当前节点（命中祖先返回 `"<circular:" + simpleName + ">"`，非祖先的 DAG 共享引用仍正常展开）；
         - **容器与数组确定性上限**：`MAX_ELEMENTS = 200`（超限时追加 `"_truncated": true` 与 `"_totalSize": size`）；对非保序 `Map`（非 `LinkedHashMap`/`SortedMap`）在超过上限前按 `String.valueOf(key)` 字典序排序切片并输出以字符串为键的 `LinkedHashMap`，对非保序 `Set` 按元素规范快照字符串排序切片，防止 CBOR 反序列化改变哈希桶序造成误报；
         - **嵌套 POJO 过滤规则（`depth >= 1`）**：在非顶层对象内一律跳过 `static`、`synthetic`、`Player`、`Logger`、**`transient`** 与 **`@JsonIgnore`** 字段（确保 `PlayerActivityManager#player`、`ActivityBase#player`、`Mail#attachmentList` 等合法运行态反向引用与懒解析缓存绝不引发误报）；对 `java.`/`javax.`/`sun.`/`jdk.`/`io.netty.`/`io.vertx.`/`org.slf4j.` 包下非基础值类型返回 `"<opaque:" + simpleName + ">"`；对 `com.google.protobuf.Message` 作为不可变叶子节点按类全名 + `toByteArray()` 编码值比对，不反射 Protobuf 内部字段。
       - **主表 CBOR 域核验规则**：若某模块请求后的主表 CBOR 域快照 `afterMain` 较 `beforeMain` 发生变更：
         - 首先核验 `session.isWriteGuardEntered() == true`（确认变更发生在 `PlayerWriteGuard` 有效保护下；只读协议未改状态则合法放行）；
         - 随后在 `SAVE_SNAPSHOT` + `INIT_AND_LOAD` 豁免域内，构造仅含本次主表变更模块的 `HashMap<String, BasePlayerModule>`，调用 `CborSnappyUtil.compress` -> `CborSnappyUtil.decompress` 还原出冷读模块实例 `reloaded`，以完全相同的 `extractMainDomainSnapshot` 提取 `reloadedMain` 与 `afterMain` 深度比对。任何未备案误标 `transient`/`@JsonIgnore` 或反序列化丢失的业务字段必将触发 **`PERSISTENCE_ROUNDTRIP_MISMATCH`**！
    2. **独立分表 `DbEntity` 域（仅针对 `module.alwaysStoreDataInStandaloneTable() == true` 的模块）**：
       - 根据 `module.getConfiguredDbMapperClasses()`（即 `defaultDbMapperClass()` 配置的克隆 Mapper 数组），识别该模块中标记为 `transient` 或 `@JsonIgnore` 且其类型（或集合/Map 元素类型）为 `getMapperClass()` 指向上述 Mapper 的 `DbEntity` 字段，按 `Class<?> mapperClass` 分组并使用上述 `depth >= 1` 确定性嵌套遍历规则（自动跳过 `Mail#attachmentList` 等 `DbEntity` 内部 `transient` 懒解析缓存！）采集请求前后值快照 `beforeStandaloneByMapper` 与 `afterStandaloneByMapper`；
       - `DAO.execute`、`DAO.executeDbTaskList` 与 `DAO.invoke` 在方法最顶部（沙盒短路之前）调用 `RequestInvariantAuditor.recordDaoOperation(mapperClass, method, args)`：采用显式写方法前缀白名单（`insert`/`update`/`delete`/`save`/`replace`/`merge`/`upsert`/`batchinsert`/`batchupdate`/`batchdelete`/`batchsave`/`batchreplace`/`batchmerge`/`batchupsert`/`remove`/`clear`/`del`/`discard`/`addjson`/`setjson`/`addtojsonarray`/`executesql`）登记 `session.recordedWriteMappers`，`select`/`get`/`find`/`count`/`query`/`list`/`load`/`exists`/`has`/`check`/`search` 等只读方法（与 `SandboxExecutionGuard` 共享同一只读前缀源）绝不误放行也不误旁路；**同步请求的独立表写入禁止使用 `DAO.execute(Callable)` 包裹**（统一走同步登记意图的 `DAO.execute(mapperClass, method, args)` 或 `executeDbTaskList`），避免 Worker 晚于请求结算关闭时丢记录（命中已关闭会话时 `callWithInheritedSession` 仅记 `log.warn`）；
       - **按 Mapper 精确触发核验**：遍历 `afterStandaloneByMapper`，**仅当某个 `mapperClass` 对应的 `DbEntity` 子快照较请求前发生实质变更**，且 `session.recordedWriteMappers` 未包含该 `mapperClass` 时，才触发 **`STANDALONE_TABLE_UNPERSISTED_MUTATION`**（确保 `GuildDonateRequest_40000067` 修改主表 `donateMap` 时不误杀 `GuildJoinMapper`，且 `MailListRequest_12000001` 触发 `Mail#getAttachmentList()` 懒解析时不误杀 `MailMapper`！）。

- **DC-09 协议回包 `RewardInfo`、`RewardPush` 作用域抵扣、早退错误码与事件深度衍生隔离守恒契约（依据：`BR-05.3`, `AC-03`）**：
  - **第一阶段边界说明**：当前审计会话 `RequestAuditSession` 覆盖同步请求分发生命周期（`dispatch` 结束即置位 `volatile boolean closed = true` 并清理 `ACTIVE_SESSION`，同步加锁保护账本防异步 Worker 线程悬垂/并发写入）；跨异步回调 `Future`/`onSuccess` 回包的显式请求句柄追踪留待第二阶段扩展。
  - **权威入账与事件传播深度分离**：
    - `Player` 的两个 `fireAndHandleEvent` 重载在 `try ... finally` 中调用 `RequestInvariantAuditor.enterEventDispatch()` / `exitEventDispatch()` 维护当前会话的 `eventDispatchDepth`；
    - `PlayerHelper.addResources(Player, int, int, OpType, boolean)` 在 `rewards = goodsModule.addReward(id, value, opType)` 返回后调用 `RequestInvariantAuditor.recordCreditedRewards(player.getPlayerId(), rewards, opType, notify)`：
      1. 所有产出的 `rewards` 一律按第二节核对表归一化累加至 **`totalCreditedLedger`**（代表本次请求真实落入玩家背包/资产的全部权威上限；负数奖励经回调统一由 `RequestInvariantAuditor#handleViolation` 携带真实 `playerId` 按模式裁决 `REWARD_NEGATIVE_COUNT`，`DEV` 仅告警不打崩请求）；
      2. 仅当 **`eventDispatchDepth == 0` 且 `opType != OpType.Init`** 时，将该批 `rewards` 统一累加至 **`unnotifiedDirectLedger`**（不论 `notify` 为 `false` 还是 `true`，避免同请求混用 `notify=false/true` 时后者发出的 `RewardPush` 双重抵扣抹平前者漏填），由真正出站的 `RewardPush_55000501`/`RewardShowPush_55002501` 或业务 `Response` 自然抵扣。
  - **出站错误码记录、推送抵扣与业务 `Response` 提取（`GameClient#sendProtocol` 钩子，仅在 `session.isInvokerEntered() == true` 时记录）**：
    - 若出站包 `errorCode != 0`（含 `PlayerErrorPush_01000099` 与非零业务 `*Response_*`），**在任何跳过或忽略判断之前**立即执行 `session.setLastErrorCode(errorCode)`，同时若错误回包携带 `RewardInfo` 仍会提取并累加至 `totalOutboundNotifiedLedger` 及执行负数核验；请求结束时若 `lastErrorCode != 0` 或抛出异常，跳过常规成功态对账，但若前半段已存在权威入账（`!totalCreditedLedger.isEmpty()`）则触发 **`FAILED_REQUEST_PARTIAL_CREDIT`** 拦截半截事务，并执行 `verifyOutboundNotExceedCredited` 防异常/失败路径超发或伪造发奖；
    - 若出站 `msgId` 为 **`RewardPush_55000501` 或 `RewardShowPush_55002501`**：解析该推送包中的 `rewards` 列表并**一律累加至 `totalOutboundNotifiedLedger`**（用于拦截伪造推送或与 `Response` 双重通知）；同时**仅在 `session.getEventDispatchDepth() == 0` 时**从 `unnotifiedDirectLedger` 中逐项抵扣减除对应数量，防止 `eventDispatchDepth > 0`（如 `PlayerModule` `LevelUp`）推送的同物品 ID 衍生奖励掩盖主响应漏填；
    - 忽略 `PlayerErrorPush_01000099`（已记录 `lastErrorCode`）、`SpendPush_55001501`、`GoodsUpdatePush_55003501`；其他消息名含 `Push_` 的主动推送包若定义含 `RewardInfo` 字段，同样纳入 `totalOutboundNotifiedLedger`（防超发）并在 `eventDispatchDepth == 0` 时抵扣 `unnotifiedDirectLedger`（`CUSTOM_PUSH`）；
    - 对捕获到的业务 `*Response_*` 包（`errorCode == 0`），通过 `PbProtocol.parsersMap.get(msgId)` 解析 `Message`，递归提取其中所有 `RewardInfo` 字段归一化并同时累加至 `responseRewardLedger` 与 `totalOutboundNotifiedLedger`，并锁存 `anyResponseHasRewardField`（基于 `RewardLedgerNormalizer.hasAnyRewardInfoField` 递归检测含嵌套子消息的 `RewardInfo` 字段，防止多回包覆盖）。
  - **双向守恒判定（仅在 `invokerEntered == true`、`session.getLastErrorCode() == 0` 时执行）**：
    1. **防伪造推送/预览/双重通知超发（`REWARD_RESPONSE_EXCEEDS_LEDGER`）**：**无论是否捕获到同步业务 `Response`**，对 `totalOutboundNotifiedLedger`（`Response` + `RewardPush` / `RewardShowPush`）中每一项 `(key, notifiedCount)`，强制要求 `totalCreditedLedger.getOrDefault(key, 0L) >= notifiedCount`，超出即违背；
    2. **防显式回包协议静默漏填或部分漏填奖励（`REWARD_RESPONSE_OMITTED`，需同步捕获到业务 `*Response_*`）**：在扣除所有 `eventDispatchDepth == 0` 的 `RewardPush_55000501` / `RewardShowPush_55002501` 后，若 `unnotifiedDirectLedger` 仍非空且 `anyResponseHasRewardField == true`，逐键核验 `responseRewardLedger.getOrDefault(key, 0L) >= expected`，任一键不足立即判定为漏填回包违背！

- **DC-10 `ArchitectureInvariantError` 五大边界零盲区防吞（含 `Player#handleFail` 与 `ProtocolSimulationService` 异步/并发回传）及裁决契约（依据：`BR-05.4`, `EX-02`, `AC-02`, `AC-03`）**：
  - 当 `RequestInvariantAuditor` 检出违背时，按 `GuardEnforcementMode`（`DC-05`）裁决：`FAIL_FAST`（`TEST`/`CHECK` 默认）立即抛 `ArchitectureInvariantError`；`WARN_ONLY`（`DEV` 默认）记录携带完整差异明细的 `log.error`（再次强调：`PUTFIELD` 越界写始终为 `FAIL_FAST`）。
  - **五大执行边界零盲区防吞硬约束**：
    1. **`BaseHandler` & `GameBaseHandler`**：`ArchitectureInvariantError extends AssertionError` 天然穿透 `BaseHandler` 的 `catch (Exception e)`，且 `BaseHandler#dispatch` 在 `catch (Exception e)` 首行检测 `ArchitectureInvariantError.findInChain(e)` 拦截被 `RuntimeException`/`CompletionException`/`InvocationTargetException` 包装的违背错误并原样重抛；`GameBaseHandler` 在 `catch (Throwable t)` 记录 Trace 后原样 `throw t`；
    2. **`MailboxProcessor#processTask`**：在 `catch (Throwable e)` 中通过 `ArchitectureInvariantError.findInChain(e)` 检测，一旦命中立即以 `LOGGER.error` 输出完整堆栈，**强制跳过任何 `ErrorHandler` 重试策略**，直接调用 `failTask` 结束该任务；
    3. **`ProtocolSimulationService#invoke`、`#invokeConcurrent` & `#captureSnapshotSafe`**：
       - `invoke()`：在邮箱回调 lambda 内声明 `ArchitectureInvariantError invariantError = null;`；前置快照 `beforeSnapshot`、主执行 `catch (Throwable t)` 与 `finally` 中的后置快照 `afterSnapshot` 一旦命中 `ArchitectureInvariantError.findInChain(t)`，均记录携带 `playerId`/`msgName`/`invariantCode` 的 `log.error` 并保存到 `invariantError`；`finally` 完成全部原有探针/沙盒/Trace 清理后，若 `invariantError != null` 则调用 `future.completeExceptionally(invariantError)` **并跳过 `future.complete(outcome)`**（防止回调直接抛出导致 `future` 挂起超时被吞）；外层调用线程在 `catch (ExecutionException e)`（置于 `catch (Exception e)` 之前）解包 `ArchitectureInvariantError.findInChain(e)`，命中时记 `log.error` 并**原样重抛 `ArchitectureInvariantError`**；
       - `invokeConcurrent()`：使用 `AtomicReference<ArchitectureInvariantError> firstInvariantError = new AtomicReference<>();` 在工作虚拟线程 `catch (Throwable t)` 中捕获首个不变量错误（`compareAndSet(null, found)` 并记 `log.error`），在 `doneLatch.await(...)` 返回后、执行 `afterState` 采集与 `summary.put("ok", true)` 之前检查 `firstInvariantError.get()`，非空即记 `log.error` 并于调用线程**原样重抛**；
       - `captureSnapshotSafe()`：命中 `ArchitectureInvariantError.findInChain(t)` 时记 `log.error` 并原样重抛；
    4. **`AcceptanceContext` & `ModuleAcceptanceEngine`**：`AcceptanceContext` 在单条契约/矩阵微环捕获到 `ArchitectureInvariantError`（或 cause 链）时，记录 `log.error`，将该用例硬归因为 `ASSERTION_FAILED`（标注 `[ARCHITECTURE_INVARIANT_VIOLATION]`），绝不归为 `PROVISION_FAILED`；`ModuleAcceptanceEngine#runSuite`（含 `runContractCases` / `runMatrixScan`）外层 `catch (Throwable t)` 若命中 `ArchitectureInvariantError.findInChain(t)`，记录 `log.error` 后**直接向上重抛**，严禁吞入 `ctx.addWarning(...)` 造成 `report.isSuccess() == true` 假绿；
    5. **`Player#handleFail` 与 `FuncModule#gmUnlockAllFuncs`**：`Player#handleFail(Message response, Throwable t)`（覆盖 `handleFail(Throwable)` 与 `handleFailFunction(Throwable)` 委托入口，一次性护住 `GuildHandler` 10 处 `catch (Throwable t)` 与全仓异步 `handleFail` 回调）及 `FuncModule#gmUnlockAllFuncs()` 的 `catch (Throwable t)` 在方法/分支顶部检测 `ArchitectureInvariantError.findInChain(t)`，命中时记录含 `playerId` 与上下文的 `log.error` 完整堆栈并**原样重抛**，严禁降级为 `ErrorMsgEnum.unknown` 或仅记 `warn` 吞没。

---

## 四、 设计风险与兼容性约束（`DR-*`）

- **DR-01 Category-2（`long`/`double`）字段写指令栈平衡与 `lambda$*` 织入安全性（依据：`BR-04`, `AC-02`）**：
  - `long` 与 `double` 占用 2 个操作数栈槽位，`ModuleFieldAccessTransformer` 必须按字段类型描述符分支处理单/双槽位栈平衡（或使用 `CodeBuilder#allocateLocal` 暂存写入值后调用 `beforeWrite` 再压栈执行 `PUTFIELD`），由 JDK 25 `ClassFile.of()` 自动重算 `maxStack` 与 `StackMapTable`，并在单测中覆盖普通方法与 `lambda$*` 闭包内读写 `int`/`long`/`double`/`Object` 字段。

- **DR-02 双域快照增量 CBOR 往返性能控制（依据：`BR-05.2`, `EX-01`, `AC-03`）**：
  - `PersistenceAuditSnapshotter` 仅在内存中提取轻量字段值树，先筛出主表 CBOR 域发生变更的 1~3 个模块，仅对变更模块子集执行 `CborSnappyUtil` 压缩解压往返，且仅对 `FieldInstruction#owner()` 属于 `BasePlayerModule` 继承链的字段织入字节码钩子，确保 `MATRIX_SCAN` 数千行配表扫描耗时无显著退化。

- **DR-03 存量非持久化模块/字段冻结清单与嵌套对象 `transient` 防误杀边界（依据：`BR-05.2`, `AC-03`）**：
  - 经全仓 59 个 `BasePlayerModule` 传递子类核查，`AttrModule`（`@JsonIgnoreType`）、3 个运行态句柄字段（`PlayerModule`）、5 个 `@Deprecated + @JsonIgnore` 废弃字段、6 个独立分表 `DbEntity` 字段以及 14 个 `LEGACY_TRANSIENT_RUNTIME_FIELDS`（含 `AbstractItemNoStackModule#id_items`、`BattleModule` 5 个战斗临时字段、`FriendModule#myApplications`、`GinsengTreeModule#fruitTimer`、`LimitedTimeGiftModule#limitedTimeGiftCheck`、`MoneyRecoverModule#timerTask`、`OfflineBattleModule` 3 个临时字段、`QuestModule#challenges`）均已精确分类；`depth >= 1` 嵌套 POJO 跳过 `transient`/`@JsonIgnore`（覆盖 `PlayerActivityManager#player` 与 `Mail#attachmentList`）；冷读还原的临时模块实例仅用于只读比对，绝不调用 `initDefault` 或挂载监听，零副作用污染。

- **DR-04 异步挂起订单、重复 `seq` 重放与级联事件发奖防误判（依据：`BR-05.3`, `EX-03`, `AC-03`）**：
  - 重复 `seq` 缓存重放由 `invokerEntered == false` 精准短路；无代金券外部 RMB 支付挂起未同步回包由“未捕获同步业务 `Response`”自动跳过；批量 `notify=true` 与事件级联发奖分别由 `eventDispatchDepth == 0` 的 `RewardPush_55000501` 抵扣和 `eventDispatchDepth > 0` 精确分流，彻底消除复杂业务链路误报。

- **DR-05 动态自挂载并发安全、`retransformClasses` 隔离与 `game/pom.xml` 全局 `RunMode` 影响（依据：`BR-04`, `EX-01`, `EX-05`, `AC-03`）**：
  - 动态自挂载生成的临时 Manifest JAR 写入按用户隔离的私有子目录（POSIX 下收紧为 `0700` 并在文件名附带原始用户名短哈希，复用前校验属主、无 group/world 写权限及 JAR 仅含 `META-INF/MANIFEST.MF`，不使用 `deleteOnExit` 以避免多进程并发误删）；`ModuleMailboxGuardInstaller` 使用 `synchronized (INSTALL_LOCK)` 门闩与 `volatile` 状态位防范并发半初始化，逐类过滤 `isModifiableClass` 并跳过 6 个生产守卫类，以 `ModuleFieldAccessTransformer` 安装期真实 `wovenClasses`/`transformFailures` 计数裁决成功态（`transformFailures > 0 && wovenClasses == 0` 时移除转换器并保持 `instrumented = false`）；`classFileFor(loader)` 直接缓存 `ClassFile` 并使用持有 `WeakReference<ClassLoader>` 且启用 `.cached()` 的 `ClassHierarchyResolver`；热更新 `captureCurrentBytecode` 抓包期间通过线程级标记临时绕过守卫转换器，并在退出最外层抓取后经 `postCaptureRetransformPredicate` 回调重新触发 `retransformClasses` 恢复目标类守卫；动态生成的 `BasePlayerModule` 子类若在既有外部类加载后才出现，不支持对已跳过外部类做反向补织。
  - `game/pom.xml` 全局配置的 `<argLine>-XX:+EnableDynamicAgentLoading -Djdk.attach.allowAttachSelf=true -Dserver.run.mode=TEST</argLine>` 会使未显式设置 `RunMode` 的既有 `game` 测试（如 `state-integrity`、`first-charge-calibration`、`module-acceptance-platform`）从原默认 `RunMode.PRODUCTION` 切换为 `RunMode.TEST`（自动激活运行时守卫）；实现期必须实测回归上述全部 Profile，严禁跳过。

- **DR-06 存量业务代码零破坏与冻结基线边界（依据：`BR-02`, `EX-04`, `AC-01`, `AC-03`）**：
  - 严禁追溯式批量改写未触达的存量业务类；存量历史违规精确录入 `arch-guard-baseline.json` 冻结，本次新增守卫与测试代码自身 100% 遵守 `coding-style.md`（零 `import static`、零违规时钟、每个 `catch` 至少 `log.warn(..., e)`、全中文注释无 AI 水印）。

---

## 五、 测试性与验证契约（`TW-*`）

- **TW-01 静态架构门禁五大确定性规则、缺失目录 Fail-Closed 与冻结基线正反例自证（依据：`BR-01`, `BR-02`, `EX-04`, `AC-01`）**：
  - 在 `ArchitectureGuardSuiteTest` 中：① 验证全工程 5 模块真实 `target/classes` 扫描零新增违规，且传入缺失/空目录时必抛 `IllegalStateException`；② 用 `java.lang.classfile.ClassFile.of().build(...)` 动态合成违规字节码样本，逐一验证五大 `GuardRuleId`（含确认 `PlayerActivityManager` 类多例对象不被误判、未覆写或恒返 `null` 的 `DbEntity#getMapperClass` 被检出）、空白 `@ArchitectureGuardExempt` 及 `*` 通配损坏基线 100% 精准拦截。

- **TW-02 动态自挂载强自检、`lambda$*` 闭包与四类型字段 `PUTFIELD`/`GETFIELD` 越界及豁免正反例（依据：`BR-03`, `BR-04`, `EX-02`, `EX-05`, `AC-02`）**：
  - `RuntimeArchitectureGuardTest` 首行断言 `ModuleMailboxGuardInstaller.installIfEligible() && ModuleMailboxGuardInstaller.isBytecodeGuardInstrumented()` 为 `true`；
  - 覆盖 `int`、`long`、`double`、`String` 字段在普通方法与异步 `lambda$*` 方法体内的跨线程/跨玩家 `PUTFIELD`（硬抛 `ArchitectureInvariantError`）、`GETFIELD`（`TEST` 抛错、`DEV` 限频 `ERROR` 日志），以及 `INIT_AND_LOAD`、`SAVE_SNAPSHOT`（含 `PlayerDataSnapshot`、`SimplePlayer`）、`GM_AND_INSPECT`（含 `PlayerInspectService`、`toGmProto`）合法放行。

- **TW-03 双域持久化往返闭环正反例、冻结白名单与嵌套 POJO `transient` 边界测试（依据：`BR-05.2`, `EX-03`, `AC-03`）**：
  - 验证：① 常规或混合模块修改了**未备案**误标 `transient` / `@JsonIgnore` 的业务字段 -> 请求结束立即抛出 `ArchitectureInvariantError`（`PERSISTENCE_ROUNDTRIP_MISMATCH`）；② 修改 `LEGACY_TRANSIENT_RUNTIME_FIELDS` 中合法运行态字段（至少覆盖 `AbstractItemNoStackModule#id_items`、`BattleModule` 单局字段、`FriendModule#myApplications`）及嵌套 POJO 合法 `transient` 字段（`PlayerActivityManager#player`、`Mail#attachmentList`）-> 零误报通过；③ 混合模块（如 `GuildModule`）仅修改主表 CBOR 字段未调 `GuildJoinMapper` -> 主表 CBOR 往返通过且零误报；④ 独立表/混合模块修改了关联 `defaultDbMapperClass()` 的 `DbEntity` 字段但未调用 `DAO` 写方法 -> 立即抛出 `ArchitectureInvariantError`（`STANDALONE_TABLE_UNPERSISTED_MUTATION`），调用 `DAO` 后（含沙盒号段玩家）正常通过；⑤ 纯只读不开启 `PlayerWriteGuard` 的 `MailListRequest_12000001`（含触发 `Mail#getAttachmentList()` 懒解析）零误报通过。

- **TW-04 回包 `RewardInfo` 账本守恒、`RewardPush` 作用域抵扣、早退错误码与全链路防吞测试（依据：`BR-05.3`, `EX-02`, `AC-03`）**：
  - 验证：① 未调 `addResources` 伪造 `RewardInfo` 或超额回包 -> 抛 `REWARD_RESPONSE_EXCEEDS_LEDGER`；② `addResources(..., notify=false)` 主链路发奖未推送且漏填定义了 `RewardInfo` 字段的 `Response` -> 抛 `REWARD_RESPONSE_OMITTED`；③ 批量 `addResources(player, int[][], opType, true)` 下发 `RewardPush_55000501` 与重复 `seq` 缓存重放 -> 零误报通过；④ **`eventDispatchDepth > 0` 时推送同物品 ID 的 `RewardPush_55000501`（如 `PlayerModule` `LevelUp`）不得抵扣主请求 `unnotifiedDirectLedger`**，主响应漏填仍精准报 `REWARD_RESPONSE_OMITTED`；⑤ **Handler 调用 `client.sendProtocol(PlayerErrorPush_01000099, errCode)` 非零早退（未抛 `LogicException`）时，不误按 `errorCode == 0` 触发持久化闭环报错**；⑥ **`Player#handleFail(Message, Throwable)`（模拟 `GuildHandler` `catch (Throwable t)` 路径）、`FuncModule#gmUnlockAllFuncs`、`ProtocolSimulationService#invoke`（真实异步 `MailboxProcessor` 下校验通过 `completeExceptionally` 立即解包重抛且绝不挂起超时）、`ProtocolSimulationService#invokeConcurrent`（虚拟线程 `AtomicReference` 原样回抛且绝不返回 `ok: true`）、`MailboxProcessor`（带重试策略任务）与 `ModuleAcceptanceEngine`** 遇到 `ArchitectureInvariantError` 时绝不重试、绝不降级、绝不吞没。

- **TW-05 `PRODUCTION`/`PRESSURE` 短路验证及全局 `server.run.mode=TEST` 下全量存量套件回归（依据：`EX-01`, `AC-03`, `AC-04`）**：
  - 切换 `RunMode.PRODUCTION` 与 `RunMode.PRESSURE`（`finally` 恢复）验证所有运行时守卫首行物理短路（且确认 `game.guard.enforcement=WARN_ONLY` 不降级非生产态 `PUTFIELD` 硬阻断）；
  - 在 **`GuardEnforcementMode.FAIL_FAST` 强制激活态**（`-Dgame.guard.enforcement=FAIL_FAST`）下，在 `RuntimeArchitectureGuardTest` 中直接驱动已注册的存量模块验收套件（含 `Item`/`Shop`/`Guild` 等，覆盖混合模块 `GuildDonateRequest_40000067`、独立表 `MailListRequest_12000001` 及 `ShopItemListRequest_15000001` / `ShopItemBuyRequest_15000003` 跨天不先查直写 + `CborSnappyUtil.decompress(...)` 冷重载断言）；
  - 因 `game/pom.xml` 全局配置 `-Dserver.run.mode=TEST`，**必须实测回归全部受影响 Profile**：`-Profile arch-guard`、`-Profile module-acceptance-platform`、`-Profile state-integrity`、`-Profile first-charge-calibration`、`-Profile workspace-syntax`、`-Profile workspace-contract` 全部绿灯通过。

---

## 六、 遗留系统与公共分发 8 维新旧行为差分矩阵（对齐 `04_change_impact.json`）

| # | 生命周期切面 (`facetId`) | 覆盖结论 | 生产与压测态 (`PRODUCTION` / `PRESSURE`) 及合规存量协议 (`ShopItemBuyRequest_15000003`、`GuildDonateRequest_40000067`、`MailListRequest_12000001` 等) | 非生产测试/开发态新增守卫行为 (`TEST` / `CHECK` / `DEV`) | 代码落点证据 |
|---|---|---|---|---|---|
| 1 | 前置与初始化 (`INIT`) | `TOUCHED` | `IDENTICAL_TO_LEGACY`：`PRODUCTION`/`PRESSURE` 不挂载字节码转换器；玩家初始化业务状态完全不变。 | `INTENTIONAL_DIFF`：非生产态复用 `HotUpdateInstrumentationBridge` 或动态自挂载 `DynamicGuardAgentBridge` 织入字段守卫；模块初始化与沙盒创建绑定 `INIT_AND_LOAD` / 沙盒邮箱作用域。 | `ModuleMailboxGuardInstaller#installIfEligible`、`BasePlayerModule#initDefault`、`SandboxExecutionGuard#acquireSandboxPlayer` |
| 2 | 查询与展示 (`QUERY`) | `TOUCHED` | `IDENTICAL_TO_LEGACY`：`ShopItemListRequest_15000001`、`MailListRequest_12000001`、`GuildInfoRequest_40000021` 等合规查询接口与 `SimplePlayer` / `PlayerInspectService` 返回载荷与生产性能 100% 不变。 | `INTENTIONAL_DIFF`：`PlayerInspectService`/`toGmProto` 包裹 `GM_AND_INSPECT`，`SimplePlayer` 包裹 `SAVE_SNAPSHOT`；查询若发生懒重置却误标 `transient` 或漏写独立表，在 `TEST`/`CHECK` 抛 `ArchitectureInvariantError`。 | `GameBaseHandler#dispatch`、`PersistenceAuditSnapshotter`、`PlayerInspectService#captureModulesSnapshot` |
| 3 | 通用校验链 (`VALIDATE`) | `TOUCHED` | `IDENTICAL_TO_LEGACY`：`BaseHandler` `needProcess` 序号重放与 `GameBaseHandler#checkExt` 功能开启、登出拦截、`PlayerWriteGuard` 零旁路保留。 | `INTENTIONAL_DIFF`：`BaseHandler#beforeInvokerInvoke` 精确区分真执行与缓存重放；新增五规则确定性字节码静态扫描与运行期 `ModuleFieldAccessGuard` 校验。 | `BaseHandler#beforeInvokerInvoke`、`ArchitectureBytecodeScanner`、`ModuleFieldAccessGuard` |
| 4 | 业务状态变更 (`MUTATE`) | `TOUCHED` | `IDENTICAL_TO_LEGACY`：玩家邮箱内修改模块字段（含普通方法与内部 Lambda）、批量扣费行为 100% 不变。 | `INTENTIONAL_DIFF`：`MailboxProcessor`、`InlineSandboxProcessor` 与双轨验收驱动阶段绑定 `MailboxExecutionScope`；跨线程/跨玩家 `PUTFIELD`（含 `lambda$*`）硬抛 `ArchitectureInvariantError`。 | `MailboxProcessor#run`、`ModuleFieldAccessTransformer`、`AcceptanceContext` |
| 5 | 持久化落库 (`PERSIST`) | `TOUCHED` | `IDENTICAL_TO_LEGACY`：`PlayerDataSnapshot#capture`、`PlayerSaveCoordinator#submit` 与 `DAO` 真实写库链路及 CBOR 落盘字节 100% 不变。 | `INTENTIONAL_DIFF`：`PersistenceAuditSnapshotter` 双域分流核验主表 CBOR 冷读往返（含检出误标 `transient`）与独立表按 `Mapper` 的 `DAO` 写意图，对混合模块零误杀。 | `PersistenceAuditSnapshotter`、`PlayerDataSnapshot#capture`、`DAO#execute` |
| 6 | 跨周期重置 (`RESET`) | `INHERITED` | `IDENTICAL_TO_LEGACY`：完全继承既有 `DateUtil` 自然日/05:00 业务日跨天与写入口防卫性自愈重置逻辑。 | `INHERITED`：不改写业务周期口径，`BasePlayerModule#resetForTest` 绑定实体作用域，跨周期重置结果受双域持久化闭环自动守护。 | `PlayerHelper#refreshDay`、`BasePlayerModule#resetForTest`（由 `TC-AGP-07` 表征锁死） |
| 7 | 序列化与回包 (`SERIALIZE`) | `TOUCHED` | `IDENTICAL_TO_LEGACY`：对外 Protobuf 二进制编码、`recentMessages` 缓存重放及 `RewardPush` 通知行为 100% 不变。 | `INTENTIONAL_DIFF`：采集权威 `List<RewardInfo>`，结合 `RewardPush_55000501` 抵扣与 `eventDispatchDepth` 衍生隔离，校验业务 `Response` 奖励不伪造、不超发、不漏填。 | `PlayerHelper#addResources`、`Player#fireAndHandleEvent`、`GameClient#sendProtocol`、`RewardLedgerNormalizer` |
| 8 | 异常清理与补偿 (`COMPENSATE`) | `TOUCHED` | `IDENTICAL_TO_LEGACY`：`LogicException` 仍由 `BaseHandler` 转换为对应业务错误码回包，`PlayerWriteGuard.Scope` 照常关闭。 | `INTENTIONAL_DIFF`：`ScopedValue` 自动退栈，`ACTIVE_SESSION.remove()` 无条件清理；`ArchitectureInvariantError` 在 `MailboxProcessor`（禁重试）、`ProtocolSimulationService#invoke/#invokeConcurrent`（异步 `completeExceptionally` + 并发 `AtomicReference` 直抛）、`ModuleAcceptanceEngine`（直抛）、`Player#handleFail`（直抛）与 `FuncModule#gmUnlockAllFuncs`（直抛）全链路防吞。 | `MailboxProcessor#processTask`、`ProtocolSimulationService#invoke`、`ProtocolSimulationService#invokeConcurrent`、`ModuleAcceptanceEngine#runSuite`、`Player#handleFail`、`FuncModule#gmUnlockAllFuncs` |

---

## 七、 已确认关键架构决策与状态清理自检汇总

1. **已确认架构决策汇总**：
   - **静态门禁（1A）**：JDK 25 原生 `java.lang.classfile` 确定性字节码扫描（5 模块缺失目录 Fail-Closed）+ `arch-guard-baseline.json` 精确符号指纹冻结基线（只减不增）+ `run-arch-guard.ps1` 先全量编译再跑 SOP `arch-guard` Profile；
   - **串行域守卫（2A）**：JDK 25 `ScopedValue`（覆盖邮箱、单测沙盒与双轨验收全阶段）+ 复用 `HotUpdateInstrumentationBridge` / `jdk.attach` 动态自挂载零路径耦合织入 `BasePlayerModule` 子类（含 `lambda$*` 方法，跳过全部 7 个基类框架字段）`PUTFIELD`/`GETFIELD`，生产态零织入；
   - **请求守恒对账（3A）**：双域 `PersistenceAuditSnapshotter`（内置全仓 59 子类核实的 14 项 `LEGACY_TRANSIENT_RUNTIME_FIELDS` 与 `MAX_DEPTH=8`/`MAX_ELEMENTS=200` 确定性遍历边界，兼顾 `transient` 误标检出与混合独立表模块零误杀）+ 支持 `eventDispatchDepth == 0` `RewardPush` 抵扣、早退错误码识别与事件衍生隔离的 `RewardInfo` 账本守恒，`TEST/CHECK` 抛 `ArchitectureInvariantError` 五大边界全链路防吞、`DEV` 限频记 `ERROR`、`PRODUCTION/PRESSURE` 物理短路。
2. **内存与线程状态清理清单**：
   - `MailboxExecutionScope` 基于 JDK 25 `ScopedValue` 词法作用域自动退栈，绝无虚拟线程残留；
   - `RequestInvariantAuditor.ACTIVE_SESSION` 与 `eventDispatchDepth` 均在 `try ... finally` 中无条件复位/清除；
   - `ModuleMailboxGuardInstaller` 采用 `synchronized (INSTALL_LOCK)` 门闩与 `volatile` 状态位单次并发安全幂等挂载，逐类过滤 `isModifiableClass` 并隔离单类异常，最小 Manifest Agent JAR 置于按用户哈希隔离的私有目录（POSIX 下 `0700`，不使用 `deleteOnExit` 防多进程并发误删），复用前校验属主、权限与条目清单。

---

## 八、 第一阶段后续审计迭代同步注记（Round 10–20）

- **冻结基线规模**：`game/src/test/resources/arch-guard-baseline.json` 当前为 **696 条**（`approvedExempts: []`）；`ARCH_CROSS_BOUNDARY` 与 `ARCH_PROD_TEST_ISOLATION` 自 Round 14 起采用成员级 `memberSignature`（支持精确棘轮与成员级豁免）。
- **静态门禁增强**：`ARCH_STATELESS_SINGLETON` 沿项目内抽象父类链检查可变字段（按声明父类去重，且子类类级豁免不短路未豁免父类），允许 `final Atomic*` 线程安全单例；补全 `Properties`/`Vector`/`Stack`/`HashMultiset`/`LinkedHashMultiset`/`TreeMultiset`/`EnumMultiset`；`ARCH_FORBIDDEN_API` 覆盖 `Stream`/`BaseStream`/`IntStream`/`LongStream`/`DoubleStream.parallel()` 与 `RandomGeneratorFactory.all()`；`ARCH_CROSS_BOUNDARY` 递归检查接口继承链静态状态；`buildDbEntityMapperMap` 移除多返回值错绑首个 `*Mapper` 的回退；`findSameBlockDominatingStore` 识别异类与宽类型双槽位覆盖。
- **运行时守卫增强**：`MailboxExecutionScope.runWithEntity/callWithEntity(>0)` 同步清除外层 `ACTIVE_EXEMPTION`；`GmDispatcher` 全异常路径接入 `ArchitectureInvariantError.findInChain` 防吞；`RequestInvariantAuditor` 在 `thrown != null && invokerEntered` 时仍核验 `FAILED_REQUEST_PARTIAL_CREDIT` 与出站超发（`GameBaseHandler` 在非不变量业务异常场景优先重抛不变量错误防 `BaseHandler` 吞没），`recordDaoOperation` 将状态判定与登记合并进同一锁区间，`BigInteger` 精确跟踪 `long` 上溢防饱和钳制掩盖超发；`RewardLedgerNormalizer` 覆盖 6 个标量 `int32` 奖励 ID 负数校验；`SandboxExecutionGuard` 与审计器共享只读 DAO 前缀；`PersistenceAuditSnapshotter` 展开 `TemporalAmount`/`BitSet`/`AtomicReference`/`Atomic*Array`/`StringBuilder`/`StringBuffer` 并提供原始数组快速通道；`GameBaseHandler#entryDepths` 改懒分配确保生产零开销；`ModuleFieldAccessTransformer` 失效 `CLASS_FILE_BY_LOADER` 时对齐 `BOOTSTRAP_SENTINEL` 并隔离读取 `RunMode` 异常。
- **已知第一阶段边界**：`recordDaoOperation` 维持 Mapper 粒度（不校验跨实体 `playerId`）；`isPlayerBusiness` 暂不扩至 `cn.game.games.core.`；`Collections.newSetFromMap` 暂不列入禁用工厂；`verifyRewardConservation` 维持 `anyResponseHasRewardField` 门控；容器内部原地变异代理与 `INIT_AND_LOAD` 全冷加载补绑留待后续按需演进。
- **Round 16 加固同步**：`MailboxExecutionScope` 增加 `isActive()` 并在 `PRODUCTION`/`PRESSURE` 短路（`MailboxProcessor`/`BasePlayerModule`/`Player`/`SimplePlayer`/`PlayerDataSnapshot` 跳过 Lambda 分配）；`GameBaseHandler` 关闭多层 `PlayerWriteGuard.Scope` 遇不变量错误时继续排空后再重抛；`RequestInvariantAuditor` 将 `executesql` 纳入写白名单（对齐 `DataFixManager` DDL 用途）并先检活跃态再打未知命名告警；`ModuleAcceptanceEngine` 移除外层 `sandboxPid` 预绑定并保存/恢复嵌套静音状态；`SandboxExecutionGuard` 四处清理/初始化异常路径透传不变量错误；`ProtocolSimulationService#invokeConcurrent` 超时/中断返回 `ok=false, timedOut=true`；`PersistenceAuditSnapshotter` 归一化 `int[]`/`byte[]` 为 `Long`、异构 `Set` 按类型前缀排序、处理 `ByteString` 叶子并对反射异常增加 60s 退避冷却；`ArchitectureBytecodeScanner` 修复汇合不可达 fallthrough 判定、补齐 `IINC` 失效、`GregorianCalendar`/`Abstract{List,Set,Queue,Collection}`、跨服 `ACC_ENUM` 接口链、`$` 嵌套测试类隔离与 `repoRoot` 向上定位循环，`FrozenBaselineStore` 拒绝 `|` 分隔符与重复 `rules`，并修正 `R15ExemptSubManager` 合法豁免回归测试。
- **Round 17 复核修复**：`PointRewardModule#canReward(-1)` 改为存在至少一个未越界且满足条件的未领档位即返回 `true` 并校验 `fixRewardStage`/`randomRewardStage` 边界；`AbstractActivityManager#setActivities` 改为先 `putAll` 再 `retainAll` 消除并发读空窗并修复 `@Deprecated receive` 奖励翻倍；`SandboxExecutionGuard#releaseSandboxPlayerInternal` 改为收集 `firstInvariant` 排空全部清理步骤后再重抛，`shouldBypassDaoMethod` 显式复用 `isKnownWriteDaoMethod`；`GameBaseHandler` 抛出 `firstInvariant` 前挂载主流程 `thrown`；`MailboxExecutionScope` 短路补充 `!isBound()` 防运行期切模式读脏值；`PersistenceAuditSnapshotter` 补齐 `mixObjectDigest` 的 `ByteString` 分支、将退避状态并入 `ClassValue` 防泄漏并在 `formatTypedSetKey` 加入数值子类型名；`ArchitectureBytecodeScanner` 仅在无非-`GOTO` 入边时允许汇合标签无条件跳转早返回；`ProtocolSimulationService#invokeConcurrent` 区分 `timedOut` 与 `interrupted`；`HotUpdateInstrumentationBridge` 在捕获回调内翻转 `retransformAttempted`；`FrozenBaselineStore` 对 `entries` 补齐 `|` 校验；`RewardLedgerNormalizer` 清理未调用的 `add(...)`。
- **Round 18 审计修复与边界同步**：`GameBaseHandler` 维护 `activeFailure` 确保 `firstInvariant` 不丢弃内层 `verifyError`；`PlayerDataSnapshot` 在容量采样 `catch (Throwable)` 首行透传 `ArchitectureInvariantError`；`RequestInvariantAuditor#callWithInheritedSession` 在 `inherited.closed` 分支隔离并还原线程原有 `ACTIVE_SESSION`；`HotUpdateInstrumentationBridge#captureCurrentBytecode` 在 `finally` 重抛前挂载 `try` 主异常 `primary`；`PointRewardModule` 对齐 `canReward(-1)`/`addReward(-1)` 外部积分判定并将配置空检前移；`MailboxExecutionScope` 在 `!isActive()` 且有残留绑定时统一解绑而非写入新值；`PersistenceAuditSnapshotter` 修复 `convertPojo` 独立 `seenFieldNames`、`convertMap`/`convertCollection` 实际遍历计数 `_totalSize` 与 `AtomicReference` 自环检测；`GameClient#needProcess` 对齐跳过 `PRESSURE`；`ArchitectureBytecodeScanner` 补齐 5 个原子数组/引用静态类型及 `validateExemptOn` 空集合 Fail-Closed（`Thread$Builder` 因与 `GameServerImpl` 9 条已冻结 `Thread.ofVirtual()` 基线重复计数而保持不加）；修正 `FrozenBaselineStore`（补 `"schemaVersion":"1.0"` 与消息断言）与 `RuntimeArchitectureGuardTest` 假绿断言和 `tearDown` 清理保护。`ModuleFieldAccessTransformer` 跳过 `<init>` 仍遵循 `DC-04` 既定防 `VerifyError` 契约，异步 Handler 延迟结算与 `INIT_AND_LOAD` 绑定目标 `playerId` 留待按需单独拍板。
- **Round 19 审计复核与修复同步**：`ArchitectureBytecodeScanner` 由 `INTERFACE_CONTAINER_TYPES` 派生 `MUTABLE_ANY_CONTAINER_TYPES` 补齐 8 个可变容器接口（`SortedMap`/`NavigableMap`/`SequencedMap`/`SortedSet`/`NavigableSet`/`SequencedSet`/`SequencedCollection`/`Multiset`），跨服 `ACC_ENUM` 补齐 Spring 注解/非枚举自引用静态字段与 Holder/零参单例工厂检查，`serialVersionUID` 豁免收紧为 `final long`，`validateExemptOn` 拒绝非字符串规则数组元素；`MailboxExecutionScope` 新增 `shouldBind()` 并同步全部 9 处外层短路调用点，`runWithExemption(null)`/`callWithExemption(null)` 显式清除外层豁免；`HotUpdateInstrumentationBridge` 在 `UnmodifiableClassException` 时跳过冗余恢复重转换；`ModuleMailboxGuardInstaller` 先注册恢复回调再发布 `instrumented = true`；`SchedulerService` 非生产态透传 `ArchitectureInvariantError`；`SandboxExecutionGuard` 按 `mapperClass` 隔离公会数值主键旁路、按玩家回收 `SANDBOX_GUILD_IDS` 并修复跨实体作用域获取/释放；`RewardLedgerNormalizer` 与 `RequestInvariantAuditor` 将全部 4 个账本升级为 `BigInteger` 溢出精确追踪并去重推送提取逻辑；`PointRewardModule#canReward` 补齐空阶段与重复索引校验；`PersistenceAuditSnapshotter` 统一 `isJsonIgnored` 检查 `JsonIgnore#value()`；`ModuleFieldAccessTransformer` 增加防双重织入幂等检查；同步 `DC-08`（`executesql`）与 `DC-09`（非零错误码回包出站校验）文档并补齐回归单测（`R-2` `<init>` 织入、`R-3` `INIT_AND_LOAD` 绑定目标实体、`S-5` 根 `pom.xml` `<skipTests>`、`I-6` 复合奖励负 ID 与沙盒公会名称前缀留待用户评估）。
- **Round 20 审计修复同步**：`SandboxExecutionGuard#releaseSandboxPlayerInternal` 将 `cleanupSandboxGuilds` 纳入 `firstInvariant` 异常隔离防止阻断后续清理，`isGuildMapper` 补齐 `UnionApplicationMapper` 并在 `isSandboxEntity` 补齐有界 `Iterable`/`Object[]`/`Map` 批量解包；`ModuleAcceptanceEngine#runSuite` 在 `finally` 中调用 `releaseSandboxPlayer` 消除沙盒玩家/客户端/定时器泄漏；`PointRewardModule#addReward` 将重复索引判重前移至 `canReward` 之前恢复 `repeat_request` 业务错误码可达性；`ArchitectureBytecodeScanner` 补齐 `ACC_INTERFACE` 单例/Holder/非允许跨服静态字段校验、`ACC_ENUM` 常量匿名子类（`$1`）与枚举父类递归校验、NIO Buffer/格式化器/Guava 与阻塞队列容器表、`Objects.requireNonNull` 透传、`OffsetTime.now()`/`Arrays.parallel*`/`ldc MethodHandle` 及 `loadClassesFromDirectory` 重复类 Fail-Closed；`HotUpdateInstrumentationBridge` 仅在真实进入 `transform` 回调后置位 `retransformAttempted`；`ModuleMailboxGuardInstaller` 在分批重转换启动前即注册恢复回调并按 `moduleSucceededCount` 判定熔断；`ModuleFieldAccessTransformer` 在标签/异常边界重置幂等状态机；`SchedulerService` 收敛不变量处理至单点 `SCHEDULE_ERROR_HANDLER` 并保护 `getRunMode()`；`MailboxProcessor` 外层 `catch` 补齐 `mailbox.setLastError(invariant)`，`SimpleCacheManager#join` 与 `DAO#executeSync(Callable)` 透传 `ArchitectureInvariantError`；`PersistenceAuditSnapshotter` 对非业务包强封装不可访问字段输出确定性 `<inaccessible:...>` 哨兵并显式展开 `Calendar`/`TimeZone`/`ZoneId`/`Locale`/`Currency`；`CostProvisioner` 与 `ConditionSatisfier` 5 处入口同步跨实体作用域重绑定；`RequestInvariantAuditor` 超发日志改打 `exactResponseOrDefault`；补齐 Round 19/20 回归单测。
