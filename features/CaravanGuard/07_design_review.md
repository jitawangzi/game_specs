# 设计方案审查结论

审查对象：D:\svn\server_skin\.ai-workspace\specs\features\CaravanGuard\06_design_contract.md
审查对象 sha256：6a971a9a6e4cd6b49bce4b94fa61df5d31375e55d4e6b1e88de8b5043db215f4
审查状态：PASS_WITH_WARNINGS

### 发现（按级别）

BLOCKER:
- 无

MAJOR:
- 无

MINOR:
- [DC-4.1 配置表结构契约 / 518~526 行] 在 `caravan_guard_quality_rate` 与 `caravan_guard_quality` 的参数说明中，残留了 5 档品质的旧描述：
  - 518 行仍描述为“5 档品质权重，如 `[0,50,35,10,5]`, 第 6 次为 `[0,0,0,0,100]`”；
  - 520 行仍描述为“品质等级：1 绿, 2 蓝, 3 紫, 4 橙, 5 红”；
  - 522 行仍描述为“对应品质 id 1~5”；
  - 524 行仍描述为“随机格子数量：绿 5, 蓝 6, 紫 7, 橙 8, 红 9”；
  - 525~526 行 `storeId1` 与 `storeId2` 示例仅列出 1~5 档；
  建议将上述配表说明与示例对齐到已生效的 6 档品质标准定义（1 白, 2 绿, 3 蓝, 4 紫, 5 橙, 6 红，随机格子数 5, 5, 6, 7, 8, 9，权重数组为 6 元素）。
- [第 11 节协议核对表 / 755, 765, 769 行] 协议说明中的品质范围说明偶有残留旧版 `1~5`：
  - 755 行 `CARAVAN_GET_INFO` 中的 `quality [1~5]`；
  - 765 行 `CARAVAN_PREPARE_CAR` 中的 `quality (1~5)`；
  - 769 行 `CARAVAN_REFRESH_QUALITY` 中的 `new_quality (1~5)`；
  建议统一更新为 `1~6`。
- [DC-8.3 运镖时长差异化配置 / 727 行] 运镖时长示例“绿 600s, 蓝 900s, 紫 1200s, 橙 1500s, 红 1800s”中遗漏了 1 档（白）的基础运镖时长（例如白 600s 或 300s），建议补齐 6 档时长定义。

INFO:
- [第 12 节错误码映射表 / 816 行] `CARAVAN_ERROR_QUALITY_MAX` (20921) 在表格中定义为“已达到最高品质”，但由于最新业务规则取消了封顶拦截（升到最高品质 6 依然可以继续刷新重洗奖励格子），DC-7.1 亦明确“升到最高档品质 6 后不设拦截”，该错误码在实际业务中不再被触发。建议在错误码映射表中注明“【保留备用/不触发】因最新规则取消封顶拦截，该错误码保留定义但不触发”。
- [术语规范化建议 / DC-2.3 第 345 行] 槽位卡死自愈逻辑描述中偶有使用“重置为 IDLE”，建议统一为契约中规范定义的常量术语 `STATUS_EMPTY = 1`。

---

### 专项检查覆盖

#### 1. 本轮最新重构条款专项核查
1. **完整 6 档品质（1~6：白/绿/蓝/紫/橙/红）与 `caravan_guard_quality` / `caravan_guard_quality_rate` 6 档权重数组抽取映射**：
   - **核查结果**：通过。DC-1.2 明确 `quality` 取值 1~6 档（1=白, 2=绿, 3=蓝, 4=紫, 5=橙, 6=红）；DC-4.5 明确 `rollQuality` 按 6 档权重数组随机映射 1~6 档品质；DC-4.1 门禁硬性要求 `caravan_guard_quality_rate` 包含 6 元素权重且 `caravan_guard_quality` 包含 id=1~6；DC-7.0/7.1 明确初始生成与刷新品质均基于 1~6 档；TW-1.10 第 4 条与第 5 条包含完整断言。
2. **商车奖励轻量化存储（`CaravanRewardSlot` 仅存 `slotIndex`, `storeSonId`, `subId`, `remainNum`, `isRandom`），通用 `RewardItem` 彻底移除 `numRob`**：
   - **核查结果**：通过。DC-1.1 正式将 `CaravanRewardSlot` 定义为轻量化结构（`slotIndex`, `storeSonId`, `subId`, `remainNum`, `isRandom`），JSON 简写键映射为 `idx`, `ssi`, `sub`, `rn`, `rnd`；DC-4.5 明确运行时通过配置动态检索 `type` 与 `uid`，实例化纯粹的 `RewardItem(type, uid, remainNum)`，彻底移除通用 `RewardItem` 中的 `numRob` 侵入字段；TW-1.10 第 4 条断言轻量化存储与通用类纯洁性。
3. **`checkCaravanConfig` 启动强门禁**：
   - **核查结果**：通过。DC-4.1 明确在 `XLSDataManager` 启动加载 `caravan_guard.xlsx` 时执行决策点 3-B 强门禁校验，若 `caravan_guard_store_son` 的 `content` 数组中任一条目缺失正整数 `"id"`（`subId <= 0`），直接抛出 `IllegalStateException` 阻断启动，Fail-Closed 防御彻底。
4. **全新掠夺扣减规则**：
   - **核查结果**：通过。DC-4.1 与 TW-1.10.6 完整闭环全新掠夺扣除逻辑：
     - 固定物品：100% 扣除，遍历所有 `isRandom == false` 的固定格，按配置的 `numRob` 扣除到 0 为止（`actualDeduct = Math.min(remainNum, numRob)`）；
     - 随机物品：最多被抢 2 件，分两次独立判定。判定 1 读取 ID 520 概率与 ID 522 权重，随机抽取目标品质，若匹配到当前车属于该品质且 `remainNum > 0` 的随机格则扣除 `numRob`，未匹配到有效随机格直接判定未命中（决策点 1-A 丢弃，不顺延不重抽）；判定 2 读取 ID 521 概率与 ID 522 权重，允许复选判定 1 已扣过的同一随机格（决策点 2-A，只要扣后 `remainNum > 0`）；
     - 战利品结算：攻击方获得的实际战利品，严格等于所有固定与随机实际扣减量之总和。

#### 2. 宏观规范守门 (A1-A8)
- **A1 架构分层**：通过。遵循标准分层架构：`CaravanGuardAction`（协议入口、会话解析与前置校验） $\to$ `CaravanGuardHelper` / `CaravanCommandService` / `CaravanRobService` / `CaravanClaimService` / `CaravanQualityRewardGenerator` / `CaravanBucketPoolHelper` / `CaravanDefenseSnapshotFactory`（业务编排、领域运算、离线推演防卫） $\to$ `CaravanPlayerDao` / `CaravanCarDao` / `CaravanBattleLogDao` / `CaravanGuildOccupancyDao`（MongoDB 实体落库与 Redis 缓存维护）。Action 不直连持久化，Help 不直接组装下发外部通信响应，层级职责清晰。
- **A2 存储选型**：通过。
  - 持久化真源严格为 MongoDB：`caravan_player`（单玩家主档）、`caravan_car`（独立车辆实体）、`caravan_battle_log`（战报与操作审计流水，30天 TTL）、`caravan_guild_occupancy`（公会列车唯一占用实体）；
  - Redis 仅用于高性能热缓存、分布式排他锁（30s 车锁等）、分桶 ZSet 派生索引、3 天回放帧缓存与 30 天删号墓碑；
  - 单玩家持久化通道遵照 coding-style B3.1.3 六步法：`CaravanPlayerDao` 继承 `AbsSinglePlayerModelMongoDao<CaravanPlayerModel, CaravanPlayerModelEntry>`，在 `MongoDBUtils.MongoEntryType` 中注册并接入 120s 节流落库机制，严禁注入 `CommonMongoOperations`；全服多文档竞争/CAS 实体（车辆/战报/公会占用）使用 `CommonMongoOperations`（封装 `MongoTemplate`），符合 coding-style B3.1.4 职责隔离红线；
  - 玩家资源变更严格遵循 coding-style B3.1.2 致命约定：在 `ItemHelper.cost` / `ItemHelper.addReward` 后显式调用 `PlayerMapper.update` / `updateNow` 同步持久化，杜绝重登回滚刷资源；
  - 存储键严格简写：DC-1.1~DC-1.5 的存储字段已全面按照 coding-style B1 执行规范简写映射，并与对外全称协议字段彻底隔离。
- **A3 静态数据**：通过。静态数据使用 `caravan_guard.xlsx`（4 个 sheet：`caravan_guard_quality_rate`, `caravan_guard_quality`, `caravan_guard_store`, `caravan_guard_store_son`）与 `game_base_param.xlsx`（ID 504~522），通过 `XLSDataManager` 规范加载；启动时硬门禁校验 4 个 sheet 的外键与引用完整性，缺失时 Fail-Closed。
- **A4 时间逻辑**：通过。全流程时间逻辑统一采用 `DateUtil.getIntDay()`、`DateUtil.getSecond()`、`DateUtil.SECOND_1_WEEK`、`DateUtil.SECOND_1_MONTH` 等规范 API，无直接系统时钟（`System.currentTimeMillis()`）调用；跨天以服务器自然日为准，不依赖玩家时区。
- **A5 Redis key 与前缀**：通过。7 个数据键全量在 `RedisKeyEnum` 中登记（`CARAVAN_PLAYER`, `CARAVAN_CAR`, `CARAVAN_BUCKET_POOL`, `CARAVAN_BUCKET_EMPTY`, `CARAVAN_REPLAY`, `CARAVAN_DELETED_PLAYER`, `CARAVAN_GUILD_POOL`）；3 个分布式锁全量在 `RedisLockEnum` 中登记（`CARAVAN_CAR_LOCK` 30000ms, `CARAVAN_GUILD_OCCUPY` 5000ms, `CARAVAN_BUCKET_REBUILD_LOCK` 5000ms），无硬编码 key 字符串。
- **A6 协议规范**：通过。
  - 第 11 节对外协议字段设计表已根据 `.ai-workspace/context/proto-rules.md` 逐条核对；
  - §3.2：仅下发标量与运行时快照，无任何静态 Excel 配置表下发；
  - §3.4：对外协议结构为 Array<Object> 或 Object，杜绝暴露裸 `Map<K,V>`（如 `slots`、`opponents`、`battle_logs` 均为 Array<Object>，且内部元素持有明确主键 `slot_id`、`car_id`、`log_id`）；
  - §3.5：严格复用既有标准关键字命名（扣消耗统一为 `consume_items`，发奖统一为 `collected_items`、`collected_equip_comps`、`collected_fighters`、`collected_gem_comps`、`collected_ms_equips`），无自造同义命名；
  - §5：资源变化显式回填同步（解锁/刷新下发 `consume_items`，掠夺/领奖下发 `collected_items`）；
  - 全量覆盖 `CARAVAN_GET_INFO`、`CARAVAN_UNLOCK_SLOT`、`CARAVAN_PREPARE_CAR`、`CARAVAN_REFRESH_QUALITY`、`CARAVAN_START_ESCORT`、`CARAVAN_GET_OPPONENTS`、`CARAVAN_ROB_OPPONENT`、`CARAVAN_CLAIM_REWARD`、`CARAVAN_GET_BATTLE_LOGS`、`CARAVAN_GET_BATTLE_REPLAY`。
- **A7 跨模块边界**：通过。删号走 `CaravanGuardDeleteCoordinator`、`CaravanGuardDeleteListener` 与 `PlayerDeleteEvent` 事件机制；PVP 推演通过入参 `int pvpType` 隔离，不侵入非商队业务；道具/背包/编队调用对应 Helper 公共方法，无越界旁路调用。
- **A8 无损扩展 (OCP)**：通过。既有公共 PVP 推演引擎 `PVPFightHelper.java:1415` 仅在 `pvpType == CARAVAN_PVP` 分支下执行快照防穿透与 Fail-Closed 终止逻辑，非商队老玩法（竞技场/星际争霸/盐场/乱斗等）100% 保持原有 `GuardHelper.getGuard(player, mainGuardUUID)` 与容错语义，绝对零回归。

#### 3. 设计完整性自检 (B1-B6)
- **B1 契约条款完整性**：通过。`DC-1.1`~`DC-1.6`、`DC-2.1`~`DC-2.4`、`DC-3.1`~`DC-3.2`、`DC-4.1`~`DC-4.5`、`DC-5.1`~`DC-5.2`、`DC-6.1`~`DC-6.2`、`DC-7.0`~`DC-7.3`、`DC-8.1`~`DC-8.4`、`DR-1.1`~`DR-2`、`TW-1.1`~`TW-1.10` 条款位于顶层列表项/标题开头，具有独立可验证性并严格关联 `BR-*`/`EX-*`/`AC-*` 业务依据。
- **B2 状态清理覆盖**：通过。跨天入口防卫性懒重置 `todayEscortCount` 与 `todayRobCount`；战报 30 天 TTL；回放 3 天 TTL；终态车 30 天 TTL；到达未领奖镖车（FINISHED）无 TTL 永久保留（绝不误删）；删号自动取消名下在途车并彻底清理 Mongo 与 Redis 数据；网络异常槽位具备惰性自愈机制。
- **B3 边界与异常处理**：通过。
  - 背包已满前置预检并返回 9001（`ERROR_CODE_9001_背包已满`），不开始战斗；
  - 次数不足返回 4001（`ERROR_CODE_4001_当日次数超限`）；
  - 功能未开启返回 30001（`ERROR_CODE_30001_功能未开启`）；
  - 参数非法返回 2006（`ERROR_CODE_2006_参数错误`）；
  - 编队冲突拦截返回 20928（`CARAVAN_ERROR_TEAM_OCCUPIED`）；
  - 目标被抢中返回 20922（`CARAVAN_ERROR_TARGET_BUSY`）；
  - 目标无效/已出池/同军团/自己返回 20923（`CARAVAN_ERROR_TARGET_INVALID`）；
  - PVP 推演失败拦截：返回 5001/fail，不扣减掠夺次数，不扣除镖车奖励；
  - 领奖防双发状态机：原子推进 `FINISHED -> CLAIMING`，重试请求若处于 `CLAIMING` 则严格跳过发奖仅推进至 `SETTLED`，彻底杜绝双发；
  - 发车失败回滚机制：保存 PlayerModel 失败自动回滚删除已创建车辆。
- **B4 受影响范围明确性**：通过。第 2 节表格详尽列明受影响文件、变更性质与职责边界，覆盖底层枚举、DAO、Helper、Action 以及静态配置。
- **B5 测试性**：通过。第 13 节提供包含全生命周期的测试契约（`TW-1.1`~`TW-1.10`），明确 TDD 与 QA 验收入口与具体手段。
- **B6 类型/策略扩展完成度**：通过。契约包含 DR-2 八维差分表；`04_change_impact.json` 覆盖 8 个生命周期切面（INIT/QUERY/VALIDATE/MUTATE/PERSIST/RESET/SERIALIZE/COMPENSATE），已登记全部兄弟枚举与排除原因，包含 QUERY/MUTATE 成对入口。

#### 4. 已知设计缺陷模式排查 (C1-C8)
- **快照自包含**：通过。发车时固化 `CaravanDefenseSnapshot`，包含出战战机、装备、无人机、主战哨卫、主战机魂及版本号切片，离线组装 `defPlayer` 壳，100% 杜绝推演期间穿透查 live 数据库/Redis。
- **状态清理遗漏**：通过。跨天懒重置覆盖；战报 30 天 TTL；回放 3 天 TTL；终态车 30 天 TTL；删号彻底收口。
- **锁内重操作**：通过。掠夺全程持有 30 秒分布式车锁，锁内只做毫秒级内存推演与原子 CAS 扣奖，单向锁序不拿防守方玩家锁，无慢 IO 操作。
- **集群逻辑未隔离**：通过。公会唯一占用由 Mongo `_id=guildId` 结合分布式锁 `CARAVAN_GUILD_OCCUPY` 保证全局唯一；分桶重建通过分桶排他锁互斥，无多节点并发冲突。
- **异步时序假设**：通过。业务链路全为同步原子编排，不依赖跨调度 Key 的异步时序推导。
- **缓存一致性窗口**：通过。采用 Mongo 作为单一真源，关键状态通过 CAS 更新，写 Mongo 成功后驱逐/更新 Redis 缓存，冷读具备防穿透哨兵。
- **旧数据兼容缺失**：通过。商队为全新玩法，新玩家初始化 2 槽位；老 PVP 玩法通过 `pvpType` 分支严格隔离，老玩法 100% 保持既有行为。
- **补偿幂等**：通过。领奖 `CLAIMING` 态防重流转；发车失败原子删车回滚；极端网络故障依靠结构化审计日志与人工介入，不采用脆弱的自造跨请求补偿状态机。

---

### 结论
- **PASS_WITH_WARNINGS**：无 BLOCKER/MAJOR 阻断项。最新重构条款（完整 6 档品质、商车奖励轻量化存储、启动配置强门禁、固定 100% 扣除 + 随机最多 2 件独立判定掠夺扣除）已在设计契约中完整闭环并自洽。发现的 MINOR 项主要为 DC-4.1 配置表注释示例与第 11 节协议核对表中的局部历史文字残留，不影响技术架构与设计契约的完整落地，可交人工确认。

---

### 独立派发证据
- subagent_type: `design-reviewer`
- subagent session/run id: `5ffcb718-0f8b-43ab-aa90-d272e124a712`
- caller / recipient: `55a69724-605c-4d66-9fe6-36c56dbb8555` (parent / controller)
- transcript 路径或证据引用: 独立派发执行于独立子会话上下文，执行了 `view_file`、`run_command` 计算规范化 SHA-256 以及 `write_to_file`。
