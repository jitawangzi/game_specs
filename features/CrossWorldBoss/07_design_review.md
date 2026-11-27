## 设计方案审查结论

- 审查对象：`.ai-workspace/specs/features/CrossWorldBoss/06_design_contract.md`
- 变更影响：`.ai-workspace/specs/features/CrossWorldBoss/04_change_impact.json`
- 需求基准：`.ai-workspace/specs/features/CrossWorldBoss/01_server_rules.md`
- 审查对象 sha256：0fb4cf4c1f53b57e4d34c91a1d75b00a02838219eab1a4fb24cc3bf00552eb8a
- 审查轮次：第 3 轮（增量复核，承接第 2 轮 `d1856026a148671e1c4b89c757e710dc53f91319847ed437416b30505bbb77d8`）
- 审查状态：PASS_WITH_WARNINGS

### 本轮增量变更核验（`11000409 / 1100040a` 十六进制连号修订）

| 核验项 | 核验结果 | 源码与规格证据 |
|---|---|---|
| `PbProtocolGenerator#checkId` 十六进制连续性 | **通过** | `PbProtocolGenerator.java:359-370` 按 16 进制解析消息后缀（`Integer.parseInt(..., 16)`）并强制校验 `responseAndPushIdSet.contains(id + 1)`。`0x11000409 + 1 = 0x1100040a`，满足 `RespId = ReqId + 1`；全量 `.proto` 搜索确认 `11000401~11000420` 无号段冲突。 |
| 小写十六进制后缀与 `ClassGenerator` 兼容性 | **通过** | `MessageObject#getPairId()`（`MessageObject.java:55-67`）通过 `HexUtil.toHexString(resId)`（`HexUtil.java:20-31`）生成小写 `0x1100040a`，`ClassGenerator#getRespMessage()`（`ClassGenerator.java:353-359`）依赖该键精确匹配响应类名；同时与项目既有 `.proto` 命名惯例一致，且 `ClassGenerator#getReqMethod` 仍输出 `crossWorldBossRank`。 |
| 规格文件全量一致性 | **通过** | 已复核 `01_server_rules.md`（第 `15`、`82` 行）、`06_design_contract.md`（第 `24`、`58`、`151`、`157`、`179`、`180`、`557`、`559` 行，保留段同步调整为 `1100040b~11000420`）及 `04_change_impact.json`（第 `51`、`100`、`304` 行）；`CrossWorldBoss` 规格目录已无残留 `11000410`。 |
| `protocol/src/main/proto/ActivityMsg.proto` 当前工作区状态 | **待实现同步（INFO 提示）** | `ActivityMsg.proto:409` 当前仍为 `ActivityCrossWorldBossRankResponse_11000410`，需在实现阶段同步修订为 `ActivityCrossWorldBossRankResponse_1100040a` 后再执行 `protocol.bat`。 |

### 第 1 轮问题闭环与新增引用核验（承接第 2 轮）

| 原问题 | 闭环状态 | 源码级复核证据 |
|---|---|---|
| `[B-01]` `resetType=0` 跨期锁死与离线跨期 | **已闭环** | `06:37` 与 `04:57-58` 明确在 `PlayerActivityManager#canOpen` 与 `afterActivityOpen` 豁免 `config.isCross && config.isMultiplayer`；`06:491-495` 在 `onCrossPeriodChanged` 同步重置 `state` 与起止时间并覆盖离线跨期双路径。 |
| `[B-02]` DB 吞异常与 `rankSettled` 未回滚 | **已闭环** | `06:351-357` 新增 `CrossActivityStore#saveOrThrow`，`flushActivityInMailbox` 仅无异常后才 `clearDirty()`；`06:445-456` `onEnd()` 失败回滚 `this.rankSettled = false` 并中止发邮。 |
| `[M-01]` `CrossWorldBossActivity#onStart()` 缺失 | **已闭环** | `06:396-397` 补齐 `onStart()` 及 `afterLoadFromDb()` `maxHp <= 0` 除零兜底。 |
| `[M-02]` 手改生成类/`parsedZoneOverrides`/`afterLoad()` | **已闭环（按 `[AUDIT-EXEMPT]` 降为 `INFO`）** | `06:256` 严格收敛为 17 个原始表字段；`06:263, 267, 300` 改用 `ResourceListener#addReloadConsumer(Runnable)` 与 `currentVersion()`。 |
| `[M-03]` Live 验收无 Cross 清理隔离与断言不可达 | **已闭环** | `06:299, 429-431, 644-649` 与 `04:116` 新增 `sandbox_cwb -> group_9999` 隔离战区与 `ACTION_ACCEPTANCE_RESET`（非生产硬门禁）。 |
| `[m-01]` `VIEW` 列表失真与 `Cron` 注释隐患 | **已闭环** | `06:488` 覆写 `buildActivityInfo()` 优先同步 `ActivityStateManager`；明确不使用 `Cron`。 |
| `[m-02]` `01` `BR-04` 与 `06` 资源通知参数一致 | **部分留存（转 `[m-03]`）** | `06:546` 已澄清 `int[]` 默认 `notify=false`。 |
| `[m-03]` `CrossWorldBossActivity#join` 定位与脏标 | **已闭环** | `06:434` 明确业务全走 `executePlayerAction`，`join` 改为纯只读防御准入，不触发 `markDirty()`。 |

### 发现汇总

| 级别 | 数量 | 条目索引 | 是否阻断人工确认 |
|---|---:|---|---|
| `BLOCKER` | 0 | — | 否 |
| `MAJOR` | 0 | — | 否 |
| `MINOR` | 3 | `[m-01]`, `[m-02]`, `[m-03]` | 否 |
| `INFO` | 2 | `[I-01]`, `[I-02]` | 否 |

---

### 发现（按级别）

#### BLOCKER / MAJOR
- 无。

#### MINOR

1. **`[m-01]` `.ai-workspace/specs/features/CrossWorldBoss/06_design_contract.md`（`DC-14` 445-456 行 & `DC-11` 397 行）：DB 失败中止 `onEnd()` 后重启自愈边界提示**
   - **源码证据**：`ActivityBase#end()`（`ActivityBase.java:93-97`）在调用 `afterEnd() -> onEnd()` 前已将内存 `this.state` 设为 `ActivityState.CLOSE_VALUE`。若 `onEnd()` 因 DB 故障中止并回滚 `rankSettled = false`（`06:450`），节点重启时 `CrossActivityService#loadActivitiesFromDb` 仅对 `act.getState() == ActivityState.START_VALUE` 补调 `act.end()`。
   - **建议**：实现时可在 `CrossWorldBossActivity#afterLoadFromDb()` 中检测 `state == ActivityState.CLOSE_VALUE && !rankSettled` 并记录 `warn`（或补调结算），增强极端时序的自愈能力。

2. **`[m-02]` `.ai-workspace/specs/features/CrossWorldBoss/06_design_contract.md`（`DC-07` 第 268 行）：`ItemHelper.checkConfig` 已过时且未覆盖全部 `GoodsTypeEnum`**
   - **源码证据**：`ItemHelper.checkConfig(int id)`（`ItemHelper.java:34-81`）标注为 `@Deprecated`，且 `switch` 仅支持 7 类。
   - **建议**：实现 `CrossWorldBossConfigValidator#isValidRewardId` 时采用 `DC-07` 后半句“覆盖 `GoodsTypeEnum` 下相关全资源表”方案，勿仅委托 `@Deprecated ItemHelper.checkConfig`。

3. **`[m-03]` `.ai-workspace/specs/features/CrossWorldBoss/01_server_rules.md`（`BR-04` 第 53 行）：文档同步残留**
   - **源码证据**：`01_server_rules.md:53` 仍写 `PlayerHelper.addResources(..., OpType.CrossWorldBoss, true)`；而 `PlayerHelper.java:967-979` 对 `int[]` 重载固定委托 `notify=false`，`06_design_contract.md:546` 已精确对齐 `proto-rules.md` §6.2 显式回包。
   - **建议**：文档收尾同步去掉 `01:53` 的 `, true` 表述即可，不影响 `06` 通过。

#### INFO

4. **`[I-01]` `.ai-workspace/specs/features/CrossWorldBoss/06_design_contract.md`（`DC-06` 255 行、9.3 节 645 行）与 `.ai-workspace/specs/features/CrossWorldBoss/04_change_impact.json`（423 行）：已声明 `[AUDIT-EXEMPT]` 与 API 细则提醒**
   - 命中已声明的 `[AUDIT-EXEMPT: 仓库不含外部 ../configs 工程，本期采用与导表器输出 100% 同构的标准生成类脚手架，待接入 ../configs 后由 x.dic.App 重生成覆盖，类内严禁添加非配表字段]`，按评审规范降为 `INFO`。
   - 实现提示：`CrossWorldBossModuleAcceptanceSuite#ensureSandboxCrossBoss`（`06:645`）暂切沙盒玩家区服时应调用 `player.getData().setServerId("sandbox_cwb")`。

5. **`[I-02]` `protocol/src/main/proto/ActivityMsg.proto`（409 行）：协议源文件待随实现同步**
   - 实现阶段需将 `ActivityMsg.proto:409` 同步修订为 `ActivityCrossWorldBossRankResponse_1100040a` 并重新执行 `protocol.bat` 生成 `ActivityMsg.java` / `PbProtocol.java` / `ActivityHandler.java`。

---

### 专项检查覆盖说明

| 审查范围 | 结论 | 核心依据 |
|---|---|---|
| **A 宿主宏观规范（`A1`~`A7`）** | **通过（`A3` 含合法 `[AUDIT-EXEMPT]`）** | `A5`（`proto-rules.md`）复核通过：`11000409 / 1100040a` 满足十六进制 `RespId = ReqId + 1` 且与 `HexUtil.toHexString`/`ClassGenerator#getRespMessage` 一致，保留段 `1100040b~11000420` 清晰；其余 `A1`~`A7` 未受破坏。 |
| **B 设计完整性（`B1`~`B6`）** | **通过** | `DC-01`~`DC-19`、`DR-01`~`DR-05`、`TW-01`~`TW-06` 齐全；协议号已全部同步为 `1100040a`。 |
| **C 设计缺陷模式（8 项）** | **全部清零阻断风险** | 本轮修订仅收敛协议十六进制编号，未引入任何设计缺陷。 |

### 独立派发证据

- `subagent_type`: `design-reviewer`
- `conversation_id`: `00bb5bfb-8576-4e9e-801b-dbefa28df335`
- `target_file`: `.ai-workspace/specs/features/CrossWorldBoss/06_design_contract.md`
- `target_sha256`: `0fb4cf4c1f53b57e4d34c91a1d75b00a02838219eab1a4fb24cc3bf00552eb8a`
- `verdict`: **`PASS_WITH_WARNINGS`** — 无 `BLOCKER`/`MAJOR`，可提交人工确认。
