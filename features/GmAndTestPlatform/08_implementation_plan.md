# 服务端 GM 与测试平台（批次 B）实施计划

- Feature: `GmAndTestPlatform`
- TaskId: `gm-test-platform-b`
- Tier: `T3`
- 依据需求: [01_server_rules.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/01_server_rules.md) (`sha256: 43b154792c63d62bb11f36f77abf99bde9ada8126d0ef218ba9884a967108f52`)
- 依据设计: [06_design_contract.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/06_design_contract.md) (`sha256: b401d692e053ef55bc1864c832d36e5232b85a1b25f54bc81ca92d33eeae7df3`)
- 影响契约: [04_change_impact.json](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/04_change_impact.json)
- 测试计划与覆盖契约: [05_test_plan.md](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/05_test_plan.md)、[05_test_coverage.json](file:///D:/work-all/game/server/.ai-workspace/specs/features/GmAndTestPlatform/05_test_coverage.json)
- 工程约束: `.ai-workspace/context/coding-style.md`、`.ai-workspace/context/proto-rules.md`、`.ai-workspace/context/config-rules.md`

---

## 交付切片划分原则（Superpowers T3 Task 粒度）

依据 `superpowers-adapter.md`「writing-plans Task 粒度」：紧耦合切片合成单个 Task，独立交付/几乎不重叠文件集按粗粒度划分为 2 个交付切片（每个 Task 独立经过 实现者 -> 编译证据 -> 独立内审 闭环，内部由多个 2-5 分钟 TDD Step 驱动）：

1. **Task 1：跨平台 JVM 虚拟时钟内核、时间工具类收敛、非生产文件持久化与跨周期一站式结算**（`util` + `game` 时钟服务与 GM 指令）
2. **Task 2：`GameServer` 内建纯前端 JSON 驱动 Web 控制台、磁盘面板热重载与多重安全门禁**（`game` Web 路由、API、安全中间件与静态资源）

---

## Task 1：跨平台 JVM 虚拟时钟内核、时间工具类收敛、非生产文件持久化与跨周期一站式结算

### 1. 覆盖条款
- 业务需求：`BR-08`、`BR-09`、`EX-05`、`EX-06`、`AC-06`、`AC-07`
- 设计契约：`DC-10`、`DC-11`、`DR-05`、`TW-02`
- 覆盖用例：`TC-B06-VIRTUAL-CLOCK-UTILS`、`TC-B06-TIME-SETTLEMENT`、`TC-B07-BACKWARD-GUARD-PERSIST`

### 2. 精确改动文件清单
1. `util/src/main/java/cn/game/util/DateUtil.java`：
   - 增加线程安全 `AtomicLong offsetMillis = new AtomicLong(0L)` 毫秒偏移量；
   - 新增虚拟时钟核心基础访问接口：`currentTimeMillis()`（`System.currentTimeMillis() + offsetMillis.get()`）、`currentTimeSeconds()`、`nowDateTime()`、`nowDate()`、`nowTime()`、`nowDateObj()`；
   - 新增偏移控制方法：`getTimeOffsetMillis()`、`setTimeOffsetMillis(long)`、`addTimeOffsetMillis(long)`、`resetTimeOffset()`；
   - 全量收敛内部 16 处无参直调系统时钟的工具方法，消除任何裸调 `System.currentTimeMillis()`、`LocalDateTime.now()`、`LocalDate.now()`、`LocalTime.now()`、`new Date()`。
2. `util/src/main/java/cn/game/util/WeekSequenceUtils.java`：
   - 将 `getCurrentWeekIndex()`、`isSameWeekWithNow()`、`isCrossWeekWithNow()`、`diffWeeksWithNow()` 内部的 `LocalDate.now()` 收敛至 `DateUtil.nowDate()`。
3. `util/src/main/java/cn/game/util/MonthSequenceUtils.java`：
   - 将 `getCurrentMonthIndex()`、`isSameMonthWithNow()`、`isCrossMonthWithNow()`、`diffMonthsWithNow()` 内部的 `LocalDate.now()` 收敛至 `DateUtil.nowDate()`。
4. `game/src/main/java/cn/game/games/net/cross/guild/GuildManager.java`：
   - 将公会跨天定时检查中的 `System.currentTimeMillis()` 收敛为 `DateUtil.currentTimeMillis()`。
5. `game/src/main/java/cn/game/games/net/game/gm/VirtualClockService.java`（新增）：
   - 单例服务，管理 JVM 虚拟时钟偏移变更；
   - 负责非生产环境（`!RunMode.PRODUCTION`）将当前偏移量自动持久化落盘至本地文件（默认工作区相对路径 `logs/virtual-clock.properties`，可通过 `-Dgm.clock.stateFile` 定制），并在启动期恢复；
   - 生产环境硬阻断（`RunMode.PRODUCTION`）：禁止读取/写入本地时钟状态文件，任何修改时钟方法直接抛出 `LogicException(ErrorMsgEnum.production_gm_not_allow.ID)`；
   - 倒退保护门禁：目标时间小于当前虚拟时间（含正偏移归零）且未显式指定 `allowBackward=true` 时硬拦截报错；指定 `allowBackward=true` 时放行并在返回的告警列表中包含时间倒退风险说明；
   - 启动与登录超前告警：检测到玩家存档 `refreshDay > DateUtil.getDay()` 时输出清晰 `WARN` 告警；
   - 一站式跨周期结算：当调时快进跨越自然日、5点业务日、周、月边界时，在在线玩家虚拟线程队列（`PlayerHelper.addTask` / `PlayerWriteGuard`）内有序更新 `offlineTime`、触发 `PlayerHelper.refresh`、向全局及玩家广播 `SystemTimeChange`、`NewDay`、`NewWeek`、`NewMonth` 事件；
   - `kickClients` 策略：默认 `false` 向在线玩家推送 `PlayerResetPush_01100016`；显式 `true` 时断开连接。
6. `game/src/main/java/cn/game/games/net/game/gm/TimeGm.java`（新增）：
   - 注解驱动声明 `@GmGroup(value="time", description="跨平台虚拟时钟指令集")`；
   - `@GmAction(action="time.status", tier=GmSecurityTier.DEV_TEST_ONLY, scope=GmScope.GLOBAL)`
   - `@GmAction(action="time.offset", tier=GmSecurityTier.DEV_TEST_ONLY, scope=GmScope.GLOBAL)` 支持 `+1d`、`+2h30m`、`-30m` 或毫秒偏移
   - `@GmAction(action="time.set", tier=GmSecurityTier.DEV_TEST_ONLY, scope=GmScope.GLOBAL)` 设置目标时间字符串
   - `@GmAction(action="time.reset", tier=GmSecurityTier.DEV_TEST_ONLY, scope=GmScope.GLOBAL)` 归零恢复物理时钟
7. `game/src/main/java/cn/game/games/net/game/gm/command/PlayerGm.java`：
   - 重构既有 `time` 兼容文本命令，将原来调用 Linux root `LinuxTimeShift.main` 的底层实现改写为直接委托 `VirtualClockService` 执行，支持可选参数 `allowBackward`（默认 `false`）与 `kickClients`（默认 `false`），在 Windows/macOS/Linux 本地开发机零特权跨平台可用。
8. `game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java`：
   - 在 `refreshDay` 及登录刷新时检测玩家 `refreshDay > DateUtil.getDay()` 时输出 `WARN` 日志。
9. `game/src/main/java/cn/game/games/core/GameServer.java`：
   - 在 `start()` 启动链路中调用 `VirtualClockService.getInstance().initOnStartup()` 恢复非生产时钟偏移。
10. 测试用例（TDD）：
    - `util/src/test/java/cn/game/util/DateUtilVirtualClockTest.java`（`TC-B06-VIRTUAL-CLOCK-UTILS`）
    - `game/src/test/java/cn/game/games/net/game/gm/VirtualClockServiceTest.java`（`TC-B06-TIME-SETTLEMENT`、`TC-B07-BACKWARD-GUARD-PERSIST`）

### 3. TDD 执行步骤（Step 1 ~ Step 5）
- **Step 1（先红）**：在 `util` 模块新建 `DateUtilVirtualClockTest.java`，编写断言 `DateUtil` 偏移后 16 个当前时间方法及周/月工具类联动的测试，运行确认失败（RED）。
- **Step 2（实现跑绿）**：在 `DateUtil`、`WeekSequenceUtils`、`MonthSequenceUtils` 中实现毫秒偏移量与全量时间调用收敛，重新运行 `DateUtilVirtualClockTest` 确认通过（GREEN）。
- **Step 3（先红）**：在 `game` 模块新建 `VirtualClockServiceTest.java`，编写正向偏移跨周期结算、倒退门禁拦截、`allowBackward=true` 告警、非生产本地文件落盘与启动恢复、损坏文件容错、`refreshDay` 超前告警、以及生产环境硬阻断测试，确认失败（RED）。
- **Step 4（实现跑绿）**：实现 `VirtualClockService.java`、收敛 `GuildManager`、在 `PlayerHelper` 中增加超前告警、实现 `TimeGm.java` 并重构 `PlayerGm.java` 中的 `time` 文本指令，在 `GameServer#start` 中挂载启动恢复，运行 `VirtualClockServiceTest` 确认全部通过（GREEN）。
- **Step 5（编译与执行证据）**：
  - 运行真实构建命令：
    - `Task Run -Profile compile`
    - `Task Run -Profile compile-tests`
    - `Task Run -Profile unit`（或指定批次执行 `DateUtilVirtualClockTest` 与 `VirtualClockServiceTest`）
  - 获取 `exitCode=0` 与 `BUILD SUCCESSFUL` 编译证据，交由 `implementation-auditor` / `logic-auditor` 独立内审。

---

## Task 2：`GameServer` 内建纯前端 JSON 驱动 Web 控制台、磁盘面板热重载与多重安全门禁

### 1. 覆盖条款
- 业务需求：`BR-10`、`BR-11`、`EX-07`、`EX-08`、`AC-08`、`AC-09`、`AC-10`
- 设计契约：`DC-12`、`DR-06`、`TW-01`、`TW-03`
- 覆盖用例：`TC-B08-WEB-CONSOLE-API`、`TC-B09-PANEL-HOT-RELOAD-SECURITY`、`TC-B10-WEB-CONSOLE-PROD-AUTH`、`TC-A02-META-SCHEMA`

### 2. 精确改动文件清单
1. `game/pom.xml`：
   - 引入 `io.vertx:vertx-web` 依赖（复用根 POM 已声明的 Vert.x 版本，不引入多余依赖）。
2. `game/src/main/java/cn/game/games/net/game/gm/web/GmWebConsoleServer.java`（新增）：
   - 基于 `vertx-web` 构建轻量 HTTP 控制台服务；
   - 读取配置项：`gm.http.enabled`（默认 `true`）、`gm.http.port`（默认 `18080`）、`gm.http.host`（非生产默认 `0.0.0.0`，生产环境强制收敛见下）；
   - 端口保护：若配置端口为 `17011`（`RuntimeIdentity` 专用探针端口）或 `<= 0`，强制拒绝使用并安全回退至默认端口，彻底杜绝干扰探针协议；
   - 生产态回环收敛：`RunMode.PRODUCTION` 下强制绑定 `127.0.0.1`（拒绝 `0.0.0.0`）；
   - API 路由（100% 委托批次 A 底座，后端零特化业务）：
     - `GET /gm-console/api/bootstrap`：返回当前环境运行状态（`serverId`、`runMode`、`requireAuth`、`virtualClock` 状态）、按当前 `RunMode` 裁剪的 GM Schema 目录、以及可用自定义面板列表；生产模式下物理剔除所有 `DEV_TEST_ONLY` 动作；
     - `POST /gm-console/api/execute`：接收 JSON 请求体（`action` + 结构化 `args` 或 `cmd` 文本命令），复用 `GmDispatcher` 进行权限检查与玩家虚拟线程调度，返回标准 `GmResult` JSON；生产模式下调用 `DEV_TEST_ONLY` 动作硬返回 `production_gm_not_allow`；
     - `GET /gm-console/api/panels`：返回可用自定义面板元数据；
     - `GET /gm-console/panels/<name>`：读取指定自定义 HTML 面板片段（非生产动态读取磁盘，生产禁用）；
     - `GET /gm-console` 与静态资源：提供单页 Web 控制台静态资源；
   - HTTP 鉴权中间件：`gm.http.requireAuth` 开关（生产强制 `true`，非生产默认 `false`）；开启时比对 `X-GM-Token` 请求头，采用常量时间比对（`MessageDigest.isEqual`），未授权返回 HTTP 401/403 及 `GmResult(ok=false)`。
3. `game/src/main/java/cn/game/games/net/game/gm/web/GmConsolePanelLoader.java`（新增）：
   - 管理非生产自定义 HTML 面板扫描与加载；
   - 动态磁盘热重载：非生产模式下每次请求直接读取磁盘文件（默认 `gm-console/panels/` 目录），免重启生效；
   - 路径穿越防护：文件名必须匹配正则 `^[a-zA-Z0-9_-]+\.html$`，且使用 `Path.normalize()` 严格校验规范化路径必须位于受控根目录内，彻底防御 `..` 穿越；
   - 生产模式禁用：`RunMode.PRODUCTION` 下直接返回空列表与 404，不加载任何外部磁盘文件。
4. `game/src/main/resources/gm-console/index.html`（新增）：
   - 纯前端现代化单页控制台，内嵌简洁 CSS/JS；
   - 包含 Schema 自动表单渲染工作台（按分组展示动作、自动生成类型控件、支持 example 一键填充与全局绑定 playerId）、虚拟时钟快捷控制栏（时钟状态展示、快捷时间快进、`allowBackward` 开关）、以及只读自省/配表/协议内置视图；
   - 提供公共前端 SDK `window.GmConsole.execute(action, args)`。
5. `game/src/main/resources/gm-console/panels/quick-test-panel.html`（新增）：
   - 示例自定义测试面板片段，演示调用公共 SDK 执行 GM 动作。
6. `game/src/main/java/cn/game/games/core/GameServer.java`：
   - 在 `start()` 启动链路末尾挂载 `GmWebConsoleServer.getInstance().startIfEnabled()`。
7. 测试用例（TDD）：
   - `game/src/test/java/cn/game/games/net/game/gm/GmWebConsoleServerTest.java`（`TC-B08-WEB-CONSOLE-API`、`TC-B09-PANEL-HOT-RELOAD-SECURITY`、`TC-B10-WEB-CONSOLE-PROD-AUTH`）
   - `game/src/test/java/cn/game/games/net/game/gm/GmSchemaCompletenessTest.java`（更新断言批次 B 新增动作自描述与生产裁剪，`TW-01`）

### 3. TDD 执行步骤（Step 1 ~ Step 6）
- **Step 1（构建配置）**：修改 `game/pom.xml` 增加 `io.vertx:vertx-web` 依赖，编译确认无版本与包冲突。
- **Step 2（先红）**：新建 `GmWebConsoleServerTest.java`，编写面板加载与路径穿越测试（`TC-B09`），确认失败（RED）。
- **Step 3（实现跑绿）**：实现 `GmConsolePanelLoader.java`，运行测试确认路径穿越防御与磁盘热重载通过（GREEN）。
- **Step 4（先红）**：在 `GmWebConsoleServerTest.java` 中增加真实 HTTP Server 端点启动（绑定随机空闲端口）、`bootstrap` API、`execute` API 转发至 `GmDispatcher`、端口 17011 保护、生产态回环收敛、生产态 `DEV_TEST_ONLY` 动作硬拒绝与 Schema 裁剪、以及 HTTP Token 鉴权测试（`TC-B08`、`TC-B10`），确认失败（RED）。
- **Step 5（实现跑绿）**：实现 `GmWebConsoleServer.java`、编写 `index.html` 与 `quick-test-panel.html` 静态资源、在 `GameServer#start` 中挂载启动，运行 `GmWebConsoleServerTest` 确认全部通过（GREEN）。
- **Step 6（元测试回归与编译证据）**：
  - 更新 `GmSchemaCompletenessTest.java` 覆盖批次 B 新增动作元数据；
  - 运行全模块编译与测试套件：
    - `Task Run -Profile compile`
    - `Task Run -Profile compile-tests`
    - `Task Run -Profile unit`
  - 获取编译通过证据，交由 `implementation-auditor` / `logic-auditor` 独立内审。

---

## 收尾与整体验证（Superpowers 收尾）

1. 全部 Task 编译与内审通过后，更新 `05_test_coverage.json` 状态为 `VERIFIED`，调用 `workflow-state.ps1 -Operation ValidateTestCoverage` 校验覆盖完整性；
2. 显式调用 `superpowers:requesting-code-review`，派发整体代码审查；
3. 调用 `superpowers:verification-before-completion`，执行 `Task Run` 留存全量验证证据；
4. 调用 `pwsh -NoProfile -File ./ai-sop.ps1 Task -Operation Complete -Feature GmAndTestPlatform -TaskId gm-test-platform-b -Agent ANTIGRAVITY` 完成交付。
