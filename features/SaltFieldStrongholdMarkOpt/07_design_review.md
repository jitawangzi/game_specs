## 设计方案审查结论

审查对象：D:\svn\server_new\.ai-workspace\specs\features\SaltFieldStrongholdMarkOpt\06_design_contract.md
审查对象 sha256：962ca4b5950226fc476978363ee49c638ad4d451e01aa3fa6eacf7980620918f
审查状态：PASS_WITH_WARNINGS

### 发现（按级别）
BLOCKER:
无

MAJOR:
无

MINOR:
- [06_design_contract.md - DC-04] 在既有 `BattleStrongholdMarkProcess.java` 中存在 `if (marks.size() >= GameBaseParam.SALTFIELD_MARK_STRONGHOLD_MAX_NUM.parseInt())` 数量上限拦截逻辑（错误码 21114）。`DC-04` 约定了幂等判定、`removeIf` 原子移除、`add` 新增及废弃 21115 拦截，但未显式指出既有的 21114 数量上限判断应当置于 `removeIf` 之后或直接由 `markId in [1, 4]` 的全局唯一性自然保证。若实现时误将 `marks.size() >= 4` 检查保留在 `removeIf` 之前，当战场已布满 4 个标记时，跨据点移动或据点覆盖操作将被误判为“数量超限”而拦截，破坏 BR-02/BR-03。 | 修复要求：在 `DC-04` 或 implementation plan 中明确说明：`marks.size()` 检查应置于 `removeIf` 之后（或直接移除该检查，因为 markId 范围 [1, 4] 且每种全局唯一自然保证 size <= 4），严禁置于 `removeIf` 之前。
- [06_design_contract.md - TW-01] 既有单元测试 `TestSaltFieldStrongholdMark.java` 中包含历史用例 `testTC04_IdempotencyAndConflictValidation`，其中测试并断言了冲突时返回旧错误码 `SALT_FIELD_ERROR_CODE_21115_该类型标记已使用`。`TW-01` 规划了新增用例 `testTC09` ~ `testTC13`，但未说明对历史用例 `testTC04` 的适配/调整要求。若全量回归该测试类，旧用例维护的是与新需求（自动转移与覆盖）冲突的陈旧语义。 | 修复要求：在 `TW-01` 或测试计划中补充对既有用例 `testTC04` 的更新/重构要求，使其与 BR-02/BR-03 及 AC-02~AC-04 的新行为保持一致，避免陈旧用例误导后续维护。

INFO:
- [06_design_contract.md - §1/DC-05] 本次优化为行为与权限优化，未新增也未修改对外协议字段结构（入参及出参 `result`、`marks` 格式均与既有完全一致，符合 `proto-rules.md` §3.4 列表对象非裸 Map 规范及 §3.2 仅下发静态 ID 规范）。`06_design_contract.md` 可在协议说明处显式补充一行声明“无新增/修改对外协议字段，完全兼容既有协议”，以提高审计可读性。

### 专项检查覆盖
- A1 架构分层：PASS。逻辑落入 `BattleStrongholdMarkProcess` 与 `BattleStrongholdCancelMarkProcess`，遵循既有战场 `BattleBaseProcess` 调度分发，无越层调用。
- A2 存储选型：PASS。盐场战场为内存+Redis 实时状态驱动，通过 `SaltFieldBattleDao.saveLegionToDB` 同步更新 Redis，无误用 Mongo/MyBatis。
- A3 静态数据：PASS。据点合法性通过 `ServerEntrance.getXlsDataManager().getXLSSaltFieldTitlePosById` 校验，无非规范数据源。
- A4 时间逻辑：PASS (N/A)。本次优化不涉及新时间计算或直接系统时间调用。
- A5 Redis key 与前缀：PASS。复用既有 `SaltFieldBattleDao.saveLegionToDB`，无硬编码 key 或自造前缀。
- A6 协议规范：PASS。无新增/修改对外字段，出参 `marks` 为 list of `{tileId, markId}`（符合 proto-rules §3.4 非裸 Map 规范及 §3.2 仅下发静态 ID 规范），无静态配置下发。
- A7 跨模块边界：PASS。权限判定正确使用 `LegionHelper.isManager(legionId, playerId)`，符合模块协作规范。
- A8 无损扩展 (OCP)：PASS。仅在已有 Process 内做增量前置防御和列表原子迁移，未改写战场全局主干，未污染核心模型。
- B1 契约条款完整性：PASS。包含规范的 DC-01~05、DR-01~04、TW-01~02，每条均标明依据的 BR/EX/AC 编号，顶层列表声明。
- B2 状态清理覆盖：PASS (N/A)。`BattleLegion` 为单场战场瞬态数据，结算销毁，不涉及跨天/全服重置。
- B3 边界与异常处理：PASS。覆盖淘汰（21003）、观战（5001）、非法 markId（5001）、无效据点（21116）、权限不足（21108）及幂等操作。
- B4 受影响范围明确性：PASS。明确涉及 Process 类、`BattleLegion.marks` 及 Redis 持久化链路。
- B5 测试性：PASS。TW-01 列出 5 项新增测试用例（TC09~TC13），TW-02 给出自动化验证命令。
- B6 类型/策略扩展完成度：PASS (N/A)。未新增类型、枚举或公共分发修改，属于业务行为优化。
- C1 快照不自包含：PASS (N/A)。无快照机制。
- C2 状态清理遗漏：PASS (N/A)。单场瞬态数据。
- C3 锁内重操作：PASS。采用战场单线程队列串行执行，无分布式锁，且内存变异操作极轻。
- C4 集群逻辑未隔离：PASS。由挂载对应战场的逻辑节点通过 `battleUid` 串行处理。
- C5 异步时序假设：PASS。操作通过 `processMsgSync` 强同步调度。
- C6 缓存一致性窗口：PASS。内存更新后立即调用 `saveLegionToDB` 同步写 Redis。
- C7 旧数据兼容缺失：PASS。`BattleLegion.setMarksFromJSON` 具备健壮的容错反序列化与去重能力。
- C8 补偿不幂等：PASS。重复标记或重复取消均实现幂等放行，返回 `result: 1`。

### 结论
- PASS_WITH_WARNINGS：无 BLOCKER/MAJOR，仅剩 2 项 MINOR 与 1 项 INFO，不阻塞人工确认，可交人工确认。

### 独立派发证据（STRICT 工具跑 T3 时必填，防自审冒充独立审查）
- subagent_type：design-reviewer
- subagent session/run id：85dfdb95-e6d4-48fb-9e07-ba9255fe16b3 (parent caller: 8e175689-a4e0-4f21-a6dd-2c2d44de6645)
- transcript 路径或证据引用：C:\Users\Administrator\.gemini\antigravity-cli\brain\85dfdb95-e6d4-48fb-9e07-ba9255fe16b3\.system_generated\logs\transcript.jsonl
