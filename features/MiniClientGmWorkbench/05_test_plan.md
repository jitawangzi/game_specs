# 测试计划：`MiniClientGmWorkbench`（任务：`mini-client-gm-v1`）

- **Feature**: `MiniClientGmWorkbench`
- **TaskId**: `mini-client-gm-v1`
- **Tier**: `T3`（`PLAN` 阶段，TDD 前置测试计划与覆盖契约）
- **依据需求**: [01_server_rules.md](01_server_rules.md)（`BR-01`~`BR-06`、`EX-01`~`EX-06`、`AC-01`~`AC-06`）
- **依据设计**: [06_design_contract.md](06_design_contract.md) (`DC-01`~`DC-06`、`DR-01`~`DR-04`、`TW-01`~`TW-04`)
- **影响契约**: [04_change_impact.json](04_change_impact.json)
- **实施计划**: [08_implementation_plan.md](08_implementation_plan.md)

---

## 一、 功能点与测试范围清单

1. **`RunMode` 生产安全硬门禁与鉴权拦截（`BR-01` / `EX-01` / `AC-01` / `DC-01` / `INV-PROD-SIMULATION-BLOCKED`）**：
   - `RunMode.PRODUCTION` 下硬阻断 `POST /gm-console/api/proto/invoke` 与 `POST /gm-console/api/workbench/test-login`，返回受控错误 `production_gm_not_allow`；
   - 验证 `GET /gm-console/api/workbench/modules` 与 `bootstrap` 返回 `simulationEnabled=false`，`GET /gm-console/api/workbench/players` 返回空列表；
   - 验证 `gm.http.requireAuth` 开启时缺少或非法 `X-GM-Token` 被拦截（HTTP 401），合法 Token 正常放行。
2. **全服功能模块目录自动发现与黑名单过滤（`BR-02` / `EX-02` / `AC-02` / `DC-02` / `DR-01`）**：
   - 验证基于 `.proto` 文件头注释（`//@MessageModule`、`//@Function`、`//@HandlerPackage`）与 `BaseHandler.getRegisteredCmds()` 自动聚合模块、`Request`/`Response`/`Push` 配对、错误码释义、关联 `@GmAction` 与自定义面板；
   - 验证不可模拟黑名单协议标记为 `simulatable=false` 并给出具体原因：`0x01000001`（`PlayerLoginRequest_01000001`，走专用测试登录）、`0x01000003`（`PlayerLogoutRequest_01000003`，退出登录请求，确应禁模拟以防意外踢掉在线玩家）、`0x01000005`（心跳）、`0x01000007`（重连）、高 8 位 `0x7d`（跨服内部协议）；
   - 验证缺失源码目录时基于 `PbProtocol.idNameMap` 与高 8 位模块号平稳回退。
3. **Protobuf Schema 动态编解码器与异常校验（`BR-04` / `EX-03` / `AC-05` / `DC-03` / `DR-02`）**：
   - 基于 `protobuf-java:3.12.2` 与 Jackson 实现无版本冲突的 `ProtoJsonCodec`；
   - 验证标量（数字范围/无符号/浮点）、布尔、枚举（名与值支持）、字符串/Base64 `bytes`、`repeated` 数组、嵌套子消息及 `map<K,V>` 双向转换；
   - 验证未知字段、数值越界、非法枚举与格式破坏时的具体路径受控报错。
4. **在线玩家虚拟线程内协议分发与无侵入双通道回包捕获（`BR-05` / `EX-04` / `EX-05` / `EX-06` / `AC-03` / `DC-04` / `DR-03` / `TW-01` / `TW-02` / `INV-CAPTURE-HOOK-CLEANUP` / `INV-ONLINE-PLAYER-REQUIRED`）**：
   - 验证模拟请求在目标玩家专属单线程邮箱（`Processor.process(playerId, runnable)`）内串行执行真实业务 Handler；
   - 验证单收口拦截点（`GameClient#sendProtocol(int,int,byte[],int,boolean)` 最前端）同时捕获直接发包（`client`）与间接发包（`player.getGameClient()`），跳过 `recentMessages` 缓存与 `RequestTiming`；
   - 验证 `GameClient#needProcess` 对捕获窗口放行，免疫 `packetMaxCountPerSecond` 限流与 `curMessageSeq` 扰动；
   - 验证 `mirrorToRealClient=false` 抑制 WS 真实发送，`mirrorToRealClient=true` 同步镜像下发；
   - 验证 `VirtualGameClient`（`channel == null`）及 `GameClientManager#removeGameClient` 空通道防 NPE 保护；
   - 验证嵌套 `finally` 内严格卸载 `ACTIVE_CAPTURE` 探针与恢复真端序号计数。
5. **脱敏测试玩家查询与 `test-login` 异步登录支持（`BR-01` / `BR-05` / `EX-04` / `AC-01` / `DC-01` / `INV-ONLINE-PLAYER-REQUIRED`）**：
   - 验证 `GET /gm-console/api/workbench/players` 返回脱敏在线摘要（上限 100，不含敏感隐私字段）；
   - 验证 `POST /gm-console/api/workbench/test-login` 在复用在线玩家时直接返回，需创建新登录时通过 `VirtualGameClient` 驱动真实 `PlayerLoginRequest_01000001` 并阻塞等待 `PlayerLoginResponse_01000002`，成功后确保 `GameClientState.IN_GAME` 状态，绝不拼装半残 `Player`。
6. **一体化观测闭环（Trace + 状态 Diff）与结构化错误提取（`BR-06` / `EX-05` / `EX-06` / `AC-04` / `DC-05` / `DR-04`）**：
   - 验证 `withTrace=true` 启用 `RequestTraceService.beginForcedTrace` 捕获资源变更与 `ERROR` 日志，且不修改全局录制开关；
   - 验证 `withDiff=true` 基于 `GmStateDiffUtil` 精确计算协议执行前后模块字段差异；
   - 验证业务失败与 `LogicException` 映射真实非零 `errorCode`、`errorName`、`errorDesc` 并独立提取 `PlayerErrorPush_01000099`；
   - 验证异步 Future 回调型 Handler 同步未回包时填充 `warnings` 告警。
7. **Web 控制台非阻塞 HTTP 调度与前端工作台交付（`BR-03` / `AC-05` / `AC-06` / `DC-06` / `TW-04` / `INV-LEGACY-GM-CONSOLE-INTACT`）**：
   - 验证新增 API 统一通过 `effectiveVertx.executeBlocking(..., false)` 调度至 Worker 线程，杜绝 EventLoop 卡死；
   - 验证前端单页工作台 Hash 路由（`#/home` 与 `#/module/<id>`）、动态表单生成、表单↔JSON 同步、本地历史模板及测试代码片段（HTTP JSON / `curl` / Java）导出；
   - 验证既有 `/gm-console/api/bootstrap`、`/execute`、`/panels` 接口及 `17011` 端口互斥保护行为零退化。

---

## 二、 条款与设计契约覆盖矩阵

| 条款/契约编号 | 规则简述 | 对应测试用例 | 验证方式 |
|---|---|---|---|
| `BR-01` | `RunMode` 安全基线与鉴权继承 | `TC-01-PROD-GATE-AND-AUTH`, `TC-05-WORKBENCH-PLAYERS-AND-TEST-LOGIN` | Path A HTTP 集成测试 |
| `BR-02` | 全服功能模块目录自动聚合与检索 | `TC-02-MODULE-CATALOG-DISCOVERY` | Path A JVM 单元测试 |
| `BR-03` | GM 主页与单功能专属工作台导航体验 | `TC-12-WEB-CONSOLE-STATIC-AND-PANELS` | Path A HTTP 集成与前端资源测试 |
| `BR-04` | 动态 Protobuf 表单与参数模板 | `TC-04-PROTO-JSON-CODEC` | Path A JVM 单元测试 |
| `BR-05` | 虚拟线程协议分发与全量回包捕获 | `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE`, `TC-10-MIRROR-TO-REAL-CLIENT-AND-RATE-IMMUNITY`, `TC-11-ASYNC-HANDLER-EMPTY-CAPTURE-WARN` | Path A JVM 单元测试 |
| `BR-06` | 一体化观测闭环（Trace + Diff）与统一接口 | `TC-06-FORCED-TRACE-ISOLATION`, `TC-07-DIFF-COLLECTION-AND-STATE-DIFF-UTIL` | Path A JVM 单元测试 |
| `EX-01` | 生产环境与未授权访问硬阻断 | `TC-01-PROD-GATE-AND-AUTH` | Path A HTTP 集成测试 |
| `EX-02` | 未知/非请求/黑名单握手协议拦截 | `TC-02-MODULE-CATALOG-DISCOVERY`, `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE` | Path A JVM 单元测试 |
| `EX-03` | 请求 JSON 参数非法或超出范围 | `TC-04-PROTO-JSON-CODEC` | Path A JVM 单元测试 |
| `EX-04` | 目标玩家不存在/未在线/登出状态拒绝 | `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE`, `TC-05-WORKBENCH-PLAYERS-AND-TEST-LOGIN` | Path A JVM 单元测试与 HTTP 集成测试 |
| `EX-05` | 业务异常与非零错误码正常结构化呈现 | `TC-08-BUSINESS-EXCEPTION-AND-ERROR-PUSH` | Path A JVM 单元测试 |
| `EX-06` | 探针清理安全性与 Trace 不串扰 | `TC-06-FORCED-TRACE-ISOLATION`, `TC-09-PROBE-CLEANUP-SAFETY` | Path A JVM 单元测试 |
| `AC-01` | 生产模式安全与鉴权边界验证 | `TC-01-PROD-GATE-AND-AUTH`, `TC-05-WORKBENCH-PLAYERS-AND-TEST-LOGIN` | Path A HTTP 集成测试 |
| `AC-02` | 全服功能模块目录自动聚合与检索验证 | `TC-02-MODULE-CATALOG-DISCOVERY` | Path A JVM 单元测试 |
| `AC-03` | 虚拟线程分发与双通道回包捕获验证 | `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE`, `TC-09-PROBE-CLEANUP-SAFETY`, `TC-10-MIRROR-TO-REAL-CLIENT-AND-RATE-IMMUNITY`, `TC-11-ASYNC-HANDLER-EMPTY-CAPTURE-WARN` | Path A JVM 单元测试 |
| `AC-04` | 业务失败、Trace 与状态 Diff 闭环验证 | `TC-06-FORCED-TRACE-ISOLATION`, `TC-07-DIFF-COLLECTION-AND-STATE-DIFF-UTIL`, `TC-08-BUSINESS-EXCEPTION-AND-ERROR-PUSH` | Path A JVM 单元测试 |
| `AC-05` | 前端功能导航、动态表单工作台与测试导出验证 | `TC-04-PROTO-JSON-CODEC`, `TC-12-WEB-CONSOLE-STATIC-AND-PANELS` | Path A JVM 单元测试与 HTTP 集成测试 |
| `AC-06` | 全工程编译与既有契约兼容性验证 | `TC-LEGACY-GM-CONSOLE`, `TC-LEGACY-WS-CLIENT-SEND`, `TC-LEGACY-REPAIR-DIFF` | Path A JVM 单元测试与回归测试 |
| `DC-01` | 运行模式安全门禁与测试玩家会话支持 | `TC-01-PROD-GATE-AND-AUTH`, `TC-05-WORKBENCH-PLAYERS-AND-TEST-LOGIN` | Path A HTTP 集成测试 |
| `DC-02` | 全服 `.proto` 模块自动发现与工作台聚合 | `TC-02-MODULE-CATALOG-DISCOVERY` | Path A JVM 单元测试 |
| `DC-03` | 无依赖版本冲突 Protobuf JSON 编解码器 | `TC-04-PROTO-JSON-CODEC` | Path A JVM 单元测试 |
| `DC-04` | 虚拟线程无侵入模拟与双通道捕获契约 | `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE`, `TC-08-BUSINESS-EXCEPTION-AND-ERROR-PUSH`, `TC-09-PROBE-CLEANUP-SAFETY`, `TC-10-MIRROR-TO-REAL-CLIENT-AND-RATE-IMMUNITY`, `TC-11-ASYNC-HANDLER-EMPTY-CAPTURE-WARN` | Path A JVM 单元测试 |
| `DC-05` | Trace 强录扩展、防重入与 `GmStateDiffUtil` | `TC-06-FORCED-TRACE-ISOLATION`, `TC-07-DIFF-COLLECTION-AND-STATE-DIFF-UTIL` | Path A JVM 单元测试 |
| `DC-06` | Web 控制台路由扩展与前端工作台交付 | `TC-12-WEB-CONSOLE-STATIC-AND-PANELS`, `TC-LEGACY-GM-CONSOLE` | Path A HTTP 集成测试 |
| `DR-01` | 缺失 `.proto` 源码目录时的数据源回退 | `TC-02-MODULE-CATALOG-DISCOVERY` | Path A JVM 单元测试 |
| `DR-02` | 自研轻量 `ProtoJsonCodec` 规避冲突 | `TC-04-PROTO-JSON-CODEC` | Path A JVM 单元测试 |
| `DR-03` | `GameClient` 单收口捕获与限流序号绕行 | `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE`, `TC-10-MIRROR-TO-REAL-CLIENT-AND-RATE-IMMUNITY` | Path A JVM 单元测试 |
| `DR-04` | 独立 Trace、`executeBlocking` 与共享 Diff | `TC-01-PROD-GATE-AND-AUTH`, `TC-06-FORCED-TRACE-ISOLATION`, `TC-07-DIFF-COLLECTION-AND-STATE-DIFF-UTIL` | Path A JVM 单元测试与 HTTP 集成测试 |
| `TW-01` | `ProtocolSimulationService` 依赖注入单测契约 | `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE` | Path A JVM 单元测试 |
| `TW-02` | 真端零污染与帧拦截对比测试契约 | `TC-10-MIRROR-TO-REAL-CLIENT-AND-RATE-IMMUNITY` | Path A JVM 单元测试 |
| `TW-03` | 探针与通道清理断言契约 | `TC-09-PROBE-CLEANUP-SAFETY` | Path A JVM 单元测试 |
| `TW-04` | Web 控制台非阻塞 HTTP 与兼容验证契约 | `TC-01-PROD-GATE-AND-AUTH`, `TC-12-WEB-CONSOLE-STATIC-AND-PANELS` | Path A HTTP 集成测试 |
| `INV-PROD-SIMULATION-BLOCKED` | 生产模式全面阻断模拟接口 | `TC-01-PROD-GATE-AND-AUTH` | Path A HTTP 集成测试 |
| `INV-CAPTURE-HOOK-CLEANUP` | 探针始终在 `finally` 严格清理且不污染序号 | `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE`, `TC-09-PROBE-CLEANUP-SAFETY`, `TC-LEGACY-WS-CLIENT-SEND` | Path A JVM 单元测试 |
| `INV-ONLINE-PLAYER-REQUIRED` | 绝不构造半残 `Player` 且加固空通道防护 | `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE`, `TC-05-WORKBENCH-PLAYERS-AND-TEST-LOGIN` | Path A JVM 单元测试与 HTTP 集成测试 |
| `INV-LEGACY-GM-CONSOLE-INTACT` | 既有 GM 控制台端点、端口防护与修数 Diff 保持兼容 | `TC-LEGACY-GM-CONSOLE`, `TC-LEGACY-REPAIR-DIFF` | Path A HTTP 集成测试与单测 |

---

## 三、 Case -> 自动化载体映射表

| Case ID | 优先级 | 测试类型 | Path A 自动化载体 (`File#method`) |
|---|---|---|---|
| `TC-01-PROD-GATE-AND-AUTH` | `P0` | `SECURITY, NEGATIVE, INTEGRATION` | `game/src/test/java/cn/game/games/net/game/gm/web/MiniClientGmWorkbenchHttpTest.java#testProductionGateAndTokenAuth` |
| `TC-02-MODULE-CATALOG-DISCOVERY` | `P0` | `FUNCTIONAL, BOUNDARY` | `game/src/test/java/cn/game/games/net/game/gm/web/FeatureWorkbenchServiceTest.java#testModuleCatalogDiscoveryAndBlacklist` |
| `TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE` | `P0` | `FUNCTIONAL, INTEGRATION` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testVirtualThreadInvokeDualChannelCapture` |
| `TC-04-PROTO-JSON-CODEC` | `P0` | `UNIT, FUNCTIONAL, BOUNDARY, NEGATIVE` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtoJsonCodecTest.java#testBidirectionalJsonCodecAndValidation` |
| `TC-05-WORKBENCH-PLAYERS-AND-TEST-LOGIN` | `P0` | `FUNCTIONAL, SECURITY, INTEGRATION` | `game/src/test/java/cn/game/games/net/game/gm/web/MiniClientGmWorkbenchHttpTest.java#testWorkbenchPlayersAndTestLogin` |
| `TC-06-FORCED-TRACE-ISOLATION` | `P0` | `FUNCTIONAL, UNIT` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testForcedTraceIsolationWithoutGlobalPollution` |
| `TC-07-DIFF-COLLECTION-AND-STATE-DIFF-UTIL` | `P0` | `FUNCTIONAL, UNIT` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testDiffCollectionAndStateDiffUtil` |
| `TC-08-BUSINESS-EXCEPTION-AND-ERROR-PUSH` | `P0` | `NEGATIVE, FUNCTIONAL` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testBusinessExceptionAndErrorPushStructuredReturn` |
| `TC-09-PROBE-CLEANUP-SAFETY` | `P0` | `COMPENSATE, NEGATIVE, UNIT` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testProbeCleanupSafetyUnderException` |
| `TC-10-MIRROR-TO-REAL-CLIENT-AND-RATE-IMMUNITY` | `P0` | `FUNCTIONAL, INTEGRATION` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testMirrorToRealClientAndRateImmunity` |
| `TC-11-ASYNC-HANDLER-EMPTY-CAPTURE-WARN` | `P1` | `FUNCTIONAL, WARNING` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testAsyncHandlerEmptyCaptureWarning` |
| `TC-12-WEB-CONSOLE-STATIC-AND-PANELS` | `P1` | `INTEGRATION, FUNCTIONAL` | `game/src/test/java/cn/game/games/net/game/gm/web/MiniClientGmWorkbenchHttpTest.java#testWebConsoleStaticAndPanels` |
| `TC-LEGACY-GM-CONSOLE` | `P0` | `CHARACTERIZATION, COMPATIBILITY` | `game/src/test/java/cn/game/games/net/game/gm/web/MiniClientGmWorkbenchHttpTest.java#verifyLegacyGmConsoleEndpoints` |
| `TC-LEGACY-WS-CLIENT-SEND` | `P0` | `CHARACTERIZATION, COMPATIBILITY` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#verifyWebsocketGameClientSendCharacterization` |
| `TC-LEGACY-REPAIR-DIFF` | `P0` | `CHARACTERIZATION, COMPATIBILITY` | `game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#verifyLegacyRepairDiffConsistency` |

---

## 四、 测试用例详细定义（`TC-*`）

### TC-01-PROD-GATE-AND-AUTH 生产模式安全硬门禁与 X-GM-Token 鉴权拦截测试
<!-- meta: { "id": "TC-01-PROD-GATE-AND-AUTH", "title": "生产模式安全硬门禁与 X-GM-Token 鉴权拦截测试", "covers": ["BR-01", "EX-01", "AC-01", "DC-01", "INV-PROD-SIMULATION-BLOCKED"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/web/MiniClientGmWorkbenchHttpTest.java#testProductionGateAndTokenAuth" } -->
- **覆盖契约标签**：`testTypes=[SECURITY, NEGATIVE, INTEGRATION]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke, MUTATE:POST /gm-console/api/workbench/test-login, QUERY:GET /gm-console/api/workbench/modules, QUERY:GET /gm-console/api/workbench/players]`；`facetIds=[VALIDATE, QUERY]`；`invariantIds=[INV-PROD-SIMULATION-BLOCKED]`；`bypassesPriorQuery=false`
- **Setup**:
  - 启动测试用 `GmWebConsoleServer`（非 17011 随机端口，设置 `gm.http.requireAuth=true`）；
  - 准备上下文分别模拟 `RunMode.PRODUCTION` 与 `RunMode.TEST`。
- **When**:
  - 在 `RunMode.PRODUCTION` 下发起 `POST /gm-console/api/proto/invoke`、`POST /gm-console/api/workbench/test-login`；
  - 在开启鉴权模式下，以缺失 `X-GM-Token`、错误 Token、合法 Token 分别请求新增端点。
- **Then**:
  - protocol: `PRODUCTION` 下 `invoke` 与 `test-login` 直接返回 HTTP 200且 `ok=false`，`errorCode` 对应 `production_gm_not_allow`；`GET /modules` 与 `bootstrap` 返回 `simulationEnabled=false`；`GET /players` 返回空列表；未授权请求返回 HTTP 401，合法 Token 正常放行
  - serverState: 服务端不进入业务反序列化或执行逻辑，零状态变异
  - sideEffects: 无未捕获异常抛出，鉴权失败记录警示日志
  - persistenceColdReload: `N_A`（安全拦截用例无实体写入）
- **Cleanup**:
  - 关闭测试 Web 服务器，复位 `ServerContext.setRunMode`。

### TC-02-MODULE-CATALOG-DISCOVERY 全服功能模块目录自动聚合与黑名单过滤测试
<!-- meta: { "id": "TC-02-MODULE-CATALOG-DISCOVERY", "title": "全服功能模块目录自动聚合与黑名单过滤测试", "covers": ["BR-02", "EX-02", "AC-02", "DC-02", "DR-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/web/FeatureWorkbenchServiceTest.java#testModuleCatalogDiscoveryAndBlacklist" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, BOUNDARY]`；`entryPointIds=[QUERY:GET /gm-console/api/workbench/modules]`；`facetIds=[INIT, QUERY, VALIDATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备 `ProtoCatalogService` 扫描已注册协议及头部注释，注册 `FeatureWorkbenchService`；
  - 准备包含 `PlayerMsg.proto`、`MailMsg.proto` 等真实协议的测试环境。
- **When**:
  - 调用 `FeatureWorkbenchService.buildCatalog(null)` 与按关键词 `"mail"` 过滤调用。
- **Then**:
  - protocol: 返回聚合模块列表，包含模块号（`0x01` 玩家、`0x07` 邮件等）、模块英文键、中文标题、配对响应（`Request + 1 = Response`）、伴随推送、错误码字典、关联快捷 GM 与自定义面板
  - serverState: 黑名单校验生效：`0x01000001`、`0x01000003`（真实消息名为 `PlayerLogoutRequest_01000003`）、`0x01000005`、`0x01000007` 及 `0x7d` 系列全部被标记为 `simulatable=false` 并附具体原因；其余已注册业务请求标记为 `simulatable=true`
  - sideEffects: 仅只读构建，零状态写入
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 无需额外清理。

### TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE 在线玩家虚拟线程内协议分发与双通道回包捕获测试
<!-- meta: { "id": "TC-03-VIRTUAL-THREAD-INVOKE-CAPTURE", "title": "在线玩家虚拟线程内协议分发与双通道回包捕获测试", "covers": ["BR-05", "EX-04", "EX-05", "EX-06", "AC-03", "DC-04", "DR-03", "TW-01", "TW-02", "INV-CAPTURE-HOOK-CLEANUP", "INV-ONLINE-PLAYER-REQUIRED"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testVirtualThreadInvokeDualChannelCapture" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, INTEGRATION]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke]`；`variantKeys=[miniClientProtoSimulate]`；`facetIds=[VALIDATE, MUTATE, SERIALIZE, COMPENSATE]`；`invariantIds=[INV-CAPTURE-HOOK-CLEANUP, INV-ONLINE-PLAYER-REQUIRED]`；`bypassesPriorQuery=false`
- **Setup**:
  - 构造测试在线 `Player` 并挂载 `VirtualGameClient`（`state = GameClientState.IN_GAME`）；
  - 注册双通道发包测试 Handler（一个经 `client.sendProtocol` 回复，一个经 `player.getGameClient().sendProtocol` 广播推送）。
- **When**:
  - 通过 `ProtocolSimulationService.invoke` 发起协议模拟调用。
- **Then**:
  - protocol: 返回 `ok=true`，主 `response` 正确匹配，`pushes` 完整捕获间接下发的推送包且顺序一致
  - serverState: 执行严格在目标玩家所属邮箱虚拟线程内串行执行；`GameClient.ACTIVE_CAPTURE.get() == null` 在调用后完全清理
  - sideEffects: 捕获的响应包未进入 `recentMessages` 缓存，未污染 `curMessageSeq`
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 验证 `GameClient.endThreadLocalCapture()`，释放测试玩家。

### TC-04-PROTO-JSON-CODEC Protobuf JSON 双向编解码与非法参数路径校验测试
<!-- meta: { "id": "TC-04-PROTO-JSON-CODEC", "title": "Protobuf JSON 双向编解码与非法参数路径校验测试", "covers": ["BR-04", "EX-03", "AC-05", "DC-03", "DR-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtoJsonCodecTest.java#testBidirectionalJsonCodecAndValidation" } -->
- **覆盖契约标签**：`testTypes=[UNIT, FUNCTIONAL, BOUNDARY, NEGATIVE]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke]`；`variantKeys=[miniClientProtoSimulate]`；`facetIds=[SERIALIZE, VALIDATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备包含多种字段类型（int32/int64/uint32/uint64、bool、enum、string、bytes、repeated、nested message、map）的 Protobuf 消息。
- **When**:
  - 调用 `ProtoJsonCodec.fromJson` 解析合法 JSON、未知字段 JSON、溢出数值 JSON、非法枚举字符串；
  - 调用 `ProtoJsonCodec.toMap` 转换强类型 Message 对象。
- **Then**:
  - protocol: 合法 JSON 正确解析为 Message，`toMap` 输出包含默认值的 `LinkedHashMap` 且枚举展示大写名；非法字段与溢出抛出 `IllegalArgumentException` 并指出具体字段路径
  - serverState: 内存转换无异常崩溃
  - sideEffects: 无副作用
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 无需清理。

### TC-05-WORKBENCH-PLAYERS-AND-TEST-LOGIN 脱敏在线玩家摘要与 VirtualGameClient 登录契约测试
<!-- meta: { "id": "TC-05-WORKBENCH-PLAYERS-AND-TEST-LOGIN", "title": "脱敏在线玩家摘要与 VirtualGameClient 登录契约测试", "covers": ["BR-01", "BR-05", "EX-04", "AC-01", "DC-01", "INV-ONLINE-PLAYER-REQUIRED"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/web/MiniClientGmWorkbenchHttpTest.java#testWorkbenchPlayersAndTestLogin" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, SECURITY, INTEGRATION]`；`entryPointIds=[QUERY:GET /gm-console/api/workbench/players, MUTATE:POST /gm-console/api/workbench/test-login]`；`variantKeys=[workbenchTestLogin]`；`facetIds=[INIT, QUERY, VALIDATE, MUTATE]`；`invariantIds=[INV-ONLINE-PLAYER-REQUIRED]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备在线真实玩家、离线玩家上下文、测试账号上下文；
  - 启动测试 `GmWebConsoleServer`。
- **When**:
  - 请求 `GET /gm-console/api/workbench/players`；
  - 请求 `POST /gm-console/api/workbench/test-login` 复用已在线玩家；
  - 请求 `POST /gm-console/api/workbench/test-login` 驱动 `VirtualGameClient` 登录新测试账号。
- **Then**:
  - protocol: `players` 列表仅包含 `playerId`、`name`、`level`、`hasRealWsClient`、`isVirtualClient`，绝不包含敏感账号、Token、IP 等字段；`test-login` 复用在线玩家时返回 `reused=true`；新登录时驱动真实 `PlayerLoginRequest_01000001` 等待异步结果并返回完整玩家信息
  - serverState: 登录成功后 `VirtualGameClient` 状态被确立为 `GameClientState.IN_GAME`；未在线或登录失败时安全释放，绝不残留半残 `Player`
  - sideEffects: `GameClientManager#removeGameClient` 在虚拟客户端无 `channel` 情况下正常清理，无 NPE 报错
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 清理虚拟测试玩家。

### TC-06-FORCED-TRACE-ISOLATION 隔离强制 Trace 录制与全局 Trace 开关互不串扰测试
<!-- meta: { "id": "TC-06-FORCED-TRACE-ISOLATION", "title": "隔离强制 Trace 录制与全局 Trace 开关互不串扰测试", "covers": ["BR-06", "EX-06", "AC-04", "DC-05", "DR-04"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testForcedTraceIsolationWithoutGlobalPollution" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, UNIT]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke]`；`variantKeys=[isolatedRequestTrace, globalRingTrace]`；`facetIds=[QUERY, SERIALIZE, COMPENSATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 确保全局 `RequestTraceService.getInstance().isEnabled() == false`；
  - 准备在执行期产生资源增减与 Log4j2 `ERROR` 日志的测试业务调用。
- **When**:
  - 调用 `ProtocolSimulationService.invoke`（入参 `withTrace=true`）。
- **Then**:
  - protocol: 回包结构中 `trace` 包含非空 `TraceRecord`，记录了耗时、资源变更流水与错误日志堆栈
  - serverState: 全局 `RequestTraceService.getInstance().isEnabled()` 依然保持 `false`；全局环形缓冲未增加污染；`GameBaseHandler` 检测到已有外层 Builder 跳过重复开启
  - sideEffects: 结束或抛异常后 ThreadLocal `currentBuilder` 严格清理为 `null`
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 验证 `RequestTraceService.getInstance().getCurrentBuilder() == null`。

### TC-07-DIFF-COLLECTION-AND-STATE-DIFF-UTIL 前后状态 Diff 采集与共用工具类 GmStateDiffUtil 测试
<!-- meta: { "id": "TC-07-DIFF-COLLECTION-AND-STATE-DIFF-UTIL", "title": "前后状态 Diff 采集与共用工具类 GmStateDiffUtil 测试", "covers": ["BR-06", "AC-04", "DC-05", "DR-04"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testDiffCollectionAndStateDiffUtil" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, UNIT]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke]`；`variantKeys=[miniClientProtoSimulate]`；`facetIds=[QUERY, MUTATE, PERSIST]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备前后两个状态 Map，包含扁平字段、嵌套 Map 字段、List 增删变动；
  - 准备目标玩家模拟修改模块数值（如金币增加 `100`）。
- **When**:
  - 分别调用 `GmStateDiffUtil.computeFlatDiff` 与 `computeNestedDiff`；
  - 通过 `ProtocolSimulationService.invoke` 执行发包（入参 `withDiff=true`）。
- **Then**:
  - protocol: `computeFlatDiff` 返回 `{path, before, after}` 列表与原 `OpsRepairService` 格式完全一致；`computeNestedDiff` 返回点分路径（如 `currency.gold`）；`invoke` 返回准确的 `diff` 变更项
  - serverState: 仅反映业务 Handler 正常变更，Diff 采集本身为只读操作
  - sideEffects: 无副作用
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 无需清理。

### TC-08-BUSINESS-EXCEPTION-AND-ERROR-PUSH 业务 LogicException 与 PlayerErrorPush 独立提取与结构化呈现测试
<!-- meta: { "id": "TC-08-BUSINESS-EXCEPTION-AND-ERROR-PUSH", "title": "业务 LogicException 与 PlayerErrorPush 独立提取与结构化呈现测试", "covers": ["EX-05", "AC-04", "DC-04"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testBusinessExceptionAndErrorPushStructuredReturn" } -->
- **覆盖契约标签**：`testTypes=[NEGATIVE, FUNCTIONAL]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke]`；`variantKeys=[miniClientProtoSimulate]`；`facetIds=[VALIDATE, SERIALIZE, COMPENSATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备抛出 `LogicException(ErrorMsgEnum.item_not_enough)` 的测试业务 Handler；
  - 准备发送 `PlayerErrorPush_01000099` 的测试业务 Handler。
- **When**:
  - 分别触发协议模拟发包。
- **Then**:
  - protocol: HTTP 保持返回 200，JSON 结果中 `ok=false`；`errorCode` 为对应非零值，`errorName` 为 `"item_not_enough"`，`errorDesc` 为中文提示；若有 `PlayerErrorPush_01000099`，被独立提取至 `errorPush` 字段且不重复出现在 `pushes`
  - serverState: 服务端状态未崩溃，异常被完整捕获并受控返回
  - sideEffects: 记录包含具体玩家与协议号的警告日志
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 无需清理。

### TC-09-PROBE-CLEANUP-SAFETY 异常终端、超时与 ThreadLocal 探针无条件清理安全测试
<!-- meta: { "id": "TC-09-PROBE-CLEANUP-SAFETY", "title": "异常终端、超时与 ThreadLocal 探针无条件清理安全测试", "covers": ["EX-06", "AC-03", "DC-04", "TW-03", "INV-CAPTURE-HOOK-CLEANUP"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testProbeCleanupSafetyUnderException" } -->
- **覆盖契约标签**：`testTypes=[COMPENSATE, NEGATIVE, UNIT]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke]`；`variantKeys=[miniClientProtoSimulate]`；`facetIds=[COMPENSATE]`；`invariantIds=[INV-CAPTURE-HOOK-CLEANUP]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备模拟业务在执行中抛出运行时非受检异常（如 `NullPointerException`）或超时不回包夹具。
- **When**:
  - 发起 `ProtocolSimulationService.invoke`。
- **Then**:
  - protocol: 接口返回受控错误（`ok=false`，`errorCode` 对应超时或系统未知错误）；
  - serverState: 验证嵌套 `finally` 必定执行：`GameClient.ACTIVE_CAPTURE.get() == null`，`RequestTraceService.getInstance().getCurrentBuilder() == null`；后续常规客户端发包行为不受任何残余探针影响
  - sideEffects: 虚拟线程正常恢复空闲
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 断言 ThreadLocal 确实已解绑。

### TC-10-MIRROR-TO-REAL-CLIENT-AND-RATE-IMMUNITY 真实客户端连接零污染、镜像双发与限流序号穿透测试
<!-- meta: { "id": "TC-10-MIRROR-TO-REAL-CLIENT-AND-RATE-IMMUNITY", "title": "真实客户端连接零污染、镜像双发与限流序号穿透测试", "covers": ["BR-05", "AC-03", "DC-04", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testMirrorToRealClientAndRateImmunity" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, INTEGRATION]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke]`；`variantKeys=[miniClientProtoSimulate]`；`facetIds=[VALIDATE, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 构造真实测试 `GameClient` 子类，记录发送帧次数、`curMessageSeq` 与限流计数器；
  - 绑定至在线玩家。
- **When**:
  - `mirrorToRealClient=false` 连续发送 20 次模拟协议（超出每秒 10 包限流阈值，传入大序号 `seq=9999`）；
  - `mirrorToRealClient=true` 发送 1 次模拟协议。
- **Then**:
  - protocol: 两次均在模拟端收到完整回包；
  - serverState: `mirrorToRealClient=false` 时真实客户端物理发送帧数增加 `0`；`needProcess` 放行且未触发限流丢包；真实客户端的 `curMessageSeq` 保持原值不变；`recentMessages` 缓存未写入模拟包；`mirrorToRealClient=true` 时真实客户端收到且仅收到 1 次镜像帧
  - sideEffects: 模拟结束后真实连接发包恢复正常序号校验
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 恢复测试客户端。

### TC-11-ASYNC-HANDLER-EMPTY-CAPTURE-WARN 异步回调型 Handler 无同步回包告警提示测试
<!-- meta: { "id": "TC-11-ASYNC-HANDLER-EMPTY-CAPTURE-WARN", "title": "异步回调型 Handler 无同步回包告警提示测试", "covers": ["BR-05", "AC-03", "DC-04"], "priority": "P1", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#testAsyncHandlerEmptyCaptureWarning" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, WARNING]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke]`；`variantKeys=[miniClientProtoSimulate]`；`facetIds=[SERIALIZE, COMPENSATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备通过 `Future.compose` 异步回调回复的 Handler（如非多阶段登录的特殊异步接口）。
- **When**:
  - 发起协议模拟调用，同步分发返回时异步操作尚未触发回包。
- **Then**:
  - protocol: 接口返回 `ok=true`，主 `response=null`，`warnings` 明确包含 `"本次请求未在同步分发窗口内捕获到回包，若目标协议采用异步Future回调则实际响应与Diff可能延迟发生"`
  - serverState: 提示准确传达给调用方与测试 AI，避免将空回包误判为成功已生效
  - sideEffects: 无未捕获异常
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 无需清理。

### TC-12-WEB-CONSOLE-STATIC-AND-PANELS Web 控制台工作台静态单页、脚本资源与面板集成测试
<!-- meta: { "id": "TC-12-WEB-CONSOLE-STATIC-AND-PANELS", "title": "Web 控制台工作台静态单页、脚本资源与面板集成测试", "covers": ["BR-03", "AC-05", "AC-06", "DC-06", "TW-04"], "priority": "P1", "carrier": "game/src/test/java/cn/game/games/net/game/gm/web/MiniClientGmWorkbenchHttpTest.java#testWebConsoleStaticAndPanels" } -->
- **覆盖契约标签**：`testTypes=[INTEGRATION, FUNCTIONAL]`；`entryPointIds=[QUERY:GET /gm-console, QUERY:GET /gm-console/workbench.js, QUERY:GET /gm-console/panels/:panelFile]`；`facetIds=[QUERY]`；`bypassesPriorQuery=false`
- **Setup**:
  - 启动测试 `GmWebConsoleServer`。
- **When**:
  - 请求 `GET /gm-console`、`GET /gm-console/workbench.js`、`GET /gm-console/api/panels`、`GET /gm-console/api/workbench/goods-catalog`、`GET /gm-console/panels/shop.html`、`GET /gm-console/panels/common_toolbox.html`，并执行 `QuickGmCommandTest` 验证 `item.set`、`player.setLevel`/`player.setVip`（含 `nearLevelUp=true` 后 +1 经验升级）与 `player.openAllFunc`。
- **Then**:
  - protocol: `index.html` 正常返回且包含业务测试台门户（`panelPortalView`）、宽屏双栏全局快捷 GM 抽屉（`quickGmBackdrop`、`min(860px, 95vw)`、全物品 2 级联动下拉 `qgmGoodsCategory`/`qgmGoodsItem`）、开发者诊断抽屉（`panelDevDrawer`）、SDK v2（`invokeProto`/`setResource`/`setPlayerLevel`/`inspectPlayer`/`resetModules`/`getGoodsCatalog`）、主题切换控件（`selTheme`）与两套浅色主题；`index.html` 与 `workbench.js` 响应头携带 `Cache-Control: no-store` 且在 `DEV` 与 `PRODUCTION` 模式下均支持免重启磁盘热重载；`GET /gm-console/api/workbench/goods-catalog` 在 `PRODUCTION` 短路返回空目录，在 `DEV/TEST` 返回全物品大类及带 `canSet`/`canDel` 能力标记的条目；`workbench.js` 包含 `matchedPanels` 业务测试页关联且无硬编码暗底残留；`shop.html` 与 `common_toolbox.html`（含 2 级物品联动）可免重启热读取；`item.set`、`player.setLevel`（差 1 经验 +1 触发升级）、`player.setVip` 与 `player.openAllFunc` 行为准确
  - serverState: Web 服务正常响应
  - sideEffects: 静态文件服务无状态副作用
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 关闭 Web 服务。

### TC-LEGACY-GM-CONSOLE 既有 GM 控制台端点、端口保护与 X-GM-Token 鉴权回归测试
<!-- meta: { "id": "TC-LEGACY-GM-CONSOLE", "title": "既有 GM 控制台端点、端口保护与 X-GM-Token 鉴权回归测试", "covers": ["BR-01", "AC-01", "DC-01", "DC-06", "INV-LEGACY-GM-CONSOLE-INTACT"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/web/MiniClientGmWorkbenchHttpTest.java#verifyLegacyGmConsoleEndpoints" } -->
- **覆盖契约标签**：`testTypes=[CHARACTERIZATION, COMPATIBILITY]`；`entryPointIds=[QUERY:GET /gm-console/api/bootstrap, QUERY:GET /gm-console/api/panels, MUTATE:POST /gm-console/api/execute]`；`variantKeys=[legacyGmConsoleEndpoints]`；`facetIds=[QUERY, MUTATE, RESET]`；`invariantIds=[INV-LEGACY-GM-CONSOLE-INTACT]`；`bypassesPriorQuery=false`
- **Setup**:
  - 启动测试 `GmWebConsoleServer`；
  - 准备既有 GM 指令（如 `time.status`）调用。
- **When**:
  - 请求 `GET /gm-console/api/bootstrap`、`GET /gm-console/api/panels`、`POST /gm-console/api/execute`；
  - 尝试绑定 `17011` 端口启动服务。
- **Then**:
  - protocol: `bootstrap`、`panels`、`execute` 响应结构与历史完全一致；绑定 `17011` 端口抛出异常阻断启动
  - serverState: 既有 GM 功能行为零退化
  - sideEffects: 端口冲突保护机制生效
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 关闭测试服务。

### TC-LEGACY-WS-CLIENT-SEND 既有 WebSocket 客户端发包与冷重载表征回归测试
<!-- meta: { "id": "TC-LEGACY-WS-CLIENT-SEND", "title": "既有 WebSocket 客户端发包与冷重载表征回归测试", "covers": ["BR-05", "AC-03", "DC-04", "TW-02", "INV-CAPTURE-HOOK-CLEANUP"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#verifyWebsocketGameClientSendCharacterization" } -->
- **覆盖契约标签**：`testTypes=[CHARACTERIZATION, COMPATIBILITY]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke]`；`variantKeys=[websocketGameClientSend]`；`facetIds=[VALIDATE, SERIALIZE, MUTATE, PERSIST]`；`invariantIds=[INV-CAPTURE-HOOK-CLEANUP]`；`bypassesPriorQuery=true`
- **Setup**:
  - 准备拥有持久化存储的测试玩家及真实 WebSocket `GameClient`，且不先执行查询协议（`bypassesPriorQuery=true`）；
  - 初始状态已落库。
- **When**:
  - 在无 ThreadLocal 探针的正常环境下，通过真实客户端发送协议推进业务变更；
  - 触发落库保存并驱逐内存玩家实例。
- **Then**:
  - protocol: 协议正常发送并通过 WebSocket 回包，`curMessageSeq` 正常递增；
  - serverState: 正常业务逻辑推进，数据持久化成功
  - sideEffects: 无探针挂载，`recentMessages` 正常缓存发包历史
  - persistenceColdReload: 重新从数据库执行 `selectById` 冷重载玩家实体，校验实体字段已持久化且与回包预期完全一致（冷重载实体校验）
- **Cleanup**:
  - 清理测试玩家存储。

### TC-13-PLATFORM-FULL-OPTIMIZATION GM 平台全链路增强（RBAC+审计、并发防刷、快照Diff、活动调度、全模式运维诊断）测试
<!-- meta: { "id": "TC-13-PLATFORM-FULL-OPTIMIZATION", "title": "GM 平台全链路增强测试", "covers": ["BR-07", "AC-01", "AC-05", "AC-06"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/GmPlatformOptimizationTest.java" } -->
- **覆盖契约标签**：`testTypes=[UNIT, INTEGRATION, SECURITY]`；`entryPointIds=[MUTATE:POST /gm-console/api/proto/invoke-concurrent, QUERY:GET /gm-console/api/ops/health, QUERY:GET /gm-console/api/ops/audit]`
- **Setup**: 加载配置管理器与测试玩家，配置临时 `@TempDir` JSONL 审计路径及多角色 RBAC Token。
- **When**: 执行 RBAC 授权/越权拒绝、审计写入筛选、并发 5 线程模拟协议防刷对比、快照保存与跨步 Diff 对比、`ActivityGm` 开启/结束/销毁/触发周期事件、`ServerDiagnosticsService`/`ConfigHealthService`/`OpsPlayerQueryService`/`CrossClusterDiagnosticsService` 调用与 HTTP 端点安全检查。
- **Then**:
  - `READONLY`/`OPERATOR`/`REPAIR`（限定 `OPS_SAFE + OPS_REPAIR`）/`ADMIN` 角色分级拦截、引号命令绕过防护（fail-closed）与 401/403 审计持久化生效；
  - 并发连发正确聚合错误码与 `aggregateDiff` 并识别多成功防刷风险；
  - `gm.snapshot.diff` 准确输出字段级变化；
  - `sendOpsMail` 校验附件物品有效性并经玩家队列修改；离线检索 `PRODUCTION` 仅精确查、`DEV` 全库轻量模糊查；
  - 畸形 JSON 返回 HTTP 400；`GmDispatcher` 对 `dryRunSupported=false` 动作强拦 `dryRun=true`；`readOnly=true`（如 `gm.inspect`/`gm.snapshot.list`）跳过 `PlayerWriteGuard` 在 `WRITE_PROTECTED` 下仍可读且写操作透传底层 `SaveFailure` 根因；`test-login` 自建纯内存玩家归入免落盘沙盒模式；`FeatureWorkbenchService.commonActions` 双键收录 `gm.inspect` 与 `time.status`；`ProtoGm` 目录指令具备 `readOnly=true` 且 `READONLY` 角色可用；`OpsRepairService.execute` 合并顶层 `GmExecContext.isDryRun()` 不真改玩家数据、参数校验安全且优先记录 HTTP 认证操作人；64 位雪花全服邮件 ID 经 `NotifyDelGlobalGmMailRequest_7d000062(int64)` 编解码及 `MailHelper.removeGlobalMail` 不截断；三套新面板（`player_inspector.html`/`activity_scheduler.html`/`config_center.html`）可热读取、JS 语法零错误且全模式诊断接口行为受控。
- **Cleanup**: 清理临时系统属性、测试玩家及内存审计缓冲。

### TC-LEGACY-REPAIR-DIFF 既有修数服务 OpsRepairService 状态 Diff 表征一致性测试
<!-- meta: { "id": "TC-LEGACY-REPAIR-DIFF", "title": "既有修数服务 OpsRepairService 状态 Diff 表征一致性测试", "covers": ["BR-06", "AC-04", "DC-05", "INV-LEGACY-GM-CONSOLE-INTACT"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/proto/ProtocolSimulationServiceTest.java#verifyLegacyRepairDiffConsistency" } -->
- **覆盖契约标签**：`testTypes=[CHARACTERIZATION, COMPATIBILITY]`；`entryPointIds=[MUTATE:POST /gm-console/api/execute]`；`variantKeys=[legacyGmConsoleEndpoints]`；`facetIds=[PERSIST]`；`invariantIds=[INV-LEGACY-GM-CONSOLE-INTACT]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备 `OpsRepairService` 测试修数环境；
  - 准备包含修改前后数据的持久化实体。
- **When**:
  - 执行 `OpsRepairService` 具名修数算子，比较重构前后调用 `GmStateDiffUtil` 产生的 Diff 结果。
- **Then**:
  - protocol: `computeStateDiff` 返回的 `{path, before, after}` 结果与原实现严格一致（零差异）
  - serverState: 修数审计日志字段格式保持不变
  - sideEffects: 无意外状态修改
  - persistenceColdReload: 验证修数实体在持久化落库后冷重载通过（`selectById`）
- **Cleanup**:
  - 清理修数测试数据。
