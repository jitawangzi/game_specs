# 服务端 GM 与测试平台（批次 D）实施计划

- Feature: `GmAndTestPlatform`
- TaskId: `gm-test-platform-d`
- Tier: `T3`
- 依据需求: [01_server_rules.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/01_server_rules.md) (`sha256: 801807e742a5d6beea13889d84c569a10e63da749be54c6247986ce9a228bf0f`)
- 依据设计: [06_design_contract.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/06_design_contract.md) (`sha256: bcb9bb50419903fad2b02629ca774336664bf02dff3f172c17e33d262693b9cb`)
- 影响契约: [04_change_impact.json](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/04_change_impact.json)
- 测试计划与覆盖契约: [05_test_plan.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/05_test_plan.md)、[05_test_coverage.json](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/05_test_coverage.json)
- 工程约束: `.ai-workspace/context/coding-style.md`、`.ai-workspace/context/proto-rules.md`、`.ai-workspace/context/client-test.md`

---

## 交付切片划分原则（Superpowers T3 Task 粒度）

依据 `superpowers-adapter.md`「writing-plans Task 粒度」：紧耦合切片合成单个 Task，独立交付/可独立审计的文件集按粗粒度划分为 2 个交付切片（每个 Task 独立经过 实现者 -> 编译证据 -> 独立内审 闭环，内部由多个 2-5 分钟 TDD Step 驱动）：

1. **Task 1：模拟客户端 0x6f 结构化协议调用封装（`Client.java`）与结果模型及断言扩展（`GmClientResult.java`）**（客户端底层协议与结果模型切片）
2. **Task 2：黑盒协议 + 白盒自省/Trace/冷重载一体化测试 SDK（`WhiteBoxTestKit.java`）、测试基类自动清理闭环（`ClientBaseScenarioTest.java`）、标准示范场景（`ClientWhiteBoxTemplateTest.java`）、单元测试集（`WhiteBoxTestKitTest.java`）与测试规范更新（`client-test.md` 第 10 节）**（黑白盒一体化测试框架与规范交付切片）

---

## Task 1：模拟客户端 0x6f 结构化协议调用封装与结果模型及断言扩展

### 1. 覆盖条款
- 业务需求：`BR-17`、`EX-13`、`AC-16`
- 设计契约：`DC-19`、`TW-07`
- 覆盖用例：`TC-D16-CLIENT-0X6F-AND-RESULT`

### 2. 精确改动文件清单
1. `simulationclient/src/main/java/cn/game/simulation/client/Client.java`：
   - 新增 4 对 `0x6f` 协议同步调用方法：
     - `public Map<String, Object> fetchGmSchema(String groupFilter)`（`TestGmSchemaRequest_6f000100` / `TestGmSchemaResponse_6f000101`）；
     - `public Map<String, Object> queryConfigTables()`、`public Map<String, Object> queryConfigList(String table, int page, int pageSize, String filterJson)`、`public Map<String, Object> queryConfigGet(String table, int id, String filterJson)`（`TestConfigQueryRequest_6f000104` / `TestConfigQueryResponse_6f000105`）；
     - `public Map<String, Object> fetchProtoCatalog(int moduleFilter, boolean includeSchemas)`（`TestProtoCatalogRequest_6f000106` / `TestProtoCatalogResponse_6f000107`）；
     - `public Map<String, Object> inspectPlayer(long targetPlayerId, List<String> modules)` 与 `public Map<String, Object> inspectPlayer(String... modules)`（`TestInspectPlayerRequest_6f000108` / `TestInspectPlayerResponse_6f000109`）；
   - 新增私有辅助方法 `private Map<String, Object> parseJsonToMap(String protocolName, String json)`，在 JSON 为空、响应对象为 null 或反序列化失败时抛出 `IllegalStateException`（`EX-13`）。
2. `simulationclient/src/main/java/cn/game/simulation/client/GmClientResult.java`：
   - 新增字段 `private boolean dryRun;` 与 `private Object diff;` 及对应 Getter/Setter；
   - 新增 `public Map<String, Object> getDataAsMap()`：当 `data instanceof Map` 时安全转换返回，否则返回空 Map；
   - 新增 `public List<Map<String, Object>> getDiffAsList()`：当 `diff instanceof List` 时安全转换返回，否则返回空 List；
   - 新增 `public GmClientResult requireOk()`：`ok == true` 返回自身，`ok == false` 抛出 `IllegalStateException`（`EX-13`）。
3. 单元测试（TDD）：
   - `simulationclient/src/test/java/cn/game/simulation/client/WhiteBoxTestKitTest.java`（新增测试方法 `testClient0x6fAndGmResultExtensions`，覆盖 `TC-D16-CLIENT-0X6F-AND-RESULT`）。

### 3. TDD 执行步骤（Step 1 ~ Step 5）
- **Step 1（先红）**：在 `simulationclient/src/test/java/cn/game/simulation/client/WhiteBoxTestKitTest.java` 编写测试，通过可控桩断言 `fetchGmSchema`、`queryConfigTables/List/Get`、`fetchProtoCatalog`、`inspectPlayer` 请求协议构造、JSON 解析、非法 JSON 报错、以及 `GmClientResult` 的 `dryRun`/`diff` 字段与 `requireOk()` 拦截，运行确认测试失败（RED）。
- **Step 2（实现跑绿）**：在 `Client.java` 中实现 4 对 `0x6f` 方法与 `parseJsonToMap` 辅助；在 `GmClientResult.java` 中扩展字段与断言便捷方法，运行测试确认全部通过（GREEN）。
- **Step 3（编译与执行证据）**：
  - 运行 `mvn -B -DskipTests test-compile` 获得 exit=0 编译证据；
  - 运行定向测试确认通过；
  - 派发 `implementation-auditor` / `logic-auditor` 独立内审。

---

## Task 2：黑白盒一体化测试 SDK、测试基类自动清理闭环、标准示范场景与测试规范更新

### 1. 覆盖条款
- 业务需求：`BR-18`、`BR-19`、`EX-14`、`EX-15`、`AC-17`、`AC-18`
- 设计契约：`DC-20`、`DC-21`、`DR-11`、`DR-12`、`TW-07`、`TW-08`
- 覆盖用例：`TC-D17-WHITEBOX-TESTKIT-SDK`

### 2. 精确改动文件清单
1. `simulationclient/src/main/java/cn/game/simulation/test/ai/WhiteBoxTestKit.java`（新增）：
   - 构造器持有 `Client client` 与 `Runnable syncDataCallback`；
   - 内部跟踪 `boolean traceActive`、`boolean clockModified`、`boolean rngModified` 状态位；
   - Arrange 原语：`resetModules`、`saveSnapshot`/`restoreSnapshot`/`listSnapshots`/`deleteSnapshots`、`setVirtualTimeOffset`/`setVirtualTime`/`resetVirtualTime`/`queryVirtualTimeStatus`、`seedRng`/`sequenceRng`/`resetRng`/`queryRngStatus`；
   - 黑盒发包 + 白盒 Trace 录制：`sendAndTrace`、`traceExecution`，内部静态类 `TracedResponse<T>`（`assertNoServerErrors`、`assertResourceDelta` 兼容 `add`/`isAdd` 键与 `opType`、`assertHasResourceEvent`），在 `finally` 中必停 Trace 并对业务异常附加 `errorEvents` 摘要（`EX-14`, `DR-11`）；
   - 白盒模块自省与点分路径：`inspectModule`（支持忽略大小写与省略 Module 后缀匹配）、`inspectModuleField`、`assertModuleFieldEquals`（跨数值类型等价比较）；
   - 强制落盘冷重载：`flushAndColdReload` 校验 `reloadedFromDb==true` 且 `oldIdentityHash != newIdentityHash`，触发重连同步回调（`EX-15`）；
   - 退出自动清理：`cleanupAll` 最佳努力复位 Trace、随机源与虚拟时钟（`DR-12`）。
2. `simulationclient/src/main/java/cn/game/simulation/test/ai/ClientBaseScenarioTest.java`：
   - 内建持有 `protected WhiteBoxTestKit whiteBox;`；
   - 登录成功后初始化 `whiteBox = new WhiteBoxTestKit(client, this::synchronizeDataFromServer)`；
   - 暴露常用 protected 委托方法；
   - 在 `run()` 最外层 `finally` 块中自动调用 `whiteBox.cleanupAll()`。
3. `simulationclient/src/main/java/cn/game/simulation/test/ai/ClientWhiteBoxTemplateTest.java`（新增）：
   - 演示五步黑白盒测试标准闭环（环境准备 -> 黑盒发包+Trace -> 白盒断言流水与错误 -> 强制落盘冷重载 -> finally 自动清理）的标准示范类。
4. `simulationclient/src/test/java/cn/game/simulation/client/WhiteBoxTestKitTest.java`：
   - 新增 `testWhiteBoxTestKitCoreLifecycle` 测试方法，覆盖 `WhiteBoxTestKit` 全部方法及异常/清理分支。
5. `.ai-workspace/context/client-test.md`：
   - 新增第 10 节《AI 黑盒 + 白盒一体化测试标准流程（批次 A~D 平台能力）》、API 速查表与完整代码模板。

### 3. TDD 执行步骤（Step 1 ~ Step 5）
- **Step 1（先红）**：在 `WhiteBoxTestKitTest.java` 编写 `testWhiteBoxTestKitCoreLifecycle`，断言 Arrange 原语、`sendAndTrace`、`TracedResponse` 断言、`inspectModuleField` 点分路径、`flushAndColdReload` 校验与 `cleanupAll` 自动清理，确认测试失败（RED）。
- **Step 2（实现跑绿）**：实现 `WhiteBoxTestKit.java`、扩展 `ClientBaseScenarioTest.java`、编写 `ClientWhiteBoxTemplateTest.java`，运行 `WhiteBoxTestKitTest` 确认全部通过（GREEN）。
- **Step 3（规范文档更新）**：在 `.ai-workspace/context/client-test.md` 补充第 10 节规范与标准模板。
- **Step 4（编译与执行证据）**：
  - 运行 `mvn -B -DskipTests test-compile` 获得 exit=0 编译证据；
  - 运行 `simulationclient` 测试确认全部通过；
  - 派发 `implementation-auditor` / `logic-auditor` 独立内审。

---

## 收尾与整体验证（Superpowers 收尾）

1. 全部 Task 编译与内审通过后，更新 `05_test_coverage.json` 状态为 `VERIFIED`，调用 `workflow-state.ps1 -Operation ValidateTestCoverage -TaskId gm-test-platform-d` 校验覆盖完整性；
2. 显式调用 `superpowers:requesting-code-review`，派发整体代码审查；
3. 调用 `superpowers:verification-before-completion`，执行 `Task Run` 留存全量编译与定向测试证据；
4. 调用 `pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Complete -Feature GmAndTestPlatform -TaskId gm-test-platform-d -Agent ANTIGRAVITY` 完成交付。