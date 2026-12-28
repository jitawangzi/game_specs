# 服务端业务与平台规则：`StatefulPropertyPlatform`（零缺陷质量铁笼 — 第三阶段：基于 JDK 25 的有状态属性测试基座、极简影子参考模型、内置环境恶魔动作与自动路径坍缩引擎）

> **功能定位与架构背景**：
> - 在第一阶段 `ArchitectureGuardPlatform`（编译期字节码红线 + `ScopedValue` 串行域越界织入 + 七段请求持久化/奖励对账）与第二阶段 `CleanRoomMutationPlatform`（三表结构化设计契约 + 物理净室双盲隔离 + JDK 25 内存热变异反证）基础上，推进零缺陷黑盒交付路线图**第三阶段**改造。
> - 补齐固定剧本 `CONTRACT` 与单步重置 `MATRIX_SCAN` 之间的**“长序列状态组合爆炸”盲区**（例如：`买满限购 → 跨 00:00 自然日但未跨 05:00 业务日 → 不调查询直接调写接口 → 刷盘冷重载 → 断线重登 → 协议重发`）。
> - 延续一、二阶段**零新增第三方 Maven 依赖**、**零生产打包侵入**路线，基于 JDK 25 + JUnit 5 构建对齐 `jqwik ActionChain` 语义的有状态属性测试引擎与 `PlayerStatefulTestBase` 基座，让 AI 开发新状态型业务模块时仅需编写 50~80 行极简影子参考模型即可发动数百至上千组长序列随机轰炸，并在捕获深层状态 Bug 时自动 Shrink（路径坍缩）为最短 2~5 步确定性必现反例。

---

## 1. 业务与平台需求（BR-*）

### BR-01 零依赖确定性有状态属性测试引擎（Stateful PBT Engine）
1. **可重放确定性伪随机驱动（`DeterministicRng` & `StatefulRunConfig`）**：
   - 使用独立 64 位确定性 PRNG（SplitMix64），由单一 `masterSeed` 派生每组试验的 `trialSeed`，严禁依赖墙钟随机或 `ThreadLocalRandom`；
   - 支持通过系统属性 `-Dstateful.pbt.seed=<long>`、`-Dstateful.pbt.tries=<int>`、`-Dstateful.pbt.maxSteps=<int>`、`-Dstateful.pbt.maxShrinkAttempts=<int>` 在开启 `honorSystemPropertyOverrides(true)` 时覆盖执行规模，传入精确 `seed` 时自动切入单次确定性重放模式，100% 复现历史失败链路。
2. **动作生成器与具体可重放动作分离（`StatefulActionFactory` / `StatefulAction`）**：
   - 每个动作实例携带当步生成的具体不可变参数、动作类型（`ActionKind`）、前置条件（`canApply(model)`）、对真实被测系统的执行逻辑（`applyToSut`）以及对影子模型的同步状态迁移与预期裁决（`applyToModelAndVerifyOutcome`）；
   - 每执行一步（不论业务动作还是环境恶魔动作），引擎均强制执行三层校验：① 当步执行结果/错误码对账；② 真实系统状态快照与影子模型快照等价校验（Differential Oracle）；③ 全部已注册全局业务守恒不变量（`ShadowInvariant`）核验；
   - 每组试验收尾支持默认开启最终一次冷重载等价校验（`verifyFinalColdReload`），确保即使随机链未抽中冷重载动作也能验证最终持久化闭环。

### BR-02 多阶段确定性自动路径坍缩（Delta-Debugging `SequenceShrinker`）
1. **将 30~50 步随机失败链自动压缩为最短必现反例**：
   - 当某组试验在第 `k` 步触发断言失败、影子状态偏差、不变量违背或第一阶段 `ArchitectureInvariantError` 时，自动启动 `SequenceShrinker`：
     1. **前缀截断**：立刻截断失败点之后的所有冗余动作；
     2. **Delta-Debugging（`ddmin`）分块删除**：二分/分块成批删减无关动作，在 $O(\log n)$ 次重放内快速逼近核心故障序列；
     3. **逐项逆向精简**：从后向前尝试删除每一个剩余单步并从零重放验证，收敛至任意删一步即不再失败的极小序列；
     4. **动作参数坍缩（可选）**：对声明了 `shrinkCandidates()` 的动作尝试更简单的参数值（如将大额购买数坍缩为临界值 `1`）。
2. **严格有界预算与真实重放确认**：
   - 坍缩受 `maxShrinkAttempts`（默认 `200`）严格限制，防死循环或长耗时；
   - 最终输出的 `StatefulFailureReport` 必须经过一次从干净初始态出发的完整重放确认，清晰列出 `masterSeed`、`failingTrialSeed`、原始步数、坍缩后步数、故障阶段、最短步骤清单以及一键复现命令提示。

### BR-03 本服游戏状态机测试基座（`PlayerStatefulTestBase` & `PlayerStatefulContext`）与内置环境恶魔动作
1. **统一沙盒生命周期与第一阶段运行时守卫全链路联动**：
   - 封装 `PlayerStatefulTestBase<M extends ShadowModel>` 与 `PlayerStatefulContext`，自动完成轻量静态初始化（`RunMode.TEST`、`ClassManager`、`ManagerHelper`、`ServerEventBus`、`InProcessAcceptanceKit.ensureIdUtilInitialized`）并激活第一阶段 `ModuleMailboxGuardInstaller.installIfEligible()`；
   - 每组试验在隔离沙盒玩家号段（`>= 900_000_000_000L`）独立创建并绑定 `VirtualGameClient`，固定虚拟时钟起点（默认本地时区 `2026-06-15 10:00:00` 避免受宿主运行时刻影响），在 `finally` 中无条件恢复调用前的 `DateUtil` 偏移、`Rnd` 受控随机快照与沙盒静音标记（调用前默认未设偏移与非受控随机时归零/复位非受控），并调用 `SandboxExecutionGuard.releaseSandboxPlayer(...)` 释放沙盒玩家。
2. **六类开箱即用的游戏服内置“环境恶魔动作（Built-in Evil Actions）”**：
   - **跨 `00:00` 自然日（双变体）**：① **懒重置变体（Lazy）**：仅推进 `DateUtil` 越过下一个 `00:00`，**故意不触发** `PlayerHelper.refreshDay`，逼迫后续直接写协议验证无查询自愈重置；② **事件变体（WithEvent）**：推进越过 `00:00` 后触发 `PlayerHelper.refreshDay(player)`（派发 `EventTypeEnum.NewDay`）；
   - **跨 `05:00` 业务日（双变体）**：① **懒重置变体（Lazy）**：推进 `DateUtil` 越过下一个 `05:00` 且不调刷新；② **事件变体（WithEvent）**：推进越过 `05:00` 并触发 `PlayerHelper.refreshFiveDay(player)`（派发 `EventTypeEnum.NewDay5`）；
   - **精准边界毫秒推进（Boundary Millis）**：针对模块声明的关键时间戳（如活动结束时间、礼包过期时间 `T`），跳转至 `T - 500ms`（为偏移型非冻结 `DateUtil` 留墙钟量化余量防假红）、`T`（偏移型时钟下为尽力精确对齐）、`T + 1ms`，专门打击 `<` 与 `<=` 差一错误；
   - **刷盘冷重载替换内存（Flush & Cold Reload）**：严格复刻 `PlayerDataSnapshot` 捕获逻辑与 `CborSnappyUtil.compress` → `decompress` 往返，销毁原 `Player` 内存对象并从冷读字节流构造全新 `Player` 实例重新注册至 `PlayerManager` 与 `GameClientManager`（支持业务模块与测试夹具扩展冷重载钩子）；
   - **模拟断线重登（Disconnect & Relogin）**：模拟离线标记 + 重连，在玩家邮箱与 `PlayerWriteGuard` 内依次执行 `PlayerHelper.refresh(player)`、派发 `EventTypeEnum.LoginStart` / `LoginFinish` / `LoginSuccess` 并回调各模块 `onLogin()`；
   - **连续重发上一条业务协议（Replay Last Protocol）**：原样重放最近一次捕获的业务请求（`msgId + payload`），集中打击重复领奖、超限购买与非幂等状态推进。
3. **极简影子参考模型（`ShadowModel`）低代码接入**：
   - 业务测试子类仅需实现 4 个核心覆写方法（创建极简影子模型、提取被测状态快照、注册业务动作、注册守恒不变量），即可自动获得全部环境恶魔动作、逐步差分对账、路径坍缩与种子复现能力。

### BR-04 真实业务模块示范与一、二阶段铁笼协同
1. **真实生产业务模块长序列实战验证（单品类示范）**：
   - 在 `StatefulPropertyPlatformTest` 中基于 `PlayerStatefulTestBase` 接入真实宿主商店模块（`ShopHandler` `0x15` 购买与列表查询 + `ShopModule`），使用约 70 行极简影子模型针对单一固定可计数发奖的常规限购商品执行多组长序列随机轰炸（覆盖限购拦截、货币不足拦截、发奖物品增量守恒、跨 `00:00`/`05:00` 刷新、CBOR 冷重载、重登与协议重发），在第一阶段 `FAIL_FAST` 守卫激活下 100% 绿灯通过（作为低代码接入范式示范，全商店多态配表覆盖仍由 `ShopAcceptanceSuite` `MATRIX_SCAN` 负责）。
2. **与第二阶段内存热变异门禁（`mutation-gate`）无缝协同**：
   - 因为基座原生运行于标准 JUnit 5 `@Test` 生命周期且无额外 TestEngine 依赖，第二阶段 `InJvmMutationEngine` + `JUnit5ProbeRunner` 可直接将基于 `PlayerStatefulTestBase` 编写的状态机属性测试作为变异反证探针，精准杀死边界翻转、扣费剥离与持久化/重置剥离等变异体。

### BR-05 SOP `stateful-pbt` 验证入口与 L3 知识/技能闭环
1. **SOP 命名 Profile 与靶向/种子重放脚本**：
   - 新增 `.ai-workspace/scripts/run-stateful-pbt.ps1`、`.ai-workspace/context/test-suites/stateful-pbt.json` 并在 `.ai-workspace/context/verification-commands.json` 注册 `stateful-pbt` Profile；
   - 无参模式执行 `StatefulPropertyPlatformTest` 全量平台与真实模块回归；支持传 `-TestClass <类名> [-Tries N] [-MaxSteps M] [-Seed S] [-MaxShrinkAttempts K] [-ExpectedTestsFile <JSON>]` 供开发或 AI 一键重放任意模块的失败种子或加压长序列轰炸。
2. **L3 自建技能与知识文档同步**：
   - 新增 `.ai-workspace/skills/stateful-pbt-tester/SKILL.md`（经 `ai-sop.ps1 Update` 投影），并同步更新 `project-tooling.md`、`state-integrity-testing.md`、`context/README.md`、`feature-acceptance-gate/SKILL.md` 与 `clean-room-test-generator/SKILL.md`。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 零生产侵入与 `PRODUCTION`/`PRESSURE` 硬短路**：
  - 全部 Java 源码归属 `game/src/test/java/cn/game/games/core/guard/stateful/`，不打入生产 `game.jar`，不修改任何生产类、`.proto` 或 `pom.xml` 依赖；若在 `RunMode.PRODUCTION` 或 `PRESSURE` 下调用 `StatefulPropertyEngine`，首行立即抛出 `IllegalStateException`。
- **EX-02 零有效动作与空配置 Fail-Closed 保护**：
  - 若动作注册表为空、或某组试验因前置条件全假导致实际执行有效步数为 `0`，引擎必须立即抛出 `IllegalStateException` 阻断，杜绝“0 步空转假绿灯”。
- **EX-03 跨试验与失败场景的全局环境零污染保证**：
  - 任何试验无论成功、失败还是坍缩中途抛错，`finally` 必须恢复 `DateUtil` 虚拟时钟偏移、`Rnd` 可控随机源、沙盒静默标记并销毁沙盒 `Player` 对象，避免污染同 JVM 后续测试。
- **EX-04 第一阶段 `ArchitectureInvariantError` 透传与坍缩兼容**：
  - 若某步序列触发了第一阶段 `ArchitectureInvariantError`（如跨线程写越界、未持久化脏字段、奖励回包账本不守恒），引擎严禁吞没，必须将其作为 `ARCH_GUARD_ERROR` 故障交给 `SequenceShrinker` 坍缩出最短复现路径并原样保留异常链。

---

## 3. 验收标准（AC-*）

- **AC-01 自动路径坍缩与 64-bit 种子 100% 确定性复现验证**：
  - 构造仅在特定多步序列（如 3~4 步组合）下才爆发的深层状态缺陷，在 30~40 步随机链中自动捕获后，坍缩结果步数须显著收缩（`<= 4` 步），且持报告输出的 `failingTrialSeed` 重放可 100% 稳定复现同一故障。
- **AC-02 五类游戏服经典复杂状态 Bug 注入自动捕获校准**：
  - 分别注入：① `transient` 未持久化字段漏存；② `00:00` 自然日与 `05:00` 业务日口径混用；③ 跨天未调查询直接调写接口的懒重置遗漏；④ 活动截止边界毫秒 `<` vs `<=` 差一错误；⑤ 协议连续重发导致的重复发奖/超额购买；验证内置恶魔动作与影子对账 100% 精准捕获并坍缩。
- **AC-03 真实宿主 `Player` 冷重载与重登生命周期验证**：
  - 验证 `PlayerStatefulContext#flushAndColdReload()` 经真实 `CborSnappyUtil.compress`/`decompress` 替换 `PlayerManager` 中的 `Player` 实例（`reloaded != oldPlayer`）且数据完整保留；验证 `simulateDisconnectAndRelogin()` 完整触发 `refresh`、`LoginFinish` 与 `onLogin()` 且在 `FAIL_FAST` 架构守卫下零误报。
- **AC-04 真实宿主业务模块（`Shop` `0x15`）长序列有状态属性测试实战通过**：
  - 真实 `ShopHandler` + `ShopModule` 在启用全部内置恶魔动作与资产/限购守恒不变量下，完成多组长序列随机轰炸并 100% 绿灯通过。
- **AC-05 第二阶段变异门禁协同与全量 SOP Profile 绿灯**：
  - 基于 `PlayerStatefulTestBase` 编写的属性测试可直接驱动第二阶段 `InJvmMutationEngine` 杀死目标类的边界、扣费与持久化变异体；`compile`、`compile-tests`、`stateful-pbt`、`arch-guard`、`mutation-gate`、`module-acceptance-platform`、`workspace-syntax`、`workspace-contract`、`workspace-script-tests` 全部通过。
