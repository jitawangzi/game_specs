# CaravanGuard 服务端设计契约 (06_design_contract.md)

## 1. 文档目的与架构定位

本文档依据已批准的 `01_server_rules.md` 需求契约，沉淀"商队护送（CaravanGuard）"功能的技术实现契约。

本轮以用户已确认的“业务同步维护索引＋刷新有效性校验＋索引异常日志，取消后台扫描恢复”为准。玩法尚未上线，接受单车漏索引、整批索引丢失以及边界切换后未迁移旧车不可见，由新发车自然补充；不撤销已成功业务，不改变30候选/600秒/12展示、品质配额、战力规则、授权与存档。本稿保留既有条款ID，并在对应有效条款内直接替换旧恢复要求，不以附录覆盖矛盾正文。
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
| 锁枚举定义 | `RedisLockEnum.java` | 功能局部修改 | 保留 `CARAVAN_CAR_LOCK` (30000ms)、`CARAVAN_GUILD_OCCUPY` (5000ms)，删除仅服务匹配扫描的 `CARAVAN_BUCKET_REBUILD_LOCK`；共享锁框架不变 |
| 玩家协议锁适配 | `PlayerProcessImpl.java`、`PlayerIDLockHelper.java` | 保持默认（零改动） | 玩家通用锁使用默认租期（8 秒），无需对 `CARAVAN_ROB_OPPONENT` 做特殊扩大处理 |
| Redis Key 枚举 | `RedisKeyEnum.java`、`GameParam.java` | 功能局部修改 | 保留车辆/玩家/旧桶/回放/删号/公会与三个匹配派生键（INDEX/CANDIDATE/WITNESS）；删除 MATCH_REBUILD 与 BUCKET_EMPTY 注册，禁止新增恢复键 |
| Mongo 集合定义 | `MongoDBUtils.MongoEntryType` | 修改（纯增量） | 登记 `CARAVAN_PLAYER`、`CARAVAN_CAR`、`CARAVAN_BATTLE_LOG`、`CARAVAN_GUILD_OCCUPANCY`；战报统一 30 天 TTL |
| TA 操作类型 | `TAOperationType.java` | 修改（纯增量） | 现网 `GET_AB_CHANGE_NAME_REWARD` 已占用 **294**，禁止复用。商队登记 `295=CARAVAN_REFRESH_COST`, `296=CARAVAN_UNLOCK_SLOT_COST`, `297=CARAVAN_ROB_REWARD`, `298=CARAVAN_CLAIM_REWARD` |
| 协议 Action 与消息类 | `CaravanGuardAction.java`、`Caravan*Message.java` | 新建 | 协议分发入口与 12 个独立请求消息类（每个协议一个专用 Message 类，无冗余参数）。Action 采用标准 `@Command(PlayerOptionParam.CARAVAN_*)`，方法内显式校验功能开启并直接委托 `CaravanGuardHelper.production()` 单例门面，无单测后门侵入 |
| 业务 Helper | `CaravanGuardHelper.java` | 新建 | 槽位状态机、车级掠夺互斥、战斗编排、离线快照及删号屏障；不包含跨请求历史恢复状态机 |
| 匹配与分桶 | `CaravanBucketPoolHelper.java`、`CaravanMatchService.java` | 功能局部修改 | 业务同步入退池、品质×层有界抽样、真实有效性复核与候选/授权分离；不扫描补漏 |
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

| `RedisKeyEnum.CARAVAN_REPLAY` | `caravan:replay:` | `259200` 秒（3 天） |
| `RedisKeyEnum.CARAVAN_DELETED_PLAYER` | `caravan:deleted-player:` | `DateUtil.SECOND_1_MONTH` |
| `RedisKeyEnum.CARAVAN_GUILD_POOL` | `caravan:guild:` | `-1` |
| `RedisLockEnum.CARAVAN_CAR_LOCK` | `CARAVAN_CAR_LOCK` | `30000` ms (30秒) |
| `RedisLockEnum.CARAVAN_GUILD_OCCUPY` | `CARAVAN_GUILD_OCCUPY` | `5000` ms |


---

## 3. 设计契约条款 (Design Contracts)

### DC-1 数据模型与存储真源规范 (BR-1, BR-2, BR-8, BR-9)

- **存储键简写总则（coding-style B1；仅 DC-2.6 的继承 lastToDB 元数据有明确 AUDIT-EXEMPT，其余无豁免）**：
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
    - `todayFreeRefreshUsed` (int, 今日个人免费刷新是否已用，0=未用，1=已用；JSON 键 `tfr`；跨天与发车/掠夺次数一起清零)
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
    | `todayFreeRefreshUsed` | `tfr` | int（0=今日免费刷新未用，1=已用） |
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
    - `snapshotPower` (long, 发车时历史最高战力快照)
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
    | `snapshotPower` | `sp` | long | 发车时历史最高战力 |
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
  - 推演完成且攻击方胜利时，在持有车锁与玩家锁的原子链路内递增 `todayRobCount` 并通过 `CaravanPlayerDao.save` 持久化；战败不递增该计数，无需维护分布式 Quota、TTL 租约或对账。

---

## 4. 个人匹配索引、候选缓存与业务维护 (BR-4, BR-5, EX-10, EX-11, AC-13 ~ AC-19)

本节是个人匹配的现行完整契约。匹配仅从业务维护的派生索引有界取车；候选补查是读取现有索引，不是扫描业务库补建索引。旧兼容路径继续按原规则匹配，但其空桶直接跳过，不再触发Mongo扫描。公共PVP、奖励、每日重置、公会占用不变。

- **DC-2.1 索引与冻结战力 (BR-4, BR-5, AC-19)**：
  - 车主发车时的历史最高战力（AirRankInfo.maxPower）保存在既有 snapshotPower/sp。所选编队只写入 defenseSnapshot/ds，不替换匹配战力。攻击方复用 CaravanCommandService.snapshotPower(player)，读取攻击方当前历史最高战力。边界左闭右开，首层从0开始，末层power_max=0。
  - 新索引为品质×层ZSet：caravan:mi:{md}:{iv}:{bi}:{q}，member=carId、score=endTime秒。md固定为同一大服Redis空间中的个人域p，不用逻辑节点ID；不同大服沿用Redis部署隔离。iv为排序后的战力边界+有效品质ID集的SHA-256指纹；不同contentVersion仅在指纹一致时共享索引。规则指纹rv额外包括DC-2.8匹配参数，改TTL/名额只使候选失效，不重建索引。
  - 各版本层号从sp重新计算，不能用车身旧bid套新边界。bid保留发车时历史含义以兼容旧索引/节点，sp/ds/rev不迁移。
  - 三个匹配键继续在GameParam定义前缀并注册RedisKeyEnum：CARAVAN_MATCH_INDEX=caravan:mi:、CARAVAN_MATCH_CANDIDATE=caravan:mc:、CARAVAN_MATCH_WITNESS=caravan:mw:。删除CARAVAN_MATCH_REBUILD及重建专属锁/空桶哨兵，不再读写扫描进度或发布资格；不删除车辆锁、玩家锁、删号墓碑或witness。

- **DC-2.2 索引生命周期收口 (BR-4, BR-5, BR-8, AC-18)**：
  - CaravanBucketPoolHelper.addCar/removeCar接收已加载车及配置引用，统一维护旧兼容索引和最多2个新索引版本（当前+待发布/兼容）。Command发车成功后入池，失败删车时撤销索引；Rob掠满、Claim运抵/领取、GET_INFO惰性运抵、DeleteCoordinator取消/删车全部调用同一收口，不再各自只按旧bid直接zRem。
  - 删号清理该玩家候选与witness键；公会车不入个人索引。业务真源已成功保存后，派生索引写入/删除失败仅记录已有logger错误，至少含操作、pid/carId、md=p、iv（旧桶用bid）及异常，不撤销成功发车/状态推进/结算、不重复扣费、不补偿重试。配置解析导致无法维护新索引同样记录carId及操作，仍保留现有旧桶维护尝试；各iv写入失败独立记录。允许该车遗漏至运输结束，普通刷新不会按owner或全库找回它。
  - 新匹配继续按有效score段抽样并对候选做真实校验；命中全局失效项作精确删除，删除异常记日志，已判无效项绝不能重新进入候选或展示。删除后台轮转过期清理；不另增定时器、维护游标、请求末尾批清理或额外读取预算。旧兼容桶已有cleanupExpired有界业务清理保留。禁止KEYS及无界ZREMRANGEBYSCORE；无业务触达的旧成员可能残留，但过期score与实体状态校验保证不可用。

- **DC-2.3 全局失效与个人过滤 (BR-5, EX-10, AC-18)**：
  - 明确查无车、非PERSONAL/RUNNING、now>=endTime、掠满N、车主明确DELETED为全局失效，可从命中索引及最多2版本删除。数据库读取异常不能当查无记录；必要时扩展本功能批量DAO结果类型区分missing/error，不改通用DAO框架。
  - Request.accept确认全局无效后必须排除该车并立即结束该车接纳；仅对随后store.removeInvalid派生删除包局部异常收口，记录carId/md/iv/操作及异常，然后继续处理其他候选。无论hitKey为抽样命中键还是候选缓存来源的null，删除失败均不得冒泡为刷新失败、不得把车加入valid；不能把外层count/sample/loadCars/owner读取异常吞掉。生产removeInvalid中命中键ZREM失败应独立记错，之后仍尝试已加载车的既有多版本removeCar，不能让第一个键异常阻断后续版本尝试；无车且hitKey=null时只过滤并保持原无定位能力，不扫描键或业务库猜测位置。此容错仅适用于派生索引删除，不适用于候选缓存、witness删除/写入与玩家存档。
  - 自己、当前同军团、该攻击方失败冷却仅删除个人候选，不删共享索引。临时DELETING或身份读取失败只暂不可选，不当永久删号。军团不使用car.legionId快照：一次读取LegionHelper.getLegionInfo(attacker)及Legion.members，以ownerId集合过滤；joinLegion/exitLegion维护该成员表。攻击仍沿用车锁内实时军团复核，处理刷新后的进退团竞争。
  - 每次刷新最多加载1个攻击方军团对象，无军团则0；禁止对120候选逐个findPlayerByPlayerID加载整份Player。墓碑按唯一ownerId以每批<=50的pipeline读取，最多30+read_budget个（默认150）；DELETING无论是否过期，在匹配/候选复核/组包中都仅临时过滤：禁止同步或由本请求投递recoverExpiredDeleting、onPlayerDelete、cancelOwnerCars、findPersonalCarsByOwner，禁止逐owner查MySQL。既有PlayerHelper.deletePlayer异常收口的abortDeleteIfMysqlExists及PlayerDeleteEvent删除职责不变；遗留过期墓碑由管理员在受控维护中按单个明确playerId调用CaravanGuardDeleteCoordinator.production().recoverExpiredDeleting(playerId)，本轮不增加自动扫描/恢复队列、不重构旧删号系统。最终<=12个展示车若需要车主基本展示信息，复用请求内已取对象且总完整Player加载<=12；明确不存在则不展示；没有已确证DELETED墓碑时也不得在组包中触发删号恢复或全局清索引，读失败同样不全局清索引。
  - 同请求车/owner信息复用，组包不再次批量加载车。原GET_INFO/领奖的SETTLED槽位自愈、运抵车锁与rev CAS、玩家DAO保存保持。

- **DC-2.4 分阶段品质优先抽样 (BR-5, EX-10, EX-11, AC-16, AC-17)**：
  - 分阶段访问合法层交集：按 expand_radius 配置的动态阶梯分阶段访问（如默认 [2,4,6,-1] 对应距离 <=2、仅新增 3~4、仅新增 5~6、其余全部；或 [2,4,5,-1] 等）。边界不clamp成重复层。每阶段只计数/抽样仍缺的品质；补总量时低品质均算缺口。先补SR/SSR各2与G/N/R各1，再补低品质展示总量，最后仅在已访问层尝试软储备[3,3,3,6,6]和低品质剩余容量。禁止为了软储备进入更远阶段。跨阶段预算保留规则：阶段s取 0..totalStages-1，未访问阶段数r=totalStages-1-s，H=max(0,2-validSR)+max(0,2-validSSR)，保留R=r×H个ID给后续阶段；当前任何窗口（包括当前高品质）预留后必须满足remainingBudget>=R。每阶段先给仍缺SR/SSR按各自缺口分配名额，再低品质最低数，再低品质总量；各轮分配名额M=min(当前品质实际缺口, remainingBudget-R)，按下一项距离规则分到非空层。该品质当前轮无可读键则不消耗名额，下一品质继续；同品质过滤后可再轮一次但仍受每键sample_rounds限制。每轮按最新有效数量更新H/R，未花额度随统一预算进入下一阶段；即使近层低品质全部被过滤，仍至少为每个后续阶段的每个缺失高品质展示位保留1次ID读取机会。末阶段R=0；只在展示要求已满足后才用剩余额度尝试已访问层的软储备。
  - 展示满12且品质最低数满足即停外扩；否则按阶段找缺品质，最后阶段/预算耗尽后降级。即使已找到12个低品质，仍可为缺失SR/SSR扩展；新补到的缺失品质可替换已满30池的低品质余量。
  - 距离权重支持策划灵活配置：以中心位为自身层（distance=0），配置半宽 radius = length/2。默认 5 档时 (-2,-1,0,+1,+2)=(10,20,40,20,10)；亦支持 7 档（如 [5,10,20,35,20,8,2]）或任意 3~15 奇数档位，不强制对称或单峰凸起，允许向强或弱倾斜。同品质按非空层的归一化权重分配整数读取名额：期望值取floor，剩余名额按小数余数加权无放回抽签，同余数随机。车总量只决定层是否可抽，不决定跨层名额。超出配置半径的外扩层单层权重按 10/(abs(distance)-radius+1) 平滑衰减，近层不被远层海量车挤占；只作用建池/补查，展示不重复加权。
  - 各层品质键用ZCOUNT(-inf,now)和ZCOUNT((now,+inf)获取过期前缀与有效数，在有效段随机rank起点读有限窗口，跨尾最多另读一次。并发改变计数允许少取/脏项，过滤后不足可在本阶段再分配一次；每键每次调用最多sample_rounds窗口（硬上限2），单窗口最多sample_window个ID（硬上限12）。
  - 整次建池或补查跨全部阶段共享read_budget（默认120）个从ZSet实际返回的ID，重复同样计入。发pipeline前以每窗口最大返回数预留预算，预留和不超剩余额度，未用额度回收后才发下一批。无车键不发采样；一窗口至少预留1ID，故最多read_budget个窗口、2×read_budget条ZRANGE（默认120/240）。去重后批量CaravanCarDao.getCarModelsByIds，同请求已加载ID不再读DAO。
  - 复核已有候选最多30个ID，明确不占新增ZSet抽样read_budget预算；单请求总唯一车加载<=30+read_budget（默认150）。40层×5品质最多200计数键/400计数命令；层数硬上限64，对应320键/640命令。pipeline每批<=50命令；只计本次读取版本，不能叠加另一个待发布索引。请求全局删除<=(30+read_budget)车×2版本（默认150×2），请求Mongo重建查询恒为0。

- **DC-2.5 临时候选缓存 (BR-5, AC-15)**：
  - caravan:mc:{md}:{pid}保存Redis派生JSON，字段简写：cv(contentVersion)、iv(索引指纹)、rv(规则指纹)、bi(当前层)、lg(当前军团，无军团空串)、ct(创建秒)、et(固定到期秒)、nt(下次允许补查秒)、ids(最多30唯一carId)。Java全称字段用JSONField映射；不挂Player、不新增Mongo表，也不承载攻击授权。
  - 建池ct=now、et=now+600、nt=now+30。每次刷新先校验cv/iv/rv/bi/lg及now<et，再复核车辆；保存TTL始终为et-now。空池同样写et/nt，展示不足且now>=nt才补查一次，开始尝试时先持久化nt=now+30，写失败不发索引读取；查无车/耗尽预算也消耗机会；补查不延长et，只缺软储备不补查。
  - 过期、格式损坏、cv/iv/rv/层/军团变化丢弃后重新构建。相同层内战力变化不重建。正常miss可建池，Redis异常不能伪装miss无限补查。沿用既有GameBaseParam518刷新入口语义；30秒仅限制共享索引补查，缓存内随机展示不受它限制。所有时间用DateUtil，测试复用IndexStore注入。
  - 合并后按展示最低配额、软储备、低品质余量优先保留<=30，不让低品质占满阻止缺失高品质进入。候选TTL/失效不自动清除既有攻击白名单。

- **DC-2.6 最终展示与白名单冷读保护 (BR-5, AC-13, AC-14, AC-15)** [AUDIT-EXEMPT: 仅 CaravanPlayerModel 继承的框架时间元数据 lastToDB 沿用同名 Redis/Mongo 长键；保留历史 Mongo 字段和父类唯一存储，避免为字段简写修改公共基类、迁移旧档或引入同语义影子字段。不豁免其他字段简写及双介质同键要求。]：
  - 对有效候选每品质均匀无放回抽取：SR/SSR各min(2,数量)，G/N/R存在时先各1，再由剩余G/N/R补到12，最后shuffle。缺高品质只能低品质补，只有高品质时最多4；单次唯一，不同刷新允许重复。
  - 先形成最终可组包opponents，再将其ID整表替换targetOpponentCarIds并更新opponentsGenerateTime；空展示也清空。必要展示字段缺失可从已加载候选再补一次，不重开索引预算。禁止原“先存sampled再过滤”的顺序。
  - 刷新必须调用继承的两参CaravanPlayerDao.savePlayerModel(pid,model)，由AbsSinglePlayerModelMongoDao两参实现判断lastToDB==0或距上次严格大于120秒，再虚调用本功能三参override；禁止调用三参false或super三参false冒充节流。仅修CaravanPlayerDao三参override并开放CaravanPlayerModel现有lastToDB访问器的JSON读写，检查savePlayerModel2Redis/savePlayerModel2Mongo布尔结果，不改通用基类、Entry/Mapper和MongoDBUtils通道，不逐刷新强制Mongo。为防Redis丢失后旧Mongo白名单复活，新模式额外要求独立派生witness：caravan:mw:{md}:{pid}，JSON字段 ids(最终展示ID有序列表)、gt(生成秒)、et(本批车最大endTime)。witness只证明当前名单新鲜性，不替代玩家Mongo真源。
  - 时间元数据精确合同：唯一值仍为PlayerMongoModel继承的int lastToDB（DateUtil秒；0表示未知/应重试）。仅在CaravanPlayerModel现有getLastToDB/setLastToDB覆写方法上用@JSONField(name="lastToDB", serialize=true, deserialize=true)替换禁读写注解，方法仍委托super；不声明任何同名或同语义成员，不加Mongo @Field，不修改nullObject访问器。Redis caravan:player:{pid} JSON只写lastToDB一个时间键；Mongo仍经原Entry映射到model.lastToDB一个时间键，原父类字段映射及物理结构不变；禁止另写ltdb、双字段或影子Map。该长键只按本条显式例外适用，不是框架元数据普遍豁免。旧Redis缺字段反序列化默认0；旧Mongo有字段按原值读取，缺字段默认0；随后按原两参判断补一次必要Mongo写并将成功时间经实际JSON写回Redis。首次必要Redis、必要Mongo及末次元数据写的成功/失败处理仍按下项，不用测试手工复制时间代替真实JSON。旧节点读新增JSON键不会改变业务字段，但其旧禁序列化访问器再次保存会丢时间；新节点随后以0保守重试，可能额外落Mongo而不会跳过必要保存或重复业务计次。混跑期间不承诺跨旧节点写入后的120秒节流；沿用DR-3.1全量部署后启新模式，非强制保存时距上次<=120秒只写Redis、>120秒或0写Mongo。该元数据不得进入任何客户端响应或影响次数/奖励/状态迁移。
  - 三参override的失败可重试策略：isUpdateDB=false仅返回现有savePlayerModel2Redis的真实结果；isUpdateDB=true时先将model.lastToDB置0并写Redis，失败立即返回false且不写Mongo；Redis成功后将内存lastToDB置本次DateUtil秒并通过savePlayerModel2Mongo落原Entry。Mongo返回false/抛错时恢复内存lastToDB=0、返回false，Redis已保存0，下一次两参调用必重试Mongo，不需要失败时再覆盖Redis；不能保留父类提前设置的成功时间。仅在首次Redis业务模型写和Mongo业务模型写均已明确成功后，再把带成功时间的model回写Redis；这最后一次仅刷新lastToDB缓存元数据，失败时记录含pid的告警、将内存lastToDB恢复0，保留此前已写Redis中的可重试0时间，向所有业务调用者返回true。成功提交的业务模型不回滚、不立即再补一次缓存写；后续两参保存可幂等重试落库。不得将这类纯元数据刷新失败传成false而触发既有发车回PREP/次数内存回退或其他业务回滚。首次Redis必要业务写失败、应执行的Mongo必要业务写失败仍返回false，不能套用此成功分支。此额外Redis写仅发生到点落Mongo或既有显式强制保存时，不引入跨存储事务。
  - 顺序：候选缓存写成功→删除旧witness（失败即终止）→修改并保存玩家白名单→写新witness→返回成功；必要业务保存返回false或新witness写失败返回既有服务器错误，绝不成功下发、不得重新写入witness；仅末次lastToDB元数据写告警的DAO返回true允许继续写witness，但仍须witness写成功才能下发刷新成功；已有缓存模型可能含本次未成功展示名单，但无witness不能授权，重刷可恢复。新模式掠夺在既有锁内校验：witness存在、ids/gt与玩家模型完全一致、目标同时在名单中；缺失/不一致沿用不在当前匹配列表拒绝并要求重新刷新，不从Mongo名单重建witness。
  - 非空witness TTL=max(1,maxDisplayedEndTime-now+60)，覆盖全部仍可攻击车辆的在途时间，不绑定600秒候选TTL；空名单witness TTL=600。自然过期后所有该批车均已不可打。下一次刷新删除旧witness后替换，能防同秒刷新和部分缓存丢失复活旧ID；极端基础设施失败可要求重刷，不改变正常“直到下次刷新”的授权语义。
  - 首次切新模式前旧白名单没有witness，需正常刷新后才可攻击；上线阶段明确此边界。锁内车有效性、当前军团、次数、冷却、PVP与奖励不变。

- **DC-2.7 正常降级与依赖故障 (BR-5, EX-10, AC-15)**：
  - 配置有效且enabled=1时直接执行新匹配，不依赖任何发布进度、轮次或READY。零车、品质缺失、预算耗尽、部分或整批索引键不存在均可成功返回实际少量/空列表并按DC-2.6替换白名单；不因缺索引返回30401，也不触发后台、请求内或运维扫描恢复。索引不存在是正常空，Redis命令失败仍是依赖异常，不能伪装空池；无机器人、重复车、高品质越限或修改产出概率。
  - 配置缺失/校验不通过用既有配置错误30009；缓存/索引/车批量读取失败、白名单必要业务写或witness写失败用既有服务器错误5001（DC-2.6已确认业务成功后的lastToDB元数据告警不属于业务写失败），日志按阶段区分；禁止把故障当正常空车清共享索引。当前军团非空但军团对象读取失败，本次刷新失败，不能假装无军团。
  - 同玩家刷新由统一玩家锁串行；候选可先写入但不授予攻击权。白名单/witness失败后允许重新刷新恢复；不新增跨Redis/Mongo事务、奖励补偿状态机。计数与状态并发导致少取可接受，攻击最终由车锁内复核。

- **DC-2.8 配置真源、字段与强校验 (BR-5, AC-13 ~ AC-19)**：
  - 正式源为D:/project/aircraft/data/server-data/data/haiwai/v2026_1_16/caravan_guard.xlsx，保留原4页顺序，末尾追加sheetIndex=4、页签caravan_guard_match，单行id=1。战力源为同目录caravan_guard_power_bucket.xlsx，sheetIndex=0、页签同名，id/power_min/power_max，当前40层；本轮不调整边界和SSR全0的品质生成概率。
  - 新增XLSCaravanGuardMatch、XLSCaravanGuardPowerBucket继承XLSAbstractEntry，在ExcelData的ExcelBeanInfo及XLSDataManager的容器/默认加载/Getter/check完整注册，Getter传player.contentVersion，复用MultipleDataManager。旧XLSEscortPowerBucket保留旧模式含义；为修复已经证实的原始数值丢失与控制行转换缺陷，仅允许DC-2.11至DC-2.13列明的显式opt-in解析和新表发布前检查，其余通用Excel解析行为不改，不维护业务配置影子Map。
  - 运行时classPath/data/<resolved-version>；GameXLSDataUtil.XLS_FILE默认default_version。外部策划源不是程序直接读路径：实施时按既有配表发布同步正式文件，本地resource/data/default_version添加同结构matching页与正式名power fixture。原caravan_escort_power_bucket.xlsx实测5层，只保留旧模式/旧测试；新模式缺正式表必须拒绝启用，不回退5层。
  - 列/类型/本次发布默认值（数组使用既有#[]列JSON数组规范，保留id/!CtrlCol/!Keyword控制列）：

    | 列 | 类型/默认 | 用途 |
    |---|---|---|
    | id | int/1 | 唯一行 |
    | enabled | int/0，切换时1 | 0保留旧匹配分流，1在合法配置下启用新匹配；无预建或发布批次 |
    | candidate_count | int/30 | 候选上限 |
    | candidate_ttl | int/600 | 固定寿命秒 |
    | display_count | int/12 | 个人展示数 |
    | quality_ids#[] | int[]/[2,3,4,5,6] | G/N/R/SR/SSR |
    | display_min#[] | int[]/[1,1,1,2,2] | 展示最低数 |
    | display_max#[] | int[]/[12,12,12,2,2] | 品质上限 |
    | reserve_count#[] | int[]/[3,3,3,6,6] | 软储备 |
    | distance_weight#[] | int[]/[10,20,40,20,10] | 相对自身层距离权重（奇数长度3..15，中心为自身层，不强制对称或单峰） |
    | expand_radius#[] | int[]/[2,4,6,-1] | 动态扩圈阶梯（长度2..8，前项严格单调递增正整数，末项固定-1全服兜底） |
    | read_budget | int/120 | 整次索引ID读取 |
    | refill_interval | int/30 | 补查间隔秒 |
    | sample_window | int/12 | 单窗口ID |
    | sample_rounds | int/2 | 每键最多窗口 |

  - checkInitData：拒绝缺值/非整数/溢出；enabled只0/1；不再有release_epoch字段或轮次校验；quality_ids恰好[2..6]无重复；各配额数组长度5、非负；min<=max<=display_count，reserve>=min，sum(min)<=display_count<=candidate_count，sum(reserve)<=candidate_count；低品质min>=1且max=display_count，高品质min=max=2；candidate_count<=60、display_count<=30、candidate_ttl在[60,3600]、0<refill_interval<=ttl、read_budget在[candidate_count,600]、sample_window在[1,min(12,read_budget)]、sample_rounds在[1,2]。
  - 距离权重为奇数长度（3~15）且每项0<=w<=10000且sum(w)>0；不强加对称或单峰限制，支持策划自由偏置与正态/非对称分布。expand_radius为长度2~8的正整数严格单调递增序列，末位固定为-1表示全服保底（支持如[2,4,6,-1]、[2,4,5,-1]、[1,3,5,-1]等），服务层动态生成各阶段搜索范围与跨阶段预算保留。默认值是本次正式配表值，不是程序缺配置回退值。
  - checkDependentData：同resolved版本品质2..6存在（不要求SSR产出>0）；power层数1..64、id从1连续、首min=0、min非负、相邻max=下一min、非终段max>min、仅末段max=0，不能有洞/重叠。新增模式enabled=1时516必须=display_count=12，candidate_count=30、ttl=600与批准需求一致；enabled=0允许旧516=15。本轮仅删除发布批次列，不擅自启用新模式，正式源与fixture既有enabled、516数值保持；后续正式启用enabled=1时须按已有发布约束同步516=12。新算法读display_count，516绝不当30候选数。
  - iv仅含边界及有效品质ID；rv为iv+全部匹配业务参数（排除enabled）按原固定字段序列化的SHA-256，删除epoch不会改变相同业务配置的iv/rv。cv仍存候选使接收方版本变化失效；XLS引用由XLSDataManager管理，不另复制长驻Map。合法enabled=1即可使用新匹配；启用点不访问Redis进度，不维护“待READY”状态。非法热更不覆盖有效配置，check返回false仍实际阻断；配置启用、缺配置与非法配置分流保持原边界。

- **DC-2.9 取消扫描与直接启用 (BR-5, AC-16, AC-18, AC-19)**：
  - 删除CaravanMatchIndexRebuildTask及其Spring启动注册；不再调用ScheduleManager注册任何匹配重建/巡检/过期清理工作。共享ScheduleManager、Spring全局lazy策略及其他任务保持不变。删除prepareRelease/getReleaseStatus、管理JSP对应表单与分支，不建立替代运维入口。
  - 删除CaravanCarDao.findRunningForMatch、findRunningByBucket及仅为这两种扫描创建的caravan_car_match/caravan_car_bucket索引声明；保留ttl_ea、按明确ID批量读取、findFresh、findPersonalCarsByOwner删号查询、CAS与所有真实存档路径。已有Mongo索引不执行在线drop，无数据迁移。
  - 删除CaravanBucketPoolHelper.rebuildBucketFromMongo/handleEmptyBucket/RebuildPage及IndexStore的扫描、哨兵、重建锁方法和专用常量；旧matchOpponents遇空桶直接访问下一桶。删除XLSCaravanEscortConfig孤立rebuild_batch_size字段、Getter和范围检查，不改该历史VO其他配置。旧桶读写及原有有界cleanupExpired保留，不借本轮删除旧匹配/旧配置目录加载兼容。
  - 删除MatchStore.releaseReady及生产实现，refresh不再检查发布资格；删除CaravanMatchConfig.loadedForRelease的同iv epoch聚合，保留loaded按已加载合法配置去重并最多维护2个iv、loadedContexts对明确无match目录的兼容分流。两个不同iv按各自边界从冻结sp推导写入；相同iv只写一次，绝不把旧bid套入新边界。
  - 配表删除正式源与本地fixture的caravan_guard_match页release_epoch列，同时删除XLSCaravanGuardMatch字段、StrictExcelRecord requiredColumns/allowBlankCells中该项及checkInitData校验。其余列、值、页序、控制行、原四页及40层边界保持。enabled、30/600/12、516约束、strict精确数值与非法热更保护不变；不修改通用Excel解析器。
  - 发布仍按现有流程让全部逻辑节点装载本实现和合法配置后开启新匹配，但不再准备、等待或发布epoch。后续边界切换形成新iv，新发车按已加载版本正常同步索引；已存在但未写入新iv的车允许不可见，不扫描迁移、不阻断启用。候选因cv/iv/rv变化按DC-2.5失效，sp/ds/bid/rev不改。
  - 关闭新模式继续旧分流；切回仍加载的既有iv时仅使用当时实际存在的索引。任何缺失都接受不足，不建立恢复前置条件。玩法尚未上线，本轮不设计旧重建二进制与新实现同时对外开启的兼容协调；不改其他玩法滚更规则。不主动遍历/删除遗留Redis进度或索引键，未再引用的旧派生键不影响当前资格。

- **DC-2.10 改动边界与协议核对 (BR-5, AC-13 ~ AC-19)**：
  - 本轮修改BucketPoolHelper/IndexStore、MatchService发布资格检查、MatchConfig发布专属聚合、CarDao扫描方法与专用索引声明、XLSCaravanGuardMatch发布字段、XLSCaravanEscortConfig孤立扫描字段、GuardHelper重建常量、GameParam/RedisKeyEnum/RedisLockEnum对应专用注册；删除后台类、Spring bean及air_server_manager.jsp对应索引操作。Command/Rob/Claim/DeleteCoordinator既有正常索引调用点必须回归，非必要不改。候选DTO、witness、CaravanPlayerDao/Model时间与保存语义保留，通用XLSDataManager/ExcelData/ExcelInfo/ExcelX2Bean和多版本旧目录兼容不重构，旧PVP与奖励链不重构。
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
  - 战斗结果得出且攻击方胜利时，攻击方 `todayRobCount + 1` 并保存 `CaravanPlayerModel`；战败不递增该计数；战胜时使用 `_id + rev + RUNNING` CAS 条件更新镖车奖励与被掠次数，胜利发奖直接使用 `ItemHelper.addReward` 与 `PlayerMapper.updateNow` 立即同步落库。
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
    - `CARAVAN_GUARD_SHOW_LEGION_QUALITY(550, 5)`: 对手列表展示车主公会名的最低品质，默认 5（SR）；品质大于等于该值才下发 legion_name，达到该品质且快照防守玩家不是车主时展示护卫

    非匹配业务常量保留在 `CaravanGuardHelper`；原MATCH_*仅供切换前旧模式，新模式由DC-2.8配置驱动：
    - `ROB_LOSS_RATIO_BASE = 1500`: 基础被抢比例（15%）
    - `ESCORT_RESERVE_RATIO = 5500`: 护送保底保留比例（55%）
    - 新模式匹配参数见DC-2.8；没有后台页大小或扫描批次参数。请求只按既有索引预算抽样与真实校验，不查库补建索引。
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
  7. 计次：仅攻击方胜利时执行 `attackerModel.todayRobCount + 1`，严格校验 `playerDao.save` 结果，若保存失败记录 FAILED 日志并返回 5001；战败不递增该计数，不执行本步骤的计次保存。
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
  - 校验：功能开启；槽位存在且 `status == STATUS_OCCUPIED`；槽位绑定的车辆存在且 `car.status == STATUS_PREP`。每个自然日第一次个人刷新不校验、不扣除 `CARAVAN_GUARD_PERSON_REFRESH_COST`；用过后才校验材料充足（调用 `ItemHelper.isEnough`）。抽中高品质 5 (SR) 或 6 (SSR) 时不设封顶拦截，玩家仍可继续刷新洗格子。
- **DC-7.2 扣耗与权重刷新**：
  - 消耗统一读取 `GameBaseParam.CARAVAN_GUARD_PERSON_REFRESH_COST`，但 `todayFreeRefreshUsed == 0` 时本次不扣该消耗，成功后把标记写成 1 并 `CaravanPlayerDao.save`。概率与保底读取 `caravan_guard_quality_rate`（刷新次数 >= 6 时保底品质 5 SR）；品质与格子参数读取 `XLSCaravanGuardQuality`。
  - 在玩家锁内执行刷新流转：
    - 免费刷新只保存玩家商队档案；付费刷新调用 `ItemHelper.cost` 扣除材料并同步保存 Player；
    - 保存成功后，累计刷新次数递增（`car.guaranteeCount++`）；
    - 调用 `CaravanQualityRewardGenerator.rollQuality(car.guaranteeCount)` 抽取新品质（自由波动，第 6 次及以上保底品质 5 SR）；
    - 无论抽取品质是否改变，更新 `car.quality = newQuality`，并强制重新调用 `CaravanQualityRewardGenerator.generateRewardSlots(newQuality)` 重新生成一套全新的 8~12 个 `rewardSlots`；
    - 车辆落盘：调用 `CaravanCarDao.compareAndSet` 进行 Mongo CAS 更新并驱逐 Redis 缓存。更新失败时免费刷新撤回 `todayFreeRefreshUsed`，付费刷新退还道具，并返回 5001。
- **DC-7.3 协议回包同步**：
  - 下发 `result=1`、`slot_id`、`new_quality = car.quality`、`guarantee_count = car.guaranteeCount`、`original_rewards = car.originalRewards`、`free_refresh`（已用为 0，未用为 1），以及扣除明细 `consume_items`（免费刷新为空；不冗余下发 `car_id`、`reward_slots`、`operation_id`）。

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
    - 冻结车主历史最高战力到sp，并计算兼容旧索引的bucketId；新品质索引按DC-2.1派生，护卫与所选编队战力不改变匹配战力；
  - **车辆状态跃迁与 CAS 更新**：
    - 调用 `CaravanCarDao.compareAndSet` 更新车辆：`status = STATUS_RUNNING`、`teamId = teamId`、`startTime = startTime`、`endTime = endTime`、`bucketId = bucketId`、`snapshotPower = power`、`defenseSnapshot = snapshot`、`originalRewards = originalRewards`、`remainRewards = remainRewards`；CAS 失败返回 5001；
  - **玩家计数跃迁**：
    - 今日发车次数自增：`playerModel.setTodayEscortCount(playerModel.getTodayEscortCount() + 1)`；
    - 调用 `CaravanPlayerDao.save(playerId, playerModel)` 保存玩家模型；
    - 最后通过DC-2.2索引收口按冻结战力与品质投放（score=endTime）；真源保存后派生索引失败只记录错误，接受漏索引，不撤销成功业务。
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
| `CARAVAN_GET_INFO` | `free_refresh` | Integer | §3.4 标量字段 | 今日第一次个人刷新是否仍免费：1=未用，0=已用 |
| `CARAVAN_GET_INFO` | `legion_name` | String | §3.4 标量字段 | 当前玩家自己的公会名；未加入为空串 `""`。发车协议不下发 |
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
| `CARAVAN_REFRESH_QUALITY` | `consume_items` | Object | §3.5 既有关键字 | 刷品质扣除消耗道具（标准 `getAirItem` 结构）；当日免费刷新为空 |
| `CARAVAN_REFRESH_QUALITY` | `free_refresh` | Integer | §3.4 标量字段 | 本次成功后的免费状态：已用为 0 |
| `CARAVAN_REFRESH_QUALITY` | 协议说明 | - | 协议精简 | 【最终精简协议】：成功回包仅含 `result=1` 与上述字段，不冗余下发 `car_id`、`reward_slots`、`operation_id` |
| `CARAVAN_START_ESCORT` | `today_escort_count` | Integer | §3.4 标量字段 | 今日已发车次数 |
| `CARAVAN_START_ESCORT` | `slot_id` | Integer | §3.4 标量字段 | 目标槽位 ID (1~2) |
| `CARAVAN_START_ESCORT` | `team_id` | Integer | §3.4 标量字段 | 出战基础编队 ID（请求必传 1~3，非法或未传直接返回 2006；回包同步下发） |
| `CARAVAN_START_ESCORT` | `status` | Integer | §3.4 标量字段 | 镖车最新状态（1=运输中） |
| `CARAVAN_START_ESCORT` | `start_time` | Integer | §3.4 标量字段 | 发车开始时间戳（秒） |
| `CARAVAN_START_ESCORT` | `end_time` | Integer | §3.4 标量字段 | 预计到达时间戳（秒） |
| `CARAVAN_START_ESCORT` | 协议说明 | - | 协议精简 | 【最终精简协议】：成功回包仅含 `result=1` 与上述关键字段，不冗余下发 `code: 0`、`car_id`、`slot` 或 `legion_name` |
| `CARAVAN_GET_OPPONENTS` | `today_rob_count` | Integer | §3.4 标量字段 | 今日已掠夺次数 |
| `CARAVAN_GET_OPPONENTS` | `opponents` | Array<Object> | §3.3 集合命名 | 个人镖车简略列表。每项含 `car_id`、`player_id`（车主）、`owner_name`、`quality`、`end_time`、`legion_name`、`avatar`（对象 `{avatar, frame}`，缺失为 -1）、`fighter_id`、`skin_id`、`engine_id`。品质 ≥ `CARAVAN_GUARD_SHOW_LEGION_QUALITY`（550，默认 5）时 `legion_name` 为车主当前公会名，否则为空串。达到该品质且快照防守玩家不是车主时，名字与形象改展示护卫，公会名仍是车主 |
| `CARAVAN_GET_OPPONENTS` | `guild_train` | Object / null | §3.4 对象命名 | 公会列车占位对象（本期恒为 null） |
| `CARAVAN_GET_TARGET_DETAIL` | `car_id` | String | §3.4 标量字段 | 目标镖车ID |
| `CARAVAN_GET_TARGET_DETAIL` | `player_id` | String | §3.4 标量字段 | 车主 playerID |
| `CARAVAN_GET_TARGET_DETAIL` | `owner_name` | String | §3.4 标量字段 | 车主名字 |
| `CARAVAN_GET_TARGET_DETAIL` | `end_time` | Integer | §3.4 标量字段 | 预计到达时间戳（秒） |
| `CARAVAN_GET_TARGET_DETAIL` | `legion_name` | String | §3.4 标量字段 | 车主所在公会/军团名（未加入为空串 `""`） |
| `CARAVAN_GET_TARGET_DETAIL` | `avatar` | Integer | §3.4 标量字段 | 车主头像 ID（无则 -1） |
| `CARAVAN_GET_TARGET_DETAIL` | `frame` | Integer | §3.4 标量字段 | 车主头像框 ID（无则 -1） |
| `CARAVAN_GET_TARGET_DETAIL` | `level` | Integer | §3.4 标量字段 | 车主等级 |
| `CARAVAN_GET_TARGET_DETAIL` | `power` | Long | §3.4 标量字段 | 发车时冻结的历史最高战力 |
| `CARAVAN_GET_TARGET_DETAIL` | `robbed_count` | Integer | §3.4 标量字段 | 被抢次数 |
| `CARAVAN_GET_TARGET_DETAIL` | `original_rewards` | Array<Object> | §3.3 集合命名 | 发车时初始总货物列表（每项含 `type`, `uid`, `num`） |
| `CARAVAN_GET_TARGET_DETAIL` | `remain_rewards` | Array<Object> | §3.3 集合命名 | 当前剩余物资列表（每项含 `type`, `uid`, `num`） |
| `CARAVAN_GET_TARGET_DETAIL` | 协议说明 | - | 协议精简 | 【最终精简协议】：成功回包仅含 `result=1` 与上述字段，由客户端一次性展示，避免多次跨界面拼装 |
| `CARAVAN_GET_TARGET_FORMATION` | `car_id` | String | §3.4 标量字段 | 目标镖车ID |
| `CARAVAN_GET_TARGET_FORMATION` | `player_id` | String | §3.4 标量字段 | 车主 playerID |
| `CARAVAN_GET_TARGET_FORMATION` | `owner_name` | String | §3.4 标量字段 | 车主名字 |
| `CARAVAN_GET_TARGET_FORMATION` | `team_id` | Integer | §3.4 标量字段 | 发车选中的出战基础编队 ID（1~3） |
| `CARAVAN_GET_TARGET_FORMATION` | `guildName` | String | §3.4 标量字段 | 车主所在公会名（对齐现网 PVP 编队协议键名） |
| `CARAVAN_GET_TARGET_FORMATION` | `power` | Long | §3.4 标量字段 | 发车时冻结的历史最高战力（强制覆盖为 snapshotPower，避免发车后养成变化） |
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
- `DR-1.3` **大服有界采样且不扫描恢复**：DC-2.4总预算默认120含重复，已有候选复核30另计；40层最多400计数命令，pipeline每批50；请求、启动与后台均无匹配索引Mongo扫描。业务同步维护最多2个iv，缺失索引接受空/少展示，不作为已成功业务回滚原因。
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

- **DR-3.1 发布兼容边界 (BR-5, AC-19)**：保留30候选/600秒/12展示及所有品质/战力规则，公会占位、品质生成概率、费用、奖励、PVP和每日计次不变。全部节点部署本实现并加载合法配置后按enabled启用；不设发布进度门槛。索引漏写、整批丢失及新iv缺少历史车只影响可发现性，接受受影响车直到运输结束不可见，新发车自然补充。恢复Redis访问后不自动回扫，已有合法候选仍按真实状态复核，不人为撤销有效授权。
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
| 幂等 | 仅从现有索引限频补查，业务入退池幂等 | 攻击/领奖防重复结算 | INTENTIONAL_DIFF / IDENTICAL_TO_LEGACY |

- **TW-2.1 算法与性能观测 (AC-13, AC-14, AC-16, AC-17)**：扩展已有IndexStore fake注入固定随机种子和now，断言各阶段读取总量（含重复）、每层名额、pipeline批宽和零请求重建；覆盖品质齐全、SSR全0、仅高品质、缺低品质、全空、远层海量车、首末层、脏索引；近层高品质为空且低品质全部被过滤时，逐阶段断言R=(3-s)×H保留量，确保远阶段非空SR/SSR键仍获得读取名额。另以真实大ds样本记录读取字节/反序列化/耗时，不用内存fake宣称线上压测通过。
- **TW-2.2 缓存与授权协议验证 (AC-13, AC-15)**：CARAVAN_GET_OPPONENTS→CARAVAN_ROB_OPPONENT，覆盖未展示候选不能攻击、再次刷新替换、空刷新清空、600秒与30秒边界、补查不延期、层/军团/配置变化。冷读玩家Mongo与Redis witness组合验证旧白名单不可复活，同秒刷新也拒绝旧列表；候选过期但车仍在途时展示白名单仍可攻击。候选缓存、DAO必要业务写、witness故障不得成功下发；真实DAO门面注入首次Redis返回false、节流未到点（不写Mongo）、严格大于120秒到点的Mongo返回false、失败后lastToDB=0及下次重试成功。另注入仅末次lastToDB缓存元数据写失败：DAO应告警返回true，witness成功则刷新成功且名单一致；witness随后写失败则刷新失败、无有效witness不能攻击，不撤销已保存白名单业务模型。冷读/witness组合仍不得错误授权。另以ObjectUtils.toJSONString及JSONObject.parseObject实走Redis序列化，成功写后丢弃原对象并经DAO从真实Redis重新加载，lastToDB必须非0且同值，JSON仅有lastToDB、无ltdb；覆盖旧JSON缺字段默认0、成功后反复冷读Redis并两参保存不逐次写Mongo，以及时间差119/120/121秒（严格>120才写Mongo）。Mongo必须使用项目实际Spring MappingMongoConverter验证Entry.model.lastToDB唯一键、有字段/缺字段往返，并使用真实Mapper保存及findFresh读回至少一例；FakeCaravanPlayerMapper或Probe中的FastJSON复制仅能证明测试快照，不能作为Mongo字段映射证据。禁止测试在JSON反序列化后手工setLastToDB补值。保留失败0可重试、末次元数据失败true与TW-2.5正式START成功只计一次的全链验证，并断言相关正式协议响应不新增lastToDB/ltdb。
- **TW-2.3 业务索引生命周期与丢失取舍 (AC-18, AC-19)**：正式START_ESCORT、ROB、GET_INFO、CLAIM_REWARD及删号验证旧桶与最多2个iv入退池；同军团/个人冷却不影响另一玩家。注入成功业务后的add/remove异常，断言正常业务成功、次数只计一次、存档与快照不回退并有操作/carId/iv错误日志；删除失败留下的过期/掠满/关闭/删号车仍不展示，攻击在既有车锁内拒绝。无发布进度的合法enabled=1直接可刷；空索引/局部及整批丢失可少/空展示，保持白名单/witness提交规则且没有任何扫描调用。新发车自然进入实际索引，漏写旧车不会凭刷新补入。新iv启用不迁移旧车，旧候选失效且sp/ds/bid/rev不变。保留配置正式40层与旧5层不混用、最多2iv及同iv只写一次测试。候选含多个过期DELETING时仍不调用recoverExpiredDeleting/findPersonalCarsByOwner/逐owner MySQL、不投递任务、不删共享索引。删除后台分页/轮次/READY/巡检间隔用例，以无任务注册、无扫描接口、无维护门槛及真实协议丢失场景覆盖替代；读取Redis/Mongo失败仍5001，不得混同正常空索引。
- **TW-2.4 表征保护 (BR-5, AC-18)**：保留TW-1.8竞技场/星际争霸旧PVP金样及既有押镖发车快照、品质生成、领奖重置、跨天不先查询直接掠夺。refresh-baseline-test.log的30/30是本轮改造前证据，实施后须重跑并增加本轮测试。此节只提供验证输入，不代替完整05计划。

- **TW-2.5 既有发车保存语义保护 (BR-4, AC-1)**：通过正式CARAVAN_START_ESCORT，从可发车槽位与已知todayEscortCount发车；仅令CaravanPlayerDao中首次Redis业务写及Mongo业务写均成功后的最后一次lastToDB缓存元数据回写返回false。断言协议成功、车辆保持RUNNING、槽位仍绑定该车、todayEscortCount只增加1，分别读取Redis玩家模型与CaravanPlayerDao.findFresh的Mongo模型确认业务计数一致，车未回退PREP且未触发失败删除/回滚。内存及已成功首次写入的Redis保留可重试lastToDB=0，允许Mongo记录成功时间，时间元数据差异不视为业务不一致；后续两参保存只做幂等持久化、不重复增加次数。另保留必要Redis/Mongo业务写失败仍false的既有保护测试，不扩大其他奖励/状态补偿范围。

本轮技术选择均基于已批准需求，暂无新增业务待裁决项；不调整品质生成率与40层边界，不引入通用迁移系统。


---

## 配置加载设计补充（2026-10-13 用户批准，审查修订R2）

本节收拢现行配置加载语义；刷新算法、每日计次、lastToDB业务成功保护及既有条款ID保留。不改变30候选/600秒/12展示或旧目录兼容；启用与取消扫描按DC-2.9，无发布批次。

- **DC-2.11 原始业务值与控制元数据分离 (BR-5, AC-18, AC-19)**：新增StrictExcelRecord注解，仅XLSCaravanGuardMatch/PowerBucket启用。必需表头与单元格必填是两套检查：CtrlCol/Keyword列必须存在但普通行值可空，Begin不是终止，Over必须在任何业务转换前结束sheet；现行匹配业务字段全部必填；仅CtrlCol/Keyword控制单元格允许空。int/long以XSSF原始十进制或文本通过BigDecimal精确转换，拒小数非整数、溢出及公式等非法类型，不经旧double/intValue；ID先判重复再入Map。strict分支异常不System.exit，启动外层维持原失败政策，热更拒绝并继续服务。下文列明两VO完整requiredColumns/allowBlankCells及算法。其余VO继续原转换规则，不改源40层Over或旧页内容规避。

- **DC-2.12 阶段化候选检查与发布 (BR-5, AC-18, AC-19)**：新match页存在才声明本目录配置新匹配。缺match页（包括guard只有旧四页、目录无guard或历史power单独存在）为LEGACY_UNAVAILABLE，启动先识别并跳过两新VO，不能因sheet4越界或缺新依赖而退出，也不生成enabled=0。match页存在但配置不全或非法不得降级未配置。串行加载全部结束/线程池join后才检查本次同版本依赖；默认首次先收齐本次rule/bucket/quality及可用516候选再检查，不要求另一新表已先发布。新表热更全部候选校验先于任何本次既有容器发布，非法新表保留有效rule/bucket/quality及默认路径原四页。无rule时允许显式power热更独立校验后存为未启用引用，供随后guard热更首次建立完整规则；有rule时power也必须验完整同版依赖。已有有效rule后的缺页/坏页热更不得隐式关闭。ExcelData monitor串行同版热更与新上下文capture，default使用功能私有monitor；不做跨文件事务，不重构旧页自身失败政策。完整状态表与初始化顺序见下文。

- **DC-2.13 旧选源保护与新依赖隔离 (BR-5, AC-18, AC-19)**：禁止给XLSCaravanGuardQualityRate/Quality/Store/StoreSon新增ExcelBeanInfo注册，四个旧Getter及其原getMap/fallback/cache路径原文保持，enabled与新增配置均不得改变原概率、时长、奖励库来源。ExcelData仅新增无ExcelBeanInfo的caravanMatchQualityMap，作为同版本新匹配品质依赖的唯一加载容器；由match路径从同一workbook sheet1用原XLSCaravanGuardQuality解析填充，不复制已注册Map、不供旧Getter查询。多版本不新增四旧页setter；default保留其原容器。新Getter和resolve直接捕获同resolved ExcelData的rule/bucket/专用品质/516原引用，避开旧getMap和系统参数二级cache，不改全局cache。明确目录名用getExcelInfo，客户端版本用getExcelData既有选版，不跨版或escort/default补洞。loaded只跳过明确无rule的未配置/仅桶预加载目录，不能吞已声明而非法配置。旧调用保留原上下文，新调用取新引用，已发布新Map只读且生产不得回写VO。具体接口见下文。

- **DR-3.4 opt-in修复和旧业务保护边界 (BR-5, AC-18, AC-19)**：仅修已证实的原值丢失、Over先后顺序、候选发布缺口；旧数值转换与旧配置选源分别受保护。没有三文件事务、全局snapshot/cache重写、请求读xlsx、影子业务配置Map或新运维入口。LEGACY_UNAVAILABLE不等于有效enabled=0，更不授予新模式使用权限。新match存在时非法依赖必须失败；enabled/516跨文件中间状态沿用原启用点拒绝规则，不新增业务批准门禁。

- **TW-2.6 真实配置、选源和启动状态证据 (AC-18, AC-19)**：新增真实xlsx测试TC-CARAVAN-CONFIG-RAW/CONTROL/HOT-REJECT/HOT-ACCEPT/VERSIONS/CONCURRENT/STARTUP-STATES、TC-EXCEL-LEGACY-PARSING、TC-CARAVAN-CONFIG-LEGACY-SOURCE。覆盖普通空CtrlCol/Keyword及Begin/Over与缺业务字段的正反对照；真实40层末Over、合法long和越界；正式loadFileByVersion非法零发布、合法新旧引用与双版本；无三文件default、历史四页+power、声明match但缺power或非法、首次完整候选及串/并行不同顺序。旧选源表征故意让default与版本概率/奖励/时长不同，在enabled=0和cache预热前后核对旧Getter，并绑定正式PREPARE_CAR/REFRESH_QUALITY/START_ESCORT及Mongo冷读，不能以解析单测替代旧业务表征。以下提供完整测试输入，具体载体与05元数据由QA/controller同步，不依赖临时proposal才能执行；保留并重跑原PVP/刷新/M4金样和Task2生命周期。

### 加载器八维差分与保护

| 维度/切面 | 新严格配置 | 旧行为保护 |
|---|---|---|
| 前置条件/INIT | match声明后才进入完整新配置检查；末尾join后验依赖 | 无match的旧/default目录不因新增检查退出，sheet4反射加载被前置跳过 |
| 查询展示/QUERY | 新上下文直接同版ExcelData原引用 | 四旧Getter选源/fallback/cache原文不改，不改变概率奖励 |
| 通用校验/VALIDATE | 表头、业务值、控制元数据分开检查 | 未标注VO保留原转换，CtrlCol/Keyword原可空语义保留 |
| 业务变更/MUTATE | 候选通过后才发布新引用 | 新表非法时旧来源/默认旧四页不被改写 |
| 发奖与持久化/PERSIST | 新加载无Redis/Mongo写入 | 正式旧业务表征冷读确认费用/计数/奖励配置选择未漂移 |
| 周期与生命周期/RESET | 仅新rv/iv变化沿用现有候选失效 | 无新增跨天、概率或奖励规则，旧VO不被清空复用 |
| 转换与输出/SERIALIZE | 原始整数精确保留，无客户端新增字段 | 旧数值/公式规则、原协议外形不变 |
| 失败补偿/COMPENSATE | 新非法候选零发布，已有上下文稳定 | 不新增回滚状态机或追溯重构旧Excel错误策略 |
## 拟新增或修改接口

| 接口/文件 | 准确职责 |
|---|---|
| common/extend/StrictExcelRecord.java | 新运行期TYPE注解requiredColumns/allowBlankCells，只有两新VO标注，无插件发现框架。 |
| ExcelX2Bean#loadRecords / loadStrictRecords(Class,String,int) | 注解命中进入严格分支，返回临时候选Map；未标注继续原转换。重复同workbook解析页签前清实例headerMap，不改旧getCellFormatValue/setValue。 |
| 两新VO | int/long/String/JSONArray字段不变，业务checkInitData保持；标注精确表头与可空字段。 |
| ExcelData.caravanMatchQualityMap | 新的无ExcelBeanInfo同版品质依赖Map，类型Map<Integer,XLSCaravanGuardQuality>，仅新配置检查/resolve访问。不注册旧四页、不复制已有容器、不绕旧Getter改变选源。 |
| ExcelInfo#initCaravanMatchPresence() | 启动字段加载前只读本目录guard workbook是否有sheetIndex4；无文件或无第5页为LEGACY_UNAVAILABLE，存在第5页则必须按严格规则检查，不以空页/坏表头降级。 |
| ExcelInfo#initOneExcelData | 若两新注解VO且无match页则直接跳过，避免旧四页文件访问sheet4越界；若声明新功能，rule分支同workbook加载rule和依赖quality，power按原注解索引严格加载。此阶段只作单表检查，不要求另一新表已加载。 |
| ExcelInfo#checkExcelDataDependent | 串行init全部结束或线程池join后，按状态表进行本版本完整检查；default同样分类而非一律完整检查。 |
| ExcelInfo#loadExcelData / loadCaravanMatchWorkbook(String) | 同版本以excelData monitor串行加载/发布。受控两文件先候选校验再setter；新规则热更从同一workbook读rule+quality，power使用同版已发布依赖；原旧页解析自身失败政策不重构。 |
| XLSDataManager#checkCaravanMatchConfig | 纯方法，明确传rule/bucket/quality/516及版本，不按别的Getter补依赖，不读Redis。无match时不调用完整检查；独立power预加载只作桶表检查。 |
| 新两个XLSDataManager Getter | 实际目录名default_version/v...用getExcelInfo精确取ExcelData；客户端内容版本用getExcelData的现有选择。新字段直读，拒绝escort/default补洞，不经过getMap cache。 |
| XLSDataManager#resolveCaravanMatchConfig(String) | 在实际ExcelData monitor内捕获rule/buckets/caravanMatchQualityMap/516原引用，调用CaravanMatchConfig.fromLoaded纯检查/构造；默认模式用功能私有monitor捕获既有默认容器。 |
| CaravanMatchConfig#resolve / fromLoaded / loaded | resolve委托上项；fromLoaded无文件I/O。loaded跳过明确无match规则的LEGACY_UNAVAILABLE目录和仅显式预加载power的目录，其他已声明而非法配置不得静默跳过；已有最多2iv检查不变。 |
| XLSDataManager#loadCaravanXLSData | 默认首次加载先识别match存在性，收集本次完整rule/bucket/quality以及若存在的game_base_param候选后校验，再发布。缺match时跳过两新表和新完整检查，原旧表加载逻辑保持现状；重复加载不得把已有有效新配置删除为“未配置”。 |

## 严格表头和数值规则

Match requiredColumns（规范化名称）：id, CtrlCol, Keyword, enabled, candidate_count, candidate_ttl, display_count, quality_ids, display_min, display_max, reserve_count, distance_weight, expand_radius, read_budget, refill_interval, sample_window, sample_rounds。allowBlankCells为CtrlCol, Keyword。

Power requiredColumns：id, CtrlCol, Keyword, power_min, power_max。allowBlankCells为CtrlCol, Keyword。

表头按原#与!规则规范化；数组仍由#[]列接入。CtrlCol/Keyword是控制元数据，Keyword不参与VO业务赋值，也不用于免除业务字段校验。CtrlCol为Over（现有忽略大小写语义）时立即结束sheet，不创建VO/解析id、long或数组；Begin/空CtrlCol/空Keyword的普通行继续业务检查。

业务必填单元格缺失/BLANK/空白拒绝。不再声明或读取发布轮次列。numeric读取XSSF原始十进制，文本读取原字符串，用BigDecimal.intValueExact/longValueExact；拒绝小数非整数、溢出、NaN/Infinity、布尔、错误、公式，允许数学整数1.0。数组必须是完整JSON数组，不补括号，元素使用VO精确整数检查。正int ID先拒重复再入Map；checkInitData=false抛带源文件、sheet、行、列、原值的异常，不在严格解析器System.exit。全空尾行可结束，中间空行后仍有业务行则拒绝。未标注VO规则不变。

## 启动与热更状态表

| 状态 | 启动处理 | 热更/新模式 |
|---|---|---|
| 无match页，无power | LEGACY_UNAVAILABLE：跳过两新VO和新依赖检查，允许目录继续旧加载；不要求新规则的quality/516 | 新Getter无rule；resolve新模式失败，loaded跳过；不生成enabled=0，不跨版补洞。 |
| 无match页，存在历史power文件 | 同上；启动不主动消费/校验这个历史文件作为新模式配置 | 显式power热更可严格验证桶独立范围/连续性后保存为未启用桶引用，不制造rule；随后显式guard热更才可建立完整规则。 |
| match页存在，power缺失/空/非法 | 已声明但不完整/非法，完成字段阶段后（单表原始错误可更早）拒绝新配置并沿用启动外层失败政策 | 新rule热更若无同版已发布power则拒绝，旧引用不变；可先显式加载power再加载rule。 |
| match与power完整，enabled=0 | 完整候选校验，允许旧516=15；516要求仅按原DC-2.8条件应用，不添加新业务前置；新索引只随正常业务同步维护 | 严格检查通过后发布，旧匹配仍使用原旧Getter来源。 |
| 完整enabled=1 | 除强校验外，同版516必须12；不访问Redis进度 | 合法配置直接启用，索引缺失按实际少/空展示；非法依赖不发布。 |
| 存在match页但表头/行坏，或已有有效rule后文件删除match页 | 不得把坏页解释成LEGACY_UNAVAILABLE；初次启动声明配置错误 | 热更拒绝并保留旧rule/bucket/quality；不降级或隐式关闭。 |

串/并行初始化顺序：存在性判断在init字段循环之前完成；没有match时新VO直接跳过；有match时每个字段独立填候选/新启动容器，rule路径同时填专用quality；跨表检查必须在整个串行循环后或线程池join后，不在每个initOneExcelData里拿尚未加载的兄弟表做完整检查。新启动实例尚未对请求发布，因此其临时填充不等于热更发布。默认首次加载先收齐本次候选，不能依赖上次静态容器或要求另一个新表先发布。

热更不增加多文件事务：本次guard只发布新rule+专用品质依赖，多版本不新增任何旧四页setter；默认loader本来会加载旧四页，必须在任何旧容器写入之前验证本次新候选。power独立预加载在没有rule时只允许桶表自洽，明确不可启用；有rule后要验证完整当前依赖。两个文件的并发热更由同版monitor串行。重读已打开workbook内的数据，不先预检磁盘再重开另一份文件。若解析移到锁外，必须发布前在锁内重新验证当前依赖。

新Map只读发布，生产不修改其中VO；一个调用保留旧引用，下次capture取新引用，无clear旧新表Map。捕获短锁内无文件/Redis/Mongo I/O；配置管理加载本身持锁解析会短暂阻塞同版本capture，需记录耗时。旧四Getter、旧Map缓存与默认fallback完全不改；新resolve直接取专用品质和516字段，避开旧二级cache。没有全局cache清理。

## 文件边界与新增测试

新增StrictExcelRecord.java；修改ExcelX2Bean、ExcelInfo、ExcelData、XLSDataManager、两新VO、CaravanMatchConfig。无需修改MultipleDataManager/GameXLSDataUtil/JSP。正式原四页数据顺序/40层边界/旧5层/Over行不改。

| TC | 必须走的入口和断言 |
|---|---|
| TC-CARAVAN-CONFIG-RAW | 真实临时xlsx经loadRecords：首列小数、空业务字段/缺列、重复ID、int/long越界、数组非法拒绝；普通空CtrlCol/Keyword与Begin合法。 |
| TC-CARAVAN-CONFIG-CONTROL | 真实40层Over空long成功且count40，普通空控制列合法；旧5层仍5；合法超过int的long/文本Long.MAX_VALUE精确保留。 |
| TC-CARAVAN-CONFIG-HOT-REJECT | 正式loadFileByVersion；非法rule/依赖不改旧rule/quality/bucket identity和iv/rv；默认同workbook旧四页内容也不变。多版本旧四Getter值始终来自原fallback。 |
| TC-CARAVAN-CONFIG-HOT-ACCEPT | 缓存预热前后合法热更取新Map/新rv，旧context维持旧值；边界变化产生新iv；没有clear旧引用。 |
| TC-CARAVAN-CONFIG-VERSIONS | 两真实版本+default，目录名/客户端选版按现行规则，new resolve同版，无跨版本/escort回退；品质与516直接取实际容器。 |
| TC-CARAVAN-CONFIG-CONCURRENT | latch控制同版rule/power/capture，发布串行、旧新上下文稳定，异版本不串static版本。 |
| TC-EXCEL-LEGACY-PARSING | 旧四页/escort未标注VO的数值与公式规则不被接管；同workbook多页解析无header残留。 |
| TC-CARAVAN-CONFIG-LEGACY-SOURCE | default与版本文件故意不同概率/奖励/时长；enabled=0且cache预热前后，四旧Getter仍原来源。绑定正式PREPARE_CAR/REFRESH_QUALITY/START_ESCORT表征，核对返回品质/费用、实际奖励配置选择与Mongo冷读状态。不能用纯解析测试代替业务表征。 |
| TC-CARAVAN-CONFIG-STARTUP-STATES | 无三文件default、只有旧四页guard、有历史power但无match、完整disabled/enabled、声明match而缺power/非法；串行/线程池和不同字段顺序结果相同。默认首次同时候选后检查。无match页不读sheet4、不退出、不制造rule；loaded跳过明确未配置目录而不吞非法已声明配置。 |

以上用例新增到05元数据后由controller/QA SyncCoverage，绑定新入口、variantKeys、8切面及不变量；重跑Task1金样和Task2生命周期。原PVP/刷新/M4正式表征和冷读断言保留。


---

## 旧四页在线冷启动现行契约

本节保留既有旧四页冷启动实现契约。依据quality-version-triage.md的真实PREP30009及独立JVM复现形成，范围仅是已批准BR-3/BR-4的旧配置可访问性，不调整概率、保底、奖励、时长、协议或存储；本轮不继续清理该兼容逻辑。

**精确覆盖范围**：DC-2.13的“四旧Getter原文保持”仅允许下文空版本短路；“旧来源不变”补充为已有global原源保持、真冷启动按下文无歧义规则建立global。四VO仍不新增ExcelBeanInfo，ExcelData仍不新增旧四页setter/长驻副本，新匹配专用quality不供奖励查询。DC-2.10的生产边界仅新增XLSDataManager在线启动挂接与ExcelInfo功能专用启动读取方法；旧业务奖励链不重构。原“无需修改MultipleDataManager”、新match/power选版与非法热更零发布等约束继续成立。本节明确替代原文对应的绝对限制，其余旧条款、状态表和测试输入不变。

- **DC-2.14 在线旧四页唯一global源建立 (BR-3, BR-4, BR-4.1, AC-1)**：仅在`XLSDataManager#loadStaticData` online分支、`MultipleDataManager.init`全部完成之后、对外服务可用之前，调用功能私有`initializeCaravanLegacyGlobal(MultipleDataManager)`。若原四静态Map已经全部非空且通过四表自身/关联检查，保持原Map identity、值与来源，不用版本目录替换；任一非空但组合不完整/非法则初始化失败，不能清空后换源。真正四Map全空时，只遍历此manager的`getVersions()`与对应`getExcelInfo(directory)`，由该ExcelInfo的`readCaravanLegacyCandidate()`从自己已管理目录的`caravan_guard.xlsx`一次打开workbook读取sheet0..3。不存在guard文件的目录不是候选；存在但少于四页、空页、VO解析或跨表关联失败是配置错误，不能跳过后选另一目录。候选收齐校验前不写任何原静态Map；本次不调用完整`loadXLSData/loadCaravanXLSData`，不重写params/item/escort/match，不读取部署树之外的classpath资源或另拼selected版本作为备用。
  - 全部已管理目录无guard时保留`LEGACY_UNAVAILABLE`，允许与本玩法无关的服务启动；旧入口继续原30009，不伪造enabled=0或默认奖励。至少一个合法候选时，**所有存在guard的候选四表业务语义必须完全相同**；不同则抛配置冲突异常，列明目录和差异表/行ID，沿用`loadStaticData`既有启动失败政策，不能仅告警后选最高/最低/玩家版本。若同源集合中含default_version，用其候选作为来源标识；否则按目录名String字典序最小者标识。此排序仅在已经证明语义相同时选择审计标签，不决定数值。单一selected目录是合法无歧义来源，不把其目录名写死进代码。
  - 四表语义比较按行ID排序，比较rate的id/weight数组、quality的id/qualityName/randomNum/storeId1/storeId2、store与storeSon的id/Type/content；content的JSON对象键排序但数组顺序保留，JSON数值按数学值规范化。忽略CtrlCol/Keyword、注释、xlsx样式、transient解析cache；不忽略奖励type/uid/num/numRob/quality、子库条目id/权重或固定条目顺序。采用确定性规范化值直接相等比较，SHA只作日志摘要，不以文件二进制SHA或Map迭代顺序判断业务相等。比较用的临时候选处理完成即释放，不保留每版本业务影子Map。
  - 在功能私有monitor内一次性提交四Map，且必须在任何玩法请求/后台任务获准执行之前完成；复用原静态Map容器，在首次启动提交阶段填充，服务开放后禁止clear/putAll。失败时四Map内容与来源标记均保持调用前状态。`checkCaravanLegacyTables`仅提取复用现行`checkCaravanConfig(四Map)`中四表存在/品质行/库引用/子条目ID等校验，完整check仍委托它再执行原GameBaseParam检查；不得在在线初始化期间借用尚未切online模式的全局GameBaseParam缓存来替代四表校验。该方法不读Redis/Mongo、不补数值、不修改旧解析器规则。

- **DC-2.15 旧全局读取与热更边界 (BR-3, BR-4, BR-6, BR-8, AC-1, AC-6)**：四个`getXLSCaravanGuard{QualityRate,Quality,Store,StoreSon}Map`仅对null/空白contentVersion直接返回原global Map，避免`getTransVersion`空版本越界后再fallback；这是已证实结果等价的局部短路。非空版本保留原getMap/fallback/cache路径，不注册四VO、不改MultipleDataManager容错/选版/全局cache；单版本读取仍返回相同原Map。generator全部既有签名及ProductionCommandRuntime、ROB、CLAIM、展示调用不改，不能把攻击者/查看者版本当目标货物来源。
  - 在线global四表按进程启动冻结，`enabled=0/1`、不同player.contentVersion、新match/quality专用依赖及任何正式guard/power热更均不得改变它。合法match/power热更继续原同版本候选校验与发布；非法新匹配仍零发布。在线guard热更仅发布原已批准的match+专用品质依赖，旧四页不会因同文件热更同步生效；加载返回/日志须明确“旧四页为启动快照，变更需重启”，不能宣称已动态更新旧奖励。不为识别未应用旧页变更增加旧解析器热更路径。
  - `loadCaravanXLSData()`在已有在线global初始化完成后不得重写四表（现有正式在线热更不经过该方法；误调用应明确拒绝），避免公开静态入口破坏冻结。单版本原加载/热更逻辑保留；不得以反射或测试预加载作为正式在线初始化。旧四页有意改值属于后续配置发布，不包含本次交付；若未来需生效，须统一可共存目录的四表语义并重启。由于车辆仅保存库ID/子条目ID且没有PREP配置版本，**现有在途/待领取/旧货物尚需动态解引用时，不承诺跨重启改变这些ID含义或数量安全**；此类改值需另行评审维护窗口/兼容策略，不借本修复实现版本迁移。本次部署四页数值必须与既有策划源一致，并在滚动部署节点间使用同语义配置。

- **DC-2.16 旧业务链零数值差异与交付范围 (BR-3, BR-4.1, BR-6, BR-7, BR-8, AC-1, AC-6)**：只恢复四表来源，保留`rollQuality`刷新次数映射/轮盘算法、随机与固定库展开、`getStoreSonEntry`及`flattenRewards`的type/uid/quality/numRob解引用，保留原品质保底与奖励发放网关。`ProductionCommandRuntime#hasQualityWeights`的旧escort兼容、`escortDurationSeconds(int)`的escort表/默认时长、费用/槽位/旧桶/每日次数等均不顺手改源。本轮新匹配quality仍独立按resolved版本读取，不因global源补齐取消它的版本隔离。公会当前为既有占位/共享模型，未发现另一个生产品质抽取入口，不新增公会发车；未来调用共享generator仍取同global。车身ds/orw/rrw/rws及协议字段不变，无新增配置字段、运维入口、持久化字段或迁移。

- **TW-2.7 真实冷启动与全链同源回归 (BR-3, BR-4, BR-6, BR-8, AC-1, AC-6, AC-18, AC-19)**：必须增加独立fresh JVM的正式`loadStaticData` online路径测试，初始四Map为空且不得先调用旧loader或setXlsDataManagerForTest/反射注入。使用真实临时部署树，经MultipleDataManager真实目录加载，覆盖selected-only/default无guard、全部无guard、default+两版本语义一致、概率/奖励/数组顺序任一不同、缺旧页/空页/坏引用、已有global保源与部分global拒绝；断言源目录/四Map值与identity、成功旧入口可用，失败启动非0且未提交四表。已有global保源测试可独立用single正式loader作Arrange，但不得与fresh online成功证据混为一谈。单版本对照保持原表征。
  - 源比较测试必须将xlsx样式/JSON对象键顺序差异与业务字段/数组顺序差异分开；前者通过，后者拒绝。正式合法match热更前后、enabled0/1及cache冷/热核对旧四Map identity和值不变；非法match热更保留新旧有效引用。另以只改旧四页的guard热更证明不会应用，日志说明需重启；fresh重启后才执行新候选一致性判定，不能在当前进程手工清空全局Map模拟重启。
  - 正式PREPARE_CAR→REFRESH_QUALITY→START_ESCORT→ROB→CLAIM，加GET_TARGET_DETAIL/旧originalRewards缺失兼容，按原协议驱动并真实Mongo冷重载，断言生成与扣除/结算的库ID、subId、type/uid/quality/numRob对应同源，费用/保底/次数/时长不变，含不先查询直接写。源身份从加载证据核对，不能以某次随机刚好相同证明概率一致。保留原232用例、旧PVP/刷新/M4、四资格场景与隔离路径B的完整journey；JVM诊断探针不是QA通过证据。controller/QA将本节投影到05元数据并SyncCoverage，同时更新04的INIT/QUERY/VALIDATE/MUTATE/COMPENSATE加载切面与已有入口追踪，不另建协议。

本轮不新增待裁决业务决策；设计机器审查与正式门禁由controller处理。本草稿仅供本轮审查，未编辑正式01/06或生产/测试文件。

