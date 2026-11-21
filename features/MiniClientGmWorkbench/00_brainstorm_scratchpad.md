# 头脑风暴记录：`MiniClientGmWorkbench` (`mini-client-gm-v1`)

## 1. 背景与定位
- 既有 `GmAndTestPlatform`（批次 A~D）已交付服务端 GM Schema 内核、配置查询、协议目录、Trace、虚拟时钟、模块重置、快照/冷重载、可控随机及 `simulationclient` 白盒 SDK。
- 面向程序开发、QA 测试及后续“专职测试 AI”，需要一层偏客户端/调试工作台形态的上层能力：支持从 GM 主页按功能进入每个功能的专属 GM + 协议 Mini 客户端界面，选择协议后动态渲染类型化输入表单并模拟发包，同时暴露统一的 HTTP JSON 接口供测试 AI 复用。
- 用户选择另开独立 T3 功能 `MiniClientGmWorkbench`，由当前会话完成需求与设计门禁批准并 Suspend 交接，后续由其他账号执行 T3 实现与验收。

## 2. 澄清轮次 Q&A 共识（用户答复：`全部A，确认`）
1. **Q1（功能模块划分与扩展方式）→ 选择 A**：
   - 全服自动按 `.proto` 模块（`@MessageModule`、模块注释、已注册 Handler）生成功能模块导航页与专属工作台，避免手工逐个维护名单遗漏功能；
   - 自动将同模块/关键字相关的 `@GmAction`（如重置数据、发奖、时间调试、模块 Inspect）和 `gm-console/panels/` 磁盘定制 HTML 片段挂接进对应功能工作台。
2. **Q2（模拟发包玩家上下文与回包捕获）→ 选择 A**：
   - 要求指定在线目标 `playerId`（并发提供在线/测试玩家快捷列表与快捷辅助测试登录能力），进入玩家虚拟线程邮箱走真实 Handler 逻辑执行；
   - 在请求执行窗口内做无侵入捕获（同时捕获 `client.sendProtocol` 与 `player.getGameClient().sendProtocol` 的 Response / ErrorPush / Push），默认不打断真端 WebSocket 连接，提供可选 `mirrorToRealClient` 开关同步镜像到真实客户端。
3. **Q3（测试 AI 协同边界，v1）→ 选择 A**：
   - `v1` 随网页工作台一并交付服务端通用协议模拟与功能目录 HTTP API（同步聚合返回 `response`、`pushes`、`errorCode/errorName/errorDesc`、`trace`、`diff`）；
   - 前端提供“一键导出请求 JSON / curl / `simulationclient` 白盒测试代码草稿”，供开发/QA 与未来测试 AI 无缝复用；全自动 AI 调度器留待后续演进。