# Task 12 Logic Audit — CHARACTERIZATION 方法体 `CARAVAN_PVP` 字面量（4233d0b）

- **审计模式**: Mode C（commit `4233d0b` 仅测文件 +2）+ Mode E（从 `04.entryPoints` 对照 `TC-CARAVAN-PROTOCOL-JOURNEY` 载体方法体）
- **审计对象**: `src/test/game/caravanguard/TestCaravanGuardProtocols.java#testPersonalCaravanProtocolJourney`（`DevelopFormationConst` import + `Assert.assertEquals(DevelopFormationConst.PVPType.CARAVAN_PVP.getType(), 6)`）
- **生产代码**: **未改**（符合派发「不改生产」）
- **编译证据**: 派发包 `exitCode=0`，摘录 `BUILD SUCCESSFUL in 7s`。本轮只读未重跑编译
- **契约基线**: `00_workflow_state.json` `requirement`/`design` 均为 `APPROVED`；design sha256=`2fe1ff692c8e4f64cdc6e652877028d831718464e47eabfc99ccf21ada3dc2a6`（与 `07_design_review.md` 审查对象一致；本轮未重算 SHA）
- **专项扩展**: 已启用 `.ai-workspace/context/logic-audit-game-server.md`；已 Read `coding-style.md` / `business-logic-pattern.md` / `project-summary.md`（context-meta expiresAt 2026-11，未过期）
- **`[AUDIT-EXEMPT]`**: 未命中
- **typeKey**: `CARAVAN_PVP`（`04.behaviorVariants` `INTENTIONAL_DIFF`）；代表旧键本 commit 不复走
- **结论**: **PASS_WITH_WARNINGS**（skill 等价 `PASS_WITH_RISKS`；无 BLOCKER/MAJOR；本 diff 无 QA 前必修项）
- **路由建议**: `QA_VERIFY`

## 逻辑契约摘要（本 commit）

| 项 | 预期 |
|---|---|
| 任务 | `TC-CARAVAN-PROTOCOL-JOURNEY` 为 CHARACTERIZATION，方法体须出现 `variantKeys` 字面量 `CARAVAN_PVP`，且冷重载仍断言 `caravan_player`/`caravan_car` |
| 输入 | 无新协议入参；断言读取 `PVPType.CARAVAN_PVP.getType()` |
| 输出 | 与 `DevelopFormationConst.PVPType.CARAVAN_PVP(6, …)` 对齐：数值为 6 |
| 状态/持久化 | **不**改变主链：仍 `reloadFresh("caravan_player")` / `reloadFresh("caravan_car")` 后再打战报入口 |
| 副作用 | 无生产写路径 |

## 方法 / 分支清单（主审方法）

| 步骤 | 分支 | 返回 / 状态 |
|---|---|---|
| `call("CARAVAN_GET_INFO")` | 成功 | `result=1`，有 `slots` |
| `callWrite(REFRESH/START)` | 非 fail | 发车得 `car_id` |
| 二次 GET_INFO | 运行中 | 无 `collected_items`；`car_info` 含 `original_rewards`/`remain_rewards` |
| `CARAVAN_GET_OPPONENTS` | 成功 | `guild_train` 键存在且值为 null |
| `CARAVAN_CLAIM_REWARD` | 成功 | `result=1`，槽 status=1 |
| 冷重载 | player/car | 槽 `STATUS_IDLE`；车 `STATUS_SETTLED` |
| **本 commit** | 常量锁 | `CARAVAN_PVP.getType()==6` |
| `CARAVAN_GET_BATTLE_LOGS` / replay 缺参 | 成功 / 2006 | 缺 `fight_id`→`ERROR_CODE_2006` |
| `helper.recoverPendingOperations(player, false)` | 登录补偿入口字面未走 `PlayerProcessImpl` | 直接 Helper |

**本方法不调用** `CARAVAN_ROB_OPPONENT` / `PVPSimulationHelper#doSomeFights`。夹具 `StubCaravanPvpAdapter#fightFromSnapshot` 本方法不可达。

## 协议追踪表（Mode E）

| entryPoint + typeKey | 样例 | bypass QUERY | 经过符号 | facetIds | 与旧切面 | 本 commit |
|---|---|---|---|---|---|---|
| `CARAVAN_GET_INFO` + `CARAVAN_PVP` | 种子 idle 槽 1 | 否（先 QUERY） | `ProtocolFixture.call` → `Action#getInfo` | QUERY/RESET/SERIALIZE | 新玩法入口 | 未改调用 |
| `CARAVAN_REFRESH_QUALITY` | `r1` seq=1 | 否 | `Action#refreshQuality` | VALIDATE/MUTATE | — | 未改 |
| `CARAVAN_START_ESCORT` | `r2` seq=2 | 否 | `Action#startEscort` | MUTATE/PERSIST/INIT | — | 未改 |
| `CARAVAN_GET_OPPONENTS` | fillBucket(2) | 否 | `Action#getOpponents` | QUERY | — | 未改 |
| `CARAVAN_CLAIM_REWARD` | 拨到期后领 | 否（本 Case `bypassesPriorQuery=false`） | `Action#claimReward` | MUTATE/PERSIST/SERIALIZE | — | 未改 |
| 冷重载 | `reloadFresh` | — | `CaravanProtocolTestFixture.reloadFresh` | PERSIST | — | 断言顺序未拆 |
| **字面量 `CARAVAN_PVP`** | `getType()` vs `6` | — | 枚举常量，**不进** `PVPFightHelper` | SERIALIZE（类型键登记） | 与 `军团乱斗_5` 数值隔离 | **新增** |
| `CARAVAN_GET_BATTLE_LOGS` | result=1 | 否 | `Action#getBattleLogs` | QUERY | — | 未改 |
| `CARAVAN_GET_BATTLE_REPLAY` | 无 fight_id | 否 | `Action#getBattleReplay` | VALIDATE | — | 未改 |
| login recover 声明入口 | `recoverPendingOperations(..., false)` | — | Helper 直调，非 `PlayerProcessImpl#loginPreBagSerialize` | COMPENSATE | — | 未改（PRE_EXISTING 映射缝） |
| `CARAVAN_ROB_OPPONENT` / `doSomeFights` | — | — | **本方法未走** | MUTATE/VALIDATE | INTENTIONAL_DIFF 战斗切面 | N/A（本 Case 非掠夺） |
| `ARENA_*` / `SC_*` | 竞技场_4 / 星际争霸_2 | StarCraft Case 另有 bypass | `TestCaravanPvpLegacyCharacterization` | 旧 IDENTICAL | 本 diff 无关 | 排除 |

缺表则 FAIL；上表已给。

## 行为影响穿透（Mode D 收窄到本 commit）

1. **Actual Inspected Scope**: `testPersonalCaravanProtocolJourney` 全文；`DevelopFormationConst.PVPType` `:107-114`（`CARAVAN_PVP(6,…)`）；`05_test_coverage.json` `TC-CARAVAN-PROTOCOL-JOURNEY`（`variantKeys=["CARAVAN_PVP"]`，`testTypes` 含 CHARACTERIZATION，`persistenceColdReload` 非 N_A）；`04.behaviorVariants` CARAVAN_PVP vs 竞技场_4/星际争霸_2；`ProtocolFixture.call/callWrite`；`StubCaravanPvpAdapter` 不可达性。
2. **Excluded With Reason**: 生产 Action/Helper 状态机（本 commit 零生产 diff）；掠夺租约/Receipt（`testRob*` 不在本 diff）；`PVE_0`/`盐场_3`/`军团乱斗_5`/`星战_1`（`04.excludedWithReason` / 抽样本为 Arena+StarCraft）。
3. **Behavior Delta Table**: 生产 8 切面 **无差**。测试层仅在冷重载后增加「`CARAVAN_PVP` 数值=6」锁。与 `INTENTIONAL_DIFF` 的快照战斗差 **不对齐本方法执行路径**（见 MINOR-1）。
4. **Unverified Blind Spots**: 机读门禁会因字面量通过，仍不能从本方法证明 `PVPFightHelper.initPVPAtkUnits` 走了 type=6；该切面仍依赖 `TestCaravanPvpSnapshot`（同类常量锁 + `CaravanPvpAdapter.fight`，且夹具可桩）。

## 维度结论

| 维度 | 结论 |
|---|---|
| 返回契约一致性 | PASS（未改回包字段语义） |
| 分支与边界 | PASS（本 diff 无新控制流） |
| 状态流转 | PASS（断言插在冷重载之后、战报之前，不改变状态推进顺序） |
| 链路闭环 | PASS（生产链路未动）；测试链路仍不闭合到公共 PVP 分发（MINOR-1，非本 diff 引入的生产错） |
| 幂等/补偿/重试 | N/A（本 diff） |
| 变量语义 | PASS（`getType()` 即枚举 `type` 字段，与 `6` 同义；JUnit4 `(expected, actual)` 为 `getType()` vs `6`，枚举改值会红） |
| 契约一致性 | PASS_WITH_RISKS：字面量满足 CHARACTERIZATION 方法体对 `variantKeys` 的机检；**不等于**证明新类型战斗分支 |
| 专项：IN_MEMORY_TEST_MIRAGE | PASS（冷重载 `reloadFresh` 仍在；新增断言不是用回包冒充落库） |
| 专项：测试入口误用 | PASS（未把 GM/JSP 接到生产） |
| 专项：查询懒重置未持久化 | N/A（本 diff 不改 GET_INFO 生产） |
| 专项：限购跨周期污染 | N/A |
| 专项：关键副作用非原子 | N/A |
| 其余专项模式 | N/A 或本 diff 未触及 |

## Brownfield 6 问（本 commit）

1. **零旁路**: N/A 生产。测试未绕过旧 PVP 金丝雀类。
2. **持久化闭环**: N/A 生产。表征仍冷读 Mongo 夹具实体。
3. **时间戳**: N/A。
4. **状态机 7 切面**: 生产未改。测试未覆盖 CARAVAN_PVP 战斗 VALIDATE/MUTATE。
5. **冷重载**: PASS（`caravan_player`/`caravan_car` 仍 `reloadFresh`）。
6. **防卫性双重**: N/A 本 Case `bypassesPriorQuery=false`；直写领奖不在本方法。

## 红队推演

1. **乱序直写**: 本方法仍先 GET_INFO。不在本 commit 范围。
2. **枚举数值被改成与旧类型碰撞**: `CARAVAN_PVP.getType()==6` 会失败。PASS（弱锁，有用）。
3. **仅加字面量、战斗仍走 Stub**: 本方法本来就不 fight。不引入新的中间态。PASS（生产）；测试证明力见 MINOR-1。

## 发现

### BLOCKER

无。

### MAJOR

无（本 commit 未改生产，未破坏冷重载，未把错误语义写进 Helper/Action）。

### MINOR-1 表征方法出现 `CARAVAN_PVP` 字面量，但未绑定 PVP 分发执行

- **级别**: MINOR
- **分类**: 契约一致性 / 可维护性
- **证据**: `TestCaravanGuardProtocols.java:110` `Assert.assertEquals(DevelopFormationConst.PVPType.CARAVAN_PVP.getType(), 6)`；同方法 `:70-118` 无 `CARAVAN_ROB_OPPONENT`、无 `fightFromSnapshot`。`DevelopFormationConst.java:114` 已是 `CARAVAN_PVP(6, …)`。同类锁已在 `TestCaravanPvpSnapshot.java:40`。
- **缺陷与语义偏差**: 机检要的是方法体出现 `CARAVAN_PVP`；实现用枚举 `getType()` 对魔法数 6。这锁的是 **PVP 类型编号**，不是「本旅程打过 `CARAVAN_PVP` 分发」。
- **危害说明**: VerifyCompletion 对 CHARACTERIZATION 字面量可绿，读者可能以为个人协议主链已覆盖 INTENTIONAL_DIFF 战斗切面。
- **修复方案**: 不必为本 Task 改生产。若要加强证明力：在已走 `CaravanPvpAdapter` 的 Case 保留字面量（已有 Snapshot），或让本方法 rob 路径断言 adapter/type；禁止删冷重载去换 tautology。
- **是否必须在 QA 前修复**: **否**（派发目标即字面量入方法体；战斗 FUNCTIONAL 另有 `TC-CARAVAN-PVP-FUNCTIONAL`）

### INFO-1 历史 Task 12 实现审计 MAJOR 不在本 diff 关闭范围

- **级别**: INFO
- **分类**: 历史问题边界
- **证据**: `task-12-impl-audit.md` M1–M4（表征 AUTOMATED vs 证据、绕过 `doHttpRequest`、coverage 入口映射等）针对更早生产/覆盖债。`4233d0b` 只加测试断言。
- **QA 前必须修复**: 否（相对本 commit）。若那些 MAJOR 仍开，由编排器按原实现审计路由，**不**因本 PASS_WITH_WARNINGS 自动关闭。

## 历史问题边界

| 项 | 归属 |
|---|---|
| 个人主链不经 `PlayerProcessImpl#doHttpRequest` | PRE_EXISTING（实现审计 M2） |
| coverage 声明登录挂钩 vs Helper 直调 | PRE_EXISTING（实现审计 M4） |
| Snapshot 用 Adapter 而非 `PVPSimulationHelper#doSomeFights` | PRE_EXISTING |
| `CARAVAN_PVP` 数值 6 与乱斗 5 隔离 | 生产枚举既有；本 commit 测试锁住 |
| 领奖幂等 / 同槽换车 | 既有 `f0ea1e1` 审计范围，本 diff 无关 |

## 专项模式逐条

| 模式 | 结论 |
|---|---|
| 并发重入与竞态 | N/A |
| 分布式锁缺陷 | N/A |
| 缓存与持久化不一致 | N/A 生产 |
| 缓存已更新持久化未完成 | N/A |
| 恶意输入与越权 | N/A |
| 请求顺序与跨账号越权 | N/A |
| 测试入口误用 | PASS |
| 关键副作用非原子 | N/A |
| 奖励记录与回包不一致 | N/A |
| 补偿/重试不幂等 | N/A |
| 跨天重置错误 | N/A |
| 查询协议懒重置未持久化 | N/A |
| 限购状态跨周期污染固化 | N/A |
| 单测内存断言假象 | PASS（冷重载保留） |
| 重登状态重建缺失 | N/A |
| 补偿不幂等（跨天/重登） | N/A |
| 中断恢复/热更/灰度 | N/A |
| 跨天与周期不一致 | N/A |
| 日志不可追溯 | N/A |
| 旧数据读取失败 | N/A |
| 多节点滚更互相覆盖 | N/A |
| 兼容迁移不幂等 | N/A |
| 兼容窗口老结构不安全 | N/A |
| 「发版后自然稳定」误当恢复 | N/A |

## [CRITICAL] 路由建议

`QA_VERIFY`。无 QA 前必须修复的逻辑缺陷。本结论仅覆盖 `4233d0b`；生产代码若在此后再改，本轮作废。
