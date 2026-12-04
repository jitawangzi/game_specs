# CrossMine 设计契约（cross-mine-v1）

- **Feature**: `CrossMine`
- **TaskId**: `cross-mine-v1`（T4）
- **需求基线**: `.ai-workspace/specs/features/CrossMine/01_server_rules.md`（`BR-01`~`BR-06`、`EX-01`~`EX-05`、`AC-01`~`AC-04`）与 `00_brainstorm_scratchpad.md`
- **影响基线**: `.ai-workspace/specs/features/CrossMine/04_change_impact.json`
- **工程红线**:
  1. 严格遵守 `.ai-workspace/context/coding-style.md`：禁止静态导入（`import static`）；时间统一 `DateUtil.currentTimeMillis()` / `DateUtil.getDay()`；随机统一 `cn.game.util.Rnd`；异常日志带 `playerId`/`uid` 与 `Throwable`；中文注释为主；严禁绕过 `PlayerHelper` 直接改资源模块或裸写持久化；防卫性跨天与写前状态收敛。
  2. 严格遵守 `.ai-workspace/context/proto-rules.md`：Proto3 消息 `[Module][Action]Request/Response_[HexId]` 且 `RespId = ReqId + 1`（十六进制小写后缀对齐 `HexUtil.toHexString`）；禁止对客户端暴露裸 `map`；显式奖励返回 `repeated RewardInfo` 时 `PlayerHelper.addResources(..., false)`；资源扣除走隐式 `GoodsUpdatePush_55003501`。
  3. 严格遵守 `.ai-workspace/context/config-rules.md`：新增配置表规范建模、`int[][]` 使用 `;` 与 `|`、启动阶段与热重载执行全表结构与跨表引用校验；禁止向生成类 `*Config` / `*Manager` 注入业务状态或校验代码。
  4. 零侵入与防死锁约束：严禁修改 `core/VirtualServerRegistry` 与 ZK 节点结构；严禁 `CrossServer -> GameServer` 反向同步 RPC（`EX-04`）；严禁降级 `LoadBalancer` 导致跨节点分裂写（`EX-05`）。

---

## 1. 号段分配与一表双类双桶注册（DC-01 ~ DC-02）

- **DC-01 [BR-01, AC-01] 显式号段分配与既有跨服活动隔离**：

| 载体文件 | 本次分配（`CrossMine`） | 说明与约束 |
|---|---|---|
| `protocol/src/main/java/cn/game/protocol/generated/enume/ActivityTypeEnum.java` | `CrossMine(19, "CrossMine", "跨服矿脉争夺")` | 紧接 `CrossWorldBoss(17)`、`CrossGuildWar(18)` |
| `game/src/main/resources/xml/Activity.xml`（同步 `protocol/src/main/resources/xml/Activity.xml`） | `ID="53"`, `type="19"` | 紧接 `ID=51`、`ID=52`；`FuncOpen.xml` 无 `53` |
| `protocol/src/main/proto/ActivityMsg.proto`（模块 `0x11`） | 启用 `11000601 ~ 1100060c`；预留 `1100060d ~ 11000620` | 紧接 `CrossGuildWar(11000501~1100050c)` |
| `game/src/main/resources/xml/Mail.xml`（同步 `protocol/src/main/resources/xml/Mail.xml`） | `ID="46"` | 紧接 `ID=44`、`ID=45` |
| `protocol/src/main/java/cn/game/protocol/manual/OpType.java` | `CrossMine(312, "跨服矿脉争夺")` | 紧接 `CrossGuildWar(311)` |
| `protocol/src/main/java/cn/game/protocol/manual/ErrorMsgEnum.java` | `461 ~ 465`（`cross_mine_node_invalid`、`cross_mine_already_owner`、`cross_mine_protected`、`cross_mine_not_owner`、`cross_mine_no_pending_reward`） | `460` 保持预留注释不动，紧接其后分配 `461~465` |
| 新增静态表 `ActivityCrossMine` | `ID="53"` | `ActivityCrossMine.xml` + `Config` + `Manager` |
| `ModuleAcceptanceEngine` 套件注册 | `MODULE_ID = 0x1153`（`4435`），`MODULE_KEY = "crossMine"` | 避开 `0x11`（`CrossWorldBoss`）与 `0x1152`（`CrossGuildWar`）；内联注册 `0x11` `ActivityHandler` |

- **DC-02 [BR-01, AC-01] 双端实现类自动注册与完整 XML 配置行**：
  - Cross 侧：`cn.game.games.net.cross.activity.impl.CrossMineActivity extends CrossActivityBase`，标注 `@ActivityType(type = ActivityTypeEnum.CrossMine)`；
  - Game 侧：`cn.game.games.net.game.module.activity.impl.player.CrossMinePlayerActivity extends PlayerActivityBase`，标注 `@ActivityType(type = ActivityTypeEnum.CrossMine)`；
  - `Activity.xml` 精确配置行（双路径 `game/src/main/resources/xml/Activity.xml` 与 `protocol/src/main/resources/xml/Activity.xml` 同步）：
    ```xml
    <!-- 跨服矿脉争夺（ID=53，type=19） -->
    <Activity ID="53" IconPath="Texture/Lobby/main_icon_crossmine" destroyCron="" destroyDuration="0" destroyDurationType="0"
        destroyTime="2031-01-02 23:59:59" disable="false" endCron="" endDuration="0" endDurationType="0"
        endTime="2030-12-31 23:59:59" isCross="true" isMultiplayer="true" isServerOnly="false" levelLimit="10"
        openParam="0" openType="0" period="0" resetType="0" rewards="" startCron=""
        startTime="2026-01-01 00:00:00" type="19" viewCron="" viewTime="2026-01-01 00:00:00"/>
    ```
  - `Mail.xml` 精确配置行（双路径 `game/src/main/resources/xml/Mail.xml` 与 `protocol/src/main/resources/xml/Mail.xml` 同步；文案同时兼容矿脉产出结算、被抢保底与排行终榜结算）：
    ```xml
    <!-- 跨服矿脉争夺收益与排行结算邮件模板（ID=46） -->
    <Mail Content="仙主好，您于跨服矿脉争夺中获得以下矿脉产出或排名结算奖励，祝您游戏愉快！" Expiration="604800" ID="46" Reward="" Type="2" link=""/>
    ```

---

## 2. 客户端 Protobuf 协议与字段核对（DC-03）

- **DC-03 [BR-06, AC-02] `ActivityMsg.proto` 完整定义（`11000601 ~ 1100060c`）**：
  - 静态配置原则：`CrossMineNodeInfo` **严禁**下发 `quality`、`name`、`guardPower`、`outputPerMinute` 等静态配表字段，仅传 `mineId` 与动态占领态（客户端凭 `mineId` 查 `ActivityCrossMine` 表）；
  - 6 个 `ActivityHandler` 分发方法名（对齐 `ClassGenerator#getReqMethod`）：`crossMineInfo`、`crossMineChallenge`、`crossMineClaim`、`crossMineBuyCount`、`crossMineBattleLog`、`crossMineRank`。
  ```protobuf
  // ================================== 跨服矿脉争夺 (11000601~11000620) ==================================

  // 矿脉节点动态状态（静态属性由客户端按 mineId 查 ActivityCrossMine 表）
  message CrossMineNodeInfo {
    int32 mineId = 1;           // 矿脉节点 ID
    int64 ownerPlayerId = 2;    // 当前占领者玩家 ID（0 表示无主）
    string ownerName = 3;       // 当前占领者昵称
    string ownerServerId = 4;   // 当前占领者逻辑区服 ID
    int64 ownerPower = 5;       // 当前占领者战力快照
    int64 occupyTime = 6;       // 占领开始时间戳（毫秒）
    int64 lastSettleTime = 7;   // 上次结算时间戳（毫秒）
    int64 protectEndTime = 8;   // 保护期截止时间戳（毫秒）
    int64 pendingOutput = 9;    // 当前尚未收获的已累积产出数量（仅展示参考）
  }

  // 矿脉战报条目
  message CrossMineBattleLogEntry {
    int64 time = 1;             // 战斗时间戳（毫秒）
    int32 mineId = 2;           // 矿脉 ID
    int64 attackerId = 3;       // 攻方玩家 ID
    string attackerName = 4;    // 攻方昵称
    int64 defenderId = 5;       // 守方玩家 ID（0 表示守军）
    string defenderName = 6;    // 守方昵称
    bool success = 7;           // 攻方是否抢占成功
    int64 plunderAmount = 8;    // 攻方本次掠夺数量
  }

  // 矿脉采集积分排行条目
  message CrossMineRankEntry {
    int32 rank = 1;             // 排名（从 1 开始）
    int64 playerId = 2;         // 玩家 ID
    string playerName = 3;      // 玩家昵称
    string serverId = 4;        // 所属逻辑区服 ID
    int64 score = 5;            // 本期累计采集积分
  }

  // 1. 查询跨服矿脉争夺详情
  message ActivityCrossMineInfoRequest_11000601 {
    int32 activityId = 1;       // 活动 ID（默认 53）
  }

  message ActivityCrossMineInfoResponse_11000602 {
    int32 activityId = 1;               // 活动 ID
    string scopeKey = 2;                // 所属战区键
    int64 crossActivityUid = 3;         // 跨服活动实例 UID
    int32 state = 4;                    // 活动状态（2=START, 3=CLOSE）
    int32 myMineId = 5;                 // 本人当前占领矿脉 ID（0 表示未占领）
    int32 dailyUsedCount = 6;           // 今日已用挑战次数
    int32 dailyBoughtCount = 7;         // 今日已购额外次数
    int32 remainingTimes = 8;           // 今日剩余可用次数
    int64 myTotalScore = 9;             // 本人本期累计采集积分
    int32 myRank = 10;                  // 本人当前战区排名（0 表示未上榜）
    int64 endTime = 11;                 // 争夺期结束时间戳（毫秒）
    int64 destroyTime = 12;             // 活动销毁时间戳（毫秒）
    repeated CrossMineNodeInfo nodes = 13; // 战区全量矿脉动态状态列表
  }

  // 2. 发起挑战/抢占矿脉
  message ActivityCrossMineChallengeRequest_11000603 {
    int32 activityId = 1;       // 活动 ID（默认 53）
    int32 mineId = 2;           // 目标矿脉 ID
  }

  message ActivityCrossMineChallengeResponse_11000604 {
    int32 activityId = 1;               // 活动 ID
    int32 mineId = 2;                   // 目标矿脉 ID
    bool success = 3;                   // 是否抢占成功
    int32 remainingTimes = 4;           // 扣次后今日剩余可用次数
    int64 myTotalScore = 5;             // 本人最新累计采集积分
    CrossMineNodeInfo node = 6;         // 挑战后目标矿脉最新状态
    repeated RewardInfo rewards = 7;    // 抢占成功掠夺获得的显式奖励
  }

  // 3. 主动收获矿脉产出或撤离矿脉
  message ActivityCrossMineClaimRequest_11000605 {
    int32 activityId = 1;       // 活动 ID（默认 53）
    int32 actionType = 2;       // 1=收获当前产出, 2=结算并主动撤离
  }

  message ActivityCrossMineClaimResponse_11000606 {
    int32 activityId = 1;               // 活动 ID
    int32 actionType = 2;               // 执行动作类型
    int32 currentMineId = 3;            // 操作后本人当前占领矿脉 ID（撤离或期满为 0）
    int64 myTotalScore = 4;             // 本人最新累计采集积分
    repeated RewardInfo rewards = 5;    // 本次领取到的显式奖励
  }

  // 4. 购买额外挑战次数（扣费走隐式 GoodsUpdatePush_55003501）
  message ActivityCrossMineBuyCountRequest_11000607 {
    int32 activityId = 1;       // 活动 ID（默认 53）
  }

  message ActivityCrossMineBuyCountResponse_11000608 {
    int32 activityId = 1;       // 活动 ID
    int32 dailyBoughtCount = 2; // 今日累计已购次数
    int32 remainingTimes = 3;   // 购买后今日剩余可用次数
  }

  // 5. 查询战区矿脉战报
  message ActivityCrossMineBattleLogRequest_11000609 {
    int32 activityId = 1;       // 活动 ID（默认 53）
  }

  message ActivityCrossMineBattleLogResponse_1100060a {
    int32 activityId = 1;                      // 活动 ID
    repeated CrossMineBattleLogEntry logs = 2; // 最近战报列表（按时间倒序）
  }

  // 6. 分页查询战区采集积分榜
  message ActivityCrossMineRankRequest_1100060b {
    int32 activityId = 1;       // 活动 ID（默认 53）
    int32 page = 2;             // 页码（从 1 开始）
    int32 pageSize = 3;         // 每页条数（1 ~ 100）
  }

  message ActivityCrossMineRankResponse_1100060c {
    int32 activityId = 1;                 // 活动 ID
    int32 totalCount = 2;                 // 上榜总人数
    int32 page = 3;                       // 当前页码
    int32 pageSize = 4;                   // 每页条数
    repeated CrossMineRankEntry entries = 5; // 排行分页条目
    CrossMineRankEntry myEntry = 6;          // 本人排行条目
  }
  ```
  - **逐字段核对表（对齐 `proto-rules.md` §7.2，覆盖全部请求、响应与嵌套消息）**：

| 消息 / 结构体 | 字段名 | 类型 | 方向与契约 | 校验 / 边界 / 排序 | 空值 / 缺省约定 | 他人数据过滤 |
|---|---|---|---|---|---|---|
| `CrossMineNodeInfo` | `mineId` | `int32` | S→C 矿脉唯一 ID | 按 `ActivityCrossMine.mineIds` 顺序下发 | 必传 `> 0` | 公开可见 |
| `CrossMineNodeInfo` | `ownerPlayerId` | `int64` | S→C 占领者 ID | 0 表示无主 | 无主为 `0` | 公开可见 |
| `CrossMineNodeInfo` | `ownerName` | `string` | S→C 占领者昵称 | 仅展示昵称，不含敏感账号字段 | 无主为 `""` | 仅安全昵称 |
| `CrossMineNodeInfo` | `ownerServerId` | `string` | S→C 占领者逻辑区服 | — | 无主为 `""` | 仅逻辑区服 ID |
| `CrossMineNodeInfo` | `ownerPower` | `int64` | S→C 守方战力快照 | 无主时返回 `0`（客户端查守军战力） | 无主为 `0` | 仅战力数值 |
| `CrossMineNodeInfo` | `occupyTime` | `int64` | S→C 占领开始时间(ms) | — | 无主为 `0` | 公开可见 |
| `CrossMineNodeInfo` | `lastSettleTime` | `int64` | S→C 上次结算时间(ms) | — | 无主为 `0` | 公开可见 |
| `CrossMineNodeInfo` | `protectEndTime` | `int64` | S→C 保护期截止时间(ms) | — | 无主/过期为 `0` | 公开可见 |
| `CrossMineNodeInfo` | `pendingOutput` | `int64` | S→C 当前未领产出估算 | 按整分钟计算，封顶 `maxHoldMinutes * outputPerMinute` | 无主为 `0` | 公开可见 |
| `CrossMineBattleLogEntry` | `time` | `int64` | S→C 战斗时间戳(ms) | `logs` 按时间倒序，最多保留 50 条 | — | 公开可见 |
| `CrossMineBattleLogEntry` | `mineId` | `int32` | S→C 矿脉 ID | — | — | 公开可见 |
| `CrossMineBattleLogEntry` | `attackerId` | `int64` | S→C 攻方玩家 ID | — | — | 公开可见 |
| `CrossMineBattleLogEntry` | `attackerName` | `string` | S→C 攻方昵称 | — | — | 仅安全昵称 |
| `CrossMineBattleLogEntry` | `defenderId` | `int64` | S→C 守方玩家 ID | `0` 表示 NPC 守军 | 无主为 `0` | 公开可见 |
| `CrossMineBattleLogEntry` | `defenderName` | `string` | S→C 守方昵称 | `defenderId=0` 时为 `""` | 无主为 `""` | 仅安全昵称 |
| `CrossMineBattleLogEntry` | `success` | `bool` | S→C 攻方是否胜出 | — | — | 公开可见 |
| `CrossMineBattleLogEntry` | `plunderAmount` | `int64` | S→C 掠夺产出数量 | 败北或无主矿为 `0` | `0` | 公开可见 |
| `CrossMineRankEntry` | `rank` | `int32` | S→C 排名 | `score` 降序→`updateTime` 升序→`playerId` 升序 | 未上榜为 `0` | 公开可见 |
| `CrossMineRankEntry` | `playerId` | `int64` | S→C 玩家 ID | — | — | 公开可见 |
| `CrossMineRankEntry` | `playerName` | `string` | S→C 玩家昵称 | — | — | 仅安全昵称 |
| `CrossMineRankEntry` | `serverId` | `string` | S→C 逻辑区服 ID | — | — | 仅逻辑区服 ID |
| `CrossMineRankEntry` | `score` | `int64` | S→C 累计采集积分 | `1` 单位产出 = `1` 积分 | `0` | 公开可见 |
| `11000601` | `activityId` | `int32` | C→S 活动 ID | 必须为 `CrossMine` 类型且未关闭，否则报错 | 默认 `53` | 仅校验自身 |
| `11000602` | `activityId`..`nodes` | 见定义 | S→C 详情全量快照 | 允许 `START`/`CLOSE`；`CLOSE` 期仅读不改状态 | `myMineId=0`/`myRank=0` | 仅下发本人次数 |
| `11000603` | `activityId`, `mineId` | `int32` | C→S 挑战目标矿脉 | 仅 `START`；校验 `mineId` 存在、非本人、非保护期 | 禁止伪造战力 | 仅校验自身 |
| `11000604` | `activityId`..`rewards` | 见定义 | S→C 挑战结果与显式奖励 | 失败时 `rewards` 为空、`node` 返回目标最新状态、`remainingTimes` 为最新值 | 失败 `rewards` 空 | 无他人私有信息 |
| `11000605` | `activityId`, `actionType` | `int32` | C→S 收获(1)/撤离(2) | 仅 `START`；非法 `actionType` 报 `52`；未占矿报 `464`；动作 1 零产出报 `465` | — | 仅操作自身 |
| `11000606` | `activityId`..`rewards` | 见定义 | S→C 收获/撤离结果 | 撤离或满期后 `currentMineId=0`；显式返回 `rewards` | 无产出 `rewards` 空 | 无他人私有信息 |
| `11000607` | `activityId` | `int32` | C→S 购买挑战次数 | 仅 `START`；校验 `dailyBoughtCount < dailyBuyLimit` 与资源充足 | — | 隐式扣费推本人 |
| `11000608` | `activityId`, `dailyBoughtCount`, `remainingTimes` | `int32` | S→C 购买结果 | 返回更新后已购与剩余次数 | — | 无他人私有信息 |
| `11000609` | `activityId` | `int32` | C→S 查询战报 | 允许 `START`/`CLOSE` | — | 公开战报 |
| `1100060a` | `activityId`, `logs` | `repeated` | S→C 最近战报 | 倒序最多 50 条 | 无战报为空列表 | 仅安全昵称 |
| `1100060b` | `activityId`, `page`, `pageSize` | `int32` | C→S 分页查榜 | 允许 `START`/`CLOSE`；`page < 1` 钳位 `1`；`pageSize` 钳位 `[1, 100]` | 越界尾页返回空 `entries` | 公开榜单 |
| `1100060c` | `activityId`..`myEntry` | 见定义 | S→C 分页榜单与本人条目 | `CLOSE` 期只读 `finalRankList`；未上榜 `myEntry.rank=0` | `entries` 可空 | 仅安全昵称与区服 |

---

## 3. 静态配置表、校验与战区作用域（DC-04 ~ DC-05）

- **DC-04 [BR-01, BR-02, AC-01] `ActivityCrossMine` 静态配置表与 `CrossMineConfigValidator`**：
  - `[AUDIT-EXEMPT: 外部 ../configs 策划仓库位于当前工作区安全边界外，无法在本地直接运行外部 dic_generate Excel 导表；本次按 config-rules.md 与 ActivityCrossWorldBoss/ActivityCrossGuildWar 同构规范在 protocol/ 手工编写不可变生成类 ActivityCrossMineConfig / ActivityCrossMineManager 并同步双路径 ActivityCrossMine.xml，严禁在生成类中注入任何衍生缓存或校验代码]`。
  - **表字段定义（`ActivityCrossMine.xml` 主键 `ID="53"`）**：
    - `ID` (`int`)、`mineName` (`String`)、`groupSize` (`int`, 默认 4)、`zoneOverrides` (`String`, `"s1:1;s2:1"`)、`dailyFreeTimes` (`int`, 默认 5)、`dailyBuyLimit` (`int`, 默认 3)、`buyCosts` (`int[][]`, 阶梯消耗如 `100001;50|100001;100|100001;150` 使用元宝 `100001`)、`mineIds` (`int[]`, 如 `1;2;3;4;5;6`)、`mineQualities` (`int[]`, 如 `3;3;2;2;1;1`)、`mineNames` (`String[]`, 如 `仙品圣矿;太古灵矿;玄晶矿脉;紫金矿脉;青石灵矿;寒铁矿脉`)、`guardPowers` (`long[]`, 守军战力)、`outputPerMinutes` (`int[]`, 每分钟产出数量)、`outputItemId` (`int`, 产出资源 ID，使用 `100002` 金币 `Asset.gold`，禁止自动开箱道具)、`maxHoldMinutes` (`int`, 如 `480`)、`protectSeconds` (`int`, 如 `300`)、`plunderPermille` (`int`, 如 `1000` 表示 10%)、`minParticipateScore` (`int`, 默认 `1`)、`rankRanges` (`int[][]`, 如 `1;1|2;3|4;10|11;50`，50 名以外无排行奖)、`rankRewards` (`int[][]`)、`settleMailId` (`int`, 默认 `46`)。
  - **启动与热重载接入**：
    - `ManagerHelper.init()` 装载 `ActivityCrossMineManager.instance().load()`；
    - `GameServer#start()` 与 `CrossServer#start()` 均向 `ActivityCrossMineManager`、`ActivityManager`、`MailManager`、`ItemManager`、`RandomGivenManager`、`RandomGroupManager` 注册 `addReloadConsumer(CrossMineConfigValidator::validateAll)`；
    - `zoneOverrides` 按 `ActivityCrossMineManager.instance().currentVersion()` 缓存在 `CrossMineConfigValidator` 内部不可变快照中。
  - **全表校验清单（`CrossMineConfigValidator#validateAll`）**：
    1. `Activity.xml` 中 `type=19 && !disable` 的活动必须在 `ActivityCrossMineManager` 存在对应 `ID`；
    2. `mineIds.length > 0` 且与 `mineQualities`、`mineNames`、`guardPowers`、`outputPerMinutes` 长度严格一致；`mineIds` 元素 `> 0` 且无重复；`guardPowers[i] >= 0`、`outputPerMinutes[i] > 0`；
    3. `dailyFreeTimes >= 0`、`dailyBuyLimit >= 0`、`buyCosts.length >= dailyBuyLimit`、`maxHoldMinutes > 0`、**`(long) outputPerMinutes[i] * maxHoldMinutes <= Integer.MAX_VALUE`（防止单次产出 `Goods` `int` 溢出）**、`protectSeconds >= 0`、`plunderPermille` 在 `[0, 5000]`、`minParticipateScore >= 1`；
    4. `rankRanges` 必须连续无重叠无留缝且首段 `min == 1`，`rankRanges.length == rankRewards.length`；`buyCosts[i]` 与 `rankRewards[i]` 二元组长度必须为偶数且 `>= 2`、每项数量 `> 0`；
    5. `settleMailId` 必须存在于 `MailManager`；`outputItemId`、`buyCosts`、`rankRewards` 复用全表资源校验：**严格拦截自动开箱道具（`ItemType == 7 || ItemType == 8`）作为 `buyCosts`/`outputItemId`**、**禁止 `Asset.Type != 1`（如经验类资产）作为 `buyCosts`**、**并严格阻断跨服公会资产 `100701 ~ 100703`**（防止触发 `GuildModule#GetItem` 跨服 RPC）。

- **DC-05 [BR-01, AC-01] 战区作用域解析（`DefaultActivityScopeResolver`）**：
  - 在 `DefaultActivityScopeResolver` 中为 `ActivityTypeEnum.CrossMine.ID` 增加支持：
    - 非生产环境下分配独立沙盒隔离服 `SANDBOX_CM_SERVER_ID = "sandbox_cm"` 固定映射至 `SANDBOX_CM_SCOPE_KEY = "group_9997"`（与 `CrossWorldBoss` `group_9999`、`CrossGuildWar` `group_9998` 完全隔离）；
    - 生产与常规区服依次按 `CrossMineConfigValidator.resolveZoneOverrides(mineCfg)` → `VirtualServerView.seq` 分桶 `(seq - 1) / groupSize + 1` → 兜底 `group_1`。

---

## 4. Cross 权威实体与 Game 业务链路（DC-06 ~ DC-07）

- **DC-06 [BR-02, BR-03, BR-04, EX-01, EX-02, EX-04, AC-02, AC-03] `CrossMineActivity` 与持久化恢复**：
  - **可序列化声明**：`CrossMineActivity`、`MineNodeState`、`MineScoreRecord`、`MineBattleLog`、`MineRankSnapshotEntry` 均声明为 `non-final`、含无参构造、标注 `@JsonIgnoreProperties(ignoreUnknown = true)`；`afterLoadFromDb()` 对集合/数组字段执行 null 安全初始化，并按最新 `ActivityCrossMineConfig` 补齐新增矿脉节点（对已从配置移除且无主的矿脉可清理，有主旧矿脉保留至结算释放）。
  - **严格协议状态准入**：
    - `11000601`（详情）、`11000609`（战报）、`1100060b`（排行）：允许 `START` 与 `CLOSE`；
    - `11000603`（挑战）、`11000605`（收获/撤离）、`11000607`（买次确认）：**仅允许 `START`**；
    - 换期瞬间若 Game 持有旧 `crossActivityUid` 发来写请求，`CrossActivityService` 路由或状态不匹配返回 `activity_not_found(397)`，禁止错打新期。
  - **矿脉结算优先级与逻辑**：
    1. **惰性释放（`settleExpiredNodesLocked(now, cfg, excludePlayerId)`）**：**仅在 `START` 期写操作或 `START` 期查询中触发**（`CLOSE` 期纯只读不触发写/发邮）；扫描 `ownerPlayerId != 0 && ownerPlayerId != excludePlayerId && now >= occupyTime + maxHoldMinutes * 60_000L` 的矿脉，按上限产出累加积分并通过 `CrossMineMailSender` 异步发邮（`settleMailId`，`Goods` 数量安全封顶 `Integer.MAX_VALUE`，产出为 `0` 不发空邮），释放矿位并 `markDirty()`；
    2. **挑战抢占（`challengeOccupy`）**：
       - 校验 `mineId` 存在（否则 `cross_mine_node_invalid(461)`）、`ownerPlayerId != playerId`（否则 `cross_mine_already_owner(462)`）、非保护期（`ownerPlayerId != 0 && now < protectEndTime` 返回 `cross_mine_protected(463)`）；
       - 执行战力判定：`targetPower = (ownerPlayerId == 0) ? guardPower : ownerPower`；`success = attackerPower >= targetPower`；**无论胜负均扣 1 次挑战次数**并追加战报（`battleLogs` 裁剪保留最近 `MAX_BATTLE_LOGS = 50` 条）；
       - 胜出处理：若原矿主 `oldOwnerId != 0` 且待结算产出 `produced > 0`，计算 `plunder = produced * plunderPermille / 10000L`、`remain = produced - plunder`，双方分别累加积分，对 `remain > 0` 异步发邮给 `oldOwnerId`（`Goods` 安全封顶 `Integer.MAX_VALUE`）；若攻方当前已占领其他矿脉 `prevMineId`，结算 `prevMineId` 产出累加积分并异步发邮（`> 0` 时）给攻方并释放 `prevMineId`；写入新矿主状态与 `protectEndTime = now + protectSeconds * 1000L`、`markDirty()`，返回 `plunder` 由 Game 发奖。
    3. **主动收获/撤离（`claimOrAbandon`）**：
       - 校验 `actionType` 为 `1` 或 `2`（否则返回参数错误 `52`）；先不提前清理本人矿脉，定位本人占领矿脉（未占领返回 `cross_mine_not_owner(464)`）；
       - 计算产出 `produced`：若 `actionType == 1` 且 `produced <= 0`，返回 `cross_mine_no_pending_reward(465)`；若 `actionType == 2` 或已达 `maxHoldMinutes`，释放矿位（`ownerPlayerId = 0`）；累加积分并 `markDirty()`，返回 `produced` 由 Game 发奖。
    4. **`onEnd()` 幂等待发保留、强刷落库与补偿**：
       - 严格检查 `if (finalSettled) return;`；
       - **幂等结算准备**：若 `pendingEndNodeRewards` 为空且尚有在占矿脉，先计算全部在占矿脉至 `endTime` 的结束待发收益存入持久化字段 `pendingEndNodeRewards`（`Map<Long, Long>`，同时累加积分并释放矿位），并冻结 `finalRankList`（按 `totalScore` 降序 → `updateTime` 升序 → `playerId` 升序，仅含 `totalScore >= cfg.minParticipateScore`）；若上次 `flushActivityInMailbox` 失败重试，因 `pendingEndNodeRewards` 与 `finalRankList` 已保留，直接复用不丢矿脉收益且不重复计分；
       - 置 `finalSettled = true` 并调用 `CrossActivityService.getInstance().flushActivityInMailbox(this)`（内部 `saveOrThrow`）；若落库抛出异常，**回滚 `finalSettled = false`、设置 `nextSettleRetryTime = now + 30_000L` 并中止发邮**；
       - 落库成功后异步遍历 `pendingEndNodeRewards` 与 `finalRankList` 发放邮件 `ID=46`（`Goods` 安全封顶 `Integer.MAX_VALUE`），然后清空 `pendingEndNodeRewards` 并 `markDirty()`；
       - **安全补偿边界**：`CrossMineActivity#afterLoadFromDb()` **禁止越过锁与邮箱触发主动结算**（若发现 `CLOSE && !finalSettled` 仅记录 `warn` 日志）；仅在持锁入邮箱后的 `CrossActivityService#loadActivitiesFromDb`、`periodicDirtySave`、`onNewDay` 调用 `compensateEndSettlement()`；`CrossActivityService#periodicDirtySave` 增加与 `CrossGuildWarActivity` 对称的拦截护栏（`CLOSE && !finalSettled` 时禁止非事务 `saveActivityToDb` 与 `clearDirty()`）；`queryActivitySnapshot` 补充 `CrossMineActivity` 快照摘要。

- **DC-07 [BR-03, BR-05, EX-03, EX-05, AC-02] `CrossMinePlayerActivity` 与 `ActivityHandler`**：
  - `CrossMinePlayerActivity` 标注 `@JsonIgnoreProperties(ignoreUnknown = true)`，覆写 `getEventTypes()` 返回 `EMPTY_EVENTS = new EventTypeEnum[0]`，覆写 `buildActivityInfo()` 与 `buildActivityShowInfo()` 优先同步 `ActivityStateManager` 状态，覆写 `receive(int id)`（不支持通用领奖，引导走 `11000605` 专属协议）；
  - 抽取 `clearPerPeriodState()` 重置 `myTotalScore = 0`、`this.state` 与 `syncPeriodTimesFromStateManager()`，并在 **`onCrossActivityBound`、`onCrossPeriodChanged`、`onCrossActivityExpired`**（同时归零 `crossActivityUid = 0L`）三处统一调用；收到 `11000601`/`11000603`/`11000605` Cross 响应后同步回写本地 `myTotalScore` 镜像；
  - `hasRed()` 纯本地只读：优先从 `ActivityStateManager` 解析有效状态（兼容 `destroyTime <= 0L`），检查 `!disable && level >= levelLimit && state == START`，用局部变量按 `lastResetDay == today` 同时归一化 `effectiveUsed` 与 `effectiveBought` 后判断 `effectiveUsed < dailyFreeTimes + effectiveBought`（不修改字段、不发 RPC）；
  - 入口链路：
    - 先执行 `ensureDailyReset()` 与 `ensureCrossActivityBinding()`，同 `uid` 路由迁移最多重试 1 次（`handleCrossRouteFailure`）；
    - 挑战 `11000603`：调用 `player.getAttrModule().calcPower()` 获取最新战力 `long power = player.getAttrModule().getPower()`；RPC 成功返回后递增 `dailyUsedCount`，若有 `plunderAmount > 0` 则安全封顶 `Integer.MAX_VALUE` 调用 `PlayerHelper.addResources(player, cfg.outputItemId, safeInt, OpType.CrossMine, false)` 并填充响应 `repeated RewardInfo`；
    - 收获/撤离 `11000605`：Cross 返回 `rewardAmount > 0` 时同样 `PlayerHelper.addResources(..., false)` 并填充 `repeated RewardInfo`；
    - 买次 `11000607`：校验 `dailyBoughtCount < cfg.dailyBuyLimit`，按 `Math.min(dailyBoughtCount, cfg.buyCosts.length - 1)` 取阶梯价格并前置检查 `PlayerHelper.isEnough`，向 Cross 确认仍在 `START` 期后调用 `PlayerHelper.delResources(..., OpType.CrossMine)` 扣费并递增 `dailyBoughtCount`。

---

## 5. 8 维新旧行为差分表（B6 硬门禁对齐）

| 切面 | 判定 | 新旧行为差异与证据 |
|---|---|---|
| `INIT` | `TOUCHED` | `ClassManager` 双桶注册 `CrossMine(19)`；`GameServer#start` / `CrossServer#start` 挂载 `CrossMineConfigValidator::validateAll`；`DefaultActivityScopeResolver` 新增 `CrossMine` 战区分组 |
| `QUERY` | `TOUCHED` | `ActivityHandler` 新增 `crossMineInfo` / `crossMineBattleLog` / `crossMineRank`；`ActivityHandler#list` / `redPoint` 保持 `IDENTICAL_TO_LEGACY` 零 RPC；`CrossActivityService#queryActivitySnapshot` 新增 `CrossMine` 分支 |
| `VALIDATE` | `TOUCHED` | `CrossMineConfigValidator` 校验全表与阻断 `100701~100703`；`ActivityHandler` 校验 `levelLimit`、状态、次数与 `actionType`；`CrossMineActivity` 校验矿脉 ID、保护期、本人占领 |
| `MUTATE` | `TOUCHED` | `CrossMineActivity` 邮箱串行抢占、单人单矿切换、线性产出收获/撤离；`CrossMinePlayerActivity` 扣次、买次扣费与显式发奖（`notify=false`） |
| `PERSIST` | `TOUCHED` | `CrossMineActivity` 持久化至 `t_game_activity`（`onEnd` 使用 `flushActivityInMailbox` + `saveOrThrow`）；`CrossMinePlayerActivity` 随 `PlayerData.modules` CBOR+Snappy 落盘 |
| `RESET` | `TOUCHED` | `NewDay` 与写前 `ensureDailyReset()` 重置每日次数；`onCrossPeriodChanged` 重置 `myTotalScore` 与状态时间；`onCrossActivityExpired` 归零 `crossActivityUid` |
| `SERIALIZE` | `TOUCHED` | 新增 `ActivityMsg.proto` `11000601~1100060c` 与 `CrossMinePayloads`；`CrossMineActivity` 及内嵌 DTO 均为 `non-final` + 无参构造 + `@JsonIgnoreProperties` |
| `COMPENSATE` | `TOUCHED` | 惰性期满释放发邮、`onEnd()` 落库失败回滚 + `CLOSE && !finalSettled` 重启/定时补偿、同 `uid` 路由迁移 1 次重试、`afterLoadFromDb()` 旧档补空与配置增删兼容 |

---

## 6. 受影响范围与持久化载体汇总（B4）

- **修改既有文件**：`ActivityTypeEnum.java`、`OpType.java`、`ErrorMsgEnum.java`、`ActivityMsg.proto`、`ActivityMsg.java`、`PbProtocol.java`、`ManagerHelper.java`、`simulationclient/messages.csv`、`game/.../Activity.xml`、`protocol/.../Activity.xml`、`game/.../Mail.xml`、`protocol/.../Mail.xml`、`DefaultActivityScopeResolver.java`、`CrossActivityService.java`、`ActivityHandler.java`、`GameServer.java`、`CrossServer.java`、`ModuleAcceptanceEngine.java`。
- **新增文件**：`ActivityCrossMineConfig.java`、`ActivityCrossMineManager.java`、`ActivityCrossMine.xml`（双路径）、`CrossMineConfigValidator.java`、`CrossMinePayloads.java`、`CrossMineMailSender.java`、`CrossMineActivity.java`、`CrossMinePlayerActivity.java`、`CrossMineModuleAcceptanceSuite.java`、`gm-console/panels/cross_mine.html`、`CrossMineActivityTest.java`。
- **落库载体**：Cross 战区矿脉状态落盘 `t_game_activity`（JSON）；玩家个人次数与积分镜像随 `t_player_data.modules`（CBOR+Snappy）落盘。

---

## 7. 验收测试、T4 门禁与风险防线（DC-08, DR, TW）

- **DC-08 [BR-06, AC-04] 测试面板与双轨验收**：
  - `gm-console/panels/cross_mine.html`：顶部声明标准 `@gm-panel` JSON 元数据（`"id": "cross_mine"`, `"title": "跨服矿脉争夺"`, `"category": "activity"`, `"summary": "跨服矿脉争夺战区地图、抢占、收获/撤离、买次与排行验收面板"`, `"modules": ["0x11", "activity"]`），适配浅色/深色/护眼三主题 CSS 变量，覆盖矿脉地图、挑战、收获/撤离、买次、战报、排行全操作；
  - `CrossMineModuleAcceptanceSuite`（`MODULE_ID = 0x1153`, `MODULE_KEY = "crossMine"`）：覆盖 `CONTRACT`（等级门禁、详情查询、占领无主矿、保护期拦截、自身占领拦截、抢占掠夺、收获撤离、阶梯买次、战报排行）与全量 `ActivityCrossMineConfig` `MATRIX_SCAN`；
  - 沙盒重置与清理：在 `CrossMineActivity` 提供 `ACTION_ACCEPTANCE_RESET`，同时强校验 `!ServerContext.getInstance().isProduction()` 与 `SANDBOX_CM_SCOPE_KEY.equals(this.scopeKey)`；死路由测试清理使用 `IdCache.getManager(DistributedObjectType.CROSS_ACTIVITY)` 判空调 `clearServerId(uid)` / `invalidateServerId(uid)` 与 `RedisUtil.delete(...)`。
- **DR-01 [EX-04]**：严禁在 `CrossMineActivity` 邮箱内 `AsyncUtils.await` 同步请求 Game，发邮统一走实例级可注入 `CrossMineMailSender` 异步投递。
- **DR-02 [EX-05]**：`CrossMinePlayerActivity` 严禁降级 `LoadBalancer` 写入已有活动实例，必须走 `ServerHelper.getCrossActivityProxy(crossActivityUid)`。
- **TW-01 [AC-01, AC-02, AC-03]**：`CrossMineActivityTest` 覆盖双桶注册、战区隔离、保护期/单人单矿/被抢掠夺、线性产出与 `465`/`464` 边界、`onEnd` 强刷回滚与幂等补偿、玩家快照 `CborSnappyUtil.decompress` 冷重载与代表旧活动（`FirstCharge`/`SevenDaysSignin`）表征冷重载回归。
- **TW-02 [AC-04]**：通过 `Task Run` 执行 `compile`、`compile-tests`、定向测试、`gm-panel-check` 与 `live-acceptance`。
