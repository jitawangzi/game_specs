# 服务端 GM 与测试平台（批次 A）实施计划

- Feature: `GmAndTestPlatform`
- TaskId: `gm-test-platform-v1`
- Tier: `T3`
- 依据文档: `01_server_rules.md` (`sha256: 1aa96968fe537dae0e15344230bfa26bcb8d132a423c4e6d8fbc39f395348446`)、`06_design_contract.md` (`sha256: f7939d9d63eac6ad078fde55e107c98e225360508d5f1e914dc23e33774313bd`)、`04_change_impact.json`
- 工程约束: `.ai-workspace/context/coding-style.md`、`.ai-workspace/context/proto-rules.md`、`.ai-workspace/context/config-rules.md`

---

## 交付切片划分原则

按可独立编译、可独立单测的功能闭环划分为 2 个粗粒度任务（不按分层切分）：

1. **Task 1：编译参数、RunMode 安全策略、自描述 GM 内核、配表查询与协议目录服务**
2. **Task 2：玩家状态只读自省 (`inspectState`/`gm.inspect`)、`0x6f` 结构化协议与 `TestHandler`/`simulationclient` 集成及完备性测试**

---

## Task 1：GM 内核、安全矩阵与通用自省查询服务 (`pom.xml` / `util` / `core` / `game` GM 内核 + 单测)

### 覆盖条款
- 需求与验收：`BR-01`、`BR-02`、`BR-03`、`BR-04`、`EX-01`、`EX-02`、`EX-03`、`EX-04`、`AC-01`、`AC-02`、`AC-03`
- 设计契约：`DC-01`、`DC-02`、`DC-03`、`DC-04`、`DC-05`、`DC-06`、`DR-01`、`DR-02`、`DR-04`

### 改动清单
1. **构建配置**：
   - `pom.xml`：`maven-compiler-plugin` `<configuration>` 增加 `<parameters>true</parameters>`，保证运行期反射可获取真实形参名（拒绝 `arg0`/`arg1`）。
2. **底层只读访问器 (`util` / `core`)**：
   - `util/src/main/java/cn/game/util/file/WatchServiceManager.java`：新增只读方法 `getResources()`，返回只读视图 `Collections.unmodifiableMap(resources)`。
   - `core/src/main/java/cn/game/core/net/socket/controller/DispatcherImpl.java`：新增只读方法 `getModuleHandlers()`，返回 `Collections.unmodifiableMap(MODULE_HANDLERS)`。
   - `core/src/main/java/cn/game/core/net/socket/handler/BaseHandler.java`：新增只读方法 `getRegisteredCmds()`，返回 `Collections.unmodifiableSet(CMD_INVOKERS.keySet())`。
3. **GM 注解、分词、结果与安全矩阵 (`cn.game.games.net.game.gm.*`)**：
   - 新增 `@GmGroup`、`@GmAction`、`@GmParam`、`GmSecurityTier`（`DEV_TEST_ONLY`、`OPS_SAFE`、`OPS_REPAIR`）、`GmScope`（`PLAYER`、`GLOBAL`）、`GmSecurityPolicy`、`GmCommandTokenizer`（支持单/双引号包裹带空格 JSON 或参数及转义）、`GmResult`（含 `schemaVersion="1.0"`、`ok`、`code`、`message`、`data`、`warnings`、`elapsedMs`（`System.nanoTime()`）、预留 `traceId`/`dryRun`/`diff`）、`GmActionSchema` / `GmParamSchema`、`GmDispatcher`。
   - 保留 `GmRegistry` 作为兼容委托入口，转发至 `GmDispatcher`；清理 `AbstractGm` 中无用旧模板并在现有 `*Gm.java`（`BattleGm`、`HeroGm`、`ItemGm`、`PlayerGm`、`QuestGm`、`RankGm`）上标注 `@GmGroup` / `@GmAction` / `@GmParam` 并保留原有命令别名（如 `item`、`hero`、`tdlv`、`newday` 等）以维持 `legacyTextGm` 兼容性。
   - `MiscGm.java`：移除包含硬编码本地文件读写与 `Thread.sleep` 循环的 `ssss` 废弃命令，改为合规空壳或标注移除说明。
   - `GmBaseHandler.java` / `GmHandler.java`：按 `RunMode` 执行统一安全矩阵——非生产允许任意账号/IP，生产环境 `GmBaseHandler` 维持 `isGm` 严格校验，`GmDispatcher` 按 `GmSecurityTier` 校验并在生产拒绝 `DEV_TEST_ONLY`（返回 `ErrorMsgEnum.production_gm_not_allow`）；`GmHandler` 中与 GM 重叠的简单状态变更收敛委托共享策略/helper，不新增 `0x77` 协议且保持已有 `0x77` 协议兼容。
4. **静态配表查询 (`ConfigQueryService` / `ConfigGm`)**：
   - 基于 `WatchServiceManager.getInstance().getResources()` 扫描全量已注册配表资源，覆盖 3 类生成形态：主键 `*Manager`（`getNullable`/`list()`）、分组列表 `*Manager`（如 `RandomGroupManager` 返回 `Collection<List<...>>` 展平）、常量表 `GlobalConst`（静态字段反射）。
   - 提供 `@GmAction`：`config.tables`、`config.list`（支持表名、简单字段等值/包含过滤及分页，`pageSize <= 200` 强制上限，超限返错）、`config.get`（按表名与 ID 精确查询）。
5. **协议与错误码目录 (`ProtoCatalogService` / `ProtoGm`)**：
   - 结合 `PbProtocol`、`DispatcherImpl.getModuleHandlers()`、`BaseHandler.getRegisteredCmds()`、Protobuf `Descriptor`（递归深度上限 8）、`ErrorMsgEnum.values()` 构建完整目录；确认 `Request + 1 = Response` 配对；注解/源码注释不可用时字段注释优雅降级为 `""`。
   - 提供 `@GmAction`：`proto.catalog`、`proto.errors`（支持按模块或协议关键字过滤及简要/详尽模式）。
6. **单元测试 (TDD)**：
   - `game/src/test/java/cn/game/games/net/game/gm/GmCommandTokenizerTest.java`
   - `game/src/test/java/cn/game/games/net/game/gm/GmSecurityPolicyTest.java`
   - `game/src/test/java/cn/game/games/net/game/gm/GmDispatcherKernelTest.java`
   - `game/src/test/java/cn/game/games/net/game/gm/ConfigQueryServiceTest.java`
   - `game/src/test/java/cn/game/games/net/game/gm/ProtoCatalogServiceTest.java`

### 验收条件
- `Task Run -Profile compile` 与 `Task Run -Profile compile-tests` 均 `exitCode=0`。
- 通过 `Task Run` 执行 Task 1 新增 JUnit 用例全部通过。

---

## Task 2：模块只读自省、`0x6f` 结构化协议、`TestHandler`/`GameServer` 接线与 `simulationclient` 辅助 (`protocol` / `game` / `simulationclient` + 元测试与集成测试)

### 覆盖条款
- 需求与验收：`BR-05`、`BR-06`、`BR-07`、`EX-01`、`EX-02`、`EX-03`、`EX-04`、`AC-01`、`AC-02`、`AC-03`、`AC-04`、`AC-05`
- 设计契约：`DC-07`、`DC-08`、`DC-09`、`DC-10`、`DC-11`、`DR-03`、`TW-01`、`TW-02`、`TW-03`

### 改动清单
1. **玩家模块只读自省 (`BasePlayerModule#inspectState` + `PlayerInspectService`)**：
   - `game/src/main/java/cn/game/games/core/BasePlayerModule.java`：新增 `public Object inspectState()`，基于现有字段可见性序列化机制（`JsonUtil`，只读字段不触发任何 getter，严禁写库/改状态）。
   - 为独立分表/特殊 `@JsonIgnore` 模块覆写 `inspectState()`：`MailModule`、`FriendModule`、`BattleModule`、`InviteModule`、`AbstractItemNoStackModule`、`AttrModule`（摘要化返回非瞬态/受控状态，不调用会改变业务状态或全量重算的副作用方法）。
   - 新增 `PlayerInspectService`（`@GmGroup("gm")` / `@GmAction("inspect")`，安全等级 `OPS_SAFE`）：支持 `module` 可选过滤（不传返回模块索引或按参数返回各模块字段快照）；若 `scope="global"` 则返回明确的不支持错误码与提示信息（不静默回退到 `PLAYER`）。
2. **`0x6f` 结构化测试协议与代码生成**：
   - `protocol/src/main/proto/TestMsg.proto`：新增 `6f000100`~`6f000109`（`TestGmSchemaRequest_6f000100` / `Response_6f000101`、`TestGmExecRequest_6f000102` / `Response_6f000103`、`TestConfigQueryRequest_6f000104` / `Response_6f000105`、`TestProtoCatalogRequest_6f000106` / `Response_6f000107`、`TestInspectPlayerRequest_6f000108` / `Response_6f000109`），包含预留 Trace 关联字段（`player_id`、`msg_id`、`msg_name`、`seq`、`timestamp_ms`、`trace_id`）。
   - 运行 `protocol.bat` 重新生成 Java protobuf 类与 `PbProtocol` / `TestHandler` 注册桩（检查 `TestHandler.java` diff，确保既有逻辑无损）。
3. **`TestHandler` 与启动初始化接线**：
   - `game/src/main/java/cn/game/games/net/game/handler/TestHandler.java`：
     - 清理未使用的空闲 `executorService = Executors.newFixedThreadPool(1280)`（同步处理 `testDBinsert` 中的引用或移除该死代码/按实际需要收敛，确保不留空转 1280 线程池且不破坏现有方法）。
     - 注册并实现 `6f000100`、`6f000102`、`6f000104`、`6f000106`、`6f000108` 分发，使用 `DateUtil.currentTimeMillis()` 填充响应时间戳，通过 `GmDispatcher` 统一分发并回包 `GmResult` JSON；在任何意外路径调用时仍校验 `RunMode.PRODUCTION` 拦截。
     - 严格保留 `gmCmd(6f000001)` 中 `runtimeIdentity <nonce>` 探针原样输出 `debugInfo` 格式，其余文本 GM 命令统一经 `GmCommandTokenizer` + `GmDispatcher` 执行并返回 `GmResult` JSON。
   - 启动时初始化 `GmDispatcher`（`GameServer` 或 Spring Bean `@PostConstruct`），确保服务启动即完成 `@GmAction` 扫描。
4. **`simulationclient` 最小辅助 (`BR-07`)**：
   - `simulationclient/src/main/java/cn/game/simulation/client/Client.java`：新增 `gm(String action, String jsonArgs)`（及便捷重载），通过 `TestGmExecRequest_6f000102` + `sendProtocolAndWait` 发送结构化 GM 请求并解析 `TestGmExecResponse_6f000103` / `GmResult`。
   - `ServerTestContext` / `ClientBaseScenarioTest` 提供便捷透传方法 `gm(...)`。
5. **完备性元测试与全量单元/集成验证 (TDD)**：
   - `GmSchemaCompletenessTest`：遍历全部注册 `@GmAction`，验证每个 action 均含有效 `GmSecurityTier`、非空描述、参数通过 `-parameters` 解析无 `arg\d+` 占位名、参数数量和类型合法。
   - `PlayerInspectServiceTest`：验证 `BasePlayerModule#inspectState` 及 6 个覆写模块只读性（getter 调用计数=0、无 DB/状态副作用、`scope="global"` 明确拒错）。
   - `TestHandler0x6fAndLegacyIdentityTest`：直接驱动 `TestHandler` 验证 `6f000100`~`6f000109` 协议收发、生产拦截、`runtimeIdentity <nonce>` 格式表征回归、以及传统文本 GM 兼容。
   - `ClientGmHelperTest`：验证 `Client#gm` 通过序列化/反序列化组装 `TestGmExecRequest_6f000102` 与解析 `GmResult`。

### 验收条件
- `protocol.bat` 执行后全工程 `mvn -B -DskipTests test-compile` 通过。
- 所有 `05_test_plan.md` 与 `04_change_impact.json` `requiredRegressionCases` 对应测试方法通过 `Task Run` 执行且 0 失败、0 跳过。
- `ValidateChangeImpact`、`ValidateTestCoverage` 均通过，`requesting-code-review` 通过。