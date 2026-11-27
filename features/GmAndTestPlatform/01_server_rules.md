# 服务端业务与平台规则：`GmAndTestPlatform`（批次 A：`gm-test-platform-v1` + 批次 B：`gm-test-platform-b` + 批次 C：`gm-test-platform-c` + 批次 D：`gm-test-platform-d`）

> **功能演进与当前任务定位**：
> - **批次 A（`gm-test-platform-v1`，已完成）**：交付纯服务端底层契约与白盒协议底座——注解自描述 GM 内核、`RunMode` 安全矩阵与 `0x77` 薄转发、统一配置表查询 `config.*`、协议目录 `proto.catalog`、只读状态观测 `gm.inspect`、`0x6f` 结构化测试协议（含 Trace 关联字段预留）、以及 `simulationclient` 最小调用辅助与 Schema 元测试。
> - **批次 B（`gm-test-platform-b`，已完成）**：在批次 A 底座之上交付 **跨平台 JVM 虚拟时钟（`DateUtil` / `WeekSequenceUtils` / `MonthSequenceUtils` 统一偏移、非生产本地持久化、倒退门禁与跨天/跨周/跨月一站式结算）** 与 **`GameServer` 纯前端 JSON 驱动 Web 控制台（基于 `vertx-web`，与 `0x6f` 共享同一套 `GmDispatcher` / `ConfigQueryService` / `ProtoCatalogService` / `PlayerInspectService`，支持 Schema 自动表单、磁盘面板热重载与生产态安全裁剪）**。
> - **批次 C（`gm-test-platform-c`，已完成）**：完成服务端测试与运维闭环的五项核心原语——非生产请求 `Trace` 录制、模块默认反射 `resetForTest()`、非生产玩家本地快照 `gm.snapshot.*` 与强制落盘冷重载 `gm.flushAndColdReload`、非生产可控随机 `gm.rng`、以及生产 `OPS_REPAIR` 具名修数体系与 `ai-coding.md` 第 12 节同步。
> - **批次 D（`gm-test-platform-d`，当前任务）**：在批次 A/B/C 服务端原语之上，交付 **`simulationclient` AI 黑盒 + 白盒一体化测试 SDK（补齐 `0x6f` 结构化查询 API、`GmClientResult` 扩展、`WhiteBoxTestKit` 与 `ClientBaseScenarioTest` 组合断言/自动清理基座、标准示范场景与单元测试）**，并同步更新 [`.ai-workspace/context/client-test.md`](.ai-workspace/context/client-test.md)，使后续任意业务功能模块均可一键按标准模板启动 AI 黑盒+白盒自动化测试。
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

### BR-12 非生产请求 `Trace` 录制（资源变动流水 + 请求期 `ERROR` 日志采集 + 多维索引查询，批次 C 新增）
1. **生产零开销与非生产开关受控**：
   - 请求 `Trace` 录制仅在非生产模式（`!GmSecurityPolicy.currentRunMode().isProduction()`）下允许开启，所有 `gm.trace.*` 动作均声明为 `GmSecurityTier.DEV_TEST_ONLY`、`scope = GLOBAL`；
   - 在 `RunMode.PRODUCTION` 下，录制开关恒为 `false`，采集钩子快速短路零分配，且任何调用 `gm.trace.*` 的请求均立即拒绝并返回 `ErrorMsgEnum.production_gm_not_allow`。
2. **全链路采集范围（协议请求 / GM 执行 + 资源变动流水 + 请求期 `ERROR` 采集）**：
   - **请求级上下文绑定**：在 [`GameBaseHandler.dispatch`](game/src/main/java/cn/game/games/net/game/handler/GameBaseHandler.java) 与 [`GmDispatcher`](game/src/main/java/cn/game/games/net/game/gm/GmDispatcher.java) 执行期间，当录制处于开启状态（或按 `targetPlayerId` 过滤开启）时，自动开启线程绑定的 `TraceSpan`，采集 `traceId`、`playerId`、`msgId`、`msgName`、`seq`、`timestampMs`、`elapsedMs`、`errorCode`；
   - **资源变动流水采集**：在 [`PlayerHelper.addResources(Player, int, int, OpType, boolean)`](game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java) 与 [`PlayerHelper.delResources(Player, int, long, OpType, boolean)`](game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java) 统一挂载轻量非生产钩子，记录每次资源增加/扣除的 `(configId, delta, opType, timestampMs)`（增加时 `delta > 0`，扣除时 `delta < 0`），自动归集到当前活动 `Trace` 记录的 `resourceEvents` 列表中；
   - **请求期 `ERROR` 日志与异常采集**：在协议/GM 执行期间捕获未处理异常、业务错误码及通过 Log4j2 Appender / 请求期错误钩子捕获的当前线程 `ERROR` 日志事件（含 `loggerName`、`message`、`exceptionClass`、`timestampMs`），归集到当前 `Trace` 记录的 `errorEvents` 列表中；
   - **有界环形缓冲存储**：采用线程安全的有界环形缓冲区（默认上限 `500` 条，支持配置或参数调整）保存已完成的 `TraceRecord`，超出容量自动淘汰最早记录，严禁无界增长导致内存泄漏。
3. **Trace 控制与多维索引查询动作集（`gm.trace.*`）**：
   - `gm.trace.start`：开启 Trace 录制（可选参数 `playerId` 限定仅录制指定玩家，`maxRecords` 调整环形缓冲区容量，`clearExisting` 是否清空旧记录）；
   - `gm.trace.stop`：停止 Trace 录制（保留已录制缓冲区数据供后续查询）；
   - `gm.trace.status`：查询当前录制状态（`enabled`、`filterPlayerId`、`bufferedCount`、`maxRecords`、`totalRecorded`）；
   - `gm.trace.query`：支持按 `playerId`、`msgId`、`msgName`、`seq`、`traceId`、`onlyErrors`、`limit` 组合过滤查询已录制的 Trace 流水；
   - `gm.trace.clear`：清空当前已录制的全部 Trace 记录。

### BR-13 模块默认反射 `resetForTest()` 与特例覆写（批次 C 新增）
1. **`BasePlayerModule.resetForTest()` 默认反射清理机制**：
   - 在 [`BasePlayerModule`](game/src/main/java/cn/game/games/core/BasePlayerModule.java) 新增 `public void resetForTest()` 方法：遍历当前模块类直至 `BasePlayerModule` 的非静态、非 `transient`、非合成业务字段（跳过 `player`、`log`/`logger` 引用）；
   - 对 `Collection`、`Map`、`MapWrapper`、`IntMapWrapper`、`LongMapWrapper`、`FloatMapWrapper` 等容器字段，若引用非空则原地调用 `clear()`（兼容 `final` 容器字段）；对非 `final` 的数值型（`int`/`long`/`float`/`double`/`short`/`byte` 及其包装类）重置为 `0`，`boolean`/`Boolean` 重置为 `false`，其他非 `final` 可变业务对象引用重置为初始默认值，并在清理后按需重新执行模块轻量默认初始化，确保不破坏 `player` 宿主绑定与事件总线注册。
2. **特例模块覆写保障状态自洽**：
   - 对包含二级索引缓存、初始必备状态或特殊容器的模块（如 `CurrencyModule`、`ItemModule`、`HeroModule`、`BattleModule`、`QuestModule`、`DevelopModule` 等）提供显式覆写或钩子清理，确保重置后再次调用 `inspectState()`、发放资源或执行业务协议时不会出现空指针或索引不一致。
3. **模块重置 GM 动作（`gm.resetModule`）**：
   - 提供 `DEV_TEST_ONLY`、`scope = PLAYER` 的 GM 动作 `gm.resetModule`（别名 `resetmodule`），支持参数 `modules`（逗号分隔或 JSON 数组格式的模块类名/简名，传入 `"all"` 或留空表示重置全部已加载模块）；
   - 必须在目标玩家邮箱虚拟线程与 `PlayerWriteGuard` 写保护作用域内执行，返回被重置的模块清单与耗时；若包含未知模块名则拒绝执行并返回明确参数错误（`ErrorMsgEnum.request_parameter_error`），不发生部分重置。

### BR-14 非生产玩家本地快照 `gm.snapshot.*` 与强制落盘冷重载 `gm.flushAndColdReload`（批次 C 新增）
1. **非生产玩家快照管理（`gm.snapshot.*`，全部标记为 `DEV_TEST_ONLY`）**：
   - `gm.snapshot.save`（`scope = PLAYER`）：在目标玩家邮箱与 `PlayerWriteGuard` 保护下，捕获当前玩家 `PlayerData` 核心标量属性与 `CborSnappyUtil.compress(player.getModules())` 序列化字节流，以具名 `snapshotName`（默认 `"default"`）保存到非生产玩家快照仓库（每玩家有界上限如 `20` 个快照，同时支持可选本地测试目录持久化与内存快速存取），返回快照元数据（`snapshotName`、`playerId`、`createdAt`、`modulesCompressedBytes`、`level`、`exp`）；
   - `gm.snapshot.restore`（`scope = PLAYER`）：在目标玩家邮箱与 `PlayerWriteGuard` 保护下，根据 `snapshotName` 查找已保存的快照字节流，通过 `CborSnappyUtil.decompress` 反序列化模块图并恢复 `PlayerData` 核心属性，重绑 `player.setModules(...)`、`goodsModules` 与各模块 `initDefault(player)`，使玩家内存状态精确回滚至快照时刻；
   - `gm.snapshot.list`（`scope = PLAYER`）：列出目标玩家当前已保存的全部快照元数据列表；
   - `gm.snapshot.delete`（`scope = PLAYER`）：删除目标玩家指定 `snapshotName`（或 `all=true` 全部）快照。
2. **强制落盘与数据库冷重载（`gm.flushAndColdReload`，`DEV_TEST_ONLY`、`scope = GLOBAL`）**：
   - 接收目标 `playerId`（必填或取当前玩家），按严格顺序执行持久化闭环验证：
     1. 若目标玩家在线，先在玩家串行上下文中触发 `PlayerHelper.saveClientCache(playerId)` 并等待 `PlayerSaveCoordinator` 真实写库提交完成（若保存失败则立即中止并返回失败详情）；
     2. 安全取消旧 `Player` 内存对象的定时器（`cancelAllTimer()`）并通过 `PlayerManager.getInstance().deletePlayer(oldPlayer)` 驱逐内存缓存（保留原 `GameClient` 连接引用）；
     3. 调用 `PlayerHelper.loadPlayerFromDb(playerId)` 从数据库冷加载构造全新的 `Player` 实例（触发完整的 DB 读取 + `CborSnappyUtil.decompress` 模块反序列化 + 独立分表加载）；
     4. 将新 `Player` 实例重新注册回 `PlayerManager.getInstance().initAdd(newPlayer)` 并重绑原 `GameClient` 会话，返回新旧实例 `identityHashCode` 对比、模块数量与冷重载耗时，一键验证“内存修改 → 落库 → 驱逐 → 冷重载”全链路无损。

### BR-15 非生产可控随机 `gm.rng`（收敛 `cn.game.util.Rnd`，批次 C 新增）
1. **收敛 `Rnd` 全量随机源入口**：
   - 清理 [`Rnd`](util/src/main/java/cn/game/util/Rnd.java) 中绕过 `getRandom()` 的遗留调用：将 `getOdd(int, int)` 中的 `Math.random()`、`getRandomNumbers(int[], int)` 与 `random(int[], int, int)` / `random(List<Integer>, int, int)` 中的 `new Random()`、以及 `randomSubList(List<E>, int)` 与 `generateRandomNumbers(int, int, int)` 中的 `Collections.shuffle(list)` 全部收敛为使用 `getRandom()`；
   - 默认状态下（未启用可控随机或处于生产环境），`getRandom()` 直接返回 `ThreadLocalRandom.current()`，保持生产环境零锁竞争与零额外开销。
2. **非生产可控随机源与 `gm.rng.*` 动作集（全部标记为 `DEV_TEST_ONLY`、`scope = GLOBAL`）**：
   - `gm.rng.seed`：设置确定性随机种子 `seed`（`long`），底层注入线程安全的确定性 `Random` 实例，使抽奖、掉落、暴击、洗牌等随机逻辑完全可复现；
   - `gm.rng.sequence`：注入预设整数序列 `intValues`（逗号分隔或 JSON 数组）及可选预设浮点序列 `doubleValues`（`[0.0, 1.0)` 范围），当业务调用 `Rnd.nextInt(bound)` / `Rnd.get(min, max)` / `Rnd.nextDouble()` 等方法时优先按序消费预设值（对带 `bound` 的调用自动按 `Math.floorMod(val, bound)` 或范围夹逼安全映射），序列耗尽后平稳回退至固定种子或默认 `ThreadLocalRandom`；
   - `gm.rng.status`：查询当前随机控制模式（`DEFAULT` / `SEED` / `SEQUENCE`）、当前 `seed`、剩余未消费序列长度与累计已消费次数；
   - `gm.rng.reset`：立即清除可控随机源，恢复默认 `ThreadLocalRandom.current()`。

### BR-16 生产 `OPS_REPAIR` 具名修数体系、热更新重扫与文档同步（批次 C 新增）
1. **统一 `OPS_REPAIR` 具名修数服务与动作集**：
   - 建立生产可用的具名修数注册与执行服务（`OpsRepairService` 及 `@GmGroup(name = "repair")`），开放 `OPS_REPAIR` 安全等级动作：
     - `repair.list`（`OPS_SAFE`，`scope = GLOBAL`）：列出全部已注册的具名修数任务元数据（`repairId`、`description`、`supportsOffline`、`supportsDryRun`、`paramSchemas`）及最近修数审计摘要；
     - `repair.execute`（`OPS_REPAIR`，`scope = GLOBAL`）：按 `repairId`、`playerId`、结构化参数 `params`（JSON）、修复原因 `reason` 以及 `dryRun`（布尔值）执行具名修数；
     - `repair.rescan`（别名 `gm.hotReloadScan`，`OPS_REPAIR`，`scope = GLOBAL`）：配合 `ServerContext.initHotUpdate`（`hotupdate-1.0.jar` Java Agent 类热更）或 [`DataFixManager`](game/src/main/java/cn/game/games/net/game/manager/DataFixManager.java)，支持在热更新修改/新增 `@GmGroup` Bean 方法或修数处理器后，无需重启服务器即可幂等重扫并刷新 `GmDispatcher` 动作注册表与具名修数目录；
   - 内置提供标准化具名修数任务（如 `tdlv` 天道修为修复、`questState` 任务状态修复、`battleHighest` 主线最高关卡进度修复、以及兼容调用 `DataFixManager` 指定非废弃修数项）。
2. **在线与离线玩家并发安全互斥**：
   - **在线玩家**：若 `PlayerManager.getInstance().getPlayer(playerId)` 在线，真实修数（`dryRun=false`）必须投递至目标玩家的 `Processor` 邮箱串行线程并在 `PlayerWriteGuard` 作用域内执行，严禁跨线程裸写在线玩家模块；
   - **离线玩家**：若目标玩家不在线，必须通过分布式锁（`LockUtil.tryLockSync(CacheType.PLAYER_SERVER_ID.key(playerId))`）与离线加载保护流程互斥：加锁成功后二次检查玩家是否已在当前服或其他服上线（若已上线则中止离线修数并提示按在线路由重试），确认离线后从 DB 加载 `PlayerData` 构造离线 `Player`，在 `PlayerWriteGuard` 保护下执行修数、等待 `PlayerHelper.saveClientCache(playerId)` 落库确认、更新 `SimplePlayer` Redis 缓存并彻底清理临时 `Player` 实例与锁，防止离线修数与玩家登录并发产生脏覆盖。
3. **`dryRun=true` 零副作用沙箱预览与结构化 JSON Diff**：
   - 当 `dryRun=true` 时，无论目标玩家在线还是离线，**绝对不得修改在线权威 `Player` 内存对象、不得写入数据库、不得修改 Redis**：
     - 对在线玩家：先在玩家邮箱内通过 `PlayerDataSnapshot` / `CborSnappyUtil` 克隆构造隔离的沙箱 `Player` 副本，在沙箱副本上捕获修数前状态快照（`before`），执行具名修数逻辑后捕获修数后状态快照（`after`）；
     - 对离线玩家：在临时加载的离线 `Player` 实例上捕获 `before`、执行修数逻辑并捕获 `after`，随后直接丢弃该临时实例而不调用 `saveClientCache`；
   - 自动对比 `before` 与 `after` 生成字段级结构化差异对象（包含变更路径 `path`、`beforeValue`、`afterValue`），写入 `GmResult.diff` 并标记 `GmResult.dryRun = true`。
4. **持久化修数审计日志**：
   - 每次执行 `OPS_REPAIR` 动作（包括 `repair.execute`、`player.tdlv` 等所有 `GmSecurityTier.OPS_REPAIR` 动作）均自动记录结构化修数审计记录（含 `auditId`、`timestampMs`、`traceId`、`operatorId`、`source`、`action`、`targetPlayerId`、`dryRun`、`ok`、`summary`、`diff`），写入服务端日志与有界审计历史兼本地审计日志文件（`logs/ops-repair-audit.jsonl`），支持通过 `repair.auditLog`（`OPS_SAFE`）查询最近修数流水。
5. **同步更新 `.ai-workspace/context/ai-coding.md` 第 12 节与收尾修缮**：
   - 更新 [`.ai-workspace/context/ai-coding.md`](.ai-workspace/context/ai-coding.md) 第 12 节（GM 指令添加指南），完整反映注解式 `@GmGroup`/`@GmAction`/`@GmParam`、`GmSecurityTier` 三级权限、`0x6f` 结构化自省协议、虚拟时钟、`gm.trace.*`、`resetForTest`、`gm.snapshot.*`、`gm.rng.*` 及 `OPS_REPAIR` 具名修数规范；
   - 同步修复批次 B 遗留的 Web 控制台 [`index.html`](game/src/main/resources/gm-console/index.html) 快速命令引号转义细节与 [`GmConsolePanelLoader`](game/src/main/java/cn/game/games/net/game/gm/web/GmConsolePanelLoader.java) 多工作目录回退解析。

---

### BR-17 `simulationclient` 补齐 `0x6f` 结构化自省与查询协议客户端 API（批次 D 新增）
1. **补齐 `Client` 上 `0x6f000100` ~ `0x6f000109` 结构化协议调用入口**：
   - 在 [`Client.java`](simulationclient/src/main/java/cn/game/simulation/client/Client.java) 中，除批次 A 已实现的 `gm(action, jsonArgs)`（`0x6f000102`/`0x6f000103`）外，完整封装其余 4 对 `0x6f` 结构化测试协议的同步阻塞调用方法：
     - `fetchGmSchema(String groupFilter)`：发送 `TestGmSchemaRequest_6f000100` 并等待 `TestGmSchemaResponse_6f000101`，解析返回 `schemaJson` 结构化 Map；
     - `queryConfigTables()` / `queryConfigList(String table, int page, int pageSize, String filterJson)` / `queryConfigGet(String table, int id, String filterJson)`：发送 `TestConfigQueryRequest_6f000104`（`op` 分别为 `"tables"`、`"list"`、`"get"`）并等待 `TestConfigQueryResponse_6f000105`，解析返回 `resultJson` 结构化 Map；
     - `fetchProtoCatalog(int moduleFilter, boolean includeSchemas)`：发送 `TestProtoCatalogRequest_6f000106` 并等待 `TestProtoCatalogResponse_6f000107`，解析返回 `catalogJson` 结构化 Map；
     - `inspectPlayer(long targetPlayerId, List<String> modules)` 及当前登录玩家便捷重载 `inspectPlayer(String... modules)`：发送 `TestInspectPlayerRequest_6f000108` 并等待 `TestInspectPlayerResponse_6f000109`，解析返回 `resultJson` 结构化 Map。
2. **对齐 `GmClientResult` 与批次 C 服务端 `GmResult` 字段契约**：
   - 在 [`GmClientResult.java`](simulationclient/src/main/java/cn/game/simulation/client/GmClientResult.java) 中补齐批次 C 服务端已启用的 `dryRun`（`boolean`）与 `diff`（`Object` / `List<Map<String, Object>>`）字段及对应 Getter/Setter；
   - 新增便捷转换与断言辅助方法：`getDataAsMap()`、`getDiffAsList()`、`requireOk()`（当 `!isOk()` 时抛出携带 `errorCode`、`errorName`、`summary`、`traceId` 的 `IllegalStateException`，消除测试代码重复手写 `if (!res.isOk())` 样板）。

### BR-18 黑盒协议交互 + 白盒状态/流水/冷重载一体化测试 SDK（`WhiteBoxTestKit` 与 `ClientBaseScenarioTest` 扩展，批次 D 新增）
1. **构建 `WhiteBoxTestKit` 与 `ClientBaseScenarioTest` 统一组合原语**：
   - 新增 [`WhiteBoxTestKit.java`](simulationclient/src/main/java/cn/game/simulation/test/ai/WhiteBoxTestKit.java) 并在 [`ClientBaseScenarioTest.java`](simulationclient/src/main/java/cn/game/simulation/test/ai/ClientBaseScenarioTest.java) 中内置暴露 protected 便捷方法，将“环境准备（Arrange）→ 黑盒协议触发与流水录制（Act & Trace）→ 白盒内存态与冷重载断言（Assert）→ 污染自动复位（Cleanup）”固化为标准 SDK：
   - **环境准备与用例隔离 API（Arrange）**：
     - `resetModules(String... modules)`：调用 `gm("gm.resetModule", ...)` 重置指定模块（空参默认 `"all"`）并校验成功；
     - `saveSnapshot(String snapshotName)` / `restoreSnapshot(String snapshotName)` / `listSnapshots()` / `deleteSnapshots(String snapshotName, boolean all)`：调用 `gm.snapshot.*` 实现玩家状态保存与毫秒级回滚；
     - `setVirtualTimeOffset(String offset, boolean allowBackward)` / `setVirtualTime(String targetTime, boolean allowBackward)` / `resetVirtualTime(boolean allowBackward)` / `queryVirtualTimeStatus()`：调用 `time.offset` / `time.set` / `time.reset` / `time.status` 控制虚拟时钟，并自动标记本用例已修改虚拟时钟；
     - `seedRng(long seed)` / `sequenceRng(String intValues, String doubleValues, Long fallbackSeed)` / `resetRng()` / `queryRngStatus()`：调用 `gm.rng.seed` / `gm.rng.sequence` / `gm.rng.reset` / `gm.rng.status` 注入确定性随机源，并自动标记本用例已修改随机源。
   - **黑盒发包 + 白盒 Trace 录制一体化执行 API（Act & Trace Assert）**：
     - 提供 `TracedResponse<T> sendAndTrace(Message request)` 与通用 `TracedResponse<T> traceExecution(Callable<T> action)`：
       1. 执行前自动调用 `gm.trace.start`（绑定当前 `client.getPlayerId()`，清空当前缓冲或记录起始水线）；
       2. 执行黑盒协议发送 `sendAndWait(request)`（或自定义 `action.call()`）；
       3. 执行后自动在 `finally` 中调用 `gm.trace.query`（提取本次请求期间当前玩家的录制记录）并调用 `gm.trace.stop`；
       4. 返回结构化结果对象 `TracedResponse<T>`，内含黑盒响应 `T response`、聚合后的资源变动事件列表 `List<Map<String, Object>> resourceEvents`、服务端异常/错误日志列表 `List<Map<String, Object>> errorEvents` 及原始 `traceRecords`，并提供链式白盒断言方法：
          - `assertNoServerErrors()`：断言本次请求期间服务端 `errorEvents` 为空（拦截服务端捕获吞掉异常或打出 `ERROR` 日志但仍回包的隐蔽 Bug）；
          - `assertResourceDelta(int configId, long expectedSignedDelta, String expectedOpType)`：断言指定资源/道具 ID 在本次请求中的净变动量与 `OpType`（可选）；
          - `assertHasResourceEvent(int configId, boolean isAdd)`：断言存在指定资源的增加或扣除流水。
   - **白盒内存态观测与强制落盘冷重载验证 API（White-Box & Persistence Assert）**：
     - `Map<String, Object> inspectModule(String moduleName)` 与 `Object inspectModuleField(String moduleName, String fieldDotPath)`：通过 `client.inspectPlayer(moduleName)` 获取服务端模块内存态 Map，并支持按点分路径（如 `"currencies.100001"` 或 `"level"`）提取嵌套字段值与 `assertModuleFieldEquals(String moduleName, String fieldDotPath, Object expectedValue)` 断言；
     - `Map<String, Object> flushAndColdReload()`：调用 `gm("gm.flushAndColdReload", ...)` 触发服务端强制落库、驱逐内存旧 `Player` 并从 DB 重建新 `Player`，自动断言返回 `ok == true`、`reloadedFromDb == true` 且 `oldIdentityHash != newIdentityHash`，并在客户端侧自动执行 `synchronizeDataFromServer()` 刷新重连，确保后续请求无缝继续。
2. **测试结束自动环境复位保证（Cleanup Guarantee）**：
   - 在 [`ClientBaseScenarioTest.java`](simulationclient/src/main/java/cn/game/simulation/test/ai/ClientBaseScenarioTest.java) 的 `run()` 方法 `finally` 块中，若检测到本轮测试曾启用 `gm.trace`、修改虚拟时钟或注入可控随机源，自动最佳努力（best-effort，异常仅记录日志不掩盖主测试异常）调用 `gm.trace.stop`、`gm.rng.reset` 与 `time.reset(allowBackward=true)`，防止单个测试失败中途退出后污染测试服全局时钟或随机状态。

### BR-19 AI 黑白盒组合测试规范更新与标准样板交付（批次 D 新增）
1. **同步更新 `.ai-workspace/context/client-test.md`**：
   - 在 [`.ai-workspace/context/client-test.md`](.ai-workspace/context/client-test.md) 中新增“AI 黑盒 + 白盒一体化测试指南（基于批次 A/B/C/D 平台能力）”专章，完整记载：
     - 黑盒与白盒五步标准闭环：`1) Discover（配表/协议自发现） -> 2) Arrange（快照/模块重置/虚拟时钟/可控随机） -> 3) Act + Trace（sendAndTrace 黑盒发包与资源流水/零ERROR断言） -> 4) White-Box Inspect（inspectModule 服务端内存态断言） -> 5) Cold Reload（flushAndColdReload 真实落盘与冷加载验证）`；
     - `ClientBaseScenarioTest` 与 `WhiteBoxTestKit` 核心 API 速查表及标准代码模板。
2. **交付标准示范场景与自动化单元测试**：
   - 在 `simulationclient/src/main/java/cn/game/simulation/test/ai/` 下新增标准示范场景类 `ClientWhiteBoxTemplateTest`（继承 `ClientBaseScenarioTest`，完整展示上述五步黑白盒闭环写法）；
   - 在 `simulationclient/src/test/java/cn/game/simulation/client/` 下新增 JUnit 5 单元测试 `WhiteBoxTestKitTest`，使用内嵌桩/模拟通道对 `Client` 新增 `0x6f` 方法、`GmClientResult`（含 `dryRun`/`diff`/`requireOk`）、`WhiteBoxTestKit`（含 `sendAndTrace`、`assertNoServerErrors`、`assertResourceDelta`、`inspectModuleField`、`flushAndColdReload` 及 `cleanupAll` 自动复位）进行完整断网可运行的自动化验证。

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
- **EX-09 非生产 `Trace`、重置、快照与可控随机的生产态硬阻断（批次 C 新增）**：
  - 在 `RunMode.PRODUCTION` 下，`gm.trace.*`、`gm.resetModule`、`gm.snapshot.*`、`gm.flushAndColdReload`、`gm.rng.*` 必须从外部 Schema 物理裁剪，且任何执行入口及 `Rnd` 可控随机注入 API、`RequestTraceService` 录制入口均执行生产态硬阻断（返回 `ErrorMsgEnum.production_gm_not_allow` 或直接忽略），确保生产环境零性能损耗与零安全敞口；
  - `RequestTraceService` 环形缓冲区与 `PlayerSnapshotService` 快照槽位必须强制执行容量上限保护，拒绝负数或超界容量参数，防止测试脚本误传超大容量引发 OOM。
- **EX-10 模块重置与快照冷重载异常隔离（批次 C 新增）**：
  - `gm.resetModule` 遇到不存在的模块名、`gm.snapshot.restore` 遇到不存在的 `snapshotName` 或玩家 ID 不匹配时，必须立即拒绝并返回 `ErrorMsgEnum.request_parameter_error`，保持玩家原有内存状态不变；
  - `gm.flushAndColdReload` 若在落盘阶段（`saveClientCache`）或 DB 重载阶段失败，必须中止后续驱逐/替换动作并返回明确失败 `GmResult(ok=false)`，严禁在未确认落盘成功前提前删除在线 `Player` 导致未保存数据丢失。
- **EX-11 可控随机参数边界与耗尽回退保护（批次 C 新增）**：
  - `gm.rng.sequence` 传入空序列、非法非数字格式或超出 `[0.0, 1.0)` 的 `doubleValues` 时，必须返回 `ErrorMsgEnum.request_parameter_error` 且不污染当前随机源；
  - 当预设序列被业务消耗完毕后，必须无异常地自动回退至配置的备用 `seed` 或默认 `ThreadLocalRandom.current()`，严禁抛出 `NoSuchElementException` / `IndexOutOfBoundsException` 中断业务请求。
- **EX-12 `OPS_REPAIR` 离线锁冲突、在线沙箱隔离与热更重扫幂等保护（批次 C 新增）**：
  - 离线修数获取玩家分布式锁失败，或加锁后二次检查发现玩家已在任意节点上线时，必须立即释放锁并返回明确冲突提示，严禁无锁强改离线存档；
  - `dryRun=true` 执行期间若修数方法内部抛出业务异常或运行时异常，必须捕获并封装为 `GmResult(ok=false)`，且不得对在线权威 `Player` 对象产生任何字段污染；
  - `GmDispatcher` 热更重扫（`repair.rescan` / `gm.hotReloadScan`）刷新已注册 `@GmGroup` Bean 时，允许同 Bean 既有动作签名刷新，但若不同 Bean 之间出现命令名或别名冲突，仍必须拒绝冲突注册并保留原有效路由表。
- **EX-13 `0x6f` 客户端查询与 `GmClientResult` 反序列化容错（批次 D 新增）**：
  - `Client` 新增的 `fetchGmSchema`、`queryConfig*`、`fetchProtoCatalog`、`inspectPlayer` 遇到空响应或非法 JSON 时，必须抛出带明确协议名与原始载荷摘要的受控异常，严禁返回静默 `null` 导致调用方 NPE；
  - `GmClientResult.requireOk()` 在 `ok == false` 时必须抛出包含 `errorCode`、`errorName`、`summary`、`traceId` 的异常信息，便于测试报告直接定位服务端拒绝原因。
- **EX-14 `sendAndTrace` 异常传播与 `Trace` 停止保障（批次 D 新增）**：
  - 在 `sendAndTrace` / `traceExecution` 执行期间，若黑盒请求本身抛出异常（如超时或错误码非 0），必须在 `finally` 中确保调用 `gm.trace.stop` 关闭录制并尽可能拉取已录制的 `errorEvents` 附加到异常诊断上下文中，严禁因业务请求失败导致服务端 `RequestTraceService` 长期处于开启录制状态。
- **EX-15 冷重载哈希校验与测试退出环境自动复位保护（批次 D 新增）**：
  - `flushAndColdReload()` 若检测到返回的 `oldIdentityHash` 与 `newIdentityHash` 相等或 `reloadedFromDb != true`，必须立即抛出断言异常，防止假冷重载通过测试；
  - `ClientBaseScenarioTest` 在测试结束 `finally` 中执行时钟归零（`time.reset`）、随机源重置（`gm.rng.reset`）与录制停止（`gm.trace.stop`）时，若连接已断开或某项复位失败，必须捕获并记录 `WARN` 日志，继续完成其余复位动作，且绝不覆盖业务测试阶段已抛出的主异常。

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
- **AC-11 非生产请求 `Trace` 录制与多维索引查询验证（批次 C 新增）**：
  - 验证在非生产模式下开启 `gm.trace.start` 后，执行玩家协议请求或 GM 动作（触发 `PlayerHelper.addResources` / `delResources` 及请求期 `ERROR` 异常）可完整录制 `traceId`、`playerId`、`msgId`、`msgName`、`seq`、资源增减流水（含 `OpType`）与错误摘要；
  - 验证通过 `gm.trace.query` 按 `playerId`、`msgId`、`traceId`、`onlyErrors` 过滤查询结果准确，环形缓冲区超出上限时自动淘汰最旧记录，且 `RunMode.PRODUCTION` 下录制硬禁用。
- **AC-12 模块 `resetForTest()` 与 `gm.resetModule` 验证（批次 C 新增）**：
  - 验证玩家模块写入业务数据（如货币、道具、任务、关卡等）后，调用 `gm.resetModule`（单模块及 `all` 全模块）可安全清空模块数据并恢复初始状态，且 `player` 引用与后续资源添加/自省功能正常；
  - 验证传入未知模块名时返回 `ok=false` 且不破坏现有模块状态，`RunMode.PRODUCTION` 下拒绝调用。
- **AC-13 玩家快照 `gm.snapshot.*` 与强制落盘冷重载 `gm.flushAndColdReload` 验证（批次 C 新增）**：
  - 验证在线玩家通过 `gm.snapshot.save` 保存快照、修改玩家状态后再通过 `gm.snapshot.restore` 恢复，玩家等级/货币/模块状态精确回滚至快照时刻，且 `list` / `delete` 及容量上限淘汰正常；
  - 验证 `gm.flushAndColdReload` 先完成落盘再驱逐旧 `Player` 并从 DB 反序列化加载全新 `Player` 实例（`identityHashCode` 变化而持久化数据完整保留），当落盘失败时中止驱逐并保留原在线实例。
- **AC-14 非生产可控随机 `gm.rng` 确定性与边界回退验证（批次 C 新增）**：
  - 验证 `gm.rng.seed` 下连续执行 `Rnd.nextInt`、`Rnd.get`、`Rnd.hit`、`Rnd.randomIndex`、`Rnd.randomSubList` 等方法产生完全一致的可复现随机序列；
  - 验证 `gm.rng.sequence` 精确按预设序列返回结果，序列耗尽后平稳回退，调用 `gm.rng.reset` 后恢复默认随机，且 `RunMode.PRODUCTION` 下拒绝注入可控随机源。
- **AC-15 生产 `OPS_REPAIR` 具名修数、`dryRun` 零副作用 Diff、热更重扫与文档同步验证（批次 C 新增）**：
  - 验证 `repair.execute` 对在线玩家与离线玩家（含分布式锁与防登录并发检查）均可正确执行具名修数；
  - 验证 `dryRun=true` 时在线权威 `Player` 内存状态与离线 DB 存档零修改，且 `GmResult.diff` 准确返回修数前后字段级 JSON Diff；
  - 验证 `dryRun=false` 时产出结构化修数审计记录并可通过 `repair.auditLog` 查询；验证 `repair.rescan` 可幂等刷新 `@GmGroup` 动作与修数注册表；验证 `.ai-workspace/context/ai-coding.md` 第 12 节已同步更新。
- **AC-16 `simulationclient` `0x6f` 查询 API 与 `GmClientResult` 扩展验证（批次 D 新增）**：
  - 验证 `Client` 的 `fetchGmSchema`、`queryConfigTables`、`queryConfigList`、`queryConfigGet`、`fetchProtoCatalog`、`inspectPlayer` 均能正确构造对应 `0x6f000100`~`0x6f000108` 请求并反序列化响应 JSON；遇到空响应或非法 JSON 时抛出包含协议名与原始载荷摘要的受控异常；
  - 验证 `GmClientResult` 正确解析 `dryRun`、`diff` 字段，`getDataAsMap()`、`getDiffAsList()` 与 `requireOk()` 在成功与失败场景下行为符合预期。
- **AC-17 `WhiteBoxTestKit` 与 `ClientBaseScenarioTest` 黑白盒一体化原语验证（批次 D 新增）**：
  - 验证 `sendAndTrace` / `traceExecution` 自动完成 `gm.trace.start` -> 业务请求 -> `gm.trace.query` -> `gm.trace.stop` 闭环，`TracedResponse` 的 `assertNoServerErrors()` 与 `assertResourceDelta(...)` 在正常流水、净额不符、存在服务端 `ERROR` 事件时分别正确通过或抛出清晰断言异常，且请求异常时 `finally` 必停 Trace；
  - 验证 `inspectModule` / `inspectModuleField` / `assertModuleFieldEquals` 支持点分路径读取与断言（兼容 `*Module` 与短名）；验证 `flushAndColdReload()` 自动校验 `oldIdentityHash != newIdentityHash` 并触发重连同步；
  - 验证修改虚拟时钟或可控随机后，`cleanupAll()` 及 `ClientBaseScenarioTest` 的结束清理逻辑自动复位 `time.reset(allowBackward=true)`、`gm.rng.reset` 与 `gm.trace.stop`。
- **AC-18 `client-test.md` 规范同步与标准样板编译测试通过（批次 D 新增）**：
  - 验证 [`.ai-workspace/context/client-test.md`](.ai-workspace/context/client-test.md) 已完整补充五步黑白盒测试标准闭环与 API 指南；
  - 验证 `ClientWhiteBoxTemplateTest` 与全工程 `mvn -B -DskipTests test-compile` 编译通过，且 `WhiteBoxTestKitTest` 单元测试全部执行通过。