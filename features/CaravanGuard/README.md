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
- 跨天、删号和异常恢复

公会列车只预留数据模型，不开放指定车长、准备、排队、发车、掠夺和领奖协议。匹配结果中的公会列车位置当前固定为空。

## 3. 玩家看到的完整流程

```text
进入玩法
  │
  ├─ 查看槽位和今日次数
  │
  ├─ 选择空闲槽位
  │    ├─ 可选：刷新品质（只升不降，有保底）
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
- 掠夺失败也消耗攻击方一次今日掠夺次数，但不会扣车上的物资。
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

### 4.3 掠夺操作状态

一次掠夺会生成服务端内部 `operationId`，用于在车、战斗日志、次数名额和奖励提交之间定位同一次操作。它不是客户端请求幂等键。

```text
PREPARED
   │ 服务端战斗完成
   ▼
BATTLE_DONE
   │ 镖车物资扣减完成
   ▼
CAR_APPLIED
   │
   ▼
REWARD_PENDING
   ├─ 本次请求仍有攻击方上下文：发奖 ─> REWARD_DELIVERED ─> CLOSED
   └─ 异常恢复且已失去请求上下文：CANCELLED，不补发旧奖励
```

战败没有攻击奖励，但仍会提交今日掠夺次数并最终关闭操作。

这套状态机的主要价值不是重放奖励，而是保证异常后可以判断：

- 今日名额是否已经预占或消耗；
- 镖车是否已经被扣过一次；
- `activeRobOperationId` 是否可以安全释放；
- 同一个异常操作是否会重复扣车。

## 5. 核心数据对象

### 5.1 玩家押镖数据 `CaravanPlayerModel`

每个玩家一份，保存：

- 今日发车次数和今日掠夺次数展示值；
- 已解锁槽位数及各槽位状态；
- 品质预览和保底累计次数；
- 当前匹配到的合法目标白名单；
- 刷新品质、解锁槽位、发车等内部在途命令。

Mongo 集合为 `caravan_player`，Redis 保存热缓存。关键修改使用 `revision` 做 Mongo 条件更新，避免旧对象覆盖新状态。

### 5.2 运输实体 `CaravanCarModel`

一辆车一份，保存：

- 车主、槽位、品质和运输时间；
- 发车时军团、战力和防守阵容快照；
- 原始奖励与当前剩余奖励；
- 成功被掠夺次数；
- 当前正在处理的掠夺操作；
- 最近战报；
- 公会列车 P2 所需的预留结构。

Mongo 集合为 `caravan_car`，它是镖车状态和剩余物资的真源。

### 5.3 战报与掠夺操作 `CaravanBattleLog`

`caravan_battle_log` 同时保存可见战报和内部掠夺操作状态，`logId` 与 `operationId` 相同。

这样可以避免另外维护一套与战报重复、又可能不同步的补偿表。非终态操作不设置 TTL；`CLOSED/CANCELLED` 后保留一段时间用于审计。

### 5.4 每日掠夺名额 `CaravanRobQuota`

每日次数的并发准入不能只依赖玩家模型中的整数计数，因此使用独立文档记录：

- `reservedOperationIds`：已经获准、尚未完成战斗的操作；
- `committedOperationIds`：已经实际完成战斗并消耗次数的操作。

限额判断使用 `reserved + committed`，防止同一玩家的长战斗或多节点请求突破每日上限。

### 5.5 防守快照 `CaravanDefenseSnapshot`

发车时从车主当前阵容提取战斗需要的最小数据切片。掠夺时用它构造纯内存防守方对象，不读取防守方当前 Player，也不修改防守方数据。

这样做有两个目的：

- 保证玩家看到的发车战力和实际被挑战战力一致；
- 避免攻击方请求去获取防守方玩家锁，降低跨玩家死锁风险。

## 6. 存储和缓存分工

| 数据 | 主要介质 | 作用 |
|---|---|---|
| 玩家押镖模型 | Mongo + Redis 缓存 | 槽位、次数、匹配白名单、内部命令 |
| 镖车实体 | Mongo + Redis 缓存 | 运输状态、奖励、防守快照、掠夺预占 |
| 战报/操作日志 | Mongo | 掠夺事实、异常恢复、历史战报 |
| 每日掠夺名额 | Mongo | 并发下的次数准入真源 |
| 个人车匹配池 | Redis ZSet | 按战力桶快速抽样，score 为到期时间 |
| 战斗回放 | Redis，短 TTL | 保存客户端播放所需的战斗帧 |
| 删号墓碑 | Redis | 阻止删号过程中继续提交奖励 |

Mongo 是业务真源，Redis 主要承担缓存、索引、锁和短期数据。Redis 中的匹配池可以从 Mongo 分桶重建，不应被当作镖车事实来源。

## 7. 主要业务链路

### 7.1 查询主界面 `CARAVAN_GET_INFO`

处理内容：

1. 校验玩法是否开放；
2. 执行自然日懒重置；
3. 检查玩家槽位对应的镖车是否已经到期；
4. 必要时先将镖车移出匹配池，再把车和槽位推进到待领奖状态；
5. 返回槽位、次数和镖车摘要。

查询协议包含必要的状态自愈，因此只要发生了状态变化，就必须同步落库。

当前实现还会调用 `recoverPendingOperations`，扫描攻击方未终结的掠夺操作。该行为的职责和性能关注点见第 12 节。

### 7.2 解锁槽位 `CARAVAN_UNLOCK_SLOT`

解锁前校验槽位顺序、等级/VIP条件和资源是否足够。扣费和槽位状态修改通过内部 `PendingCaravanCommand` 收口，避免出现“资源已扣但槽位没开”或重试时重复扣费。

### 7.3 刷新品质 `CARAVAN_REFRESH_QUALITY`

只有 `IDLE` 槽位可刷新。服务端先冻结本次消耗、随机结果和保底结果，再执行扣费：

- 随机结果低于当前品质时保持原品质；
- 连续未出最高品质达到配置次数时强制最高品质；
- 刷新失败不改变品质和保底次数；
- 发车成功后该槽位保底计数清零。

### 7.4 发车 `CARAVAN_START_ESCORT`

发车时完成以下工作：

1. 校验槽位空闲和今日次数；
2. 冻结品质、奖励、运输时间、防守阵容和战力；
3. 创建唯一镖车实体；
4. 将槽位改为 `RUNNING` 并增加今日发车次数；
5. 按快照战力把镖车加入 Redis 分桶。

发车也是跨 Player 模型、镖车文档和 Redis 索引的操作，因此通过内部在途命令和幂等写入处理中途异常。

### 7.5 刷新对手 `CARAVAN_GET_OPPONENTS`

服务端按攻击方当前战力选择个人战力桶，随机抽取目标，不足时向相邻桶借调。

过滤条件包括：

- 不能是自己的车；
- 不能是当前同军团玩家的车；
- 必须是未到期的 `RUNNING` 个人车；
- 成功被掠次数未达到上限；
- 车主不处于删号状态。

有效结果会保存为攻击方当前白名单。掠夺入口只接受白名单中的 `carId`；下一次刷新会替换整个白名单。

匹配采用 Redis ZSet 有界随机窗口，不全量读取桶。遇到失效成员会顺便删除；Redis 丢失时按单个战力桶从 Mongo 分页重建。

### 7.6 掠夺 `CARAVAN_ROB_OPPONENT`

一次正常掠夺的顺序是：

```text
校验白名单和次数
  ↓
创建 PREPARED 操作并预占今日名额
  ↓
车锁内绑定 activeRobOperationId
  ↓
释放车锁，在锁外执行离线 PVP
  ↓
固化战斗结果并提交今日次数
  ↓
胜利时按规则扣减镖车物资
  ↓
仍在本次请求上下文中时向攻击方发奖
  ↓
返回胜负、回放和 collected_items
```

战斗计算在车锁外执行。同一辆车能否同时被攻击，不依赖 Redis 锁一直覆盖整个战斗，而依赖车上的 `activeRobOperationId`、操作租约和 Mongo revision 共同保证。

攻击胜利时，扣减基于发车时的原始奖励，并受剩余奖励保底比例约束。达到最大成功被掠次数后，镖车立即移出匹配池。

### 7.7 领取 `CARAVAN_CLAIM_REWARD`

领奖入口接受到期的 `RUNNING` 或已经 `FINISHED` 的槽位。服务端先让车进入 `CLAIMING`，然后把当前剩余奖励写入车主 Player，最后关闭镖车并复位槽位。

固定的 `CLAIM:{carId}` 操作标识用于判断同一辆车是否已经领奖，避免重复发奖。未领取的车不会自动处理。

### 7.8 战报与回放

- `CARAVAN_GET_BATTLE_LOGS` 返回车主可见的被掠记录；
- `CARAVAN_GET_BATTLE_REPLAY` 只允许攻击方或车主查看；
- 完整回放保存在 Redis，过期后仍可保留战报摘要，但不能播放动画。

## 8. 并发设计

### 8.1 玩家锁

Caravan 协议沿用项目统一的 `PLAYER_LOCK:{playerId}`，保护攻击方或车主自己的 Player 修改。掠夺战斗可能比普通协议耗时更长，因此使用更长租期，并在写入 Player 前再次校验锁 token。

### 8.2 车锁与 fencing

车锁只覆盖短临界区：读取最新车、重复校验、绑定或提交操作。战斗不放在车锁里。

真正防止旧线程覆盖新状态的是：

- `activeRobOperationId`；
- 镖车 `revision`；
- 操作的 `leaseToken`；
- Mongo 条件更新。

因此即使 Redis 锁租期结束，失效线程也不能用旧版本数据提交战斗结果。

### 8.3 单向锁原则

攻击方请求只获取攻击方玩家锁和目标车锁，永远不获取防守方玩家锁。防守数据来自发车快照。

这是避免两个玩家互相攻击时形成锁环的关键约束。

## 9. 奖励与异常取舍

资源提交与镖车扣减无法天然组成一个跨存储事务，因此系统用操作日志、revision、已应用操作 ID 和 Player 回执判断各步骤是否已经执行。

当前产品取舍是：

- 正常掠夺成功：奖励立即发放，并在本次 `CARAVAN_ROB_OPPONENT` 响应中返回 `collected_items`；
- 服务端在战果/扣车后、发奖前异常：该次攻击奖励允许作废；
- 后续登录、主界面、查询对手、刷新品质等协议不得补发这笔旧奖励；
- 异常恢复仍需收口车辆预占、每日次数和操作状态，避免影响其他玩家继续使用玩法。

这意味着“恢复操作”与“补发奖励”已经明确分离。看到 `REWARD_PENDING` 不代表任意后续协议都可以给 Player 发奖。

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

若到期瞬间已有合法掠夺在处理中，必须先让该操作收口，再推进到 `FINISHED`，避免跳过已经完成的战斗扣减。

### 删号

删号需要同时处理 Player、玩家押镖模型、名下镖车、匹配池成员和进行中的操作。删号墓碑用于阻止并发中的奖励重新写回已删除账号。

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

### 12.1 `recoverPendingOperations` 职责过宽

`CaravanGuardHelper.recoverPendingOperations` 当前同时负责：

1. 按攻击方查询非终态掠夺操作并收口车、quota 和 operation；
2. 遍历玩家槽位，将已到期的镖车推进到待领取状态。

这两项分别属于“攻击方异常事务恢复”和“车主镖车到期处理”，建议后续拆成两个有明确调用场景的方法。

### 12.2 登录和主界面存在直接 Mongo 读取

该恢复方法在登录和 `CARAVAN_GET_INFO` 中调用。当前战报 DAO 先按 `attackerId` 查询该玩家的日志，再在 Java 中过滤非终态；虽然能够利用现有索引的 `atk` 前缀，但仍可能加载保留期内的全部攻击日志，并且恢复每条操作时会再次按 ID 读取。

这不是无索引全表扫描，但在高活跃玩家和集中登录时会形成不必要的 Mongo 读放大。后续优化方向：

- 查询条件直接限制非终态状态；
- 为恢复查询提供匹配字段顺序的索引；
- 复用已经读取的日志对象，减少逐条重复查询；
- 登录不再无条件扫描历史操作，改为轻量 pending 标识或独立恢复任务；
- `GET_INFO` 保留有界的“自己槽位到期处理”，不承担全量攻击历史恢复。

在替代恢复触发器落地前，不应直接删除整个方法，否则异常 `PREPARED/BATTLE_DONE` 可能让目标车长期保留预占状态。

### 12.3 查询接口不是绝对只读

`CARAVAN_GET_INFO` 会执行跨天重置、到期翻状态和槽位自愈。这些变化必须可靠落库。维护时不能因为协议名是 GET/INFO，就删除保存逻辑或把它当作纯展示方法。

### 12.4 三种“次数”口径不同

- 玩家模型中的 `todayRobCount` 主要用于展示；
- quota 的 `reserved + committed` 用于判断能否开始新战斗；
- `committed` 才表示已经实际消耗的今日掠夺次数。

修改次数逻辑时必须先明确使用的是展示、准入还是结算口径。

## 13. 代码阅读导航

| 想了解什么 | 入口类 |
|---|---|
| 协议解析与基础校验 | `CaravanGuardAction` |
| 功能总门面与调用编排 | `CaravanGuardHelper` |
| 解锁、刷新、发车、跨天 | `CaravanCommandService` |
| 匹配池、分桶和重建 | `CaravanBucketPoolHelper` |
| 掠夺预占、扣车和发奖 | `CaravanRobService` |
| 到期处理和领奖 | `CaravanClaimService` |
| 非终态掠夺恢复 | `CaravanOperationRecoveryService` |
| 防守快照生成 | `CaravanDefenseSnapshotFactory` |
| 快照 PVP 适配 | `CaravanPvpAdapter` |
| 战报和回放 | `CaravanBattleLogService` |
| Player 关键提交防护 | `CaravanPlayerCommitFence` |
| Player 耐久化收口 | `CaravanPlayerDurabilityReconciler` |
| 删号并发协调 | `CaravanGuardDeleteCoordinator` |
| Mongo 数据访问 | `CaravanPlayerDao`、`CaravanCarDao`、`CaravanBattleLogDao`、`CaravanRobQuotaDao` |

推荐阅读顺序：

1. 本文；
2. `01_server_rules.md`，确认完整业务边界；
3. `CaravanGuardAction` 和 `CaravanGuardHelper`，了解协议入口；
4. 按所维护链路阅读对应 Service；
5. 涉及字段、CAS、锁租期、异常断点时，再查 `06_design_contract.md` 对应 DC/DR 条款；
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
