# ActivitySystem 测试计划（cross-activity-and-dual-binding）

- **Feature**: `ActivitySystem`
- **TaskId**: `cross-activity-and-dual-binding`（T3，`LEGACY_EXTENSION`）
- **需求基线**: `.ai-workspace/specs/features/ActivitySystem/01_server_rules.md`
- **设计契约**: `.ai-workspace/specs/features/ActivitySystem/06_design_contract.md`
- **行为影响**: `.ai-workspace/specs/features/ActivitySystem/04_change_impact.json`

---

## 1. 测试范围与覆盖策略

本功能属于 **LEGACY_EXTENSION（旧系统扩展）** 任务。按照 SOP T3 与 SDET 测试策略，重点防御以下高风险盲区：
1. **旧行为回归（金样表征测试）**：通过路径 A 自动化测试锁定纯玩家活动（`FirstCharge`、`SevenDaysSignin`、`ActivityLeiChong`、`ActivityMeiRiBaoLi` 等）在改动前的已有行为，包含 `bypassPriorQuery`（不先发查询直接写操作）自愈与 `persistenceColdReload` 存储冷重载断言。
2. **一表双类与 2B 并轨**：验证 `ClassManager` 玩家侧与服务端侧双注册表隔离、`ServerOpenRank(11)` 双端类共存、`ActivityHandler#list` 三源去重、以及废弃 `type=12` 安全跳过与老存档 `ID=42` 剔除隔离。
3. **GameServer 无状态控制**：验证 `GameGlobalActivityManager` 完全停止写入与删除 `t_game_activity`，修复 `GlobalActivityManager#delete` 误传 `configId` Bug（改为 `uid`），以及虚拟时钟推进下开服天数和到期任务调度。
4. **CrossServer 分布式跨服底座**：验证 Cross Leader 唯一协调创建、3s/15s 锁、`t_game_activity` 唯一索引残余死行安全清理、Redis 目录 Lua CAS（`StringCodec.INSTANCE`）、`IdCache` 点对点严格路由（拒绝 `LoadBalancer` 漂移）、同 `activityUid` 虚拟线程邮箱串行与防重入、停服强写（`saveAll(true)`）及离线重载。

---

## 2. 覆盖矩阵与用例清单

### TC-LEGACY-PLAYER-COMPAT: 代表性纯玩家活动旧行为金样表征测试（冷重载与绕过查询直接写）
<!-- meta: { "id": "TC-LEGACY-PLAYER-COMPAT", "title": "代表性纯玩家活动旧行为金样表征测试（冷重载与绕过查询直接写）", "priority": "P0", "covers": ["BR-01", "BR-02", "AC-01", "DC-03", "DC-04", "DC-05", "TW-06"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testLegacyPlayerCharacterizationWithColdReload" } -->

**Given** (前置):
- 初始化测试玩家及 `ActivityModule`，配置代表性纯玩家活动（`FirstCharge`、`SevenDaysSignin`、`ActivityLeiChong`、`ActivityMeiRiBaoLi`）；
- 模拟充值与任务事件触发，使玩家活动产生持久化状态。

**When** (触发):
- 不先调用 `ActivityHandler#list` 或 `info` 查询协议，直接调用 `singleChargeReward`、`sevenDaysSignin`、`singleChargeBuy`、`westLuckyDraw` 等写操作入口（`bypassesPriorQuery=true`）；
- 推进 `VirtualClockService` 时间至次日并触发 `ServerEventTypeEnum.NewDay`；
- 执行玩家数据保存，并重新从存储冷反序列化（`coldReloadEntity: PlayerActivityModule`）。

**Then** (断言):
- 协议层：奖励发放成功且返回 `VALID`；
- 服务端内存状态：`PlayerActivityBase` 状态及领奖标记正确更新，跨天刷新逻辑执行；
- 持久化冷重载：通过重新反序列化加载的对象读取活动状态，持久化字段与预期完全一致（`operator=UNCHANGED`）。

**Cleanup** (清理):
- 重置虚拟时钟与内存测试夹具。

---

### TC-DUAL-BINDING-DEDUP: 一表双类注册隔离与 ServerOpenRank 客户端列表三源去重
<!-- meta: { "id": "TC-DUAL-BINDING-DEDUP", "title": "一表双类注册隔离与 ServerOpenRank 客户端列表三源去重", "priority": "P0", "covers": ["BR-02", "AC-02", "DC-01", "DC-02", "DC-06", "DC-07", "DC-08", "DR-02", "TW-01"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testDualBindingDedup" } -->

**Given** (前置):
- `ClassManager` 扫描注册 `ActivityTypeEnum.ServerOpenRank(11)`，同时存在 `ServerOpenRankActivity` 与 `ServerOpenRankPlayerActivity`；
- 配表 `ID=41` 满足 `isMultiplayer=true, isServerOnly=true, type=11`。

**When** (触发):
- 启动 `GameActivityService` 并在玩家上初始化 `PlayerActivityManager`，同时实例化双端对象；
- 客户端请求 `ActivityHandler#list` (11000001) 与 `ActivityHandler#serverOpenRank` (11000200)；
- 绕过列表查询直接发送 `ActivityHandler#serverOpenRankReward` (11000205) 领奖请求。

**Then** (断言):
- `ClassManager#getPlayerActivityClass` 与 `getServerActivityClass` 分别返回正确实现类；若同桶重复注册抛出 `IllegalStateException`；
- `ActivityHandler#list` 返回结果中 `ID=41` 严格去重且仅下发 1 条 `ActivityInfo`（`isServerOnly` 过滤空安全放行双端活动）；
- `serverOpenRankReward` 在无前置查询下正确识别并完成领奖逻辑。

**Cleanup** (清理):
- 清理测试活动管理器与玩家上下文。

---

### TC-LEGACY-TYPE12-SAFE-SKIP: 废弃 type=12 配置安全跳过与存量 ID=42 存档隔离
<!-- meta: { "id": "TC-LEGACY-TYPE12-SAFE-SKIP", "title": "废弃 type=12 配置安全跳过与存量 ID=42 存档隔离", "priority": "P1", "covers": ["BR-02", "EX-05", "AC-02", "DC-09", "TW-01"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testLegacyType12SafeSkip" } -->

**Given** (前置):
- 模拟外部配表中残留 `type=12`（`ServerOpenRankPlayer`）行；
- 模拟老玩家存档数据中包含历史 `ID=42` 实例 JSON。

**When** (触发):
- 执行 `PlayerActivityManager#canOpen` 与 `GlobalActivityManager#canOpen` 判定；
- 触发 `ActivityModule#initFromDbAfter` 反序列化加载老玩家历史存档。

**Then** (断言):
- `canOpen` 检测到无对应注册类时，安全返回 `false` 并输出警告日志，不抛出异常；
- `initFromDbAfter` 检测到旧 `ID=42` 未注册实现类，通过 `iterator.remove()` 自动剔除隔离，不阻断登录；
- 客户端请求 `ID=42` 相关操作返回 `ErrorMsgEnum.activity_not_found`。

**Cleanup** (清理):
- 清理模拟老存档测试数据。

---

### TC-GAME-STATELESS-LIFECYCLE: GameGlobalActivityManager 无状态生命周期与开服天数调度
<!-- meta: { "id": "TC-GAME-STATELESS-LIFECYCLE", "title": "GameGlobalActivityManager 无状态生命周期与开服天数调度", "priority": "P0", "covers": ["BR-03", "AC-03", "AC-05", "DC-01", "DC-10", "DC-11", "DC-19", "TW-02"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testGameStatelessLifecycle" } -->

**Given** (前置):
- 启动 `GameActivityService` 与 `GameGlobalActivityManager`，注入虚拟服开服时间；
- 配置 `ServerOpenRank(11)`（`OPENTYPE_SERVER_OPEN_DAY`）与 `DaShengLeiTai(15)`。

**When** (触发):
- 模拟多 Game 节点并发触发 `VirtualServerOpen` 与 `ActivityOpenTime`；
- 推进 `VirtualClockService` 虚拟时钟至活动结束与销毁时刻，触发跨天与定时到期。

**Then** (断言):
- `t_game_activity` 数据库执行记录中，`insert`、`update`、`delete` 次数严格为 `0`；
- 活动状态机完成 `START -> CLOSE -> DESTROY` 状态流转；
- `ServerHelper#getServerOpenDay` 与 `AccumulatedRechargeTotalDay` 精确响应虚拟时钟推进。

**Cleanup** (清理):
- 重置虚拟时钟与 Game 服务实例。

---

### TC-GAME-DELETE-BY-UID-FIX: GlobalActivityManager#delete 按 uid 删库修复验证
<!-- meta: { "id": "TC-GAME-DELETE-BY-UID-FIX", "title": "GlobalActivityManager#delete 按 uid 删库修复验证", "priority": "P0", "covers": ["BR-03", "EX-03", "AC-03", "DC-10", "DC-18", "TW-03"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testGameDeleteByUidFix" } -->

**Given** (前置):
- 构造跨服活动测试实体，其实体 `uid = 1000888999L`，而 `configId = 41`。

**When** (触发):
- 调用 `GlobalActivityManager#delete(activity)` 执行删除逻辑。

**Then** (断言):
- DAO 删除请求捕获的实体主键 ID 为 `1000888999L`（即 `activity.getUid()`），而非配置 ID `41`；
- 避免历史 Bug 导致按 `configId` 误删或主键不匹配。

**Cleanup** (清理):
- 清理捕获器与测试活动对象。

---

### TC-CROSS-CONCURRENT-DEDUP-CREATE: Cross Leader 唯一创建、分布式锁与唯一索引死行清理
<!-- meta: { "id": "TC-CROSS-CONCURRENT-DEDUP-CREATE", "title": "Cross Leader 唯一创建、分布式锁与唯一索引死行清理", "priority": "P0", "covers": ["BR-04", "EX-01", "AC-04", "DC-12", "DC-14", "DC-18", "DR-01", "DR-03", "TW-03"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testCrossConcurrentDedupCreate" } -->

**Given** (前置):
- 模拟双 Cross 节点集群，预置 `t_game_activity` 唯一索引 `(server_id, config_id)` 残留的过期/NONE 僵尸死行；
- 模拟选主完成，一节点为 Leader，另一节点为 Follower。

**When** (触发):
- 双节点同时收到 `VirtualServerOpen` 开启跨服活动事件；
- Leader 执行 6 步防重创建协议：分布式锁（3s等待/15s租期）+ 残留死行清理 + 负载均衡分派。

**Then** (断言):
- 非 Leader 节点不发起创建；
- Leader 锁内先按残余旧行 `oldEntity.getId()` 执行目录摘除与 `deleteByPrimaryKey` 删库；
- 同步等待写库 + 写目录 + 写路由完成后方释放锁；
- 数据库与内存中同 `(configId, scopeKey)` 仅存在 1 个有效活跃实例，无主键冲突或裂脑。

**Cleanup** (清理):
- 释放分布式锁与清理测试数据库记录。

---

### TC-CROSS-MAILBOX-SERIALIZATION: 同 activityUid 虚拟线程邮箱串行与防重入死锁
<!-- meta: { "id": "TC-CROSS-MAILBOX-SERIALIZATION", "title": "同 activityUid 虚拟线程邮箱串行与防重入死锁", "priority": "P0", "covers": ["BR-04", "EX-04", "AC-04", "DC-12", "DC-15", "DR-04", "TW-04"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testCrossMailboxSerialization" } -->

**Given** (前置):
- 启动 `CrossActivityService` 并创建托管的跨服活动实例 `activityUid`。

**When** (触发):
- 并发多线程模拟高频调用 `joinActivity`、`executePlayerAction`；
- 同时交错触发按 `uid` 调度的 `scheduleEndTask`、`scheduleDestroyTask`、`NewDay` 及定时 `periodicDirtySave`；
- 模拟同邮箱内部嵌套调用。

**Then** (断言):
- 所有业务写入动作 100% 投递至该 `activityUid` 邮箱按序串行执行；
- 同邮箱重入直接执行，不发生重入自死锁；
- 单实例内部抛出异常时独立隔离，不破坏同批次其他跨服活动调度；
- 无任何 Cross -> Game 的反向同步 RPC 调用。

**Cleanup** (清理):
- 关闭邮箱调度测试线程池。

---

### TC-CROSS-DIRECTORY-CAS-AND-NO-DRIFT: Redis 目录 Lua CAS 删除与点对点路由防漂移
<!-- meta: { "id": "TC-CROSS-DIRECTORY-CAS-AND-NO-DRIFT", "title": "Redis 目录 Lua CAS 删除与点对点路由防漂移", "priority": "P0", "covers": ["BR-05", "EX-02", "EX-03", "AC-04", "DC-13", "DC-15", "DC-17", "DC-18", "DR-01", "DR-04", "TW-05"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testCrossDirectoryCasAndNoDrift" } -->

**Given** (前置):
- Redis 目录已写入 `(configId, scopeKey) -> uid1`，玩家绑定 `crossActivityUid = uid1`。

**When** (触发):
- 场景 A：活动销毁触发 `delete_if_match.lua`（`StringCodec.INSTANCE`），传入 `expectedUid = uid1`；若已被新一期 `uid2` 占用则尝试 CAS；
- 场景 B：玩家持有已销毁 `uid1`（`IdCache` 路由已清除）直接调用 `ServerHelper#getCrossActivityProxy(uid1)`；
- 场景 C：目标节点迁移，目录仍为 `uid1` 但旧路由失效，玩家触发 `invalidateLocalCache` 并重查新路由。

**Then** (断言):
- 场景 A：CAS 在值不匹配时返回 0，绝不误删新期 `uid2` 映射；
- 场景 B：路由缺失直接抛出 `CrossActivityRouteMissingException`，严格拒绝降级 `LoadBalancer` 漂移；
- 场景 C：本地 L1 缓存成功失效并刷新新路由，请求重新恢复成功。

**Cleanup** (清理):
- 清理 Redis 测试 Key 与目录。

---

### TC-CROSS-SHUTDOWN-SAVE-AND-RELOAD: 停服强保存顺序与 CrossActivityDataLoader 分布式恢复
<!-- meta: { "id": "TC-CROSS-SHUTDOWN-SAVE-AND-RELOAD", "title": "停服强保存顺序与 CrossActivityDataLoader 分布式恢复", "priority": "P0", "covers": ["BR-04", "BR-05", "AC-04", "DC-12", "DC-16", "DC-18", "DR-05", "TW-05"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testCrossShutdownSaveAndReload" } -->

**Given** (前置):
- Cross 节点上运行包含可变业务数据的跨服活动实例，并已产生脏状态。

**When** (触发):
- 触发 `CrossServer#shutdown` 关服流程；
- 重新启动新 Cross 节点，通过 `CrossActivityDataLoader#processData`（基于 `getBatchIdCursor` 与 `ResultMapWithBLOBs`）加载历史数据。

**Then** (断言):
- 关服执行顺序：先同步完成 `CrossActivityService#saveAll(true)` 落库，最后调用 `IdCache.clearAllCurrentServerId()`；
- 重启后数据完整恢复（含 `params` BLOB 数据反序列化），自动重建 Redis 目录与 `IdCache` 路由，并按 `uid` 重排定时器。

**Cleanup** (清理):
- 清理持久化测试数据。

---

### TC-CROSS-ROUTING-ISOLATION: 公会分布式路由隔离与 Game 侧只读零副作用
<!-- meta: { "id": "TC-CROSS-ROUTING-ISOLATION", "title": "公会分布式路由隔离与 Game 侧只读零副作用", "priority": "P1", "covers": ["BR-05", "AC-01", "DC-13", "DC-15", "DR-04", "DR-05", "TW-05"], "carrier": "game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java#testCrossRoutingIsolation" } -->

**Given** (前置):
- Game 节点与 Cross 节点分别初始化 `GameIdManagerInitializer`。

**When** (触发):
- 调用 `ServerHelper#getGuildProxy` 获取公会代理；
- 在未初始化 Cross 服务的 Game 节点上调用 `DistributedIDManager` 查询 `CROSS_ACTIVITY` 对应 ID。

**Then** (断言):
- 公会原有路由与数据加载不受任何干扰；
- Game 节点调用 `containsActivity` 与 `getAllActivityIds` 安全返回 `false` 与空列表，无 NPE，不触发懒启动或副作用。

**Cleanup** (清理):
- 清理分布式 ID 管理器测试环境。
