## 设计方案审查结论（第 2 轮独立机器重审）

- 审查对象：`.ai-workspace/specs/features/CrossGuildWar/06_design_contract.md`
- 关联基线：`.ai-workspace/specs/features/CrossGuildWar/01_server_rules.md`、`.ai-workspace/specs/features/CrossGuildWar/04_change_impact.json`
- 审查对象 sha256：9124e3a0fa90c9a582c6ac979740ab5bd3430f097df8351be32fce96532004ee
- 审查轮次：第 2 轮
- 审查状态：PASS_WITH_WARNINGS

> 注：本轮重审严格保持只读边界，未修改任何工作区文件，未调用任何 `Task` 命令。以下结论基于重新读取修订后的 `06_design_contract.md`（748 行）与 `04_change_impact.json`（451 行），并逐条对照宿主源码与 `context/` 规范完成核验。

---

### 一、第 1 轮审查发现闭环核验表

| 第 1 轮编号 | 原级别 | 核验结论 | 修订证据与源码对照 |
|---|---|---|---|
| `[B-01]` | `BLOCKER` | **已闭环** | 1. `06` `DC-03`(L68-76) 已从 `CrossGuildWarStrongholdInfo` 剔除静态字段 `name`、`occupyMinScore`、`bonusScore`（仅留 7 个动态/主键字段），且 `DC-06`(L328, L335) 将 `strongholdOccupyMinScores` 同步设为 `"cs"` 与客户端查表口径一致；<br>2. 核对 `DC-03`(L68-211) 共计 92 个字段（`StrongholdInfo` 7 + `GuildRankEntry` 9 + `MemberRankEntry` 5 + `11000501` 1 + `11000502` 18 + `11000503` 3 + `11000504` 16 + `11000505` 3 + `11000506` 6 + `11000507` 1 + `11000508` 3 + `11000509` 3 + `11000510` 6 + `11000511` 4 + `11000512` 7 = 92），`DC-04`(L218-309) 逐行对应正好 **92 行**，无遗漏字段，完全符合 `proto-rules.md` §7.2。 |
| `[B-02]` | `BLOCKER` | **已闭环** | 1. `06` 头部代码基线(L7)、`DC-01`(L20-29)、`DC-02`(L38, L52)、`DC-03`(L63, L65)、`DC-06`(L409)、`DC-07`(L412) 已准确对齐当前仓库真实状态（保留已存在的 `CrossWorldBoss(17)`、`Activity=51`、`Mail=44`、`OpType=310`、`ErrorMsgEnum=455~456`、`11000401~1100040a`、`ManagerHelper` L244 与 `CrossWorldBossConfigValidator`）；<br>2. 源码核实 `CrossWorldBossConfigValidator.java` L160 为 `public static boolean isValidRewardId(int itemId)`，同包 `CrossGuildWarConfigValidator`(L423) 可直接无障碍复用；<br>3. `04_change_impact.json` `behaviorVariants`(L239-243) 已补充 `CrossWorldBoss` 兄弟键（`IDENTICAL_TO_LEGACY`），`excludedWithReason`(L443-444) 表述同步修正。 |
| `[M-01]` | `MAJOR` | **已闭环** | 1. `DC-11`(L525-533) 新增 `@JsonIgnore private transient long nextSettleRetryTime;`、`isRankSettled()`、`canRetryEndSettlement(long now)`，并在 `onStart()`/`afterLoadFromDb()` 归零；<br>2. `DC-14`(L576-597) `onEnd()` 先归零 `strongholdBonusScore` 再重算加分与终榜，持久化成功归零冷却，失败回滚 `rankSettled = false` 并置 `nextSettleRetryTime = DateUtil.currentTimeMillis() + 30_000L`；<br>3. `DC-09`(L480-483) 在 `periodicDirtySave()` 与 `onNewDay()` 补充 `CLOSE_VALUE && !isRankSettled() && canRetryEndSettlement(now)` 邮箱内补偿调用，复用 `CURRENT_MAILBOX_UID` 可重入邮箱机制无死锁、`dirty` 独立无卡死、30 秒冷却防刷屏、归零重算无重复加分。 |
| `[m-01]` | `MINOR` | **已闭环** | 1. `DC-07` 第 4 项(L419) 已强制 `buyCosts != null && buyCosts.length >= cfg.dailyBuyLimit` 且禁止 `100701~100703`；<br>2. `DC-16` 第 4 项(L661) 已增设 `Math.min(playerAct.getDailyBoughtCount(), warCfg.buyCosts.length - 1)` 防御取档；<br>3. `DC-07`(L414) 已补充 `ActivityManager.instance().addReloadConsumer(CrossGuildWarConfigValidator::validateAll)`。 |
| `[m-02]` & `INFO` | `MINOR` / `INFO` | **`DC-14`/`DC-15` 已闭环；`§9.3` 存在残留 `MINOR`** | 1. `DC-14`(L600) 已补充 `sender = this.mailSender != null ? this.mailSender : MailHelper::sendMail` 兜底；<br>2. `DC-15`(L638) 已显式声明 `EMPTY_EVENTS = new EventTypeEnum[0]` 与 `getEventTypes()`；<br>3. `§9.3`(L741-745) 已补充 `getActiveUid` 命中后的 `IdCache.getServerId` 与快照探测自愈流程，但其中清理调用存在 API 签名错误（见下方 `MINOR` 发现 1）。 |

---

### 二、本轮剩余发现（按级别）

**BLOCKER:** 无
**MAJOR:** 无

**MINOR:**

1. **[`.ai-workspace/specs/features/CrossGuildWar/06_design_contract.md` `§9.3`(L744)] `ensureSandboxCrossGuildWar` 引用了不存在的 `IdCache.clearServerId(DistributedObjectType, long)` 静态签名，且缺少 Redis 路由键清理与非空/正数守卫**
   - **源码证据**：
     - 核查 `core/src/main/java/cn/game/core/cache/id/IdCache.java` 全文（L1-194）：`IdCache` 仅提供 `getManager(DistributedObjectType)`(L39-41)、`getServerId(DistributedObjectType, long)`(L49-52)、`generateRedisKey(DistributedObjectType, long)`(L140-143) 等静态方法，**不存在**静态方法 `IdCache.clearServerId(DistributedObjectType, long)`，直接按 `06` L744 编码将编译失败；
     - 核查 `core/src/main/java/cn/game/core/cache/id/GenericDistributedIDManager.java` L135-144：`clearServerId(long objectId)` 与 `invalidateServerId(long objectId)` 均为 `GenericDistributedIDManager` 实例方法，且两者内部均只执行 `serverCache.invalidate(objectId)`（仅清本地 Guava L1 缓存），**不会删除 Redis 中残留的路由键**；
     - 对照宿主正确范式 `CrossActivityService.java` L751-765（`cleanupRouteAndCache`）：需先对 `IdCache.getManager(DistributedObjectType.CROSS_ACTIVITY)` 做非空判空并调用 `idManager.clearServerId(uid)` / `idManager.invalidateServerId(uid)`，再通过 `if (RedisUtil.getRedis() != null)` 调用 `RedisUtil.delete(IdCache.generateRedisKey(DistributedObjectType.CROSS_ACTIVITY, uid))` 删除死路由键；且 L744 中 `removeIfMatch(..., uid)` 与路由清理仅应在 `activeOpt.isPresent()`（即 `uid > 0`）时执行。
   - **修复要求**：实现 `CrossGuildWarModuleAcceptanceSuite#ensureSandboxCrossGuildWar` 时，仅在 `uid > 0` 时清理：
     - `RedisCrossActivityDirectory.getInstance().removeIfMatch(52, "group_9998", uid);`
     - `var idManager = IdCache.getManager(DistributedObjectType.CROSS_ACTIVITY); if (idManager != null) { idManager.clearServerId(uid); idManager.invalidateServerId(uid); }`
     - `if (RedisUtil.getRedis() != null) { RedisUtil.delete(IdCache.generateRedisKey(DistributedObjectType.CROSS_ACTIVITY, uid)); }`

**INFO:**

1. **[`.ai-workspace/specs/features/CrossGuildWar/06_design_contract.md` `DC-09`(L481)、`DC-11`(L513, L525)] 在线补偿预检并发可见性与失败重试单次 DB 写入优化建议**
   - `periodicDirtySave()` 在进入 `runInActivityMailbox` 前于调度线程预读 `warAct.isRankSettled()` 与 `warAct.canRetryEndSettlement(now)`，建议为 `rankSettled` 与 `nextSettleRetryTime` 增加 `volatile`（与 `CrossActivityBase.dirty` 保持一致）以保证无锁预检即时跨线程可见；
   - `DC-09`(L481) 进入邮箱后若 `compensateEndSettlement()` 因 DB 仍不可用再次失败并保持 `!warActInBox.isRankSettled()`，紧随其后的 `if (act.isDirty())` 会紧接着再次调用 `saveActivityToDb(act)` 产生同一次周期内重复 DB 报错日志。实现时可在 `compensateEndSettlement()` 后判断仅当 `!(act instanceof CrossGuildWarActivity war && war.getState() == ActivityState.CLOSE_VALUE && !war.isRankSettled())` 且 `act.isDirty()` 时才执行普通 `saveActivityToDb(act)`（若 `flushActivityInMailbox` 成功则已内部 `clearDirty()`，不会重复落盘）。

---

### 三、专项检查覆盖

| 类别 | 检查项 | 覆盖结论 | 说明 / 证据摘要 |
|---|---|---|---|
| **A 宿主宏观规范** | A1 架构分层与职责边界 | 通过 | 严格遵循 Handler/PlayerActivityBase/CrossActivityBase/ConfigValidator/Store 分层；直接复用 `CrossWorldBossConfigValidator#isValidRewardId` 无重复代码 |
| | A2 存储选型、保存模型与命名规范 | 通过 | Cross 状态存 `t_game_activity(server_id="group_<id>")`；个人状态随 `PlayerData` CBOR+Snappy 原子落盘；`non-final` + 无参构造适配 `JsonUtil` |
| | A3 静态配置、代码生成物与时间/随机源 | 通过 | `DateUtil`、禁 `import static`、`ResourceListener` 三表监听、`buyCosts.length >= dailyBuyLimit` 与 `[AUDIT-EXEMPT]` 边界完整 |
| | A4 缓存/存储键与命名空间规范 | 通过 | 复用 `CROSS_ACTIVITY_ACTIVE_UID`、`CROSS_ACTIVITY_CREATE_LOCK`、`ZONG_MEN_SIMPLE_DATA` 及 `"group_9998"`/`"sandbox_cgw"` 隔离命名 |
| | A5 协议规范（`proto-rules.md`） | 通过 | 已剔除 `CrossGuildWarStrongholdInfo` 静态冗余字段，`strongholdOccupyMinScores` 改 `"cs"`；`DC-04` 92 个顶层及嵌套字段逐行核对无遗漏 |
| | A6 跨模块与多节点/跨服边界 | 通过 | 严守双邮箱零互锁红线：`player.getGuildId()` + `RedisLocalCache` 单向透传，Cross 单邮箱自治记账 + `MailHelper::sendMail` 异步发邮，无 `AsyncUtils.await` |
| | A7 无损扩展（OCP）与基础设施保护 | 通过 | 零改 `core/VirtualServerRegistry` 与 ZK；清晰对齐仓库已有 `CrossWorldBoss` 载体并零冲突共存 |
| **B 设计完整性** | B1 契约条款完整性 | 通过 | `DC-01`~`DC-19`、`DR-01`~`DR-05`、`TW-01`~`TW-06` 均位于顶层列表开头并显式映射 `BR-*`/`EX-*`/`AC-*` |
| | B2 状态清理覆盖 | 通过 | 自然日跨天与换期 `onCrossPeriodChanged` 覆盖全部 9 个持久化字段与 3 个瞬态缓存，`EMPTY_EVENTS` 明确 |
| | B3 边界与异常处理 | 通过 | `onEnd()` 回滚 `nextSettleRetryTime` 30 秒冷却 + `periodicDirtySave()`/`onNewDay()` 在线补偿 + `loadActivitiesFromDb` 重启补偿全链路闭环 |
| | B4 受影响范围明确性 | 通过 | 变更文件、符号、基线现状及保留边界与实际工作区一致 |
| | B5 测试性 | 附 MINOR（见发现 1） | `TW-01`~`TW-06`（含 `TW-04` 30 秒冷却在线补偿验证）完备；`§9.3` 清理失效路由需按 `idManager.clearServerId(uid)` + `RedisUtil.delete` 修正签名 |
| | B6 类型/策略扩展完成度（机器门禁对齐） | 通过 | `DC-19` 8 维表、`04_change_impact.json` 8 维 `lifecycleFacets`、`entryPoints` 与含 `CrossWorldBoss(17)` 的 `behaviorVariants` 全部齐备 |
| **C 设计期缺陷模式** | 快照不自包含 | 通过 | `finalGuildRankList` 与成员贡献表在活动邮箱自包含维护，终榜与发邮零回查 Cross `Guild` |
| | 状态清理遗漏 | 通过 | 全部持久化/瞬态字段（含新增 `nextSettleRetryTime`）均纳入 `onStart`/`afterLoadFromDb`/`onCrossPeriodChanged`/`ensureDailyReset` |
| | 串行域/锁内重操作 | 通过 | `activityUid` 邮箱内仅内存记账与排序（`onEnd` 仅 1 次 `flushActivityInMailbox` + 非阻塞异步投递 `Mail 45`）；Game `hasRed`/`list` 零 Cross RPC |
| | 集群/跨服逻辑未隔离 | 通过 | 分布式锁防重创建、按 `scopeKey="group_<id>"` 分桶、`IdCache` `PointToPoint` 路由、CAS 摘除目录 |
| | 异步时序与重入假设 | 通过 | 仅 Cross 成功后递增 `dailyUsedCount`；买次二次确认后 `delResources`；邮箱可重入锁与兜底发邮器无 NPE/死锁 |
| | 缓存与持久化窗口未声明 | 通过 | 玩家同快照原子落盘；Cross `onEnd()` `saveOrThrow` 落盘失败回滚并设 30 秒冷却，在线周期与重启双路径闭合补偿窗口 |
| | 旧数据兼容与混跑缺失 | 通过 | `non-final` + `@JsonIgnoreProperties(ignoreUnknown=true)` + `afterLoadFromDb()` 集合补空、据点补齐与冷却归零 |
| | 补偿与重试不幂等 | 通过 | `onEnd()` 先清零所有宗门 `strongholdBonusScore` 再重算；`rankSettled` 防重发；路由迁移仅同 `uid` 重试 1 次，换期写拒错打 |

*(注：全部 A1~A7 / B1~B6 / C 八类模式均适用且已完成逐项核查，无标记 `N/A` 条目。)*

---

### 四、结论

- **PASS_WITH_WARNINGS**：第 1 轮全部 2 项 `BLOCKER`、1 项 `MAJOR` 及 `m-01`/`DC-14`/`DC-15` 建议均已有效闭环，核心跨服双邮箱零互锁、协议字段、配置校验、生命周期与在线/离线故障补偿设计完备。当前仅剩 1 项位于 `§9.3` 验收夹具中的局部 API 签名 `MINOR`（`IdCache.clearServerId(DistributedObjectType, long)` 应为 `idManager.clearServerId(uid)` + `RedisUtil.delete(IdCache.generateRedisKey(...))`）与 1 项 `INFO` 优化建议，按 `design-reviewer/SKILL.md` 不阻断进入人工确认（实现阶段一并按修复要求落地即可）。

---

### 五、独立派发证据

- `subagent_type`: `design-reviewer`
- `conversation_id`: `c6488fa0-9c79-4f11-b4ed-83a693c7054a`（由主控会话 `8c56d650-da09-4492-9db9-e00afafe46f5` 独立上下文派发）
- `transcript`: `E:/AntigravityProfiles/pro1/.gemini/antigravity/brain/c6488fa0-9c79-4f11-b4ed-83a693c7054a/.system_generated/logs/transcript.jsonl`
- `target_file`: `.ai-workspace/specs/features/CrossGuildWar/06_design_contract.md`
- `target_sha256`: `9124e3a0fa90c9a582c6ac979740ab5bd3430f097df8351be32fce96532004ee`
- `verdict`: **`PASS_WITH_WARNINGS`** — 无 `BLOCKER`/`MAJOR`，可提交人工确认。
