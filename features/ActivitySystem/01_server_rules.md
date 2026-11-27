# 服务端业务规则：`ActivitySystem`（跨服活动分布式底座与一表双类活动体系改造）

> **功能定位与架构背景**：
> - 服务端 `GameServer` 与 `CrossServer` 共用同一套 `game` 代码但按不同 `ServerType` 启动运行；既有活动框架虽已预留 `ActivityBase`、`GameActivityBase`、`CrossActivityService` 与 `CrossGlobalActivityManager` 雏形，但跨服侧存在启动未接入、管理器写错、无分布式路由/加载/持久闭环、`GameGlobalActivityManager` 多节点重复写库与误删主键、`ActivityBase` 单人/多人抽象耦合，以及同一多人活动（如开服排行）被迫配置双条活动数据等问题。
> - 本次改造在**不修改外部策划配表结构与 `protocol` 协议**的前提下，确立“个人活动（Game/Player）+ 本服多人活动（Game 轻量控制 + Redis 数据）+ 跨服多人活动（Cross 单主分布式有状态对象）”三层清晰模型，保持 `GameServer -> CrossServer` 单向调用防死锁，并落地“一表双类”注册机制以合并开服排行双配置。

---

## 1. 业务需求（BR-*）

### BR-01 活动基类分层瘦身与统一虚拟时钟口径
1. **`ActivityBase` 职责收口**：
   - `ActivityBase` 仅保留所有活动（个人、Game 多人、Cross 跨服）真正共有的元数据（`uid`、`id`、`serverId`、`state`、`startTime`、`endTime`、`destroyTime`）、生命周期骨架（`init`、`startUp`、`end`、`destroy`、`afterStart`、`afterEnd`、`afterDestroy`、`newDay`、`registerEvent`、`unregisterEvent`）、通用状态摘要 `buildActivityInfo()` 与序列化 `toSaveString()`。
   - 移除 `ActivityBase` 中对 `Player` / `QuestModule` 的历史遗留依赖（如 `canReceive(..., Player)`）。
   - 将强依赖内置 `this.player` 引用的无参个人交互抽象（`hasRed()`、`buildActivityShowInfo()`、`syncActivityInfo()`、`receive(int id)` 等）下沉至 `PlayerActivityBase`，使 `GameActivityBase` 与 `CrossActivityBase` 子类不再被迫实现无意义空方法或返回 `null`。
2. **统一虚拟时钟口径**：
   - `ActivityBase`、`AbstractActivityManager`、`ActivityStateManager`、`GameActivityService`、`CrossActivityService` 与 `ServerHelper#getServerOpenDay` 等活动核心时间计算、到期判定与跨天逻辑统一使用 `DateUtil.currentTimeMillis()`（以及基于该时间换算的本地日期），不再直接使用 `System.currentTimeMillis()` / `LocalDate.now()`，确保测试环境虚拟时钟调时可稳定验证活动开启、结束、销毁与跨天。

### BR-02 一表双类（玩家侧 + 服务端侧）注册机制与开服排行并轨
1. **`ClassManager` 双注册表**：
   - 将 `ClassManager` 原先的单一 `activityClass` 映射拆分为两个独立注册表（仍通过 `@ActivityType(type = ActivityTypeEnum.xxx)` 自动扫描并依据基类类型自动分桶）：
     - **玩家侧注册表**：存放 `PlayerActivityBase` 子类，供 `PlayerActivityManager` 实例化玩家个人活动数据；
     - **服务端侧注册表**：存放 `GameActivityBase` / `CrossActivityBase`（非 `PlayerActivityBase`）子类，供 `GameGlobalActivityManager` 与 `CrossGlobalActivityManager` 实例化服务端全局/跨服活动对象。
   - 允许同一 `ActivityTypeEnum` 同时注册 1 个玩家侧实现类与 1 个服务端侧实现类；同一注册表内若出现重复 `@ActivityType` 绑定，启动校验仍须抛出明确异常防止误配置。
2. **玩家活动开启规则调整**：
   - `PlayerActivityManager#canOpen(ActivityConfig)` 不再因 `config.isMultiplayer == true` 一刀切拒绝，而是判断**该 `config.type` 在玩家侧注册表中存在对应 `PlayerActivityBase` 实现类**（且满足禁用、一次性重置记录与开启时间/条件限制），即可在玩家身上自动开启个人数据实例，实现单条配置同时驱动服务端全局活动与玩家个人参与数据/红点/状态同步。
   - `GlobalActivityManager#canOpen(ActivityConfig)` 相应判断 `config.isMultiplayer` 且该 `config.type` 在服务端侧注册表中存在对应实现类。
3. **开服排行彻底并轨（2B）**：
   - 将 `ServerOpenRankPlayerActivity` 的注解由 `@ActivityType(type = ActivityTypeEnum.ServerOpenRankPlayer)` 彻底改绑为 `@ActivityType(type = ActivityTypeEnum.ServerOpenRank)`，与 `ServerOpenRankActivity` 共用 `ActivityTypeEnum.ServerOpenRank(11)` 单条配置；
   - 不再兼容 `ActivityTypeEnum.ServerOpenRankPlayer(12)` 类型绑定（外部配表由研发/策划同步清理旧行）。
4. **既有单人与本服活动无损兼容（`IDENTICAL_TO_LEGACY`）**：
   - 既有 11 个纯玩家活动（`FirstCharge`、`SevenDaysCarnival`、`SevenDaysSignin`、`DoubleFirstCharge`、`ActivityJQB`、`ActivityLeiChong`、`ActivityMeiRiBaoLi`、`ActivityQingShen`、`ActivityZhuanPan`、`ActivityDayGift`、`ActivityFundPassSign`）与 `DaShengLeiTai(15)` 的开启、查询、领奖、限购、跨天、周期重置及存档 JSON 反序列化行为必须与改造前完全一致；
   - 玩家不先发查询协议（`ActivityListRequest` / `InfoRequest`）直接发写协议（如 `ActivityServerOpenRankRewardRequest_11000205`）及跨天刷新自愈行为必须保持不变。

### BR-03 GameServer 多人活动（`GameActivityBase` + Redis）无状态控制收口
1. **无状态控制壳定位**：
   - `GameActivityService` 与 `GameGlobalActivityManager` 仅接管 `!config.isCross && config.isMultiplayer` 且已注册服务端实现类的活动；所有 Game 节点各自持有轻量状态控制对象，业务共享数据保存于 Redis，一次性跨天/结算动作由 Game Leader 或分布式锁控制。
2. **消除多节点重复写库与误删缺陷**：
   - `GameGlobalActivityManager` 不再向 `t_game_activity` 执行 `insert` / `update` / `delete`，彻底杜绝多 Game 节点并发开启活动时重复插库的问题；
   - 同步修复 `GlobalActivityManager#delete` 误将配置 ID（`activity.getId()`）当作主键 `uid` 删除的历史缺陷；`t_game_activity` 专用于有状态跨服活动（`CrossActivityBase`）的持久化存储。
3. **补齐到期任务驱动**：
   - `GameActivityService` 启动初始化及新活动开启（含 `OPENTYPE_DATE` 按时间开启与 `OPENTYPE_SERVER_OPEN_DAY` 按开服天数开启）后，正确计算并挂载 `endTimeTask` / `destroyTimeTask`（或等效到期检查），确保活动在结束/销毁时刻能自动推进状态。

### BR-04 CrossServer 分布式有状态跨服活动底座（`CrossActivityBase` & `CrossActivityService`）
1. **`CrossActivityBase` 基类能力**：
   - 新增 `CrossActivityBase`（继承 `ActivityBase` 并实现 `ServerEventHandler`）作为 CrossServer 多人跨服活动基类，支持将活动数据直接维护在 Cross 节点内存（持久化至 `t_game_activity.params` JSON）或按玩法需要辅助写入 Redis；
   - 提供脏标记（`markDirty` / `clearDirty` / `isDirty`）、所属范围键 `scopeKey` 及标准跨服交互生命周期钩子（`onStart` / `onEnd` / `onDestroy` / `onNewDay`）。
2. **`CrossServer` 启动与停服闭环**：
   - 修正 `CrossServer#start` 初始化顺序：先执行 `ManagerHelper.init()` 与 `ClassManager.getInstance().init()`，再初始化 `ActivityStateManager.getInstance().start()`、`CrossActivityService.getInstance().init()`、`GuildManager.getInstance().init()`，最后执行 `initLeaderTask()`（含跨服分布式对象加载与跨服活动开启检查）；
   - 在 `CrossServer#shutdown` 中，在清理 `IdCache` 前执行跨服活动全量强保存（`CrossActivityService.getInstance().saveAll(true)`），确保停服不丢内存状态。
3. **Cross Leader 唯一开启与负载均衡分派**：
   - `CrossActivityService` 内部使用 `CrossGlobalActivityManager`（仅接管 `config.isMultiplayer && config.isCross` 且已注册 `CrossActivityBase` 子类的活动）；
   - 只有 **Cross Leader** 负责响应活动开启事件（`ActivityOpenTime`、`VirtualServerOpen`）与启动巡检，并通过负载分配（`CallType.LoadBalancer` RPC）将新跨服活动实例分配到某一台 Cross 节点创建、持久化、写入发现层与 `IdCache`，避免多台 Cross 节点重复创建同一活动。
4. **邮箱串行与周期持久化**：
   - 每个跨服活动实例以自身唯一 `activityUid` 作为对象 ID，所有来自 GameServer 的业务 RPC、节点内 `end/destroy` 延迟任务、`NewDay` 跨天任务及定时保存任务，均必须投递至 `Processor.process(activityUid, ...)` 虚拟线程邮箱内串行执行；
   - `CrossActivityService` 启动定时保存任务，定期将本节点托管且标脏（或到期）的跨服活动状态通过 `activityUid` 邮箱序列化并更新至 `t_game_activity`。

### BR-05 两层寻址闭环、范围解析、分布式恢复与玩家侧 `uid` 绑定
1. **范围解析（`ActivityScopeResolver`，不改配表结构与 `protocol`）**：
   - 定义 `ActivityScopeResolver` 扩展接口，根据 `(ActivityConfig, serverId)` 解析逻辑范围键 `scopeKey`；
   - 内置默认实现支持两种范围：`openType == OPENTYPE_DATE (0)` 默认返回 `"all"`（全服单实例）；`openType == OPENTYPE_SERVER_OPEN_DAY (10)` 返回目标逻辑服 `serverId`（按区服隔离）；后续新增战区分组表时只需替换或扩展该解析器即可零侵入接入。
2. **两层寻址闭环**：
   - **发现层（Redis 目录）**：维护 `(activityConfigId, scopeKey) -> activeActivityUid` 映射，用于玩家首次查看/参加跨服活动以及跨期识别；Cross 节点创建或恢复有效跨服活动时写入，销毁时按值匹配条件删除；
   - **路由层（`IdCache`）**：在 `DistributedObjectType` 新增 `CROSS_ACTIVITY(ServerType.Cross)`，在 `CacheType` 新增跨服活动路由与目录 Key 类型，并接入 `GameIdManagerInitializer` 与 `DistributedIDManager`，维护 `activityUid -> crossPhysicalServerId` 及定期自动续约。
3. **分布式加载与节点故障恢复**：
   - 新增 `CrossActivityDataLoader implements GenericDataLoader<GameActivity, Long>`，接入现有 `CrossServerDataLoader` 分页加载与节点离线后重载链路；
   - 恢复时自动过滤已超过销毁时间或配置已失效/禁用的记录，仅将有效跨服活动加载到目标 Cross 节点内存，重新登记 `IdCache` 与发现层映射并重挂 `end/destroy` 延迟任务。
4. **单向跨服 RPC 与玩家侧 `uid` 绑定**：
   - 新增 `CrossActivityServiceInterface extends RemoteCrossServerInterface` 及 `ServerHelper` 定点代理获取方法；
   - 在 `PlayerActivityBase` 提供跨服活动实例 `crossActivityUid` 保存字段及标准辅助能力：首次查看/参与时通过发现层查询 `activeActivityUid`，参与成功后将 `activeActivityUid` 保存到玩家侧；后续请求直接通过玩家侧保存的 `uid` 路由至目标 Cross 节点，并在调用前/响应中识别 `uid` 变更或过期（自然实现期次隔离，无需额外维护自增 `round`）。
   - 保持 `GameServer -> CrossServer` 单向同步调用，Cross 侧严禁同步反调玩家邮箱。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 多 Cross 节点并发开启与 Leader 切换防重**：
  - 非 Leader 的 Cross 节点收到 `ActivityOpenTime` / `VirtualServerOpen` 时不得自主创建新跨服活动实例；
  - 即使发生 Leader 切换窗口并发触发，创建入口须结合 `(configId, scopeKey)` 分布式锁与发现层/数据库幂等检查，确保同一 `(configId, scopeKey)` 活跃窗口内只存在 1 个有效活动实例 `uid`。
- **EX-02 玩家持有已销毁/旧期 `uid` 的防路由漂移保护**：
  - 当玩家侧保存的 `crossActivityUid` 对应跨服实例已销毁（`IdCache` 已无路由记录）时，Game 侧不得任由 `ServerHelper#getRemoteInterfaceProxy` 静默降级为 `CallType.LoadBalancer` 将旧期业务请求随机打到无该实例的 Cross 节点并误执行；
  - 必须通过活跃目录比对或显式定点校验：若目标 `uid` 不存在或已过期，明确返回 `ErrorMsgEnum.activity_not_found`（或触发玩家侧旧 `uid` 清理并切向当前 `activeActivityUid`），杜绝旧期串新期或静默丢失。
- **EX-03 发现层条件清理防误删新期映射**：
  - 跨服活动 `destroy` 清理 Redis 发现层 `(configId, scopeKey) -> uid` 时，必须校验当前存储值与正在销毁的 `uid` 相等（原子比对删除/CAS），绝不能无条件 `DEL` 导致误删刚开启的新一期活动映射；
  - `t_game_activity` 删除必须使用表主键 `activity.uid`，禁止传入 `configId`。
- **EX-04 单向调用防死锁与邮箱串行硬约束**：
  - Cross 活动任何可变状态写入（RPC 请求、`end`/`destroy` 定时回调、`NewDay` 跨天刷新、定时/停服保存快照）都必须提交到 `activityUid` 对应虚拟线程邮箱串行执行；
  - Cross 活动代码内禁止通过 `GameServerInterface` / `ServerHelper#getPlayerProxy` 同步阻塞回调当前请求玩家邮箱，防止 `Player 邮箱 <-> CrossActivity 邮箱` 互相等待死锁。
- **EX-05 废弃 `ServerOpenRankPlayer(12)` 配置与未知活动 ID 容错**：
  - 若外部配置表暂未删除旧的 `type = ServerOpenRankPlayer(12)` 行，`ActivityFactory` / 管理器开启检查发现未注册对应实现类时必须记录明确日志告警并安全跳过（返回 `false` / `null`），不得抛出未捕获异常导致整服启动或玩家登录失败；
  - 客户端请求未知或未开启活动 ID 时继续返回 `ErrorMsgEnum.activity_not_found` 或 `request_parameter_error`。

---

## 3. 验收标准（AC-*）

- **AC-01 全工程编译与零回归破坏**：
  - `mvn -B -DskipTests compile` 与 `mvn -B -DskipTests test-compile` 零错误通过；
  - 既有活动相关测试与新增表征测试（覆盖代表性纯玩家活动 `IDENTICAL_TO_LEGACY` 行为、不先查询直接写请求、跨天重置及冷重载持久化校验）全部通过。
- **AC-02 `ActivityBase` 瘦身与一表双类（开服排行并轨）验证**：
  - 验证 `ClassManager` 可为 `ActivityTypeEnum.ServerOpenRank(11)` 同时注册 `ServerOpenRankActivity`（服务端侧）与 `ServerOpenRankPlayerActivity`（玩家侧），且同桶重复绑定会启动报错；
  - 验证同一条 `ServerOpenRank` 配置（`isMultiplayer=true, isCross=false`）既能在 `GameActivityService` 中开启 `ServerOpenRankActivity`，又能在 `PlayerActivityManager` 中开启 `ServerOpenRankPlayerActivity`；不先发查询直接调用 `ActivityHandler#serverOpenRankReward`、跨天 `NewDay` 重置与冷重载恢复全部正常；
  - 验证废弃 `type=12` 未注册时启动与登录均安全跳过、不崩溃。
- **AC-03 `GameGlobalActivityManager` 无重复写库与到期推进验证**：
  - 验证多 Game 节点模拟开启/结束/销毁 `GameActivityBase` 时，对 `t_game_activity` 的 `insert` / `delete` 调用次数均为 `0`；
  - 验证结合虚拟时钟推进，按时间与按开服天数开启的 Game 多人活动均能正确完成 `START -> CLOSE -> NONE(destroy)` 流转。
- **AC-04 CrossServer 分布式跨服活动端到端闭环验证（JUnit 测试专用跨服活动替身）**：
  - 验证 Cross Leader 发起开启 → 均衡分派目标 Cross 节点创建 `CrossActivityBase` 替身 → 持久化写入 `t_game_activity` → 写入发现层 `(configId, scopeKey) -> uid` 与 `IdCache(CROSS_ACTIVITY, uid -> crossServerId)` → 仅创建 1 次且非 Leader 不重复创建；
  - 验证玩家首次查看/参与通过发现层拿到 `uid` 并在玩家侧绑定保存 `crossActivityUid` → 后续请求直接按 `uid` 路由到对应 Cross 节点的 `activityUid` 邮箱串行执行；
  - 验证活动内存变更后触发周期保存与停服强保存，冷重载（`CrossActivityDataLoader`）可从存储完整恢复内存态、重建发现层与 `IdCache` 路由；
  - 验证活动销毁按主键 `uid` 删库并条件清理发现层（不误删新期映射），且玩家携带已销毁旧 `uid` 发起请求时不会误漂移到随机节点，而是正确识别过期并切新期/返回明确错误。
- **AC-05 虚拟时钟与边界容错验证**：
  - 验证在虚拟时钟偏移下，`ActivityBase`、`AbstractActivityManager`、`GameActivityService` 与 `CrossActivityService` 的开启、结束、销毁与 `ServerOpenRank` 开服天数计算完全一致。
