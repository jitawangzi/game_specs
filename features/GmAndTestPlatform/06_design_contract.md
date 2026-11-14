# 技术设计契约：`GmAndTestPlatform`（批次 A：`gm-test-platform-v1`）

> **依据需求**：[01_server_rules.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/01_server_rules.md)（已通过 `requirement` 门禁，`BR-01`~`BR-07`、`EX-01`~`EX-04`、`AC-01`~`AC-05`）。  
> **调用模式**：`INCREMENTAL`（重构并扩展既有 `GmRegistry` / `AbstractGm` / `*Gm` / `TestHandler` / `GmHandler` / `BasePlayerModule` 与 `0x6f` 测试协议）。  
> **非目标（显式推迟到后续批次）**：独立 `Test Agent`、YAML 场景引擎、MCP、虚拟时钟（批次 B）、Web 控制台（批次 B）、Trace 流水/ERROR 采集、默认反射 `resetForTest`、`gm.snapshot`、`gm.flushAndColdReload`、`gm.rng`、`OPS_REPAIR`（批次 C）。

---

## 一、 架构分层与受影响文件清单

本批次严守 `Handler → Service/Dispatcher → Module/Helper` 分层，不新增数据库表或持久化字段：

1. **构建配置**：
   - `pom.xml`：`maven-compiler-plugin` 增加 `<parameters>true</parameters>`，确保运行时反射 `Parameter#isNamePresent()` 与 `Parameter#getName()` 获取真实 Java 参数名。
2. **基础组件最小只读扩展（`util` / `core`）**：
   - `util/src/main/java/cn/game/util/file/WatchServiceManager.java`：新增只读方法 `getResources()` 返回 `Collections.unmodifiableMap(new LinkedHashMap<>(resources))`。
   - `core/src/main/java/cn/game/core/net/socket/handler/BaseHandler.java`：新增只读方法 `getRegisteredCmds()` 返回 `Collections.unmodifiableSet(new HashSet<>(CMD_INVOKERS.keySet()))`。
   - `core/src/main/java/cn/game/core/net/socket/controller/DispatcherImpl.java`：新增只读方法 `getModuleHandlers()` 返回 `Collections.unmodifiableMap(new HashMap<>(MODULE_HANDLERS))`。
3. **协议定义与代码生成（`protocol`）**：
   - `protocol/src/main/proto/TestMsg.proto`：新增 `0x6f000100`~`0x6f000109` 5 对结构化请求/响应消息，经根目录 `protocol.bat` 编译生成 `TestMsg.java` 与 `PbProtocol.java`。
4. **GM 内核、观测与服务层（`game/.../gm/`）**：
   - 注解与模型：`GmSecurityTier`（枚举：`DEV_TEST_ONLY` / `OPS_SAFE` / `OPS_REPAIR`）、`GmParamType`、`@GmGroup`、`@GmAction`、`@GmParam`、`GmParamMeta`、`GmActionMeta`、`GmSchemaCatalog`、`GmResult`、`GmExecContext`、`GmCommandTokenizer`。
   - 调度内核：`GmDispatcher`（Spring 单例 + 兼容桥接 `GmRegistry` / `AbstractGm`）、统一内置动作注册（`gm.schema`、`gm.inspect`、`config.tables`、`config.list`、`config.get`、`proto.catalog`）。
   - 核心服务：`ConfigQueryService`、`ProtoCatalogService`、`PlayerInspectService`。
   - 已有命令迁移：`BattleGm`、`HeroGm`、`ItemGm`、`MiscGm`（移除硬编码 `D:\test\` 与 `Thread.sleep` 阻塞测试逻辑，保留干净 GM 能力或清理废代码）、`PlayerGm`、`QuestGm`、`RankGm` 逐步补齐 `@GmGroup`/`@GmAction`/`@GmParam` 元数据并延续原文本指令名兼容。
5. **模块自省契约（`game/.../core/` 与分表模块）**：
   - `BasePlayerModule#inspectState()`：基于 `JsonUtil` 已有字段级配置（`ANY` 字段可见、`NONE` getter 可见，零 getter 副作用）输出可读 `Map<String, Object>`/JSON 节点。
   - 独立表 / `@JsonIgnore` 核心集合模块覆写 `inspectState()`：`MailModule`（`mails`、`notice`、`globalMailId`）、`FriendModule`（`friends`、`applications`、`myApplications` 与基础计数）、`BattleModule`（`helpData` 摘要 + 主状态）、`InviteModule`（邀请任务独立态摘要）、`AbstractItemNoStackModule`（补充 `uid_items` 清晰摘要）、`AttrModule`（标记 `@JsonIgnoreType`，覆写返回计算属性摘要而不触发序列化失效）。
6. **协议入口与客户端最小辅助（`game` / `simulationclient`）**：
   - `TestHandler.java`：清理未用的 `1280` 固定线程池，注册 `0x6f000100`~`0x6f000108` 处理器，重构 `gmCmd` (`6f000001`) 保留 `runtimeIdentity <nonce>` 原格式输出，其余文本通过 `GmCommandTokenizer` + `GmDispatcher` 分发。
   - `GmHandler.java`（`0x77`）：不新增 `0x77` proto，共享 `RunMode` + `isGm` 检查并将重叠玩家修改指令（如 `tdLv`）委派到受统一 `GmSecurityTier` 与 `Processor` 约束的执行链。
   - `simulationclient/.../Client.java` & `ServerTestContext.java` & `ClientBaseScenarioTest.java`：新增通用轻量方法 `gm(String action, String jsonArgs)`（走真实 WS `0x6f000102` 返回反序列化后的通用 `GmClientResult` / `Map` 视图）。

---

## 二、 核心设计契约条款（`DC-*` / `DR-*` / `TW-*`）

### 1. GM 内核、权限矩阵与调度契约（`DC-01` ~ `DC-07`）

- **DC-01 `RunMode` 三级安全基线与生产硬拒绝（依据：`BR-01`, `EX-01`, `AC-02`）**：
  - 定义枚举 `GmSecurityTier`：`DEV_TEST_ONLY`、`OPS_SAFE`、`OPS_REPAIR`。
  - 启动及热重扫注册时，`GmDispatcher` 始终记录全量元数据，但对外生成 `GmSchemaCatalog` 与可执行集合按 `ServerContext.getInstance().getRunMode()` 严格裁剪：
    - 若 `runMode.isProduction() == true`：Schema 目录排除所有 `DEV_TEST_ONLY` 动作；执行入口无论经由文本、`0x6f`、`0x77` 还是内部直调，只要目标动作 `tier == DEV_TEST_ONLY` 一律立即返回失败并抛出/封装 `ErrorMsgEnum.production_gm_not_allow`（错误码 `24`）；`TestHandler` 保持仅注册 `6f000042`/`6f000028`，不注册 `6f000001` 及新增 `6f000100`~`6f000108` 非生产协议；`GmBaseHandler` 对 `0x77` 严格校验 `player.getData().getIsGm()`。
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

### 2. 配置查询、协议目录与白盒自省契约（`DC-08` ~ `DC-11`）

- **DC-05 通用配置表查询 `config.*` 与三形态自适应契约（依据：`BR-03`, `EX-03`, `AC-03`）[AUDIT-EXEMPT: BR-03 明确要求通过受控 GM 与 0x6f 协议按分页与过滤查询全量配置表，仅用于测试观测与未来测试 AI 驱动构包，禁止暴露给正式业务客户端]** ：
  - `ConfigQueryService` 从 `WatchServiceManager.getInstance().getResources()` 获取全部已注册配置管理器，统一提取表名（优先 `ResourceListener#name()`），提供 3 个内建动作（安全等级 `OPS_SAFE`，生产下仅受控放行、`0x6f` 渠道生产禁调）：
    - `config.tables`：列出全部表名、形态分类（`MAP_BY_ID` / `GROUPED_LIST` / `GLOBAL_CONST`）、行/项数量及主键或分组方法名；
    - `config.list(table, page, pageSize, filterJson)`：
      - **形态 1（标准主键表，如 `ShopItemManager`）**：调用 `list()` 取得全部 `*Config` 元素；
      - **形态 2（分组列表表，如 `RandomGroupManager`）**：检测到 `list()` 元素本身是 `Collection` 时自动 `flatMap` 展平所有子集合；
      - **形态 3（全局常量表，`GlobalConst`）**：检测到无 `list()` 方法时，反射遍历其 `public static` 配置字段（排除 `xmlFileName`、`instance`），构造统一行对象 `{"key": fieldName, "type": simpleTypeName, "value": fieldValue}`；
      - `filterJson`（可选 JSON 对象）支持多字段精确等值或字符串包含匹配；非法/不存在的过滤字段名返回 `GmResult.fail(ErrorMsgEnum.request_parameter_error.ID, ...)`；
      - 分页保护：`page >= 1`（默认 1），`pageSize` 默认 `50`、最大硬上限 **`200`**（超限返回参数错误或按契约拒绝，保护包体积）。
    - `config.get(table, id, key)`：形态 1 先尝试 `getNullable(int)` 再兜底 `get(int)` 捕获空值返回 `config_data_not_found`；形态 2 查找单参 `get*List(int)` 返回该分组数组；形态 3 按字段名 `key` 返回单个常量项；找不到均返回 `ErrorMsgEnum.config_data_not_found.ID`。
  - **统一序列化**：`ConfigQueryService` 使用定制非贪婪字段级 Jackson 配置（`ANY` 字段可见、`NONE` getter 可见，输出 `int[]` / `int[][]` 为 JSON 数组、`Map` 为 JSON 对象，且输出固定携带 `schemaVersion`、`table`、`kind`、`total`、`page`、`pageSize`、`rows`）。

- **DC-06 协议目录与错误码自描述 `proto.catalog`（依据：`BR-04`, `AC-03`）[AUDIT-EXEMPT: BR-04 明确要求服务端导出自身协议元信息与 ErrorMsgEnum 字典供测试平台/未来测试 AI 自发现，不涉及正式线上玩家业务数据]** ：
  - `ProtoCatalogService`（`OPS_SAFE`）结合 `PbProtocol.idNameMap`、`PbProtocol.parsersMap`、`DispatcherImpl#getModuleHandlers()`、`BaseHandler#getRegisteredCmds()` 与 `ErrorMsgEnum.values()` 生成全服目录（携带 `schemaVersion = "1.0"`）：
    - 按高 8 位模块号（`msgId >>> 24`）分组；
    - 通过遍历 `DispatcherImpl#getModuleHandlers()` 获取每个 `BaseHandler#getRegisteredCmds()` 的已绑定 `Request` ID；配对响应时先查 `PbProtocol.idNameMap.containsKey(reqId + 1)` 且名称含 `"Response"` 才填入 `responseMsgId` 与 `responseMsgName`，否则置 `null`；同时收集该模块全部 `Push` 消息；
    - 通过 Protobuf `Parser.parsePartialFrom(new byte[0]).getDescriptorForType()` 动态递归展开请求/响应的字段结构为紧凑 JSON Schema（含字段名、Protobuf 类型、repeated/enum 枚举名与值，限制递归深度上限 `8` 防止潜在自引用栈溢出）；
    - 协议中文说明注释提取：若运行工作区存在源码/资源说明（如读取 `PbProtocol.java` 或预生成注解）则解析补充，无源码部署环境下平稳回退为空字符串 `""` 并仅记单次 `info` 日志，不得阻断目录生成；
    - 导出 `errorCodes` 列表：包含 `ErrorMsgEnum` 每个条目的 `id`、`name`、`desc`、`disconnect`。

- **DC-07 `BasePlayerModule.inspectState()` 与 `gm.inspect` 只读白盒契约（依据：`BR-05`, `EX-04`, `AC-04`）**：
  - 在 `BasePlayerModule` 新增 `public Object inspectState()`（默认通过字段级 `JsonUtil` 安全转树 `Map`/`JsonNode`，**绝不调用模块业务 getter**，显式跳过 `transient` 与 `Player` 引用防止循环引用）。
  - 含 `@JsonIgnore` 核心业务集合或 `alwaysStoreDataInStandaloneTable() == true` 的模块（`MailModule`、`FriendModule`、`BattleModule`、`InviteModule`、`AbstractItemNoStackModule`、`AttrModule`）覆写 `inspectState()`，只读返回内存状态 Map 副本（如 `mails`、`friends`/`applications`、`helpData`、已计算属性摘要等），禁止触发数据库写入、懒初始化创建或 `PlayerWriteGuard` 异常状态更改。
  - `gm.inspect`（`OPS_SAFE`）接收 `playerId`（0 时尝试取当前会话玩家）、`modules`（逗号分隔或 JSON 数组，空则汇总全模块摘要+指定详单大小保护）、`scope`（本期仅支持 `"player"`，若传入 `"global"` 返回清晰“预留待后续批次支持”说明与错误码 `gm_cmd_not_exist`/`unknown` 避免静默误解）。单模块 `inspectState()` 异常隔离为 `{"_inspectError": "..."}` 并在服务端日志 `warn` 保留异常对象，不影响其余模块观测。

### 3. `0x6f` 协议设计、字段核对表与兼容审查（`DC-08` ~ `DC-10`）

- **DC-08 `TestMsg.proto` 新增结构化 `0x6f` 协议与 Trace 关联字段预留（依据：`BR-06`, `AC-01`, `AC-05`）**：
  - 新增 5 对严格满足 `Request + 1 = Response`、全 `snake_case`、零 `map<K,V>` 的消息（避开 `6f000001`~`6f000091`）：
    1. `TestGmSchemaRequest_6f000100` (`string group_filter = 1;`) / `TestGmSchemaResponse_6f000101` (`string schema_version = 1; string schema_json = 2;`)
    2. `TestGmExecRequest_6f000102` (`string action = 1; string params_json = 2; int64 target_player_id = 3; string trace_id = 4;`) / `TestGmExecResponse_6f000103` (`string result_json = 1; int64 player_id = 2; int32 msg_id = 3; string msg_name = 4; int32 seq = 5; int64 timestamp_ms = 6; string trace_id = 7;`)
    3. `TestConfigQueryRequest_6f000104` (`string op = 1; string table = 2; int32 id = 3; int32 page = 4; int32 page_size = 5; string filter_json = 6;`) / `TestConfigQueryResponse_6f000105` (`string schema_version = 1; string result_json = 2;`)
    4. `TestProtoCatalogRequest_6f000106` (`int32 module_filter = 1; bool include_schemas = 2;`) / `TestProtoCatalogResponse_6f000107` (`string schema_version = 1; string catalog_json = 2;`)
    5. `TestInspectPlayerRequest_6f000108` (`int64 target_player_id = 1; repeated string modules = 2; string scope = 3;`) / `TestInspectPlayerResponse_6f000109` (`string schema_version = 1; string result_json = 2;`)
  - `TestGmExecResponse_6f000103` 的 `timestamp_ms` 必须使用 `DateUtil.currentTimeMillis()`，禁止 `System.currentTimeMillis()`；`trace_id` 优先透传请求值，为空则生成短 UUID 便于批次 C Trace 关联对齐。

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
| `6f000107.catalog_json` (#2) | `ProtoCatalogService` 生成目录与错误码 `[AUDIT-EXEMPT: BR-04 明确允许导出协议目录与 ErrorMsgEnum 给测试与调试控制台]` | 静态元信息目录 | `string`（含 `modules` 与 `errorCodes`） | 非生产测试端（禁止生产暴露） | 仅用于非生产 `0x6f` 测试 | 覆盖已绑定请求及全量 `ErrorMsgEnum` |
| `6f000108.target_player_id` (#1) | 指定被观测在线玩家 | 动态目标 ID | `int64`，`0` 取当前玩家 | 非生产 GameServer | 新增消息独立收发 | 离线返回 `player_not_online` |
| `6f000108.modules` (#2) | 可选指定观测模块简单类名列表 | 动态筛选列表 | `repeated string`，空则返回全量可观测模块 | 非生产 GameServer | 新增消息独立收发 | 未知模块明确标记或报参数错 |
| `6f000108.scope` (#3) | 观测作用域扩展位 | 动态枚举串 | `string`，空默认 `"player"`（`"global"` 预留未实现） | 非生产 GameServer | 预留扩展点 | 传入 `"global"` 返回清晰未支持提示 |
| `6f000109.schema_version` (#1) | `PlayerInspectService` 契约版本号 | 静态契约版本号 | `string` (`"1.0"`) | 非生产测试端 | 首次发布 `"1.0"` | 非空 |
| `6f000109.result_json` (#2) | `PlayerInspectService` 只读采集玩家内存态 | 动态内存态快照 | `string`（仅只读内存态，绝不落库） | 非生产测试端 | 新增消息独立收发 | 多次调用无副作用，含独立分表集合 |

#### 老协议修改五问（`proto-rules.md` §7：针对 `TestGmCmdRequest_6f000001` / `TestGmCmdResponse_6f000002`）
1. **为何改**：复用既有 `TestGmCmdRequest_6f000001` 以保留 `runtimeIdentity <nonce>` 探针及快捷文本 GM 解析，无需改动 `.proto` 字段编号与签名。
2. **字段来源**：沿用原 `cmd` 与 `debugInfo`（#1）。
3. **兼容性处理**：当 `cmd` 以 `runtimeIdentity` 开头或相等时，`debugInfo` 保持原节点身份 JSON 完全不变；普通文本 GM 时，`debugInfo` 写入结构化 `GmResult` JSON 字符串；结构不变化，新老调用方可无感解析或直接读取结构化 JSON。
4. **验证点**：`runtimeIdentity <nonce>` 回包字段与格式 100% 不变；含引号文本命令正确执行并返回 `GmResult` JSON。
5. **回滚点**：所有新协议位于 `6f000100+` 独立消息对，不复用任何旧协议编号。

- **DC-09 `simulationclient` 最小通用辅助契约（依据：`BR-07`, `AC-05`）**：
  - 在 `Client.java` 新增公共阻塞辅助方法：`public GmClientResult gm(String action, String jsonArgs)`（及 `gm(String action)` / `gm(String action, Map<String, Object> args)` 便捷重载，在 `ServerTestContext` / `ClientBaseScenarioTest` 提供透传封装），底层发送 `TestGmExecRequest_6f000102` 并阻塞等待 `TestGmExecResponse_6f000103`，将 `result_json` 解析为强类型轻量 DTO `GmClientResult`（含 `ok`、`errorCode`、`summary`、`data`、`traceId`、`elapsedMs`）。

### 4. 风险、兼容与性能契约（`DR-*`）

- **DR-01 `TestMsg.proto` 重新生成与既有 Handler 保护风险（依据：`BR-06`, `AC-01`）**：
  - 执行 `protocol.bat` 时须核对生成 diff，确认 `PbProtocolGenerator` 仅追加新测试命令 invoker 或只读更新 `TestMsg.java` / `PbProtocol.java`，不覆盖或丢失 `TestHandler.java` 中已有 `runtimeIdentity` 与业务测试处理方法。
- **DR-02 配置大表全量序列化与 WS 单帧内存冲击风险（依据：`EX-03`, `AC-03`）**：
  - `config.list` 对未知表先拦截后遍历；分页 `pageSize` 强制上限 `200`；字段序列化禁止使用深度循环 getter。
- **DR-03 只读 `gm.inspect` 对游戏业务状态污染风险（依据：`EX-04`, `AC-04`）**：
  - 默认 `BasePlayerModule#inspectState()` 通过禁用 getter 的字段级 `ObjectMapper` 提取状态，并在 `AttrModule`、`MailModule`、`FriendModule`、`BattleModule`、`InviteModule` 等模块显式覆写或返回只读视图副本；严禁触发懒加载建表、时间字段自愈或数据库 `update/insert`。
- **DR-04 未知线程异常与阻塞传播风险（依据：`EX-02`, `AC-04`）**：
  - 玩家队列提交使用合理超时（如 `10s`）并在失败时记录 `warn`/`error`（含异常对象与 `playerId`）转化为 `GmResult` 失败响应，不阻塞 Vert.x / Netty 网络线程。

### 5. 测试性与验收入口约束（`TW-*`）

- **TW-01 元测试强制门禁（依据：`BR-02`, `AC-02`）**：
  - 在 `game` 模块测试源新增纯单元测试，触发 Spring/包扫描或全量 `@Component` GM 实例注册后断言：1）每条注册动作拥有非空 `action`、`group`、`description`、`tier`；2）全部方法参数均存在显式名（`Parameter#isNamePresent()` 或 `@GmParam(name)` 非空，无 `arg0`）；3）`PRODUCTION` 裁剪目录中不含任何 `DEV_TEST_ONLY` 动作且调用被 `production_gm_not_allow` 拦截。
- **TW-02 纯单元测试覆验证点（依据：`AC-02`, `AC-03`, `AC-04`）**：
  - `GmCommandTokenizer` 引号、转义与未闭合引号异常测试；
  - `ConfigQueryService` 三形态配置表测试：单主键表（`ShopItemManager`）、嵌套分组列表表（`RandomGroupManager`）、静态常量表（`GlobalConst`）及分页上限/未知字段过滤/缺失 ID 错误测试；
  - `ProtoCatalogService` 验证 `Request + 1 = Response` 配对检验（含无对应 Response 置 null 边界）、递归深度保护、与 `ErrorMsgEnum` 字典完整导出；
  - `PlayerInspectService` 验证标准模块 + `MailModule`/`FriendModule`/`AttrModule` 覆写输出，以及连续 `inspect` 前后 `Player` 状态零变更、不调用业务 getter、不触发 DB 写操作。
- **TW-03 真实进程 WS `0x6f` 端到端与 `runtimeIdentity` 回归（依据：`BR-06`, `BR-07`, `AC-05`）**：
  - 使用 `Client#gm(action, jsonArgs)` 或同链路 `TestGm*Request_6f00010x` 与 `TestGmCmdRequest_6f000001` 在真实运行服务（或本地闭环环境）验证 `gm.schema`、`config.list`、`proto.catalog`、`gm.inspect`、普通 GM 执行及 `runtimeIdentity <nonce>` 探针（若仅运行单元测试环境无法起全服多进程，在实现与集成验证记录中真实标注线上跨进程验证范围，禁止离线伪造）。

---

## 三、 旧行为保护与 8 维差分矩阵（`LEGACY_EXTENSION` / `04_change_impact.json` 对齐）

因本批次重构既有 `GmRegistry` / `AbstractGm` 分发体系与 `TestHandler` / `GmHandler` 公共入口，以下列出涉及公共分发与切面行为的变化对照：

| 生命周期切面 | 状态 | 定位证据与保护结论 |
|---|---|---|
| `INIT` | `TOUCHED` | `GmDispatcher#init`（`@PostConstruct` 扫描 `@GmGroup`/`@GmAction` 并保留旧 `AbstractGm#register` 兼容注册）与 `TestHandler#inititialize`（非生产注册 `6f000100`~`6f000108`，移除 `1280` 线程池）；`RunMode.PRODUCTION` 下不注册 `0x6f` 测试与 `DEV_TEST_ONLY`。 |
| `QUERY` | `TOUCHED` | 新增 `gm.schema` / `config.*` / `proto.catalog` / `gm.inspect` 只读查询（`6f000100`~`6f000109`）；保留既有 `TestGmCmdRequest_6f000001` 对 `runtimeIdentity` 查询与 `GmHandler#playerInfo` 查询行为不变（`IDENTICAL_TO_LEGACY`）。 |
| `VALIDATE` | `TOUCHED` | 新增 `GmSecurityPolicy`（`RunMode` + `GmSecurityTier` 二次拦截）与 `GmDispatcher` 参数校验（`required` / 类型转换 / 玩家在线检查）；既有 `GmBaseHandler#checkExt` 生产 `isGm` 检查完整保留。 |
| `MUTATE` | `TOUCHED` | `GmDispatcher#dispatch` 将需修改玩家态的 GM 动作统一经 `Processor` + `PlayerWriteGuard` 串行路由；既有 `*Gm`（`ItemGm`、`PlayerGm`、`BattleGm` 等）业务修改逻辑保持原有效果；`MiscGm` 清理遗留阻塞文件测试代码。 |
| `PERSIST` | `INHERITED` | 本批次不新增持久化实体或手动写库调用，复用原有自动保存与 `PlayerWriteGuard` 生命周期；`gm.inspect` 严禁触发任何写库；`GmHandler` 既有持久化行为（`forbidAccount`/`gmSendMail`）原样继承。 |
| `RESET` | `N_A` | 本批次（批次 A）范围显式不含 `resetForTest()`、`gm.snapshot` 与 `flushAndColdReload`（按 `01_server_rules.md` 边界归入批次 C）。 |
| `SERIALIZE` | `TOUCHED` | 新增字段级 `JsonUtil` 视图提取（禁用 getter 触发副作用）、`ConfigQueryService` 三形态配置表 JSON 统一输出、`MailModule`/`FriendModule`/`AttrModule`/`BattleModule`/`InviteModule`/`AbstractItemNoStackModule` 覆写 `inspectState()` 导出可读副本。 |
| `COMPENSATE` | `N_A` | GM/白盒查询协议属于即时指令执行，无失败补偿重放或异步补发链路；重试由调用端直接重发请求，失败不产生部分写状态（`PlayerHelper` / 单玩家邮箱原子性保护）。 |

### 已有公共入口与兄弟键值登记（`behaviorVariants` 对齐）
- `runtimeIdentity`（`TestGmCmdRequest_6f000001`）：`IDENTICAL_TO_LEGACY`（探针 JSON 格式、在线校验与响应完全不变）。
- `legacyTextGm`（已有 `*Gm` 文本命令如 `item`、`tdlv`、`newday` 等）：`IDENTICAL_TO_LEGACY`（保留命令名与业务结果，仅补全注解元数据、支持带引号分词与结构化 `GmResult` JSON 填充到 `debugInfo`）。
- `structuredGmExec`（新增 `6f000102`、`gm.*`、`config.*`、`proto.catalog`、`gm.inspect`）：`INTENTIONAL_DIFF`（新增结构化协议与自描述元数据契约，遵循 `BR-02`~`BR-07`）。
- `gm0x77`（`GmHandler` `77000001`~`77000054`）：`IDENTICAL_TO_LEGACY`（保留既有全部运维协议行为与 `isGm` 校验，`tdLv` 等共享入口收敛走统一策略）。
- `legacyTest1280PoolAndMiscSsss`（`TestHandler.executorService` `1280` 池与 `MiscGm.ssss` 本地写文件）：`INTENTIONAL_DIFF`（依据 `BR-02.6` 显式清理历史废弃测试遗留代码）。

---

## 四、 已确认决策汇总与遗留风险

- **已确认方案取舍**：配置查询采用 `WatchServiceManager` 通用反射（兼容主键表、分组 Nested List、静态 `GlobalConst` 三形态），不手写表适配；`0x6f` 新增 `6f000100`~`6f000109` 结构化协议对而非强改已有 `TestGmCmdResponse_6f000002` 二进制格式，实现零破坏演进并预留批次 C Trace 字段。
- **遗留风险**：部分已有 `*Gm` 旧指令（如 `PlayerGm.huanfu`、`RankGm` 等）若涉及未标注的隐式副作用或阻塞，将在迁移补注解期间逐一核对是否需要标注 `sideEffects=true` 及归属 `DEV_TEST_ONLY`。