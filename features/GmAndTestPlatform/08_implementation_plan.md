# 服务端 GM 与测试平台（批次 C）实施计划

- Feature: `GmAndTestPlatform`
- TaskId: `gm-test-platform-c`
- Tier: `T3`
- 依据需求: [01_server_rules.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/01_server_rules.md) (`sha256: e3ecd34632687cc839177037000d8202f2a190f485898465cc9f1123e3d9c08f`)
- 依据设计: [06_design_contract.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/06_design_contract.md) (`sha256: ea22a90bde70a80cbcd9d3dbb4b2b5c2dd8f9329852a5cd0df95acc45a536cfb`)
- 影响契约: [04_change_impact.json](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/04_change_impact.json)
- 测试计划与覆盖契约: [05_test_plan.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/05_test_plan.md)、[05_test_coverage.json](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/05_test_coverage.json)
- 工程约束: `.ai-workspace/context/coding-style.md`、`.ai-workspace/context/proto-rules.md`、`.ai-workspace/context/config-rules.md`

---

## 交付切片划分原则（Superpowers T3 Task 粒度）

依据 `superpowers-adapter.md`「writing-plans Task 粒度」：紧耦合切片合成单个 Task，独立交付/几乎不重叠文件集按粗粒度划分为 3 个交付切片（每个 Task 独立经过 实现者 -> 编译证据 -> 独立内审 闭环，内部由多个 2-5 分钟 TDD Step 驱动）：

1. **Task 1：可控随机源全面收敛（`Rnd.java`）、`gm.rng.*` 动作集与模块测试重置契约（`BasePlayerModule.resetForTest()`、特例模块覆写与 `gm.resetModule`）**（测试底座单元，零存储依赖）
2. **Task 2：非生产请求 Trace 录制器（`RequestTraceService.java`）、全链路资源/错误钩子（`GameBaseHandler`、`PlayerHelper`、`GmDispatcher`）与 `gm.trace.*` 动作集，及非生产玩家快照与冷重载（`PlayerSnapshotService.java`、`gm.snapshot.*`、`gm.flushAndColdReload`）**（非生产观测与回滚单元）
3. **Task 3：生产受控 `OPS_REPAIR` 具名修数体系（`OpsRepairService.java`）、在线/离线分布式锁互斥、`dryRun` 沙箱克隆与 JSON Diff、持久化审计日志、`repair.rescan` 热更新重扫与 `ai-coding.md` 第 12 节规范同步**（生产修数与运维安全单元）

---

## Task 1：可控随机源全面收敛、可控随机源动作集与模块测试重置契约

### 1. 覆盖条款
- 业务需求：`BR-13`、`BR-15`、`EX-09`、`EX-10`、`EX-11`、`AC-12`、`AC-14`
- 设计契约：`DC-14`、`DC-16`、`DR-08`、`TW-04`
- 覆盖用例：`TC-C14-CONTROLLED-RNG`、`TC-C12-MODULE-RESET`

### 2. 精确改动文件清单
1. `util/src/main/java/cn/game/util/Rnd.java`：
   - 收敛内部 6 处绕过 `getRandom()` 的实现（`getOdd(int, int)`、`getRandomNumbers(int[], int)`、`random(int[], int, int)`、`random(List<Integer>, int, int)`、`randomSubList(List<E>, int)`、`generateRandomNumbers(int, int, int)`）；
   - 新增 `ControlledRandom` 与零生产开销可控随机控制器（支持 `NONE` 默认 `ThreadLocalRandom.current()`、`SEED` 固定种子、`SEQUENCE` 预设整数序列 `intValues` 与 `[0.0, 1.0)` 浮点序列 `doubleValues` 消费及耗尽回退）；
   - 拦截 `Rnd.get(int, int)` / `Rnd.nextInt(int)` / `Rnd.nextInt(int, int)`，保证 `intValues` 在带界限调用中优先直接消费并安全映射。
2. `game/src/main/java/cn/game/games/core/BasePlayerModule.java`：
   - 新增 `public Map<String, Object> resetForTest()` 与子类钩子 `protected void afterResetForTest()`；
   - 遍历模块字段直至 `BasePlayerModule`，跳过 `static`、`transient`、`synthetic`、`Logger`、`Player`、`PlayerEventDispatcher`；
   - 对 `Collection`、`Map`、`IntMapWrapper`、`LongMapWrapper`、`FloatMapWrapper` 原地 `.clear()`，原子类归零，非 `final` 标量重置，随后调用 `afterResetForTest()` 与 `initFromDbAfter()`，最后返回 `inspectState()` 快照摘要。
3. 特例模块覆写：
   - `game/src/main/java/cn/game/games/net/game/module/battle/BattleModule.java`：覆写 `afterResetForTest()`，重置关卡/战斗缓存状态；
   - `game/src/main/java/cn/game/games/net/game/module/item/ItemModule.java`：覆写 `afterResetForTest()`，保障背包容器与物品分类索引自洽；
   - `game/src/main/java/cn/game/games/net/game/module/currency/CurrencyModule.java`：覆写 `afterResetForTest()`，初始化基础货币映射。
4. GM 动作声明：
   - `game/src/main/java/cn/game/games/net/game/gm/command/PlayerGm.java`：
     - `@GmAction(action="gm.rng.seed")` 设置随机种子；
     - `@GmAction(action="gm.rng.sequence")` 设置整数/浮点预设序列；
     - `@GmAction(action="gm.rng.status")` 查询当前随机控制状态；
     - `@GmAction(action="gm.rng.reset")` 清理并恢复默认随机源；
     - `@GmAction(action="gm.resetModule")`（`scope=PLAYER`）重置指定模块或全部模块，未知模块报错。
5. 测试用例（TDD）：
   - `util/src/test/java/cn/game/util/RndControlledRandomTest.java`（`TC-C14-CONTROLLED-RNG`）
   - `game/src/test/java/cn/game/games/net/game/module/PlayerModuleResetTest.java`（`TC-C12-MODULE-RESET`）

### 3. TDD 执行步骤（Step 1 ~ Step 5）
- **Step 1（先红）**：在 `util` 编写 `RndControlledRandomTest.java`，断言 `Rnd` 6 处方法走可控随机、固定种子可复现、`intValues`/`doubleValues` 预设序列优先消费与耗尽回退，运行确认失败（RED）。
- **Step 2（实现跑绿）**：在 `util` 中修改 `Rnd.java`，收敛 6 处调用并实现 `ControlledRandom` 与控制器，运行 `RndControlledRandomTest` 确认通过（GREEN）。
- **Step 3（先红）**：在 `game` 编写 `PlayerModuleResetTest.java`，断言模块字段反射清理、容器保留引用、特例模块恢复默认状态、未知模块报错、生产环境硬阻断，运行确认失败（RED）。
- **Step 4（实现跑绿）**：在 `BasePlayerModule` 中实现 `resetForTest` 与特例模块覆写，在 `PlayerGm` 中增加 `gm.rng.*` 与 `gm.resetModule` 动作声明，运行 `PlayerModuleResetForTest` 确认全部通过（GREEN）。
- **Step 5（编译与执行证据）**：
  - 运行 `mvn -B -DskipTests test-compile` 获得 exit=0 编译证据；
  - 运行测试用例确认通过；
  - 派发 `implementation-auditor` / `logic-auditor` 独立内审。

---

## Task 2：非生产请求 Trace 录制器与玩家快照及强制落盘冷重载

### 1. 覆盖条款
- 业务需求：`BR-12`、`BR-14`、`EX-09`、`EX-10`、`AC-11`、`AC-13`
- 设计契约：`DC-13`、`DC-15`、`DR-07`、`TW-05`
- 覆盖用例：`TC-C11-TRACE-RECORDING`、`TC-C13-SNAPSHOT-COLD-RELOAD`

### 2. 精确改动文件清单
1. `game/src/main/java/cn/game/games/net/game/gm/RequestTraceService.java`（新增）：
   - 单例，维护 `volatile boolean enabled`、`volatile long filterPlayerId`、`AtomicInteger maxRecords`（默认 500，上限 2000）、有界环形缓冲 `ConcurrentLinkedDeque<TraceRecord>`；
   - 生产环境硬阻断与快速短路；
   - 请求上下文 `ThreadLocal<TraceBuilder>`，采集元数据、资源变动流水（`resourceEvents`）与 Log4j2 `ERROR` 日志/异常双通道采集（`errorEvents`）；
   - 多维条件过滤查询 `query` 与清理 `clear`。
2. `game/src/main/java/cn/game/games/core/GameBaseHandler.java`：
   - 在玩家业务请求处理环绕处挂载 `RequestTraceService` 开始/结束/异常钩子。
3. `game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java`：
   - 在 5 参数 `addResources(Player, int, int, OpType, boolean)` 与 5 参数 `delResources(Player, int, long, OpType, boolean)` 中挂载 `RequestTraceService.recordResourceEvent` 轻量钩子。
4. `game/src/main/java/cn/game/games/net/game/gm/PlayerSnapshotService.java`（新增）：
   - 单例，维护每玩家最多 20 个快照槽位（LRU 淘汰）；
   - `save`/`restore`/`list`/`delete`：基于 `PlayerData` 标量快照与 `CborSnappyUtil.compress(player.getModules())` 字节流精确捕获与恢复；
   - `flushAndColdReload(long playerId)`：先 `PlayerHelper.saveClientCache(playerId)` 等待落盘完成（失败中止不驱逐），随后清理定时器并从 `PlayerManager` 驱逐旧实例，再调用 `PlayerHelper.loadPlayerFromDb(playerId)` 冷重载全新实例并重绑会话。
5. GM 动作声明：
   - `game/src/main/java/cn/game/games/net/game/gm/command/PlayerGm.java`：
     - `gm.trace.start`、`gm.trace.stop`、`gm.trace.status`、`gm.trace.query`、`gm.trace.clear`；
     - `gm.snapshot.save`、`gm.snapshot.restore`、`gm.snapshot.list`、`gm.snapshot.delete`；
     - `gm.flushAndColdReload`。
6. 测试用例（TDD）：
   - `game/src/test/java/cn/game/games/net/game/gm/RequestTraceServiceTest.java`（`TC-C11-TRACE-RECORDING`）
   - `game/src/test/java/cn/game/games/net/game/gm/PlayerSnapshotServiceTest.java`（`TC-C13-SNAPSHOT-COLD-RELOAD`）

### 3. TDD 执行步骤（Step 1 ~ Step 5）
- **Step 1（先红）**：编写 `RequestTraceServiceTest.java`，断言 Trace 开启/停止、资源变动记录、请求期 ERROR 捕获、环形缓冲容量截断与多维查询，运行确认失败（RED）。
- **Step 2（实现跑绿）**：实现 `RequestTraceService.java`、在 `GameBaseHandler` 与 `PlayerHelper` 挂载钩子、在 `PlayerGm` 暴露 `gm.trace.*` 动作，运行 `RequestTraceServiceTest` 确认通过（GREEN）。
- **Step 3（先红）**：编写 `PlayerSnapshotServiceTest.java`，断言快照存取回滚、20槽位有界淘汰、冷重载落盘校验、内存驱逐与 DB 重载后实例 hashcode 变更，运行确认失败（RED）。
- **Step 4（实现跑绿）**：实现 `PlayerSnapshotService.java`、在 `PlayerGm` 暴露快照与冷重载动作，运行 `PlayerSnapshotServiceTest` 确认全部通过（GREEN）。
- **Step 5（编译与执行证据）**：
  - 运行 `mvn -B -DskipTests test-compile` 获得 exit=0 编译证据；
  - 运行测试用例确认通过；
  - 派发 `implementation-auditor` / `logic-auditor` 独立内审。

---

## Task 3：生产受控 OPS_REPAIR 具名修数体系、热重载重扫与工程规范同步

### 1. 覆盖条款
- 业务需求：`BR-16`、`EX-12`、`AC-15`
- 设计契约：`DC-17`、`DC-18`、`DR-09`、`DR-10`、`TW-06`
- 覆盖用例：`TC-C15-OPS-REPAIR-AND-PROD-GATE`

### 2. 精确改动文件清单
1. `game/src/main/java/cn/game/games/net/game/gm/OpsRepairService.java`（新增）：
   - 注解声明 `@GmGroup(name = "repair", description = "生产受控具名数据修复与热更重扫")`；
   - 开放动作：`repair.list`（`OPS_SAFE`）、`repair.execute`（`OPS_REPAIR`）、`repair.auditLog`（`OPS_SAFE`）、`repair.rescan`（`OPS_REPAIR`，别名 `gm.hotReloadScan`）；
   - 内置具名修数算子：`tdlv`、`questState`、`battleHighest`、`recalcPower`、`deductDuplicateItem`、`dataFix`；
   - 在线玩家投递虚拟线程执行；离线玩家获取分布式锁（`LockUtil` + 二次在线复查 + `loadPlayerFromDb` + `finally` 强制 `PlayerHelper.clearPlayer` 清理）；
   - `dryRun=true` 零副作用沙箱克隆与字段级 JSON Diff（填充 `GmResult.diff`）；
   - 持久化 JSONL 审计日志（`logs/ops-repair-audit.jsonl`）与内存环形队列。
2. `game/src/main/java/cn/game/games/net/game/gm/GmDispatcher.java`：
   - 新增 `rescan()` 方法，原子重扫替换动作注册表与 Schema 缓存。
3. `game/src/main/java/cn/game/games/net/game/gm/http/GmConsolePanelLoader.java`：
   - 增强 `resolvePanelsRoot()` 支持子模块工作目录向上回退查找 `../gm-console/panels`。
4. `game/src/main/resources/gm-console/index.html`：
   - 校验历史命令重放等内嵌事件参数的 HTML 引号转义。
5. `.ai-workspace/context/ai-coding.md`：
   - 同步更新第 12 节《GM 与测试支撑扩展规范》。
6. 测试用例（TDD）：
   - `game/src/test/java/cn/game/games/net/game/gm/OpsRepairServiceTest.java`（`TC-C15-OPS-REPAIR-AND-PROD-GATE`）
   - `game/src/test/java/cn/game/games/net/game/gm/GmSchemaCompletenessTest.java`（更新断言批次 C 新增动作自描述与生产裁剪，`TW-01`）

### 3. TDD 执行步骤（Step 1 ~ Step 5）
- **Step 1（先红）**：编写 `OpsRepairServiceTest.java`，断言具名修数执行、在线/离线互斥与清理、`dryRun=true` 零副作用与 JSON Diff、持久化审计日志、以及 `repair.rescan` 热重载重扫，确认失败（RED）。
- **Step 2（实现跑绿）**：实现 `OpsRepairService.java`、在 `GmDispatcher` 中实现 `rescan()`、在 `GmConsolePanelLoader` 中增加路径回退，运行 `OpsRepairServiceTest` 确认通过（GREEN）。
- **Step 3（文档同步）**：同步更新 `.ai-workspace/context/ai-coding.md` 第 12 节。
- **Step 4（元测试更新跑绿）**：更新 `GmSchemaCompletenessTest.java` 覆盖批次 C 全部新增动作元数据，确认全部通过（GREEN）。
- **Step 5（编译与执行证据）**：
  - 运行 `mvn -B -DskipTests test-compile` 获得 exit=0 编译证据；
  - 运行测试用例确认通过；
  - 派发 `implementation-auditor` / `logic-auditor` 独立内审。

---

## 收尾与整体验证（Superpowers 收尾）

1. 全部 Task 编译与内审通过后，更新 `05_test_coverage.json` 状态为 `VERIFIED`，调用 `workflow-state.ps1 -Operation ValidateTestCoverage` 校验覆盖完整性；
2. 显式调用 `superpowers:requesting-code-review`，派发整体代码审查；
3. 调用 `superpowers:verification-before-completion`，执行 `Task Run` 留存全量验证证据；
4. 调用 `pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Complete -Feature GmAndTestPlatform -TaskId gm-test-platform-c -Agent ANTIGRAVITY` 完成交付。
