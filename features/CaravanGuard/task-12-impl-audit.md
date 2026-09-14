# Task 12 实现审计（implementation-auditor）— commit `4233d0b`

- **结论**: `PASS_WITH_WARNINGS`（skill 等价 `PASS_WITH_RISKS`；无 BLOCKER/MAJOR；仅 MINOR + INFO）
- **Commit**: `4233d0b04dd2c68f08f80801d91f06c0b640b908` `test: mention CARAVAN_PVP in protocol journey characterization`
- **编译证据（派发包，本轮未重跑）**: `compileTestJava` `exitCode=0`，摘录 `BUILD SUCCESSFUL in 7s`；`TestCaravanGuardProtocols` **GREEN**。编译门禁通过。工作区 `compile-evidence.json` 仍记 `executedAt=2026-09-14T00:39:35Z` / `f0ea1e1` / 5s，**不是本 commit 的 digest 绑定件**，记 INFO，不升 FAIL。
- **审计模式**: Feature Diff Audit（单 commit `4233d0b`）+ 测试类 Single-Class（`TestCaravanGuardProtocols#testPersonalCaravanProtocolJourney`）。本 commit **未改生产代码、未新增 enum/分发**，不按类型扩展重审全功能协议主链。
- **契约基线**: `00_workflow_state.json` `requirement`/`design` 均为 `APPROVED`；design sha256=`2fe1ff692c8e4f64cdc6e652877028d831718464e47eabfc99ccf21ada3dc2a6` 与 `07_design_review.md` 审查对象一致。无 `[AUDIT-EXEMPT]` 命中项。
- **路由建议**: `QA_VERIFY`（本 diff 仅为测试断言；无 QA 前必修项）。不因本 commit 重开全功能 `LOGIC_AUDIT`。

## 审计模式与范围

| 项 | 内容 |
|---|---|
| 变更基线 | `git show 4233d0b`：1 file, +2 行 |
| 主审 | `src/test/game/caravanguard/TestCaravanGuardProtocols.java` |
| Diff 内容 | `import DevelopFormationConst`；`testPersonalCaravanProtocolJourney` 冷读车后增加 `Assert.assertEquals(DevelopFormationConst.PVPType.CARAVAN_PVP.getType(), 6)`（L110） |
| 直接耦合（只读核对） | `DevelopFormationConst.PVPType.CARAVAN_PVP` 五参 `CARAVAN_PVP(6, 1, true, false, "商队护送")`；`06` §2 同字面；`05` `TC-CARAVAN-PROTOCOL-JOURNEY` `variantKeys=["CARAVAN_PVP"]` 且 `testTypes` 含 `CHARACTERIZATION` |
| 不扩大 | 不把 Tasks 2–11 / 前序 Task 12 生产债（Action 直调、doHttpRequest、StarCraft 表征）算进本 commit FAIL |

## 实现者自称 vs 零信任核对

| 自称 | 代码/证据 |
|---|---|
| 仅 `TestCaravanGuardProtocols` 增加 `CARAVAN_PVP.getType()==6` | **成立**：`git show --stat` 仅该文件 +2；无生产路径、无 `import static` |
| compileTestJava 绿 / 该类 GREEN | **采信派发包**（未本轮重跑）；断言两边皆为 `6` 时 JUnit 必绿 |
| 该断言证明协议主链走了 `CARAVAN_PVP` 分发 | **不成立**（见 INFO-1）：比较的是枚举字面量，不是战斗/协议入参里的 `pvpType` |

## 约束覆盖说明

已 Read：`coding-style.md`（expiresAt 2026-11）、`business-logic-pattern.md`（本 diff 无活动/任务/排行实现）、`proto-rules.md`（本 diff 无协议组包）、`client-test.md`（路径 A JUnit；本 diff 仍不经 `doHttpRequest`，属前序范围）、`01_server_rules.md`/`06` §2/`04.behaviorVariants` `CARAVAN_PVP=INTENTIONAL_DIFF`、`05_test_plan.md` `TC-CARAVAN-PROTOCOL-JOURNEY`、`00_workflow_state.json`。`config-rules.md`：本 commit 未改 XLS → N/A。

### coding-style 清单摘要（相对本 commit）

| 条目 | 结论 | 说明 |
|---|---|---|
| A1 外科手术 | PASS | 只加一行断言 + import，未整顿旧测试 |
| A2 JavaDoc | N/A | 未新增方法 |
| A3 设计原因 | N/A | 无新兼容分支 |
| A4 / B2 日志 | N/A | 测试代码 |
| B1 Action/DAO | N/A | 未改生产分层 |
| B2 MessageCommonCheck / 错误码 | N/A | |
| B3.* 落库/Redis/复用/Fast-Fail | N/A | 无 mutation |
| B3.6 XLS | N/A | |
| B3.7/B3.8 混跑 | N/A | 未改分发 |
| B4 DateUtil / JSON | N/A | |
| B4 **禁止 import static** | **PASS** | 新增为普通 import `DevelopFormationConst` |
| B5 资源链路 | N/A | |
| B6 TA | N/A | |
| B7 Action→Help | N/A | |
| 协议字段 vs 存储简写 | N/A | 未改组包 |
| 资源落库 / 查询懒重置 / 零旁路 | N/A | 本 diff 无生产入口 |

### 契约映射（本 commit）

| 条款 | 结论 |
|---|---|
| `06` §2 `PVPType` 新增 `CARAVAN_PVP(6, 1, true, false, "商队护送")` | 断言锁定 **type=6** 与契约一致；未断言 `teamID`/`atkCurrTeamID`/`defCurrTeamID` |
| `04` `CARAVAN_PVP` INTENTIONAL_DIFF | 方法体现含字面量 `CARAVAN_PVP`，满足 CHARACTERIZATION 载体「出现 variantKeys」机读条件；**不等于**打到 `PVPFightHelper` 新分支 |
| `05` Then：冷读槽 IDLE / 车 SETTLED | 本 commit 未改这些断言；新增常量锁在冷读之后，不短路既有 Then |

## 协议追踪表（本 commit 范围）

本 diff 不改任何 `04.entryPoints`。既有旅程测试仍直调 Action（前序 PRE_EXISTING）。表仅说明本行断言与入口的关系。

| entryPoint + typeKey | bypass QUERY | 本 commit | 切面 | 结论 |
|---|---|---|---|---|
| `CARAVAN_GET_INFO` + `CARAVAN_PVP` | 否 | 未改调用 | QUERY | 无新债 |
| `CARAVAN_REFRESH_QUALITY` / `START` / `OPPONENTS` / `CLAIM` / `LOGS` / `REPLAY` + `CARAVAN_PVP` | 否 | 未改调用 | MUTATE/QUERY | 无新债 |
| `PVPSimulationHelper#doSomeFights` + `CARAVAN_PVP` | — | **未触及** | VALIDATE | 本断言不证明战斗 type=6 |
| `ARENA_*` / `SC_*` | — | **未触及** | — | IDENTICAL_TO_LEGACY 不在本 diff |

缺全功能协议表不构成本 commit FAIL：本次不是类型/分发代码变更。

## 问题清单

### BLOCKER

无。

### MAJOR

无。

### MINOR

#### N1. JUnit4 `assertEquals` 期望/实际参数顺序反了

- **级别**: MINOR
- **分类**: 可维护性 / 测试
- **证据**: `TestCaravanGuardProtocols.java:110` `Assert.assertEquals(DevelopFormationConst.PVPType.CARAVAN_PVP.getType(), 6)`。JUnit 4 签名为 `assertEquals(expected, actual)`。当前两边均为 6 故 GREEN。
- **违背**: 失败信息会写成 expected=`getType()` was=`6`，与「契约要求 6」相反。
- **危害**: 若枚举值被改，排障信息误导。
- **修复**: `Assert.assertEquals(6, DevelopFormationConst.PVPType.CARAVAN_PVP.getType())`。
- **QA 前必须修复**: 否

### INFO

#### INFO-1. 断言锁的是枚举常量，不是旅程运行时 pvpType

- **分类**: 契约 / 测试捷径（不阻断）
- **证据**: L110 只读 `PVPType.CARAVAN_PVP.getType()`；`testPersonalCaravanProtocolJourney` 无 `CaravanPvpAdapter`/`calOnePVPFight`/`pvpType` 入参观测。commit message 写明目的是 CHARACTERIZATION 方法体出现 `CARAVAN_PVP`。
- **危害**: 机检可通过；若生产误把战斗 type 写成其它数字而枚举仍为 6，本行仍绿。
- **修复建议（非本 Task 必修）**: 若要锁运行时，应对 Adapter/Helper 实际传入的 `pvpType` 断言；本行作为 **enum 数值金丝雀 + variantKeys 字面量** 可接受。
- **QA 前必须修复**: 否

#### INFO-2. `compile-evidence.json` 未随 `4233d0b` 刷新

- 派发包已给 `compileTestJava` 0 + 7s；Complete 前应用当前 workingTreeDigest 重写证据文件。不阻断本 Task 内审。

## 历史问题边界

下列为 **PRE_EXISTING_LEGACY / 前序 Task 12**，本 commit **未引入、未放大**：

- 协议主链 `bindHelperForTest` 直调、不经 `PlayerProcessImpl#doHttpRequest`（TW-1.1）。
- 登录恢复入口只调 `helper.recoverPendingOperations`。
- StarCraft 表征 / coverage 其它 Case 映射问题。
- GET_INFO `car_info` 货物字段等生产组包（本 diff 无 Helper/Action 改动）。

## [CRITICAL] 路由建议

`QA_VERIFY`。本 commit 无实现修复回环、无设计门禁回退。下一站不要因「类型扩展功能」把这一行测试断言再派 `logic-auditor`。
