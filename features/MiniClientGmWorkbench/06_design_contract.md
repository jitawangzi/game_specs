# 架构与技术设计契约：`MiniClientGmWorkbench`（任务：`mini-client-gm-v1`）

> **关联需求契约**：[01_server_rules.md](01_server_rules.md)（`requirement` 门禁已 `APPROVED`，涵盖 `BR-01`~`BR-06`、`EX-01`~`EX-06`、`AC-01`~`AC-06`）。
> **调用模式（Invocation Mode）**：`INCREMENTAL / PUBLIC_ROUTING` —— 在 `GmAndTestPlatform`（批次 A~D）既有底座（`GmWebConsoleServer`、`ProtoCatalogService`、`GmDispatcher`、`PlayerInspectService`、`RequestTraceService`、`GmConsolePanelLoader`）之上进行无损增量扩展，新增分功能工作台与协议 Mini 客户端能力，零修改 `.proto` 文件。
> **强制工程规范**：所有服务端 Java 产物严格遵循 `.ai-workspace/context/coding-style.md`（全中文 JavaDoc 与关键意图注释、`@author shuyongqiang`、禁用 `import static`、禁用 `System.currentTimeMillis()` 统一使用 `DateUtil`、禁止吞异常必须 `log.warn`/`error` 并附 `Throwable`），对外 HTTP 字段核对遵循 `.ai-workspace/context/proto-rules.md` 第 7.2 节模板与 `GmResult` 既有命名基线。

---

## 1. 基础设施审计与能力复用清单（Reuse Mapping）

| 能力领域 | 既有基础设施与定位 | 本期复用/扩展方式 | 保护旧逻辑原则 |
|---|---|---|---|
| Web 控制台与鉴权 | `GmWebConsoleServer`（`cn.game.games.net.game.gm.web`） | 新增工作台 API 路由 `/gm-console/api/workbench/*` 与 `/gm-console/api/proto/invoke`，统一通过 `effectiveVertx.executeBlocking(..., false)` 调度 | 保留现有 `/bootstrap`、`/execute`、`/panels` 与 `17011` 端口互斥校验、`handleAuth` |
| 协议目录与 Schema | `ProtoCatalogService`（`cn.game.games.net.game.gm`） | 扩展解析 `.proto` 文件头注释、`//@MessageModule`、`//@Function`、`//@HandlerPackage`，复用 `collectRegisteredHandlerCmds()` / `BaseHandler#getRegisteredCmds()` | 保留 `listCatalog`、`describeMessage`、`resolvePairedResponseId` 既有签名与返回结构 |
| GM Schema 与动作执行 | `GmDispatcher` + `@GmGroup`/`@GmAction` | 按模块 Key / 前缀 / 关键字自动匹配模块专属快捷 GM 动作清单；工作台表单直接复用执行链 | 不修改现有 `@GmAction` 签名、`GmResult` 字段或 `0x6f`/`0x77` 行为 |
| 玩家只读自省 | `PlayerInspectService`（`PlayerInspectService.java:172`） | 直接复用既有 `public inspectSnapshot(...)`（或补充返回结构化 `Map` 的包级辅助），供协议执行前后 `withDiff=true` 状态对比 | 不改变 `gm.inspect` 只读语义与既有返回字段 |
| 状态 Diff 对比 | `OpsRepairService`（`game/src/main/java/cn/game/games/net/game/gm/repair/OpsRepairService.java`） | **提取共用工具类 `GmStateDiffUtil`** 供 `OpsRepairService#computeStateDiff` 与 `ProtocolSimulationService` 共享，禁止重复 Diff 逻辑 | 保留 `OpsRepairService` `{path, before, after}` 完全一致的 Diff 输出格式 |
| 请求追踪录制 | `RequestTraceService` + `GameBaseHandler` | 新增非生产隔离窗口方法 `beginForcedTrace` / `endForcedTrace`（内置 `ensureLogAppenderAttached()`），`GameBaseHandler` 感知外层已激活 Builder 时跳过重复开启/关闭 | 不影响现有 `gm.trace.start`/`stop`/`query` 全局环形录制开关 |
| 自定义面板加载 | `GmConsolePanelLoader`（`cn.game.games.net.game.gm.web`） | 按文件名/模块键匹配规则将磁盘热重载面板挂接到所属功能模块工作台 | 保持路径穿越防御正则 `^[a-zA-Z0-9_-]+\.html$` 与生产模式空列表约束 |
| 协议路由与连接管理 | `DispatcherImpl`、`Processor`、`PlayerManager`、`GameClientManager` | 在玩家虚拟线程邮箱内经 `DispatcherImpl#dispatch(client, protocol)` 走真实 Handler；同步加固 `GameClientManager`/`GameClient` 对空 `channel` 的 NPE 防护 | 不绕过 `GameBaseHandler#checkExt`（含 `GameClientState.IN_GAME` 与功能开关）及 `PlayerWriteGuard` |

---

## 2. 核心设计契约（`DC-*`）与设计决策（`DR-*`）

### DC-01 运行模式安全门禁与测试玩家会话支持（对应 BR-01, BR-05, EX-01, EX-04）

1. **生产模式硬阻断**：
   - `RunMode.PRODUCTION` 下，以下入口在校验参数与反序列化前即快速短路拒绝（返回 `ErrorMsgEnum.production_gm_not_allow`，`ok=false`）：
     - `POST /gm-console/api/proto/invoke`
     - `POST /gm-console/api/workbench/test-login`
   - `GET /gm-console/api/workbench/modules` 与 `GET /gm-console/api/bootstrap` 在 `PRODUCTION` 下返回 `simulationEnabled=false`、`modules` 中所有协议 `simulatable=false`、且 `GET /gm-console/api/workbench/players` 返回空列表与 `simulationEnabled=false`。
   - 所有新增 HTTP 路由统一位于 `GmWebConsoleServer` 既有 `router.route("/gm-console/*").handler(this::handleAuth)` 之下，完整继承 `gm.http.requireAuth` 与 `X-GM-Token` / `Authorization` 校验。

2. **脱敏在线玩家列表（`GET /gm-console/api/workbench/players`）**：
   - 仅当 `!RunMode.PRODUCTION` 时，遍历 `PlayerManager.getInstance().getAllPlayer().values()` 过滤 `p != null && !p.isIslogouting() && p.isOnline()`：
   - 仅返回最小调试摘要：`playerId`、`name`、`level`、`hasRealWsClient`（`p.getGameClient() != null && !(p.getGameClient() instanceof VirtualGameClient)`）、`isVirtualClient`，按 `playerId` 升序排列且上限 100 条（严禁暴露 `Account`、Token、IP、设备号等隐私字段）。

3. **非生产 `VirtualGameClient` 空通道防护与 `test-login` 异步登录契约（对应 EX-04）**：
   - **空通道（`ws == null`）全面防 NPE**：新增 `VirtualGameClient extends GameClient`（位于 `cn.game.games.net.game.gm.proto`），通过 `super(null)` 构造并显式设置 `sessionId`、`ip = "127.0.0.1"`、活跃标记及可重入响应监听器。同步加固既有多处直接解引用 `channel` 的入口：
     - `GameClient#toDetailString()`：增加 `channel == null` 分支，输出 `channel=virtual` 而不访问 `channel.remoteAddress()`；
     - `GameClient#close()`：增加 `if (channel != null) { channel.close(); }` 空保护；
     - `GameClientManager#removeGameClient(GameClient, LogoutType)`（`GameClientManager.java:86`）：增加 `if (gameClient.getChannel() != null) { connections.remove(gameClient.getChannel().binaryHandlerID()); }` 空保护，防止虚拟客户端登录失败、重连顶号、超时踢线或登出时触发 NPE。
   - **`POST /gm-console/api/workbench/test-login` 入参与完整异步等待契约**：
     - 请求参数：`playerId`（`long`，可选；优先复用已在线玩家）、`passportSessionId`（`String`，可选，触发账号登录链时使用）、`accountId`（`String`，可选）、`serverId`（`String`，可选）、`timeoutMs`（`int`，默认 `5000`，允许 `[1000, 15000]`）。
     - 若 `playerId > 0` 且 `PlayerManager.getInstance().getPlayer(playerId)` 已在线、未在登出且持有活跃 `GameClient`：直接返回 `{ ok: true, reused: true, ... }`（若为虚拟客户端并补齐 `GameClientState.IN_GAME`）。
     - 若需发起新建/重登链路：严禁未走正常登录链强拼残缺 `Player`！通过 `VirtualGameClient` 挂载**实例级登录结果异步回调**（`CompletableFuture<LoginCaptureOutcome>`，拦截 `PlayerLoginResponse_01000002` 与 `PlayerErrorPush_01000099`），通过 `DispatcherImpl` 派发真实 `PlayerLoginRequest_01000001`；Worker 线程 `CompletableFuture.get(timeoutMs, MILLISECONDS)` 阻塞等待 `PlayerHandler#login` 的 `AsyncUtils.await` + `Future.compose(...)` 异步链路完成：
       - 登录成功收到 `PlayerLoginResponse_01000002` 后，显式确保 `virtualClient.setState(GameClientState.IN_GAME)`（保障后续 `MailHandler#checkExt` 等 `IN_GAME` 校验通过），返回完整玩家信息与 `reused=false`；
       - 若 Login/DB 上下文未就绪、超时或收到登录失败推送，清理临时虚拟连接并明确返回 `ok=false` 与可控错误码（如 `player_not_exist` / `unknown` + `warnings`），绝不残留半残 `Player`。

---

## 2.2 全服 `.proto` 模块聚合与编解码（`DC-02` ~ `DC-03`）

### DC-02 全服 `.proto` 模块自动发现与功能工作台聚合（`FeatureWorkbenchService`，对应 BR-02, AC-02）

1. **`ProtoCatalogService` 模块头元数据扩展（T2 变更同步：严格 //@MessageModule 十六进制解析）**：
   - 复用现有 `.proto` 扫描流程（`protoSourceDir`），**仅收录显式声明 `//@MessageModule <hex>` 的 `.proto` 文件**（去除可选 `0x`/`0X` 后按十六进制 `Integer.parseInt(val, 16)` 解析，避免 `25` vs `0x25`、`37` vs `0x37` 等错位冲突；未声明 `//@MessageModule` 的文件如 `PlayerMsg`/`ServerMsg`/`GmMsg` 不生成游离模块）。
   - 在首个 `message`/`enum` 之前提取标题，按优先级：`//@File` > `@HandlerPackage`/`@MessageModule` 之前的非空业务注释（跳过 `//option` / `//import`）> `@MessageModule` 后首个独立模块概述行 > `//@Function` > `moduleKey`。
   - **DR-01 严格过滤语义**：缺失 `.proto` 源码目录或无任何 `//@MessageModule` 声明时返回空模块目录而非反推游离协议模块。

2. **`FeatureWorkbenchService` 模块聚合规则**：
   - **严格按 `ProtoFileMeta` 构建 `moduleMap`**：遍历 `PbProtocol.idNameMap`（按协议号升序）与 `ErrorMsgEnum` 时仅写入 `moduleMap.get((msgId >>> 24) & 0xFF)` 已命中的模块；每个 `Request` 同步附带 `comment` 与 `reqSchema` 供前端直接渲染动态表单；
   - 整合 `ProtoCatalogService`、`GmDispatcher.getInstance().getSchemaCatalog(runMode)` 与 `GmConsolePanelLoader.listPanels(runMode)`：
     - **精确 `registered` 判定**：使用 `BaseHandler#getRegisteredCmds()`（与 `ProtoCatalogService#collectRegisteredHandlerCmds()` 同一事实来源）精确判定具体 `Request` 协议号是否已绑定业务 `Invoker`（不能只看模块级的 `DispatcherImpl.getModuleHandlers()`）；
     - **不可模拟系统请求标记（EX-02）**：未绑定 `Invoker`（`!registered`）、或属于多阶段连接握手/心跳/跨服系统协议（`0x01000001` `PlayerLoginRequest`、`0x01000003` `PlayerCreateRequest`、`0x01000005` `PlayerHeartbeatRequest`、`0x01000007`、高 8 位 `0x7d` `ServerMsg`），统一标记 `simulatable=false` 与 `unsupportedReason`（其中登录请走专用 `/api/workbench/test-login`）；
     - 同步聚合 `pairedResponse`、`pushes`、按前缀/关键词匹配的 `errors`、`actions`（及跨模块 `commonActions`）、匹配面板 `matchedPanels` 与推断业务模块类名 `moduleClassHint`。

### DC-03 无依赖版本冲突的 Protobuf JSON 编解码器（`ProtoJsonCodec`，对应 BR-04, BR-05, EX-03）

- **DR-02 实现策略**：纯基于 `protobuf-java:3.12.2`（`Descriptors`/`Message`）与 Jackson `ObjectMapper` 实现 `fromJson` / `toMap`，规避 `pom.xml` 中 `protobuf-java-util:4.27.2` 跨版本冲突。
- **`fromJson(Parser<?> parser, Descriptor descriptor, Object payloadObj)`**：通过 `defaultInstance.newBuilderForType()` 构建具体强类型子类消息；支持 `snake_case` 与 `jsonName`（`camelCase`）；校验未知字段路径、`oneof` 互斥、`int32`/`uint32`/`int64`/`uint64` 范围与大数字符串、`enum` 名/值、`bytes` Base64、`repeated` 数组及 `map<K,V>` 两种形态。
- **`toMap(MessageOrBuilder message)`**：递归输出包含默认值的 `LinkedHashMap<String, Object>`，枚举输出规范名字符串，确保无损可读展示与往返。
---

### DC-04 玩家虚拟线程无侵入协议模拟与双通道捕获（`ProtocolSimulationService` + `GameClient` Hook，对应 BR-05, EX-02, EX-04, EX-05, EX-06）

1. **双通道无侵入捕获点与序号/限流隔离（`DR-03`）**：
   - **权威单一发送收口（`GameClient#sendProtocol(int msgId, int seq, byte[] data, int errorCode, boolean recored)` 最前端）**：
     - 将捕获拦截点统一置于 `GameClient#sendProtocol(int msgId, int seq, byte[] data, int errorCode, boolean recored)`（`GameClient.java:171`）方法最前端（**严格在 `isActive()`、`RequestTiming` 埋点以及 `recentMessages` 缓存写入之前**），确保无论 Handler 通过 `client.sendProtocol(...)` 还是 `player.getGameClient().sendProtocol(...)`，或通过 `Player#handleException` / `BaseHandler` 触发，均只经此唯一出口且绝不因多重载调用而重复捕获，同时在 `ws == null` 时不会因 `isActive()` 返回 false 而漏捕；
     - 处于非生产且 `ACTIVE_CAPTURE.get()` 非空并 `session.matchesClient(this)` 时：
       1. 构造捕获包 `{ index, msgId, msgIdHex, msgName, seq, errorCode, payload }`（优先复用同一线程上下文保留的原 `Message` 避免重复反序列化，否则通过 `PbProtocol` 解析）追加至 `session.capturedPackets`；
       2. **绝不写入 `recentMessages` 与 `RequestTiming`**：即使 `mirrorToRealClient=true`，捕获窗口内也不污染真实连接的 `recentMessages` 重放缓存；
       3. `!mirrorToRealClient` 时直接返回 `true` 抑制向真实 WebSocket `channel` 写入任何帧，且不关闭连接；`mirrorToRealClient=true` 时仅在 `channel != null && channel.writeBinaryMessage` 安全条件下同步写入真端（`VirtualGameClient` 无 `channel` 则安全跳过）。
   - **接收端 `GameClient#needProcess(IProtocol<?>)` 序号与限流隔离（`GameClient.java:353-398`）**：
     - `BaseHandler#dispatch` 必调 `client.needProcess(protocol)`；若不处理，传入 `seq=0` 会静默丢包，传入大 `seq` 会改写 `this.curMessageSeq` 导致真端后续包被丢弃，或触发每秒 10 包限流。
     - 故在 `GameClient#needProcess(IProtocol<?>)` 最前端增加判定：**非生产且 `ACTIVE_CAPTURE.get()` 非空并匹配当前客户端时，跳过 `packetMaxCountPerSecond` 限流、`recentMessages` 检查与 `curMessageSeq` 校验/修改，直接返回 `true`**。模拟窗口结束后真端 `curMessageSeq`、限流计数器与 `recentMessages` 均保持原样零污染。
   - **`ThreadLocal` 与异步回调型 Handler 边界**：
     - 同步及 `AsyncUtils.await(...)` 虚拟线程 Handler 始终绑定在同一 JDK 21 虚拟 `Thread`，`ACTIVE_CAPTURE` 与 `finally` 解绑天然隔离单次调用且不影响并行其它线程发送；
     - 针对历史 `Future.compose/onSuccess` 异步回调型 Handler（如 `PlayerHandler#rename`，非多阶段登录/创建类其余少数异步接口）：当 `dispatcher.dispatch` 返回后 `capturedPackets` 为空且无异常抛出时，结果保留 `ok=true` 并在 `warnings` 明确提示：`"本次请求未在同步分发窗口内捕获到回包，若目标协议采用异步Future回调则实际响应与Diff可能延迟发生"`，避免用户误判已完整观测异步延迟副作用。

2. **单协议模拟执行链（`ProtocolSimulationService#invoke(ProtoInvokeRequest req)`）**：
   - 前置校验（生产态硬阻断 -> 协议存在性与 `simulatable` 白名单 -> `ProtoJsonCodec.fromJson` 构造强类型请求 -> `PlayerManager` 在线/`!isIslogouting()`/`GameClient.isActive()` 检查）；
   - 投递 `Processor.process(playerId, runnable)` 在目标玩家虚拟线程邮箱内执行并等待 `CompletableFuture.get(timeoutMs, MILLISECONDS)`（默认 `5000`，范围 `[500, 30000]`）；
   - **`withDiff=true` 模块过滤防误伤**：若请求未显式指定 `diffModules`，则仅当推断的 `moduleClassHint` 真实存在于 `player.getModules()` 键集（区分/兼容标准简名）时才限定该模块做快照；若推断名不存在（如 `TestMsg` 无 `TestModule`）或未命中，降级为全模块快照并附 `warnings`，绝不触发 `PlayerInspectService` 的 `unknownModules` 参数失败；
   - **嵌套 `finally` 无条件按序清理**：`GameClient.endThreadLocalCapture()` -> `RequestTraceService.endForcedTrace` -> `afterModules` Diff 计算；
   - **回包与错误独立归类（`EX-05`）**：
     - 优先提取 `pairedResponseId`（或首个 `*Response_*`）设为主 `response`；
     - **无论主 `response` 是否存在，只要捕获到 `PlayerErrorPush_01000099`，均独立填充 `errorPush` 字段**（不归入普通 `pushes` 避免冗余重复）；其余伴随包按时序归入 `pushes`；
     - 综合解析 `errorCode`（`response.errorCode != 0 ? response.errorCode : errorPushOrPacketNonZeroErrorCode`）并映射 `ErrorMsgEnum` 的 `errorName`/`errorDesc`，业务失败仍以 HTTP 200 返回完整结构化 `ProtoInvokeResult`（`ok=false`）。

---

### DC-05 `RequestTraceService` 强录扩展、`GameBaseHandler` 防重入与 `GmStateDiffUtil` 提取（对应 BR-06, EX-06）

1. **`RequestTraceService` 扩展**：新增 `beginForcedTrace(long playerId, int msgId, String msgName, int seq)`（非生产下先调 `ensureLogAppenderAttached()` 确保未开全局录制时也能抓 `ERROR` 日志，再创建并绑定 `currentBuilder` ThreadLocal，绝不更改 `enabled`/`filterPlayerId`）与 `endForcedTrace(TraceBuilder builder, int errorCode)`（清理 `currentBuilder`；若 `isRecording(playerId)` 本身为真顺带入全局环形缓冲，否则只返回给模拟调用方）。
2. **`GameBaseHandler#dispatch` 兼容**：检测到进入时 `RequestTraceService.getInstance().getCurrentBuilder() != null` 时置 `ownsTrace=false`，跳过内层重复 `beginTrace`/`endTrace`。
3. **`GmStateDiffUtil` 提取复用**：将 `OpsRepairService#computeStateDiff` 抽出为 `cn.game.games.net.game.gm.GmStateDiffUtil`，`computeFlatDiff` 保持原 `{path, before, after}` 供 `OpsRepairService` 复用，`computeNestedDiff` 递归展开点分路径供协议 `withDiff=true` 使用。

---

### DC-06 Web 控制台路由扩展与分功能前端工作台（对应 BR-02, BR-03, BR-04, BR-06, AC-05）

1. **新增 HTTP 路由与线程调度（`GmWebConsoleServer`）**：
   - `GET /gm-console/api/workbench/modules` -> 通过 **`effectiveVertx.executeBlocking(..., false)`** 调用 `FeatureWorkbenchService.buildCatalog(keyword)`，防止 `.proto` IO 与目录组装阻塞 EventLoop；
   - `GET /gm-console/api/workbench/players` -> 通过 **`effectiveVertx.executeBlocking(..., false)`** 读取在线脱敏玩家摘要；
   - `POST /gm-console/api/proto/invoke` -> EventLoop 读取 JSON 请求体后通过 **`effectiveVertx.executeBlocking(..., false)`** 在 Worker 线程执行 `ProtocolSimulationService.invoke(...)` 阻塞等待，结束后统一 `sendJson` 写回；
   - `POST /gm-console/api/workbench/test-login` -> EventLoop 读取 JSON 参数后通过 **`effectiveVertx.executeBlocking(..., false)`** 执行虚拟登录阻塞等待与回写；
   - `GET /gm-console/workbench.js` -> 静态 JS 资源服务（与 `index.html` 协同，零构建依赖）。
2. **前端工作台、业务测试台与 `window.GmConsole` SDK v2**：
   - **视角分离与 Hash 路由**：`#/panels` 与 `#/panel/<file>` 对应面向 QA 与开发复现共用的「业务测试台」（按 `GmConsolePanelLoader` 解析的 `<!-- @gm-panel {...} -->` 元数据按 `category` 分组呈现独立玩法测试页，解耦 `.proto` 合并模块）；`#/home` 与 `#/module/<id>` 对应纯开发向「功能协议工作台」（模块导航、关联业务测试页 `matchedPanels` 跳转、动态 Protobuf Schema 表单、表单↔JSON 双向同步、`localStorage` 历史模板、`Response`/`Push`/`Trace`/`Diff` 与导出 `curl`/`Java`）；
   - **共享上下文、全局快捷抽屉与 SDK v2**：`window.GmConsole` 统一提供玩家上下文（`getSelectedPlayerId`/`setSelectedPlayerId`/`requirePlayerId`/`onPlayerChange`/`openTestLogin`）、真实协议模拟（`invokeProto`）、GM 与高频原语（`executeAction`/`inspectPlayer`/`resetModules`/`addResource`/`delResource`/`setResource`/`setPlayerLevel`/`setVipLevel`/`openAllFunc`/`setMainStage`/`saveSnapshot`/`restoreSnapshot`/`flushAndColdReload`/`queryConfigList`/`offsetTime`/`newDay`/`seedRng`）以及全局右侧「⚡ 快捷 GM」抽屉与底部可折叠「开发者诊断抽屉」；后端同步补齐 `item.set`、`player.setLevel`（支持 `nearLevelUp=true` 将当前经验设为当前等级最大经验 - 1）、`player.setVip`（同支持 `nearLevelUp=true`）、`player.openAllFunc`（调用 `FuncModule#gmUnlockAllFuncs` 正常触发 `FuncOpen` 事件）；
   - **主题与标杆产物**：通过 `:root[data-theme]` 语义 CSS 变量支持 `dark`/`light-day`/`light-warm` 三套主题并在 `html`/`body` 同步背景与 `color-scheme`；沉淀自建 Skill 真源 `.ai-workspace/skills/feature-test-panel-generator/SKILL.md`、首个商店业务测试页 `gm-console/panels/shop.html` 与通用工具箱 `gm-console/panels/common_toolbox.html`。

---

## 3. 对外 HTTP 接口字段设计核对表（参照 `.ai-workspace/context/proto-rules.md` 第 7.2 节与 `GmResult` 基线）

> **说明**：本期零改动 `.proto` 业务协议；既有 `GmWebConsoleServer` 与 `GmResult` JSON 契约已统一使用 `camelCase`（`schemaVersion`、`errorCode`、`elapsedMs`、`traceId`、`dryRun`、`diff`）。下表严格按 `proto-rules.md` §7.2 模板逐字段列明所有新增 HTTP 端点字段，其中 `request` / `response` / `pushes[].payload` 内嵌消息键保持对应 `.proto` 定义字段名，符合 §3.2/§3.4/§3.5/§7 兼容原则。

| 端点与方向 / 字段名 | 来源与权威方 | 静态或动态 | 类型 / 单位 / 缺省含义 | 接收方与权限 | 兼容 / 发布顺序 | 验证断言 |
|---|---|---|---|---|---|---|
| `GET /modules` Resp: `schemaVersion` | 服务端常量（对齐 `GmResult`） | 静态 | `string`；固定 `"1.0"` | Web 工作台 / AI；同 GM 鉴权 | 新增只读端点，不改 `/bootstrap` | 恒等于 `"1.0"` |
| `GET /modules` Resp: `runMode` | `GmSecurityPolicy.currentRunMode()` | 动态配置 | `string`；枚举名（`DEV`/`TEST`/`PRODUCTION` 等） | 同上 | 同上 | 与 JVM 当前 `RunMode` 一致 |
| `GET /modules` Resp: `simulationEnabled` | `!currentRunMode().isProduction()` | 动态 | `boolean`；`PRODUCTION` 恒 `false` | 同上 | 同上 | `PRODUCTION` 为 `false`，`DEV/TEST` 为 `true` |
| `GET /modules` Resp: `modules` | `FeatureWorkbenchService` 聚合 | 动态目录 | `object[]`；每项含 `moduleId`/`moduleIdHex`/`moduleKey`/`title`/`functionName`/`moduleClassHint`/`requests`/`pushes`/`errors`/`actions`/`matchedPanels` | 同上 | 新增包装结构，不影响旧 `proto.catalog` | 自动覆盖代表模块，无重名键 |
| `GET /modules` Resp: `commonActions` | `FeatureWorkbenchService` 双键（`id` / `action`）通用辅助过滤 | 动态配置 | `object[]`；跨模块共用动作定义列表（`time.*`/`gm.inspect`/`gm.trace.*`/`gm.resetModule`） | 同上 | 同上 | 生产模式物理剔除 `DEV_TEST_ONLY` |
| `GET /players` Resp: `simulationEnabled` | `!currentRunMode().isProduction()` | 动态 | `boolean`；`PRODUCTION` 恒 `false` | Web 工作台；同 GM 鉴权 | 新增只读端点 | `PRODUCTION` 必为 `false` |
| `GET /players` Resp: `players` | `PlayerManager.getAllPlayer()` 脱敏投影 | 动态运行时 | `object[]`；每项仅含 `playerId`/`name`/`level`/`hasRealWsClient`/`isVirtualClient`，空表示无在线玩家，上限 100 | 同上（生产返回空列表） | 仅新增读接口 | 不含 `Account`/IP/Token 隐私字段，生产恒空 |
| `POST /proto/invoke` Req: `playerId` | 调用方指定目标在线玩家 ID | 动态输入 | `long`；必填，`>0` | 服务端校验；非生产且已过 GM 鉴权 | 新增端点 | `<=0` 或离线/`islogouting` 直接拒绝 |
| `POST /proto/invoke` Req: `msgId` | 调用方指定协议号（与 `msgName` 二选一） | 静态/输入 | `int \| string`（支持十进制或 `"0x..."`）；可选为空 | 服务端校验（校验属已注册且可模拟 `Request`） | 同上 | 未知/Response/Push/未注册/系统握手协议拒绝 |
| `POST /proto/invoke` Req: `msgName` | 调用方指定 `PbProtocol` 消息名 | 静态/输入 | `string`；与 `msgId` 二选一必填 | 同上 | 同上 | 同时传且不一致时报错拒绝 |
| `POST /proto/invoke` Req: `payload` | 调用方录入表单或 JSON 载荷 | 动态输入 | `object \| string`；默认空对象 `{}` | 服务端经 `ProtoJsonCodec` 严格解析校验 | 同上 | 非法字段/枚举/范围溢出报错并返回路径 |
| `POST /proto/invoke` Req: `seq` | 调用方可选序号 | 动态输入 | `int`；默认自增或 `1`，不影响真端 `curMessageSeq` | 服务端捕获上下文 | 同上 | 原封不动回显于 `request.seq` 且不改真端序号 |
| `POST /proto/invoke` Req: `withTrace` | 调用方追踪开关 | 动态输入 | `boolean`；缺省 `true` | 非生产测试工作台 / AI | 同上 | `false` 时 `trace=null`，`true` 不改全局 Trace 开关 |
| `POST /proto/invoke` Req: `withDiff` | 调用方前后差异开关 | 动态输入 | `boolean`；缺省 `false` | 同上 | 同上 | `true` 时采集同线程前后模块 Diff |
| `POST /proto/invoke` Req: `diffModules` | 调用方限定比对模块清单 | 动态输入 | `string[]`；缺省空（自动按有效模块名过滤或全模块回退） | 同上 | 同上 | 不因无对应模块名报错失败 |
| `POST /proto/invoke` Req: `mirrorToRealClient` | 调用方真端同步开关 | 动态输入 | `boolean`；缺省 `false` | 非生产联合调试 | 同上 | `false` 抑制 WS 写入；`true` 捕获与真端双发 |
| `POST /proto/invoke` Req: `timeoutMs` | 调用方邮箱同步等待上限 | 动态输入 | `int`（毫秒）；缺省 `5000`，强制钳制 `[500, 30000]` | 服务端执行调度器 | 同上 | 超时安全中断等待并返回可控失败 |
| `POST /proto/invoke` Resp: `schemaVersion` | 服务端常量 | 静态 | `string`；固定 `"1.0"` | 调用方 | 同上 | 恒等于 `"1.0"` |
| `POST /proto/invoke` Resp: `ok` | `invokeException == null && errorCode == 0` | 动态结果 | `boolean`；业务失败或系统校验失败均为 `false` | 调用方 | 业务错保持 HTTP 200 返回 | 正常回包 `errorCode==0` 为 `true`，否则 `false` |
| `POST /proto/invoke` Resp: `playerId` | 校验后的目标 `playerId` | 动态 | `long`；与请求一致 | 调用方 | 同上 | 与目标 `player.getPlayerId()` 一致 |
| `POST /proto/invoke` Resp: `elapsedMs` | 服务端邮箱执行耗时（ms） | 动态 | `long`；`>=0`（毫秒） | 调用方 | 同上 | 非负整数 |
| `POST /proto/invoke` Resp: `request` | 规范化入站请求镜像 | 动态 | `object`；`{msgId, msgIdHex, msgName, seq, payload}` | 调用方 | 同上 | 准确回显解析后消息元信息与 JSON |
| `POST /proto/invoke` Resp: `response` | 捕获到的配对主 `Response` 包 | 动态 | `object \| null`；`{msgId, msgIdHex, msgName, seq, errorCode, payload}`，无同步主响应时为 `null` | 调用方 | 同上 | 主回包载荷与 Handler 发出完全一致 |
| `POST /proto/invoke` Resp: `errorCode` / `errorName` / `errorDesc` | 捕获响应/推送/异常码及 `ErrorMsgEnum` 映射 | 动态 | `int` / `string` / `string`；`0` / `"ok"` / `"成功"` 为无错默认值 | 调用方 | 同上 | `LogicException` 错误码与枚举名/中文描述严格匹配 |
| `POST /proto/invoke` Resp: `errorPush` | 捕获到的 `PlayerErrorPush_01000099` | 动态 | `object \| null`；无错误推送时为 `null` | 调用方 | 同上 | 独立提取，不因存在其他包被吞 |
| `POST /proto/invoke` Resp: `pushes` | 执行窗口伴随下发推送有序集合 | 动态增量 | `object[]`；空列表表示无伴随推送，有序保持发射次序 `{index,msgId,msgIdHex,msgName,errorCode,payload}` | 调用方 | 同上 | 不丢包、不重复、按发射顺序排列 |
| `POST /proto/invoke` Resp: `trace` | `RequestTraceService.TraceRecord` | 动态 | `object \| null`；含 `traceId`/`resources`/`errors`/`elapsedMs`，`withTrace=false` 时为 `null` | 调用方 | 复用既有 `TraceRecord` | 捕获资源增减与 `ERROR` 栈且不改全局录制状态 |
| `POST /proto/invoke` Resp: `diff` | `GmStateDiffUtil.computeNestedDiff` | 动态 | `object[] \| null`；`withDiff=false` 时为 `null`，开启无变化为空 `[]`，变化项为 `{path,before,after}` | 调用方 | 复用 `GmResult.diff` 语义 | 精确反映模块数值变更，不修改真实状态 |
| `POST /proto/invoke` Resp: `warnings` | 服务端非致命提示（含异步未捕获等） | 动态 | `string[]`；空列表表示无告警 | 调用方 | 复用 `GmResult.warnings` | 异步无同步回包时给出明确提醒 |
| `POST /workbench/test-login` Req: `playerId` / `passportSessionId` / `accountId` / `serverId` / `timeoutMs` | 调用方测试登录参数 | 动态输入 | `long`（可选）/ `string`（可选）/ `string`（可选）/ `string`（可选）/ `int`（默认 `5000`，`[1000,15000]`） | 非生产工作台；过 GM 鉴权 | 新增非生产辅助接口 | `PRODUCTION` 硬拒，不强建半残 `Player` |
| `POST /workbench/test-login` Resp: `ok` / `reused` / `playerId` / `name` / `level` / `isVirtualClient` / `errorCode` / `errorName` / `errorDesc` / `warnings` | 真实在线玩家复用或 `VirtualGameClient` 登录结果 | 动态结果 | `boolean` / `boolean` / `long` / `string` / `int` / `boolean` / `int` / `string` / `string` / `string[]` | 调用方 | 同上 | 成功时 `GameClientState.IN_GAME` 且进 `PlayerManager` |
| `GET /workbench/goods-catalog` Req/Resp: `typeId` / `keyword` / `limit` → `categories[]` / `items[]` | `GoodsCatalogService`（`Asset` 枚举与各 `GoodsTypeEnum` 配表管理器只读聚合） | 动态查询 | `typeId` 为空返回 15 个物品大类摘要（含 `count`/`supportsSet`/`supportsDel`）；指定 `typeId` 返回排序后的条目 `{id,name,subType,quality,qualityName,canSet,canDel,note}` | 非生产快捷 GM 抽屉、常用工具箱与业务测试页（经 `window.GmConsole.getGoodsCatalog`）；过 GM 鉴权 | 新增非生产只读目录接口 | `PRODUCTION` 短路返回 `simulationEnabled=false` 与空数组；经验类资产与自动开启道具准确标记 `canSet=false` |
| `POST /proto/invoke-concurrent` | `ProtocolSimulationService#invokeConcurrent` | 动态突发 | `{playerId,msgId/msgName,payload,concurrency(2..20)}` → `{ok,successCount,failCount,errorCodeCounts,attempts[],aggregateDiff[],warnings[]}` | 工作台 `⚡ 并发连发测防刷` 与 `GmConsole.invokeProtoConcurrent` | 新增非生产并发幂等测试端点 | `PRODUCTION` 硬拒 `production_gm_not_allow`；并发后计算全量状态净变化 |
| `GET/POST /ops/*` | `GmAuditLogService`、`ServerDiagnosticsService`、`OpsPlayerQueryService`、`ConfigHealthService`、`CrossClusterDiagnosticsService` | 动态读写分层 | `/ops/health`、`/ops/audit`、`/ops/players/search`、`/ops/players/:id/detail`、`/ops/config/summary`、`/ops/config/validate`、`/ops/cluster` 需 `READONLY+`；`/ops/players/:id/mail` 需 `OPERATOR+`；`/ops/config/reload` 需 `ADMIN`；`/ops/cluster/action`、`/proto/invoke*`、`/workbench/test-login`、`/workbench/acceptance/run` 需 `ADMIN`（非生产） | 控制台顶部 `🛡️ 运维诊断` 标签页与 `config_center.html` | 新增 RBAC 鉴权与 JSONL 审计闭环 | 缺失 Token 返回 401、低权/未注册指令返回 403、畸形 JSON 返回 400 并记审计；离线检索按运行模式分流（`PRODUCTION` 仅精确查，非生产全库轻量模糊查，不拉 `modules` BLOB） |

---

## 4. 旧行为保护与 8 维差分矩阵（配合 `04_change_impact.json`）

| 维度 | 涉及切面与对象 | 保护结论 | 说明与依据 |
|---|---|---|---|
| ① 初始化（`INIT`） | `ProtoCatalogService`、`Player`、`GmWebConsoleServer` | `TOUCHED` | 扩展 `.proto` 文件头注释解析与新路由挂载；`test-login` 仅走真实 `PlayerHandler#login` 初始化链，禁止制造半残 `Player` |
| ② 查询展示（`QUERY`） | `/bootstrap`、`/execute`、`/panels`、`gm.inspect`、`FeatureWorkbenchService` | `TOUCHED` | 既有端点行为与签名完全保留；新增只读 `/workbench/modules`、`/workbench/players` 均经 `executeBlocking` 执行 |
| ③ 通用校验（`VALIDATE`） | `RunMode` 鉴权、`GameClient#needProcess`、`GameBaseHandler#checkExt`、`ProtoJsonCodec` | `TOUCHED` | 模拟捕获窗口内 `needProcess` 豁免序号/限流；前置硬拦生产环境/离线玩家/禁用系统协议/非法字段值；保留 `IN_GAME` 与 `isFuncOpen` |
| ④ 业务变更（`MUTATE`） | `DispatcherImpl#dispatch`、各模块 Handler | `INHERITED` | 不旁路业务写逻辑，经 `Processor` 在玩家单线程邮箱执行原 Handler |
| ⑤ 持久化与审计（`PERSIST`） | `BasePlayerModule`、`OpsRepairService`、`GmStateDiffUtil` | `INHERITED` | 复用既有定时保存链路；`OpsRepairService` 改调 `GmStateDiffUtil` 保持审计 Diff 零差异 |
| ⑥ 重置（`RESET`） | `gm.resetModule`、`time.reset`、`RequestTraceService` | `INHERITED` | 快捷重置直接复用 `GmDispatcher` 原动作；隔离 Trace 不改全局开关 |
| ⑦ 序列化与网络包（`SERIALIZE`） | `GameClient#sendProtocol`、`GameClient#toDetailString`/`close`、`GameClientManager#removeGameClient`、`ProtoJsonCodec` | `TOUCHED` | 单一发送收口在 `isActive()`/`recentMessages` 前完成 ThreadLocal 捕获，补充 `channel == null` 空保护 |
| ⑧ 异常恢复与清理（`COMPENSATE`） | 探针/Trace 清理、`LogicException` 处理、异步回调边界 | `TOUCHED` | 嵌套 `finally` 无条件卸载 `ACTIVE_CAPTURE` 与 `TraceBuilder`；非零业务错结构化返回；异步无回包给出明确 `warnings` |

---

## 5. 测试性与风险评审（Stage 4 QA 输入）

### 5.1 状态迁移图（Protocol Capture Lifecycle）
`[IDLE: ACTIVE_CAPTURE=null]` --(前置校验失败)--> `[FAST_FAIL: 立即返回]`；校验通过入玩家邮箱 --> `[MAILBOX_RUNNING: needProcess直放 + (beforeDiff) + (forcedTrace) + bind(ACTIVE_CAPTURE)]` --(正常回包/Push)--> `[CAPTURED: 单收口收集且不写recentMessages]` / --(LogicException或非零错误码)--> `[CAPTURED_ERROR]` / --(异步回调未在同步窗口回包)--> `[CAPTURED_EMPTY_WARN]` / --(未捕获异常/超时)--> `[FAILED]` --> 嵌套 `finally` 必达 `[CLEANED: unbind ACTIVE_CAPTURE -> endForcedTrace -> (afterDiff) -> 恢复 IDLE，真端curMessageSeq与限流零污染]`。

### 5.2 顶层设计决策（`DR-*`）

- **DR-01 严格按 `.proto` 中 `//@MessageModule`（16 进制）建表（对应 BR-02, EX-02，T2 变更同步）**：按用户明确约定，工作台模块目录严格以显式声明了 `//@MessageModule` 的 `.proto` 为准并按十六进制解析，不再对无注解文件或散落协议反向推断模块；前端表格下发完整 `reqSchema` 并修复枚举/数组/`map`/动态 cURL。
- **DR-02 自研轻量 `ProtoJsonCodec` 规避跨大版本依赖冲突（对应 BR-04, EX-03）**：`pom.xml` 存在 `protobuf-java-util:4.27.2` 与 `protobuf-java:3.12.2` 混用；故采用 `protobuf-java:3.12.2` 原生 `Descriptors`/`Message` API + Jackson `ObjectMapper` 实现双向转换与路径级报错。
- **DR-03 `GameClient` 单收口捕获、`needProcess` 绕行与异步回调边界（对应 BR-05, EX-05, EX-06）**：在 `sendProtocol(int,int,byte[],int,boolean)` 最前端单点捕获且跳过 `recentMessages`，并在 `needProcess` 对捕获窗口直通放行，杜绝 `seq` 改写、每秒 10 包误限流与重复抓包；对非 `AsyncUtils.await` 的 `Future.compose` 异步 Handler 若未在同步窗口捕获到回包则明确输出 `warnings`，多阶段 `0x01000001` 登录由专用 `/workbench/test-login` 实例级 Future 等待 `PlayerLoginResponse_01000002` 后设置 `GameClientState.IN_GAME`。
- **DR-04 独立请求级 `Trace`、`executeBlocking` 与共享 `GmStateDiffUtil`（对应 BR-06, EX-06）**：`RequestTraceService#beginForcedTrace` 必调 `ensureLogAppenderAttached()`；`GameBaseHandler` 检测已有外层 Builder 时防重入；`GmStateDiffUtil` 抽离复用确保 `OpsRepairService` 审计无差；新增阻塞型 HTTP 路由统一经 `effectiveVertx.executeBlocking(..., false)` 运行防止 EventLoop 卡死。

### 5.3 可测试性与清理工作台约束（`TW-*`）

- **TW-01 `ProtocolSimulationService` 依赖注入与无全服单测入口（对应 AC-01, AC-03, AC-04）**：构造器支持注入测试 `Processor`、`Dispatcher` 与 `ProtoCatalogService`，配合 `VirtualGameClient`（`IN_GAME` 状态）免 DB/Redis/ZK 完整测试双路径发包、`needProcess` 序号免疫、`ErrorPush`、Trace 与 Diff。
- **TW-02 真端零污染与帧拦截对比测试契约（对应 BR-05, AC-03）**：单测构造带真发送计数、`curMessageSeq`、限流统计与 `recentMessages` 观测的 `GameClient` 测试子类，断言 `mirrorToRealClient=false/true` 前后真端 `curMessageSeq`、限流计数、`recentMessages` 完全不变，且结束捕获取消后真端包正常发送。
- **TW-03 测试玩家/探针/通道清理断言（对应 EX-04, EX-06, AC-04）**：每条测试在 `@AfterEach`/`finally` 验证 `GameClient` ThreadLocal 捕获已清、`RequestTraceService.getCurrentBuilder() == null`、全局 `enabled` 未被篡改、`GameClientManager#removeGameClient` 可无 NPE 清理 `VirtualGameClient`。
- **TW-04 Web 控制台非阻塞 HTTP 与兼容验证（对应 AC-01, AC-02, AC-05）**：在非 `17011` 随机端口验证所有新旧 HTTP 端点返回结构、`executeBlocking` 并发不阻塞、`PRODUCTION` 硬阻断与 `X-GM-Token` 鉴权拦截。

### 5.4 计划变更文件汇总（Stage 5 实现期同步写入 `04_change_impact.json`）

- 修改服务端文件：`GameClient.java`、`GameClientManager.java`、`GameBaseHandler.java`、`ProtoCatalogService.java`、`RequestTraceService.java`、`PlayerInspectService.java`、`PlayerSnapshotService.java`、`PlayerActivityManager.java`、`GmAction.java`、`GmActionSchema.java`、`GmSecurityPolicy.java`、`GmDispatcher.java`、`GmHandler.java`、`VirtualClockService.java`、`ConfigGm.java`、`BattleGm.java`、`HeroGm.java`、`ItemGm.java`、`WatchServiceManager.java`、`PlayerDataMapper.java`、`PlayerDataMapper.xml`、`game/src/main/java/cn/game/games/net/game/gm/repair/OpsRepairService.java`、`GmWebConsoleServer.java`、`FeatureWorkbenchService.java`
- 新增服务端类：`GmStateDiffUtil.java`、`GmRole.java`、`GmAuthPrincipal.java`、`GmAuditLogService.java`（`cn.game.games.net.game.gm`）、`ActivityGm.java`（`cn.game.games.net.game.gm.command`）、`ProtoJsonCodec.java`、`VirtualGameClient.java`、`ProtocolCaptureSession.java`、`ProtocolSimulationService.java`（`cn.game.games.net.game.gm.proto`）、`FeatureWorkbenchService.java`、`ServerDiagnosticsService.java`、`ConfigHealthService.java`、`OpsPlayerQueryService.java`、`CrossClusterDiagnosticsService.java`（`cn.game.games.net.game.gm.web`）
- 前端与热重载面板：`game/src/main/resources/gm-console/index.html`、`game/src/main/resources/gm-console/workbench.js`、`gm-console/panels/player_inspector.html`、`gm-console/panels/activity_scheduler.html`、`gm-console/panels/config_center.html`
- 计划单元测试：`game/src/test/java/cn/game/games/net/game/gm/`（含 `GmPlatformOptimizationTest.java`、`MiniClientGmWorkbenchHttpTest.java` 等）