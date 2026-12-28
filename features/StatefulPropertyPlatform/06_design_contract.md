# 技术设计契约：`StatefulPropertyPlatform`（零缺陷质量铁笼 — 第三阶段：基于 JDK 25 的有状态属性测试基座 `PlayerStatefulTestBase`、极简影子参考模型、内置环境恶魔动作与自动路径坍缩引擎）

<!-- mutation-target: {"targetClasses":["cn.game.games.core.guard.stateful.SampleStatefulGiftModule"],"testClasses":["cn.game.games.core.guard.stateful.StatefulPropertyPlatformTest$MutationSynergyGiftStatefulFixture"],"acceptanceModuleIds":[],"minMutationScore":1.0,"enforceZeroCriticalSurvivors":true} -->

> **依据需求**：[01_server_rules.md](01_server_rules.md)（含 `BR-01`~`BR-05`、`EX-01`~`EX-04`、`AC-01`~`AC-05`）。  
> **架构边界**：严守只读治理层红线（不触碰 `.ai-sop/`、`.ai-stack/` 及客户端投影目录），**零生产代码修改、零新增外部 Maven 依赖**，在 `game/src/test/java/cn/game/games/core/guard/stateful/` 与 `.ai-workspace/` 无损叠加第三阶段有状态属性测试基础设施。  
> **自举变异契约说明**：本特性与第二阶段 `CleanRoomMutationPlatform` 同属平台自举测试（`targetClasses` 为 `src/test` 合成夹具 `SampleStatefulGiftModule`，非 `src/main` 生产业务类），`run-mutation-gate.ps1 -Feature StatefulPropertyPlatform` 按默认标准变异门禁模式运行（不传 `-RequireCleanRoom`），业务模块接入时再按需开启 `-RequireCleanRoom`。

---

## 一、 可执行结构化设计契约核心三表（本平台自举示范）

### 表 1：状态机转换矩阵（State Transition Matrix, `STM-*`）

| 编号 (`STM-*`) | 当前状态 | 触发动作 / 引擎阶段 | 前置条件与参数约束 | 目标状态 | 预期输出 / 错误阻断码 | 关联条款 |
|---|---|---|---|---|---|---|
| `STM-01` | `IDLE` | `StatefulPropertyEngine#run` 启动 | `RunMode` 非 `PRODUCTION`/`PRESSURE`；`tries >= 1`、`minSteps >= 1`、`maxSteps >= minSteps`；至少注册 1 个业务动作工厂 | `RUNNING_TRIALS` | 初始化 64-bit `masterSeed` 与第一阶段运行态守卫，进入多组试验循环 | `BR-01`, `EX-01` |
| `STM-02` | `IDLE` | `StatefulPropertyEngine#run` 启动 | `RunMode` 为 `PRODUCTION`/`PRESSURE`，或动作工厂列表为空 | `ABORTED` | 立即抛出 `IllegalStateException`（`PRODUCTION_MODE_FORBIDDEN` / `EMPTY_ACTION_REGISTRY`） | `EX-01`, `EX-02` |
| `STM-03` | `TRIAL_ACTIVE` | 执行单步业务动作或内置环境恶魔动作 | `action.canApply(model) == true`；`sutOutcome` 匹配模型预期、`extractSutState` 与 `model.snapshotState` 一致、所有 `ShadowInvariant` 通过 | `TRIAL_ACTIVE`（步数 `+1`） | 记入 `RecordedStep` 与动作分类覆盖计数，继续推进 | `BR-01`, `BR-03` |
| `STM-04` | `TRIAL_ACTIVE` | 任意步骤触发断言失败 / 状态偏差 / `ArchitectureInvariantError` | 捕获 `AssertionError`、`ArchitectureInvariantError` 或非预期运行时异常 | `SHRINKING` | 将当前 concrete action list 交由 `SequenceShrinker` 执行前缀截断 + `ddmin` 分块删除 + 逆向单步精简 + 参数坍缩 | `BR-02`, `EX-04` |
| `STM-05` | `SHRINKING` | `SequenceShrinker#shrink` 完成并重放确认 | 收缩后序列长度 `<=` 原始失败前缀长度且在全新 `(SUT, MODEL)` 环境中复现确认失败 | `FAILED_WITH_MINIMAL_REPRO` | 抛出 `StatefulPropertyAssertionError`，携带含 `failingTrialSeed` 与最短步骤清单的 `StatefulFailureReport` | `BR-02`, `AC-01` |
| `STM-06` | `TRIAL_ACTIVE` | `EVIL_FLUSH_AND_COLD_RELOAD` 触发 | 沙盒玩家处于活跃状态 | `TRIAL_ACTIVE`（`Player` 已被冷读新实例替换） | 经 `CborSnappyUtil.compress` → `decompress` 构造新 `Player` 写入 `PlayerManager`（`reloaded != old`），再校验状态等价与不变量 | `BR-03`, `AC-03` |
| `STM-07` | `TRIAL_ACTIVE` | 全组步数执行完成且最终冷重载校验通过 | 本组实际执行步数 `>= 1` 且无异常 | `TRIAL_CLEANUP` → `PASSED` | `finally` 复位 `DateUtil`/`Rnd` 并释放沙盒玩家；全部试验完成后返回 `StatefulPropertyReport` | `BR-01`, `EX-03` |

### 表 2：全局业务守恒不变量清单（Global Conservation Invariants, `INV-*`）

| 不变量 ID (`INV-*`) | 守恒域 | 数学恒等式 / 永真谓词 | 观测与核验入口 | 违背判定级别 |
|---|---|---|---|---|
| `INV-01` | 确定性重放守恒 | 给定相同 `trialSeed` 与相同动作工厂集合，两次独立运行产生的动作序列、虚拟时钟推进轨迹与最终状态结论 `100%` 逐位一致 | `DeterministicRng` + `StatefulPropertyEngine` 种子重放断言 | `FATAL` |
| `INV-02` | 路径坍缩有效性守恒 | 坍缩产物满足：$1 \le |\text{shrunkSteps}| \le |\text{originalPrefix}|$，且从全新干净状态重放 `shrunkSteps` 必然触发失败 | `SequenceShrinker#shrink` 终态重放确认 | `FATAL` |
| `INV-03` | 全局环境零残留守恒 | 任意单次试验或坍缩重放退出后：`DateUtil` 偏移、`Rnd` 受控随机源与沙盒静音标记均恢复为调用前快照（调用前默认未设偏移与非受控随机时归零/复位非受控），且沙盒玩家已从 `PlayerManager` 与 `GameClientManager` 彻底移除 | `PlayerStatefulContext#close` `finally` 清理与回归断言 | `FATAL` |
| `INV-04` | 业务差分与持久化守恒 | 在每一步之后均成立：$\text{extractSutState}(\text{SUT}) == \text{model.snapshotState}() \land \forall I \in \text{Invariants}: I(\text{SUT}, \text{MODEL})$；冷重载前后业务可观测状态严格等价 | `StatefulPropertyEngine` 逐步核验 + `EVIL_FLUSH_AND_COLD_RELOAD` | `FATAL` |

### 表 3：持久化与故障恢复语义声明表（Persistence & Failure Semantics, `PFS-*`）

| 编号 (`PFS-*`) | 持久化 / 状态单元 | 存储与生命周期模式 | 跨周期口径 | 查询 / 扫描副作用约束 | 超时 / 异常窗口恢复语义 | 验证方式 |
|---|---|---|---|---|---|---|
| `PFS-01` | 生产业务代码与数据库 | **零生产侵入、零数据库写入**（全部测试代码位于 `game/src/test/java/cn/game/games/core/guard/stateful/`，沙盒玩家 ID `>= 900_000_000_000L` 自动被 `SandboxExecutionGuard` 旁路所有 DAO 写库） | `N/A` | `RunMode.PRODUCTION` / `PRESSURE` 首行短路拒绝执行 | 异常时由 `finally` 释放沙盒角色与虚拟时钟，绝不污染其他测试 | `arch-guard` + `stateful-pbt` 回归 |
| `PFS-02` | 沙盒玩家 CBOR+Snappy 内存冷重载快照 | 进程内复刻 `PlayerDataSnapshot` 字段复制与 `CborSnappyUtil.compress` → `decompress` 全模块图冷反序列化，替换 `PlayerManager` 中的 `Player` 实例 | 同时覆盖 `00:00` 自然日（`DateUtil.getDay()` / `NewDay`）与 `05:00` 业务日（`refreshFiveDay` / `NewDay5`）以及精准边界毫秒 | 严禁遗留旧 `Player` 定时器或旧 `VirtualGameClient` 连接 | 冷重载失败或触发 `ArchitectureInvariantError` 时立即暴露并进入坍缩归因 | `TC-SPT-02` + `TC-SPT-03` + `TC-SPT-04` |

---

## 二、 架构分层、能力复用与变更文件清单

### 1. 既有能力复用映射

| 能力领域 | 复用的既有组件 | 复用方式 |
|---|---|---|
| 虚拟时钟与可控随机源 | `DateUtil`（`setTimeOffsetMillis` / `resetTimeOffset` / `getDay` / `getDayCustom`）、`Rnd`（`setControlledRandomSeed` / `resetControlledRandom`） | `PlayerStatefulContext` 锚定确定性本地初始时间戳（默认 `2026-06-15 10:00:00`），按需精准跳越 `00:00`、`05:00` 与 `T ± 1ms` 边界，试验结束无条件还原调用前快照。 |
| 协议分发与沙盒隔离 | `InProcessAcceptanceKit`、`SandboxExecutionGuard`、`ConditionSatisfier`、`CostProvisioner`、`VirtualGameClient` | 业务协议统一走 `InProcessAcceptanceKit.invokeProto` 并自动记录最近一次请求供 `EVIL_REPLAY_LAST_PROTOCOL` 重放；沙盒玩家号段与静音作用域确保零 DB/Redis 污染。 |
| 真实存档冷重载 | `CborSnappyUtil`、`PlayerData`、`Player#initPlayerModule`、`PlayerManager`、`MailboxExecutionScope` | 在 `ExemptionReason.SAVE_SNAPSHOT` / `INIT_AND_LOAD` 合规豁免域下执行与 `PlayerDataSnapshot` 等价的完整主表字段拷贝与模块图压缩/解压冷重建。 |
| 一/二阶段零缺陷底座协同 | `ModuleMailboxGuardInstaller`、`ArchitectureInvariantError`、`InJvmMutationEngine`、`JUnit5ProbeRunner` | 引擎启动即激活第一阶段 `FAIL_FAST` 串行域与持久化/奖励对账守卫；基座基于标准 JUnit 5 `@Test`，可直接被第二阶段内存热变异引擎作为探针驱动。 |

### 2. 新增与更新文件清单

#### A. 宿主主仓（`server.git`，全部位于 `game/src/test/java/cn/game/games/core/guard/stateful/`，零生产改动）
1. `ActionKind.java`：动作分类枚举（`BUSINESS` 与 6 类内置环境恶魔动作）。
2. `DeterministicRng.java`：64-bit SplitMix64 确定性伪随机数生成器（含权重抽取、区间取值、子流派生）。
3. `StatefulRunConfig.java`：不可变执行配置与 Builder（支持在 `honorSystemPropertyOverrides(true)` 时通过 `-Dstateful.pbt.tries/maxSteps/seed/maxShrinkAttempts` 覆盖）。
4. `ActionOutcome.java`：单步动作执行结果（`errorCode`、`responseMap`、`skipped`、`summary`、`payload`）。
5. `StatefulAction.java`：不可变具体动作契约（支持 `canApply`、`applyToSut`、`applyToModelAndVerifyOutcome`、`shrinkCandidates`）。
6. `StatefulActionFactory.java`：动作生成器与权重注册项（`ActionRegistry`）。
7. `ShadowModel.java`：极简影子参考模型接口（含时钟推进、跨自然日/业务日刷新、冷重载与重登标准回调）。
8. `ShadowInvariant.java`：全局业务守恒不变量命名断言接口。
9. `RecordedStep.java`、`StatefulFailureReport.java`、`StatefulPropertyAssertionError.java`、`StatefulPropertyReport.java`：步骤轨迹、最短反例报告、断言异常与通过统计报告。
10. `SequenceShrinker.java`：四阶段确定性自动路径坍缩器（前缀截断 → `ddmin` 分块删除 → 逆向单步删除 → 动作参数坍缩）。
11. `StatefulPropertyEngine.java`：通用有状态属性测试驱动引擎（含 `RunMode` 阻断、零步防假绿、逐步三层校验、异常透传与坍缩编排）。
12. `PlayerStatefulContext.java`：游戏服沙盒玩家运行上下文（封装邮箱作用域执行、协议调用与重放缓冲、虚拟时钟单调推进、真 CBOR 冷重载替换 `PlayerManager` 实例与断线重登生命周期模拟）。
13. `PlayerStatefulTestBase.java`：面向业务模块的极简抽象测试基座（标注 `@Isolated`，内置全部 6 类环境恶魔动作注册开关、一次初始化引导、低代码模板方法）。
14. `SampleStatefulGiftModule.java` & `BuggyStatefulGiftModule.java`：纯净无缺陷限购礼包模块夹具（与顶部机读 `<!-- mutation-target -->` 统一收紧至 `minMutationScore = 1.0`、`0` 关键幸存者，Java 侧 `TC-SPT-05` 同步断言 `totalMutants >= 37` 且 `timedOutCount == 0`；`MutationClassFileTransformer.isCycleResetName` 补齐 `resetif` 及生产周期重置规则并精准放行双夹具类，`resetIfBusinessDayChanged` 调用点稳定生成 `CRITICAL` 级周期重置移除变异体，实测 `37/37` 全杀）与解耦的 6 模式缺陷注入校准子类。
15. `StatefulPropertyPlatformTest.java`：第三阶段平台核心 JUnit 5 回归套件（含 `TC-SPT-01`~`TC-SPT-08`：路径坍缩与种子确定性复现、5 类经典状态 Bug 注入自动捕获校准、真实 `Player` 冷重载与重登自检、真实宿主 `ShopHandler`/`ShopModule` 长序列属性测试实战（含余额不足拦截与奖励物品增量守恒）、第二阶段 `InJvmMutationEngine` 全类 `100%`（`37/37`）变异协同、`PRODUCTION`/零步 Fail-Closed 防护、首轮/二轮对抗审计全量加固回归，以及 `EX-04` 无条件确定性 `ArchitectureInvariantError` 穿透/坍缩保真与第三/四/五/六轮对抗审计全量加固回归）。

#### B. 第 3 层工作区知识与工具仓（`ai-workspace.git`）
1. `.ai-workspace/scripts/run-stateful-pbt.ps1` & `.ai-workspace/scripts/stateful-pbt.tests.ps1`：SOP `stateful-pbt` 验证脚本（支持无参平台自检与 `-TestClass/-Tries/-MaxSteps/-Seed/-MaxShrinkAttempts/-ExpectedTestsFile` 靶向重放模式）及脚本单测回归（已接入 `tooling.tests.ps1`）。
2. `.ai-workspace/context/test-suites/stateful-pbt.json`：`StatefulPropertyPlatformTest` 精确 8 方法零跳过核对清单。
3. `.ai-workspace/skills/stateful-pbt-tester/SKILL.md`：本服自建「有状态属性测试与影子参考模型专家」Skill 真源。
4. 更新 `.ai-workspace/context/verification-commands.json`、`.ai-workspace/context/project-tooling.md`、`.ai-workspace/context/state-integrity-testing.md`、`.ai-workspace/context/README.md`、`.ai-workspace/skills/feature-acceptance-gate/SKILL.md`、`.ai-workspace/skills/clean-room-test-generator/SKILL.md`。

#### C. 功能规格仓（`game_specs.git`）
1. `.ai-specs/features/StatefulPropertyPlatform/01_server_rules.md` & `06_design_contract.md`。
2. 更新 `.ai-specs/README.md` 功能索引。

---

## 三、 下游可验证技术契约条款（`DC-*` / `DR-*` / `TW-*`）

- **DC-01 确定性时钟锚定与跨天口径契约（依据：`BR-01`, `BR-03`, `INV-01`）**：
  - `PlayerStatefulContext` 每次初始化新试验时，以固定本地时间锚点 `baseClockEpochMillis` 计算初始虚拟时钟偏移，并通过“每步推进前记录当前 `targetVirtualEpochMillis` → 写入 `DateUtil.setTimeOffsetMillis(targetVirtualEpochMillis - wallClockNow)`”的方式保证无论测试执行耗时几毫秒还是几秒，每次动作看到的虚拟日期、自然日（`DateUtil.getDay()`）与业务日（`DateUtil.getDayCustom()`）在相同 `seed` 下 100% 一致。
- **DC-02 真实 `Player` 冷重载与扩展夹具模块兼容契约（依据：`BR-03`, `PFS-02`, `AC-03`）**：
  - `PlayerStatefulContext#flushAndColdReload()` 复制 `PlayerData` 全量字段并用 `CborSnappyUtil.compress(player.getModules())` 生成二进制模块快照，经 `new Player(reloadedData)` 完整重建所有正式模块；对于未扫描进入 `Player.allModuleClass` 的纯测试夹具 `BasePlayerModule`（如 `SampleStatefulGiftModule`），上下文提供 `registerExtraModule` / `getExtraModule` 同步随 `CborSnappyUtil.compress` → `decompress` 冷读往返，确保夹具模块的 `transient`/`@JsonIgnore` 漏存缺陷 100% 暴露。
- **DC-03 `SequenceShrinker` 等价性判据与有界收敛契约（依据：`BR-02`, `INV-02`, `AC-01`）**：
  - 坍缩重放时，若候选子序列在任意步触发相同类型的故障（`ArchitectureInvariantError` 匹配同 `invariantCode`，普通断言/业务异常匹配同故障大类与目标前缀），判定候选有效并继续收缩；每次评估严格计入 `shrinkEvaluations <= maxShrinkAttempts`，杜绝无限收缩。
- **DR-01 `PlayerHelper.refresh` 与 `LoginFinish` 在离线单测环境下的安全性（依据：`EX-03`, `AC-03`）**：
  - `simulateDisconnectAndRelogin()` 在沙盒静音与玩家邮箱作用域下依次触发 `PlayerHelper.refresh(player)`、`EventTypeEnum.LoginStart`、`EventTypeEnum.LoginFinish`、`EventTypeEnum.LoginSuccess` 与全模块 `BasePlayerModule#onLogin()`，跳过需要完整 Vert.x/Redis/BI 集群的 `setPeriodicTask` 定时保存注册与外部 `GameLogger.rolelogin` 上报，确保离线单测零副作用且忠实覆盖业务模块登录/重连事件处理器。
- **TW-01 SOP `stateful-pbt` 命名 Profile 与种子重放验证入口（依据：`BR-05`, `AC-05`）**：
  - `.ai-workspace/scripts/run-stateful-pbt.ps1` 无参执行全工程编译后运行 `StatefulPropertyPlatformTest` 并核对 `test-suites/stateful-pbt.json`；传 `-TestClass` / `-Seed` / `-Tries` / `-MaxSteps` 时透传 `-Dstateful.pbt.*` 系统属性至 `run-jvm-tests.ps1`，实现“发现失败 → 复制种子 → 一键 1 秒确定性复现修复”的零摩擦闭环。
