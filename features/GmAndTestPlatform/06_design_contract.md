# 技术设计契约：`GmAndTestPlatform`（批次 A：`gm-test-platform-v1` + 批次 B：`gm-test-platform-b`）

> **依据需求**：[01_server_rules.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/01_server_rules.md)（已通过 `requirement` 门禁，含批次 A `BR-01`~`BR-07`、`EX-01`~`EX-04`、`AC-01`~`AC-05` 与批次 B `BR-08`~`BR-11`、`EX-05`~`EX-08`、`AC-06`~`AC-10`）。  
> **调用模式**：`INCREMENTAL`（在批次 A 已交付的 `GmDispatcher` / `GmSecurityPolicy` / `ConfigQueryService` / `ProtoCatalogService` / `PlayerInspectService` 基础上，增量扩展跨平台虚拟时钟 `DateUtil` + `VirtualClockService` 与 `GameServer` 内建 `vertx-web` 控制台 `GmWebConsoleServer`）。  
> **非目标（显式推迟到后续批次）**：独立 `Test Agent`、YAML 场景引擎、MCP、Trace 流水/ERROR 采集、默认反射 `resetForTest`、`gm.snapshot`、`gm.flushAndColdReload`、`gm.rng`、`OPS_REPAIR` 具体修数动作（批次 C）。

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

---

## 二、 核心设计契约条款（`DC-*` / `DR-*` / `TW-*`）

### 1. GM 内核、权限矩阵与调度契约（`DC-01` ~ `DC-07`，批次 A 基线）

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

### 6. 风险、兼容与性能契约（`DR-*`）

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

---

### 7. 测试性与验收入口约束（`TW-*`）

- **TW-01 元测试强制门禁（依据：`BR-02`, `AC-02`, `AC-06`）**：
  - `GmSchemaCompletenessTest` 自动覆盖批次 B 新增的 `time.status`、`time.offset`、`time.set`、`time.reset` 与 `time` 动作，断言其分组、描述、安全等级（`DEV_TEST_ONLY`）与 `-parameters` 参数名完整无缺，且在 `PRODUCTION` Schema 中被彻底剔除。
- **TW-02 纯单元测试覆盖验证点（依据：`AC-02`~`AC-04`, `AC-06`~`AC-07`）**：
  - 虚拟时钟与工具类联动测试（`VirtualClockAndDateUtilTest`）：验证 `DateUtil`（全部 16 个当前时间方法）、`WeekSequenceUtils`（4 个方法）、`MonthSequenceUtils`（4 个方法）在设置偏移后全部按虚拟时间计算；测试结束在 `@AfterEach` 中强制调用 `DateUtil.resetTimeOffset()` 恢复 `0L`，保证测试间隔离；
  - `VirtualClockServiceTest`：验证正向偏移/定点设置、跨天/跨周/跨月事件与在线玩家刷新触发（`kickClients=false` vs `true`）、向后回退在 `allowBackward=false` 下被拒绝而在 `allowBackward=true` 下成功并返回 `warnings`、本地临时文件持久化与重新加载恢复、损坏文件容错退化、存档 `refreshDay` 超前 `WARN` 告警、以及 `RunMode.PRODUCTION` 硬拒绝与不加载文件。
- **TW-03 Web 控制台与 `0x6f` 端到端集成验证（依据：`AC-05`, `AC-08`~`AC-10`）**：
  - `GmWebConsoleServerTest`：使用真实 Vert.x HTTP Server（绑定随机空闲端口 `0`）与 HTTP Client 发起真实网络请求，验证：
    1. `GET /gm-console/api/bootstrap` 与 `POST /gm-console/api/execute`（执行 `gm.schema`、`time.status`、`time.offset`、`config.tables`、`proto.catalog`、`gm.inspect` 及快捷命令 `cmd`）返回结构化 `GmResult` JSON；
    2. 端口冲突保护：传入 `17011` 端口时被拒绝/安全回退；
    3. 自定义面板热重载与安全防护：在临时目录动态创建与修改 `custom-test.html`，验证无需重启即可通过 `/gm-console/api/panels` 与 `/gm-console/panels/custom-test.html` 读取最新内容，且请求 `../pom.xml` 或非法文件名被拦截（HTTP 400/403）；
    4. `RunMode.PRODUCTION` 与 `gm.http.requireAuth` 验证：验证生产模式下 `0.0.0.0` 被强制收敛为 `127.0.0.1`、Schema 物理剔除 `DEV_TEST_ONLY`、执行 `time.offset` 被拒绝（`production_gm_not_allow`）、自定义面板被禁用，以及 Token 鉴权缺失/错误拒绝与正确 Token 放行。

---

## 三、 旧行为保护与 8 维差分矩阵（`LEGACY_EXTENSION` / `04_change_impact.json` 对齐）

| 生命周期切面 | 状态 | 定位证据与保护结论 |
|---|---|---|
| `INIT` | `TOUCHED` | `GameServer#start` 新增 `VirtualClockService#initOnStartup`（非生产恢复本地时钟偏移，生产恒为 0）与 `GmWebConsoleServer#startIfEnabled`（端口避开 `17011`）；`GmDispatcher#init` 扫描新增 `time.*` 动作。 |
| `QUERY` | `TOUCHED` | 新增 `time.status` 虚拟时钟查询与 Web 控制台 `GET /gm-console/api/bootstrap`、`GET /gm-console/api/panels`；复用批次 A `gm.schema` / `config.*` / `proto.catalog` / `gm.inspect`；保留 `runtimeIdentity` 与 `0x77` 查询不变（`IDENTICAL_TO_LEGACY`）。 |
| `VALIDATE` | `TOUCHED` | 新增 `VirtualClockService` 生产阻断与 `allowBackward` 倒退拦截校验；新增 `GmSecurityPolicy` HTTP Token 鉴权、端口 `17011` 冲突校验、生产回环地址收敛与 `GmConsolePanelLoader` 路径穿越正则+`normalize` 校验。 |
| `MUTATE` | `TOUCHED` | `DateUtil` / `WeekSequenceUtils` / `MonthSequenceUtils` / `GuildManager` 切换至 `DateUtil` 虚拟时间偏移；`VirtualClockService` 修改 `TIME_OFFSET_MILLIS` 并通过玩家队列触发跨天/周/月刷新与事件；`POST /gm-console/api/execute` 复用 `GmDispatcher` 派发。 |
| `PERSIST` | `TOUCHED` | 玩家业务持久化继续沿用 `PlayerSaveCoordinator` 原有机制（`INHERITED`）；非生产模式下 `VirtualClockService` 将 `offsetMillis` 持久化至本地 `virtual-clock.properties` 文件，生产模式不读写该文件。 |
| `RESET` | `TOUCHED` | 新增虚拟时钟偏移归零 `time.reset`（受 `allowBackward` 门禁保护）及跨天/周/月显式结算触发；模块级反射 `resetForTest` 与快照回滚仍归入批次 C。 |
| `SERIALIZE` | `TOUCHED` | `GmWebConsoleServer` 复用 `JsonUtil` / Jackson 输出统一 `GmResult` JSON 与 `GmSchemaCatalog`；保持批次 A `BasePlayerModule#inspectState` 与 `ConfigQueryService` 序列化契约不变。 |
| `COMPENSATE` | `N_A` | GM 与虚拟时钟调整为同步即时指令，倒退操作通过 `allowBackward` 门禁拦截与 `warnings` 风险提示处理，无异步补偿重放链路。 |

### 已有公共入口与兄弟键值登记（`behaviorVariants` 对齐）
- `runtimeIdentity`（`TestGmCmdRequest_6f000001` 及端口 `17011` `/runtime-identity`）：`IDENTICAL_TO_LEGACY`（探针端口、路径与响应 JSON 格式 100% 不变）。
- `legacyTextGm`（已有 `*Gm` 文本命令如 `item`、`tdlv`、`newday` 等）：`IDENTICAL_TO_LEGACY`。
- `legacyTimeGm`（`PlayerGm#time`）：`INTENTIONAL_DIFF`（依据 `BR-08`/`BR-09`，将底层从依赖 Linux root 的 `LinuxTimeShift.main` 替换为跨平台 JVM `VirtualClockService`，保留 `set`/`add`/`sub`/`restore`/`status` 语法兼容并增加 `allowBackward` 保护与 `kickClients=false` 默认值）。
- `virtualClockGm`（新增 `time.status`、`time.offset`、`time.set`、`time.reset`）：`INTENTIONAL_DIFF`（依据 `BR-08`/`BR-09` 新增结构化虚拟时钟控制动作与非生产本地文件持久化）。
- `gmWebConsoleHttp`（新增 `/gm-console/api/bootstrap`、`/gm-console/api/execute`、`/gm-console/api/panels`、`/gm-console/*`）：`INTENTIONAL_DIFF`（依据 `BR-10`/`BR-11` 新增 `vertx-web` 纯前端 JSON 驱动控制台与磁盘面板热重载）。
- `gm0x77`（`GmHandler` `77000001`~`77000054`）：`IDENTICAL_TO_LEGACY`。

---

## 四、 已确认决策汇总与遗留风险

- **已确认方案取舍**：
  1. **虚拟时钟实现方式**：采用 `DateUtil` 统一 `AtomicLong` 毫秒偏移 + `WeekSequenceUtils`/`MonthSequenceUtils`/`GuildManager` 全量收敛，替代 Linux 专属 `LinuxTimeShift` 系统时钟修改，实现 Windows/macOS/Linux 跨平台零特权运行；
  2. **定时任务联动策略**：不侵入改造 Quartz / Spring Cron 底层线程等待机制，而是在 `VirtualClockService` 调整时间跨越日/周/月边界时一站式主动触发在线玩家 `PlayerHelper.refresh` 与全局/个人 `SystemTimeChange`、`NewDay`、`NewWeek`、`NewMonth` 事件；
  3. **倒退与持久化保护**：默认拒绝向后回退时间（需显式 `allowBackward=true` 并产出 `GmResult.warnings`），非生产环境将偏移量落盘至 `logs/virtual-clock.properties` 避免重启造成时间大幅倒流；
  4. **Web 控制台架构**：直接复用根 POM 已有的 `io.vertx:vertx-web`，后端仅做薄路由转发至 `GmDispatcher`，前端零业务逻辑，非生产支持 `gm-console/panels/*.html` 免重启热重载，生产强制回环绑定 + Token 鉴权 + 物理剔除 `DEV_TEST_ONLY`。
- **遗留风险与后续批次边界**：虚拟时钟向后回退时，业务模块已写入的玩家周期计数（如 `refreshDay`）不会自动回滚（已通过默认拦截 + `allowBackward=true` 告警 + 登录超前 `WARN` 日志三重防护；完整的玩家状态重置与快照回滚将在批次 C 交付）。