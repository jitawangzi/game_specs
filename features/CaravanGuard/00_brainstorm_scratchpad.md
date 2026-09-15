# CaravanGuard 头脑风暴草稿

> 跨工具热切换用。已确认决策不可回退为「未讨论」；未决问题保持开放。

## 已确认决策

| 时间 | 决策 | 选择 | 备注 |
|---|---|---|---|
| 2026-09-11 | 范围策略 | 个人 + 公会一起设计，避免公会上线时重构个人；实现可分期 | 首轮 1C |
| 2026-09-11 | 存储 | Mongo 真源 + Redis 热缓存/可重建索引 | 2A |
| 2026-09-11 | 免战 | 仅「成功掠夺」满 N 次（默认 3，可配）出池，不可再打 | 失败不计入 |
| 2026-09-11 | 超时邮件 | **不做**。未领奖一直保留到玩家手动领取 | 无 overdue、无补偿邮件 |
| 2026-09-11 | 本期实现切面 | **只上个人可玩**；公会建完整数据模型，**不开公会业务协议** | Q1=C |
| 2026-09-11 | 公会防守快照 | 发车时冻结**车长当前阵容**到 `defenseSnapshot`；二期护卫队只替换该字段内容 | Q2=A |
| 2026-09-11 | 公会占用 | 公会**不能同时发多个车**；未领取的 FINISHED 车仍占占用位，必须领完才能发下一辆（含次日免费车/特快） | Q3=A + 用户补充 |
| 2026-09-13 | TA 编号 | 295–298；294 留给现网 `GET_AB_CHANGE_NAME_REWARD` | Task2 缺口 A |
| 2026-09-13 | Redis 前缀 | `caravan:player:` / `caravan:car:` / `caravan:bucket:` / `caravan:bucket-empty:` / `caravan:replay:` / `caravan:deleted-player:` / `caravan:guild:`；重建锁 `CARAVAN_BUCKET_REBUILD_LOCK:` | Task2 缺口 2=是 |
| 2026-09-13 | 锁 TTL | `CARAVAN_CAR_LOCK` / `COMMIT` / `GUILD_OCCUPY` / `BUCKET_REBUILD` 均为 5000ms | Task2 缺口 3=是 |

## 已排除方案

- 盐场式有状态战斗服 / JVM 进程内房间
- Redis 当镖车主存、领奖后才落 Mongo
- 个人与公会共用同一个战力分桶池、同一套扣奖公式
- 直接调用 `ArenaHelper.starArenaBattle`
- 运抵后超时自动邮件 / 自动释放槽位或占用位
- 本期实现公会准备期/排队/掠夺/领奖协议

## 架构倾向（写入 01 后由 06 落技术契约）

- 运输实体 `Transport`：`type=PERSONAL|GUILD`，状态机 `PREP → RUNNING → FINISHED`（个人跳过 PREP）
- 公会占用位：同一公会在 `{PREP, RUNNING, FINISHED}` 至多 1 辆；领取后才释放
- 掠夺：车级锁 + Double-Check；战报挂在车上
- 战斗：`PVPFightHelper.calOnePVPFight` + 冻结的 `defPvpFightCache`
- 匹配：个人分桶索引 + 公会独立索引；刷新 = N 辆个人 + 1 辆公会（本期公会位为空）
- 扣奖：个人=原始奖励比例+保底；公会=随机 3 格货物（本期协议不开，模型要能表达格子）
- 玩家模块独立 Mongo，不挂 `Player` 大对象
- 军团职位映射：需求 R4/R5 → 本游戏 `position` 1 会长 / 2 官员

## 归属

- Feature: `CaravanGuard`
- ownerId: `SUPERPOWERS_ANTIGRAVITY_CaravanGuard_20260911_01`（agent=CURSOR）
- tier: T3
## 2026-09-15 简化改造共识

- 用户确认：CaravanGuard 采用“正常请求与常规并发正确，极端基础设施故障不自动恢复”的复杂度边界。
- 保留：统一玩家锁、车级互斥、车锁内二次校验、`CaravanCarModel.rev` Mongo CAS、失败日志和人工补偿能力。
- 删除方向：历史奖励补发、登录/GET_INFO 扫描攻击方 operation、Player Receipt、durability reconciler、PendingCaravanCommand、quota/lease/heartbeat 等极端故障恢复机制。
- `CaravanPlayerModel.rev`：目标架构中删除；前提是删除异步写者，所有玩家押镖模型修改均位于统一玩家锁内。
- `CaravanCarModel.rev`：保留；运输实体存在多攻击者、车主领奖、到期与删号等跨玩家并发写入。
- 详细拆分与验证要求见 `08_simplification_plan.md`。
