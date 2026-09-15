# CaravanGuard 简化改造计划

> 状态：设计变更草案，供后续模型执行。
>
> 本计划记录已经确认的简化方向，但暂不修改生产代码，也暂不替代 `01_server_rules.md` 和 `06_design_contract.md`。正式实施前，应先按本计划修订 01/06 并重新完成设计确认。

## 1. 改造背景

当前实现按照“任意持久化断点均可自动恢复”的目标设计，引入了：

- 多阶段掠夺 operation 状态机；
- 每日 quota 预占/提交模型；
- Player Receipt；
- Player lock token fencing；
- 异步 durability reconciler；
- 玩家内部 `PendingCaravanCommand`；
- 登录和主界面历史 operation 恢复扫描；
- 多套租约、回执和断点恢复测试。

这套机制能覆盖服务器进程退出、Redis/Mongo 写入不确定、多节点旧线程晚写等极端场景，但实现复杂度、公共基础设施侵入和维护成本明显高于该玩法的业务价值。

CaravanGuard 的 PVP 是同步离线推演：服务端收到请求后，在一次请求中快速算出胜负和回放帧，不存在实时房间、玩家操作等待或异步战斗回调。因此本次决定收缩可靠性目标，回归项目常规业务实现方式。

## 2. 已确认的复杂度边界

### 2.1 必须保证

1. 正常请求链路完整执行时，业务结果正确。
2. 同一玩家的操作由项目统一 `PLAYER_LOCK` 串行化。
3. 同一镖车的掠夺、到期、领奖和删号更新必须互斥。
4. 车锁内必须重新读取并校验车的最新状态。
5. `CaravanCarModel` 的关键更新继续使用 Mongo 条件更新，防止并发覆盖。
6. 客户端重复点击不得在已经完成结算后重复领取或重复扣同一辆车。
7. Mongo/Redis/Player 保存明确失败时，本次请求不得返回成功。
8. 所有失败必须记录足够的结构化日志，便于人工查错和补偿。

### 2.2 明确不保证

1. 服务器进程在请求执行中途退出后的自动续跑。
2. Redis 或 Mongo 整体故障时的跨存储事务补偿。
3. 战果或扣车已经发生、但攻击方奖励尚未写入时的历史补发。
4. 登录、查询对手、主界面或刷新品质协议补发旧掠夺奖励。
5. 通过 Player Receipt 判断历史操作是否已经写入。
6. 通过后台 reconciler 自动完成跨 Redis/MySQL/Mongo 的断点收口。

### 2.3 故障处理原则

发生极端故障时：

- 当前请求失败或连接中断；
- 不通过后续业务协议自动恢复攻击奖励；
- 依靠 `operationId/carId/playerId/stage` 等结构化日志排查；
- 必要时使用 GM 或运维脚本人工补偿；
- 不允许极端故障恢复机制污染日常高频登录与查询路径。

## 3. 数据并发结论

### 3.1 `CaravanPlayerModel.revision`：建议删除

结论：在目标简化架构中，删除 `CaravanPlayerModel.revision` 及 JSON/Mongo 字段 `rev`。

理由：

- 玩家槽位、品质、今日次数和匹配白名单都由玩家自己的协议修改；
- 所有这些协议都带 `playerId`，由统一 `PLAYER_LOCK:{playerId}` 串行；
- 攻击其他玩家时，不修改防守方的 `CaravanPlayerModel`；
- 删除异步 reconciler、登录 operation 恢复和 pending command 后，不再存在常规后台写者；
- `revision` 当前的大量用途，本质上是在支撑极端故障恢复，而不是正常玩家并发。

删除前必须满足的约束：

1. 所有 `CaravanPlayerModel` 写入口确认位于统一玩家锁内；
2. `CARAVAN_GET_INFO` 的跨天和到期状态写入也在玩家锁内；
3. `CARAVAN_GET_OPPONENTS` 保存白名单时仍在玩家锁内；
4. 删除所有异步修改该模型的任务；
5. DAO 不允许从旧 Redis 缓存整档覆盖 Mongo 新值；写成功后刷新或删除缓存。

目标 DAO 语义：

```text
玩家锁内读取当前模型
→ 修改内存对象
→ 按 _id 保存/更新 Mongo
→ Mongo 成功后刷新 Redis 缓存
→ 任一失败返回 false、删除可疑缓存并记录日志
```

不再需要：

- `caravan_player_rev` 索引；
- `_id + rev` CAS；
- `saveCritical(playerId, expectedRevision, model)` 签名；
- 调用方的 revision 重读和冲突恢复分支。

可保留一个语义明确的 `save(Player/PlayerId, model)` 方法，返回真实保存结果。

### 3.2 `CaravanCarModel.revision`：保留

结论：保留 `CaravanCarModel.revision` 和 Mongo 字段 `rev`。

一辆车可能被以下不同主体修改：

- 多个不同攻击者；
- 车主查询到期状态；
- 车主领奖；
- 玩家删号清理；
- 后续公会列车参与者。

这些请求不共享同一个玩家锁。Redis 车锁负责正常互斥，Mongo revision 负责在锁异常、锁租期边缘或旧对象提交时阻止覆盖，属于低复杂度、高收益的并发底线。

继续保留：

- `CARAVAN_CAR_LOCK:{carId}`；
- 车锁内 fresh read；
- `_id + rev + 业务状态` 条件更新；
- 更新成功后 `$inc rev`；
- CAS 失败即终止本次请求、重新读取用于日志，不盲目重试覆盖。

### 3.3 其他 revision

- `CaravanRobQuota.revision`：随整个 quota 模型删除。
- `CaravanGuildOccupancy.revision`：P1 不触碰。公会车天然存在多成员并发，P2 实施时继续保留。

## 4. 目标架构

### 4.1 玩家模型目标字段

`CaravanPlayerModel` 保留：

- `playerId`
- `todayEscortCount`
- `todayRobCount`
- `lastDailyResetDate`
- `unlockedSlots`
- `slots`
- `targetOpponentCarIds`
- `opponentsGenerateTime`

删除：

- `revision`
- `pendingCommand`
- 槽位上的 `lastAppliedOperationId`

### 4.2 镖车模型目标字段

`CaravanCarModel` 保留正常业务字段和 `revision`。

若掠夺改为全程持有短时车锁，则删除：

- `activeRobOperationId`
- `activeRobStartedAt`
- `appliedRobOperationIds`

领奖建议继续保留显式状态 `FINISHED -> CLAIMING -> SETTLED`。网络丢包后客户端重试时，已 `SETTLED` 的车可以明确拒绝，避免正常重试重复领奖。

`claimOperationId/appliedClaimOperationId` 是否保留：建议删除。`CLAIMING/SETTLED` 状态和车锁已经能处理正常并发；奖励写入后服务器立刻宕机造成的重复风险属于本次明确不自动恢复的极端范围，交由日志与人工处理。

### 4.3 掠夺日志目标

保留服务端生成的 `operationId`，但只用于日志追踪和战报主键，不用于客户端请求重放。

将当前七阶段恢复状态简化为审计状态：

- `PROCESSING`：已经进入合法战斗；
- `SUCCESS`：正常结算完成；
- `FAILED`：中途失败，记录失败阶段和原因。

采用三态审计状态，不再保留自动恢复语义。它能提升人工差错定位能力，同时避免重新引入多阶段补偿状态机。三种状态都在创建时设置统一的审计 TTL（建议 30 天）；即使进程退出后记录停留在 `PROCESSING`，也只用于排查并最终自动清理，不允许后台续跑。

删除：

- `expectedCarRevision`
- `leaseToken`
- `leaseUntil`
- `ownerNodeId`
- 按状态自动恢复的 DAO 查询与 CAS 流程

建议新增或明确保留的审计字段：

- `operationId`
- `attackerId`
- `ownerId`
- `carId`
- `stage`
- `isWin`
- `deductRewards`
- `rewardGranted`
- `errorCode/errorMessage`
- `battleTime`
- `fightId`

### 4.4 每日掠夺次数

删除 `CaravanRobQuota`、`CaravanRobQuotaDao` 和 `caravan_rob_quota`。

`CaravanPlayerModel.todayRobCount` 改为唯一业务计数：

- 在攻击方玩家锁内校验上限；
- 战斗已经实际开始并得出结果后 `todayRobCount + 1`；
- 战前校验失败不增加；
- 玩家锁获取失败直接返回失败；
- 不再使用 reserved/committed 两套集合。

由于同一玩家的请求已被 `PLAYER_LOCK` 串行，正常情况下不会突破次数上限。

## 5. 简化后的业务链路

### 5.1 解锁槽位

```text
玩家锁内读取最新 Player 和 CaravanPlayerModel
→ 校验槽位、等级/VIP和消耗
→ 扣除资源
→ 立即保存 Player
→ 修改并保存 CaravanPlayerModel
→ 全部成功后返回 consume_items
```

删除 `PendingCaravanCommand`、COST Receipt 和异步耐久化。

若 Player 已保存但 CaravanPlayerModel 保存失败：返回失败并记录 `playerId/slotId/cost/stage`，后续人工补偿；不自动重放。

### 5.2 刷新品质

```text
玩家锁内完成全部校验
→ 一次生成随机品质和保底结果
→ 扣除资源并保存 Player
→ 更新品质/保底并保存 CaravanPlayerModel
→ 成功后返回结果
```

请求执行期间不会重新随机。服务器中途退出后的结果不恢复，客户端再次请求视为新一次刷新。

### 5.3 发车

推荐顺序：

```text
玩家锁内校验
→ 冻结 carId、品质、奖励、时间和防守快照
→ 插入 CaravanCarModel
→ 更新槽位和今日发车次数并保存 CaravanPlayerModel
→ 加入 Redis 分桶
→ 返回成功
```

选择“先插车、后占槽”的原因：中途失败最多产生未入池的孤立车，比“槽位 RUNNING 但车不存在”更容易人工清理，也不会直接卡住玩家槽位。

任一步骤失败都记录 `playerId/carId/slotId/stage`。不再通过 pending command 自动补建或续跑。

### 5.4 匹配

匹配池的现有有界抽样、无效项清理和桶级重建与本次极端事务恢复无关，建议保留。

匹配成功后，在玩家锁内直接保存 `targetOpponentCarIds`。不再使用玩家模型 revision。

### 5.5 掠夺

目标链路：

```text
攻击方玩家锁内检查功能、次数和匹配白名单
→ 获取 CARAVAN_CAR_LOCK
→ fresh read 镖车并二次校验
→ 同步执行 PVPFightHelper.calOnePVPFight
→ 今日掠夺次数 +1 并保存 CaravanPlayerModel
→ 战胜时用 _id + rev + RUNNING 条件更新镖车奖励/被掠次数
→ 战胜时给攻击方发奖并立即保存 Player
→ 写最终战报和回放
→ 释放车锁
→ 全部成功才返回 result=1
```

约束：

- 战斗继续使用发车防守快照；
- 不获取防守方玩家锁；
- 车锁覆盖整段同步战斗与结算；
- 车锁租期应根据实测 P99 留出足够余量，建议先使用 30 秒；
- Mongo car revision 仍是最终并发保护；
- 车 CAS 失败不发攻击奖励，记录并返回失败；
- 车扣减成功但 Player 奖励保存失败时不补发，写高优先级差错日志；
- 不创建 quota reservation，不维护 lease heartbeat，不启动恢复扫描。

### 5.6 到期和领奖

`GET_INFO` 只处理玩家自己槽位绑定车辆的到期状态：

```text
读取玩家槽位
→ 对非空槽位读取对应镖车
→ 到期则移出分桶
→ 车锁内 fresh read
→ car rev CAS：RUNNING -> FINISHED
→ 保存玩家槽位 FINISHED
```

不再按攻击方扫描历史战斗日志。

领奖链路：

```text
玩家锁 + 车锁
→ fresh read 并校验 FINISHED
→ car rev CAS：FINISHED -> CLAIMING
→ 发放剩余奖励并立即保存 Player
→ car rev CAS：CLAIMING -> SETTLED
→ 槽位复位 IDLE 并保存 CaravanPlayerModel
→ 返回 collected_items
```

已 `SETTLED` 的车再次请求必须失败。中途宕机造成的 `CLAIMING` 差错不自动补偿，记录完整日志供人工处理。

## 6. 删除和收缩清单

### 6.1 直接删除候选

- `CaravanPlayerDurabilityReconciler`
- `CaravanPlayerCommitFence`
- `CaravanOperationRecoveryService`
- `PendingCaravanCommand`
- `CaravanRobQuota`
- `CaravanRobQuotaDao`
- `CaravanReceipt`
- `CaravanReceiptData`

删除前用 `rg` 确认没有其他功能复用；这些类当前均为 Caravan 私有机制。

### 6.2 公共类回退点

- `PlayerProcessImpl`
  - 删除每次请求 finally 中的 `CaravanPlayerDurabilityReconciler.schedulePending`；
  - 删除登录时 `recoverPendingOperationsOnLogin`。
- `AirData`
  - 删除 Caravan Receipt 新字段。
- `PlayerMapper` / `PlayerMapperImpl`
  - 删除 Caravan 专用 `updateCaravanCritical`；
  - Caravan 资源变化恢复使用项目既有 `update/updateNow`。
- `PlayerLockContext`
  - 若只为 Caravan token fencing 新增，则删除；
  - 如果已被其他业务复用，则仅删除 Caravan 依赖，不做公共回退。
- `PlayerIDLockHelper`
  - 删除 lock token 上下文写入；
  - 可保留 `CARAVAN_ROB_OPPONENT` 的较长普通玩家锁租期，建议 30 秒。
- `RedisLockEnum`
  - 删除 `CARAVAN_PLAYER_COMMIT_LOCK`；
  - 保留 `CARAVAN_CAR_LOCK`、公会占用锁和分桶重建锁。
- `MongoDBUtils.MongoEntryType`
  - 删除 `CARAVAN_ROB_QUOTA` 集合登记。

### 6.3 服务类修改点

- `CaravanGuardHelper`
  - 删除 `recoverPendingOperationsOnLogin`；
  - 删除 `recoverPendingOperations`；
  - `getInfo` 仅执行跨天和自己槽位到期处理；
  - 简化 `settleRob`，不再驱动 operation 恢复状态机。
- `CaravanCommandService`
  - 删除 pending command 创建、恢复和 Receipt 分支；
  - 改为玩家锁内同步执行并立即保存。
- `CaravanRobService`
  - 删除 quota、lease、heartbeat、active operation 和恢复链；
  - 保留车锁、fresh read、二次校验、奖励计算和 car revision CAS。
- `CaravanClaimService`
  - 删除 Receipt/reconciler；
  - 保留 `CLAIMING/SETTLED`、车锁和 car revision CAS；
  - 到期处理不等待或恢复历史 operation。
- `CaravanBattleLogDao`
  - 删除按攻击方查询非终态操作；
  - 删除 lease/status 恢复 CAS；
  - 保留战报查询、回放关联和终态 TTL。
- `CaravanGuardDeleteCoordinator`
  - 收缩为删玩家模型、将名下车辆出池/取消、清缓存；
  - 删除 Receipt、commit lock、operation recovery 等协调逻辑；
  - 保留必要日志和幂等删除。

## 7. 日志和人工补偿要求

复杂恢复删除后，日志成为安全边界的一部分。以下阶段必须统一记录：

- `ROB_START`
- `ROB_BATTLE_DONE`
- `ROB_COUNT_SAVED`
- `ROB_CAR_DEDUCTED`
- `ROB_REWARD_SAVED`
- `ROB_COMPLETE`
- `CLAIM_START`
- `CLAIM_REWARD_SAVED`
- `CLAIM_COMPLETE`
- `ESCORT_CAR_INSERTED`
- `ESCORT_SLOT_SAVED`
- `ERROR`

每条关键日志至少包含：

```text
operationId, playerId, carId, slotId, stage,
isWin, carRevisionBefore, carRevisionAfter,
rewardDigest, errorCode, exception
```

奖励明细可记录摘要和数量，避免在普通日志中写过大的完整 Player 或战斗帧。

建议提供只读排查工具：按 `operationId/carId/playerId` 查询战报、车状态、玩家押镖状态和相关日志。人工补偿工具另行授权，不与查询协议混用。

## 8. 数据兼容与上线策略

实施前先确认 CaravanGuard 是否已经在正式环境产生数据。

### 尚未上线或确认无数据

- 可以直接删除无用字段和集合登记；
- 不需要迁移旧 `rev/pc/receipt/quota/lease` 数据；
- 清理测试库后重新建索引。

### 已经上线并存在数据

- Java 模型删除字段时 FastJSON/Mongo 需允许忽略旧字段；
- 旧 `caravan_player.rev/pc` 可以保留在历史文档中但不再读取；
- 旧 quota 集合先停止写入，观察一个自然日后再下线；
- 非终态旧 operation 上线前必须一次性列出并人工决定取消或收口；
- 不能让旧节点和新节点长期混跑，因为两套结算语义不同；
- 应先关闭功能入口，全节点升级后再重新开启。

## 9. 文档修改计划

正式实施前，按以下顺序修改文档：

1. `01_server_rules.md`
   - 增加“只保证正常请求与常规并发，不保证基础设施故障自动补偿”；
   - 明确异常奖励不补发、依靠日志人工处理；
   - 明确正常客户端重试仍不得重复领奖；
   - 保留同车互斥、提交前二次校验和失败不返回成功。
2. `06_design_contract.md`
   - 删除 Player Receipt、pending command、reconciler、quota、lease 和恢复扫描契约；
   - 删除 `CaravanPlayerModel.rev`；
   - 保留 `CaravanCarModel.rev` 和 car CAS；
   - 重写掠夺、领奖、删号与日志章节；
   - 将极端故障改为显式非目标和人工运维风险。
3. `README.md`
   - 在代码改造完成后同步为简化后的实际架构；
   - 当前实施前继续描述现有代码，避免误导维护者。
4. `05_test_plan.md` / `05_test_coverage.json`
   - 删除只验证 Receipt、lease heartbeat、reconciler、quota 的用例；
   - 保留正常链路、并发、重复请求、状态校验、资源同步和日志断言。
5. `04_change_impact.json`
   - 重新评估公共 Player 锁/Mapper 回退、存储字段删除和协议兼容影响。

## 10. 实施任务拆分

每个任务完成后先定向测试，再进入下一个任务，避免一次性删除导致无法定位回归。

### Task 1：契约收缩

- 修改 01、06、README、04 和测试覆盖计划；
- 明确未上线/已上线数据策略；
- 完成设计审查和人工确认；
- 不改生产代码。

### Task 2：移除 Player Receipt 与异步耐久化

- 删除 Receipt 模型、commit fence、reconciler；
- 回退 `AirData`、`PlayerMapper`、`PlayerProcessImpl` 的 Caravan 专用接入；
- 资源变化改回同步 `PlayerMapper.update/updateNow`；
- 编译并回归非 Caravan Player 保存逻辑。

### Task 3：简化 `CaravanPlayerModel`

- 删除 `revision/pendingCommand/lastAppliedOperationId`；
- 简化 `CaravanPlayerDao`；
- 重写解锁、刷新、发车和匹配白名单保存；
- 覆盖玩家锁内串行、跨天与保存失败。

### Task 4：简化掠夺链路

- 删除 quota、租约、heartbeat 和 operation 自动恢复；
- 车锁覆盖同步战斗与结算；
- 保留 car revision CAS；
- 将战报改为审计用途；
- 覆盖两人同时攻击、重复请求、战败计次、胜利扣奖和失败日志。

### Task 5：简化到期、领奖和删号

- `GET_INFO` 只处理自己槽位到期；
- 删除登录扫描；
- 领奖保留 `CLAIMING/SETTLED` 与 car CAS；
- 删号收缩为业务数据和索引清理；
- 覆盖重复领奖、到期与掠夺互斥、删号后不再匹配。

### Task 6：清理遗留字段、索引和测试

- 删除无引用类、Redis key、Mongo 集合登记和旧索引；
- 更新序列化测试；
- 删除只针对旧恢复架构的测试；
- 执行 Caravan 定向测试、公共 PVP 表征测试和完整编译。

### Task 7：最终审计

- 检查不存在登录/GET_INFO 历史战报扫描；
- 检查不存在其他协议补发掠夺奖励；
- 检查所有玩家模型写入均持有玩家锁；
- 检查所有车关键写入均持有车锁并使用 car revision CAS；
- 检查资源保存明确失败时不会返回成功；
- 检查关键失败阶段都有结构化日志。

## 11. 最小回归清单

1. 解锁槽位只扣一次资源。
2. 刷新品质只升不降，保底正确，失败不改状态。
3. 发车创建一辆车、占用一个槽位、次数增加一次、正确入池。
4. 匹配过滤自己、同军团、过期、满掠夺次数和非 RUNNING 车辆。
5. 两名攻击者同时攻击同一辆车，最多一人完成结算。
6. 战败消耗攻击次数但不扣车奖励。
7. 战胜扣车不低于保底，奖励只出现在本次掠夺响应。
8. 满 N 次后立即出池。
9. 到期后不能再被攻击，槽位变为 FINISHED。
10. 领奖后车 SETTLED、槽位 IDLE、奖励只发一次。
11. 登录和 `GET_INFO` 不查询攻击方历史 operation。
12. 防守方使用发车快照，不读取或修改 live Player。
13. 公共竞技场、星际争霸等既有 PVP 行为不变。
14. 明确的 Mongo/Redis/Player 保存失败返回失败并产生日志。

## 12. 实施完成标准

- `CaravanPlayerModel` 不再包含 `rev` 和 pending command；
- `CaravanCarModel` 继续包含 `rev`，关键更新仍为 CAS；
- 不存在 Player Receipt、reconciler、quota 和登录恢复扫描；
- 非掠夺协议不会发放或返回历史掠夺奖励；
- 正常业务、常规并发和客户端重复操作测试通过；
- 极端故障明确记录为不自动恢复，并具备足够排查日志；
- 编译、Caravan 定向测试和公共 PVP 回归通过；
- 01、06、README、测试计划与最终代码一致。

## 13. 给后续实施模型的执行提示

这是行为、存储和并发设计变更，必须按 T3 执行，不能把它当作删除几个类的 T2 清理。

开始修改前必须：

1. 读取本计划全文；
2. 读取 `01_server_rules.md`、`06_design_contract.md` 和 `README.md`；
3. 检查当前 `00_workflow_state.json`；
4. 先修订并确认需求/设计契约；
5. 用 `rg` 列出 Receipt、reconciler、pending、quota、revision 和 recovery 的全部引用；
6. 按 Task 2～6 分阶段实施，不做一次性全删；
7. 不修改公共 PVP 算法，只删除 Caravan 对公共 Player 持久化基础设施的专用侵入。
