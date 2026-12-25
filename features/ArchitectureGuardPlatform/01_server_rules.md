# 服务端业务与平台规则：`ArchitectureGuardPlatform`（零缺陷架构守卫平台 — 第一阶段：编译期静态硬约束与运行时框架自检断言）

> **功能定位与架构背景**：
> - 面向“人工仅把关设计契约，AI 后续实现与测试全自动闭环并实现免人工 Code Review 的 0-Bug 黑盒交付”终极目标，构建第一阶段底层确定性机器守卫基础设施（`ArchitectureGuardPlatform`）。
> - 将原本依赖文档约定与 LLM 概率性代码审计（`implementation-auditor` / `logic-auditor`）的高频架构红线与并发/持久化/奖励守恒规则，下沉为 **100% 确定性的字节码静态门禁与非生产态运行时自检断言**：凡是违反本服线程串行域、持久化闭环或奖励账本守恒的代码，在静态门禁与自动化验收期原地报错阻断，同时确保生产与压测环境（`PRODUCTION` / `PRESSURE`）物理短路零性能损耗。

---

## 1. 业务与平台需求（BR-*）

### BR-01 基于 JDK 25 原生 `java.lang.classfile` 的零外部依赖静态字节码架构门禁与 SOP 验证入口
1. **零外部依赖字节码扫描内核**：
   - 基于 JDK 25 标准库 `java.lang.classfile` 构建静态架构规则扫描引擎，不引入 `ErrorProne` 编译器内部插件或存在字节码版本滞后风险的外部扫描依赖，原生解析全工程编译产物（ClassFile major version `69`）；
   - 默认扫描 `util`、`core`、`game`、`login`、`hotupdate-agent` 生产编译类目录（`target/classes`），排除 `protocol` 工具生成模块与测试夹具目录。
2. **五大核心静态架构守卫规则集**：
   - **规则一：非确定性与违规 API 封禁（`ARCH_FORBIDDEN_API`）**：
     - 拦截业务代码直接调用非受控时钟与随机源（`System#currentTimeMillis`、`new java.util.Date()`、`java.util.concurrent.ThreadLocalRandom`、`new java.util.Random()`，底层时钟/随机封装工具类如 `DateUtil`、`Rnd` 等显式基础设施白名单除外）；
     - 拦截控制台裸输出与异常裸打印（`System.out`、`System.err`、`Throwable#printStackTrace`）；
     - 拦截业务层私自创建物理/虚拟线程或线程池（`new Thread(...)`、`Thread#ofVirtual`、`Thread#startVirtualThread`、`Executors#new*`，底层执行器基础设施包除外）；
     - 拦截玩家业务模块与协议处理器（`cn.game.games.net.game.module..`、`cn.game.games.net.game.handler..`）调用 `CompletableFuture` 异步回调与异步投递 API（`thenAccept*`、`thenApply*`、`thenCompose*`、`whenComplete*`、`handle*`、`runAsync`、`supplyAsync`），强制走 `AsyncUtils.await(...)` 与玩家邮箱回投。
   - **规则二：单例协议处理器与业务管理器无请求级可变状态（`ARCH_STATELESS_SINGLETON`）**：
     - 扫描所有 `BaseHandler` 子类（含 `GameBaseHandler`、`GmBaseHandler` 子类）及非配置生成的业务单例 `*Manager` 类，禁止声明非 `final` 的可变业务实例字段（允许 `static final` 常量、Spring 依赖注入字段、`Logger`、`ThreadLocal` 及显式并发安全容器白名单），防止多玩家并发请求跨线程状态串扰。
   - **规则三：GameServer 与 CrossServer 本地内存单例物理隔离（`ARCH_CROSS_BOUNDARY`）**：
     - 拦截 `cn.game.games.net.game..`（GameServer 业务域，显式排除 `cn.game.games.net.game.gm.acceptance..` 跨服双轨验收沙盒套件包）直接访问、实例化或调用 `cn.game.games.net.cross..` 下的具体业务实现类与本地管理器单例；GameServer 仅允许通过跨服共享 RPC 接口（`*Interface`）、协议消息与数据传输对象经由 `ServerHelper.get*Proxy(...)` 交互。
   - **规则四：玩家持久化模块与独立表实体装配完整性（`ARCH_PERSISTENCE_WIRING`）**：
     - 校验所有非抽象 `BasePlayerModule` 子类必须具备可访问无参构造器；
     - 校验所有覆写 `defaultDbMapperClass()` 或 `alwaysStoreDataInStandaloneTable()` 返回独立表模式的 `BasePlayerModule` 子类，其持有的 `DbEntity`（或含 `DbEntity` 元素的集合/映射）实例字段必须标记为 `transient` 或 `@JsonIgnore`，防止主表 CBOR 全量快照与独立分表产生双写数据撕裂；
     - 校验所有非抽象 `DbEntity` 实现类必须提供有效 Mapper 类型映射。
   - **规则五：正式生产代码与测试/GM 后门隔离（`ARCH_PROD_TEST_ISOLATION`）**：
     - 拦截 `src/main/java` 下非 `gm` 业务包（排除 `cn.game.games.net.game.gm..` 及经审计备案的沙盒静默旁路基础设施点）直接引用或调用 `GmDispatcher`、`TestHelper`、`InProcessAcceptanceKit`、`ModuleAcceptanceEngine`。
3. **JUnit 5 门禁载体与 SOP 验证 Profile 集成**：
   - 将静态架构扫描封装为标准 JUnit 5 测试套件，并在 `.ai-workspace/context/verification-commands.json` 中注册命名验证 Profile **`arch-guard`**（绑定精确期望测试方法清单 JSON），使 AI 任务可通过 `Task -Operation Run ... -Profile arch-guard` 秒级留证核验。

### BR-02 存量历史违规精确冻结基线治理机制（Frozen Baseline — 只减不增、新增零容忍）
1. **稳定符号指纹基线（防行号漂移）**：
   - 遵循宿主“禁止追溯式批量整顿未触达存量旧代码”规范，将当前存量代码中客观存在的历史违规项固化为受控 JSON 基线文件；
   - 每条基线记录按 **`ruleId` + `ownerClass` + `memberSignature`（方法描述符或字段名） + `targetSymbol`（被调用目标或违规类型） + `count`（该成员内允许的最大历史出现次数）** 精确锚定，不依赖源码行号，确保同文件其他位置正常增删代码不引发基线误失效。
2. **新增违规 100% 硬阻断与棘轮只减不增契约**：
   - 扫描发现任何未命中冻结基线、或同一成员内违规出现次数超出基线记录 `count` 的违规项时，`arch-guard` 立即断言失败，输出结构化诊断（含规则编号、类名、方法/字段签名、违规符号及本服标准替代方案提示）；
   - 当某历史违规在后续迭代中被修复（实际检出数小于基线 `count` 或为 `0`）时，测试通过并在日志输出可收紧基线提示，同时提供受控基线重算导出工具方法供人工维护收紧，严禁扫描运行期自动扩容写回基线文件。

### BR-03 基于 JDK 25 `ScopedValue` 的统一实体串行域与框架豁免上下文（`MailboxExecutionScope`）
1. **统一串行域身份绑定**：
   - 在 `core` 模块构建基于 JDK 25 `java.lang.ScopedValue` 的实体邮箱执行上下文 `MailboxExecutionScope`，承载当前虚拟线程/执行线程合法持有的实体归属 ID（`currentEntityId`）；
   - 在生产/联调虚拟线程邮箱消费者 [`MailboxProcessor`](core/src/main/java/cn/game/core/execute/MailboxProcessor.java) 与纯单测进程内同步沙盒处理器 [`InProcessAcceptanceKit.InlineSandboxProcessor`](game/src/main/java/cn/game/games/net/game/gm/acceptance/InProcessAcceptanceKit.java) 中统一绑定该 `ScopedValue`（并与既有 `MailboxProcessor.currentEntityId()` 保持一致），确保完整服务器容器与无 Vert.x 纯单测环境拥有完全一致的串行域语义。
2. **显式受控的框架生命周期豁免作用域**：
   - 定义枚举化的框架级受控豁免原因（`ExemptionReason`），仅允许底层框架入口通过 `MailboxExecutionScope.runWithExemption(reason, action)` 在限定调用栈生命周期内临时开启：
     - **`INIT_AND_LOAD`**：`Player` 实例创建、模块 `initDefault`、数据库加载 `loadFromDb` / `initFromDbAfter` 及 `CborSnappyUtil` 反序列化还原阶段；
     - **`SAVE_SNAPSHOT`**：`PlayerDataSnapshot.capture` 全量模块序列化快照采集及 `JolExclusiveSizeAnalyzer` 开发态内存体积统计阶段；
     - **`GM_AND_INSPECT`**：`PlayerInspectService`（`gm.inspect` 与模拟发包前后状态 Diff 快照采集）只读探查阶段。

### BR-04 `BasePlayerModule` 串行域越界字节码织入守卫（写硬阻断 + 读分级拦截）
1. **基于 `java.lang.classfile` 的零依赖动态字节码织入**：
   - 基于 JDK 25 `java.lang.classfile` 实现针对 `BasePlayerModule` 子类体系的 `ClassFileTransformer`，复用既有 [`HotUpdateAgent`](hotupdate-agent/src/main/java/cn/game/hotupdate/agent/HotUpdateAgent.java) 暴露的 `Instrumentation` 实例（或测试启动参数 `-javaagent`）在非生产环境完成类加载期织入与已加载类 `retransformClasses` 重转换；
   - 对 `cn.game.games..` 下所有 `BasePlayerModule` 子类（含 `GoodsModule` 子类）的实例业务字段访问指令织入守卫钩子（自动跳过 `static` 字段、构造器 `<init>` 内部赋值及 `BasePlayerModule` 基类自身的框架管理字段）：
     - 在 `PUTFIELD`（字段写入）指令点织入写归属校验钩子；
     - 在 `GETFIELD`（字段读取）指令点织入读归属校验钩子；
   - 同时在 `Player#getModule`、`PlayerWriteGuard` 等核心框架显式入口叠加轻量级归属核验，形成“显式入口 + 字节码字段指令”双重防线。
2. **写操作零容忍硬阻断与读操作分级拦截策略**：
   - **前置激活条件**：仅当目标模块实例已完成初始化绑定（`initial == true` 且 `this.playerId > 0`）时执行归属比对；
   - **跨串行域写（`PUTFIELD`）**：若当前未处于 `INIT_AND_LOAD` 豁免域，且当前线程未绑定邮箱实体 ID 或 `currentEntityId != this.playerId`，在所有激活该守卫的非生产模式下**一律立即抛出 `ArchitectureInvariantError`（继承 `java.lang.AssertionError`）**，精准暴露异步回调漏回投邮箱或跨玩家直接篡改内存字段的并发缺陷；
   - **跨串行域读（`GETFIELD`）**：若当前未处于任何合法框架豁免域（`INIT_AND_LOAD` / `SAVE_SNAPSHOT` / `GM_AND_INSPECT`），且 `currentEntityId != this.playerId`：
     - 在 `RunMode.TEST` / `RunMode.CHECK` 下默认 **Fail-Fast 抛出 `ArchitectureInvariantError`**（支持通过受控系统属性临时切换为 `WARN_ONLY` 辅助排查存量跨玩家直读）；
     - 在 `RunMode.DEV` 下默认记录携带双端 `playerId`、模块类名、字段名与调用栈摘要的结构化 `ERROR` 日志告警，不中断本地开发服联调（支持配置升级为 `FAIL_FAST`）。

### BR-05 七段请求链路运行时守恒对账切面（持久化往返闭环 + 回包 `RewardInfo` 账本守恒）
1. **统一请求对账切面挂载**：
   - 在 [`GameBaseHandler#dispatch`](game/src/main/java/cn/game/games/net/game/handler/GameBaseHandler.java) 正式网络协议入口与 [`ProtocolSimulationService#invoke`](game/src/main/java/cn/game/games/net/game/gm/proto/ProtocolSimulationService.java) 进程内验收/GM 模拟发包入口统一接入非生产态请求级守恒对账器 `RequestInvariantAuditor`（采用最外层请求重入保护，同一线程嵌套分发仅由最外层请求建账与结算）。
2. **不变量一：持久化往返闭环对账（拦截 `LAZY_RESET_UNPERSISTED` 与 `PERSISTENT_ENTITY_WIRING_MISSING`）**：
   - 当玩家业务协议正常处理完成（无未捕获异常且业务错误码为 `0`）时，比对目标玩家各已初始化 `BasePlayerModule` 在请求前后的只读状态快照（复用 `BasePlayerModule#inspectState` 并在 `GM_AND_INSPECT` 豁免域内执行）：
     - **常规全量快照模块（`alwaysStoreDataInStandaloneTable() == false`）**：对于请求期间状态发生变更的模块，自动对该模块（或玩家模块映射副本）执行一次内存级 `CborSnappyUtil.compress(...)` → `CborSnappyUtil.decompress(...)` 序列化冷读往返，并重新提取 `inspectState()` 比对。若冷读还原后的状态与当前内存状态不一致（例如业务状态误标 `transient`、`@JsonIgnore` 或类型反序列化丢失），或该变更请求未处于有效 `PlayerWriteGuard` 写保护作用域内，立即判定为**持久化往返闭环违背**；
     - **独立表持久化模块（`alwaysStoreDataInStandaloneTable() == true`）**：对于请求期间可观测业务状态发生变更的独立表模块，核验本次请求作用域内是否实际触发了目标玩家的 `DAO` / `DbEntity` 持久化写入调用（含沙盒玩家被静默短路前的写意图登记）。若内存已改但零独立表写动作，立即判定为**独立表懒重置/变更漏落库违背**。
3. **不变量二：协议回包 `RewardInfo` 与真实入账账本守恒对账（拦截 `REWARD_RESPONSE_MISMATCH`）**：
   - **请求期权威奖励账本采集**：在 [`PlayerHelper#addResources`](game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java) 核心入口（`goodsModule.addReward(id, value, opType)` 返回真实 `List<RewardInfo>` 处），将本次实际发放产出的 `List<RewardInfo>` 明细（含随机掉落展开、货币、道具、英雄、装备、宝石等子项，附带 `opType` 与 `notify` 标记）同步登记至当前请求对账上下文；
   - **回包对账核验**：拦截并提取本次请求通过 `NetClient#sendProtocol` 发送的业务 `Response` Protobuf 消息（排除 `PlayerErrorPush_01000099` 及 `notify=true` 自动下发的通用 `RewardPush` / `GoodsUpdatePush`）中所有 `RewardInfo` 字段（单对象或 `repeated RewardInfo` 列表），按统一资源唯一键（资产/道具配置 ID 或实例化实体配置 ID + 数量）与请求期权威奖励账本核对：
     - **防伪造预览/超发回包**：`Response` 中声明的任何一项 `RewardInfo` 种类与累计数量，必须存在于本次请求 `PlayerHelper.addResources` 真实产出的权威账本中（即 `Response 奖励多重集 ⊆ 请求真实入账奖励多重集`）；一旦出现“未调 `addResources` 直接拼装 `RewardInfo` 回包”或“回包数量大于实际入账数量”，立即判定为 **`REWARD_RESPONSE_MISMATCH`**；
     - **防显式回包型协议漏填奖励**：若本次请求调用了 `PlayerHelper.addResources(..., notify = false)` 产出了非衍生主奖励（排除角色升级衍生奖励等框架内部联动 `OpType`），且该请求的 `Response` Protobuf 描述符本身定义了 `RewardInfo` 类型字段但回包中该字段为空（既未推送也未回包），同样触发告警/违背提示。
4. **按 `RunMode` 的分级裁决行为**：
   - **`RunMode.TEST` / `RunMode.CHECK`**：默认开启全部对账，发现违背立即抛出 `ArchitectureInvariantError` 硬阻断；
   - **`RunMode.DEV`**：默认开启对账，发现违背输出完整结构化 `ERROR` 诊断日志（含 `playerId`、`msgId`、`msgName`、违背类型与差异明细），不中断开发服连接（支持配置切为 `FAIL_FAST`）；
   - **`RunMode.PRESSURE` / `RunMode.PRODUCTION`**：物理短路关闭。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 生产与压测环境（`RunMode.PRODUCTION` / `RunMode.PRESSURE`）物理短路与零性能污染**：
  - 在 `RunMode.PRODUCTION` 与 `RunMode.PRESSURE` 下：
    1. 绝不向 `Instrumentation` 注册 `BasePlayerModule` 字段读写织入转换器（`hotupdate-agent` 保持纯粹的受控热更新职责）；
    2. `RequestInvariantAuditor` 与显式守卫检查在首行通过轻量模式位立即短路返回，禁止产生任何快照 Map 分配、Protobuf 描述符遍历或 `CborSnappyUtil` 序列化开销。
- **EX-02 `ArchitectureInvariantError` 防业务 `catch (Exception)` 吞没机制**：
  - 所有运行时守卫违背统一抛出 `ArchitectureInvariantError`（继承 `java.lang.AssertionError`，属于 `Error` 而非 `Exception`），确保穿透 [`BaseHandler#dispatch`](core/src/main/java/cn/game/core/net/socket/handler/BaseHandler.java) 的 `catch (Exception e)` 分支；
  - 在 `GameBaseHandler`、`MailboxProcessor`、`ProtocolSimulationService` 与 `ModuleAcceptanceEngine` 中捕获到 `ArchitectureInvariantError` 时：必须记录 `ERROR` 级完整堆栈，且在测试/双轨验收中必须将该请求/用例直接判定为致命失败（或向 JUnit 调用栈原样抛出），严禁静默降级为普通业务错误码放过。
- **EX-03 系统生命周期协议、GM 协议、嵌套分发与沙盒角色边界豁免**：
  - 登录全量初始化协议（`PlayerLoginRequest_01000001` / 创角加载）、心跳（`PlayerHeartbeatRequest_01000005`）、登出（`PlayerLogoutRequest_01000003`）以及 GM 调试模块协议（`0x6f` / `GmBaseHandler`）不纳入常规业务请求的持久化往返与回包奖励对账，避免登录多步异步装配或 GM 强制改数产生误报；
  - 同一线程内发生协议嵌套分发或事件级联时，`RequestInvariantAuditor` 仅在最外层请求生命周期采集前后快照与汇总奖励账本；
  - 针对自动化验收沙盒玩家（`playerId >= 900_000_000_000L` 或内存沙盒标记玩家），`DAO` 层在执行沙盒免落库短路前，必须先向当前请求对账上下文登记本次 `DbEntity` 写操作意图，确保独立表持久化闭环检查在沙盒双轨验收（`CONTRACT` / `MATRIX_SCAN`）中同样精准生效且零误报。
- **EX-04 受控豁免注解防滥用与冻结基线完整性校验**：
  - 提供极少数特殊场景所需的受控豁免注解 `@ArchitectureGuardExempt(rules = {...}, reason = "...")`，但 `arch-guard` 静态门禁必须强制校验：① `reason` 长度不少于 10 个有效字符且非空套话；② 任何新增 `@ArchitectureGuardExempt` 的类/方法本身也受冻结基线或白名单清单核验，严禁 AI 在日常功能开发中擅自贴注解绕过架构守卫；
  - 若静态冻结基线 JSON 文件缺失、Schema 非法、或存在未绑定具体类名的通配豁免条目，`arch-guard` 必须直接失败（Fail-Closed）。
- **EX-05 无 `-javaagent` 纯单测环境兼容与字节码守卫激活强自检**：
  - 当开发者在 IDE 直接运行未挂载 `-javaagent` 的普通单测时，`MailboxExecutionScope` 在框架显式入口的检查及 `RequestInvariantAuditor` 七段链路对账须正常生效，不得因 `HotUpdateAgent.isActive() == false` 抛出启动异常；
  - 专门验证字节码串行域守卫的测试套件及 SOP 验证 Profile 必须通过 Maven Surefire `-javaagent` 配置（或测试期受控 Agent 加载）真实激活 `ClassFileTransformer`，并在测试首行调用 `isBytecodeGuardInstrumented()` 自检为 `true`（若未激活则直接断言失败，严禁未织入假绿）。

---

## 3. 验收标准（AC-*）

- **AC-01 全工程编译与 `arch-guard` 静态架构门禁正反例验证**：
  - 全工程 `mvn -B -DskipTests compile` 与 `mvn -B -DskipTests test-compile` 编译零错误；
  - 通过 `ai-sop.ps1 Task -Operation Run ... -Profile arch-guard` 执行静态架构门禁绿灯通过：当前存量代码在精确冻结基线下零回归；
  - 单元测试使用受控违规字节码/测试样本类逐一验证五大规则（`ARCH_FORBIDDEN_API`、`ARCH_STATELESS_SINGLETON`、`ARCH_CROSS_BOUNDARY`、`ARCH_PERSISTENCE_WIRING`、`ARCH_PROD_TEST_ISOLATION`）及空白 `@ArchitectureGuardExempt` 均能被 100% 检出并给出精确类名、成员签名与修复提示。
- **AC-02 `MailboxExecutionScope` 与 `BasePlayerModule` 字节码串行域越界拦截验证**：
  - 验证在 `MailboxProcessor` 真实虚拟线程邮箱与 `InlineSandboxProcessor` 单测沙盒下，`MailboxExecutionScope` 均正确绑定目标 `playerId`；
  - 在挂载字节码守卫的 JUnit 测试中验证：① 在非所属玩家线程或另一玩家邮箱内直接修改已初始化 `BasePlayerModule` 子类的实例字段（`PUTFIELD`），100% 抛出 `ArchitectureInvariantError`；② 在非豁免域跨玩家直接读取已初始化 `BasePlayerModule` 子类实例字段（`GETFIELD`），在 `TEST` 模式下抛出 `ArchitectureInvariantError`，在 `DEV` 模式下记录结构化 `ERROR` 日志；③ 在 `INIT_AND_LOAD`、`SAVE_SNAPSHOT`（`PlayerDataSnapshot`）与 `GM_AND_INSPECT`（`PlayerInspectService`）框架豁免域内读写/探查零误报。
- **AC-03 七段请求链路持久化往返闭环与回包奖励守恒正反例及存量套件回归验证**：
  - 构造正反例测试 Handler 与 Module 验证：① 常规模块修改了误标 `transient` 的业务字段导致 `CborSnappyUtil` 冷读丢失时，请求收尾立即抛出 `ArchitectureInvariantError`；② 独立表模块（`alwaysStoreDataInStandaloneTable() == true`）修改内存状态但未调用 `DAO` 写入时，请求收尾立即抛出 `ArchitectureInvariantError`（调用 `DAO` 后含沙盒玩家均正常通过）；③ Handler 在 `Response` 中填入未经 `PlayerHelper.addResources` 入账的伪造/超额 `RewardInfo` 时，请求收尾立即抛出 `ArchitectureInvariantError`；④ 随机掉落宝箱（`RandomGiven`）展开与 `notify=true` 推送场景正常通过零误报；
  - 运行既有双轨验收回归 `-Profile module-acceptance-platform` 与状态完整性回归 `-Profile state-integrity` 全部绿灯通过，证明新守卫对合规存量业务无破坏、无误杀。
- **AC-04 `RunMode` 生产态物理短路隔离与工作区契约同步验证**：
  - 单元测试切换 `RunMode.PRODUCTION` 与 `RunMode.PRESSURE`，验证协议分发与字段访问不触发字节码越界检查、不执行快照 Diff 与 CBOR 往返对账；
  - `.ai-workspace/context/verification-commands.json`、测试目标清单 JSON 及受影响上下文说明文档同步完成，运行 `-Profile workspace-syntax` 与 `-Profile workspace-contract` 全部通过。
