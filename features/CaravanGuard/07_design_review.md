# 设计方案审查结论

审查对象：D:\svn\server_new\.ai-workspace\specs\features\CaravanGuard\06_design_contract.md
审查对象 sha256：e66c6cdcb416dbeaba00446cfe5277140fcbcdf56a7f0e334eb1236a69414445
审查状态：PASS_WITH_WARNINGS

### 发现（按级别）

BLOCKER:
- 无

MAJOR:
- 无

MINOR:
- [第 11 节协议核对表 / 第 752 行] `CARAVAN_START_ESCORT` 的 `team_id` 说明中残留历史文本 `（请求传参 1~3，默认 1；回包同步下发）` | 修复要求：DC-8.3 与本轮审查重点已确立严格去兜底原则（客户端必须显式传入 1~3，未传或非法直接拦截并返回 `AirParam.ERROR_CODE_2006_参数错误`，严禁服务端默认回退为编队 1）。建议将第 752 行协议说明调整为“出战基础编队 ID（请求必传 1~3，非法或未传返回 2006；回包同步下发）”，消除与 DC-8.3 的描述冲突。
- [DC-7.2 / 第 668 行 与 DC-8.3 / 第 696 行] 局部配置来源引用残留旧表类名（`XLSCaravanEscortConfig.refresh_cost` 与 `XLSCaravanEscortConfig.daily_max_escort_count`） | 修复要求：第 2 节影响面分析表与 DC-4.1 已明确将全局参数收敛至 `game_base_param.xlsx`（由 `GameBaseParam` 解析，ID 505 为 `CARAVAN_GUARD_PERSON_REFRESH_COST`，ID 504 为 `CARAVAN_GUARD_PERSON_MAX_NUM`）。建议润色将 DC-7.2 与 DC-8.3 中的旧表引用统一更新为 `GameBaseParam` 对应枚举常量。
- [DC-4.4 / 第 574 行] 领奖步骤 5 局部残留槽位解耦前的旧描述（提到 `resetSlotIdle`、生成 `previewRewardSlots` 与 `preview_quality`） | 修复要求：DC-8.4、DC-1.1、DC-7.0 与第 11 节协议核对表已确立最新规范：`CaravanSlot` 为纯容器（`slotId`, `status=EMPTY`, `carId=null`），领奖后槽位直接复位为 `STATUS_EMPTY = 1`，不自动 roll 新品质与奖励格子（新车由客户端后续主动调用 `CARAVAN_PREPARE_CAR` 准备）。建议后续纯文本润色时，将 DC-4.4 步骤 5 调整为严格引用 DC-8.4 的槽位重置机制，消除双重描述歧义。
- [TW-1.10 / 第 864 行] 测试断言第 1 项描述沿用旧术语 `IDLE（各持独立随机品质与奖励格子）` | 修复要求：DC-1.1 与 DC-5.1 明确新玩家与老玩家自愈后槽位 1、2 状态均为 `STATUS_EMPTY = 1`（`carId = null`），槽位本身不持有品质与奖励格子；建议后续润色将测试断言表述更新为：断言槽位 1、2 初始状态为 `STATUS_EMPTY = 1` 且 `carId == null`，测试准备镖车协议时断言生成的 `CaravanCarModel` 持有独立随机品质与奖励格子。

INFO:
- [第 9 节标题 / 第 643 与 645 行] 存在连续两个“第 9 节”二级标题（`## 9. 品质刷新、只升不降与保底流转 (BR-3)` 与 `## 9. 准备镖车与品质刷新 (BR-2.1, BR-3)`） | 修复要求：后续排版润色可清理第 643 行冗余旧标题，保留第 645 行涵盖准备镖车与品质刷新的完整标题。
- [术语统一建议 / DC-2.3 第 342 行] 槽位自愈描述偶有使用 `IDLE` 替代 `EMPTY`（如“系统自动将该槽位重置为 IDLE”） | 修复要求：后续润色统一术语为 `STATUS_EMPTY`。

---

### 专项检查覆盖

#### 1. 本轮重点审查（去兜底与门禁逻辑）
- **DC-4.1 个人商车刷新消耗去兜底与开服强门禁**：通过。
  - 彻底移除了硬编码道具 411 兜底，明确 `CARAVAN_GUARD_PERSON_REFRESH_COST(505, null)` 严格由静态配置驱动；
  - `XLSDataManager.checkCaravanConfig()` 启动加载时执行硬门禁校验：参数 505 必须配置且能解析出有效消耗道具，严禁缺失或空列表；参数 504、511、512、516、520、521、522 必须合法，若任一失败记录 FATAL 并直接拦截阻止开服（返回 false），杜绝运行时假数据或暗中兜底。
- **DC-4.5 废除 buildFallbackSlots 伪造货物兜底**：通过。
  - 彻底废除 `buildFallbackSlots`；
  - 若遇到配置缺失或异常，直接记录 ERROR/FATAL 告警日志并返回空列表，由调用方拦截并返回 `ERROR_CODE_30009_配置表不存在`，严禁在内存与 Mongo 中伪造虚假货物（如 storeSonId 109 / 数量 2000 等）。
- **DC-8.3 startEscort 编队参数去兜底**：通过。
  - 彻底移除 `teamId <= 0` 兜底为 1 的后门逻辑；
  - 显式校验 `team_id` 必须在合法基础编队（1~3）范围内，若缺失、<=0 或非法直接返回 `AirParam.ERROR_CODE_2006_参数错误`，严禁服务端默认回退。

#### 2. 宏观规范守门 (A1-A8)
- **A1 架构分层**：通过。严格遵循 `CaravanGuardAction`（协议入口与参数轻量检查） $\to$ `CaravanGuardHelper` / `CaravanBucketPoolHelper` / `CaravanQualityRewardGenerator`（业务编排、领域能力、推演防卫） $\to$ `CaravanPlayerDao` / `CaravanCarDao` / `CaravanBattleLogDao`（MongoDB 真源与 Redis 缓存维护），分层清晰，无越层调用。
- **A2 存储选型**：通过。MongoDB 为持久化真源（`caravan_player` 遵循老项目原生 `AbsSinglePlayerModelMongoDao` 架构，`caravan_car`、`caravan_battle_log`、`caravan_guild_occupancy`）；Redis 承载热缓存、分布式锁（30s 车锁等）、分桶 ZSet 派生索引、回放帧缓存与删号墓碑；MyBatis 零侵入，资源变更通过标准 `ItemHelper` 联动。
- **A3 静态数据**：通过。`game_base_param.xlsx`、`caravan_escort_quality.xlsx`、`caravan_escort_reward_pool.xlsx` 统一通过 `XLSDataManager` 规范加载并执行开服硬门禁校验。
- **A4 时间逻辑**：通过。全链路使用 `DateUtil.getIntDay()`、`DateUtil.getSecond()`、`DateUtil.SECOND_1_WEEK`、`DateUtil.SECOND_1_MONTH`，严禁直接调用系统时钟。
- **A5 Redis key 与前缀**：通过。7 个数据键全量在 `RedisKeyEnum` 中登记，3 个分布式锁全量在 `RedisLockEnum` 中登记；前缀与 TTL 严格契约化。
- **A6 协议规范**：通过。第 11 节对外协议字段设计表逐字段核对 `proto-rules.md`：
  - §3.2：仅下发业务标量与快照，无静态配置表下发；
  - §3.4：对外形态为 Array/Object，无裸 Map（如 `slots`、`opponents` 均为 Array<Object>）；标量字段命名规范；
  - §3.5：严格复用既有标准关键字命名（`consume_items`、`collected_items`、`items`），无自造同义名；
  - §5：资源变化显式同步（解锁/刷新下发 `consume_items`，掠夺/领奖下发 `collected_items`）；
  - 覆盖了本期全部对外协议命令字。
- **A7 跨模块边界**：通过。删号走 `CaravanGuardDeleteCoordinator`、`CaravanGuardDeleteListener` 与 `PlayerDeleteEvent`；PVP 推演通过入参 `int pvpType` 隔离；道具与背包交互走标准 `ItemHelper` 接口，无旁路入侵。
- **A8 无损扩展 (OCP)**：通过。既有 `PVPFightHelper.java:1415` 仅在 `pvpType == CARAVAN_PVP` 分支下执行快照防穿透与 fail-closed，非商队老玩法 100% 保持既有链路与容错，做到绝对零回归。

#### 3. 设计完整性自检 (B1-B6)
- **B1 契约条款完整性**：通过。`DC-1.1`~`DC-8.4`、`DR-1.1`~`DR-2`、`TW-1.1`~`TW-1.10` 条款齐全，位于 Markdown 顶层列表项/标题开头，具有独立可验证性与对应业务依据（BR-*/EX-*/AC-*）。
- **B2 状态清理覆盖**：通过。发车与掠夺次数在跨天时防卫性懒重置；战报 30 天 TTL；回放 3 天 TTL；终态车 30 天 TTL；未领奖 FINISHED 车无限期保留不误删；删号触发名下在途车取消与玩家数据全清理；网络异常残留卡槽具备自愈机制。
- **B3 边界与异常处理**：通过。空桶哨兵防穿透、车锁 30s 互斥排队、CAS 乐观锁版本冲突防护、背包满前置预检（9001）、PVP 推演失败拦截（不扣车不计次）、领奖 CLAIMING 态重试防双领、发车落库失败删车回滚、出战编队非法拦截（2006）、多车编队互斥占用拦截（20928 `CARAVAN_ERROR_TEAM_OCCUPIED`）、配置表缺失与空池 Fail-Closed 均完备契约化。
- **B4 受影响范围明确性**：通过。第 2 节影响面分析表全面登记了修改与新增的组件、配置及存储枚举。
- **B5 测试性**：通过。TW-1 契约覆盖协议入口驱动、时间推进挂钩、删号屏障、离线推演快照不可变自动化校验、并发锁与版本 CAS、旧 PVP 表征及 TW-1.10 增量规则专项断言（含编队选择与互斥验证）。
- **B6 类型/策略扩展完成度**：通过。DR-2 包含 8 维新旧行为差分矩阵，`04_change_impact.json` 完备登记了 8 个 lifecycleFacets、全部兄弟键与 entryPoints。

#### 4. 已知设计期缺陷模式防范 (C1-C8)
- **C1 快照不自包含**：通过。防守快照自包含指定编队的战机、装备、无人机、哨卫、机魂与版本号；组装内存离线 Player 壳并显式置位初始化标志，推演底层零回查防守方 live 库。
- **C2 状态清理遗漏**：通过。跨天懒重置与 TTL 覆盖完整，未领车辆终态前不加 TTL 保障不丢奖；领奖结算释放编队占用。
- **C3 锁内重操作**：通过。车级分布式锁 30s 内仅包含纯内存离线推演与单文档 CAS 更新，无外部重型 I/O 与网络调用。
- **C4 集群逻辑未隔离**：通过。分桶重建加分布式锁 `CARAVAN_BUCKET_REBUILD_LOCK`，无全局未隔离定时任务。
- **C5 异步时序假设**：通过。无脆弱跨调度时序，状态跃迁、发车与领奖均在原子单向锁序下同步完成。
- **C6 缓存一致性窗口**：通过。严格遵循 Mongo 先落盘、成功后再刷新 Redis 缓存原则；失败时清理可疑缓存。
- **C7 旧数据兼容缺失**：通过。新老玩家初次开启功能通过初始构造与懒重置补齐 2 槽位。
- **C8 补偿不幂等**：通过。CLAIMING 领奖重试状态机严格跳过二次发奖，杜绝双领。

---

### 结论

- **PASS_WITH_WARNINGS**：
  方案整体宏观规范（A1~A8）、设计完整性（B1~B6）、已知缺陷防范（C1~C8）以及本轮重点核查的去兜底项（DC-4.1 彻底移除道具 411 兜底与开服强门禁、DC-4.5 彻底废除 buildFallbackSlots 伪造货物并 Fast-Fail 30009、DC-8.3 彻底移除 teamId 默认回退 1 并 Fast-Fail 2006）均已严密对齐且契约完备。
  经审查，方案中不存在任何 `BLOCKER` 或 `MAJOR` 级别的架构违背或功能性缺陷。发现的 4 项 MINOR 与 2 项 INFO 均属于文档局部的表述对齐与排版润色建议，不阻断设计成立，方案具备充分的完备性与可实施性，**可正式呈递人工确认**。

---

### 独立派发证据

- subagent_type: design-reviewer
- subagent session/run id: baacaa76-5f9d-45fa-8cf2-462ef0c82040
- parent caller id: 55a69724-605c-4d66-9fe6-36c56dbb8555
- transcript 路径或证据引用: C:\Users\Administrator\.gemini\antigravity-cli\brain\baacaa76-5f9d-45fa-8cf2-462ef0c82040（由父调度器 55a69724-605c-4d66-9fe6-36c56dbb8555 独立派发执行）
