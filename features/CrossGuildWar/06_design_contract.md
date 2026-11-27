# CrossGuildWar 设计契约（cross-guild-war-activity）

- **Feature**: `CrossGuildWar`
- **TaskId**: `cross-guild-war-activity`（T3，`LEGACY_EXTENSION`）
- **需求基线**: `.ai-workspace/specs/features/CrossGuildWar/01_server_rules.md`（`BR-01`~`BR-06`、`EX-01`~`EX-06`、`AC-01`~`AC-06`）与 `00_brainstorm_scratchpad.md`（第 1 轮决策 `1A 2A 3A`、第 2 轮决策 `1A 2A 3A`）
- **复用底座基线**: `.ai-workspace/specs/features/ActivitySystem/06_design_contract.md`（并与方案一 `CrossWorldBoss` 底座共享扩展点完全同口径、零冲突）
- **代码基线**: `7f94d5ae4a6982986b78ed7611eb079f6bd86958`（当前工作区已落盘 `CrossWorldBoss(17)` 的枚举、`ActivityMsg.proto(11000401~1100040a)`、`XML(Activity ID=51, Mail ID=44, ActivityCrossWorldBoss)`、`OpType(310)`、`ErrorMsgEnum(455~456)`、`ManagerHelper` 与 `CrossWorldBossConfigValidator` 载体，其业务运行类与共享底座扩展尚未合入；`CrossGuildWar` 在既有载体尾部追加零冲突号段并按同口径扩展共享底座）
- **工程红线**:
  1. 严格遵守 `.ai-workspace/context/coding-style.md`：禁止静态导入（`import static`）、统一使用 `DateUtil.currentTimeMillis()` / `DateUtil.getDay()` / `DateUtil.nowDate()`、随机数统一 `cn.game.util.Rnd`、异常日志带 `playerId`/`uid` 与 `Throwable`（`>= warn`）、中文成句注释为主（禁 AI 工具名/日期/流水号注释）、严禁绕过 `PlayerHelper` 直接改资源模块或裸写持久化、防卫性跨天与写前状态收敛；
  2. 严格遵守 `.ai-workspace/context/proto-rules.md`：Proto3 消息严格 `[Module][Action]Request/Response_[HexId]` 且 `RespId = ReqId + 1`、严禁对客户端暴露裸 `map`、奖励返回显式 `repeated RewardInfo`、资源扣除走隐式 `GoodsUpdatePush_55003501`；
  3. 严格遵守 `.ai-workspace/context/config-rules.md`：新增配置表规范建模、`boolean` 使用 `0`/`1`（本表无 boolean 列）、`int[][]` 使用 `;` 与 `|`、启动阶段与热重载执行全表结构与跨表引用校验；
  4. **双邮箱零互锁与零侵入红线**：严禁 Cross `CrossGuildWarActivity`（`activityUid` 邮箱）调用 Cross `Guild`（`guildId` 邮箱）/`GuildManager`/`GuildServiceInterface`；严禁 `CrossServer -> GameServer` 反向同步 RPC；严禁奖励发放在 `GetItem` 事件中触发 `GuildModule` 跨服 `addGuildAsset` RPC；严禁修改 `core/VirtualServerRegistry` 与 ZK 节点结构；严禁复用全注释历史雏形 `GuildWarActivity.java`。

---

## 1. 零冲突号段分配、“一表双类”双桶注册与并存边界（DC-01 ~ DC-02）

- **DC-01 [BR-01, EX-06] 显式号段分配与 `CrossWorldBoss` / `Guild` 零冲突隔离边界**：

| 载体文件 | 本次分配（`CrossGuildWar`） | 工作区已存在/预留共存对象（零冲突） | 说明与约束 |
|---|---|---|---|
| `protocol/src/main/java/cn/game/protocol/generated/enume/ActivityTypeEnum.java` | 在 `CrossWorldBoss(17)` 尾部追加 `CrossGuildWar(18, "CrossGuildWar", "跨服宗门争霸")` | 已存在 `CrossWorldBoss(17, "CrossWorldBoss", "跨服世界Boss")`（注释原预留 `18` 给 `CrossGuildWar`） | 既有 `1~17` 常量完整保留不变，按显式 ID 绑定、禁依赖 `ordinal()` |
| `game/src/main/resources/xml/Activity.xml` & `protocol/src/main/resources/xml/Activity.xml` | 在 `ID="51"` 后追加 `ID="52"`, `type="18"` | 已存在 `ID="51"`, `type="17"`（`CrossWorldBoss`，注释原预留 `ID="52"` 给 `CrossGuildWar`） | 保留 `ID="51"` 不变；`FuncOpen.xml` 无 51/52，零碰撞 |
| `protocol/src/main/proto/ActivityMsg.proto`（模块 `0x11`） | 在 `1100040a` 尾部追加并启用 `11000501~11000512`（6 对协议）；预留 `11000513~11000520` | 已存在 `CrossWorldBossRankEntry` 及 `11000401~1100040a`（预留 `1100040b~11000420` 扩展，注释原预留 `11000501~11000520` 给 `CrossGuildWar`） | 完整保留 `11000401~1100040a` 与 `1100040b~11000420` 预留区间 |
| `game/src/main/resources/xml/Mail.xml` & `protocol/src/main/resources/xml/Mail.xml` | 在 `ID="44"` 后追加 `ID="45"` | 已存在 `ID="44"`（`CrossWorldBoss` 结算模板，注释原预留 `ID="45"` 给 `CrossGuildWar`） | 保留 `ID="44"` 不变 |
| `protocol/src/main/java/cn/game/protocol/manual/OpType.java` | 在 `CrossWorldBoss(310)` 后追加 `CrossGuildWar(311, "跨服宗门争霸")` | 已存在 `CrossWorldBoss(310, "跨服世界Boss")`（注释原预留 `311` 给 `CrossGuildWar`） | 保留 `CrossWorldBoss(310)` 及既有一切常量不变 |
| `protocol/src/main/java/cn/game/protocol/manual/ErrorMsgEnum.java` | 在 `456` 后启用 `cross_guild_war_guild_locked(457, "本期已锁定参战宗门，不可在新宗门继续参与")`、`cross_guild_war_stronghold_invalid(458, "非法的跨服宗门争霸据点ID")`、`cross_guild_war_no_locked_guild(459, "未锁定参赛宗门或尚未参战，不可领取宗门奖励")`，注释预留 `460` | 已存在 `cross_world_boss_killed(455)`、`cross_world_boss_not_killer(456)`（注释原预留 `457~460`） | 保留 `455~456` 不变；其余复用精确既有错误码（见第 6 节） |
| 新增静态表 `ActivityCrossGuildWar` | `ID="52"`（与 `Activity.xml` 一一对应） | 工作区已存在 `ActivityCrossWorldBoss(51)`（XML、Config 与 Manager） | 两套静态表 XML、Config 与 Manager 完全独立解耦 |
| `ModuleAcceptanceEngine` 套件注册 | `MODULE_ID = 0x1152`（`4434`），`MODULE_KEY = "crossGuildWar"` | `0x11` 预留给 `CrossWorldBoss`（避免 `ModuleAcceptanceEngine.suites` Map 键覆盖及 `SANDBOX_PLAYER_ID_MIN + moduleId` 撞车） | 套件内部调用 `InProcessAcceptanceKit.ensureHandlerRegistered(0x11, ActivityHandler::new)` 绑定 `0x11` 处理器 |

- **DC-02 [BR-01, BR-05] `Activity.xml ID=52` 配置策略、多周期豁免与“一表双类”双桶注册**：
  1. **双端实现类自动注册**：
     - Cross 服务端类：`cn.game.games.net.cross.activity.impl.CrossGuildWarActivity extends CrossActivityBase`，标注 `@ActivityType(type = ActivityTypeEnum.CrossGuildWar)`；由 `ClassManager#initActivityClass()` 自动注册至 `serverActivityClass` 桶；
     - Game 玩家侧类：`cn.game.games.net.game.module.activity.impl.player.CrossGuildWarPlayerActivity extends PlayerActivityBase`，标注 `@ActivityType(type = ActivityTypeEnum.CrossGuildWar)`；由 `ClassManager#initActivityClass()` 自动注册至 `playerActivityClass` 桶；
     - 由 `Activity.xml` 单条记录 `ID="52"` 同时驱动 Cross 战区争霸实例与 Game 玩家个人参与状态；明确**不复用**全注释历史雏形 `GuildWarActivity.java`。
  2. **多周期跨服活动 `disposableIds` 豁免（与 `CrossWorldBoss` 底座同口径可合并）**：
     - `PlayerActivityManager#canOpen(ActivityConfig config)` 与 `PlayerActivityManager#afterActivityOpen(ActivityBase activity)` 对多周期跨服活动（`config.isCross && config.isMultiplayer`）豁免 `disposableIds` 校验与写入（即 `if (config.resetType == 0 && !(config.isCross && config.isMultiplayer) && disposableIds.contains(config.ID)) return false;`，且 `afterActivityOpen` 仅对非跨服多人活动写入 `disposableIds.add(config.ID)`）。既有单人一次性活动行为保持 `IDENTICAL_TO_LEGACY`。
  3. **`Activity.xml` 精确配置行**（紧接既有 `ID="51"` 之后追加，`game/src/main/resources/xml/Activity.xml` 与 `protocol/src/main/resources/xml/Activity.xml` 保持同步，完整保留既有 `ID="51"`）：
     ```xml
     <!-- 跨服宗门争霸（ID=52，type=18；紧接既有 CrossWorldBoss ID=51 追加；三段周期统一采用明确时间戳，不使用 Cron） -->
     <Activity ID="52" IconPath="Texture/Lobby/main_icon_crossguildwar" destroyCron="" destroyDuration="0" destroyDurationType="0"
         destroyTime="2031-01-02 23:59:59" disable="false" endCron="" endDuration="0" endDurationType="0"
         endTime="2030-12-31 23:59:59" isCross="true" isMultiplayer="true" isServerOnly="false" levelLimit="10"
         openParam="0" openType="0" period="0" resetType="0" rewards="" startCron=""
         startTime="2026-01-01 00:00:00" type="18" viewCron="" viewTime="2026-01-01 00:00:00"/>
     ```
     - **关键属性设计依据**：
       - `openType="0"`、`period="0"`、`resetType="0"`：由 `ActivityStateManager` 统一以明确时间戳驱动预告（`VIEW`）、争霸（`START`）、停战领奖展示（`CLOSE`）与销毁（`NONE`）窗口（不使用 `Cron`，避免 `ActivityStateManager#nextByCrons` 始终返回未来时间导致 `CLOSE` 期过期判定失效）；`resetType="0"` 防止自然日跨天销毁玩家实例，同时依赖 `disposableIds` 豁免支持第 1 期销毁后老玩家在第 2 期重开；
       - `isCross="true"`、`isMultiplayer="true"`：`CrossActivityService` 托管为跨服多人活动，`GameGlobalActivityManager#canOpen`（`!config.isCross`）自动排除不会误开；
       - `isServerOnly="false"`：保障 `ActivityHandler#list`（`getMergedActivityShowState`）三源合并去重后，即使玩家尚未创建 `CrossGuildWarPlayerActivity` 也能在活动列表看到唯一 1 条 `ID=52`；
       - `levelLimit="10"`：全协议入口与 `hasRed()` 强制拦截低于 10 级玩家（`level_not_enough(57)`）。
  4. **`Mail.xml` 精确配置行**（紧接既有 `ID="44"` 之后追加，同步 `game/src/main/resources/xml/Mail.xml` 与 `protocol/src/main/resources/xml/Mail.xml`，完整保留既有 `ID="44"`）：
     ```xml
     <!-- 紧接既有 CrossWorldBoss ID=44 追加；ID=45 为跨服宗门争霸终榜结算邮件模板 -->
     <Mail Content="仙主好，您的宗门于跨服宗门争霸中荣登榜单，以下为您的结算奖励，祝您游戏愉快！" Expiration="604800" ID="45" Reward="" Type="2" link=""/>
     ```

---

## 2. 客户端 Protobuf 协议与 `protocol.bat` 生成规范（DC-03 ~ DC-05）

- **DC-03 [BR-06] `ActivityMsg.proto` 完整定义（启用 `11000501~11000512`，预留 `11000513~11000520`）**：
  - 追加至 `protocol/src/main/proto/ActivityMsg.proto` 末尾（紧接既有 `ActivityCrossWorldBossRankResponse_1100040a` 之后，完整保留 `11000401~1100040a` 及 `1100040b~11000420` 预留区；`ActivityMsg.proto` 已 `import "RewardMsg.proto";`；**严禁裸 `map`**；静态名称/占领门槛/霸主加分由客户端按 `strongholdId` 查 `ActivityCrossGuildWar` 静态表，**协议绝不回传静态表冗余字段**；奖励返回显式 `repeated RewardInfo`；资源扣除由 `PlayerHelper.delResources` 隐式下发 `GoodsUpdatePush_55003501`）：
    ```protobuf
    // ================================== 跨服宗门争霸 (11000501~11000512，预留 11000513~11000520 扩展；紧接 CrossWorldBoss 11000401~1100040a 尾部追加) ==================================

    // 据点实时状态信息（禁止裸 map，封装命名结构；静态名称/门槛/霸主加分由客户端按 strongholdId 查 ActivityCrossGuildWar 配置表）
    message CrossGuildWarStrongholdInfo {
      int32 strongholdId = 1;          // 据点 ID（如 1/2/3）
      int64 ownerGuildId = 2;          // 当前霸主宗门 ID（无人占领为 0）
      string ownerGuildName = 3;       // 当前霸主宗门名称（无人占领为空串）
      int32 ownerGuildIcon = 4;        // 当前霸主宗门图标（无人占领为 0）
      string ownerGuildServerId = 5;   // 当前霸主宗门区服 ID（无人占领为空串）
      int64 ownerScore = 6;            // 当前霸主在该据点的累计积分（无人占领为 0）
      int64 myGuildScore = 7;          // 本宗门/锁定宗门在该据点的累计积分（未参战/未打为 0）
    }

    // 战区宗门榜条目
    message CrossGuildWarGuildRankEntry {
      int32 rank = 1;                  // 排名（从 1 开始，未上榜为 0）
      int64 guildId = 2;               // 宗门 ID
      string guildName = 3;            // 宗门名称
      int32 guildIcon = 4;             // 宗门图标
      string guildServerId = 5;        // 宗门所属区服 ID
      int64 baseScore = 6;             // 宗门累计基础战功
      int64 strongholdBonusScore = 7;  // 终场据点霸主加分之和（START 期为 0）
      int64 totalScore = 8;            // 宗门总战功（baseScore + strongholdBonusScore）
      int32 ownedStrongholdCount = 9;  // 占领据点数量
    }

    // 宗门内成员贡献榜条目
    message CrossGuildWarMemberRankEntry {
      int32 rank = 1;                  // 宗门内贡献排名（从 1 开始，未上榜为 0）
      int64 playerId = 2;              // 玩家 ID
      string playerName = 3;           // 玩家昵称
      string serverId = 4;             // 所属逻辑区服 ID
      int64 score = 5;                 // 本期在该锁定宗门的累计战功
    }

    // 1. 查询跨服宗门争霸详情
    message ActivityCrossGuildWarInfoRequest_11000501 {
      int32 activityId = 1;            // 活动 ID（默认 52）
    }

    message ActivityCrossGuildWarInfoResponse_11000502 {
      int32 activityId = 1;                              // 活动 ID
      string scopeKey = 2;                               // 所属战区键（如 group_1）
      int64 crossActivityUid = 3;                        // 跨服争霸实例 UID
      int32 state = 4;                                   // 活动状态（2=START, 3=CLOSE）
      int64 lockedGuildId = 5;                           // 本期已锁定参战宗门 ID（未锁定为 0）
      int64 currentGuildId = 6;                          // 当前所属宗门 ID（无宗门为 0）
      int64 myScore = 7;                                 // 本人本期累计战功
      int32 dailyUsedCount = 8;                          // 今日已用出征次数
      int32 dailyBoughtCount = 9;                        // 今日已购额外次数
      int32 remainingTimes = 10;                         // 今日剩余可用出征次数
      repeated CrossGuildWarStrongholdInfo strongholds = 11; // 全部据点实时状态列表
      CrossGuildWarGuildRankEntry myGuildSummary = 12;   // 本宗门/锁定宗门概要与排名
      repeated int32 unlockedPersonalMilestoneIds = 13;  // 个人已达标里程碑 ID 列表
      repeated int32 claimedPersonalMilestoneIds = 14;   // 个人已领取里程碑 ID 列表
      repeated int32 unlockedGuildMilestoneIds = 15;     // 锁定宗门已达标里程碑 ID 列表
      repeated int32 claimedGuildMilestoneIds = 16;      // 锁定宗门已领取里程碑 ID 列表
      int64 endTime = 17;                                // 争霸期结束时间戳（毫秒）
      int64 destroyTime = 18;                            // 活动彻底销毁时间戳（毫秒）
    }

    // 2. 发起据点出征攻打
    message ActivityCrossGuildWarAttackRequest_11000503 {
      int32 activityId = 1;            // 活动 ID（默认 52）
      int32 strongholdId = 2;          // 目标据点 ID
      int64 score = 3;                 // 本次上报战功（须 >0 且 <= maxSingleScore）
    }

    message ActivityCrossGuildWarAttackResponse_11000504 {
      int32 activityId = 1;                              // 活动 ID
      int64 effectiveScore = 2;                          // 本次有效战功
      int64 myScore = 3;                                 // 更新后个人累计战功
      int64 lockedGuildId = 4;                           // 本期锁定宗门 ID
      int64 guildTotalScore = 5;                         // 更新后宗门总战功
      int32 guildRank = 6;                               // 更新后宗门战区排名
      int32 strongholdId = 7;                            // 攻打的据点 ID
      int64 guildStrongholdScore = 8;                    // 本宗门在该据点最新累计分
      int64 ownerGuildId = 9;                            // 该据点最新霸主宗门 ID
      string ownerGuildName = 10;                        // 该据点最新霸主宗门名称
      int64 ownerScore = 11;                             // 该据点最新霸主积分
      bool captured = 12;                                // 本次是否首次占领或夺取霸主易主
      int32 dailyUsedCount = 13;                         // 更新后今日已用出征次数
      int32 remainingTimes = 14;                         // 更新后今日剩余出征次数
      repeated int32 unlockedPersonalMilestoneIds = 15;  // 个人最新已达标里程碑 ID 列表
      repeated int32 unlockedGuildMilestoneIds = 16;     // 锁定宗门最新已达标里程碑 ID 列表
    }

    // 3. 领取阶段奖励（1=个人战功目标奖，2=锁定宗门战功阶段奖）
    message ActivityCrossGuildWarRewardRequest_11000505 {
      int32 activityId = 1;            // 活动 ID（默认 52）
      int32 rewardType = 2;            // 奖励类型：1=个人战功目标奖，2=宗门战功阶段奖
      int32 milestoneId = 3;           // 里程碑档位 ID（从 1 开始）
    }

    message ActivityCrossGuildWarRewardResponse_11000506 {
      int32 activityId = 1;                              // 活动 ID
      int32 rewardType = 2;                              // 领取的奖励类型（1 或 2）
      int32 milestoneId = 3;                             // 领取的里程碑 ID
      repeated RewardInfo rewards = 4;                   // 显式发放的奖励明细
      repeated int32 claimedPersonalMilestoneIds = 5;    // 个人最新已领里程碑 ID 列表
      repeated int32 claimedGuildMilestoneIds = 6;       // 宗门最新已领里程碑 ID 列表
    }

    // 4. 购买今日额外出征次数（货币扣除走隐式 GoodsUpdatePush_55003501）
    message ActivityCrossGuildWarBuyCountRequest_11000507 {
      int32 activityId = 1;            // 活动 ID（默认 52）
    }

    message ActivityCrossGuildWarBuyCountResponse_11000508 {
      int32 activityId = 1;            // 活动 ID
      int32 dailyBoughtCount = 2;      // 更新后今日已购买次数
      int32 remainingTimes = 3;        // 更新后今日剩余可用出征次数
    }

    // 5. 分页查询战区宗门排行榜
    message ActivityCrossGuildWarGuildRankRequest_11000509 {
      int32 activityId = 1;            // 活动 ID（默认 52）
      int32 page = 2;                  // 页码（从 1 开始）
      int32 pageSize = 3;              // 每页条数（1 ~ 100）
    }

    message ActivityCrossGuildWarGuildRankResponse_11000510 {
      int32 activityId = 1;                              // 活动 ID
      int32 totalCount = 2;                              // 上榜宗门总数
      int32 page = 3;                                    // 当前页码
      int32 pageSize = 4;                                // 每页条数
      repeated CrossGuildWarGuildRankEntry entries = 5;  // 宗门排行分页列表
      CrossGuildWarGuildRankEntry myGuildEntry = 6;      // 本锁定宗门/当前宗门条目
    }

    // 6. 分页查询指定宗门成员战功贡献榜
    message ActivityCrossGuildWarMemberRankRequest_11000511 {
      int32 activityId = 1;            // 活动 ID（默认 52）
      int64 guildId = 2;               // 目标宗门 ID（传 0 默认查本人锁定宗门或当前宗门）
      int32 page = 3;                  // 页码（从 1 开始）
      int32 pageSize = 4;              // 每页条数（1 ~ 100）
    }

    message ActivityCrossGuildWarMemberRankResponse_11000512 {
      int32 activityId = 1;                              // 活动 ID
      int64 guildId = 2;                                 // 实际查询的宗门 ID
      int32 totalCount = 3;                              // 宗门内参战锁定成员总数
      int32 page = 4;                                    // 当前页码
      int32 pageSize = 5;                                // 每页条数
      repeated CrossGuildWarMemberRankEntry entries = 6; // 成员贡献排行分页列表
      CrossGuildWarMemberRankEntry myMemberEntry = 7;    // 本人在该宗门的贡献排名条目
    }
    ```

- **DC-04 [BR-06] 逐字段协议核对表（对齐 `proto-rules.md` 7.2 节，覆盖 `11000501~11000512` 及全部子结构共计 92 字段）**：

| 字段 / 编号 | 来源与权威方 | 静态或动态 | 类型 / 单位 / 缺省或空集合含义 | 接收方与权限 | 兼容 / 发布顺序 | 验证断言 |
|---|---|---|---|---|---|---|
| `StrongholdInfo.strongholdId` (1) | Cross `strongholds` + `ActivityCrossGuildWarConfig.strongholdIds`，服务端权威 | 静态配置 ID（动态实例主键） | `int32`；正整数据点 ID（无缺省 0 值，必属配置） | 当前登录玩家 | 新增结构；客户端按此 ID 查静态表获名称/门槛/霸主加分 | 返回值必存在于 `cfg.strongholdIds` 且按配置顺序去重 |
| `StrongholdInfo.ownerGuildId` (2) | Cross `GuildWarStrongholdState.ownerGuildId`，服务端权威 | 动态状态 | `int64`；宗门 ID，缺省 `0` 表示无人占领 | 当前登录玩家 | 新增结构字段；不直接透传 Guild 邮箱对象 | `0` 或当前霸主宗门 ID；严格超越原分才变更 |
| `StrongholdInfo.ownerGuildName` (3) | Game 无锁透传 `SimpleGuild.name`（兜底 `"宗门#"+id`）经 Cross 存档 | 动态展示 | `string`；宗门名称，缺省 `""` 表示无人占领 | 当前登录玩家 | 新增结构字段；缓存缺失允许兜底名称 | 无人占领为空串，有人占领非空 |
| `StrongholdInfo.ownerGuildIcon` (4) | Game 无锁透传 `SimpleGuild.icon`（兜底 `0`）经 Cross 存档 | 动态展示 | `int32`；图标 ID，缺省 `0` 表示无人占领或默认图标 | 当前登录玩家 | 新增结构字段 | 与占领宗门最后一次成功出征透传一致 |
| `StrongholdInfo.ownerGuildServerId` (5) | Game 无锁透传 `SimpleGuild.serverId`（兜底玩家区服）经 Cross 存档 | 动态展示 | `string`；逻辑区服 ID，缺省 `""` 表示无人占领 | 当前登录玩家 | 新增结构字段 | 无人占领为空串，占领后非空 |
| `StrongholdInfo.ownerScore` (6) | Cross `GuildWarStrongholdState.ownerScore`，服务端权威 | 动态数值 | `int64`（战功积分）；缺省 `0` 表示无人占领 | 当前登录玩家 | 新增结构字段 | `ownerGuildId > 0` 时必满足 `ownerScore >= occupyMinScore` |
| `StrongholdInfo.myGuildScore` (7) | Cross `guilds.get(effectiveGuildId).strongholdScores`，服务端权威 | 动态数值 | `int64`（战功积分）；缺省 `0` 表示本宗门未攻打该据点或无宗门 | 当前登录玩家 | 新增结构字段；优先按 `lockedGuildId` 查，否则按 `currentGuildId` | `myGuildScore >= 0` 且与该宗门攻打本据点累计战功严格相等 |
| `GuildRankEntry.rank` (1) | Cross `ensureGuildRankCacheUpToDate()` 实时/锁定排名，服务端权威 | 动态排名 | `int32`（1-based）；缺省 `0` 表示未参战未上榜 | 当前登录玩家 | 新增结构字段 | 上榜条目连续 `1..totalCount`，未参战为 `0` |
| `GuildRankEntry.guildId` (2) | Cross `GuildWarGuildRecord.guildId`，服务端权威 | 动态归属 ID | `int64`；缺省 `0` 表示未锁定且无当前宗门占位条目 | 当前登录玩家 | 新增结构字段 | 排行榜列表中 `guildId` 非 `0` 且唯一去重 |
| `GuildRankEntry.guildName` (3) | Game 无锁透传 `SimpleGuild.name` 经 Cross 存档，服务端权威 | 动态展示 | `string`；宗门名称，缺省 `""`（有 `guildId` 无缓存兜底 `"宗门#"+id`） | 当前登录玩家 | 新增结构字段 | 上榜宗门名称非空 |
| `GuildRankEntry.guildIcon` (4) | Game 无锁透传 `SimpleGuild.icon` 经 Cross 存档 | 动态展示 | `int32`；图标 ID，缺省 `0` 表示默认图标 | 当前登录玩家 | 新增结构字段 | 非负整数 |
| `GuildRankEntry.guildServerId` (5) | Game 无锁透传 `SimpleGuild.serverId` 经 Cross 存档 | 动态展示 | `string`；所属区服 ID，缺省 `""` | 当前登录玩家 | 新增结构字段 | 上榜宗门所属区服非空 |
| `GuildRankEntry.baseScore` (6) | Cross `GuildWarGuildRecord.baseScore`，服务端权威 | 动态累计 | `int64`（基础战功分）；缺省 `0` | 当前登录玩家 | 新增结构字段 | 等于该宗门下所有锁定成员 `score` 之和 |
| `GuildRankEntry.strongholdBonusScore` (7) | Cross `GuildWarGuildRecord.strongholdBonusScore`，服务端权威 | 动态终场加分 | `int64`（据点霸主加分）；`START` 期固定 `0`，`CLOSE` 期为占领据点 `bonusScore` 之和 | 当前登录玩家 | 新增结构字段 | `START` 期为 `0`；`onEnd()` 后精确等于当前占领据点 `bonusScore` 之和 |
| `GuildRankEntry.totalScore` (8) | Cross `baseScore + strongholdBonusScore`，服务端权威 | 动态总分 | `int64`（宗门总战功）；缺省 `0` | 当前登录玩家 | 新增结构字段 | 严格等于 `baseScore + strongholdBonusScore` |
| `GuildRankEntry.ownedStrongholdCount` (9) | Cross 统计 `strongholds` 中 `ownerGuildId == guildId` 数量，服务端权威 | 动态统计 | `int32`（占领据点数）；缺省 `0` | 当前登录玩家 | 新增结构字段 | `0 <= ownedStrongholdCount <= cfg.strongholdIds.length` |
| `MemberRankEntry.rank` (1) | Cross `ensureMemberRankCacheUpToDate(targetGuildId)` 排名，服务端权威 | 动态排名 | `int32`（1-based）；缺省 `0` 表示未在该宗门锁定参战 | 当前登录玩家 | 新增结构字段 | 列表内连续 `1..totalCount` |
| `MemberRankEntry.playerId` (2) | Cross `GuildWarMemberRecord.playerId`，服务端权威 | 动态玩家 ID | `int64`；缺省 `0` 表示空占位条目 | 当前登录玩家 | 新增结构字段 | 列表内 `playerId` 均为该宗门锁定参战玩家且不重复 |
| `MemberRankEntry.playerName` (3) | Game 透传 `player.getData().getName()` 经 Cross 存档，服务端权威 | 动态展示 | `string`；玩家昵称，缺省 `""` | 当前登录玩家 | 新增结构字段 | 参战成员昵称非空 |
| `MemberRankEntry.serverId` (4) | Game 透传 `player.getServerId()` 经 Cross 存档，服务端权威 | 动态展示 | `string`；所属逻辑区服 ID，缺省 `""` | 当前登录玩家 | 新增结构字段 | 参战成员区服非空 |
| `MemberRankEntry.score` (5) | Cross `GuildWarMemberRecord.score`，服务端权威 | 动态累计 | `int64`（个人累计战功）；缺省 `0` | 当前登录玩家 | 新增结构字段 | 成员贡献按 `score` 降序、`updateTime` 升序、`playerId` 升序排列 |
| `11000501.activityId` (1, C->S) | 客户端传入，服务端 `ActivityManager(52)` 核验 | 静态配置 ID | `int32`；无缺省有效值，必为已配置且启用 `type=18` ID | 当前登录玩家 | 新增独立请求号 | 非法/禁用/非 `type=18` 返 `config_data_not_found(56)` |
| `11000502.activityId` (1, S->C) | 服务端配置 ID 回显，服务端权威 | 静态配置 ID | `int32`；当前查询的活动 ID（52） | 当前登录玩家 | 新增消息 | 与请求有效 `activityId` 一致 |
| `11000502.scopeKey` (2, S->C) | `DefaultActivityScopeResolver#resolveScopeKey` 服务端权威 | 动态作用域 | `string`；如 `"group_1"`（沙盒 `"group_9998"`），缺省 `""` | 当前登录玩家 | 新增消息 | 与 Cross 所在战区 `scopeKey` 一致 |
| `11000502.crossActivityUid` (3, S->C) | `CrossGuildWarPlayerActivity.crossActivityUid` 与目录一致，服务端权威 | 动态实例 ID | `int64`；雪花/分段活动 UID，无 `0` 值 | 当前登录玩家 | 新增消息 | `crossActivityUid > 0` 且等于 Redis 目录活跃 UID |
| `11000502.state` (4, S->C) | `CrossGuildWarActivity.state` / `ActivityStateManager`，服务端权威 | 动态状态 | `int32`（`2=START`, `3=CLOSE`）；缺省 `0` | 当前登录玩家 | 新增消息 | `VIEW` 已被前置拦截；返回仅 `2` 或 `3` |
| `11000502.lockedGuildId` (5, S->C) | Cross `members.get(playerId).lockedGuildId`，服务端权威 | 动态锁定状态 | `int64`；缺省 `0` 表示未参战尚未锁定宗门 | 当前登录玩家 | 新增消息 | 首次出征前 `0`，出征后固定 `lockedGuildId` 至换期 |
| `11000502.currentGuildId` (6, S->C) | Game `player.getGuildId()` 无锁读取，服务端权威 | 动态归属 | `int64`；缺省 `0` 表示当前无宗门 | 当前登录玩家 | 新增消息；不调用 Cross Guild 邮箱 | 与玩家本地 `GuildModule` 实时归属一致 |
| `11000502.myScore` (7, S->C) | Cross `members.get(playerId).score`（同步本地镜像），服务端权威 | 动态累计 | `int64`（战功）；缺省 `0` | 当前登录玩家 | 新增消息 | 未参战 `0`，参战后与各次出征净累加严格一致 |
| `11000502.dailyUsedCount` (8, S->C) | Game `CrossGuildWarPlayerActivity.dailyUsedCount`（已跨天收敛），服务端权威 | 动态每日计数 | `int32`（次）；缺省 `0`，跨天自动清 `0` | 当前登录玩家 | 新增消息 | `0 <= dailyUsedCount <= dailyFreeTimes + dailyBoughtCount` |
| `11000502.dailyBoughtCount` (9, S->C) | Game `CrossGuildWarPlayerActivity.dailyBoughtCount`（已跨天收敛），服务端权威 | 动态每日计数 | `int32`（次）；缺省 `0`，跨天自动清 `0` | 当前登录玩家 | 新增消息 | `0 <= dailyBoughtCount <= cfg.dailyBuyLimit` |
| `11000502.remainingTimes` (10, S->C) | Game `max(0, dailyFreeTimes + dailyBoughtCount - dailyUsedCount)`，服务端权威 | 动态派生计数 | `int32`（次）；缺省 `0` 表示今日无剩余次数 | 当前登录玩家 | 新增消息 | 严格等于总可用减已用且非负 |
| `11000502.strongholds` (11, S->C) | Cross `strongholds` 实时列表，服务端权威 | 动态全量列表 | `repeated CrossGuildWarStrongholdInfo`；按 `cfg.strongholdIds` 排序，空表示异常无配置 | 当前登录玩家 | 新增消息 | 数量等于配置据点数，无重复 `strongholdId` |
| `11000502.myGuildSummary` (12, S->C) | Cross `sortedGuildRankCache` 检索锁定或当前宗门条目，服务端权威 | 动态概要 | `CrossGuildWarGuildRankEntry`；未参战且无宗门时为空条目（`rank=0`, `totalScore=0`） | 当前登录玩家 | 新增消息 | `lockedGuildId > 0` 时与榜内对应宗门完全一致 |
| `11000502.unlockedPersonalMilestoneIds` (13, S->C) | Cross 按 `myScore` 比对 `personalMilestoneThresholds`，服务端权威 | 动态全量列表 | `repeated int32`（1-based 升序去重）；空列表表示未达任何个人档位 | 当前登录玩家 | 新增消息 | 仅包含 `myScore >= threshold` 的档位 ID |
| `11000502.claimedPersonalMilestoneIds` (14, S->C) | Game `claimedPersonalMilestoneIds` 原子集合，服务端权威 | 动态全量列表 | `repeated int32`（1-based 升序去重）；空列表表示未领 | 当前登录玩家 | 新增消息 | 必为已解锁个人档位的子集，换期清空 |
| `11000502.unlockedGuildMilestoneIds` (15, S->C) | Cross 按锁定宗门总分与 `myScore >= minParticipateScore` 计算，服务端权威 | 动态全量列表 | `repeated int32`（1-based 升序去重）；空列表表示未锁定/未达门槛/未达档位 | 当前登录玩家 | 新增消息 | `lockedGuildId == 0` 或不足门槛时严格为空 |
| `11000502.claimedGuildMilestoneIds` (16, S->C) | Game `claimedGuildMilestoneIds` 原子集合，服务端权威 | 动态全量列表 | `repeated int32`（1-based 升序去重）；空列表表示未领 | 当前登录玩家 | 新增消息 | 必为已解锁宗门档位的子集，换期清空 |
| `11000502.endTime` (17, S->C) | Cross `CrossGuildWarActivity.endTime`，服务端权威 | 周期边界时间戳 | `int64`（毫秒时间戳）；缺省 `0` 表示未设 | 当前登录玩家 | 新增消息 | 与 `ActivityConfig(52).endTime` 毫秒值一致 |
| `11000502.destroyTime` (18, S->C) | Cross `CrossGuildWarActivity.destroyTime`，服务端权威 | 周期边界时间戳 | `int64`（毫秒时间戳）；缺省 `0` 表示未设 | 当前登录玩家 | 新增消息 | `destroyTime >= endTime` |
| `11000503.activityId` (1, C->S) | 客户端传入，服务端核验 `ActivityManager(52)` 且 `type=18` | 静态配置 ID | `int32`；必属合法启用活动 ID | 当前登录玩家 | 新增消息 | 非法返 `config_data_not_found(56)` |
| `11000503.strongholdId` (2, C->S) | 客户端传入，Game 与 Cross 双侧核验属于 `cfg.strongholdIds` | 静态据点 ID | `int32`；必大于 `0` 且在配置列表内 | 当前登录玩家（须有宗门、未换会、未超次） | 新增消息；防伪造越界 ID | 非法据点返 `458` 且绝不扣减次数 |
| `11000503.score` (3, C->S) | 客户端传入，Game 与 Cross 双侧核验合法区间 `(0, maxSingleScore]` | 动态上报名次战功 | `int64`（战功）；须满足 `0 < score <= cfg.maxSingleScore` | 当前登录玩家 | 新增消息；防负数/0/超大作弊值 | `score <= 0` 或 `score > maxSingleScore` 返 `52` 且绝不扣次数 |
| `11000504.activityId` (1, S->C) | 服务端配置 ID 回显，服务端权威 | 静态配置 ID | `int32`；活动 ID（52） | 当前登录玩家 | 新增消息 | 等于请求有效 `activityId` |
| `11000504.effectiveScore` (2, S->C) | Cross `attack_stronghold` 实际有效记分，服务端权威 | 动态增量 | `int64`（战功）；本次有效计入分值 | 当前登录玩家 | 新增消息 | `effectiveScore == req.score` 且 `> 0` |
| `11000504.myScore` (3, S->C) | Cross 更新后 `member.score`，服务端权威 | 动态累计 | `int64`（战功）；更新后个人累计总战功 | 当前登录玩家 | 新增消息 | 精确等于攻打前 `myScore + effectiveScore` |
| `11000504.lockedGuildId` (4, S->C) | Cross 更新后 `member.lockedGuildId`，服务端权威 | 动态锁定归属 | `int64`；玩家锁定参战宗门 ID | 当前登录玩家 | 新增消息 | 非 `0` 且等于玩家当前宗门 ID |
| `11000504.guildTotalScore` (5, S->C) | Cross 更新后 `guild.getTotalScore()`，服务端权威 | 动态累计 | `int64`（战功）；更新后锁定宗门总战功 | 当前登录玩家 | 新增消息 | `START` 期等于锁定宗门最新 `baseScore` |
| `11000504.guildRank` (6, S->C) | Cross `ensureGuildRankCacheUpToDate()` 最新名次，服务端权威 | 动态排名 | `int32`（1-based）；`>= 1` | 当前登录玩家 | 新增消息 | 与并发排序结果一致 |
| `11000504.strongholdId` (7, S->C) | Cross 实际攻打据点 ID，服务端权威 | 静态据点 ID | `int32`；与请求一致 | 当前登录玩家 | 新增消息 | 存在于 `cfg.strongholdIds` |
| `11000504.guildStrongholdScore` (8, S->C) | Cross 更新后 `guild.strongholdScores.get(strongholdId)`，服务端权威 | 动态累计 | `int64`（积分）；本宗门在该据点最新积分 | 当前登录玩家 | 新增消息 | 精确等于原分 + `effectiveScore` |
| `11000504.ownerGuildId` (9, S->C) | Cross 判定后 `sh.ownerGuildId`，服务端权威 | 动态霸主 ID | `int64`；`0` 表示均未达占领门槛 | 当前登录玩家 | 新增消息 | 仅严格超过原分且达门槛才变为新宗门 ID，同分保权 |
| `11000504.ownerGuildName` (10, S->C) | Cross 判定后 `sh.ownerGuildName`，服务端权威 | 动态展示 | `string`；霸主宗门名称，`""` 表示无人占领 | 当前登录玩家 | 新增消息 | 与 `ownerGuildId` 对应 |
| `11000504.ownerScore` (11, S->C) | Cross 判定后 `sh.ownerScore`，服务端权威 | 动态数值 | `int64`（积分）；`0` 表示无人占领 | 当前登录玩家 | 新增消息 | 占领状态下精确等于霸主据点当前分 |
| `11000504.captured` (12, S->C) | Cross 本次出征是否触发首次占领或易主，服务端权威 | 动态增量布尔 | `bool`；`true` 表示本次易主/首占，`false` 表示自守加分/未超原主 | 当前登录玩家 | 新增消息 | 自家连打不误置 `true`，同分不置 `true` |
| `11000504.dailyUsedCount` (13, S->C) | Game 成功返回后递增的 `dailyUsedCount`，服务端权威 | 动态计数 | `int32`（次）；本次成功后必定 `+1` | 当前登录玩家 | 新增消息 | 失败绝不递增；成功后 `== preUsed + 1` |
| `11000504.remainingTimes` (14, S->C) | Game `max(0, free + bought - used)`，服务端权威 | 动态计数 | `int32`（次）；本次成功后必定 `-1` | 当前登录玩家 | 新增消息 | 严格等于总次数减已用次数 |
| `11000504.unlockedPersonalMilestoneIds` (15, S->C) | Cross 按更新后 `myScore` 计算，服务端权威 | 动态全量列表 | `repeated int32`（1-based 升序去重）；空表示无达标 | 当前登录玩家 | 新增消息 | 同步至本地 `cachedUnlockedPersonalMilestoneIds` |
| `11000504.unlockedGuildMilestoneIds` (16, S->C) | Cross 按更新后宗门分与参战门槛计算，服务端权威 | 动态全量列表 | `repeated int32`（1-based 升序去重）；空表示无达标 | 当前登录玩家 | 新增消息 | 同步至本地 `cachedUnlockedGuildMilestoneIds` |
| `11000505.activityId` (1, C->S) | 客户端传入，服务端核验 `ActivityManager(52)` 且 `type=18` | 静态配置 ID | `int32`；必属合法启用活动 ID | 当前登录玩家 | 新增消息 | 非法返 `config_data_not_found(56)` |
| `11000505.rewardType` (2, C->S) | 客户端传入，服务端白名单校验仅 `1` 或 `2` | 静态动作枚举 | `int32`；`1=个人战功目标奖`，`2=锁定宗门战功阶段奖` | 当前登录玩家（允许退会领原锁定宗门） | 新增消息 | 非 `1`/`2` 返 `request_parameter_error(52)` |
| `11000505.milestoneId` (3, C->S) | 客户端传入，服务端校验配置数组越界与已领集合 | 静态档位下标+1 | `int32`（1-based）；`1 <= milestoneId <= thresholds.length` | 当前登录玩家 | 新增消息 | 越界返 `52`、未达标返 `55`、重复返 `51` |
| `11000506.activityId` (1, S->C) | 服务端配置 ID 回显，服务端权威 | 静态配置 ID | `int32`；活动 ID（52） | 当前登录玩家 | 新增消息 | 与请求一致 |
| `11000506.rewardType` (2, S->C) | 服务端确认的领取类型，服务端权威 | 静态枚举 | `int32`；`1` 或 `2` | 当前登录玩家 | 新增消息 | 与请求一致 |
| `11000506.milestoneId` (3, S->C) | 服务端确认的里程碑档位 ID，服务端权威 | 静态档位 | `int32`（1-based） | 当前登录玩家 | 新增消息 | 与请求一致 |
| `11000506.rewards` (4, S->C) | `PlayerHelper.addResources(..., OpType.CrossGuildWar)` 返回，服务端权威 | 动态增量奖励 | `repeated RewardInfo`；空表示异常无实际发奖（`notify=false` 防重弹 `RewardPush`） | 当前登录玩家 | 遵循 `proto-rules.md` 6.2：显式返回真实发放结果 | 明细与玩家实际资源净增量 100% 一致，重试不重复发 |
| `11000506.claimedPersonalMilestoneIds` (5, S->C) | Game `claimedPersonalMilestoneIds` 最新快照，服务端权威 | 动态全量列表 | `repeated int32`（1-based 升序去重）；空表示未领任何个人奖 | 当前登录玩家 | 新增消息 | `rewardType=1` 成功后包含本次 `milestoneId` |
| `11000506.claimedGuildMilestoneIds` (6, S->C) | Game `claimedGuildMilestoneIds` 最新快照，服务端权威 | 动态全量列表 | `repeated int32`（1-based 升序去重）；空表示未领任何宗门奖 | 当前登录玩家 | 新增消息 | `rewardType=2` 成功后包含本次 `milestoneId` |
| `11000507.activityId` (1, C->S) | 客户端传入，服务端核验 `ActivityManager(52)` 且 `type=18` | 静态配置 ID | `int32`；必属合法启用活动 ID | 当前登录玩家 | 新增消息 | 非法返 `config_data_not_found(56)` |
| `11000508.activityId` (1, S->C) | 服务端配置 ID 回显，服务端权威 | 静态配置 ID | `int32`；活动 ID（52） | 当前登录玩家 | 新增消息；扣费通过隐式 `GoodsUpdatePush_55003501` 下发 | 余额不足返 `60`、超限返 `108`、换会返 `457`、无宗门返 `411` |
| `11000508.dailyBoughtCount` (2, S->C) | Game `dailyBoughtCount` 更新值，服务端权威 | 动态每日计数 | `int32`（次）；`1 <= dailyBoughtCount <= cfg.dailyBuyLimit` | 当前登录玩家 | 新增消息 | 成功买次后严格 `== preBought + 1`，失败不增 |
| `11000508.remainingTimes` (3, S->C) | Game `max(0, free + bought - used)`，服务端权威 | 动态派生计数 | `int32`（次）；本次购买后严格 `+1` | 当前登录玩家 | 新增消息 | 与 `GoodsUpdatePush_55003501` 资产扣除同步原子生效 |
| `11000509.activityId` (1, C->S) | 客户端传入，服务端核验 `ActivityManager(52)` 且 `type=18` | 静态配置 ID | `int32`；必属合法启用活动 ID | 当前登录玩家 | 新增消息 | 非法返 `config_data_not_found(56)` |
| `11000509.page` (2, C->S) | 客户端传入，服务端强制区间校验 `>= 1` | 动态分页参数 | `int32`（1-based）；`page < 1` 拒绝 | 当前登录玩家 | 新增消息 | `page <= 0` 返 `request_parameter_error(52)` |
| `11000509.pageSize` (3, C->S) | 客户端传入，服务端强制上限校验 `1..100` | 动态分页参数 | `int32`；`1 <= pageSize <= 100` | 当前登录玩家 | 新增消息；防止恶意拉大页内存打爆 | `pageSize < 1` 或 `> 100` 返 `52` |
| `11000510.activityId` (1, S->C) | 服务端配置 ID 回显，服务端权威 | 静态配置 ID | `int32`；活动 ID（52） | 当前登录玩家 | 新增消息 | 与请求一致 |
| `11000510.totalCount` (2, S->C) | Cross `sortedGuildRankCache.size()`（`CLOSE` 期读 `finalGuildRankList`），服务端权威 | 动态总数 | `int32`；缺省 `0` 表示暂无宗门参战 | 当前登录玩家 | 新增消息 | `>= 0` 且等于全战区参战宗门去重总数 |
| `11000510.page` (3, S->C) | 服务端确认的当前页码，服务端权威 | 动态回显 | `int32`（1-based） | 当前登录玩家 | 新增消息 | 与请求 `page` 一致 |
| `11000510.pageSize` (4, S->C) | 服务端确认的每页条数，服务端权威 | 动态回显 | `int32`（1~100） | 当前登录玩家 | 新增消息 | 与请求 `pageSize` 一致 |
| `11000510.entries` (5, S->C) | Cross 分页切片列表，服务端权威 | 动态分页列表 | `repeated CrossGuildWarGuildRankEntry`；按 `totalScore` 降序/`updateTime` 升序/`guildId` 升序；空表示超出总页数或无参战宗门 | 当前登录玩家 | 新增消息 | 条数 `<= pageSize`，排名严格连续无重复 |
| `11000510.myGuildEntry` (6, S->C) | Cross 按有效宗门 ID 查 `guildRankIndexCache`，服务端权威 | 动态单条 | `CrossGuildWarGuildRankEntry`；未锁定且无当前宗门或未上榜时 `rank=0` | 当前登录玩家 | 新增消息；退会保留 `lockedGuildId` 名次 | 优先匹配玩家 `lockedGuildId`，未锁时匹配 `currentGuildId` |
| `11000511.activityId` (1, C->S) | 客户端传入，服务端核验 `ActivityManager(52)` 且 `type=18` | 静态配置 ID | `int32`；必属合法启用活动 ID | 当前登录玩家 | 新增消息 | 非法返 `config_data_not_found(56)` |
| `11000511.guildId` (2, C->S) | 客户端传入（`0` 表示自动取锁定或当前宗门），服务端校验解析 | 动态查询目标 ID | `int64`；`<= 0` 自动取有效宗门，`> 0` 可查指定参赛宗门 | 当前登录玩家 | 新增消息；不访问 Cross Guild 邮箱 | 传 `0` 且无锁定亦无当前宗门返 `459` |
| `11000511.page` (3, C->S) | 客户端传入，服务端强制校验 `>= 1` | 动态分页参数 | `int32`（1-based） | 当前登录玩家 | 新增消息 | `page <= 0` 返 `52` |
| `11000511.pageSize` (4, C->S) | 客户端传入，服务端强制校验 `1..100` | 动态分页参数 | `int32`；`1 <= pageSize <= 100` | 当前登录玩家 | 新增消息 | 越界返 `52` |
| `11000512.activityId` (1, S->C) | 服务端配置 ID 回显，服务端权威 | 静态配置 ID | `int32`；活动 ID（52） | 当前登录玩家 | 新增消息 | 与请求一致 |
| `11000512.guildId` (2, S->C) | 服务端解析后的实际目标宗门 ID，服务端权威 | 动态目标 ID | `int64`；正整数宗门 ID | 当前登录玩家 | 新增消息 | `> 0` 且等于实际查询宗门 |
| `11000512.totalCount` (3, S->C) | Cross 目标宗门参战锁定成员总数，服务端权威 | 动态总数 | `int32`；缺省 `0` 表示该宗门暂无成员参战 | 当前登录玩家 | 新增消息 | `>= 0` 且等于 `guilds.get(guildId).memberIds.size()` |
| `11000512.page` (4, S->C) | 服务端确认的当前页码，服务端权威 | 动态回显 | `int32`（1-based） | 当前登录玩家 | 新增消息 | 与请求 `page` 一致 |
| `11000512.pageSize` (5, S->C) | 服务端确认的每页条数，服务端权威 | 动态回显 | `int32`（1~100） | 当前登录玩家 | 新增消息 | 与请求 `pageSize` 一致 |
| `11000512.entries` (6, S->C) | Cross 分页切片列表，服务端权威 | 动态分页列表 | `repeated CrossGuildWarMemberRankEntry`；按 `score` 降序/`updateTime` 升序/`playerId` 升序；空表示超出总页数或该宗门未参战 | 当前登录玩家 | 新增消息 | 仅含该宗门锁定参战成员（退会仍保留） |
| `11000512.myMemberEntry` (7, S->C) | Cross 查本人 `playerId` 在 `targetGuildId` 内的贡献条目，服务端权威 | 动态单条 | `CrossGuildWarMemberRankEntry`；本人未在该宗门参战时 `rank=0, score=0` | 当前登录玩家 | 新增消息 | 仅当本人 `lockedGuildId == targetGuildId` 时 `rank >= 1` |

- **DC-05 [BR-06] `protocol.bat` 生成与 `ActivityHandler` 自动桩体规范**：
  1. 在 `protocol/src/main/proto/ActivityMsg.proto` 追加上述定义后，在仓库根目录执行 `protocol.bat`（内部触发 `PbProtocolGenerator`、`Proto2Java` 与 `ClassGenerator`）；
  2. `PbProtocolGenerator` 自动校验 `11000501~11000512` 全部 `*Request` 与 `*Response_(Req+1)` 成对编号并生成 `ActivityMsg.java` 与 `PbProtocol.java`；
  3. 按已核实的 `ClassGenerator#getReqMethod(reqMessage, "Activity")` 规则（截取 `_` 前段并剔除 `"Activity"` 与 `"Request"` 后首字母小写），工具将在 `ActivityHandler.java` 自动注入 6 个 `putInvoker` 与对应 `private void` 方法桩：
     - `crossGuildWarInfo(NetClient, Object)`（对应 `ActivityCrossGuildWarInfoRequest_11000501`）
     - `crossGuildWarAttack(NetClient, Object)`（对应 `ActivityCrossGuildWarAttackRequest_11000503`）
     - `crossGuildWarReward(NetClient, Object)`（对应 `ActivityCrossGuildWarRewardRequest_11000505`）
     - `crossGuildWarBuyCount(NetClient, Object)`（对应 `ActivityCrossGuildWarBuyCountRequest_11000507`）
     - `crossGuildWarGuildRank(NetClient, Object)`（对应 `ActivityCrossGuildWarGuildRankRequest_11000509`）
     - `crossGuildWarMemberRank(NetClient, Object)`（对应 `ActivityCrossGuildWarMemberRankRequest_11000511`）
  4. **生成后核对要求**：确认 `ActivityMsg.proto` 无语法告警、`ActivityHandler#inititialize` 注册齐全部 6 个新 `putInvoker`、且 `mvn -pl protocol,game -DskipTests test-compile` 编译通过；严禁手改 `ActivityMsg.java` / `PbProtocol.java`。

---

## 3. 静态业务配置表与启动/热重载校验（DC-06 ~ DC-07）

- **DC-06 [BR-06] `ActivityCrossGuildWar` 表结构、`generate_excel.py` 源规格与 XML**：
  1. **`tools/generate_excel.py` JSON 规格**（用于生成 `ActivityCrossGuildWar.xlsx`，四行表头严格对齐 `config-rules.md` 5.2 节；不含 `boolean` 与 `LocalDateTime` 列，数组严格使用 `;` 与 `|`；其中 `strongholdIds`、`strongholdNames`、`strongholdOccupyMinScores`、`strongholdBonusScores` 统一声明为 `"cs"`，供客户端按 `strongholdId` 查表展示名称、占领门槛与终场加分）：
     ```json
     {
       "fileName": "ActivityCrossGuildWar.xlsx",
       "sheets": [
         {
           "name": "ActivityCrossGuildWar#跨服宗门争霸配置",
           "cs": ["cs", "cs", "s", "s", "cs", "cs", "cs", "s", "cs", "cs", "cs", "cs", "cs", "cs", "cs", "cs", "cs", "cs", "cs", "s"],
           "fields": [
             "ID", "warName", "groupSize", "zoneOverrides",
             "dailyFreeTimes", "dailyBuyLimit", "buyCosts", "maxSingleScore", "minParticipateScore",
             "strongholdIds", "strongholdNames", "strongholdOccupyMinScores", "strongholdBonusScores",
             "personalMilestoneThresholds", "personalMilestoneRewards",
             "guildMilestoneThresholds", "guildMilestoneRewards",
             "rankRanges", "rankRewards", "rankMailId"
           ],
           "types": [
             "int", "string", "int", "string",
             "int", "int", "int[][]", "long", "long",
             "int[]", "string[]", "long[]", "long[]",
             "long[]", "int[][]",
             "long[]", "int[][]",
             "int[][]", "int[][]", "int"
           ],
           "comments": [
             "活动ID(对应Activity表ID)", "争霸活动名称", "每战区默认区服数", "静态战区覆盖(serverId:groupId;...)",
             "每日免费出征次数", "每日最大可购次数", "阶梯购买消耗(id;count|...)", "单次上报最大合法战功", "宗门阶段奖与终榜邮件最低个人战功门槛",
             "可争夺据点ID列表", "可争夺据点名称列表", "各据点占领最低宗门累计分门槛", "各据点终场霸主额外加分",
             "个人战功目标里程碑阈值(递增)", "各个人里程碑奖励(id;cnt;id2;cnt2|...)",
             "宗门总战功阶段里程碑阈值(递增)", "各宗门里程碑奖励(id;cnt;id2;cnt2|...)",
             "宗门排行区间(min;max|...)", "各排名区间成员邮件奖励(id;cnt;id2;cnt2|...)", "终榜结算邮件ID(默认45)"
           ],
           "data": [
             [
               52, "九霄宗门争霸", 4, "",
               3, 3, "100001;50|100001;100|100001;150", 5000000, 1,
               "1;2;3", "青龙要塞;朱雀关隘;玄武皇城", "1000;2000;3000", "5000;8000;12000",
               "1000;5000;15000;30000",
               "100001;100;100002;5000|100001;200;100002;10000|100001;350;100002;20000|100001;600;100704;300",
               "5000;20000;50000;100000",
               "100001;150;100704;200|100001;300;100704;400|100001;500;100704;800|100001;1000;100704;1500",
               "1;1|2;3|4;10|11;50|51;999999",
               "100001;2000;100704;3000|100001;1200;100704;2000|100001;800;100704;1200|100001;400;100704;600|100001;150;100704;300",
               45
             ]
           ]
         }
       ]
     }
     ```
  2. **运行时 XML 文件**（同步部署至 `game/src/main/resources/xml/ActivityCrossGuildWar.xml` 与 `protocol/src/main/resources/xml/ActivityCrossGuildWar.xml`）：
     ```xml
     <?xml version="1.0" encoding="UTF-8"?>
     <ActivityCrossGuildWar>
         <ActivityCrossGuildWar ID="52"
             buyCosts="100001;50|100001;100|100001;150"
             dailyBuyLimit="3"
             dailyFreeTimes="3"
             groupSize="4"
             guildMilestoneRewards="100001;150;100704;200|100001;300;100704;400|100001;500;100704;800|100001;1000;100704;1500"
             guildMilestoneThresholds="5000;20000;50000;100000"
             maxSingleScore="5000000"
             minParticipateScore="1"
             personalMilestoneRewards="100001;100;100002;5000|100001;200;100002;10000|100001;350;100002;20000|100001;600;100704;300"
             personalMilestoneThresholds="1000;5000;15000;30000"
             rankMailId="45"
             rankRanges="1;1|2;3|4;10|11;50|51;999999"
             rankRewards="100001;2000;100704;3000|100001;1200;100704;2000|100001;800;100704;1200|100001;400;100704;600|100001;150;100704;300"
             strongholdBonusScores="5000;8000;12000"
             strongholdIds="1;2;3"
             strongholdNames="青龙要塞;朱雀关隘;玄武皇城"
             strongholdOccupyMinScores="1000;2000;3000"
             warName="九霄宗门争霸"
             zoneOverrides=""/>
     </ActivityCrossGuildWar>
     ```
  3. **Java Config、Manager 与导表边界规范**：
     - 正式配表链路为外部配置仓库 `../configs` + `x.dic.App` 导表 + `copy.bat` 同步生成产物；
     - `[AUDIT-EXEMPT: 仓库不含外部 ../configs 工程，本期采用与导表器输出 100% 同构的标准生成类脚手架，待接入 ../configs 后由 x.dic.App 重生成覆盖，类内严禁添加非配表字段]`；
     - `protocol/src/main/java/cn/game/protocol/generated/config/ActivityCrossGuildWarConfig.java`：**严格仅保留上述 20 个原始配表 `public final` 字段**（数组空串分别回退 `EmptyArrays.EMPTY_INT_ARRAY` / `EMPTY_LONG_ARRAY` / `EMPTY_STRING_ARRAY` / `EMPTY_INT_2D_ARRAY`），严禁向生成类内嵌 `parsedZoneOverrides` 等任何非配表衍生字段；`zoneOverrides` 解析与版本化缓存统一收口至 `CrossGuildWarConfigValidator` 与 `DefaultActivityScopeResolver`；
     - `protocol/src/main/java/cn/game/protocol/generated/manager/ActivityCrossGuildWarManager.java`：严格采用标准生成模板（继承 `ResourceListener`，单例 `instance()`，注册 `WatchServiceManager`，`load()` 加载 `xml/ActivityCrossGuildWar.xml` 并以 `DeepImmutables.map(...)` 冻结，提供 `get(int)`、`getNullable(int)`、`list()`），禁止手改 `load()` 注入业务校验；
     - `protocol/src/main/java/cn/game/protocol/generated/helper/ManagerHelper.java`：保留既有 `ActivityCrossWorldBossManager.instance().load();`，在 `ManagerHelper#init()` 中补充 `ActivityCrossGuildWarManager.instance().load();`。

- **DC-07 [BR-06, config-rules.md 8.2] 启动期与热重载合法性校验器（`CrossGuildWarConfigValidator`）**：
  - 新增 `game/src/main/java/cn/game/games/net/common/module/activity/CrossGuildWarConfigValidator.java`，在 `GameServer#start()` 与 `CrossServer#start()` 调用 `ManagerHelper.init()` 及既有 `CrossWorldBossConfigValidator` 初始化之后（完整保留既有 `CrossWorldBossConfigValidator.validateAll()` 与 `ActivityCrossWorldBossManager.instance().addReloadConsumer(...)` 不变）：
    1. 立即执行 `CrossGuildWarConfigValidator.validateAll()`；
    2. 注册既有 `ResourceListener` 热重载扩展点：**`ActivityCrossGuildWarManager.instance().addReloadConsumer(CrossGuildWarConfigValidator::validateAll)`**、**`ActivityManager.instance().addReloadConsumer(CrossGuildWarConfigValidator::validateAll)`** 与 `MailManager.instance().addReloadConsumer(CrossGuildWarConfigValidator::validateAll)`（利用 `ResourceListener#currentVersion()` 失效并刷新 `zoneOverrides` 解析缓存，禁止修改生成类 `Manager#load()`）。
  - **强制校验清单（任一违规均抛出 `IllegalStateException`，异常文本包含表名 `ActivityCrossGuildWar`、行 `ID`、字段名与非法值）**：
    1. **跨表存在性**：`ActivityManager.instance().list()` 中凡 `type == ActivityTypeEnum.CrossGuildWar.ID && !disable` 的配置，必须在 `ActivityCrossGuildWarManager.instance().getNullable(actCfg.ID)` 存在对应配置；
    2. **数值与战区参数**：`groupSize > 0`、`dailyFreeTimes >= 0`、`dailyBuyLimit >= 0`、`dailyFreeTimes + dailyBuyLimit > 0`、`maxSingleScore > 0`、`minParticipateScore >= 0`；
    3. **`zoneOverrides` 格式与版本化缓存**：若非空，按 `;` 分段每段必为 `serverId:groupId`，`serverId` 非空且不重复，`groupId > 0`；提供 `CrossGuildWarConfigValidator.resolveZoneOverrides(ActivityCrossGuildWarConfig)` 按 `ActivityCrossGuildWarManager.instance().currentVersion()` 缓存不可变 `Map<String, Integer>`；
    4. **购买消耗**：若 `dailyBuyLimit > 0`，强制校验 `buyCosts != null && buyCosts.length >= cfg.dailyBuyLimit`（确保每次可购阶梯均有明确消耗配置），每档长度必为 `>= 2` 的正偶数，且所有 `itemId > 0`、`count > 0`、`isValidRewardId(itemId)` 且 `!isCrossGuildUnsafeAsset(itemId)`；
    5. **据点数组对齐与合法性**：`strongholdIds.length > 0`、`strongholdIds.length == strongholdNames.length`、`strongholdIds.length == strongholdOccupyMinScores.length`、`strongholdIds.length == strongholdBonusScores.length`；所有 `strongholdId > 0` 且无重复；`strongholdNames[i]` 非空白；`strongholdOccupyMinScores[i] > 0`；`strongholdBonusScores[i] >= 0`；
    6. **个人里程碑与宗门里程碑**：两者均要求 `thresholds.length > 0 && thresholds.length == rewards.length`，阈值全部 `> 0` 且严格递增；每档奖励为正偶数长度、`count > 0`、`isValidRewardId(itemId)` 且 `!isCrossGuildUnsafeAsset(itemId)`（**严禁直接配置 `Asset.GuildPoint(100701)`、`Asset.GuildExp(100702)`、`Asset.GuildContribute(100703)`，且策划配表运维红线同步禁配会间接开箱掉落 `100701~100703` 的宝箱类道具**，防止 `PlayerHelper.addResources` 或后续开启宝箱触发 `GuildModule` `GetItem` 监听器发起 Cross `Guild` RPC）；
    7. **排行分段与邮件**：`rankRanges.length > 0 && rankRanges.length == rankRewards.length`；每项长度 `== 2`、`minRank >= 1`、`minRank <= maxRank`、首段 `minRank == 1`、相邻段连续不重叠不留缝（`rankRanges[i - 1][1] + 1 == rankRanges[i][0]`）；每档奖励合法且不含上述跨服公会资产（亦禁配间接掉落 `100701~100703` 的宝箱类道具）；`MailManager.instance().getNullable(cfg.rankMailId) != null`；
    8. **`isValidRewardId(int itemId)` 复用规范（不重复实现，不依赖 `@Deprecated ItemHelper.checkConfig`）**：**优先直接委托复用工作区已存在的 `CrossWorldBossConfigValidator.isValidRewardId(itemId)`**（已覆盖 `GoodsTypeEnum` 全资源表与 `SecretscriptManager#list()` 唯一索引检查），未知或空引用判 `false`；并独立提供 `isCrossGuildUnsafeAsset(int itemId)` 显式拦截 `100701`、`100702`、`100703`。

---

## 4. 战区分组 `ActivityScopeResolver` 与 `CrossActivityService` 多战区开启调度（DC-08 ~ DC-10）

- **DC-08 [BR-01, EX-06] `ActivityScopeResolver` 接口扩展与 `DefaultActivityScopeResolver` 战区分组策略（与 `CrossWorldBoss` 底座同口径）**：
  - `game/src/main/java/cn/game/games/net/common/module/activity/ActivityScopeResolver.java`：
    1. 保留现有签名：`String resolveScopeKey(ActivityConfig config, String serverId);`
    2. 新增默认方法（不破坏已有实现类与单测桩）：
       ```java
       /**
        * 解析指定活动当前应开启的全部去重作用域集合（用于 Cross Leader 多战区巡检调度）
        *
        * @param config 活动配置
        * @param servers 当前有效逻辑区服视图集合
        * @return 去重后的有序 scopeKey 集合
        */
       default Set<String> resolveActiveScopeKeys(ActivityConfig config, Collection<VirtualServerView> servers) {
           return Collections.singleton(resolveScopeKey(config, null));
       }
       ```
  - `game/src/main/java/cn/game/games/net/common/module/activity/DefaultActivityScopeResolver.java`：
    1. 新增常量与判定辅助：`ZONE_SCOPE_PREFIX = "group_"`、`DEFAULT_ZONE_GROUP_SIZE = 4`、`SANDBOX_CGW_SERVER_ID = "sandbox_cgw"`、`SANDBOX_CGW_GROUP_ID = 9998`、`SANDBOX_CGW_SCOPE_KEY = "group_9998"`；`isZoneGroupedActivity(ActivityConfig config)` 当 `config != null && config.type == ActivityTypeEnum.CrossGuildWar.ID` 返回 `true`（采用按 `config.type` 可扩展分派，与 `CrossWorldBoss(17)` 并行合入零冲突）。
    2. **`resolveScopeKey(ActivityConfig config, String serverId)` 精确规则**：
       - `config == null` -> `"all"`；
       - `config.openType == ActivityHelper.OPENTYPE_SERVER_OPEN_DAY` -> 沿用原逻辑校验 `serverId` 非空返回 `serverId.trim()`；
       - 若 `isZoneGroupedActivity(config)`：计算 `int groupId = resolveZoneGroupId(config, serverId)` 并返回 `"group_" + groupId`：
         - **优先级 0（非生产沙盒隔离战区）**：若 `ServerContext.getInstance().getRunMode() != null && !ServerContext.getInstance().getRunMode().isProduction()` 且 `SANDBOX_CGW_SERVER_ID.equals(serverId)`，固定返回 `9998`（`"group_9998"`，与 `CrossWorldBoss` 的 `"sandbox_cwb" -> "group_9999"` 及线上 `group_1` 100% 物理隔离）；
         - **优先级 1（静态覆盖映射）**：读取 `ActivityCrossGuildWarConfig warCfg = ActivityCrossGuildWarManager.instance().getNullable(config.ID)`，经 `CrossGuildWarConfigValidator.resolveZoneOverrides(warCfg)` 读取版本号绑定不可变映射，若 `serverId != null` 命中 `overrideGroupId > 0`，直接返回 `overrideGroupId`；
         - **优先级 2（`VirtualServerView.seq` 自动分桶）**：从 `ServerHelper.getServerOpenMap().get(serverId)` 读取视图（零改 `core/VirtualServerRegistry` 与 ZK）；若 `view != null && view.seq != null && view.seq > 0`，取 `groupSize = (warCfg != null && warCfg.groupSize > 0) ? warCfg.groupSize : DEFAULT_ZONE_GROUP_SIZE`，计算 `groupId = (view.seq - 1) / groupSize + 1`；
         - **优先级 3（安全兜底）**：若 `serverId` 为空、视图不存在或 `view.seq == null || view.seq <= 0`，**兜底归入 `1`（`"group_1"`）并记录 warn 日志**：`log.warn("跨服宗门争霸战区分组缺少有效区服序号，兜底归入 group_1: configId={}, serverId={}, seq={}", config.ID, serverId, view == null ? null : view.seq);`；
       - 其他 `OPENTYPE_DATE` 普通全局活动 -> 保持返回 `GLOBAL_SCOPE_KEY`（`"all"`）。
    3. **`resolveActiveScopeKeys(ActivityConfig config, Collection<VirtualServerView> servers)` 精确规则**：
       - `config == null` -> `Collections.singleton(GLOBAL_SCOPE_KEY)`；
       - `config.openType == ActivityHelper.OPENTYPE_SERVER_OPEN_DAY` -> 遍历 `servers` 过滤 `ActivityBase.canOpenForServer(config, v.ID)` 后收集 `resolveScopeKey(config, v.ID)` 返回 `LinkedHashSet`；
       - 若 `isZoneGroupedActivity(config)`：
         - 若 `servers == null || servers.isEmpty()`：记录 `log.warn(...)` 并返回 `Collections.singleton("group_1")`；
         - 否则遍历 `servers`（忽略 `null` 或空白 `ID`），逐服调用 `resolveScopeKey(config, v.ID)` 收集进 `LinkedHashSet<String>` 自动去重合并（若过滤后仍空则兜底 `group_1`）；
       - 其他普通全局 `OPENTYPE_DATE` 活动 -> 返回 `Collections.singleton(GLOBAL_SCOPE_KEY)`（`"all"`）。

- **DC-09 [BR-01, EX-06] `CrossActivityService` 多战区调度、新服动态加入、在线态补偿与 `VIEW` 期防护**：
  - `game/src/main/java/cn/game/games/net/cross/activity/service/CrossActivityService.java`：
    1. **扩展 `scopeResolver` 可注入性**：将 `scopeResolver` 改为 `private volatile ActivityScopeResolver scopeResolver = DefaultActivityScopeResolver.getInstance();` 并提供 `setScopeResolver(ActivityScopeResolver)`（传 `null` 回退默认实例）。
    2. **改造 `onLeaderScheduleCheckForConfig(ActivityConfig config)`**：
       - `OPENTYPE_SERVER_OPEN_DAY` 分支保持原逻辑不变；
       - `else` 分支：
         - 检查 `manager.canOpen(config)`；
         - 若 `config.openType == ActivityHelper.OPENTYPE_DATE && ActivityStateManager.getInstance().getState(config.ID) != ActivityState.START_VALUE` 则提前返回（`VIEW` 预告期不提前创建争霸战斗实例）；
         - 取 `Collection<VirtualServerView> servers = ServerHelper.getServerOpenMap().values();`，调用 `Set<String> scopeKeys = scopeResolver.resolveActiveScopeKeys(config, servers);`，遍历非空 `scopeKey` 调用 `ensureActivityLeader(config, scopeKey, null);`；
         - 对普通 `"all"` 全局活动返回 `{"all"}`，行为零变化；对 `CrossGuildWar(ID=52)` 为每个活跃战区唯一创建 1 个实例，锁键与目录键天然隔离。
    3. **改造 `onVirtualServerOpen(String serverId)`（支持新服动态归入已有/新战区）**：
       - 保留原 `OPENTYPE_SERVER_OPEN_DAY` 处理循环不变；
       - 新增遍历 `ActivityManager.instance().list()` 中 `config.isCross && config.isMultiplayer && DefaultActivityScopeResolver.isZoneGroupedActivity(config) && ClassManager.getInstance().hasServerActivityClass(config.type) && manager.canOpen(config) && ActivityStateManager.getInstance().getState(config.ID) == ActivityState.START_VALUE` 的配置，计算 `String scopeKey = scopeResolver.resolveScopeKey(config, serverId);` 并调用 `ensureActivityLeader(config, scopeKey, null);`。
    4. **重启恢复补充结算（`loadActivitiesFromDb`）**：
       - 在既有 `if (act.getState() == ActivityState.START_VALUE && act.getEndTime() > 0 && now >= act.getEndTime()) { act.end(); }` 之后补充：
         `else if (act.getState() == ActivityState.CLOSE_VALUE && act instanceof CrossGuildWarActivity warAct && !warAct.isRankSettled()) { warAct.compensateEndSettlement(); }`，消除重启恢复期间因 `CLOSE` 态未落盘 `rankSettled=true` 导致的遗漏发邮缺口。
    5. **在线态自动补偿重试结算（`periodicDirtySave()` 与 `onNewDay()`）**：
       - 在 `periodicDirtySave()`（每 5 秒调度）中：读取 `long now = DateUtil.currentTimeMillis();`，判定 `boolean needSettleRetry = act.getState() == ActivityState.CLOSE_VALUE && act instanceof CrossGuildWarActivity warAct && !warAct.isRankSettled() && warAct.canRetryEndSettlement(now);`；当 `act.isDirty() || needSettleRetry` 时进入 `runInActivityMailbox(act.getUid(), ...)`，**先于脏写判断**校验 `CLOSE_VALUE && warActInBox && !warActInBox.isRankSettled() && warActInBox.canRetryEndSettlement(DateUtil.currentTimeMillis())` 并调用 `warActInBox.compensateEndSettlement()`，随后再处理 `if (act.isDirty())` 落盘；
       - 在 `onNewDay()` 的 `runInActivityMailbox` 内 `if (act.getState() == ActivityState.START_VALUE && act.getEndTime() > 0 && now >= act.getEndTime()) { act.end(); }` 之后同样补充 `else if (act.getState() == ActivityState.CLOSE_VALUE && act instanceof CrossGuildWarActivity warAct && !warAct.isRankSettled() && warAct.canRetryEndSettlement(now)) { warAct.compensateEndSettlement(); }`；
       - 依托 `nextSettleRetryTime` 30 秒冷却，确保 DB 故障恢复后无需重启 CrossServer 即可在邮箱内自动完成补结算与 `Mail 45` 投递，且故障持续期间不高频刷屏日志。

- **DC-10 [BR-04, EX-05] `CrossActivityStore#saveOrThrow` 与 `CrossActivityService#flushActivityInMailbox`**：
  - `CrossActivityStore` 新增 `default void saveOrThrow(GameActivity activity) { save(activity); }`：
    - `DefaultCrossActivityStore` 覆写 `saveOrThrow(GameActivity)`：当 `SpringContextLoader.getContext() != null` 时执行 `DAO.executeSync(GameActivityMapper.class, MapperConstant.insertOrUpdate, activity)`，捕获异常后记录 `log.error("Failed to saveOrThrow GameActivity uid={}", activity.getId(), e)` 并重抛 `IllegalStateException`，绝不吞异常；
    - `InMemoryCrossActivityStore` 覆写 `saveOrThrow(GameActivity)` 并新增 `setFailNextSave(boolean)` 故障注入开关，模拟 DB 失败时不递增 `saveCount` 且不写入内存表。
  - `CrossActivityService` 新增 `public void flushActivityInMailbox(CrossActivityBase activity)`：
    - 确保在目标 `activity.getUid()` 邮箱内执行，构建 `GameActivity` 实体并调用 `store.saveOrThrow(entity)`，**仅在 `saveOrThrow` 成功返回后**才执行 `activity.clearDirty()` 与 `activity.setLastSaveTime(DateUtil.currentTimeMillis())`。

---

## 5. Cross 侧权威状态模型、双邮箱解耦记账与异步结算（DC-11 ~ DC-14）

- **DC-11 [BR-02, SERIALIZE] `CrossGuildWarActivity` 类结构、持久化字段与序列化兼容性**：
  - 类路径：`game/src/main/java/cn/game/games/net/cross/activity/impl/CrossGuildWarActivity.java`
  - 注解与声明：`@ActivityType(type = ActivityTypeEnum.CrossGuildWar)`、`@JsonIgnoreProperties(ignoreUnknown = true)`、`public class CrossGuildWarActivity extends CrossActivityBase`（显式 `non-final`、保留无参构造，兼容 `JsonUtil#toJsonStringWithType` / `parseObjectWithType`）。
  - **动作与奖励类型常量**：
    - `ACTION_QUERY_DETAIL = "query_detail"`
    - `ACTION_ATTACK_STRONGHOLD = "attack_stronghold"`
    - `ACTION_CLAIM_MILESTONE = "claim_milestone"`
    - `ACTION_QUERY_GUILD_RANK = "query_guild_rank"`
    - `ACTION_QUERY_MEMBER_RANK = "query_member_rank"`
    - `ACTION_ACCEPTANCE_RESET = "acceptance_reset"`
    - `REWARD_TYPE_PERSONAL = 1`
    - `REWARD_TYPE_GUILD = 2`
  - **持久化字段（均为 `non-final`、标准可变集合）**：
    - `protected Map<Integer, GuildWarStrongholdState> strongholds = new HashMap<>();`
    - `protected Map<Long, GuildWarGuildRecord> guilds = new HashMap<>();`
    - `protected Map<Long, GuildWarMemberRecord> members = new HashMap<>();`
    - `protected List<GuildWarRankSnapshotEntry> finalGuildRankList = new ArrayList<>();`
    - `protected boolean rankSettled;`
  - **嵌入式可序列化 POJO**（均为 `public static class`、**`non-final`**、含无参构造、`@JsonIgnoreProperties(ignoreUnknown = true)`，不使用 Java `record`）：
    - `GuildWarStrongholdState`：`int strongholdId`, `String name`, `long ownerGuildId`, `String ownerGuildName`, `int ownerGuildIcon`, `String ownerGuildServerId`, `long ownerScore`, `long occupyTime`
    - `GuildWarGuildRecord`：`long guildId`, `String guildName`, `int guildIcon`, `String guildServerId`, `long baseScore`, `long strongholdBonusScore`, `long updateTime`, `Map<Integer, Long> strongholdScores = new HashMap<>()`, `Set<Long> memberIds = new HashSet<>()`（`@JsonIgnore public long getTotalScore() { return baseScore + strongholdBonusScore; }`）
    - `GuildWarMemberRecord`：`long playerId`, `String playerName`, `String serverId`, `long lockedGuildId`, `long score`, `long updateTime`
    - `GuildWarRankSnapshotEntry`：`int rank`, `long guildId`, `String guildName`, `int guildIcon`, `String guildServerId`, `long baseScore`, `long strongholdBonusScore`, `long totalScore`, `int ownedStrongholdCount`
  - **瞬态缓存、重试冷却与可注入 SPI（全部同时标注 `@JsonIgnore` 与 `transient`）**：
    - `@JsonIgnore private transient List<GuildWarRankSnapshotEntry> sortedGuildRankCache = new ArrayList<>();`
    - `@JsonIgnore private transient Map<Long, Integer> guildRankIndexCache = new HashMap<>();`
    - `@JsonIgnore private transient boolean guildRankCacheDirty = true;`
    - `@JsonIgnore private transient Map<Long, List<GuildWarMemberRecord>> sortedGuildMembersCache = new HashMap<>();`
    - `@JsonIgnore private transient Set<Long> dirtyMemberRankGuildIds = new HashSet<>();`
    - `@JsonIgnore private transient long nextSettleRetryTime;`（终场持久化失败后设置 30 秒冷却时间戳，默认 `0L`）
    - 提供状态判定方法：`public boolean isRankSettled() { return rankSettled; }` 与 `public boolean canRetryEndSettlement(long now) { return !rankSettled && now >= nextSettleRetryTime; }`；
    - **可注入异步发邮 SPI**：`CrossGuildWarMailSender`（`@FunctionalInterface void sendMail(long receiverId, int mailId, List<Goods> goods, boolean notify)`），默认绑定 `MailHelper::sendMail`，提供 `setMailSender` 与 `resetMailSender` 供单测零外部依赖拦截断言结算邮件参数与次数。
  - **启动初始化契约 `onStart()`**：
    - 读取 `ActivityCrossGuildWarConfig cfg = ActivityCrossGuildWarManager.instance().getNullable(this.id);`，若配置缺失记录 `log.error(...)` 并抛出 `IllegalStateException`；
    - 清空 `strongholds`、`guilds`、`members`、`finalGuildRankList`、`rankSettled = false`、`nextSettleRetryTime = 0L` 与瞬态缓存；
    - 按 `cfg.strongholdIds` 与 `cfg.strongholdNames` 初始化全部据点（`ownerGuildId = 0L`, `ownerScore = 0L`, `occupyTime = 0L`），置 `guildRankCacheDirty = true`。
  - **冷恢复契约 `afterLoadFromDb()`**：
    - 对反序列化后可能为 `null` 的集合字段及内部 `strongholdScores` / `memberIds` 与瞬态集合做空初始化，置 `this.nextSettleRetryTime = 0L;`（重启恢复允许立即可补结算）；
    - 对照 `ActivityCrossGuildWarConfig` 补齐缺失的新增据点条目（不覆盖已有占领态）；
    - 若 `this.state == ActivityState.CLOSE_VALUE && !this.rankSettled` 记录 `log.warn("跨服宗门争霸重启恢复检测到 CLOSE 期尚未完成排名发邮结算: uid={}, scopeKey={}", uid, scopeKey)`（供 `loadActivitiesFromDb` / `periodicDirtySave` 调用 `compensateEndSettlement()`）；
    - 重建 `sortedGuildRankCache`、`guildRankIndexCache` 并标记 `dirtyMemberRankGuildIds` 全量待重建。

- **DC-12 [BR-02, BR-03, EX-01, EX-02, EX-03] `executePlayerAction` JSON DTO 契约与单邮箱自治记账逻辑**：
  - 所有玩家读写交互均经 `CrossActivityService#runInActivityMailbox(activityUid, ...)` 串行执行，**严禁访问 `Guild` 邮箱/`GuildManager`/`GuildServiceInterface`，严禁反向阻塞等待 Game**；DTO 放在 `cn.game.games.net.cross.activity.dto.CrossGuildWarPayloads`（均 `non-final` + 无参构造）：
    1. `ACTION_QUERY_DETAIL`：
       - 入参 `{playerId, currentGuildId, lockedGuildId}`；允许 `START` 或 `CLOSE`（否则 `not_open(58)`）；不标脏；
       - 刷新 `ensureGuildRankCacheUpToDate()`，返回个人权威 `myScore`、`lockedGuildId`（以 Cross `members.get(playerId)` 为准，未参战为 `0`）、全部据点当前归属/霸主分/本宗门（`effectiveGuildId = authLockedGuildId > 0 ? authLockedGuildId : currentGuildId`）据点分、本宗门概要与排名、个人与宗门已达标里程碑集合。
    2. `ACTION_ATTACK_STRONGHOLD`：
       - 入参 `{playerId, playerName, serverId, currentGuildId, guildName, guildIcon, guildServerId, strongholdId, score}`；
       - 校验 `state == ActivityState.START_VALUE`（否则 `not_open(58)`）、`cfg != null`（否则 `config_data_not_found(56)`）、`currentGuildId > 0`（否则 `zong_men_not_exist(411)`）、`strongholds.containsKey(strongholdId)`（否则 `cross_guild_war_stronghold_invalid(458)`）、`score > 0 && score <= cfg.maxSingleScore`（否则 `request_parameter_error(52)`）；
       - **宗门锁定一致性拦截**：查 `GuildWarMemberRecord member = members.get(playerId);`；若 `member != null && member.getLockedGuildId() > 0 && member.getLockedGuildId() != currentGuildId`，直接返回 `CrossActivityActionResult.fail(ErrorMsgEnum.cross_guild_war_guild_locked.ID, ...)`（`457`）；
       - **原子累加与实时据点霸主抢夺**：
         - `long now = DateUtil.currentTimeMillis();`
         - 维护 `member`：`lockedGuildId = currentGuildId`、`score += score`、`playerName`、`serverId`、`updateTime = now`；
         - 维护 `guild = guilds.computeIfAbsent(currentGuildId, ...)`：刷新展示元数据（`guildName`、`guildIcon`、`guildServerId`），`memberIds.add(playerId)`，`baseScore += score`，`updateTime = now`，`long newStrongholdScore = guild.getStrongholdScores().getOrDefault(strongholdId, 0L) + score; guild.getStrongholdScores().put(strongholdId, newStrongholdScore);`；
         - 判定据点归属：取该据点配置 `occupyMinScore` 与当前 `GuildWarStrongholdState sh = strongholds.get(strongholdId)`：
           - 若 `sh.getOwnerGuildId() == currentGuildId`：仅刷新 `ownerScore = newStrongholdScore` 与展示元数据，`captured = false`；
           - 否则若 `newStrongholdScore >= occupyMinScore && newStrongholdScore > sh.getOwnerScore()`：**严格大于才夺权，同分先达成者保权**；更新 `ownerGuildId = currentGuildId`、`ownerGuildName`、`ownerGuildIcon`、`ownerGuildServerId`、`ownerScore = newStrongholdScore`、`occupyTime = now`、`captured = true`；
         - 置 `guildRankCacheDirty = true; dirtyMemberRankGuildIds.add(currentGuildId); ensureGuildRankCacheUpToDate(); markDirty();`；
         - 返回最新个人战功、锁定宗门 ID、宗门总分/排名、据点归属与 `captured` 及已达标里程碑集合。
    3. `ACTION_CLAIM_MILESTONE`：
       - 入参 `{playerId, rewardType, milestoneId, expectedLockedGuildId}`；允许 `START` 或 `CLOSE`（否则 `not_open(58)`）；不标脏；
       - `rewardType == 1`（个人战功目标奖）：校验 `1 <= milestoneId <= cfg.personalMilestoneThresholds.length`（否则 `52`）及 `member.score >= cfg.personalMilestoneThresholds[milestoneId - 1]`（否则 `condition_check_error(55)`）；
       - `rewardType == 2`（宗门战功阶段奖）：校验 `1 <= milestoneId <= cfg.guildMilestoneThresholds.length`（否则 `52`）；取 `authLockedGuildId = member != null ? member.getLockedGuildId() : 0L`；若 `authLockedGuildId <= 0` 返回 **`cross_guild_war_no_locked_guild(459)`**；若 `expectedLockedGuildId > 0 && expectedLockedGuildId != authLockedGuildId` 返回 **`cross_guild_war_guild_locked(457)`**；校验 `member.getScore() >= cfg.minParticipateScore` 且 `guild.getTotalScore() >= cfg.guildMilestoneThresholds[milestoneId - 1]`（否则 `condition_check_error(55)`）；
       - 仅按原锁定宗门 `authLockedGuildId` 核验，彻底杜绝中途换会领取新宗门阶段奖，且保障中途退会/被踢玩家仍能领到原锁定宗门阶段奖。
    4. `ACTION_QUERY_GUILD_RANK`：
       - 入参 `{playerId, currentGuildId, page, pageSize}`；允许 `START` 或 `CLOSE`；校验 `page >= 1 && pageSize >= 1 && pageSize <= 100`（否则 `52`）；不标脏；
       - 刷新 `ensureGuildRankCacheUpToDate()`，分页切片并返回 `myGuildEntry`（优先按 `member.lockedGuildId`，未参战时按 `currentGuildId`）。
    5. `ACTION_QUERY_MEMBER_RANK`：
       - 入参 `{playerId, targetGuildId, page, pageSize}`；允许 `START` 或 `CLOSE`；校验 `page >= 1 && pageSize >= 1 && pageSize <= 100`（否则 `52`）且 `targetGuildId > 0`（否则 `459`）；不标脏；
       - 刷新 `ensureMemberRankCacheUpToDate(targetGuildId)`（按 `score` 降序、`updateTime` 升序、`playerId` 升序），分页切片并返回 `myMemberEntry`。
    6. `ACTION_ACCEPTANCE_RESET`（非生产受控验收清理动作）：
       - 首行校验 `if (ServerContext.getInstance().getRunMode() == null || ServerContext.getInstance().getRunMode().isProduction()) { return CrossActivityActionResult.fail(ErrorMsgEnum.production_gm_not_allow.ID, "生产环境禁止验收重置"); }`；
       - 仅允许对 `"group_9998".equals(scopeKey)` 或 `PlayerSaveCoordinator.isSandboxPlayerId(playerId)` 执行：支持 `reset_sandbox_war`（重置据点归属与分值、清空 `guilds`/`members`/`finalGuildRankList`、`rankSettled = false`、置 `state = START_VALUE` 并 `markDirty()`）、`clear_player`（从 `members` 与所属宗门移除指定沙盒玩家并标脏缓存）、`set_scores_for_test`（受控推进沙盒玩家/宗门战功与据点分值以便验收高阶里程碑及终榜加分）。

- **DC-13 [BR-02] `join` 只读准入定位与 `queryActivitySnapshot` 扩展**：
  - 覆写 `CrossGuildWarActivity#join(long playerId, String serverId, Map<String, Object> extraData)` 为纯防御性只读准入校验（`super.canJoin(playerId) && (state == ActivityState.START_VALUE || state == ActivityState.CLOSE_VALUE)`），**不触发 `markDirty()`**；
  - 扩展 `CrossActivityService#queryActivitySnapshot`：当 `act instanceof CrossGuildWarActivity warAct` 时向 `extra` 填充 `strongholdCount`、`guildCount`、`participantCount`、`rankSettled`、`finalRankCount`。

- **DC-14 [BR-04, EX-03, EX-05] `onEnd()` 终场据点加分、锁榜、持久化回滚守卫与单向异步发邮**：
  - `onEnd()`（由 `CrossGlobalActivityManager#scheduleEndTask`、`ActivityShutDownTime`、重启恢复或在线 `periodicDirtySave`/`onNewDay` 补偿在 `activityUid` 邮箱内触发，同时提供 `compensateEndSettlement()` 供 `CLOSE_VALUE && !rankSettled` 补偿）：
    1. **幂等守卫**：`if (this.rankSettled) { return; }`；
    2. **终场据点霸主加分（幂等归零重算）**：
       - 读取 `ActivityCrossGuildWarConfig cfg = ActivityCrossGuildWarManager.instance().getNullable(this.id);`；
       - 先将 `guilds.values()` 内所有 `guild.setStrongholdBonusScore(0L)`（确保若因 DB 失败回滚后重试时不会重复叠加 `bonusScore`）；
       - 遍历 `strongholds.values()`：若 `sh.getOwnerGuildId() > 0` 且对应 `GuildWarGuildRecord guild = guilds.get(sh.getOwnerGuildId())` 存在，取该据点配置 `bonusScore` 累加至 `guild.strongholdBonusScore`；
    3. **构建并冻结终榜 `finalGuildRankList`**：
       - 按 `totalScore = baseScore + strongholdBonusScore` 降序、同分按 `updateTime` 升序、再按 `guildId` 升序排序并写入 `this.finalGuildRankList`（1-based `rank`），刷新 `sortedGuildRankCache` 与 `guildRankIndexCache`、`guildRankCacheDirty = false`；
    4. **先持久化后发邮（含异常回滚 `rankSettled = false` 与 30s 在线补偿冷却）**：
       ```java
       try {
           this.rankSettled = true;
           markDirty();
           CrossActivityService.getInstance().flushActivityInMailbox(this);
           this.nextSettleRetryTime = 0L;
       } catch (Exception e) {
           this.rankSettled = false;
           this.nextSettleRetryTime = DateUtil.currentTimeMillis() + 30_000L;
           markDirty();
           log.error("跨服宗门争霸终榜结算落盘失败，已回滚 rankSettled 并设置30秒补偿重试冷却，中止发邮: uid={}, scopeKey={}", uid, scopeKey, e);
           return;
       }
       ```
    5. **单向异步逐人发邮（零双邮箱互锁、严禁 `AsyncUtils.await`）**：
       - 兜底解析发邮 SPI：`CrossGuildWarMailSender sender = this.mailSender != null ? this.mailSender : MailHelper::sendMail;`（防止反序列化后 `transient` 字段为空引发 NPE）；
       - 遍历 `finalGuildRankList`：匹配 `cfg.rankRanges` 区间索引 `idx`；
       - 从 `cfg.rankRewards[idx]` 按偶数组构造 `List<Goods>`（直接 `new Goods(arr[j], arr[j + 1])`，**不使用 `Goods.valueOf(int[][])`**）；
       - 读取 `GuildWarGuildRecord guild = guilds.get(entry.getGuildId())`，遍历 `guild.getMemberIds()`：
         - 取 `GuildWarMemberRecord member = members.get(memberId)`，仅当 `member != null && member.getLockedGuildId() == entry.getGuildId() && member.getScore() >= cfg.minParticipateScore` 时：
         - 独立 `try { sender.sendMail(member.getPlayerId(), cfg.rankMailId, ItemHelper.copy(goodsList), true); } catch (Exception e) { log.error("跨服宗门争霸终榜邮件发送异常: uid={}, guildId={}, playerId={}, rank={}", uid, entry.getGuildId(), member.getPlayerId(), entry.getRank(), e); }`；
       - 全程严禁反查 Cross `Guild` 邮箱、严禁阻塞等待 Game 返回。

---

## 6. Game 侧玩家状态、6 协议入口、宗门缓存无锁读取与零 RPC 红点（DC-15 ~ DC-18）

- **DC-15 [BR-03, BR-05, SERIALIZE] `CrossGuildWarPlayerActivity` 模型与冷重载/换期自愈**：
  - 类路径：`game/src/main/java/cn/game/games/net/game/module/activity/impl/player/CrossGuildWarPlayerActivity.java`
  - 注解与声明：`@ActivityType(type = ActivityTypeEnum.CrossGuildWar)`、`@JsonIgnoreProperties(ignoreUnknown = true)`、`public class CrossGuildWarPlayerActivity extends PlayerActivityBase`（**`non-final`**、保留无参构造，兼容 `CborSnappyUtil` 与 `PlayerDataSnapshot` 冷重载）。
  - **持久化字段**：
    - `protected int dailyUsedCount;`
    - `protected int dailyBoughtCount;`
    - `protected int lastResetDay;`
    - `protected long lockedGuildId;`
    - `protected long myScore;`
    - `protected long myGuildTotalScore;`
    - `protected int myGuildRank;`
    - `protected Set<Integer> claimedPersonalMilestoneIds = new HashSet<>();`
    - `protected Set<Integer> claimedGuildMilestoneIds = new HashSet<>();`
  - **瞬态本地缓存字段（`@JsonIgnore` + `transient`）**：
    - `@JsonIgnore private transient List<Integer> cachedUnlockedPersonalMilestoneIds = new ArrayList<>();`
    - `@JsonIgnore private transient List<Integer> cachedUnlockedGuildMilestoneIds = new ArrayList<>();`
    - `@JsonIgnore private transient boolean cachedSnapshotSynced;`
  - **防卫性跨天与实时列表展示**：
    - `public void ensureDailyReset()`：计算 `int today = DateUtil.getDay();`，若 `this.lastResetDay != today`，置 `dailyUsedCount = 0; dailyBoughtCount = 0; lastResetDay = today;`；
    - `newDay()`：调用 `ensureDailyReset(); return true;`；
    - `init(int id, Object owner, boolean isNew)`：调用 `super.init(id, owner, isNew)`（内含 `ensureCrossActivityBinding()`），补空持久化/瞬态集合防 NPE，调用 `ensureDailyReset()`；
    - `buildActivityInfo()`：优先读取 `ActivityStateManager.getInstance().getState(id)`，非 `NONE_VALUE` 时以实时状态与 `getOpenTimeRemaining(id)` / `getDestroyTimeRemaining(id)` 构建 `ActivityInfo`，防止 `VIEW` 期误报 `START`。
  - **跨服绑定、换期解绑与离线跨期双路径收敛**：
    - `onCrossActivityBound(long activeUid)`：重置瞬态缓存并同步活动起止时间；
    - `onCrossPeriodChanged(long oldUid, long newUid)`：清空上期状态 `lockedGuildId = 0L; myScore = 0L; myGuildTotalScore = 0L; myGuildRank = 0; claimedPersonalMilestoneIds.clear(); claimedGuildMilestoneIds.clear();` 及瞬态缓存，**同步重置 `this.state` 与周期时间**（取自 `ActivityStateManager` 实时状态，默认 `START_VALUE`），保留 `dailyUsedCount`/`dailyBoughtCount` 按自然日独立维护；
    - `onCrossActivityExpired(long oldUid)`：重置瞬态缓存；
    - 显式声明静态空常量 `private static final EventTypeEnum[] EMPTY_EVENTS = new EventTypeEnum[0];`，覆写 `@Override public EventTypeEnum[] getEventTypes() { return EMPTY_EVENTS; }`（返回空数组 `new EventTypeEnum[0]`，避免返回 `null`），且 `handleEvent(PlayerEvent event)` 保持空实现、不调用 `publishEvent`。

- **DC-16 [BR-02, BR-03, BR-04, EX-01~04] `ActivityHandler` 6 协议入口与防白扣/零互锁容错链路**：
  - **无锁宗门元数据读取辅助 `resolveGuildDisplayMeta(Player player, long guildId)`**：
    - 严格调用 `RedisLocalCache.getInstance().get(CacheType.ZONG_MEN_SIMPLE_DATA.key(guildId))`（已核实同步签名 `<T> T get(String)`），置于 `try/catch (Exception e)` 中；若异常则 `log.warn(..., player.getPlayerId(), guildId, e)`；若为 `null` 或字段空白则安全兜底 `guildName = "宗门#" + guildId`、`guildIcon = 0`、`guildServerId = player.getServerId()`。**绝不调用 `GameCacheService#getGuildSimpleInfo` 或 `player.getGuildName()`（防止间接同步 RPC Cross `Guild`）**。
  - **统一前置入口守卫 `resolveOrOpenCrossGuildWar(NetClient client, Player player, int activityId, Message defaultResp, boolean allowClose)`**：
    1. 校验 `ActivityConfig(52)` 与 `ActivityCrossGuildWarConfig(52)` 存在、`!disable`、`type == CrossGuildWar.ID`、`isCross`；
    2. 检查实时状态（`NONE -> 397`, `VIEW -> 58`, `CLOSE && !allowClose -> 58`）；
    3. 检查 `actCfg.levelLimit > 0 && player.getLevel() < actCfg.levelLimit -> level_not_enough(57)`；
    4. `open(activityId, false)` 懒创建（依赖 `DC-02` `disposableIds` 豁免），前置执行 `playerAct.ensureDailyReset()` 与 `playerAct.ensureCrossActivityBinding()`（全入口强制防卫性重置与跨期收敛）。
  - **统一跨服 RPC 与路由自愈包装 `invokeCrossGuildWarAction(player, playerAct, actionType, payloadJson, allowPeriodChangeRetry)`**：
    - `ServerHelper.getCrossActivityProxy(targetUid)`（严格 `CallType.PointToPoint`，绝不降级 `LoadBalancer`）；
    - 遭遇 `CrossActivityRouteMissingException` 或远端 `activity_not_found(397)` 时调 `playerAct.handleCrossRouteFailure(e)`：
      - 同 `uid` 节点迁移（`afterUid == beforeUid`）：重试 1 次；
      - 已换期（`afterUid != beforeUid`）：仅只读查询（`allowPeriodChangeRetry == true`：`query_detail` / `query_guild_rank` / `query_member_rank`）切新期重查，写/领奖（`attack_stronghold` / `claim_milestone`）直接返 `activity_not_found(397)` 拒错打；
      - 真已销毁（`afterUid <= 0`）：返 `activity_not_found(397)`；
    - 远程非路由异常记 `log.warn(..., playerId, targetUid, actionType, e)` 并返 `request_remote_server(10)`，不扣次数/货币；Cross 业务错误码（`457`、`458`、`459`、`411`、`51`、`52`、`55`、`58`）原样透传。
  - **6 个协议精确流程**：
    1. `crossGuildWarInfo` (`11000501 -> 11000502`, `allowClose = true`)：调 Cross `query_detail` 并同步本地镜像字段回包。
    2. `crossGuildWarAttack` (`11000503 -> 11000504`, `allowClose = false`)：校验 `player.getGuildId() > 0`（`411`）、锁定一致性（`lockedGuildId == 0 || lockedGuildId == currentGuildId`，否则 `457`）、`strongholdId` 合法性（`458`）、`0 < score <= maxSingleScore`（`52`）、可用次数 `dailyUsedCount < dailyFreeTimes + dailyBoughtCount`（`61`）；无锁读取 `SimpleGuild` 随 payload 透传调 Cross `attack_stronghold`（`allowPeriodChangeRetry = false`）；**仅 Cross 成功返回后**递增 `dailyUsedCount`、锁定 `lockedGuildId`、更新镜像战功与 `GameLogger.activity(player, activityId, strongholdId)`。
    3. `crossGuildWarReward` (`11000505 -> 11000506`, `allowClose = true`)：校验 `rewardType == 1 || rewardType == 2`（`52`）；
       - `rewardType == 1`（个人目标奖）：校验 `milestoneId` 范围与 `!claimedPersonalMilestoneIds.contains(milestoneId)`（`51`）-> Cross 核验达标 -> `claimedPersonalMilestoneIds.add(milestoneId)` -> `PlayerHelper.addResources(player, warCfg.personalMilestoneRewards[milestoneId - 1], OpType.CrossGuildWar)`（内部 `notify=false`，显式写入 `rewards`）-> `GameLogger.activity(player, activityId, milestoneId)`；
       - `rewardType == 2`（宗门阶段奖）：校验 `milestoneId` 范围、`playerAct.getLockedGuildId() > 0`（`459`）与 `!claimedGuildMilestoneIds.contains(milestoneId)`（`51`）-> Cross 按 `lockedGuildId` 核验宗门总分与 `myScore >= minParticipateScore` -> `claimedGuildMilestoneIds.add(milestoneId)` -> `PlayerHelper.addResources(player, warCfg.guildMilestoneRewards[milestoneId - 1], OpType.CrossGuildWar)` -> `GameLogger.activity(player, activityId, milestoneId)`。
    4. `crossGuildWarBuyCount` (`11000507 -> 11000508`, `allowClose = false`)：校验 `player.getGuildId() > 0`（`411`）、锁定一致性（`457`）、`dailyBoughtCount < dailyBuyLimit`（`108`）、`warCfg.buyCosts != null && warCfg.buyCosts.length > 0`（防御性取档 `int[] costPair = warCfg.buyCosts[Math.min(playerAct.getDailyBoughtCount(), warCfg.buyCosts.length - 1)];`）、`PlayerHelper.isEnough(player, costPair)`（`60`）-> 调 Cross `query_detail`（`allowPeriodChangeRetry = false`）二次确认 `START` 与 Cross 侧未锁冲突 -> `PlayerHelper.delResources(player, costPair, OpType.CrossGuildWar)`（隐式推送 `GoodsUpdatePush_55003501`）-> 递增 `dailyBoughtCount` -> `GameLogger.activity(player, activityId, dailyBoughtCount)`。
    5. `crossGuildWarGuildRank` (`11000509 -> 11000510`, `allowClose = true`)：校验分页（`52`）-> Cross `query_guild_rank`（`allowPeriodChangeRetry = true`）。
    6. `crossGuildWarMemberRank` (`11000511 -> 11000512`, `allowClose = true`)：校验分页（`52`）-> 解析 `targetGuildId = reqGuildId > 0 ? reqGuildId : (lockedGuildId > 0 ? lockedGuildId : currentGuildId)`（`<= 0` 返 `459`）-> Cross `query_member_rank`（`allowPeriodChangeRetry = true`）。

- **DC-17 [BR-03, BR-04] 宗门锁定、退会/被踢与换会行为闭环矩阵**：

| 玩家当前宗门状态 | 锁定记录 (`lockedGuildId`) | 出征 (`11000503`) / 买次 (`11000507`) | 个人目标奖 (`rewardType=1`) | 宗门阶段奖 (`rewardType=2`) | 终榜邮件 `Mail 45` |
|---|---|---|---|---|---|
| 无宗门、未参战 | `0` | 拒 `zong_men_not_exist(411)` | 拒 `condition_check_error(55)` | 拒 `cross_guild_war_no_locked_guild(459)` | 不发 |
| 在宗门 G1 首次出征 | `0 -> G1`（双侧落盘） | 正常计入 G1 并锁 `G1` | 达标可领（防重） | 达标且 `score>=minParticipateScore` 可领 G1 | 发（达参战门槛） |
| 锁定 G1 后退会/被踢（现无宗门 `0`） | `G1`（保留） | 拒 `zong_men_not_exist(411)` | 已达标仍可领（防重） | 仍可领原锁定 G1 已达标阶段奖（零查 Cross Guild） | **仍按 G1 发邮**（防赛末踢人克扣） |
| 锁定 G1 后加入新宗门 G2 | `G1`（保留不变） | 拒 **`cross_guild_war_guild_locked(457)`** | 已达标仍可领（防重） | 仅按原 `G1` 校验可领未领档；绝不可领 `G2` 奖、绝不可重领已领档 | **仅按 G1 贡献发 1 份** |

- **DC-18 [BR-05] `hasRed()` 与 `ActivityHandler#list` 零同步跨服 RPC 原则**：
  - `CrossGuildWarPlayerActivity#hasRed()` 严格只读本地字段，**绝不发起任何 CrossActivity 或 Cross Guild RPC**：
    1. 检查 `ActivityConfig(52)` 与 `ActivityCrossGuildWarConfig(52)` 非空且 `!disable`，等级 `>= levelLimit`，当前有效状态为 `START` 或 `CLOSE`；
    2. 按 `lastResetDay == DateUtil.getDay()` 无副作用估算今日 `effectiveUsed` / `effectiveBought`；
    3. 存在 `myScore >= personalMilestoneThresholds[i]`（或缓存已解锁）且未领的个人里程碑 -> `true`；
    4. 若 `lockedGuildId > 0 && myScore >= minParticipateScore` 且存在 `myGuildTotalScore >= guildMilestoneThresholds[i]`（或缓存已解锁）且未领的宗门里程碑 -> `true`；
    5. 若 `effState == START_VALUE && currentGuildId > 0 && (lockedGuildId == 0L || lockedGuildId == currentGuildId) && (dailyFreeTimes + effectiveBought - effectiveUsed) > 0` -> `true`；
    6. 其余返回 `false`。
  - `ActivityHandler#list`（`11000001`）与 `ActivityHandler#redPoint`（`11000003`）全链路零 Cross RPC，去重仅下发 1 条 `ID=52`。

---

## 7. 设计决策记录（DR-01 ~ DR-05）

- **DR-01 [BR-02, EX-03] 零双邮箱互锁（Game 无锁透传 + Cross 单邮箱自治）**：Game 侧直读 `player.getGuildId()` 与 `RedisLocalCache(ZONG_MEN_SIMPLE_DATA)` 透传展示元信息给 Cross `CrossGuildWarActivity`，Cross 活动邮箱按 `guildId` 独立记账与保留成员表并直接异步发 `Mail 45`，彻底消除 `activityUid` 与 `guildId` 双邮箱死锁及跨服同步等待。
- **DR-02 [BR-01, EX-06] 共享底座扩展点幂等可合并（与 `CrossWorldBoss` 物理隔离）**：`ActivityScopeResolver#resolveActiveScopeKeys`、`DefaultActivityScopeResolver` 按 `config.type` 战区分组、`CrossActivityStore#saveOrThrow`、`CrossActivityService#flushActivityInMailbox`、`PlayerActivityManager` `disposableIds` 豁免均保持同口径；同时 `ActivityTypeEnum=18`、`Activity=52`、`11000501~11000520`、`Mail=45`、`OpType=311`、`ErrorMsgEnum=457~460`、沙盒 `"sandbox_cgw"->"group_9998"`、套件 `0x1152` 与 `CrossWorldBoss` 全维度物理隔离。
- **DR-03 [BR-02, BR-03, EX-01] 首次出征锁定 `lockedGuildId` + 失败零白扣**：Pre-check 与 Cross 邮箱双侧原子拦截无宗门/换会/非法据点/越界战功；仅 Cross 成功记分后递增 `dailyUsedCount`，彻底防止失败或异常吞噬次数与货币。
- **DR-04 [BR-04, EX-05] `onEnd()` 幂等重算霸主加分 + `flushActivityInMailbox` 回滚守卫 + `CrossGuildWarMailSender` SPI**：`onEnd()` 先清零重算据点 `bonusScore`、锁榜、置 `rankSettled = true` 并调 `saveOrThrow`，DB 失败回滚 `rankSettled = false` 中止发邮；成功落库后异步单向调 `CrossGuildWarMailSender` 发 `Mail 45`，且重启 `CLOSE && !rankSettled` 可补结算。
- **DR-05 [BR-06] 静态配置独立表与全资源校验**：独立 `ActivityCrossGuildWarConfig` 严格仅含 20 个原始配表字段，经 `ResourceListener#addReloadConsumer` 与 `currentVersion()` 校验并缓存 `zoneOverrides`，奖励 ID 覆盖 `GoodsTypeEnum` 全资源表且显式阻断会触发 `GuildModule` Cross RPC 的公会资产。

---

## 8. 旧路径扩展 8 维覆盖矩阵（DC-19）

- **DC-19 [BR-01~06] `ActivityTypeEnum.CrossGuildWar` 全生命周期 8 维覆盖声明**：
  1. **INIT**：`ClassManager#init` 双桶注册 `CrossGuildWarActivity` 与 `CrossGuildWarPlayerActivity`；`ManagerHelper#init` 加载 `ActivityCrossGuildWarManager`（保留 `ActivityCrossWorldBossManager`），并在 `GameServer`/`CrossServer` 启动执行 `CrossGuildWarConfigValidator#validateAll` 与注册 `ActivityCrossGuildWarManager`/`ActivityManager`/`MailManager` 热重载监听器；`CrossActivityService#onLeaderScheduleCheck` 与 `onVirtualServerOpen` 按 `ActivityScopeResolver#resolveActiveScopeKeys` 创建各战区实例并执行 `onStart()` 初始化据点；`ActivityHandler` 入口懒开玩家实例并完成绑定；`CrossGuildWarPlayerActivity#getEventTypes` 显式返回 `new EventTypeEnum[0]`。
  2. **QUERY**：`ActivityHandler#list` 去重 `ID=52` 且零 Cross RPC；`ActivityHandler#redPoint` 调 `CrossGuildWarPlayerActivity#hasRed()` 纯本地零 RPC 判定；`11000501`、`11000509`、`11000511` 经 `getCrossActivityProxy` 在 `activityUid` 邮箱执行只读查询，`join()` 保持只读不 `markDirty()`。
  3. **VALIDATE**：启动与热重载由 `CrossGuildWarConfigValidator#validateAll` 校验配置结构与全资源表引用（直接复用 `CrossWorldBossConfigValidator#isValidRewardId`，强制 `buyCosts.length >= dailyBuyLimit` 并阻断 `100701~100703` 公会资产及间接宝箱红线）；`ActivityHandler` 与 `CrossGuildWarActivity` 双侧校验活动状态（`VIEW` 拒进、`CLOSE` 禁打/禁买）、`levelLimit`、有宗门（`411`）、宗门锁定（`457`/`459`）、合法据点（`458`）、战功范围 `(0, maxSingleScore]`（`52`）、次数/买次上限与余额。
  4. **MUTATE**：`CrossGuildWarActivity#executePlayerAction` 在 `activityUid` 邮箱串行执行战功累加、据点抢夺（严格大于易主、同分保权）与锁定；Game 仅成功后递增 `dailyUsedCount`，买次经防御取档与 `PlayerHelper#delResources` 扣费，领奖经 `PlayerHelper#addResources` 直发，严禁访问 Cross `Guild` 邮箱或同步反向等待 Game。
  5. **PERSIST**：`CrossGuildWarActivity` 落库 `t_game_activity(server_id="group_<id>")`，`onEnd()` 置 `rankSettled=true` 后立即调 `flushActivityInMailbox`（`saveOrThrow`），失败回滚并置 `nextSettleRetryTime` 30 秒冷却，成功归零并通过兜底 `MailHelper::sendMail` 异步发邮；Redis 按战区维护目录与 `IdCache`；玩家侧 `CrossGuildWarPlayerActivity` 与资源变更经 `CborSnappyUtil` 同快照原子存盘并记 `GameLogger#activity`。
  6. **RESET**：`newDay()` 与全部入口前置 `ensureDailyReset()` 按 `DateUtil.getDay()` 清零 `dailyUsedCount`/`dailyBoughtCount`；`onCrossPeriodChanged` 清空上期 `lockedGuildId`/战功/已领里程碑并重置 `state` 与时间（`PlayerActivityManager` 豁免 `disposableIds` 保障换期可重开）；`onEnd()` 叠加据点加分并锁榜发邮；`onDestroy()` CAS 摘除目录并删行。
  7. **SERIALIZE**：`CrossGuildWarActivity`（含 4 个内嵌 POJO）及 `CrossGuildWarPlayerActivity` 均声明 `non-final`、无参构造、`@JsonIgnoreProperties(ignoreUnknown=true)`、瞬态缓存（含 `nextSettleRetryTime`）与 `CrossGuildWarMailSender` 标 `transient` + `@JsonIgnore`，兼容 `JsonUtil` 与 `CborSnappyUtil` 冷重载，`afterLoadFromDb()` 重建排行榜索引并归零冷却。
  8. **COMPENSATE**：遇路由失效调 `handleCrossRouteFailure(e)` 驱逐局部 `IdCache`，同 `uid` 迁移单次重试、换期写操作拒错打；`CrossActivityDataLoader` 重载与在线 `CrossActivityService#periodicDirtySave`/`onNewDay` 检测 `CLOSE && !rankSettled && canRetryEndSettlement(now)` 自动在邮箱内调 `compensateEndSettlement()` 幂等补结算且 `rankSettled` 防重发；`SimpleGuild` Redis 缓存缺失自动降级 `"宗门#" + guildId`；缺 `seq` 兜底归入 `group_1` 并记 `warn`。

---

## 9. 需求追踪、测试矩阵（TW-01 ~ TW-06）与 Live 集群验收蓝图

### 9.1 `BR-*` / `EX-*` / `AC-*` 全量追踪矩阵

| 需求条款 | 对应设计条款 | 对应测试用例（`TW-*` / `TC-*`） |
|---|---|---|
| `BR-01`（零冲突号段、一表双类、战区分组） | `DC-01`, `DC-02`, `DC-08`, `DC-09` | `TW-01` (`TC-CGW-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`) |
| `BR-02`（双邮箱零互锁、据点争夺、双维榜） | `DC-11`, `DC-12`, `DC-13`, `DC-16` | `TW-02` (`TC-CGW-CONCURRENT-STRONGHOLD-AND-TIE-HOLD`) |
| `BR-03`（宗门锁定、换会/退会规则、每日次数） | `DC-12`, `DC-15`, `DC-16`, `DC-17` | `TW-03` (`TC-CGW-GUILD-LOCK-QUIT-AND-QUOTA-GUARDS`) |
| `BR-04`（个人/宗门直发、终榜异步 `Mail 45`） | `DC-10`, `DC-12`, `DC-14`, `DC-16`, `DC-17` | `TW-03`, `TW-04` (`TC-CGW-END-BONUS-FLUSH-AND-MAIL-IDEMPOTENCY`) |
| `BR-05`（三段周期、换期解绑、零 RPC 列表/红点） | `DC-02`, `DC-15`, `DC-18` | `TW-01`, `TW-04`, `TW-05` |
| `BR-06`（Proto 协议、`ActivityCrossGuildWar` 校验） | `DC-03`~`DC-07` | `TW-01`, `TW-06` (`TC-CGW-CONFIG-PROTO-AND-LEGACY-REGRESSION`) |
| `EX-01`~`EX-03`（并发守恒、防作弊码、缓存降级） | `DC-12`, `DC-16` | `TW-02`, `TW-03` |
| `EX-04`~`EX-05`（迁移重试、换期不误打、`rankSettled` 回滚补结算） | `DC-10`, `DC-11`, `DC-14`, `DC-16` | `TW-04`, `TW-05` (`TC-CGW-RECOVERY-COLD-RELOAD-AND-MIGRATION`) |
| `EX-06`（多战区隔离、既有一切活动与公会零回归） | `DC-01`, `DC-08`, `DC-09` | `TW-01`, `TW-06` |
| `AC-01`~`AC-05`（编译、隔离、并发、奖励、重载） | `DC-01`~`DC-19` | `TW-01`~`TW-06` |
| `AC-06`（Live 双进程集群验收套件） | 第 9.3 节蓝图 | `CrossGuildWarModuleAcceptanceSuite` |

### 9.2 JUnit 进程内验收矩阵（`TW-01` ~ `TW-06`）

- **TW-01 [BR-01, BR-05, BR-06, EX-06, AC-02] 双桶注册、战区分组、`VirtualServerOpen` 与零 RPC 红点/列表**：校验 `ClassManager` 双桶注册 `type=18`；校验 `CrossGuildWarConfigValidator` 正/负向校验（含禁止 `GuildPoint/Exp/Contribute` 资产与热重载版本号更新）；校验 `S1(seq=1)/S2(seq=2)` 归 `group_1`、`S3(seq=5)` 归 `group_2`、`VirtualServerOpen` 动态归并及缺 `seq` 兜底 `group_1`；校验 `list` 去重 1 条 `ID=52` 且 `hasRed()` 零跨服 RPC。
- **TW-02 [BR-02, EX-01, EX-02, EX-03, AC-03] 多宗门并发攻打据点、同分保权、缓存降级与防作弊拦截**：16 线程多宗门并发攻打同一据点，断言个人/宗门/据点总战功精确守恒、达门槛占领、同分保权、严格超越易主；验证 `SimpleGuild` 缓存缺失安全降级继续执行；验证无宗门（`411`）、非法据点（`458`）、越界战功（`52`）、低等级（`57`）、`VIEW`/`CLOSE` 攻打（`58`）均被拦截且不扣次数。
- **TW-03 [BR-03, BR-04, EX-02, AC-04] 宗门锁定、换会/退会保权、`bypassPriorQuery`、阶梯买次与个人/宗门阶段奖防重**：跳过详情直接发起写请求验证 `ensureDailyReset()` 与 `ensureCrossActivityBinding()`；验证换会后新宗门出征/买次返回 `457` 且绝不可领新宗门阶段奖；验证退会/被踢禁出征（`411`）但仍可领个人与原锁定宗门阶段奖；验证未锁定领宗门奖返 `459`、重领返 `51`、阶梯买次扣费与超上限 `108`。
- **TW-04 [BR-04, BR-05, EX-05, AC-04] `onEnd()` 据点霸主加分、锁榜、`saveOrThrow` 回滚、在线自动补偿与异步 `Mail 45` 幂等**：验证据点占领宗门终场叠加 `bonusScore`、按终场总分排序锁榜；验证 `InMemoryCrossActivityStore#setFailNextSave(true)` 触发 `rankSettled = false` 回滚、设置 `nextSettleRetryTime` 30 秒冷却且不发邮；验证恢复 `setFailNextSave(false)` 后无需重启进程，推进虚拟时间跨过 30 秒冷却由 `periodicDirtySave()` / `onNewDay()` 在线自动触发 `compensateEndSettlement()`（及重启路径直接触发），仅加 1 次 `bonusScore` 且仅向 `score >= minParticipateScore` 锁定成员异步发 1 封 `Mail(45)`（含退会成员），重复 `end()` 不重发。
- **TW-05 [BR-05, EX-04, EX-05, AC-05] 停服保存、JSON/CBOR 冷重载、迁移重试与换期解绑**：`saveAll(true)` + `JsonUtil` 恢复与 `CborSnappyUtil` 冷重载后状态、锁定宗门、据点与排名索引 100% 完整；同 `uid` 迁移驱逐 `IdCache` 单次重试成功；换期 `uid2` 触发 `onCrossPeriodChanged` 解绑 `lockedGuildId`、清空上期战功与领奖记录，且写操作拒跨期错打。
- **TW-06 [AC-01, EX-06] 工程编译、协议生成与既有回归基线**：验证 `protocol.bat`、`compile`/`test-compile` 与既有 `CrossActivityAndDualBindingTest`、`FirstChargeCalibrationTest`、`PaymentFailureResponseTest`、`PaymentDeliveryLifecycleTest`、`PlayerModuleResetTest`、`ModuleAcceptancePlatformTest`、`FeatureWorkbenchServiceTest` 零回归通过。

### 9.3 Live `GameServer + CrossServer` 双进程集群验收蓝图（`CrossGuildWarModuleAcceptanceSuite`）

- **类定位与注册**：新增 `game/src/main/java/cn/game/games/net/game/gm/acceptance/suites/CrossGuildWarModuleAcceptanceSuite.java`，在 `ModuleAcceptanceEngine` 构造器注册（`MODULE_ID = 0x1152`，`MODULE_KEY = "crossGuildWar"`，`getRequiredServerTypes()` 返回 `List.of(ServerType.Game, ServerType.Cross)`，`RELATED_TABLES = List.of("ActivityConfig", "ActivityCrossGuildWarConfig", "MailConfig")`）。
- **沙盒战区物理隔离与夹具（零污染线上 `group_1` 与 `group_9999`）**：
  - 仅在非生产模式下执行；`ensureSandboxCrossGuildWar(Player player)` 先将沙盒玩家 `player.getData().setServerId("sandbox_cgw")`（由 `DefaultActivityScopeResolver` 固定映射至 `"group_9998"`），再执行活性校验与自愈拉起：
    1. 查 `Optional<Long> activeOpt = RedisCrossActivityDirectory.getInstance().getActiveUid(52, "group_9998")`；
    2. 若命中 `uid`，同步校验 `String routeServerId = IdCache.getServerId(DistributedObjectType.CROSS_ACTIVITY, uid);` 非空（`StringUtils.isNotEmpty(routeServerId)`），并探测 `queryActivitySnapshot` / 发起 `ACTION_ACCEPTANCE_RESET(mode="reset_sandbox_war")`；
    3. 若目录为空、`routeServerId` 缺失、快照为 `null` 或遇到路由异常 / `activity_not_found(397)`，立即清理失效目录与路由缓存（`RedisCrossActivityDirectory.getInstance().removeIfMatch(52, "group_9998", uid)`、调用 `IdCache.getManager(DistributedObjectType.CROSS_ACTIVITY).invalidateServerId(uid)` 及 `IdCache.clearServerId(DistributedObjectType.CROSS_ACTIVITY, uid)`），随后调用 `ServerHelper.getCrossActivityBalanceProxy().createOrEnsureActivity(IdUtil.getId(), 52, "group_9998", "sandbox_cgw")` 重新拉起 `"group_9998"` 实例，并再次发 `ACTION_ACCEPTANCE_RESET(mode="reset_sandbox_war")` 复位初始态；
  - 校验等级门槛时保存并临时压低 `expLevelMap.setValue(Asset.playerExp.ID, 1)`，校验无宗门时使用 `ConditionSatisfier.clearSandboxGuildContext(player)`，校验正常参战时注入虚拟沙盒宗门 `ConditionSatisfier.setSandboxGuildContext(player, sandboxGuildId)`（**零污染真实 Cross Guild**），`try/finally` 还原等级、原始 `serverId` 与沙盒上下文。
- **双轨执行与清理**：
  1. `runContractCases` 调用 `InProcessAcceptanceKit.ensureHandlerRegistered(0x11, ActivityHandler::new)` 后经 `InProcessAcceptanceKit.invokeProto` 走真实 `GameServer -> CrossServer` RPC 依次校验：等级拦截(`57`) -> 无宗门出征拦截(`411`) -> 详情查询(`11000501`, 断言 `scopeKey="group_9998"`) -> 非法据点(`458`) -> 越界战功(`52`) -> 正常出征据点占领与双榜查询(`11000503`+`11000509`+`11000511`) -> 换宗门出征拦截(`457`) -> 买次资源不足(`60`)/成功/超限(`108`) -> 未解锁里程碑拦截(`55`)/调 `set_scores_for_test` 后领取个人与宗门阶段奖(`11000505`)/重复拦截(`51`) -> 未锁定领宗门奖(`459`)；
  2. `runMatrixScan` 遍历 `ActivityCrossGuildWarManager.instance().list()` 全量配置，对每条配置重置沙盒玩家与沙盒 `group_9998` 实例后：(a) 逐档 `CostProvisioner.provisionCostArray` 补足资源并实测全部 `buyCosts` 阶梯购买及 `GoodsUpdatePush` 扣费精度；(b) 逐据点实测出征并验证 `strongholdIds` 全部据点可占领；(c) 逐档调用 `set_scores_for_test` 推进至各 `personalMilestoneThresholds[i]` 与 `guildMilestoneThresholds[i]` 并调用 `11000505` 100% 实测全部个人与宗门里程碑发奖；`finally` 调 `ACTION_ACCEPTANCE_RESET(mode="reset_sandbox_war")` 复位沙盒战区并清理玩家活动状态。
