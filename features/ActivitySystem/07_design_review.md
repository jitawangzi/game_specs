## 设计方案审查结论

审查对象：.ai-workspace/specs/features/ActivitySystem/06_design_contract.md
审查对象 sha256：ddebf22922050aecd434b5cd338cd2aca472a22b2d2180c8891ae12935514a82
审查轮次：第 2 轮
审查状态：PASS_WITH_WARNINGS

> 第 1 轮全部 **5 项 `BLOCKER`**、**5 项 `MAJOR`** 与 **6 项 `MINOR`** 均已在更新后的 `06_design_contract.md` 与 `04_change_impact.json` 中闭环修正，未引入新的 `BLOCKER` 或 `MAJOR` 缺陷；仅余 1 项符号命名精确性提示（`MINOR`）及 2 项实现/测试期注意事项（`INFO`）。按门禁规则判定 **`PASS_WITH_WARNINGS`**，可正式交付人工确认。

---

### 第 1 轮发现复核闭环清单

| 轮次编号与级别 | 第 1 轮问题摘要 | 第 2 轮核验定位（`06_design_contract.md` / `04_change_impact.json`） | 状态 |
|---|---|---|---|
| R1-B1 `BLOCKER` | `GameActivityMapper.xml#selectListByScopeAndConfig` 误用 `BaseResultMap` 丢 `params` 列 | `06`:238-246、284；`04`:253、407 已改为 `resultMap="ResultMapWithBLOBs"` 且含 `Base_Column_List` + `Blob_Column_List` | 已闭环 |
| R1-B2 `BLOCKER` | `CrossGlobalActivityManager` 按 `configId` 存储/调度导致同配置多服冲突 | `06`:144-149；`04`:121-124、244-247、460 已强制主容器 `activitiesByUid`、`scopeIndex`、`endTasksByUid`/`destroyTasksByUid` 按 `activityUid` 键隔离并覆写延迟任务进邮箱 | 已闭环 |
| R1-B3 `BLOCKER` | `t_game_activity` 唯一索引与 `insertOrUpdate` 碰撞不改 `id` 致主键裂脑 | `06`:20、188-194、284、292；`04`:203、422、460 已明确唯一索引下遇过期/`NONE` 残余旧行必须先按 `oldEntity.getId()` 清目录、清路由与 `deleteByPrimaryKey` 删行再写 `newUid` | 已闭环 |
| R1-B4 `BLOCKER` | `ServerContext` 缺 `LeaderStateListener`、虚构 `onBecomeLeader`、启停漏检与 `04` 缺失 | `06`:180-183、255；`04`:9、65-67、178、194、387 已纳入 `ServerContext.java`，采用真实方法 `LeaderStateListener#onLeaderChanged(boolean)` 与注册后立即探测 `isLeader()` 机制 | 已闭环 |
| R1-B5 `BLOCKER` | 调用不存在的 `ServerContext#getValidServerList()` | `06`:129；`04`:387 已修正为 `ServerHelper.getServerOpenMap()`（含 `ValidServerService == null` 降级） | 已闭环 |
| R1-M1 `MAJOR` | `CrossActivityServiceImpl` Spring 单例装配与 `ServerHelper` 接口调 `ClassHelper` 抛异常 | `06`:199、207-211；`04`:135-136、417、470 已对齐 `GuildService` `INSTANCE` + `@Bean` 模式，并禁止 `ClassHelper.getSingletonInstance(CrossActivityServiceInterface.class)` | 已闭环 |
| R1-M2 `MAJOR` | 同 `uid` 故障转移 `activeUid == oldUid` 误判与 Game 侧 `DistributedIDManager` 安全边界 | `06`:176-177、268-271；`04`:130-133、214-215、422 已补充同 `uid` 迁移时调用 `invalidateLocalCache(oldUid)` 重查路由，及 Game 侧只读安全返回 | 已闭环 |
| R1-M3 `MAJOR` | `LuaScriptUtil` 延迟加载 `sha1 == null` 与 Redisson `StringCodec.INSTANCE` 不一致 | `06`:169-170、282；`04`:151-153、208-209、407 已明确 `loadScript` 返回 `null` + 执行期 `scriptLoad` 兜底及读写与 Lua 统一显式使用 `StringCodec.INSTANCE` | 已闭环 |
| R1-M4 `MAJOR` | Cross 延迟定时任务、批量重载与 `ServerEventBus` 绕过 `activityUid` 邮箱 | `06`:142、149、214-220、248；`04`:226-227、475 已封堵全部 5 类写入口进 `runInActivityMailbox` 并禁 `CrossActivityBase` 在总线线程直接改状态 | 已闭环 |
| R1-M5 `MAJOR` | `ensureCrossActivityBinding` 触发时机、`list` 跨服来源模糊、及 `newActivity`/`calcDestroyTime` 签名错误 | `06`:28、77、82、87、91-106、260-263 已修正为 `createActivity(ActivityConfig)`、`calcServerOpenDayDestroyTime(config, serverId)`、明确 `list()` 三源严禁跨服 RPC 广播、明确登录/查询/`bypassPriorQuery` 写前 3 类绑定触发 | 已闭环 |
| R1-m1 `MINOR` | `GuildWarActivity`/`ChapterDungeonActivity` 伪目标误列 | `06`:41；`04`:514-516 已移出改动清单并归入 `excludedWithReason` | 已闭环 |
| R1-m2 `MINOR` | `AccumulatedRechargeTotalDay` 原生时钟漏收口与 `ValidServerService` 测试边界 | `06`:52、315；`04`:33、103-104、190、329、506-508 已补齐 | 已闭环 |
| R1-m3 `MINOR` | `isServerOnly` 判空、复用 `ActivityTypeEnum.getNullable`、老存档 `ID=42` 剔除及玩家跨天策略 | `06`:57、97-106、109、113-114 已全部采用 `getNullable` 空安全、`iterator.remove()` 剔除 `ID=42` 并声明 `NewDay` 沿用 `IDENTICAL_TO_LEGACY` | 已闭环 |
| R1-m4 `MINOR` | Redis Key 前缀大小写与 `CacheType#key` 实现不一致 | `06`:156-158、281-283；`04`:262、268、274 已统一为全大写 `CROSS_ACTIVITY_*` | 已闭环 |
| R1-m5 `MINOR` | 分布式创建锁 wait/lease 参数及批处理单实例异常隔离缺失 | `06`:187、220、283 已补充 `LockUtil.tryLockSync` 参数 `3s / 15s` 与单 `uid` `try/catch + log.error` 隔离 | 已闭环 |
| R1-m6 `MINOR` | `04.entryPoints` 补全、`06` `BR-*/AC-*` 编号对齐及 Lua 单测模块路径提示 | `06`:13-108、314-322；`04`:155-185 已完整对齐 `01_server_rules.md` 编号并补全所有既有 `ActivityHandler` / `PayType` / Cross 生命周期入口 | 已闭环 |

---

### 发现（按级别）

BLOCKER:
- 无。

MAJOR:
- 无。

MINOR:
- [DC-14, DC-16 / `.ai-workspace/specs/features/ActivitySystem/06_design_contract.md:182-183, 255` & `04_change_impact.json:67, 194`] `ServerContext` 既有的选主方法名为 `startLeaderTask()` 而非 `initLeader()`，且 `CrossServer#start()` 前期已启动 `LeaderLatch`。
  - **源码证据**：`core/src/main/java/cn/game/core/base/ServerContext.java:116, 266` 中实际方法名为 `private void startLeaderTask()`（由 `ServerContext.getInstance().init(...)` 在 `game/src/main/java/cn/game/games/net/cross/CrossServer.java:77` 调用）；`CrossServer#initLeaderTask()`（`CrossServer.java:99, 162-167`）本身已负责判断 `isLeader()` 并触发 `loadCrossDistributedObject()`。
  - **实现注意（非阻塞）**：实现时直接修改既有 `ServerContext#startLeaderTask()` 回调 `leaderStateListeners`；在 `CrossServer#initLeaderTask()` 注册 `addLeaderStateListener` 后立即检测 `ServerContext.getInstance().isLeader()` 并兼顾 `loadCrossDistributedObject()` 与 `CrossActivityService.getInstance().onLeaderScheduleCheck()`；同步注意 `CrossGlobalActivityManager` 对外暴露的 `list()`/`end(int)`/`destroy(int)` 方法以 `activitiesByUid` 为准或显式禁用按 `configId` 裸操作。

INFO:
- [DC-15 / `.ai-workspace/specs/features/ActivitySystem/06_design_contract.md:199`] Spring Bean 防歧义与 `CrossActivityServiceImpl` 扫描校验：实现时在 `@Bean` 上标注 `@Primary` 并核对 Apollo Spring 扫描包，避免与 `@Component` 产生双 Bean 歧义。
- [TW-05 / `.ai-workspace/specs/features/ActivitySystem/06_design_contract.md:318-321`] `GenericDistributedIDManager` 双区间路由缓存覆盖提醒：对 `< 900_000_000_000L` 真实 `GenericDistributedIDManager` 实例补充一次 `invalidateLocalCache` 路径检查可进一步提升确定性。

---

### 专项检查覆盖

- **A 宏观规范守门**：`A1/A1.1` PASS、`A2` PASS、`A4` PASS、`A5` PASS、`A6` N/A（零协议修改）、`A7` PASS、`A8` PASS。
- **B 设计完整性自检**：`B1~B6` 全部 PASS（`04_change_impact.json` 通过 Schema 校验，完整覆盖 14 个 `ActivityTypeEnum` + 2 类 Cross 活动变体、8 生命周期切面、4 条 `legacyPaths`、7 条 `invariants` 与 10 条 `requiredRegressionCases`）。
- **C 已知设计期缺陷模式对照**：8 项缺陷模式逐一复核均已避坑闭环。

---

### 结论

**`PASS_WITH_WARNINGS`**：第 1 轮全部 `BLOCKER` 与 `MAJOR` 发现均已彻底闭环修复，第 2 轮无阻塞项，仅剩 1 项低风险命名提示（`MINOR`）与 2 项实现/测试参考建议（`INFO`）。按流程门禁规则，方案**已通过机器闭环审查，可正式提交人工确认**。

---

### 独立派发证据
- `subagent_type`：`design-reviewer`（独立只读研究与设计审查子 Agent）
- `subagent session/run id`：`e15125a8-ecce-4f1e-a669-f1b7c2e19fa3`
- `transcript`：`C:\Users\jitaw\AntigravityProfiles\pro1\.gemini\antigravity\brain\e15125a8-ecce-4f1e-a669-f1b7c2e19fa3\.system_generated\logs\transcript.jsonl`
