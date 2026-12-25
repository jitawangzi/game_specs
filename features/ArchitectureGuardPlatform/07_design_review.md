## 设计方案审查结论

审查对象：.ai-specs/features/ArchitectureGuardPlatform/06_design_contract.md（第 3 版独立复审）
审查对象 sha256：c03d8d5e0acf62970f46d86a7cf216b2f846c5f70499ff9d64cbada7adfb27fe
审查状态：PASS_WITH_WARNINGS

### 上一轮全部问题（4 MAJOR + 4 MINOR + INFO-1~INFO-3）闭环复核结果
经逐条对照宿主真实源码核实，上一轮全部阻断项与建议项已 **100% 闭环**：
- **`MAJOR-1` + `INFO-3`（已闭环）**：`DC-08.1` 中 14 项 `LEGACY_TRANSIENT_RUNTIME_FIELDS` 与真实源码逐一核对完全一致（`AbstractItemNoStackModule#id_items`、`BattleModule` 5 项：`lastBattleRewards`/`attackingUid`/`randomSeed`/`reliveCountPerBattle`/`adRogueCountPerBattle`、`FriendModule#myApplications`、`GinsengTreeModule#fruitTimer`、`LimitedTimeGiftModule#limitedTimeGiftCheck`、`MoneyRecoverModule#timerTask`、`OfflineBattleModule` 3 项：`usedPidList`/`tempRefreshList`/`inBattlePlayer`、`QuestModule#challenges`），与 `DR-03` 及 `04_change_impact.json#excludedWithReason`（8 个子类 14 字段）零矛盾；6 个独立分表字段（`BattleModule#helpData`、`FriendModule#friends`/`applications`、`GuildModule#guildJoin`、`MailModule#mails`/`notice`）与对应 `defaultDbMapperClass()` 一一吻合；`MAX_DEPTH=8`、`IdentityHashMap` 祖先链环检测、`MAX_ELEMENTS=200`（无序 `Map`/`Set` 确定性排序切片）、`depth >= 1` 跳过 `transient`/`@JsonIgnore`（真实覆盖 `PlayerActivityManager#player` 与 `Mail#attachmentList`，含 `MailModule#notice` 子字段）语义完备无冲突。
- **`MAJOR-2`（已闭环）**：`Player#handleFail(Message, Throwable)`（覆盖委托入口 `handleFail(Throwable)` 与 `handleFailFunction(Throwable)`，护住 `GuildHandler` 10 处 `catch (Throwable t)` 与异步回调）及 `FuncModule#gmUnlockAllFuncs()` 的 `catch (Throwable t)`（当前仅记 `log.warn` 吞异常）已全部纳入 `06` Section I.3.C.2/C.12、`DC-10.5`、`TW-04` 与 `04_change_impact.json#changedSymbols`（`Player#handleFail`、`Player#handleFailFunction`、`FuncModule#gmUnlockAllFuncs`），签名与调用关系完全一致。
- **`MAJOR-3`（已闭环）**：`ProtocolSimulationService#invoke`（回调 lambda 内记录 `invariantError`、`finally` 清理后 `future.completeExceptionally(invariantError)` 且跳过 `future.complete(outcome)`、外层 `catch (ExecutionException e)` 置于 `catch (Exception e)` 前解包重抛）、`#invokeConcurrent`（`AtomicReference<ArchitectureInvariantError>` 在 `doneLatch.await(...)` 返回后、`afterState` 与 `summary.put("ok", true)` 前原样重抛）与 `#captureSnapshotSafe`（`catch (Throwable t)` 检测并重抛）与源码行结构完全吻合。
- **`MAJOR-4`（已闭环）**：核实 `BasePlayerModule.java` 全部 7 个实例框架管理字段确为 `log`/`player`/`playerId`/`defaultDbMapperClass`/`defaultSelectMethodName`/`tableCount`/`initial`（其余均为 `static` 常量）；`ModuleFieldAccessTransformer` 已明确按字段实际声明类沿父类链解析并跳过全部 7 个基类字段（解析失败且同名时兜底跳过，同时正确保留子类同名自有字段织入），与 `01_server_rules.md` `BR-04.1` 100% 对齐。
- **`MINOR-1`（已闭环）**：`DC-07` 已修正为 `0x6f` `TestHandler`（`cn.game.games.net.game.handler.TestHandler`，继承 `GameBaseHandler`），与真实源码 `TestHandler.java` 一致。
- **`MINOR-2`（已闭环）**：`DC-09` 已明确 ① 仅在 `session.getEventDispatchDepth() == 0` 时用 `RewardPush_55000501`/`RewardShowPush_55002501` 抵扣 `unnotifiedDirectLedger`；② 对任何非零 `errorCode`（含 `PlayerErrorPush_01000099`）在忽略/跳过奖励提取前先执行 `session.setLastErrorCode(errorCode)`。
- **`MINOR-3`（已闭环）**：`ModuleMailboxGuardInstaller` 已改为 `synchronized (INSTALL_LOCK)` + `volatile attempted/instrumented` 双状态门闩、`retransformClasses` 前逐类校验 `inst.isModifiableClass(clazz)` 并 `try/catch` 隔离单类异常（`log.warn` 传异常对象）；`game/pom.xml` 全局 `-Dserver.run.mode=TEST` 回归风险已在 `DR-05` 与 `TW-05` 显式列出全量 Profile 必测要求（已核实根 `pom.xml` 与 `game/pom.xml` 无既有 `maven-surefire-plugin` 冲突）。
- **`MINOR-4`（已闭环）**：已逐项清点 `04_change_impact.json` `changedSymbols` 共 **63 项**，与 `06` Section I.3 变更清单、`lifecycleFacets`（8/8 含源码证据）、`invariants`（4 项）、`behaviorVariants` 与 `excludedWithReason`（5 项，含 14 字段冻结白名单与 `ops/**`）全部对齐一致。
- **`INFO-1`~`INFO-2`（已闭环）**：`DC-05` 已明确 `game.guard.enforcement=WARN_ONLY` 不降级非生产态 `PUTFIELD` 硬阻断；`ServerContext` 已采用 `private volatile boolean runModeInitialized`、`volatile runMode` 双检懒初始化与 `mode.trim().toUpperCase(Locale.ROOT)`；`BasePlayerModule#getConfiguredDbMapperClasses()` 已返回防御性克隆数组；`ModuleFieldAccessTransformer` 在 `ClassLoader#getResource == null` 时安全缓存为 `UNKNOWN` 并返回 `false`。

### 发现（按级别）
BLOCKER:
- 无。

MAJOR:
- 无。

MINOR:
- [MINOR-1 | `06_design_contract.md` Section I.3.C.8 / `DC-09` + `GameClient.java#sendProtocol`] **挂钩位置防早退漏采集提示**：经核实 `game/src/main/java/cn/game/games/net/client/GameClient.java` 第 182–186 行，当 `ACTIVE_CAPTURE.get()` 命中且 `!session.isMirrorToRealClient()`（`ProtocolSimulationService` 与 `ModuleAcceptanceEngine` 默认模式）时，`sendProtocol` 会直接 `return true` 提前返回。 | 修复要求（实现期注意点，不阻断）：实施时须将 `RequestInvariantAuditor.recordOutboundPacket(...)` 置于 `if (!ServerContext.getInstance().getRunMode().isProduction())` 顶部、**`if (!session.isMirrorToRealClient()) { return true; }` 之前**，避免模拟发包与双轨验收场景漏记 `session.lastErrorCode`、`RewardPush` 抵扣及业务 `Response`。

INFO:
- [INFO-1 | `06_design_contract.md` `DC-05` / `ServerContext#setRunMode`] 建议在 `mode.trim()` 后增加 `!mode.isBlank()` 判定再执行 `RunMode.valueOf(...)`，防止环境变量/系统属性为空白字符串时抛 `IllegalArgumentException`。
- [INFO-2 | `06_design_contract.md` `DC-10.3` / `ProtocolSimulationService#invoke`] 回调 lambda 内记录 `invariantError` 时建议仅在 `invariantError == null` 时赋值以保留首个根因（若 `beforeSnapshot` 已触发不变量错误可顺带跳过 `dispatcher.dispatch`）。
- [INFO-3 | `06_design_contract.md` `DC-08.1` / `PersistenceAuditSnapshotter`] 实现 `depth >= 1` 的 `java.`/`javax.`/`sun.`/`jdk.` 不透明包过滤时，务必保持与 `BasePlayerModule#toInspectValue` 一致，先处理 `Date`/`UUID`/`TemporalAccessor`/`AtomicBoolean`/`Optional` 值类型再落入 `<opaque:...>` 兜底，避免值对象变更比对盲区。
- [INFO-4 | `04_change_impact.json` `changedSymbols` / `PlayerInspectService#inspectSnapshot`] `06` Section I.3.C.6 提及 `captureModulesSnapshot`（及 `inspectSnapshot` 只读遍历处），`04_change_impact.json` 当前已列 `PlayerInspectService#captureModulesSnapshot`；若实现期实际直接编辑了 `inspectSnapshot`，可在收尾刷新 `Task Changes` 时一并补齐。
- [INFO-5 | `06_design_contract.md` `DC-05` / `game/pom.xml` / `TW-05`] 经核实根 `pom.xml` 未在 `<pluginManagement>` 管理 `maven-surefire-plugin`，`game/pom.xml` 当前无 surefire 插件声明，新增 `3.5.2` 与 `-Dserver.run.mode=TEST` 无配置冲突；实现期按 `TW-05` 实测回归全部 6 个 Profile（`arch-guard`、`module-acceptance-platform`、`state-integrity`、`first-charge-calibration`、`workspace-syntax`、`workspace-contract`）。

### 专项检查覆盖
- **已加载规范全文**：`.ai-sop/skills/design-reviewer/SKILL.md`、`.ai-stack/rules/{coding-style-base,architecture-principles,defect-catalog}.md`、`.ai-workspace/context/{coding-style,project-summary,defect-checkpoints,business-logic-pattern,proto-rules,config-rules}.md`、`01_server_rules.md`、`06_design_contract.md`、`04_change_impact.json`、`07_design_review.md`。
- **已抽核真实源码**：`AbstractItemNoStackModule.java`、`BattleModule.java`、`FriendModule.java`、`GinsengTreeModule.java`、`LimitedTimeGiftModule.java`、`MoneyRecoverModule.java`、`OfflineBattleModule.java`、`QuestModule.java`、`BasePlayerModule.java`、`PlayerActivityManager.java`、`Mail.java`、`MailModule.java`、`GuildModule.java`、`GuildHandler.java`、`TestHandler.java`、`FuncModule.java`、`Player.java`、`GameClient.java`、`GameBaseHandler.java`、`BaseHandler.java`、`MailboxProcessor.java`、`ServerContext.java`、`ProtocolSimulationService.java`、`PlayerWriteGuard.java`、`PlayerHelper.java`、`DAO.java`、`HotUpdateInstrumentationBridge.java`、`ModuleAcceptanceEngine.java`、`AcceptanceContext.java`、`ModuleAcceptancePlatformTest.java`、`PlayerInspectService.java`、`RewardMsg.proto`、`game/pom.xml`、`pom.xml`。
- **A 宿主宏观规范（A1–A7）**：
  - A1 架构分层与职责边界：PASS（`core`/`game`/`src/test` 职责清晰，无越层或请求态泄漏）。
  - A2 存储选型、保存模型与命名规范：PASS（零 DB 表、零 CBOR/PlayerData 字段变更，复用 `BasePlayerModule` 既有 `transient` 字段）。
  - A3 静态配置、代码生成物与时间/随机源：PASS（排除 `protocol` 生成物，诊断时间用 `DateUtil.currentTimeMillis()`，限频用 `System.nanoTime()`）。
  - A4 缓存/存储键与命名空间规范：**N/A**（本功能不涉及 Redis Key 或分布式锁 Key）。
  - A5 协议规范（已全文对照 `proto-rules.md`）：PASS（无新增/修改 `.proto`；`RewardMsg.proto` 20/20 `RewardInfo` 字段及 `RewardPush_55000501`/`RewardShowPush_55002501` 与 §6.2 显式/推送分工 100% 一致）。
  - A6 跨模块与多节点/跨服务边界：PASS（`ARCH_CROSS_BOUNDARY` 守卫 `GameServer`→`CrossServer` 仅经接口/枚举/Record/纯 DTO 交互；运行态守卫 JVM 本地执行）。
  - A7 无损扩展（OCP）与基础设施保护：PASS（基础设施最小挂钩且 `PRODUCTION`/`PRESSURE` 首行物理短路，`hotupdate-agent` 零修改）。
- **B 设计完整性（B1–B6）**：
  - B1 契约条款完整性：PASS（`DC-01`~`DC-10`、`DR-01`~`DR-06`、`TW-01`~`TW-05` 均在顶层列表项声明并追溯 `BR-*`/`EX-*`/`AC-*`，无模糊占位）。
  - B2 状态清理覆盖：PASS（`ScopedValue` 词法退栈，`ACTIVE_SESSION.remove()` 与 `eventDispatchDepth` 在 `finally` 复位，临时 Agent JAR 置于按用户哈希隔离的私有目录，不使用 `deleteOnExit` 以避免多进程并发误删）。
  - B3 边界与异常处理：PASS（`MAJOR-1`~`MAJOR-4` 及 `MINOR-2`/`MINOR-3` 全数闭环，仅留 `MINOR-1` 实现挂钩位置提醒）。
  - B4 受影响范围明确性：PASS（`TestHandler` 类名已修正，63 个 `changedSymbols` 与 `06` Section I.3 完全匹配）。
  - B5 测试性：PASS（`TW-01`~`TW-05` 覆盖合成字节码、动态挂载强自检、双域冷读往返、`eventDispatchDepth == 0` 抵扣、`PlayerErrorPush` 早退、`handleFail`/异步/并发防吞与 6 Profile 回归）。
  - B6 类型/策略扩展完成度（`04_change_impact.json`）：PASS（8/8 `lifecycleFacets` 含可定位源码证据，`entryPoints` 成对齐全，`behaviorVariants` 登记全部 5 `RunMode`、3 `ExemptionReason`、3 `GuardEnforcementMode`、5 `GuardRuleId` 与代表旧协议）。
- **C 缺陷模式对照（L2 17 项 + `defect-checkpoints.md`）**：
  - `LAZY_RESET_UNPERSISTED` / `IN_MEMORY_TEST_MIRAGE` / `PERSISTENT_ENTITY_WIRING_MISSING`：PASS（双域快照 + 14 项冻结白名单 + `depth >= 1` 跳过 `transient` + `DAO` 写意图覆盖）。
  - `CONCURRENT_REENTRANCY` / `STALE_SNAPSHOT_ACROSS_LOCK`：PASS（`ScopedValue` 邮箱绑定、跳过基类 7 框架字段、`INSTALL_LOCK` 并发门闩与 `PUTFIELD` 不可降级）。
  - `REWARD_RESPONSE_MISMATCH`：PASS（20 字段归一化 + `eventDispatchDepth == 0` 抵扣 + 早退错误码记录；附 `MINOR-1` 实现位置提醒）。
  - `TEST_HOOK_PRODUCTION_POLLUTION` / `UNTRACEABLE_LOGGING`：PASS（生产硬短路 + `ARCH_PROD_TEST_ISOLATION` + `log.warn/error` 传异常对象）。
  - 其余模式（快照不自包含、集群隔离、灰度回写、补偿幂等）：本功能不引入新持久结构或跨节点状态，无命中风险（`N/A` 或已由 `DR-02`/`DR-03` 覆盖）。

### 结论
- **PASS_WITH_WARNINGS**：无 `BLOCKER`/`MAJOR`，上一轮全部 4 项 `MAJOR`、4 项 `MINOR` 与 `INFO-1`~`INFO-3` 均已 100% 闭环且未引入新阻断缺陷，仅剩 1 条实现挂钩位置提醒（`MINOR-1`）与 5 条 `INFO` 优化建议，**可交人工确认**（并将 `MINOR-1` 带入实现任务注意点）。

### 独立派发证据（STRICT 工具跑 T3/T4 时必填，防自审冒充独立审查）
- subagent_type：design-reviewer（只读独立 subagent，未执行任何文件写入或 Task 写锁命令）
- subagent session/run id：adf7f939-edd4-43ec-8d55-dcb95561e16b（由 parent `f1bae375-40bd-48b4-87f1-1b9a404ea266` 派发）
- transcript 路径或证据引用：`E:\AntigravityProfiles\pro1\.gemini\antigravity-cli\brain\adf7f939-edd4-43ec-8d55-dcb95561e16b\.system_generated\logs\transcript.jsonl`
- 核实轮次：第 3 版修订后独立复审（通过）
