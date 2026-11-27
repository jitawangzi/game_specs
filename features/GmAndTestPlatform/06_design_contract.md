# 技术设计契约：`GmAndTestPlatform`（批次 A：`gm-test-platform-v1` + 批次 B：`gm-test-platform-b` + 批次 C：`gm-test-platform-c` + 批次 D：`gm-test-platform-d`）

> **依据需求**：[01_server_rules.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/01_server_rules.md)（已通过 `requirement` 门禁，含批次 A `BR-01`~`BR-07`、`EX-01`~`EX-04`、`AC-01`~`AC-05`，批次 B `BR-08`~`BR-11`、`EX-05`~`EX-08`、`AC-06`~`AC-10`，批次 C `BR-12`~`BR-16`、`EX-09`~`EX-12`、`AC-11`~`AC-15`，以及批次 D `BR-17`~`BR-19`、`EX-13`~`EX-15`、`AC-16`~`AC-18`）。  
> **调用模式**：`INCREMENTAL`（在批次 A/B/C 已交付的服务端测试与运维底座之上，增量扩展批次 D 的 `simulationclient` `0x6f` 查询客户端 API、`GmClientResult` 扩展、黑盒+白盒一体化测试 SDK `WhiteBoxTestKit` 与 `ClientBaseScenarioTest` 扩展、标准示范测试与 `client-test.md` 规范更新）。  
> **非目标**：独立外部 `Test Agent` 进程、YAML 场景引擎与 MCP Server（不在本特性范围内）。

---

## 一、 架构分层与受影响文件清单

本功能严守 `Handler / HTTP Router → Service / Dispatcher → Module / Helper / Util` 分层，不新增数据库表或玩家业务持久化字段：

### 1. 批次 A 已交付基线（保持兼容与复用）
1. **构建配置**：`pom.xml`（`<parameters>true</parameters>`，且根 POM 已声明 `io.vertx:vertx-web` 依赖）。
2. **基础组件只读扩展（`util` / `core`）**：`WatchServiceManager#getResources()`、`BaseHandler#getRegisteredCmds()`、`DispatcherImpl#getModuleHandlers()`。
3. **协议定义（`protocol`）**：`TestMsg.proto`（`0x6f000100`~`0x6f000109` 5 对结构化请求/响应消息，批次 B 无需修改 `.proto`）。
4. **GM 内核与观测服务（`game/.../gm/`）**：`GmSecurityTier`、`GmParamType`、`@GmGroup`、`@GmAction`、`@GmParam`、`GmParamSchema`、`GmActionSchema`、`GmSchemaCatalog`、`GmResult`、`GmExecContext`、`GmCommandTokenizer`、`GmDispatcher`、`GmSecurityPolicy`、`ConfigQueryService`、`ProtoCatalogService`、`PlayerInspectService`。
5. **模块自省与客户端辅助**：`BasePlayerModule#inspectState()` 及 6 个特殊模块覆写、`TestHandler`、`GmHandler`、`Client#gm`。

### 2. 批次 B 新增与修改文件清单（`gm-test-platform-b`）
1. **跨平台虚拟时钟底座（`util` / `game`）**：
   - [DateUtil.java](file:///D:/work-all/game/server/util/src/main/java/cn/game/util/DateUtil.java)：新增线程安全 `TIME_OFFSET_MILLIS`（`AtomicLong`）、`nowDateTime()`、`nowDate()`、`nowTime()`、`nowDateObj()` 及偏移量读写 API，并将内部全部 16 处无参当前时间方法统一收敛至虚拟时钟。
   - [WeekSequenceUtils.java](file:///D:/work-all/game/server/util/src/main/java/cn/game/util/WeekSequenceUtils.java)：将 4 处 `LocalDate.now()` 收敛为 `DateUtil.nowDate()`。
   - [MonthSequenceUtils.java](file:///D:/work-all/game/server/util/src/main/java/cn/game/util/MonthSequenceUtils.java)：将 4 处 `LocalDate.now()` 收敛为 `DateUtil.nowDate()`。
   - [GuildManager.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/cross/guild/GuildManager.java)：将 `init()`、`timeCrossCheck()`、`saveAllGuildData()` 中的 `System.currentTimeMillis()` 收敛为 `DateUtil.currentTimeMillis()`。
   - [PlayerHelper.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java)：在 `refreshDay(Player)` 中增加存档 `refreshDay > nowDay` 的超前时间 `WARN` 告警（满足 `BR-08.4`）。
2. **虚拟时钟服务与 GM 动作（`game/.../gm/`）**：
   - `game/src/main/java/cn/game/games/net/game/gm/VirtualClockService.java`（新增）：负责跨平台偏移解析、倒退拦截与 `warnings` 生成、非生产本地文件持久化（`logs/virtual-clock.properties` 或 `-Dgm.clock.stateFile`）、启动恢复及跨天/跨周/跨月一站式玩家与全局事件结算。
   - [PlayerGm.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/command/PlayerGm.java)：新增 `time.status`、`time.offset`、`time.set`、`time.reset` 四个结构化 `@GmAction`，并将原有 `time` 动作从调用 Linux root `LinuxTimeShift.main` 改造为委托 `VirtualClockService`（保持原参数签名并扩展可选 `allowBackward` / `kickClients`）。
3. **Web 控制台服务端与静态资源（`game/.../gm/http/` & `resources/gm-console/`）**：
   - [GmSecurityPolicy.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/GmSecurityPolicy.java)：扩展 HTTP 控制台主机/端口/面板目录读取与安全收敛策略（`resolveHttpHost`、`resolveHttpPort` 拒绝 `17011`、常量时间 Token 校验 `verifyHttpToken`、兼容 `gm.http.opsToken` 与 `gm.http.token`）。
   - [GmDispatcher.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/GmDispatcher.java)：新增 `dispatchHttpText(long playerId, String rawCommand, String traceId, boolean dryRun)` 供已通过 HTTP 网关鉴权的命令行请求调用（走统一 `GmSecurityPolicy.isActionAllowed` 与玩家队列派发，不耦合聊天框 `Player` 实体 `isGm` 检查）。
   - `game/src/main/java/cn/game/games/net/game/gm/http/GmConsolePanelLoader.java`（新增）：负责非生产环境自定义面板目录扫描、文件名白名单（`^[a-zA-Z0-9_-]+\.html$`）与 `Path.normalize()` 路径穿越防护、免缓存磁盘实时读取与类路径回退。
   - `game/src/main/java/cn/game/games/net/game/gm/http/GmWebConsoleServer.java`（新增）：基于 `VxHolder.vertx.createHttpServer()` 与 `io.vertx.ext.web.Router` 提供 `/gm-console/api/bootstrap`、`/gm-console/api/execute`、`/gm-console/api/panels`、`/gm-console/panels/:name` 及 `/gm-console/*` 静态资源服务。
   - [GameServer.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/GameServer.java)：在 `start()` 中 `ServerContext.getInstance().init()` 后调用 `VirtualClockService.getInstance().initOnStartup()`，在 `RuntimeIdentity.ready()` 旁启动 `GmWebConsoleServer.getInstance().startIfEnabled()`，并在 `shutdown()` 中优雅关闭 `GmWebConsoleServer.getInstance().stop()`。
   - 前端资源与预置热重载面板：
     - `game/src/main/resources/gm-console/index.html`、`app.js`、`styles.css`
     - `game/src/main/resources/gm-console/panels/quick-test-panel.html` 及工作区 `gm-console/panels/quick-test-panel.html`。

### 3. 批次 C 新增与修改文件清单（`gm-test-platform-c`）
1. **可控随机底座（`util`）**：
   - [Rnd.java](file:///D:/work-all/game/server/util/src/main/java/cn/game/util/Rnd.java)：全量收敛内部绕过 `getRandom()` 的 **6 处**实现（`getOdd(int, int)`、`getRandomNumbers(int[], int)`、`random(int[], int, int)`、`random(List<Integer>, int, int)`、`randomSubList(List<E>, int)`、`generateRandomNumbers(int, int, int)`），并新增零生产开销可控随机控制器（支持 `NONE` 默认 `ThreadLocalRandom.current()`、`SEED` 固定种子、`SEQUENCE` 预设整数序列 `intValues` 与 `[0.0, 1.0)` 浮点序列 `doubleValues` 消费及耗尽回退）。
2. **模块级测试重置契约（`game/.../module/`）**：
   - [BasePlayerModule.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/core/BasePlayerModule.java)：新增 `public Map<String, Object> resetForTest()` 与子类钩子 `protected void afterResetForTest()`，跳过 `static`、`transient`、`synthetic`、`Logger`、`Player`、`PlayerEventDispatcher` 字段，对既有容器（`Collection`、`Map`、`IntMapWrapper`、`LongMapWrapper`、`FloatMapWrapper`）原地 `.clear()`，重置非 `final` 标量与原子类字段，随后调用 `afterResetForTest()` 与 `initFromDbAfter()`。
   - 特例模块覆写：[BattleModule.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/module/battle/BattleModule.java)、[ItemModule.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/module/item/ItemModule.java)、[CurrencyModule.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/module/currency/CurrencyModule.java)。
3. **非生产请求 `Trace` 录制、玩家快照冷重载与生产 `OPS_REPAIR` 具名修数（`game/.../gm/` & `core` & `helper`）**：
   - `game/src/main/java/cn/game/games/net/game/gm/RequestTraceService.java`（新增）：维护非生产环境下的有界环形缓冲区（`maxRecords` 默认 `500` 条，上限 `2000` 条）与 `ThreadLocal` 请求追踪上下文；录制请求元数据、资源变动流水（`resourceEvents`）与请求期 `ERROR` 日志/异常（`errorEvents`），支持多维条件过滤查询与生产环境零开销短路。
   - `game/src/main/java/cn/game/games/net/game/gm/PlayerSnapshotService.java`（新增）：提供非生产玩家内存+CBOR+Snappy 快照管理（`save`/`restore`/`list`/`delete`，参数 `snapshotName` 默认 `"default"`，每玩家最多 `20` 个槽位）与强制落盘冷重载 `flushAndColdReload(long playerId)`（先 `PlayerHelper.saveClientCache(playerId)` 等待落盘完成，失败则中止不驱逐；成功后取消定时器并从 `PlayerManager` 驱逐旧 `Player` -> `PlayerHelper.loadPlayerFromDb(playerId)` 重建全新 `Player` 实例并恢复 `online=true`、`Account` 与 `GameClient` 双向绑定）。
   - `game/src/main/java/cn/game/games/net/game/gm/OpsRepairService.java`（新增）：注册 `@GmGroup(name = "repair")`，提供 `repair.list`（`OPS_SAFE`）、`repair.execute`（`OPS_REPAIR`）、`repair.auditLog`（`OPS_SAFE`）、`repair.rescan`（别名 `gm.hotReloadScan`，`OPS_REPAIR`）；内置 `tdlv`、`questState`、`battleHighest`、`recalcPower`、`deductDuplicateItem`、`dataFix`（兼容调用 `DataFixManager`）具名修数任务；支持在线玩家队列执行与离线玩家分布式锁（`LockUtil` + 二次在线复查 + `loadPlayerFromDb` + `finally` 强制 `PlayerHelper.clearPlayer` 清理）执行，支持 `dryRun=true` 零副作用沙箱克隆与字段级 JSON Diff（填充 `GmResult.diff`）及全量 `OPS_REPAIR` 动作持久化 JSONL 审计日志（`logs/ops-repair-audit.jsonl`）。
   - [GameBaseHandler.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/core/GameBaseHandler.java)：在玩家请求任务执行环绕处挂载 `RequestTraceService` 轻量开始/异常/结束录制钩子。
   - [PlayerHelper.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java)：在 5 参数 `addResources(Player, int, int, OpType, boolean)` 与 5 参数 `delResources(Player, int, long, OpType, boolean)` 中挂载 `RequestTraceService.recordResourceEvent` 轻量钩子。
   - [GmDispatcher.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/GmDispatcher.java)：新增 `rescan()` 热更新重扫方法，并在执行链路联动 `RequestTraceService` 与 `OPS_REPAIR` 审计日志。
   - [PlayerGm.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/command/PlayerGm.java)：新增 `gm.trace.*`（5 个动作）、`gm.resetModule`、`gm.snapshot.*`（4 个动作）、`gm.flushAndColdReload`、`gm.rng.*`（4 个动作）。
4. **Web 控制台细节修复与项目文档同步**：
   - [GmConsolePanelLoader.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/http/GmConsolePanelLoader.java)：增强 `resolvePanelsRoot()` 支持子模块工作目录向上回退查找 `../gm-console/panels`。
   - [index.html](file:///D:/work-all/game/server/game/src/main/resources/gm-console/index.html)：修复历史记录重放按钮 `onclick` 属性的内层引号 HTML 转义。
   - [ai-coding.md](file:///D:/work-all/game/server/.ai-workspace/context/ai-coding.md)：同步更新第 12 节《GM 与测试支撑扩展规范》。

### 4. 批次 D 新增与修改文件清单（`gm-test-platform-d`）
1. **模拟客户端 `0x6f` 结构化查询与结果模型扩展（`simulationclient/.../client/`）**：
   - [Client.java](file:///D:/work-all/game/server/simulationclient/src/main/java/cn/game/simulation/client/Client.java)：补齐 `fetchGmSchema(String groupFilter)`（`0x6f000100`）、`queryConfigTables()` / `queryConfigList(String, int, int, String)` / `queryConfigGet(String, int, String)`（`0x6f000104`）、`fetchProtoCatalog(int, boolean)`（`0x6f000106`）、`inspectPlayer(long, List<String>)` 与 `inspectPlayer(String...)`（`0x6f000108`）同步调用方法。
   - [GmClientResult.java](file:///D:/work-all/game/server/simulationclient/src/main/java/cn/game/simulation/client/GmClientResult.java)：新增 `dryRun`（`boolean`）与 `diff`（`Object`）字段及 Getter/Setter；新增 `getDataAsMap()`、`getDiffAsList()`、`requireOk()` 便捷方法。
2. **黑盒协议 + 白盒状态/流水/冷重载一体化测试 SDK（`simulationclient/.../test/ai/`）**：
   - `simulationclient/src/main/java/cn/game/simulation/test/ai/WhiteBoxTestKit.java`（新增）：封装环境准备（`resetModules`、`saveSnapshot`/`restoreSnapshot`/`listSnapshots`/`deleteSnapshots`、`setVirtualTimeOffset`/`setVirtualTime`/`resetVirtualTime`、`seedRng`/`sequenceRng`/`resetRng`）、黑盒发包+白盒 Trace 录制（`sendAndTrace`、`traceExecution` 及内部静态类 `TracedResponse<T>`）、白盒模块自省与点分路径断言（`inspectModule`、`inspectModuleField`、`assertModuleFieldEquals`）、强制落盘冷重载（`flushAndColdReload`）及退出自动清理（`cleanupAll`）。
   - [ClientBaseScenarioTest.java](file:///D:/work-all/game/server/simulationclient/src/main/java/cn/game/simulation/test/ai/ClientBaseScenarioTest.java)：内建持有 `protected WhiteBoxTestKit whiteBox` 实例，暴露常用 protected 委托方法，并在 `run()` 的 `finally` 块中调用 `whiteBox.cleanupAll()` 自动复位开启过的 Trace、虚拟时钟与可控随机源。
   - `simulationclient/src/main/java/cn/game/simulation/test/ai/ClientWhiteBoxTemplateTest.java`（新增）：演示五步黑白盒测试标准闭环的标准示范场景类。
3. **单元测试与测试指南文档同步**：
   - `simulationclient/src/test/java/cn/game/simulation/client/WhiteBoxTestKitTest.java`（新增）：JUnit 5 单元测试，覆盖 `Client` 新增 `0x6f` 方法、`GmClientResult` 扩展、`WhiteBoxTestKit` 与 `TracedResponse` 全部核心逻辑及异常/清理分支。
   - [client-test.md](file:///D:/work-all/game/server/.ai-workspace/context/client-test.md)：新增第 10 节《AI 黑盒 + 白盒一体化测试标准流程（批次 A~D 平台能力）》、API 速查表与完整代码模板。

---

## 二、 核心设计契约条款（`DC-*` / `DR-*` / `TW-*`）

### 1. GM 内核、权限矩阵与调度契约（`DC-01` ~ `DC-04`，批次 A 基线）

- **DC-01 `RunMode` 三级安全基线与生产硬拒绝（依据：`BR-01`, `EX-01`, `AC-02`）**：
  - 定义枚举 `GmSecurityTier`：`DEV_TEST_ONLY`、`OPS_SAFE`、`OPS_REPAIR`。
  - 启动及热重扫注册时，`GmDispatcher` 始终记录全量元数据，但对外生成 `GmSchemaCatalog` 与可执行集合按 `ServerContext.getInstance().getRunMode()` 严格裁剪：
    - 若 `runMode.isProduction() == true`：Schema 目录排除所有 `DEV_TEST_ONLY` 动作；执行入口无论经由文本、`0x6f`、`0x77`、HTTP 还是内部直调，只要目标动作 `tier == DEV_TEST_ONLY` 一律立即返回失败并抛出/封装 `ErrorMsgEnum.production_gm_not_allow`（错误码 `24`）；`TestHandler` 保持仅注册 `6f000042`/`6f000028`，不注册 `6f000001` 及新增 `6f000100`~`6f000108` 非生产协议；`GmBaseHandler` 对 `0x77` 严格校验 `player.getData().getIsGm()`。
    - 若 `runMode.isProduction() == false`（`DEV`/`TEST`/`CHECK`/`PRESSURE`）：跳过 `isGm` 账号拦截与 IP 限制，开放全部分级动作与全部 `0x6f` 结构化协议；预留静态/配置开关读取辅助 `GmSecurityPolicy.isRequireAuth()`（读取 `gm.http.requireAuth`，非生产默认 `false`，供批次 B Web 控制台复用）。

- **DC-02 注解驱动自描述与 `-parameters` 反射契约（依据：`BR-02`, `AC-02`）**：
  - 定义 `@GmGroup(name, description)`、`@GmAction(name, group, description, tier, sideEffects, idempotent, example, aliases)`、`@GmParam(name, description, type, required, defaultValue, ref, options, example)`。
  - 根目录 `pom.xml` 配置 `<maven-compiler-plugin>` `<parameters>true</parameters>`。解析 `@GmAction` 方法参数时：先跳过首位上下文参数（`Player` 或 `GmExecContext`），其余参数按 `@GmParam(name)` → `Parameter#isNamePresent() ? Parameter#getName() : 抛出启动期 IllegalStateException` 确定唯一参数名；禁止出现 `arg0`/`arg1` 退化名。
  - 自动推断类型支持 `int`/`Integer`、`long`/`Long`、`double`/`Double`、`boolean`/`Boolean`、`String`、`Enum`（自动展开枚举常量进 `options`）及 `Map`/`JsonNode`/`List`（映射为 `json`）。
  - 注册阶段禁止重名动作或别名冲突，发现冲突在 `@PostConstruct` 启动阶段快速失败（`IllegalStateException`）。

- **DC-03 双模输入解析、带引号分词与结构化 `GmResult`（依据：`BR-02`, `EX-02`, `AC-02`）**：
  - 实现无状态工具 `GmCommandTokenizer#tokenize(String rawCmd)`：支持双引号 `"` 与单引号 `'` 包裹含空格参数（如 `time set "2026-05-01 04:59:55"`），支持 `\"`/`\'`/`\\` 转义；遇到未闭合引号抛出参数错误（`ErrorMsgEnum.gm_cmd_param`）而非静默截断。
  - 结构化执行支持两种参数形态：1）命名参数 JSON（按参数名匹配并强类型转换，校验 `required` 与默认值）；2）快捷文本位置参数（按声明顺序绑定并转换）。
  - 统一返回体 `GmResult`（`schemaVersion = "1.0"`）字段固定为：`schemaVersion`、`ok`、`errorCode`、`summary`、`warnings`（非 null 空集合默认）、`data`（结构化对象或 `null`）、`traceId`、`elapsedMs`（基于 `System.nanoTime()` 换算毫秒，不调用 `System.currentTimeMillis()`）、`dryRun`（默认 `false`）、`diff`（默认 `null`）。
  - 任何参数校验失败、玩家不存在/不在线或目标异常均隔离捕获、按 `coding-style` 至少 `warn`/`error` 记录异常对象与堆栈，并返回明确 `GmResult.fail(errorCode, summary)`，绝不弄断虚拟线程队列或 Netty/Vert.x 事件循环。

- **DC-04 玩家队列串行化与 `0x77` 收敛委派（依据：`BR-01`, `BR-02`, `AC-02`）**：
  - 涉及特定玩家（`playerId > 0` 或动作方法签名为 `Player` 上下文）且当前未处于该玩家虚拟线程时，`GmDispatcher` 统一通过 `ServerContext.getInstance().getProcessor().process(playerId, callable)` 与 `PlayerWriteGuard` 作用域投递执行（只读动作 `gm.inspect` 仍进同一玩家邮箱读取保证内存可见性，但不执行写状态持久化修改）。
  - 目标玩家不在线且需在线玩家对象时，直接返回 `GmResult` 错误码 `ErrorMsgEnum.player_not_online.ID`（不强行离线改库；离线修复留待批次 C `OPS_REPAIR`）。
  - 清理 `TestHandler` 中 `Executors.newFixedThreadPool(1280)` 及 `test()` 中对它的无效依赖；清理 `MiscGm` 中的 `D:\test\` 本地文件阻塞调试代码；`GmHandler`（`0x77`）保留既有消息 ID，重叠指令 `tdLv` 等经同一 `GmDispatcher` / `GmSecurityTier` 校验路径调度，不新增 `0x77` 协议。

### 2. 配置查询、协议目录与白盒自省契约（`DC-05` ~ `DC-07`，批次 A 基线）

- **DC-05 通用配置表查询 `config.*` 与三形态自适应契约（依据：`BR-03`, `EX-03`, `AC-03`）[AUDIT-EXEMPT: BR-03 明确要求通过受控 GM 与 0x6f 协议按分页与过滤查询全量配置表，仅用于测试观测与未来测试 AI 驱动构包，禁止暴露给正式业务客户端]** ：
  - `ConfigQueryService` 从 `WatchServiceManager.getInstance().getResources()` 获取全部已注册配置管理器，统一提取表名（优先 `ResourceListener#name()`），提供 3 个内建动作（安全等级 `OPS_SAFE`，生产下仅受控放行、`0x6f` 渠道生产禁调）：`config.tables`、`config.list(table, page, pageSize, filterJson)`（最大上限 `200`）、`config.get(table, id, key)`。
  - **统一序列化**：使用非贪婪字段级 Jackson 配置输出 `schemaVersion`、`table`、`kind`、`total`、`page`、`pageSize`、`rows`。

- **DC-06 协议目录与错误码自描述 `proto.catalog`（依据：`BR-04`, `AC-03`）[AUDIT-EXEMPT: BR-04 明确要求服务端导出自身协议元信息与 ErrorMsgEnum 字典供测试平台/未来测试 AI 自发现，不涉及正式线上玩家业务数据]** ：
  - `ProtoCatalogService`（`OPS_SAFE`）结合 `PbProtocol.idNameMap`、`PbProtocol.parsersMap`、`DispatcherImpl#getModuleHandlers()`、`BaseHandler#getRegisteredCmds()` 与 `ErrorMsgEnum.values()` 生成全服目录（携带 `schemaVersion = "1.0"`），递归深度上限 `8`，并导出全量 `errorCodes`。

- **DC-07 `BasePlayerModule.inspectState()` 与 `gm.inspect` 只读白盒契约（依据：`BR-05`, `EX-04`, `AC-04`）**：
  - 在 `BasePlayerModule` 新增 `public Object inspectState()`（默认通过字段级 `JsonUtil` 安全转树 `Map`/`JsonNode`，绝不调用模块业务 getter，显式跳过 `transient` 与 `Player` 引用防止循环引用）。
  - 含 `@JsonIgnore` 核心业务集合或独立分表的模块（`MailModule`、`FriendModule`、`BattleModule`、`InviteModule`、`AbstractItemNoStackModule`、`AttrModule`）覆写 `inspectState()`，只读返回内存状态 Map 副本，禁止触发数据库写入或懒初始化。

### 3. `0x6f` 协议设计、字段核对表与兼容审查（`DC-08` ~ `DC-09`，批次 A 基线）

- **DC-08 `TestMsg.proto` 新增结构化 `0x6f` 协议与 Trace 关联字段预留（依据：`BR-06`, `AC-01`, `AC-05`）**：
  - 5 对消息：`TestGmSchemaRequest_6f000100`/`6f000101`、`TestGmExecRequest_6f000102`/`6f000103`、`TestConfigQueryRequest_6f000104`/`6f000105`、`TestProtoCatalogRequest_6f000106`/`6f000107`、`TestInspectPlayerRequest_6f000108`/`6f000109`。
  - `TestGmExecResponse_6f000103` 的 `timestamp_ms` 必须使用 `DateUtil.currentTimeMillis()`，禁止 `System.currentTimeMillis()`。

#### 协议字段设计核对表（依据 `proto-rules.md` §7.2，覆盖全部新增字段）

| 字段 / 编号 | 来源与权威方 | 静态或动态 | 类型 / 单位 / 缺省含义 | 接收方与权限 | 兼容 / 发布顺序 | 验证断言 |
|---|---|---|---|---|---|---|
| `6f000100.group_filter` (#1) | 测试调用端指定过滤分组 | 动态查询参数 | `string`，空串表示返回当前 `RunMode` 全部分组 | 仅非生产 GameServer (`TestHandler`) | 新增消息无历史兼容性冲突 | 传入指定分组仅返回该分组动作 |
| `6f000101.schema_version` (#1) | 服务端 `GmSchemaCatalog` 生成 | 静态契约版本号 | `string`，非空如 `"1.0"` | 非生产测试端 | 首次发布 `"1.0"` | 非空且与文档一致 |
| `6f000101.schema_json` (#2) | `GmDispatcher` 注解扫描（含 `-parameters`） | 动态按环境裁剪 | `string`（JSON 字符串，非裸 `map<K,V>`） | 非生产测试端 | 新增消息独立收发 | JSON 可反序列化且无 `DEV_TEST_ONLY` 泄露 |
| `6f000102.action` (#1) | 测试调用端指定动作名或别名 | 动态指令 | `string`，必填动作标识符 | 非生产 GameServer | 新增消息独立收发 | 空串返回 `gm_cmd_not_exist` |
| `6f000102.params_json` (#2) | 测试调用端传入命名参数 | 动态入参 | `string`（JSON Object 字符串），空按 `{}` 处理 | 非生产 GameServer | 新增消息独立收发 | 类型错/缺参返回 `gm_cmd_param` |
| `6f000102.target_player_id` (#3) | 测试调用端可选指定目标玩家 | 动态目标标识 | `int64`，`0` 表示默认使用当前会话 `playerId` | 非生产 GameServer | 新增消息独立收发 | 指定离线玩家返回明确未在线错误 |
| `6f000102.trace_id` (#4) | 调用端可选透传链路追踪号 | 动态关联标签 | `string`，空时由服务端自动补生成（预留给批次 C Trace） | 非生产测试链路 | 向后预留给批次 C | 响应 `trace_id` 与传入一致或自动生成非空 |
| `6f000103.result_json` (#1) | `GmDispatcher` 执行 `GmResult` 序列化 | 动态执行结果 | `string`（结构化 `GmResult` JSON） | 非生产测试端 | 新增消息独立收发 | `ok/errorCode/summary/data/elapsedMs` 完整 |
| `6f000103.player_id` (#2) | 实际执行目标玩家 ID（服务端权威） | 动态上下文 | `int64`，无玩家上下文为 `0` | 非生产测试端（供 Trace 关联） | 预留供批次 C 使用 | 与实际执行目标一致 |
| `6f000103.msg_id` (#3) | 服务端收到请求的协议号（`0x6f000102`） | 静态/请求上下文 | `int32` | 非生产测试端 | 预留供批次 C 使用 | 等于请求协议号 |
| `6f000103.msg_name` (#4) | `PbProtocol.idNameMap` 映射名称 | 静态契约名 | `string` | 非生产测试端 | 预留供批次 C 使用 | 等于 `TestGmExecRequest_6f000102` |
| `6f000103.seq` (#5) | 客户端请求包头序号 `protocol.getSeq()` | 动态序号 | `int32` | 非生产测试端 | 预留供批次 C 使用 | 与发包 `seq` 相等 |
| `6f000103.timestamp_ms` (#6) | `DateUtil.currentTimeMillis()`（服务端统一时钟） | 动态时间戳（毫秒） | `int64` | 非生产测试端 | 预留供批次 C 使用 | 大于 0 且走 `DateUtil` |
| `6f000103.trace_id` (#7) | 透传 `6f000102.trace_id` 或服务端新生成 | 动态关联号 | `string` | 非生产测试端 | 预留供批次 C 使用 | 非空 |
| `6f000104.op` (#1) | 测试调用端指定配置操作类型 | 动态查询枚举串 | `string`：`"tables"` / `"list"` / `"get"` | 非生产 GameServer | 新增消息独立收发 | 非法 `op` 返回 `request_parameter_error` |
| `6f000104.table` (#2) | 配置表名（对应 `WatchServiceManager` 键） | 动态查询参数 | `string`，`op=list/get` 时必填 | 非生产 GameServer | 新增消息独立收发 | 未知表返回 `config_data_not_found` |
| `6f000104.id` (#3) | 配置行 ID 或分组键 | 动态查询参数 | `int32`，`op=get` 时按整数键查询 | 非生产 GameServer | 新增消息独立收发 | 缺失 ID 返回 `config_data_not_found` |
| `6f000104.page` (#4) | 分页页码（1 基） | 动态查询参数 | `int32`，`<=0` 时默认取 `1` | 非生产 GameServer | 新增消息独立收发 | 分页切片精确 |
| `6f000104.page_size` (#5) | 分页每页条数 | 动态查询参数 | `int32`，`<=0` 默认 `50`，最大受限 `200` | 非生产 GameServer | 新增消息独立收发 | 超上限受控截断或报错 |
| `6f000104.filter_json` (#6) | 字段筛选条件 JSON 或常量 `key` | 动态查询参数 | `string`，空串表示不过滤；`GlobalConst` 按字段名查找 | 非生产 GameServer | 新增消息独立收发 | 未知过滤字段报 `request_parameter_error` |
| `6f000105.schema_version` (#1) | `ConfigQueryService` 导出版本号 | 静态契约版本号 | `string` (`"1.0"`) | 非生产测试端 | 首次发布 `"1.0"` | 非空 |
| `6f000105.result_json` (#2) | `ConfigQueryService` 序列化静态表页/行结果 `[AUDIT-EXEMPT: BR-03 明确允许在测试通道返回配置表数据]` | 服务端静态配置投影 | `string`（含 `rows` 标量/数组结构 JSON） | 非生产测试端（禁止生产暴露） | 仅用于非生产 `0x6f` 测试 | 三种形态表均可正常解析与过滤 |
| `6f000106.module_filter` (#1) | 可选按高 8 位模块号筛选（如 `0x16`） | 动态过滤 | `int32`，`<0` 或 `0` 默认返回全部模块 | 非生产 GameServer | 新增消息独立收发 | 指定模块时仅返回对应模块 |
| `6f000106.include_schemas` (#2) | 是否包含消息字段 JSON Schema | 动态开关 | `bool`，`true` 展开字段结构，`false` 仅清单 | 非生产 GameServer | 新增消息独立收发 | `false` 时不含冗余 schema 节点 |
| `6f000107.schema_version` (#1) | `ProtoCatalogService` 版本号 | 静态契约版本号 | `string` (`"1.0"`) | 非生产测试端 | 首次发布 `"1.0"` | 非空 |
| `6f000107.catalog_json` (#2) | `ProtoCatalogService` 生成目录与错误码 `[AUDIT-EXEMPT: BR-04 明确允许导出协议目录与 ErrorMsgEnum 字典供测试与调试控制台]` | 静态元信息目录 | `string`（含 `modules` 与 `errorCodes`） | 非生产测试端（禁止生产暴露） | 仅用于非生产 `0x6f` 测试 | 覆盖已绑定请求及全量 `ErrorMsgEnum` |
| `6f000108.target_player_id` (#1) | 指定被观测在线玩家 | 动态目标 ID | `int64`，`0` 取当前玩家 | 非生产 GameServer | 新增消息独立收发 | 离线返回 `player_not_online` |
| `6f000108.modules` (#2) | 可选指定观测模块简单类名列表 | 动态筛选列表 | `repeated string`，空则返回全量可观测模块 | 非生产 GameServer | 新增消息独立收发 | 未知模块明确标记或报参数错 |
| `6f000108.scope` (#3) | 观测作用域扩展位 | 动态枚举串 | `string`，空默认 `"player"`（`"global"` 预留未实现） | 非生产 GameServer | 预留扩展点 | 传入 `"global"` 返回清晰未支持提示 |
| `6f000109.schema_version` (#1) | `PlayerInspectService` 契约版本号 | 静态契约版本号 | `string` (`"1.0"`) | 非生产测试端 | 首次发布 `"1.0"` | 非空 |
| `6f000109.result_json` (#2) | `PlayerInspectService` 只读采集玩家内存态 | 动态内存态快照 | `string`（仅只读内存态，绝不落库） | 非生产测试端 | 新增消息独立收发 | 多次调用无副作用，含独立分表集合 |

- **DC-09 `simulationclient` 最小通用辅助契约（依据：`BR-07`, `AC-05`）**：
  - 在 `Client.java` 新增公共阻塞辅助方法：`public GmClientResult gm(String action, String jsonArgs)`（及便捷重载），底层发送 `TestGmExecRequest_6f000102` 并阻塞等待 `TestGmExecResponse_6f000103`。

---

### 4. 批次 B：跨平台虚拟时钟与跨周期结算设计契约（`DC-10` ~ `DC-11`）

- **DC-10 `DateUtil` / `WeekSequenceUtils` / `MonthSequenceUtils` / `GuildManager` 虚拟时钟底座收敛（依据：`BR-08`, `AC-06`）**：
  1. 在 [DateUtil.java](file:///D:/work-all/game/server/util/src/main/java/cn/game/util/DateUtil.java) 中定义线程安全偏移量字段：`private static final AtomicLong TIME_OFFSET_MILLIS = new AtomicLong(0L);`，并提供标准虚拟时间方法：
     - `public static long currentTimeMillis()`：返回 `System.currentTimeMillis() + TIME_OFFSET_MILLIS.get()`；
     - `public static int currentTimeSeconds()`：返回 `(int) (currentTimeMillis() / 1000L)`；
     - `public static LocalDateTime nowDateTime()`：返回 `LocalDateTime.ofInstant(Instant.ofEpochMilli(currentTimeMillis()), ZoneId.systemDefault())`；
     - `public static LocalDateTime nowDateTime(ZoneId zoneId)`：返回基于 `currentTimeMillis()` 与指定 `zoneId`（空时取 `ZoneId.systemDefault()`）的 `LocalDateTime`；
     - `public static LocalDate nowDate()`：返回 `nowDateTime().toLocalDate()`；
     - `public static LocalTime nowTime()`：返回 `nowDateTime().toLocalTime()`；
     - `public static Date nowDateObj()`：返回 `new Date(currentTimeMillis())`；
     - 偏移量操作 API：`getTimeOffsetMillis()`、`setTimeOffsetMillis(long offsetMillis)`、`addTimeOffsetMillis(long deltaMillis)`、`resetTimeOffset()`。
  2. **全量收敛 `DateUtil` 内部 16 处直调系统时间的方法**：
     - `getStringDate()`（L124）：`LocalDateTime.now()` → `nowDateTime()`
     - `nextDayStartTime(int days)`（L143）：`System.currentTimeMillis()` → `currentTimeMillis()`
     - `nextDayStartTimeSecond(int days)`（L153）：`System.currentTimeMillis()` → `currentTimeMillis()`
     - `getDayTimeBySet(int, int, int)`（L189）：`LocalDate.now()` → `nowDate()`
     - `getDayCustom()`（L223）：`LocalDateTime.now()` → `nowDateTime()`（严格保留 5 点 `DAY_BOUNDARY_HOUR` 业务日规则，不与自然日 `getDay()` 混用）
     - `getDay()`（L231）：`LocalDate.now()` → `nowDate()`（严格保留 0 点自然日规则）
     - `addWeekBeginTimer(int)`（L275）：`LocalDateTime.now()` → `nowDateTime()`
     - `nowDateStr()`（L291）：`LocalDate.now()` → `nowDate()`
     - `between(Date, Date)`（L305）：`new Date()` → `nowDateObj()`
     - `nowTimeStr()`（L322）：`LocalTime.now()` → `nowTime()`
     - `diffDays(long)`（L331）：`LocalDate.now()` → `nowDate()`
     - `diff(long, ChronoUnit)`（L377）：`LocalDateTime.now()` → `nowDateTime()`
     - `getDayHourTimestamp(int)`（L407）：`LocalDateTime.now()` → `nowDateTime()`
     - `diffDays(String)`（L434）：`LocalDate.now()` → `nowDate()`
     - `currentTimeSeconds()`（L440）：`System.currentTimeMillis()` → `currentTimeMillis()`
     - `currentTimeMillis()`（L445）：`System.currentTimeMillis() + TIME_OFFSET_MILLIS.get()`
  3. **收敛周/月序号工具与跨服公会跨天检测**：
     - [WeekSequenceUtils.java](file:///D:/work-all/game/server/util/src/main/java/cn/game/util/WeekSequenceUtils.java)：`getCurrentWeekIndex()`、`isSameWeekWithNow()`、`isCrossWeekWithNow()`、`diffWeeksWithNow()` 全部将 `LocalDate.now()` 替换为 `DateUtil.nowDate()`；
     - [MonthSequenceUtils.java](file:///D:/work-all/game/server/util/src/main/java/cn/game/util/MonthSequenceUtils.java)：`getCurrentMonthIndex()`、`isSameMonthWithNow()`、`isCrossMonthWithNow()`、`diffMonthsWithNow()` 全部将 `LocalDate.now()` 替换为 `DateUtil.nowDate()`；
     - [GuildManager.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/cross/guild/GuildManager.java)：将 `init()`、`timeCrossCheck()`、`saveAllGuildData()` 中的 `System.currentTimeMillis()` 替换为 `DateUtil.currentTimeMillis()`；
     - [PlayerHelper.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java)：在 `refreshDay(Player)` 中，若检测到 `player.getData().getRefreshDay() > nowDay`，先输出 `log.warn("检测到玩家跨天刷新日超前于当前虚拟时钟 playerId={}, playerRefreshDay={}, currentDay={}", player.getData().getPlayerId(), player.getData().getRefreshDay(), nowDay)`。

- **DC-11 `VirtualClockService` 持久化、倒退门禁与一站式跨周期结算（依据：`BR-08`, `BR-09`, `EX-05`, `EX-06`, `AC-06`, `AC-07`）**：
  1. **服务职责与生产硬阻断**：
     - 新增 `cn.game.games.net.game.gm.VirtualClockService`（单例 + Spring `@Component` 可选注入）。
     - 任何修改时钟偏移的方法（`applyOffset`、`setTargetTime`、`resetOffset`、`executeLegacyCommand`）入口第一步检查 `GmSecurityPolicy.currentRunMode().isProduction()`：若为生产模式，强制确保 `DateUtil.resetTimeOffset()` 并立即抛出 `new LogicException(ErrorMsgEnum.production_gm_not_allow.ID)`（`EX-05`）。
  2. **非生产本地文件持久化与启动恢复**：
     - 状态文件路径由系统属性 `gm.clock.stateFile`（或环境变量 `GM_CLOCK_STATE_FILE`）指定，默认相对路径为 `logs/virtual-clock.properties`（同时支持测试注入自定义 `Path`）。
     - 持久化格式为标准 `java.util.Properties`（UTF-8）：记录 `offsetMillis`、`updatedAtPhysicalMs`、`virtualTimeText`。
     - `initOnStartup()`：在 `GameServer.start()` 的 `ServerContext.getInstance().init()` 之后调用；若 `GmSecurityPolicy.currentRunMode().isProduction()` 为 `true`，直接清零偏移且不读取文件；若为非生产模式且状态文件存在，读取 `offsetMillis` 并设置 `DateUtil.setTimeOffsetMillis(offsetMillis)`，当 `offsetMillis != 0` 时输出 `WARN` 启动日志（提醒当前节点运行在非零虚拟时间偏移下）。若文件读取/解析失败，记录 `log.warn`（携带异常对象）并退化为 `0L` 内存模式，绝不阻塞启动（`EX-06`）。
  3. **倒退拦截门禁（`allowBackward`）与风险告警**：
     - 每次调整前记录 `beforeVirtualMs = DateUtil.currentTimeMillis()`，计算目标虚拟时间戳 `afterVirtualMs`。
     - 若 `afterVirtualMs < beforeVirtualMs`（向后回退，含负偏移、`set` 到早于当前虚拟时间、或在 `offsetMillis > 0` 时执行 `reset` / `restore`）：
       - 当 `allowBackward == false`（默认）时：不修改 `DateUtil`，直接抛出 `new LogicException(ErrorMsgEnum.gm_cmd_param.ID, "目标虚拟时间早于当前虚拟时间，默认禁止时间倒退；如确需回退请显式设置 allowBackward=true")`；
       - 当 `allowBackward == true` 时：执行偏移修改与持久化，并向 `GmExecContext`（及返回的数据载荷 `warnings`）添加告警：`"虚拟时钟已向后回退，已触发过的跨天/跨周/跨月状态及一次性活动不会自动回滚"`。
  4. **跨平台偏移解析与一站式跨周期结算**：
     - 支持偏移表达式（如 `"+1d"`、`"+2h30m"`、`"-30m"`、`"+1w"`、`"3600s"` 或毫秒整数，大小写不敏感）与标准日期时间格式（`"yyyy-MM-dd HH:mm:ss"`），纯 Java 计算毫秒差，零操作系统命令调用。
     - 当 `afterVirtualMs > beforeVirtualMs` 时，对比调整前后的自然日 `DateUtil.getDay()`、5点业务日 `DateUtil.getDayCustom()`、周序号 `DateUtil.getWeek()`、月序号 `DateUtil.getMonth()`：
       - 若跨越自然日或 5点业务日（`crossedDay == true`）：遍历 `PlayerManager.getInstance().getAllPlayer().values()`，在每位在线玩家的虚拟线程写作用域（`Processor` / `PlayerWriteGuard`）内先设置 `p.getData().setOfflineTime(afterVirtualMs)`，再调用 `PlayerHelper.refresh(p)`；若 `!kickClients` 且客户端连接在线，向该客户端发送 `PlayerResetPush_01100016.getDefaultInstance()`；
       - 向每位在线玩家触发 `p.fireAndHandleEvent(EventTypeEnum.SystemTimeChange)`，并向全局广播 `ServerContext.getInstance().fireEvent(ServerEventTypeEnum.SystemTimeChange)`；
       - 若跨周（`afterWeek > beforeWeek`）：触发 `ServerContext.getInstance().fireEvent(ServerEventTypeEnum.NewWeek)` 与在线玩家 `EventTypeEnum.NewWeek`；
       - 若跨月（`afterMonth > beforeMonth`）：触发 `ServerContext.getInstance().fireEvent(ServerEventTypeEnum.NewMonth)` 与在线玩家 `EventTypeEnum.NewMonth`；
       - 若跨日（`afterDay > beforeDay`）：触发 `ServerContext.getInstance().fireEvent(ServerEventTypeEnum.NewDay)` 与在线玩家 `EventTypeEnum.NewDay`；
       - 若 `kickClients == true`：调用 `GameClientManager.getInstance().logoutAll(LogoutType.TimeChange)`。
  5. **`PlayerGm` 虚拟时钟动作集定义（`group = "player"`, `security = GmSecurityTier.DEV_TEST_ONLY`, `scope = GmScope.GLOBAL`）**：
     - `time.status`（别名 `timestatus`，`idempotent = true`）：返回包含 `physicalTime`、`virtualTime`、`offsetMillis`、`offsetText`、`day`、`customDay`、`week`、`month`、`stateFile`、`scheduledTasksNotice` 的状态 Map；
     - `time.offset`（别名 `timeoffset`）：参数 `offset`（必填 String）、`allowBackward`（可选 boolean，默认 `false`）、`kickClients`（可选 boolean，默认 `false`）；
     - `time.set`（别名 `timeset`）：参数 `targetTime`（必填 String）、`allowBackward`（可选 boolean，默认 `false`）、`kickClients`（可选 boolean，默认 `false`）；
     - `time.reset`（别名 `timereset`）：参数 `allowBackward`（可选 boolean，默认 `false`）、`kickClients`（可选 boolean，默认 `false`）；
     - `time`（兼容既有命令）：参数 `opOrOffset`（必填 String）、`value`（可选 String，默认 `""`）、`allowBackward`（可选 boolean，默认 `false`）、`kickClients`（可选 boolean，默认 `false`），内部委托 `VirtualClockService#executeLegacyCommand`。

---

### 5. 批次 B：`GameServer` 内建纯前端 JSON 驱动 Web 控制台设计契约（`DC-12`）

- **DC-12 `GmWebConsoleServer` 架构、端口隔离与生产安全收敛（依据：`BR-10`, `BR-11`, `EX-07`, `EX-08`, `AC-08`~`AC-10`）**：
  1. **配置与端口/网络保护（扩展 `GmSecurityPolicy`）**：
     - `gm.http.enabled`（`GM_HTTP_ENABLED`）：非生产默认 `true`，生产默认 `false`；
     - `gm.http.port`（`GM_HTTP_PORT`）：默认 `18080`。**端口冲突硬保护（`EX-07`）**：若配置值等于 `17011`（`RuntimeIdentity.PORT`）或不在合法范围（`< 0` 或 `> 65535`，允许测试传入 `0` 由 OS 分配随机端口），`GmSecurityPolicy.resolveHttpPort()` 拒绝 `17011` 并抛出 `IllegalArgumentException`（或在启动时记录 `WARN` 回退至 `18080`），绝不抢占 `17011` 或覆盖 `/runtime-identity`；
     - `gm.http.host`（`GM_HTTP_HOST`）：非生产默认 `"0.0.0.0"`；**生产模式网络收口（`BR-11.2`, `EX-08`）**：当 `runMode.isProduction() == true` 时，`GmSecurityPolicy.resolveHttpHost(runMode)` 仅允许绑定回环地址 `"127.0.0.1"` / `"localhost"`（若未配置或配置为 `"0.0.0.0"` 及非回环地址，强制降级为 `"127.0.0.1"` 并输出 `log.warn`）；
     - `gm.http.requireAuth`（`GM_HTTP_REQUIRE_AUTH`）：非生产默认 `false`，**在 `RunMode.PRODUCTION` 下恒为 `true`**；
     - `gm.http.opsToken` / `gm.http.token`（`GM_HTTP_OPS_TOKEN` / `GM_HTTP_TOKEN`）：当要求鉴权时，请求必须携带 `X-GM-Token` 或 `Authorization: Bearer <token>`，使用 `MessageDigest.isEqual` 常量时间比对；未配置服务端 Token 或比对失败时一律返回 HTTP `401` 与 `GmResult.fail(ErrorMsgEnum.gm_not, "GM HTTP 鉴权未通过")`。
  2. **HTTP 路由与 `0x6f` 同源复用契约（基于 `io.vertx.ext.web.Router`）**：
     - `GET /gm-console/api/bootstrap`：
       - 返回 `GmResult.success("ok", map)`，内含：`serverId`、`runMode`、`production`、`requireAuth`、`virtualClock`（`VirtualClockService#getStatusMap()`）、`schema`（`GmDispatcher#getSchemaCatalog(runMode)`，在 `PRODUCTION` 下已物理剔除全部 `DEV_TEST_ONLY` 动作）、`panels`（非生产返回可用自定义面板元数据列表，`PRODUCTION` 下恒为空列表 `[]`）。
     - `POST /gm-console/api/execute`：
       - 接收 JSON 请求体：`{"action": "...", "cmd": "...", "playerId": 0, "args": {...}, "traceId": "...", "dryRun": false}`；
       - 通过 `vertx.executeBlocking` 在非 EventLoop 线程调用 `GmDispatcher`：
         - 当 `action` 非空时调用 `GmDispatcher.dispatchAction(action, playerId, args, traceId, dryRun)`；
         - 当 `action` 为空且 `cmd` 非空时调用 `GmDispatcher.dispatchHttpText(playerId, cmd, traceId, dryRun)`（内部复用 `GmCommandTokenizer` 与 `executeResolvedAction`，source 标记为 `"http"`，遵循 `GmSecurityPolicy.isActionAllowed(runMode, tier)` 与玩家虚拟线程调度）；
         - 统一返回标准 `GmResult` JSON（HTTP `200`，业务错误通过 `GmResult.ok=false` 与 `errorCode` 表达；若请求体非合法 JSON 则返回 HTTP `400` + `GmResult.fail(ErrorMsgEnum.request_parameter_error, ...)`）。
     - `GET /gm-console/api/panels` 与 `GET /gm-console/panels/:panelFile`：
       - 由 `GmConsolePanelLoader` 处理：在 `RunMode.PRODUCTION` 下，`/gm-console/api/panels` 返回空列表，`/gm-console/panels/:panelFile` 返回 HTTP `403` + `GmResult.fail(ErrorMsgEnum.production_gm_not_allow, ...)`；
       - 在非生产模式下，实时扫描面板目录（系统属性 `gm.http.panelsDir`，默认 `gm-console/panels`）中的 `*.html`；对 `:panelFile` 严格校验正则 `^[a-zA-Z0-9_-]+\.html$` 且 `resolvedPath.normalize().startsWith(rootDir.normalize())`，阻断 `..` 路径穿越（非法文件名返回 HTTP `400` + `GmResult.fail(ErrorMsgEnum.request_parameter_error, ...)`），每次请求实时读盘并设置 `Cache-Control: no-store`。
     - `GET /gm-console`、`/gm-console/`、`/gm-console/assets/:assetFile`：
       - 提供内置单页控制台 HTML/JS/CSS（包含 Schema 自动表单、命令行执行器、虚拟时钟控制条、`gm.inspect` 玩家观测器、`config.*` 配置浏览器、`proto.catalog` 协议字典查阅器、以及 `Custom Panels` 热重载容器与 `window.GmConsole` SDK）。

#### 批次 B HTTP JSON API 与虚拟时钟动作字段核对表

| 接口 / 动作 | 字段名 | 来源与权威方 | 类型 / 缺省含义 | 接收方与权限 | 验证断言 |
|---|---|---|---|---|---|
| `GET /gm-console/api/bootstrap` | `data.serverId` / `data.runMode` / `data.production` | `ServerContext` / `GmSecurityPolicy` | `string` / `string` / `boolean` | Web 控制台前端（受 `requireAuth` 保护） | `PRODUCTION` 下 `production=true` |
| `GET /gm-console/api/bootstrap` | `data.virtualClock` | `VirtualClockService#getStatusMap` | `object`（含 `physicalTime`、`virtualTime`、`offsetMillis`、`day`、`week`、`month`） | Web 控制台前端 | 偏移变化后实时反映最新虚拟时间 |
| `GET /gm-console/api/bootstrap` | `data.schema` | `GmDispatcher#getSchemaCatalog` | `GmSchemaCatalog` JSON | Web 控制台前端 | `PRODUCTION` 下不含任何 `DEV_TEST_ONLY` 动作 |
| `GET /gm-console/api/bootstrap` | `data.panels` | `GmConsolePanelLoader#listPanels` | `list<object>` | Web 控制台前端 | 非生产返回磁盘热重载面板列表，生产返回 `[]` |
| `POST /gm-console/api/execute` | `action` / `cmd` / `playerId` / `args` | Web 控制台或测试客户端传入 | `string` / `string` / `long(0)` / `object({})` | `GmDispatcher` | 返回标准 `GmResult` JSON，与 `0x6f` 同源一致 |
| `player.time.offset` | `offset` / `allowBackward` / `kickClients` | 调用端传入，`VirtualClockService` 权威校验 | `string`（必填） / `boolean(false)` / `boolean(false)` | 仅非生产（`DEV_TEST_ONLY`） | 负偏移且 `allowBackward=false` 报 `gm_cmd_param`；`true` 时成功且带 `warnings` |
| `player.time.set` | `targetTime` / `allowBackward` / `kickClients` | 调用端传入，`VirtualClockService` 权威校验 | `string("yyyy-MM-dd HH:mm:ss")` / `boolean(false)` / `boolean(false)` | 仅非生产（`DEV_TEST_ONLY`） | 跨天/周/月时触发玩家与全局事件且默认不踢客户端 |
| `player.time.reset` | `allowBackward` / `kickClients` | 调用端传入，`VirtualClockService` 权威校验 | `boolean(false)` / `boolean(false)` | 仅非生产（`DEV_TEST_ONLY`） | 正偏移归零在 `allowBackward=false` 时拦截，`true` 时归零并告警 |

---

### 6. 批次 C：非生产 `Trace`、模块重置、玩家快照冷重载、可控随机与生产 `OPS_REPAIR` 设计契约（`DC-13` ~ `DC-18`）

- **DC-13 非生产请求 `Trace` 录制器与钩子契约（依据：`BR-12`, `EX-09`, `AC-11`）**：
  1. **服务结构与有界环形缓冲**：
     - 新增 `cn.game.games.net.game.gm.RequestTraceService`（单例），内部维护 `volatile boolean enabled`、`volatile long filterPlayerId`（`0` 表示录制全部玩家，非 `0` 仅录制指定玩家，同时兼容 `Set<Long> watchedPlayerIds`）、`AtomicInteger maxRecords`（默认 `500`，范围 `[10, 2000]`）、`AtomicLong totalRecorded` 与 `ConcurrentLinkedDeque<TraceRecord> buffer`（超出 `maxRecords` 时自动弹出最旧记录，防止长时压测 OOM）。
     - 在 `RunMode.PRODUCTION` 下，`isRecording(long playerId)` 恒返回 `false`，且 `gm.trace.start`/`stop`/`status`/`query`/`clear` 全部标记为 `GmSecurityTier.DEV_TEST_ONLY`（生产调用硬阻断返回 `ErrorMsgEnum.production_gm_not_allow`）。
  2. **请求环绕钩子、资源变动流水与 Log4j2 `ERROR` / 异常采集**：
     - 在 [GameBaseHandler.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/core/GameBaseHandler.java) 的玩家协议执行入口与 [GmDispatcher.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/GmDispatcher.java) 的动作执行入口：当 `RequestTraceService.getInstance().isRecording(playerId)` 为 `true` 时，初始化 `ThreadLocal<TraceBuilder>`，记录 `traceId`、`playerId`、`msgId`、`msgName`（或 `gmAction`）、`seq`、`startTimeMs`（取 `DateUtil.currentTimeMillis()`）及起始 `System.nanoTime()`；
     - 在 [PlayerHelper.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java) 的 5 参数底层方法 `addResources(Player, int, int, OpType, boolean)` 与 5 参数底层方法 `delResources(Player, int, long, OpType, boolean)`（L491，确保单次扣除与批量扣除 `delResources(..., false)` 均无遗漏）中：当存在活跃 `TraceBuilder` 时，追加一条 `ResourceEvent(id, count, isAdd, opType.name(), timestampMs)` 至 `resourceEvents`（同时提供 `resourceDeltas` 别名字段访问）；
     - **Log4j2 `ERROR` 日志与异常双通道采集**：`RequestTraceService` 在开启录制时向 Log4j2 `LoggerContext` 动态挂载轻量级 `AbstractAppender`（仅当当前线程存在活跃 `TraceBuilder` 且日志级别为 `Level.ERROR` / `FATAL` 时触发），将请求期间输出的 `ERROR` 日志事件（含 `loggerName`、`message`、`exceptionClass`、`timestampMs`）追加至当前 `TraceBuilder` 的 `errorEvents`；同时在 `GameBaseHandler` / `GmDispatcher` 捕获业务异常（`LogicException` 或未预期 `Throwable`）或返回非 0 `errorCode` 时，同步记录至 `errorEvents`（同时提供 `errors` 别名字段访问）；
     - 请求结束时计算 `elapsedMs`，将 `TraceRecord`（字段：`traceId`、`playerId`、`msgId`、`msgName`、`seq`、`startTimeMs`、`elapsedMs`、`errorCode`、`resourceEvents`、`errorEvents`）写入环形缓冲区 `buffer` 并递增 `totalRecorded`，最后在 `finally` 中清理 `ThreadLocal`。
  3. **`gm.trace.*` 动作集定义（`group = "player"`, `security = GmSecurityTier.DEV_TEST_ONLY`, `scope = GmScope.GLOBAL`）**：
     - `gm.trace.start`（别名 `trace.start`）：参数 `playerId`（可选 `long`，默认 `0` 表示全部玩家，兼容参数名 `filterPlayerId`）、`maxRecords`（可选 `int`，默认 `500`，上限 `2000`，兼容参数名 `maxEntries`）、`clearExisting`（可选 `boolean`，默认 `false`）；
     - `gm.trace.stop`（别名 `trace.stop`）：停止录制并保留已有缓冲区供查询；
     - `gm.trace.status`（别名 `trace.status`，`idempotent = true`）：返回 `enabled`、`filterPlayerId`、`maxRecords`、`bufferedCount`、`totalRecorded`；
     - `gm.trace.query`（别名 `trace.query`，`idempotent = true`）：参数 `playerId`（可选 `long`，`0` 不过滤）、`msgId`（可选 `int`，`0` 不过滤）、`msgName`（可选 `String`）、`seq`（可选 `int`，`-1` 不过滤）、`traceId`（可选 `String`）、`onlyErrors`（可选 `boolean`，默认 `false`）、`limit`（可选 `int`，默认 `50`，最大 `200`），按时间倒序返回匹配的 `TraceRecord` 列表；
     - `gm.trace.clear`（别名 `trace.clear`）：清空录制缓冲区并返回清理条数。

- **DC-14 `BasePlayerModule.resetForTest()` 默认反射清理、特例覆写与 `gm.resetModule` 动作（依据：`BR-13`, `EX-09`, `EX-10`, `AC-12`）**：
  1. **`BasePlayerModule#resetForTest()` 默认实现**：
     - 必须在目标玩家虚拟线程写作用域（`PlayerWriteGuard`）且非生产环境（`!GmSecurityPolicy.currentRunMode().isProduction()`）下调用；生产环境调用立即抛出 `new LogicException(ErrorMsgEnum.production_gm_not_allow.ID)`。
     - 沿着 `this.getClass()` 向父类遍历直至 `BasePlayerModule.class`（不含 `BasePlayerModule` 自身的 `player`、`eventDispatcher`、`init` 框架字段），对每个声明字段：
       - **跳过框架与瞬态字段**：显式跳过 `static`、`transient`、`field.isSynthetic()`、`org.slf4j.Logger`、`Player`、`PlayerEventDispatcher` 类型字段（防止将模块子类的 `Logger` 或瞬态运行缓存置为 `null` 引发 NPE）；
       - **容器原地清空**：若字段当前值非 null 且为 `Collection<?>`、`Map<?, ?>`、`IntMapWrapper`、`LongMapWrapper`、`FloatMapWrapper`（及 `MapWrapper` 子类）：调用 `.clear()` 原地清空（保留容器实例引用，防止 `final` 容器或业务代码持有的集合引用变 `null`）；
       - **原子类归零**：若字段当前值为 `AtomicInteger` / `AtomicLong` / `AtomicBoolean`：原地 `.set(0)` / `.set(false)`；
       - **非 `final` 标量与普通字段重置**：若字段非 `final`，按类型重置为默认值（`boolean`/`Boolean` -> `false`，数值基本类型与包装类 -> `0`，`String` -> `""` 或 `null`，其余普通业务值对象 -> `null`）；
     - 反射清理完成后，依次调用子类钩子 `protected void afterResetForTest()`（默认空实现）与 `initFromDbAfter()`，最后返回该模块最新的 `inspectState()` 快照摘要。
  2. **特例模块覆写**：
     - `BattleModule`、`ItemModule`、`CurrencyModule` 等含有特殊运行态缓存或默认初始结构的模块覆写 `afterResetForTest()`，确保重置后容器非 null 且内部索引一致。
  3. **`gm.resetModule` 动作定义（`group = "player"`, `security = GmSecurityTier.DEV_TEST_ONLY`, `scope = GmScope.PLAYER`）**：
     - 参数 `modules`（可选 `String`，默认 `"all"`，支持逗号分隔或 JSON 数组模块名如 `"HeroModule,ItemModule"`、去后缀短名如 `"hero,item"`、或 `"all"` / 空串表示重置当前玩家除核心账号身份外的全部已加载模块；同时兼容单模块别名参数 `module`）；当指定了未知模块名时，立即拒绝并返回 `ErrorMsgEnum.request_parameter_error`（`EX-10`）。

- **DC-15 非生产玩家本地快照 `PlayerSnapshotService` 与强制落盘冷重载 `gm.flushAndColdReload`（依据：`BR-14`, `EX-09`, `EX-10`, `AC-13`）**：
  1. **玩家快照管理（`gm.snapshot.*`，`DEV_TEST_ONLY`，`scope = GmScope.PLAYER`）**：
     - `PlayerSnapshotService` 为每位玩家维护最多 `20` 个命名快照槽位（`ConcurrentHashMap<Long, LinkedHashMap<String, PlayerSnapshotEntry>>`，超出 `20` 个时按 LRU 淘汰最旧快照）。
     - `gm.snapshot.save`：参数 `snapshotName`（可选 `String`，默认 `"default"`，兼容别名参数 `label`）。在玩家虚拟线程内采集 `player.getModules()` 的 `CborSnappyUtil.compress(...)` 字节数组与 `PlayerData` 核心标量快照（等级、经验、金币、钻石、VIP、刷新日、离线时间等），生成 `PlayerSnapshotEntry(snapshotName, createdAtVirtualMs, byteSize, compressedModules, scalarSummary)`；
     - `gm.snapshot.restore`：参数 `snapshotName`（可选 `String`，默认 `"default"`，兼容别名参数 `label`）。校验 `snapshotName` 存在（不存在则抛 `LogicException(ErrorMsgEnum.request_parameter_error.ID, "快照不存在: " + snapshotName)`，`EX-10`），在玩家虚拟线程 `PlayerWriteGuard` 内将 `compressedModules` 反序列化还原至 `player.getModules()`，重新关联各模块 `player` 引用并调用 `initFromDbAfter()`，恢复 `PlayerData` 核心标量，返回恢复后的模块摘要；
     - `gm.snapshot.list`：列出当前玩家已保存的快照元数据列表（含 `snapshotName`、`createdAt`、`byteSize`）；
     - `gm.snapshot.delete`：参数 `snapshotName`（可选 `String`，默认 `"default"`，兼容别名 `label`）、`all`（可选 `boolean`，默认 `false`；当 `all=true` 时清空该玩家全部快照槽位）。
  2. **强制落盘与真实冷重载 `gm.flushAndColdReload`（`DEV_TEST_ONLY`，`scope = GmScope.GLOBAL`）**：
     - 参数 `playerId`（可选 `long`，默认 `0` 取当前上下文玩家，兼容别名参数 `targetPlayerId`）。
     - **步骤 1（强制落盘与失败中止，`EX-10`）**：若目标玩家在线，获取 `oldIdentityHash = System.identityHashCode(oldPlayer)`、原 `Account oldAccount = oldPlayer.getAccount()` 与原 `GameClient oldClient = GameClientManager.getInstance().getGameClientByPlayer(playerId)`；调用 `PlayerHelper.saveClientCache(playerId)` 配合 `AsyncUtils.await(...)` 等待 `PlayerSaveCoordinator` 将玩家数据真实提交至 MySQL 与 Redis。**若 `saveClientCache(playerId)` 失败或超时，立即中止并返回失败 `GmResult`，绝不提前驱逐在线 `Player`**；
     - **步骤 2（内存驱逐）**：确认落盘成功后，在玩家虚拟线程内调用 `oldPlayer.cancelAllTimer()` 清理全部定时任务，调用 `PlayerManager.getInstance().deletePlayer(oldPlayer)` 从在线表中移除旧实例；
     - **步骤 3（DB 冷重载与在线状态恢复）**：调用 `AsyncUtils.await(PlayerHelper.loadPlayerFromDb(playerId))` 从数据库重新查询 `PlayerData` 并反序列化构造全新 `Player newPlayer`（`loadPlayerFromDb` 内部自动执行 `PlayerManager.getInstance().initAdd(newPlayer)`）；随后显式恢复在线会话状态：`newPlayer.setOnline(true)`、`newPlayer.setIslogining(false)`、`if (oldAccount != null) newPlayer.setAccount(oldAccount)`，若 `oldClient != null` 则恢复 `oldClient.setPlayerId(playerId)`，确保重载后玩家仍为正常在线态；
     - **步骤 4（验证返回）**：返回 `oldIdentityHash`、`newIdentityHash`、`reloadedFromDb = true` 及重载后的核心状态摘要，断言 `oldIdentityHash != newIdentityHash`。

- **DC-16 `cn.game.util.Rnd` 随机源全量收敛与可控随机 `gm.rng.*`（依据：`BR-15`, `EX-09`, `EX-11`, `AC-14`）**：
  1. **全量收敛 `Rnd.java` 中全部 6 处绕过 `getRandom()` 的实现**：
     - `getOdd(int, int)`（L67-73）：将内部 `Math.random()` 改为 `getRandom().nextDouble()`；
     - `getRandomNumbers(int[], int)`（L421-426）：移除未使用的 `Random random = new Random()` 冗余对象创建；
     - `random(int[], int, int)`（L485-496）：将 `new Random().nextInt(max)` 改为 `nextInt(max)`；
     - `random(List<Integer>, int, int)`（L520-530）：将 `new Random().nextInt(max)` 改为 `nextInt(max)`；
     - `randomSubList(List<E>, int)`（L552-560）：将 `Collections.shuffle(list)` 改为 `Collections.shuffle(list, getRandom())`；
     - `generateRandomNumbers(int, int, int)`（L780-797）：将 `Collections.shuffle(allNumbers)` 改为 `Collections.shuffle(allNumbers, getRandom())`。
  2. **可控随机源设计与整数/浮点双槽位精确映射（零生产开销）**：
     - 在 `Rnd` 中维护 `private static volatile ControlledRandom customRandom = null;`：
       - 默认及生产环境（`NONE` 模式）下 `customRandom == null`，`getRandom()` 执行 `Random r = customRandom; return r != null ? r : ThreadLocalRandom.current();`，仅一次 `volatile` 读，零锁竞争、零对象分配；
       - 当配置为 `SEED` 模式时：`ControlledRandom` 内部持有线程安全同步的 `new java.util.Random(seed)`；
       - 当配置为 `SEQUENCE` 模式时：`ControlledRandom` 维护整数队列 `ConcurrentLinkedQueue<Integer> intQueue`、浮点队列 `ConcurrentLinkedQueue<Double> doubleQueue` 与耗尽回退源 `fallbackRandom`（若指定了 `fallbackSeed` 则为 `new Random(fallbackSeed)`，否则为 `ThreadLocalRandom.current()`）。
       - **精确拦截 `Rnd.get(int, int)` / `Rnd.nextInt(int)` / `Rnd.nextInt(int, int)`**：由于 `Rnd.java` 原有 `get(int min, int max)`（L57）、`nextInt(int n)`（L81）、`nextInt(int min, int max)`（L92）底层原本通过 `getRandom().nextDouble()` 折算整数，为确保预设整数序列 `intValues` 在调用 `Rnd.nextInt(n)` 与 `Rnd.get(min, max)` 时直接生效，当 `customRandom != null && customRandom.hasNextInt()` 时，上述方法直接消费 `intQueue` 整数值（`min + Math.floorMod(val, max - min + 1)` 或 `Math.floorMod(val, n)`）；而 `getRandom().nextDouble()` 优先从 `doubleQueue` 消费 `[0.0, 1.0)` 浮点数（若 `doubleQueue` 为空且 `intQueue` 非空则按 `Math.floorMod(val, 10000) / 10000.0` 映射），队列耗尽后平滑回退至 `fallbackRandom`。
  3. **`gm.rng.*` 动作集定义（`group = "player"`, `security = GmSecurityTier.DEV_TEST_ONLY`, `scope = GmScope.GLOBAL`）**：
     - `gm.rng.seed`（别名 `rng.seed`）：参数 `seed`（必填 `long`）；
     - `gm.rng.sequence`（别名 `rng.sequence`）：参数 `intValues`（可选 `String`，逗号分隔整数序列或 JSON 数组，同时兼容别名参数 `values`）、`doubleValues`（可选 `String`，逗号分隔 `[0.0, 1.0)` 浮点数序列或 JSON 数组）、`fallbackSeed`（可选 `Long`）；若 `intValues`（含 `values`）与 `doubleValues` 同时为空、或格式无法解析为数字、或 `doubleValues` 超出 `[0.0, 1.0)` 范围，立即拒绝并返回 `ErrorMsgEnum.request_parameter_error`（`EX-11`）；
     - `gm.rng.status`（别名 `rng.status`，`idempotent = true`）：返回当前 `mode`（`NONE` / `SEED` / `SEQUENCE`）、`seed`、`remainingIntCount`、`remainingDoubleCount`、`remainingPreview`；
     - `gm.rng.reset`（别名 `rng.reset`）：清除 `customRandom` 恢复默认 `ThreadLocalRandom.current()`。

- **DC-17 生产 `OPS_REPAIR` 具名修数服务、在线/离线并发保护、`dryRun` Diff 与热重扫（依据：`BR-16`, `EX-12`, `AC-15`）**：
  1. **服务与权限边界**：
     - 新增 `cn.game.games.net.game.gm.OpsRepairService`（单例，标注 `@GmGroup(name = "repair", description = "生产受控具名数据修复与热更重扫")`）。
     - 仅注册经过白盒代码审查的**具名修数算子（Named Repair Tasks）**，严禁提供任意反射改字段、任意 SQL/脚本执行或跳过校验的万能刷资源入口。
     - 内置具名修数算子清单（`repairId`，对齐 `BR-16.1`）：
       1. `tdlv`：天道修为等级与关联奖励状态一致性修复；
       2. `questState`（兼容别名 `fixQuestState`）：扫描玩家任务模块（`QuestModule`），修复进度已满但状态未流转至可领奖（`CAN_GIVE`）的卡死任务；
       3. `battleHighest`（兼容别名 `unlockStuckStage`）：主线最高关卡进度校正与 `BattleModule` 异常残留战斗状态清理；
       4. `recalcPower`：重算玩家全部模块属性（`AttrModule#calcAllAttr`）与总战力（`PlayerHelper#initBattleScore`）；
       5. `deductDuplicateItem`：按 `configId` 与 `count` 安全扣回异常多发的道具或货币（下限保护绝不扣成负数，记录 `OpType`）；
       6. `dataFix`：兼容调用 `DataFixManager` 中指定的非废弃具名修数项。
  2. **在线与离线统一修数及并发互斥与清理闭环（`EX-12`）**：
     - **在线分支**：若 `PlayerManager.getInstance().isOnline(playerId)` 为 `true`，通过 `ServerContext.getInstance().getProcessor().process(playerId, callable)` 投递至该玩家虚拟线程，在 `PlayerWriteGuard` 内执行；
     - **离线分支**：若玩家不在线，先通过 `LockUtil.tryLockSync(5, TimeUnit.SECONDS, CacheType.PLAYER_SERVER_ID.key(playerId))` 获取玩家级分布式锁（若本地单测 Redisson 未就绪则自动回退至进程内 `ConcurrentHashMap<Long, ReentrantLock>` 玩家锁；获取锁失败立即中止并返回冲突失败结果，绝不无锁强写离线存档）。持锁后**二次检查** `PlayerManager.getInstance().isOnline(playerId)`：若此时玩家已上线则释放锁并转入在线分支；若确认仍离线，在 `try` 块中调用 `AsyncUtils.await(PlayerHelper.loadPlayerFromDb(playerId))` 加载临时 `Player tempPlayer`，并在 `finally` 块中**无论 `dryRun` 为 `true` 或 `false`、无论执行成功或异常，强制调用 `PlayerHelper.clearPlayer(tempPlayer)` 从 `PlayerManager` 清理该临时实例并删除临时写入的 `CacheType.PLAYER_SERVER_ID.key(playerId)`，最后释放分布式锁**，杜绝临时离线 `Player` 残留内存阻塞后续正常登录。
  3. **`dryRun=true` 零副作用预览与结构化字段级 JSON Diff**：
     - `repair.execute` 参数：`repairId`（必填 `String`，兼容别名 `taskName`）、`playerId`（必填 `long`）、`params`（可选 `String`/JSON，默认 `"{}"`，兼容别名 `paramsJson`）、`reason`（必填 `String`）、`dryRun`（可选 `boolean`，默认 `false`）、`operator`（可选 `String`）；
     - 执行修数前，采集目标模块的 `beforeState = PlayerInspectService.getInstance().inspectPlayer(targetPlayer, affectedModules)`；
     - 当 `dryRun == true` 时：
       - 若玩家在线：基于该玩家当前的 `PlayerData` 与 `CborSnappyUtil.compress(onlinePlayer.getModules())` 在内存构造隔离的沙箱克隆 `Player sandboxPlayer`，仅在 `sandboxPlayer` 上执行修数算子，真实 `onlinePlayer` 零改动、零发包、零落库；
       - 若玩家离线：在从 DB 加载的临时 `tempPlayer` 上执行修数算子，但**跳过 `PlayerHelper.saveClientCache` 与 `saveSimplePlayerToRedis`**，并在 `finally` 中通过 `PlayerHelper.clearPlayer(tempPlayer)` 销毁临时实例，实现 100% 零落盘副作用；
     - 当 `dryRun == false` 时：在目标 `Player` 上执行修数，并调用 `AsyncUtils.await(PlayerHelper.saveClientCache(playerId))` 与 `PlayerHelper.saveSimplePlayerToRedis(targetPlayer)` 完成持久化；
     - 执行后采集 `afterState`，通过 `OpsRepairService#computeStateDiff(beforeState, afterState)` 递归对比生成字段级变更列表（每项含 `path`、`before`、`after`），填入返回 `GmResult` 的顶层 `diff` 字段（且 `dryRun` 字段设为实际布尔值）。
  4. **全量 `OPS_REPAIR` 持久化审计日志与热更新重扫**：
     - 所有 `GmSecurityTier.OPS_REPAIR` 动作执行（含 `repair.execute` 与 `repair.rescan`，无论 `dryRun` 为 `true` 或 `false`）均自动生成结构化 `OpsRepairAuditEntry`（含 `timestamp`、`traceId`、`runMode`、`operator`、`reason`、`actionName`、`repairId`、`playerId`、`online`、`dryRun`、`params`、`ok`、`summary`、`diff`），追加写入本地 JSONL 文件（默认 `logs/ops-repair-audit.jsonl`，支持 `-Dgm.repair.auditFile` 覆盖）与内存最近 `200` 条环形队列；可通过 `repair.auditLog(playerId, limit)`（`OPS_SAFE`）查询。
     - `repair.rescan`（别名 `gm.hotReloadScan`，安全等级 **`GmSecurityTier.OPS_REPAIR`**，`scope = GmScope.GLOBAL`）：调用 `GmDispatcher.getInstance().rescan()` 重新扫描并原子替换动作注册表与 Schema 缓存，支持 `AgentLoader` 热更新字节码后免重启生效新 `@GmAction` 或新修数算子。

- **DC-18 项目上下文文档同步与 Web 控制台细节修复（依据：`BR-16`, `AC-15`）**：
  - 同步更新 [.ai-workspace/context/ai-coding.md](file:///D:/work-all/game/server/.ai-workspace/context/ai-coding.md) 第 12 节《GM 与测试支撑扩展规范》，补充新开发模块/协议/随机/时间/修数时的必遵清单；
  - 在 [GmConsolePanelLoader.java](file:///D:/work-all/game/server/game/src/main/java/cn/game/games/net/game/gm/http/GmConsolePanelLoader.java) 中支持 `gm-console/panels` 与 `../gm-console/panels` 自动回退解析；在 [index.html](file:///D:/work-all/game/server/game/src/main/resources/gm-console/index.html) 中使用 `&quot;` 转义历史命令重放按钮的 `onclick` 属性参数。

#### 批次 C 新增 GM 动作与 `OPS_REPAIR` 字段核对表

| 接口 / 动作 | 字段名 | 来源与权威方 | 类型 / 缺省含义 | 接收方与权限 | 验证断言 |
|---|---|---|---|---|---|
| `gm.trace.start` | `playerId` / `maxRecords` / `clearExisting` | 调用端传入，`RequestTraceService` 校验 | `long(0)` / `int(500)` / `boolean(false)` | 仅非生产（`DEV_TEST_ONLY`） | 生产返回 `production_gm_not_allow`；非生产开启录制 |
| `gm.trace.query` | `playerId` / `msgId` / `msgName` / `seq` / `traceId` / `onlyErrors` / `limit` | 调用端传入，`RequestTraceService` 过滤 | 多维可选过滤参数，`limit` 默认 `50`（上限 `200`） | 仅非生产（`DEV_TEST_ONLY`） | 精确返回含 `resourceEvents` 与 `errorEvents` 的流水记录 |
| `gm.resetModule` | `modules`（兼容 `module`） | 调用端传入，`BasePlayerModule#resetForTest` 执行 | `string("all")`（逗号分隔/JSON 数组模块名或 `"all"`） | 仅非生产（`DEV_TEST_ONLY`，`PLAYER`） | 清空模块容器与标量且保留 `player`/`transient`/`Logger`，未知模块报 `request_parameter_error` |
| `gm.snapshot.save` / `restore` / `delete` | `snapshotName`（兼容 `label`） / `all` | 调用端传入，`PlayerSnapshotService` 校验 | `string("default")` / `boolean(false)` | 仅非生产（`DEV_TEST_ONLY`，`PLAYER`） | 恢复后玩家模块状态精确回滚至保存点；未知快照名报 `request_parameter_error` |
| `gm.flushAndColdReload` | `playerId`（兼容 `targetPlayerId`） | 调用端传入，`PlayerSnapshotService` 执行 | `long(0)`（`0` 取当前玩家） | 仅非生产（`DEV_TEST_ONLY`，`GLOBAL`） | `saveClientCache` 落盘成功后驱逐旧实例并从 DB 重建新 `Player` 实例（恢复 `online=true` 且 `identityHash` 变化） |
| `gm.rng.seed` / `sequence` | `seed` / `intValues` / `doubleValues` / `fallbackSeed` | 调用端传入，`Rnd` 注入 | `long` / `string` / `string` / `Long(null)` | 仅非生产（`DEV_TEST_ONLY`，`GLOBAL`） | 注入后 `Rnd` 全部方法输出确定性结果；空或越界序列报 `request_parameter_error` |
| `repair.list` | `无` | `OpsRepairService` 注册表 | 返回 `list<RepairTaskMeta>` | 全环境受控可用（`OPS_SAFE`，`GLOBAL`） | `PRODUCTION` 下正常返回具名修数任务清单 |
| `repair.execute` | `repairId` / `playerId` / `params` / `reason` / `dryRun` / `operator` | 调用端传入，`OpsRepairService` 权威校验 | `string` / `long` / `string("{}")` / `string` / `boolean(false)` / `string` | 全环境受控可用（`OPS_REPAIR`，`GLOBAL`） | `dryRun=true` 零副作用且返回 `GmResult.diff`；`dryRun=false` 落盘并写审计日志 |
| `repair.auditLog` | `playerId` / `limit` | 调用端传入，`OpsRepairService` 查询 | `long(0)` / `int(50)` | 全环境受控可用（`OPS_SAFE`，`GLOBAL`） | 返回持久化审计记录列表 |
| `repair.rescan` (`gm.hotReloadScan`) | `无` | `GmDispatcher#rescan` | 返回 `actionCount` / `groupCount` / `elapsedMs` | 全环境受控可用（`OPS_REPAIR`，`GLOBAL`） | 重新扫描刷新 Schema 与动作映射表并写入 `OPS_REPAIR` 审计日志 |

### 7. 批次 D：`simulationclient` 黑白盒一体化测试 SDK 与规范更新设计契约（`DC-19` ~ `DC-21`）

- **DC-19 `Client` `0x6f` 结构化查询 API 与 `GmClientResult` 扩展契约（依据：`BR-17`, `EX-13`, `AC-16`）**：
  1. **`Client.java` 新增 4 对 `0x6f` 协议同步调用方法**：
     - `public Map<String, Object> fetchGmSchema(String groupFilter)`：构造 `TestGmSchemaRequest_6f000100`（`groupFilter` 为 `null` 时传 `""`），调用 `sendProtocolAndWait` 获取 `TestGmSchemaResponse_6f000101`，解析 `schemaJson` 为 `Map<String, Object>`；
     - `public Map<String, Object> queryConfigTables()`、`public Map<String, Object> queryConfigList(String table, int page, int pageSize, String filterJson)`、`public Map<String, Object> queryConfigGet(String table, int id, String filterJson)`：构造 `TestConfigQueryRequest_6f000104`（`op` 分别为 `"tables"`、`"list"`、`"get"`），调用 `sendProtocolAndWait` 获取 `TestConfigQueryResponse_6f000105`，解析 `resultJson` 为 `Map<String, Object>`；
     - `public Map<String, Object> fetchProtoCatalog(int moduleFilter, boolean includeSchemas)`：构造 `TestProtoCatalogRequest_6f000106`，调用 `sendProtocolAndWait` 获取 `TestProtoCatalogResponse_6f000107`，解析 `catalogJson` 为 `Map<String, Object>`；
     - `public Map<String, Object> inspectPlayer(long targetPlayerId, List<String> modules)` 与 `public Map<String, Object> inspectPlayer(String... modules)`：构造 `TestInspectPlayerRequest_6f000108`（`targetPlayerId <= 0` 时取 `getPlayerId()`，`scope = "player"`），调用 `sendProtocolAndWait` 获取 `TestInspectPlayerResponse_6f000109`，解析 `resultJson` 为 `Map<String, Object>`；
     - **JSON 解析容错（`EX-13`）**：统一通过私有辅助方法 `parseJsonToMap(String protocolName, String json)` 解析；若响应对象为 `null`、JSON 字符串为空或反序列化失败，抛出 `IllegalStateException("解析 " + protocolName + " 响应JSON失败: raw=" + json, cause)`。
  2. **`GmClientResult.java` 字段与断言辅助扩展**：
     - 新增字段 `private boolean dryRun;` 与 `private Object diff;` 及对应 Getter/Setter（对齐服务端 `GmResult`）；
     - 新增 `public Map<String, Object> getDataAsMap()`：当 `data instanceof Map` 时安全转换返回，否则返回空 `Map`；
     - 新增 `public List<Map<String, Object>> getDiffAsList()`：当 `diff instanceof List` 时安全转换返回，否则返回空 `List`；
     - 新增 `public GmClientResult requireOk()`：当 `isOk() == true` 时返回 `this`；当 `isOk() == false` 时抛出 `IllegalStateException(String.format("GM执行失败: errorCode=%d, errorName=%s, summary=%s, traceId=%s", errorCode, errorName, summary, traceId))`（`EX-13`）。

- **DC-20 `WhiteBoxTestKit` 与 `ClientBaseScenarioTest` 黑白盒一体化原语契约（依据：`BR-18`, `EX-14`, `EX-15`, `AC-17`）**：
  1. **`WhiteBoxTestKit` 状态跟踪与 Arrange 原语**：
     - 持有 `private final Client client;`、`private final Runnable syncDataCallback;`（默认调用 `client` 重连同步），以及脏状态标志 `private boolean traceActive`、`private boolean clockModified`、`private boolean rngModified`；
     - `resetModules(String... modules)`：拼接 `modules`（空数组时传 `"all"`，多个模块用 `","` 连接），调用 `client.gm("gm.resetModule", Map.of("modules", joined)).requireOk()`；
     - `saveSnapshot(String snapshotName)` / `restoreSnapshot(String snapshotName)` / `listSnapshots()` / `deleteSnapshots(String snapshotName, boolean all)`：分别调用 `gm.snapshot.save` / `restore` / `list` / `delete` 并执行 `.requireOk()`（`snapshotName` 空时默认 `"default"`）；
     - `setVirtualTimeOffset(String offset, boolean allowBackward)` / `setVirtualTime(String targetTime, boolean allowBackward)` / `resetVirtualTime(boolean allowBackward)` / `queryVirtualTimeStatus()`：分别调用 `time.offset` / `time.set` / `time.reset` / `time.status` 并执行 `.requireOk()`，修改成功后置 `clockModified = true`（`reset` 成功后置 `false`）；
     - `seedRng(long seed)` / `sequenceRng(String intValues, String doubleValues, Long fallbackSeed)` / `resetRng()` / `queryRngStatus()`：分别调用 `gm.rng.seed` / `gm.rng.sequence` / `gm.rng.reset` / `gm.rng.status` 并执行 `.requireOk()`，修改成功后置 `rngModified = true`（`reset` 成功后置 `false`）。
  2. **`sendAndTrace` / `traceExecution` 与 `TracedResponse<T>` 一体化契约（`EX-14`）**：
     - `public <T> TracedResponse<T> sendAndTrace(Message request)` 与 `public <T> TracedResponse<T> traceExecution(Callable<T> action)`：
       1. 调用 `client.gm("gm.trace.start", Map.of("playerId", client.getPlayerId(), "maxRecords", 500, "clearExisting", true)).requireOk()`，置 `traceActive = true`；
       2. 在 `try` 块中执行 `action.call()`（或 `client.sendProtocolAndWait(request)`）；
       3. 在 `finally` 块中：始终调用 `client.gm("gm.trace.query", Map.of("playerId", client.getPlayerId(), "limit", 50))` 解析 `TraceRecord` 列表（`gm.trace.query` 服务端返回 `GmResult.data` 直接为 `List<Map<String, Object>>` 数组；同步兼容 `Map` 内嵌 `records` 键；并从每条记录优先读取 `resourceEvents` / 兼容 `resourceDeltas` 与优先读取 `errorEvents` / 兼容 `errors`），随后调用 `client.gm("gm.trace.stop", Map.of())` 置 `traceActive = false`；若步骤 2 抛出了业务异常且录到了非空 `errorEvents`，将 `errorEvents` 摘要作为 `Suppressed` 或上下文消息附加后再抛出原异常（`EX-14`）；
     - `TracedResponse<T>` 提供：
       - `getResponse()`、`getTraceRecords()`、`getResourceEvents()`、`getErrorEvents()`；
       - `assertNoServerErrors()`：若 `errorEvents` 非空，抛出 `IllegalStateException("请求期间服务端产生ERROR事件: " + errorEvents)`；
       - `assertResourceDelta(int configId, long expectedSignedDelta, String expectedOpType)`：筛选 `resourceEvents` 中 `id == configId`（且当 `expectedOpType` 非空时匹配 `opType`）的事件，由于 `RequestTraceService.ResourceEvent#isAdd()` 按 Jackson JavaBean 规则序列化为 `"add"` 键，计算净额时优先读取 `"add"` 布尔值（兼容 `"isAdd"`）按 `add ? count : -count` 求和得到 `actualDelta`；若 `actualDelta != expectedSignedDelta` 则抛出清晰断言异常；
       - `assertHasResourceEvent(int configId, boolean isAdd)`：断言存在匹配的增/减流水事件（同样优先匹配 `"add"` 键，兼容 `"isAdd"`）。
  3. **白盒自省点分路径与强制落盘冷重载验证（`EX-15`）**：
     - `inspectModule(String moduleName)`：服务端 `PlayerInspectService` 仅精确匹配 `simpleName`（`*Module`）或 `fullName`，因此若 `moduleName` 末尾为 `"Module"`（忽略大小写）或包含 `"."` 则传入 `client.inspectPlayer(moduleName)`，否则传空过滤调用 `client.inspectPlayer()` 拉取模块集；获取响应后校验 `ok != Boolean.FALSE` 并从 `data.modules`（兼容直接桩返回顶层 `modules`）提取目标模块 Map，按忽略大小写匹配 `key.equalsIgnoreCase(moduleName) || key.equalsIgnoreCase(moduleName + "Module")`，未命中抛出 `IllegalArgumentException`；
     - `inspectModuleField(String moduleName, String fieldDotPath)` 与 `assertModuleFieldEquals(String moduleName, String fieldDotPath, Object expectedValue)`：按 `.` 切分路径逐层读取 `Map` 键值（支持数值类型 `Number` 跨 `Integer`/`Long` 等价比较）；
     - `flushAndColdReload()`：调用 `client.gm("gm.flushAndColdReload", Map.of("playerId", client.getPlayerId())).requireOk()`，校验返回 `data` 中 `reloadedFromDb == true` 且 `oldIdentityHash != newIdentityHash`（若相等或未重载则抛出 `IllegalStateException`，`EX-15`），随后触发 `syncDataCallback.run()` 刷新客户端会话数据。
  4. **`ClientBaseScenarioTest` 集成与 `finally` 自动清理闭环（`EX-15`）**：
     - 在 `ClientBaseScenarioTest` 中新增 `protected WhiteBoxTestKit whiteBox;`，在 `run()` 登录成功后初始化 `whiteBox = new WhiteBoxTestKit(client, this::synchronizeDataFromServer)`，并在 `run()` 的最外层 `finally` 中调用 `whiteBox.cleanupAll()`（依次最佳努力执行 `gm.trace.stop`、`gm.rng.reset`、`time.reset(allowBackward=true)`，捕获异常仅打 `warn` 日志，绝不掩盖主测试异常）。

- **DC-21 `client-test.md` 规范更新与标准示范场景/单测交付（依据：`BR-19`, `AC-18`）**：
  - 更新 [.ai-workspace/context/client-test.md](file:///D:/work-all/game/server/.ai-workspace/context/client-test.md)，新增第 10 节《AI 黑盒 + 白盒一体化测试指南（五步闭环与 SDK 速查）》；
  - 新增示范场景类 `ClientWhiteBoxTemplateTest.java` 与 JUnit 5 单元测试 `WhiteBoxTestKitTest.java`。

#### 批次 D `simulationclient` 新增 SDK 方法与协议映射核对表

| 类 / 方法 | 底层协议 / GM 动作 | 入参类型与缺省含义 | 返回类型 | 异常与断言契约 |
|---|---|---|---|---|
| `Client#fetchGmSchema` | `0x6f000100` / `0x6f000101` | `groupFilter: String("")` | `Map<String, Object>` | 空或非法 JSON 抛 `IllegalStateException` |
| `Client#queryConfigTables / List / Get` | `0x6f000104` / `0x6f000105` | `op`, `table`, `id`, `page`, `pageSize`, `filterJson` | `Map<String, Object>` | 空或非法 JSON 抛 `IllegalStateException` |
| `Client#fetchProtoCatalog` | `0x6f000106` / `0x6f000107` | `moduleFilter: int(0)`, `includeSchemas: boolean` | `Map<String, Object>` | 空或非法 JSON 抛 `IllegalStateException` |
| `Client#inspectPlayer` | `0x6f000108` / `0x6f000109` | `targetPlayerId: long`, `modules: List<String>` | `Map<String, Object>` | 空或非法 JSON 抛 `IllegalStateException` |
| `GmClientResult#requireOk` | `0x6f000103` 结果校验 | 无 | `GmClientResult` (`this`) | `!ok` 时抛含 `errorCode/summary/traceId` 的异常 |
| `WhiteBoxTestKit#sendAndTrace` | `gm.trace.start` + `sendAndWait` + `gm.trace.query` + `gm.trace.stop` | `request: Message` | `TracedResponse<T>` | `finally` 必停 Trace；支持 `assertNoServerErrors` 与 `assertResourceDelta` |
| `WhiteBoxTestKit#inspectModuleField` | `0x6f000108` (`inspectPlayer`) | `moduleName: String`, `fieldDotPath: String` | `Object` | 按点分路径提取模块内存字段，支持数值等价断言 |
| `WhiteBoxTestKit#flushAndColdReload` | `gm.flushAndColdReload` + `PlayerLoginRequest_01000001(reconnect=true)` | 无 | `Map<String, Object>` | 强制断言 `reloadedFromDb==true` 且 `oldIdentityHash != newIdentityHash` |
| `WhiteBoxTestKit#cleanupAll` | `gm.trace.stop` + `gm.rng.reset` + `time.reset` | 无 | `void` | 按脏标志最佳努力复位，捕获异常仅记录 `WARN` |

---

### 8. 风险、兼容与性能契约（`DR-*`）

- **DR-01 `TestMsg.proto` 重新生成与既有 Handler 保护风险（依据：`BR-06`, `AC-01`）**：保持 `TestHandler.java` 中已有 `runtimeIdentity` 与业务测试处理方法不变。
- **DR-02 配置大表全量序列化与 WS 单帧内存冲击风险（依据：`EX-03`, `AC-03`）**：`config.list` 分页 `pageSize` 强制上限 `200`。
- **DR-03 只读 `gm.inspect` 对游戏业务状态污染风险（依据：`EX-04`, `AC-04`）**：字段级只读提取，禁止触发 getter 副作用或数据库写入。
- **DR-04 未知线程异常与阻塞传播风险（依据：`EX-02`, `AC-04`）**：玩家队列提交与 HTTP `executeBlocking` 均捕获异常并转化为结构化 `GmResult.fail`。
- **DR-05 虚拟时钟快进后误触发物理时钟踢线或重启时间倒流风险（依据：`BR-08`, `BR-09`, `EX-05`, `EX-06`, `AC-06`, `AC-07`）**：
  - `GameServer.kickClientsAfterChangeTime()` 保持读取物理 `System.currentTimeMillis()`，避免修改 `DateUtil` 虚拟偏移时误踢所有在线玩家；是否踢线统一由 `time.*` 的 `kickClients`（默认 `false`）控制；
  - 非生产环境下每次修改虚拟偏移同步落盘至 `virtual-clock.properties` 并在启动时恢复，防止重启服务造成时间回退；玩家登录刷新若发现 `refreshDay > DateUtil.getDay()` 立即输出 `WARN` 日志。
- **DR-06 Web 控制台端口冲突、路径穿越与生产暴露风险（依据：`BR-10`, `BR-11`, `EX-07`, `EX-08`, `AC-08`~`AC-10`）**：
  - 严禁绑定 `17011` 端口，与 `RuntimeIdentity` 物理隔离；
  - 面板文件读取执行正则白名单 + `Path.normalize().startsWith(rootDir)` 双重校验；
  - `RunMode.PRODUCTION` 下强制回环地址 `127.0.0.1`、强制 Token 鉴权、物理裁剪 `DEV_TEST_ONLY` Schema 与动作、禁用外部面板。
- **DR-07 `RequestTraceService` 环形缓冲区内存上界与生产零开销短路保护（依据：`BR-12`, `EX-09`, `AC-11`）**：
  - 环形缓冲区硬上限 `2000` 条（默认 `500` 条），超出自动淘汰最旧记录，杜绝长时压测 OOM；
  - 未开启录制或处于 `RunMode.PRODUCTION` 时，`GameBaseHandler`、`PlayerHelper` 与 Log4j2 Appender 钩子仅执行一次 `volatile boolean` 布尔判断即短路返回，零对象分配。
- **DR-08 `resetForTest` 与 `gm.snapshot.restore` 破坏模块基础引用或跨线程并发风险（依据：`BR-13`, `BR-14`, `EX-10`, `AC-12`, `AC-13`）**：
  - 强制在目标玩家虚拟线程 `PlayerWriteGuard` 内执行；`resetForTest` 显式保留 `BasePlayerModule` 的 `player`、`eventDispatcher`、`init` 及子类的 `static`/`transient`/`synthetic`/`Logger` 字段，对既有容器（含 `IntMapWrapper`/`LongMapWrapper`/`FloatMapWrapper`）原地 `.clear()` 而非置 `null`；快照恢复后重新关联 `player` 引用并调用 `initFromDbAfter()`。
- **DR-09 `gm.flushAndColdReload` 脏数据丢失或重载后掉线风险（依据：`BR-14`, `EX-10`, `AC-13`）**：
  - 冷重载前必须先调用 `PlayerHelper.saveClientCache(playerId)` 等待持久化完成（若失败立即中止，绝不驱逐在线玩家），随后显式调用 `oldPlayer.cancelAllTimer()` 与 `PlayerManager.deletePlayer(oldPlayer)`，再通过 `PlayerHelper.loadPlayerFromDb(playerId)` 重建全新 `Player` 实例并恢复 `online=true`、原 `Account` 与 `GameClient` 绑定。
- **DR-10 `OPS_REPAIR` 离线玩家修数并发冲突、临时实例残留及 `dryRun` 污染风险（依据：`BR-16`, `EX-12`, `AC-15`）**：
  - 离线修数强制先获取 `CacheType.PLAYER_SERVER_ID.key(playerId)` 分布式锁并二次检查在线状态，在 `finally` 中强制执行 `PlayerHelper.clearPlayer(tempPlayer)` 清理 `loadPlayerFromDb` 自动注册的临时实例与路由缓存键；
  - 在线 `dryRun=true` 在 `CborSnappyUtil` 克隆的独立沙箱 `Player` 副本上执行，离线 `dryRun=true` 跳过 `saveClientCache` 并在 `finally` 中 `clearPlayer`，确保 100% 零副作用。
- **DR-11 `sendAndTrace` 异常中断导致服务端录制未关闭或错误原因丢失风险（依据：`BR-18`, `EX-14`, `AC-17`）**：
  - `WhiteBoxTestKit#traceExecution` 必须在 `try/finally` 中执行 `gm.trace.query` 与 `gm.trace.stop`，即使被测请求抛出异常也确保关闭服务端录制并将采集到的 `errorEvents` 附加到异常信息中。
- **DR-12 测试用例修改虚拟时钟或随机源后中途失败污染后续测试风险（依据：`BR-18`, `EX-15`, `AC-17`）**：
  - `WhiteBoxTestKit` 维护 `traceActive`/`clockModified`/`rngModified` 状态位，由 `ClientBaseScenarioTest#run` 在最外层 `finally` 中自动调用 `cleanupAll()` 最佳努力复位，且复位异常绝不覆盖主测试异常。

---

### 9. 测试性与验收入口约束（`TW-*`）

- **TW-01 元测试强制门禁（依据：`BR-02`, `AC-02`, `AC-06`, `AC-11`~`AC-15`）**：
  - `GmSchemaCompletenessTest` 自动覆盖批次 A、B、C 全部 `@GmAction`（含新增的 `gm.trace.*`、`gm.resetModule`、`gm.snapshot.*`、`gm.flushAndColdReload`、`gm.rng.*` 与 `repair.*`），断言分组、描述、安全等级与 `-parameters` 参数名完整无缺，且在 `PRODUCTION` Schema 中 `DEV_TEST_ONLY` 被彻底剔除而 `OPS_SAFE` / `OPS_REPAIR` 正常保留。
- **TW-02 纯单元测试覆盖验证点（依据：`AC-02`~`AC-04`, `AC-06`~`AC-07`）**：
  - `DateUtilVirtualClockTest` 与 `VirtualClockServiceTest` 覆盖虚拟时钟底座与跨周期结算。
- **TW-03 Web 控制台与 `0x6f` 端到端集成验证（依据：`AC-05`, `AC-08`~`AC-10`）**：
  - `GmWebConsoleServerTest` 覆盖 Web 控制台 API、端口冲突保护、自定义面板热重载与路径穿越拦截、生产回环收敛与 Token 鉴权。
- **TW-04 `Rnd` 可控随机单元测试（依据：`BR-15`, `EX-09`, `EX-11`, `AC-14`）**：
  - 新增 `RndControlledRandomTest`（位于 `util` 模块）与 `GmBatchCFeaturesTest` 中的 `gm.rng.*` 测试：验证全部 6 处原绕过点（`getOdd(int, int)`、`getRandomNumbers(int[], int)`、`random(int[], int, int)`、`random(List<Integer>, int, int)`、`randomSubList(List<E>, int)`、`generateRandomNumbers(int, int, int)`）及 `Rnd.nextInt(int)` / `Rnd.get(int, int)` 在注入相同 `seed` 或预设 `intValues`/`doubleValues` 时产生 100% 一致的确定性结果；验证队列耗尽后安全回退、空或越界序列报 `request_parameter_error`，以及 `@AfterEach` 调用 `Rnd.resetControlledRandom()` 恢复默认 `ThreadLocalRandom`。
- **TW-05 非生产 `Trace` 录制、`resetForTest`、玩家快照与 `flushAndColdReload` 验证（依据：`BR-12`~`BR-14`, `EX-09`~`EX-10`, `AC-11`~`AC-13`）**：
  - 在 `GmBatchCFeaturesTest` 中验证：
    1. 开启 `gm.trace.start` 后执行资源增减与触发 `ERROR` 日志 / `LogicException`，通过 `gm.trace.query` 精确检索到 `resourceEvents`（含 `OpType`）与 `errorEvents` 详情，且超出 `maxRecords` 时自动淘汰最旧记录；
    2. 对玩家模块执行 `gm.resetModule` 后，模块容器（含 `IntMapWrapper`/`LongMapWrapper`）清空、标量归零、`player`/`transient`/`Logger` 引用非空且可继续正常增删道具/货币；未知模块名返回 `request_parameter_error`；
    3. 执行 `gm.snapshot.save` -> 修改玩家状态 -> 执行 `gm.snapshot.restore`，验证状态 100% 还原至快照点，未知 `snapshotName` 返回 `request_parameter_error`；
    4. 执行 `gm.flushAndColdReload`，验证先通过 `saveClientCache` 完成保存（落盘失败则中止不驱逐）、旧 `Player` 定时器取消并从 `PlayerManager` 替换为全新 `Player` 实例（`oldIdentityHash != newIdentityHash`）、恢复 `online=true` 且数据一致。
- **TW-06 生产 `OPS_REPAIR` 具名修数、`dryRun` Diff、离线锁互斥与热重扫验证（依据：`BR-16`, `EX-09`, `EX-12`, `AC-15`）**：
  - 新增 `OpsRepairServiceTest`：验证：
    1. 在线玩家与离线玩家执行 `repair.execute`（覆盖 `tdlv`、`questState`、`battleHighest`、`recalcPower`、`deductDuplicateItem`、`dataFix`）：当 `dryRun=true` 时返回非空结构化 `GmResult.diff` 且真实内存/DB 零修改（离线临时 `Player` 执行后被 `clearPlayer` 彻底移除，不在 `PlayerManager` 残留）；当 `dryRun=false` 时实际生效并写入 `ops-repair-audit.jsonl` 审计日志；
    2. `repair.rescan`（`gm.hotReloadScan`，`OPS_REPAIR`）动态重扫刷新动作表与 Schema 并记录审计日志；
    3. `RunMode.PRODUCTION` 下 `gm.trace.*`、`gm.resetModule`、`gm.snapshot.*`、`gm.flushAndColdReload`、`gm.rng.*` 全部被硬阻断返回 `production_gm_not_allow`，而 `repair.list`、`repair.execute`、`repair.auditLog`、`repair.rescan` 正常受控放行。
- **TW-07 `simulationclient` `0x6f` 查询 API 与 `WhiteBoxTestKit` 单元测试（依据：`BR-17`~`BR-19`, `EX-13`~`EX-15`, `AC-16`~`AC-18`）**：
  - 新增 `WhiteBoxTestKitTest`（位于 `simulationclient/src/test/java/cn/game/simulation/client/WhiteBoxTestKitTest.java`）：通过可注入的协议收发桩验证：
    1. `Client` 的 `fetchGmSchema`、`queryConfigTables/List/Get`、`fetchProtoCatalog`、`inspectPlayer` 请求构造、JSON 解析与非法 JSON 异常拦截；
    2. `GmClientResult` 的 `dryRun`/`diff` 解析、`getDataAsMap()`、`getDiffAsList()` 与 `requireOk()` 成功/失败断言；
    3. `WhiteBoxTestKit` 的 `sendAndTrace`（正常流水、`assertNoServerErrors` 拦截服务端错误、`assertResourceDelta` 校验净额与 `OpType`、请求异常时 `finally` 必停 Trace）、`inspectModuleField` 点分路径读取、`flushAndColdReload` 身份哈希对比与重连回调、以及 `cleanupAll` 自动复位。
- **TW-08 标准示范场景 `ClientWhiteBoxTemplateTest` 与文档同步验证（依据：`BR-19`, `AC-18`）**：
  - 验证 `ClientWhiteBoxTemplateTest` 与全模块 `mvn -B -DskipTests test-compile` 编译零错误，且 `.ai-workspace/context/client-test.md` 完整包含五步黑白盒测试闭环指南。

---

## 三、 旧行为保护与 8 维差分矩阵（`LEGACY_EXTENSION` / `04_change_impact.json` 对齐）

| 生命周期切面 | 状态 | 定位证据与保护结论 |
|---|---|---|
| `INIT` | `TOUCHED` | `GameServer#start` 初始化 `VirtualClockService#initOnStartup` 与 `GmWebConsoleServer#startIfEnabled`；`GmDispatcher#init` 与 `GmDispatcher#rescan` 扫描注册 `PlayerGm` 与 `OpsRepairService` 新增动作。 |
| `QUERY` | `TOUCHED` | 新增 `Client#fetchGmSchema`、`Client#queryConfig*`、`Client#fetchProtoCatalog`、`Client#inspectPlayer`（补齐 `0x6f` 全量查询客户端）与 `WhiteBoxTestKit#inspectModule` / `queryVirtualTimeStatus` / `queryRngStatus`；保留既有 `runtimeIdentity`/`0x77` 查询不变（`IDENTICAL_TO_LEGACY`）。 |
| `VALIDATE` | `TOUCHED` | `RequestTraceService`、`BasePlayerModule#resetForTest`、`PlayerSnapshotService`、`Rnd` 均校验非生产环境门禁（`RunMode.PRODUCTION` 下硬阻断返回 `production_gm_not_allow`）与参数合法性（`request_parameter_error`）；`OpsRepairService#execute` 校验具名算子白名单、必填 `reason` 与离线玩家分布式锁。 |
| `MUTATE` | `TOUCHED` | `Rnd` 收敛 6 处随机调用至 `getRandom()`；`PlayerSnapshotService#restoreSnapshot` 与 `flushAndColdReload` 在玩家虚拟线程更新内存态或从 DB 重建 `Player`；`OpsRepairService#execute` 在玩家虚拟线程或离线锁保护下执行具名修数。 |
| `PERSIST` | `TOUCHED` | `PlayerSnapshotService#flushAndColdReload` 显式调用 `PlayerHelper#saveClientCache` 等待落盘完成后调用 `PlayerHelper#loadPlayerFromDb` 冷重载；`OpsRepairService#execute` 在 `dryRun=false` 时通过 `PlayerHelper#saveClientCache` 与 `PlayerHelper#saveSimplePlayerToRedis` 持久化玩家数据并追加 `logs/ops-repair-audit.jsonl` 审计日志，在 `dryRun=true` 时零落盘。 |
| `RESET` | `TOUCHED` | 服务端保持 `BasePlayerModule#resetForTest`/`restoreSnapshot`/`gm.rng.reset`/`gm.trace.clear`；客户端新增 `WhiteBoxTestKit#resetModules` / `restoreSnapshot` / `cleanupAll()` 在 `ClientBaseScenarioTest#run` `finally` 中自动复位 `gm.trace.stop`、`gm.rng.reset` 与 `time.reset`。 |
| `SERIALIZE` | `TOUCHED` | `GmClientResult` 新增 `dryRun` 与 `diff` 反序列化及 `getDataAsMap()` / `getDiffAsList()`；`Client` 新增 `parseJsonToMap` 解析 `0x6f` 响应 JSON；`WhiteBoxTestKit#inspectModuleField` 支持点分路径读取嵌套结果。 |
| `COMPENSATE` | `TOUCHED` | `OpsRepairService#execute` 提供生产受控具名修数与补偿算子（`tdlv`、`questState`、`battleHighest`、`recalcPower`、`deductDuplicateItem`、`dataFix`），支持 `dryRun=true` 预演 Diff 与 JSONL 审计追溯。 |

### 已有公共入口与兄弟键值登记（`behaviorVariants` 对齐）
- `runtimeIdentity`（`TestGmCmdRequest_6f000001` 及端口 `17011` `/runtime-identity`）：`IDENTICAL_TO_LEGACY`（探针端口、路径与响应 JSON 格式 100% 不变）。
- `legacyTextGm`（已有 `*Gm` 文本命令如 `item`、`tdlv`、`newday` 等）：`IDENTICAL_TO_LEGACY`。
- `legacyTimeGm`（`PlayerGm#time`）：`INTENTIONAL_DIFF`（依据 `BR-08`/`BR-09` 替换为跨平台 JVM `VirtualClockService`）。
- `virtualClockGm`（`time.status`、`time.offset`、`time.set`、`time.reset`）：`INTENTIONAL_DIFF`（依据 `BR-08`/`BR-09` 结构化虚拟时钟控制）。
- `gmWebConsoleHttp`（`/gm-console/*`）：`INTENTIONAL_DIFF`（依据 `BR-10`/`BR-11` 内建 `vertx-web` 控制台与磁盘面板热重载）。
- `requestTraceGm`（新增 `gm.trace.start`、`gm.trace.stop`、`gm.trace.status`、`gm.trace.query`、`gm.trace.clear`）：`INTENTIONAL_DIFF`（依据 `BR-12` 新增非生产有界环形缓冲区请求流水与异常录制）。
- `moduleResetAndSnapshotGm`（新增 `gm.resetModule`、`gm.snapshot.save`/`restore`/`list`/`delete`、`gm.flushAndColdReload`）：`INTENTIONAL_DIFF`（依据 `BR-13`/`BR-14` 新增模块级反射重置、玩家快照回滚与强制落盘冷重载）。
- `controlledRngGm`（改造 `Rnd.java` 6 处直调点并新增 `gm.rng.seed`、`gm.rng.sequence`、`gm.rng.status`、`gm.rng.reset`）：`INTENTIONAL_DIFF`（依据 `BR-15` 全量收敛至 `Rnd.getRandom()` 并支持非生产可控种子与预设整数/浮点序列注入）。
- `opsRepairGm`（新增 `repair.list`、`repair.execute`、`repair.auditLog`、`repair.rescan` / `gm.hotReloadScan`）：`INTENTIONAL_DIFF`（依据 `BR-16` 建立生产环境唯一允许写状态的具名修数体系，支持在线/离线锁保护、`dryRun` JSON Diff 与持久化审计日志）。
- `whiteBoxTestKitSdk`（新增 `Client` 4 对 `0x6f` 查询方法、`GmClientResult` 扩展、`WhiteBoxTestKit` 与 `ClientBaseScenarioTest` 黑白盒一体化 SDK）：`INTENTIONAL_DIFF`（依据 `BR-17`~`BR-19` 在 `simulationclient` 封装标准黑白盒测试 SDK 与自动复位机制）。
- `gm0x77`（`GmHandler` `77000001`~`77000054`）：`IDENTICAL_TO_LEGACY`。

---

## 四、 已确认决策汇总与遗留风险

- **已确认方案取舍**：
  1. **虚拟时钟实现方式（批次 B）**：采用 `DateUtil` 统一 `AtomicLong` 毫秒偏移 + `WeekSequenceUtils`/`MonthSequenceUtils`/`GuildManager` 全量收敛；
  2. **Web 控制台架构（批次 B）**：直接复用 `io.vertx:vertx-web`，后端薄路由转发至 `GmDispatcher`；
  3. **非生产 `Trace` 与可控随机零生产开销（批次 C）**：`RequestTraceService` 与 `Rnd` 可控随机在默认/生产态下仅一次 `volatile` 字段读取即短路，不引入锁竞争或额外对象分配；
  4. **模块重置与玩家快照策略（批次 C）**：`BasePlayerModule.resetForTest()` 采用受控反射原地 `.clear()` 容器 + 标量归零 + `afterResetForTest()` 钩子，避免破坏 `final` 集合引用与 `player` 上下文；`PlayerSnapshotService` 直接复用项目既有的 `CborSnappyUtil` 二进制模块压缩机制实现毫秒级快照与 `dryRun` 沙箱克隆；
  5. **生产 `OPS_REPAIR` 安全边界（批次 C）**：仅开放白盒具名修数算子（拒绝任意反射/脚本写入口），离线修数通过 `CacheType.PLAYER_SERVER_ID` 分布式锁 + 二次在线检查 + `finally` 强制 `PlayerHelper.clearPlayer` 防止与玩家登录并发冲突或内存残留，全量 `OPS_REPAIR` 动作落盘 `ops-repair-audit.jsonl` 审计日志。
- **遗留风险与边界说明**：`gm.flushAndColdReload` 强依赖当前节点的 MySQL 数据库连接可用以完成真实 `saveClientCache` 落盘与 `loadPlayerFromDb` 重读；在纯内存无 DB 的轻量单测中，支持通过 `PlayerSnapshotService` 的可插拔持久化适配器验证完整冷重载与失败中止流程。