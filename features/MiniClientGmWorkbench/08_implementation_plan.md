# MiniClientGmWorkbench（任务：`mini-client-gm-v1`）T3 实施计划

- Feature: `MiniClientGmWorkbench`
- TaskId: `mini-client-gm-v1`
- Tier: `T3`
- 依据需求: [01_server_rules.md](01_server_rules.md) (`sha256: 6262ad0a4c0a3af881d7c51a56b9d4b41dd275210646900904bf9df0fc7460e2`)
- 依据设计: [06_design_contract.md](06_design_contract.md) (`sha256: a4a7337c743e392f8e4fb578d113c5fdd99753c8019b370ed10b97d12af71126`)
- 影响契约: [04_change_impact.json](04_change_impact.json)
- 测试计划与覆盖矩阵: [05_test_plan.md](05_test_plan.md)、[05_test_coverage.json](05_test_coverage.json)
- 设计审查结论: [07_design_review.md](07_design_review.md) (`PASS_WITH_WARNINGS`)
- 强制工程规范: `.ai-workspace/context/coding-style.md`、`.ai-workspace/context/proto-rules.md`、`.ai-workspace/context/client-test.md`
- 关键黑名单协议纠正: `0x01000003` 对应真实协议名为 `PlayerLogoutRequest_01000003`（退出登录请求，禁止通用模拟发包以防意外踢出在线玩家）。

---

## 交付切片划分原则（Superpowers T3 Task 粒度）

依据 `superpowers-adapter.md`「writing-plans Task 粒度」：紧耦合切片合成单个 Task，独立交付/可独立审计的文件集按粗粒度划分为 2 个交付切片（每个 Task 独立经过 实现者 -> 编译证据 -> 独立内审 闭环，内部由多个 2-5 分钟 TDD Step 驱动）：

1. **Task 1：基础探针收口、编解码器与协议模拟与全服目录服务**（服务端核心协议引擎切片）
   - 提取共用工具类 `GmStateDiffUtil` 并重构 `OpsRepairService`；
   - 加固 `GameClient`（权威单一收口捕获、`needProcess` 限流/序号豁免、`channel == null` 空通道防 NPE）与 `GameClientManager`（空通道防 NPE）；
   - 实现无依赖版本冲突的 `ProtoJsonCodec`（纯 `protobuf-java:3.12.2` + Jackson）；
   - 实现 `VirtualGameClient`（`IN_GAME` 状态支持与实例级异步登录等待）；
   - 扩展 `ProtoCatalogService`（解析头部注释元数据与缺失源码目录降级回退）；
   - 扩展 `RequestTraceService`（强录隔离窗口）与 `GameBaseHandler`（防重入）及 `PlayerInspectService`；
   - 实现 `FeatureWorkbenchService`（全服模块目录、已注册协议判定与黑名单过滤，其中 `0x01000003` 确认为 `PlayerLogoutRequest_01000003`）；
   - 实现 `ProtocolSimulationService`（在玩家虚拟线程邮箱内无侵入执行、双通道回包捕获、Trace/Diff 闭环与结构化回包）；
   - 配套单元测试集（`ProtoJsonCodecTest`、`FeatureWorkbenchServiceTest`、`ProtocolSimulationServiceTest`）。

2. **Task 2：Web 控制台 Vert.x 异步路由、前端分功能工作台与一体化集成验证**（Web 控制台与前端工作台交付切片）
   - `GmWebConsoleServer` 挂载新增工作台 API（`/gm-console/api/workbench/modules`、`/gm-console/api/workbench/players`、`/gm-console/api/proto/invoke`、`/gm-console/api/workbench/test-login`、`/gm-console/workbench.js`），统一经 `effectiveVertx.executeBlocking(..., false)` 调度至 Worker 线程防卡死 EventLoop；
   - 继承 `PRODUCTION` 模式硬阻断与 `X-GM-Token` / `gm.http.requireAuth` 鉴权安全基线；
   - 实现前端静态资源：`game/src/main/resources/gm-console/workbench.js` 与 `index.html`（模块导航门户、Hash 路由、专属工作台、动态 Protobuf 表单、表单↔JSON 同步、本地模板历史、响应/推送/Trace/Diff 可视化与一键测试代码导出）；
   - 配套 HTTP 集成测试（`MiniClientGmWorkbenchHttpTest`，覆盖端点调度、鉴权、生产模式阻断与并发安全）。

---

## Task 1：基础探针收口、编解码器与协议模拟与全服目录服务

### 1. 覆盖条款
- 业务需求：`BR-01`、`BR-02`、`BR-04`、`BR-05`、`BR-06`、`EX-01`、`EX-02`、`EX-03`、`EX-04`、`EX-05`、`EX-06`、`AC-02`、`AC-03`、`AC-04`
- 设计契约：`DC-01`、`DC-02`、`DC-03`、`DC-04`、`DC-05`、`DR-01`、`DR-02`、`DR-03`、`DR-04`、`TW-01`、`TW-02`、`TW-03`
- 覆盖用例：`TC-02`、`TC-03`、`TC-04`、`TC-06`、`TC-07`、`TC-08`、`TC-09`、`TC-10`、`TC-11`

### 2. 精确改动文件清单

#### (1) 新增文件
1. `game/src/main/java/cn/game/games/net/game/gm/GmStateDiffUtil.java`
   - `@author shuyongqiang`
   - 提供 `public static List<Map<String, Object>> computeFlatDiff(Map<String, Object> before, Map<String, Object> after)`，输出 `{path, before, after}` 列表；
   - 提供 `public static List<Map<String, Object>> computeNestedDiff(Map<String, Object> before, Map<String, Object> after)`，递归比较嵌套 Map 与 List，输出点分路径的字段差异。
2. `game/src/main/java/cn/game/games/net/game/gm/proto/ProtocolCaptureSession.java`
   - `@author shuyongqiang`
   - 记录单次模拟请求捕获上下文：`targetPlayerId`、`GameClient boundClient`、`boolean mirrorToRealClient`、`AtomicInteger counter`、`List<CapturedPacket> capturedPackets`；
   - `matchesClient(GameClient client)`：安全匹配目标客户端实例或同一玩家 ID。
3. `game/src/main/java/cn/game/games/net/game/gm/proto/VirtualGameClient.java`
   - `@author shuyongqiang`
   - 继承 `GameClient`，通过 `super(null)` 构造，显式设置 `sessionId`、`ip = "127.0.0.1"`、`active = true`、`state = GameClientState.IN_GAME`；
   - 提供实例级异步登录拦截：`CompletableFuture<LoginCaptureOutcome> loginFuture`，用于拦截并交付 `PlayerLoginResponse_01000002` 或 `PlayerErrorPush_01000099`。
4. `game/src/main/java/cn/game/games/net/game/gm/proto/ProtoJsonCodec.java`
   - `@author shuyongqiang`
   - 基于 `protobuf-java:3.12.2` 的 `Descriptors` 与 Jackson `ObjectMapper`；
   - `public static Message fromJson(Parser<?> parser, Descriptors.Descriptor descriptor, Object payloadObj)`：
     - 支持 `snake_case` 与 `jsonName`（camelCase）；
     - 校验未知字段路径并友好报错；
     - 严格校验 `int32`/`uint32`/`int64`/`uint64` 范围与大数支持；
     - 支持枚举名/值解析、`bytes` Base64 编解码、`repeated` 数组与 `map<K,V>`。
   - `public static Map<String, Object> toMap(MessageOrBuilder message)`：
     - 递归转换带默认值的字段；
     - 枚举输出大写名称；
     - 输出 `LinkedHashMap` 保证字段顺序可读性。
5. `game/src/main/java/cn/game/games/net/game/gm/web/FeatureWorkbenchService.java`
   - `@author shuyongqiang`
   - 聚合全服功能模块元数据，结合 `ProtoCatalogService`、`GmDispatcher.getInstance().getSchemaCatalog(runMode)` 与 `GmConsolePanelLoader.listPanels(runMode)`；
   - 精确判定已注册命令：`BaseHandler.getRegisteredCmds()`；
   - 协议可模拟性判定：必须已注册且不在不可模拟黑名单中；
   - **不可模拟黑名单协议**：
     - `0x01000001`：`PlayerLoginRequest_01000001`（系统多阶段登录，走专用 `/api/workbench/test-login`）；
     - `0x01000003`：`PlayerLogoutRequest_01000003`（真实退出登录协议，禁止模拟以防意外登出在线玩家）；
     - `0x01000005`：`PlayerHeartbeatRequest_01000005`（心跳协议）；
     - `0x01000007`：`ReconnectRequest_01000007`（重连握手）；
     - 高 8 位 `0x7d`：`ServerMsg`（跨服内部协议）。
6. `game/src/main/java/cn/game/games/net/game/gm/proto/ProtocolSimulationService.java`
   - `@author shuyongqiang`
   - 核心模拟发包编排：
     - 校验 `RunMode`（生产模式直接短路拒绝 `production_gm_not_allow`）；
     - 查找目标玩家并校验在线状态；
     - 在目标玩家虚拟线程邮箱（`Processor.process(playerId, runnable)`）内执行；
     - 挂载 `ProtocolCaptureSession` 与 ThreadLocal 探针；
     - 若 `withDiff=true`，前置采集模块快照；若 `withTrace=true`，开启隔离 `beginForcedTrace`；
     - 派发真实 `DispatcherImpl.getInstance().dispatch(client, protocol)`；
     - 嵌套 `finally` 严格清理 `endThreadLocalCapture`、`endForcedTrace` 并采集后置模块快照计算 Diff；
     - 提取主 `response`（配对响应）、独立提取 `errorPush`（`PlayerErrorPush_01000099`），其余归入 `pushes`；
     - 映射 `errorCode`、`errorName`、`errorDesc`；
     - 对无同步回包的异步 Handler 填充 `warnings`。

#### (2) 修改文件
1. `game/src/main/java/cn/game/games/net/game/gm/repair/OpsRepairService.java`
   - 将原有的 `computeStateDiff` 委托至 `GmStateDiffUtil.computeFlatDiff`，保持返回 `{path, before, after}` 零差异。
2. `game/src/main/java/cn/game/games/net/client/GameClient.java`
   - 新增 `public static final ThreadLocal<ProtocolCaptureSession> ACTIVE_CAPTURE = new ThreadLocal<>();`
   - 新增 `public static void beginThreadLocalCapture(ProtocolCaptureSession session)` 与 `public static void endThreadLocalCapture()`；
   - 在 `sendProtocol(int msgId, int seq, byte[] data, int errorCode, boolean recored)` 最前端：
     - 判定若处于非生产且 `ACTIVE_CAPTURE.get() != null && ACTIVE_CAPTURE.get().matchesClient(this)`：
       1. 记录捕获包至 `capturedPackets`；
       2. 跳过 `recentMessages` 缓存与 `RequestTiming` 写入；
       3. 若 `!mirrorToRealClient`，直接返回 `true`（抑制向真实 WebSocket 发送）；若 `mirrorToRealClient && channel != null`，向 channel 发送；
   - 在 `needProcess(IProtocol<?> protocol)` 最前端：
     - 若处于非生产且 `ACTIVE_CAPTURE.get() != null && ACTIVE_CAPTURE.get().matchesClient(this)`：
       - 跳过 `packetMaxCountPerSecond` 限流、`recentMessages` 检查与 `curMessageSeq` 校验/修改，直接返回 `true`；
   - 在 `toDetailString()` 中增加 `channel == null` 保护，返回 `channel=virtual`；
   - 在 `close()` 中增加 `if (channel != null)` 空保护。
3. `game/src/main/java/cn/game/games/net/game/manager/GameClientManager.java`
   - 在 `removeGameClient(GameClient gameClient, LogoutType type)` 中增加 `if (gameClient.getChannel() != null)` 空保护，防止 `VirtualGameClient` 登出时触发 NPE。
4. `game/src/main/java/cn/game/games/net/game/gm/RequestTraceService.java`
   - 新增 `public TraceBuilder beginForcedTrace(long playerId, int msgId, String msgName, int seq)`：内置调用 `ensureLogAppenderAttached()`，创建独立 `TraceBuilder` 绑定至 `currentBuilder` ThreadLocal，不修改全局 `enabled`；
   - 新增 `public TraceRecord endForcedTrace(TraceBuilder builder, int errorCode)`：清理 `currentBuilder` ThreadLocal，若当前全局正在录制则顺带写入环形缓冲，返回 `TraceRecord`。
5. `game/src/main/java/cn/game/games/net/game/handler/GameBaseHandler.java`
   - 在 `dispatch` 中检查 `RequestTraceService.getInstance().getCurrentBuilder() != null`：若已存在外部强制 TraceBuilder，则标记内层不管理 Trace（`ownsTrace = false`），避免内层重复开启/关闭导致上下文丢失。
6. `game/src/main/java/cn/game/games/net/game/gm/PlayerInspectService.java`
   - 新增或扩展方法 `public Map<String, Object> inspectSnapshot(Player player, Collection<String> moduleNames)`，支持返回无损结构化 Map 供快照对比。
7. `game/src/main/java/cn/game/games/net/game/gm/ProtoCatalogService.java`
   - 扩展解析 `.proto` 源码文件头部注释：解析 `//@MessageModule <int>`、`//@Function`、`//@HandlerPackage` 及中文标题注释；
   - 当缺少 `.proto` 源码目录时，基于 `PbProtocol.idNameMap` 与高 8 位模块号进行模块分组回退。

#### (3) 单元测试文件
1. `game/src/test/java/cn/game/games/net/game/gm/proto/ProtoJsonCodecTest.java`（覆盖 `TC-04`）
   - 验证标量字段、枚举名与枚举值、repeated 数组、嵌套消息、map<K,V> 的双向编解码；
   - 验证非法字段路径、数值溢出与未知枚举时抛出受控异常。
2. `game/src/test/java/cn/game/games/net/game/gm/web/FeatureWorkbenchServiceTest.java`（覆盖 `TC-02`）
   - 验证模块自动发现与聚合（模块号、中文名、Request/Response/Push 配对、错误码、关联快捷 GM 与自定义面板）；
   - 验证不可模拟黑名单生效（特别验证 `0x01000003` 消息名为 `PlayerLogoutRequest_01000003` 且标记为 `simulatable=false`）。
3. `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java`（覆盖 `TC-03`, `TC-06`, `TC-07`, `TC-08`, `TC-09`, `TC-10`, `TC-11`）
   - 基于测试注入构造桩或 `VirtualGameClient` 运行单测；
   - 验证真实 Handler 顺序分发、双通道回包捕获（client 与 player.getGameClient()）；
   - 验证 `needProcess` 序号免疫与限流穿透；
   - 验证 `mirrorToRealClient` 为 false 时真实端未收到多余帧，为 true 时双发；
   - 验证 `LogicException` 与非零错误码结构化返回；
   - 验证 `withTrace=true` 与 `withDiff=true` 收集及异常后 `finally` 严格清理。

### 3. TDD 执行步骤
- **Step 1（编写测试）**：编写 `ProtoJsonCodecTest`、`FeatureWorkbenchServiceTest`、`ProtocolSimulationServiceTest`。
- **Step 2（实现跑绿）**：实现 `GmStateDiffUtil`、`ProtocolCaptureSession`、`VirtualGameClient`、`ProtoJsonCodec`、`FeatureWorkbenchService`、`ProtocolSimulationService` 并修改 `GameClient`、`GameClientManager`、`RequestTraceService`、`GameBaseHandler`、`PlayerInspectService`、`ProtoCatalogService`。
- **Step 3（编译与定向测试证据）**：
  - 运行 `mvn -B -DskipTests test-compile` 获得 exitCode=0 编译证据；
  - 运行定向单元测试确认全部通过；
  - 提交交工报告给 controller，派发 `implementation-auditor` 与 `logic-auditor` 独立内审。

---

## Task 2：Web 控制台 Vert.x 异步路由、前端分功能工作台与一体化集成验证

### 1. 覆盖条款
- 业务需求：`BR-01`、`BR-03`、`BR-04`、`BR-06`、`EX-01`、`AC-01`、`AC-05`、`AC-06`
- 设计契约：`DC-01`、`DC-06`、`DR-04`、`TW-04`
- 覆盖用例：`TC-01`、`TC-05`、`TC-12`

### 2. 精确改动文件清单

#### (1) 服务端路由修改
1. `game/src/main/java/cn/game/games/net/game/gm/web/GmWebConsoleServer.java`
   - 在 `createRouter()` 中，于 `router.route("/gm-console/*").handler(this::handleAuth)` 鉴权链条下新增路由：
     - `GET /gm-console/api/workbench/modules`：通过 `effectiveVertx.executeBlocking(..., false)` 执行 `FeatureWorkbenchService.buildCatalog(keyword)`；
     - `GET /gm-console/api/workbench/players`：通过 `effectiveVertx.executeBlocking(..., false)` 读取脱敏在线玩家摘要（生产模式恒空）；
     - `POST /gm-console/api/proto/invoke`：读取 JSON 载荷后通过 `effectiveVertx.executeBlocking(..., false)` 执行 `ProtocolSimulationService.invoke(req)`，并输出结构化 JSON；
     - `POST /gm-console/api/workbench/test-login`：通过 `effectiveVertx.executeBlocking(..., false)` 触发 `VirtualGameClient` 登录等待；
     - `GET /gm-console/workbench.js`：返回前端工作台脚本静态资源；
   - 生产模式安全硬门禁：`RunMode.PRODUCTION` 下直接拦截 `invoke` 与 `test-login`，返回 `production_gm_not_allow`；
   - 端口保护：严格保持现有 `17011` 端口互斥防护逻辑不变。

#### (2) 前端静态资源
1. `game/src/main/resources/gm-console/workbench.js`（新增）
   - Hash 路由管理：`#/home` 模块导航主页、`#/module/<id>` 单功能专属工作台；
   - 模块搜索与卡片展示；
   - 目标玩家选择器与辅助测试登录调用；
   - 快捷 GM 动作卡片与同模块自定义面板挂载；
   - 动态 Protobuf 表单生成器：
     - 标量（数字范围提示、字符串、布尔开关）；
     - 枚举（下拉列表展示名称与数值）；
     - `repeated` 重复列表（动态增删与排序）；
     - 嵌套消息折叠与超深度原始 JSON 降级编辑；
     - `map<K,V>` 键值编辑；
   - 表单模式 ↔ 原始 JSON 模式双向实时同步；
   - `localStorage` 本地模板历史记录与一键应用；
   - 回包与观测可视化：Response JSON 语法高亮、错误码释义、伴随 Push 列表、Trace 耗时与流水、状态 Diff 对比；
   - 一键导出测试片段：
     - 标准协议模拟 HTTP 请求 JSON；
     - 命令行 `curl` 示例；
     - 面向 `simulationclient` 的 Java 测试代码片段。
2. `game/src/main/resources/gm-console/index.html`（修改）
   - 引入 `workbench.js`，在导航栏中增加入口链接；
   - 布局容器与单功能工作台挂载点。

#### (3) HTTP 集成测试文件
1. `game/src/test/java/cn/game/games/net/game/gm/web/MiniClientGmWorkbenchHttpTest.java`（覆盖 `TC-01`, `TC-05`, `TC-12`）
   - 在非 `17011` 端口启动临时 `GmWebConsoleServer`；
   - 验证 `GET /gm-console/api/workbench/modules` 结构与 `executeBlocking` 异步特性；
   - 验证 `GET /gm-console/api/workbench/players` 脱敏输出与上限约束；
   - 验证 `POST /gm-console/api/proto/invoke` HTTP 200 业务结构化返回；
   - 验证缺少/错误 `X-GM-Token` 时的 401 拦截；
   - 验证 `RunMode.PRODUCTION` 模式下的硬阻断；
   - 验证前端静态资源 `workbench.js` 正常交付。

### 3. TDD 执行步骤
- **Step 1（编写测试）**：编写 `MiniClientGmWorkbenchHttpTest` 覆盖 HTTP 端点契约。
- **Step 2（实现跑绿）**：在 `GmWebConsoleServer.java` 中挂载 Vert.x 路由与 Worker 调度；编写 `workbench.js` 与更新 `index.html`。
- **Step 3（编译与定向测试证据）**：
  - 运行 `mvn -B -DskipTests test-compile` 获得 exitCode=0 编译证据；
  - 运行 `MiniClientGmWorkbenchHttpTest` 确认通过；
  - 提交交工报告给 controller，派发 `implementation-auditor` 与 `logic-auditor` 独立内审。

---

## Stage 4 ~ Stage 6 推进流程与完成验收

1. **Stage 4：QA 计划与测试审计**
   - 派发 `quality-assurance(PLAN)` 生成 `05_test_plan.md` 与通过 `workflow-state.ps1 -Operation SyncCoverage` 产出 `05_test_coverage.json`；
   - 派发 `test-plan-auditor` 独立审计，生成 `09_test_plan_audit.md` 达到 `PASS`。
2. **Stage 5：分 Task 实施与独立审计**
   - 依次执行 Task 1 与 Task 2：
     - `implementation-engine` 实施并交【编译证据】；
     - `implementation-auditor` 合规审查；
     - `logic-auditor` 高风险逻辑与并发审查；
     - 发现问题则回派修复并重新编译再审。
   - 更新 `04_change_impact.json` 真实 `changedFiles` 与 `changeSetDigest`，执行 `Task ReviewImpact`。
3. **Stage 6：真实编译、测试执行与完成门禁**
   - 执行 `Task Run -Kind compile` 记录真实编译成功；
   - 执行 `Task Run -Kind test` 运行全部相关单元测试与 HTTP 集成测试；
   - 执行 `SyncCoverage` 映射全部测试覆盖；
   - 执行 `Task Complete` 完成交付闭环；
4. **最终真实服务器-浏览器验收**：
   - 启动本地服务端，打开浏览器访问 `http://localhost:17010/gm-console`；
   - 验证功能模块导航、专属工作台、表单渲染与模拟发包及测试片段导出真实生效。
