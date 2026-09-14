# CaravanGuard 服务端设计契约 (06_design_contract.md)

## 1. 文档目的与架构定位

本文档依据已批准的 `01_server_rules.md` 需求契约，沉淀"商队护送（CaravanGuard）"功能的技术实现契约。
系统依托现有的 **Spring + MyBatis + Redis + MongoDB** 架构，运行于普通无状态游戏服节点；以 **Mongo 为持久化真源**、**Redis 为热缓存/分布式锁/派生索引/回放缓存**，基于 `PVPFightHelper.calOnePVPFight` 实现毫秒级离线推演。

本期（P1）实现个人押镖全量业务；公会列车在数据层建立包含完整生命周期的实体模型与占用位约束（P2 协议无缝接入，不修改个人分桶与扣奖逻辑）。

---

## 2. 影响面与复用分析

| 模块/路径 | 影响文件 | 变更性质 | 核心职责/改动内容 |
|---|---|---|---|
| 功能解锁枚举 | `FunctionIndex.java` | 修改（纯增量） | 锁定新增 `CARAVAN_GUARD(62, "CARAVAN_GUARD", "1.7.850", "2026.1.160")`，与 `function_unlock.xlsx` id=62 严格对齐 |
| 命令字常量 | `PlayerOptionParam.java` | 修改（纯增量） | 新增 `CARAVAN_*` 系列操作命令字（主界面、发车、刷品质、解锁槽位、匹配、掠夺、领奖、战报、回放等） |
| 业务错误码 | `AirParam.java` | 修改（纯增量） | 新增 20920~20928 段错误码，次数不足统一复用已有的 `ERROR_CODE_4001_当日次数超限`，功能未开复用 `ERROR_CODE_30001_功能未开启`，背包满统一复用现网真实的 `ERROR_CODE_9001_背包已满` (9001) |
| PVP 阵容常数 | `DevelopFormationConst.java` | 修改（纯增量） | `PVPType` 枚举新增 `CARAVAN_PVP(6, 1, true, false, "商队护送")`（五参构造，防守方禁止使用当前实时编队） |
| 锁枚举定义 | `RedisLockEnum.java` | 修改（纯增量） | 新增 `CARAVAN_CAR_LOCK`、`CARAVAN_PLAYER_COMMIT_LOCK`、`CARAVAN_GUILD_OCCUPY`、`CARAVAN_BUCKET_REBUILD_LOCK`；四把锁 `lockTime` 均为 **5000ms**（与 `TimeUnit.SECONDS.toMillis` 写入的现网枚举同一单位）。战斗计算不依赖固定租期锁覆盖 |
| 玩家协议锁适配 | `PlayerProcessImpl.java`、`PlayerIDLockHelper.java`、`PlayerLockContext.java` | 修改/新建（旧行为不变） | 同一个 `PLAYER_LOCK:{playerId}`：Caravan 短协议租期 30 秒、`CARAVAN_ROB_OPPONENT` 90 秒、所有旧协议仍 8 秒；把 lockUUID/取得时刻放入 ThreadLocal，Player Redis 关键提交用 Lua 校验锁 token 后原子写整档 |
| Redis Key 枚举 | `RedisKeyEnum.java` | 修改（纯增量） | 新增下表 7 个数据键；**重建锁不进 RedisKeyEnum**，只进 `RedisLockEnum.CARAVAN_BUCKET_REBUILD_LOCK`。所有 key 仅通过枚举生成 |
| Mongo 集合定义 | `MongoDBUtils.MongoEntryType` | 修改（纯增量） | 登记 `CARAVAN_PLAYER`、`CARAVAN_CAR`、`CARAVAN_BATTLE_LOG`（同时作为掠夺操作日志）、`CARAVAN_ROB_QUOTA`、`CARAVAN_GUILD_OCCUPANCY`；终态操作日志才设置 TTL |
| TA 操作类型 | `TAOperationType.java` | 修改（纯增量） | 现网 `GET_AB_CHANGE_NAME_REWARD` 已占用 **294**，禁止复用。商队登记 `295=CARAVAN_REFRESH_COST`, `296=CARAVAN_UNLOCK_SLOT_COST`, `297=CARAVAN_ROB_REWARD`, `298=CARAVAN_CLAIM_REWARD` |
| 协议 Action | `CaravanGuardAction.java` | 新建 | 协议分发入口，命令权限校验与参数反序列化 |
| 业务 Helper | `CaravanGuardHelper.java` | 新建 | 槽位状态机、可重放玩家命令、车级掠夺预占、战斗编排、离线快照、奖励回执提交、补偿及删号屏障 |
| 匹配与分桶 | `CaravanBucketPoolHelper.java` | 新建 | ZSet 随机起始 rank 有界采样、配置化借调、桶级分页重建、脏索引补样和空桶哨兵 |
| 玩家数据持久化 | `CaravanPlayerDao.java` | 新建 | 继承 `AbsSinglePlayerModelMongoDao`；另提供功能私有 `saveCritical`：先检查 Mongo 真源写入结果，再刷新 Redis，Redis 失败立即删缓存；不得用基类恒返回 true 的 `savePlayerModel(..., true)` 判断关键提交成功 |
| Player 回执载体 | `AirData.java`、`CaravanReceiptData.java`、`PlayerMapper.java`、`PlayerMapperImpl.java`、`CaravanPlayerDurabilityReconciler.java` | 修改/新建 | `updateCaravanCritical` 只负责在有效 PLAYER_LOCK 下原子提交 Redis-primary 资源+Receipt；长请求不直写 MySQL。请求释放锁后，reconciler 重新取得 fresh PLAYER_LOCK、重读当时最新 Redis 整档并走既有强制落库路径，确认 Receipt 后收口 |
| 镖车实体持久化 | `CaravanCarDao.java` | 新建 | 镖车真源、revision CAS、掠夺预占、已应用 operationId 集合和缓存失效；关键更新返回真实成功/失败 |
| 战报/操作日志 | `CaravanBattleLogDao.java` | 新建 | `caravan_battle_log` 同时承载掠夺操作状态机（PREPARED/BATTLE_DONE/CAR_APPLIED/REWARD_DELIVERED/CLOSED/CANCELLED），所有迁移按 operationId + expectedState CAS |
| 每日掠夺名额 | `CaravanRobQuota.java`、`CaravanRobQuotaDao.java` | 新建 | Mongo `_id=playerId:serverDay` 原子预占/提交/释放 operationId，阻止 8 秒玩家锁过期或多节点重入击穿每日上限 |
| 删号前置屏障/后置清理 | `PlayerHelper.java`、`CaravanGuardDeleteCoordinator.java`、`CaravanGuardDeleteListener.java` | 修改/新建 | `PlayerHelper.deletePlayer` 首个副作用前写 DELETING 栅栏；确认 Player MySQL 已删除后才清 Caravan 并转 DELETED。删除失败且 Player 仍存在时撤销栅栏，后置事件只做幂等兜底 |
| 既有 PVP 引擎 | `PVPFightHelper.java` | 修改（微小增量适配） | `initPvpFightInfo` 与 `initPVPAtkUnits` 显式增加 `int pvpType` 入参（直接由 `calOnePVPFight` 传入）；在 `isGuard` 分支中，**仅当** `pvpType == CARAVAN_PVP` 时才走快照缓存优先与 fail-closed；非商队老玩法 100% 保持既有的 `GuardHelper.getGuard(player, mainGuardUUID)`，零改动零回归 |
| 既有发奖/扣耗 | `ItemHelper` | 复用（零改动） | `ItemHelper.addReward/cost` 与 `CaravanReceiptData` 在同一最新 Player 实例内变更，随后仅一次 `updateCaravanCritical`；异常保持 pending，重试先读 Redis 最新态并单独对账 MySQL Receipt，绝不以滞后 MySQL 整档作为资源基线 |

**Redis / 锁字面量（实现必须逐字登记，禁止另猜前缀或 TTL）**

| 枚举 | `keyName` / `lockName` | 过期 |
|---|---|---|
| `RedisKeyEnum.CARAVAN_PLAYER` | `caravan:player:` | `DateUtil.SECOND_1_WEEK` |
| `RedisKeyEnum.CARAVAN_CAR` | `caravan:car:` | `DateUtil.SECOND_1_WEEK` |
| `RedisKeyEnum.CARAVAN_BUCKET_POOL` | `caravan:bucket:` | `-1`（ZSet 索引不设 TTL，成员靠 score/`zRem` 清理） |
| `RedisKeyEnum.CARAVAN_BUCKET_EMPTY` | `caravan:bucket-empty:` | `300` 秒 |
| `RedisKeyEnum.CARAVAN_REPLAY` | `caravan:replay:` | `259200` 秒（3 天） |
| `RedisKeyEnum.CARAVAN_DELETED_PLAYER` | `caravan:deleted-player:` | `DateUtil.SECOND_1_MONTH` |
| `RedisKeyEnum.CARAVAN_GUILD_POOL` | `caravan:guild:` | `-1` |
| `RedisLockEnum.CARAVAN_CAR_LOCK` | `CARAVAN_CAR_LOCK` | `5000` ms |
| `RedisLockEnum.CARAVAN_PLAYER_COMMIT_LOCK` | `CARAVAN_PLAYER_COMMIT_LOCK` | `5000` ms |
| `RedisLockEnum.CARAVAN_GUILD_OCCUPY` | `CARAVAN_GUILD_OCCUPY` | `5000` ms |
| `RedisLockEnum.CARAVAN_BUCKET_REBUILD_LOCK` | `CARAVAN_BUCKET_REBUILD_LOCK` | `5000` ms；完整 Redis 键为 `CARAVAN_BUCKET_REBUILD_LOCK:{bucketId}` |

---

## 3. 设计契约条款 (Design Contracts)

### DC-1 数据模型与存储真源规范 (BR-1, BR-2, BR-8, BR-9)

- **存储键简写总则（coding-style B1，无 AUDIT-EXEMPT）**：
  - **落盘形态**：Mongo 文档字段与 Redis 缓存 JSON **共用同一套简写键**。Java 成员保持全称可读；实现必须同时标注 `com.alibaba.fastjson.annotation.JSONField(name="<键>")` 与 `org.springframework.data.mongodb.core.mapping.Field("<键>")`，禁止只改 Java 字段名为简写、禁止 Redis 与 Mongo 各用一套键。
  - **主键**：`CaravanPlayerModel.playerId`、`CaravanCarModel.carId`、`CaravanBattleLog.logId`（与 `operationId` 同值）必须 `@Id` 映射 Mongo `_id`。`CaravanRobQuota.id`、`CaravanGuildOccupancy.guildId` 已有 `@Id`，保持。`@Id` 在 Mongo 中只表现为 `_id`；Redis FastJSON 仍写出下表简写键（与 `_id` 同值），供缓存反序列化。
  - **协议隔离**：第 11 节对外协议仍为 snake_case 全称（`start_time`/`status`/`player_id` 等）。**禁止**因存储简写改协议字段名。组包时从 Java 全称 getter 取值，不得把 `st`/`ss` 直接当下发键。
  - **嵌套现网类型**：`BaseResInfo` 以及快照内嵌的 `DevelopFormationParams`/`PVPFightCache`/`AirFighterRecord`/`AirEquipCompEntity`/`DroneBean`/`Guard`/`PlayerIntelligence` 沿用其**既有** FastJSON 字段名，**禁止**在这些公共类上打 Caravan `@JSONField`（会污染 live Player 档）。仅 Caravan 自有包装类型按下表简写。
  - **索引与 CAS**：Mongo 索引路径、条件更新字段名一律用下表 JSON 键（如 `$inc rev`、`sst:5`），不得再写 Java 全称。
  - **枚举落盘**：见 DC-1.4，`settlementStatus` JSON 必须为 int 0–6。

- **DC-1.1 玩家个人押镖模型 (`CaravanPlayerModel`)**：
  - 介质：MongoDB `caravan_player`（真源） + Redis `caravan:player:{playerId}`（读写缓存）。
  - 继承项目标准 `AbsSinglePlayerModelMongoDao` 架构，重写 `getRedisKeyEnum()` 返回 `RedisKeyEnum.CARAVAN_PLAYER`。
  - 字段定义：
    - `playerId` (String, 主键；`@Id` → Mongo `_id`，Redis JSON 键 `pid`)
    - `todayEscortCount` (int, 今日已发车次数)
    - `todayRobCount` (int, 今日已掠夺次数展示缓存；安全校验以 `CaravanRobQuota` 当日 reserved+committed 原子名额为准，对外次数取 committed，补偿时回填缓存)
    - `lastDailyResetDate` (int, 上次跨天自然日 `DateUtil.getIntDay()`)
    - `unlockedSlots` (int, 已解锁槽位数量，初始为 1)
    - `revision` (long, Mongo 乐观锁版本；每次 saveCritical 以 `_id + expected rev` CAS 并递增)
    - `pendingCommand` (`PendingCaravanCommand`, 可空)：刷新品质、解锁槽位、发车三类跨 Player/模块写操作的单一在途命令；含 `operationId`、`requestScopeHash`、`type`、`slotId`、冻结的消耗与结果、`createdAt`。不保存原始 token；玩家锁保证同一时间最多一条，任何写入口先恢复它。
    - `requestWindow` (`CaravanRequestWindow`)：含 `sessionScopeHash=SHA-256(playerId|loginToken)`、int `highestAcceptedSeq` 与最多 64 条 `recentCommandResults<requestSeq, CommandResult>`。所有写协议要求 `request_id`（UUID）和当前会话从 1 开始单调递增且不超过 `Integer.MAX_VALUE` 的 `request_seq`；`requestScopeHash=SHA-256(sessionScopeHash|requestId|requestSeq|command)`。窗口内重复序号必须校验 hash 后重放；小于 `highestAcceptedSeq-63` 且已淘汰的序号返回 20928，**永不按新请求执行**。序号耗尽要求重新登录；新 token 只在旧 pending 已恢复后重建窗口，不持久化原始 token。
    - `slots` (Map<Integer, SlotEntry>, 槽位明细)：
      - `slotId` (1, 2, 3...)
      - `status` (LOCKED=0, IDLE=1, RUNNING=2, FINISHED=3)
      - `carId` (String, 绑定的在途或待领车ID，IDLE时为空)
      - `previewQuality` (int, 当前刷新品质，IDLE生效，发车绑定后重置为 1)
      - `guaranteeCount` (int, 累计未出橙品质保底计数，发车后清零)
      - `lastAppliedOperationId` (String, 最近一次应用到该槽的命令 ID，用于 Mongo 写成功而命令尚未收口时识别已应用)
    - `targetOpponentCarIds` (List<String>, 当前匹配出的合法目标 carId 白名单列表，持续有效直到玩家下一次主动点击刷新)
    - `opponentsGenerateTime` (int, 匹配白名单生成秒级时间戳，用于审计与日志追踪，**不作为 60 秒强制作废依据**)
  - **JSON 存储键（Java 全称 \| JSON 键 \| 类型）**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `playerId` | `pid` | String；`@Id` → Mongo `_id` |
    | `revision` | `rev` | long |
    | `todayEscortCount` | `tec` | int |
    | `todayRobCount` | `trc` | int |
    | `lastDailyResetDate` | `ldr` | int |
    | `unlockedSlots` | `us` | int |
    | `slots` | `sls` | Map&lt;Integer, CaravanSlot&gt;（键仍为槽位号整型字符串） |
    | `requestWindow` | `rw` | CaravanRequestWindow |
    | `pendingCommand` | `pc` | PendingCaravanCommand，可空 |
    | `targetOpponentCarIds` | `toc` | List&lt;String&gt; |
    | `opponentsGenerateTime` | `ogt` | int |
  - **`CaravanSlot`**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `slotId` | `sid` | int |
    | `status` | `ss` | int；LOCKED=0 IDLE=1 RUNNING=2 FINISHED=3（槽状态，不用 `st`，`st` 留给时间） |
    | `carId` | `cid` | String |
    | `previewQuality` | `pqy` | int |
    | `guaranteeCount` | `gc` | int |
    | `lastAppliedOperationId` | `lao` | String |
  - **`CaravanRequestWindow`**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `sessionScopeHash` | `ssh` | String |
    | `highestAcceptedSeq` | `has` | int |
    | `recentCommandResults` | `rcr` | Map&lt;Integer, CaravanCommandResult&gt; |
  - **`CaravanCommandResult`**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `requestSeq` | `rsq` | int |
    | `requestScopeHash` | `rsh` | String |
    | `operationId` | `opid` | String，可空 |
    | `settled` | `stl` | boolean |
  - **`PendingCaravanCommand`**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `operationId` | `opid` | String |
    | `requestScopeHash` | `rsh` | String |
    | `type` | `tp` | String；`REFRESH`/`UNLOCK`/`START_ESCORT` 字面量不变 |
    | `slotId` | `sid` | int |
    | `frozenCost` | `fc` | List&lt;BaseResInfo&gt;（元素键沿用现网 BaseResInfo） |
    | `frozenResult` | `fr` | String |
    | `frozenCarId` | `fcid` | String |
    | `createdAt` | `cts` | int，秒时间戳 |
  - **Player 回执 JSON 键（Caravan 自有包装，挂在现网 `AirData` 的新增字段上）**：不得给 `AirData`/`Player` 既有字段加 Caravan `@JSONField`；仅本新增字段与包装类型简写。
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `AirData.caravanReceiptData` | `crd` | `CaravanReceiptData`；`@JSONField(name="crd")` 仅标在该新字段 |
    | `CaravanReceiptData.receipts` | `rms` | `Map<String, CaravanReceipt>`，Map 键为 `operationId` 原值（不是简写） |
    | `CaravanReceipt.operationId` | `opid` | String |
    | `CaravanReceipt.type` | `tp` | String；`COST`/`REWARD`/`CLAIM` 等字面量不变 |
    | `CaravanReceipt.payloadDigest` | `pdig` | String |
    | `CaravanReceipt.committedAt` | `cmat` | int，秒；不用 `cmt`（`cmt` 专指 quota 的 `committedOperationIds`） |
  - **关键保存铁律**：`CaravanPlayerDao.saveCritical` 不调用基类恒 true 包装，而用 MongoTemplate 以 `_id + expected rev` 条件更新并 `$inc rev`，检查 `modifiedCount==1`。匹配 0、返回 false 或异常一律视为“不确定/冲突提交”，立即删除 `caravan:player:{playerId}` 旧缓存并设置本请求 `criticalRecoveryRequired`，禁止基于旧缓存创建新 pending 或覆盖全模型；在新玩家锁请求中直接读 Mongo，以 `opid`/`rsh`/`lao`/`rev`（Java：`operationId`/`requestScopeHash`/`lastAppliedOperationId`/`revision`）判定已写、未写或已应用。Mongo 明确成功后才刷新 Redis；Redis 失败仍删缓存。普通非关键展示缓存才可使用基类节流保存。
  - **Player 同载体回执与 Redis-primary 提交**：`AirData.caravanReceiptData` (JSON `crd`) 为 `CaravanReceiptData`；其 `receipts` (JSON `rms`) 为 `Map<String, CaravanReceipt>`，Map 键为 `operationId` 原值，value 只存 `opid/tp/pdig/cmat`。恢复时先用项目既有 Redis-first 路径取得最新 Player；持有外层 PLAYER_LOCK 后再获取 `CARAVAN_PLAYER_COMMIT_LOCK` 并确认无删号墓碑，深拷贝为 `candidatePlayer`，只在候选上执行 `ItemHelper.addReward/cost` 与写 Receipt。`PlayerMapper.updateCaravanCritical` 只做 DC-3.1 的 lock-token Lua：原子 SET/HSET 完整候选值并读回 Receipt，不在当前长请求直接写 MySQL。Redis 确认后也**不回填入口旧 Player 对象**；响应与 TA 从 candidate 构造，随后丢弃它，避免锁过期后旧内存对象被通用路径保存。operation 保持 REWARD_DELIVERED 或命令保持 pending，尚不得进入可清理终态。
  - **耐久化收口**：`PlayerProcessImpl#doHttpRequest` 在 finally 释放当前 PLAYER_LOCK 后，提交 `CaravanPlayerDurabilityReconciler(playerId, operationId)`。任务重新取得同一 `PLAYER_LOCK:{playerId}`（30 秒 fresh lease）和 commit lock，重新读取**任务执行时最新的 Redis Player 整档**，确认目标 Receipt/payloadDigest 后调用既有强制 MySQL 落库路径；绝不携带或写入原长请求的 candidate 快照。MySQL 核对同一 Receipt 成功后，才把 reward operation 置 CLOSED，或把命令结果应用到 CaravanPlayerModel 并清 pending。失败只重试任务；Redis Receipt 消失而 MySQL 也无 Receipt 时，operation/pending 仍在，可按最新可用 Player 基线重新应用。
  - Redis 写失败或读回不一致时，丢弃 candidatePlayer、不调度耐久化、不推进 operation；重试从 Redis 最新态恢复。Redis 已写但任务未完成时，Receipt 阻止重复变更资源；非终态日志/命令与 Receipt 均不得修剪。MySQL 只用于 Receipt 对账或在 Redis 整档确实不存在时按项目既有灾备语义回落，严禁用滞后 MySQL 整档覆盖仍存在的 Redis 最新态。
  - 该顺序与现网“半小时内可能只写 Redis”的事实一致：例如 Redis 余额 200、MySQL 余额 100 时，加奖 10 必须以 Redis 200 为基线提交 210；任何恢复都不得产生 110。资源与 Receipt 始终位于同一个原子 Redis 值和同一个后续 MySQL Player 行快照中。
  - **滚更屏障**：`caravanReceiptData` 属于 Player 新字段，必须先完成全部逻辑节点部署并确认无旧节点后，才开启 `FunctionIndex.CARAVAN_GUARD`/客户端入口；功能未开启期间不得创建任何 Caravan 回执。这样避免旧节点反序列化后回写丢弃新字段。
  - **回执修剪**：只修剪其业务操作已为 `CLOSED/SETTLED/CANCELLED` 且终态满 7 天的回执，最多每次删 32 条；非终态回执绝不修剪。终态操作日志保留 30 天，二者重叠窗口保证可判定恢复。

- **DC-1.2 运输车统一实体 (`CaravanCarModel`)**：
  - 介质：MongoDB `caravan_car`（真源） + Redis `caravan:car:{carId}`（热缓存，对应 `RedisKeyEnum.CARAVAN_CAR`）。
  - 状态生命周期：`PREP=0, RUNNING=1, FINISHED=2, CLAIMING=3, SETTLED=4, CANCELLED=5`。
  - 索引：除匹配复合索引外，建立 `{ea:1}`、`expireAfterSeconds:0` 的 TTL 索引；仅终态写 `expireAt`（JSON `ea`），因此无限期未领取的 FINISHED 车绝不会被清理。
  - 结构自包含，支持个人车与公会车：
    - `carId` (String, 主键，雪花 ID `String.valueOf(SnowflakeUidUtil.nextId())`；`@Id` → Mongo `_id`，Redis JSON 键 `cid`)
    - `targetType` (int, 1=PERSONAL, 2=GUILD)
    - `quality` (int, **固化品质**，1=白, 2=绿, 3=蓝, 4=紫, 5=橙。发车时从槽位 `slot.previewQuality` 固化落盘，协议直接返回，彻底消除槽位重置后品质丢失与奖励反推不准的问题)
    - `ownerId` (String, 个人为车主 playerId；公会为车长 playerId)
    - `ownerName` (String, 车主/车长昵称)
    - `legionId` (String, 发车时车主/车长所属军团ID，未加入为空，仅供审计/展示快照)
    - `slotId` (int, 个人车占用车主的槽位ID)
    - `status` (int, 0=PREP, 1=RUNNING, 2=FINISHED, 3=CLAIMING, 4=SETTLED, 5=CANCELLED)
    - `revision` (long, Mongo CAS 版本；每次关键状态变更 `revision + 1`)
    - `activeRobOperationId` / `activeRobStartedAt` (String/int, 掠夺预占；战斗在车锁外运行但其他攻击方必须先恢复或超时取消该 operation)
    - `appliedRobOperationIds` (Set<String>, 每车最多 `max_robbed_count` 条，用于识别“车已扣、日志状态尚未推进”的崩溃断点)
    - `claimOperationId` / `appliedClaimOperationId` (String, 领奖恢复凭据；固定 `CLAIM:{carId}`)
    - `expireAt` (Date, 仅 SETTLED/CANCELLED 设置为终态时间后 30 天；非终态为 null)
    - `startTime` / `endTime` (int, 发车与到期秒时间戳，运送时长读表 `escort_duration`)
    - `bucketId` (int, 战力分桶号，发车计算后不可变)
    - `snapshotPower` (long, 发车瞬时战力快照)
    - `originalRewards` (List<BaseResInfo>, 发车原始奖励列表，用于计算扣除比例与保底)
    - `remainRewards` (List<BaseResInfo>, 当前剩余物资列表)
    - `robbedCount` (int, 成功被掠夺次数，上限读表 `max_robbed_count`)
    - `defenseSnapshot` (String/JSON, 冻结的防守快照包，见下方结构)
    - `battleLogs` (List<CaravanBattleLog>, 本车在途最新被抢战报列表，最多保留 5 条，完整历史走 Mongo `caravan_battle_log`)
    - **公会列车预留字段（P1 实体落库，P2 协议填值）**：`guildId`、`prepEndTime`、`guildHeadRewards`、`captainClaimed`、`carriages`、`wholeTrainTempSnapshot`、`passengerQueue`、`passengers`、`memberClaimStatus`、`surpriseCount`、`privileges`。P1 不开放写协议。
  - **JSON 存储键**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `carId` | `cid` | String；`@Id` → Mongo `_id` |
    | `targetType` | `tt` | int；1=PERSONAL 2=GUILD |
    | `quality` | `q` | int |
    | `ownerId` | `ow` | String（车主/车长；不用 `opid`，`opid` 专指 operationId） |
    | `ownerName` | `on` | String |
    | `legionId` | `lgid` | String |
    | `slotId` | `sid` | int |
    | `status` | `ss` | int；PREP=0 … CANCELLED=5（车状态，不用 `st`） |
    | `revision` | `rev` | long |
    | `activeRobOperationId` | `aroid` | String |
    | `activeRobStartedAt` | `arst` | int |
    | `appliedRobOperationIds` | `aroids` | Set&lt;String&gt; |
    | `claimOperationId` | `cloid` | String |
    | `appliedClaimOperationId` | `acoid` | String |
    | `expireAt` | `ea` | Date；仅终态 |
    | `startTime` | `st` | int |
    | `endTime` | `et` | int |
    | `bucketId` | `bid` | int |
    | `snapshotPower` | `sp` | long |
    | `originalRewards` | `orw` | List&lt;BaseResInfo&gt; |
    | `remainRewards` | `rrw` | List&lt;BaseResInfo&gt; |
    | `robbedCount` | `rc` | int |
    | `defenseSnapshot` | `ds` | String（内嵌 CaravanDefenseSnapshot JSON） |
    | `battleLogs` | `bls` | List&lt;CaravanBattleLog&gt;，最多 5 条 |
    | `guildId` | `gid` | String |
    | `prepEndTime` | `pet` | int |
    | `guildHeadRewards` | `ghr` | List&lt;BaseResInfo&gt; |
    | `captainClaimed` | `cc` | boolean |
    | `carriages` | `cgs` | List&lt;CarriageData&gt; |
    | `wholeTrainTempSnapshot` | `wtts` | CaravanGuildTrain |
    | `passengerQueue` | `psq` | List&lt;String&gt; |
    | `passengers` | `psg` | List&lt;String&gt; |
    | `memberClaimStatus` | `mcs` | Map&lt;String, Boolean&gt; |
    | `surpriseCount` | `suc` | int |
    | `privileges` | `prv` | JSONObject |

- **DC-1.3 防守快照数据结构 (`CaravanDefenseSnapshot`)**：
  - 发车时一次性固化，全生命周期只读不可变：
    ```java
    public class CaravanDefenseSnapshot {
        private String playerId;
        private String playerName;
        private int playerLevel;
        private String version;                                // 发车时大版本号 player.getVersion()
        private String contentVersion;                         // 发车时资源热更版本号 player.getContentVersion()
        // 编队数据：内含预初始化的 dbPublicDataCahe（封装了 DroneBeanDTO、PlayerIntelligence 与包含主战哨卫的 PlayerGuard）
        private DevelopFormationParams developFormationParams;
        private PVPFightCache pvpFightCache;                   // 战力、最大血量、属性快照
        private AirFighterRecord fighterRecord;                // 战机记录切片（星级、等级、被动等）
        private List<AirEquipCompEntity> equipList;            // 已穿戴装备切片
        private List<DroneBean> droneList;                     // 出战无人机切片
        private Guard mainGuard;                               // 主战位哨卫切片
        private PlayerIntelligence snapshotIntelligence;       // 主战机魂切片
    }
    ```
  - **JSON 存储键（仅本包装类）**：内嵌现网切片类型字段名不改。
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `playerId` | `pid` | String |
    | `playerName` | `pn` | String |
    | `playerLevel` | `lv` | int（对齐 B1 `level→lv`） |
    | `version` | `ver` | String |
    | `contentVersion` | `cv` | String |
    | `developFormationParams` | `dfp` | DevelopFormationParams，**内部键沿用现网** |
    | `pvpFightCache` | `pfc` | PVPFightCache，内部键沿用现网 |
    | `fighterRecord` | `ftr` | AirFighterRecord，内部键沿用现网 |
    | `equipList` | `eql` | List&lt;AirEquipCompEntity&gt; |
    | `droneList` | `drl` | List&lt;DroneBean&gt; |
    | `mainGuard` | `mg` | Guard，内部键沿用现网 |
    | `snapshotIntelligence` | `si` | PlayerIntelligence，内部键沿用现网 |

- **DC-1.4 战报、掠夺操作日志与回放持久化规范 (`CaravanBattleLog` 与 `fight_detail`)**：
  - **单一事实集合**：MongoDB `caravan_battle_log` 同时是可见战报与掠夺操作日志；`logId == operationId`。不得先改车再补造日志，也不得另建一个与战报状态重复的奖励补偿表。
    - 索引规范：
      1. TTL 索引：`ea`（Java `expireAt`）使用 `Date` + `expireAfterSeconds:0`。仅 `CLOSED/CANCELLED` 设置为终态时间后 30 天；所有非终态均为 null，任何可恢复操作都不会被 TTL 删除。
      2. 复合查询索引：`{ow: 1, bt: -1}`（车主查看防守战报；Java `ownerId`/`battleTime`）；
      3. 恢复/审计索引：`{atk:1, sd:1, sst:1}`（Java `attackerId`/`serverDay`/`settlementStatus`）；用于恢复与 quota 对账，限额准入真源见 DC-1.6。
      4. 车预占索引：`{cid:1, sst:1}`；Mongo `_id`（`logId`）主键天然唯一。
      5. 请求幂等唯一索引：`{rsh:1}` + unique；重复插入转为读取并恢复既有 operation。
    - 字段：
      - `logId` / `operationId` (String, 同一个服务端生成主键)
      - `clientRequestId` (String, 请求 `request_id`，与当前登录 token 共同形成请求幂等域)
      - `requestScopeHash` (String, 上述 SHA-256 幂等域键，不保存原始 token；同一请求稳定、跨登录 token 隔离)
      - `carId` (String)
      - `ownerId` (String)
      - `attackerId` (String)
      - `attackerName` (String)
      - `isWin` (boolean)
      - `battleTime` (int, 秒级时间戳)
      - `serverDay` (int, 创建 PREPARED 时冻结的 `DateUtil.getIntDay()`；跨零点完成仍计入开战准入日)
      - `settlementStatus` (**落盘必须为 int 编码 0–6**，PREPARED=0, BATTLE_DONE=1, CAR_APPLIED=2, REWARD_PENDING=3, REWARD_DELIVERED=4, CLOSED=5, CANCELLED=6。Java 可保留 `SettlementStatus` 枚举，但必须 `@JSONField` 自定义 Codec / `serializeUsing`+`deserializeUsing`（及 Mongo 等价转换）只读写 `getCode()`；**禁止** FastJSON 默认枚举名 `"BATTLE_DONE"`。序列化测试须断言 JSON 出现 `"sst":1` 而非名字字符串。)
      - `expectedCarRevision` (long, 预占时的车版本)
      - `leaseToken` / `leaseUntil` / `ownerNodeId` (String/Date/String, 战斗期 operation 租约与 fencing；每次续租递增/替换 token)
      - `expireAt` (Date, 仅 CLOSED/CANCELLED 有值)
      - `deductRewards` (List<BaseResInfo>, **战利品强类型资源列表**，供发奖与补偿直接消费，类型安全)
      - `collectedItems` (JSONObject, 标准 `{item_pieces:[], items:[]}` 格式，由 `PlayerHelper.getAirItem(player, deductRewards)` 生成，供对外协议展示)
      - `fightId` (String, 关联回放ID)
      - `fightDetailDigest` (String, 回放帧摘要；完整 `fight_detail` 只在 Redis `CARAVAN_REPLAY`，本字段随 operation CAS 落 Mongo 供对账)
    - **JSON 存储键**：
      | Java 名 | JSON 键 | 类型 |
      |---|---|---|
      | `logId` | `lid` | String；独立集合 `caravan_battle_log` 上 `@Id` → `_id`；必须等于 `operationId`；嵌入 `bls` 时仍用键 `lid`，不得抢父文档 `_id` |
      | `operationId` | `opid` | String；与 `lid` 同值；**不是**第二主键 |
      | `clientRequestId` | `crid` | String |
      | `requestScopeHash` | `rsh` | String |
      | `carId` | `cid` | String |
      | `ownerId` | `ow` | String |
      | `attackerId` | `atk` | String |
      | `attackerName` | `atn` | String |
      | `isWin` | `win` | boolean |
      | `battleTime` | `bt` | int |
      | `serverDay` | `sd` | int |
      | `settlementStatus` | `sst` | **int 0–6**，禁止枚举名 |
      | `expectedCarRevision` | `ecr` | long |
      | `leaseToken` | `lt` | String |
      | `leaseUntil` | `lu` | Date |
      | `ownerNodeId` | `nid` | String |
      | `expireAt` | `ea` | Date |
      | `deductRewards` | `drw` | List&lt;BaseResInfo&gt; |
      | `collectedItems` | `ci` | JSONObject |
      | `fightId` | `fid` | String |
      | `fightDetailDigest` | `fdd` | String |
  - 所有状态迁移必须使用 Mongo 条件更新 `_id`（或 `lid`）+ `sst` 期望值（Java：`operationId + expected settlementStatus`）；匹配 0 条时重新读取并恢复，禁止盲写覆盖。
  - **战斗回放帧缓存**：Redis 键 `RedisKeyEnum.CARAVAN_REPLAY.getKeyName() + fightId`。
    - 结构：String（序列化的 `fight_detail` JSON 报文）。
    - TTL：3 天（259,200 秒），到期由 Redis 自动驱逐，不占用 MongoDB 文档存储。
    - **回放查看权限**：`CARAVAN_GET_BATTLE_REPLAY` 严格校验请求方必须为 `log.attackerId` 或 `log.ownerId`，非攻防双方拒绝访问并返回 `CARAVAN_ERROR_TARGET_INVALID` (20923)。

- **DC-1.5 公会列车模型预留结构 (`CarriageData`)**：
  - 公会列车实体预置在 `CaravanCarModel.carriages` 中：
    ```java
    public class CarriageData {
        private int carriageId;                                // 车厢序号 (1~N)
        private int cargoQuality;                              // 车厢货物阶级品质
        private List<CargoCellData> cargoCells;                // 当前独立货格；每格含 cellId/originalRewards/remainRewards/robbed
        private List<String> passengers;                       // 登车护送成员 playerId 列表
        private Map<String, Boolean> claimStatus;              // 成员各自独立的领奖凭据 Map<playerId, isClaimed>，杜绝成员间互相覆盖
    }

    public class GuildTrainSnapshot {
        private List<CarriageData> carriages;                  // 整列四节车厢的一份深拷贝
        private List<BaseResInfo> guildHeadRewards;            // 车头奖励快照
        private int savedAt;
    }
    ```
  - **`CarriageData` JSON 键**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `carriageId` | `cgid` | int |
    | `cargoQuality` | `cq` | int |
    | `cargoCells` | `ccl` | List&lt;CargoCellData&gt; |
    | `passengers` | `psg` | List&lt;String&gt; |
    | `claimStatus` | `cls` | Map&lt;String, Boolean&gt;（成员领取，不用 `ss`） |
  - **`CargoCellData` JSON 键**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `cellId` | `cel` | int |
    | `originalRewards` | `orw` | List&lt;BaseResInfo&gt; |
    | `remainRewards` | `rrw` | List&lt;BaseResInfo&gt; |
    | `robbed` | `rb` | boolean |
  - **`CaravanGuildTrain`（契约名 `GuildTrainSnapshot`）JSON 键**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `carriages` | `cgs` | List&lt;CarriageData&gt; |
    | `guildHeadRewards` | `ghr` | List&lt;BaseResInfo&gt; |
    | `savedAt` | `sav` | int |
  - `cargoCells.cellId` 在整列内唯一；二期“随机抢 3 格”直接抽 3 个 cellId 并分别扣减各格 `remainRewards`，不得把整车奖励压成一条列表。
  - 车根节点 `wholeTrainTempSnapshot` 最多一份，表达 BR-G3.2 的整列暂存/整体覆盖；不是每节车厢各存一份临时箱。
  - 车根节点保存 `captainClaimed` 与 `guildHeadRewards`，车厢保存成员独立 `claimStatus`，可分别表达车长车头领取和乘客所在车厢领取。
  - 新增 `CaravanGuildOccupancy`，Mongo 主键直接使用 `guildId`（`@Id` → `_id`），字段为 `carId/status/revision`；以主键唯一性实现同公会最多一个占用车。创建占用记录成功后才允许建车，释放时必须 CAS 校验 carId。P1 只落模型、DAO 与索引，不开放公会协议。
  - **`CaravanGuildOccupancy` JSON 键**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `guildId` | `gid` | String；`@Id` → Mongo `_id` |
    | `carId` | `cid` | String |
    | `status` | `ss` | int（占用车状态快照） |
    | `revision` | `rev` | long |

- **DC-1.6 每日掠夺名额真源 (`CaravanRobQuota`)**：
  - Mongo `caravan_rob_quota` 文档 `_id=playerId:serverDay`（Java 字段 `id`，已有 `@Id`），字段 `playerId/serverDay/reservedOperationIds/committedOperationIds/revision/expireAt`；两个集合总元素数不得超过 `daily_max_rob_count`，单文档最多 20 个 ID，`expireAt` 为该自然日结束后 7 天。
  - **JSON 存储键**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `id` | `id`（Mongo `_id`） | String，值=`playerId:serverDay` |
    | `playerId` | `pid` | String |
    | `serverDay` | `sd` | int |
    | `reservedOperationIds` | `rsv` | Set&lt;String&gt; |
    | `committedOperationIds` | `cmt` | Set&lt;String&gt; |
    | `revision` | `rev` | long |
    | `expireAt` | `ea` | Date |
  - `reserve(operationId)` 使用单条 Mongo 条件更新：operationId 已存在则幂等成功；否则仅当 `size(rsv)+size(cmt)<limit` 时 `$addToSet rsv`。先有 PREPARED operation 再申请名额；申请失败将该 operation 置 CANCELLED，绝不进入战斗。
  - `commit(operationId)` 仅在 operation 成功 CAS 到 BATTLE_DONE 后，将 ID 从 `rsv` 原子移入 `cmt`；恢复时若 operation 已是 BATTLE_DONE 及后续状态则补做 commit。`release(operationId)` 只允许 PREPARED 已 CANCELLED 时 `$pull rsv`，不能释放 `cmt`。
  - 对外 `todayRobCount` 取 `committedOperationIds.size` 并回填展示缓存；限额判断使用 reserved+committed，避免长战斗、8 秒玩家锁到期或多节点重入击穿上限。

---

## 4. 全大服分桶索引、自愈与冷启动重建 (BR-4, BR-5, BR-8)

- **DC-2.1 分桶键与区间**：
  - 个人战力池：Redis ZSet，键名严格通过 `RedisKeyEnum.CARAVAN_BUCKET_POOL.getKeyName() + bucketId` 获取。Score 为车辆运送结束绝对秒级时间戳 `endTime`，Member 为 `carId`。
  - 区间划分：静态配置表 `XLSEscortPowerBucket` 驱动，左闭右开、终段无上限，确保任何正整数战力映射唯一 `bucketId`。

- **DC-2.2 索引生命周期、ZSet 清理、空桶哨兵与冷启动重建**：
  - 入池：发车成功在车主锁内调用 `RedisUtils.zAdd(key, carId, endTime)` 投放大服池。
  - 出池：成功掠夺达到配置上限、手动领奖、玩家删号时，直接使用车身上的不可变 `car.bucketId` 调用 `RedisUtils.zRem(key, carId)` 执行出池。
    - **刷新匹配前 ZSet 有界清过期与随机 rank 抽样**：
      - 新增 `RedisUtils.zRangeByScoreLimited(key, 0, now, 0, match_expired_cleanup_batch)`，每次请求只取并 `zRem` 至多一批已到期成员；后台桶级清理任务按同一批量重复执行。严禁请求线程直接 `ZREMRANGEBYSCORE 0 now` 删除无上限成员；抽样命中的过期项仍即时自愈删除。
    - 清理后读取 `RedisUtils.zCard(key)`，用 `ThreadLocalRandom.current().nextLong(cardinality)` 选择随机起始 rank；通过 `try (RedisUtils redis = new RedisUtils("CaravanBucketPoolHelper.sample")) { redis.zRange(key, start, end); }` 读取至多 `match_sample_per_bucket` 个 ID，越过尾部时仅再从 rank 0 补一段。单桶单轮最多两次 `ZRANGE`，绝不全量拉桶。
    - 抽到的 ID 批量读车并过滤；无效项立即 `zRem`，最多执行 `match_refill_rounds` 轮。每次刷新总候选读取上限为 `(1 + 2 * match_adjacent_bucket_layers) * match_sample_per_bucket * match_refill_rounds`，达到上限即返回实际数量。
    - 随机起始 rank 使每个仍在池成员具有相同成为窗口起点的概率；窗口内顺序再用本地 shuffle。严禁固定取结束时间前 N 条。
    - 满掠夺出池必须显式调用 `zRem(key, carId)`，单靠时间清不掉。
  - **空桶哨兵防穿透机制**：
    - 分桶在首次加载或所有在途车自然出池后，向 Redis 写入空桶哨兵标记键 `RedisKeyEnum.CARAVAN_BUCKET_EMPTY.getKeyName() + bucketId`（TTL 300秒）；
    - 匹配拉取时，若 `RedisUtils.zCard(key) == 0`：
      - 若存在哨兵键（`RedisUtils.isKeyExists(...)`），判定为当前战力段正常无车，直接向低战力桶借调，**绝不穿透全表扫描 Mongo**；
      - 若不存在哨兵键，说明 Redis 可能经历宕机重启或首次访问，通过分布式锁安全触发 Mongo 重建。
  - **Mongo 桶级分页重建机制**：
    - 为 `caravan_car` 建 `{tt:1,bid:1,ss:1,et:1,_id:1}` 索引（Java `targetType/bucketId/status/endTime`）。`rebuildBucketFromMongo(bucketId,cursor)` 只查该 bucket 的 PERSONAL/RUNNING/未到期车辆，按 `_id` 升序每批 `rebuild_batch_size` 条，不做全服无界扫描。
    - 每个 bucket 使用 `RedisLockEnum.CARAVAN_BUCKET_REBUILD_LOCK`（完整键 `CARAVAN_BUCKET_REBUILD_LOCK:{bucketId}`），租期 5000ms；单次请求同步最多重建一批，剩余批次投递同一 bucket key 的串行任务继续。每批完成前校验锁所有权；续期失败立即停止，不写“重建完成”哨兵。
    - 最后一批完成后：有成员则删除空桶哨兵；无成员才写 300 秒空桶哨兵。并发请求拿不到重建锁时直接借调/返回实际数量，不重复扫 Mongo。

- **DC-2.3 脏索引自愈过滤（Self-Healing）与槽位卡死自愈**：
  - 刷新抽样逐项校验并过滤：`targetType == PERSONAL`、`status == RUNNING`、`now < endTime`、`robbedCount < max_robbed_count`、`ownerId != attackerId`、目标车主当前军团与攻击方当前军团不同、车主无删号墓碑。任一失败均不得进入白名单；状态/到期/类型无效时同步 `zRem`：
    - 业务层当场同步执行 `RedisUtils.zRem(key, carId)` 清除该无效 carId，并重新从备用池/相邻桶抓取补足，防止脏车堵塞索引导致采样变空。
  - **查询惰性出池**：车主查询主界面（`CARAVAN_GET_INFO`）时，若检测到 `slot.status == RUNNING && now >= car.endTime`，先从分桶 ZSet 执行 `zRem` 禁止新挑战；若 `activeRobOperationId` 非空则按 DC-4.4 先恢复/等待该场已经合法开战的掠夺，清空预占后才以 revision CAS 将车与槽位跃迁为 `FINISHED` 并落库。不得用到期翻状态越过先发生的 BATTLE_DONE 扣车。
  - **槽位卡死自愈（Heal Stuck Slots）**：
    在 `CARAVAN_GET_INFO` 与领奖入口中增加防卫性自愈：若当前槽位处于非空闲状态（RUNNING/FINISHED），其绑定的 `carId` 在 Mongo 中已处于 `SETTLED` 终态，且当前槽位并未开启新的在途车，系统自动将该槽位重置为 `IDLE`、解绑 `carId` 并落库，彻底消除历史网络异常导致的槽位永久卡死隐患。

- **DC-2.4 跨桶借调约束与边界防护**：
  - 优先本桶；不足时按距离 1、2……交替访问低/高桶，距离上限为配置 `match_adjacent_bucket_layers`，每桶每轮读取上限为 `match_sample_per_bucket`。边界使用 `Math.max(minBucketId, bucketId-distance)` / `Math.min(maxBucketId, bucketId+distance)` 并对已访问 bucket 去重。全服活跃车辆不足时返回实际数量，不抛异常。

---

## 5. 并发互斥、防死锁与战斗离线推演 (BR-6, BR-7)

- **DC-3.1 锁策略、TTL 与单向锁序规范**：
  - 请求进入时，外层 `PlayerProcessImpl#doHttpRequest` 持有 `RedisLockEnum.PLAYER_LOCK`。`PlayerIDLockHelper#getPlayerIDLock` 对 Caravan 短协议使用同 key 的 30 秒租期，对 `CARAVAN_ROB_OPPONENT` 使用 90 秒，其余旧命令保持源码既有 8 秒。成功取得锁后将 `lockKey/lockUUID/lockAcquiredAt/leaseDeadline` 放入 `PlayerLockContext` ThreadLocal，并在 finally 清理。掠夺设置 `playerMutationDeadline=lockAcquiredAt+75000ms`；战斗硬超时 60 秒，为关键提交留 15 秒预算。
  - 掠夺只在“创建/恢复预占”和“应用结算”两个短临界区获取车级分布式锁：
    ```java
    try (RedisLock carLock = RedisLockHelper.getRedisLock(RedisLockEnum.CARAVAN_CAR_LOCK, carId, "rob_challenge", false)) {
        if (!carLock.isLock()) {
            result.put("code", AirParam.CARAVAN_ERROR_TARGET_BUSY);
            result.put("STATE", "fail");
            return result;
        }
        // 锁内执行 Double-Check + Mongo revision CAS；不得在这里运行战斗或发奖
    }
    ```
  - `CARAVAN_CAR_LOCK` 租期 5000ms，但正确性不依赖它覆盖战斗：锁内预算 P99 < 500ms、硬上限 2000ms，仅允许一次车读取、一次 operation/车 CAS 和索引小操作。进入提交前必须重新读取车并用 `revision + activeRobOperationId` 做 fencing；CAS 失败立即放弃旧对象，禁止旧持有者覆盖新状态。
  - `updateCaravanCritical` 用 Lua 原子校验 `GET PLAYER_LOCK:{playerId} == PlayerLockContext.lockUUID` 后 SET/HSET 完整 Player 值；token 不匹配不得写。它不从长请求直写 MySQL，因此 Lua 后即使线程停顿或锁过期，也没有旧 candidate 晚写 MySQL 的窗口。掠夺只有在 75 秒截止前才允许开始，Caravan 短协议至少剩余 5 秒才开始；到达截止、Redis I/O 超时或 token 不匹配时保持 pending。MySQL 由 DC-1.1 的 fresh-lock reconciler 重读最新 Redis 后处理。
  - 首段锁内先插入 `PREPARED` operation，再 reserve 当日 quota，最后 CAS 把 `activeRobOperationId` 写到车；只有三者均成功才释放锁并开始战斗。孤立 PREPARED（未绑定车）必须 CANCELLED，并在确认终态后 release quota。绑定后的 operation 必须先恢复/超时取消，其他攻击方不能绕过。
  - PREPARED operation 使用**业务租约而非 Redis 锁租期**判断存活：`leaseSpan=max(15, 3*rob_lease_heartbeat_seconds)` 秒，创建与每次心跳都用 `DateUtil` 服务器时间写 `leaseUntil=now+leaseSpan`，并以 `operationId + 当前 leaseToken + PREPARED` CAS 替换 token；推演受 `rob_battle_timeout_seconds` 硬超时约束。只有 `leaseUntil + rob_recovery_grace_seconds < now`，且间隔 `2*rob_lease_heartbeat_seconds` 的两次读取 token/leaseUntil 均未变化，恢复者才可用旧 token CAS `PREPARED -> CANCELLED`，再清预占。原线程用旧 token 写 BATTLE_DONE 必然失败；BATTLE_DONE 及后续不得超时取消。
  - **单向锁序原则**：攻击方流程只改攻击方 Player 与该车实体，**绝对不尝试获取防守方玩家锁**，杜绝锁争用死锁。

- **DC-3.2 离线推演、防守壳组装与机魂/版本深度对齐 (防 live 穿透与零 IO 保证)**：
  - 严禁调用私有 `ArenaHelper.starArenaBattle`。
  - 严禁调用 `PlayerHelper.findPlayerByPlayerID(defId)` 加载实时防守玩家对象！
  - **离线防守壳深度组装 (`CaravanGuardHelper.buildOfflineDefPlayer`)**：
    推演前，从 `car.defenseSnapshot` 反序列化出 `CaravanDefenseSnapshot`，组装纯内存离线 `defPlayer` 壳对象（字段严格对齐现网生产实体结构与技能前置）：
    ```java
    Player defPlayer = new Player();
    defPlayer.setPlayerID(snapshot.getPlayerId());
    // 注入发车时固化的版本号，防止 SkillHelper.isSectOpen 判定版本失败导致流派被动技能被静默跳过！
    defPlayer.setVersion(snapshot.getVersion());
    defPlayer.setContentVersion(snapshot.getContentVersion());

    RoleData roledata = new RoleData(); // 现网真实类名为 RoleData
    AirData airData = new AirData();
    AirCoreData airCoreData = new AirCoreData();
    airCoreData.setCurr_level(snapshot.getPlayerLevel()); // 现网真实等级字段在 AirCoreData

    // 现网通关关卡由 stage_records 计算，注入通关记录确保关卡判定通过
    AirStageRecord passedRecord = new AirStageRecord();
    passedRecord.setStage_id(19999);
    passedRecord.setIs_finished(true);
    airCoreData.setStage_records(new ArrayList<>(Collections.singletonList(passedRecord)));
    airCoreData.setFighter_records(Collections.singletonList(snapshot.getFighterRecord()));
    airData.setAirCoreData(airCoreData);

    AirEquipData airEquipData = new AirEquipData();
    airEquipData.setOwned_equip_comps(snapshot.getEquipList());
    airData.setAirEquipData(airEquipData);
    roledata.setAirData(airData);
    defPlayer.setRoledata(roledata);

    // 现网装备 Map 真实初始化静态入口
    EquipHelper.initAirEquipCompMap(defPlayer);

    // 现网功能解锁真实结构：位掩码 pos2function 挂在 AirData.functionData
    FunctionData functionData = airData.getFunctionData();
    // 内联位运算 (pos = index / 32, offset = index % 32)，防卫性置位机魂 (INTELLIGENCE=46)、无人机 (DRONE_OPEN_STAGE=21) 与哨卫 (GUARD=48)
    for (FunctionIndex fi : Arrays.asList(FunctionIndex.INTELLIGENCE, FunctionIndex.DRONE_OPEN_STAGE, FunctionIndex.GUARD)) {
        int pos = fi.getIndex() / 32;
        int offset = fi.getIndex() % 32;
        int val = functionData.getPos2function().getOrDefault(pos, 0);
        functionData.getPos2function().put(pos, val | (1 << offset));
    }

    // 关键：显式将快照中的无人机、主战哨卫与主战机魂注入 DevelopFormationDBPublicDataCahe，使 isDroneBeanDTOInit()、isGuardInit() 与 isIntelligenceInit() 均为 true
    DevelopFormationParams defParams = snapshot.getDevelopFormationParams();
    DevelopFormationDBPublicDataCahe cache = defParams.getDbPublicDataCahe();
    if (cache == null) {
        cache = new DevelopFormationDBPublicDataCahe();
        defParams.setDbPublicDataCahe(cache);
    }
    // 1. 注入无人机：构造 DroneBeanDTO（即使无出战无人机亦注入空 Map 并标记 isSelectAll=true），调用 cache.setDroneBeanDTO
    // 内部自动执行 initProgress |= DevDBCacheType.所有的无人机.getType()，使 isDroneBeanDTOInit() 恒为 true，彻底断绝底层 DroneHelper 穿透查 live 库
    DroneBeanDTO droneDTO = new DroneBeanDTO();
    Map<Integer, DroneBean> droneMap = new HashMap<>();
    if (snapshot.getDroneList() != null) {
        for (DroneBean drone : snapshot.getDroneList()) {
            droneMap.put(drone.getUuid(), drone);
        }
    }
    droneDTO.setDroneMap(droneMap);
    droneDTO.setSelectAll(true);
    cache.setDroneBeanDTO(droneDTO);

    // 2. 注入哨卫：无出战哨卫也必须 setPlayerGuard(empty) 置“已初始化”，禁止穿透查询 live 数据
    PlayerGuard playerGuard = new PlayerGuard();
    playerGuard.setGuards(new ConcurrentHashMap<>());
    if (snapshot.getMainGuard() != null) {
        playerGuard.getGuards().put(snapshot.getMainGuard().getUid(), snapshot.getMainGuard());
    }
    cache.setPlayerGuard(playerGuard);
    // 3. 注入机魂：即使合法未出战也调用 setter(null) 置“已初始化”；formation 声明有机魂但切片缺失则在进入 PVP 前判快照损坏
    cache.setIntelligence(snapshot.getSnapshotIntelligence());
    ```
  - **哨卫防穿透底层适配、CARAVAN_PVP 专属 Fail-Closed 与老玩法 100% 零回归 (`PVPFightHelper.java:1415`)**：
    - 入参透传：`PVPFightHelper.calOnePVPFight` 将入参 `int pvpType` 显式下传给 `initPvpFightInfo(..., int pvpType)` 与 `initPVPAtkUnits(..., int pvpType)`。
    - 源码微小增量适配（`PVPFightHelper.java:1415`，仅替换 `mainGuard` 取数，后续原有的 `buildGuardSkillActUnit` 装配逻辑完全保持不变）：
      ```java
      } else if (isGuard) {
          int mainGuardUUID = developFormationParams.getGuardUUID(0);
          if (mainGuardUUID <= 0) {
              continue;
          }
          if (pvpType == DevelopFormationConst.PVPType.CARAVAN_PVP.getType()) {
              // 商队护送专属：优先从快照缓存取；未命中直接 fail-closed 返回 emptyList 优雅终止推演，绝对杜绝回退查 live 库
              if (developFormationParams.getDbPublicDataCahe() != null && developFormationParams.getDbPublicDataCahe().isGuardInit()) {
                  PlayerGuard playerGuard = developFormationParams.getDbPublicDataCahe().getPlayerGuard();
                  if (playerGuard != null && playerGuard.getGuards() != null) {
                      mainGuard = playerGuard.getGuards().get(mainGuardUUID);
                  }
              }
              if (mainGuard == null) {
                  logger.error("initPVPAtkUnits CARAVAN_PVP def mainGuard missing, pid:{}, guardUUID:{}", player.getPlayerID(), mainGuardUUID);
                  return Collections.emptyList(); // fail-closed 终止整场推演
              }
          } else {
              // 非商队老玩法（竞技场/乱斗等）：100% 保持既有逻辑，直接调用 GuardHelper.getGuard，完全不触碰快照缓存，做到绝对零回归！
              mainGuard = GuardHelper.getGuard(player, mainGuardUUID);
              if (mainGuard == null) {
                  continue; // 原 PVPFightHelper 既有容错语义必须原样保留
              }
          }
          // 后续既有的 buildGuardSkillActUnit 装配逻辑完全保持不变
      }
      ```
  - **推演调用**：
    - 攻击方：`DevelopFormationNewHelper.initCurrTeamDevFormation(atkPlayer)`。
    - 组装 `PvpOneFightParams`（`defDevelopFormationParams` 与 `defPvpFightCache` 传入，`fightSelf = false`）。
    - 调用 `PVPFightHelper.calOnePVPFight(atkPlayer, defPlayer, PVPType.CARAVAN_PVP.getType(), 0, atkOutput, defOutput, pvpOneFightParams, true)`。
  - **合法空值与损坏快照**：`guardUUID<=0` 或机魂 formationId<=0 表示合法未出战，缓存写空对象/null 并继续；UUID/formationId>0 但对应切片缺失表示损坏，`CaravanGuardHelper.validateDefenseSnapshot` 在调用公共 PVP 前返回 20923。非 CARAVAN 分支始终保留既有 `mainGuard == null -> continue`。
  - **不可变保证**：推演全程防守方属性 100% 取自快照切片，禁止调用 `update(defPlayer)`。车主发车后在途换装、升级战机、替换或洗练哨卫，**绝对无法穿透进入推演**，严格保证 AC-8 快照不可变性。

---

## 6. 扣奖、发奖与防吞防双发闭环 (BR-6, BR-7, BR-8)

- **DC-4.1 魔法数配置表驱动与保底 55% 计算 (BR-6, BR-7)**：
  - **配置表结构契约 (`XLSCaravanEscortConfig`)**：
    通过 `XLSDataManager` 规范加载，彻底消除代码硬编码，包含严格合法性校验：
    - `escort_duration` (int, 运送时长，单位秒，默认 1800，合法范围 60~86400)
    - `max_robbed_count` (int, 最大被抢次数，默认 3，合法范围 1~10)
    - `daily_max_escort_count` (int, 每日发车次数上限，默认 3，合法范围 1~10)
    - `daily_max_rob_count` (int, 每日掠夺次数上限，默认 5，合法范围 1~20)
    - `rob_loss_ratio_base` (int, 基础被抢比例，单位万分比，默认 1500 即 15.0%，合法范围 100~5000)
    - `escort_reserve_ratio` (int, **护送保底保留比例**，单位万分比，默认 5500 即 55.0%，合法范围 1000~9000)
    - `match_pool_count` (int, 单次匹配镖车数，默认 3，合法范围 1~10)
    - `match_adjacent_bucket_layers` (int, 相邻桶借调层数，默认 1，合法范围 0~5)
    - `match_sample_per_bucket` (int, 单桶单轮候选读取数，默认 12，合法范围 1~50，且不得小于 `match_pool_count`)
    - `match_refill_rounds` (int, 脏候选补样轮数，默认 2，合法范围 1~5)
    - `match_expired_cleanup_batch` (int, 单次同步清理过期 ZSet 成员上限，默认 100，合法范围 10~500)
    - `rebuild_batch_size` (int, 桶级 Mongo 重建批次，默认 200，合法范围 50~1000)
    - `rob_battle_timeout_seconds` (int, 单场离线推演硬超时，默认 60，合法范围 10~120)
    - `rob_lease_heartbeat_seconds` (int, PREPARED operation 续租周期，默认 5，合法范围 2~15，且必须小于 `rob_battle_timeout_seconds / 3`)
    - `rob_recovery_grace_seconds` (int, 租约过期后的恢复宽限，默认 15，合法范围 5~60，且不得小于两倍心跳周期)
    - `refresh_guarantee_count` (int, 品质保底次数，默认 10，合法范围 1~100)
    - `refresh_cost` (List<BaseResInfo>, 单次刷新消耗；逐项校验 type/count 与配置引用存在)
    - *校验规则*：配置加载时若超出合法范围，抛出异常拒绝启动。
  - **严格对齐 01 需求契约的保底 55% 计算**：
    - 单次理论扣除：`deductCount = (int) Math.floor(originalCount * (rob_loss_ratio_base / 10000.0));`（默认按 15% 扣除）；
    - 保底保留底线：`minReserveCount = (int) Math.ceil(originalCount * (escort_reserve_ratio / 10000.0));`（默认精准保底 55% 物资不可扣除）；
    - 实际扣减量：`actualDeduct = Math.max(0, Math.min(deductCount, remainCount - minReserveCount));`。

- **DC-4.2 可重放掠夺状态机与次数真源 (BR-6, BR-7, AC-3, AC-4)**：
  1. 所有掠夺请求使用专用消息并要求非空 `request_id` 与递增 `request_seq`；先按 DC-1.1 校验会话窗口，再以 requestScopeHash 唯一查询 operation。相同请求先返回/恢复既有 operation，淘汰窗口之外返回 20928，绝不新建第二场。
  2. 在实际开战前完成容量预检：按目标车当前可扣的最大 `deductRewards` 检查所有占格资源。满包返回 9001，不创建 operation、不开始战斗、不占名额。预检只优化正常路径；战后提交仍重新检查容量，不能假设 8 秒玩家锁覆盖整场战斗。
  3. 使用 DC-1.6 的 quota 文档做每日名额原子准入；`reserved+committed` 达到 `daily_max_rob_count` 即拒绝。`todayRobCount` 只是 committed 展示缓存，不能作为防刷唯一依据。
  4. 车短锁内做完整复验：白名单、`targetType==PERSONAL`、RUNNING、未到期、未满成功次数、非本人、双方当前军团不同、双方无删号墓碑。依次插入 PREPARED operation、原子 reserve quota、以 `revision` CAS 写入 `activeRobOperationId`；任一步失败均不进入战斗，已 reserve 但未绑定车的 operation 必须 CANCELLED 后 release quota。恢复器对“operation 已存在、quota/车绑定缺一段”的中间态执行同样补齐或取消逻辑。
  5. 释放车锁后立即把攻击方当前阵容复制为只读战斗输入，再使用双方不可变输入推演，期间按 DC-3.1 续租；达到 `rob_battle_timeout_seconds` 必须中止并由持有最新 `leaseToken` 的线程取消。成功得到结果后以 `operationId + 最新 leaseToken + PREPARED` CAS 到 `BATTLE_DONE`，同时一次固化 `isWin/deductRewards/fightId/fightDetailDigest/battleTime/serverDay`，再幂等 `commit` quota。只有此迁移成功才算一次实际挑战并消耗次数；失败则重新读取 operation，禁止覆盖 CANCELLED。
  6. 重新获取车短锁并恢复：战败只清预占并把 operation 置 CLOSED；战胜则以 `revision + activeRobOperationId` CAS 扣减 `remainRewards`、增加 `robbedCount`、追加 `appliedRobOperationIds`、清预占。车写成功而 operation 尚未推进时，恢复逻辑看到 applied 集合后只推进 `BATTLE_DONE -> CAR_APPLIED`，不会二次扣车。满 N 次立即出池。
  7. 胜利 operation 进入 REWARD_PENDING。若仍在 `playerMutationDeadline` 内，`deliverRobReward` 再次检查墓碑、Player 存在性和容量，把奖励+Receipt 原子写 Redis-primary 后只推进到 `REWARD_DELIVERED`；超过截止/容量不足/提交不确定分别保持 REWARD_PENDING 并返回 20927/9001/可重试错误。reconciler 以 fresh lock 将最新 Redis 整档耐久化并确认 Receipt 后才 CAS 到 CLOSED。相同请求看到 Receipt 不再发奖，只恢复耐久化/收口。
  8. `CARAVAN_GET_INFO`、战报查询和相同 `request_id/request_seq` 重试扫描当前玩家非终态 operation 并恢复；这些 Caravan 命令使用 DC-3.1 的 30/90 秒玩家锁。登录前置切面只允许恢复不写 Player 的 operation/车/quota 状态并标记“有待补偿”，不得在普通 8 秒登录锁内加奖；实际 Player 补发延后到第一个 Caravan 命令。任何从 BATTLE_DONE 起的记录最终满足：挑战次数恰好 1；胜利时车扣减恰好 1且奖励回执恰好 1；失败时车与奖励均不变。

- **DC-4.3 补偿资源同步规范 (proto-rules §3.5/§5)**：
  - 请求协议触发补偿并实际新增资源时，响应追加 `collected_items`，形态固定为 `{item_pieces:[...], items:[type,count,...], ...typed lists}`，使用同一个 `AirCommonRewardsMessage` 聚合本次恢复的多笔奖励；不得把该对象放进顶层 `items`。
  - 无补偿或因背包满仍保持 REWARD_PENDING 时省略 `collected_items`；后者返回 9001，operation 与次数保持不变，清理背包后可继续恢复。
  - 登录阶段不直接发 Caravan 补偿，只记录 pending 提示；因此不改登录全量背包协议。补偿由 Caravan 协议触发，成功时仅在该响应追加标准 `collected_items`，不下发错误形态的 `items:Object`。

- **DC-4.4 领奖 operation 与 Player 同载体回执 (BR-8, AC-6)**：
  - 领奖 operationId 固定为 `CLAIM:{carId}`。在车主玩家锁→车短锁下校验 `targetType==PERSONAL`、`ownerId`、槽位 `carId/slotId` 双向绑定及容量。若车有 `activeRobOperationId`：PREPARED 且租约有效则返回 20922；过期则先按 fencing 取消；BATTLE_DONE 及后续必须先把扣车状态恢复到 CAR_APPLIED/清预占。只有 `activeRobOperationId` 为空后，才允许把已到期 RUNNING 持久化为 FINISHED，杜绝先领取全奖再落后应用扣车。
  - 以 `revision` CAS 写 `FINISHED -> CLAIMING` 和 `claimOperationId`；随后释放车锁，在 Redis-first 最新 Player 内一次变更奖励与同 operationId Receipt，并调用 `updateCaravanCritical`。不确定提交时保持 CLAIMING，重试按 DC-1.1 读取最新态并对账回执。
  - Redis Receipt 存在但 MySQL 尚未确认时，车保持 CLAIMING。reconciler fresh-lock 刷入最新 Redis 整档并确认 Receipt 后，才在车短锁内 CAS 设置 `appliedClaimOperationId`、SETTLED并清 claimOperationId，再用 `CaravanPlayerDao.saveCritical` 复位槽位 IDLE。任一步失败由 GET_INFO/领奖重试自愈；固定 CLAIM operationId 保证不重发。
  - 同一车只有固定 operationId；多槽车各自 carId 不同，任何交叉重试都不能共享或覆盖回执。

---

## 7. 懒重置与删号生命周期防卫 (BR-1, BR-8)

- **DC-5.1 跨天懒重置**：
  - 在所有入口（查询主界面、发车、刷品质、解锁槽位、匹配、掠夺、领奖、战报、回放）处，先执行：
    ```java
    int today = DateUtil.getIntDay();
    if (playerModel.getLastDailyResetDate() < today) {
        playerModel.setTodayEscortCount(0);
        playerModel.setTodayRobCount(0); // 展示缓存；安全计数仍以当日 operation 为准
        playerModel.setLastDailyResetDate(today);
        caravanPlayerDao.saveCritical(playerModel.getPlayerId(), playerModel);
    }
    ```
  - 不依赖系统定时任务是否准点触发，实现写入口防卫性自愈。

- **DC-5.2 删号前置屏障与后置事件兜底 (`PlayerHelper.deletePlayer` / `PlayerDeleteEvent`)**：
  - `PlayerHelper.deletePlayer` 在 `findPlayer` 成功后、`exitLegion`、`delKeys(Player Redis)`、`PlayerMapper.deletePlayer` 等任何副作用之前，必须获取 `CaravanGuardDeleteCoordinator.beforePlayerDelete(player)` 返回的 `DeleteFence`。墓碑 Redis JSON 与 Mongo/缓存对象共用下表简写；`state` 落盘仍为字面量 `DELETING`/`DELETED`（不是 int，避免与车/槽 `ss`、operation `sst` 语义混用）。DELETING 初始与心跳租约均为 60 秒。写墓碑失败立即中止核心删号。前置阶段不删除 Caravan 业务数据，避免核心删号失败却先清玩法资产。
  - **`DeleteFence` JSON 键（Redis `caravan:deleted-player:{playerId}`）**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `playerId` | `pid` | String |
    | `deleteOperationId` | `doid` | String |
    | `state` | `dst` | String；仅 `DELETING`/`DELETED` |
    | `leaseToken` | `lt` | String（墓碑文档内；与战报 `lt` 不同对象） |
    | `leaseUntil` | `lu` | Date |
    | `updatedAt` | `uat` | int，秒 |
  - 核心流程调用 PlayerMapper 删除后必须查询确认 MySQL Player 不存在，再调用 `DeleteFence.commitDeleted()`：把墓碑转 DELETED，执行下述 Caravan 取消/清理并最后再删一次 Player Redis。若异常退出且 MySQL Player 仍存在，`DeleteFence.close()` 撤销 DELETING 墓碑、保留 Caravan 数据；若 MySQL 已不存在则即使后续步骤抛错也必须走 commitDeleted 幂等收尾。commit lock 在确认/回滚完成后释放。不能把后置 `PlayerDeleteEvent` 当作主屏障。
  - 固定锁序为：正常协议 `PLAYER_LOCK -> CARAVAN_PLAYER_COMMIT_LOCK -> CARAVAN_CAR_LOCK`；无外层 PLAYER_LOCK 的 GM/机器人删号只取 `CARAVAN_PLAYER_COMMIT_LOCK -> CARAVAN_CAR_LOCK`，且绝不反向再取 PLAYER_LOCK。奖励提交在 `ItemHelper` 前和 Lua 关键提交前检查墓碑；若奖励先持 commit lock，则删除等待其资源+Receipt 提交结束后再写墓碑；若删除先写墓碑，后续奖励必定取消。
  - **孤立 DELETING 恢复**：任何奖励/登录/Caravan 入口见 DELETING 且 lease 有效，只返回/保持 `SETTLEMENT_PENDING`，不得把奖励 operation CANCELLED。lease 过期后获取 commit lock 并用 `deleteOperationId+leaseToken+DELETING` CAS 接管，再直查 Player MySQL：Player 仍存在则以相同条件 CAS 删除 DELETING 墓碑，重新加载最新 Player 并允许后续补偿；Player 已不存在则转 DELETED 并执行 `commitDeleted` 清理。DELETED 永久拒绝发奖，30 天 Redis 墓碑过期后仍以 MySQL 不存在为最终判据。
  - 车主删号：按 carId 排序、逐车获取短锁，CAS 将其名下 `RUNNING/FINISHED/CLAIMING` 个人车置 `CANCELLED`，清 `activeRobOperationId/claimOperationId`，从 bucket ZSet 出池并删除 `caravan:car:{carId}` 缓存；终止关联非终态 operation。Mongo 车保留 30 天审计后 TTL，不把“关闭”描述成物理立即删除。
  - 删除 `CaravanPlayerModel` 的 Mongo 与 Redis、玩家自身匹配白名单和回执随 Player 删除；其他玩家白名单允许惰性残留，但掠夺 Double-Check 会因墓碑/车终态拒绝并清索引。
  - 攻击方仅在墓碑已确认 DELETED 后：所有 PREPARED operation 取消并释放车预占；BATTLE_DONE/CAR_APPLIED/REWARD_PENDING 不再发奖并置 CANCELLED。DELETING 期间一律暂缓而不取消；若最终 ABORT，原 operation 可继续恢复。车已经扣减的事实不回滚给已删除账号。
  - 原有 `PlayerDeleteEvent` 发布后，`CaravanGuardDeleteListener` 只执行幂等兜底：再次清模块缓存/索引并再次删除 Player Redis key，防止历史或异常调用链遗漏；前置墓碑缺失必须告警。真实删号并发测试必须从 `PlayerHelper.deletePlayer` 入口驱动。

---

## 8. 公会列车模型前瞻与占用位约束 (BR-G1 ~ BR-G4)

- **DC-6.1 全局占用锁与唯一约束 (`BR-G1`)**：
  - 二期公会发车时，通过分布式锁 `RedisLockEnum.CARAVAN_GUILD_OCCUPY`（SubKey 为 `guildId`）做并发排队拦截。
  - Mongo 约束通过独立 `caravan_guild_occupancy` 实现：文档 `_id=guildId` 天然唯一，记录 `carId/status/revision`。CAS 创建占用成功后才能创建公会车；失败必须删除占用或由恢复任务补建车。释放仅允许匹配相同 carId 的终态流程执行。未领完历史车不释放。
- **DC-6.2 字段自包含与无损扩展**：
  - 本期建好四车厢 `cargoCells` 独立货格、整列唯一 `wholeTrainTempSnapshot`、`guildHeadRewards/captainClaimed`、乘客队列/登车名单/成员领取表及 `defenseSnapshot`。二期护卫队只替换快照来源，不改个人扣奖与个人分桶。
  - 刷新列表协议预留 `guild_train` 字段，本期恒返回 `null`。

---

## 9. 品质刷新、只升不降与保底流转 (BR-3)

- **DC-7.1 入参与前置校验**：
  - 入参：`slot_id`、非空 `request_id`、递增 `request_seq`；按 DC-1.1 窗口重放或拒绝过期序号。
  - 校验：功能开启；槽位存在且 `status == IDLE`；当前 `previewQuality < 5`（已是最高档橙色返回 `CARAVAN_ERROR_QUALITY_MAX`）；消耗材料充足（调用 `ItemHelper.isEnough`）。
- **DC-7.2 扣耗与权重刷新**：
  - 消耗统一读取 `XLSCaravanEscortConfig.refresh_cost`，保底读取同表 `refresh_guarantee_count`；随机权重读取 `XLSCaravanEscortQuality`。不得再引用未定义的 `XLSEscortConfig.getGuaranteeCount()`。
  - 在扣费前生成 `PendingCaravanCommand`，一次冻结 cost、`nextGuaranteeCount` 和随机 `targetQuality`，用 `CaravanPlayerDao.saveCritical` 落真源。恢复时复用冻结结果，禁止重抽。
  - 若 Player 中无该 operation 的 COST Receipt，则调用一次 `ItemHelper.cost`，把 Receipt 与扣费后的 Player 一起 `updateCaravanCritical`；若已有 Receipt 则不得再次扣费。结果不确定时按 DC-1.1 先读 Redis 最新整档、仅对账 MySQL Receipt，不得在旧对象上重扣。
- **DC-7.3 只升不降与持久化**：
  - 只升不降：`if (targetQuality > slot.previewQuality) { slot.previewQuality = targetQuality; }`。
  - Player Redis Receipt 存在且 reconciler 已在 MySQL 核对后，才以 `pendingCommand.operationId` 应用品质、保底和 `slot.lastAppliedOperationId`；`saveCritical` 成功后将结果移入 requestWindow 并清 pending。Mongo 已应用但清 pending 前崩溃时，lastApplied 命中只做收口。
  - 协议回包同步：下发 `slot_id`、`new_quality = slot.previewQuality`、`guarantee_count = slot.guaranteeCount`，以及扣除明细 `consume_items`。

---

## 10. 槽位解锁与资源消耗 (BR-2)

- **DC-8.1 槽位解锁判定**：
  - 入参：`slot_id`、非空 `request_id`、递增 `request_seq`。
  - 校验：功能开启；目标槽位当前为 `LOCKED`；前置槽位已解锁；满足配置表 `XLSEscortSlot` 解锁条件（等级/VIP门槛，或消耗材料充足）。
- **DC-8.2 扣除与状态跃迁**：
  - 使用与 DC-7 相同的 `PendingCaravanCommand` 状态机：先冻结消耗与目标槽状态并 `saveCritical`，再把扣费+COST Receipt 原子写 Redis；reconciler fresh-lock 刷 MySQL 确认后，才幂等应用 `slot.status=IDLE`、`previewQuality=1`、`guaranteeCount=0`、`unlockedSlots+1`、`lastAppliedOperationId`。
  - 任一保存失败返回失败且保留可恢复 pending；重试有 Receipt 不重复扣费、已应用 operation 不重复增加 unlockedSlots。只有命令收口后返回成功。
  - 协议回包同步：下发 `unlocked_slots`、`slot` 详细对象，以及 `consume_items`。

- **DC-8.3 发车跨文档恢复 (BR-4, AC-1)**：
  - `CARAVAN_START_ESCORT` 同样要求 `request_id + request_seq`。先在 `pendingCommand` 冻结 carId、品质、奖励、快照、start/endTime 与 bucketId 并保存；再以 carId 唯一键幂等插入车；最后应用槽位 RUNNING、绑定 carId、今日发车数 +1 和 `lastAppliedOperationId`，保存成功后才入 ZSet 并收口命令。
  - 崩溃恢复遵循“车不存在则按冻结载荷补建；车已存在则不重复建；槽已应用则不重复计数；ZSet.zAdd 同 member 幂等”。任何阶段都不会产生双车、空槽在途车或重复发车次数。

---

## 11. 协议字段设计核对表 (Protocol Design & Check)

依据 `.ai-workspace/context/proto-rules.md` 规约逐条核对本功能全部对外协议字段：

| 协议命令字 | 字段名 (snake_case) | 对外形态 | proto-rules 依据 | 是否复用标准关键字 / 说明 |
|---|---|---|---|---|
| `CARAVAN_GET_INFO` | `slots` | Array<Object> | §3.3 集合命名 | 槽位列表，每项展开为对象：`slot_id` (int), `status` (int, 0=LOCKED, 1=IDLE, 2=RUNNING, 3=FINISHED; 车在 CLAIMING 态对外映射为 3), `preview_quality` (int), `guarantee_count` (int), `car_info` (Object / null: 展开含 `car_id`, `quality`, `start_time`, `end_time`, `robbed_count`, `original_rewards`, `remain_rewards`) |
| `CARAVAN_GET_INFO` | `today_escort_count` | Integer | §3.4 标量字段 | 今日已发车次数 |
| `CARAVAN_GET_INFO` | `today_rob_count` | Integer | §3.4 标量字段 | 今日已掠夺次数 |
| `CARAVAN_GET_INFO` | `unlocked_slots` | Integer | §3.4 标量字段 | 当前已解锁槽位数 |
| `CARAVAN_GET_INFO` | `collected_items` | Object / 可选 | §3.5 + §5 | 补偿实际发奖时使用 `AirCommonRewardsMessage` 聚合；无补偿省略 |
| `CARAVAN_UNLOCK_SLOT` | `request_id`（请求） | String | §3.4 | 新增幂等键；当前登录 token 内唯一，重试必须复用 |
| `CARAVAN_UNLOCK_SLOT` | `request_seq`（请求） | Integer | §3.4 | 当前登录 token 内单调递增；窗口外旧序号拒绝，不重新执行 |
| `CARAVAN_UNLOCK_SLOT` | `unlocked_slots` | Integer | §3.4 标量字段 | 解锁后槽位总数 |
| `CARAVAN_UNLOCK_SLOT` | `slot` | Object | §3.4 对象命名 | 解锁后的槽位对象（`slot_id`, `status=1`, `preview_quality=1`） |
| `CARAVAN_UNLOCK_SLOT` | `consume_items` | Object | §3.5 既有关键字 | 复用 `PlayerHelper.getAirItem` 标准结构 `{item_pieces:[], items:[]}` |
| `CARAVAN_UNLOCK_SLOT` | `operation_id` | String | §3.4 | 服务端幂等操作标识，成功与重放一致 |
| `CARAVAN_UNLOCK_SLOT` | `settlement_pending` | Boolean / 可选 | §3.4 | Redis 扣费已提交但耐久化未收口时为 true，客户端同请求重试 |
| `CARAVAN_REFRESH_QUALITY` | `request_id`（请求） | String | §3.4 | 新增幂等键；当前登录 token 内唯一 |
| `CARAVAN_REFRESH_QUALITY` | `request_seq`（请求） | Integer | §3.4 | 当前登录 token 内单调递增；用于 64 条有界幂等窗口 |
| `CARAVAN_REFRESH_QUALITY` | `slot_id` | Integer | §3.4 标量字段 | 目标槽位ID |
| `CARAVAN_REFRESH_QUALITY` | `new_quality` | Integer | §3.4 标量字段 | 刷新后的当前品质 |
| `CARAVAN_REFRESH_QUALITY` | `guarantee_count` | Integer | §3.4 标量字段 | 最新保底累计刷新次数 |
| `CARAVAN_REFRESH_QUALITY` | `consume_items` | Object | §3.5 既有关键字 | 刷品质扣除明细（标准 `getAirItem` 结构） |
| `CARAVAN_REFRESH_QUALITY` | `operation_id` | String | §3.4 | 服务端幂等操作标识 |
| `CARAVAN_REFRESH_QUALITY` | `settlement_pending` | Boolean / 可选 | §3.4 | pending 时不重抽品质、不重扣费，客户端同请求重试 |
| `CARAVAN_START_ESCORT` | `request_id`（请求） | String | §3.4 | 新增幂等键；当前登录 token 内唯一 |
| `CARAVAN_START_ESCORT` | `request_seq`（请求） | Integer | §3.4 | 当前登录 token 内单调递增；窗口外旧序号返回 20928 |
| `CARAVAN_START_ESCORT` | `car_id` | String | §3.4 标量字段 | 成功发车后的雪花 ID（字符串化防长整型截断） |
| `CARAVAN_START_ESCORT` | `today_escort_count`| Integer | §3.4 标量字段 | 发车后最新今日已发车次数 |
| `CARAVAN_START_ESCORT` | `slot` | Object | §3.4 对象命名 | 发车后跃迁为 RUNNING 的槽位对象，含 `car_id`, `end_time` |
| `CARAVAN_START_ESCORT` | `operation_id` | String | §3.4 | 服务端幂等操作标识 |
| `CARAVAN_GET_OPPONENTS` | `opponents` | Array<Object> | §3.3 集合命名 | 个人镖车列表，每项展开为对象：`car_id` (String), `owner_name` (String), `legion_name` (String, 实时查军团模块，无军团给空串 `""`), `power` (Long), `quality` (Integer, 直接取自 car.quality), `remain_time` (Integer), `robbed_count` (Integer), `lootable_items` (Array<Object>, 每项含 `item_type`, `item_count`) |
| `CARAVAN_GET_OPPONENTS` | `guild_train` | Object / null | §3.4 对象命名 | 公会列车占位对象（本期恒为 null） |
| `CARAVAN_ROB_OPPONENT` | `is_win` | Boolean | §3.4 布尔命名 | 挑战胜负判定 |
| `CARAVAN_ROB_OPPONENT` | `request_id`（请求） | String | §3.4 | 新增幂等键；相同键恢复/重放同一场战斗 |
| `CARAVAN_ROB_OPPONENT` | `request_seq`（请求） | Integer | §3.4 | 当前登录 token 内单调递增；与 request_id 一起形成唯一 operation |
| `CARAVAN_ROB_OPPONENT` | `today_rob_count` | Integer | §3.4 标量字段 | 挑战后最新今日已掠夺次数 |
| `CARAVAN_ROB_OPPONENT` | `collected_items` | Object | §3.5 既有关键字 | 掠夺胜利获得的战利品（标准 `getAirItem` 结构；战败为空结构） |
| `CARAVAN_ROB_OPPONENT` | `fight_id` | String | §3.4 标量字段 | 战斗记录与回放唯一标识雪花 ID |
| `CARAVAN_ROB_OPPONENT` | `fight_detail` | Object | §3.4 对象命名 | 战斗回放行动帧 JSON，供客户端当场播放推演动画 |
| `CARAVAN_ROB_OPPONENT` | `operation_id` | String | §3.4 | 与战报 log_id 相同 |
| `CARAVAN_ROB_OPPONENT` | `settlement_pending` | Boolean / 可选 | §3.4 | 超过玩家锁安全预算时返回 true，并配合 20927；客户端以同一 request_id 重试，不得发起新战斗 |
| `CARAVAN_CLAIM_REWARD` | `slot_id` | Integer | §3.4 标量字段 | 领奖的目标槽位 |
| `CARAVAN_CLAIM_REWARD` | `slot` | Object | §3.4 对象命名 | 领奖后复位为 IDLE 的槽位对象，含初始白色预览 |
| `CARAVAN_CLAIM_REWARD` | `collected_items` | Object | §3.5 既有关键字 | 最终领到背包的剩余奖励（标准 `getAirItem` 结构） |
| `CARAVAN_CLAIM_REWARD` | `settlement_pending` | Boolean / 可选 | §3.4 | Redis 奖励已提交但车/槽尚未耐久收口时为 true |
| `CARAVAN_GET_BATTLE_LOGS`| `battle_logs` | Array<Object> | §3.3 集合命名 | 个人镖车战报列表，每项展开：`log_id` (String), `attacker_name` (String), `is_win` (Boolean), `collected_items` (Object, 标准 `getAirItem` 结构，表示该场被掠夺物资), `battle_time` (Integer), `fight_id` (String) |
| `CARAVAN_GET_BATTLE_LOGS`| `collected_items` | Object / 可选 | §3.5 + §5 | 多笔补偿实际发奖的聚合差量；无补偿省略 |
| `CARAVAN_GET_BATTLE_REPLAY`| `fight_id` | String | §3.4 标量字段 | 回放请求目标标识（仅攻防双方可查，非双方返回 20923） |
| `CARAVAN_GET_BATTLE_REPLAY`| `fight_detail` | Object | §3.4 对象命名 | 从 Redis 读取的完整推演帧动画数据 |

---

## 12. 异常分支与错误码映射表 (EX-1 ~ EX-10)

统一响应格式：失败时必须包含 `result.put("STATE", "fail")` 与 `result.put("code", ...)`。

| 业务场景 / 例外 | 错误码常量 (AirParam) | 数值 | 业务提示说明 |
|---|---|---|---|
| 功能未开启 / 等级或版本不足 | `ERROR_CODE_30001_功能未开启` | 30001 | 功能尚未开启 |
| 参数非法（slot_id 不合法 / car_id 空） | `ERROR_CODE_2006_参数错误` | 2006 | 参数错误 |
| 道具或材料不足（刷品质/解锁槽位） | `ERROR_CODE_2001_所需道具和材料不足` | 2001 | 道具不足 |
| 今日发车次数已达上限 | `ERROR_CODE_4001_当日次数超限` | 4001 | 今日发车次数已用尽 |
| 今日掠夺次数已达上限 | `ERROR_CODE_4001_当日次数超限` | 4001 | 今日掠夺次数已用尽 |
| 目标槽位未解锁 | `CARAVAN_ERROR_SLOT_LOCKED` | 20925 | 目标槽位尚未解锁 |
| 目标槽位非空闲 / 状态不满足 | `CARAVAN_ERROR_SLOT_NOT_IDLE` | 20920 | 槽位当前不可发车或刷品质 |
| 槽位已达最高品质 | `CARAVAN_ERROR_QUALITY_MAX` | 20921 | 已达到最高品质 |
| 目标镖车已被其他玩家挑战中 | `CARAVAN_ERROR_TARGET_BUSY` | 20922 | 目标镖车正在被挑战中，请稍后 |
| 目标不在白名单 / 已到期 / 已满被抢 / 是自己 / 是当前同军团 | `CARAVAN_ERROR_TARGET_INVALID` | 20923 | 目标镖车已无法掠夺，请刷新列表 |
| 重复领取已结算关闭的镖车 | `CARAVAN_ERROR_ALREADY_CLAIMED` | 20924 | 该镖车奖励已领取 |
| 战斗回放数据已过期 | `CARAVAN_ERROR_REPLAY_EXPIRED` | 20926 | 该战斗回放记录已过期 |
| 资源已写 Redis、耐久化或模块状态仍待收口 | `CARAVAN_ERROR_SETTLEMENT_PENDING` | 20927 | 结算处理中；写命令复用 request_id/request_seq，领奖复用 slot_id 重试 |
| 请求序号已超出幂等重放窗口 | `CARAVAN_ERROR_REQUEST_EXPIRED` | 20928 | 请求已过期；不得以旧 request_id 重新执行写操作 |
| 玩家装备或道具背包空间已满 | `ERROR_CODE_9001_背包已满` | 9001 | 背包空间不足，请先清理背包 |

---

## 13. 风险与非功能性契约 (Design Risks & Testability)

### DR-1 兼容性与并发安全 (BR-4, BR-6, BR-7)
- `DR-1.1` **防守方离线属性变更不污染 (Anti-Penetration & Fail-Closed)**：防守方战力、编队及最小切片在发车时固化。合法无无人机/哨卫/机魂时仍调用对应缓存 setter 写入空对象/null并置初始化位；formation 声明存在但切片缺失才判快照损坏并在公共 PVP 前 fail-closed。CARAVAN_PVP 不查防守方 live DB/Redis、不调用 `update(defPlayer)`；非 CARAVAN 分支保持原 `GuardHelper.getGuard` 与 null→continue 容错。
- `DR-1.2` **单向锁与防死锁**：攻击方掠夺时按「攻击方 PLAYER_LOCK $\to$ 玩家提交锁 $\to$ 目标车级锁」单向获取；领奖同序；绝不获取防守方玩家锁。掠夺使用 90 秒同 key PLAYER_LOCK、60 秒战斗硬超时、75 秒提交截止和 Lua token 校验；越过截止只由后续同 request_id/request_seq 的新锁请求补偿。
- `DR-1.3` **大服有界采样与桶级恢复**：每桶随机起始 rank + 有界窗口，读取预算由 `match_adjacent_bucket_layers/match_sample_per_bucket/match_refill_rounds` 相乘；过期清理受 `match_expired_cleanup_batch` 限制；重建按 bucketId + `_id` 分页且每次同步最多一批。候选读取、同步清理与重建均有明确上限。
- `DR-1.4` **结算最终一致性与可判定恢复**：车、operation、Player 不宣称跨库 ACID；通过“先建可恢复 operation、车 revision/已应用 ID、资源与 Receipt 同 Player 提交”使每个故障断点都可判定。任何关键 DAO 返回失败均不得推进终态或返回成功。
- `DR-1.5` **战报与回放生命周期隔离**：非终态 operation 不设 TTL；CLOSED/CANCELLED 保留 30 天；回放 Redis 3 天。历史 quota 仅承担准入日限额，日终 7 天后可清，长期 REWARD_PENDING 的次数事实仍由 operation 的 serverDay 保留，恢复不依赖旧 quota。非终态 Receipt 永不按容量修剪并纳入数量监控；删号墓碑 30 天后仍以 Player MySQL 不存在作最终拒绝依据。
- `DR-1.6` **发布兼容屏障**：服务端代码与新 Player 字段先全节点部署，确认旧节点清零后才开启功能/发布客户端；新协议均为新增，旧客户端忽略。功能开关开启后禁止回滚到不识别 `caravanReceiptData` 的服务端版本，除非先关闭入口并完成所有非终态 operation。

### DR-2 公共 PVP 八维差分矩阵 (AC-8，04_change_impact.json 的人工可读投影)

| 切面 | CARAVAN_PVP | 代表旧键 `竞技场_4` / 其他旧键 | 结论 |
|---|---|---|---|
| 前置/INIT | 使用冻结 defenseSnapshot 构造离线壳 | 继续加载既有在线/离线 Player | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| QUERY | Caravan 查看/匹配协议；不改变旧协议 | Arena/StarCraft/Salt/Melee 既有查询原样 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| VALIDATE | 车白名单、类型、军团、预占与快照完整性 | 旧玩法自己的资格/次数/阵容校验原样 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| MUTATE | operation 状态机驱动车扣减与奖励 | 旧入口的排行、积分、次数、战报副作用不变 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| PERSIST | 新 Caravan Mongo/Redis + Player Receipt | 不新增旧玩法存储写入，不改变旧保存顺序 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| RESET | 自然日次数与 operation 按 serverDay 核算 | 旧玩法赛季/日重置入口与口径不变 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| SERIALIZE | 新 Caravan 协议字段 | 旧协议字段、类型、缺哨卫容错原样 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| COMPENSATE | 非终态 operation 登录/查询恢复 | 旧玩法既有回放/结算/补偿入口原样 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |

### TW-1 测试性挂钩与验证契约 (BR-8, BR-9, AC-1 ~ AC-10)
- `TW-1.1` **内部协议驱动**：使用 `ServerEntrance.getPlayerProcess().doHttpRequest(message)` 驱动全量协议测试。
- `TW-1.2` **时间推进测试挂钩**：运镖倒计时测试通过直接在测试代码中修改被测镖车实体的 `endTime`（如 `car.setEndTime(DateUtil.getSecond() - 10)`）模拟运镖完成，无需篡改或注入全局系统时钟。
- `TW-1.4` **离线推演隔离性自动化校验**：在单元测试中构建在途车后，人为大幅改动防守方 live 玩家的装备、战机、无人机与主战哨卫等级，触发掠夺推演，断言推演所采纳的防守方属性、战力与伤害依然严格等于发车时的快照值，且后台 Redis/Mongo 日志中无针对防守方 live 数据的读取。
- `TW-1.3` **真实删号入口**：从 `PlayerHelper.deletePlayer` 驱动，断言首个副作用前已写 DELETING。覆盖奖励先拿/删号先拿 commit lock；删号完成后 Player MySQL/Redis 均不存在且 Caravan 清理幂等。另在写 DELETING 后杀进程：lease 内奖励只暂缓；过期后 MySQL 仍在则 ABORT 并继续补偿，MySQL 已删则转 DELETED 完成清理，不能把活账号拒绝 30 天。
- `TW-1.5` **状态机逐断点冷重载**：对 PREPARED、quota 已预占但车未绑定、BATTLE_DONE、quota 未 commit、车已应用、Redis Receipt 已写但 reconciler 未跑、fresh-lock MySQL 已刷但 operation 未收口、槽位未复位逐点故障注入。构造 Redis 余额 200/MySQL 100 后加奖 10，长请求绝不直写 MySQL；reconciler 必须重读最新 Redis 并得到 210，且名额、次数、车扣减、奖励各一次。
- `TW-1.6` **扣费命令与请求窗口故障注入**：刷新和解锁覆盖 pending 已存、Mongo 已执行但确认丢失且旧 Redis 仍在、Player 扣费+Receipt 已存、模块状态已应用四个断点；相同 request_id/request_seq 重试不重抽、不重扣。连续完成 65 条后重放第 1 条必须返回 20928，不能再次扣费/发车。
- `TW-1.7` **锁租约与 fencing**：车锁覆盖正常心跳、停止心跳后 leaseToken 取消和旧线程 BATTLE_DONE 失败。Player 测试覆盖伪造/过期 token 的 Lua 拒绝 SET；并在 Lua 成功后暂停原长请求、让后续普通请求更新 Player，断言原请求不再有任何 MySQL 写，fresh-lock reconciler 最终读取并持久化后续请求的最新 Redis 值。另覆盖 75 秒早退和同 request_id/request_seq 补发一次。
- `TW-1.8` **旧 PVP 表征**：从 `04.entryPoints` 抽 `竞技场_4` 与 `星际争霸_2`，分别以 ARENA 正式入口及 `SC_BATTLE_MAIN_SCREEN/SC_FIGHT_INFO -> SC_BATTLE -> SC_PLAYER_BATTLE_DETAIL` 执行 QUERY→MUTATE→回放；包含 GuardHelper 返回 null 继续、冷重载、Arena 懒重置及 bypass-prior-query。CARAVAN_PVP 另有完整 FUNCTIONAL Case，管理验证使用真实 `PVPSimulationHelper#doSomeFights`。
- `TW-1.9` **容量与补偿**：开战前满包不创建 operation/不扣次数；战后进入 REWARD_PENDING 再满包时保留已消耗次数与车扣减，清包后恢复恰好一次，并验证 `collected_items` 聚合结构。
