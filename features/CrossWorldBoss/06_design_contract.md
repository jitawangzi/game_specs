# CrossWorldBoss 设计契约（cross-world-boss-activity）

- **Feature**: `CrossWorldBoss`
- **TaskId**: `cross-world-boss-activity`（T3）
- **需求基线**: `.ai-workspace/specs/features/CrossWorldBoss/01_server_rules.md`（`BR-01`~`BR-06`、`EX-01`~`EX-06`、`AC-01`~`AC-06`）与 `00_brainstorm_scratchpad.md`（第 1 轮决策 `1A 2A 3B`、第 2 轮决策 `1A 2A 3A`）
- **复用底座基线**: `.ai-workspace/specs/features/ActivitySystem/06_design_contract.md`
- **代码基线**: `7f94d5ae4a6982986b78ed7611eb079f6bd86958`
- **工程红线**:
  1. 严格遵守 `.ai-workspace/context/coding-style.md`：禁止静态导入（`import static`）、统一使用 `DateUtil.currentTimeMillis()` / `DateUtil.getDay()` / `DateUtil.nowDate()`、随机数统一 `cn.game.util.Rnd`、异常日志带 `playerId`/`uid` 与 `Throwable`（`>= warn`）、中文注释为主（禁 AI 工具名/日期/流水号注释）、严禁绕过 `PlayerHelper` 直接改资源模块或裸写持久化、防卫性跨天与写前状态收敛；
  2. 严格遵守 `.ai-workspace/context/proto-rules.md`：Proto3 消息严格 `[Module][Action]Request/Response_[HexId]` 且 `RespId = ReqId + 1`、严禁对客户端暴露裸 `map`、奖励返回显式 `repeated RewardInfo`、资源扣除走隐式 `GoodsUpdatePush_55003501`；
  3. 严格遵守 `.ai-workspace/context/config-rules.md`：新增配置表规范建模、`boolean` 使用 `0`/`1`（本表无 boolean 列）、`int[][]` 使用 `;` 与 `|`、启动阶段与热重载执行全表结构与跨表引用校验；
  4. 零侵入约束：严禁修改 `core/VirtualServerRegistry` 与 ZK 节点结构；严禁修改既有单服 `WorldBossBattle`（`13000301~13000304`、`RankType.WorldBoss`）；严禁 `CrossServer -> GameServer` 反向同步 RPC（`EX-04`）。

---

## 1. 号段分配、并存隔离与“一表双类”双桶注册（DC-01 ~ DC-02）

- **DC-01 [BR-01, EX-06] 显式号段分配与 `CrossGuildWar` 并行隔离边界**：

| 载体文件 | 本次分配（`CrossWorldBoss`） | 预留给 `CrossGuildWar`（本期不占/不建枚举常量） | 说明与约束 |
|---|---|---|---|
| `protocol/src/main/java/cn/game/protocol/generated/enume/ActivityTypeEnum.java` | `CrossWorldBoss(17, "CrossWorldBoss", "跨服世界Boss")` | 预留 `18`（注释声明，不添加 18 常量） | 既有 1~16 常量保持不变 |
| `game/src/main/resources/xml/Activity.xml` | `ID="51"`, `type="17"` | 预留 `ID="52"`（注释声明） | `FuncOpen.xml` 无 51/52，零碰撞 |
| `protocol/src/main/proto/ActivityMsg.proto`（模块 `0x11`） | 启用 `11000401~1100040a`；扩展保留 `1100040b~11000420` | 预留 `11000501~11000520`（注释声明） | 现有最大消息为 `FundPassSignReceiveResponse_11000306` |
| `game/src/main/resources/xml/Mail.xml` | `ID="44"` | 预留 `ID="45"`（注释声明） | 当前最大 `ID="43"` |
| `protocol/src/main/java/cn/game/protocol/manual/OpType.java` | `CrossWorldBoss(310, "跨服世界Boss")` | 预留 `311`（注释声明） | 当前最后业务常量为 `GemGache(309)`；不改动既有 `WorldBoss(171)` |
| `protocol/src/main/java/cn/game/protocol/manual/ErrorMsgEnum.java` | 新增 `cross_world_boss_killed(455, "跨服世界Boss已被击杀")`、`cross_world_boss_not_killer(456, "非跨服世界Boss最后一击击杀者")` | 预留 `457~460` | 当前最后业务常量为 `GVE_START_FAIL(454)`；其余校验复用既有精确错误码（见第 6 节） |
| 新增静态表 `ActivityCrossWorldBoss` | `ID="51"`（与 `Activity.xml` 一一对应） | 独立表或各自配置隔离 | 与 `WorldBossReward.xml` 完全隔离 |
| `ModuleAcceptanceEngine` 套件注册 | `MODULE_ID = 0x11`（`17`），`MODULE_KEY = "crossWorldBoss"` | 无冲突 | 与 `Item(0x0b=11)`、`Shop(0x15=21)`、`Guild(0x40=64)` 无冲突 |

- **DC-02 [BR-01, BR-05] `Activity.xml ID=51` 配置策略、多周期豁免与“一表双类”双桶注册**：
  1. **双端实现类自动注册**：
     - Cross 服务端类：`cn.game.games.net.cross.activity.impl.CrossWorldBossActivity extends CrossActivityBase`，标注 `@ActivityType(type = ActivityTypeEnum.CrossWorldBoss)`；由 `ClassManager#initActivityClass()` 自动扫描注册至 `serverActivityClass` 桶；
     - Game 玩家侧类：`cn.game.games.net.game.module.activity.impl.player.CrossWorldBossPlayerActivity extends PlayerActivityBase`，标注 `@ActivityType(type = ActivityTypeEnum.CrossWorldBoss)`；由 `ClassManager#initActivityClass()` 自动扫描注册至 `playerActivityClass` 桶；
     - 由 `Activity.xml` 单条记录 `ID="51"` 同时驱动 Cross 战区 Boss 实例与 Game 玩家参与状态。
  2. **多周期跨服活动 `disposableIds` 豁免（修复跨期永久锁死）**：
     - `PlayerActivityManager#canOpen(ActivityConfig config)` 与 `PlayerActivityManager#afterActivityOpen(ActivityBase activity)` 对多周期跨服活动（`config.isCross && config.isMultiplayer`）豁免 `disposableIds` 校验与写入（即 `if (config.resetType == 0 && !(config.isCross && config.isMultiplayer) && disposableIds.contains(config.ID)) return false;`，且 `afterActivityOpen` 仅对非跨服多人活动写入 `disposableIds.add(config.ID)`）。既有单人一次性活动行为保持 `IDENTICAL_TO_LEGACY`。
  3. **`Activity.xml` 精确配置行**（`game/src/main/resources/xml/Activity.xml` 及 `protocol/src/main/resources/xml/Activity.xml` 保持同步）：
     ```xml
     <!-- 跨服世界Boss（ID=51，type=17）；预留 ID=52 给 CrossGuildWar；三段周期统一采用明确时间戳配置（不使用 Cron） -->
     <Activity ID="51" IconPath="Texture/Lobby/main_icon_worldboss" destroyCron="" destroyDuration="0" destroyDurationType="0"
         destroyTime="2031-01-02 23:59:59" disable="false" endCron="" endDuration="0" endDurationType="0"
         endTime="2030-12-31 23:59:59" isCross="true" isMultiplayer="true" isServerOnly="false" levelLimit="10"
         openParam="0" openType="0" period="0" resetType="0" rewards="" startCron=""
         startTime="2026-01-01 00:00:00" type="17" viewCron="" viewTime="2026-01-01 00:00:00"/>
     ```
     - **关键属性设计依据**：
       - `openType="0"`、`period="0"`、`resetType="0"`：由 `ActivityStateManager` 统一以明确时间戳驱动预告（`VIEW`）、攻打（`START`）、领奖展示（`CLOSE`）与销毁（`NONE`）窗口（不使用 `Cron`，避免 `ActivityStateManager#nextByCrons` 始终返回未来时间导致 `CLOSE` 期过期判定失效）；`resetType="0"` 防跨天销毁玩家实例，同时因上述 `disposableIds` 豁免而支持第 1 期销毁后老玩家在第 2 期正常重开；
       - `isCross="true"`、`isMultiplayer="true"`：`CrossActivityService` 识别并托管为跨服多人活动，`GameGlobalActivityManager#canOpen`（`!config.isCross`）自动排除不会误开；
       - `isServerOnly="false"`：保障 `ActivityHandler#list` 合并 `ActivityStateManager.getShowState()` 与 `player.getActivityModule().getShowState()` 后，即使在线玩家尚未触发 `CrossWorldBossPlayerActivity` 懒创建也能在活动列表看到唯一 1 条 `ID=51`；
       - `levelLimit="10"`：在入口与 `hasRed()` 强制拦截低于 10 级玩家，并可支撑 `level_not_enough(57)` 契约测试；
       - 时间窗口默认配置为 `2026-01-01` ~ `2030-12-31`（`CLOSE` 至 `2031-01-02`），使 `SchedulerService` 与 `VxHolder.vertx.setTimer` 安全可调度且 Live 双进程集群可在任意时段直接验收；若测试需验证 `CLOSE` 或定时到期，通过 `DateUtil` 虚拟时钟推进或单测覆盖时间点。

---

## 2. 客户端 Protobuf 协议与 `protocol.bat` 生成规范（DC-03 ~ DC-05）

- **DC-03 [BR-06] `ActivityMsg.proto` 完整定义（号段 `11000401~1100040a`）**：
  - 追加至 `protocol/src/main/proto/ActivityMsg.proto` 末尾（`ActivityMsg.proto` 已 `import "RewardMsg.proto";`；**禁止裸 `map`**；奖励返回显式 `repeated RewardInfo`；资源扣除由 `PlayerHelper.delResources` 走隐式 `GoodsUpdatePush_55003501`）：
    ```protobuf
    // ================================== 跨服世界Boss (11000401~11000420，预留 11000501~11000520 给 CrossGuildWar) ==================================

    // 跨服世界Boss伤害排行条目（禁止使用裸 map，直接封装固定结构）
    message CrossWorldBossRankEntry {
      int32 rank = 1;         // 排名（从 1 开始）
      int64 playerId = 2;     // 玩家 ID
      string playerName = 3;  // 玩家昵称
      string serverId = 4;    // 所属逻辑区服 ID
      int64 damage = 5;       // 本期累计伤害
    }

    // 1. 查询跨服世界Boss活动详情
    message ActivityCrossWorldBossInfoRequest_11000401 {
      int32 activityId = 1;   // 活动 ID（默认 51）
    }

    message ActivityCrossWorldBossInfoResponse_11000402 {
      int32 activityId = 1;                 // 活动 ID
      string scopeKey = 2;                  // 所属战区键（如 group_1）
      int64 crossActivityUid = 3;           // 跨服 Boss 实例唯一 UID
      int32 state = 4;                      // 活动状态（对应 ActivityState：2=START, 3=CLOSE）
      int64 maxHp = 5;                      // Boss 最大血量
      int64 currentHp = 6;                  // Boss 当前血量
      int64 totalDamage = 7;                // 战区全服累计伤害
      bool killed = 8;                      // Boss 是否已被击杀
      int64 killerPlayerId = 9;             // 最后一击击杀者 ID（未击杀为 0）
      string killerName = 10;               // 击杀者昵称
      string killerServerId = 11;           // 击杀者所属区服 ID
      int64 killTime = 12;                  // 击杀时间戳（毫秒）
      bool killRewardClaimed = 13;          // 最后一击击杀奖励是否已领取/发奖
      repeated int32 unlockedMilestoneIds = 14; // 战区已解锁里程碑 ID 列表
      repeated int32 claimedMilestoneIds = 15;  // 本人已领取里程碑 ID 列表
      int32 dailyUsedCount = 16;            // 今日已使用挑战次数
      int32 dailyBoughtCount = 17;          // 今日已购买额外次数
      int32 remainingTimes = 18;            // 今日剩余可用挑战次数
      int64 myTotalDamage = 19;             // 本人本期累计伤害
      int32 myRank = 20;                    // 本人当前战区排名（未上榜为 0）
      int64 endTime = 21;                   // 攻打期结束时间戳（毫秒）
      int64 destroyTime = 22;               // 活动彻底销毁时间戳（毫秒）
    }

    // 2. 发起攻打跨服世界Boss
    message ActivityCrossWorldBossAttackRequest_11000403 {
      int32 activityId = 1;   // 活动 ID（默认 51）
      int64 damage = 2;       // 本次上报战斗伤害（须 >0 且 <= maxSingleDamage）
    }

    message ActivityCrossWorldBossAttackResponse_11000404 {
      int32 activityId = 1;                 // 活动 ID
      int64 actualDamage = 2;               // 实际有效扣血量
      int64 remainingHp = 3;                // 攻打后 Boss 剩余血量
      int64 maxHp = 4;                      // Boss 最大血量
      bool killed = 5;                      // Boss 当前是否已击杀
      bool isKillShot = 6;                  // 本次是否为唯一最后一击
      int64 myTotalDamage = 7;              // 本人更新后累计伤害
      int32 myRank = 8;                     // 本人更新后排名
      int32 dailyUsedCount = 9;             // 更新后今日已用次数
      int32 remainingTimes = 10;            // 更新后今日剩余次数
      repeated int32 unlockedMilestoneIds = 11; // 战区最新已解锁里程碑 ID 列表
      repeated RewardInfo killRewards = 12; // 仅当 isKillShot=true 且当场发奖成功时返回击杀奖励
    }

    // 3. 领取跨服世界Boss奖励（阶段里程碑奖 或 断线兜底补领最后一击奖）
    message ActivityCrossWorldBossRewardRequest_11000405 {
      int32 activityId = 1;   // 活动 ID（默认 51）
      int32 rewardType = 2;   // 奖励类型：1=战区血量阶段里程碑奖，2=最后一击击杀奖（断线兜底补领）
      int32 milestoneId = 3;  // 里程碑 ID（rewardType=1 时必填 >=1；rewardType=2 时填 0）
    }

    message ActivityCrossWorldBossRewardResponse_11000406 {
      int32 activityId = 1;                 // 活动 ID
      int32 rewardType = 2;                 // 领取的奖励类型（1 或 2）
      int32 milestoneId = 3;                // 领取的里程碑 ID（rewardType=2 时为 0）
      repeated RewardInfo rewards = 4;      // 显式发放的奖励明细
      repeated int32 claimedMilestoneIds = 5; // 最新已领取里程碑 ID 列表
      bool killRewardClaimed = 6;           // 最新击杀奖领取状态
    }

    // 4. 购买今日额外挑战次数（货币扣除通过 GoodsUpdatePush_55003501 推送）
    message ActivityCrossWorldBossBuyCountRequest_11000407 {
      int32 activityId = 1;   // 活动 ID（默认 51）
    }

    message ActivityCrossWorldBossBuyCountResponse_11000408 {
      int32 activityId = 1;       // 活动 ID
      int32 dailyBoughtCount = 2; // 更新后今日已购买次数
      int32 remainingTimes = 3;   // 更新后今日剩余可用挑战次数
    }

    // 5. 分页查询本战区伤害排行榜
    message ActivityCrossWorldBossRankRequest_11000409 {
      int32 activityId = 1;   // 活动 ID（默认 51）
      int32 page = 2;         // 页码（从 1 开始）
      int32 pageSize = 3;     // 每页条数（1 ~ 100）
    }

    message ActivityCrossWorldBossRankResponse_1100040a {
      int32 activityId = 1;                     // 活动 ID
      int32 totalCount = 2;                     // 上榜总人数
      int32 page = 3;                           // 当前页码
      int32 pageSize = 4;                       // 每页条数
      repeated CrossWorldBossRankEntry entries = 5; // 排行条目列表
      CrossWorldBossRankEntry myRankEntry = 6;  // 本人排名信息（未参与则 rank=0, damage=0）
    }
    ```

- **DC-04 [BR-06] 协议字段核对表（对齐 `proto-rules.md` 7.2 节）**：

| 消息与方向 | 字段名 | Proto 类型 | 语义来源与读写口径 |
|---|---|---|---|
| `11000401` (C->S) | `activityId` | `int32` | 活动配置 ID（默认 `51`），服务端校验存在、`type=17` 且 `isCross=true` |
| `11000402` (S->C) | `activityId`..`destroyTime` | 标量 + `repeated int32` | `scopeKey` / `crossActivityUid` 来自 `CrossWorldBossPlayerActivity`；`maxHp`~`unlockedMilestoneIds` 来自 Cross `query_detail`；个人次数来自 `ensureDailyReset()` 后 `CrossWorldBossPlayerActivity` |
| `11000403` (C->S) | `activityId`, `damage` | `int32`, `int64` | `damage` 在 Game/Cross 双侧校验 `damage > 0 && damage <= maxSingleDamage` |
| `11000404` (S->C) | `actualDamage`..`killRewards` | 标量 + `repeated int32` + `repeated RewardInfo` | `actualDamage`~`unlockedMilestoneIds` 来自 Cross 扣血返回；仅 `isKillShot=true` 时由 `PlayerHelper.addResources(..., false)` 生成 `killRewards` 随回包返回 |
| `11000405` (C->S) | `activityId`, `rewardType`, `milestoneId` | `int32` | `rewardType` 仅接受 `1`（里程碑）或 `2`（击杀奖补领）；`rewardType=1` 时校验 `1 <= milestoneId <= milestoneThresholds.length` |
| `11000406` (S->C) | `rewards`, `claimedMilestoneIds`, `killRewardClaimed` | `repeated RewardInfo` + 列表/布尔 | `PlayerHelper.addResources(..., false)` 生成 `rewards` 随响应显式返回，不同时重复推送 `RewardPush_55000501` |
| `11000407` (C->S) | `activityId` | `int32` | 目标跨服世界 Boss 活动 ID |
| `11000408` (S->C) | `dailyBoughtCount`, `remainingTimes` | `int32` | 扣除购买货币通过 `PlayerHelper.delResources` 隐式触发 `GoodsUpdatePush_55003501`，本响应返回最新次数 |
| `11000409` (C->S) | `activityId`, `page`, `pageSize` | `int32` | 严格校验 `page >= 1 && pageSize >= 1 && pageSize <= 100` |
| `1100040a` (S->C) | `totalCount`, `entries`, `myRankEntry` | `int32` + `CrossWorldBossRankEntry` | Cross 邮箱内从 `finalRankList`（`CLOSE` 期）或排序缓存 `sortedRankCache`（`START` 期）分页切片返回 |

- **DC-05 [BR-06] `protocol.bat` 生成与 `ActivityHandler` 自动桩体规范**：
  1. 在 `protocol/src/main/proto/ActivityMsg.proto` 添加上述定义后，在仓库根目录执行 `protocol.bat`（内部编译/调用 `cn.game.protocol.tool.PbProtocolGenerator` 与 `Proto2Java` + `ClassGenerator`）；
  2. `PbProtocolGenerator` 自动校验所有 `*Request_0x...` 与 `*Response_(Req+1)` 成对编号并生成 `ActivityMsg.java` 与 `PbProtocol.java`（新增 `ActivityCrossWorldBossInfoRequest_11000401` 等 10 个常量及 ID 映射）；
  3. `ClassGenerator#getReqMethod(reqMessage, "Activity")` 将按规则剔除 `"Activity"` 与 `"Request"` 并在 `ActivityHandler.java` 自动注入 `putInvoker` 与 5 个 `private void` 处理方法：
     - `crossWorldBossInfo(NetClient, Object)`
     - `crossWorldBossAttack(NetClient, Object)`
     - `crossWorldBossReward(NetClient, Object)`
     - `crossWorldBossBuyCount(NetClient, Object)`
     - `crossWorldBossRank(NetClient, Object)`
  4. **生成后核对要求**：确认 `ActivityMsg.proto` 无语法告警、`ActivityHandler#inititialize` 存在 5 个新 `putInvoker` 注册、且 `mvn -pl protocol,game -DskipTests test-compile` 编译通过；严禁手改工具生成的 `ActivityMsg.java` / `PbProtocol.java`。

---

## 3. 静态业务配置表与启动期校验（DC-06 ~ DC-07）

- **DC-06 [BR-06] `ActivityCrossWorldBoss` 表结构、`generate_excel.py` 源规格与 XML**：
  1. **`tools/generate_excel.py` JSON 规格**（用于产出 `ActivityCrossWorldBoss.xlsx`，四行表头严格对齐 `config-rules.md` 5.2 节；不含 `boolean` 与 `LocalDateTime` 字段，数组与二维数组严格使用 `;` 与 `|`）：
     ```json
     {
       "fileName": "ActivityCrossWorldBoss.xlsx",
       "sheets": [
         {
           "name": "ActivityCrossWorldBoss#跨服世界Boss配置",
           "cs": ["cs", "cs", "cs", "s", "s", "s", "cs", "cs", "cs", "s", "s", "s", "cs", "cs", "cs", "cs", "s"],
           "fields": [
             "ID", "bossName", "bossModelId", "maxHp", "groupSize", "zoneOverrides",
             "dailyFreeTimes", "dailyBuyLimit", "buyCosts", "maxSingleDamage", "minParticipateDamage",
             "milestoneThresholds", "milestoneRewards", "killRewards", "rankRanges", "rankRewards", "rankMailId"
           ],
           "types": [
             "int", "string", "int", "long", "int", "string",
             "int", "int", "int[][]", "long", "long",
             "int[]", "int[][]", "int[][]", "int[][]", "int[][]", "int"
           ],
           "comments": [
             "活动ID(对应Activity表ID)", "Boss名称", "Boss模型ID", "Boss最大血量", "每战区默认区服数", "静态战区覆盖(serverId:groupId;...)",
             "每日免费挑战次数", "每日最大可购次数", "阶梯购买消耗(id;count|...)", "单次上报最大伤害上限", "里程碑与榜单最低参与伤害门槛",
             "血量削减万分比里程碑(如2000;5000;8000;10000)", "各里程碑奖励(同档多奖励id;cnt;id2;cnt2|...)", "唯一最后一击奖励(id;cnt|...)",
             "伤害排行区间(min;max|...)", "各排名区间邮件奖励(id;cnt;id2;cnt2|...)", "伤害榜结算邮件ID(默认44)"
           ],
           "data": [
             [
               51, "跨服魔尊·混世魔王", 1001, 100000000, 4, "",
               3, 3, "100001;50|100001;100|100001;150", 5000000, 1,
               "2000;5000;8000;10000",
               "100001;100;100002;5000|100001;200;100002;10000|100001;300;100002;20000|100001;500;100002;50000",
               "100001;1000|100002;100000",
               "1;1|2;3|4;10|11;50|51;999999",
               "100001;2000;100002;100000|100001;1200;100002;60000|100001;800;100002;40000|100001;400;100002;20000|100001;150;100002;10000",
               44
             ]
           ]
         }
       ]
     }
     ```
  2. **运行时 XML 文件**（同步部署至 `game/src/main/resources/xml/ActivityCrossWorldBoss.xml` 与 `protocol/src/main/resources/xml/ActivityCrossWorldBoss.xml`）：
     ```xml
     <?xml version="1.0" encoding="UTF-8"?>
     <ActivityCrossWorldBoss>
         <ActivityCrossWorldBoss ID="51" bossModelId="1001" bossName="跨服魔尊·混世魔王"
             buyCosts="100001;50|100001;100|100001;150" dailyBuyLimit="3" dailyFreeTimes="3"
             groupSize="4" killRewards="100001;1000|100002;100000" maxHp="100000000"
             maxSingleDamage="5000000"
             milestoneRewards="100001;100;100002;5000|100001;200;100002;10000|100001;300;100002;20000|100001;500;100002;50000"
             milestoneThresholds="2000;5000;8000;10000" minParticipateDamage="1" rankMailId="44"
             rankRanges="1;1|2;3|4;10|11;50|51;999999"
             rankRewards="100001;2000;100002;100000|100001;1200;100002;60000|100001;800;100002;40000|100001;400;100002;20000|100001;150;100002;10000"
             zoneOverrides=""/>
     </ActivityCrossWorldBoss>
     ```
  3. **Java Config、Manager 与导表边界规范**：
     - 正式配表链路为外部配置仓库 `../configs` + `x.dic.App` 导表 + `copy.bat` 同步生成产物；
     - `[AUDIT-EXEMPT: 仓库不含外部 ../configs 工程，本期采用与导表器输出 100% 同构的标准生成类脚手架，待接入 ../configs 后由 x.dic.App 重生成覆盖，类内严禁添加非配表字段]`；
     - `protocol/src/main/java/cn/game/protocol/generated/config/ActivityCrossWorldBossConfig.java`：**严格仅保留上述 17 个原始配表 `public final` 字段**（`maxHp`、`maxSingleDamage`、`minParticipateDamage` 为 `long` 并用 `Long.parseLong` 解析），严禁向生成类内嵌 `parsedZoneOverrides` 等任何非配表衍生字段；`zoneOverrides` 解析与版本化缓存统一收口至 `CrossWorldBossConfigValidator` 与 `DefaultActivityScopeResolver`；
     - `protocol/src/main/java/cn/game/protocol/generated/manager/ActivityCrossWorldBossManager.java`：严格采用标准生成模板（继承 `ResourceListener`，单例 `instance()`，注册 `WatchServiceManager`，`load()` 加载 `xml/ActivityCrossWorldBoss.xml` 并以 `DeepImmutables.map(...)` 冻结，提供 `get(int)`、`getNullable(int)`、`list()`），禁止手改 `load()` 注入业务校验代码；
     - `protocol/src/main/java/cn/game/protocol/generated/helper/ManagerHelper.java`：在 `ManagerHelper#init()` 中补充 `ActivityCrossWorldBossManager.instance().load();`（确保 `Mail.xml`、`Activity.xml` 与本表同时就绪）。

- **DC-07 [BR-06, config-rules.md 8.2] 启动期与热重载合法性校验器（`CrossWorldBossConfigValidator`）**：
  - 新增 `game/src/main/java/cn/game/games/net/common/module/activity/CrossWorldBossConfigValidator.java`，分别在 `GameServer#start()` 与 `CrossServer#start()` 调用 `ManagerHelper.init()` 之后：
    1. 立即执行 `CrossWorldBossConfigValidator.validateAll()`；
    2. 注册既有 `ResourceListener` 热重载扩展点：**`ActivityCrossWorldBossManager.instance().addReloadConsumer(CrossWorldBossConfigValidator::validateAll)`**（XML 热重载后自动复用全量校验并刷新 `zoneOverrides` 解析缓存，禁止在生成类 `Manager#load()` 中新增不存在的钩子）；
  - **强制校验清单（任一违规均抛出 `IllegalStateException`，错误消息包含表名 `ActivityCrossWorldBoss`、行 `ID`、字段名与非法值）**：
    1. **跨表存在性**：`ActivityManager.instance().list()` 中凡 `type == ActivityTypeEnum.CrossWorldBoss.ID && !disable` 的配置，必须在 `ActivityCrossWorldBossManager.instance().getNullable(actCfg.ID)` 存在对应配置；
    2. **数值与战区参数**：`maxHp > 0`、`groupSize > 0`、`dailyFreeTimes >= 0`、`dailyBuyLimit >= 0`、`dailyFreeTimes + dailyBuyLimit > 0`、`maxSingleDamage > 0 && maxSingleDamage <= maxHp`、`minParticipateDamage >= 0`；
    3. **`zoneOverrides` 格式与版本化缓存**：若非空，按 `;` 分段每段必为 `serverId:groupId`，`serverId` 非空且不重复，`groupId > 0`；校验通过后提供 `CrossWorldBossConfigValidator.resolveZoneOverrides(ActivityCrossWorldBossConfig)` 返回按 `ActivityCrossWorldBossManager.instance().currentVersion()` 缓存的不可变 `Map<String, Integer>`；
    4. **购买消耗**：若 `dailyBuyLimit > 0`，`buyCosts.length > 0`，每档长度必为 `>= 2` 的正偶数，且所有 `itemId > 0`、`count > 0`、`isValidRewardId(itemId)`（统一委托 `ItemHelper.checkConfig(itemId)` 或覆盖 `GoodsTypeEnum` 下 `Asset`、`ItemManager`、`HeroManager`、`HeroSkinManager`、`EquipManager`、`HCHeroManager`、`FairyFriendManager` 等全资源表，绝不漏检货币类 `Asset`）；
    5. **里程碑**：`milestoneThresholds.length > 0`、`milestoneThresholds.length == milestoneRewards.length`、阈值严格递增且在 `(0, 10000]` 范围内；每档 `milestoneRewards[i]` 为正偶数长度，每个 `[itemId, count]` 通过 `isValidRewardId(itemId)` 且 `count > 0`；
    6. **最后一击奖励**：`killRewards.length > 0`，每项长度为正偶数且每对 `[itemId, count]` 通过 `isValidRewardId(itemId)` 且 `count > 0`；
    7. **排行分段与邮件**：`rankRanges.length > 0`、`rankRanges.length == rankRewards.length`；每项 `rankRanges[i]` 长度 `== 2`、`minRank >= 1`、`minRank <= maxRank`，首段 `minRank == 1`，相邻段连续不重叠不留缝（`rankRanges[i-1][1] + 1 == rankRanges[i][0]`）；每档 `rankRewards[i]` 为正偶数长度且物品合法；`MailManager.instance().getNullable(cfg.rankMailId) != null`。

---

## 4. 战区分组 `ActivityScopeResolver` 与 `CrossActivityService` 多战区开启调度（DC-08 ~ DC-10）

- **DC-08 [BR-01, EX-05] `ActivityScopeResolver` 接口扩展与 `DefaultActivityScopeResolver` 战区分组策略**：
  - `game/src/main/java/cn/game/games/net/common/module/activity/ActivityScopeResolver.java`：
    1. 保留现有签名：`String resolveScopeKey(ActivityConfig config, String serverId);`
    2. 新增默认方法（不破坏任何已有实现类与单测桩）：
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
    1. 新增常量与判定辅助：`public static final String ZONE_SCOPE_PREFIX = "group_";`、`public static final int DEFAULT_ZONE_GROUP_SIZE = 4;`、`public static boolean isZoneGroupedActivity(ActivityConfig config)`（当 `config != null && config.type == ActivityTypeEnum.CrossWorldBoss.ID` 返回 `true`）。
    2. **`resolveScopeKey(ActivityConfig config, String serverId)` 精确规则**：
       - `config == null` -> `"all"`；
       - `config.openType == ActivityHelper.OPENTYPE_SERVER_OPEN_DAY` -> 沿用原逻辑校验 `serverId` 非空返回 `serverId.trim()`；
       - 若 `isZoneGroupedActivity(config)`：计算 `int groupId = resolveZoneGroupId(config, serverId)` 并返回 `"group_" + groupId`：
         - **优先级 0（非生产沙盒隔离战区）**：若 `ServerContext.getInstance().getRunMode() != null && !ServerContext.getInstance().getRunMode().isProduction()` 且 `SANDBOX_SERVER_ID.equals(serverId)`（`"sandbox_cwb"`），固定返回 `SANDBOX_SCOPE_KEY`（`"group_9999"`），确保 Live 双进程验收与真实战区 `group_1` 100% 物理隔离；
         - **优先级 1（静态覆盖映射）**：调用 `CrossWorldBossConfigValidator.resolveZoneOverrides(bossCfg)`（按 `ActivityCrossWorldBossManager.instance().currentVersion()` 维护不可变 `Map<String, Integer>` 缓存，不再读取 `*Config` 衍生字段），若 `serverId != null` 命中 `overrideGroupId > 0`，直接返回 `overrideGroupId`；
         - **优先级 2（`VirtualServerView.seq` 自动分桶）**：从 `ServerHelper.getServerOpenMap().get(serverId)` 读取视图（零改 `core/VirtualServerRegistry` 与 ZK）；若 `view != null && view.seq != null && view.seq > 0`，取 `groupSize`（来自 `ActivityCrossWorldBossConfig.groupSize`，缺省 `4`）计算 `groupId = (view.seq - 1) / groupSize + 1`；
         - **优先级 3（安全兜底）**：若 `serverId` 为空、视图不存在、或 `view.seq == null || view.seq <= 0`，**兜底归入 `group_1` 并打印 warn 日志**：`log.warn("跨服战区分组缺少有效区服序号，兜底归入 group_1: configId={}, serverId={}, seq={}", config.ID, serverId, view == null ? null : view.seq);`；
       - 其他 `OPENTYPE_DATE` 普通全局活动 -> 保持返回 `GLOBAL_SCOPE_KEY`（`"all"`）。
    3. **`resolveActiveScopeKeys(ActivityConfig config, Collection<VirtualServerView> servers)` 精确规则**：
       - `config == null` -> `Collections.singleton(GLOBAL_SCOPE_KEY)`；
       - `config.openType == ActivityHelper.OPENTYPE_SERVER_OPEN_DAY` -> 遍历 `servers` 过滤 `ActivityBase.canOpenForServer(config, v.ID)` 后收集 `resolveScopeKey(config, v.ID)` 返回 `LinkedHashSet`；
       - 若 `isZoneGroupedActivity(config)`：
         - 若 `servers == null || servers.isEmpty()`：记录 `log.warn("战区跨服活动无有效逻辑服视图，兜底开启默认战区 group_1: configId={}", config.ID);`，返回 `Collections.singleton("group_1")`（保障单机开发/离线集成测试与未接 ZK 沙盒环境下仍能唯一拉起 `group_1` 实例）；
         - 否则遍历 `servers`（忽略 `null` 或 `ID` 为空的视图），逐服调用 `resolveScopeKey(config, v.ID)` 收集进 `LinkedHashSet<String>`，自动去重合并（例如 `seq 1~4` 归并为 `"group_1"`，`seq 5~8` 归并为 `"group_2"`；若 `server_5` 静态覆盖到 `group 1`，则不会额外生成 `"group_2"`）；
       - 其他普通全局 `OPENTYPE_DATE` 活动 -> 返回 `Collections.singleton(GLOBAL_SCOPE_KEY)`（`"all"`）。

- **DC-09 [BR-01, EX-05] `CrossActivityService` 多战区调度、新服动态加入与 `VIEW` 期防护**：
  - `game/src/main/java/cn/game/games/net/cross/activity/service/CrossActivityService.java`：
    1. **扩展 `scopeResolver` 可注入性（测试友好，生产零变化）**：将 `scopeResolver` 改为 `private volatile ActivityScopeResolver scopeResolver = DefaultActivityScopeResolver.getInstance();` 并提供 `setScopeResolver(ActivityScopeResolver)`（仅传 `null` 时回退 `DefaultActivityScopeResolver.getInstance()`）。
    2. **改造 `onLeaderScheduleCheckForConfig(ActivityConfig config)`**：
       - `openType == ActivityHelper.OPENTYPE_SERVER_OPEN_DAY` 分支：**100% 保持既有逻辑不变**（遍历 `ServerHelper.getServerIds()` -> `canOpenForServer` -> `resolveScopeKey` -> `ensureActivityLeader`）；
       - `else` 分支（`OPENTYPE_DATE` 等按时间开启活动）：
         ```java
         if (!manager.canOpen(config)) {
             return;
         }
         // VIEW 预告期不提前创建 START 战斗实例；仅在正式进入 START（或非日期型已就绪）时创建
         if (config.openType == ActivityHelper.OPENTYPE_DATE
                 && ActivityStateManager.getInstance().getState(config.ID) != ActivityState.START_VALUE) {
             return;
         }
         Collection<VirtualServerView> servers = ServerHelper.getServerOpenMap().values();
         Set<String> scopeKeys = scopeResolver.resolveActiveScopeKeys(config, servers);
         for (String scopeKey : scopeKeys) {
             if (StringUtils.isEmpty(scopeKey)) {
                 continue;
             }
             ensureActivityLeader(config, scopeKey, null);
         }
         ```
         - 对既有 `"all"` 全局活动：`resolveActiveScopeKeys` 返回 `{"all"}`，行为与改造前完全一致；
         - 对 `CrossWorldBoss(ID=51)`：一次巡检按 `group_1`、`group_2`... 为每个战区调用 `ensureActivityLeader(config, scopeKey, null)`，且锁 Key `CROSS_ACTIVITY_CREATE_LOCK_51_group_<id>` 与目录 Key `CROSS_ACTIVITY_ACTIVE_UID_51_group_<id>` 各战区完全隔离。
    3. **改造 `onVirtualServerOpen(String serverId)`（支持新服动态归入已有/新战区）**：
       - 保留原 `OPENTYPE_SERVER_OPEN_DAY` 处理循环完全不变；
       - 新增遍历所有活跃且 `DefaultActivityScopeResolver.isZoneGroupedActivity(config)` 的跨服配置：
         - 校验 `config.isCross && config.isMultiplayer && ClassManager.getInstance().hasServerActivityClass(config.type) && manager.canOpen(config)` 且 `ActivityStateManager.getInstance().getState(config.ID) == ActivityState.START_VALUE`；
         - 计算新服归属 `String scopeKey = scopeResolver.resolveScopeKey(config, serverId);`；
         - 调用 `ensureActivityLeader(config, scopeKey, null);`：
           - 若新服落入已有战区（如 `seq=3` 归入 `group_1`），Leader 步骤 2 `directory.getActiveUid(51, "group_1")` 立即命中并跳过创建，新服玩家自动复用现有 `group_1` 实例；
           - 若新服落入全新战区（如 `seq=5` 归入 `group_2` 且尚无 `group_2` 实例），Leader 自动按六步防重协议创建独立 `group_2` Boss 实例。
    4. **`onActivityOpenEvent(int configId)` 与 `calcActivityDestroyTime(ActivityConfig config, String serverId)`**：
       - `onActivityOpenEvent` 复用 `onLeaderScheduleCheckForConfig(config)`，自动为全部活跃战区批量创建实例；
       - `calcActivityDestroyTime` 在 `openType == OPENTYPE_DATE (0)` 分支直接调用 `ActivityStateManager.getInstance().getDestroyTime(config.ID)`，无需改动即可为每个战区返回准确销毁时间戳。

- **DC-10 [BR-01, EX-04] `CrossActivityStore#saveOrThrow` 与 `CrossActivityService` 立即刷盘辅入口**：
  - `CrossActivityStore` 新增 `default void saveOrThrow(GameActivity activity) { save(activity); }`：
    - 生产默认实现 `DefaultCrossActivityStore` 覆写 `saveOrThrow(GameActivity)`：当 `SpringContextLoader.getContext() != null` 时执行 `DAO.executeSync(GameActivityMapper.class, MapperConstant.insertOrUpdate, activity)`，捕获任何异常后记录 `log.error("Failed to saveOrThrow GameActivity uid={}", activity.getId(), e)` 并**重新抛出 `IllegalStateException`**，绝不静默吞异常（既有 `save()` 保持不变供周期脏写兼容）；
    - 测试桩 `InMemoryCrossActivityStore` 覆写 `saveOrThrow(GameActivity)` 并新增 `setFailNextSave(boolean)` 故障注入开关，供单测精准验证落盘失败分支；
  - 在 `CrossActivityService` 新增受控方法 `public void flushActivityInMailbox(CrossActivityBase activity)`：
    - 先校验当前线程在目标 `activity.getUid()` 邮箱内（`Objects.equals(CURRENT_MAILBOX_UID.get(), activity.getUid())`，否则转 `runInActivityMailbox`）；
    - 构造 `GameActivity` 并**强制调用 `store.saveOrThrow(entity)`**，**仅在 `saveOrThrow` 无异常返回后**才执行 `activity.clearDirty()` 与 `activity.setLastSaveTime(DateUtil.currentTimeMillis())`；
    - 用途：在 `CrossWorldBossActivity#onEnd()` 置 `rankSettled = true` 后**发邮前**同步落库，以及在 `attack` 发生唯一击杀（`isKillShot = true`）及 `claim_kill_reward` 确认时立即落库，消除“DB 故障静默误清 `dirty` 或未满 5 秒脏写周期宕机导致重启重发”的崩溃窗口。

---

## 5. Cross 侧权威状态模型与动作协议（DC-11 ~ DC-14）

- **DC-11 [BR-02, SERIALIZE] `CrossWorldBossActivity` 类结构、持久化字段与序列化兼容性**：
  - 类路径：`game/src/main/java/cn/game/games/net/cross/activity/impl/CrossWorldBossActivity.java`
  - 注解与声明：`@ActivityType(type = ActivityTypeEnum.CrossWorldBoss)`、`@JsonIgnoreProperties(ignoreUnknown = true)`、`public class CrossWorldBossActivity extends CrossActivityBase`（**显式 `non-final`、保留 `public CrossWorldBossActivity()` 无参构造**，完全兼容 `JsonUtil#toJsonStringWithType` / `parseObjectWithType`）。
  - **动作类型与奖励类型字符串/整型常量**（避免定义 1..32 成员的纯大写辅助枚举引发不必要的枚举扩展键扩散）：
    - `public static final String ACTION_QUERY_DETAIL = "query_detail";`
    - `public static final String ACTION_ATTACK = "attack";`
    - `public static final String ACTION_CLAIM_MILESTONE = "claim_milestone";`
    - `public static final String ACTION_CLAIM_KILL_REWARD = "claim_kill_reward";`
    - `public static final String ACTION_QUERY_RANK = "query_rank";`
    - `public static final int REWARD_TYPE_MILESTONE = 1;`
    - `public static final int REWARD_TYPE_KILL = 2;`
  - **持久化字段（均为 `non-final`、使用常规可变集合 `HashSet` / `HashMap` / `ArrayList`）**：
    - `protected long maxHp;`
    - `protected long currentHp;`
    - `protected long totalDamage;`
    - `protected boolean killed;`
    - `protected long killerPlayerId;`
    - `protected String killerName = "";`
    - `protected String killerServerId = "";`
    - `protected long killTime;`
    - `protected boolean killRewardClaimed;`
    - `protected List<Integer> unlockedMilestoneIds = new ArrayList<>();`
    - `protected Map<Long, CrossBossDamageRecord> damageMap = new HashMap<>();`
    - `protected List<CrossBossRankEntry> finalRankList = new ArrayList<>();`
    - `protected boolean rankSettled;`
  - **嵌入式可序列化 POJO**（均为 `public static class`、**`non-final`**、含无参构造、`@JsonIgnoreProperties(ignoreUnknown = true)`，绝不使用 Java `record` 以免触发 Jackson `DefaultTyping.NON_FINAL` 类型包装冲突）：
    - `CrossBossDamageRecord`：`long playerId`, `String playerName`, `String serverId`, `long damage`, `long updateTime`, `long maxSingleHit`
    - `CrossBossRankEntry`：`int rank`, `long playerId`, `String playerName`, `String serverId`, `long damage`
  - **瞬态缓存与可注入 SPI（全部同时标注 `@JsonIgnore` 与 `transient`）**：
    - `@JsonIgnore private transient List<CrossBossRankEntry> sortedRankCache = new ArrayList<>();`
    - `@JsonIgnore private transient Map<Long, Integer> playerRankIndexCache = new HashMap<>();`
    - `@JsonIgnore private transient boolean rankCacheDirty = true;`
    - **可注入异步发邮 SPI**：`CrossWorldBossMailSender`（`@FunctionalInterface void sendMail(long receiverId, int mailId, List<Goods> goods, boolean notify)`），静态默认绑定 `MailHelper::sendMail`，提供 `setMailSender(CrossWorldBossMailSender)` 与 `resetMailSender()` 供单测零外部依赖拦截断言结算邮件参数与次数；
    - **启动初始化契约 `onStart()`**：覆写 `CrossWorldBossActivity#onStart()`（由 `CrossActivityService` 新建实例时经 `init(configId, null, true) -> startUp() -> afterStart() -> onStart()` 调用）：读取 `ActivityCrossWorldBossConfig cfg = ActivityCrossWorldBossManager.instance().getNullable(this.id);`，若配置缺失记录 `log.error("CrossWorldBoss 启动初始化缺少配置: configId={}, uid={}, scopeKey={}", id, uid, scopeKey)` 并抛出 `IllegalStateException`；合法时初始化 `maxHp = cfg.maxHp`、`currentHp = cfg.maxHp`、`totalDamage = 0L`、`killed = false`、`killerPlayerId = 0L`、`killerName = ""`、`killerServerId = ""`、`killTime = 0L`、`killRewardClaimed = false`、`unlockedMilestoneIds.clear()`、`damageMap.clear()`、`finalRankList.clear()`、`rankSettled = false`、`rankCacheDirty = true`；
    - **冷恢复与除零防御 `afterLoadFromDb()`**：负责对反序列化后可能为 `null` 的集合字段做空初始化；若 `this.maxHp <= 0L` 则从 `ActivityCrossWorldBossManager.instance().getNullable(this.id)` 回补 `maxHp`（配置仍空时记录 `log.warn` 并兜底 `1L` 彻底杜绝里程碑计算除零异常）；若 `finalRankList` 非空（处于 `CLOSE` 期）直接基于 `finalRankList` 重建 `sortedRankCache` 与 `playerRankIndexCache`，否则标记 `rankCacheDirty = true` 并调用 `ensureRankCacheUpToDate()` 重建排名索引。

- **DC-12 [BR-02, EX-01, EX-02] `executePlayerAction` JSON DTO 契约与原子扣血/解锁逻辑**：
  - 全部 5 类动作均在 `CrossActivityService#runInActivityMailbox(activityUid, ...)` 内单线程串行执行：
  - **动作 JSON DTO**（放在 `cn.game.games.net.cross.activity.dto.CrossWorldBossPayloads` 或包内 `non-final` DTO 类，使用 `JsonUtil.parseObject` / `JsonUtil.toJsonString` 序列化，不依赖额外 Proto 编译）：
    1. `ACTION_QUERY_DETAIL`：
       - 入参 `{playerId, playerName, serverId}`；允许 `START` 或 `CLOSE`（若其他状态返回 `ErrorMsgEnum.not_open`）；不标脏；
       - 返回 `{state, maxHp, currentHp, totalDamage, killed, killerPlayerId, killerName, killerServerId, killTime, killRewardClaimed, unlockedMilestoneIds, myTotalDamage, myRank, participantCount}`。
    2. `ACTION_ATTACK`：
       - 入参 `{playerId, playerName, serverId, damage}`；
       - 状态判定：若 `state != ActivityState.START_VALUE` 返回失败 `ErrorMsgEnum.not_open.ID`；若 `killed || currentHp <= 0` 返回失败 **`ErrorMsgEnum.cross_world_boss_killed.ID`**（Game 侧严禁扣次）；
       - 数值防御：读取 `ActivityCrossWorldBossConfig`（若缺失返回 `ErrorMsgEnum.config_data_not_found.ID`）；校验 `damage > 0 && damage <= cfg.maxSingleDamage`，否则返回 `ErrorMsgEnum.request_parameter_error.ID`；
       - 原子扣血与归档：
         - `long now = DateUtil.currentTimeMillis();`
         - `long actualDamage = Math.min(damage, currentHp);`
         - `currentHp -= actualDamage; totalDamage += actualDamage;`
         - `damageMap` 累加玩家累计伤害，更新 `playerName`、`serverId`、`updateTime = now`（首次造成伤害记录达成时刻，后续增伤更新时间以保证同伤害先达成者排前）、`maxSingleHit`；置 `rankCacheDirty = true`；
         - 遍历 `cfg.milestoneThresholds`（下标 `i` 对应 `milestoneId = i + 1`）：若 `((maxHp - currentHp) * 10000L) / maxHp >= cfg.milestoneThresholds[i]` 且 `!unlockedMilestoneIds.contains(milestoneId)`，加入 `unlockedMilestoneIds`；
         - 若 `currentHp <= 0`：置 `currentHp = 0L; killed = true; killerPlayerId = playerId; killerName = ...; killerServerId = ...; killTime = now; killRewardClaimed = false; isKillShot = true;` 并解锁配置中所有剩余未解锁里程碑；
         - 更新 `ensureRankCacheUpToDate()` 取得最新 `myRank`，调用 `markDirty()`；若 `isKillShot == true`，立即调用 `CrossActivityService.getInstance().flushActivityInMailbox(this)` 落盘击杀者与血量归零事实；
       - 返回 `{actualDamage, remainingHp, maxHp, killed, isKillShot, killerPlayerId, killerName, killerServerId, killTime, myTotalDamage, myRank, unlockedMilestoneIds}`。
    3. `ACTION_CLAIM_MILESTONE`：
       - 入参 `{playerId, milestoneId}`；允许 `START` 或 `CLOSE`（否则 `not_open`）；
       - 校验 `milestoneId >= 1 && milestoneId <= cfg.milestoneThresholds.length`（否则 `request_parameter_error`）、`unlockedMilestoneIds.contains(milestoneId)`（否则 `condition_check_error`）、玩家在 `damageMap` 中的 `damage >= cfg.minParticipateDamage`（否则 `condition_check_error`）；
       - 返回 `{milestoneId, myTotalDamage, unlockedMilestoneIds}`。
    4. `ACTION_CLAIM_KILL_REWARD`：
       - 入参 `{playerId, confirmOnly}`；
       - 当 `confirmOnly == true`（Game 当场直发击杀奖成功后的幂等状态确认）：允许 `START` 或 `CLOSE`；若 `killed && killerPlayerId == playerId && !killRewardClaimed` 则置 `killRewardClaimed = true`、`markDirty()`、`flushActivityInMailbox(this)`，返回成功（即使已是 `true` 也幂等返回成功）；
       - 当 `confirmOnly == false`（玩家掉线重连后通过 `11000405` 主动补领）：允许 `START` 或 `CLOSE`；若 `!killed` 返回 `condition_check_error`；若 `killerPlayerId != playerId` 返回 **`cross_world_boss_not_killer(456)`**；若 `killRewardClaimed` 返回 **`repeat_request(51)`**；通过校验后原子置 `killRewardClaimed = true`、`markDirty()`、`flushActivityInMailbox(this)`，返回成功结果。
    5. `ACTION_QUERY_RANK`：
       - 入参 `{playerId, page, pageSize}`；允许 `START` 或 `CLOSE`（否则 `not_open`）；校验 `page >= 1 && pageSize >= 1 && pageSize <= 100`（否则 `request_parameter_error`）；不标脏；
       - 刷新 `ensureRankCacheUpToDate()`（`CLOSE` 期直接读锁定的 `finalRankList`），按 `(page - 1) * pageSize` 切片返回 `entries` 与 `myRank` / `myDamage` / `totalCount`。
    6. `ACTION_ACCEPTANCE_RESET = "acceptance_reset"`（非生产环境受控验收隔离清理动作）：
       - **生产硬门禁**：首行校验 `if (ServerContext.getInstance().getRunMode() == null || ServerContext.getInstance().getRunMode().isProduction()) { return CrossActivityActionResult.fail(ErrorMsgEnum.production_gm_not_allow.ID, "生产环境禁止验收重置"); }`；
       - 仅允许对沙盒隔离战区（`"group_9999".equals(scopeKey)`）或沙盒玩家（`PlayerSaveCoordinator.isSandboxPlayerId(playerId)`）执行：支持 `mode="reset_sandbox_boss"`（恢复满血、`killed=false`、清空 `damageMap`/`unlockedMilestoneIds`/`finalRankList`、`rankSettled=false`、`state=START_VALUE` 并 `markDirty()`）、`mode="clear_player"`（移除指定沙盒玩家伤害并重算排名）与 `mode="set_damage_for_milestone"`（按目标万分比推进沙盒 Boss 扣血至未击杀阈值并记录沙盒玩家伤害以解锁指定里程碑，`markDirty()`）。

- **DC-13 [BR-02, BR-04] `join` 只读准入定位与 `queryActivitySnapshot` 扩展**：
  - `CrossWorldBoss` 所有玩家读写业务交互统一经 `executePlayerAction` 驱动；覆写 `CrossWorldBossActivity#join(long playerId, String serverId, Map<String, Object> extraData)` 为**纯防御性只读准入校验**（仅校验 `super.canJoin(playerId) && (state == ActivityState.START_VALUE || state == ActivityState.CLOSE_VALUE)`，**不触发无意义的 `markDirty()`**）；
  - `CrossActivityService#queryActivitySnapshot` 在 `act instanceof CrossWorldBossActivity bossAct` 时向 `extra` 填充 `maxHp`、`currentHp`、`killed`、`killerPlayerId`、`rankSettled`、`participantCount`，方便 GM 工具或验收套件观测节点内部状态，不影响既有 DTO 结构。

- **DC-14 [BR-04, EX-04] `onEnd()` 排名锁定、持久化回滚守卫与单向异步邮件发放**：
  - `onEnd()`（由 `CrossGlobalActivityManager#scheduleEndTask`、`ActivityShutDownTime`、或重启恢复 `loadActivitiesFromDb` 在 `activityUid` 邮箱内触发）：
    1. **构建并锁定最终排名**：按 `damage` 降序、同伤害按先达成 `updateTime` 升序、再按 `playerId` 升序对 `damageMap` 排序，写入 `this.finalRankList`（1-based `rank`）并同步刷新 `sortedRankCache` 与 `playerRankIndexCache`；
    2. **幂等守卫 + 先持久化后发邮（含异常回滚 `rankSettled = false`）**：
       ```java
       if (this.rankSettled) {
           return;
       }
       try {
           this.rankSettled = true;
           markDirty();
           CrossActivityService.getInstance().flushActivityInMailbox(this);
       } catch (Exception e) {
           this.rankSettled = false;
           markDirty();
           log.error("跨服世界Boss结算落盘失败，已回滚 rankSettled 并中止发邮: uid={}, scopeKey={}", uid, scopeKey, e);
           return;
       }
       ```
       - 因 `flushActivityInMailbox` 走 `store.saveOrThrow`，任何 DB 写入异常均会被精确捕获并立即回滚 `this.rankSettled = false`、中止本次发邮，既不出现“未落盘先发邮重启重发”，也不出现“未发邮却被 5 秒脏写误固化 `rankSettled = true` 锁死重试”；
    3. **异步逐人发邮（严禁 `await` 阻塞，遵守 `EX-04`）**：
       - 读取 `ActivityCrossWorldBossConfig cfg = ActivityCrossWorldBossManager.instance().getNullable(this.id);`；
       - 遍历 `finalRankList`：仅对 `entry.getDamage() >= cfg.minParticipateDamage` 的玩家匹配 `cfg.rankRanges` 区间索引 `idx`；
       - 从 `cfg.rankRewards[idx]` 按偶数组构造 `List<Goods>`（直接 `new Goods(arr[j], arr[j + 1])`，**不使用有缺陷的 `Goods.valueOf(int[][])`**）；
       - 为每个玩家独立 `try { mailSender.sendMail(entry.getPlayerId(), cfg.rankMailId, goodsList, true); } catch (Exception e) { log.error("跨服世界Boss排名邮件发送异常: uid={}, playerId={}, rank={}", uid, entry.getPlayerId(), entry.getRank(), e); }`；
       - `MailHelper.sendMail` 仅向 Game 发送单向异步 RPC `Future`，**严禁调用 `AsyncUtils.await` 或阻塞等待 Game 返回**，彻底消除分布式双向互锁。

---

## 6. Game 侧玩家状态、5 协议入口、路由自愈与红点闭环（DC-15 ~ DC-18）

- **DC-15 [BR-02, BR-03, BR-05, SERIALIZE] `CrossWorldBossPlayerActivity` 模型与冷重载兼容性**：
  - 类路径：`game/src/main/java/cn/game/games/net/game/module/activity/impl/player/CrossWorldBossPlayerActivity.java`
  - 注解与声明：`@ActivityType(type = ActivityTypeEnum.CrossWorldBoss)`、`@JsonIgnoreProperties(ignoreUnknown = true)`、`public class CrossWorldBossPlayerActivity extends PlayerActivityBase`（**`non-final`**、保留无参构造，兼容 `CborSnappyUtil` 与 `PlayerDataSnapshot` 冷重载）。
  - **持久化字段**（继承 `id`, `state`, `startTime`, `endTime`, `destroyTime`, `serverId`, `crossActivityUid`）：
    - `protected int dailyUsedCount;`
    - `protected int dailyBoughtCount;`
    - `protected int lastResetDay;`
    - `protected Set<Integer> claimedMilestoneIds = new HashSet<>();`
    - `protected long myTotalDamage;`
    - `protected int myRank;`
    - `protected boolean killRewardClaimed;`
  - **瞬态本地展示/红点缓存字段（`@JsonIgnore` + `transient`）**：
    - `@JsonIgnore private transient boolean cachedBossKilled;`
    - `@JsonIgnore private transient List<Integer> cachedUnlockedMilestones = new ArrayList<>();`
    - `@JsonIgnore private transient boolean cachedSnapshotSynced;`
  - **防卫性跨天与事件驱动重置**：
    - `public void ensureDailyReset()`：计算 `int today = DateUtil.getDay();`；若 `this.lastResetDay != today`，立即置 `dailyUsedCount = 0; dailyBoughtCount = 0; lastResetDay = today;`；
    - 覆写 `newDay()`：调用 `ensureDailyReset(); return true;`（在 `ActivityModule#handleEvent(NewDay)` 自动调用）；
    - 覆写 `init(int id, Object owner, boolean isNew)`：调用 `super.init(id, owner, isNew)`（内含 `ensureCrossActivityBinding()`），随后调用 `ensureDailyReset()` 并初始化瞬态集合防 NPE（登录冷恢复即完成跨天纠正与跨服绑定）。
  - **实时展示覆盖 `buildActivityInfo()`（防 `VIEW` 期状态失真）**：
    - 覆写 `CrossWorldBossPlayerActivity#buildActivityInfo()`：优先读取 `ActivityStateManager.getInstance().getState(id)`；当 `mgrState != ActivityState.NONE_VALUE` 时，以 `mgrState` 与 `ActivityStateManager.getInstance().getOpenTimeRemaining(id)` / `getDestroyTimeRemaining(id)` 构建 `ActivityInfo`（仅当 `mgrState == NONE_VALUE` 时回退本地 `this.state` / `destroyTime`），防止玩家在 `VIEW` 预告期或 `< levelLimit` 登录提前建档时 `ActivityListResponse_11000002` 把活动误下发为 `START`；
  - **跨服绑定、换期状态重置与离线跨期双路径收敛**：
    - `onCrossActivityBound(long activeUid)`：重置瞬态缓存（`cachedBossKilled = false; cachedUnlockedMilestones.clear(); cachedSnapshotSynced = false;`）并同步活动起止时间；
    - `onCrossPeriodChanged(long oldUid, long newUid)`：清空本期个人状态 `claimedMilestoneIds.clear(); myTotalDamage = 0L; myRank = 0; killRewardClaimed = false;` 及瞬态缓存，并**同步重置 `this.state` 与周期时间**：
      `int mgrState = ActivityStateManager.getInstance().getState(id);`
      `this.state = (mgrState == ActivityState.START_VALUE || mgrState == ActivityState.CLOSE_VALUE || mgrState == ActivityState.VIEW_VALUE) ? mgrState : ActivityState.START_VALUE;`
      同步刷新 `startTime`/`endTime`/`destroyTime`（取自 `ActivityStateManager` 实时值，防止沿用旧期过期时间）；（`dailyUsedCount`/`dailyBoughtCount` 仍按自然日由 `ensureDailyReset()` 管理，满足 `BR-03` & `BR-05`）；
    - **离线跨期双路径收敛**：(a) 若过第 1 期 `destroyTime` 后上线，`ActivityModule#initFromDbAfter` 的 `checkExpired()` 移除旧实例后，`onLogin` 或入口 `open(51, false)` 因 `DC-02` 已豁免 `disposableIds` 可正常重建第 2 期实例并绑定 `uid2`；(b) 若落入旧期 `endTime`~`destroyTime` 间且跨服已切 `uid2`，`initFromDbAfter` 随后执行 `init(..., false) -> ensureCrossActivityBinding() -> onCrossPeriodChanged(uid1, uid2)` 强制覆盖 `checkExpired()` 先置的 `CLOSE_VALUE` 为新期实时状态；
    - `onCrossActivityExpired(long oldUid)`：重置瞬态缓存；
    - **禁止转发无用跨服全局事件**：覆写 `handleEvent(PlayerEvent)` 为空实现（不调用 `publishEvent`），避免登录/行为事件产生冗余 `GamePlayerEventPush`。

- **DC-16 [BR-02, BR-03, BR-04, EX-01, EX-02] `ActivityHandler` 5 协议入口与防白扣/容错状态机**：
  - **统一前置入口守卫 `resolveOrOpenCrossWorldBoss(NetClient client, Player player, int activityId, Message defaultResp, boolean allowClose)`**：
    1. 查 `ActivityConfig actCfg = ActivityManager.instance().getNullable(activityId)` 与 `ActivityCrossWorldBossConfig bossCfg = ActivityCrossWorldBossManager.instance().getNullable(activityId)`：任一为 `null` 或 `actCfg.disable` 或 `actCfg.type != ActivityTypeEnum.CrossWorldBoss.ID` 或 `!actCfg.isCross` -> 回发 `config_data_not_found(56)`（或 `request_parameter_error(52)`）；
    2. 查实时状态 `int realState = resolveEffectiveState(activityId)`（读取 `ActivityStateManager.getInstance().getState(activityId)`；若单测未启动 `ActivityStateManager` 且 `player.getActivityModule().get(activityId)` 已存在，则退回玩家实例自身 `state` 供单测受控）：
       - `NONE_VALUE` -> 回发 `activity_not_found(397)`；
       - `VIEW_VALUE` -> 回发 `not_open(58)`；
       - `CLOSE_VALUE && !allowClose` -> 回发 `not_open(58)`（攻打与购买入口传 `allowClose = false`，详情、领奖与排行榜入口传 `allowClose = true`）；
    3. 校验 `actCfg.levelLimit > 0 && player.getLevel() < actCfg.levelLimit` -> 回发 `level_not_enough(57)`；
    4. **懒开启与 `bypassPriorQuery` 防卫闭环**：
       - 读取 `ActivityBase raw = player.getActivityModule().get(activityId);`
       - 若 `raw == null`（例如 `ID=51` 在玩家在线期间刚从 `VIEW` 切为 `START`，或老玩家第 1 期销毁后进入第 2 期）：调用 `player.getActivityModule().open(activityId, false);` 懒创建 `CrossWorldBossPlayerActivity`（依赖 `DC-02` 在 `PlayerActivityManager` 中对 `isCross && isMultiplayer` 的 `disposableIds` 豁免）并获取；若仍为 `null`（或非 `CrossWorldBossPlayerActivity`），回发 `activity_not_found(397)`；
       - 立即执行 `playerAct.ensureDailyReset();` 与 `playerAct.ensureCrossActivityBinding();`（确保即使客户端跳过 `11000401` 直接调用 `11000403/405/407/409`，也必先完成跨天清零、首次绑定或跨期重置！）。
  - **统一跨服 RPC 与同 `uid` 迁移单次重试包装 `invokeCrossBossAction(player, playerAct, actionType, reqPayload)`**：
    1. 先调用 `playerAct.ensureCrossActivityBinding()`，若 `crossActivityUid <= 0L` 则中断返回 `ErrorMsgEnum.activity_not_found`；
    2. 最多执行 2 次尝试（首次 + 至多 1 次迁移重试）：
       - 获取 `ServerHelper.getCrossActivityProxy(targetUid)`（严格 `CallType.PointToPoint`，缺失即抛 `CrossActivityRouteMissingException` 绝不降级 `LoadBalancer`）；
       - 发起单向 `proxy.executePlayerAction(targetUid, player.getPlayerId(), actionType, payloadJson)`；
       - 若捕获 `CrossActivityRouteMissingException` 或收到远端 `ErrorMsgEnum.activity_not_found.ID`，且当前为第 1 次尝试：
         - 记录 `long beforeUid = playerAct.getCrossActivityUid();`
         - 调用既有 **`playerAct.handleCrossRouteFailure(ex)`**（触发 `IdCache.invalidateServerId(beforeUid)` 或目录换期探测）；
         - 检查 `long afterUid = playerAct.getCrossActivityUid();`：
           - 若 `afterUid > 0L && afterUid == beforeUid`（同 `uid` 节点迁移且目录仍指同一活跃活动）：`targetUid = afterUid; continue;` 执行**最多 1 次重试**；
           - 若 `afterUid > 0L && afterUid != beforeUid`（在请求瞬间发生换期，旧期已毁）：
             - 若为幂等只读动作（`query_detail` / `query_rank`），`targetUid = afterUid; continue;` 刷新新期视图；
             - 若为写/领奖动作（`attack` / `claim_milestone` / `claim_kill_reward`），**绝不将旧期请求错打到新期**，直接中断返回 `ErrorMsgEnum.activity_not_found` 提示客户端刷新周期；
           - 若 `afterUid <= 0L`（真已销毁）：中断返回 `ErrorMsgEnum.activity_not_found`；
       - 若发生不可归因的网络/RPC 异常（非路由失效）：记录 `log.warn(..., playerId, targetUid, actionType, e)` 并返回 `ErrorMsgEnum.request_remote_server(10)`（**绝不扣减次数/货币**）；
       - 若 Cross 返回明确业务错误码（如 `cross_world_boss_killed(455)`、`cross_world_boss_not_killer(456)`、`repeat_request(51)`、`condition_check_error(55)`、`not_open(58)`、`request_parameter_error(52)`），**原样透传该精确错误码**返回对应 Typed Response（**绝不扣减玩家次数**）。
  - **5 个协议精确处理流程**：
    1. `crossWorldBossInfo` (`11000401 -> 11000402`, `allowClose = true`)：
       - `invokeCrossBossAction(ACTION_QUERY_DETAIL)` -> 同步刷新 `myTotalDamage`、`myRank`、`cachedBossKilled`、`cachedUnlockedMilestones`、`cachedSnapshotSynced = true`；回包全部 22 个字段。
    2. `crossWorldBossAttack` (`11000403 -> 11000404`, `allowClose = false`)：
       - 前置校验 `damage > 0 && damage <= bossCfg.maxSingleDamage`（否则 `request_parameter_error(52)`，不发 RPC、不扣次）；
       - 计算可用次数 `int maxTimes = bossCfg.dailyFreeTimes + playerAct.getDailyBoughtCount();`；若 `playerAct.getDailyUsedCount() >= maxTimes` -> 返回 `times_limit(61)`，不发 RPC；
       - 若本地缓存已知 `cachedBossKilled == true` 且绑定 `uid` 未换期，仍允许经过 `ensureCrossActivityBinding()` 并由 Cross 兜底权威拒绝（若 Cross 返回 `cross_world_boss_killed(455)` 同步更新 `cachedBossKilled = true` 并直接报错返回，`dailyUsedCount` 保持不变！）；
       - 发起 Cross `ACTION_ATTACK` -> **仅当 Cross 返回成功且 `actualDamage > 0` 时**：
         - `playerAct.setDailyUsedCount(playerAct.getDailyUsedCount() + 1);`
         - 同步更新 `myTotalDamage`、`myRank`、`cachedBossKilled = resp.killed`、`cachedUnlockedMilestones = resp.unlockedMilestoneIds`；
         - `GameLogger.activity(player, activityId, resp.actualDamage);`
         - 若 `resp.isKillShot && !playerAct.isKillRewardClaimed()`：调用 `PlayerHelper.addResources(player, bossCfg.killRewards, OpType.CrossWorldBoss, false)`，置 `playerAct.setKillRewardClaimed(true)`，写入回包 `killRewards`，并触发一次 best-effort 非阻塞确认 `ACTION_CLAIM_KILL_REWARD(confirmOnly=true)`（捕获异常仅打 warn，不影响玩家本次攻打结果）；
       - 回包 `11000404`。
    3. `crossWorldBossReward` (`11000405 -> 11000406`, `allowClose = true`)：
       - 校验 `rewardType == 1 || rewardType == 2`（否则 `request_parameter_error(52)`）；
       - **分支 `rewardType == 1`（战区血量里程碑奖）**：
         - 校验 `1 <= milestoneId <= bossCfg.milestoneThresholds.length`（否则 `request_parameter_error`）；
         - Game 侧预判 `!playerAct.getClaimedMilestoneIds().contains(milestoneId)`（否则 `repeat_request(51)`，省一次 RPC）；
         - 调用 Cross `ACTION_CLAIM_MILESTONE` 校验已解锁且 `myTotalDamage >= bossCfg.minParticipateDamage`；
         - Cross 通过后，写入 `playerAct.getClaimedMilestoneIds().add(milestoneId)`，同步刷新 `myTotalDamage` 与 `cachedUnlockedMilestones`，调用 `PlayerHelper.addResources(player, bossCfg.milestoneRewards[milestoneId - 1], OpType.CrossWorldBoss)`（底层委托 `notify=false` 静默入账并收集 `List<RewardInfo>`，与 `addResources(..., int[][], OpType, false)` 口径一致，全部奖励由 `11000406.rewards` 显式返回、不重复推 `RewardPush_55000501`，对齐 `proto-rules.md` §6.2），`GameLogger.activity(player, activityId, milestoneId)`；
       - **分支 `rewardType == 2`（最后一击击杀奖断线兜底补领）**：
         - Game 侧预判 `!playerAct.isKillRewardClaimed()`（否则 `repeat_request(51)`）；
         - 调用 Cross `ACTION_CLAIM_KILL_REWARD(confirmOnly=false)`，Cross 校验 `killed && killerPlayerId == playerId && !killRewardClaimed` 并原子置 `killRewardClaimed = true` + 立即落库；
         - Cross 通过后，Game 置 `playerAct.setKillRewardClaimed(true)`，调用 `PlayerHelper.addResources(player, bossCfg.killRewards, OpType.CrossWorldBoss, false)`，记录 `GameLogger.activity(player, activityId, 0)`，显式填入 `11000406.rewards`。
    4. `crossWorldBossBuyCount` (`11000407 -> 11000408`, `allowClose = false`)：
       - 校验 `playerAct.getDailyBoughtCount() < bossCfg.dailyBuyLimit`（否则 `buy_over_limit(108)`）；
       - 取阶梯消耗 `int[] costPair = bossCfg.buyCosts[Math.min(playerAct.getDailyBoughtCount(), bossCfg.buyCosts.length - 1)]`；校验 `PlayerHelper.isEnough(player, costPair)`（否则 `resource_not_enough(60)`）；
       - 单向调用 Cross `ACTION_QUERY_DETAIL` 确认 `!detail.killed && detail.state == ActivityState.START_VALUE`（若已击杀置 `cachedBossKilled = true` 并返 `cross_world_boss_killed(455)`，**不扣货币**）；
       - 调用 `PlayerHelper.delResources(player, costPair, OpType.CrossWorldBoss)`（内部隐式推送 `GoodsUpdatePush_55003501`）；
       - `playerAct.setDailyBoughtCount(playerAct.getDailyBoughtCount() + 1)`；`GameLogger.activity(player, activityId, playerAct.getDailyBoughtCount())`；回包最新已购与剩余次数。
    5. `crossWorldBossRank` (`11000409 -> 1100040a`, `allowClose = true`)：
       - 校验 `page >= 1 && pageSize >= 1 && pageSize <= 100`（否则 `request_parameter_error(52)`）；
       - 调用 Cross `ACTION_QUERY_RANK(page, pageSize)`，更新 `playerAct.setMyRank(resp.myRank)`、`myTotalDamage`，回包 `1100040a`。

- **DC-17 [BR-04, EX-01] 最后一击“当场直发 + 断线补领”防双发/不漏发状态机闭环**：
  - 核心不变量来源：`PlayerDataSnapshot` 将玩家所有模块（`CurrencyModule`、`ItemModule` 等背包资源与 `ActivityModule` 中的 `CrossWorldBossPlayerActivity`）压缩为单个 `t_player_data.modules` CBOR 二进制快照由 `PlayerSaveCoordinator` **原子落盘**，不可能出现“发了货币但没存 `playerAct.killRewardClaimed=true`”的分裂态。
  - 状态机全分支闭环表：

| 场景阶段 | Game (`playerAct.killRewardClaimed`) | Cross (`killerPlayerId`, `killRewardClaimed`) | 执行动作与结果 |
|---|---|---|---|
| 1. 正常当场击杀并落盘 | `false -> true` + `addResources` 同快照提交 | `killerId=A, killRewardClaimed=false -> true`（异步确认） | 当场发放 1 次；后续再调补领被 Game `repeat_request(51)` 秒拒 |
| 2. 当场击杀但确认 RPC 丢失（Game 已存） | `true`（与资源同快照已持久化） | `killerId=A, killRewardClaimed=false` | 玩家再调补领仍被 Game `repeat_request(51)` 拒发，绝不双发 |
| 3. Cross 提交 `isKillShot=true` 后 Game 发奖保存前宕机 | `false`（重启恢复仍为 `false` 且无奖励） | `killerId=A, killRewardClaimed=false`（`flushActivityInMailbox` 已持久） | 重连后调 `11000405(rewardType=2)`：Game 放行 -> Cross 校验通过置 `true` 并立即落库 -> Game 发奖并置 `true`，不漏发 |
| 4. 非击杀者 B 尝试领击杀奖 | `false` | `killerId=A != B` | Cross 拒绝 `cross_world_boss_not_killer(456)` |
| 5. 补领成功且 Cross 已置 `true`，之后任意重试 | `true`（或异常恢复） | `killerId=A, killRewardClaimed=true` | Game 与 Cross 双重 `repeat_request(51)` 拦截，绝不双发 |

- **DC-18 [BR-05] `hasRed()` 与 `ActivityHandler#list` 零同步跨服 RPC 原则**：
  - `CrossWorldBossPlayerActivity#hasRed()` 严格只读本地字段，**绝不发起任何跨服 RPC**：
    1. 查 `ActivityConfig actCfg` 与 `ActivityCrossWorldBossConfig bossCfg`（任一为空返回 `false`）；
    2. 查等级门槛 `if (actCfg.levelLimit > 0 && player != null && player.getLevel() < actCfg.levelLimit) return false;`；
    3. 取当前有效状态 `int effState = ActivityStateManager.getInstance().getState(id);`（若返回 `NONE` 则回退 `this.state`）；仅 `START` 与 `CLOSE` 允许亮红点；
    4. 按当前日期实时估算今日有效已用/已购次数（`lastResetDay == DateUtil.getDay()` 取当前字段，否则视为 `0`，避免只读接口改写持久化字段）；
    5. 判定规则：
       - 若 `(effState == START_VALUE || effState == CLOSE_VALUE)` 且 `myTotalDamage >= bossCfg.minParticipateDamage` 且存在 `mId` 属于 `cachedUnlockedMilestones` 但不在 `claimedMilestoneIds` -> 返回 `true`；
       - 若 `effState == START_VALUE && !cachedBossKilled && (bossCfg.dailyFreeTimes + effectiveBought - effectiveUsed) > 0` -> 返回 `true`；
       - 其余情况返回 `false`。
  - `ActivityHandler#list`（`11000001`）与 `ActivityHandler#redPoint`（`11000003`）全链路零 Cross RPC：`list` 仅合并本地三源去重下发 1 条 `ID=51`；玩家上线满足等级且有剩余次数即亮红点。

---

## 7. 设计决策记录（DR-01 ~ DR-05）

- **DR-01 [BR-01, 决策 1A/3B] `ActivityScopeResolver#resolveActiveScopeKeys` 默认方法 + `seq` 分桶**：在 `ActivityScopeResolver` 新增默认方法 `resolveActiveScopeKeys(config, servers)` 并复用 `ActivityCrossWorldBossConfig` 存 `groupSize` 与 `zoneOverrides`，零改 `core/VirtualServerRegistry` 与 ZK 节点，既兼容 `"all"` / `OPENTYPE_SERVER_OPEN_DAY` 活动，又支持多战区并发开启与 `VirtualServerOpen` 新服自动归组。
- **DR-02 [BR-06] 独立 `ActivityCrossWorldBoss` 静态表 + 启动跨表强校验**：不往通用 `ActivityConfig` 塞 Boss 专属列，独立维护 `ActivityCrossWorldBossConfig`/`Manager`/XML 并在 `ManagerHelper.init()` 后执行 `CrossWorldBossConfigValidator.validateAll()`，阻断坏配表进入运行期扣费流程。
- **DR-03 [BR-02, EX-01] 攻打失败不扣次 vs 先扣后退**：采用“Game 预校验次数与伤害 -> Cross 邮箱原子扣血 -> 仅成功扣血返回后才递增 `dailyUsedCount`”模式，消除 Boss 刚被击杀或跨服不可达时的先扣再退竞态与日志污染。
- **DR-04 [BR-04, EX-04] `rankSettled` 先落盘后异步发邮 + `CrossWorldBossMailSender` SPI**：在 `onEnd()` 先置 `rankSettled = true` 并调用 `flushActivityInMailbox` 落库，再非阻塞调用 `CrossWorldBossMailSender`（默认 `MailHelper::sendMail(..., 44, goods, true)`），严禁 `await` 阻塞，单测可注入内存发邮桩精确校验零漏发/零重发。
- **DR-05 [EX-02, EX-03] 路由失败“同 uid 重试 1 次、换期分流”准则**：遇路由失效先调用 `handleCrossRouteFailure(e)` 清理局部 `IdCache`；仅同 `uid` 迁移时重发原动作 1 次；已换期时仅只读查询切新期重查，写操作报错拦截绝不误打新期 Boss。

---

## 8. 旧路径扩展 8 维覆盖矩阵（DC-19）

- **DC-19 [BR-01~06] `ActivityTypeEnum.CrossWorldBoss` 全生命周期 8 维覆盖声明**：
  1. **INIT**：`ClassManager#init` 双桶注册 `CrossWorldBossActivity` 与 `CrossWorldBossPlayerActivity`；`ManagerHelper#init` 加载配置后由 `CrossWorldBossConfigValidator#validateAll` 校验；`CrossActivityService#onLeaderScheduleCheck` 与 `onVirtualServerOpen` 按 `ActivityScopeResolver#resolveActiveScopeKeys` 初始化各战区实例与血量；`ActivityHandler` 入口懒开玩家实例并完成绑定。
  2. **QUERY**：`ActivityHandler#list` 去重 `ID=51` 且零同步 Cross RPC；`ActivityHandler#redPoint` 调 `CrossWorldBossPlayerActivity#hasRed()` 纯本地零 RPC 判定；`crossWorldBossInfo(11000401)` 与 `crossWorldBossRank(11000409)` 经 `getCrossActivityProxy` 投递 `activityUid` 邮箱执行 `query_detail` / `query_rank`。
  3. **VALIDATE**：启动期校验配表；`ActivityHandler` 校验 `ActivityConfig(51)` 状态（`VIEW` 拒进、`CLOSE` 拒打/拒买）、`levelLimit`、伤害 `(0, maxSingleDamage]`、可用次数、买次上限与资源余额；Cross 邮箱二次校验 `killed`、里程碑门槛与 `killerPlayerId`。
  4. **MUTATE**：Cross 邮箱串行扣血、累加 `damageMap`、解锁里程碑、原子判定唯一 `isKillShot`；Game 仅扣血成功后递增 `dailyUsedCount`、当场发击杀奖并异步确认，买次经 `PlayerHelper#delResources` 扣费，领奖经 `PlayerHelper#addResources` 发奖，严格遵循 `EX-04` 单向无反向等待。
  5. **PERSIST**：`CrossWorldBossActivity` 落库 `t_game_activity(server_id="group_<id>")`，击杀与 `onEnd` 结算前调用 `flushActivityInMailbox` 立即刷盘；Redis 按战区维护目录与 `IdCache`；玩家侧与资源变更经 `CborSnappyUtil` 同快照原子存盘并记 `GameLogger#activity`。
  6. **RESET**：`newDay()` 与全部入口前置 `ensureDailyReset()` 按 `DateUtil.getDay()` 清零 `dailyUsedCount`/`dailyBoughtCount`；`onCrossPeriodChanged` 清空上期 `claimedMilestoneIds`/`myTotalDamage`/`myRank`/`killRewardClaimed`；`onEnd()` 锁榜结算；`onDestroy()` CAS 摘除目录并删行。
  7. **SERIALIZE**：Cross/Game 实体及内嵌 `CrossBossDamageRecord`/`CrossBossRankEntry` 均声明 `non-final`、无参构造、`@JsonIgnoreProperties(ignoreUnknown = true)`、瞬态与 SPI 标 `transient` + `@JsonIgnore`，兼容 `JsonUtil` 与 `CborSnappyUtil` 冷重载，`afterLoadFromDb()` 重建排名索引。
  8. **COMPENSATE**：遇路由失效调 `handleCrossRouteFailure(e)` 驱逐局部 `IdCache`，同 `uid` 迁移单次重试、换期写拒错打；掉线未存当场击杀奖经 `11000405(rewardType=2)` 依托 Cross 双保险补领；`CrossActivityDataLoader` 重载跨过 `endTime` 自动补结算且 `rankSettled` 幂等防重发；缺 `seq` 兜底归入 `group_1` 并打 warn。

---

## 9. 需求追踪、测试矩阵（TW-01 ~ TW-06）与 Live 集群验收蓝图

### 9.1 `BR-*` / `EX-*` / `AC-*` 全量追踪矩阵

| 需求条款 | 对应设计条款 | 对应测试用例（`TW-*` / `TC-*`） |
|---|---|---|
| `BR-01`（号段预留、双桶注册、战区分组） | `DC-01`, `DC-02`, `DC-08`, `DC-09` | `TW-01` (`TC-CWB-TYPE-DUAL-REGISTRY-AND-ZONE-SCOPE`) |
| `BR-02`（Boss 核心状态、轻共斗扣血） | `DC-11`, `DC-12`, `DC-15`, `DC-16` | `TW-02` (`TC-CWB-CONCURRENT-KILLSHOT-AND-NO-WASTE`) |
| `BR-03`（每日次数重置、阶梯购买） | `DC-06`, `DC-15`, `DC-16` | `TW-03` (`TC-CWB-DAILY-RESET-BUY-AND-REWARD-GUARDS`) |
| `BR-04`（里程碑/击杀直发+补领/`onEnd` 异步邮件） | `DC-10`, `DC-12`, `DC-14`, `DC-16`, `DC-17` | `TW-03`, `TW-04` (`TC-CWB-END-SETTLE-MAIL-IDEMPOTENCY`) |
| `BR-05`（三段周期、换期清理、零 RPC 红点/列表） | `DC-02`, `DC-15`, `DC-18` | `TW-01`, `TW-04`, `TW-05` |
| `BR-06`（Proto 协议、`ActivityCrossWorldBossConfig` 校验） | `DC-03`~`DC-07` | `TW-01`, `TW-06` (`TC-CWB-CONFIG-PROTO-AND-LEGACY-REGRESSION`) |
| `EX-01`（并发双杀拦截、不白扣次数） | `DC-12`, `DC-16` | `TW-02` |
| `EX-02`（伤害 `<=0` / 超上限拦截） | `DC-12`, `DC-16` | `TW-02` |
| `EX-03`（路由迁移单次重试、换期不误打、无活动拦截） | `DC-16` | `TW-05` (`TC-CWB-RECOVERY-COLD-RELOAD-AND-MIGRATION`) |
| `EX-04`（Cross 重启恢复、`endTime` 跨过补结算、`rankSettled` 防重发） | `DC-10`, `DC-11`, `DC-14` | `TW-04`, `TW-05` |
| `EX-05`（多战区隔离、`VirtualServerOpen` 新服归组） | `DC-08`, `DC-09` | `TW-01` |
| `EX-06`（单服 `WorldBossBattle` 与既有活动零回归） | `DC-01`, `DC-08` | `TW-06` |
| `AC-01`~`AC-05`（编译、隔离、并发、奖励、重载换期） | `DC-01`~`DC-19` | `TW-01`~`TW-06` |
| `AC-06`（Live 双进程集群验收套件） | 第 9.3 节蓝图 | `CrossWorldBossModuleAcceptanceSuite` |

### 9.2 JUnit 进程内验收矩阵（`TW-01` ~ `TW-06`）

- **TW-01 [BR-01, BR-05, BR-06, EX-05, EX-06, AC-02] 双桶注册、多战区隔离、`VirtualServerOpen` 与零 RPC 红点/列表**：校验 `ClassManager` 双桶注册 `type=17`；校验配置加载与 `CrossWorldBossConfigValidator` 正/负向校验；校验 `S1(seq=1)/S2(seq=2)` 共享 `group_1(uid1)`、`S3(seq=5)` 独立 `group_2(uid2)`、`VirtualServerOpen` 归并/新开及缺 `seq` 兜底 `group_1`；校验 `list` 去重 1 条 `ID=51` 且 `redPoint` 零 Cross RPC。
- **TW-02 [BR-02, EX-01, EX-02, AC-03] 多线程并发攻打、唯一最后一击、不白扣次数与反作弊拦截**：16 线程并发击杀低血 Boss，断言 `currentHp==0`、`killed==true`、有效伤害和等于 `maxHp`、严格仅 1 人得 `isKillShot=true` 与击杀奖，其余见 `cross_world_boss_killed(455)` 且不扣 `dailyUsedCount`；验证 `<=0` / 超 `maxSingleDamage` / 低等级 / `VIEW` & `CLOSE` 攻打均被拦截且不扣次。
- **TW-03 [BR-03, BR-04, EX-01, AC-04] `bypassPriorQuery`、防卫跨天重置、购买次数与三类领奖防双发闭环**：跳过详情直接发起写协议，验证 `ensureDailyReset()` 与 `ensureCrossActivityBinding()`；校验阶梯买次扣费、超上限 `108`、死 Boss 买次 `455` 不扣钱；校验里程碑门槛/领奖/防重；校验 Cross `killerPlayerId=A, killRewardClaimed=false` 时补领 `11000405(rewardType=2)` 仅成功 1 次、非击杀者 `456`、重领 `51`。
- **TW-04 [BR-04, BR-05, EX-04, AC-04] `onEnd()` 排名锁定、`rankSettled` 先落盘后发邮与重启幂等**：同分先达成优先排序；注入 `CrossWorldBossMailSender` 验证先持久化 `rankSettled=true` 后异步发 `Mail(44)`，重复 `end()` 或重启不重发；`CLOSE` 期禁攻打/买次，允许查榜与领奖。
- **TW-05 [BR-05, EX-03, EX-04, AC-05] 停服保存、JSON/CBOR 冷重载、节点迁移单次重试与换期重置**：`saveAll(true)` + `JsonUtil` 恢复后状态与排名索引完整；`CborSnappyUtil` 冷重载玩家状态完整；同 `uid` 迁移失效 `IdCache` 后单次重试成功；换期 `uid2` 触发 `onCrossPeriodChanged` 清空旧期领奖/累计伤害且写操作拒跨期错打。
- **TW-06 [AC-01, EX-06] 工程编译、协议生成与既有回归基线**：验证 `protocol.bat`、`compile`/`test-compile` 与既有 `CrossActivityAndDualBindingTest`、`FirstChargeCalibrationTest`、`PaymentFailureResponseTest`、`PaymentDeliveryLifecycleTest`、`PlayerModuleResetTest`、`ModuleAcceptancePlatformTest`、`FeatureWorkbenchServiceTest` 零回归通过。

### 9.3 Live `GameServer + CrossServer` 双进程集群验收蓝图（`CrossWorldBossModuleAcceptanceSuite`）

- **类定位与注册**：新增 `game/src/main/java/cn/game/games/net/game/gm/acceptance/suites/CrossWorldBossModuleAcceptanceSuite.java`，在 `ModuleAcceptanceEngine` 构造器注册（`MODULE_ID = 0x11`，`MODULE_KEY = "crossWorldBoss"`，`getRequiredServerTypes()` 返回 `List.of(ServerType.Game, ServerType.Cross)`，`RELATED_TABLES = List.of("ActivityConfig", "ActivityCrossWorldBossConfig", "MailConfig")`）。
- **沙盒战区物理隔离与等级夹具（零污染线上 `group_1`）**：
  - 仅在非生产模式下执行；`ensureSandboxCrossBoss(Player player)` 将沙盒玩家 `serverId` 暂切为 `"sandbox_cwb"`（由 `DefaultActivityScopeResolver` 固定映射至隔离战区 `"group_9999"`，**对线上真实 `group_1` 零污染**），通过 `RedisCrossActivityDirectory.getInstance().getActiveUid(51, "group_9999")` 按需调用 `ServerHelper.getCrossActivityBalanceProxy().createOrEnsureActivity(IdUtil.getId(), 51, "group_9999", "sandbox_cwb")` 创建沙盒实例，随后发送 `ACTION_ACCEPTANCE_RESET(mode="reset_sandbox_boss")` 恢复满血与初始态；
  - 校验等级门槛时保存并压低 `Asset.playerExp`（`originLv = expLevelMap.getValue(Asset.playerExp.ID)` -> `setValue(Asset.playerExp.ID, 1)`），调用 `11000401` 断言 `level_not_enough(57)`，并在 `try/finally` 强制还原 `originLv` 与原始 `serverId`。
- **双轨执行与清理**：
  1. `runContractCases` 经 `InProcessAcceptanceKit.invokeProto` 走真实 `GameServer -> CrossServer` RPC 依次校验：等级拦截(`57`) -> 详情查询成功(`11000401`, 验证 `scopeKey="group_9999"`) -> 非法伤害 `0`/`maxSingleDamage+1` 拦截(`52`) -> 正常攻打扣血并上榜(`11000403`+`11000409`) -> 买次资源不足(`60`)/成功/超限(`108`) -> 未解锁里程碑拦截(`55`)/调 `ACTION_ACCEPTANCE_RESET(mode="set_damage_for_milestone")` 推进血量后领取(`11000405`)/重复拦截(`51`) -> 沙盒双玩家击杀后非击杀者补领拦截(`456`)；
  2. `runMatrixScan` 遍历 `ActivityCrossWorldBossManager.instance().list()` 全量配置，对每条配置重置沙盒玩家与沙盒 `group_9999` 实例后：(a) 逐档重置 `dailyBoughtCount`、补足资源并实测全部 `buyCosts` 阶梯（超 `dailyBuyLimit` 档验证配置合法与超限拦截 `108`）；(b) 逐档调用 `set_damage_for_milestone` 将沙盒 Boss 推进过各 `milestoneThresholds[i]`（未击杀前）并调用 `11000405(rewardType=1, milestoneId=i+1)` 100% 实测全部里程碑奖励发放；`finally` 调用 `ACTION_ACCEPTANCE_RESET(mode="reset_sandbox_boss")` 重置沙盒实例并清理沙盒玩家 `CrossWorldBossPlayerActivity`。
