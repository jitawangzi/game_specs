# CaravanGuard 设计方案审查结论（历史最高战力冻结分桶差量）

## 设计方案审查结论

审查对象：d:\svn\server_new\.ai-workspace\specs\features\CaravanGuard\06_design_contract.md
（需求对照：d:\svn\server_new\.ai-workspace\specs\features\CaravanGuard\01_server_rules.md，status=APPROVED，sha256=f3158242c1d01e12b96eca5535af9ec6f08d3f4ce68a4e4f8f52f3f25f0dd876）

审查对象 sha256：11a65b151b8cacb75b08658764efbb28e2d7c6c7344facb847cb8afdf774fa8d

审查状态：PASS_WITH_WARNINGS

循环轮次：第 1 轮 / 最多 2 轮。无 BLOCKER/MAJOR，不触发 design-architect 修正循环。

SHA 计算方式：与 `workflow-state.ps1` 的 `Get-AiSopArtifactHash` 相同规范化（去 UTF-8 BOM、CRLF/CR→LF、去行尾空白、结尾恰好一个 LF、UTF-8 无 BOM 字节 SHA-256）。现场重算结果与 `00_workflow_state.json` 中 design 门禁已批准值 **一致**（APPROVED，approvedAt 2026-10-14T12:27:16Z）。

本轮审查范围：仅审本轮差量——玩家镖车发车与攻击方匹配分桶的战力源改为历史最高战力 `AirRankInfo.maxPower`，发车瞬间冻结进既有 `snapshotPower/sp`；旧桶 `bucketId` 与新品质×层索引均由该冻结值派生；所选编队 `teamId` 只写入 `defenseSnapshot`；攻击方刷新读当前历史最高战力；缺失或 0 落最低层；已在途车不回溯；协议 `power` 下发冻结值。未重审整份旧契约。

## 对照结论（差量逐点）

| 差量点 | 01 依据 | 06 依据 | 结论 |
|---|---|---|---|
| 发车冻结历史最高战力到 sp | BR-4 第 3 点（`AirRankInfo.maxPower`）、BR-4 入池第 5 点 | DC-1.2 `snapshotPower`/`sp`（"发车时历史最高战力"）、DC-2.1 第 1 句、DC-8.3"冻结车主历史最高战力到sp" | 一致 |
| 编队只决定防守快照，不参与分桶 | BR-4.2 第 1 点 | DC-2.1"所选编队只写入 defenseSnapshot/ds，不替换匹配战力"、DC-8.3"护卫与所选编队战力不改变匹配战力" | 一致 |
| 旧 bid 与新品质×层索引同源于 sp | BR-4 第 5 点"可根据该冻结战力重建派生索引，不改战斗快照" | DC-2.1"各版本层号从sp重新计算"、DC-2.2 addCar/removeCar 统一收口、DC-8.3 CAS 写 `bid`+`sp` | 一致 |
| 攻击方刷新用当前历史最高战力 | BR-5 第 1 点 | DC-2.1"攻击方复用 CaravanCommandService.snapshotPower(player)，读取攻击方当前历史最高战力" | 一致 |
| 已在途车不回溯 | BR-5 第 12 点"不自动搬迁既有车辆" | DC-2.1"sp/ds/rev不迁移"、DC-2.9"sp/ds/bid/rev不改" | 一致 |
| 协议 power 下发冻结值 | BR-5.1 第 4 点、BR-5.2 第 4/5 点 | 第 11 节 `CARAVAN_GET_TARGET_DETAIL.power` / `CARAVAN_GET_TARGET_FORMATION.power`（Long，"发车时冻结的历史最高战力"） | 一致 |
| 缺失或 0 落最低层 | 01 未显式写 | DC-2.1"边界左闭右开，首层从0开始，末层power_max=0"（仅新索引）；旧 bid 路径未写 | 见 MINOR-1 |

## 发现（按级别）

BLOCKER：无。

MAJOR：无。

MINOR：

- [06 DC-2.1 / DC-8.3；对照 01 BR-4 第 3 点] **`AirRankInfo` 缺失或 `maxPower==0` 的旧桶（`bid`）落层语义未在契约中显式写出。** 新索引通过"首层从0开始"（DC-2.8 checkDependentData 强制新 power 表 `首min=0`）已隐含 0 落最低层；但旧兼容桶 `bucketId` 由旧 `XLSEscortPowerBucket` 表派生，06 没有要求旧表首行 `power_min=0`，也没有写明 0/缺失时的处理。可实施性参照：`ProductionCommandRuntime.snapshotPower` 缺失时返回 0L；`bucketIdForPower` 在旧表无行包含 0 时返回 0；`startEscort` 对 `bucketId<=0` 直接返回 30009 拒绝发车。若旧表首行 `power_min>0`，新号/未产生 `maxPower` 的玩家将无法发车，与本轮"缺失或 0 落入最低桶"的意图不符。| 修复要求（下次修订 06 时随 ResetApproval/UpdateHash 一并补，不阻断本轮）：在 DC-8.3"冻结车主历史最高战力到sp"句后补一句：`AirRankInfo` 缺失或 `maxPower<=0` 时 `sp=0`，旧桶与新索引均落首层；并在 DC-2.8/旧表约束处写明旧 `XLSEscortPowerBucket` 首行 `power_min` 必须为 0（或要求 `bucketIdForPower(0)` 必须命中一层）。该项属契约语义补全，建议作为 ResetApproval 范围而非纯润色。

INFO：

- [06 DC-1.2 JSON 表 `quality` 行、DC-8.3 时长括注、TW-1.10.1] 存在与本轮差量无关的历史措辞残留："1=绿…5=红"与 2~6=G/N/R/SR/SSR 不一致；"绿 600s/蓝 900s…"颜色命名与品质体系不一致；TW-1.10.1 的"IDLE/老玩家自愈升至 2"与 DC-1.1"无需自愈"矛盾。均为既有文本，不在本轮差量，不构成阻断；建议下次修订一并清理（纯文本可走 UpdateHash，TW-1.10.1 的自愈断言属语义差异，建议随 MINOR-1 一起 ResetApproval 处理）。
- [06 DC-1.2 `snapshotPower` long / 协议 `power` Long] 真源 `AirRankInfo.maxPower` 为 `int`，存储与协议为 `long`，int→long 为无损拓宽，类型安全；契约可在 DC-2.1 注明来源类型为 int 以便审计对账，非必须。
- [06 第 11 节协议表 `power` 字段；proto-rules §3.3/§7] 本轮将 `power` 语义从（历史上可能的）编队/快照战力统一为"发车时冻结的历史最高战力"，字段名与类型（Long）不变。01 第 B 节/06 DC-2.8 明确玩法尚未上线，不存在旧客户端依赖，§7.4 兼容五问不适用；需与客户端同步该语义以免 UI 把它当编队战力展示。
- [04_change_impact.json；05 覆盖] 04 已含 `INV-MATCH-FROZEN-POWER`（"All index versions derive bucket from owner sp without changing sp/ds or using guard power or historical bid"）及 `startEscort initializes frozen sp/ds` 证据，本轮差量已被不变量覆盖。controller/QA 在 SyncCoverage 时应把现有载体 `src/test/com/joyfort/minigame/game/caravanguard/service/TestCaravanHistoricalMaxPower.java`（`snapshotPowerReadsHistoricalMaxPower` / `snapshotPowerIsZeroWhenMaxPowerMissing`）与一条 TC 绑定到该不变量，并补一条"maxPower=0 发车能落首层并入池"的正式协议 Case（对应 MINOR-1）。

## 专项检查覆盖

| 专项 | 结论与定位证据 |
|---|---|
| A1 架构分层 | PASS。战力读取在 `CaravanCommandService.ProductionCommandRuntime.snapshotPower`（Help/Service 层），Action 不触战力；匹配层 `CaravanMatchService.IndexStore.currentPower` 复用同一实现。无越层。 |
| A2 存储选型 / 存储键 | PASS。本轮**未新增**持久化字段，复用既有 `snapshotPower`→`sp`（long）、`bucketId`→`bid`、`teamId`→`tid`，简写已在 DC-1.2 登记并与 `startEscort` CAS 写键一致（`sp`/`bid`/`tid`/`ds`）。Mongo 真源 + Redis 派生索引职责不变。 |
| A4 时间逻辑 | N/A（本轮差量不涉及时间源变化；DC-8.3 仍用 `runtime.nowSeconds()`→`DateUtil`）。 |
| A5 Redis key | PASS。未新增 key；索引键仍为 DC-2.1 登记的 `caravan:mi:` 等 `GameParam`/`RedisKeyEnum` 前缀。 |
| A6 协议规范 | PASS。受影响字段仅 `CARAVAN_GET_TARGET_DETAIL.power`、`CARAVAN_GET_TARGET_FORMATION.power`，第 11 节核对表均有行，snake_case 标量 Long，§3.2 只下发数值非配置，§3.4 非 Map，§3.5 无既有同义关键字需复用。`CARAVAN_GET_OPPONENTS.opponents` 元素不含 power，无新增。§7 见 INFO（未上线，无兼容窗口）。 |
| A7 跨模块边界 | PASS。读取 `AirRankInfo.maxPower` 为对 Player 主档只读 getter（`PlayerProcessImpl` 维护 `maxPower=max(power)`），不写回、不调用其他模块写方法。 |
| A8 无损扩展 | PASS。改动收敛在 `snapshotPower` 单一取数点，`homeBucketId`/`startEscort`/`currentPower`/`maintainCar` 均经该点或 `car.getSnapshotPower()` 派生，未改公共 PVP/排行链路；`maintainCar` 按 `car.snapshotPower` 重算各版本层号符合 DC-2.1"各版本层号从sp重新计算"。 |
| B1 契约条款完整性 | PASS。DC-2.1/DC-8.3/第 11 节条款 ID 位于顶层列表项，引用 BR-4/BR-4.2/BR-5/AC-19。 |
| B2 状态清理覆盖 | N/A（无新增字段；`sp` 随车实体终态 TTL/删号取消一并清理，DC-1.2/DC-5.2 既有）。 |
| B3 边界与异常 | PASS_WITH_WARNINGS。`player==null`/`AirRankInfo==null`→0 已在实现与 DC-2.1 新索引层面覆盖；旧 bid 路径 0 值落层未显式写（MINOR-1）。 |
| B4 受影响范围 | PASS。第 2 节影响面表 `CaravanBucketPoolHelper`/`CaravanMatchService` 已列；受影响类与字段与实现一致。 |
| B5 测试性 | PASS。TW-2.3/TW-2.4 覆盖发车快照与索引生命周期；已有 `TestCaravanHistoricalMaxPower` 单测可直接绑定（见 INFO）。 |
| B6 类型/策略扩展完成度 | PASS。`04_change_impact.json` 存在，含 8 切面、`entryPoints`、`behaviorVariants`、`INV-MATCH-FROZEN-POWER`；本轮差量未新增类型/枚举/公共分发，仅改战力源，由该不变量覆盖。 |
| C 快照不自包含 | PASS。防守战斗属性仍全取 `ds` 快照（DC-3.2/DR-1.1）；匹配战力取 `sp` 冻结值；攻击方读自身当前值属正常"攻击方当前态"，非回查防守方。 |
| C 旧数据兼容 | PASS。玩法未上线，无历史 `sp` 语义迁移；DC-2.1/2.9 明确在途车 `sp/ds/bid/rev` 不改，接受旧车按原值匹配。 |
| C 其余（锁内重操作/集群隔离/异步时序/缓存一致性/补偿幂等/状态清理） | N/A（本轮差量不触及这些面，既有条款不变）。 |

Context 加载：已用 Read 打开 `coding-style.md`、`project-summary.md`、`business-logic-pattern.md`、`proto-rules.md`、`config-rules.md`（有效期均至 2026-11，未过期），以及 01/06/旧 07。

## 结论

PASS_WITH_WARNINGS：无 BLOCKER/MAJOR。本轮差量（历史最高战力冻结进 `sp`、编队只决定防守快照、攻击方读当前历史最高、旧桶与新索引同源派生、在途车不回溯、协议 `power` 下发冻结值）在 01 与 06 之间逐点一致，且与现有实现取数点（`snapshotPower`/`homeBucketId`/`startEscort`/`currentPower`/`maintainCar`）可实施对应。仅 1 条 MINOR（旧桶路径 0/缺失战力落层语义未显式写）与 4 条 INFO，可交人工确认 / 继续实现；MINOR-1 建议在下次 06 修订时补全并走 ResetApproval。本次仅审设计，未修改 01/06、生产代码或测试，未运行编译。

## 独立派发证据

- subagent_type：design-reviewer（Cursor Task 独立 subagent，非 controller 会话上下文）。
- subagent session/run id：由 Cursor Task 工具分配的 design-reviewer 子代理会话；本子代理上下文内未暴露数字 run id，以本报告写入时间（2026-10-14 20:3x +08:00）与 controller 派发消息中冻结的 sha256（11a65b15…fa8d）作为绑定标识。
- transcript 路径或证据引用：controller 派发 prompt 指定本轮差量、对照点与 sha256；本子代理独立 Read 01/06/context、独立 rg 实现取数点、独立用 workflow-state 同款规范化重算 sha256 并生成本报告。transcript 保存在 Cursor 项目 agent-transcripts 目录下本子代理会话的 jsonl 文件。
