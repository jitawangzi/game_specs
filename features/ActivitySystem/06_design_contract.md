# ActivitySystem 设计契约（cross-activity-and-dual-binding）

- **Feature**: `ActivitySystem`
- **TaskId**: `cross-activity-and-dual-binding`（T3，`LEGACY_EXTENSION`）
- **需求基线**: `.ai-workspace/specs/features/ActivitySystem/01_server_rules.md`（`BR-01`~`BR-05`、`EX-01`~`EX-05`、`AC-01`~`AC-05`）与 `00_brainstorm_scratchpad.md`（决策 `1A`、`2B`、`3A`）
- **代码基线**: `42d61342345b074efee6f4ad1997e425452c8c9b`
- **工程红线**: 严格遵守 `.ai-workspace/context/coding-style.md`（禁止静态导入、统一 `DateUtil.currentTimeMillis()` / `DateUtil.nowDate()`、中文注释为主、异常日志带 Throwable、改动副作用持久化闭环、不改 `protocol` 与外部配表/既有表结构）。

---

## 1. 设计目标与总体架构（DC-01 ~ DC-02）

- **DC-01 [BR-01, BR-02, BR-03, BR-04, BR-05] 活动双端解耦与三层运行模型落地**：保持外部配表 `ActivityConfig`、`ActivityTypeEnum` 及客户端协议 `ActivityMsg.proto` 完全不变，在服务端建立清晰的三层活动实例体系：
  1. **纯/双端玩家侧 (`PlayerActivityBase extends ActivityBase`)**：挂载于玩家 `ActivityModule` 内（含 `PlayerActivityManager`），随玩家数据独立存读档；承接 `hasRed`、`buildActivityShowInfo`、`syncActivityInfo`、`receive` 及跨服绑定字段 `crossActivityUid`。
  2. **Game 无状态全服侧 (`GameActivityBase` / `MultiPlayerActivityBase` extends `ActivityBase`)**：仅接管 `!config.isCross && config.isMultiplayer` 的本服全服活动（如 `ServerOpenRankActivity`、`DaShengLeiTaiActivity`），由 `GameActivityService` + `GameGlobalActivityManager` 在内存中基于配置与 `DateUtil` 虚拟时钟直接维护，**彻底停止写入/读取/删除 `t_game_activity`**。
  3. **Cross 有状态跨服侧 (`CrossActivityBase extends ActivityBase`)**：接管 `config.isCross && config.isMultiplayer` 的跨服活动，独占 `t_game_activity` 持久化（复用 `server_id` 字段存放 `scopeKey`），采用“Leader 唯一协调创建 + 负载均衡分派 + Redis 目录发现 + `IdCache` 路由 + 单 `activityUid` 虚拟线程邮箱串行”分布式架构。

- **DC-02 [BR-02, BR-05] 零协议与零外部表结构改动约束**：
  1. `protocol` 模块中的 `ActivityTypeEnum.java`（保留 `ServerOpenRank(11)` 与 `ServerOpenRankPlayer(12)` 枚举常量）、`ActivityConfig.java`、`ActivityMsg.proto` 及生成类均不修改；
  2. `t_game_activity` 数据库表结构不做 `ALTER TABLE` 改动，直接复用 `id`（存 `activityUid`）、`server_id`（存 `scopeKey`）、`config_id`、`state`、`create_time`、`params`（`JsonUtil` 多态 JSON）与既有唯一索引 `t_global_activity_server_id_idx(server_id, config_id)`。

---

## 2. `ActivityBase` 瘦身、方法下沉与虚拟时钟统一（DC-03 ~ DC-05）

- **DC-03 [BR-01] `ActivityBase` 公共职责收口与 `PlayerActivityBase` 方法下沉**：
  - `game/src/main/java/cn/game/games/net/game/module/activity/ActivityBase.java`：
    1. 保留共享元信息与生命周期模板：`uid`、`id`、`state`、`startTime`、`endTime`、`destroyTime`、`serverId` 及其 getter/setter（新增 `public long getUid()` 与 `public void setUid(long uid)`，以及按虚拟服务器开服时间计算销毁时间的公共辅助方法 `public static long calcServerOpenDayDestroyTime(ActivityConfig config, String serverId)`），保留 `init(int, Object, boolean)`、`init(int)`、`startUp()`、`end()`、`destroy()`、`afterStart()`、`afterEnd()`、`afterDestroy()`、`newDay()`、`toSaveString()`、`calcTime(...)`、`calcEndTime(...)`、`calcDestroyTime(...)`、`@Deprecated checkRefreshActivity()`、`buildActivityInfo()`、`getParticipants()`、`canJoin(long)`、`registerEvent()`、`unregisterEvent()`、`getEventTypes()`。
    2. 从 `ActivityBase` 移除所有面向玩家与客户端表现的抽象/具体方法并**下沉至 `PlayerActivityBase`**：
       - `public boolean hasRed()`（在 `PlayerActivityBase` 中提供默认返回 `false`）
       - `public abstract Message buildActivityShowInfo()`
       - `public Message buildActivityShowInfo(int id)`（默认委托 `buildActivityShowInfo()`）
       - `public abstract void syncActivityInfo()`（`PlayerActivityBase` 已实现推送 `ActivityStatePush_11100006`）
       - `public abstract List<RewardInfo> receive(int id)`
       - `@Deprecated public Future<List<RewardInfo>> asyncReceive(int id)`
       - `@Deprecated public int canReceive(List<Integer> ids)`
       - `@Deprecated public int canReceive(List<Integer> ids, List<Integer> rewardIdList, Player player)` -> **取消 `Player` 参数并彻底移除 `ActivityBase` 对 `Player` 与 `QuestModule` 的 `import` 依赖**，在 `PlayerActivityBase` 中落为 `@Deprecated public int canReceive(List<Integer> ids, List<Integer> rewardIdList)`（直接使用 `this.player`）。
    3. 移除 `ActivityBase.java` 中残留的 `Player`、`QuestModule`、`Message`、`RewardInfo`、`Future` 无用导入。
  - 既有子类与调用方精确同步清单：
    1. 玩家子类 `canReceive` 调用迁移（4 处）：`ActivityQingShen#receive`、`ActivityMeiRiBaoLi#receive`、`ActivityLeiChong#receive`、`ActivityJQB#receive` 均由 `canReceive(ids, rewardIdList, player)` 改为 `canReceive(ids, rewardIdList)`。
    2. 服务端子类废除空桩清理（2 处）：删除 `ServerOpenRankActivity`（`buildActivityShowInfo`/`syncActivityInfo`/`receive`）与 `DaShengLeiTaiActivity`（`buildActivityShowInfo`/`syncActivityInfo`/`receive`）中因基类瘦身失效的 `@Override` 空方法（`GuildWarActivity` 整类注释且 `ChapterDungeonActivity` 未继承 `ActivityBase`，均不改动）。
    3. `ActivityModule#get(int id)` **保持原泛型上界 `<T extends ActivityBase> T get(int id)` 不收窄**（保障现有测试 `PaymentFailureResponseTest` 与 `PaymentDeliveryLifecycleTest` 中的 `@Override public <T extends ActivityBase> T get(int id)` 源码级兼容）。
    4. `AbstractActivityManager` 中调用 `syncActivityInfo()`（3 处）与 `@Deprecated receive(int, int)`（1 处）改为 `if (activityBase instanceof PlayerActivityBase playerActivity)` 安全分支调用。
    5. `ActivityHandler` 中所有对基类返回值调用下沉方法的入口（包含 `redPoint`、`westLuckyInfo`、`rewardActivityTask` 及各 info/receive 接口）：先判定 `ActivityBase raw = activityModule.get(id); if (!(raw instanceof PlayerActivityBase activityBase))` 返回 `ErrorMsgEnum.activity_not_found`（或 `request_parameter_error`），再调用 `hasRed()`、`buildActivityShowInfo(...)`、`canReceive(...)`、`asyncReceive(...)`、`receive(...)`。

- **DC-04 [BR-01] 虚拟时钟 `DateUtil` 全量收口**：
  - 将活动体系及关联每日累计充值条件类中的原生时钟调用全部替换为 `DateUtil` 可偏移时钟 API（确保 `VirtualClockService` 推进时间后，全服 `ServerOpenRank` 开服天数计算、任务判定与跨服到期/跨天完全一致）：
    1. `ServerHelper#getServerOpenDay(String)`：`LocalDate.now()` -> `DateUtil.nowDate()`。
    2. `AbstractActivityManager`：所有 `System.currentTimeMillis()` -> `DateUtil.currentTimeMillis()`，`LocalDate.now()` -> `DateUtil.nowDate()`。
    3. `ActivityBase`：计算结束/销毁/启动时间全部从 `System.currentTimeMillis()` 替换为 `DateUtil.currentTimeMillis()`。
    4. `ActivityStateManager`：全部 `new Date()` -> `DateUtil.nowDateObj()`，全部 `System.currentTimeMillis()` -> `DateUtil.currentTimeMillis()`，时间窗偏移 `new Date(now.getTime() - windowMs)` 基于 `DateUtil.nowDateObj()` 构造。
    5. `AccumulatedRechargeTotalDay`（`checkEventParam` 与 `updateRequireCount` 中计算 `meiRiBaoLi.getFinishRechargeTimer()`）：`System.currentTimeMillis()` -> `DateUtil.currentTimeMillis()`。
    6. `GlobalActivityManager`、`MultiPlayerActivityBase`、`ActivityMeiRiBaoLi`、`GameActivityService`、`CrossActivityService`：统一使用 `DateUtil.currentTimeMillis()` 与 `DateUtil.nowDate()`。

- **DC-05 [BR-02] 无关纯玩家活动与跨天事件静默兼容策略**：
  - `FirstChargeActivity`、`SevenDayCarnivalActivity`、`SevenDaysSignin`、`DoubleFirstCharge`、`ActivityWestLucky`、`DayGiftActivity`、`FundPassSignActivity` 均保持原有业务逻辑、存档字段与协议响应不变，经由 `PlayerActivityBase` 继承全部下沉能力。
  - `ActivityModule#handleEvent(NewDay)` 对既有纯玩家活动的跨天刷新、重置与事件处理逻辑保持 `IDENTICAL_TO_LEGACY`。

---

## 3. 一表双类（双注册表、`ServerOpenRank` 并轨与 EX-05 容错）（DC-06 ~ DC-09）

- **DC-06 [BR-02] `ClassManager` 玩家侧/服务端侧双注册表自动分桶**：
  - `game/src/main/java/cn/game/games/core/clazz/ClassManager.java`：
    1. 将原单一 `activityClass` 拆分为双注册表：
       - `private Map<ActivityTypeEnum, Class<? extends PlayerActivityBase>> playerActivityClass = new HashMap<>();`
       - `private Map<ActivityTypeEnum, Class<? extends ActivityBase>> serverActivityClass = new HashMap<>();`
    2. 在 `init()` 扫描 `@ActivityType` 注解的非抽象 `ActivityBase` 子类时自动分桶：
       - 若 `PlayerActivityBase.class.isAssignableFrom(clazz)`：注册至 `playerActivityClass`，若同一 `ActivityTypeEnum` 已存在玩家侧实现则抛出 `IllegalStateException`；
       - 否则（继承 `GameActivityBase`、`MultiPlayerActivityBase` 或 `CrossActivityBase`）：注册至 `serverActivityClass`，若同一 `ActivityTypeEnum` 已存在服务端侧实现则抛出 `IllegalStateException`；
       - 同一个 `ActivityTypeEnum`（如 `ServerOpenRank(11)`）允许同时在 `playerActivityClass` 与 `serverActivityClass` 各注册 1 个实现类，互不覆盖。
    3. 对外提供显式查询 API：`getPlayerActivityClass(ActivityTypeEnum)`、`getServerActivityClass(ActivityTypeEnum)`、`hasPlayerActivityClass(ActivityTypeEnum)`、`hasServerActivityClass(ActivityTypeEnum)`；原 `getActivityClass(ActivityTypeEnum)` 标记 `@Deprecated`（供诊断保留，核心调度禁止继续使用）。

- **DC-07 [BR-02] `ActivityFactory` 显式双端构造与 `canOpen` 精确判定**：
  - `game/src/main/java/cn/game/games/net/game/module/activity/ActivityFactory.java`：
    1. 新增 `public static PlayerActivityBase createPlayerActivityBase(int id, Object owner, boolean isNew)`（查 `playerActivityClass`）与 `public static ActivityBase createServerActivityBase(int id, Object owner, boolean isNew)`（查 `serverActivityClass`）。
    2. `PlayerActivityManager#createActivity(ActivityConfig)` 改用 `ActivityFactory.createPlayerActivityBase(...)`；`GlobalActivityManager#createActivity(ActivityConfig)`（基类及 `GameGlobalActivityManager` / `CrossGlobalActivityManager`）改用 `ActivityFactory.createServerActivityBase(...)`；原 `createActivityClassInstance` 保留 `@Deprecated` 仅作过渡兼容。
  - `canOpen` 判定分流规则：
    1. `PlayerActivityManager#canOpen(ActivityConfig config, boolean checkServerOpenTime)`：
       - 通过既有 `ActivityTypeEnum.getNullable(config.type)` 安全解析类型，若为 `null` 或 `!ClassManager.getInstance().hasPlayerActivityClass(typeEnum)`，记录警告日志并返回 `false`；
       - **不再使用 `config.isMultiplayer` 或 `config.isServerOnly` 硬阻挡已注册玩家侧实现的活动**（保证配表 `ID=41` `type=11, isServerOnly=true, isMultiplayer=true` 可正常开启 `ServerOpenRankPlayerActivity`）；
       - 校验 `openType` 时间窗口与未销毁条件（对 `OPENTYPE_SERVER_OPEN_DAY` 检查 `DateUtil.currentTimeMillis() < ActivityBase.calcServerOpenDayDestroyTime(config, serverId)`）。
    2. `GlobalActivityManager#canOpen(ActivityConfig config, ...)` 细分：
       - 首先要求 `typeEnum != null && ClassManager.getInstance().hasServerActivityClass(typeEnum) && config.isMultiplayer`；
       - `GameGlobalActivityManager#canOpen` 额外要求 `!config.isCross`；
       - `CrossGlobalActivityManager#canOpen` 额外要求 `config.isCross`；
       - 对 `OPENTYPE_SERVER_OPEN_DAY` 同样校验 `DateUtil.currentTimeMillis() < ActivityBase.calcServerOpenDayDestroyTime(config, serverId)`（若已过整期销毁时间且非周期重复活动，拒绝 `NewDay` 误重建）。

- **DC-08 [BR-02, EX-05] `ServerOpenRank` 2B 并轨与 `ActivityHandler#list` 去重/过滤**：
  - **2B 并轨注解调整**：`ServerOpenRankPlayerActivity` 改为 `@ActivityType(type = ActivityTypeEnum.ServerOpenRank)`（`type = 11`），彻底解除与 `ServerOpenRankPlayer(12)` 的绑定；`ServerOpenRankActivity` 保持 `@ActivityType(type = ActivityTypeEnum.ServerOpenRank)`，分桶至 `serverActivityClass` 与 `playerActivityClass` 共用 `Activity.xml` 中 `ID=41`。
  - **`ActivityHandler#list` 三源合并与严格去重/过滤**：
    1. `ActivityHandler#list` 严格合并既有 3 个确定来源，**严禁在 `list()` 中同步发起集群级 CrossServer RPC 拉取**（防止登录/拉列表高延迟；固定日期跨服活动自动经 `ActivityStateManager.getShowState()` 露出，已绑定的跨服双端活动经玩家 `ActivityModule.getShowState()` 露出）：
       - 来源 1：`ActivityStateManager.getInstance().getShowState()`；
       - 来源 2：`player.getActivityModule().getShowState()`（玩家侧实例，优先保留）；
       - 来源 3：`serverActivityManager == null ? null : serverActivityManager.getShowState()`（`GameActivityService.getInstance().getServerActivityManager(player.getServerId())`）。
    2. 按 `activityId`（即 `configId`）去重合并：先保留 `player.getActivityModule().getShowState()`，来源 1 与来源 3 仅当 `!merged.containsKey(info.getId())` 时补入，确保 `ID=41` 同时存在于 `GameActivityService` 与 `ActivityModule` 时客户端只收到 **1 条** `ActivityInfo`。
    3. `isServerOnly` 严格空安全过滤规则（替换原直接解引用 `activityConfig.isServerOnly`）：
       ```java
       ActivityConfig activityConfig = ActivityManager.instance().getNullable(entry.getKey());
       ActivityTypeEnum typeEnum = activityConfig == null ? null : ActivityTypeEnum.getNullable(activityConfig.type);
       if (activityConfig == null || (activityConfig.isServerOnly
               && (typeEnum == null || !ClassManager.getInstance().hasPlayerActivityClass(typeEnum)))) {
           iterator.remove();
       }
       ```
       即：仅当 `activityConfig == null`，或者 `isServerOnly == true` **且未注册玩家侧实现类**时移除；对于双端并轨的 `ServerOpenRank(41)`，因 `hasPlayerActivityClass(ServerOpenRank) == true`，去重后保留 1 条下发客户端。

- **DC-09 [EX-05] 旧配表 `type=12` 及未知 `type` 安全跳过与存量存档隔离**：
  - 直接复用 `protocol` 既有方法 `ActivityTypeEnum.getNullable(int)`（返回 `null` 而不抛异常），在 `ActivityFactory` 及各管理器开启判定中增加空安全判断。
  - 当外部配表仍保留 `type=12`（如旧 `ID=42` `ServerOpenRankPlayer`）或配置了未注册的 `type` 时：
    1. `ClassManager` 中 `ServerOpenRankPlayer(12)` 的 `playerActivityClass` 与 `serverActivityClass` 均为空；
    2. `PlayerActivityManager#canOpen`、`GlobalActivityManager#canOpen` 与 `ActivityStateManager` 检测到 `typeEnum == null` 或无对应端侧实现类时，按 `(managerType, configId, type)` 去重打印一条 `log.warn("活动类型未注册当前端侧实现，已安全跳过 configId={}, type={}", ...)` 后直接返回 `false`，绝不抛出异常，不阻断 `ID=41` 及其他活动开启；
    3. **存量存档隔离**：在 `ActivityModule#initFromDbAfter` 遍历反序列化出的历史 `ActivityBase` 实例时，若检测到 `ActivityConfig == null`，或 `ActivityTypeEnum.getNullable(config.type)` 未在 `ClassManager.getPlayerActivityClass(...)` 注册（例如老存档里的旧 `ID=42` `ServerOpenRankPlayerActivity`），**直接通过 `iterator.remove()` 从运行时 `playerActivityManager` 集合剔除并记录 `log.warn`**（跳过 `init` 与事件注册），防止老玩家请求 `ActivityHandler#serverOpenRankReward` 等协议意外命中旧 `ID=42` 领奖或阻塞登录；
    4. 若旧客户端仍发送 `ID=42` 相关请求，`ActivityHandler` 因运行时已无该实例，返回 `ErrorMsgEnum.activity_not_found`。

---

## 4. `GameGlobalActivityManager` 无状态收口与生命周期补齐（DC-10 ~ DC-11）

- **DC-10 [BR-03, EX-03] `GameGlobalActivityManager` 彻底去 DB 化与 `GlobalActivityManager#delete` 主键 BUG 修复**：
  - `GlobalActivityManager#delete(ActivityBase activity)`（修复 `EX-03`）：将第 70 行 `delete.setId(activity.getId());` 修复为 **`delete.setId(activity.getUid());`**（先校验 `activity != null && activity.getUid() > 0`），彻底根除把 `configId` 当作主键 `uid` 删库的缺陷。
  - `GlobalActivityManager#afterActivityOpen(ActivityBase activity)`：使用 `activity.getUid()` 设置主键、使用 `DateUtil.currentTimeMillis()` 设置 `createTime`。
  - `GameGlobalActivityManager` 无状态重写（实施 `BR-03`）：
    1. 覆写 `afterActivityOpen(ActivityBase)`：仅更新内存状态与挂载定时任务，**禁止调用 `DAO.insert` 写 `t_game_activity`**；
    2. 覆写 `delete(ActivityBase)`：仅清理内存映射与取消关联定时任务，**禁止调用 `DAO.delete` 删 `t_game_activity`**；
    3. 覆写 `canOpen`：仅允许 `!config.isCross && config.isMultiplayer && hasServerActivityClass`。

- **DC-11 [BR-03] `GameActivityService` 无状态重启恢复、定时器补挂与跨天完备性**：
  - `GameActivityService#loadAll()`：删除对 `t_game_activity` 的 `DAO.executeSync(GameActivityMapper.class, selectAll)` 查询（`t_game_activity` 从此专属 Cross 跨服有状态活动）；改为遍历当前生效配置与虚拟服集合（通过 **`ServerHelper.getServerOpenMap()`** 获取；`ServerHelper#getServerOpenMap` 已对 `ServerContext.getInstance().getValidGameService() == null` 做空安全降级返回空 `Map`，同时支持在 `GameActivityService` 注入测试用虚拟服列表 Provider），直接基于配置时间与 `DateUtil.currentTimeMillis()` 在内存中恢复 `sharedActivityManager`（`OPENTYPE_DATE`）与 `serverActivitysMap`（`OPENTYPE_SERVER_OPEN_DAY`）的活动实例。
  - 生命周期定时任务挂载：在 `GameActivityService#init()`、`VirtualServerOpen`、`ActivityOpenTime` 执行完毕后，统一调用 `manager.endTimeTask()` 与 `manager.destroyTimeTask()`（在 `AbstractActivityManager` 中按 `configId` 记录 `ScheduledFuture<?>` 并在重复调度时先 `cancel(false)` 旧句柄）。
  - 跨天事件接入：`GameActivityService#getEventTypes()` 增加监听 `ServerEventTypeEnum.NewDay`，收到事件后遍历 `sharedActivityManager` 与所有 `serverActivitysMap.values()` 执行：检查今日新满足开启条件的活动 -> `checkExpired()` 推进到期关闭/销毁 -> `newDay()` 推进活动日结 -> 重新挂载 `endTimeTask()` / `destroyTimeTask()`，保证 `ServerOpenRankActivity` 按开服天数日清与销毁 100% 闭环。

---

## 5. CrossServer 分布式有状态跨服活动底座（DC-12 ~ DC-18）

- **DC-12 [BR-04, BR-05] `CrossActivityBase` 领域模型、`CrossGlobalActivityManager` 主键容器与 `ActivityScopeResolver`**：
  - `CrossActivityBase`（位于 `cn.game.games.net.cross.activity.CrossActivityBase`，继承 `ActivityBase` 实现 `ServerEventHandler`）：
    1. 持久化字段：`protected String scopeKey;`（保存时写入 `GameActivity.serverId` 映射 `t_game_activity.server_id`）。
    2. 瞬态运行时字段（同时标注 `transient` 与 `@JsonIgnore`）：`private transient volatile boolean dirty;`、`private transient volatile long lastSaveTime;`。
    3. 脏标记闭环：`markDirty()`、`clearDirty()`、`isDirty()`；覆写 `afterStart()`、`afterEnd()`、`afterDestroy()`、`newDay()`，自动调用钩子 `onStart()`、`onEnd()`、`onDestroy()`、`onNewDay()` 并执行 `markDirty()`（业务方法改动内部状态必须调用 `markDirty()`）。
    4. **严禁 `CrossActivityBase` 直接向 `ServerEventBus` 注册并由总线线程直接写自身内存**：跨天、定时到期等外部触发全部由 `CrossActivityService` 统一转投对应 `activityUid` 虚拟线程邮箱串行驱动 `onNewDay()` / `handleEvent()`。
    5. `JsonUtil` 多态反序列化兼容：`CrossActivityBase` 及子类保持 `non-final` 且含无参构造函数；提供 `afterLoadFromDb()` 钩子供子类重建瞬态索引。
  - **`CrossGlobalActivityManager` 与 `CrossActivityService` 多区服多实例主容器约束（关键防串号）**：
    - `AbstractActivityManager#activities` 为 `Map<Integer, ActivityBase>`（以 `configId` 为键），在 `OPENTYPE_SERVER_OPEN_DAY` 模式下**同一个 Cross 节点可以托管多个不同 `scopeKey`（不同 `serverId`）的相同 `configId` 跨服活动**；
    - 因此 `CrossGlobalActivityManager` 与 `CrossActivityService` **禁止**以 `AbstractActivityManager#activities`（`configId`）作为主运行容器或定时器键，必须改为：
      1. 主运行容器：`ConcurrentHashMap<Long, CrossActivityBase> activitiesByUid`（以 **`activityUid`** 为唯一主键）；
      2. 辅助查找索引：`ConcurrentHashMap<String, Long> scopeIndex`（键 `configId + "_" + scopeKey -> activityUid`，供本节点按 `(configId, scopeKey)` 快速查重/定位）；
      3. 定时器句柄映射：`ConcurrentHashMap<Long, ScheduledFuture<?>> endTasksByUid` 与 `destroyTasksByUid`（**以 `activityUid` 为键管理定时句柄**）；覆写 `AbstractActivityManager#runDelayEndTask` / `runDelayDestroyTask` 并新增基于 `uid` 的 `scheduleEndTask(CrossActivityBase, long)` / `scheduleDestroyTask(CrossActivityBase, long)`，取消旧定时器仅按 `uid` 取消，所有到期回调一律经 `runInActivityMailbox(uid, ...)` 执行，绝不覆盖或误取消同 `configId` 下其他区服实例。
  - `ActivityScopeResolver` 接口与 `DefaultActivityScopeResolver`（位于 `cn.game.games.net.common.module.activity`）：
    1. 签名：`String resolveScopeKey(ActivityConfig config, String serverId)`（全服共享常量 `GLOBAL_SCOPE_KEY = "all"`）。
    2. 策略：`openType == OPENTYPE_DATE` -> `"all"`；`openType == OPENTYPE_SERVER_OPEN_DAY` -> 校验 `serverId` 非空后返回 `serverId`；玩家侧 `GameServer` 与跨服侧 `CrossServer` 强制共用同一解析器。

- **DC-13 [BR-05, EX-03] Redis 发现层 `CrossActivityDirectory`、Lua CAS、`StringCodec` 对齐与路由接入**：
  - **`CacheType` 新增枚举**（`core/src/main/java/cn/game/core/cache/CacheType.java`，`CacheType#key` 实现为 `name() + "_" + args`）：
    - `CROSS_ACTIVITY_SERVER_ID`（键格式 `CROSS_ACTIVITY_SERVER_ID_<uid>`，用于 `IdCache` `uid -> crossServerId`）
    - `CROSS_ACTIVITY_ACTIVE_UID`（键格式 `CROSS_ACTIVITY_ACTIVE_UID_<configId>_<scopeKey>`，用于发现目录 `(configId, scopeKey) -> activeUid`）
    - `CROSS_ACTIVITY_CREATE_LOCK`（键格式 `CROSS_ACTIVITY_CREATE_LOCK_<configId>_<scopeKey>`，用于创建防重分布式锁）
  - **`delete_if_match.lua` 与 `LuaScriptUtil` 空防护延迟加载及编解码对齐**：
    - `game/src/main/resources/lua/delete_if_match.lua`：
      ```lua
      if redis.call('GET', KEYS[1]) == ARGV[1] then
          return redis.call('DEL', KEYS[1])
      else
          return 0
      end
      ```
    - `LuaScriptUtil.LuaScript` 新增 `DELETE_IF_MATCH("delete_if_match.lua")`，新增 `public static boolean deleteIfMatch(String key, String expectedValue)`；
    - **空防护与延迟加载**：修改 `LuaScriptUtil#loadScript(LuaScript)`，当 `RedisUtil.getRedis() == null` 时记录 debug/warn 并**返回 `null`**（防止无 Redis 的单测触发静态初始化崩溃）；并在 `executeLuaScript`、`executeLuaScriptAsync`、`executeLuaScriptBatchAsync` 中检测到 `script.useSha1 && script.getSha1() == null` 时，自动执行一次 `rScript.scriptLoad(script.getContent())` 回填 `sha1`（或退化至 `eval`）；
    - **`StringCodec.INSTANCE` 强制对齐**：`RedisCrossActivityDirectory` 使用 `RedisUtil.getRedis().getBucket(key, StringCodec.INSTANCE)` 读写纯文本 `String.valueOf(uid)`，且 `LuaScriptUtil#deleteIfMatch` **显式传入 `StringCodec.INSTANCE`**，杜绝 Redisson 默认 JSON Codec 给值加双引号导致 Lua `GET == ARGV[1]` 恒为 false 的严重缺陷。
  - **`CrossActivityDirectory` 接口**：
    - `Optional<Long> getActiveUid(int configId, String scopeKey)`、`void putActive(int configId, String scopeKey, long activityUid)`、`boolean removeIfMatch(int configId, String scopeKey, long expectedUid)`。
  - **分布式对象接入与 Game 侧安全响应**：
    - `DistributedObjectType` 新增 `CROSS_ACTIVITY(ServerType.Cross)`；
    - `GameIdManagerInitializer#initialize` 注册 `DistributedObjectType.CROSS_ACTIVITY` 与 `CacheType.CROSS_ACTIVITY_SERVER_ID`（配置同 `GUILD`：`CacheConfig(1024, Config.DEFAULT_REDIS_DISTRIBUTED_OBJECT_EXPIRE_SECONDS, CacheType.CROSS_ACTIVITY_SERVER_ID)`）；
    - `DistributedIDManager#isObjectInCurrentServer(long)` 与 `getAllIds()` 新增 `case CROSS_ACTIVITY`，分别调用 `CrossActivityService.getInstance().containsActivity(id)` 与 `getAllActivityIds()`；
    - **Game 侧零副作用安全保证**：因 `GameServer` 启动时亦执行 `GameIdManagerInitializer` 但不调用 `CrossActivityService.getInstance().init()`，因此 `containsActivity(id)` 与 `getAllActivityIds()` 必须是纯只读检查（若 `!initialized` 或无 Cross 实例，直接安全返回 `false` 与 `Collections.emptyList()`，绝不懒启动任何 Cross 定时器或事件监听，也绝不抛出 NPE）。

- **DC-14 [BR-04, EX-01, EX-03] `ServerContext` 选主监听、Leader 防重创建与唯一索引旧行清理**：
  - **`core/src/main/java/cn/game/core/base/ServerContext.java` 选主监听接入（兼容现有基础设施 A8 规范）**：
    1. 在 `ServerContext` 新增线程安全监听器集合 `private final List<LeaderStateListener> leaderStateListeners = new CopyOnWriteArrayList<>();` 及公开方法 `addLeaderStateListener(LeaderStateListener)` / `removeLeaderStateListener(LeaderStateListener)`（零破坏既有调用方）；
    2. 在 `ServerContext#initLeader()` 中既有 `LeaderLatchListener#isLeader()` 与 `notLeader()` 回调里，更新 `this.isLeader` 后遍历 `leaderStateListeners` 调用既有接口真实方法 **`listener.onLeaderChanged(true / false)`**（单监听器异常仅 `log.error` 隔离，不中断其他监听器）。
    3. `CrossServer#initLeaderTask()` 执行顺序：**先**向 `ServerContext` 注册 `LeaderStateListener`（当 `isLeader == true` 时调用 `CrossActivityService.getInstance().onLeaderScheduleCheck()`），再执行选主初始化；**随后立即检查 `if (ServerContext.getInstance().isLeader()) { CrossActivityService.getInstance().onLeaderScheduleCheck(); }`**，彻底消除选主先于监听完成导致的启动漏检。
  - **防重六步执行协议与分布式锁参数契约（锁释放前必完成 DB/路由/目录落盘）**：
    1. 前置资格判定：`config.isCross && config.isMultiplayer && hasServerActivityClass && canOpen(config, serverId)`；解析 `scopeKey = scopeResolver.resolveScopeKey(config, serverId)`；
    2. 快速预检：`directory.getActiveUid(configId, scopeKey)` 若存在活跃 `uid` 则跳过；
    3. 加分布式锁：通过 `CrossActivityLock` 获取 `CacheType.CROSS_ACTIVITY_CREATE_LOCK.key(configId, scopeKey)` 互斥锁；生产实现绑定 `LockUtil.tryLockSync(CREATE_LOCK_WAIT_SECONDS, CREATE_LOCK_LEASE_SECONDS, TimeUnit.SECONDS, lockKey)`，其中显式契约 **`CREATE_LOCK_WAIT_SECONDS = 3L`（3s）、`CREATE_LOCK_LEASE_SECONDS = 15L`（15s）**，超时未获锁记录 warn 并跳过等待下轮；
    4. **锁内双检与 `t_game_activity` 唯一索引残留旧行强清理（防止主键裂脑）**：
       - 复查 `directory.getActiveUid(configId, scopeKey)`；
       - 查询 `store.findListByScopeAndConfig(scopeKey, configId)`（查 `t_game_activity` 唯一索引 `(server_id, config_id)`）：
         - 若存在 `oldEntity` 且仍在有效活跃期（`state != NONE && state != DESTROY` 且未过 `destroyTime`）：**禁止新建 `newUid`**，触发加载/自愈并回填 `directory.putActive(configId, scopeKey, oldEntity.getId())` 后直接返回；
         - 若存在 `oldEntity` 但已过销毁时间、或为 `state == NONE` / `DESTROY` 的残留僵尸行：由于 `t_global_activity_server_id_idx(server_id, config_id)` 为唯一索引且 `insertOrUpdate` 冲突时不更新主键 `id`，**必须先以残余记录真实主键 `oldEntity.getId()` 依次执行**：(1) `directory.removeIfMatch(configId, scopeKey, oldEntity.getId())`；(2) `router.clearServerId(oldEntity.getId())` 与 `router.invalidateLocalCache(oldEntity.getId())`；(3) 本地若残留内存对象则移除；(4) `store.deleteById(oldEntity.getId())`（调用 `GameActivityMapper#deleteByPrimaryKey(oldEntity.getId())` 删除残余旧行）。清理成功后方才进入第 5 步；
    5. 负载均衡分派：生成新 `long newUid = idGenerator.nextId()`，通过 `CrossActivityRpcGateway#getBalanceProxy()`（生产默认 `ServerHelper#getCrossActivityBalanceProxy()`，采用 `CallType.LoadBalancer`）**同步调用**目标 Cross 节点的 `createOrEnsureActivity(newUid, configId, scopeKey, serverId)`；
    6. 目标 Cross 节点在 `newUid` 邮箱内执行创建前再次兜底校验 `(scopeKey, configId)` 无残余活跃行（若遇极端残余死行同样先按旧主键 `deleteByPrimaryKey` 清理），创建 `CrossActivityBase` 实例 -> `startUp()` -> **同步调用 `store.insertOrUpdate(entity)` 写库** -> `router.setServerId(newUid, currentNodeId)` -> `directory.putActive(configId, scopeKey, newUid)` -> 按 `newUid` 挂载 `scheduleEndTask`/`scheduleDestroyTask` -> 返回成功结果；**Leader 收到结果后再释放分布式锁**。

- **DC-15 [BR-04, BR-05, EX-02, EX-04] 跨服 RPC、Spring 单例对齐、防漂移与邮箱串行统一入口**：
  - **接口与 Spring Bean 单例对齐**：
    - `cn.game.games.net.cross.activity.service.CrossActivityServiceInterface extends RemoteCrossServerInterface`
    - `cn.game.games.net.cross.activity.service.CrossActivityServiceImpl implements RemoteProxy, CrossActivityServiceInterface`：严格对齐 `GuildService` 模式（标注 `@Component`，持有 `private static final CrossActivityServiceInterface INSTANCE = new CrossActivityServiceImpl();`、`public static CrossActivityServiceInterface getInstance() { return INSTANCE; }`，并提供 `@Bean public static CrossActivityServiceInterface crossActivityService() { return getInstance(); }` 保证 Spring 按接口与实现类获取完全同一个委托实例；所有方法委派 `CrossActivityService.getInstance()`）。
  - **核心方法契约（纯 `Serializable` DTO）**：
    - `CrossActivityCreateResult createOrEnsureActivity(long suggestedUid, int configId, String scopeKey, String serverId)`
    - `CrossActivitySnapshot queryActivitySnapshot(long activityUid, long playerId)`
    - `CrossActivityActionResult executePlayerAction(long activityUid, long playerId, String actionType, String payloadJson)`
    - `CrossActivitySnapshot joinActivity(long activityUid, long playerId, String serverId, Map<String, Object> extraData)`
  - **EX-02 严禁 `ServerHelper` 静默降级 `LoadBalancer` 漂移与禁止接口调用 `ClassHelper`**：
    - 保留 `ServerHelper#getGuildProxy` 原行为不变；
    - 新增 **`ServerHelper#getCrossActivityProxy(long activityUid)`（严格 `CallType.PointToPoint`，禁止降级）**：
      1. 校验 `activityUid > 0`，读取 `String serverId = IdCache.getServerId(DistributedObjectType.CROSS_ACTIVITY, activityUid);`；
      2. **若 `StringUtils.isEmpty(serverId)`，直接抛出 `CrossActivityRouteMissingException(activityUid, ErrorMsgEnum.activity_not_found.ID)`，绝不回退 `CallType.LoadBalancer`**；
      3. 若为沙盒无 RPC 模式或与 `thisServerId` 同进程，**显式返回 `CrossActivityServiceImpl.getInstance()`**（**严禁**走 `ClassHelper.getSingletonInstance(CrossActivityServiceInterface.class)` 对接口实例化）；否则使用 `CallType.PointToPoint` 指定 `serverId` 与 `DistributedObjectType.CROSS_ACTIVITY` + `activityUid` 创建 RPC 代理；
    - 新增 **`ServerHelper#getCrossActivityBalanceProxy()`**：显式使用 `CallType.LoadBalancer`，在沙盒无 RPC 或当前节点自闭环时显式返回 `CrossActivityServiceImpl.getInstance()`，**仅允许**在 Leader 创建新实例分派 `createOrEnsureActivity` 时使用。
  - **Cross 侧全部写入入口统一进入 `activityUid` 邮箱且防重入死锁**：
    - 在 `CrossActivityService` 封装统一调度守卫 `runInActivityMailbox(long activityUid, Callable<T>)`：先检测 `Objects.equals(MailboxProcessor.currentEntityId(), activityUid)`，已在目标邮箱内（例如经 `VertxRPCService` 进入）直接执行防自死锁，否则提交至 `CrossActivityMailboxExecutor`（生产封装 `TaskExecutorService` 按 `activityUid` 排队）。
    - **全部写入口强制覆盖清单**：
      1. 所有经 `CrossActivityServiceImpl` 进入的本地/沙盒/远端业务调用；
      2. `CrossGlobalActivityManager` 按 `uid` 调度的 `scheduleEndTask` 与 `scheduleDestroyTask` 回调；
      3. `CrossActivityService#loadActivitiesFromDb` 对每条恢复/过期销毁记录的处理；
      4. `CrossActivityService` 收到 `ServerEventTypeEnum.NewDay` 或内部独立零点定时器（按 `DateUtil.nowDate()` CAS 幂等去重）后，按 `activityUid` 逐一投递 `checkExpired()` + `newDay()` 驱动 `CrossActivityBase#onNewDay()`；
      5. `periodicDirtySave()` 与 `saveAll(boolean)` 中每条活动的序列化快照生成与写库/标净状态更新。
    - 批量循环隔离：`periodicDirtySave()`、`saveAll(boolean)`、`onCrossNewDay()` 遍历所有托管 `activityUid` 时，每个 `uid` 均以独立 `try { ... } catch (Exception e) { log.error("跨服活动批处理异常 uid={}", uid, e); }` 隔离，单实例故障绝不拖垮整批。
  - **EX-04 单向防死锁红线**：严格限制为 `GameServer -> CrossServer`（及 `CrossLeader -> CrossWorker` 创建分派），严禁 `CrossServer -> GameServer` 反向同步 RPC，禁止在一个 `activityUid` 邮箱内同步等待另一个 `activityUid` 或 `playerId` 邮箱。

- **DC-16 [BR-04, BR-05] `GameActivityMapper` 扩展、`CrossActivityDataLoader` 与 `CrossServer` 启停修正**：
  - **`GameActivityMapper.java`（新增方法）**：
    ```java
    List<Long> getBatchIdCursor(@Param("lastId") Long lastId, @Param("limit") int limit);
    List<GameActivity> selectListByScopeAndConfig(@Param("serverId") String serverId, @Param("configId") int configId);
    ```
  - **`GameActivityMapper.xml`（完整包含 `params` BLOB 列）**：
    ```xml
    <select id="getBatchIdCursor" resultType="java.lang.Long">
      select id
      from t_game_activity
      where id &gt; #{lastId,jdbcType=BIGINT}
      order by id asc
      limit #{limit,jdbcType=INTEGER}
    </select>
    <select id="selectListByScopeAndConfig" resultMap="ResultMapWithBLOBs">
      select
      <include refid="Base_Column_List" />
      ,
      <include refid="Blob_Column_List" />
      from t_game_activity
      where server_id = #{serverId,jdbcType=VARCHAR}
        and config_id = #{configId,jdbcType=INTEGER}
    </select>
    ```
  - **`CrossActivityDataLoader`**：位于 `cn.game.games.net.cross.data.CrossActivityDataLoader`，标注 `@Component` 实现 `GenericDataLoader<GameActivity, Long>`；`processData(List<GameActivity>)` 委托 `CrossActivityService.getInstance().loadActivitiesFromDb(list)`（并在 `CrossServerImpl#loadDataDistributed(Class, long)` 对 `loader.load(id) == null` 增加判空保护防 `List.of(null)` NPE）。每条非空记录提交到各自 `runInActivityMailbox(uid, ...)`：若已超过销毁时间或配置失效/已达 `DESTROY`，执行收敛销毁、`removeIfMatch`、清理路由并按 `uid` 删库；否则回填元数据与运行容器（`activitiesByUid` & `scopeIndex`）、重建 `IdCache` 与 `CrossActivityDirectory` 自愈映射、并按 `uid` 重排定时任务。
  - **`CrossServer#start()` 修正顺序**：
    1. `ServerContext.getInstance().setEventBus(ServerEventBus.getInstance());`
    2. `ClassManager.getInstance().init();`
    3. `ManagerHelper.init();`
    4. `ActivityStateManager.getInstance().start();`
    5. `GuildManager.getInstance().init();` 与 `CrossActivityService.getInstance().init();`
    6. `initLeaderTask();`（先注册 `ServerContext#addLeaderStateListener`，并在 `initLeader()` 后立即探测 `ServerContext.getInstance().isLeader()`）
  - **`CrossServer#shutdown()` 修正顺序**：先同步阻塞完成 **`CrossActivityService.getInstance().saveAll(true)`** 与 `GuildManager.getInstance().saveAllGuildData(true)`，最后再调用 `IdCache.clearAllCurrentServerId()`。

- **DC-17 [BR-05, EX-02] `PlayerActivityBase` 跨服绑定、防卫绑定、故障转移缓存失效与换期**：
  - 在 `PlayerActivityBase` 增加持久化字段 `protected long crossActivityUid;`。
  - 仅当 `config.isCross == true` 时启用 `ensureCrossActivityBinding()`，且**强制覆盖 3 类触发入口**：
    1. 玩家登录反序列化恢复后（`ActivityModule#initFromDbAfter` 初始化跨服活动实例）；
    2. 玩家侧查询/构建展示信息前（`buildActivityShowInfo` 等只读入口）；
    3. **不先查询直接发写/领奖/参与协议时（`bypassPriorQuery` 防卫性绑定）**：写操作入口执行跨服 RPC 前必须先行调用 `ensureCrossActivityBinding()` 完成首次发现绑定或跨期校验。
  - 绑定、换期与失效自愈四步流转：
    1. 使用共享 `ActivityScopeResolver.resolveScopeKey(config, player.getServerId())` 解析 `scopeKey`，查询 `directory.getActiveUid(configId, scopeKey)`；
    2. 目录存在 `activeUid` 且 `crossActivityUid == 0L`：首次发现绑定，`crossActivityUid = activeUid` 并触发 `onCrossActivityBound(activeUid)`；
    3. 目录存在 `activeUid` 且 `crossActivityUid != activeUid`：触发 `onCrossPeriodChanged(crossActivityUid, activeUid)` 清理/归档旧期个人状态后更新 `crossActivityUid = activeUid`；
    4. **RPC 失败与同 `uid` 故障转移失效本地 L1 缓存保护**：若按 `oldUid` 调用 `CrossActivityRpcGateway` 遭遇 `CrossActivityRouteMissingException` 或远端返回“活动不存在/已销毁”，立即复查 `directory.getActiveUid(configId, scopeKey)`：
       - 若目录已返回**新期 `newUid != oldUid`**：执行 `onCrossPeriodChanged(oldUid, newUid)` 切向新期；
       - 若目录**仍返回同一个 `oldUid`**（典型于托管 `oldUid` 的 Cross 节点宕机、`CrossActivityDataLoader` 已将该 `oldUid` 迁至另一台 Cross 节点，导致本 Game 节点 `IdCache` 本地缓存仍残留旧路由）：**必须先调用 `router.invalidateLocalCache(oldUid)`（即 `IdCache.getManager(DistributedObjectType.CROSS_ACTIVITY).invalidateServerId(oldUid)`）强制失效本地路由缓存并重查新路由**；若重查命中新节点则重新发起查询/请求刷新；
       - 仅当目录为空或新路由节点仍确认 `oldUid` 已永久销毁不存在时，才调用 `onCrossActivityExpired(oldUid)` 失效旧绑定并返回 `ErrorMsgEnum.activity_not_found`，**全程严禁降级 `CallType.LoadBalancer`**。

---

## 6. 持久化、Redis Key 与 Mapper 契约规范（DC-18）

- **DC-18 [BR-03, BR-04, BR-05, EX-03] Redis Key（全大写对齐 `CacheType#key`）、Lua Codec 与 `t_game_activity` 规范**：

| 载体 | 精确 Key / 表字段命名 | 值格式与 Codec / SQL 约束 | 写入与清理时机 |
|---|---|---|---|
| Redis (`CacheType.CROSS_ACTIVITY_SERVER_ID`) | `CROSS_ACTIVITY_SERVER_ID_<uid>`（`CacheType#key` 输出） | `crossServerId` 字符串，路由 `uid -> CrossNode` | 创建/恢复后写入；销毁或下线保存后清理；`DistributedIDManager` 心跳续约 |
| Redis (`CacheType.CROSS_ACTIVITY_ACTIVE_UID`) | `CROSS_ACTIVITY_ACTIVE_UID_<configId>_<scopeKey>` | `String.valueOf(activityUid)`，强制 **`StringCodec.INSTANCE`** | Leader 确认创建/恢复后写入；销毁或死行清理时用 `delete_if_match.lua`（`StringCodec.INSTANCE`）CAS 摘除 |
| Redis (`CacheType.CROSS_ACTIVITY_CREATE_LOCK`) | `CROSS_ACTIVITY_CREATE_LOCK_<configId>_<scopeKey>` | 分布式互斥锁，等待 `3s` / 租期 `15s` | Leader 创建前加锁，待目标节点完成写库 + 路由 + 目录后释放 |
| MySQL (`t_game_activity`) | `id`=uid, `server_id`=scopeKey, `config_id`, `state`, `create_time`, `params` | 唯一索引 `t_global_activity_server_id_idx(server_id, config_id)`；`selectListByScopeAndConfig` 用 `ResultMapWithBLOBs` 含 `Blob_Column_List` | 仅 Cross 读写；Game 零读写；创建新期前若存在过期/NONE 残余旧行须先按 `oldEntity.getId()` 删库 |

---

## 7. 设计决策记录（Design Decision Record, DR-01 ~ DR-05）

- **DR-01 [BR-05, 决策 1A] 作用域解析与目录发现选型**：采用共享 `ActivityScopeResolver`（`OPENTYPE_DATE -> "all"`、`OPENTYPE_SERVER_OPEN_DAY -> serverId`）复用 `t_game_activity.server_id` 存 `scopeKey`，配合 `CrossActivityDirectory` + `IdCache` 两段式寻址；否决“ALTER TABLE 改表”与“全集群广播检索”，兼顾零 DDL 变更与 `O(1)` 定点路由。
- **DR-02 [BR-02, 决策 2B] `ServerOpenRank` 一表双类并轨**：`ServerOpenRankPlayerActivity` 改绑 `ActivityTypeEnum.ServerOpenRank(11)`，与 `ServerOpenRankActivity` 分桶共存；保留 `ServerOpenRankPlayer(12)` 枚举值不改 `protocol`，运行期通过 `ActivityModule#initFromDbAfter` 隔离旧 `ID=42` 存档并警告跳过旧配置，避免策划双表维护。
- **DR-03 [BR-04, EX-01, EX-03] 唯一索引下新旧期互斥与锁释放时序**：因 `t_game_activity` 对 `(server_id, config_id)` 建有唯一索引且 `insertOrUpdate` 碰撞不修改 `id`，故规定：(1) 锁内及 `createOrEnsureActivity` 若遇已销毁/`NONE` 残余旧行必须先用 `oldEntity.getId()` 执行 CAS 目录摘除 + 路由失效 + `deleteByPrimaryKey` 删行，再插入 `newUid`；(2) Leader 同步等待目标节点写库 + 写目录 + 写路由完毕后再释放分布式锁，消除并发双创与主键裂脑。
- **DR-04 [EX-02, EX-04] 严格防漂移点对点路由与邮箱统一守卫**：`ServerHelper#getCrossActivityProxy(uid)` 缺失 `IdCache` 路由时直接抛出 `CrossActivityRouteMissingException`，玩家侧若遇同 `uid` 迁移则主动失效本地 `IdCache` 缓存重查，绝不降级 `LoadBalancer`；同时 `CrossActivityService#runInActivityMailbox` 统一覆盖 RPC、定时器、`NewDay` 与 `loadActivitiesFromDb` 全部写入入口，并检测 `MailboxProcessor.currentEntityId()` 防重入死锁。
- **DR-05 [决策 3A] SPI 可注入适配层支撑无外部依赖测试**：通过 `CrossActivityStore`、`CrossActivityDirectory`、`CrossActivityRouter`、`CrossActivityLock`、`CrossActivityRpcGateway`、`CrossActivityMailboxExecutor` 6 个轻量 SPI 接口隔离 `DAO`/Redisson/`IdCache`/`LockUtil`/Vert.x/`TaskExecutorService`，默认生产实现 100% 绑定线上组件，单测全内存化高确定性实测。

---

## 8. 旧路径扩展 8 维覆盖矩阵（DC-19）

- **DC-19 [BR-01~05] 活动类型扩展全生命周期 8 维覆盖声明**：
  1. **INIT**：`ClassManager#init` 双桶注册、`ActivityFactory#createPlayerActivityBase` / `createServerActivityBase`、`GameActivityService#init` 无状态加载（`ServerHelper#getServerOpenMap`）、`CrossServer#start` 修正顺序并启动 `CrossActivityService#init` 与 `CrossActivityDataLoader#processData`（全进 `uid` 邮箱）、`PlayerActivityBase#ensureCrossActivityBinding`。
  2. **QUERY**：`ActivityHandler#list` 三源（`ActivityStateManager`、`ActivityModule`、`GameActivityService`）按 id 去重且空安全过滤 `isServerOnly`、禁止同步跨服广播；`ActivityHandler#redPoint` / `westLuckyInfo` 转 `PlayerActivityBase`；`CrossActivityServiceInterface#queryActivitySnapshot` 点对点邮箱查询。
  3. **VALIDATE**：`PlayerActivityManager#canOpen` / `GlobalActivityManager#canOpen` 双端与 `isCross` 分流；`EX-05` `ActivityTypeEnum.getNullable` 安全跳过；`ActivityHandler#rewardActivityTask` 校验 `PlayerActivityBase`；`ServerHelper#getCrossActivityProxy` 缺失路由拒漂移；写入口先 `ensureCrossActivityBinding()` 防卫校验。
  4. **MUTATE**：`PlayerActivityBase#canReceive(List, List)` 下沉并同步 4 个子类；`CrossActivityBase#markDirty()` 与 `CrossActivityServiceImpl#joinActivity` / `executePlayerAction` 在 `activityUid` 邮箱串行变更并遵守 `EX-04` 单向无反向 RPC。
  5. **PERSIST**：`GameGlobalActivityManager` 零读写 `t_game_activity`；`CrossActivityService` 首创同步落库 + 周期脏写 + `saveAll(true)` 停服强写；`GameActivityMapper#getBatchIdCursor` / `selectListByScopeAndConfig`（含 `ResultMapWithBLOBs`）；`CrossActivityDirectory`（`StringCodec.INSTANCE` + `delete_if_match.lua`）；`PlayerActivityBase#crossActivityUid` 存档。
  6. **RESET**：`ActivityBase`、`AbstractActivityManager`、`ActivityStateManager`、`ServerHelper#getServerOpenDay`、`AccumulatedRechargeTotalDay` 全收口至 `DateUtil`；`GameActivityService` 与 `CrossActivityService` 补齐 `NewDay`（独立零点定时器去重）与 `uid` 粒度定时到期；`GlobalActivityManager#delete` 修复按 `uid` 删库（`EX-03`）。
  7. **SERIALIZE**：`CrossActivityBase` 满足 `JsonUtil` `@class` 多态序列化（无参构造、non-final、`dirty`/`lastSaveTime` 标 `transient` + `@JsonIgnore`）；`ActivityModule#initFromDbAfter` 隔离旧期 `ID=42`；RPC 传输纯 `Serializable` DTO。
  8. **COMPENSATE**：Leader 锁内检测残余死行按旧主键先清理再新建；`CrossServerImpl#loadDataDistributed` 判空防 NPE；`CrossServer#shutdown` 先 `saveAll(true)`（单实例异常隔离）后清 `IdCache`；玩家侧同 `uid` 迁移时先失效本地 `IdCache` 再重查路由；`CrossActivityService` 对 Game 侧 `DistributedIDManager` 查询只读安全返回。

---

## 9. 可测试性钩子与进程内验收矩阵（TW-01 ~ TW-06）

- **TW-01 [AC-02, AC-05] 一表双类、旧配置容错与直接写/重置验证**：校验 `ClassManager#init` 双注册表为 `ServerOpenRank(11)` 同时挂载双端类、同桶冲突报错；校验 `ActivityHandler#list` 去重仅返回 1 条 `ID=41`、老存档 `ID=42` 被 `ActivityModule#initFromDbAfter` 剔除隔离；校验 `ServerOpenRank` 与跨服活动在“不先发列表/查询直接发领奖/写请求 (`bypassPriorQuery`)”、跨天 `NewDay` 与冷重载下全部正常。
- **TW-02 [AC-03, AC-05] Game 无状态收口与虚拟时钟开服天数验证**：注明测试不修改 `core` 模块中 `ValidServerService`，单测通过 `VirtualServerView`（及服务开放映射桩）+ `DateUtil` 偏移控制开服天数；配合 `InMemoryCrossActivityStore` 验证 `GameActivityService` 启动、跨天与 `end`/`destroy` 对 `t_game_activity` 的读写删次数严格为 `0`，且 `ServerHelper#getServerOpenDay` 与 `AccumulatedRechargeTotalDay` 精确响应虚拟时钟。
- **TW-03 [AC-04, EX-01, EX-03] 双 Cross 节点并发防重、唯一索引残行清理与 `delete(uid)` 验证**：构造双 Cross 节点集群桩，模拟并发选主与重复 `VirtualServerOpen`、及预置过期/`NONE` 残余旧行场景，验证：(1) 残余旧行先按 `oldEntity.getId()` 删行再插入新 `uid`，`t_game_activity` 中同 `(configId, scopeKey)` 仅存 1 行；(2) Leader 等待写库+写目录+写路由完毕再放锁；(3) `GlobalActivityManager#delete` 精确按 `uid` 而非 `configId` 删除；(4) `ServerContext#addLeaderStateListener` 在已当选与后当选场景均可靠触发。
- **TW-04 [AC-04, EX-04] 高并发邮箱串行、同邮箱防重入与无反向死锁验证**：并发多线程经 `CrossActivityServiceImpl` 高频调用同一 `activityUid` 写接口并交错触发按 `uid` 调度的 `end`/`destroy`/`NewDay`/`saveAll` 与单实例异常注入，断言全部状态修改 100% 落于目标 `activityUid` 邮箱串行执行、不发生重入死锁、不中断同批其余活动，且零 Cross->Game 同步 RPC。
- **TW-05 [AC-04, AC-05, EX-02] Redis Lua CAS、`delete_if_match.lua`（`game` 模块）、路由失效迁移与停服重载验证**：
  1. 在 `game` 模块测试中验证 `delete_if_match.lua` 存在性与语义（`LuaScriptUtil` 空 Redis 下延迟加载不崩，且 `RedisCrossActivityDirectory` 与 `deleteIfMatch` 使用 `StringCodec.INSTANCE`）及 `InMemoryCrossActivityDirectory#removeIfMatch` 遇到新期 `uid2` 时绝不误删；
  2. 验证玩家先绑定 `uid1` 后，(a) 当目录仍为 `uid1` 但节点迁移导致旧路由失效时，先调用 `invalidateLocalCache(uid1)` 刷新路由并成功命中新节点；(b) 当实例真销毁且目录为空时明确抛出 `CrossActivityRouteMissingException`（拒绝 `LoadBalancer` 漂移）；(c) 当目录更新为 `uid2` 时 `bypassPriorQuery` 写入口与查询入口均先触发 `onCrossPeriodChanged(uid1, uid2)`；
  3. 验证 `CrossServer#shutdown` 先 `saveAll(true)` 后清理 `IdCache`，并经 `CrossActivityDataLoader`（基于 `getBatchIdCursor` 与 `ResultMapWithBLOBs`）冷重载完整恢复状态与目录。
- **TW-06 [AC-01, BR-02] 既有纯玩家活动与回归基线验证**：运行全工程编译与既有 `FirstChargeCalibrationTest`、`PaymentFailureResponseTest`、`PaymentDeliveryLifecycleTest`、`PlayerModuleResetTest` 及纯玩家代表性活动（含 `ActivityModule#handleEvent(NewDay)` `IDENTICAL_TO_LEGACY`）验证，确保全部零回归通过。
