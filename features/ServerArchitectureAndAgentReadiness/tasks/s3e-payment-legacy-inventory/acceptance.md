# Task5 / s3e-payment-legacy-inventory

T2默认，需求依据为本轮明确Task5授权；源基线218dfd79，当前原生会话01a182ce-ec3d-7513-9557-4285963af7b1 / Agent CODEX。既有Task3/Task4 DONE不恢复；不提交、不推送，保留原.ai-sop暂存及未跟踪资产。原失败fixture清理由控制器另行完成，本轮不复用/删除它们。

验收范围与设计已同步既有架构/研发手册Task5段，不重写已批准01/06。本轮验收点：

- 显式不同订单的正player/order清单最多100、页大小1–10、排序及绑定清单的cursor；拒绝缺省、重复、溢出、未知参数、跨清单游标；末尾空页不连接。不发现账号/全库扫描。
- 读取两库原始持久行及当前durable，无Player/PlayerModule初始化/hook/保存/奖励/通知。复用归档严格JSON、清理V1全字段/身份及原durable校验；未来版本、历史finish、pending/UNKNOWN、身份冲突、损坏、缺依赖和有效当前持久状态分别保守计数。
- 所有canDelete/canResend/canBackfill恒false，缺热单不从归档/回执推断。本版不接受归档输入；无补建/重放/删除/解冻/退款/开关或远程配置修改。
- 私有无链接绝对配置<=64KiB，复用Task4有限连接/URL/只读和共享12秒预算；Game4MiB/各durable正文4MiB、Login SDK764字节、固定聚合报告<12000字节。发生读取/超时错误立即停页，保留覆盖，失败项游标不前进；跨库/跨页非原子，局部一致不证明平台终态或旧写入者/UNKNOWN隔离。
- fresh完整235旧方法 + 13单元 + 7两库 = 255，严格一一匹配expected，无缺失/额外/重复/skip。新库验收仅四张随机后缀且comment归属表，各方法一组，精确独有主键；前后全字段字节相等、真实慢SQL/实际连接失败及子JVM0/1/2退出契约；comment核对后清理、新连接冷查所有表不存在。

独立控制器运行 evidence/run-review-tests.ps1 -Mode All；Compile/Test/Database可分别用于开发留证。重用Task4逐方法/fresh六模块/私有配置/输入稳定及fixture计划方法，未修改旧gate。独立Studio gate及AGY gemini-3.8-flash-high只读审核由控制器执行，开发不宣称审核通过、不关闭BUG。报告目标.ai-workspace/.runtime/controller-reports/s3e-payment-legacy-inventory.json；源/spec及引用.artifacts/inputs分别精确清单，不含runtime或基线.ai-sop。
