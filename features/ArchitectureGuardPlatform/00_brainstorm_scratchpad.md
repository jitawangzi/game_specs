# Brainstorm 与跨 Agent 无损交接蓝图：`ArchitectureGuardPlatform`

> **用途**：设计阶段已 100% 闭环收口（`requirement` + `design` 双门禁均已人工确认写入 `APPROVED`），现按 SOP 规范更新交接快照并执行 `Task -Operation Suspend` 优雅释放写锁。后续接管 Agent（Codex / Claude Code / Cursor / Copilot / 新 Antigravity 会话）读取本文件即可**零认知损失**直接从「`QA(PLAN)` → `test-plan-auditor` → `writing-plans` → SDD 实现闭环」无缝开跑。

---

## 一、 当前 SOP 任务状态与产物快照（精确交接断点：设计阶段已全部完结）

- **工作区物理路径**：`D:\work-all\game\server_0bug`
- **Feature 名称**：`ArchitectureGuardPlatform`
- **TaskId**：`phase1-compile-and-runtime-guards`
- **任务档位**：**`T3`（人工显式指定，原话已记录于 `task.json`）**
- **当前任务锁状态**：**`PAUSED`（已执行 `Task Suspend` 释放写锁，可直接 `Discover` -> `Resume` 接管）**
- **各规范产物当前状态**：
  1. `00_workflow_state.json`：`gateMode = "DUAL"`，双门禁均已通过且哈希匹配：
     - **`requirement` 门禁（`01_server_rules.md`）= `APPROVED`**（SHA-256: `8c5fd9cf72e3652f282ce440a916d62e884d9c150595231fd2cd6dd61dccfb13`；**切勿修改！**）
     - **`design` 门禁（`06_design_contract.md`）= `APPROVED`**（SHA-256: `c03d8d5e0acf62970f46d86a7cf216b2f846c5f70499ff9d64cbada7adfb27fe`；**切勿修改，以免破坏已批门禁哈希！**）
  2. `01_server_rules.md`：**已定稿并获人工批准**（`BR-01`~`BR-05`、`EX-01`~`EX-05`、`AC-01`~`AC-04`）。
  3. `06_design_contract.md`：**第 3 版最终定稿并获人工批准**（`DC-01`~`DC-10`、`DR-01`~`DR-06`、`TW-01`~`TW-05`；已 100% 闭环第 1 轮 10 项与第 2 轮 4 MAJOR + 4 MINOR + INFO-1~3 全部源码核实发现）。
  4. `04_change_impact.json`：**已同步至第 3 版并通过 `Task ReviewImpact` 与 `ValidateChangeImpact = VALID`**（含 63 个 `changedSymbols`、8/8 `lifecycleFacets`、4 条 `invariants`、`LEGACY_TRANSIENT_RUNTIME_FIELDS` 14 字段备案、当前设计期基线 `baseline = 60eb800b305ff96327f392f3bd5cd48c81350bdc`；实现代码完成后须按 `Task Changes` 刷新 `changedFiles` 与 `changeSetDigest` 并重跑 `Task ReviewImpact`）。
  5. `07_design_review.md`：**已落盘最终通过报告**（独立只读 subagent `adf7f939-edd4-43ec-8d55-dcb95561e16b`，结论 `PASS_WITH_WARNINGS`，0 BLOCKER / 0 MAJOR / 1 MINOR / 5 INFO，规范化 SHA-256 与当前 `06_design_contract.md` 完全匹配）。
  6. `05_test_plan.md` / `05_test_coverage.json` / 生产源码与测试源码：**尚未开始写入**（零脏代码，干净断点）。

---

## 二、 接管 Agent 续跑标准动作清单（Step-by-Step，全自动无需再设人工审批点）

接管 Agent 进入工作区后，请严格按以下顺序推进（不要修改已批准的 `01_server_rules.md` 与 `06_design_contract.md`）：

1. **接管任务写锁**：
   ```powershell
   pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Discover -Feature 'ArchitectureGuardPlatform' -TaskId 'phase1-compile-and-runtime-guards'
   pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Resume -Feature 'ArchitectureGuardPlatform' -TaskId 'phase1-compile-and-runtime-guards' -Agent <你的AGENT标识> -NativeSessionId <你的会话ID>
   ```

2. **`quality-assurance(PLAN)` -> `test-plan-auditor`（测试计划与覆盖矩阵）**：
   - 按 `quality-assurance/SKILL.md` 编制 `.ai-specs/features/ArchitectureGuardPlatform/05_test_plan.md`（每个 `TC-*` 必须带 `<!-- meta: {...} -->` HTML 注释元数据）；
   - **机器硬门禁必含项（对齐 `04_change_impact.json`）**：
     - 覆盖全部 `BR-01`~`BR-05`、`EX-01`~`EX-05`、`AC-01`~`AC-04`、`DC-01`~`DC-10`、`DR-01`~`DR-06`、`TW-01`~`TW-05`、`INV-*`（4 条）；
     - 覆盖 `04.entryPoints` 全部 19 个入口、`04.behaviorVariants` 全部 `INTENTIONAL_DIFF` 键及代表 `IDENTICAL_TO_LEGACY` 键、8/8 `lifecycleFacets`；
     - 必须包含 `04_change_impact.json` 要求的 `TC-AGP-06`（`PRODUCTION`/`PRESSURE` 短路回归）与 `TC-AGP-07`（旧分发代表协议表征回归）：其中 `TC-AGP-07` 必须标记 `testTypes` 含 `CHARACTERIZATION`、`bypassesPriorQuery: true`、非 `N_A` 的 `assertions.persistenceColdReload`（含 `coldReloadEntity`），且其路径 A 载体测试方法体内必须字面出现 `variantKeys`/`entryPointIds` 及 `CborSnappyUtil.decompress(...)` 冷重载调用；
   - 运行 `pwsh -NoProfile -File ./.ai-sop/scripts/workflow-state.ps1 -Operation SyncCoverage -Path '.ai-specs/features/ArchitectureGuardPlatform/05_test_coverage.json'` 生成并补全覆盖 JSON（严禁从空文件手写，禁止残留 `__TODO__`）；
   - 派发独立只读 `test-plan-auditor` 审计 `05_test_plan.md` 与 `05_test_coverage.json` 至返回 `TEST_PLAN_AUDIT_PASSED`。

3. **`superpowers:writing-plans` -> `superpowers:subagent-driven-development`（实现与双内审闭环）**：
   - 遵循 `superpowers-adapter.md`「writing-plans Task 粒度」与 `LEGACY_EXTENSION` 顺序：
     - **首 Task**：先在当前未改生产代码的基线上写好并跑绿旧行为表征测试（`TC-AGP-07`，锁住 `ShopItemListRequest_15000001`/`ShopItemBuyRequest_15000003`/`GuildDonateRequest_40000067`/`MailListRequest_12000001` 跨天不先查直写与 `CborSnappyUtil.decompress` 冷重载）；
     - **每个 Task 严格遵守「先编译通过再内审」铁律**：`implementation-engine` 返回【编译证据】（`command` + `exitCode=0` + 成功摘录）→ 再派独立 `implementation-auditor` + `logic-auditor`（内审 prompt 必须粘贴编译证据）；任何修改后原内审 PASS 作废，须再编再审；
     - 实现代码须 100% 遵守 `.ai-workspace/context/coding-style.md`（零 `import static`、零违规时钟、每个 `catch` 至少 `log.warn(..., e)` 传异常对象、全中文注释无 AI 水印）。

4. **全量验证、覆盖绑定、收尾审查与 `Task Complete`**：
   - 实现完成后用 `Task -Operation Changes` 获取真实 `changedFiles` 与 `changeSetDigest` 回填 `04_change_impact.json`，执行 `Task -Operation ReviewImpact` 与 `ValidateChangeImpact -TaskId phase1-compile-and-runtime-guards`；
   - 执行 `Task -Operation SetCaseScope` 登记全部必测 `CaseIds`（含 `TC-AGP-06`、`TC-AGP-07` 等）；
   - 通过 `Task -Operation Run` 依次留证全部 8 个关键 Profile（注意 `game/pom.xml` 新增 `-Dserver.run.mode=TEST` 须实测回归 `state-integrity` 与 `first-charge-calibration`！）：
     1. `compile`
     2. `compile-tests`
     3. `arch-guard`（经 `.ai-workspace/scripts/run-arch-guard.ps1` 先全量编译再跑 `ArchitectureGuardSuiteTest,RuntimeArchitectureGuardTest`）
     4. `module-acceptance-platform`
     5. `state-integrity`
     6. `first-charge-calibration`
     7. `workspace-syntax`
     8. `workspace-contract`
   - 跑 `workflow-state.ps1 -Operation ValidateTestCoverage -Path '.ai-specs/features/ArchitectureGuardPlatform/05_test_coverage.json' -TaskId phase1-compile-and-runtime-guards` 确认 `VALID`；
   - 派发 `superpowers:requesting-code-review` 整体收尾审查（附 `04.entryPoints` 协议追踪表）；
   - 执行 `Task -Operation Complete`。

---

## 三、 第 3 版定稿关键实现防坑备忘（务必带入 `writing-plans` 与 `implementation-engine`！）

### 1. 第 3 版 `07_design_review.md` 遗留的 1 条 `MINOR` + 5 条 `INFO` 实现注意点（强烈建议 100% 落地）
- **`MINOR-1`（关键！防早退漏采集）**：`game/src/main/java/cn/game/games/net/client/GameClient.java` 第 182–186 行在 `ACTIVE_CAPTURE.get()` 命中且 `!session.isMirrorToRealClient()` 时会直接 `return true` 提前返回！**必须将 `RequestInvariantAuditor.recordOutboundPacket(...)` 置于 `if (!ServerContext.getInstance().getRunMode().isProduction())` 顶部、`if (!session.isMirrorToRealClient()) { return true; }` 之前**，否则 `ProtocolSimulationService` 与 `ModuleAcceptanceEngine` 默认模式下将漏记 `session.lastErrorCode`、`RewardPush` 抵扣及业务 `Response`！
- **`INFO-1`**：`ServerContext#setRunMode` 在 `mode.trim()` 后增加 `!mode.isBlank()` 判定再调 `RunMode.valueOf(...)`，防空白字符串抛 `IllegalArgumentException`。
- **`INFO-2`**：`ProtocolSimulationService#invoke` 邮箱回调 lambda 记录 `invariantError` 时仅在 `invariantError == null` 时赋值以保留首个根因（若 `beforeSnapshot` 已触发不变量错误可跳过 `dispatcher.dispatch`）。
- **`INFO-3`**：`PersistenceAuditSnapshotter` 实现 `depth >= 1` 的 `java.`/`javax.`/`sun.`/`jdk.` 不透明包过滤时，务必先处理 `Date`/`UUID`/`TemporalAccessor`/`AtomicBoolean`/`Optional` 值类型再落入 `<opaque:...>` 兜底。
- **`INFO-4`**：若实现期直接编辑了 `PlayerInspectService#inspectSnapshot`，收尾刷新 `04_change_impact.json` 时同步补入 `changedSymbols`。
- **`INFO-5`**：`game/pom.xml` 配置全局 `<argLine>-XX:+EnableDynamicAgentLoading -Djdk.attach.allowAttachSelf=true -Dserver.run.mode=TEST</argLine>` 后，须按 `TW-05` 实测回归全部受影响 Profile（含 `state-integrity`、`first-charge-calibration`、`module-acceptance-platform`）。

### 2. 已锁定的核心架构约束（严禁实现期回退）
1. **双域持久化快照与 14 项冻结白名单（`DC-08`）**：
   - 全仓 59 个 `BasePlayerModule` 子类已穷尽扫描，主表 CBOR 域在 `depth == 0` 强制包含子类 `transient`/`@JsonIgnore` 字段，仅排除 `(a)` 异步/框架句柄、` (b)` `@Deprecated + @JsonIgnore`、`(c)` 备案 `@ArchitectureGuardExempt` 与 14 项 `LEGACY_TRANSIENT_RUNTIME_FIELDS`（`AbstractItemNoStackModule#id_items`、`BattleModule` 5 字段、`FriendModule#myApplications`、`GinsengTreeModule#fruitTimer`、`LimitedTimeGiftModule#limitedTimeGiftCheck`、`MoneyRecoverModule#timerTask`、`OfflineBattleModule` 3 字段、`QuestModule#challenges`）、`(d)` 6 个独立表字段；
   - `depth >= 1` 嵌套对象统一执行 `MAX_DEPTH = 8`、`IdentityHashMap` 祖先链环检测、`MAX_ELEMENTS = 200` 确定性排序切片、且跳过 `transient`/`@JsonIgnore`（护住 `PlayerActivityManager#player` 与 `Mail#attachmentList`）；
   - 独立分表域按 `defaultDbMapperClass()` 对应 `Mapper` 精准核验 `DAO` 写意图（混合模块零误杀）。
2. **字节码串行域织入与基类 7 框架字段跳过（`DC-05`）**：
   - `ModuleFieldAccessTransformer` 严禁调 `Class.forName`（改用 `ClassLoader#getResource`，返回 `null` 缓存为 `UNKNOWN` 返回 `false`），跳过 `BasePlayerModule` 本体、`<init>`、`<clinit>`、`ACC_BRIDGE`，**必须织入 `ACC_SYNTHETIC` 的 `lambda$*`**，并沿父类链解析字段实际声明类完整跳过 `BasePlayerModule` 全部 7 个基类框架字段（`log`/`player`/`playerId`/`defaultDbMapperClass`/`defaultSelectMethodName`/`tableCount`/`initial`）；
   - `ModuleMailboxGuardInstaller` 用 `synchronized (INSTALL_LOCK)` + `volatile` 门闩防并发半初始化，`retransformClasses` 前逐类 `inst.isModifiableClass(clazz)` 并 `try/catch` 隔离单类异常；`game.guard.enforcement=WARN_ONLY` 绝不降级非生产态 `PUTFIELD` 硬阻断。
3. **奖励守恒与五大边界零盲区防吞（`DC-09`、`DC-10`）**：
   - `GameClient#sendProtocol` 对非零 `errorCode`（含 `PlayerErrorPush_01000099`）先记 `session.setLastErrorCode(errorCode)`；`RewardPush_55000501`/`RewardShowPush_55002501` 仅在 `eventDispatchDepth == 0` 抵扣 `unnotifiedDirectLedger`；
   - `ArchitectureInvariantError` 五大边界防吞全覆盖：`BaseHandler`/`GameBaseHandler`、`MailboxProcessor#processTask`（禁重试）、`ProtocolSimulationService#invoke`（`completeExceptionally` + 跳过 `finally` `complete` + `ExecutionException` 解包重抛）与 `#invokeConcurrent`（`AtomicReference` 回抛）及 `#captureSnapshotSafe`、`AcceptanceContext`/`ModuleAcceptanceEngine`、`Player#handleFail`（护住 `GuildHandler` 10 处 `catch (Throwable)`）及 `FuncModule#gmUnlockAllFuncs`。
