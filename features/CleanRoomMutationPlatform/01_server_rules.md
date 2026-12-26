# 服务端业务与平台规则：`CleanRoomMutationPlatform`（零缺陷质量铁笼 — 第二阶段：可执行结构化设计契约、物理净室双盲测试隔离与 JDK 25 内存热变异反证门禁）

> **功能定位与架构背景**：
> - 在第一阶段 `ArchitectureGuardPlatform`（编译期静态字节码门禁 + 运行时 `ScopedValue` 串行域越界织入 + 七段链路持久化与奖励守恒对账）基础上，推进零缺陷黑盒交付路线图**第二阶段**改造。
> - 解决“人工仅把关设计契约、不人工翻阅业务代码与测试代码时，如何防止测试 Agent 顺着实现源码写出同源污染/漏断言的‘假绿灯’测试”这一核心信任难题，构建**可执行三表设计契约标准 + 物理净室双盲测试沙盒 + AST 越界白盒耦合门禁 + JDK 25 原生内存热变异反证门禁（Mutation Gate）**三位一体确定性验证闭环。

---

## 1. 业务与平台需求（BR-*）

### BR-01 可执行结构化设计契约三表模板与静态校验门禁
1. **三张标准化设计契约核心表（把人工审阅聚焦于无歧义数学不变量）**：
   - 在 `.ai-workspace/templates/design-contract-starter.md` 提供本服标准化的可执行 `06_design_contract.md` 填空骨架，强制将业务语义收敛为三张结构化表格：
     1. **表 1：状态机转换矩阵（`STM-*`）**：显式枚举 `当前状态 × 触发协议/事件 × 前置条件与参数约束 → 目标状态 × 预期回包/ErrorMsgEnum × 关联条款`；
     2. **表 2：全局业务守恒不变量清单（`INV-*`）**：显式声明无论经过何种协议序列都必须恒成立的数学恒等式或界限谓词（如资产扣减净额与档位单价恒等、周期计数上限不越界、跨请求冷重载状态等价）；
     3. **表 3：持久化与故障恢复语义声明表（`PFS-*`）**：显式声明每个持久化状态单元采用 `BasePlayerModule` 定时全量快照还是 `DbEntity` 独立表显式落库、自然日（`00:00`）或业务日（`05:00`）跨天口径、查询懒重置落库闭环及超时/崩溃恢复策略。
2. **机器可读变异与净室靶点元数据块（`<!-- mutation-target: {...} -->`）**：
   - 与既有 `<!-- acceptance-target: {...} -->` 并列，支持在 `06_design_contract.md` 声明单行合法 JSON 注释块 `<!-- mutation-target: {...} -->`，指定被测业务目标类 `targetClasses`、验证测试类 `testClasses`、可选双轨验收模块号 `acceptanceModuleIds`、最低总变异杀死率阈值 `minMutationScore`（默认 `0.80`）以及高危游戏领域变异零存活开关 `enforceZeroCriticalSurvivors`（默认 `true`）。
3. **静态结构门禁脚本与工作区契约集成**：
   - 提供 `.ai-workspace/scripts/check-design-contract.ps1`，支持单功能严格三表核验（`-StrictStructuredTables`，拦截空表、缺表或残留 `TODO_CONTRACT_*` 占位符）与全仓已声明 `mutation-target` 契约的 Schema 校验，并集成至 `check-workspace.ps1 -Mode Contract`。

### BR-02 物理净室双盲测试隔离沙盒投影器（Physical Clean-Room Isolation）
1. **不触碰 `.ai-sop/` / `.ai-stack/` 只读层的物理文件级双盲隔离**：
   - 提供 `.ai-workspace/scripts/invoke-clean-room-sandbox.ps1`（支持 `Prepare` / `Verify` / `Harvest` / `Clean` 四阶段生命周期），在工作区外部独立临时目录构建**物理脱敏净室沙盒**。
2. **严格只导出“应该是什么（Should-Be）”契约与公共协议/配表签名**：
   - `Prepare` 阶段仅向净室目录投影：
     - 目标功能规格文档（`01_server_rules.md`、`06_design_contract.md` 及可选 `05_test_plan.md`）；
     - 协议与配表契约层（`.proto` 源文件、`PbProtocol.java`、`ErrorMsgEnum.java`、`OpType.java`、`Asset.java`、关联 `*Config.java` / `*Manager.java` 及 `game/src/main/resources/xml/*.xml`）；
     - 测试与双轨验收公共 SDK 签名层（`InProcessAcceptanceKit.java`、`ModuleAcceptanceSuite.java`、`AcceptanceContext.java`、`SandboxResetter.java`、`ConditionSatisfier.java`、`CostProvisioner.java`、`SandboxExecutionGuard.java`）。
   - **物理剔除并零字节阻断被测业务实现源码**：凡属于目标模块业务实现包或 `targetClasses` 的 `src/main/java` 实现类（`*Handler.java`、`*Module.java`、`*Helper.java`、`*Service.java`、`*Manager.java` 业务实现、`*Dao.java`）一律禁止进入净室目录，并在 `clean-room-manifest.json` 记录导出文件 SHA-256 清单、`forbiddenClasses`、`forbiddenPackagePrefixes` 及 `exportedForbiddenMainFilesCount == 0` 密码学证明。
3. **防符号链接逃逸与受控回填（`Verify` & `Harvest`）**：
   - `Verify` 与 `Harvest` 阶段强制扫描净室全目录：拒绝任何符号链接/目录联接点（`ReparsePoint`），拒绝净室出现任何禁读实现源码，校验净室 `output/` 下产出的测试文件位于允许的测试目标路径后方可回填至宿主工作区。

### BR-03 基于 JavaParser AST 的净室测试白盒越界引用与空壳断言门禁
1. **禁止反射后门篡改/窥探业务私有实现**：
   - 在 `game/src/test` 构建 `CleanRoomIsolationVerifier`，基于 `com.github.javaparser` 解析净室生成或关联验收测试源码 AST，拦截 `getDeclaredField`、`getDeclaredMethod`、`setAccessible`、`MethodHandles.privateLookupIn`、`sun.misc.Unsafe` 等绕过正式协议入口的白盒反射后门。
2. **禁止绕过正式协议直调业务内部实现（防同义反复测试）**：
   - 在严格净室契约模式（`STRICT_PROTOCOL_BLACKBOX`）下，除 `InProcessAcceptanceKit.ensureHandlerRegistered(MODULE_ID, XxxHandler::new)` 允许 `XxxHandler::new` 构造器引用外，禁止测试代码直接实例化或直接调用被隔离业务目标类（`forbiddenClasses` / `forbiddenPackages` 下的 `*Handler`、`*Module`、`*Helper`、`*Service`）的内部业务方法，强制 Act 阶段走 `PbProtocol` / `InProcessAcceptanceKit.invokeProto` 正式协议入口，白盒状态自省统一走 `InProcessAcceptanceKit.inspectModuleField` 与 `CborSnappyUtil` 冷读契约。
3. **防“无断言空壳冒烟测试”与异常静默吞没门禁**：
   - 静态核验每个 `@Test` 方法或每个 `executeContractCase` / `executeMatrixRow` 用例块必须包含至少一处有效断言调用（如 `Assertions.assert*`、`Assertions.fail`、`InProcessAcceptanceKit.assert*`），并拦截捕获 `AssertionError` / `ArchitectureInvariantError` 后静默吞没的违规 `catch` 块。

### BR-04 基于 JDK 25 `java.lang.classfile` 与 `Instrumentation` 的零依赖内存热变异引擎
1. **同 JVM 进程级毫秒热重转换变异架构**：
   - 基于 JDK 25 标准库 `java.lang.classfile` 与 JVM `Instrumentation#retransformClasses`（复用第一阶段 `HotUpdateInstrumentationBridge` 与 `DynamicGuardAgentBridge` 动态自挂载基础设施），在**不引入外部 Pitest/ASM 版本风险、不重复冷启动 Spring/XML 配表容器**的前提下，对指定业务目标类执行内存级逐点热变异与即时测试反证。
2. **双层变异算子体系（Pitest 标准算子 + 游戏服高危领域靶向算子）**：
   - **标准核心算子（`STANDARD` 级别）**：
     - `CONDITIONALS_BOUNDARY`：条件边界翻转（`<` ↔ `<=`、`>` ↔ `>=`，精准捕捉限购次数、等级阈值与活动时间戳差一错误）；
     - `NEGATE_CONDITIONALS`：条件极性取反（`==` ↔ `!=`、`null` ↔ `non-null`、布尔分支反转，自动过滤 `$assertionsDisabled` 编译器合成断言分支与 `log.isDebugEnabled/isTraceEnabled` 日志守卫分支以消除无效等价变异）；
     - `MATH_AND_INCREMENTS`：算术与步进篡改（`+` ↔ `-`、`*` → `+`、`&` ↔ `|`、`iinc` 步进正负翻转）；
     - `RETURN_VALUES`：布尔与数值返回值篡改（布尔返回动态 `^ 1` 翻转、整型/长整型业务返回 `+ 1` 偏移，自动跳过 `hashCode`/`toString` 与纯字段 Getter）。
   - **游戏服高危领域算子（`CRITICAL` 级别，默认强制 100% 杀死、零存活容忍）**：
     - `GAME_COST_DEDUCTION_REMOVAL`：安全剥离 `PlayerHelper.delResources*`、`Player.pay*` 等扣费调用（平衡操作数栈并按返回类型压入伪成功值 `true`/`Future.succeededFuture(true)`），直接检验测试是否真正断言了资产扣减净额；
     - `GAME_REWARD_GRANT_REMOVAL`：安全剥离 `PlayerHelper.addResources*`、`PlayerHelper.addReward*`、`PlayerHelper.addGoods*` 发奖调用（返回 `Collections.emptyList()` 防止空指针误杀），直接检验测试是否真正断言了奖励产出；
     - `GAME_GUARD_FAIL_REMOVAL`：安全剥离 `Player.fail(ErrorMsgEnum...)` 业务错误拦截调用，使非法请求穿透前置校验继续执行，直接检验测试是否覆盖了每一条反向错误码守卫；
     - `GAME_PERSISTENCE_AND_RESET_REMOVAL`：安全剥离 `DAO` 异步/同步写库调用（返回 `Future.succeededFuture(null)`）、周期重置方法调用（`reset*`/`refreshDay*`/`checkReset*`）或 `BasePlayerModule` 子类关键持久化业务字段写入（`PUTFIELD` 剥离），直接检验测试是否真正执行了状态与冷重载持久化断言。
3. **死循环自毁看门狗（`MutationExecutionWatchdog`）与字节码 100% 无损恢复**：
   - 在当前激活变异的目标方法入口与真实后向循环/开关回跳头织入轻量级单调时钟超时探针 `MutationExecutionWatchdog.checkDeadline()`（仅对发起会话的 `ownerThread` 生效，避免污染后台线程），并配套后台守护定时器 `WATCHDOG_TIMER` 超时后按 100ms 间隔有界重发中断（最多 20 次直至 `disarm()`），同时压制纯 CPU 死循环与阻塞/吞中断自旋（归类为 `TIMED_OUT`）；
   - 无论变异测试通过、失败或异常，引擎最外层 `finally` 块必须卸载变异 `ClassFileTransformer` 并对全部目标类重新执行 `retransformClasses`，100% 恢复原始生产字节码（及第一阶段已挂载的 `ModuleFieldAccessTransformer` 串行域守卫织入态）。

### BR-05 SOP `mutation-gate` 验证入口与 L3 双盲验收工作流闭环集成
1. **结构化变异反证报告与门禁裁决**：
   - 产出包含总变异点数、已杀死（`KILLED`）、超时检出（`TIMED_OUT`）、存活（`SURVIVED`）、总变异杀死率（`mutationScore`）、高危领域变异存活列表（`criticalSurvivors`）以及每个存活变异点的**脱敏行为盲区诊断提示**（仅暴露类名、方法签名、源码行号、算子类别与建议补充的契约断言方向，不向净室测试 Agent 倾倒完整实现源码）的结构化报告；
   - 当 `mutationScore < minMutationScore`、（`enforceZeroCriticalSurvivors == true` 且 `criticalSurvivors > 0`）、或（`totalMutants >= 3` 且 `timedOutRatio > maxTimedOutRatio`）时，门禁硬失败并阻断放行。
2. **SOP 命名 Profile 与 L3 自建技能协同**：
   - 在 `.ai-workspace/context/verification-commands.json` 注册 `mutation-gate` Profile（绑定 `.ai-workspace/scripts/run-mutation-gate.ps1` 与精确期望测试方法清单 `.ai-workspace/context/test-suites/mutation-gate.json`），既支持平台自身正反例回归自检，也支持传入 `-Feature <Feature>` 或 `-TargetClasses ... -TestClasses ...` 对任意新增业务模块执行靶向变异门禁；
   - 新增 L3 自建技能 `.ai-workspace/skills/clean-room-test-generator/SKILL.md`（经 `ai-sop.ps1 Update` 投影至客户端技能目录），并在 `feature-acceptance-gate`、`module-acceptance-tester` 与 `project-tooling.md` 中无缝衔接双盲生成与变异反证门禁。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 零生产侵入与 `RunMode.PRODUCTION` / `PRESSURE` 物理隔离**：
  - 变异引擎与净室 AST 校验器全部归属 `game/src/test/java` 测试编译域，不打入生产 `game.jar`，不向生产模块引入任何新增第三方 Maven 依赖；若在 `RunMode.PRODUCTION` 或 `RunMode.PRESSURE` 下误调变异运行器，首行直接抛出 `IllegalStateException` 拒绝执行。
- **EX-02 基线测试未全绿前严禁启动变异反证（Baseline-First Fail-Closed）**：
  - 在注入任何字节码变异前，引擎必须先在原始字节码状态下完整执行一遍目标测试探针并记录基线耗时；若基线测试自身失败或耗时为异常空执行（运行测试方法数为 `0`），立即抛出 `IllegalStateException` 终止变异流程，严禁把原本就红灯的坏测试误判为“变异全部被杀死”。
- **EX-03 零变异点、未生效变异或缺失目标类 Fail-Closed 保护**：
  - 若目标类不可修改（`!inst.isModifiableClass(clazz)`）、变异转换器激活后未真实命中目标指令（`applied == false`）、或针对非空业务类配置的靶向扫描发现 `totalMutants == 0`（且未显式允许空类），门禁必须 Fail-Closed 报错，杜绝因类名/方法名过滤配错导致的“0/0 = 100% 杀死率”假绿灯。
- **EX-04 第一阶段 `ArchitectureGuardPlatform` 运行时守卫兼容性与协同反证**：
  - 变异转换器必须自动跳过第一阶段 `ModuleFieldAccessGuard` / `RequestInvariantAuditor` 织入的框架守卫调用指令，确保两套 `ClassFileTransformer` 同时驻留时字节码栈帧与指令序号 100% 稳定兼容；当某个变异因破坏持久化闭环或奖励账本守恒而被第一阶段 `ArchitectureInvariantError` 拦截时，合法记为 `KILLED` 并标注 `[KILLED_BY_ARCH_GUARD]`。

---

## 3. 验收标准（AC-*）

- **AC-01 结构化设计契约模板与静态校验器正反例验证**：
  - `.ai-workspace/templates/design-contract-starter.md` 完整包含三张可执行契约表与 `acceptance-target` / `mutation-target` 模板；
  - `check-design-contract.ps1` 对合法契约（如本功能 `06_design_contract.md`）校验通过，对缺表、含 `TODO_CONTRACT_` 占位符或非法 `mutation-target` JSON 的反例夹具 100% 非零拦截。
- **AC-02 物理净室双盲沙盒投影与 AST 白盒越界/空壳测试拦截验证**：
  - 运行 `invoke-clean-room-sandbox.ps1 -Action Prepare` 实测生成的净室沙盒目录中：`01`/`06`、`.proto`、`Config` 与测试 SDK 齐全，目标业务实现 `src/main/java` 类文件数量严格为 `0`，且遇到伪造禁读源码或符号链接时 `Verify` 立即阻断；
  - JUnit 单测验证 `CleanRoomIsolationVerifier` 能 100% 拦截：① 反射调用 `getDeclaredField`/`setAccessible`；② 绕过协议直调被隔离 `Module`/`Helper` 业务方法；③ 无任何断言语句的空壳 `@Test` 方法；④ 静默吞没 `AssertionError` 的 `catch` 块；同时对合规协议驱动契约测试（含 `ensureHandlerRegistered(..., XxxHandler::new)`）100% 放行。
- **AC-03 JDK 25 内存热变异引擎全算子杀死/存活鉴别力校准（Sensitivity Calibration）**：
  - 构造代表本服典型业务特征（限购阈值 `<`/`<=`、货币扣费 `PlayerHelper.delResources`、奖励发放 `PlayerHelper.addResources`、`player.fail` 错误码守卫、跨天计数重置与持久化字段写入）的受控业务模块样本，分别使用**“弱测试套件（仅断言 `errorCode == 0`，模拟假绿灯）”**与**“净室强契约套件（完整校验状态转换矩阵 `STM-*`、资源净额守恒 `INV-*`、错误码反例与冷重载 `PFS-*`）”**运行变异引擎：
    - 面对**弱测试套件**：引擎必须精准放活扣费剥离、边界翻转、错误码剥离与状态漏写等变异体（`SURVIVED > 0` 且 `criticalSurvivors > 0`），门禁准确判定 **FAIL** 并输出脱敏盲区提示；
    - 面对**净室强契约套件**：全部 `CRITICAL` 游戏领域变异与标准变异 100% 被杀死（`mutationScore == 1.00`，`criticalSurvivors == 0`），门禁判定 **PASS**；
    - 构造死循环变异样本，验证 `MutationExecutionWatchdog` 在超时阈值内干净自毁归类为 `TIMED_OUT`，无残留跑飞线程，且测试结束后目标类行为 100% 恢复原状。
- **AC-04 真实宿主业务模块（`ItemHandler`）同进程热变异实测验证**：
  - 在真实 `game` 模块上，针对正式生产业务类（`ItemHandler#sell` 链路）连接净室契约测试运行同进程内存热变异并完成字节码无损还原，验证在 JDK 25 复杂生产类（含 Lambda、`switch`、Protobuf Builder 与第一阶段 `ModuleFieldAccessTransformer` 激活态）下零 `VerifyError`、零字节码污染且高危变异 100% 杀死。
- **AC-05 SOP 全链路验证 Profile 与多仓规范一致性**：
  - 运行 `compile`、`compile-tests`、`mutation-gate`、`arch-guard`、`module-acceptance-platform`、`workspace-syntax`、`workspace-contract` 与 `workspace-script-tests` 全部绿灯通过。
