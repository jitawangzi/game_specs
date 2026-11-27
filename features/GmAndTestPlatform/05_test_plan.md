# 测试计划：`GmAndTestPlatform`（批次 A：`gm-test-platform-v1` + 批次 B：`gm-test-platform-b` + 批次 C：`gm-test-platform-c` + 批次 D：`gm-test-platform-d`）

- **Feature**: `GmAndTestPlatform`
- **TaskId**: `gm-test-platform-d`
- **Tier**: `T3`（`PLAN` 阶段，TDD 前置测试计划与覆盖契约）
- **依据需求**: [01_server_rules.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/01_server_rules.md)（`BR-01`~`BR-19`、`EX-01`~`EX-15`、`AC-01`~`AC-18`）
- **依据设计**: [06_design_contract.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/06_design_contract.md)（`DC-01`~`DC-21`、`DR-01`~`DR-12`、`TW-01`~`TW-08`）
- **影响契约**: [04_change_impact.json](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/04_change_impact.json)
- **实施计划**: [08_implementation_plan.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/08_implementation_plan.md)

---

## 一、 功能点清单

1. **构建参数与协议生成卫生（`AC-01` / `DC-02` / `DC-04` / `DC-08` / `DR-01`）**：
   - 根 `pom.xml` 配置 `<parameters>true</parameters>` 支持运行时 `-parameters` 参数名反射。
   - `TestMsg.proto` 新增 `0x6f000100`~`0x6f000109` 5 对结构化请求/响应消息，经 `protocol.bat` 编译生成且不破坏 `TestHandler` 既有协议处理方法。
   - 清理 `TestHandler` 闲置 `1280` 线程池与 `MiscGm#ssss` 本地写文件及 `Thread.sleep` 阻塞测试代码。
2. **注解自描述 GM 内核与 Schema 元测试（`BR-02` / `DC-02` / `DC-03` / `TW-01`）**：
   - `@GmGroup`、`@GmAction`、`@GmParam` 驱动扫描与 `-parameters` 真实参数名绑定（禁止 `arg0`/`arg1`）。
   - 启动期重名/别名冲突快速失败；生成带 `schemaVersion` 的 `GmSchemaCatalog` 并按 `RunMode` 裁剪。
   - `GmCommandTokenizer` 支持单/双引号包裹、转义字符与未闭合引号明确报错；`GmResult`（`schemaVersion="1.0"`、`System.nanoTime()` 计算 `elapsedMs`、`dryRun`/`diff` 预留）；玩家队列 `Processor#process` + `PlayerWriteGuard` 路由与异常隔离。
3. **`RunMode` 三级安全基线与 `0x77` 兼容收敛（`BR-01` / `EX-01` / `DC-01` / `DC-04` / `INV-PROD-GATE`）**：
   - `GmSecurityTier`（`DEV_TEST_ONLY`、`OPS_SAFE`、`OPS_REPAIR`）分级管控；`RunMode.PRODUCTION` 硬拒绝 `DEV_TEST_ONLY`（`ErrorMsgEnum.production_gm_not_allow`）与 `0x6f` 测试协议，`0x77` 严格校验 `isGm`（未通过返回 `ErrorMsgEnum.gm_not`）；非生产模式放行任意账号/IP。
   - `GmRegistry` / `AbstractGm` 兼容桥接既有 `*Gm` 文本命令与 `0x77` `GmHandler#tdLv` / `GmPlayerRequest_77000021` 行为不变。
4. **通用配置表协议查询 `config.*`（`BR-03` / `EX-03` / `DC-05` / `DR-02`）**：
   - 基于 `WatchServiceManager#getResources()` 自适应扫描 `MAP_BY_ID`（如 `ShopItemManager`）、`GROUPED_LIST`（如 `RandomGroupManager`）、`GLOBAL_CONST`（`GlobalConst`）三形态。
   - `config.tables`、`config.list`（`pageSize` 默认 50、硬上限 200、合法/非法字段过滤）、`config.get`（缺失 ID/未知表返回 `config_data_not_found`），字段级 Jackson 一致序列化 `int[]`/`int[][]`/`Map`。
5. **协议目录与错误码自描述 `proto.catalog`（`BR-04` / `EX-03` / `DC-06` / `DR-02`）**：
   - 结合 `PbProtocol`、`DispatcherImpl#getModuleHandlers()`、`BaseHandler#getRegisteredCmds()` 与 `ErrorMsgEnum.values()` 导出带 `schemaVersion` 的协议目录。
   - 校验 `Request + 1 = Response`（名称含 `Response` 才配对，否则 `null`）、`Push` 收集、Protobuf Descriptor 递归深度上限 `8`、无源码部署注释降级为空串 `""`。
6. **只读白盒玩家态观测 `gm.inspect`（`BR-05` / `EX-04` / `DC-07` / `DR-03` / `INV-INSPECT-READONLY`）**：
   - `BasePlayerModule#inspectState()` 字段级只读提取，不调用业务 getter、不触发懒写库。
   - 独立分表 / `@JsonIgnore` 核心集合模块（`MailModule`、`FriendModule`、`BattleModule`、`InviteModule`、`AbstractItemNoStackModule`、`AttrModule`）覆写输出只读摘要。
   - `gm.inspect` 在目标玩家虚拟线程只读采集，单模块异常隔离 `{"_inspectError": "..."}`，`scope="global"` 返回明确未支持错误。
7. **`0x6f` 端到端协议、Trace 预留与 `simulationclient` 最小辅助（`BR-06` / `BR-07` / `DC-08` / `DC-09` / `TW-03` / `INV-RUNTIME-IDENTITY`）**：
   - 完整驱动 `0x6f000100`~`0x6f000109` 与 `TestGmCmdRequest_6f000001`，校验 `TestGmExecResponse_6f000103` 关联元数据（`player_id`、`msg_id`、`msg_name`、`seq`、`timestamp_ms` 走 `DateUtil.currentTimeMillis()`、`trace_id`）。
   - `runtimeIdentity <nonce>` 探针响应格式 `CHARACTERIZATION` 回归完全不变。
   - `Client#gm(action, jsonArgs)` 及 `ServerTestContext` / `ClientBaseScenarioTest` 透传辅助验证。
8. **跨平台 JVM 虚拟时钟与工具类全面收敛（`BR-08` / `EX-05` / `EX-06` / `AC-06` / `AC-07` / `DC-10` / `DR-05` / `TW-02`）**：
   - `DateUtil` 统一引入线程安全 `offsetMillis`，全量收敛 16 处直调系统时钟方法；
   - `WeekSequenceUtils`（4 处）、`MonthSequenceUtils`（4 处）及 `GuildManager`（3 处）统一收敛至 `DateUtil` 虚拟时间；
   - 非生产环境下 `VirtualClockService` 将虚拟时间偏移落盘至本地文件（默认 `logs/virtual-clock.properties`），启动期自动恢复，损坏时平稳退化为 0L；
   - 生产环境（`RunMode.PRODUCTION`）硬阻断文件加载与任何修改时钟指令；
   - 时间倒退（包含正偏移归零）默认拦截（`allowBackward=false`），需显式开启并在 `GmResult.warnings` 中生成不可逆风险告警；
   - 玩家登录刷新若检测到 `refreshDay > DateUtil.getDay()` 输出 WARN 告警。
9. **全局定时任务受影响边界与一站式跨周期结算动作（`BR-09` / `AC-06` / `DC-11` / `DR-05` / `TW-02`）**：
   - 明确 JVM/Quartz/Spring Cron 基于物理时钟的线程唤醒边界，`GameServer.kickClientsAfterChangeTime` 保持物理时钟检测，避免虚拟调时误踢玩家；
   - 提供跨平台 GM 动作集：`time.status`、`time.offset`、`time.set`、`time.reset`，并兼容保留 `PlayerGm#time`（摆脱 Linux root 依赖）；
   - 当虚拟调时跨越日、周、月边界时，在玩家虚拟线程内有序触发 `PlayerHelper.refresh`，并广播 `SystemTimeChange`、`NewDay`、`NewWeek`、`NewMonth` 事件；
   - `kickClients` 默认 `false`（推送 `PlayerResetPush_01100016`），显式 `true` 时断开连接。
10. **`GameServer` 内建纯前端 JSON 驱动 Web 控制台（`BR-10` / `EX-07` / `AC-08` / `DC-12` / `DR-06` / `TW-03`）**：
    - `game` 模块引入 `vertx-web`，启动 `GmWebConsoleServer`，支持配置 `gm.http.enabled`、`gm.http.port`（默认 `18080`，严禁使用 `17011`）、`gm.http.host`；
    - 纯前端 JSON 驱动，100% 复用批次 A 内核服务：提供 `GET /gm-console/api/bootstrap`、`POST /gm-console/api/execute`、`GET /gm-console/api/panels` 与 `/gm-console` 静态资源单页；
    - 提供 Schema 自动表单渲染、虚拟时钟快捷控制栏、以及白盒观测/配表/协议内置视图。
11. **Web 控制台磁盘面板热重载与生产态安全隔离（`BR-11` / `EX-08` / `AC-09` / `AC-10` / `DC-12` / `DR-06` / `TW-03`）**：
    - 非生产环境动态扫描磁盘 `gm-console/panels/*.html` 面板片段，免重启热重载；
    - 面板文件读取严格执行正则安全字符匹配与 `Path.normalize()` 路径校验，阻断 `..` 路径穿越；
    - 生产环境（`RunMode.PRODUCTION`）强制绑定回环地址 `127.0.0.1`、物理裁剪 `DEV_TEST_ONLY` 动作、硬拦截非授权调用、禁用外部磁盘面板；
    - 鉴权开关 `gm.http.requireAuth`（生产强制，非生产可选）：比对 `X-GM-Token` 请求头，常量时间匹配，鉴权失败拒绝访问。
12. **非生产请求 `Trace` 录制与多维索引查询（`BR-12` / `EX-09` / `AC-11` / `DC-13` / `DR-07` / `TW-05`）**：
    - 非生产开启（生产硬阻断零开销）；
    - 请求级上下文（`traceId`、`playerId`、`msgId`、`seq`、`elapsedMs`）；
    - `PlayerHelper` 挂钩采集资源增减流水 `(configId, delta, opType)`；
    - 采集业务异常与 Log4j2 `ERROR` 日志（`loggerName`、`message`、`exceptionClass`）；
    - 有界环形缓冲（默认 500、上限 2000）；`gm.trace.start`/`stop`/`status`/`query`/`clear` 多维查询。
13. **模块默认反射 `resetForTest()` 与特例覆写（`BR-13` / `EX-09` / `EX-10` / `AC-12` / `DC-14` / `DR-08` / `TW-04`）**：
    - `BasePlayerModule.resetForTest()`：跳过 `static`/`transient`/`synthetic`/`Logger`/`Player`；容器原地 `.clear()`，原子类归零，非 final 标量归默认值；
    - 覆写钩子 `afterResetForTest()` 适配 `BattleModule`、`ItemModule`、`CurrencyModule`；
    - `gm.resetModule`（`scope=PLAYER`）支持模块名或 `"all"`，未知模块明确报错。
14. **非生产玩家本地快照 `gm.snapshot.*` 与强制落盘冷重载 `gm.flushAndColdReload`（`BR-14` / `EX-09` / `EX-10` / `AC-13` / `DC-15` / `DR-07` / `TW-05`）**：
    - 快照管理：`PlayerData` 标量 + `CborSnappyUtil.compress(modules)`，支持 `save`/`restore`/`list`/`delete`（单玩家上限 20 槽位，LRU 淘汰）；
    - `gm.flushAndColdReload`：先 `saveClientCache` 落盘（失败中止不驱逐），成功后从 `PlayerManager` 驱逐旧实例，再 `loadPlayerFromDb` 冷重载新实例并恢复在线会话。
15. **`cn.game.util.Rnd` 随机源全量收敛与可控随机 `gm.rng.*`（`BR-15` / `EX-09` / `EX-11` / `AC-14` / `DC-16` / `DR-08` / `TW-04`）**：
    - 收敛 6 处绕过 `getRandom()` 的方法；
    - 可控随机控制器（零生产开销）：支持固定种子 `seed`、预设整数/浮点序列 `sequence` 消费与耗尽回退；
    - `gm.rng.seed`/`sequence`/`status`/`reset`。
16. **生产受控 `OPS_REPAIR` 具名修数服务、在线/离线互斥、`dryRun` Diff、审计日志与热重载重扫（`BR-16` / `EX-12` / `AC-15` / `DC-17` / `DC-18` / `DR-09` / `DR-10` / `TW-06`）**：
    - `@GmGroup(name="repair")`，具名修数算子（`tdlv`、`questState`、`battleHighest`、`recalcPower`、`deductDuplicateItem`、`dataFix`）；
    - 在线投递玩家虚拟线程；离线分布式锁 `LockUtil` + 二次在线检查 + `loadPlayerFromDb` + `finally` 强制 `PlayerHelper.clearPlayer`；
    - `dryRun=true` 零副作用沙箱克隆与字段级 JSON Diff（填充 `GmResult.diff`）；
    - 持久化 JSONL 审计日志（`logs/ops-repair-audit.jsonl`）；
    - `repair.rescan`（别名 `gm.hotReloadScan`）热更新重扫。
11. **`simulationclient` `0x6f` 结构化查询 API 与 `GmClientResult` 结果模型扩展（`BR-17` / `EX-13` / `AC-16` / `DC-19` / `TW-07`）**：
    - `Client.java` 新增 4 对 `0x6f` 协议同步调用方法：`fetchGmSchema`、`queryConfigTables/List/Get`、`fetchProtoCatalog`、`inspectPlayer`，解析响应 JSON 为 `Map<String, Object>`。
    - JSON 解析异常容错（`EX-13`）：响应空或格式非法抛出清晰异常。
    - `GmClientResult.java` 扩展 `dryRun` 与 `diff` 字段及 Getter/Setter，新增 `getDataAsMap()`、`getDiffAsList()` 与 `requireOk()` 成功断言。
12. **`WhiteBoxTestKit` 黑白盒一体化测试 SDK、`ClientBaseScenarioTest` 自动复位与规范更新（`BR-18` / `BR-19` / `EX-14` / `EX-15` / `AC-17` / `AC-18` / `DC-20` / `DC-21` / `DR-11` / `DR-12` / `TW-07` / `TW-08`）**：
    - `WhiteBoxTestKit.java` 封装 Arrange 原语（`resetModules`、`saveSnapshot`/`restoreSnapshot`/`listSnapshots`/`deleteSnapshots`、`setVirtualTimeOffset`/`setVirtualTime`/`resetVirtualTime`、`seedRng`/`sequenceRng`/`resetRng`）。
    - 黑盒发包 + 白盒 Trace 录制闭环（`sendAndTrace`、`traceExecution`、`TracedResponse<T>`），支持 `assertNoServerErrors`、`assertResourceDelta`（兼容 `add`/`isAdd` 键与 `opType` 校验）、`assertHasResourceEvent`。
    - 白盒模块自省与点分路径（`inspectModule`、`inspectModuleField`、`assertModuleFieldEquals` 支持跨数值类型等价比较）。
    - 强制落盘冷重载（`flushAndColdReload`）：断言 `reloadedFromDb==true` 且 `oldIdentityHash != newIdentityHash`，触发会话重连同步回调。
    - `cleanupAll()` 最佳努力按脏标记复位 Trace、随机源与虚拟时钟；`ClientBaseScenarioTest` 内建持有 `whiteBox` 并在 `run()` 的 `finally` 块中自动清理。
    - `client-test.md` 新增第 10 节《AI 黑盒 + 白盒一体化测试标准流程》，示范场景 `ClientWhiteBoxTemplateTest` 编译无误。

---

## 二、 状态流转与安全门禁链路说明

```mermaid
flowchart TD
    Entry["协议入口: 0x6f (TestHandler) / 0x77 (GmHandler) / 文本指令"] --> ModeCheck{"ServerContext.getRunMode()"}
    ModeCheck -->|PRODUCTION & 0x6f| Deny0x6f["TestHandler 未注册 0x6f000100..108 / 6f000001; 若触达执行则返回 production_gm_not_allow"]
    ModeCheck -->|PRODUCTION & 0x77| CheckIsGm{"player.getData().getIsGm()"}
    CheckIsGm -->|false| DenyGm["返回 ErrorMsgEnum.gm_not"]
    CheckIsGm -->|true| TierCheck
    ModeCheck -->|DEV / TEST / CHECK / PRESSURE| ProbeCheck{"cmd 匹配 runtimeIdentity ?"}
    ProbeCheck -->|Yes| LegacyIdentity["保持原节点身份 JSON 响应 (INV-RUNTIME-IDENTITY)"]
    ProbeCheck -->|No| ParseInput["GmCommandTokenizer.tokenize / JSON params_json 绑定"]
    ParseInput -->|解析或类型错误| FailParam["GmResult(ok=false, gm_cmd_param)"]
    ParseInput -->|合法| TierCheck{"GmSecurityTier 校验"}
    TierCheck -->|PRODUCTION & DEV_TEST_ONLY| DenyProd["返回 production_gm_not_allow (INV-PROD-GATE)"]
    TierCheck -->|允许执行| ScopeCheck{"涉及特定玩家态?"}
    ScopeCheck -->|全局只读 config.* / proto.catalog / gm.schema| DirectExec["只读服务执行并返回结构化 GmResult"]
    ScopeCheck -->|玩家级动作 / gm.inspect| OnlineCheck{"目标玩家在线?"}
    OnlineCheck -->|否| FailOffline["GmResult(ok=false, player_not_online)"]
    OnlineCheck -->|是| QueueDispatch["Processor#process(playerId) + PlayerWriteGuard 队列串行"]
    QueueDispatch -->|gm.inspect| ReadOnlyInspect["BasePlayerModule#inspectState() 零 getter / 零写库采集"]
    QueueDispatch -->|状态变更 GM| LegacyOrNewMutate["执行业务变更 (0x77 / legacyTextGm / structuredGmExec) -> 原有保存契约"]
```

---

## 三、 覆盖矩阵

### 3.1 需求与设计条款覆盖表

| 条款 ID | 摘要 | 覆盖 Case IDs | 自动化载体路径 |
|---|---|---|---|
| `BR-01` | `RunMode` 安全基线、分级与 `0x77` 收敛 | `TC-A02-PROD-SECURITY` | Path A JVM 单测 |
| `BR-02` | 自描述 GM 内核、`-parameters`、分词、`GmResult`、元测试与历史清理 | `TC-A01-PROTO-COMPILE-HYGIENE`, `TC-A02-META-SCHEMA`, `TC-A02-TOKENIZER-AND-RESULT`, `TC-A02-LEGACY-TEXT-GM` | Path A JVM 单测 / 元测试 |
| `BR-03` | 统一配置表查询 `config.*` 与一致性 JSON | `TC-A03-CONFIG-QUERY` | Path A JVM 单测 |
| `BR-04` | 协议目录与 `ErrorMsgEnum` 错误码自描述 | `TC-A03-PROTO-CATALOG` | Path A JVM 单测 |
| `BR-05` | `gm.inspect` 只读白盒与分表覆写 | `TC-A04-INSPECT-READONLY` | Path A JVM 单测 |
| `BR-06` | `0x6f` 结构化测试协议、Trace 预留与 `runtimeIdentity` | `TC-A01-PROTO-COMPILE-HYGIENE`, `TC-A05-RUNTIME-IDENTITY`, `TC-A05-WS-END-TO-END` | Path A Handler 测试 (+ 可选 Path B) |
| `BR-07` | `simulationclient` 最小 `gm(action, jsonArgs)` 辅助 | `TC-A05-WS-END-TO-END`, `TC-A05-CLIENT-GM-HELPER` | Path A 客户端封装单测 (+ 可选 Path B) |
| `EX-01` | 生产环境硬拒绝 `0x6f`/`DEV_TEST_ONLY` 与 `0x77` `isGm` | `TC-A02-PROD-SECURITY` | Path A JVM 单测 |
| `EX-02` | 参数/命令/目标玩家错误隔离，无脏写与线程中断 | `TC-A02-TOKENIZER-AND-RESULT`, `TC-A05-WS-END-TO-END` | Path A JVM 单测 |
| `EX-03` | 未知表/非法过滤报错与 `pageSize <= 200` 体量保护 | `TC-A03-CONFIG-QUERY`, `TC-A03-PROTO-CATALOG` | Path A JVM 单测 |
| `EX-04` | `inspectState`/`gm.inspect` 零副作用与单模块异常隔离 | `TC-A04-INSPECT-READONLY` | Path A JVM 单测 |
| `AC-01` | `TestMsg.proto` 生成无冲突与全工程编译/测试编译通过 | `TC-A01-PROTO-COMPILE-HYGIENE` | Maven 构建检查 + Path A |
| `AC-02` | 元测试、分词、参数绑定、`GmResult`、`RunMode` 与 `0x77` 一致性 | `TC-A02-META-SCHEMA`, `TC-A02-TOKENIZER-AND-RESULT`, `TC-A02-PROD-SECURITY`, `TC-A02-LEGACY-TEXT-GM` | Path A JVM 单测 / 元测试 |
| `AC-03` | `config.tables`/`list`/`get` 与 `proto.catalog` 合约验证 | `TC-A03-CONFIG-QUERY`, `TC-A03-PROTO-CATALOG` | Path A JVM 单测 |
| `AC-04` | `gm.inspect` 虚拟线程安全读取与多次调用状态零变化 | `TC-A04-INSPECT-READONLY` | Path A JVM 单测 |
| `AC-05` | `0x6f` 端到端闭环、`Client#gm` 与 `runtimeIdentity` 回归 | `TC-A05-RUNTIME-IDENTITY`, `TC-A05-WS-END-TO-END`, `TC-A05-CLIENT-GM-HELPER` | Path A Handler/Client 测试 (+ 可选 Path B) |
| `DC-01` | `GmSecurityTier`、`PRODUCTION` 裁剪/拦截与 `isRequireAuth` | `TC-A02-PROD-SECURITY`, `TC-A02-META-SCHEMA` | Path A JVM 单测 |
| `DC-02` | `@GmGroup`/`@GmAction`/`@GmParam`、`-parameters` 与冲突快速失败 | `TC-A02-META-SCHEMA`, `TC-A02-TOKENIZER-AND-RESULT` | Path A JVM 单测 |
| `DC-03` | `GmCommandTokenizer` 双模解析与 `GmResult` 字段/计时规范 | `TC-A02-TOKENIZER-AND-RESULT`, `TC-A02-LEGACY-TEXT-GM` | Path A JVM 单测 |
| `DC-04` | `Processor#process` 队列串行、清理 `1280`/`MiscGm` 与 `0x77` 收敛 | `TC-A01-PROTO-COMPILE-HYGIENE`, `TC-A02-TOKENIZER-AND-RESULT`, `TC-A02-PROD-SECURITY`, `TC-A02-LEGACY-TEXT-GM` | Path A JVM 单测 |
| `DC-05` | `ConfigQueryService` 三形态自适应、分页/过滤与字段序列化 | `TC-A03-CONFIG-QUERY` | Path A JVM 单测 |
| `DC-06` | `ProtoCatalogService` 配对规则、深度 `8` 限制与注释降级 | `TC-A03-PROTO-CATALOG` | Path A JVM 单测 |
| `DC-07` | `BasePlayerModule#inspectState` 覆写、`scope` 拒错与异常隔离 | `TC-A04-INSPECT-READONLY` | Path A JVM 单测 |
| `DC-08` | `6f000100`~`6f000109` 协议、Trace 字段、`DateUtil` 时间戳与 `6f000001` | `TC-A01-PROTO-COMPILE-HYGIENE`, `TC-A05-RUNTIME-IDENTITY`, `TC-A05-WS-END-TO-END` | Path A Handler 测试 |
| `DC-09` | `Client#gm` / `GmClientResult` 与 `ServerTestContext` 透传 | `TC-A05-WS-END-TO-END`, `TC-A05-CLIENT-GM-HELPER` | Path A Client 测试 |
| `DR-01` | `protocol.bat` 生成不破坏既有 `TestHandler` 逻辑 | `TC-A01-PROTO-COMPILE-HYGIENE`, `TC-A05-RUNTIME-IDENTITY` | Path A + 生成产物校验 |
| `DR-02` | 大表分页上限 `200` 与非贪婪字段序列化防内存冲击 | `TC-A03-CONFIG-QUERY`, `TC-A03-PROTO-CATALOG` | Path A JVM 单测 |
| `DR-03` | `inspectState` 禁调 getter / 禁写库 / 禁状态自愈 | `TC-A04-INSPECT-READONLY` | Path A JVM 单测 |
| `DR-04` | 玩家队列超时/异常捕获记录日志且不阻塞事件循环 | `TC-A02-TOKENIZER-AND-RESULT` | Path A JVM 单测 |
| `TW-01` | GM Schema 元测试强制门禁 | `TC-A02-META-SCHEMA`, `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A 元测试 |
| `TW-02` | 内核、分词、配置查询、协议目录、只读自省与虚拟时钟纯单元测试 | `TC-A02-TOKENIZER-AND-RESULT`, `TC-A03-CONFIG-QUERY`, `TC-A03-PROTO-CATALOG`, `TC-A04-INSPECT-READONLY`, `TC-B06-VIRTUAL-CLOCK-UTILS`, `TC-B06-TIME-SETTLEMENT`, `TC-B07-BACKWARD-GUARD-PERSIST` | Path A JVM 单测 |
| `TW-03` | `0x6f` 端到端、`Client#gm` 与 `runtimeIdentity` 回归 | `TC-A05-RUNTIME-IDENTITY`, `TC-A05-WS-END-TO-END`, `TC-A05-CLIENT-GM-HELPER`, `TC-B08-WEB-CONSOLE-API`, `TC-B09-PANEL-HOT-RELOAD-SECURITY`, `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A (+ 可选 Path B 标注) |
| `BR-08` | 跨平台 JVM 虚拟时钟与时间工具类全面收敛 | `TC-B06-VIRTUAL-CLOCK-UTILS`, `TC-B06-TIME-SETTLEMENT`, `TC-B07-BACKWARD-GUARD-PERSIST` | Path A JVM 单测 |
| `BR-09` | 全局定时任务边界与一站式跨周期结算动作 | `TC-B06-TIME-SETTLEMENT` | Path A JVM 单测 |
| `BR-10` | `GameServer` 内建纯前端 JSON 驱动 Web 控制台架构与 API | `TC-B08-WEB-CONSOLE-API`, `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A 集成测试 (真实 HTTP 端口) |
| `BR-11` | Web 控制台磁盘面板免重启热重载与生产态安全隔离 | `TC-B09-PANEL-HOT-RELOAD-SECURITY`, `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A 集成测试 |
| `EX-05` | 虚拟时钟生产态硬阻断与向后倒退拦截防护 | `TC-B07-BACKWARD-GUARD-PERSIST`, `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A JVM 单测 |
| `EX-06` | 虚拟时钟持久化状态文件缺失/损坏平稳容错降级 | `TC-B07-BACKWARD-GUARD-PERSIST` | Path A JVM 单测 |
| `EX-07` | Web 控制台端口冲突保护（拒绝 17011）与非法请求隔离 | `TC-B08-WEB-CONSOLE-API`, `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A 集成测试 |
| `EX-08` | Web 控制台面板路径穿越严格防护与生产磁盘面板禁用 | `TC-B09-PANEL-HOT-RELOAD-SECURITY`, `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A 集成测试 |
| `AC-06` | 跨平台虚拟时钟与工具类联动收敛及无特权跨天结算验证 | `TC-B06-VIRTUAL-CLOCK-UTILS`, `TC-B06-TIME-SETTLEMENT` | Path A JVM 单测 |
| `AC-07` | 虚拟时钟倒退拦截、告警、非生产本地持久化及生产硬拒绝验证 | `TC-B07-BACKWARD-GUARD-PERSIST` | Path A JVM 单测 |
| `AC-08` | Web 控制台 JSON API 真实端口启动与 `0x6f` 内核同源验证 | `TC-B08-WEB-CONSOLE-API` | Path A 集成测试 |
| `AC-09` | Web 控制台自定义面板动态热重载与路径穿越防御验证 | `TC-B09-PANEL-HOT-RELOAD-SECURITY` | Path A 集成测试 |
| `AC-10` | Web 控制台生产态回环收敛、Schema 物理裁剪与 Token 鉴权验证 | `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A 集成测试 |
| `DC-10` | 跨平台虚拟时钟毫秒偏移量封装与工具类收敛契约 | `TC-B06-VIRTUAL-CLOCK-UTILS`, `TC-B06-TIME-SETTLEMENT`, `TC-B07-BACKWARD-GUARD-PERSIST` | Path A JVM 单测 |
| `DC-11` | 定时任务受影响边界与一站式跨周期结算联动契约 | `TC-B06-TIME-SETTLEMENT` | Path A JVM 单测 |
| `DC-12` | `GameServer` 内建 Web 控制台架构、API 契约与多重安全门禁 | `TC-B08-WEB-CONSOLE-API`, `TC-B09-PANEL-HOT-RELOAD-SECURITY`, `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A 集成测试 |
| `DR-05` | 虚拟时钟快进防误触物理踢线与非生产文件持久化防重启倒退 | `TC-B06-TIME-SETTLEMENT`, `TC-B07-BACKWARD-GUARD-PERSIST` | Path A JVM 单测 |
| `DR-06` | Web 控制台端口冲突保护、路径穿越防护与生产态物理裁剪 | `TC-B08-WEB-CONSOLE-API`, `TC-B09-PANEL-HOT-RELOAD-SECURITY`, `TC-B10-WEB-CONSOLE-PROD-AUTH` | Path A 集成测试 |
| `BR-12` | 非生产请求 `Trace` 录制与多维索引查询 | `TC-C11-TRACE-RECORDING` | Path A JVM 单测 |
| `BR-13` | 模块默认反射 `resetForTest()` 与特例覆写 | `TC-C12-MODULE-RESET` | Path A JVM 单测 |
| `BR-14` | 非生产玩家快照 `gm.snapshot.*` 与强制落盘冷重载 `gm.flushAndColdReload` | `TC-C13-SNAPSHOT-COLD-RELOAD` | Path A 集成测试 (真实写库冷重载) |
| `BR-15` | `cn.game.util.Rnd` 随机源全量收敛与可控随机 `gm.rng.*` | `TC-C14-CONTROLLED-RNG` | Path A JVM 单测 |
| `BR-16` | 生产受控 `OPS_REPAIR` 具名修数、`dryRun` Diff、审计日志与热重扫 | `TC-C15-OPS-REPAIR-AND-PROD-GATE` | Path A 集成测试 |
| `EX-09` | 非生产 Trace/重置/快照/随机的生产态硬阻断 | `TC-C11-TRACE-RECORDING`, `TC-C12-MODULE-RESET`, `TC-C13-SNAPSHOT-COLD-RELOAD`, `TC-C14-CONTROLLED-RNG`, `TC-C15-OPS-REPAIR-AND-PROD-GATE` | Path A JVM 单测 |
| `EX-10` | 模块重置与快照冷重载异常隔离与参数保护 | `TC-C12-MODULE-RESET`, `TC-C13-SNAPSHOT-COLD-RELOAD` | Path A JVM 单测 |
| `EX-11` | 可控随机参数边界与耗尽回退保护 | `TC-C14-CONTROLLED-RNG` | Path A JVM 单测 |
| `EX-12` | `OPS_REPAIR` 离线锁冲突、在线沙箱隔离与热更重扫幂等保护 | `TC-C15-OPS-REPAIR-AND-PROD-GATE` | Path A 集成测试 |
| `AC-11` | 非生产 Trace 录制、资源变动流水与请求期 ERROR 采集多维查询验证 | `TC-C11-TRACE-RECORDING` | Path A JVM 单测 |
| `AC-12` | 模块默认反射 resetForTest()、特例覆写与 gm.resetModule 验证 | `TC-C12-MODULE-RESET` | Path A JVM 单测 |
| `AC-13` | 非生产玩家快照 gm.snapshot.* 存取与强制落盘冷重载验证 | `TC-C13-SNAPSHOT-COLD-RELOAD` | Path A 集成测试 |
| `AC-14` | Rnd 随机源全量收敛、固定种子与预设序列消费验证 | `TC-C14-CONTROLLED-RNG` | Path A JVM 单测 |
| `AC-15` | 生产受控 OPS_REPAIR 具名修数、在线/离线互斥、dryRun Diff 与重扫验证 | `TC-C15-OPS-REPAIR-AND-PROD-GATE` | Path A 集成测试 |
| `DC-13` | 非生产请求 Trace 录制器与全链路钩子契约 | `TC-C11-TRACE-RECORDING` | Path A JVM 单测 |
| `DC-14` | BasePlayerModule.resetForTest() 反射重置与 gm.resetModule 契约 | `TC-C12-MODULE-RESET` | Path A JVM 单测 |
| `DC-15` | 非生产玩家快照与强制落盘冷重载契约 | `TC-C13-SNAPSHOT-COLD-RELOAD` | Path A 集成测试 |
| `DC-16` | cn.game.util.Rnd 随机源全量收敛与可控随机 gm.rng.* 契约 | `TC-C14-CONTROLLED-RNG` | Path A JVM 单测 |
| `DC-17` | 生产 OPS_REPAIR 具名修数、在线/离线并发保护、dryRun Diff 与重扫契约 | `TC-C15-OPS-REPAIR-AND-PROD-GATE` | Path A 集成测试 |
| `DC-18` | 项目上下文文档同步与 Web 控制台细节修复契约 | `TC-C15-OPS-REPAIR-AND-PROD-GATE` | 构建与规范检查 |
| `DR-07` | 环形缓冲容量有界防 OOM 与冷重载落盘失败提前中止保护 | `TC-C11-TRACE-RECORDING`, `TC-C13-SNAPSHOT-COLD-RELOAD` | Path A JVM 单测 |
| `DR-08` | 模块反射跳过框架字段与随机序列耗尽平滑回退保护 | `TC-C12-MODULE-RESET`, `TC-C14-CONTROLLED-RNG` | Path A JVM 单测 |
| `DR-09` | 具名修数离线分布式锁防并发与临时实例强制清理保证 | `TC-C15-OPS-REPAIR-AND-PROD-GATE` | Path A 集成测试 |
| `DR-10` | dryRun=true 零副作用沙箱克隆与持久化修数审计日志契约 | `TC-C15-OPS-REPAIR-AND-PROD-GATE` | Path A 集成测试 |
| `TW-04` | 模块重置与可控随机纯单元测试 | `TC-C12-MODULE-RESET`, `TC-C14-CONTROLLED-RNG` | Path A JVM 单测 |
| `TW-05` | Trace 录制与快照冷重载集成测试 | `TC-C11-TRACE-RECORDING`, `TC-C13-SNAPSHOT-COLD-RELOAD` | Path A 集成测试 |
| `TW-06` | OPS_REPAIR 具名修数与热更重扫集成测试 | `TC-C15-OPS-REPAIR-AND-PROD-GATE` | Path A 集成测试 |
| `BR-17` | `simulationclient` 补齐 `0x6f` 结构化自省与查询协议客户端 API | `TC-D16-CLIENT-0X6F-AND-RESULT` | Path A 客户端单测 |
| `BR-18` | 黑盒协议交互 + 白盒状态/流水/冷重载一体化测试 SDK | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 客户端单测 / 示范场景 |
| `BR-19` | AI 黑白盒组合测试规范更新与标准样板交付 | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 规范与示范场景编译 |
| `EX-13` | `0x6f` 客户端查询与 `GmClientResult` 反序列化容错 | `TC-D16-CLIENT-0X6F-AND-RESULT` | Path A 客户端单测 |
| `EX-14` | `sendAndTrace` 异常传播与 `Trace` 停止保障 | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 客户端单测 |
| `EX-15` | 冷重载哈希校验与测试退出环境自动复位保护 | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 客户端单测 |
| `AC-16` | `simulationclient` `0x6f` 查询 API 与 `GmClientResult` 扩展验证 | `TC-D16-CLIENT-0X6F-AND-RESULT` | Path A 客户端单测 |
| `AC-17` | `WhiteBoxTestKit` 与 `ClientBaseScenarioTest` 黑白盒一体化原语验证 | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 客户端单测 |
| `AC-18` | `client-test.md` 规范同步与标准样板编译测试通过 | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 规范与单测编译 |
| `DC-19` | `Client` `0x6f` 结构化查询 API 与 `GmClientResult` 扩展契约 | `TC-D16-CLIENT-0X6F-AND-RESULT` | Path A 客户端单测 |
| `DC-20` | `WhiteBoxTestKit` 与 `ClientBaseScenarioTest` 黑白盒一体化原语契约 | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 客户端单测 |
| `DC-21` | `client-test.md` 规范更新与标准示范场景/单测交付契约 | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 规范与单测编译 |
| `DR-11` | `sendAndTrace` 异常中断导致服务端录制未关闭风险 | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 客户端单测 |
| `DR-12` | 测试用例修改时钟或随机源后中途失败污染后续测试风险 | `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 客户端单测 |
| `TW-07` | `simulationclient` `0x6f` 查询 API 与 `WhiteBoxTestKit` 单元测试 | `TC-D16-CLIENT-0X6F-AND-RESULT`, `TC-D17-WHITEBOX-TESTKIT-SDK` | Path A 客户端单测 |
| `TW-08` | 标准示范场景 `ClientWhiteBoxTemplateTest` 与文档同步验证 | `TC-D17-WHITEBOX-TESTKIT-SDK` | 构建与规范检查 |

### 3.2 测试方法论维度检查（QA Skill §3）

| 覆盖维度 | 适用性 | 覆盖说明 / 不适用原因 |
|---|---|---|
| 初始化与开启 | 适用 | `TC-A02-META-SCHEMA` 校验启动 `@PostConstruct` 扫描、`-parameters` 提取、重复动作快速失败与 `RunMode` 裁剪；`TC-A03-CONFIG-QUERY` / `TC-A03-PROTO-CATALOG` 校验启动期资源与处理器索引加载。 |
| 主流程 | 适用 | `TC-A02-TOKENIZER-AND-RESULT`、`TC-A03-CONFIG-QUERY`、`TC-A03-PROTO-CATALOG`、`TC-A04-INSPECT-READONLY`、`TC-A05-WS-END-TO-END`、`TC-A05-CLIENT-GM-HELPER` 覆盖全部核心读/写/辅助主路径。 |
| 状态流转 | 部分适用 | 覆盖 `RunMode`（`PRODUCTION` vs `DEV`/`TEST`）权限开关、`gm.inspect` 前后只读不变量、以及 `0x77`/`legacyTextGm` 变更后持久态流转；本批次无活动/任务多段领奖状态机。 |
| 阶段/分组推进 | 不适用 | 不适用原因：本批次交付 GM 内核、只读查询、协议目录与自省协议底座，不存在任务/活动多阶段解锁推进逻辑。 |
| 追补/补偿 | 不适用 | 不适用原因：同步/玩家虚拟线程内即时执行的指令与查询协议，无异步补偿或延迟开启条件追补链路（`04_change_impact.json` `COMPENSATE=N_A`）。 |
| 显示与协议一致性 | 适用 | `TC-A03-CONFIG-QUERY` 校验三形态表结构化 JSON 输出、`TC-A03-PROTO-CATALOG` 校验协议/错误码 JSON Schema、`TC-A05-RUNTIME-IDENTITY` 校验 `debugInfo` 探针字节契约、`TC-A05-WS-END-TO-END` 校验 `6f000103` 关联元数据。 |
| 副作用与联动 | 适用 | `TC-A02-LEGACY-TEXT-GM`、`TC-A02-PROD-SECURITY` 校验真实修改经 `Processor#process` + `PlayerWriteGuard` 落库联动及冷重载字段；`TC-A04-INSPECT-READONLY` 反向断言 `gm.inspect` 零副作用与零 DB 写入。 |
| 边界与异常 | 适用 | `TC-A02-TOKENIZER-AND-RESULT`、`TC-A02-PROD-SECURITY`、`TC-A03-CONFIG-QUERY`、`TC-A04-INSPECT-READONLY` 全覆盖未闭合引号、生产越权、未知表、超分页与异常模块隔离。 |
| 幂等与重复 | 适用 | `TC-A04-INSPECT-READONLY` 连续多次调用验证快照一致；`TC-A03-*` 重复查询稳定；拒绝重试无脏态。 |
| 集合枚举全覆盖 | 适用 | `TC-A02-META-SCHEMA` 枚举全量 `@GmAction`；`TC-A03-CONFIG-QUERY` 覆盖 3 类配置形态；`TC-A03-PROTO-CATALOG` 全量导出 `ErrorMsgEnum`；`TC-A04-INSPECT-READONLY` 覆盖基类及全部 6 个覆写模块。 |
| 旧类型差分回归与表征 | 适用 | 依据 `04_change_impact.json`，对 `runtimeIdentity`、`legacyTextGm` 与 `gm0x77` 设立路径 A `CHARACTERIZATION` 用例，含 `bypassesPriorQuery=true` 与冷重载校验。 |
| `RESET` 维度 | 适用 | 新增虚拟时钟偏移归零 `time.reset`（受 `allowBackward` 门禁保护），由 `TC-B06-TIME-SETTLEMENT` 与 `TC-B07-BACKWARD-GUARD-PERSIST` 覆盖；业务模块级 `resetForTest` 与快照回滚仍归入批次 C。 |

### 3.3 `04_change_impact.json` 变体、入口、切面与不变量映射

- **`entryPoints` 全覆盖**：8 个入口均已映射到对应 `TC-*`（`TestGmSchemaRequest_6f000100`、`TestGmExecRequest_6f000102`、`TestConfigQueryRequest_6f000104`、`TestProtoCatalogRequest_6f000106`、`TestInspectPlayerRequest_6f000108`、`TestGmCmdRequest_6f000001`、`GmPlayerRequest_77000021`、`GmPlayerTDLevelRequest_77000054`）。
- **`behaviorVariants` 全覆盖**：`runtimeIdentity`、`legacyTextGm`、`gm0x77`（`IDENTICAL_TO_LEGACY`）及 `structuredGmExec`、`legacyTest1280PoolAndMiscSsss`、`whiteBoxTestKitSdk`（批次 D 客户端黑白盒 SDK，`INTENTIONAL_DIFF`，覆盖于 TC-D16/TC-D17）。
- **`lifecycleFacets`**：`INIT`, `QUERY`, `VALIDATE`, `MUTATE`, `PERSIST`, `SERIALIZE`。
- **`invariants`**：`INV-PROD-GATE`、`INV-INSPECT-READONLY`、`INV-RUNTIME-IDENTITY`。

---

## 四、 Case -> 自动化载体映射表

| Case ID | 优先级 | 测试类型 | Path A 自动化载体 (`File#method`) |
|---|---|---|---|
| `TC-A01-PROTO-COMPILE-HYGIENE` | `P0` | `FUNCTIONAL`, `COMPATIBILITY` | `game/src/test/java/cn/game/games/net/game/handler/TestHandler0x6fAndLegacyIdentityTest.java#verifyLegacyPoolAndMiscSsssRemoved` |
| `TC-A02-META-SCHEMA` | `P0` | `FUNCTIONAL`, `SECURITY` | `game/src/test/java/cn/game/games/net/game/gm/GmSchemaCompletenessTest.java#schemaCompletenessCoversAllRegisteredActions` |
| `TC-A02-TOKENIZER-AND-RESULT` | `P0` | `FUNCTIONAL`, `NEGATIVE`, `BOUNDARY`, `CONCURRENCY` | `game/src/test/java/cn/game/games/net/game/gm/GmCommandTokenizerAndDispatcherTest.java#verifyTokenizerBindingAndQueueErrorIsolation` |
| `TC-A02-PROD-SECURITY` | `P0` | `SECURITY`, `NEGATIVE`, `CHARACTERIZATION`, `COMPATIBILITY` | `game/src/test/java/cn/game/games/net/game/gm/GmSecurityPolicyAnd0x77Test.java#verifyRunModeSecurityAnd0x77Characterization` |
| `TC-A02-LEGACY-TEXT-GM` | `P0` | `CHARACTERIZATION`, `COMPATIBILITY`, `STATE_TRANSITION` | `game/src/test/java/cn/game/games/net/game/gm/GmLegacyTextDispatchTest.java#verifyLegacyTextGmDispatchAndColdReload` |
| `TC-A03-CONFIG-QUERY` | `P0` | `FUNCTIONAL`, `BOUNDARY`, `NEGATIVE` | `game/src/test/java/cn/game/games/net/game/gm/ConfigQueryServiceTest.java#verifyThreeTableKindsPaginationAndErrorProtection` |
| `TC-A03-PROTO-CATALOG` | `P0` | `FUNCTIONAL`, `BOUNDARY` | `game/src/test/java/cn/game/games/net/game/gm/ProtoCatalogServiceTest.java#verifyProtocolPairingSchemasAndErrorDictionary` |
| `TC-A04-INSPECT-READONLY` | `P0` | `FUNCTIONAL`, `NEGATIVE`, `IDEMPOTENCY`, `CONCURRENCY` | `game/src/test/java/cn/game/games/net/game/gm/PlayerInspectServiceTest.java#verifyInspectStateReadOnlyAndStandaloneModules` |
| `TC-A05-RUNTIME-IDENTITY` | `P0` | `CHARACTERIZATION`, `COMPATIBILITY` | `game/src/test/java/cn/game/games/net/game/handler/TestHandler0x6fAndLegacyIdentityTest.java#verifyRuntimeIdentityProbeCharacterization` |
| `TC-A05-WS-END-TO-END` | `P0` | `INTEGRATION`, `FUNCTIONAL`, `NEGATIVE` | `game/src/test/java/cn/game/games/net/game/handler/TestHandler0x6fAndLegacyIdentityTest.java#verifyStructured0x6fEndToEndFlow` |
| `TC-A05-CLIENT-GM-HELPER` | `P1` | `INTEGRATION`, `FUNCTIONAL` | `simulationclient/src/test/java/cn/game/simulation/client/ClientGmHelperTest.java#verifyClientGmHelperRoundTrip` |
| `TC-B06-VIRTUAL-CLOCK-UTILS` | `P0` | `UNIT`, `FUNCTIONAL` | `util/src/test/java/cn/game/util/DateUtilVirtualClockTest.java#testVirtualClockConvergence` |
| `TC-B06-TIME-SETTLEMENT` | `P0` | `INTEGRATION`, `FUNCTIONAL` | `game/src/test/java/cn/game/games/net/game/gm/VirtualClockServiceTest.java#testOneStopCrossBoundarySettlement` |
| `TC-B07-BACKWARD-GUARD-PERSIST` | `P0` | `UNIT`, `NEGATIVE`, `PERSISTENCE` | `game/src/test/java/cn/game/games/net/game/gm/VirtualClockServiceTest.java#testBackwardGuardAndStatePersistence` |
| `TC-B08-WEB-CONSOLE-API` | `P0` | `INTEGRATION`, `FUNCTIONAL` | `game/src/test/java/cn/game/games/net/game/gm/GmWebConsoleServerTest.java#testWebConsoleApiBootstrapAndExecute` |
| `TC-B09-PANEL-HOT-RELOAD-SECURITY` | `P0` | `INTEGRATION`, `SECURITY`, `NEGATIVE` | `game/src/test/java/cn/game/games/net/game/gm/GmWebConsoleServerTest.java#testPanelHotReloadAndPathTraversalSecurity` |
| `TC-B10-WEB-CONSOLE-PROD-AUTH` | `P0` | `SECURITY`, `NEGATIVE`, `INTEGRATION` | `game/src/test/java/cn/game/games/net/game/gm/GmWebConsoleServerTest.java#testProductionModeSecurityAndTokenAuth` |
| `TC-C11-TRACE-RECORDING` | `P0` | `FUNCTIONAL`, `INTEGRATION` | `game/src/test/java/cn/game/games/net/game/gm/RequestTraceServiceTest.java#testRequestTraceRecordingAndQuery` |
| `TC-C12-MODULE-RESET` | `P0` | `FUNCTIONAL`, `UNIT` | `game/src/test/java/cn/game/games/net/game/module/PlayerModuleResetTest.java#testModuleResetDefaultAndSpecialized` |
| `TC-C13-SNAPSHOT-COLD-RELOAD` | `P0` | `CHARACTERIZATION`, `FUNCTIONAL`, `INTEGRATION` | `game/src/test/java/cn/game/games/net/game/gm/PlayerSnapshotServiceTest.java#testSnapshotLifecycleAndFlushColdReload` |
| `TC-C14-CONTROLLED-RNG` | `P0` | `FUNCTIONAL`, `UNIT` | `util/src/test/java/cn/game/util/RndControlledRandomTest.java#testControlledRngConvergenceAndSequences` |
| `TC-C15-OPS-REPAIR-AND-PROD-GATE` | `P0` | `FUNCTIONAL`, `SECURITY`, `INTEGRATION` | `game/src/test/java/cn/game/games/net/game/gm/OpsRepairServiceTest.java#testOpsRepairExecutionDryRunDiffAndRescan` |
| `TC-D16-CLIENT-0X6F-AND-RESULT` | `P0` | `FUNCTIONAL`, `COMPATIBILITY` | `simulationclient/src/test/java/cn/game/simulation/client/WhiteBoxTestKitTest.java#testClient0x6fAndGmResultExtensions` |
| `TC-D17-WHITEBOX-TESTKIT-SDK` | `P0` | `CHARACTERIZATION`, `FUNCTIONAL` | `simulationclient/src/test/java/cn/game/simulation/client/WhiteBoxTestKitTest.java#testWhiteBoxTestKitCoreLifecycle` |
---

## 五、 测试用例详细定义（`TC-*`）

### TC-A01-PROTO-COMPILE-HYGIENE 协议生成卫生、1280线程池与MiscGm硬编码清理校验
<!-- meta: { "id": "TC-A01-PROTO-COMPILE-HYGIENE", "title": "协议生成卫生、1280线程池与MiscGm硬编码清理校验", "covers": ["BR-02", "BR-06", "AC-01", "DC-04", "DC-08", "DR-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/handler/TestHandler0x6fAndLegacyIdentityTest.java#verifyLegacyPoolAndMiscSsssRemoved" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, COMPATIBILITY]`；`variantKeys=[legacyTest1280PoolAndMiscSsss]`；`facetIds=[INIT]`；`entryPointIds=[]`；`bypassesPriorQuery=false`
- **Setup**:
  - 已完成 `protocol.bat` 对 `protocol/src/main/proto/TestMsg.proto` 的代码生成，且根 `pom.xml` 配置 `<parameters>true</parameters>`
  - 加载重构后的 `TestHandler` 与 `MiscGm` 类元数据及反射成员
- **When**:
  - 执行 `mvn -B -DskipTests compile` 与 `mvn -B -DskipTests test-compile` 验证全模块编译
  - 在 JVM Path A 测试中反射检查 `TestHandler` 字段与方法、检查 `PbProtocol` 注册映射、并尝试通过 `GmDispatcher` 调用已清理的历史 `ssss` 指令
- **Then**:
  - protocol: `PbProtocol.idNameMap` 包含 `0x6f000100`~`0x6f000109` 全部 10 条消息且满足 `Request + 1 = Response`（`EQ`），既有 `6f000001`/`6f000042`/`6f000028` 保留
  - serverState: `TestHandler` 不存在 `Executors.newFixedThreadPool(1280)` 闲置 `executorService` 字段/线程池（`EMPTY`），`MiscGm` 不包含 `ssss` 硬编码本地文件阻塞逻辑
  - sideEffects: `GmDispatcher` 调度已移除 `ssss` 返回 `GmResult(ok=false, gm_cmd_not_exist)` 且不写文件
  - persistenceColdReload: `N_A`（本用例校验编译参数、协议生成产物完整性及历史死代码清理，无持久化实体写入）
- **Cleanup**:
  - 无持久状态或临时文件残留；确保静态 `TestHandler` 无新增未关闭线程

### TC-A02-META-SCHEMA GM Schema 注解自描述完备性、-parameters 与冲突快速失败元测试
<!-- meta: { "id": "TC-A02-META-SCHEMA", "title": "GM Schema 注解自描述完备性、-parameters 与冲突快速失败元测试", "covers": ["BR-02", "AC-02", "DC-01", "DC-02", "TW-01"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/GmSchemaCompletenessTest.java#schemaCompletenessCoversAllRegisteredActions" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, SECURITY]`；`entryPointIds=[QUERY:TestGmSchemaRequest_6f000100]`；`variantKeys=[structuredGmExec]`；`facetIds=[INIT, QUERY, VALIDATE, SERIALIZE]`；`invariantIds=[INV-PROD-GATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 扫描 `cn.game.games.net.game.gm` 下全部 GM 处理器实现（`BattleGm`、`HeroGm`、`ItemGm`、`MiscGm`、`PlayerGm`、`QuestGm`、`RankGm` 及内置 `config.*`/`proto.*`/`gm.*`）
  - 准备 `RunMode.DEV` 与 `RunMode.PRODUCTION` 上下文及重复动作名/别名冲突夹具类
- **When**:
  - 在 `RunMode.DEV` 下初始化 `GmDispatcher` 并调用 `QUERY:TestGmSchemaRequest_6f000100` 获取全量 `GmSchemaCatalog`
  - 切换 `RunMode.PRODUCTION` 获取裁剪后目录，并以冲突夹具初始化 `GmDispatcher`
- **Then**:
  - protocol: `TestGmSchemaResponse_6f000101` 返回 `schema_version="1.0"` 与可解析 `schema_json`，支持 `group_filter` 精确过滤
  - serverState: 全部注册 `@GmAction` 的 `action`/`group`/`description`/`tier` 非空，所有参数通过 `-parameters` 解析无 `arg\d+` 占位名，枚举自动展开 `options`；`PRODUCTION` 裁剪所有 `DEV_TEST_ONLY`（数量=0）；重名冲突抛 `IllegalStateException`
  - sideEffects: Schema 扫描与 `TestGmSchemaRequest_6f000100` 零状态副作用与零队列写入
  - persistenceColdReload: `N_A`（GM Schema 元测试仅检查编译期 `-parameters` 反射元数据、注册表与内存裁剪，无持久化实体）
- **Cleanup**:
  - 恢复测试进程 `ServerContext` 默认 `RunMode`，释放夹具 `GmDispatcher` 实例

### TC-A02-TOKENIZER-AND-RESULT 双模分词解析、参数绑定、结构化 GmResult 与玩家队列异常隔离
<!-- meta: { "id": "TC-A02-TOKENIZER-AND-RESULT", "title": "双模分词解析、参数绑定、结构化 GmResult 与玩家队列异常隔离", "covers": ["BR-02", "EX-02", "AC-02", "DC-02", "DC-03", "DC-04", "DR-04", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/GmCommandTokenizerAndDispatcherTest.java#verifyTokenizerBindingAndQueueErrorIsolation" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, NEGATIVE, BOUNDARY, CONCURRENCY]`；`entryPointIds=[MUTATE:TestGmExecRequest_6f000102]`；`variantKeys=[structuredGmExec]`；`facetIds=[VALIDATE, MUTATE, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 构造 `RunMode.DEV` 下绑定受控 `Processor` 的 `GmDispatcher`（支持玩家虚拟线程投递、离线缺失模拟、异常/超时夹具）
  - 准备单/双引号及转义测试文本、未闭合引号、未知动作、缺参/错类型 `params_json`、离线玩家 ID、以及虚拟线程内抛异常/超时测试动作
- **When**:
  - 调用 `GmCommandTokenizer#tokenize` 与正式入口 `MUTATE:TestGmExecRequest_6f000102` 执行上述正反例
- **Then**:
  - protocol: 合法引号命令拆分为正确 token 列表；`TestGmExecResponse_6f000103` `GmResult` JSON 含 `schemaVersion="1.0"`、`ok`、`code`/`errorCode`、`message`、`data`、`warnings`、`elapsedMs>=0`（`System.nanoTime()`）、`traceId`、`dryRun=false`、`diff=null`；未闭合引号/缺参/类型错返回 `gm_cmd_param`，未知动作返回 `gm_cmd_not_exist`，离线玩家返回 `player_not_online`
  - serverState: 玩家级动作在目标 `Processor#process(playerId, ...)` 虚拟线程与 `PlayerWriteGuard` 内执行；异常/超时夹具被隔离为 `GmResult(ok=false)`，队列后续请求继续正常处理
  - sideEffects: 异常/超时路径记录包含 `Throwable` 与 `playerId` 的 `warn`/`error` 日志，不向事件循环抛出未捕获异常
  - persistenceColdReload: `N_A`（本用例验证分词器、参数绑定、结构化错误隔离与队列调度异常处理，具体持久化落库冷重载由 `TC-A02-LEGACY-TEXT-GM` 与 `TC-A02-PROD-SECURITY` 覆盖）
- **Cleanup**:
  - 关闭测试夹具执行器并重置模拟在线表

### TC-A02-PROD-SECURITY RunMode 安全基线、生产硬拒绝与 0x77 协议表征回归
<!-- meta: { "id": "TC-A02-PROD-SECURITY", "title": "RunMode 安全基线、生产硬拒绝与 0x77 协议表征回归", "covers": ["BR-01", "EX-01", "AC-02", "DC-01", "DC-04"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/GmSecurityPolicyAnd0x77Test.java#verifyRunModeSecurityAnd0x77Characterization" } -->
- **覆盖契约标签**：`testTypes=[SECURITY, NEGATIVE, CHARACTERIZATION, COMPATIBILITY]`；`entryPointIds=[QUERY:GmPlayerRequest_77000021, MUTATE:GmPlayerTDLevelRequest_77000054]`；`variantKeys=[gm0x77]`；`facetIds=[INIT, VALIDATE, MUTATE, PERSIST]`；`invariantIds=[INV-PROD-GATE]`；`bypassesPriorQuery=true`
- **Setup**:
  - 准备两个独立在线测试玩家及支持保存与按 `playerId` 冷重载 `selectById` 的存储替身：玩家 A（`isGm=false`）与玩家 B（`isGm=true`），初始 `tdLv=1`，且预先不调用 `QUERY:GmPlayerRequest_77000021`（`bypassesPriorQuery=true`）
  - 准备 `TestHandler`、`GmHandler`（`0x77`）与 `GmSecurityPolicy`，覆盖 `RunMode.PRODUCTION` 与 `RunMode.TEST`
- **When**:
  - 在 `RunMode.PRODUCTION` 下检查 `TestHandler` 注册表、直调 `0x6f` / `DEV_TEST_ONLY`；用玩家 A（`isGm=false`）与玩家 B（`isGm=true`）分别发起 `QUERY:GmPlayerRequest_77000021` 与绕过查询直调 `MUTATE:GmPlayerTDLevelRequest_77000054`（目标 `5`）
  - 切换 `RunMode.TEST` 验证非 GM 玩家 A 可正常调用 `0x6f` 与 `DEV_TEST_ONLY`
- **Then**:
  - protocol: `PRODUCTION` 下 `TestHandler` 不注册 `6f000001`/`6f000100..108`，触达 `DEV_TEST_ONLY` 或 `0x6f` 返回 `production_gm_not_allow`；非 GM 玩家 A 调 `0x77` 返回 `gm_not`；GM 玩家 B 调用 `0x77` 成功且回包与历史兼容；`TEST` 模式玩家 A 放行
  - serverState: 玩家 A `tdLv` 维持 `1` 不变；玩家 B 内存 `tdLv` 变为 `5`；`GmSecurityPolicy.isRequireAuth()` 非生产默认 `false`
  - sideEffects: `PRODUCTION` 拒绝不产生写事件；`0x77` 与 `GmDispatcher` 复用统一队列与安全策略
  - persistenceColdReload: 保存并丢弃内存对象后通过 `selectById` 重新冷加载，玩家 B 持久化 `tdLv == 5`、玩家 A 持久化 `tdLv == 1`
- **Cleanup**:
  - 恢复 `ServerContext` `RunMode` 为默认测试态并清理存储替身

### TC-A02-LEGACY-TEXT-GM 传统文本 GM 命令分发表征回归与冷重载验证
<!-- meta: { "id": "TC-A02-LEGACY-TEXT-GM", "title": "传统文本 GM 命令分发表征回归与冷重载验证", "covers": ["BR-02", "AC-02", "DC-03", "DC-04"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/GmLegacyTextDispatchTest.java#verifyLegacyTextGmDispatchAndColdReload" } -->
- **覆盖契约标签**：`testTypes=[CHARACTERIZATION, COMPATIBILITY, STATE_TRANSITION]`；`entryPointIds=[MUTATE:TestGmCmdRequest_6f000001]`；`variantKeys=[legacyTextGm]`；`facetIds=[INIT, VALIDATE, MUTATE, PERSIST]`；`bypassesPriorQuery=true`
- **Setup**:
  - 处于 `RunMode.TEST`，准备在线测试玩家（道具 `100001` 为 `0`、`tdLv=1`）及支持 `selectById` 冷重载的存储替身
  - 不先调用查询协议（`bypassesPriorQuery=true`），准备通过 `MUTATE:TestGmCmdRequest_6f000001` 下发 `item 100001 100` 与 `tdlv 3`
- **When**:
  - 经 `TestHandler#gmCmd`（`MUTATE:TestGmCmdRequest_6f000001`）发送 `item 100001 100` 与 `tdlv 3`，等待队列完成保存后丢弃内存对象并用 `selectById` 冷加载
- **Then**:
  - protocol: `TestGmCmdResponse_6f000002` `debugInfo` 为合法 `GmResult` JSON（`ok=true`, `schemaVersion="1.0"`）
  - serverState: 内存态道具 `100001` 增加 `100`、`tdLv == 3`，与旧 `GmRegistry` 命令语义完全一致
  - sideEffects: 经 `GmRegistry` 兼容委托及 `GmDispatcher` 分发后沿用原 `PlayerHelper` 变更与队列串行约束
  - persistenceColdReload: 冷加载 `selectById(playerId)` 持久化记录，确认持久化道具 `100001 == 100` 且 `tdLv == 3`
- **Cleanup**:
  - 清除测试玩家与存储替身数据

### TC-A03-CONFIG-QUERY 统一配置表查询三形态自适应、分页上限与过滤契约验证
<!-- meta: { "id": "TC-A03-CONFIG-QUERY", "title": "统一配置表查询三形态自适应、分页上限与过滤契约验证", "covers": ["BR-03", "EX-03", "AC-03", "DC-05", "DR-02", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/ConfigQueryServiceTest.java#verifyThreeTableKindsPaginationAndErrorProtection" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, BOUNDARY, NEGATIVE]`；`entryPointIds=[QUERY:TestConfigQueryRequest_6f000104]`；`variantKeys=[structuredGmExec]`；`facetIds=[QUERY, VALIDATE, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 初始化 `WatchServiceManager#getResources()` 并准备 3 种形态配置代表：`ShopItemManager`（`MAP_BY_ID`）、`RandomGroupManager`（`GROUPED_LIST`）与 `GlobalConst`（`GLOBAL_CONST`）
- **When**:
  - 经 `QUERY:TestConfigQueryRequest_6f000104` 调用 `tables`、`list`（含合法过滤与分页 `page=1, page_size=50`）、`get`（按 ID/分组键/常量 key）以及边界异常输入（`page_size=201`、`page_size=0`、未知过滤字段、未知表、缺失 ID、非法 `op`）
- **Then**:
  - protocol: `tables` 列出全表与形态；`list` 对 `int[]`/`int[][]` 序列化为 JSON 数组、`GlobalConst` 序列化 `key`/`type`/`value`；`page_size > 200` / 非法过滤字段 / 非法 `op` 返回错误；未知表 / 缺失 ID 返回 `config_data_not_found`
  - serverState: `WatchServiceManager#getResources()` 返回不可变视图（`put` 抛 `UnsupportedOperationException`）；配置内存单例保持零改动
  - sideEffects: 无配置热重载或内存尖峰
  - persistenceColdReload: `N_A`（`config.*` 仅只读查询静态 XML 内存配置单例，不涉及数据库持久化）
- **Cleanup**:
  - 恢复测试注入的受控配置资源（如有）

### TC-A03-PROTO-CATALOG 协议目录生成、Request+1=Response 配对、递归深度保护与错误码字典验证
<!-- meta: { "id": "TC-A03-PROTO-CATALOG", "title": "协议目录生成、Request+1=Response 配对、递归深度保护与错误码字典验证", "covers": ["BR-04", "EX-03", "AC-03", "DC-06", "DR-02", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/ProtoCatalogServiceTest.java#verifyProtocolPairingSchemasAndErrorDictionary" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, BOUNDARY]`；`entryPointIds=[QUERY:TestProtoCatalogRequest_6f000106]`；`variantKeys=[structuredGmExec]`；`facetIds=[INIT, QUERY, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 装配包含真实 `PbProtocol`、`DispatcherImpl#getModuleHandlers()`、`BaseHandler#getRegisteredCmds()`、`ErrorMsgEnum.values()` 的 `ProtoCatalogService`
  - 准备 `Request+1=Response` 正例、无 Response 边界、嵌套超 `8` 层 Descriptor 与无源码路径降级场景
- **When**:
  - 分别以 `module_filter=0, include_schemas=true`、`module_filter=0x6f, include_schemas=false` 及无源码环境调用 `QUERY:TestProtoCatalogRequest_6f000106`
- **Then**:
  - protocol: 返回 `schema_version="1.0"`；正确匹配 `Request + 1 = Response`（名称含 `Response` 才配对，否则 `null`）；`include_schemas=false` 省略 schema；`errorCodes` 条目数 `== ErrorMsgEnum.values().length`
  - serverState: 递归深度在 `8` 处截断防栈溢出；无源码注释平稳降级为 `""`；`getModuleHandlers()`/`getRegisteredCmds()` 为不可变集合
  - sideEffects: 不修改 `PbProtocol` 或 Handler 注册表
  - persistenceColdReload: `N_A`（`proto.catalog` 仅读取内存协议注册表、Descriptor 与枚举，不涉及持久化存储）
- **Cleanup**:
  - 恢复可选源码注释路径属性

### TC-A04-INSPECT-READONLY gm.inspect 只读白盒状态观测、分表覆写、并发安全与零副作用验证
<!-- meta: { "id": "TC-A04-INSPECT-READONLY", "title": "gm.inspect 只读白盒状态观测、分表覆写、并发安全与零副作用验证", "covers": ["BR-05", "EX-04", "AC-04", "DC-07", "DR-03", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/PlayerInspectServiceTest.java#verifyInspectStateReadOnlyAndStandaloneModules" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, NEGATIVE, IDEMPOTENCY, CONCURRENCY]`；`entryPointIds=[QUERY:TestInspectPlayerRequest_6f000108]`；`variantKeys=[structuredGmExec]`；`facetIds=[QUERY, VALIDATE, MUTATE, SERIALIZE]`；`invariantIds=[INV-INSPECT-READONLY]`；`bypassesPriorQuery=false`
- **Setup**:
  - 构造挂载 `BasePlayerModule` 默认模块与全部 6 个覆写模块（`MailModule`、`FriendModule`、`BattleModule`、`InviteModule`、`AbstractItemNoStackModule`、`AttrModule`）及 1 个抛异常故障模块的测试 `Player`，并在业务 getter 与存储 DAO 写方法上植入调用计数探针
- **When**:
  - 从外部线程连续 3 次经 `QUERY:TestInspectPlayerRequest_6f000108` 调用 `gm.inspect`（覆盖全模块、指定 `modules`、未知模块、`scope="global"` 与异常模块）
- **Then**:
  - protocol: 6 个覆写模块完整返回分表/@JsonIgnore 摘要；`scope="global"` 返回明确未支持错误码与提示；异常模块返回 `{"_inspectError": "..."}` 且不中断其他模块返回
  - serverState: 在目标玩家虚拟线程执行；所有业务 getter 调用计数 `== 0`；3 次返回快照完全一致，玩家字段与脏标记零变更
  - sideEffects: DAO 写操作计数 `== 0`；单模块异常记录 `warn` 日志并附带 `Throwable`
  - persistenceColdReload: 连续 `gm.inspect` 后通过 `selectById` / 存储快照比对，确认底层持久化记录零变更（`UNCHANGED`）
- **Cleanup**:
  - 移除故障模块夹具并清理测试 `Player` 与计数器

### TC-A05-RUNTIME-IDENTITY TestGmCmdRequest_6f000001 runtimeIdentity 探针表征回归
<!-- meta: { "id": "TC-A05-RUNTIME-IDENTITY", "title": "TestGmCmdRequest_6f000001 runtimeIdentity 探针表征回归", "covers": ["BR-06", "AC-05", "DC-08", "DR-01", "TW-03"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/handler/TestHandler0x6fAndLegacyIdentityTest.java#verifyRuntimeIdentityProbeCharacterization" } -->
- **覆盖契约标签**：`testTypes=[CHARACTERIZATION, COMPATIBILITY]`；`entryPointIds=[MUTATE:TestGmCmdRequest_6f000001]`；`variantKeys=[runtimeIdentity]`；`facetIds=[QUERY, VALIDATE, PERSIST, SERIALIZE]`；`invariantIds=[INV-RUNTIME-IDENTITY]`；`bypassesPriorQuery=false`
- **Setup**:
  - 在 `RunMode.TEST` 且启用节点身份校验上下文中注入 `TestHandler`，准备在线玩家及可冷读 `selectById` 的持久化存储基准
- **When**:
  - 经 `TestHandler#gmCmd`（`MUTATE:TestGmCmdRequest_6f000001`）发送 `cmd="runtimeIdentity nonce-20261114-xyz"` 探针请求
- **Then**:
  - protocol: `TestGmCmdResponse_6f000002` `debugInfo` 严格保持原节点身份 JSON 契约不变（不包装 `GmResult` 外壳）
  - serverState: 玩家等级、道具、区服内存状态完全不变
  - sideEffects: 不触发 GM 修改与数据库写入
  - persistenceColdReload: 冷读 `selectById(playerId)` 校验持久化数据与探针执行前一致（`UNCHANGED`）
- **Cleanup**:
  - 清理测试玩家会话与身份配置

### TC-A05-WS-END-TO-END 0x6f 结构化协议全链路闭环与 Trace 关联元数据验证
<!-- meta: { "id": "TC-A05-WS-END-TO-END", "title": "0x6f 结构化协议全链路闭环与 Trace 关联元数据验证", "covers": ["BR-06", "BR-07", "EX-02", "AC-05", "DC-08", "DC-09", "TW-03"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/handler/TestHandler0x6fAndLegacyIdentityTest.java#verifyStructured0x6fEndToEndFlow" } -->
- **覆盖契约标签**：`testTypes=[INTEGRATION, FUNCTIONAL, NEGATIVE]`；`entryPointIds=[QUERY:TestGmSchemaRequest_6f000100, MUTATE:TestGmExecRequest_6f000102, QUERY:TestConfigQueryRequest_6f000104, QUERY:TestProtoCatalogRequest_6f000106, QUERY:TestInspectPlayerRequest_6f000108]`；`variantKeys=[structuredGmExec]`；`facetIds=[INIT, QUERY, VALIDATE, MUTATE, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 在 `RunMode.TEST` 装配完整 `TestHandler`、`GmDispatcher`、`ConfigQueryService`、`ProtoCatalogService`、`PlayerInspectService` 与在线玩家会话（含可控请求 `seq`）
- **When**:
  - 依次触发 `6f000100`、`6f000104`、`6f000106`、`6f000102`（带自定义 `trace_id` 与空 `trace_id`）及 `6f000108` 验证闭环
- **Then**:
  - protocol: 5 对响应均正确编解码；`TestGmExecResponse_6f000103` 包含准确 `player_id`、`msg_id=0x6f000102`、`msg_name="TestGmExecRequest_6f000102"`、`seq`、`timestamp_ms > 0`（来自 `DateUtil.currentTimeMillis()`）与 `trace_id`（透传或自动生成非空短 UUID）
  - serverState: `6f000108` 观测态与 `6f000102` 合法操作结果吻合
  - sideEffects: 无外部临时文件或非预期异常日志
  - persistenceColdReload: `N_A`（本用例重点验证 5 对 `0x6f` 协议编解码与 Trace 元数据闭环，持久化冷重载已在 `TC-A02-LEGACY-TEXT-GM`/`TC-A02-PROD-SECURITY`/`TC-A04-INSPECT-READONLY` 覆盖）
- **Cleanup**:
  - 销毁测试会话与测试玩家

### TC-A05-CLIENT-GM-HELPER simulationclient 最小通用辅助 Client#gm 协议封装验证
<!-- meta: { "id": "TC-A05-CLIENT-GM-HELPER", "title": "simulationclient 最小通用辅助 Client#gm 协议封装验证", "covers": ["BR-07", "AC-05", "DC-09", "TW-03"], "priority": "P1", "carrier": "simulationclient/src/test/java/cn/game/simulation/client/ClientGmHelperTest.java#verifyClientGmHelperRoundTrip" } -->
- **覆盖契约标签**：`testTypes=[INTEGRATION, FUNCTIONAL]`；`entryPointIds=[MUTATE:TestGmExecRequest_6f000102]`；`variantKeys=[structuredGmExec]`；`facetIds=[QUERY, VALIDATE, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备 `Client`（及 `ServerTestContext`/`ClientBaseScenarioTest`）测试实例并注入环回协议通道路由至 `TestHandler`
- **When**:
  - 调用 `client.gm("config.get", "{\"table\":\"ShopItem\",\"id\":1}")`、`client.gm("gm.schema")`、`client.gm("gm.inspect", ...)` 与失败响应解析
- **Then**:
  - protocol: 组装合法 `TestGmExecRequest_6f000102`，反序列化 `GmClientResult` 字段（`ok`、`code`、`message`、`data`、`traceId`、`elapsedMs`）与服务端 `result_json` 一致
  - serverState: `Client#playerAllInfo` 不被 `gm()` 覆写
  - sideEffects: 不触发额外隐式登录或全量同步请求
  - persistenceColdReload: `N_A`（`Client#gm` 为客户端侧最小通信辅助封装，不持有服务端持久化存储）
- **Cleanup**:
  - 关闭测试客户端通道并重置桩响应

---

### TC-B06-VIRTUAL-CLOCK-UTILS 跨平台虚拟时钟与时间工具类全面收敛验证
<!-- meta: { "id": "TC-B06-VIRTUAL-CLOCK-UTILS", "title": "跨平台虚拟时钟与时间工具类全面收敛验证", "covers": ["BR-08", "AC-06", "DC-10", "TW-02"], "priority": "P0", "carrier": "util/src/test/java/cn/game/util/DateUtilVirtualClockTest.java#testVirtualClockConvergence" } -->
- **覆盖契约标签**：`testTypes=[UNIT, FUNCTIONAL]`；`entryPointIds=[QUERY:player.time.status, MUTATE:player.time.offset]`；`variantKeys=[virtualClockGm]`；`facetIds=[QUERY, MUTATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 重置 `DateUtil.resetTimeOffset()` 确保初始偏移量为 `0L`；记录测试起始物理时钟时间戳
- **When**:
  - 调用 `DateUtil.setTimeOffsetMillis(3600000L)` 设置 `+1h` 偏移，依次调用 `DateUtil` 全部 16 个当前时间方法（`currentTimeMillis`、`currentTimeSeconds`、`nowDateTime`、`nowDate`、`nowTime`、`nowDateObj`、`getStringDate`、`nextDayStartTime`、`nextDayStartTimeSecond`、`getDayTimeBySet`、`getDayCustom`、`getDay`、`addWeekBeginTimer`、`nowDateStr`、`nowTimeStr`、`getDayHourTimestamp`）、`WeekSequenceUtils`（`getCurrentWeekIndex`、`isSameWeekWithNow`、`isCrossWeekWithNow`、`diffWeeksWithNow`）与 `MonthSequenceUtils`（`getCurrentMonthIndex`、`isSameMonthWithNow`、`isCrossMonthWithNow`、`diffMonthsWithNow`）
- **Then**:
  - protocol: `N_A`（JVM 内部基础工具类方法，无网络协议交互）
  - serverState: `DateUtil.currentTimeMillis()` 严格等于物理时间 + 3600000L；`nowDateTime()`、`nowDate()`、`nowTime()` 同步前进 1 小时；`WeekSequenceUtils` 与 `MonthSequenceUtils` 计算结果完全依据虚拟时间更新
  - sideEffects: 纯内存原子偏移量计算，零磁盘 I/O 读写
  - persistenceColdReload: `N_A`（纯工具类无实体存储）
- **Cleanup**:
  - 在 `@AfterEach` 中调用 `DateUtil.resetTimeOffset()` 恢复为 `0L`，确保测试间完全隔离

### TC-B06-TIME-SETTLEMENT 虚拟时钟跨天/周/月一站式结算与事件广播验证
<!-- meta: { "id": "TC-B06-TIME-SETTLEMENT", "title": "虚拟时钟跨天/周/月一站式结算与事件广播验证", "covers": ["BR-08", "BR-09", "AC-06", "DC-10", "DC-11", "DR-05", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/VirtualClockServiceTest.java#testOneStopCrossBoundarySettlement" } -->
- **覆盖契约标签**：`testTypes=[INTEGRATION, FUNCTIONAL]`；`entryPointIds=[MUTATE:player.time.offset, MUTATE:player.time.set, RESET:player.time.reset, MUTATE:player.time]`；`variantKeys=[virtualClockGm, legacyTimeGm]`；`facetIds=[MUTATE, RESET, VALIDATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 初始化 `VirtualClockService`，注入模拟在线 `Player` 并记录其跨天前 `offlineTime` 与跨天标记；注册 `SystemTimeChange`、`NewDay`、`NewWeek`、`NewMonth` 事件监听计数器
- **When**:
  - 通过 `MUTATE:player.time.offset`（下发 `offset="+1d"`）与兼容文本命令 `time add 1 0`（`MUTATE:player.time`）将虚拟时间快进跨越凌晨 5 点业务日边界与周一 0 点边界（`kickClients=false` 默认）；随后再执行带有 `kickClients=true` 的 `time.set`
- **Then**:
  - protocol: GM 执行返回标准 `GmResult(ok=true)`；客户端收到 `PlayerResetPush_01100016` 推送而非强制断开
  - serverState: 目标玩家虚拟线程（`Processor#process` / `PlayerWriteGuard`）内有序触发 `PlayerHelper.refresh`，`refreshDay` 更新为当前虚拟日；全局广播 `ServerEventTypeEnum.SystemTimeChange`、`NewDay`、`NewWeek`；当 `kickClients=true` 时触发踢线
  - sideEffects: `GameServer.kickClientsAfterChangeTime` 保持读取物理时钟，不因虚拟调时误踢玩家
  - persistenceColdReload: 校验 `PlayerSaveCoordinator` 正常触发，玩家新跨天刷新状态持久化
- **Cleanup**:
  - 重置 `VirtualClockService` 偏移并清理监听器与测试玩家

### TC-B07-BACKWARD-GUARD-PERSIST 虚拟时钟倒退门禁、告警与非生产文件持久化恢复验证
<!-- meta: { "id": "TC-B07-BACKWARD-GUARD-PERSIST", "title": "虚拟时钟倒退门禁、告警与非生产文件持久化恢复验证", "covers": ["BR-08", "EX-05", "EX-06", "AC-07", "DC-10", "DR-05", "TW-02"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/VirtualClockServiceTest.java#testBackwardGuardAndStatePersistence" } -->
- **覆盖契约标签**：`testTypes=[UNIT, NEGATIVE, PERSISTENCE]`；`entryPointIds=[MUTATE:player.time.offset, MUTATE:player.time.set, RESET:player.time.reset]`；`variantKeys=[virtualClockGm]`；`facetIds=[VALIDATE, PERSIST, RESET]`；`bypassesPriorQuery=true`
- **Setup**:
  - 配置临时文件路径 `-Dgm.clock.stateFile=build/tmp/test-virtual-clock.properties`，初始化非生产模式 `VirtualClockService`；设置初始正向偏移 `+2h`
- **When**:
  - 1. 执行向后倒退 `time.offset "-1h"` 且不传 `allowBackward`（默认 `false`）；
  - 2. 传入 `allowBackward=true` 再次执行回退；
  - 3. 销毁服务实例并重新初始化，验证从本地文件恢复偏移；
  - 4. 模拟损坏文件，验证容错降级为 `0L`；
  - 5. 模拟玩家 `refreshDay > DateUtil.getDay()`，验证登录输出 WARN 告警；
  - 6. 切换为 `RunMode.PRODUCTION`，验证禁止读取文件且调用修改指令直接抛出 `production_gm_not_allow`
- **Then**:
  - protocol: 步骤 1 返回 `GmResult(ok=false, errorCode=gm_cmd_param)`；步骤 2 返回 `ok=true` 且 `warnings` 包含时间倒退风险说明；步骤 6 抛出 `LogicException(production_gm_not_allow)`
  - serverState: 步骤 1 状态未变；步骤 2 偏移量减小 1 小时；步骤 3 成功恢复；步骤 4 降级为 0L 且不抛未捕获异常；步骤 5 捕获到 WARN 日志
  - sideEffects: 生产模式下零磁盘读写
  - persistenceColdReload: 校验本地属性文件正确持久化与清理
- **Cleanup**:
  - 删除临时属性文件并重置为物理时钟

### TC-B08-WEB-CONSOLE-API Web 控制台 JSON API 路由与 0x6f 内核同源闭环验证
<!-- meta: { "id": "TC-B08-WEB-CONSOLE-API", "title": "Web 控制台 JSON API 路由与 0x6f 内核同源闭环验证", "covers": ["BR-10", "EX-07", "AC-08", "DC-12", "DR-06", "TW-03"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/GmWebConsoleServerTest.java#testWebConsoleApiBootstrapAndExecute" } -->
- **覆盖契约标签**：`testTypes=[INTEGRATION, FUNCTIONAL]`；`entryPointIds=[QUERY:GET /gm-console/api/bootstrap, MUTATE:POST /gm-console/api/execute]`；`variantKeys=[gmWebConsoleHttp]`；`facetIds=[INIT, QUERY, MUTATE, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 在非生产模式启动 `GmWebConsoleServer`，绑定随机空闲端口，装配 `GmDispatcher`、`ConfigQueryService`、`ProtoCatalogService`、`PlayerInspectService` 与 `VirtualClockService`
- **When**:
  - 发送 HTTP `GET /gm-console/api/bootstrap`、`GET /gm-console`、`POST /gm-console/api/execute`（分别执行结构化 `{"action":"time.status"}`、`{"action":"config.tables"}`、`{"action":"gm.inspect"}` 及文本快捷命令 `{"cmd":"time status"}`）；并测试端口设为 `17011` 时的冲突防护
- **Then**:
  - protocol: HTTP 200；`bootstrap` 返回包含 `serverId`、`runMode`、`schemaVersion` 与完整动作 Schema；`execute` 返回的标准 `GmResult` JSON 字段与通过 `0x6f` 执行完全一致；首页 HTML 正常返回
  - serverState: 服务端状态变更与直接调用内核一致；配置端口 17011 时拒绝启动或安全回退，保护 `RuntimeIdentity`
  - sideEffects: 无未捕获 Vert.x EventLoop 异常
  - persistenceColdReload: `N_A`（API 路由层验证，持久化由底层服务保证）
- **Cleanup**:
  - 停止测试 WebConsoleServer 实例

### TC-B09-PANEL-HOT-RELOAD-SECURITY Web 控制台自定义磁盘面板热重载与路径穿越防御验证
<!-- meta: { "id": "TC-B09-PANEL-HOT-RELOAD-SECURITY", "title": "Web 控制台自定义磁盘面板热重载与路径穿越防御验证", "covers": ["BR-11", "EX-08", "AC-09", "DC-12", "DR-06", "TW-03"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/GmWebConsoleServerTest.java#testPanelHotReloadAndPathTraversalSecurity" } -->
- **覆盖契约标签**：`testTypes=[INTEGRATION, SECURITY, NEGATIVE]`；`entryPointIds=[QUERY:GET /gm-console/api/panels]`；`variantKeys=[gmWebConsoleHttp]`；`facetIds=[QUERY, VALIDATE, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 启动非生产 WebConsole，指定临时面板目录 `build/tmp/test-panels`；先写入初始 `test-panel.html`
- **When**:
  - 1. 发起 `GET /gm-console/api/panels` 与 `GET /gm-console/panels/test-panel.html` 获取初始内容；
  - 2. 在不重启服务的情况下直接修改 `test-panel.html` 并增加 `quick-panel.html`，再次请求；
  - 3. 请求非法文件名与路径穿越如 `GET /gm-console/panels/..%2F..%2Fpom.xml` 或带特殊字符的文件
- **Then**:
  - protocol: 步骤 1 正常返回；步骤 2 无需重启立即返回修改后的最新 HTML；步骤 3 返回 HTTP 400/403/404 错误
  - serverState: 路径穿越请求被 `Path.normalize()` 与正则白名单彻底阻断，不泄露服务端任何非面板文件
  - sideEffects: 无文件句柄泄露
  - persistenceColdReload: `N_A`（静态资源与热重载测试）
- **Cleanup**:
  - 清理临时面板目录并关闭服务

### TC-B10-WEB-CONSOLE-PROD-AUTH Web 控制台生产模式安全收口、Schema 裁剪与 Token 鉴权验证
<!-- meta: { "id": "TC-B10-WEB-CONSOLE-PROD-AUTH", "title": "Web 控制台生产模式安全收口、Schema 裁剪与 Token 鉴权验证", "covers": ["BR-10", "BR-11", "EX-05", "EX-07", "EX-08", "AC-10", "DC-12", "DR-06", "TW-01", "TW-03"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/GmWebConsoleServerTest.java#testProductionModeSecurityAndTokenAuth" } -->
- **覆盖契约标签**：`testTypes=[SECURITY, NEGATIVE, INTEGRATION]`；`entryPointIds=[QUERY:GET /gm-console/api/bootstrap, MUTATE:POST /gm-console/api/execute]`；`variantKeys=[gmWebConsoleHttp, DEV_TEST_ONLY]`；`facetIds=[VALIDATE, INIT, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 在 `RunMode.PRODUCTION` 模式启动 WebConsole，配置 `gm.http.host=0.0.0.0`，启用 `gm.http.token="secret-token-2026"`；装配全量 GM 动作
- **When**:
  - 1. 检查 Server 绑定的实际主机地址；
  - 2. 未携带 Token 请求 `GET /gm-console/api/bootstrap` 与携带错误 Token 请求；
  - 3. 携带正确 `X-GM-Token: secret-token-2026` 请求 `bootstrap` 检查返回的 Schema 动作列表；
  - 4. 携带正确 Token 尝试 `POST /gm-console/api/execute` 执行 `time.offset` 或其他 `DEV_TEST_ONLY` 动作；
  - 5. 尝试在生产模式请求外部自定义磁盘面板
- **Then**:
  - protocol: 步骤 1 强制降级绑定 `127.0.0.1`；步骤 2 返回 HTTP 401/403 未授权；步骤 3 授权成功，返回的 Schema 中所有 `DEV_TEST_ONLY` 动作被物理裁剪消失；步骤 4 即使授权通过亦返回 `ErrorMsgEnum.production_gm_not_allow`；步骤 5 外部磁盘面板被禁用返回 404
  - serverState: 生产安全门禁无任何穿透；常量时间对比防时序攻击
  - sideEffects: 记录越权报警日志
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 停止服务并恢复非生产配置

### TC-C11-TRACE-RECORDING 非生产请求 Trace 录制、资源变动流水与请求期 ERROR 采集多维查询验证
<!-- meta: { "id": "TC-C11-TRACE-RECORDING", "title": "非生产请求 Trace 录制、资源变动流水与请求期 ERROR 采集多维查询验证", "covers": ["BR-12", "EX-09", "AC-11", "DC-13", "DR-07", "TW-05"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/RequestTraceServiceTest.java#testRequestTraceRecordingAndQuery" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, INTEGRATION]`；`entryPointIds=[MUTATE:player.gm.trace.start, MUTATE:player.gm.trace.stop, QUERY:player.gm.trace.status, QUERY:player.gm.trace.query, RESET:player.gm.trace.clear]`；`variantKeys=[requestTraceGm, DEV_TEST_ONLY]`；`facetIds=[INIT, QUERY, VALIDATE, MUTATE, RESET, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 在非生产模式初始化 `RequestTraceService`，调用 `gm.trace.clear` 清空历史缓冲区；准备模拟在线玩家 `Player`
- **When**:
  - 1. 调用 `gm.trace.start` 开启全量录制（`maxRecords=10` 用于测试环形缓冲溢出）；
  - 2. 模拟发起业务协议调用，触发 `PlayerHelper.addResources` 发放金币与 `PlayerHelper.delResources` 扣除道具；
  - 3. 模拟在请求期间通过 `log.error(...)` 打印错误日志或抛出业务异常；
  - 4. 连续生成 15 条 Trace 记录，触发环形缓冲滚动淘汰；
  - 5. 调用 `gm.trace.query` 分别按 `playerId`、`msgId`、`onlyErrors=true` 执行多维过滤；
  - 6. 切换到 `RunMode.PRODUCTION` 模式，尝试调用 `gm.trace.start` 与 `isRecording`
- **Then**:
  - protocol: `gm.trace.start`/`stop`/`query` 返回标准 `GmResult(ok=true)`；生产模式下返回 `ErrorMsgEnum.production_gm_not_allow`
  - serverState: 缓冲区记录严格保持 `<= 10` 条；`query` 能正确筛选包含资源变更流水 `(configId, delta, opType)` 的记录；`onlyErrors=true` 精确过滤出含 Log4j2 `ERROR` 日志事件（`loggerName`、`message`）的条目；生产模式下 `isRecording` 快速返回 `false`
  - sideEffects: 生产模式零内存分配与零锁竞争
  - persistenceColdReload: `N_A`（纯内存有界环形缓冲测试）
- **Cleanup**:
  - 调用 `gm.trace.clear` 并 `stop` 录制，恢复默认配置

### TC-C12-MODULE-RESET BasePlayerModule.resetForTest() 默认反射清理、特例覆写与 gm.resetModule 验证
<!-- meta: { "id": "TC-C12-MODULE-RESET", "title": "BasePlayerModule.resetForTest() 默认反射清理、特例覆写与 gm.resetModule 验证", "covers": ["BR-13", "EX-09", "EX-10", "AC-12", "DC-14", "DR-08", "TW-04"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/module/PlayerModuleResetTest.java#testModuleResetDefaultAndSpecialized" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, COMPATIBILITY]`；`entryPointIds=[RESET:player.gm.resetModule]`；`variantKeys=[moduleResetAndSnapshotGm, DEV_TEST_ONLY]`；`facetIds=[INIT, RESET, SERIALIZE, VALIDATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 初始化测试玩家 `Player`，向 `CurrencyModule`、`ItemModule`、`BattleModule` 填充非空测试数据（金币、背包物品、战斗关卡进度）
- **When**:
  - 1. 在玩家虚拟线程内直接对模块调用 `BasePlayerModule.resetForTest()`；
  - 2. 通过 `gm.resetModule` 传入 `modules="ItemModule,CurrencyModule"` 局部重置；
  - 3. 通过 `gm.resetModule` 传入 `modules="all"` 全量重置；
  - 4. 传入未知模块名 `modules="UnknownModule"`；
  - 5. 切换到生产模式尝试执行 `resetForTest()` 或 `gm.resetModule`
- **Then**:
  - protocol: 步骤 2、3 返回 `GmResult(ok=true)` 及被重置模块列表；步骤 4 立即拒绝返回 `ErrorMsgEnum.request_parameter_error`；步骤 5 抛出 `production_gm_not_allow`
  - serverState: 容器字段原地 `.clear()` 保持实例引用不为 null；数值标量归零；特例模块（`ItemModule`、`CurrencyModule`）通过 `afterResetForTest()` 恢复合法初始状态，再次调用 `inspectState()` 零空指针；`Player`、`Logger` 与事件监听器引用完好未被置 null
  - sideEffects: 仅在内存中清理测试数据，未提交写库
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 销毁测试玩家实例

### TC-C13-SNAPSHOT-COLD-RELOAD 非生产玩家快照 gm.snapshot.* 存取回滚与强制落盘冷重载 gm.flushAndColdReload 验证
<!-- meta: { "id": "TC-C13-SNAPSHOT-COLD-RELOAD", "title": "非生产玩家快照 gm.snapshot.* 存取回滚与强制落盘冷重载 gm.flushAndColdReload 验证", "covers": ["BR-14", "EX-09", "EX-10", "AC-13", "DC-15", "DR-07", "TW-05"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/PlayerSnapshotServiceTest.java#testSnapshotLifecycleAndFlushColdReload" } -->
- **覆盖契约标签**：`testTypes=[CHARACTERIZATION, FUNCTIONAL, INTEGRATION]`；`entryPointIds=[MUTATE:player.gm.snapshot.save, RESET:player.gm.snapshot.restore, QUERY:player.gm.snapshot.list, MUTATE:player.gm.snapshot.delete, MUTATE:player.gm.flushAndColdReload]`；`variantKeys=[moduleResetAndSnapshotGm, DEV_TEST_ONLY]`；`facetIds=[QUERY, MUTATE, PERSIST, RESET, SERIALIZE, VALIDATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备在线测试玩家 `Player`（初始等级 10，金币 1000）；初始化 `PlayerSnapshotService`
- **When**:
  - 1. 调用 `gm.snapshot.save` 保存命名快照 `snapshotName="snap1"`；
  - 2. 修改玩家等级为 20，发放金币 +9999；
  - 3. 调用 `gm.snapshot.list` 确认快照列表；
  - 4. 调用 `gm.snapshot.restore` 恢复 `snapshotName="snap1"`；
  - 5. 连续保存 25 个快照，测试单玩家 20 个快照上限的 LRU 淘汰；
  - 6. 调用 `gm.flushAndColdReload` 执行强制落盘与冷重载；记录重载前后的 `identityHashCode`；
  - 7. 模拟 `PlayerHelper.saveClientCache` 落盘失败异常，验证 `gm.flushAndColdReload` 立即中止并返回 `ok=false`，原在线 `Player` 实例未被驱逐，定时器未被取消，未调用 `loadPlayerFromDb`；
  - 8. 切换到 `RunMode.PRODUCTION` 模式，尝试调用 `gm.snapshot.save`、`gm.snapshot.restore` 与 `gm.flushAndColdReload` 验证均被硬阻断并返回 `ErrorMsgEnum.production_gm_not_allow`
- **Then**:
  - protocol: 步骤 1~6 返回标准 `GmResult(ok=true)`；步骤 7 返回 `ok=false`；步骤 8 返回 `ErrorMsgEnum.production_gm_not_allow`
  - serverState: 步骤 4 恢复后玩家等级精准回滚为 10，金币精准回滚为 1000；步骤 5 快照数严格保持 20 个，最旧快照被淘汰；步骤 6 `oldIdentityHash != newIdentityHash`，新 `Player` 实例从数据库冷加载生成并保持 `online=true` 与网络连接重绑；步骤 7 原在线 `Player` 实例完整保留（`identityHashCode` 未变），定时器未受损，未产生半落盘半重载脏数据；步骤 8 生产环境硬阻断所有快照与冷重载操作
  - sideEffects: 数据落盘与冷重载前后模块数量与业务一致
  - persistenceColdReload:
    - required: true
    - coldReloadEntity: "cn.game.games.net.game.module.player.Player"
    - verificationPattern: "reloadFresh"
    - details: "flushAndColdReload verifies that PlayerHelper.saveClientCache commits to DB, old instance is evicted, and PlayerHelper.loadPlayerFromDb reloads the player fresh from storage."
- **Cleanup**:
  - 调用 `gm.snapshot.delete`（`all=true`）清空快照槽位并清理测试玩家

### TC-C14-CONTROLLED-RNG cn.game.util.Rnd 随机源全量收敛、固定种子可复现与 gm.rng.* 预设序列消费验证
<!-- meta: { "id": "TC-C14-CONTROLLED-RNG", "title": "cn.game.util.Rnd 随机源全量收敛、固定种子可复现与 gm.rng.* 预设序列消费验证", "covers": ["BR-15", "EX-09", "EX-11", "AC-14", "DC-16", "DR-08", "TW-04"], "priority": "P0", "carrier": "util/src/test/java/cn/game/util/RndControlledRandomTest.java#testControlledRngConvergenceAndSequences" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, COMPATIBILITY]`；`entryPointIds=[MUTATE:player.gm.rng.seed, MUTATE:player.gm.rng.sequence, QUERY:player.gm.rng.status, RESET:player.gm.rng.reset]`；`variantKeys=[controlledRngGm, DEV_TEST_ONLY]`；`facetIds=[INIT, QUERY, MUTATE, RESET, VALIDATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 调用 `Rnd.resetControlledRandom()` 确保处于默认 `ThreadLocalRandom` 模式
- **When**:
  - 1. 调用 `gm.rng.seed` 设置 `seed=123456789L`，调用 `Rnd.getOdd`、`Rnd.getRandomNumbers`、`Rnd.random`、`Rnd.randomSubList`、`Rnd.generateRandomNumbers` 各自采样，重置后再设相同 seed 再次采样对比；
  - 2. 调用 `gm.rng.sequence` 注入预设整数序列 `intValues="3,7,1"` 与浮点序列 `doubleValues="0.1,0.9"`；
  - 3. 连续调用 `Rnd.nextInt(10)` 消费整数序列；连续调用 `Rnd.nextDouble()` 消费浮点序列；
  - 4. 序列耗尽后继续调用 `Rnd.nextInt(10)`，验证耗尽平稳回退；
  - 5. 传入非法参数（如 `doubleValues="1.5"` 超界或空序列），验证参数错误拒绝；
  - 6. 切换为生产模式验证可控随机注入直接被硬阻断
- **Then**:
  - protocol: `gm.rng.*` 返回标准 `GmResult(ok=true)`；步骤 5 返回 `ErrorMsgEnum.request_parameter_error`；步骤 6 返回 `production_gm_not_allow`
  - serverState: 步骤 1 两次采样数值与洗牌结果 100% 完全相同（完全可复现）；步骤 3 `Rnd.nextInt(10)` 依次返回 3, 7, 1；`Rnd.nextDouble()` 依次返回 0.1, 0.9；步骤 4 不抛任何越界异常，平稳走回退随机源；默认模式下仅一次 volatile 读，零额外对象分配
  - sideEffects: 生产模式零锁竞争与零性能损耗
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 调用 `gm.rng.reset` 恢复默认随机源

### TC-C15-OPS-REPAIR-AND-PROD-GATE 生产受控 OPS_REPAIR 具名修数、在线/离线互斥、dryRun JSON Diff、审计日志与热重载重扫验证
<!-- meta: { "id": "TC-C15-OPS-REPAIR-AND-PROD-GATE", "title": "生产受控 OPS_REPAIR 具名修数、在线/离线互斥、dryRun JSON Diff、审计日志与热重载重扫验证", "covers": ["BR-16", "EX-09", "EX-12", "AC-15", "DC-17", "DC-18", "DR-09", "DR-10", "TW-06"], "priority": "P0", "carrier": "game/src/test/java/cn/game/games/net/game/gm/OpsRepairServiceTest.java#testOpsRepairExecutionDryRunDiffAndRescan" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, SECURITY, INTEGRATION]`；`entryPointIds=[QUERY:repair.repair.list, MUTATE:repair.repair.execute, QUERY:repair.repair.auditLog, MUTATE:repair.repair.rescan]`；`variantKeys=[opsRepairGm, OPS_REPAIR]`；`facetIds=[INIT, QUERY, VALIDATE, MUTATE, PERSIST, COMPENSATE, SERIALIZE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 初始化 `OpsRepairService`，准备在线测试玩家与离线玩家各一名；配置审计日志输出到临时文件
- **When**:
  - 1. 调用 `repair.list` 获取当前全部具名修数算子元数据；
  - 2. 对在线玩家执行 `repair.execute`（`repairId="tdlv"`, `dryRun=true`）；
  - 3. 检查在线玩家真实内存数据，核对返回的 `diff` 结构化对象；
  - 4. 对在线玩家执行 `repair.execute`（`dryRun=false`），落盘持久化；
  - 5. 对离线玩家执行 `repair.execute`（测试分布式锁获取；模拟分布式锁加锁冲突立即拒绝并返回冲突错误；模拟加锁成功后玩家已在其他节点上线，二次检查检测到上线后释放分布式锁并中止离线修数；正常离线修数 DB 加载并在 `finally` 强制清理 `PlayerHelper.clearPlayer`）；
  - 6. 调用 `repair.auditLog` 查询修数审计流水，核对本地 JSONL 审计文件；
  - 7. 调用 `repair.rescan` 触发热更重扫；
  - 8. 在 `RunMode.PRODUCTION` 模式下验证 `repair.execute`（`OPS_REPAIR`）允许在安全授权下执行，但 `DEV_TEST_ONLY` 动作依然严格阻断
- **Then**:
  - protocol: `repair.*` 返回标准 `GmResult(ok=true)`，`dryRun=true` 时返回详细字段级 `diff` 清单；生产模式下 `OPS_REPAIR` 安全可控
  - serverState: 步骤 2 在线玩家真实属性零变化（零副作用沙箱克隆）；步骤 4 真实修数成功落盘；步骤 5 离线修数结束后临时 `Player` 实例被强制完全清理，无内存泄漏与锁残留；步骤 6 审计记录与 JSONL 文件包含操作人、原因、时间与 diff；步骤 7 动作注册表原子重扫刷新成功
  - sideEffects: 离线玩家分布式锁正常释放，不阻塞后续玩家登录
  - persistenceColdReload:
    - required: true
    - coldReloadEntity: "cn.game.games.net.game.module.player.Player"
    - verificationPattern: "reloadFresh"
    - details: "Non-dryRun repair persists player state via saveClientCache and verifies changes in database reload."
- **Cleanup**:
  - 清理临时审计文件与测试玩家

## 六、 批次 D 测试用例规范（TC-D16 ~ TC-D17）

### TC-D16-CLIENT-0X6F-AND-RESULT simulationclient Client 0x6f 结构化协议调用与 GmClientResult 结果断言模型扩展验证
<!-- meta: { "id": "TC-D16-CLIENT-0X6F-AND-RESULT", "title": "simulationclient Client 0x6f 结构化协议调用与 GmClientResult 结果断言模型扩展验证", "covers": ["BR-17", "EX-13", "AC-16", "DC-19", "TW-07"], "priority": "P0", "carrier": "simulationclient/src/test/java/cn/game/simulation/client/WhiteBoxTestKitTest.java#testClient0x6fAndGmResultExtensions" } -->
- **覆盖契约标签**：`testTypes=[FUNCTIONAL, COMPATIBILITY]`；`entryPointIds=[QUERY:TestGmSchemaRequest_6f000100, QUERY:TestConfigQueryRequest_6f000104, QUERY:TestProtoCatalogRequest_6f000106, QUERY:TestInspectPlayerRequest_6f000108]`；`variantKeys=[whiteBoxTestKitSdk, DEV_TEST_ONLY]`；`facetIds=[QUERY, SERIALIZE, VALIDATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 准备 `Client` 测试桩环境（Mock 协议响应处理器与底层消息通道）与预设测试响应 JSON 载荷
- **When**:
  - 1. 调用 `Client.fetchGmSchema("player")`，验证发送 `TestGmSchemaRequest_6f000100`（`groupFilter="player"`）并解析 `schemaJson` 为 `Map<String, Object>`；
  - 2. 调用 `Client.queryConfigTables()`，验证发送 `TestConfigQueryRequest_6f000104(op="tables")`；
  - 3. 调用 `Client.queryConfigList("item", 1, 50, "{}")` 与 `Client.queryConfigGet("item", 1001, "{}")`，验证发送对应 `TestConfigQueryRequest_6f000104` 并解析 `resultJson`；
  - 4. 调用 `Client.fetchProtoCatalog(0, true)`，验证发送 `TestProtoCatalogRequest_6f000106` 并解析 `catalogJson`；
  - 5. 调用 `Client.inspectPlayer(12345L, List.of("CurrencyModule"))` 与 `Client.inspectPlayer("ItemModule")`，验证发送 `TestInspectPlayerRequest_6f000108` 并解析 `resultJson`；
  - 6. 验证 JSON 解析容错（`EX-13`）：当响应对象为 null 或 JSON 字符串格式非法时，抛出包含协议名与原始 JSON 的 `IllegalStateException`；
  - 7. 验证 `GmClientResult` 扩展：`dryRun`（`boolean`）与 `diff`（`Object`）字段反序列化；测试 `getDataAsMap()` 与 `getDiffAsList()` 类型安全转换；测试 `requireOk()` 在 `ok=true` 时返回自身，在 `ok=false` 时抛出包含 `errorCode`、`summary` 与 `traceId` 的明确异常
- **Then**:
  - protocol: `0x6f000100`~`0x6f000108` 协议请求正确构造，响应 JSON 正确解包为 Map；`GmClientResult.requireOk()` 成功返回自身、失败拦截抛出 `IllegalStateException`
  - serverState: 参数格式校验、模块过滤与分页参数正确传递；非法 JSON 输入被精确定位捕获
  - sideEffects: 纯客户端单元测试，无服务端持久化副作用
  - persistenceColdReload: `N_A`
- **Cleanup**:
  - 复位 `Client` 测试桩

### TC-D17-WHITEBOX-TESTKIT-SDK WhiteBoxTestKit 黑白盒一体化测试 SDK、ClientBaseScenarioTest 自动复位与标准示范用例验证
<!-- meta: { "id": "TC-D17-WHITEBOX-TESTKIT-SDK", "title": "WhiteBoxTestKit 黑白盒一体化测试 SDK、ClientBaseScenarioTest 自动复位与标准示范用例验证", "covers": ["BR-18", "BR-19", "EX-14", "EX-15", "AC-17", "AC-18", "DC-20", "DC-21", "DR-11", "DR-12", "TW-07", "TW-08"], "priority": "P0", "carrier": "simulationclient/src/test/java/cn/game/simulation/client/WhiteBoxTestKitTest.java#testWhiteBoxTestKitCoreLifecycle" } -->
- **覆盖契约标签**：`testTypes=[CHARACTERIZATION, FUNCTIONAL]`；`entryPointIds=[MUTATE:TestGmExecRequest_6f000102, QUERY:TestInspectPlayerRequest_6f000108]`；`variantKeys=[whiteBoxTestKitSdk, DEV_TEST_ONLY]`；`facetIds=[QUERY, MUTATE, PERSIST, RESET, SERIALIZE, VALIDATE]`；`bypassesPriorQuery=false`
- **Setup**:
  - 初始化 `Client` 测试桩，构造 `WhiteBoxTestKit` 实例并绑定会话重连与数据同步回调
- **When**:
  - 1. 测试 Arrange 原语：调用 `resetModules("ItemModule", "CurrencyModule")`，调用 `saveSnapshot`/`restoreSnapshot`/`listSnapshots`/`deleteSnapshots`，调用 `setVirtualTimeOffset`/`setVirtualTime`/`resetVirtualTime`，调用 `seedRng`/`sequenceRng`/`resetRng`，验证均正确构造 GM 动作并执行 `requireOk()`；
  - 2. 测试黑盒发包 + 白盒 Trace 录制闭环：调用 `sendAndTrace(request)` 与 `traceExecution(action)`，验证按顺序执行 `gm.trace.start(clearExisting=true)` -> 执行动作 -> 在 `finally` 中执行 `gm.trace.query` 解析 `TraceRecord` 并调用 `gm.trace.stop`；
  - 3. 验证 `TracedResponse<T>` 断言原语：测试 `assertNoServerErrors()` 在存在 `errorEvents` 时拦截报错；测试 `assertResourceDelta(configId, delta, opType)` 精确计算资源净额（支持 `add` 与 `isAdd` 键兼容）；测试 `assertHasResourceEvent`；当被测请求抛出业务异常且录制到 `errorEvents` 时，验证异常附加了错误事件摘要（`EX-14`）；
  - 4. 测试白盒模块自省与点分路径：调用 `inspectModule("CurrencyModule")`（支持大小写与省略 Module 后缀匹配）、`inspectModuleField("CurrencyModule", "currencies.1001.count")` 与 `assertModuleFieldEquals`，支持跨数值类型等价比较；
  - 5. 测试强制落盘冷重载：调用 `flushAndColdReload()`，验证调用 `gm.flushAndColdReload` 后断言 `reloadedFromDb==true` 且 `oldIdentityHash != newIdentityHash`，并触发重连同步回调（`EX-15`）；
  - 6. 测试 `cleanupAll()` 自动复位闭环：验证按 `traceActive`/`clockModified`/`rngModified` 脏状态标志，最佳努力执行 `gm.trace.stop`、`gm.rng.reset` 与 `time.reset(allowBackward=true)`，且复位异常仅打日志不覆盖主异常（`DR-11`, `DR-12`）；
  - 7. 验证 `ClientBaseScenarioTest` 集成 `whiteBox` 与 `run()` `finally` 自动调用 `cleanupAll()`；验证示范场景 `ClientWhiteBoxTemplateTest` 编译无误且规范包含第 10 节
- **Then**:
  - protocol: Trace、快照、时钟、随机控制与自省指令按契约收发；`flushAndColdReload` 校验重载标志
  - serverState: 脏状态标记跟踪准确，点分路径提取正确，异常情况下 `finally` 必停 Trace 并安全复位
  - sideEffects: 测试结束后所有开启的虚拟时钟、随机源与 Trace 全部自动恢复默认
  - persistenceColdReload:
    - required: true
    - coldReloadEntity: "cn.game.games.net.game.module.player.Player"
    - verificationPattern: "reloadFresh"
    - details: "flushAndColdReload triggers real saveClientCache and reloadFresh from DB, verifying oldIdentityHash != newIdentityHash."
- **Cleanup**:
  - 调用 `whiteBox.cleanupAll()` 恢复初始状态

## 七、 风险点与执行边界声明

1. **Path A 与 Path B 证据边界**：全部 11 个 `TC-*` 均绑定可执行 Path A JVM 测试文件与 `#methodName` 载体；真实跨进程 WS 联调（Path B：`run_server.ps1` + `run_client.ps1`）仅在联调环境就绪且经授权时作为补充执行，未启动完整业务环境时不得宣称已完成全服进程联调。
2. **既有 `*Gm` 隐式副作用迁移风险**：迁移 `BattleGm`、`HeroGm`、`ItemGm`、`MiscGm`、`PlayerGm`、`QuestGm`、`RankGm` 注解时须核对 `sideEffects` 与 `DEV_TEST_ONLY`/`OPS_SAFE`，由 `TC-A02-META-SCHEMA` 兜底检查。
3. **跨模块依赖编译**：修改涉及根 `pom.xml`、`util`、`core`、`protocol`、`game`、`simulationclient`，执行定向 `mvn test` 前须先完成全链路 `compile` / `test-compile`。
