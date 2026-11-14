# 服务端业务与平台规则：`GmAndTestPlatform`（批次 A：`gm-test-platform-v1`）

> **本任务定位（批次 A：协议与契约底座）**：本任务交付纯服务端底层契约与白盒协议底座——注解自描述 GM 内核、`RunMode` 安全矩阵与 `0x77` 薄转发、统一配置表查询 `config.*`、协议目录 `proto.catalog`、只读状态观测 `gm.inspect`、`0x6f` 结构化测试协议（含 Trace 关联字段预留）、以及 `simulationclient` 最小调用辅助与 Schema 元测试。  
> **分期边界**：虚拟时钟与 `GameServer` Web 控制台归入后续 **批次 B**；请求 Trace（资源流水 + ERROR 采集）、默认反射重置、非生产快照冷重载、可控随机 `gm.rng` 与生产 `OPS_REPAIR` 修数归入后续 **批次 C**；独立 `Test Agent` / AI 自动写用例与执行体系整体延后。  
> **兼容声明**：当前工程暂未运行于生产环境，优先采用简洁干净的新方案；保留 `runtime-verification.md` 依赖的 `runtimeIdentity <nonce>` 探针与既有测试基础入口。

---

## 1. 业务需求（BR-*）

### BR-01 基于 `RunMode` 的安全基线、动作分级与统一调度入口
1. 延续 [`ServerContext`](core/src/main/java/cn/game/core/base/ServerContext.java) 未配置时默认 `RunMode.PRODUCTION` 的安全基线，依据 `ServerContext.getRunMode()` 区分运行策略：
   - **`RunMode.PRODUCTION`（生产模式）**：
     - 启动期不向外部暴露注册任何 `DEV_TEST_ONLY` 动作，且调度入口执行二次硬校验拒绝；
     - 硬禁用 `0x6f` 模块非生产测试协议；
     - `0x77` 协议入口继续严格校验 `player.getData().getIsGm()`，仅开放 `OPS_SAFE`（及后续批次 C 接入的 `OPS_REPAIR`）。
   - **非生产模式（`DEV`、`TEST`、`CHECK`、`PRESSURE`）**：
     - 允许任意账号、任意来源 IP 执行 GM 命令与调用 `0x6f` 测试协议（跳过 `isGm` 与 IP 白名单拦截）；
     - 开放 `DEV_TEST_ONLY`、`OPS_SAFE`、`OPS_REPAIR` 全部动作层级；
     - 预留可选配置开关 `gm.http.requireAuth`（默认非生产 `false`，供后续批次 B 外网测试环境按需强制开启鉴权）。
2. 所有 GM 动作显式声明三级安全等级（`GmSecurityTier`）：
   - `DEV_TEST_ONLY`：测试辅助、时钟/重置/快照/自由诊断等非生产能力；
   - `OPS_SAFE`：只读玩家态与基础信息排查（如 `gm.inspect`、查询/合法运维指令）；
   - `OPS_REPAIR`：面向生产脏数据修复的具名动作等级（在批次 A 建立元数据与权限分级模型，具体修数动作与热更新闭环由批次 C 实现）。
3. **兼容收敛 `0x77`（[`GmHandler`](game/src/main/java/cn/game/games/net/game/gm/GmHandler.java)）**：保留既有 `0x77` 协议定义与入口不破坏潜在运维对接，但不再在 `0x77` 新增独立命令；`GmHandler` 中文本/通用 GM 指令改为**薄转发**至统一 `GmDispatcher` 执行同一套安全校验与玩家线程调度。

### BR-02 注解驱动的自描述 GM Schema 内核与 `-parameters` 契约
1. 重构 `GmRegistry` 与 `AbstractGm` 体系，建立按模块分组的注解式声明机制（模块分组注解、动作注解、参数注解），结合编译参数 `-parameters` 自动捕获真实参数名以减少样板注解。
2. 动作与参数元数据必须结构化描述：
   - 动作级：模块分组 `group`、唯一动作名 `action`、中文摘要与说明 `description`、安全等级 `tier`、副作用标记 `sideEffects`、幂等标记 `idempotent`、以及可选示例 `example`；
   - 参数级：参数名 `name`、语义类型 `type`（`int`/`long`/`double`/`boolean`/`string`/`json`/`enum`）、是否必填 `required`、默认值 `defaultValue`、关联配置表 `ref`（如 `Shop`）、枚举候选值 `options` 与说明 `description`。
3. 服务端启动完成及后续扩展类刷新时构建完整的机器可读 **GM Schema 目录（JSON）**，目录必须携带 **`schemaVersion`** 字段并按当前 `RunMode` 自动裁剪不可用动作。
4. 统一执行器同时支持：
   - **动作名 + 命名参数 JSON**（供结构化协议、后续 Web 控制台与测试 AI 使用）；
   - **带引号分词的文本快捷命令**（如 `time set "2026-05-01 04:59:55"`），彻底取代简单 `cmd.split(" ")`。
5. 所有 GM 动作统一返回结构化 **`GmResult`**，核心字段稳定包含：`schemaVersion`、`ok`、`errorCode`、`summary`、`warnings`（告警列表）、`data`（结构化载荷）、`traceId`、`elapsedMs`，并预留 `dryRun` 与 `diff` 字段供后续批次使用。
6. 清理 `TestHandler` 中闲置的 `1280` 线程池与 `MiscGm` 中硬编码本地路径及阻塞等待等历史遗留代码；凡涉及读取或修改玩家数据的 GM 动作，统一调度进目标玩家的 `Processor`（`IdVirtualThreadProcessor`）虚拟线程队列并遵循 `PlayerWriteGuard` 约束。
7. 新增 **GM Schema 元数据完备性检验（元测试）**：校验所有注册于新内核下的 GM 动作都具备完整非空的分组、说明、安全等级与可解析参数定义。

### BR-03 统一配置表协议查询（`config.*`）
1. 基于工程内统一注册于 [`WatchServiceManager`](util/src/main/java/cn/game/util/file/WatchServiceManager.java) 的配置管理器（`XxxManager` extends `ResourceListener`），通过反射通用接入全部静态配置表，**无需为每张表手写查询代码**。
2. 提供统一内建动作与协议能力（在非生产开放、生产模式下按 `OPS_SAFE` 权限受控）：
   - `config.tables`：列出全部已加载配置表名称、条数及核心主键/索引摘要；
   - `config.list`：按表名查询配置行，支持统一分页（`page`、`pageSize`，默认及上限受控）与字段精确过滤/关键词筛选（`filter`）；
   - `config.get`：按表名与整数 ID（或主索引）精准获取单行完整配置 JSON。
3. 制定**全表一致的 JSON 序列化契约**：返回结果带 `schemaVersion`、`table`、`total`、`page`、`pageSize`、`rows`；对配表常见的 `int[]`、`int[][]`、`Map` 等嵌套字段采用统一稳定的 JSON 数组/对象输出格式，避免不同配置表导出格式各异。

### BR-04 协议目录与错误码自描述（`proto.catalog`）
1. 基于 [`PbProtocol`](protocol/src/main/java/cn/game/protocol/protobuf/PbProtocol.java) 映射表、[`BaseHandler`](core/src/main/java/cn/game/core/net/socket/handler/BaseHandler.java) 实际注册的业务处理器（`CMD_INVOKERS`）、Protobuf Runtime Descriptor 以及 [`ErrorMsgEnum`](protocol/src/main/java/cn/game/protocol/manual/ErrorMsgEnum.java)，在启动期生成带 **`schemaVersion`** 的全服**协议目录（`proto.catalog`）**。
2. 协议目录输出包含：
   - **业务协议清单**：按高 8 位模块 ID 分组，列出所有已注册 `Request`、自动配对的 `Response`（`Request + 1 = Response`）及同模块 `Push` 的消息名、十六进制/十进制协议号、来源说明注释，以及基于 Descriptor 生成的请求/响应 JSON Schema；
   - **全局错误码字典**：导出 `ErrorMsgEnum` 全部枚举项的 `id`、`name`、`desc` 及断线标记（`disconnect`），使后续 Web 协议调试台与外部测试 AI 能直接按 JSON Schema 构包并理解服务端错误语义。

### BR-05 `gm.inspect` 只读白盒玩家态观测
1. 在 [`BasePlayerModule`](game/src/main/java/cn/game/games/core/BasePlayerModule.java) 新增标准化白盒观测契约方法 `inspectState()`：
   - 默认实现序列化当前模块核心持久化状态（或通过配置排除超大静态引用）；
   - 使用独立数据库分表的特殊模块（如 `alwaysStoreDataInStandaloneTable() == true`）可覆写该方法补充独立分表关键摘要数据。
2. 提供内建只读动作 **`gm.inspect`**（安全等级 **`OPS_SAFE`**）：
   - 支持参数 `playerId`（必填或取当前会话玩家）、`modules`（可选模块名列表，为空则返回摘要或指定模块集）及预留扩展参数 `scope`（本期实现 `player`，接口层兼容预留 `global`）；
   - 在目标玩家虚拟线程队列内以只读方式采集并返回真实服务端内存状态 JSON。

### BR-06 `0x6f` 结构化测试通信协议与 Trace 关联字段预留
1. 在 [TestMsg.proto](protocol/src/main/proto/TestMsg.proto) 中严格遵循 [proto-rules.md](.ai-workspace/context/proto-rules.md)（`Request + 1 = Response`、`0x6f` 模块号段分配及 `protocol.bat` 编译生成）新增结构化测试控制与观测协议：
   - 获取 GM Schema 目录（支持返回裁剪后的 JSON 与 `schemaVersion`）；
   - 执行结构化 GM 命令（传入 `action` + 命名参数 JSON 与可选 `targetPlayerId`，返回完整 `GmResult` JSON）；
   - 查询游戏配置表（`config.tables` / `config.list` / `config.get` 结构化交互）；
   - 获取协议与错误码目录（`proto.catalog`）；
   - 白盒观测玩家状态（`gm.inspect`）。
2. **Trace 关联契约预留（对接后续批次 C）**：在 `0x6f` 结构化响应包装与内部测试请求上下文中统一预留 **`playerId`、`msgId`、`msgName`、`seq`、`timestampMs`、`traceId`** 关联元数据，保证后续接入“业务请求 Trace + 资源流水 + ERROR 日志捕获”时无需破坏本批次已发布的 `0x6f` 契约。
3. 保留 `TestGmCmdRequest_6f000001` / `TestGmCmdResponse_6f000002` 对 `runtimeIdentity <nonce>` 探针及带引号快捷命令文本的正常处理，并在 `debugInfo` 中回传结构化 `GmResult` JSON。

### BR-07 `simulationclient` 最小辅助调用入口
1. 暂不启动独立 `Test Agent` 服务与完整测试框架改造，仅在 [`ServerTestContext`](simulationclient/src/main/java/cn/game/simulation/client/ServerTestContext.java)（或公共客户端会话工具）提供一个轻量的通用协议辅助方法 `gm(action, jsonArgs) -> GmResult`（底层走真实 WS `0x6f` 结构化请求）。
2. 该最小辅助方法既作为本批次端到端协议验收（AC-05）的直接驱动入口，也让后续人工与 AI 业务开发无需再为每个新功能手写特化测试收发代码。

---

## 2. 异常与边界规则（EX-*）

- **EX-01 生产环境硬拒绝与权限兜底**：在 `RunMode.PRODUCTION` 下，禁止暴露与调用 `0x6f` 非生产测试协议及所有 `DEV_TEST_ONLY` 动作；任何绕过触达执行入口均强制抛出 `ErrorMsgEnum.production_gm_not_allow`。`0x77` 运维协议在 `PRODUCTION` 下必须严格校验 `player.getData().getIsGm()`，未通过抛出 `ErrorMsgEnum.gm_not`。
- **EX-02 参数、命令与目标玩家错误隔离**：请求未知 GM 动作、缺少必填参数、参数 JSON/文本格式非法、参数类型无法转换、目标 `playerId` 不存在或离线未加载时，必须返回明确 `GmResult(ok=false)` 与对应错误码，禁止部分脏写，且禁止未捕获异常传播导致玩家虚拟线程或网络接收线程中断。
- **EX-03 配置查询与目录体量保护**：`config.list` 对未知表名、非法过滤字段名返回清晰业务错误（`GmResult(ok=false)`）；分页 `pageSize` 必须设置服务端安全上限（如单页上限截断或拒绝超大页），防止单次序列化大表造成内存尖峰或 WS 单包超限。
- **EX-04 只读自省零副作用约束**：`gm.inspect` 与 `BasePlayerModule.inspectState()` 严禁修改玩家或模块的任何业务字段、触发懒加载写库、或破坏 `PlayerWriteGuard` 正常读写生命周期；内部序列化失败时仅记录诊断信息并针对异常模块返回受控错误节点，不拖垮其他模块观测。

---

## 3. 验收标准（AC-*）

- **AC-01 协议生成与工程编译通过**：[TestMsg.proto](protocol/src/main/proto/TestMsg.proto) 经根目录 `protocol.bat` 成功生成且无协议号/命名冲突；全工程 `mvn -B -DskipTests compile` 与 `mvn -B -DskipTests test-compile` 全部编译通过。
- **AC-02 内核、元测试与 `RunMode` 隔离验证**：
  - GM Schema 元测试运行通过，断言所有新内核注册动作均有完整自描述与安全等级；
  - 单元测试验证带引号分词解析、`-parameters` 参数绑定、结构化 `GmResult`（含 `schemaVersion` 与预留关联字段）、以及 `RunMode.PRODUCTION` 拒绝 `DEV_TEST_ONLY`/`0x6f`/非 `isGm` 账号，而 `DEV`/`TEST` 模式放行任意账号；
  - 验证 `0x77` 薄转发与新 `GmDispatcher` 行为一致。
- **AC-03 `config.*` 与 `proto.catalog` 合约验证**：测试验证通过 `config.tables` 发现已注册配置表、通过 `config.list` 分页/过滤获取 `Shop` 等表且复杂数组字段 JSON 一致、`config.get` 精准命中与缺 ID 报错；验证 `proto.catalog` 返回 `schemaVersion`、已注册协议列表、JSON Schema 与全量 `ErrorMsgEnum` 字典。
- **AC-04 `gm.inspect` 只读白盒与并发安全验证**：验证 `gm.inspect` 可在玩家虚拟线程中安全读取常规模块及独立分表模块状态，且连续多次调用前后玩家持久化数据与脏状态完全不变（无副作用）。
- **AC-05 `0x6f` 端到端协议与最小客户端辅助闭环**：通过 `simulationclient` 最小 `gm(action, jsonArgs)` 走真实 WS `0x6f` 协议链路，完整走通获取 GM Schema、`config.list`、`proto.catalog`、执行 GM 命令并解析 `GmResult`、执行 `gm.inspect`，同时验证既有 `runtimeIdentity <nonce>` 探针不受影响。