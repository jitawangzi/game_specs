# Brainstorm 草稿：`GmAndTestPlatform`（三批服务端拆分共识）

> 记录本轮 T3 需求收敛与三批拆分的最终人机共识，用于跨会话恢复与后续批次衔接。

## 最终决策总览

1. **测试端整体延后**：
   - 独立 `Test Agent`、`BotSession` 重构、免编译 YAML/JSON 场景执行器、覆盖率报告、MCP Server 以及“AI 自动编写/执行全量测试用例”整体延后至后续阶段。
   - 当前聚焦把 **GameServer 纯服务端底座** 做好，并把契约字段、配置查询、协议目录与观测接口预留到位。
2. **服务端三批拆分（A → B → C）**：
   - **批次 A（当前 T3 任务：`gm-test-platform-v1`）—— 协议与契约底座**：
     - 注解自描述 GM 内核（`-parameters` + `@GmGroup`/`@GmAction`/`@GmParam` + 带 `schemaVersion` 的 Schema 目录与 `GmResult`）
     - `RunMode` 三级安全矩阵（延续 `ServerContext` 默认 `PRODUCTION` 基线，保留 `0x77` 薄转发不新增功能）
     - 统一配置表查询 `config.*`（`tables` / `list` / `get`，统一映射、分页过滤与复杂字段序列化）
     - 协议目录与错误码自描述 `proto.catalog`（`PbProtocol` + `BaseHandler` + Protobuf JSON Schema + `ErrorMsgEnum`）
     - `BasePlayerModule.inspectState()` 与 `gm.inspect`（`OPS_SAFE` 只读白盒自省，预留 `player | global` 扩展点）
     - `0x6f` 结构化协议与 `TraceContext` 关联字段预留（`playerId + msgId/msgName + seq + timestampMs + traceId`）
     - `simulationclient` 最小辅助方法 `gm(action, jsonArgs) -> GmResult` + GM Schema 完整性元测试
   - **批次 B（后续任务）—— 人用工具（虚拟时钟 + Web 控制台）**：
     - `DateUtil`（含 `WeekSequenceUtils`/`MonthSequenceUtils`）跨平台虚拟时钟：补充梳理 `QuartzInitializer` 与 `SchedulerService` 全服定时任务依赖清单、非生产本地持久化时钟偏移防重启大回拨、默认只允许前拨（`allowBackward=true` 才允许回拨并给出 warning）、`kickClients` 默认 `false`。
     - `GameServer` 内置 `vertx-web` 控制台（避开 `17011` 与 `/runtime-identity`）：强制 **纯前端 + JSON API**（与 `0x6f` 同源调用 `GmDispatcher`，前端不写业务逻辑）；非生产支持 Schema 自动表单 + `gm-console/panels/*.html` 磁盘热刷新；生产绑定内网/回环且物理裁剪为 `OPS_SAFE` + `OPS_REPAIR`；保留 `gm.http.requireAuth` 可选开关。
   - **批次 C（后续任务）—— 白盒录制与生产修数**：
     - 非生产请求 `Trace` 录制（资源变动流水 `OpType` + 请求期 `ERROR` 日志采集 + `playerId/msgName/seq` 索引）
     - 默认反射 `resetForTest()`（特例模块覆写）
     - 非生产玩家本地快照 `gm.snapshot.*` 与 `gm.flushAndColdReload`
     - 非生产可控随机 `gm.rng`（基于 `Rnd` 注入可控随机源，归入批次 C 实现）
     - 生产 `OPS_REPAIR` 具名修数（离线加载防登录并发互斥、配合 `initHotUpdate` 热更新重扫、`dryRun=true` 零副作用 JSON Diff 预览、持久化审计日志）+ 更新 `ai-coding.md` 第 12 节。