# CaravanGuard 开发与设计说明

> 面向玩法策划、服务端开发、客户端开发和测试人员的阅读入口。
>
> 本文用于解释玩法如何运转、为什么这样设计，以及代码应从哪里阅读。它不是机器交付门禁的替代品：业务规则以 [01_server_rules.md](./01_server_rules.md) 为准，字段、状态迁移、并发和持久化的精确约束以 [06_design_contract.md](./06_design_contract.md) 为准。

## 1. 一句话理解玩法

CaravanGuard 是一个运行在普通游戏服上的异步 PVP 押镖玩法：

- 车主选择一个槽位，刷新品质并发车。
- 发车时冻结奖励、防守阵容和战力。
- 镖车在运输期间进入全服匹配池。
- 其他玩家匹配到镖车后，服务端立即完成一次离线 PVP 推演。
- 攻击胜利时，从镖车剩余物资中扣除一部分并在本次掠夺响应中发给攻击方。
- 运输到期后，车主手动领取剩余物资，槽位才重新可用。

它不是实时房间战斗，不要求防守方在线，也没有地图行军过程。

## 2. 当前版本范围

当前 P1 完整开放个人押镖：

- 槽位解锁
- 品质刷新和保底
- 发车
- 全服匹配
- 掠夺与离线战斗
- 战报和回放
- 运抵后手动领奖
- 跨天、删号与故障排查日志

公会列车只预留数据模型，不开放指定车长、准备、排队、发车、掠夺和领奖协议。匹配结果中的公会列车位置当前固定为空。

## 3. 玩家看到的完整流程

```text
进入玩法
  │
  ├─ 查看槽位和今日次数
  │
  ├─ 选择空闲槽位
  │    ├─ 可选：刷新品质（可升可降；第 6 次及以上保底为 SR）
  │    └─ 发车
  │
  ├─ 镖车进入全服匹配池
  │    ├─ 被掠夺失败：物资不变
  │    └─ 被掠夺成功：扣减部分物资，成功次数 +1
  │
  ├─ 到期后转为待领取
  │
  └─ 车主手动领取剩余物资，槽位恢复空闲
```

几个容易误解的规则：

- 发车后，品质、原始奖励、防守阵容和分桶战力全部冻结，不随车主后续养成变化。
- 只有攻击方胜利才消耗一次今日掠夺次数并扣车物资；战败不消耗次数，也不改变车辆物资和成功被掠次数。
- 成功被掠达到配置次数后，镖车只是不再进入匹配池；它仍继续运输，车主仍可在到期后领取剩余物资。
- 到期不自动领奖、不发邮件，也不自动释放槽位。
- 客户端重复发送掠夺请求，会被视为新的尝试，不会重放上一次结果。
- 掠夺奖励只属于本次掠夺响应；服务器异常导致奖励未发出时，后续登录、查询或刷新协议不会补发旧奖励。

## 4. 三套状态不要混在一起

CaravanGuard 同时存在槽位状态、镖车状态和掠夺操作状态。它们服务于不同目的。

### 4.1 槽位状态

槽位描述玩家界面上的占用情况。

```text
LOCKED ──解锁──> IDLE ──发车──> RUNNING ──到期──> FINISHED ──领奖──> IDLE
```

| 状态 | 含义 | 允许的主要操作 |
|---|---|---|
| `LOCKED` | 未解锁 | 解锁 |
| `IDLE` | 空闲，显示待发车预览 | 刷新品质、发车 |
| `RUNNING` | 镖车运输中 | 查看，不可再次发车 |
| `FINISHED` | 已运抵但未领奖 | 手动领奖 |

`FINISHED` 仍占用槽位。只有领奖成功，槽位才回到 `IDLE`。

### 4.2 镖车状态

镖车实体描述运输和领奖的持久化生命周期。

```text
个人车：RUNNING ──到期──> FINISHED ──开始领奖──> CLAIMING ──完成──> SETTLED
                             │
异常或删号可进入 CANCELLED ─┘

公会车预留：PREP ──准备结束──> RUNNING ...
```

| 状态 | 含义 |
|---|---|
| `PREP` | 公会车准备期预留；个人车不经过该状态 |
| `RUNNING` | 正在运输，可进入匹配和掠夺 |
| `FINISHED` | 已到期，等待领取 |
| `CLAIMING` | 奖励提交和槽位复位正在收口 |
| `SETTLED` | 奖励已领，实体关闭 |
| `CANCELLED` | 因删号或异常取消 |

只有 `SETTLED` 和 `CANCELLED` 是可清理终态。未领取的 `FINISHED` 镖车不能被 TTL 删除。

### 4.3 掠夺操作与战报状态

一次掠夺会生成服务端内部 `operationId`，写入 `caravan_battle_log` 作为审计日志与战报主键。

```text
ROB_START (sst=PROCESSING)
   │ 同步 PVP 推演
   ▼
ROB_BATTLE_DONE
   │ 计次保存
   ▼
ROB_COUNT_SAVED
   │ 战胜扣车
   ▼
ROB_CAR_DEDUCTED
   │ 发放战利品
   ▼
ROB_REWARD_SAVED (sst=SUCCESS)
```

若推演失败或任何保存/发奖环节异常，记录 `ERROR` 阶段并将状态更新为 `FAILED (3)`，返回 5001/fail。战败时阶段记为 `ROB_COMPLETE`，状态为 `SUCCESS (2)`。

## 5. 核心数据对象

### 5.1 玩家押镖数据 `CaravanPlayerModel`

每个玩家一份，保存：

- 今日发车次数和今日掠夺次数（`todayRobCount` 为掠夺次数唯一真源）；
- 已解锁槽位数及各槽位状态；
- 品质预览和保底累计次数；
- 当前匹配到的合法目标白名单。

Mongo 集合为 `caravan_player`，遵循项目经典单玩家模型规范（`PlayerMongoModelEntry` 嵌套包装），Redis 保存热缓存。在玩家锁内直接通过 `CaravanPlayerDao.save(playerId, model)` 保存并刷新 Redis 缓存。

### 5.2 运输实体 `CaravanCarModel`

一辆车一份，保存：

- 车主、槽位、固化品质和运输时间；
- 发车时军团、战力和防守阵容快照；
- 原始奖励与当前剩余奖励；
- 成功被掠夺次数；
- 最近战报；
- 公会列车 P2 所需的预留结构。

Mongo 集合为 `caravan_car`，它是镖车状态和剩余物资的真源。更新使用 revision CAS。

### 5.3 战报与掠夺审计日志 `CaravanBattleLog`

`caravan_battle_log` 同时保存可见战报和内部掠夺操作审计日志，`logId` 与 `operationId` 相同。统一 30 天 TTL。

### 5.4 防守快照 `CaravanDefenseSnapshot`

发车时从车主当前阵容提取战斗需要的最小数据切片。掠夺时用它构造纯内存防守方对象，不读取防守方当前 Player，也不修改防守方数据。

这样做有两个目的：

- 保证玩家看到的发车战力和实际被挑战战力一致；
- 避免攻击方请求去获取防守方玩家锁，彻底杜绝跨玩家死锁风险。

## 6. 存储和缓存分工

| 数据 | 主要介质 | 作用 |
|---|---|---|
| 玩家押镖模型 | Mongo + Redis 缓存 | 槽位、次数、匹配白名单 |
| 镖车实体 | Mongo + Redis 缓存 | 运输状态、奖励、防守快照、版本 CAS |
| 战报/审计日志 | Mongo | 掠夺事实、阶段审计、防守战报 |
| 兼容个人车匹配池 | Redis ZSet | 旧版按战力桶抽样；新匹配索引另按战力层 × 品质建 ZSet，score 为车辆到期时间 |
| 新匹配候选缓存 | Redis | 每位攻击方最多缓存 30 个候选车 ID，固定 600 秒；候选本身不授予攻击资格 |
| 新匹配 witness | Redis | 记录最终展示白名单及其新鲜性，覆盖所展示车辆可被攻击的时段；不从候选或冷读 Mongo 重建 |
| 战斗回放 | Redis，3天 TTL | 保存客户端播放所需的战斗帧 |
| 删号墓碑 | Redis | 阻止删号过程中继续提交奖励 |

Mongo 是业务真源，Redis 主要承担缓存、索引、锁和短期数据。匹配索引是派生数据，仅由正常发车、车辆状态变化及刷新有效性校验维护，不作为镖车事实来源。没有后台重建、巡检或请求内扫描补漏；业务已保存后索引维护失败只记录错误，接受漏索引车辆不可见。整批索引丢失时也不自动补回既有车，由后续新发车自然补充车源。

## 7. 主要业务链路

### 7.1 查询主界面 `CARAVAN_GET_INFO`

处理内容：

1. 校验玩法是否开放；
2. 执行自然日懒重置；
3. 检查槽位自愈（若车已 SETTLED，复位槽位为 IDLE）；
4. 检查到期在途车（出池，置 FINISHED 并更新槽位）；
5. 返回槽位、次数和镖车摘要。

### 7.2 解锁槽位 `CARAVAN_UNLOCK_SLOT`

解锁前校验槽位顺序、等级/VIP条件和资源是否足够。在玩家锁内扣除消耗保存 Player，然后新增 IDLE 槽位并调用 `CaravanPlayerDao.save` 落库。任一保存失败返回 5001。

### 7.3 刷新品质 `CARAVAN_REFRESH_QUALITY`

只有绑定的车辆处于 `STATUS_PREP` 准备期时可刷新。在玩家锁内：
1. 读取 `caravan_guard_quality_rate` 计算自由波动的新品质（可升可降，第 6 次起保底品质 5 SR，高品质仍可继续刷新洗格子）；
2. 无论品质是否改变均重新生成一套 8~12 个奖励格子；
3. 扣除材料并保存 Player；
4. 调用 `CaravanCarDao.compareAndSet` 进行 Mongo CAS 更新并驱逐 Redis 缓存。任一保存失败返回 5001。

### 7.4 发车 `CARAVAN_START_ESCORT`

发车时完成以下工作：

1. 校验槽位空闲和今日发车次数；
2. 冻结品质、奖励、运输时间、防守阵容和战力快照；
3. 插入唯一 `CaravanCarModel` 实体；
4. 更新槽位为 `RUNNING`，今日发车次数 +1，保存玩家模型：**若保存失败，自动删除回滚已插入的镖车实体并返回 5001**；
5. 将镖车加入兼容战力桶及当前可用版本的品质 × 战力层索引，返回成功包。

### 7.5 刷新对手 `CARAVAN_GET_OPPONENTS`

新匹配模式用攻击方当前战力确定层，并从按“战力层 × 品质”组织的 Redis ZSet 索引中有界抽样。车辆入索引时按车主发车时冻结的战力重新映射层；攻击方仍按自己的当前战力选层。建池最多缓存 30 辆、有效 600 秒，每次刷新从有效候选中随机展示最多 12 辆；品质为 2..6，SR（5）和 SSR（6）各最多展示 2 辆，缺少的高品质由 G/N/R 补位，不为凑数制造目标。候选不足、预算耗尽或品质缺失时允许少于 12 辆或为空。

建池与补查按距离分阶段扩层（±2、±4、±6、其余层），单次从索引读取 ID 受统一预算限制（默认 120，重复 ID 也计入）；不在请求或后台扫描全库补索引。候选不足时最多每 30 秒补查一次，补查不延长原 600 秒到期时间。新模式由合法配置和启用开关直接控制，不再设置 READY 或发布批次门槛；缺少索引时正常少显示或空展示，真实读取故障仍返回错误。无新匹配配置时保留原匹配分流，但空桶也不触发数据库重建。

已判定失效的车即使删除索引失败，也会从本次候选和展示中剔除；日志记录删除异常，不撤销成功业务。战力边界调整使索引版本和候选上下文变化，不搬迁既有车，允许未写入新版本索引的在途车不可见。没有后续业务触达的过期索引成员可能残留，其到期分值及真实状态校验保证不可用。

最终展示的 ID 才写入玩家白名单，并写入 Redis witness 证明当前名单新鲜；候选缓存不构成攻击授权。掠夺入口继续在车锁内复核车辆状态、次数、军团和冷却，且新模式要求 witness 与玩家白名单一致。非空 witness 覆盖展示车辆仍可被攻击的最长到期时间，空名单保留 600 秒；候选到期不会撤销仍有效的展示授权。

过滤条件包括：

- 不能是自己的车；
- 不能是当前同军团玩家的车；
- 必须是未到期的 `RUNNING` 个人车；
- 成功被掠次数未达到上限；
- 车主不处于删号状态。

有效结果会保存为攻击方当前白名单。掠夺入口只接受白名单中的 `carId`；下一次刷新会替换整个白名单。

### 7.6 掠夺 `CARAVAN_ROB_OPPONENT`

一次正常掠夺的顺序是：

1. 全程持有 `CARAVAN_CAR_LOCK:{carId}`（30 秒）；
2. 校验白名单、次数和背包空间；
3. 插入 `CaravanBattleLog`（`ROB_START`，状态 `PROCESSING`）；
4. 同步调用 `CaravanPvpAdapter` 进行离线推演。**推演失败（null 或 fail）立即返回 5001/fail，不扣掠夺次数，不扣车**；
5. 仅战胜时：自增 `todayRobCount` 并保存玩家模型，保存失败返回 5001 并记 FAILED；
6. 战胜时：CAS 扣减镖车物资和递增被抢次数；调用 `deliverReward` 发放战利品并保存 Player（失败记 FAILED 并返回 5001）；满上限移出索引；战报记 `SUCCESS`；
7. 战败时：不消耗今日掠夺次数、不扣车物资、不递增成功被掠次数；战报记 `SUCCESS`（`isWin=false`）；
8. 释放车锁，返回战斗结果与回放。

### 7.7 领取 `CARAVAN_CLAIM_REWARD`

领奖入口在车锁（30 秒）下执行：
1. 校验槽位与镖车状态（必须为 `FINISHED` 或 `CLAIMING`）；
2. **若车为 `FINISHED`**：CAS 推进为 `CLAIMING`，发放剩余物资并保存 Player（失败返回 5001）；
3. **若车已处于 `CLAIMING`**（重试）：**严格跳过发奖逻辑，绝对不重复发放奖励**；
4. CAS 推进为 `SETTLED` 并写入 30 天 TTL；
5. 调用 `resetSlotIdle` 将槽位复位为 IDLE 并保存（失败返回 5001）；
6. 释放车锁，返回成功回包。

### 7.8 战报与回放

- `CARAVAN_GET_BATTLE_LOGS` 返回车主可见的被掠记录；
- `CARAVAN_GET_BATTLE_REPLAY` 只允许攻击方或车主查看；
- 完整回放保存在 Redis，过期后仍可保留战报摘要，但不能播放动画。

## 8. 并发设计

### 8.1 玩家锁
 
Caravan 协议沿用项目统一的 `PLAYER_LOCK:{playerId}`，保护攻击方或车主自己的 Player 修改。
 
### 8.2 车锁与并发防护

掠夺入口持有 `CARAVAN_CAR_LOCK:{carId}`（租期 30 秒），完整覆盖：读取最新车辆状态、前置校验、离线推演、计次扣除、发奖与物资扣减。

防止并发不一致的核心手段是：
- 30 秒分布式车锁串行化对同一镖车的操作；
- 镖车 `revision` 与 Mongo 条件更新（`compareAndSet`）；
- 战胜后原子扣减剩余物资与递增被抢次数；
- 到期与领奖状态通过 Mongo CAS 推进（`FINISHED -> CLAIMING -> SETTLED`）。

### 8.3 单向锁原则

攻击方请求只获取攻击方玩家锁和目标车锁，永远不获取防守方玩家锁。防守数据来自发车快照。

这是避免两个玩家互相攻击时形成锁环的关键约束。

## 9. 奖励与异常取舍

在简化架构中，奖励发放与数据持久化采用直接事务边界，不再使用跨存储多阶段补偿状态机：

- **掠夺发奖**：战斗获胜后，直接调用 `ItemHelper.addReward` 发放战利品并保存玩家数据（`updateNow`）；若保存失败，战报标记为 `FAILED` 并向客户端返回 5001；
- **领奖防重**：领奖入口通过 `CLAIMING` 中间状态做幂等防重：
  - 首次领奖：`FINISHED -> CLAIMING` 成功后才发放奖励并保存；
  - 若在推进 `SETTLED` 或槽位复位前中断并重试：检测到车已处于 `CLAIMING` 时，**严格跳过发奖方法（调用次数为 0）**，仅补齐 `SETTLED` 推进与槽位复位，彻底杜绝重复发奖；
- **发车回滚**：发车时若插入 Mongo 镖车成功但保存玩家数据失败，**立即调用 `carDao.deleteCar(carId)` 物理删除回滚车辆**，不留孤儿车。

## 10. 跨天、到期与删号

### 跨天

服务器自然日变化后，只重置今日发车和掠夺次数。以下内容不会重置：

- 在途和待领奖镖车；
- 槽位占用；
- 当前品质预览；
- 保底次数；
- 未领取奖励。

所有写入口都要自行执行防卫性跨天检查，不能依赖客户端先打开主界面。

### 到期

到期时间达到不等于槽位自动释放。系统会将 `RUNNING` 推进到 `FINISHED` 并移出匹配池，但仍等待玩家手动领奖。

### 删号

删号在核心清理前通过 `CaravanGuardDeleteCoordinator.beforePlayerDelete` 写入 `DELETING` 墓碑，阻断进行中的领奖与掠夺；核心删除完成后通过 `onPlayerDelete` 置为 `DELETED`，清理玩家商队模型、取消名下在途车并移出匹配池。

## 11. 协议总览

| 协议 | 用途 | 关键返回 |
|---|---|---|
| `CARAVAN_GET_INFO` | 查询槽位、次数和在途车 | `slots`、`today_escort_count`、`today_rob_count` |
| `CARAVAN_UNLOCK_SLOT` | 解锁槽位 | `unlocked_slots`、`slot`、`consume_items` |
| `CARAVAN_REFRESH_QUALITY` | 刷新品质 | `new_quality`、`guarantee_count`、`consume_items` |
| `CARAVAN_START_ESCORT` | 发车 | `car_id`、`slot`、`today_escort_count` |
| `CARAVAN_GET_OPPONENTS` | 刷新合法目标 | `opponents`、`guild_train=null` |
| `CARAVAN_ROB_OPPONENT` | 离线 PVP 掠夺 | `is_win`、`fight_detail`、`collected_items` |
| `CARAVAN_CLAIM_REWARD` | 领取剩余奖励 | `slot`、`collected_items` |
| `CARAVAN_GET_BATTLE_LOGS` | 查看战报 | `battle_logs` |
| `CARAVAN_GET_BATTLE_REPLAY` | 查看回放 | `fight_detail` |

对外字段统一使用 snake_case。奖励和消耗复用项目标准的 `collected_items`、`consume_items` 结构，不直接暴露 Mongo/Redis 字段缩写。

## 12. 当前实现的维护关注点

### 12.1 查询接口不是绝对只读

`CARAVAN_GET_INFO` 会执行跨天重置、到期翻状态和槽位卡死自愈。这些变化必须可靠落库。维护时不能因为协议名是 GET/INFO，就删除保存逻辑或把它当作纯展示方法。

### 12.2 今日掠夺次数唯一真源

简化后已彻底废弃 Quota 预占模型，`CaravanPlayerModel.todayRobCount` 是今日掠夺次数的**唯一真源**。在攻击方玩家锁内校验是否达到上限并自增保存。

### 12.3 30 秒车锁覆盖范围

车锁租期设定为 30 秒，覆盖同步推演与结算全过程。推演若因异常返回 null 或超时，显式返回 5001/fail，不扣减玩家掠夺次数，不扣减车辆耐久。

## 13. 代码阅读导航

| 想了解什么 | 入口类 |
|---|---|
| 协议解析与基础校验 | `CaravanGuardAction` |
| 功能总门面与调用编排 | `CaravanGuardHelper` |
| 解锁、刷新、发车、跨天 | `CaravanCommandService` |
| 掠夺校验、推演和发奖 | `CaravanRobService` |
| 新匹配候选抽样、展示白名单和 witness | `CaravanMatchService` |
| 匹配索引入池、出池和旧桶兼容 | `CaravanBucketPoolHelper` |
| 在线旧四页启动载入与匹配配置访问 | `XLSDataManager`、`ExcelInfo` |
| 到期处理和领奖防重 | `CaravanClaimService` |
| 防守快照生成 | `CaravanDefenseSnapshotFactory` |
| 快照 PVP 推演适配 | `CaravanPvpAdapter` |
| 战报和回放 | `CaravanBattleLogService` |
| 删号墓碑屏障与收口 | `CaravanGuardDeleteCoordinator` |
| 删号事件监听 | `CaravanGuardDeleteListener` |
| Mongo 数据访问 | `CaravanPlayerDao`、`CaravanCarDao`、`CaravanBattleLogDao`、`CaravanGuildOccupancyDao` |

推荐阅读顺序：

1. 本文；
2. `01_server_rules.md`，确认完整业务边界；
3. `CaravanGuardAction` 和 `CaravanGuardHelper`，了解协议入口；
4. 按所维护链路阅读对应 Service；
5. 涉及字段、CAS、锁租期时，查 `06_design_contract.md` 对应 DC/DR 条款；
6. 修改完成后，以 `05_test_plan.md` 和 `05_test_coverage.json` 核对回归范围。

## 14. 文档职责

| 文档 | 主要读者 | 解决的问题 |
|---|---|---|
| `README.md`（本文） | 设计、开发、客户端、测试 | 玩法怎么运转，为什么这样设计，代码从哪里读 |
| `01_server_rules.md` | 策划、产品、开发、测试 | 什么行为是正确的，范围和验收标准是什么 |
| `06_design_contract.md` | 实现 AI、审计 AI、核心服务端开发 | 精确字段、状态迁移、持久化、并发和故障断点如何实现 |
| `05_test_plan.md` | 测试和开发 | 哪些场景必须验证 |
| `04_change_impact.json` / `05_test_coverage.json` | 流程工具和审计 | 变更影响与覆盖关系的机器校验 |

当本文与其他材料出现冲突时，优先级为：当前运行代码与配置 > 已确认的 `06_design_contract.md` > `01_server_rules.md` > 本文。发现冲突时应修正文档，而不是依赖本文改变生产行为。
