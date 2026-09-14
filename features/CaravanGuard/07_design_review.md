## 设计方案审查结论

审查对象：`.ai-workspace/specs/features/CaravanGuard/06_design_contract.md`
审查对象 sha256：2fe1ff692c8e4f64cdc6e652877028d831718464e47eabfc99ccf21ada3dc2a6
审查状态：PASS_WITH_WARNINGS
审查日期：2026-09-13
发现汇总：0 BLOCKER / 0 MAJOR / 0 MINOR / 6 INFO。
循环轮次：第 1 轮 MAJOR（回执/墓碑/fightDetailDigest 缺存储键表）→ 补 06 → 第 2 轮重审通过。未改 01/04。需求门禁仍为 APPROVED。
审查范围：全量 A/B/C + 本轮指定项（简写撞车/漏字段、协议 snake_case、RedisKey 前缀、状态机语义、coding-style B1、嵌套现网类型、04 索引键）。

### 输入与校验证据

- 遵守 `.ai-sop/skills/design-reviewer/SKILL.md`；已 Read `coding-style.md`（expiresAt:2026-11）、`project-summary.md`、`business-logic-pattern.md`、`proto-rules.md`、`config-rules.md`、功能 `01`/`06`/`04`。
- 06 哈希按 `Get-AiSopArtifactHash`（去 BOM、CRLF→LF、行尾空白、单 LF 结尾）：`2fe1ff692c8e4f64cdc6e652877028d831718464e47eabfc99ccf21ada3dc2a6`。
- 静态设计审查，不替代实现审计与 QA。
- 不因 Java 全称要求 AUDIT-EXEMPT：B1 允许 Java 成员全称，存储键走 `@JSONField`/`@Field`。06 已落对照表，无 AUDIT-EXEMPT。

### 本轮指定项核对

| # | 检查 | 结论 |
|---|---|---|
| 1 | 简写撞车 / 漏字段 | 同对象 JSON 键无撞车：`st` 时间、`ss` 槽/车状态、`sst` 结算、`opid`=operationId、`ow` 车主、`cmt`=quota committed 集合、回执时间 `cmat`。第 1 轮漏回执/墓碑/`fightDetailDigest`，第 2 轮已补 `crd/rms/opid/tp/pdig/cmat`、`pid/doid/dst/lt/lu/uat`、`fdd`。主键 `@Id` → `_id`。 |
| 2 | 协议 snake_case | §11 仍为 `start_time`/`status`/`collected_items` 等，未改成存储简写。通过。 |
| 3 | RedisKey 前缀 | §2 七键仍为 `caravan:player:` 等。通过。 |
| 4 | 状态机语义 | 槽 0-3、车 0-5、settlement int 0-6、墓碑 `DELETING`/`DELETED`。通过。 |
| 5 | coding-style B1 | Java 全称 + JSON 简写 + 双注解 + settlementStatus 落盘 int。通过。 |
| 6 | 嵌套现网类型 | `BaseResInfo` 与快照内现网切片不简写；仅包装类与新增 `AirData.caravanReceiptData` 字段简写。自洽。 |
| 7 | 04 索引字段 | 04 无 Mongo 索引路径（Java 符号名）。06 索引已用 `ea`/`ow+bt`/`atk+sd+sst`/`cid+sst`/`rsh`/`tt+bid+ss+et+_id`/`$inc rev`，与对照表一致。 |

### 发现（按级别）

#### BLOCKER

无。

#### MAJOR

无（第 1 轮 MAJOR 已关闭）。

#### MINOR

无。

#### INFO

- **INFO-01 — A5 登记点。** `coding-style.md` B3.2 仍写 Redis Key 进 `GameParam`。本方案走 `RedisKeyEnum.getKeyName()`，属规范文档漂移。
- **INFO-02 — RedisLockEnum 注释陷阱。** 注释写秒，实际毫秒 PX。06 四锁均为 5000ms。禁止再乘 1000。
- **INFO-03 — TA 仅锁定 operation type。** 295-298 已登记；后续自定义 TA 属性须回设计门禁（B6）。
- **INFO-04 — PLAYER_LOCK 字面量。** Lua 示例写 `PLAYER_LOCK:{playerId}`，现网 `lockName` 为 `pLock`。实现须复用 `getRedisLockKey`。
- **INFO-05 — `CaravanRobQuota.id` JSON 键为 `id`。** 对齐 `@Id` 复合主键，可接受。
- **INFO-06 — 极短键 `q`/`has`。** 仅在各自对象内唯一，不撞车。

### 专项检查覆盖

| 项 | 结论 |
|---|---|
| A1 架构分层 | Action→Help→Dao。通过 |
| A2 存储选型 | Mongo 真源 + Redis 缓存/索引/锁。通过 |
| A2 存储键简写 | B1 满足。通过 |
| A4 时间 | DateUtil。通过 |
| A5 Redis key | 前缀未误改。通过 |
| A6 协议核对表 | §11 存在；新协议 §7 N/A。通过 |
| A7 跨模块 | PVP/ItemHelper/删号既有入口。通过 |
| A8 无损扩展 | PVPType 增量。通过 |
| B1 DC/DR/TW | 可验证。通过 |
| B2 状态清理 | 跨天不清理在途；删号栅栏。通过 |
| B3 边界异常 | 幂等/容量/补偿。通过 |
| B4 影响面 | §2 字面量表。通过 |
| B5 测试性 | TW-1.1～1.9。通过 |
| B6 类型扩展 | 04 八切面齐全。通过 |
| C 快照自包含 | 通过 |
| C 锁内重操作 | 战斗在车锁外。通过 |
| C 集群隔离 | N/A 主服 |
| C 异步时序 | reconciler。通过 |
| C 缓存一致性 | Redis-primary。通过 |
| C 旧数据兼容 | 功能开关屏障。通过 |
| C 补偿幂等 | 通过 |

N/A：A6 §7 改老协议；新业务 MyBatis 模块。

### 结论

- 最终状态：**PASS_WITH_WARNINGS**（仅 INFO，可交人工确认 06）。
- 06 是否被本审查改过：**是**（补存储键对照表并对齐回执散文与 crd/rms）。01/04 未改。
- 未要求 AUDIT-EXEMPT。协议 snake_case、RedisKey 前缀、状态机编码未被误改。

### 独立派发证据（STRICT 工具跑 T3 时必填，防自审冒充独立审查）

- subagent_type：design-reviewer
- subagent session/run id：Cursor 独立 design-reviewer 子代理（非 controller 同会话自审）
- transcript 路径或证据引用：本回合独立读取 SKILL/context/01/06/04 后写入本文件
