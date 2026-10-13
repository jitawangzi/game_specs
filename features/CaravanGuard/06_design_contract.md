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
| 业务错误码 | `AirParam.java` | 修改（纯增量） | 新增 20920~20928 段错误码（含 20928 CARAVAN_ERROR_TEAM_OCCUPIED 编队已被其他镖车使用），次数不足统一复用已有的 `ERROR_CODE_4001_当日次数超限`，功能未开复用 `ERROR_CODE_30001_功能未开启`，背包满统一复用现网真实的 `ERROR_CODE_9001_背包已满` (9001) |
| PVP 阵容常数 | `DevelopFormationConst.java` | 修改（纯增量） | `PVPType` 枚举新增 `CARAVAN_PVP(6, 1, true, false, "商队护送")`（五参构造，防守方禁止使用当前实时编队） |
| 锁枚举定义 | `RedisLockEnum.java` | 修改（纯增量） | 新增 `CARAVAN_CAR_LOCK` (30000ms)、`CARAVAN_GUILD_OCCUPY` (5000ms)、`CARAVAN_BUCKET_REBUILD_LOCK` (5000ms)。车锁在掠夺/领奖全程持有 30 秒，覆盖同步推演与持久化结算 |
| 玩家协议锁适配 | `PlayerProcessImpl.java`、`PlayerIDLockHelper.java` | 保持默认（零改动） | 玩家通用锁使用默认租期（8 秒），无需对 `CARAVAN_ROB_OPPONENT` 做特殊扩大处理 |
| Redis Key 枚举 | `RedisKeyEnum.java` | 修改（纯增量） | 保留原7个键并新增DC-2.1的4个匹配派生键；**重建锁不进 RedisKeyEnum**，只进 `RedisLockEnum.CARAVAN_BUCKET_REBUILD_LOCK`。所有 key 仅通过枚举生成 |
| Mongo 集合定义 | `MongoDBUtils.MongoEntryType` | 修改（纯增量） | 登记 `CARAVAN_PLAYER`、`CARAVAN_CAR`、`CARAVAN_BATTLE_LOG`、`CARAVAN_GUILD_OCCUPANCY`；战报统一 30 天 TTL |
| TA 操作类型 | `TAOperationType.java` | 修改（纯增量） | 现网 `GET_AB_CHANGE_NAME_REWARD` 已占用 **294**，禁止复用。商队登记 `295=CARAVAN_REFRESH_COST`, `296=CARAVAN_UNLOCK_SLOT_COST`, `297=CARAVAN_ROB_REWARD`, `298=CARAVAN_CLAIM_REWARD` |
| 协议 Action 与消息类 | `CaravanGuardAction.java`、`Caravan*Message.java` | 新建 | 协议分发入口与 12 个独立请求消息类（每个协议一个专用 Message 类，无冗余参数）。Action 采用标准 `@Command(PlayerOptionParam.CARAVAN_*)`，方法内显式校验功能开启并直接委托 `CaravanGuardHelper.production()` 单例门面，无单测后门侵入 |
| 业务 Helper | `CaravanGuardHelper.java` | 新建 | 槽位状态机、车级掠夺互斥、战斗编排、离线快照及删号屏障；不包含跨请求历史恢复状态机 |
| 匹配与分桶 | `CaravanBucketPoolHelper.java` | 新建 | 品质×层有界抽样、候选与白名单分离、后台限流分页恢复（DC-2） |
| 业务 Mongo 门面 | `CommonMongoOperations.java`、`DefaultCommonMongoOperations.java` | 新建（项目通用沉淀） | 位于 `com.joyfort.minigame.utils`；提供原子 CAS `updateFirst`、防重 `tryInsert`、条件与主键查询、删除、索引维护等轻量 Mongo 操作；生产委托 `MongoTemplate`，单测支持轻量内存 Fake 注入；由多文档/CAS 实体（车辆/战报/公会占用）使用，单玩家 DAO 严禁依赖 |
| 玩家数据持久化 | `CaravanPlayerDao.java` | 新建 | 继承 `AbsSinglePlayerModelMongoDao<CaravanPlayerModel, CaravanPlayerModelEntry>`，遵循老项目原生体系，由 `MongoDBUtils.MongoEntryType.CARAVAN_PLAYER` 与 `CaravanPlayerMapper` 统一落库，严禁注入 `CommonMongoOperations`；提供 `save(playerId, model)` 在玩家锁内读写并刷新 Redis 缓存 |
| 镖车实体持久化 | `CaravanCarDao.java` | 新建 | 注入 `CommonMongoOperations`；镖车真源、revision CAS、缓存失效、删除回滚；关键更新严格返回真实成功/失败 |
| 战报/操作日志 | `CaravanBattleLogDao.java` | 新建 | 注入 `CommonMongoOperations`；`caravan_battle_log` 承载审计三态（PROCESSING/SUCCESS/FAILED），提供战报插入、更新与查询 |
| 删号后置清理 | `PlayerHelper.java`、`CaravanGuardDeleteCoordinator.java`、`CaravanGuardDeleteListener.java` | 修改/新建 | 删号时清理玩家模型、将名下镖车出池/取消并清缓存 |
| 既有 PVP 引擎 | `PVPFightHelper.java` | 修改（微小增量适配） | `initPvpFightInfo` 与 `initPVPAtkUnits` 显式增加 `int pvpType` 入参（直接由 `calOnePVPFight` 传入）；在 `isGuard` 分支中，**仅当** `pvpType == CARAVAN_PVP` 时才走快照缓存优先与 fail-closed；非商队老玩法 100% 保持既有的 `GuardHelper.getGuard(player, mainGuardUUID)`，零改动零回归 |
| 既有发奖/扣耗 | `ItemHelper` | 复用（零改动） | `ItemHelper.addReward/cost` 配合既有 `PlayerMapper.update/updateNow` 正常同步持久化，不引入专用持久化中间件 |
| 品质奖励生成器 | `CaravanQualityRewardGenerator.java` | 新建 | 领域服务：品质权重随机抽取、保底拦截、奖励格子数量与内容按权重独立抽取组装、总奖励扁平化汇总；个人车与公会车 100% 共用 |
| 静态配置表 | `game_base_param.xlsx` (ID 504~518)、`caravan_escort_quality.xlsx`、`caravan_escort_reward_pool.xlsx` | 统一规范 | 全局参数（每日4次发车、每日4次掠夺、刷新消耗等）统一由 `game_base_param.xlsx` 承载，算法内部常量收敛于 `CaravanGuardHelper`；5品质专属时长/格子数/权重表与独立奖励库表通过 `XLSDataManager` 规范加载并校验 |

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
| `RedisLockEnum.CARAVAN_CAR_LOCK` | `CARAVAN_CAR_LOCK` | `30000` ms (30秒) |
| `RedisLockEnum.CARAVAN_GUILD_OCCUPY` | `CARAVAN_GUILD_OCCUPY` | `5000` ms |
| `RedisLockEnum.CARAVAN_BUCKET_REBUILD_LOCK` | `CARAVAN_BUCKET_REBUILD_LOCK` | `5000` ms；完整 Redis 键为 `CARAVAN_BUCKET_REBUILD_LOCK:{bucketId}` |

---

## 3. 设计契约条款 (Design Contracts)

### DC-1 数据模型与存储真源规范 (BR-1, BR-2, BR-8, BR-9)

- **存储键简写总则（coding-style B1，无 AUDIT-EXEMPT）**：
  - **落盘形态**：Mongo 文档字段与 Redis 缓存 JSON **共用同一套简写键**。Java 成员保持全称可读；实现必须同时标注 `com.alibaba.fastjson.annotation.JSONField(name="<键>")` 与 `org.springframework.data.mongodb.core.mapping.Field("<键>")`，禁止只改 Java 字段名为简写、禁止 Redis 与 Mongo 各用一套键。
  - **主键**：`CaravanPlayerModel.playerId`、`CaravanCarModel.carId`、`CaravanBattleLog.logId` 必须 `@Id` 映射 Mongo `_id`。`CaravanGuildOccupancy.guildId` 已有 `@Id`，保持。`@Id` 在 Mongo 中只表现为 `_id`；Redis FastJSON 仍写出下表简写键（与 `_id` 同值），供缓存反序列化。
  - **协议隔离**：第 11 节对外协议仍为 snake_case 全称（`start_time`/`status`/`player_id` 等）。**禁止**因存储简写改协议字段名。组包时从 Java 全称 getter 取值，不得把 `st`/`ss` 直接当下发键。
  - **嵌套现网类型**：`BaseResInfo` 以及快照内嵌的 `DevelopFormationParams`/`PVPFightCache`/`AirFighterRecord`/`AirEquipCompEntity`/`DroneBean`/`Guard`/`PlayerIntelligence` 沿用其**既有** FastJSON 字段名，**禁止**在这些公共类上打 Caravan `@JSONField`（会污染 live Player 档）。仅 Caravan 自有包装类型按下表简写。
  - **索引与 CAS**：Mongo 索引路径、条件更新字段名一律用下表 JSON 键（如 `$inc rev`、`sst:5`），不得再写 Java 全称。
  - **枚举落盘**：见 DC-1.4，`settlementStatus` JSON 必须为 int 0–6。

- **DC-1.1 玩家个人押镖模型 (`CaravanPlayerModel`)**：
  - 介质：MongoDB `caravan_player`（真源） + Redis `caravan:player:{playerId}`（读写缓存）。
  - 继承项目标准 `AbsSinglePlayerModelMongoDao` 架构，重写 `getRedisKeyEnum()` 返回 `RedisKeyEnum.CARAVAN_PLAYER`。
  - 字段定义：
    - `playerId` (String, 主键；`@Id` → Mongo `_id`，Redis JSON 键 `pid`)
    - `todayEscortCount` (int, 今日已发车次数，上限 4 次)
    - `todayRobCount` (int, 今日已掠夺次数；在玩家锁内校验上限并自增，作为唯一业务计数)
    - `lastDailyResetDate` (int, 上次跨天自然日 `DateUtil.getIntDay()`)
    - `unlockedSlots` (int, 已解锁槽位数量，**初始为 2**，槽 1 与槽 2 初始均为 EMPTY)
    - `slots` (Map<Integer, SlotEntry>, 槽位明细)：
      - `slotId` (1, 2, 3...)
      - `status` (LOCKED=0, EMPTY=1, OCCUPIED=2)
      - `carId` (String, 绑定的车辆 ID，EMPTY 时为 null)
    - `targetOpponentCarIds` (List<String>, 当前匹配出的合法目标 carId 白名单列表，持续有效直到玩家下一次主动点击刷新)
    - `opponentsGenerateTime` (int, 匹配白名单生成秒级时间戳，用于审计与日志追踪)
  - **初始槽位规范 (BR-2.2)**：
    押镖为全大服全新上线独立数据集合，玩家初次开启功能时由 `CaravanPlayerDao.initPlayerModel` / `CaravanPlayerModel` 构造函数统一初始化 2 个可用槽位（`unlockedSlots = 2`，槽位 1 与槽位 2 均为 `STATUS_EMPTY = 1`，`carId = null`），无需在业务层维护老数据槽位补齐自愈逻辑。
  - **JSON 存储键（Java 全称 \| JSON 键 \| 类型）**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `playerId` | `pid` | String；`@Id` → Mongo `_id` |
    | `todayEscortCount` | `tec` | int |
    | `todayRobCount` | `trc` | int |
    | `lastDailyResetDate` | `ldr` | int |
    | `unlockedSlots` | `us` | int（初始=2） |
    | `slots` | `sls` | Map&lt;Integer, CaravanSlot&gt;（键仍为槽位号整型字符串） |
    | `targetOpponentCarIds` | `toc` | List&lt;String&gt; |
    | `opponentsGenerateTime` | `ogt` | int |
  - **`CaravanSlot`**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `slotId` | `sid` | int |
    | `status` | `ss` | int；LOCKED=0 EMPTY=1 OCCUPIED=2（槽状态，不用 `st`，`st` 留给时间） |
    | `carId` | `cid` | String；未绑定/空槽时为 null |
  - **`CaravanRewardSlot`（单奖励格子结构）**：
    | Java 名 | JSON 键 | 类型 | 说明 |
    |---|---|---|---|
    | `slotIndex` | `idx` | int | 格子序号（1~N） |
    | `items` | `its` | List&lt;BaseResInfo&gt; | 格子内物品（支持标准 RewardItem） |
  - **保存语义**：`CaravanPlayerDao.save(playerId, model)` 位于统一玩家锁内：遵循项目原生 `AbsSinglePlayerModelMongoDao` 标准规范，写 Redis 缓存并经由 `CaravanPlayerModelEntry` + `MongoDBUtils.saveMongoEntryType` 向 Mongo 统一落库；任一失败返回 false、删除可疑缓存并记录结构化日志。不再维护 `rev` 版本、在途命令与 Player Receipt。

- **DC-1.2 运输车统一实体 (`CaravanCarModel`)**：
  - 介质：MongoDB `caravan_car`（真源） + Redis `caravan:car:{carId}`（热缓存，对应 `RedisKeyEnum.CARAVAN_CAR`）。
  - 状态生命周期：`PREP=0, RUNNING=1, FINISHED=2, CLAIMING=3, SETTLED=4, CANCELLED=5`。个人车与公会车全生命周期统一，个人车在准备期也拥有独立的 `CaravanCarModel`。
  - 索引：除匹配复合索引外，建立 `{ea:1}`、`expireAfterSeconds:0` 的 TTL 索引；仅终态写 `expireAt`（JSON `ea`），因此无限期未领取的 FINISHED 车绝不会被清理。
  - 结构自包含，支持个人车与公会车：
    - `carId` (String, 主键，雪花 ID `String.valueOf(SnowflakeUidUtil.nextId())`；`@Id` → Mongo `_id`，Redis JSON 键 `cid`)
    - `targetType` (int, 1=PERSONAL, 2=GUILD)
    - `quality` (int, 当前品质，配置 1~6 档，实际生效使用 2~6 档：2=G, 3=N, 4=R, 5=SR, 6=SSR，1 档未启用权重为 0。准备期初始生成并可随刷新自由波动)
    - `guaranteeCount` (int, 刷新品质累计次数，JSON 键 `gc`，第 6 次及以上保底 5 档 SR)
    - `ownerId` (String, 个人为车主 playerId；公会为车长 playerId)
    - `ownerName` (String, 车主/车长昵称)
    - `legionId` (String, 发车时车主/车长所属军团ID，未加入为空，仅供审计/展示快照)
    - `slotId` (int, 个人车占用车主的槽位ID)
    - `status` (int, 0=PREP, 1=RUNNING, 2=FINISHED, 3=CLAIMING, 4=SETTLED, 5=CANCELLED)
    - `revision` (long, Mongo CAS 版本；每次关键状态变更 `revision + 1`)
    - `expireAt` (Date, 仅 SETTLED/CANCELLED 设置为终态时间后 30 天；非终态为 null)
    - `startTime` / `endTime` (int, 发车与到期秒时间戳，发车时按当前品质读品质表 `escort_duration` 计算)
    - `bucketId` (int, 旧分桶号，发车后不可变；新索引按sp与版本边界派生，见DC-2.1)
    - `snapshotPower` (long, 发车瞬时战力快照)
    - `rewardSlots` (List<CaravanRewardSlot>, 发车固化的全部奖励格子，JSON 键 `rws`)
    - `originalRewards` (List<BaseResInfo>, 发车原始全部物品汇总，用于计算扣除比例与保底)
    - `remainRewards` (List<BaseResInfo>, 当前剩余物资列表)
    - `robbedCount` (int, 成功被掠夺次数，上限读表 `max_robbed_count`)
    - `defenseSnapshot` (String/JSON, 冻结的防守快照包，见下方结构)
    - `battleLogs` (List<CaravanBattleLog>, 本车在途最新被抢战报列表，最多保留 5 条，完整历史走 Mongo `caravan_battle_log`)
    - **公会列车预留字段（P1 实体落库，P2 协议填值）**：`guildId`、`prepEndTime`、`guildHeadRewards`、`captainClaimed`、`carriages`、`wholeTrainTempSnapshot`、`passengerQueue`、`passengers`、`memberClaimStatus`、`surpriseCount`、`privileges`。P1 不开放写协议。
  - **JSON 存储键（Java 全称 \| JSON 键 \| 类型 \| 说明）**：
    | Java 名 | JSON 键 | 类型 | 说明 |
    |---|---|---|---|
    | `carId` | `cid` | String | 主键；`@Id` → Mongo `_id` |
    | `targetType` | `tt` | int | 1=PERSONAL 2=GUILD |
    | `quality` | `q` | int | 1=绿, 2=蓝, 3=紫, 4=橙, 5=红 |
    | `ownerId` | `ow` | String | 车主/车长（不用 `opid`） |
    | `ownerName` | `on` | String | 车主/车长昵称 |
    | `legionId` | `lgid` | String | 发车时所属军团ID |
    | `slotId` | `sid` | int | 个人车占用槽位ID |
    | `teamId` | `tid` | int | 发车选中的出战基础编队 ID（1~3） |
    | `status` | `ss` | int | PREP=0, RUNNING=1, FINISHED=2, CLAIMING=3, SETTLED=4, CANCELLED=5 |
    | `revision` | `rev` | long | CAS 版本号 |
    | `expireAt` | `ea` | Date | 仅终态设置 30 天 TTL |
    | `startTime` | `st` | int | 发车秒级时间戳 |
    | `endTime` | `et` | int | 到期秒级时间戳（按品质时长计算） |
    | `bucketId` | `bid` | int | 战力分桶号 |
    | `snapshotPower` | `sp` | long | 发车瞬时战力 |
    | `rewardSlots` | `rws` | List&lt;CaravanRewardSlot&gt; | 发车固化全部奖励格子列表（8~12格） |
    | `originalRewards` | `orw` | List&lt;BaseResInfo&gt; | 发车原始全部物品汇总（用于保底计算） |
    | `remainRewards` | `rrw` | List&lt;BaseResInfo&gt; | 当前剩余物资列表 |
    | `robbedCount` | `rc` | int | 成功被掠夺次数 |
    | `defenseSnapshot` | `ds` | String | 冻结防守快照 JSON 串 |
    | `battleLogs` | `bls` | List&lt;CaravanBattleLog&gt; | 最近 5 条在途被掠战报 |
    | `guildId` | `gid` | String | 公会列车所属公会ID（P2预留） |
    | `prepEndTime` | `pet` | int | 公会列车准备结束时间（P2预留） |
    | `guildHeadRewards` | `ghr` | List&lt;BaseResInfo&gt; | 车头奖励快照（P2预留） |
    | `captainClaimed` | `cc` | boolean | 车长是否已领车头奖（P2预留） |
    | `carriages` | `cgs` | List&lt;CarriageData&gt; | 4节车厢明细（P2预留） |
    | `wholeTrainTempSnapshot` | `wtts` | CaravanGuildTrain | 整列暂存快照（P2预留） |
    | `passengerQueue` | `psq` | List&lt;String&gt; | 申请登车排队队列（P2预留） |
    | `passengers` | `psg` | List&lt;String&gt; | 登车护送成员列表（P2预留） |
    | `memberClaimStatus` | `mcs` | Map&lt;String, Boolean&gt; | 成员各自独立领奖凭据（P2预留） |
    | `surpriseCount` | `suc` | int | 惊喜触发次数（P2预留） |
    | `privileges` | `prv` | JSONObject | 军团特权生效快照（P2预留） |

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

- **DC-1.4 战报与掠夺审计日志规范 (`CaravanBattleLog` 与 `fight_detail`)**：
  - **单一事实集合**：MongoDB `caravan_battle_log` 同时是可见防守战报与掠夺操作审计日志；`logId == operationId`。
    - 索引规范：
      1. TTL 索引：`ea`（Java `expireAt`）使用 `Date` + `expireAfterSeconds:0`，统一 30 天 TTL；
      2. 复合查询索引：`{ow: 1, bt: -1}`（车主按时间倒序查看防守战报；Java `ownerId`/`battleTime`）；
      3. 回放索引：`{fid: 1}`（Java `fightId`）；
      4. 初始化时主动删除旧版 `request_scope_hash_uq` 索引。
    - 字段：
      - `logId` / `operationId` (String, 同一个服务端生成主键)
      - `carId` (String)
      - `ownerId` (String)
      - `attackerId` (String)
      - `attackerName` (String)
      - `isWin` (boolean)
      - `battleTime` (int, 秒级时间戳)
      - `serverDay` (int, 创建时冻结的自然日)
      - `settlementStatus` (**落盘为 int 编码 1–3**：`PROCESSING=1`, `SUCCESS=2`, `FAILED=3`。Java 枚举 `SettlementStatus`，通过 `getCode()` 映射)
      - `stage` (String, 阶段：ROB_START, ROB_BATTLE_DONE, ROB_COUNT_SAVED, ROB_CAR_DEDUCTED, ROB_REWARD_SAVED, ROB_COMPLETE, ERROR)
      - `errorCode` / `errorMessage` (int/String, 异常码与提示)
      - `rewardGranted` (boolean, 是否已成功发放奖励)
      - `expireAt` (Date, 统一 30 天 TTL)
      - `deductRewards` (List<BaseResInfo>, 战利品强类型资源列表)
      - `fightId` (String, 关联回放ID)
      - `fightDetailDigest` (String, 回放帧摘要)
    - **JSON 存储键**：
      | Java 名 | JSON 键 | 类型 |
      |---|---|---|
      | `logId` | `_id` | String；独立集合主键 |
      | `operationId` | `opid` | String；与 `_id` 同值 |
      | `carId` | `cid` | String |
      | `ownerId` | `ow` | String |
      | `attackerId` | `atk` | String |
      | `attackerName` | `atn` | String |
      | `isWin` | `win` | boolean |
      | `battleTime` | `bt` | int |
      | `serverDay` | `sd` | int |
      | `settlementStatus` | `sst` | **int 1–3** (`PROCESSING=1, SUCCESS=2, FAILED=3`) |
      | `stage` | `stg` | String |
      | `errorCode` | `ec` | int |
      | `errorMessage` | `em` | String |
      | `rewardGranted` | `rwg` | boolean |
      | `expireAt` | `ea` | Date |
      | `deductRewards` | `drw` | List&lt;BaseResInfo&gt; |
      | `fightId` | `fid` | String |
      | `fightDetailDigest` | `fdd` | String |
  - **战斗回放帧缓存**：Redis 键 `RedisKeyEnum.CARAVAN_REPLAY.getKeyName() + fightId`。
    - 结构：String（序列化的 `fight_detail` JSON 报文）。
    - TTL：3 天（259,200 秒），到期由 Redis 自动驱逐。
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

- **DC-1.6 每日掠夺限额轻量化管理 (替代已废弃的分布式 Quota 机制)**：
  - 彻底废弃独立的 `caravan_rob_quota` 集合与预留/提交两阶段机制。
  - 每日掠夺上限直接由 `CaravanPlayerModel.todayRobCount` 作为唯一真源；在玩家锁内执行 `< daily_max_rob_count` 校验。
  - 推演完成后，在持有车锁与玩家锁的原子链路内递增 `todayRobCount` 并通过 `CaravanPlayerDao.save` 持久化，无需维护分布式 Quota、TTL 租约或对账。

---

## 4. 个人匹配索引、候选缓存与有界恢复 (BR-4, BR-5, EX-10, EX-11, AC-13 ~ AC-19)

本节为本轮 INCREMENTAL/REVALIDATE 的匹配唯一契约，替换原本桶优先、采样直接成为白名单与请求内重建方案。保留原条款ID，新增DC-2.5起；公共PVP、奖励、每日重置、公会占用不变。

- **DC-2.1 索引与冻结战力 (BR-4, BR-5, AC-19)**：
  - 车主发车时所选编队战力保存在既有 snapshotPower/sp，护卫只影响 defenseSnapshot/ds，不替换匹配战力。攻击方复用 CaravanCommandService.snapshotPower(player) 的当前编队实时战力。边界左闭右开，首层从0开始，末层power_max=0。
  - 新索引为品质×层ZSet：caravan:mi:{md}:{iv}:{bi}:{q}，member=carId、score=endTime秒。md固定为同一大服Redis空间中的个人域p，不用逻辑节点ID；不同大服沿用Redis部署隔离。iv为排序后的战力边界+有效品质ID集的SHA-256指纹；不同contentVersion仅在指纹一致时共享索引。规则指纹rv额外包括DC-2.8匹配参数，改TTL/名额只使候选失效，不重建索引。
  - 各版本层号从sp重新计算，不能用车身旧bid套新边界。bid保留发车时历史含义以兼容旧索引/节点，sp/ds/rev不迁移。
  - 新键均在GameParam定义前缀并注册RedisKeyEnum：CARAVAN_MATCH_INDEX=caravan:mi:、CARAVAN_MATCH_CANDIDATE=caravan:mc:、CARAVAN_MATCH_REBUILD=caravan:mr:、CARAVAN_MATCH_WITNESS=caravan:mw:。禁止业务硬编码前缀。既有重建锁枚举复用，锁后缀改为md，覆盖大服全部匹配版本，每次持锁使用唯一token。

- **DC-2.2 索引生命周期收口 (BR-4, BR-5, BR-8, AC-18)**：
  - CaravanBucketPoolHelper.addCar/removeCar接收已加载车及配置引用，统一维护旧兼容索引和最多2个新索引版本（当前+待发布/兼容）。Command发车成功后入池，失败删车时撤销索引；Rob掠满、Claim运抵/领取、GET_INFO惰性运抵、DeleteCoordinator取消/删车全部调用同一收口，不再各自只按旧bid直接zRem。
  - 删号清理该玩家候选与witness键；公会车不入个人索引。业务真源已成功保存后，派生索引写失败记录carId/md/iv并由后台恢复，不撤销已完成奖励或重复扣费。
  - 请求不扫描过期列表，以有效score段抽样；抽到全局无效项才删除。后台轮转每tick只清理1个已知层品质键、最多100个到期ID，禁用KEYS和无界ZREMRANGEBYSCORE。

- **DC-2.3 全局失效与个人过滤 (BR-5, EX-10, AC-18)**：
  - 明确查无车、非PERSONAL/RUNNING、now>=endTime、掠满N、车主明确DELETED为全局失效，可从命中索引及最多2版本删除。数据库读取异常不能当查无记录；必要时扩展本功能批量DAO结果类型区分missing/error，不改通用DAO框架。
  - 自己、当前同军团、该攻击方失败冷却仅删除个人候选，不删共享索引。临时DELETING或身份读取失败只暂不可选，不当永久删号。军团不使用car.legionId快照：一次读取LegionHelper.getLegionInfo(attacker)及Legion.members，以ownerId集合过滤；joinLegion/exitLegion维护该成员表。攻击仍沿用车锁内实时军团复核，处理刷新后的进退团竞争。
  - 每次刷新最多加载1个攻击方军团对象，无军团则0；禁止对120候选逐个findPlayerByPlayerID加载整份Player。墓碑按唯一ownerId以每批<=50的pipeline读取，最多30+read_budget个（默认150）；DELETING无论是否过期，在匹配/候选复核/组包中都仅临时过滤：禁止同步或由本请求投递recoverExpiredDeleting、onPlayerDelete、cancelOwnerCars、findPersonalCarsByOwner，禁止逐owner查MySQL。既有PlayerHelper.deletePlayer异常收口的abortDeleteIfMysqlExists及PlayerDeleteEvent删除职责不变；遗留过期墓碑由管理员在受控维护中按单个明确playerId调用CaravanGuardDeleteCoordinator.production().recoverExpiredDeleting(playerId)，本轮不增加自动扫描/恢复队列、不重构旧删号系统。最终<=12个展示车若需要车主基本展示信息，复用请求内已取对象且总完整Player加载<=12；明确不存在则不展示；没有已确证DELETED墓碑时也不得在组包中触发删号恢复或全局清索引，读失败同样不全局清索引。
  - 同请求车/owner信息复用，组包不再次批量加载车。原GET_INFO/领奖的SETTLED槽位自愈、运抵车锁与rev CAS、玩家DAO保存保持。

- **DC-2.4 分阶段品质优先抽样 (BR-5, EX-10, EX-11, AC-16, AC-17)**：
  - 分阶段访问合法层交集：距离<=2、仅新增3~4、仅新增5~6、其余全部。边界不clamp成重复层。每阶段只计数/抽样仍缺的品质；补总量时低品质均算缺口。先补SR/SSR各2与G/N/R各1，再补低品质展示总量，最后仅在已访问层尝试软储备[3,3,3,6,6]和低品质剩余容量。禁止为了软储备进入更远阶段。跨阶段预算保留规则：阶段s取0/1/2/3，未访问阶段数r=3-s，H=max(0,2-validSR)+max(0,2-validSSR)，保留R=r×H个ID给后续阶段；当前任何窗口（包括当前高品质）预留后必须满足remainingBudget>=R。每阶段先给仍缺SR/SSR按各自缺口分配名额，再低品质最低数，再低品质总量；各轮分配名额M=min(当前品质实际缺口, remainingBudget-R)，按下一项距离规则分到非空层。该品质当前轮无可读键则不消耗名额，下一品质继续；同品质过滤后可再轮一次但仍受每键sample_rounds限制。每轮按最新有效数量更新H/R，未花额度随统一预算进入下一阶段；即使近层低品质全部被过滤，仍至少为每个后续阶段的每个缺失高品质展示位保留1次ID读取机会。末阶段R=0；只在展示要求已满足后才用剩余额度尝试已访问层的软储备。
  - 展示满12且品质最低数满足即停外扩；否则按阶段找缺品质，最后阶段/预算耗尽后降级。即使已找到12个低品质，仍可为缺失SR/SSR扩展；新补到的缺失品质可替换已满30池的低品质余量。
  - 初始层权重(-2,-1,0,+1,+2)=(10,20,40,20,10)。同品质按非空层的归一化权重分配整数读取名额：期望值取floor，剩余名额按小数余数加权无放回抽签，同余数随机。车总量只决定层是否可抽，不决定跨层名额。外扩层单层权重为10/(abs(distance)-1)，近层不被远层海量车挤占；只作用建池/补查，展示不重复加权。
  - 各层品质键用ZCOUNT(-inf,now)和ZCOUNT((now,+inf)获取过期前缀与有效数，在有效段随机rank起点读有限窗口，跨尾最多另读一次。并发改变计数允许少取/脏项，过滤后不足可在本阶段再分配一次；每键每次调用最多sample_rounds窗口（硬上限2），单窗口最多sample_window个ID（硬上限12）。
  - 整次建池或补查跨全部阶段共享read_budget（默认120）个从ZSet实际返回的ID，重复同样计入。发pipeline前以每窗口最大返回数预留预算，预留和不超剩余额度，未用额度回收后才发下一批。无车键不发采样；一窗口至少预留1ID，故最多read_budget个窗口、2×read_budget条ZRANGE（默认120/240）。去重后批量CaravanCarDao.getCarModelsByIds，同请求已加载ID不再读DAO。
  - 复核已有候选最多30个ID，明确不占新增ZSet抽样read_budget预算；单请求总唯一车加载<=30+read_budget（默认150）。40层×5品质最多200计数键/400计数命令；层数硬上限64，对应320键/640命令。pipeline每批<=50命令；只计本次读取版本，不能叠加另一个待发布索引。请求全局删除<=(30+read_budget)车×2版本（默认150×2），请求Mongo重建查询恒为0。

- **DC-2.5 临时候选缓存 (BR-5, AC-15)**：
  - caravan:mc:{md}:{pid}保存Redis派生JSON，字段简写：cv(contentVersion)、iv(索引指纹)、rv(规则指纹)、bi(当前层)、lg(当前军团，无军团空串)、ct(创建秒)、et(固定到期秒)、nt(下次允许补查秒)、ids(最多30唯一carId)。Java全称字段用JSONField映射；不挂Player、不新增Mongo表，也不承载攻击授权。
  - 建池ct=now、et=now+600、nt=now+30。每次刷新先校验cv/iv/rv/bi/lg及now<et，再复核车辆；保存TTL始终为et-now。空池同样写et/nt，展示不足且now>=nt才补查一次，开始尝试时先持久化nt=now+30，写失败不发索引读取；查无车/耗尽预算也消耗机会；补查不延长et，只缺软储备不补查。
  - 过期、格式损坏、cv/iv/rv/层/军团变化丢弃后重新构建。相同层内战力变化不重建。正常miss可建池，Redis异常不能伪装miss无限补查。沿用既有GameBaseParam518刷新入口语义；30秒仅限制共享索引补查，缓存内随机展示不受它限制。所有时间用DateUtil，测试复用IndexStore注入。
  - 合并后按展示最低配额、软储备、低品质余量优先保留<=30，不让低品质占满阻止缺失高品质进入。候选TTL/失效不自动清除既有攻击白名单。

- **DC-2.6 最终展示与白名单冷读保护 (BR-5, AC-13, AC-14, AC-15)**：
  - 对有效候选每品质均匀无放回抽取：SR/SSR各min(2,数量)，G/N/R存在时先各1，再由剩余G/N/R补到12，最后shuffle。缺高品质只能低品质补，只有高品质时最多4；单次唯一，不同刷新允许重复。
  - 先形成最终可组包opponents，再将其ID整表替换targetOpponentCarIds并更新opponentsGenerateTime；空展示也清空。必要展示字段缺失可从已加载候选再补一次，不重开索引预算。禁止原“先存sampled再过滤”的顺序。
  - 刷新必须调用继承的两参CaravanPlayerDao.savePlayerModel(pid,model)，由AbsSinglePlayerModelMongoDao两参实现判断lastToDB==0或距上次严格大于120秒，再虚调用本功能三参override；禁止调用三参false或super三参false冒充节流。仅修CaravanPlayerDao三参override，检查savePlayerModel2Redis/savePlayerModel2Mongo布尔结果，不改通用基类、Entry/Mapper和MongoDBUtils通道，不逐刷新强制Mongo。为防Redis丢失后旧Mongo白名单复活，新模式额外要求独立派生witness：caravan:mw:{md}:{pid}，JSON字段 ids(最终展示ID有序列表)、gt(生成秒)、et(本批车最大endTime)。witness只证明当前名单新鲜性，不替代玩家Mongo真源。
  - 三参override的失败可重试策略：isUpdateDB=false仅返回现有savePlayerModel2Redis的真实结果；isUpdateDB=true时先将model.lastToDB置0并写Redis，失败立即返回false且不写Mongo；Redis成功后将内存lastToDB置本次DateUtil秒并通过savePlayerModel2Mongo落原Entry。Mongo返回false/抛错时恢复内存lastToDB=0、返回false，Redis已保存0，下一次两参调用必重试Mongo，不需要失败时再覆盖Redis；不能保留父类提前设置的成功时间。仅在首次Redis业务模型写和Mongo业务模型写均已明确成功后，再把带成功时间的model回写Redis；这最后一次仅刷新lastToDB缓存元数据，失败时记录含pid的告警、将内存lastToDB恢复0，保留此前已写Redis中的可重试0时间，向所有业务调用者返回true。成功提交的业务模型不回滚、不立即再补一次缓存写；后续两参保存可幂等重试落库。不得将这类纯元数据刷新失败传成false而触发既有发车回PREP/次数内存回退或其他业务回滚。首次Redis必要业务写失败、应执行的Mongo必要业务写失败仍返回false，不能套用此成功分支。此额外Redis写仅发生到点落Mongo或既有显式强制保存时，不引入跨存储事务。
  - 顺序：候选缓存写成功→删除旧witness（失败即终止）→修改并保存玩家白名单→写新witness→返回成功；必要业务保存返回false或新witness写失败返回既有服务器错误，绝不成功下发、不得重新写入witness；仅末次lastToDB元数据写告警的DAO返回true允许继续写witness，但仍须witness写成功才能下发刷新成功；已有缓存模型可能含本次未成功展示名单，但无witness不能授权，重刷可恢复。新模式掠夺在既有锁内校验：witness存在、ids/gt与玩家模型完全一致、目标同时在名单中；缺失/不一致沿用不在当前匹配列表拒绝并要求重新刷新，不从Mongo名单重建witness。
  - 非空witness TTL=max(1,maxDisplayedEndTime-now+60)，覆盖全部仍可攻击车辆的在途时间，不绑定600秒候选TTL；空名单witness TTL=600。自然过期后所有该批车均已不可打。下一次刷新删除旧witness后替换，能防同秒刷新和部分缓存丢失复活旧ID；极端基础设施失败可要求重刷，不改变正常“直到下次刷新”的授权语义。
  - 首次切新模式前旧白名单没有witness，需正常刷新后才可攻击；上线阶段明确此边界。锁内车有效性、当前军团、次数、冷却、PVP与奖励不变。

- **DC-2.7 正常降级与依赖故障 (BR-5, EX-10, AC-15)**：
  - 已满足gn=rg=release_epoch且正式READY仍有效时，零车/品质缺失/预算耗尽或部分索引键缺失的后台修复/巡检允许成功返回实际少量列表并提交白名单；首次发布未READY、进度/发布资格丢失或轮次不匹配时统一返回30401，不进入少显示成功分支；无机器人、重复车、高品质越限或修改产出概率。
  - 配置缺失/校验不通过用既有配置错误30009；缓存/索引/车批量读取失败、白名单必要业务写或witness写失败用既有服务器错误5001（DC-2.6已确认业务成功后的lastToDB元数据告警不属于业务写失败），日志按阶段区分；禁止把故障当正常空车清共享索引。当前军团非空但军团对象读取失败，本次刷新失败，不能假装无军团。
  - 同玩家刷新由统一玩家锁串行；候选可先写入但不授予攻击权。白名单/witness失败后允许重新刷新恢复；不新增跨Redis/Mongo事务、奖励补偿状态机。计数与状态并发导致少取可接受，攻击最终由车锁内复核。

- **DC-2.8 配置真源、字段与强校验 (BR-5, AC-13 ~ AC-19)**：
  - 正式源为D:/project/aircraft/data/server-data/data/haiwai/v2026_1_16/caravan_guard.xlsx，保留原4页顺序，末尾追加sheetIndex=4、页签caravan_guard_match，单行id=1。战力源为同目录caravan_guard_power_bucket.xlsx，sheetIndex=0、页签同名，id/power_min/power_max，当前40层；本轮不调整边界和SSR全0的品质生成概率。
  - 新增XLSCaravanGuardMatch、XLSCaravanGuardPowerBucket继承XLSAbstractEntry，在ExcelData的ExcelBeanInfo及XLSDataManager的容器/默认加载/Getter/check完整注册，Getter传player.contentVersion，复用MultipleDataManager。旧XLSEscortPowerBucket保留旧模式含义，不改通用Excel加载主链路，不维护业务配置影子Map。
  - 运行时classPath/data/<resolved-version>；GameXLSDataUtil.XLS_FILE默认default_version。外部策划源不是程序直接读路径：实施时按既有配表发布同步正式文件，本地resource/data/default_version添加同结构matching页与正式名power fixture。原caravan_escort_power_bucket.xlsx实测5层，只保留旧模式/旧测试；新模式缺正式表必须拒绝启用，不回退5层。
  - 列/类型/本次发布默认值（数组使用既有#[]列JSON数组规范，保留id/!CtrlCol/!Keyword控制列）：

    | 列 | 类型/默认 | 用途 |
    |---|---|---|
    | id | int/1 | 唯一行 |
    | enabled | int/0，切换时1 | 新规则启用；0仍可后台准备 |
    | release_epoch | String/空，发布时填运维返回值 | 本次全节点部署后重建轮次；不参与iv/rv |
    | candidate_count | int/30 | 候选上限 |
    | candidate_ttl | int/600 | 固定寿命秒 |
    | display_count | int/12 | 个人展示数 |
    | quality_ids#[] | int[]/[2,3,4,5,6] | G/N/R/SR/SSR |
    | display_min#[] | int[]/[1,1,1,2,2] | 展示最低数 |
    | display_max#[] | int[]/[12,12,12,2,2] | 品质上限 |
    | reserve_count#[] | int[]/[3,3,3,6,6] | 软储备 |
    | distance_weight#[] | int[]/[10,20,40,20,10] | -2..+2层 |
    | expand_radius#[] | int[]/[2,4,6,-1] | -1为剩余全部层 |
    | read_budget | int/120 | 整次索引ID读取 |
    | refill_interval | int/30 | 补查间隔秒 |
    | sample_window | int/12 | 单窗口ID |
    | sample_rounds | int/2 | 每键最多窗口 |

  - checkInitData：拒绝缺值/非整数/溢出；enabled只0/1；release_epoch在enabled=0时允许空，enabled=1必须为prepareRelease返回的32位小写十六进制轮次；quality_ids恰好[2..6]无重复；各配额数组长度5、非负；min<=max<=display_count，reserve>=min，sum(min)<=display_count<=candidate_count，sum(reserve)<=candidate_count；低品质min>=1且max=display_count，高品质min=max=2；candidate_count<=60、display_count<=30、candidate_ttl在[60,3600]、0<refill_interval<=ttl、read_budget在[candidate_count,600]、sample_window在[1,min(12,read_budget)]、sample_rounds在[1,2]。
  - 距离权重5个正数且<=10000、左右对称、中心>=近邻>=远邻；长整型累计防溢出。expand_radius必须[2,4,6,-1]，不接受其他阶段编排。默认值是本次正式配表值，不是程序缺配置回退值。
  - checkDependentData：同resolved版本品质2..6存在（不要求SSR产出>0）；power层数1..64、id从1连续、首min=0、min非负、相邻max=下一min、非终段max>min、仅末段max=0，不能有洞/重叠。新增模式enabled=1时516必须=display_count=12，candidate_count=30、ttl=600与批准需求一致；enabled=0滚更期间允许旧516=15。实施同时将新模式GameBaseParam516默认及正式/fixture配置切12；新算法读display_count，516绝不当30候选数。
  - iv仅含边界及有效品质ID；rv为iv+全部匹配业务参数（排除enabled/release_epoch）按固定字段序列化的SHA-256。cv仍存候选使接收方版本变化失效；XLS引用由XLSDataManager管理，不另复制长驻Map。发布切换须检查完整配置及进度gn=rg=配置release_epoch且st=READY；不能只检查iv。节点加载enabled=1而本轮尚未READY/轮次不匹配时，配置保留待启用，请求返回既有功能维护30401，不回退旧规则或复用预建READY。已启用版本运行中Redis进度丢失不判配置非法，任务按配置release_epoch从头恢复；READY前同样维护失败、READY后自动恢复服务，witness仍按既有规则校验。非法热更不覆盖有效配置。check返回false必须在本功能启用点实际阻断，不能仅打印FATAL。

- **DC-2.9 后台分页恢复与受控发布 (BR-5, AC-16, AC-18, AC-19)**：
  - 新增功能内CaravanMatchIndexRebuildTask，复用ScheduleManager.schedule(Runnable,delaySec)，XLS与DAO就绪后注册。每次只查1页，最多200车，续页至少1秒；md锁及md级共享节流键caravan:mr:{md}中的nx共同保证同一大服全部版本每秒最多1页；获取锁后，查询Mongo之前以核对token的Lua检查now>=nx并原子写nx=now+1（失败查询也占本次名额），再选择一个版本的续页。每页一次Mongo读取，再向最多2版本写入（最多400个ZADD）。
  - CaravanCarDao新增按tt=PERSONAL、ss=RUNNING、et>本轮开始秒bs查询，按(et,_id)升序keyset分页，复合索引{tt:1,ss:1,et:1,_id:1}；续页条件为et>ce或(et=ce且_id>ci)，并保留et>bs。进度ce/ci取原始查询最后一行，即使该行过滤也推进。et为发车冻结值，遍历中新增且落在已过游标前的车由双写补入。投影_id/ow/tt/ss/et/rc/sp/q，逐页按当前now过滤新到期/满次数/已删号及q不在2..6的车。禁止将长期未查询的过期RUNNING文档纳入每300秒重扫；查询maxTimeMS设3000给5秒锁留提交余量，超时不提交游标。禁止沿用findRunningByBucket的旧bid条件；按每版sp边界派生，新旧车一并重建，不改sp/ds。
  - caravan:mr:{md}:{iv}保存st(BUILDING/READY)、gn(当前扫描轮次)、rg(最近完成的发布轮次，自动预建为空)、bs(本轮起始秒)、ce/ci(结束秒/ID联合游标)、hb(批次秒)、fp(iv)，Redis派生、可丢失。锁沿用5000ms，每批唯一token；提交索引批次与游标/READY时用功能内有界Lua同时核对锁token和本批读取的gn，失锁、轮次变动或分页超5秒则丢弃本批结果、不能覆盖新worker游标。只有完整末页提交成功才READY；正式发布扫描在该原子提交中写rg=gn，自动预建不得写发布rg。页失败保留原游标、下tick重试，ZADD幂等；无需自动续租或额外通用协调器。
  - 启动已有进度则续当前gn，不能因单节点重启自动覆盖gn或清空已完成rg。进度丢失时从头分页，即使无人刷新也执行：enabled=0以自动轮次预建，enabled=1使用配置release_epoch恢复，未完整READY前不启用。请求只检查恢复状态/非阻塞保证任务存在，不调用重建DAO、不等READY；进度/发布资格丢失的从头恢复在正式READY前返回30401；仅正式READY资格仍有效的部分索引缺失修复可少显示。正式READY后的每300秒巡检保留已完成的gn/rg/READY，仅复位该轮bs/ce/ci推进校验页，不撤销发布资格；周期巡检不能给未正式完成的发布轮次补写rg。巡检修复单个ZSet丢失与索引写失败，正常空品质不各自扫库。清过期另按DC-2.2每tick1键100ID轮转。
  - 滚更阶段enabled=0继续旧匹配/旧516/旧桶；新代码为已加载待发布索引双写，旧节点不知新索引，故不能直接用滚更期间预建READY切换。全部节点升级后必须执行以下功能内发布操作，从头重建本次唯一轮次，禁止仅等待某次周期巡检：
    1. 保持enabled=0/旧516，运维确认所有逻辑节点已部署新二进制、加载相同iv并执行双写（这是发布人工检查，不自动推断节点拓扑）。
    2. 通过既有WebRoot/air/air_server_manager.jsp增加POST提交caravanMatchIndexPrepare（参数md/iv，仅Arrange，不执行掠夺），复用其服务端IPCheckHelper.isPublicIPIllegal(request)检查及既有运维访问限制，调用新增CaravanMatchIndexRebuildTask.prepareRelease(md,iv)。不要使用仅DEBUG可访问的air_caravan_gm.jsp作为正式发布唯一入口，也不修改该DEBUG限制。prepareRelease仅允许目标配置enabled=0且iv与已加载配置一致，否则拒绝；方法取得同一md锁，Java生成32位UUID去连字符轮次gn，再以核对token的Lua原子写入gn，清空rg，置BUILDING、bs=now、ce/ci为空；保留md级nx，不能绕过每秒配额。返回{md,iv,epoch,bs}，其中epoch=gn。不要删除整个md进度键，也不要靠手工DEL绕过旧worker保护。
    3. 同管理JSP的只读POST提交caravanMatchIndexStatus（同md/iv与服务端IP检查）调用CaravanMatchIndexRebuildTask.getReleaseStatus(md,iv)，返回gn/rg/st/bs/ce/ci/hb。后台按该gn正常分页，运维必须观察gn=rg=本次返回epoch且st=READY；滚更期旧READY、旧bs或仅相同iv均不满足。
    4. 将本次epoch填入正式匹配配置release_epoch，再发布enabled=1及516=12；每个节点运行请求均执行该精确轮次检查。部分节点先收到enabled=1时，只有已匹配本轮READY才走新规则，否则返回30401；仍enabled=0的节点暂走旧模式，全部配置发布完毕后统一进入新模式。已有节点重启保留本轮gn，不得把旧自动预建READY当发布依据。此时旧白名单需刷新生成witness再攻击，协议外形不变。
  - 后续边界调整先把待发布版本交现有XLS版本管理加载，全部节点具备新配置且双写后后台重建READY，再切玩家contentVersion/配表发布。后续新iv切换也必须prepareRelease→查询本轮rg READY→发布release_epoch，不能省略正式轮次。最多2个不同iv；第三版须先结束最旧兼容窗口。只改权重/TTL等rv不变更iv、不重建全库。
  - 撤回只允许切至仍被XLS管理、持续双写且其配置release_epoch与rg READY一致的前一版；旧版停写则先后台恢复。回滚到不认识新规则的旧二进制前，先关闭新模式并恢复旧516/旧桶；不承诺旧新二进制同期开新规则。旧索引停止双写后按已知键和最大在途时长受控清理，不改历史bid。
  - 进度、失败、批量计数日志含md/iv/cur；触发入口为上述既有管理JSP的索引Arrange/Observe动作和内部任务，不新增客户端业务协议或自动拓扑协调系统。重建读后遇到掠满/删号可能短暂重入脏索引，由展示/攻击复核及后续清理兜底，索引不是事务快照。

- **DC-2.10 改动边界与协议核对 (BR-5, AC-13 ~ AC-19)**：
  - 修改BucketPoolHelper/IndexStore、GuardHelper#getOpponents、Command/Rob/Claim/DeleteCoordinator索引生命周期、CarDao分页；XLSDataManager/ExcelData/GameParam/RedisKeyEnum只加功能注册；CaravanPlayerDao仅修本功能保存结果与lastToDB；air_server_manager.jsp仅增受控索引Arrange/Observe入口；新增配置VO、候选DTO、后台任务。旧PVP与奖励链不重构。
  - 原opponents保持list of既有车对象、guild_train保持null、today_rob_count保持scalar；依据proto-rules §3.1/3.3/3.4/7，全部复用GuardHelper既有字段。匹配不新增consume_items/collected_items，不下发配置、内部候选或Map。

---

## 5. 并发互斥、防死锁与战斗离线推演 (BR-6, BR-7)

- **DC-3.1 锁策略、TTL 与单向锁序规范**：
  - 请求进入时，外层 `PlayerProcessImpl#doHttpRequest` 持有 `RedisLockEnum.PLAYER_LOCK`。按玩家通用默认租期（8 秒）处理，无需对 `CARAVAN_ROB_OPPONENT` 做特殊扩大。
  - 掠夺时，在攻击方玩家锁内获取车级分布式锁 `CARAVAN_CAR_LOCK:{carId}`（租期 30 秒，覆盖同步推演与结算）：
    ```java
    try (RedisLock carLock = RedisLockHelper.getRedisLock(RedisLockEnum.CARAVAN_CAR_LOCK, carId, 30000, "rob_challenge", false)) {
        if (!carLock.isLock()) {
            result.put("code", AirParam.CARAVAN_ERROR_TARGET_BUSY);
            result.put("STATE", "fail");
            return result;
        }
        // 车锁内执行 fresh read + 状态校验 + 同步推演 + 车辆 CAS 扣奖 + 攻击方发奖保存
    }
    ```
  - **单向锁序原则**：攻击方流程只改攻击方 Player 与该车实体，**绝对不尝试获取防守方玩家锁**，杜绝锁争用死锁。
  - 战斗结果得出后，攻击方 `todayRobCount + 1` 并保存 `CaravanPlayerModel`；战胜时使用 `_id + rev + RUNNING` CAS 条件更新镖车奖励与被掠次数，胜利发奖直接使用 `ItemHelper.addReward` 与 `PlayerMapper.updateNow` 立即同步落库。
  - 不维护分布式 Quota、业务租约或心跳；战报记为审计三态（`PROCESSING`/`SUCCESS`/`FAILED`），任何失败阶段记录结构化日志。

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

- **DC-4.1 魔法数配置表驱动、加载校验与保底 55% 计算 (BR-6, BR-7)**：
  - **配置体系契约 1 (`game_base_param.xlsx` 全局参数 ID 504~518 与 `CaravanGuardHelper` 算法常量收敛)**：
    为了优化多版本兼容性并消除加列扩充负担，押镖全局参数统一收敛到 `game_base_param.xlsx` 并由 `GameBaseParam` 枚举解析：
    - `CARAVAN_GUARD_PERSON_MAX_NUM(504, 4)`: 个人商队每天运送最大次数
    - `CARAVAN_GUARD_PERSON_REFRESH_COST(505, null)`: 个人商车刷新消耗 (`CostItem` 格式，严格由静态配置驱动，开服强门禁校验，严禁程序硬编码兜底道具)
    - `CARAVAN_GUARD_LEGION_REFRESH_COST(506, null)`: 军团商车刷新消耗 (`CostItem` 格式，严格由静态配置驱动，开服强门禁校验，严禁程序硬编码兜底道具)
    - `CARAVAN_GUARD_LEGION_UNLOCK_ACTIVITY(507, 3000)`: 解锁军团商车需求活跃度
    - `CARAVAN_GUARD_LEGION_PREPARE_TIME(508, 14400)`: 军团商车准备时长（秒）
    - `CARAVAN_GUARD_LEGION_TRANSPORT_TIME(509, 14400)`: 军团商车运送时长（秒）
    - `CARAVAN_GUARD_LEGION_PAY_MAX_NUM(510, 2)`: 付费军团商车每日最大数量
    - `CARAVAN_GUARD_ROB_MAX_TIME(511, 4)`: 每日掠夺最大次数
    - `CARAVAN_GUARD_PERSON_ROBBED_MAX_NUM(512, 2)`: 个人商车最大被抢夺次数
    - `CARAVAN_GUARD_LEGION_ROBBED_MAX_NUM(513, 2)`: 军团商车最大被抢夺次数
    - `CARAVAN_GUARD_PERSON_ROB_COOLDOWN_TIME(514, 300)`: 抢夺个人商车失败冷却时长（秒，配置 0 表示无冷却，严禁程序篡改覆盖）
    - `CARAVAN_GUARD_LEGION_ROB_COOLDOWN_TIME(515, 300)`: 抢夺军团商车冷却时长（秒，配置 0 表示无冷却，严禁程序篡改覆盖）
    - `CARAVAN_GUARD_REFRESH_PERSON_NUM(516, 12)`: 新模式个人展示数，与DC-2.8一致；滚更未启用期间保留旧值15
    - `CARAVAN_GUARD_REFRESH_LEGION_NUM(517, 1)`: 刷新出军团商车数量
    - `CARAVAN_GUARD_REFRESH_COOLDOWN_TIME(518, 3)`: 刷新冷却时长（秒）

    非匹配业务常量保留在 `CaravanGuardHelper`；原MATCH_*仅供切换前旧模式，新模式由DC-2.8配置驱动：
    - `ROB_LOSS_RATIO_BASE = 1500`: 基础被抢比例（15%）
    - `ESCORT_RESERVE_RATIO = 5500`: 护送保底保留比例（55%）
    - 新模式匹配参数见DC-2.8；后台页大小200、过期清理100为DC-2.9功能内上限，请求不重建。
    - `ROB_BATTLE_TIMEOUT_SECONDS = 60`: 战斗超时秒
    - `REFRESH_GUARANTEE_COUNT = 10`: 刷新保底次数
    - `DEFAULT_ESCORT_DURATION = 1800`: 默认运送时长秒（优先按品质表读取）

  - **配置表结构契约 (`caravan_guard.xlsx` 原四个业务页签（末尾新增匹配页见DC-2.8），由 `XLSDataManager` 统一加载)**：
    1. `caravan_guard_quality_rate` (`XLSCaravanGuardQualityRate`)：
       - `id` (int, 刷新次数行号 1~6)
       - `weight` (int[], 包含 6 个非负权重的数组，对应品质 1~6；第 6 次及以上恒取 id=6 的 `[0,0,0,0,100,0]` 保底品质 5)
    2. `caravan_guard_quality` (`XLSCaravanGuardQuality`)：
       - `id` (int, 品质等级 1~6，实际生效使用 2~6 档：2=G, 3=N, 4=R, 5=SR, 6=SSR，品质 1 未启用权重为 0)
       - `beizhu` (String, 品质备注/名称：1='未启用(权重为0)', 2='G', 3='N', 4='R', 5='SR', 6='SSR')
       - `randomNum` (int, **随机奖励格子个数**：品质 2 为 5, 品质 3 为 6, 品质 4 为 7, 品质 5 为 8, 品质 6 为 9)
       - `storeId1` (int, 关联随机库 ID，对应 `caravan_guard_store` 的 id，用于抽取 randomNum 个随机格)
       - `storeId2` (int, 关联固定库 ID，对应 `caravan_guard_store` 的 id，用于展开固定奖励格)
       - `transport_time` (int, **品质专属运送时长秒**：如 600s, 900s, 1200s, 1500s, 1800s，品质越高时间越长)
    3. `caravan_guard_store` (`XLSCaravanGuardStore`)：
       - `id` (int, 库 ID)
       - `content` (List<StoreSubEntry>, 关联的子库 ID 列表及权重)
    4. `caravan_guard_store_son` (`XLSCaravanGuardStoreSon`)：
       - `id` (int, 子库 ID)
       - `content` (List<RewardSonEntry>, 子库条目明细：包含物品 type, uid, count, quality, 权重 weight, 以及可被掠夺上限 `numRob`)

  - **配置启动加载与合法性校验契约 (B3 启动硬门禁与 Fast-Fail 边界防护)**：
    `XLSDataManager.checkCaravanConfig()` 启动加载配置时执行硬门禁校验：
    1. 必须完整加载包含 `caravan_guard_quality_rate` (1~6 行，6 元素权重)、`caravan_guard_quality` (1~6 档)、`caravan_guard_store` 与 `caravan_guard_store_son`，且每个条目显式包含正整数 id；
    2. `game_base_param` 核心参数强门禁：
       - 参数 505 (`CARAVAN_GUARD_PERSON_REFRESH_COST`) 必须配置且能解析出有效消耗道具，严禁缺失或空列表；
       - 参数 504 (发车上限)、511 (掠夺上限)、512 (被抢上限)、516 (个人展示数，新模式12) 必须配置且 > 0；
       - 参数 520、521 (掠夺概率) 必须合法且 >= 0f；
       - 参数 522 (`CARAVAN_GUARD_ROB_QUALITY_WEIGHT`) 必须配置且包含 6 个非负权重且总和 > 0；
    3. 若任一校验失败，记录 FATAL 启动日志并直接拦截阻止开服（返回 false），杜绝程序运行期出现假数据或暗中兜底。

  - **严格对齐 01 需求契约的保底 55% 计算**：
    - 单次理论扣除：`deductCount = (int) Math.floor(originalCount * (rob_loss_ratio_base / 10000.0));`（默认按 15% 扣除）；
    - 保底保留底线：`minReserveCount = (int) Math.ceil(originalCount * (escort_reserve_ratio / 10000.0));`（默认精准保底 55% 物资不可扣除）；
    - 实际扣减量：`actualDeduct = Math.max(0, Math.min(deductCount, remainCount - minReserveCount));`。

- **DC-4.2 掠夺业务链路与严格校验 (BR-6, BR-7, AC-3, AC-4)**：
  1. 掠夺请求只接收业务参数 `car_id`。每次通过前置校验的请求由服务端生成新的 `operationId` 用于日志追踪与战报主键。
  2. 开战前在攻击方玩家锁内预检背包容量，满包返回 9001，不开始战斗。
  3. 次数真源为 `CaravanPlayerModel.todayRobCount`：在攻击方玩家锁内校验 `< daily_max_rob_count`，不使用分布式 Quota。
  4. 掠夺全程持有车级分布式锁 `CARAVAN_CAR_LOCK:{carId}`（锁时长 30 秒）。车锁内 fresh read 镖车并做完整复验：白名单、`targetType==PERSONAL`、RUNNING、未到期、未满成功次数、非本人、双方当前军团不同、双方无删号墓碑。校验失败直接释放锁返回，不扣掠夺次数。
  5. 记录 `ROB_START` 审计日志（`sst=PROCESSING`）。
  6. 同步 PVP 推演：调用 `CaravanPvpAdapter.fightFromSnapshot`。
     - **PVP 推演失败拦截**：底层推演结果为 null 或 `STATE=fail` 时，记日志 `sst=FAILED`、`stage=ERROR`、`errorCode=5001`，返回 5001/fail。**严禁自增今日掠夺次数**，严禁扣车！
  7. 计次：`attackerModel.todayRobCount + 1`，严格校验 `playerDao.save` 结果，若保存失败记录 FAILED 日志并返回 5001。
  8. 战胜时：以 `_id + rev + RUNNING` CAS 条件更新镖车（`remainRewards` 扣减、`robbedCount + 1`）。
     - CAS 失败时返回 20922（TARGET_BUSY），记 FAILED 日志；
     - CAS 成功后通过 `runtime.deliverReward(attacker, log)` 发放战利品并保存 Player。发奖失败严格校验，写 FAILED 日志并返回 5001；
     - 满 N 次调用 `zRem` 出池。更新战报为 `SUCCESS`（`stage=ROB_REWARD_SAVED`），释放车锁，返回成功结果与 `collected_items`。
  9. 战败时：记录战报为 `SUCCESS`（`stage=ROB_COMPLETE`, `isWin=false`），释放车锁，返回战斗失败结果。

- **DC-4.3 掠夺奖励协议边界 (proto-rules §3.5/§5)**：
  - `collected_items` 只允许出现在本次成功的 `CARAVAN_ROB_OPPONENT` 响应或车主主动领取响应中；查询、匹配、刷新、发车和战报协议不得携带历史奖励差量。
  - 不实现历史掠夺奖励聚合、跨协议补发或登录补发。

- **DC-4.4 领奖业务链路与防重复发奖流转 (BR-8, AC-6)**：
  1. 领奖在车主玩家锁 + 车锁（30 秒）下执行：校验 `targetType==PERSONAL`、`ownerId`、槽位 `carId/slotId` 绑定及背包容量。
  2. 检查镖车状态必须为 `FINISHED` 或 `CLAIMING`。
  3. **防重发奖核心状态机**：
     - **首次领奖（车状态为 `FINISHED`）**：
       a. 原子 CAS 推进车状态 `FINISHED -> CLAIMING`，加锁领奖权；CAS 失败返回 20927；
       b. 推进成功后，调用 `runtime.addClaimRewards(player, remain)` 发放奖励并立即调用 `runtime.savePlayer(player)` 保存 Player。保存失败记录日志并返回 5001。
     - **重试领奖（车状态已为 `CLAIMING`）**：
       若前次请求在发放奖励/保存 Player 后发生网络中断或 CAS 异常，本次重试检测到车已处于 `CLAIMING`，**严格跳过奖励发放逻辑（绝对不重复调用 addClaimRewards / savePlayer）**，仅继续向终态推进，彻底杜绝双发双领！
  4. 原子 CAS 推进车状态 `CLAIMING -> SETTLED`，并写入 30 天 TTL (`ea`)。CAS 失败返回 20927。
  5. **槽位释放与状态跃迁 (BR-2, AC-6)**：
     将玩家模型中对应槽位复位为 `STATUS_EMPTY = 1`（解绑 carId，`status = STATUS_EMPTY`）；解除车辆占用后，保存玩家模型；领奖回包仅平铺下发获得的物品，不冗余下发 slot 对象；下次玩家对该空闲槽位发起 `CARAVAN_PREPARE_CAR` 时，再通过 `CaravanQualityRewardGenerator.rollQuality(1)` 随机 roll 初始品质（2~6 档）并装配 8~12 个奖励格子。
  6. 释放车锁，返回领奖成功回包与 `collected_items`。

- **DC-4.5 通用奖励与品质生成器 (`CaravanQualityRewardGenerator`，个人与公会车 100% 共用)**：
  - **职责**：将品质抽取、保底拦截、奖励格子抽取组装以及总奖励汇总抽离为公共领域服务。
  - **方法契约**：
    1. `int rollQuality(int refreshCount)`：
       - 读取 `caravan_guard_quality_rate` 表对应行（`rateId = Math.min(refreshCount, 6)`）的权重数组；
       - 权重数组包含 6 个非负元素对应品质 1~6（品质 1 权重恒为 0，实际产出品质 2~6：2=G, 3=N, 4=R, 5=SR, 6=SSR）；
       - 自由波动算法（可升可降，绝不限制只升不降）；
       - 保底机制：第 6 次及以上刷新读取 id=6（权重 `[0,0,0,0,100,0]`），保底必定返回品质 5（SR）；
       - 配置异常时记录 ERROR 日志并 Fast-Fail 返回 -1。
    2. `List<CaravanRewardSlot> generateRewardSlots(int quality)`：
       - 根据 `quality` (2~6) 读取品质表 `caravan_guard_quality` 取得 `randomNum` (5~9) 与两层奖励库 ID（`storeId1` 随机库, `storeId2` 固定库）；
       - **Fast-Fail 边界防卫**：若遇到配置缺失或异常，记录 ERROR/FATAL 告警日志并直接返回空列表；由调用方（prepareCar / refreshQuality）拦截并返回 `ERROR_CODE_30009_配置表不存在`，严禁在内存与 Mongo 中伪造生成虚假货物数据；
       - 随机格子在前（1~randomNum，从 storeId1 加权随机抽取）、固定格子在后（从 storeId2 关联子库展开全部固定条目），装配为完整的 8~12 个奖励格子列表。
    3. `List<RewardItem> flattenRewards(List<CaravanRewardSlot> slots)`：
       - 将所有奖励格子的 items 进行同道具（type+uid）合并汇总，生成供车体结算与掠夺扣除的 `originalRewards`。
  - **架构共用保证**：个人商车与公会列车统一调用此生成器，彻底避免两套逻辑重复维护。

---

## 7. 懒重置与删号生命周期防卫 (BR-1, BR-8)

- **DC-5.1 跨天懒重置**：
  - 在所有入口（查询主界面、发车、刷品质、解锁槽位、匹配、掠夺、领奖、战报、回放）处，先执行：
    ```java
    int today = DateUtil.getIntDay();
    boolean needSave = false;
    // 1. 跨天懒重置发车与掠夺次数
    if (playerModel.getLastDailyResetDate() < today) {
        playerModel.setTodayEscortCount(0);
        playerModel.setTodayRobCount(0); // 今日掠夺次数唯一真源计数
        playerModel.setLastDailyResetDate(today);
        needSave = true;
    }
    if (needSave) {
        caravanPlayerDao.save(playerModel.getPlayerId(), playerModel);
    }
    ```
  - 不依赖系统定时任务是否准点触发，实现写入口防卫性跨天懒重置。

- **DC-5.2 删号前置屏障与后置收口 (`PlayerHelper.deletePlayer` / `PlayerDeleteEvent`)**：
  - `PlayerHelper.deletePlayer` 在 `findPlayer` 成功后、执行核心删除前，调用 `CaravanGuardDeleteCoordinator.production().beforePlayerDelete(player)` 向 Redis 写入 `DELETING` 状态墓碑（TTL 30 天）。领奖与掠夺入口通过 `evaluateRewardGate` 检测到该墓碑立即阻断（返回 20927/fail），防止删号中途向账号发奖。
  - **墓碑文档定义（Redis `caravan:deleted-player:{playerId}`）**：
    | Java 名 | JSON 键 | 类型 |
    |---|---|---|
    | `playerId` | `pid` | String |
    | `deleteOperationId` | `doid` | String |
    | `state` | `dst` | String；仅 `DELETING`/`DELETED` |
    | `updatedAt` | `uat` | int，秒时间戳 |
  - 核心流程完成删除后，调用 `CaravanGuardDeleteCoordinator.production().onPlayerDelete(playerId)`：
    - 将墓碑状态更新为 `DELETED`；
    - 将名下 `RUNNING/FINISHED/CLAIMING` 个人车置为 `CANCELLED`，从分桶 ZSet 移除并清理缓存；
    - 删除 Mongo `caravan_player` 文档与玩家 Redis 缓存。
  - 若核心删号过程异常中止且 MySQL Player 仍存在，通过 `abortDeleteIfMysqlExists(playerId)` 撤销 `DELETING` 墓碑，保留玩法数据。
  - 原有 `PlayerDeleteEvent` 发布后，`CaravanGuardDeleteListener` 调用 `onPlayerDeleteEvent` 执行幂等兜底清理。

---

## 8. 公会列车模型前瞻与占用位约束 (BR-G1 ~ BR-G4)

- **DC-6.1 全局占用锁与唯一约束 (`BR-G1`)**：
  - 二期公会发车时，通过分布式锁 `RedisLockEnum.CARAVAN_GUILD_OCCUPY`（SubKey 为 `guildId`）做并发排队拦截。
  - Mongo 约束通过独立 `caravan_guild_occupancy` 实现：文档 `_id=guildId` 天然唯一，记录 `carId/status/revision`。CAS 创建占用成功后才能创建公会车；失败必须删除占用或由恢复任务补建车。释放仅允许匹配相同 carId 的终态流程执行。未领完历史车不释放。
- **DC-6.2 字段自包含与无损扩展**：
  - 本期建好四车厢 `cargoCells` 独立货格、整列唯一 `wholeTrainTempSnapshot`、`guildHeadRewards/captainClaimed`、乘客队列/登车名单/成员领取表及 `defenseSnapshot`。二期护卫队只替换快照来源，不改个人扣奖与个人分桶。
  - 刷新列表协议预留 `guild_train` 字段，本期恒返回 `null`。

---

## 9. 准备镖车与品质刷新 (BR-2.1, BR-3)

- **DC-7.0 准备镖车业务链路 (CARAVAN_PREPARE_CAR)**：
  - 入参仅为 `slot_id`，不使用客户端请求 ID 或序号。
  - **前置严格校验（在玩家锁内）**：
    1. 校验功能开启：调用 `FunctionHelper.isFunctionOpen(player, FunctionIndex.CARAVAN_GUARD)`，未开启返回 `ERROR_CODE_30001_功能未开启`；
    2. 校验目标槽位合法性：目标 `slotId` 必须存在且已解锁（非 `STATUS_LOCKED`），否则返回 `ERROR_CODE_2006_参数错误`；
    3. 校验槽位是否空闲：目标槽位当前必须处于 `STATUS_EMPTY = 1`（空闲无车，`carId == null`），若已占用则返回 `CARAVAN_ERROR_SLOT_NOT_IDLE` (20920)；
  - **生成镖车实体 (`CaravanCarModel`)**：
    - 生成雪花 ID `carId`；
    - 初始化 `CaravanCarModel`：`targetType = TARGET_PERSONAL (1)`、`status = STATUS_PREP (0)`、`ownerId = playerId`、`ownerName = player.getName()`、`slotId = slotId`；
    - 调用 `CaravanQualityRewardGenerator.rollQuality(1)` 随机 roll 初始品质（配置 1~6 档，实际生效使用 2~6 档：2=G, 3=N, 4=R, 5=SR, 6=SSR，1 档未启用），`guaranteeCount = 1`；
    - 调用 `CaravanQualityRewardGenerator.generateRewardSlots(quality)` 抽取对应品质的 8~12 个 `rewardSlots`；
    - 赋值 `carId`，调用 `CaravanCarDao.insertCar` 写入 Mongo 并建立 Redis 缓存；
  - **槽位绑定与持久化**：
    - 目标槽位状态跃迁为 `STATUS_OCCUPIED = 2`，记录 `slot.setCarId(carId)`；
    - 调用 `CaravanPlayerDao.save(playerId, playerModel)` 保存玩家模型：若保存失败，**必须立即调用 `carDao.deleteCar(carId)` 回滚删除已插入的车辆**，记录错误日志并返回 5001/fail；
  - **协议回包同步**：下发 `result=1`、`slot_id`、`car_id`、`quality`、`original_rewards`（不冗余下发 `code: 0`、`operation_id` 或 `guarantee_count`）。

- **DC-7.1 刷新品质入参与前置校验**：
  - 入参仅为 `slot_id`，不使用客户端请求 ID 或序号。
  - 校验：功能开启；槽位存在且 `status == STATUS_OCCUPIED`；槽位绑定的车辆存在且 `car.status == STATUS_PREP`；消耗材料充足（调用 `ItemHelper.isEnough`）。抽中高品质 5 (SR) 或 6 (SSR) 时不设封顶拦截，玩家仍可继续消耗材料刷新洗格子。
- **DC-7.2 扣耗与权重刷新**：
  - 消耗统一读取 `GameBaseParam.CARAVAN_GUARD_PERSON_REFRESH_COST`，概率与保底读取 `caravan_guard_quality_rate`（刷新次数 >= 6 时保底品质 5 SR）；品质与格子参数读取 `XLSCaravanGuardQuality`。
  - 在玩家锁内执行刷新流转：
    - 调用 `ItemHelper.cost` 扣除材料并同步保存 Player；
    - 扣费成功后，累计刷新次数递增（`car.guaranteeCount++`）；
    - 调用 `CaravanQualityRewardGenerator.rollQuality(car.guaranteeCount)` 抽取新品质（自由波动，第 6 次及以上保底品质 5 SR）；
    - 无论抽取品质是否改变，更新 `car.quality = newQuality`，并强制重新调用 `CaravanQualityRewardGenerator.generateRewardSlots(newQuality)` 重新生成一套全新的 8~12 个 `rewardSlots`；
    - 车辆落盘：调用 `CaravanCarDao.compareAndSet` 进行 Mongo CAS 更新并驱逐 Redis 缓存，保证扣道具与车辆数据强一致。更新失败回滚道具并返回 5001。
- **DC-7.3 协议回包同步**：
  - 下发 `result=1`、`slot_id`、`new_quality = car.quality`、`guarantee_count = car.guaranteeCount`、`original_rewards = car.originalRewards`，以及扣除明细 `consume_items`（不冗余下发 `car_id`、`reward_slots`、`operation_id`）。

---

## 10. 槽位解锁与资源消耗 (BR-2)

- **DC-8.1 槽位解锁判定**：
  - 入参仅为 `slot_id`，不使用客户端请求 ID 或序号。
  - 校验：功能开启；目标槽位未解锁（`STATUS_LOCKED`）；前置槽位已解锁；满足配置表 `XLSEscortSlot` 解锁条件（等级/VIP门槛，消耗材料充足）。
- **DC-8.2 扣除与状态跃迁**：
  - 玩家锁内直接执行：
    - 调用 `ItemHelper.cost` 扣除解锁消耗并同步保存 Player；
    - 内存模型增量添加新槽位（状态 `STATUS_EMPTY = 1`，`carId = null`），递增 `unlockedSlots`；
    - 调用 `CaravanPlayerDao.save` 保存玩家模型；
  - 协议回包同步：下发 `unlocked_slots`、`slot` 详细对象（`slot_id`, `status=1`, `car_id=null`），以及 `consume_items`。

- **DC-8.3 发车业务链路与回滚机制 (BR-1, BR-2, BR-4, BR-4.2, AC-1)**：
  - `CARAVAN_START_ESCORT` 接收 `slot_id` 与 `team_id`。客户端发车必须显式指定出战防守编队（基础编队 1~3），未传、<=0 或非法编队时服务端严禁兜底，必须直接拦截并返回 `ERROR_CODE_2006_参数错误`。
  - **前置严格校验（在玩家锁内）**：
    1. 校验功能开启：调用 `FunctionHelper.isFunctionOpen(player, FunctionIndex.CARAVAN_GUARD)`，未开启返回 `ERROR_CODE_30001_功能未开启`；
    2. 校验今日发车次数：`playerModel.getTodayEscortCount() < GameBaseParam.CARAVAN_GUARD_PERSON_MAX_NUM` (4)，超限返回 `ERROR_CODE_4001_当日次数超限`；
    3. 校验出战编队合法性：`team_id` 必须显式指定且属于合法基础编队（1~3，通过 `DevelopFormationConst.FormationTeamType.isBaseTeam(teamId)` 校验），缺失、<=0 或非法直接返回 `ERROR_CODE_2006_参数错误`，严禁服务端默认回退；
    4. 校验多车编队互斥占用：遍历当前玩家其他占用槽位（`OCCUPIED`）中的车辆，若存在其他车辆状态为运镖中（`STATUS_RUNNING`）或到达待领（`STATUS_FINISHED`），且其出战编队等于当前选中的 `team_id`，拦截发车并返回错误码 `CARAVAN_ERROR_TEAM_OCCUPIED` (20928)；
    5. 校验同时在途车辆数：统计当前所有槽位绑定的车辆处于 `STATUS_RUNNING` 状态的数量，若已达到 2 辆（个人商队最多同时运送 2 辆），发车拦截并返回 `CARAVAN_ERROR_SLOT_NOT_IDLE` (20920)；
    6. 校验目标槽位合法性：目标 `slotId` 必须存在且状态为 `STATUS_OCCUPIED`，绑定的车存在且状态为 `STATUS_PREP`，否则返回 `CARAVAN_ERROR_SLOT_NOT_IDLE` (20920)。
  - **运送时长与属性冻结**：
    - 读取当前车已刷好的品质 `quality = car.getQuality()`；
    - 运送时长读取品质表 `XLSCaravanGuardQuality.transport_time`（绿 600s, 蓝 900s, 紫 1200s, 橙 1500s, 红 1800s），计算 `startTime = now`，`endTime = now + duration`；
    - 奖励固化：从 `car.getRewardSlots()` 获取发车固化的全部奖励格子，并调用 `CaravanQualityRewardGenerator.flattenRewards` 汇总生成 `originalRewards` 与 `remainRewards`；
    - 冻结选定出战编队的防守镜像：调用 `CaravanDefenseSnapshotFactory.createSnapshot(player, teamId)` 冻结选定编队的战力、战机、装备、无人机、主战哨卫与主战机魂为 `CaravanDefenseSnapshot`；
    - 冻结车主所选编队战力到sp，并计算兼容旧索引的bucketId；新品质索引按DC-2.1派生，护卫不改变匹配战力；
  - **车辆状态跃迁与 CAS 更新**：
    - 调用 `CaravanCarDao.compareAndSet` 更新车辆：`status = STATUS_RUNNING`、`teamId = teamId`、`startTime = startTime`、`endTime = endTime`、`bucketId = bucketId`、`snapshotPower = power`、`defenseSnapshot = snapshot`、`originalRewards = originalRewards`、`remainRewards = remainRewards`；CAS 失败返回 5001；
  - **玩家计数跃迁**：
    - 今日发车次数自增：`playerModel.setTodayEscortCount(playerModel.getTodayEscortCount() + 1)`；
    - 调用 `CaravanPlayerDao.save(playerId, playerModel)` 保存玩家模型；
    - 最后通过DC-2.2索引收口按冻结战力与品质投放（score=endTime）；真源保存后派生索引失败记录并后台恢复。
    - **【精简协议】**：成功回包采用精简字段集（`result=1`, `today_escort_count`, `slot_id`, `team_id`, `status=STATUS_RUNNING(1)`, `start_time`, `end_time`），不冗余返回 `code: 0` 与 `car_id`，不返回多余的 `slot` 对象。

- **DC-8.4 领奖与槽位重置机制 (BR-8, AC-6)**：
  - `CARAVAN_CLAIM_REWARD` 只接收 `slot_id`。
  - **前置严格校验**：目标槽位存在且为 `STATUS_OCCUPIED`，绑定的车辆存在且处于 `STATUS_FINISHED`（或 `now >= endTime` 的 `STATUS_RUNNING`）。
  - **奖励发放**：将该车当前剩余奖励 `remainRewards` 发放给玩家背包（底层调用 `ItemHelper.addReward` 传入 `AirCommonRewardsMessage`，确保战机、装备、晶石、舰炮、无人机等全类型资源安全入库）；
  - **终态与 TTL**：调用 `CaravanCarDao.compareAndSet` 将车辆状态更新为 `STATUS_SETTLED (4)`，写入 30 天 TTL `expireAt`；
  - **槽位彻底释放**：解除车辆绑定（`slot.setCarId(null)`），**槽位状态重置为 `STATUS_EMPTY = 1`（空闲无车）**；调用 `CaravanPlayerDao.save(playerId, playerModel)` 保存玩家模型；
  - **【最终精简协议 - 方案 A 顶层平铺】**：协议回包仅下发 `result=1`、`slot_id` 以及 `AirCommonRewardsMessage` 的非空奖励字段（平铺 `collected_items`、`collected_equip_comps`、`collected_fighters` 等），**不再下发 `slot` 对象**！客户端根据 `slot_id` 自行清空本地对应槽位。

---

## 11. 协议字段设计核对表 (Protocol Design & Check)

依据 `.ai-workspace/context/proto-rules.md` 规约逐条核对本功能全部对外协议字段：

| 协议命令字 | 字段名 (snake_case) | 对外形态 | proto-rules 依据 | 是否复用标准关键字 / 说明 |
|---|---|---|---|---|
| `CARAVAN_GET_INFO` | `slots` | Array<Object> | §3.3 集合命名 | 【最终精简协议】：槽位无车时不下发；仅下发当前停靠有车的槽位列表，每项仅含展开对象：`slot_id` (int), `car_info` (Object: 展开含 `car_id` [String], `team_id` [int 出战编队 1~3], `status` [0=准备期, 1=运输中, 2=结束待领奖], `quality` [品质等级，实际使用 2~6: 2=G, 3=N, 4=R, 5=SR, 6=SSR], `start_time`, `end_time`, `robbed_count`, `original_rewards` [Array<Object> 初始总货物], `remain_rewards` [Array<Object> 剩余货物])；无外层 `status`/`car_id`，`car_info` 内不包含 `guarantee_count` |
| `CARAVAN_GET_INFO` | `today_escort_count` | Integer | §3.4 标量字段 | 今日已发车次数（上限为 4） |
| `CARAVAN_GET_INFO` | `today_rob_count` | Integer | §3.4 标量字段 | 今日已掠夺次数 |
| `CARAVAN_GET_INFO` | `unlocked_slots` | Integer | §3.4 标量字段 | 【功能保留暂不下发】：当前默认 2 槽免解锁，服务端代码注释保留该字段，暂不向客户端下发 |
| `CARAVAN_UNLOCK_SLOT` | `unlocked_slots` | Integer | §3.4 标量字段 | 解锁后槽位总数（保留扩展备用） |
| `CARAVAN_UNLOCK_SLOT` | `slot` | Object | §3.4 对象命名 | 解锁后的槽位对象（`slot_id`, `status=1`, `car_id=null`, `car_info=null`） |
| `CARAVAN_UNLOCK_SLOT` | `consume_items` | Object | §3.5 既有关键字 | 复用 `PlayerHelper.getAirItem` 标准结构 `{item_pieces:[], items:[]}` |
| `CARAVAN_UNLOCK_SLOT` | `operation_id` | String | §3.4 | 服务端幂等操作标识，成功与重放一致 |
| `CARAVAN_PREPARE_CAR` | `slot_id` | Integer | §3.4 标量字段 | 目标槽位 ID (1~2) |
| `CARAVAN_PREPARE_CAR` | `car_id` | String | §3.4 标量字段 | 准备生成的镖车雪花 ID (String) |
| `CARAVAN_PREPARE_CAR` | `quality` | Integer | §3.4 标量字段 | 随机初始品质（实际使用 2~6 档：2=G, 3=N, 4=R, 5=SR, 6=SSR） |
| `CARAVAN_PREPARE_CAR` | `original_rewards` | Array<Object> | §3.3 集合命名 | 初始总货物列表（每项含 `type`, `uid`, `num`） |
| `CARAVAN_PREPARE_CAR` | 协议说明 | - | 协议精简 | 【最终精简协议】：成功回包仅含 `result=1` 与上述字段，不冗余下发 `code: 0`、`operation_id`、`guarantee_count` |
| `CARAVAN_REFRESH_QUALITY` | `slot_id` | Integer | §3.4 标量字段 | 目标槽位 ID (1~2) |
| `CARAVAN_REFRESH_QUALITY` | `new_quality` | Integer | §3.4 标量字段 | 刷新后的当前品质（实际使用 2~6 档：2=G, 3=N, 4=R, 5=SR, 6=SSR） |
| `CARAVAN_REFRESH_QUALITY` | `guarantee_count` | Integer | §3.4 标量字段 | 累计刷新次数（第 6 次及以上保底 5 档 SR） |
| `CARAVAN_REFRESH_QUALITY` | `original_rewards` | Array<Object> | §3.3 集合命名 | 刷新后的初始总货物列表（每项含 `type`, `uid`, `num`） |
| `CARAVAN_REFRESH_QUALITY` | `consume_items` | Object | §3.5 既有关键字 | 刷品质扣除消耗道具（标准 `getAirItem` 结构） |
| `CARAVAN_REFRESH_QUALITY` | 协议说明 | - | 协议精简 | 【最终精简协议】：成功回包仅含 `result=1` 与上述字段，不冗余下发 `car_id`、`reward_slots`、`operation_id` |
| `CARAVAN_START_ESCORT` | `today_escort_count` | Integer | §3.4 标量字段 | 今日已发车次数 |
| `CARAVAN_START_ESCORT` | `slot_id` | Integer | §3.4 标量字段 | 目标槽位 ID (1~2) |
| `CARAVAN_START_ESCORT` | `team_id` | Integer | §3.4 标量字段 | 出战基础编队 ID（请求必传 1~3，非法或未传直接返回 2006；回包同步下发） |
| `CARAVAN_START_ESCORT` | `status` | Integer | §3.4 标量字段 | 镖车最新状态（1=运输中） |
| `CARAVAN_START_ESCORT` | `start_time` | Integer | §3.4 标量字段 | 发车开始时间戳（秒） |
| `CARAVAN_START_ESCORT` | `end_time` | Integer | §3.4 标量字段 | 预计到达时间戳（秒） |
| `CARAVAN_START_ESCORT` | 协议说明 | - | 协议精简 | 【最终精简协议】：成功回包仅含 `result=1` 与上述关键字段，不冗余下发 `code: 0`、`car_id` 或 `slot` 对象 |
| `CARAVAN_GET_OPPONENTS` | `today_rob_count` | Integer | §3.4 标量字段 | 今日已掠夺次数 |
| `CARAVAN_GET_OPPONENTS` | `opponents` | Array<Object> | §3.3 集合命名 | 个人镖车简略列表，每项展开为对象：`car_id` (String), `player_id` (String), `owner_name` (String), `quality` (Integer, 实际使用 2~6 档), `end_time` (Integer, 预计到达时间戳秒) |
| `CARAVAN_GET_OPPONENTS` | `guild_train` | Object / null | §3.4 对象命名 | 公会列车占位对象（本期恒为 null） |
| `CARAVAN_GET_TARGET_DETAIL` | `car_id` | String | §3.4 标量字段 | 目标镖车ID |
| `CARAVAN_GET_TARGET_DETAIL` | `player_id` | String | §3.4 标量字段 | 车主 playerID |
| `CARAVAN_GET_TARGET_DETAIL` | `owner_name` | String | §3.4 标量字段 | 车主名字 |
| `CARAVAN_GET_TARGET_DETAIL` | `end_time` | Integer | §3.4 标量字段 | 预计到达时间戳（秒） |
| `CARAVAN_GET_TARGET_DETAIL` | `legion_name` | String | §3.4 标量字段 | 车主所在公会/军团名（未加入为空串 `""`） |
| `CARAVAN_GET_TARGET_DETAIL` | `avatar` | Integer | §3.4 标量字段 | 车主头像 ID（无则 -1） |
| `CARAVAN_GET_TARGET_DETAIL` | `frame` | Integer | §3.4 标量字段 | 车主头像框 ID（无则 -1） |
| `CARAVAN_GET_TARGET_DETAIL` | `level` | Integer | §3.4 标量字段 | 车主等级 |
| `CARAVAN_GET_TARGET_DETAIL` | `power` | Long | §3.4 标量字段 | 车主/镖车防守战力 |
| `CARAVAN_GET_TARGET_DETAIL` | `robbed_count` | Integer | §3.4 标量字段 | 被抢次数 |
| `CARAVAN_GET_TARGET_DETAIL` | `original_rewards` | Array<Object> | §3.3 集合命名 | 发车时初始总货物列表（每项含 `type`, `uid`, `num`） |
| `CARAVAN_GET_TARGET_DETAIL` | `remain_rewards` | Array<Object> | §3.3 集合命名 | 当前剩余物资列表（每项含 `type`, `uid`, `num`） |
| `CARAVAN_GET_TARGET_DETAIL` | 协议说明 | - | 协议精简 | 【最终精简协议】：成功回包仅含 `result=1` 与上述字段，由客户端一次性展示，避免多次跨界面拼装 |
| `CARAVAN_GET_TARGET_FORMATION` | `car_id` | String | §3.4 标量字段 | 目标镖车ID |
| `CARAVAN_GET_TARGET_FORMATION` | `player_id` | String | §3.4 标量字段 | 车主 playerID |
| `CARAVAN_GET_TARGET_FORMATION` | `owner_name` | String | §3.4 标量字段 | 车主名字 |
| `CARAVAN_GET_TARGET_FORMATION` | `team_id` | Integer | §3.4 标量字段 | 发车选中的出战基础编队 ID（1~3） |
| `CARAVAN_GET_TARGET_FORMATION` | `guildName` | String | §3.4 标量字段 | 车主所在公会名（对齐现网 PVP 编队协议键名） |
| `CARAVAN_GET_TARGET_FORMATION` | `power` | Long | §3.4 标量字段 | 车主/镖车防守战力（强制覆盖为发车快照战力以消除养成感知偏差） |
| `CARAVAN_GET_TARGET_FORMATION` | `fightId` / `fightLv` / `fightStar` | Integer | §3.4 标量字段 | 战机配置ID、等级、星级 |
| `CARAVAN_GET_TARGET_FORMATION` | `equipData` | Array<Object> | §3.3 集合命名 | 装备列表与部件强化数据（对齐现网通用编队格式） |
| `CARAVAN_GET_TARGET_FORMATION` | `gems` | Array<Object> | §3.3 集合命名 | 宝石列表数据 |
| `CARAVAN_GET_TARGET_FORMATION` | `droneView` | Array<Object> | §3.3 集合命名 | 出战无人机列表数据 |
| `CARAVAN_GET_TARGET_FORMATION` | `aviatorId` / `aviatorStar` / `aviatorStage` / `aviatorAwaken` | Integer | §3.4 标量字段 | 飞行员养成状态 |
| `CARAVAN_GET_TARGET_FORMATION` | `skinId` / `engineId` / `engineLevelId` | Integer | §3.4 标量字段 | 皮肤与引擎养成数据 |
| `CARAVAN_GET_TARGET_FORMATION` | `chip` / `intelligenceList` / `guardInfos` | Array/Object | 现网复用 | 芯片属性、战智与机魂哨卫信息 |
| `CARAVAN_GET_TARGET_FORMATION` | 协议说明 | - | 现网兼容 | 【通用编队复用协议】：由客户端按需加载，数据结构与 `GET_CUR_TEAM_PVP_PLAYER_INFO` 100% 兼容，客户端可无缝复用通用阵容面板 |
| `CARAVAN_ROB_OPPONENT` | `is_win` | Boolean | §3.4 布尔命名 | 挑战胜负判定 |
| `CARAVAN_ROB_OPPONENT` | `today_rob_count` | Integer | §3.4 标量字段 | 挑战后最新今日已掠夺次数 |
| `CARAVAN_ROB_OPPONENT` | `collected_items` | Object | §3.5 既有关键字 | 掠夺胜利获得的战利品（标准 `getAirItem` 结构；战败为空结构） |
| `CARAVAN_ROB_OPPONENT` | `fight_id` | String | §3.4 标量字段 | 战斗记录与回放唯一标识雪花 ID |
| `CARAVAN_ROB_OPPONENT` | `fight_detail` | Object | §3.4 对象命名 | 战斗回放行动帧 JSON，供客户端当场播放推演动画 |
| `CARAVAN_ROB_OPPONENT` | `operation_id` | String | §3.4 | 与战报 log_id 相同 |
| `CARAVAN_CLAIM_REWARD` | `slot_id` | Integer | §3.4 标量字段 | 领奖的目标槽位 (1~2) |
| `CARAVAN_CLAIM_REWARD` | `collected_items` | Object | §3.5 既有关键字 | 领到背包的普通道具与材料明细（标准 `{item_pieces:[], items:[]}`） |
| `CARAVAN_CLAIM_REWARD` | `collected_equip_comps` | Array<Object> / 可选 | §3.5 既有关键字 | 获得的装备列表（若有，来自 `AirCommonRewardsMessage`） |
| `CARAVAN_CLAIM_REWARD` | `collected_fighters` | JSONArray / 可选 | §3.5 既有关键字 | 获得的战机列表（若有，来自 `AirCommonRewardsMessage`） |
| `CARAVAN_CLAIM_REWARD` | `collected_gem_comps` | Array<Object> / 可选 | §3.5 既有关键字 | 获得的晶石列表（若有，来自 `AirCommonRewardsMessage`） |
| `CARAVAN_CLAIM_REWARD` | `dronesInfo` | Object / 可选 | §3.5 既有关键字 | 获得的无人机数据（若有，来自 `AirCommonRewardsMessage`） |
| `CARAVAN_CLAIM_REWARD` | `collected_ms_equips` | Array<Object> / 可选 | §3.5 既有关键字 | 获得的母舰舰炮列表（若有，来自 `AirCommonRewardsMessage`） |
| `CARAVAN_CLAIM_REWARD` | 协议说明 | - | 协议精简 | 【最终精简协议 - 方案 A 顶层平铺】：成功回包仅含 `result=1`、`slot_id` 与上述非空奖励字段，不再下发 `slot` 对象，客户端根据 `slot_id` 自行清空本地槽位 |
| `CARAVAN_GET_BATTLE_LOGS`| `battle_logs` | Array<Object> | §3.3 集合命名 | 个人镖车战报列表，每项展开：`log_id` (String), `attacker_name` (String), `is_win` (Boolean), `collected_items` (Object, 标准 `getAirItem` 结构，表示该场被掠夺物资), `battle_time` (Integer), `fight_id` (String) |
| `CARAVAN_GET_BATTLE_REPLAY`| `fight_id` | String | §3.4 标量字段 | 回放请求目标标识（仅攻防双方可查，非双方返回 20923） |
| `CARAVAN_GET_BATTLE_REPLAY`| `fight_detail` | Object | §3.4 对象命名 | 从 Redis 读取的完整推演帧动画数据 |

---

## 12. 异常分支与错误码映射表 (EX-1 ~ EX-11)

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
| 删号墓碑拦截或业务并发收口过渡 | `CARAVAN_ERROR_SETTLEMENT_PENDING` | 20927 | 删号墓碑阻断或并发收口中；返回 settlement_pending=true |
| 玩家装备或道具背包空间已满 | `ERROR_CODE_9001_背包已满` | 9001 | 背包空间不足，请先清理背包 |

---

## 13. 风险与非功能性契约 (Design Risks & Testability)

### DR-1 兼容性与并发安全 (BR-4, BR-6, BR-7)
- `DR-1.1` **防守方离线属性变更不污染 (Anti-Penetration & Fail-Closed)**：防守方战力、编队及最小切片在发车时固化。合法无无人机/哨卫/机魂时仍调用对应缓存 setter 写入空对象/null并置初始化位；formation 声明存在但切片缺失才判快照损坏并在公共 PVP 前 fail-closed。CARAVAN_PVP 不查防守方 live DB/Redis、不调用 `update(defPlayer)`；非 CARAVAN 分支保持原 `GuardHelper.getGuard` 与 null→continue 容错。
- `DR-1.2` **单向锁与防死锁**：攻击方掠夺时按「攻击方 PLAYER_LOCK $\to$ 目标车锁 CARAVAN_CAR_LOCK（30秒）」单向获取；领奖同序；绝不获取防守方玩家锁。推演与结算均在 30 秒车锁内同步完成，推演失败显式返回 5001/fail，不扣减掠夺次数与车辆耐久。
- `DR-1.3` **大服有界采样与后台恢复**：DC-2.4总预算默认120含重复，已有候选复核30另计；40层最多400计数命令，pipeline每批50；请求Mongo重建为0。后台按et>本轮开始秒与(et,_id)游标单页200、每大服每秒最多1页、最多2版，从sp派生新层。
- `DR-1.4` **状态原子性与落库校验**：不使用跨存储复杂补偿状态机；通过 Mongo 条件更新（车 revision CAS）与玩家数据保存原子性保证一致性。任何关键 DAO 或落库保存失败（发车、扣费、计次、领奖复位、白名单）均显式向客户端返回 5001 并执行回滚（如发车失败删除车辆）。
- `DR-1.5` **战报与回放生命周期**：战报集合写入 30 天 TTL（`ea` 字段）；回放数据 Redis 缓存 3 天；删号墓碑保留 30 天。今日掠夺次数 `todayRobCount` 为唯一真源计数。
- `DR-1.6` **发布兼容屏障**：服务端新增商队模块与协议，旧客户端自动忽略；核心实体（AirData、PlayerMapper）保持干净未被业务侵入。

### DR-2 公共 PVP 八维差分矩阵 (AC-8，04_change_impact.json 的人工可读投影)

| 切面 | CARAVAN_PVP | 代表旧键 `竞技场_4` / 其他旧键 | 结论 |
|---|---|---|---|
| 前置/INIT | 使用冻结 defenseSnapshot 构造离线壳 | 继续加载既有在线/离线 Player | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| QUERY | Caravan 查看/匹配协议；不改变旧协议 | Arena/StarCraft/Salt/Melee 既有查询原样 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| VALIDATE | 车白名单、类型、军团、车锁占用与快照完整性 | 旧玩法自己的资格/次数/阵容校验原样 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| MUTATE | 30秒车锁内同步推演、计次、发奖与车耐久扣减 | 旧入口的排行、积分、次数、战报副作用不变 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| PERSIST | 新 Caravan Mongo/Redis + 直接 Player 保存 | 不新增旧玩法存储写入，不改变旧保存顺序 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| RESET | 自然日 todayRobCount 与 todayEscortCount 懒重置 | 旧玩法赛季/日重置入口与口径不变 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| SERIALIZE | 新 Caravan 协议字段 | 旧协议字段、类型、缺哨卫容错原样 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| COMPENSATE | 发车失败删车回滚；CLAIMING态重试跳过发奖防双领 | 旧玩法既有回放/结算/补偿入口原样 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |

### TW-1 测试性挂钩与验证契约 (BR-8, BR-9, AC-1 ~ AC-10)
- `TW-1.1` **内部协议驱动**：使用 `ServerEntrance.getPlayerProcess().doHttpRequest(message)` 驱动全量协议测试。
- `TW-1.2` **时间推进测试挂钩**：运镖倒计时测试通过直接在测试代码中修改被测镖车实体的 `endTime`（如 `car.setEndTime(DateUtil.getSecond() - 10)`）模拟运镖完成，无需篡改或注入全局系统时钟。
- `TW-1.3` **删号前置屏障与收口**：从 `beforePlayerDelete` 与 `onPlayerDelete` 驱动，验证删号前置写 DELETING 墓碑阻断进行中领奖与掠夺；删号完成后置为 DELETED 终态，取消名下在途车、删除 Mongo caravan_player 与玩家 Redis 缓存；验证异常中止且 MySQL 仍存在时自动撤销 DELETING 墓碑。
- `TW-1.4` **离线推演隔离性自动化校验**：在单元测试中构建在途车后，人为大幅改动防守方 live 玩家的装备、战机、无人机与主战哨卫等级，触发掠夺推演，断言推演所采纳的防守方属性、战力与伤害依然严格等于发车时的快照值，且后台 Redis/Mongo 日志中无针对防守方 live 数据的读取。
- `TW-1.5` **状态机与防重验证**：覆盖领奖首次发放奖励与 CLAIMING 重试防双领（断言不重复调用发奖）；覆盖被抢次数达到上限自动出池；覆盖 PVP 推演失败拦截与不扣除今日掠夺次数；覆盖发奖失败与计次保存失败返回 5001。
- `TW-1.6` **扣费与发车故障注入**：覆盖发车时保存 PlayerModel 失败自动回滚删除已插入车辆（从 Mongo 删除，不进 Redis 分桶，返回 5001）；覆盖解锁与刷新扣费保存失败返回 5001。
- `TW-1.7` **锁租约与并发互斥**：覆盖车锁 CARAVAN_CAR_LOCK 30 秒持有验证，目标车正被掠夺或领奖时并发请求返回 TARGET_BUSY (20922)；覆盖车版本 CAS 冲突防护。
- `TW-1.8` **旧 PVP 表征**：从 `04.entryPoints` 抽 `竞技场_4` 与 `星际争霸_2`，分别以 ARENA 正式入口及 `SC_BATTLE_MAIN_SCREEN/SC_FIGHT_INFO -> SC_BATTLE -> SC_PLAYER_BATTLE_DETAIL` 执行 QUERY→MUTATE→回放；包含 GuardHelper 返回 null 继续、冷重载、Arena 懒重置及 bypass-prior-query。CARAVAN_PVP 另有完整 FUNCTIONAL Case，管理验证使用真实 `PVPSimulationHelper#doSomeFights`。
- `TW-1.9` **容量与奖励边界**：开战前满包不创建日志/不扣次数；战后仅在成功链路内通过 `runtime.deliverReward` 发放战利品，领奖与掠夺重复请求均严禁二次发奖。
- `TW-1.10` **增量业务规则测试断言 (BR-1, BR-2, BR-3, BR-4)**：
  1. **初始 2 槽位与老玩家自愈**：断言新创建玩家数据初始 `unlockedSlots == 2` 且槽 1、槽 2 状态均为 `IDLE`（各持独立随机品质与奖励格子）；断言老玩家旧数据加载或跨天时，若 `unlockedSlots < 2` 自动自愈升至 2，缺失或 LOCKED 的槽 2 自动转为 `IDLE` 并持久化。
  2. **每日发车上限 4 次**：断言单日成功发车 4 次后，第 5 次发车前置拦截并返回 `ERROR_CODE_4001_当日次数超限`。
  3. **最多同时运送 2 辆**：断言当槽 1 和槽 2 均处于 `RUNNING` 状态时，尝试开启第 3 辆发车拦截并返回 `CARAVAN_ERROR_SLOT_NOT_IDLE` (20920)。
  4. **奖励格子分级与独立抽取**：断言品质 2~6 对应的随机奖励格子数 `randomNum` 严格为 5, 6, 7, 8, 9，结合固定库展开共生成 8~12 个奖励格子，每个格子从两层库中按权重独立抽取与展开。
  5. **品质专属时长断言**：断言发车后镖车 `endTime - startTime` 严格等于该品质在品质表中配置的 `transport_time` 秒数（如 600/900/1200/1500/1800 秒）。

## 14. 本轮匹配差分与验证输入 (BR-5, EX-10, EX-11, AC-13 ~ AC-19)

- **DR-3.1 发布兼容边界 (BR-5, AC-19)**：个人匹配组成、缓存和配额为有意差异；公会占位、品质生成概率、费用、奖励、PVP和每日计次不变。先全量部署，经prepareRelease获得新epoch并完成该轮gn/rg READY，最后以release_epoch启新配置；Redis进度丢失期间先维护、后台完成对应轮次后恢复；不把旧节点覆盖新派生数据的问题留给运行时猜测。
- **DR-3.2 有限预算与大快照成本 (EX-10, EX-11, AC-16)**：120是初始可调工程默认，含重复索引ID；旧候选30复核另计。有效read_budget记B，所有ID/对象/删除上限分别按B、30+B、2×(30+B)计算，窗口命令上限2B，非固定承诺120/150；pipeline50、层数64、索引版本2为硬上限。统计键和ID数有界不代表线上延迟/流量已验证：CaravanCarModel含大ds，真实最大快照下须测批量读取字节、反序列化耗时和刷新耗时。复用已有批量对象，不新增轻量影子实体同步系统；预算内可能找不全实际合法车，允许不足。
- **DR-3.3 白名单真源与新鲜性 (BR-5, AC-13, AC-15)**：候选可丢、白名单调用原两参节流DAO，Caravan三参override检查必要业务保存结果并以lastToDB=0保证Mongo失败可重试；仅Redis与Mongo业务写均成功后的最后一次lastToDB元数据回写失败为告警且返回true，避免旧发车误回滚。witness写入是独立的刷新授权步骤，失败仍不得成功下发，witness只用于拒绝陈旧冷读。Redis整体或局部丢失、witness与玩家数据不一致时要求刷新，不从候选或旧Mongo授权；正常有效witness覆盖所有该批车可攻击时间，600秒候选到期不撤销攻击权。

| 维度 | 本轮匹配变化 | 保护的旧行为 | 关系 |
|---|---|---|---|
| 前置条件 | cv/iv/rv/层/军团校验 | 功能开启、玩家锁、每日自愈 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| 查询展示 | 30候选抽12与品质配额 | opponents外形、公会null | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| 通用校验 | 当前军团过滤、witness防陈旧 | 车锁内有效性/次数/冷却 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| 扣费 | 无新增扣费 | 品质刷新、发车、解锁费用 | IDENTICAL_TO_LEGACY |
| 发奖掉落 | 匹配无奖励、无机器人 | 品质概率、掠夺/领奖 | IDENTICAL_TO_LEGACY |
| 持久化 | 最终展示白名单、候选与witness | sp/ds/rev及DAO节流 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |
| 跨天 | 候选按寿命/上下文失效 | 写入口防卫重置，车不跨天消失 | IDENTICAL_TO_LEGACY |
| 幂等 | 限频补查与受控重建 | 攻击/领奖防重复结算 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |

- **TW-2.1 算法与性能观测 (AC-13, AC-14, AC-16, AC-17)**：扩展已有IndexStore fake注入固定随机种子和now，断言各阶段读取总量（含重复）、每层名额、pipeline批宽和零请求重建；覆盖品质齐全、SSR全0、仅高品质、缺低品质、全空、远层海量车、首末层、脏索引；近层高品质为空且低品质全部被过滤时，逐阶段断言R=(3-s)×H保留量，确保远阶段非空SR/SSR键仍获得读取名额。另以真实大ds样本记录读取字节/反序列化/耗时，不用内存fake宣称线上压测通过。
- **TW-2.2 缓存与授权协议验证 (AC-13, AC-15)**：CARAVAN_GET_OPPONENTS→CARAVAN_ROB_OPPONENT，覆盖未展示候选不能攻击、再次刷新替换、空刷新清空、600秒与30秒边界、补查不延期、层/军团/配置变化。冷读玩家Mongo与Redis witness组合验证旧白名单不可复活，同秒刷新也拒绝旧列表；候选过期但车仍在途时展示白名单仍可攻击。候选缓存、DAO必要业务写、witness故障不得成功下发；真实DAO门面注入首次Redis返回false、节流未到点（不写Mongo）、严格大于120秒到点的Mongo返回false、失败后lastToDB=0及下次重试成功。另注入仅末次lastToDB缓存元数据写失败：DAO应告警返回true，witness成功则刷新成功且名单一致；witness随后写失败则刷新失败、无有效witness不能攻击，不撤销已保存白名单业务模型。冷读/witness组合仍不得错误授权。
- **TW-2.3 索引生命周期与恢复 (AC-18, AC-19)**：正式START_ESCORT、ROB、GET_INFO、CLAIM_REWARD及删号验证双版本入/出池；同军团/个人冷却不影响另一玩家；候选多个过期DELETING且每车主有大量历史车时，断言刷新/组包不调用recoverExpiredDeleting/findPersonalCarsByOwner/逐owner MySQL，不投递删除恢复任务、不删共享索引。另构造滚更预建READY后旧节点发遗漏车、同iv调用prepareRelease、旧worker持旧gn提交被拒、正式轮次完成且gn=rg=epoch后才启用；覆盖部分节点提前enabled=1、单节点重启、整Redis进度丢失重建期间30401；另保留正式gn/rg/READY，仅删除一个层品质索引键，断言后台修复期间可成功少显示，不能与资格丢失路径混用。后台任务逐页驱动200/201车、超时失锁、写失败、Redis丢失、无请求启动、READY切换和撤回；断言请求零Mongo重建、sp/ds不变、旧bid不误用、最多2版本。配置加载以正式40层fixture与旧5层并存证明新模式没有误读旧表；构造大量已过期但仍RUNNING历史车，用explain验证命中(tt,ss,et,_id)索引和无阻塞排序，记录keys/docs examined，不能以limit200宣称底层只扫描200条；覆盖et相同的分页、分页时新增车双写及3000ms查询超时。
- **TW-2.4 表征保护 (BR-5, AC-18)**：保留TW-1.8竞技场/星际争霸旧PVP金样及既有押镖发车快照、品质生成、领奖重置、跨天不先查询直接掠夺。refresh-baseline-test.log的30/30是本轮改造前证据，实施后须重跑并增加本轮测试。此节只提供验证输入，不代替完整05计划。

- **TW-2.5 既有发车保存语义保护 (BR-4, AC-1)**：通过正式CARAVAN_START_ESCORT，从可发车槽位与已知todayEscortCount发车；仅令CaravanPlayerDao中首次Redis业务写及Mongo业务写均成功后的最后一次lastToDB缓存元数据回写返回false。断言协议成功、车辆保持RUNNING、槽位仍绑定该车、todayEscortCount只增加1，分别读取Redis玩家模型与CaravanPlayerDao.findFresh的Mongo模型确认业务计数一致，车未回退PREP且未触发失败删除/回滚。内存及已成功首次写入的Redis保留可重试lastToDB=0，允许Mongo记录成功时间，时间元数据差异不视为业务不一致；后续两参保存只做幂等持久化、不重复增加次数。另保留必要Redis/Mongo业务写失败仍false的既有保护测试，不扩大其他奖励/状态补偿范围。

本轮技术选择均基于已批准需求，暂无新增业务待裁决项；不调整品质生成率与40层边界，不引入通用迁移系统。

