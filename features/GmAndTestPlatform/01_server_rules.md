# 服务端业务与平台规则：`GmAndTestPlatform`（批次 A：`gm-test-platform-v1` + 批次 B：`gm-test-platform-b`）

> **功能演进与当前任务定位**：
> - **批次 A（`gm-test-platform-v1`，已完成）**：交付纯服务端底层契约与白盒协议底座——注解自描述 GM 内核、`RunMode` 安全矩阵与 `0x77` 薄转发、统一配置表查询 `config.*`、协议目录 `proto.catalog`、只读状态观测 `gm.inspect`、`0x6f` 结构化测试协议（含 Trace 关联字段预留）、以及 `simulationclient` 最小调用辅助与 Schema 元测试。
> - **批次 B（`gm-test-platform-b`，当前任务）**：在批次 A 底座之上交付 **跨平台 JVM 虚拟时钟（`DateUtil` / `WeekSequenceUtils` / `MonthSequenceUtils` 统一偏移、非生产本地持久化、倒退门禁与跨天/跨周/跨月一站式结算）** 与 **`GameServer` 纯前端 JSON 驱动 Web 控制台（基于 `vertx-web`，与 `0x6f` 共享同一套 `GmDispatcher` / `ConfigQueryService` / `ProtoCatalogService` / `PlayerInspectService`，支持 Schema 自动表单、磁盘面板热重载与生产态安全裁剪）**。
> - **后续分期边界**：请求 Trace（资源流水 + ERROR 采集）、默认反射重置、非生产快照冷重载、可控随机 `gm.rng` 与生产 `OPS_REPAIR` 修数归入后续 **批次 C**；独立 `Test Agent` / AI 自动写用例与执行体系整体延后。
> - **兼容声明**：当前工程暂未运行于生产环境，优先采用简洁干净的新方案；保留 `runtime-verification.md` 依赖的 `runtimeIdentity <nonce>` 探针（端口 `17011`、路径 `/runtime-identity`）与既有测试基础入口。

---

## 1. 业务需求（BR-*）

### BR-01 基于 `RunMode` 的安全基线、动作分级与统一调度入口（批次 A 基线）
1. 延续 [`ServerContext`](core/src/main/java/cn/game/core/base/ServerContext.java) 未配置时默认 `RunMode.PRODUCTION` 的安全基线，依据 `ServerContext.getRunMode()` 区分运行策略：
   - **`RunMode.PRODUCTION`（生产模式）**：
     - 启动期不向外部暴露注册任何 `DEV_TEST_ONLY` 动作，且调度入口执行二次硬校验拒绝；
     - 硬禁用 `0x6f` 模块非生产测试协议；
     - `0x77` 协议入口继续严格校验 `player.getData().getIsGm()`，仅开放 `OPS_SAFE`（及后续批次 C 接入的 `OPS_REPAIR`）。
   - **非生产模式（`DEV`、`TEST`、`CHECK`、`PRESSURE`）**：
     - 允许任意账号、任意来源 IP 执行 GM 命令与调用 `0x6f` 测试协议（跳过 `isGm` 与 IP 白名单拦截）；
     - 开放 `DEV_TEST_ONLY`、`OPS_SAFE`、`OPS_REPAIR` 全部动作层级；
     - 预留可选配置开关 `gm.http.requireAuth`（默认非生产 `false`，供批次 B 外网测试环境按需强制开启鉴权）。
2. 所有 GM 动作显式声明三级安全等级（`GmSecurityTier`）：
   - `DEV_TEST_ONLY`：测试辅助、时钟/重置/快照/自由诊断等非生产能力；
   - `OPS_SAFE`：只读玩家态与基础信息排查（如 `gm.inspect`、查询/合法运维指令）；
   - `OPS_REPAIR`：面向生产脏数据修复的具名动作等级（在批次 A 建立元数据与权限分级模型，具体修数动作与热更新闭环由批次 C 实现）。
3. **兼容收敛 `0x77`（[`GmHandler`](game/src/main/java/cn/game/games/net/game/gm/GmHandler.java)）**：保留既有 `0x77` 协议定义与入口不破坏潜在运维对接，但不再在 `0x77` 新增独立命令；`GmHandler` 中文本/通用 GM 指令改为**薄转发**至统一 `GmDispatcher` 执行同一套安全校验与玩家线程调度。

### BR-02 注解驱动的自描述 GM Schema 内核与 `-parameters` 契约（批次 A 基线）
1. 重构 `GmRegistry` 与 `AbstractGm` 体系，建立按模块分组的注解式声明机制（模块分组注解、动作注解、参数注解），结合编译参数 `-parameters` 自动捕获真实参数名以减少样板注解。
2. 动作与参数元数据必须结构化描述：
   - 动作级：模块分组 `group`、唯一动作名 `action`、中文摘要与说明 `description`、安全等级 `tier`、副作用标记 `sideEffects`、幂等标记 `idempotent`、以及可选示例 `example`；
   - 参数级：参数名 `name`、语义类型 `type`（`int`/`long`/`double`/`boolean`/`string`/`json`/`enum`）、是否必填 `required`、默认值 `defaultValue`、关联配置表 `ref`（如 `Shop`）、枚举候选值 `options` 与说明 `description`。
3. 服务端启动完成及后续扩展类刷新时构建完整的机器可读 **GM Schema 目录（JSON）**，目录必须携带 **`schemaVersion`** 字段并按当前 `RunMode` 自动裁剪不可用动作。
4. 统一执行器同时支持：
   - **动作名 + 命名参数 JSON**（供结构化协议、Web 控制台与测试 AI 使用）；
   - **带引号分词的文本快捷命令**（如 `time set "2026-05-01 04:59:55"`），彻底取代简单 `cmd.split(" ")`。
5. 所有 GM 动作统一返回结构化 **`GmResult`**，核心字段稳定包含：`schemaVersion`、`ok`、`errorCode`、`summary`、`warnings`（告警列表）、`data`（结构化载荷）、`traceId`、`elapsedMs`，并预留 `dryRun` 与 `diff` 字段供后续批次使用。
6. 清理 `TestHandler` 中闲置的 `1280` 线程池与 `MiscGm` 中硬编码本地路径及阻塞等待等历史遗留代码；凡涉及读取或修改玩家数据的 GM 动作，统一调度进目标玩家的 `Processor`（`IdVirtualThreadProcessor`）虚拟线程队列并遵循 `PlayerWriteGuard` 约束。
7. 新增 **GM Schema 元数据完备性检验（元测试）**：校验所有注册于新内核下的 GM 动作都具备完整非空的分组、说明、安全等级与可解析参数定义。

### BR-03 统一配置表协议查询（`config.*`，批次 A 基线）
1. 基于工程内统一注册于 [`WatchServiceManager`](util/src/main/java/cn/game/util/file/WatchServiceManager.java) 的配置管理器（`XxxManager` extends `ResourceListener`），通过反射通用接入全部静态配置表，**无需为每张表手写查询代码**。
2. 提供统一内建动作与协议能力（在非生产开放、生产模式下按 `OPS_SAFE` 权限受控）：
   - `config.tables`：列出全部已加载配置表名称、条数及核心主键/索引摘要；
   - `config.list`：按表名查询配置行，支持统一分页（`page`、`pageSize`，默认及上限受控）与字段精确过滤/关键词筛选（`filter`）；
   - `config.get`：按表名与整数 ID（或主索引）精准获取单行完整配置 JSON。
3. 制定**全表一致的 JSON 序列化契约**：返回结果带 `schemaVersion`、`table`、`total`、`page`、`pageSize`、`rows`；对配表常见的 `int[]`、`int[][]`、`Map` 等嵌套字段采用统一稳定的 JSON 数组/对象输出格式，避免不同配置表导出格式各异。

### BR-04 协议目录与错误码自描述（`proto.catalog`，批次 A 基线）
1. 基于 [`PbProtocol`](protocol/src/main/java/cn/game/protocol/protobuf/PbProtocol.java) 映射表、[`BaseHandler`](core/src/main/java/cn/game/core/net/socket/handler/BaseHandler.java) 实际注册的业务处理器（`CMD_INVOKERS`）、Protobuf Runtime Descriptor 以及 [`ErrorMsgEnum`](protocol/src/main/java/cn/game/protocol/manual/ErrorMsgEnum.java)，在启动期生成带 **`schemaVersion`** 的全服**协议目录（`proto.catalog`）**。
2. 协议目录输出包含：
   - **业务协议清单**：按高 8 位模块 ID 分组，列出所有已注册 `Request`、自动配对的 `Response`（`Request + 1 = Response`）及同模块 `Push` 的消息名、十六进制/十进制协议号、来源说明注释，以及基于 Descriptor 生成的请求/响应 JSON Schema；
   - **全局错误码字典**：导出 `ErrorMsgEnum` 全部枚举项的 `id`、`name`、`desc` 及断线标记（`disconnect`），使 Web 协议调试台与外部测试 AI 能直接按 JSON Schema 构包并理解服务端错误语义。

### BR-05 `gm.inspect` 只读白盒玩家态观测（批次 A 基线）
1. 在 [`BasePlayerModule`](game/src/main/java/cn/game/games/core/BasePlayerModule.java) 新增标准化白盒观测契约方法 `inspectState()`：
   - 默认实现序列化当前模块核心持久化状态（或通过配置排除超大静态引用）；
   - 使用独立数据库分表的特殊模块（如 `alwaysStoreDataInStandaloneTable() == true`）可覆写该方法补充独立分表关键摘要数据。
2. 提供内建只读动作 **`gm.inspect`**（安全等级 **`OPS_SAFE`**）：
   - 支持参数 `playerId`（必填或取当前会话玩家）、`modules`（可选模块名列表，为空则返回摘要或指定模块集）及预留扩展参数 `scope`（本期实现 `player`，接口层兼容预留 `global`）；
   - 在目标玩家虚拟线程队列内以只读方式采集并返回真实服务端内存状态 JSON。

### BR-06 `0x6f` 结构化测试通信协议与 Trace 关联字段预留（批次 A 基线）
1. 在 [TestMsg.proto](protocol/src/main/proto/TestMsg.proto) 中严格遵循 [proto-rules.md](.ai-workspace/context/proto-rules.md)（`Request + 1 = Response`、`0x6f` 模块号段分配及 `protocol.bat` 编译生成）新增结构化测试控制与观测协议：
   - 获取 GM Schema 目录（支持返回裁剪后的 JSON 与 `schemaVersion`）；
   - 执行结构化 GM 命令（传入 `action` + 命名参数 JSON 与可选 `targetPlayerId`，返回完整 `GmResult` JSON）；
   - 查询游戏配置表（`config.tables` / `config.list` / `config.get` 结构化交互）；
   - 获取协议与错误码目录（`proto.catalog`）；
   - 白盒观测玩家状态（`gm.inspect`）。
2. **Trace 关联契约预留（对接后续批次 C）**：在 `0x6f` 结构化响应包装与内部测试请求上下文中统一预留 **`playerId`、`msgId`、`msgName`、`seq`、`timestampMs`、`traceId`** 关联元数据，保证后续接入“业务请求 Trace + 资源流水 + ERROR 日志捕获”时无需破坏本批次已发布的 `0x6f` 契约。
3. 保留 `TestGmCmdRequest_6f000001` / `TestGmCmdResponse_6f000002` 对 `runtimeIdentity <nonce>` 探针及带引号快捷命令文本的正常处理，并在 `debugInfo` 中回传结构化 `GmResult` JSON。

### BR-07 `simulationclient` 最小辅助调用入口（批次 A 基线）
1. 暂不启动独立 `Test Agent` 服务与完整测试框架改造，仅在 [`ServerTestContext`](simulationclient/src/main/java/cn/game/simulation/client/ServerTestContext.java)（或公共客户端会话工具）提供一个轻量的通用协议辅助方法 `gm(action, jsonArgs) -> GmResult`（底层走真实 WS `0x6f` 结构化请求）。
2. 该最小辅助方法既作为端到端协议验收的直接驱动入口，也让后续人工与 AI 业务开发无需再为每个新功能手写特化测试收发代码。

---

### BR-08 跨平台 JVM 虚拟时钟内核（`DateUtil` + `WeekSequenceUtils` + `MonthSequenceUtils` 统一偏移与持久化，批次 B 新增）
1. **统一时间偏移底座**：在 [`DateUtil`](util/src/main/java/cn/game/util/DateUtil.java) 中引入线程安全的虚拟时间毫秒偏移量（`offsetMillis`，默认 `0L`），提供标准虚拟当前时间访问入口：
   - `DateUtil.currentTimeMillis()`：`System.currentTimeMillis() + offsetMillis`
   - `DateUtil.currentTimeSeconds()`：`DateUtil.currentTimeMillis() / 1000`
   - `DateUtil.nowDateTime()`：基于 `DateUtil.currentTimeMillis()` 与系统默认时区构造 `LocalDateTime`
   - `DateUtil.nowDate()`：基于 `DateUtil.nowDateTime().toLocalDate()` 构造 `LocalDate`
   - `DateUtil.nowTime()`：基于 `DateUtil.nowDateTime().toLocalTime()` 构造 `LocalTime`
   - `DateUtil.nowDateObj()`：`new Date(DateUtil.currentTimeMillis())`
   - 偏移管理方法：`getTimeOffsetMillis()`、`setTimeOffsetMillis(long)`、`addTimeOffsetMillis(long)`、`resetTimeOffset()`。
2. **全量收敛工具类直调系统时钟**：
   - 将 [`DateUtil`](util/src/main/java/cn/game/util/DateUtil.java) 内部所有无参获取当前时间的辅助方法（`getStringDate()`、`nextDayStartTime(int)`、`nextDayStartTimeSecond(int)`、`getDayTimeBySet(int,int,int)`、`getDayCustom()`、`getDay()`、`addWeekBeginTimer(int)`、`nowDateStr()`、`between(Date,Date)`、`nowTimeStr()`、`diffDays(long)`、`diff(long,ChronoUnit)`、`getDayHourTimestamp(int)`、`diffDays(String)`、`currentTimeSeconds()`、`currentTimeMillis()`）全部收敛至上述虚拟时钟入口，消除裸调 `System.currentTimeMillis()` / `LocalDateTime.now()` / `LocalDate.now()` / `LocalTime.now()` / `new Date()`；
   - 将 [`WeekSequenceUtils`](util/src/main/java/cn/game/util/WeekSequenceUtils.java)（`getCurrentWeekIndex()`、`isSameWeekWithNow()`、`isCrossWeekWithNow()`、`diffWeeksWithNow()`）与 [`MonthSequenceUtils`](util/src/main/java/cn/game/util/MonthSequenceUtils.java)（`getCurrentMonthIndex()`、`isSameMonthWithNow()`、`isCrossMonthWithNow()`、`diffMonthsWithNow()`）中的 `LocalDate.now()` 全部替换为 `DateUtil.nowDate()`；
   - 将 [`GuildManager`](game/src/main/java/cn/game/games/net/cross/guild/GuildManager.java) 的跨天检测与保存时间戳（`lastCrossDayTimer`、`timeCrossCheck()`）切换为 `DateUtil.currentTimeMillis()`，使跨服公会跨天检测同样感知虚拟时钟。
3. **非生产本地文件持久化与启动恢复**：
   - 在非生产模式（`!RunMode.PRODUCTION`）下，提供 `VirtualClockService` 将虚拟时钟偏移量 `offsetMillis` 持久化至本地状态文件（路径可通过 `-Dgm.clock.stateFile` 配置，默认使用工作区相对路径 `logs/virtual-clock.properties`），并在 `GameServer` 启动或首次访问时自动加载恢复，防止测试人员快进时间后重启 `GameServer` 引发灾难性的“时间大幅倒流”；
   - 在 `RunMode.PRODUCTION` 下，启动期绝不读取任何本地偏移文件，`DateUtil.getTimeOffsetMillis()` 恒为 `0L`。
4. **重启/登录历史时间超前告警**：
   - 当服务启动加载或玩家登录刷新（`PlayerHelper.refreshDay`）检测到玩家存档记录的 `refreshDay` 大于当前虚拟时钟计算的 `DateUtil.getDay()`（说明曾发生快进后未恢复或时钟回退），输出明确的 `WARN` 日志告警，提示当前玩家进度超前于当前虚拟日期。

### BR-09 全局定时任务影响边界清单与跨天/跨周/跨月显式结算动作（批次 B 新增）
1. **定时任务受影响 vs 不受影响清晰边界**：由于 JVM/Spring/Quartz 调度器底层线程等待基于操作系统物理时钟或单调时钟，单独修改 `DateUtil` 偏移不会让 Quartz/Spring Cron 线程立即唤醒。必须在规格与 `time.status` 输出中明确区分两类任务，并通过显式 GM 动作提供一站式触发：

| 类别 | 组件 / 任务 | 时间源机制 | 修改 `DateUtil` 虚拟时钟后的行为与结算方式 |
|---|---|---|---|
| **自动感知虚拟时钟** | 玩家跨天/5点/周/月刷新（`PlayerHelper.refresh` / `refreshDay` / `refreshFiveDay` / `refreshWeek` / `refreshMonth`） | `DateUtil.getDay()` / `getDayHourTimestamp(5)` / `getWeek()` / `getMonth()` | 玩家登录或调用 `time.*` / `newday` / `gamenewday` 时直接按虚拟时间计算跨天/周/月 |
| **自动感知虚拟时钟** | 业务模块冷却、签到、周/月序号（`WeekSequenceUtils` / `MonthSequenceUtils`）、战斗体力自然恢复（`BattleModule.updateStoreStaminas`） | `DateUtil.*` | 每次业务请求或 `SystemTimeChange` 事件时立即按新虚拟时间生效 |
| **自动感知虚拟时钟** | 跨服公会每秒跨天检查（`GuildManager.timeCrossCheck`） | `SchedulerService` 1s 轮询 + `DateUtil.currentTimeMillis()` / `DateUtil.isSameDay` | 虚拟时钟跨过凌晨 5 点边界后 1 秒内自动触发公会 `CROSS_DAY` 事件 |
| **物理时钟驱动（由 GM 动作联动触发）** | Quartz `NewDayJob`（`1 0 0 * * ?`）与 `StoreStaminaJob`（`0 0 6,12,18,21 * * ?`） | `QuartzInitializer` 基于 `System.currentTimeMillis()` | 不随虚拟偏移自动唤醒；由 `time.offset`/`time.set`/`time` 检测到跨天时主动联动执行在线玩家刷新与 `ServerEventTypeEnum.NewDay` / `SystemTimeChange` |
| **物理时钟驱动（由 GM 动作联动触发）** | Spring `@Scheduled` `ScheduleJob.newWeek`（周一0点）与 `newMonth`（每月1日0点） | Spring Cron 基于物理时钟 | 不随虚拟偏移自动唤醒；由 `time.offset`/`time.set`/`time` 检测到跨周/跨月时主动触发 `ServerEventTypeEnum.NewWeek` / `NewMonth` 及玩家周/月事件 |
| **物理时钟驱动（保持物理时钟不变）** | `GameServer.kickClientsAfterChangeTime()`（1s 检测物理时钟跳变 > 1h 踢下线） | `System.currentTimeMillis()` | **保持物理时钟检测不变**，避免虚拟调时误踢全部在线客户端；是否踢下线交由 `time.*` 的 `kickClients` 参数（默认 `false`）显式控制 |
| **物理时钟驱动（保持物理时钟不变）** | `ActivityStateManager` 定时队列 / `ValidServerService` 开服定时器 | 启动期按配置计算的延时任务 | 可通过 `time.*` 触发 `SystemTimeChange` / `NewDay` 刷新活动天数，或使用活动/服务器专属指令检查 |

2. **跨平台虚拟时钟 GM 动作集（全部标记为 `DEV_TEST_ONLY`、`scope = GLOBAL`）**：
   - **`time.status`**：查询当前虚拟时钟状态，返回 `physicalTime`、`virtualTime`、`offsetMillis`、`offsetHuman`、`day`（`DateUtil.getDay()`）、`customDay`（5点边界日）、`week`、`month`、`persistedFile` 状态及定时任务联动说明；
   - **`time.offset`**：按偏移量调整虚拟时间（支持参数 `offset` 如 `"+1d"`、`"+2h30m"`、`"-30m"` 或毫秒数，可选 `allowBackward` 默认 `false`，可选 `kickClients` 默认 `false`）；
   - **`time.set`**：将虚拟时间设置为指定目标时间字符串（`targetTime` 格式 `"yyyy-MM-dd HH:mm:ss"`，可选 `allowBackward` 默认 `false`，可选 `kickClients` 默认 `false`）；
   - **`time.reset`**：将虚拟时钟偏移归零恢复至物理时间（可选 `allowBackward` 默认 `false`——若当前偏移为正数即虚拟时间在未来，归零属于时间倒退，同样受 `allowBackward` 保护；可选 `kickClients` 默认 `false`）；
   - **兼容保留 `time` 动作（[`PlayerGm.time`](game/src/main/java/cn/game/games/net/game/gm/command/PlayerGm.java)）**：将原有调用 Linux root `LinuxTimeShift.main` 改造成直接委托 `VirtualClockService` 执行 `set`/`add`/`sub`/`restore`/`status`（彻底摆脱 Linux root / `CAP_SYS_TIME` 依赖，在 Windows/macOS/Linux 本地开发机直接可用），并支持可选参数 `allowBackward`（默认 `false`）与 `kickClients`（默认 `false`）。
3. **一站式跨周期结算闭环**：
   - 当 `time.offset`、`time.set`、`time.reset` 或 `time` 引起虚拟时间前进并跨越日期（`DateUtil.getDay()` 或自然日）、周（`DateUtil.getWeek()`）、月（`DateUtil.getMonth()`）边界时，在目标玩家虚拟线程（`PlayerHelper.addTask` / `PlayerWriteGuard`）内有序更新在线玩家 `offlineTime`、执行 `PlayerHelper.refresh(player)`、触发 `EventTypeEnum.SystemTimeChange` 与对应 `NewDay`/`NewWeek`/`NewMonth` 事件，并向全局广播 `ServerEventTypeEnum.SystemTimeChange` 及对应 `NewDay`/`NewWeek`/`NewMonth`；
   - `kickClients` 默认 `false`：跨天时向在线客户端推送 `PlayerResetPush_01100016` 而不強制断开连接；当显式传入 `kickClients=true` 时，调用 `GameClientManager.getInstance().logoutAll(LogoutType.TimeChange)`。

### BR-10 `GameServer` 内建纯前端 JSON 驱动 Web 控制台（`vertx-web` 架构与 API 契约，批次 B 新增）
1. **内建 HTTP 服务与端口隔离**：
   - 在 `game` 模块引入 `io.vertx:vertx-web`（复用父 POM 已管理的 Vert.x 版本），于 `GameServer` 启动流程中部署 `GmWebConsoleServer`（或 Verticle）；
   - 支持配置项 `gm.http.enabled`（默认 `true`）、`gm.http.port`（默认 `18080`）、`gm.http.host`（非生产默认 `0.0.0.0`，生产强制收敛见 BR-11）；
   - **严禁占用 `17011` 端口或覆盖 `/runtime-identity` 路径**，确保与 [`RuntimeIdentity`](game/src/main/java/cn/game/games/core/runtime/RuntimeIdentity.java) 完全隔离。
2. **前端零业务逻辑（100% 复用批次 A 内核服务）**：
   - Web 控制台后端不另写任何独立 GM 业务分支，所有能力通过标准 JSON HTTP 接口直接调用批次 A 已交付的 `GmDispatcher`、`GmRegistry`、`ConfigQueryService`、`ProtoCatalogService`、`PlayerInspectService` 与本批次的 `VirtualClockService`：
     - `GET /gm-console/api/bootstrap`：返回服务端运行摘要（`serverId`、`runMode`、`requireAuth`、`virtualClock` 状态）以及按当前 `RunMode` 过滤后的 `gm.schema` 目录与可用自定义面板列表；
     - `POST /gm-console/api/execute`：接收 JSON 请求体 `{"action": "...", "playerId": 0, "args": {...}, "cmd": "..."}`，支持结构化 `action + args` 或快捷文本命令 `cmd`，经 `GmDispatcher` 统一鉴权与调度后返回标准 `GmResult` JSON；
     - `GET /gm-console/api/panels`：返回当前环境可用自定义面板元数据列表；
     - `GET /gm-console` 及 `/gm-console/*`：提供单页 Web 控制台前端静态资源。
3. **Web 控制台核心交互能力**：
   - **Schema 自动表单工作台**：根据 `/gm-console/api/bootstrap` 返回的 `gm.schema` 按模块分组渲染动作列表，自动根据参数 `type`、`required`、`defaultValue`、`options`、`ref` 生成输入控件，支持一键填充 `example`、目标 `playerId` 顶部全局绑定，以及带引号快捷命令行输入；
   - **虚拟时钟控制栏**：顶部实时展示服务端物理时间、当前虚拟时间、偏移量，提供快捷偏移（`+1h`、`+1d`、`+7d`、指定日期时间、重置归零）以及 `allowBackward` / `kickClients` 勾选开关；
   - **内置专项视图面板**：集成玩家白盒状态观测器（调用 `gm.inspect`）、静态配置表浏览器（调用 `config.tables` / `config.list` / `config.get`）、协议与错误码字典查阅器（调用 `proto.catalog`），统一展示结构化 `GmResult`、耗时与 `warnings`。

### BR-11 Web 控制台磁盘面板热重载与生产态安全隔离（批次 B 新增）
1. **非生产环境自定义 HTML 面板磁盘热重载**：
   - 在非生产模式（`DEV`、`TEST`、`CHECK`、`PRESSURE`）下，支持从可配置磁盘目录（默认工作区相对路径 `gm-console/panels/` 或类路径回退）动态扫描并读取 `*.html` 面板片段；
   - 每次请求 `/gm-console/api/panels` 与 `/gm-console/panels/<name>.html` 直接读取最新磁盘文件（禁用静态缓存），研发修改本地 HTML/JS 后**刷新浏览器即可立即生效，无需重启 `GameServer`**；
   - 预置至少 1 个示例自定义面板（如 `quick-test-panel.html`），演示自定义面板如何通过前端公共 SDK `window.GmConsole.execute(action, args)` 调用后端统一接口。
2. **生产环境（`RunMode.PRODUCTION`）双重物理隔离**：
   - **网络绑定收口**：在 `RunMode.PRODUCTION` 下，Web 控制台默认仅绑定回环地址 `127.0.0.1`（或明确配置的私网/内网管理地址，拒绝绑定 `0.0.0.0` 公网通配地址）；
   - **Schema 与动作物理裁剪**：在 `RunMode.PRODUCTION` 下，`/gm-console/api/bootstrap` 返回的 Schema 物理剔除所有 `DEV_TEST_ONLY` 动作，仅保留 `OPS_SAFE` 与 `OPS_REPAIR`；`/gm-console/api/execute` 对任何 `DEV_TEST_ONLY` 请求强制返回拒绝错误（`ErrorMsgEnum.production_gm_not_allow`），且禁止加载外部非受信磁盘面板。
3. **HTTP 鉴权开关（`gm.http.requireAuth`）**：
   - 在 `RunMode.PRODUCTION` 下强制开启 HTTP 鉴权；在非生产模式下由 `gm.http.requireAuth`（默认 `false`）控制是否开启；
   - 开启鉴权时，请求必须携带有效 `X-GM-Token` 请求头（或 `Authorization: Bearer <token>`，与服务端配置的 `gm.http.token` 常量时间比对匹配），验证通过后方可构造具备 GM 权限（`isGm=true`）的 `GmExecutionContext`；未携带或 Token 不匹配时立即拒绝并返回结构化错误。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 生产环境硬拒绝与权限兜底（批次 A 基线）**：在 `RunMode.PRODUCTION` 下，禁止暴露与调用 `0x6f` 非生产测试协议及所有 `DEV_TEST_ONLY` 动作；任何绕过触达执行入口均强制抛出 `ErrorMsgEnum.production_gm_not_allow`。`0x77` 运维协议在 `PRODUCTION` 下必须严格校验 `player.getData().getIsGm()`，未通过抛出 `ErrorMsgEnum.gm_not`。
- **EX-02 参数、命令与目标玩家错误隔离（批次 A 基线）**：请求未知 GM 动作、缺少必填参数、参数 JSON/文本格式非法、参数类型无法转换、目标 `playerId` 不存在或离线未加载时，必须返回明确 `GmResult(ok=false)` 与对应错误码，禁止部分脏写，且禁止未捕获异常传播导致玩家虚拟线程或网络接收线程中断。
- **EX-03 配置查询与目录体量保护（批次 A 基线）**：`config.list` 对未知表名、非法过滤字段名返回清晰业务错误（`GmResult(ok=false)`）；分页 `pageSize` 必须设置服务端安全上限（如单页上限截断或拒绝超大页），防止单次序列化大表造成内存尖峰或 WS 单包超限。
- **EX-04 只读自省零副作用约束（批次 A 基线）**：`gm.inspect` 与 `BasePlayerModule.inspectState()` 严禁修改玩家或模块的任何业务字段、触发懒加载写库、或破坏 `PlayerWriteGuard` 正常读写生命周期；内部序列化失败时仅记录诊断信息并针对异常模块返回受控错误节点，不拖垮其他模块观测。
- **EX-05 虚拟时钟生产态硬阻断与倒退拦截保护（批次 B 新增）**：
  - 在 `RunMode.PRODUCTION` 下调用 `VirtualClockService` 的任何修改接口（`time.offset`、`time.set`、`time.reset`、`time`）必须立即拒绝并抛出 `LogicException(ErrorMsgEnum.production_gm_not_allow.ID)`，且 `DateUtil` 偏移量保持 `0L` 不变；
  - 当目标虚拟时间早于当前虚拟时间（包括负偏移 `time.offset -1h`、`time sub`、`time.set` 到过去时间、或在正向偏移状态下执行 `time.reset` / `time restore`）且 `allowBackward` 未显式设为 `true` 时，必须拒绝执行并返回明确错误（`GmResult(ok=false, errorCode=gm_cmd_param)`），提示需显式开启 `allowBackward=true`；当 `allowBackward=true` 时允许回退，但必须在 `GmResult.warnings` 中写入非空风险告警（指出已刷新的跨天/周/月状态不会自动回滚）。
- **EX-06 虚拟时钟持久化文件异常容错（批次 B 新增）**：当非生产环境下的本地偏移状态文件不存在、格式损坏或无读写权限时，`VirtualClockService` 必须捕获异常、记录 `WARN` 日志并平稳退化为内存模式（`offsetMillis = 0L`），严禁阻塞 `GameServer` 启动或中断 GM 命令执行。
- **EX-07 Web 控制台端口保护与非法请求隔离（批次 B 新增）**：
  - 若配置的 `gm.http.port` 等于 `17011`（`RuntimeIdentity` 专用端口）或小于等于 `0`，必须拒绝使用该冲突端口（抛出明确配置异常或回退至安全默认端口并记录 `ERROR`/`WARN`），严禁抢占或干扰 `/runtime-identity`；
  - 对非法 JSON 请求体、未知 API 路径、缺失参数或鉴权失败请求，Web 控制台必须返回统一格式的 `GmResult` JSON（含对应的 HTTP 状态码或 `ok=false`），不得泄露服务端未捕获异常堆栈导致 Vert.x EventLoop 阻塞。
- **EX-08 Web 控制台面板路径穿越防护与生产裁剪（批次 B 新增）**：
  - `/gm-console/panels/<name>` 必须严格校验文件名仅匹配安全字符（如 `^[a-zA-Z0-9_-]+\.html$`）且规范化路径（`Path.normalize()`）必须位于受控面板根目录内，彻底阻断 `..` 路径穿越读取任意服务端文件；
  - 在 `RunMode.PRODUCTION` 下，若配置 `gm.http.host` 为 `0.0.0.0` 或非内网/回环地址，必须强制降级绑定为 `127.0.0.1` 并记录 `WARN` 日志，且禁用外部磁盘自定义面板加载。

---

## 3. 验收标准（AC-*）

- **AC-01 协议生成与工程编译通过（批次 A 基线）**：[TestMsg.proto](protocol/src/main/proto/TestMsg.proto) 经根目录 `protocol.bat` 成功生成且无协议号/命名冲突；全工程 `mvn -B -DskipTests compile` 与 `mvn -B -DskipTests test-compile` 全部编译通过。
- **AC-02 内核、元测试与 `RunMode` 隔离验证（批次 A 基线）**：
  - GM Schema 元测试运行通过，断言所有新内核注册动作均有完整自描述与安全等级；
  - 单元测试验证带引号分词解析、`-parameters` 参数绑定、结构化 `GmResult`（含 `schemaVersion` 与预留关联字段）、以及 `RunMode.PRODUCTION` 拒绝 `DEV_TEST_ONLY`/`0x6f`/非 `isGm` 账号，而 `DEV`/`TEST` 模式放行任意账号；
  - 验证 `0x77` 薄转发与新 `GmDispatcher` 行为一致。
- **AC-03 `config.*` 与 `proto.catalog` 合约验证（批次 A 基线）**：测试验证通过 `config.tables` 发现已注册配置表、通过 `config.list` 分页/过滤获取 `Shop` 等表且复杂数组字段 JSON 一致、`config.get` 精准命中与缺 ID 报错；验证 `proto.catalog` 返回 `schemaVersion`、已注册协议列表、JSON Schema 与全量 `ErrorMsgEnum` 字典。
- **AC-04 `gm.inspect` 只读白盒与并发安全验证（批次 A 基线）**：验证 `gm.inspect` 可在玩家虚拟线程中安全读取常规模块及独立分表模块状态，且连续多次调用前后玩家持久化数据与脏状态完全不变（无副作用）。
- **AC-05 `0x6f` 端到端协议与最小客户端辅助闭环（批次 A 基线）**：通过 `simulationclient` 最小 `gm(action, jsonArgs)` 走真实 WS `0x6f` 协议链路，完整走通获取 GM Schema、`config.list`、`proto.catalog`、执行 GM 命令并解析 `GmResult`、执行 `gm.inspect`，同时验证既有 `runtimeIdentity <nonce>` 探针不受影响。
- **AC-06 跨平台虚拟时钟与工具类全面收敛验证（批次 B 新增）**：
  - 单元测试验证调整 `DateUtil` 偏移量后，`DateUtil`（`currentTimeMillis`、`currentTimeSeconds`、`nowDateTime`、`nowDate`、`getDay`、`getDayCustom`、`getWeek`、`getMonth`、`getDayHourTimestamp`、`diffDays` 等）、`WeekSequenceUtils`（`getCurrentWeekIndex`、`isSameWeekWithNow`、`isCrossWeekWithNow`、`diffWeeksWithNow`）与 `MonthSequenceUtils`（`getCurrentMonthIndex`、`isSameMonthWithNow`、`isCrossMonthWithNow`、`diffMonthsWithNow`）返回值全部按虚拟时间联动变化；
  - 验证 `time.status`、`time.offset`、`time.set`、`time.reset` 及兼容 `time` 动作无需操作系统特权即可在当前 JVM 跨平台生效，且跨天/跨周/跨月事件与在线玩家刷新（`kickClients` 默认 `false`）正确触发。
- **AC-07 虚拟时钟倒退拦截、告警与非生产本地持久化验证（批次 B 新增）**：
  - 验证向后拨慢时间或正向偏移下 `time.reset` 在 `allowBackward=false`（默认）时被拒绝并返回 `ok=false`；传入 `allowBackward=true` 时成功执行并在 `GmResult.warnings` 中产出倒退风险告警；
  - 验证非生产模式下修改偏移后状态自动写入本地持久化文件，模拟重启重新加载后偏移量自动恢复；当存档 `refreshDay` 超前于当前虚拟日期时输出告警；
  - 验证 `RunMode.PRODUCTION` 下不加载持久化偏移文件，且调用任何 `time.*` 动作均被拒绝。
- **AC-08 Web 控制台 JSON API 与 `0x6f` 内核同源验证（批次 B 新增）**：
  - 启动 `GmWebConsoleServer` 真实 HTTP 端点，验证 `GET /gm-console/api/bootstrap`、`POST /gm-console/api/execute`（执行 `gm.schema`、`time.status`、`config.tables`、`proto.catalog`、`gm.inspect` 及文本快捷命令）返回的 `GmResult` 结构与 `GmDispatcher` 完全一致；
  - 验证端口冲突保护（拒绝绑定 `17011`）及静态首页 `GET /gm-console` 正常响应。
- **AC-09 Web 控制台自定义面板磁盘热重载与路径穿越防护验证（批次 B 新增）**：
  - 在非生产模式下，验证在临时面板目录动态新增或修改 `*.html` 文件后，无需重启服务即可通过 `GET /gm-console/api/panels` 与 `GET /gm-console/panels/<name>.html` 立即读取到最新内容；
  - 验证请求 `../` 等非法路径时被严格拦截（HTTP 400/403/404），不发生路径穿越。
- **AC-10 Web 控制台生产态网络收口、Schema 物理裁剪与 HTTP 鉴权验证（批次 B 新增）**：
  - 验证在 `RunMode.PRODUCTION` 下，即使配置 `0.0.0.0` 亦强制收敛绑定至 `127.0.0.1`，`/gm-console/api/bootstrap` 返回的动作列表物理剔除全部 `DEV_TEST_ONLY` 动作，且 `/gm-console/api/execute` 调用 `DEV_TEST_ONLY` 动作被拒绝；
  - 验证开启 `gm.http.requireAuth=true`（或处于 `PRODUCTION` 模式）时，缺失或错误的 `X-GM-Token` 被拒绝（HTTP 401/403 + `GmResult(ok=false)`），携带正确 Token 时放行。