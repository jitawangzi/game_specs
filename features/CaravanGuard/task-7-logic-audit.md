# Task 7 高风险逻辑审计（Mode A）

- **结论**: `NEEDS_FIX`（skill 等价 `FAIL`；存在 QA 前必须修复的 MAJOR）
- **Commit**: `65f774f`
- **编译证据**: 派发包 `exitCode=0`，`BUILD SUCCESSFUL in 7s`（本轮未再编译）
- **审计模式**: Mode A（`CaravanCommandService#startEscort` 及同链路冻结/插车/CAS/ZADD、采样预算、空桶哨兵、快照无效判定）
- **专项规则**: 已启用 `.ai-workspace/context/logic-audit-game-server.md`
- **契约基线**: `01_server_rules.md` / `06_design_contract.md` 门禁均为 `APPROVED`；`00_workflow_state.json` design sha256=`2fe1ff692c8e4f64cdc6e652877028d831718464e47eabfc99ccf21ada3dc2a6`。无 `[AUDIT-EXEMPT]` 命中项。
- **路由建议**: 回 `IMPLEMENTATION` 修复 M1/M2/M3 后重编译、重跑内审；**不得进入 `quality-assurance`**

## 审计对象

| 锚点 | 路径 |
|---|---|
| `CaravanCommandService#startEscort` | `src/com/joyfort/minigame/game/caravanguard/service/CaravanCommandService.java` |
| `#freezeStartPending` / `#recoverStartEscort` / `#precheckStart` / `#buildCar` | 同上 |
| `CaravanCarDao#insertCar` / `#findRunningByBucket` | `dao/CaravanCarDao.java` |
| `CaravanBucketPoolHelper#addCar` / `#sampleOpponents` / `#handleEmptyBucket` / `#rebuildBucketFromMongo` | `service/CaravanBucketPoolHelper.java` |
| `CaravanDefenseSnapshotFactory#createSnapshot` / `#isValid` | `service/CaravanDefenseSnapshotFactory.java` |
| 载体单测 | `src/test/game/caravanguard/TestCaravanStartAndMatching.java` |

## 逻辑契约摘要

- **输入**: `CARAVAN_START_ESCORT` 的 `request_id`/`request_seq`/`slot_id`；匹配侧 `homeBucketId` + 攻击方 playerId/军团。
- **输出**: 成功包 `car_id`/`today_escort_count`/`slot.status=RUNNING`；失败码 2006/4001/20920/20927/20928/30001。快照无效不得发车。
- **状态**: pending 冻结 → Mongo 插车 → 槽 `RUNNING` + `todayEscortCount+1` + `lastAppliedOperationId` → ZADD → 清 pending。
- **副作用**: 无 Player 扣费；ZSet 入池；空桶哨兵 300s；采样 Redis 读取有预算。

## 方法/链路清单

1. `startEscort`：功能开 → 跨天重置 → 窗口 → **`precheckStart`（要求 IDLE）** → 无同 hash pending 则 `freezeStartPending` → `recoverStartEscort`
2. `freezeStartPending`：`createSnapshot`+`isValid` → 冻 carId/品质/奖励/ds/st/et/bid → `saveCritical`
3. `recoverStartEscort`：车不存在 `insertCar`；槽未应用则 CAS RUNNING+次数；然后 `addCar`（ZADD）；再清 pending
4. `sampleOpponents`：过期有界清理 → zCard=0 走哨兵/重建 → 随机 rank 窗口 + wrap → 过滤/zRem
5. `isValid`：缺 formation/cache 初始化位、声明 UUID 但切片 null/空 → 无效

## 分支对照

### `startEscort` / 恢复

| 分支 | 返回/状态 |
|---|---|
| 功能关 / 无模型 | 30001 |
| 窗口拒绝 | 窗口错误码（含 20928 淘汰序号） |
| 已 settled 重放 | `successStart`，不重插车 |
| 异 hash pending | `recoverOtherPending`（生产仅 `autoApply` 才 apply）否则 20927 |
| 槽 LOCKED / 非 IDLE / 次数满 | 20925 / 20920 / 4001 |
| 快照无效 | 2006，不写 pending |
| `applyStartInRequest=false` | 20927，仅冻结 |
| `recoverStartEscort` 失败 | 20927 |
| 成功 | 槽 RUNNING、次数+1、ZADD、pending=null |

### `recoverStartEscort`（方法内，DC-8.3 意图）

| 断点 | 预期 | 代码 |
|---|---|---|
| 仅冻结 | 补建车+CAS+ZADD | 可达（槽仍 IDLE，能过 precheck） |
| 车已插入、槽未应用 | 不重复建，CAS+ZADD | 方法内正确 |
| 槽已应用、pending 未清 | 不重复计数，ZADD 幂等后收口 | **方法内正确，入口不可达**（见 M1） |
| ZADD 后清 pending 失败 | 再 ZADD 幂等并清 pending | 同上，入口被 precheck 挡住 |

### 采样预算 / 空桶

| 分支 | 行为 |
|---|---|
| 预算 `(1+2*layers)*sample*refill` | `visited` 只计 `ZRANGE` 成员；达上限停扫桶 |
| zCard=0 且有哨兵 | 不扫 Mongo，借调下一桶 |
| zCard=0 无哨兵 | 同步 `rebuild` 一批；拿不到锁则跳过 |
| 重建完成 zCard=0 | `setEmptySentinel` TTL 枚举 300s |
| `addCar` | ZADD 后 `clearEmptySentinel` |
| wrap | 尾部后再从 rank 0 补一段，计入 visited |

### 快照

| 分支 | 结果 |
|---|---|
| formation null | create 返回 null |
| fighterID/guardUuid/intelId/droneUUID>0 但切片缺失 | null |
| 合法全 0 / 未上阵 | 空切片 + setter 置 `initProgress`，`isValid=true` |
| `isValid` 再拦 cache 三模块未 init | false |

## 维度结论

| 维度 | 结果 |
|---|---|
| 返回契约一致性 | PASS：失败码字段语义稳定；成功 `today_escort_count` 来自 fresh 模型 |
| 分支与边界 | **FAIL**：CAS 后重试被 IDLE 预检误杀；重建未续跑 cursor |
| 状态流转 | **FAIL**：冻结→插车→CAS→ZADD 顺序在首次请求正确；崩溃后同请求无法走恢复 |
| 链路闭环 | RISK：生产 `ProductionSnapshotSource` 不读 live 编队 |
| 幂等/补偿/重试 | **FAIL**：槽已应用断点的同请求重试不幂等成功，pending 卡住 |
| 变量语义 | PASS：`rev`/`lao`/`bid`/`et` 未混用次数与品质 |
| 项目专项 | 见下表 |

## 游戏服专项模式对照

| 模式 | 结论 |
|---|---|
| 并发重入与竞态 | PASS：外层 PLAYER_LOCK 串行同一玩家发车 |
| 分布式锁缺陷 | WARN：重建锁 token 固定 `"rebuild"`，跨节点可误释放（I2） |
| 缓存与持久化不一致 | 设计：Mongo 车真源，ZSet 派生；CAS 成功 ZADD 失败靠恢复补（被 M1 打断） |
| 缓存已更新持久化未完成 | M1：Mongo 已 RUNNING，协议重试失败，pending 不收口 |
| 恶意输入与越权 | PASS：slot 服务端校验；匹配过滤自己/同军团 |
| 请求顺序 | PASS：窗口 20928 不发车（单测覆盖） |
| 测试入口误用 | N/A |
| 关键副作用非原子 | **FAIL**：跨文档顺序正确但收口前崩溃不可恢复 |
| 奖励记录与回包 | N/A（发车无扣费） |
| 补偿/重试不幂等 | **FAIL**：同 request 在槽已应用时应成功重放，实为 20920 |
| 跨天重置 | PASS：入口 `checkDailyReset`；次数在 CAS 时 +1 |
| LAZY_RESET_UNPERSISTED | N/A（本方法为写入口且重置走 saveCritical） |
| LIMIT_STATE_POISONING | PASS：先重置再 precheck 次数 |
| 单测内存断言假象 | WARN：崩溃用例只覆盖「仅冻结」；未冷注入「槽已 RUNNING + pending」 |
| 中断恢复 | **FAIL**：DC-8.3 槽已应用断点 |
| 日志可追溯 | PASS：快照无效 / recover fail 有 pid |
| 旧数据读取 | N/A |
| 删号墓碑过滤 | N/A 本 Task 匹配未接墓碑（DC-2.3 后续） |

## 红队推演

1. **乱序**：不先 GET_INFO 直接 START：入口自带跨天重置与 IDLE/次数校验。PASS。
2. **跨天**：昨日冻结、今日 recover：次数按今日 +1，槽状态不因重置改变。可接受。
3. **中间态中断**：插车成功且 CAS RUNNING+次数成功后、ZADD 或清 pending 前崩溃 → 同 `request_id/seq` 重试。 **FAIL（M1）**。

## 发现

### M1 — `precheckStart` 挡在恢复之前，CAS 后崩溃无法按 DC-8.3 收口

- **级别**: MAJOR
- **分类**: 状态流转 / 幂等补偿 / 链路闭环
- **证据**:
  - `CaravanCommandService#startEscort` 约 391–413：先 `precheckStart`（非 IDLE → `CARAVAN_ERROR_SLOT_NOT_IDLE` 20920），再 `freeze`/`recoverStartEscort`。
  - `#recoverStartEscort` 1030–1051：已用 `lastAppliedOperationId` 防重复计数，ZADD 在 CAS 之后，符合 DC-8.3。
  - `TestCaravanStartAndMatching#testCrashRecoveryDoesNotDuplicateCarOrCount` 只覆盖 `applyStartInRequest=false`（槽仍 IDLE）后再 apply，**没有**「槽已 RUNNING + pending 仍在」的冷重载。
  - 生产 `recoverOtherPending` 仅 `autoApplyAfterCommit()` 为真才 `applyPending`；发车失败路径也 **未** `enqueuePendingApply`。
- **风险**: 进程在「车已建、槽 RUNNING、次数已 +1」之后、清 pending 之前崩溃：客户端同请求重试得到 20920，看起来发车失败；pending 长期占用，刷品质/解锁被 20927 堵住；若 ZADD 未执行，车不可匹配且无法靠同请求补 ZADD。违反 DC-8.3「槽已应用则不重复计数、ZADD 幂等收口」与「任何阶段不产生空槽在途车」。次数不会双加，但**命令不可恢复**。
- **修复建议**: 同 hash 且 `pending.type=START_ESCORT` 时 **跳过 IDLE 预检，直接 `recoverStartEscort`**；仅新建冻结前做 `precheckStart`。CAS 后失败须入队 apply。补单测：人工把槽打成 RUNNING+lao=opid、pending 仍在、池中无 member，同 request 重试后次数仍为 1、ZADD 一次、pending 清空。
- **QA 前必须修复**: 是

### M2 — 空桶 Mongo 重建只同步一批且不续跑 cursor

- **级别**: MAJOR
- **分类**: 契约一致性 / 链路闭环
- **证据**:
  - DC-2.2：单次请求最多一批，**剩余批次投递同一 bucket 串行任务**；最后一批才写空哨兵。
  - `handleEmptyBucket` 只 `rebuildBucketFromMongo(bucketId, null)`。
  - `rebuildBucketFromMongo`：`complete=false` 时设置 `nextCursor` 后返回，**无异步续跑**。
  - 下次空桶仍从 `cursor=null` 扫第一页。
- **风险**: Redis 丢索引后，每桶最多 `rebuild_batch_size` 辆车进池；同批仍 RUNNING 时 zCard>0 不再重建，尾部车长期不可被匹配（不公平，非双车）。
- **修复建议**: 未 complete 时投递同 `CARAVAN_BUCKET_REBUILD_LOCK:{bucketId}` 串行任务带 cursor 续跑；持锁失败不写完成哨兵（现已不写，保留）。
- **QA 前必须修复**: 是

### M3 — 生产快照源未读取 live 编队，发车固化「合法空快照」

- **级别**: MAJOR
- **分类**: 契约一致性 / 数据语义
- **证据**: `CaravanDefenseSnapshotFactory.ProductionSnapshotSource#copyFormation` 返回 `new DevelopFormationParams()`；`fighterRecord`/`intelligence`/`drones` 恒空/null。`isValid` 对全 0 声明判合法空切片（DR-1.1 / 单测 `testLegalEmptySlicesAreInitialized`）。`CaravanCommandService()` 生产构造走该 Factory。
- **风险**: 所有线上发车都会通过无效判定并固化空防守；后续 CARAVAN_PVP 按空壳推演，与 BR-4/DR-1.1「发车瞬间固化当前阵容」相反。不是「声明 UUID 缺失 → 2006」，而是 **有阵容也被当成未上阵**。
- **修复建议**: `copyFormation` 接现网编队拷贝；fighter/equip/drone/guard/intel 走对应 Helper；声明正 UUID 而 Helper 返回空仍保持现有 fail-closed。
- **QA 前必须修复**: 是（若本 Task 明确约定生产接线属后续 Task，可降为范围外，但当前生产入口已调用，不能当未接线）

### W1 — `acceptCandidates` 的 budget/visited 形参未使用

- **级别**: MINOR
- **分类**: 可维护性
- **证据**: `CaravanBucketPoolHelper#acceptCandidates` 签名含 `budget, visited`，方法体不读取；预算只在 `ZRANGE` 累加。与 DC「候选读取上限」按 Redis 窗口计一致；单测 `testCandidateReadNeverExceedsConfiguredBudget` 用 `(1+2*layers)*sample*refill`。
- **风险**: 后续改过滤循环易忘记预算。Mongo `loadCars` 不受该上限约束（契约也未要求 Mongo 条数上限）。
- **修复建议**: 删死参或在加入 picked 前二次校验 visited。非门禁。
- **QA 前必须修复**: 否

### I1 — 装备 UUID 声明缺失未纳入 `isValid`

- **级别**: INFO
- **分类**: 分支边界
- **证据**: 战机/哨卫/机魂/无人机有「声明>0 但切片空 → null」；`equipUUIDList` 有正 ID 而 `wornEquips` 空列表时仍可能 `isValid=true`。
- **风险**: 弱于 DR-1.1 对「声明存在但切片缺失」的字面覆盖。
- **QA 前必须修复**: 否

### I2 — 重建锁 token 固定字面量 `"rebuild"`

- **级别**: INFO
- **分类**: 分布式锁
- **证据**: `ProductionIndexStore.rebuildToken`。Lua 释放按 token 匹配，他节点可用同一 token 释放。
- **修复建议**: 每批 UUID token。
- **QA 前必须修复**: 否

## 历史 vs 本次

- **本次引入**: 发车冻结/插车/CAS/ZADD 顺序；有界采样；空桶哨兵；快照 `isValid`。M1/M2/M3 均为本 Task 引入或本 Task 生产入口暴露。
- **PRE_EXISTING_LEGACY**: 窗口/pending 机在既有 `mutateSlot`；发车未复用 Receipt reconciler（发车无 Player 扣费，属 DC-8.3 独立恢复，但因此更依赖同请求 `recoverStartEscort`）。

## 未验证盲区

- 未重跑 JUnit（审查纪律）；建议修复后跑 `TestCaravanStartAndMatching`。
- 未验证 `DevelopFormationParams` JSON 往返后 `initProgress` 是否仍使 `isValid` 为 true（单测只断言冻结后昵称）。
- 匹配过滤删号墓碑未实现，标后续 DC-2.3，不记本 Task FAIL。

## 门禁

存在 MAJOR（M1/M2/M3）。结论 **`NEEDS_FIX`**。拦截 QA；路由 **IMPLEMENTATION**。
