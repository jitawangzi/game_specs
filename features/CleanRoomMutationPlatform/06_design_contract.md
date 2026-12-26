# 技术设计契约：`CleanRoomMutationPlatform`（零缺陷质量铁笼 — 第二阶段：可执行结构化设计契约、物理净室双盲测试隔离与 JDK 25 内存热变异反证门禁）

<!-- mutation-target: {"targetClasses":["cn.game.games.core.guard.mutation.SampleQuotaGiftService","cn.game.games.core.guard.mutation.SampleQuotaGiftModule"],"testClasses":["cn.game.games.core.guard.mutation.MutationGatePlatformTest$StrongCleanRoomGiftFixture"],"acceptanceModuleIds":[],"minMutationScore":1.00,"enforceZeroCriticalSurvivors":true} -->

> **依据需求**：[01_server_rules.md](01_server_rules.md)（含 `BR-01`~`BR-05`、`EX-01`~`EX-04`、`AC-01`~`AC-05`）。  
> **架构边界**：严守只读治理层红线（不触碰 `.ai-sop/`、`.ai-stack/` 及客户端投影目录），在宿主 `game/src/test/java`（零生产打包侵入、零新增第三方 Maven 依赖）与第 3 层 `.ai-workspace/`（模板、净室沙盒脚本、L3 自建技能、验证 Profile）无损叠加第二阶段确定性测试反证基础设施。

---

## 一、 可执行结构化设计契约核心三表（本平台自举示范）

### 表 1：状态机转换矩阵（State Transition Matrix, `STM-*`）

| 编号 (`STM-*`) | 当前状态 | 触发动作 / 阶段入口 | 前置条件与参数约束 | 目标状态 | 预期输出 / 错误阻断码 | 关联条款 |
|---|---|---|---|---|---|---|
| `STM-01` | `UNINITIALIZED` | `invoke-clean-room-sandbox.ps1 -Action Prepare` | `01`/`06` 契约存在且通过 `check-design-contract.ps1` 校验；指定有效 `forbiddenPackages`/`targetClasses` | `CLEAN_ROOM_READY` | 产出外部隔离净室目录与 `clean-room-manifest.json`（`exportedForbiddenMainFilesCount == 0`） | `BR-01`, `BR-02` |
| `STM-02` | `CLEAN_ROOM_READY` | `invoke-clean-room-sandbox.ps1 -Action Verify` | 净室内无 `ReparsePoint` 符号链接，无任何 `forbiddenClasses` 实现源码，`output/*.java` 通过 `CleanRoomIsolationVerifier` | `CLEAN_ROOM_VERIFIED` | 输出 `CLEAN_ROOM_VERIFY_PASS` | `BR-02`, `BR-03` |
| `STM-03` | `CLEAN_ROOM_READY` | `invoke-clean-room-sandbox.ps1 -Action Verify` | 净室内混入禁读 `src/main` 实现文件、存在符号链接或产出测试含反射后门 / 空壳无断言 `@Test` | `CLEAN_ROOM_TAINTED` | 非零退出并输出具体污染路径或 `CleanRoomViolation` 明细，禁止 `Harvest` 回填 | `BR-02`, `BR-03` |
| `STM-04` | `BYTECODE_ORIGINAL` | `InJvmMutationEngine#execute`（基线探针阶段） | `RunMode` 非 `PRODUCTION`/`PRESSURE`；`Instrumentation` 可用；目标测试在原版字节码上运行 | `BASELINE_VERIFIED` | 记录基线测试数 `>= 1` 且 `100% PASS`，进入逐点热变异循环 | `BR-04`, `EX-01`, `EX-02` |
| `STM-05` | `BYTECODE_ORIGINAL` | `InJvmMutationEngine#execute`（基线探针阶段） | 原版字节码下目标测试本身失败或运行测试方法数为 `0` | `ABORTED_BAD_BASELINE` | 抛出 `IllegalStateException`（`BASELINE_TEST_FAILED` / `ZERO_TESTS_EXECUTED`），拒绝启动变异 | `EX-02` |
| `STM-06` | `BASELINE_VERIFIED` | 单变异点激活 `retransformClasses` + 探针执行 | 变异真实织入（`applied == true`）；任一断言抛出 `AssertionError` / `ArchitectureInvariantError` / 预期外异常，或触发 `MutationExecutionWatchdog` 超时 | `MUTANT_DETECTED` (`KILLED` / `TIMED_OUT`) | 记录杀死该变异的测试标识与耗时，`finally` 还原原始字节码 | `BR-04`, `EX-04` |
| `STM-07` | `BASELINE_VERIFIED` | 单变异点激活 `retransformClasses` + 探针执行 | 变异真实织入（`applied == true`），但全部关联测试与契约断言依然静默全绿通过 | `MUTANT_SURVIVED` (`SURVIVED`) | 记录存活变异位置与脱敏契约盲区提示；若触及 `CRITICAL` 算子或低于 `minMutationScore`，门禁判定 `GATE_FAILED` | `BR-04`, `BR-05` |
| `STM-08` | `MUTANT_DETECTED` / `MUTANT_SURVIVED` | 引擎收尾 `finally` 还原阶段 | 移除 `MutationClassFileTransformer` 并对全部被测类再次调用 `retransformClasses` | `BYTECODE_RESTORED` | 目标类字节码及第一阶段 `ModuleFieldAccessTransformer` 串行域织入态 100% 恢复至变异前基线 | `BR-04`, `EX-04` |

### 表 2：全局业务守恒不变量清单（Global Conservation Invariants, `INV-*`）

| 不变量 ID (`INV-*`) | 守恒域 | 数学恒等式 / 永真谓词 | 观测与核验入口 | 违背判定级别 |
|---|---|---|---|---|
| `INV-01` | 净室双盲物理隔离域 | $\forall f \in \text{CleanRoomFiles}: f \notin \text{ForbiddenMainImplSources} \land \neg\text{IsReparsePoint}(f)$ | `invoke-clean-room-sandbox.ps1` 清单审计与 `exportedForbiddenMainFilesCount == 0` 断言 | `FATAL`（阻断回填） |
| `INV-02` | 净室测试语义有效域 | $\forall m \in \text{CleanRoomTestMethods}: \text{AssertionCallCount}(m) \ge 1 \land \text{ReflectionBackdoorCount}(m) == 0 \land \text{DirectForbiddenImplCallCount}(m) == 0$ | `CleanRoomIsolationVerifier#verifySource` JavaParser AST 静态门禁 | `FATAL`（测试打回） |
| `INV-03` | 变异计数与状态完备守恒 | $\text{totalMutants} == |\text{KILLED}| + |\text{TIMED\_OUT}| + |\text{SURVIVED}| \land \text{totalMutants} \ge 1$（针对非空目标类） | `MutationGateReport#verifyAccountingInvariant` | `FATAL`（引擎自检） |
| `INV-04` | 游戏服高危副作用零漏测守恒 | 当 `enforceZeroCriticalSurvivors == true` 时：$|\{m \in \text{SURVIVED} \mid m.\text{severity} == \text{CRITICAL}\}| == 0$（删扣费、删发奖、删错误码守卫、删落库/重置任一存活即硬阻断） | `MutationGateReport#assertGatePassed` | `FATAL`（门禁红灯） |
| `INV-05` | 内存字节码无损还原守恒 | 变异会话 `finally` 退出后，被测类的方法行为输出以及第一阶段 `ModuleFieldAccessGuard` 越界写拦截行为与变异前 `100%` 等价，且活跃 `MutationClassFileTransformer` 残留数为 `0` | `InJvmMutationEngine` 收尾自检 + `MutationGatePlatformTest` 还原后回归断言 | `FATAL`（防 JVM 污染） |

### 表 3：持久化与故障恢复语义声明表（Persistence & Failure Semantics, `PFS-*`）

| 编号 (`PFS-*`) | 持久化 / 状态单元 | 存储与生命周期模式 | 跨周期口径 | 查询 / 扫描副作用约束 | 超时 / 异常窗口恢复语义 | 验证方式 |
|---|---|---|---|---|---|---|
| `PFS-01` | 生产玩家与业务数据库状态 | **零落库变更**（平台全部 Java 组件位于 `game/src/test/java`，不修改任何 `PlayerData`、`BasePlayerModule` 或 MySQL/Redis Schema） | `N/A` | 只读静态扫描或测试沙盒内存执行，线上 CBOR+Snappy 存档二进制 `0` 变化 | `RunMode.PRODUCTION` / `PRESSURE` 首行短路拒绝执行 | `arch-guard` + `state-integrity` 回归 |
| `PFS-02` | 外部物理净室临时沙盒目录 | OS 临时目录隔离工作树（`<TEMP>/clean-room-<Feature>-<guid>`）+ 只读快照清单 `clean-room-manifest.json` | 单次测试生成任务生命周期 | 严禁直接污染宿主 Git 工作树；仅 `Harvest` 校验通过后原子复制测试文件至 `game/src/test/java` | 校验失败时保留审计现场供排障，绝不半途覆盖宿主已有测试；`Clean` 阶段安全回收临时目录 | `tooling.tests.ps1` 与净室沙盒正反例单测 |
| `PFS-03` | JVM 内存已加载目标类字节码 | `Instrumentation#retransformClasses` 进程内瞬态字节码替换（单线程互斥锁 `ENGINE_LOCK` 串行持有）；注意 `retransformClasses` 不会重新执行 `<clinit>`，测试探针须自行在每次执行前复位可能被前序变异污染的静态/单例状态 | 单次 `InJvmMutationEngine#execute` 会话 | 每次仅激活唯一一个 `MutationPoint`；死循环由织入方法入口与回跳头的 `MutationExecutionWatchdog.checkDeadline()`（`ownerThread` 线程隔离）与 `WATCHDOG_TIMER` 有界周期中断协同打断 | 任意编译/验证/死循环/中断异常下，外层 `finally` 无条件卸载转换器并触发 `retransformClasses` 原地回滚字节码 | 死循环与吞中断看门狗自毁及还原一致性单测 |

---

## 二、 模块分层、能力复用与变更文件全集

### 1. 既有能力复用映射

| 能力领域 | 复用的既有组件 | 复用方式 |
|---|---|---|
| JVM `Instrumentation` 动态获取 | [`HotUpdateInstrumentationBridge`](../../../core/src/main/java/cn/game/core/hotupdate/HotUpdateInstrumentationBridge.java)、[`DynamicGuardAgentBridge`](../../../core/src/main/java/cn/game/core/guard/DynamicGuardAgentBridge.java)、[`ModuleMailboxGuardInstaller`](../../../game/src/main/java/cn/game/games/core/guard/ModuleMailboxGuardInstaller.java) | 先调用 `ModuleMailboxGuardInstaller.installIfEligible()` 确保第一阶段动态 Agent 已挂载并同时激活串行域守卫，随后直接通过 `HotUpdateInstrumentationBridge.probeAgent()` 或 `DynamicGuardAgentBridge.getInstrumentation()` 无缝复用同一 `Instrumentation` 实例。 |
| JDK 25 字节码解析与栈帧重算 | `java.lang.classfile.ClassFile` & `ClassHierarchyResolver` | 使用 JDK 25 标准库 `ClassFile.of(ClassFile.ClassHierarchyResolverOption.of(...))` 执行方法级指令变换并自动重算 `StackMapTable`，无需引入外部 ASM 或 Pitest 依赖。 |
| Java 源码 AST 语法树分析 | `com.github.javaparser:javaparser-core:3.25.10`（根 `pom.xml` 既有依赖，供热修安全扫描与协议生成共同复用） | `CleanRoomIsolationVerifier` 直接复用现有 `JavaParser`（开启 `preprocessUnicodeEscapes=true`）解析测试源码 AST，零新增 Maven 依赖。 |
| 进程内双轨验收执行器 | [`ModuleAcceptanceEngine`](../../../game/src/main/java/cn/game/games/net/game/gm/acceptance/ModuleAcceptanceEngine.java) & [`InProcessAcceptanceKit`](../../../game/src/main/java/cn/game/games/net/game/gm/acceptance/InProcessAcceptanceKit.java) | 变异测试探针 `VerificationProbe` 原生支持驱动 JUnit 5 `@Test` 类/方法与 `ModuleAcceptanceEngine#runSuite(moduleId, CONTRACT, ...)`，使双轨契约套件直接成为变异杀死武器。 |

### 2. 新增与更新文件清单（按 Git 仓库归属）

#### A. 宿主主仓（`server.git`，全部位于 `game/src/test/java`，零生产类侵入）
1. `game/src/test/java/cn/game/games/core/guard/mutation/MutationSeverity.java`：`STANDARD`、`CRITICAL` 二级严重度枚举。
2. `game/src/test/java/cn/game/games/core/guard/mutation/MutationOperator.java`：8 类变异算子枚举（4 类 Pitest 对齐标准算子 + 4 类游戏服高危领域算子），绑定 `MutationSeverity` 与脱敏盲区修复指引模板。
3. `game/src/test/java/cn/game/games/core/guard/mutation/MutationPoint.java`：不可变变异点描述符（`mutantId`、`targetClassName`、`methodName`、`methodDescriptor`、`lineNumber`、`operator`、`candidateOrdinalInMethod`、`originalSummary`、`mutatedSummary`、`blindSpotHint`）。
4. `game/src/test/java/cn/game/games/core/guard/mutation/MutationStatus.java`：`KILLED`、`TIMED_OUT`、`SURVIVED` 状态枚举。
5. `game/src/test/java/cn/game/games/core/guard/mutation/MutantOutcome.java`：单变异点实测结果记录（含杀死测试名、诊断摘要、是否由第一阶段 `ArchitectureInvariantError` 杀死、执行耗时）。
6. `game/src/test/java/cn/game/games/core/guard/mutation/MutationExecutionWatchdog.java` + `MutationTimeoutError.java`：单不可变纪元快照 + 守护定时中断看门狗，织入变异方法入口与循环/开关回跳头，彻底消灭死循环与阻塞挂死。
7. `game/src/test/java/cn/game/games/core/guard/mutation/MutationClassFileTransformer.java`：基于 JDK 25 `java.lang.classfile` 的两阶段（`DISCOVER` 精确枚举 + `MUTATE` 单点替换与看门狗织入）`ClassFileTransformer`，内置操作数栈严格平衡、等价 `0` 错误码/`DAO` 读查询/不可达死返回过滤与生产守卫调用过滤。
8. `game/src/test/java/cn/game/games/core/guard/mutation/VerificationProbe.java` + `JUnit5ProbeRunner.java`：零外部 Launcher 依赖的轻量级 JUnit 5 生命周期执行器（支持无参 `@Test`、`@BeforeAll`/`@BeforeEach`/`@AfterEach`/`@AfterAll`、重写方法去重、`TestAbortedException` 跳过与首败快速短路）及 `ModuleAcceptanceEngine` 契约探针适配器。
9. `game/src/test/java/cn/game/games/core/guard/mutation/MutationGateConfig.java` + `MutationGateReport.java` + `InJvmMutationEngine.java` + `DynamicMutationTargetRunner.java`：内存热变异核心编排引擎、基线前置核验、非法字节码防假杀死拦截、阈值与高危零存活门禁报告、以及支持 `AI_MUTATION_GATE_TARGET_CLASSES` / `-Dmutation.gate.targetClasses` 驱动的靶向入口（非 `*Test` 后缀，免受默认 `mvn test` 无参误触）。
10. `game/src/test/java/cn/game/games/core/guard/cleanroom/CleanRoomViolationKind.java` + `CleanRoomViolation.java` + `CleanRoomIsolationPolicy.java` + `CleanRoomIsolationVerifier.java`：基于 JavaParser AST（含 Unicode 预解码）的双盲净室测试源码全位置白盒越界引用、反射/`MethodHandles`/`Unsafe` 后门、静默吞异常与空壳无断言静态门禁。
11. `game/src/test/java/cn/game/games/core/guard/mutation/MutationGatePlatformTest.java`（及配套样本夹具 `SampleQuotaGiftService.java`、`SampleQuotaGiftModule.java`、`SampleLoopCalculator.java`）：覆盖净室 AST 门禁正反例、8 类变异算子在“弱假绿测试 vs 强契约测试”上的鉴别力校准、死循环与阻塞看门狗自毁、第一阶段 `ArchitectureInvariantError` 协同杀死、以及真实业务类 `ItemHandler` 同进程热变异与无损恢复的完整 JUnit 5 门禁套件。

#### B. 第 3 层工作区知识与工具仓（`ai-workspace.git`）
1. `.ai-workspace/templates/design-contract-starter.md`：包含三张可执行契约表与 `acceptance-target` / `mutation-target` 的标准设计契约骨架模板。
2. `.ai-workspace/scripts/check-design-contract.ps1`：结构化设计契约三表与 `mutation-target` 静态门禁校验脚本。
3. `.ai-workspace/scripts/invoke-clean-room-sandbox.ps1`：物理净室双盲隔离沙盒投影、防符号链接/防越界核验与测试回填脚本。
4. `.ai-workspace/scripts/run-mutation-gate.ps1`：SOP `mutation-gate` 验证执行脚本（支持默认平台自检套件模式 + `-Feature` 契约靶点解析模式 + `-TargetClasses/-TestClasses` 显式靶向变异模式）。
5. `.ai-workspace/skills/clean-room-test-generator/SKILL.md`：本服自建「双盲净室测试生成与变异反证加固专家」Skill 真源（通过 `ai-sop.ps1 Update` 投影）。
6. 更新 `.ai-workspace/scripts/check-workspace.ps1`、`.ai-workspace/scripts/tooling.tests.ps1`、`.ai-workspace/context/verification-commands.json`、`.ai-workspace/context/test-suites/mutation-gate.json`、`.ai-workspace/skills/feature-acceptance-gate/SKILL.md`、`.ai-workspace/skills/module-acceptance-tester/SKILL.md`、`.ai-workspace/context/project-tooling.md`、`.ai-workspace/context/state-integrity-testing.md` 与 `.ai-workspace/context/README.md`。

#### C. 功能规格与任务仓（`game_specs.git`）
1. `.ai-specs/features/CleanRoomMutationPlatform/01_server_rules.md` & `06_design_contract.md`。
2. 更新 `.ai-specs/README.md` 功能索引（补齐 `ArchitectureGuardPlatform` 与 `CleanRoomMutationPlatform`）。

---

## 三、 核心技术契约条款（`DC-*` / `DR-*` / `TW-*`）

- **DC-01 结构化三表契约与 `mutation-target` 单行 JSON 解析契约（依据：`BR-01`, `AC-01`）**：
  - `check-design-contract.ps1` 剥离 Markdown 围栏代码块与行内反引号代码段后解析 `<!-- mutation-target: {...} -->`（每个 `06_design_contract.md` 最多允许 1 处且须为单行 JSON 对象），强制校验：`targetClasses` 为非空合法 Java 类名字符串数组，`testClasses` 为字符串数组，`minMutationScore` 位于 `(0, 1]`，`enforceZeroCriticalSurvivors` 为布尔值；支持可选字段 `maxTimedOutRatio`（默认 `0.50`，若声明须位于 `(0, 1]`）；
  - 当开启 `-StrictStructuredTables` 或文档声明了 `mutation-target` 时，强制校验文档同时包含非空的 `STM-*` 状态机转换矩阵行、`INV-*` 全局守恒不变量行与 `PFS-*` 持久化与故障恢复语义行，且全文无未替换的契约模板待填占位符。

- **DC-02 物理净室双盲沙盒投影与零实现源码证明契约（依据：`BR-02`, `AC-02`）**：
  - `invoke-clean-room-sandbox.ps1 -Action Prepare` 在系统临时目录创建独立净室根 `<Temp>/clean-room-<Feature>-<Guid>`，仅复制契约白名单文件（`01`/`06`/`05` 规格、`protocol` 下 `.proto`/`PbProtocol`/`ErrorMsgEnum`/`OpType`/`Asset`/`*Config`/`*Manager`、`game/src/main/resources/xml/*.xml` 及公共验收测试 SDK），**按 `forbiddenPackages` 与 `targetClasses` 物理拒绝复制任何被测 `src/main/java` 业务实现文件**；
  - 生成 `clean-room-manifest.json` 固化全部导出文件相对路径与 SHA-256，在 `Verify` 与 `Harvest` 阶段扫描全目录拦截任何 `ReparsePoint` 符号链接或事后偷放的禁读业务源码。

- **DC-03 JavaParser AST 净室白盒耦合与空壳断言拦截契约（依据：`BR-03`, `AC-02`）**：
  - `CleanRoomIsolationVerifier`（配合 `DynamicMutationTargetRunner` 跨文件 AST 追踪与多模块 `SIBLING_MODULES` 源码根扫描、精确平台类白名单 `PLATFORM_INFRA_FQCNS`、以及防符号链接/真实路径逃逸校验）解析测试 Java 源码编译单元：
    1. 拦截任何反射穿透 API（`getDeclaredField`/`getDeclaredMethod`/`getMethod`/`setAccessible`/`privateLookupIn`/方法引用/反射句柄变量追踪上的 `getField`/`invoke`/`newInstance`、`DynamicGuardAgentBridge`/`HotUpdateInstrumentationBridge`、`ReflectionSupport`、`DirectFieldAccessor` 等），精准豁免 Protobuf `msg.getField(FieldDescriptor)` 与标准 JDK XML/加密工厂；
    2. 在 `STRICT_PROTOCOL_BLACKBOX` 模式下，扫描 `ImportDeclaration`、`ObjectCreationExpr`（含实参常量字符串折叠 `String.join`/`.concat`/`+`）、`MethodCallExpr`（含 `Player` 批量/替换/强类型 `get*Module()` 与 `initPlayerModule`）、`FieldAccessExpr`、`ClassExpr` 与 `MethodReferenceExpr`：对 `forbiddenClasses` 及 `forbiddenPackagePrefixes` 下的业务类，仅白名单豁免规范 `InProcessAcceptanceKit.ensureHandlerRegistered(moduleId, XxxHandler::new)`，其余直接调用、实例化或静态成员访问一律产出 `FORBIDDEN_IMPL_COUPLING` 违规；
    3. 拦截类/方法级 `@Disabled`、空壳无断言 `@Test`、恒真/同表达式/裸 `AssertJ assertThat(...)` 断言、恒假 `Assumptions` 截断、本地遮蔽执行器 Lambda 以及通过 `catch`/`try-finally`（含带标签 `break`/`continue`）吞没 `AssertionError`/`ArchitectureInvariantError` 的违规写法。

- **DC-04 两阶段同源字节码枚举、栈平衡变异算子与死循环看门狗契约（依据：`BR-04`, `EX-03`, `EX-04`, `AC-03`, `AC-04`）**：
  - **同源字节码对齐**：`MutationClassFileTransformer` 通过首次 `DISCOVER` 模式触发 `inst.retransformClasses(targetClass)`，直接在实际转换链位置读取输入 `classfileBuffer` 枚举有序 `List<MutationPoint>`（天然跳过 `<clinit>`、桥接/合成方法、`BasePlayerModule` 基类框架字段以及 `cn/game/core/guard/*` 与 `cn/game/games/core/guard/*` 守卫钩子调用；启用 `allowedTargetMethods` 时自动涵盖合成 `lambda$<method>$*` 异步回调），随后在 `MUTATE` 模式下按同一方法描述符与指令序号一对一精确替换单点指令；
  - **操作数栈类型与高度 100% 不变保证**：
    - 分支与算术替换仅在相同栈消费签名的 Opcode 间映射；浮点返回算子采用 `x == 0 ? 1 : -x` 避免大数与 `±Infinity` 等价变异；
    - 方法调用剥离算子（`GAME_COST_DEDUCTION_REMOVAL` / `GAME_REWARD_GRANT_REMOVAL` / `GAME_GUARD_FAIL_REMOVAL` / `GAME_PERSISTENCE_AND_RESET_REMOVAL`，覆盖 `PlayerHelper`、`GoodsModule` 及其全部子类如 `AbstractItemIdModule`/`AbstractItemNoStackModule`/`AbstractItemOnlyOneModule`/`CurrencyModule`/`ItemModule` 的 `.add`/`.del`/`.delItem`、`Player`/`Handler`/`Module`/`Service` `fail(ErrorMsgEnum)`、三目非恒零错误码回包、`newDay`/`newDay5` 及 `DAO` 写库）严格按 `MethodTypeDesc` 逆序弹出参数与 `receiver` 并按返回类型精确压栈（其中 `DAO.executeDbTaskList` 注入 `Future.succeededFuture(Collections.emptyList())` 防下游遍历 NPE 假杀）；
    - `PUTFIELD` 业务状态写入剥离通过纯字节码资源解析覆盖模块自身及外部类对 `BasePlayerModule` 子类业务字段的写入，严格按字段描述符槽位先 `POP`/`POP2` 弹出值，再 `POP` 弹出 `this`/`owner` 引用；
  - **死循环毫秒级看门狗**：在目标方法及同目标类内其他合规兄弟方法的入口与真实后向循环/开关回跳头 `Label` 后插入 `INVOKESTATIC MutationExecutionWatchdog.checkDeadline ()V`（仅对 `ownerThread` 生效，超时预算限定于 `[50, 600000]ms`），配合守护定时器 `WATCHDOG_TIMER` 超时后每 `100ms` 有界重发中断（最多 20 次并在耗尽时输出线程栈快照），并由 `JUnit5ProbeRunner` 在 `@Test` 结束后通过锁内原子 `disarmBeforeTeardownIfNotTimedOut()` 与 `pauseTimerKeepTimedOutLatch()` 隔离清理阶段（`@AfterEach`/`@AfterAll`）免受 100ms 持续中断，同时保留 `STATE_TIMED_OUT` 锁存供外层准确归因；轻量探针不支持 `@TempDir`（测试夹具需临时目录时统一使用 `Files.createTempDirectory`）。

- **DC-05 基线前置门禁、脱敏存活报告与 `finally` 字节码强制复原契约（依据：`BR-04`, `BR-05`, `EX-02`, `AC-03`）**：
  - `InJvmMutationEngine` 使用全局互斥锁串行化同进程变异会话：① 校验非生产 `RunMode`；② 执行基线探针确认执行测试数 `>= 1` 且全绿（多类探针中任一测试类实际执行 0 用例即 Fail-Closed 报错）；③ 遍历变异点执行单点热替换与探针快败验证；④ 在最外层 `finally` 中清除激活变异、移除 `MutationClassFileTransformer`、清空看门狗截止时间并对所有已触碰目标类调用 `inst.retransformClasses(clazz)` 恢复字节码；
  - `MutationGateReport` 对存活变异仅输出 `(mutantId, targetClass, methodName, lineNumber, operator, severity, blindSpotHint)` 脱敏契约诊断与结构化 `failureReasons`/`failOnZeroMutants`，不输出原始业务代码片段，支撑双盲反馈补强闭环；当变异总数达到基数阈值（`MIN_MUTANTS_FOR_TIMED_OUT_RATIO_GUARD = 3`）且 `TIMED_OUT` 占比超过 `maxTimedOutRatio`（默认 `50%`）时主动阻断门禁（低于阈值时诊断标注 `guard=skipped<3`），防止超时预算过短或探针阻塞制造 `100%` 假绿。

- **DR-01 与第一阶段运行时守卫及 Windows 文件锁兼容风险控制（依据：`EX-01`, `EX-04`）**：
  - `InJvmMutationEngine` 优先调用 `ModuleMailboxGuardInstaller.installIfEligible()` 复用其已建立的用户级共享 Agent JAR，避免重复 `VirtualMachine.attach` 与临时 JAR 锁冲突；
  - 净室临时目录创建于 `[IO.Path]::GetTempPath()` 并在脚本测试中确保句柄释放后再清理。

- **TW-01 可测性挂钩与 SOP `mutation-gate` 多模式入口（依据：`BR-05`, `AC-05`）**：
  - `.ai-workspace/scripts/run-mutation-gate.ps1` 默认（无参）先执行 `mvn -B -DskipTests compile` 再通过 `./.ai-stack/scripts/run-jvm-tests.ps1` 运行 `MutationGatePlatformTest` 并核对 `.ai-workspace/context/test-suites/mutation-gate.json`；当传入 `-Feature <Feature>` 或 `-TargetClasses` 时，额外通过环境变量 `AI_MUTATION_GATE_*`（含可选 `AI_MUTATION_GATE_MAX_TIMED_OUT_RATIO`、`AI_MUTATION_GATE_FORBIDDEN_PACKAGES` 与 `AI_MUTATION_GATE_REQUIRE_CLEAN_ROOM`）驱动 `DynamicMutationTargetRunner#runConfiguredMutationGate` 对指定业务模块执行实时变异门禁核验；
  - `DynamicMutationTargetRunner#initRuntimeEnvironment` 仅初始化轻量静态环境（`RunMode.TEST`、`ClassManager`、`ManagerHelper`、`ServerEventBus`），不启动完整 Spring/Vert.x 集群或远程库，业务测试夹具若依赖外部容器需自行在 `@BeforeAll`/`@BeforeEach` 中引导或替身隔离。
