# Task3 / s3e-payment-enable-preflight

本任务按T2默认执行。需求依据为本轮明确Task3授权；Task4超时边界和Task5历史清单不在范围。现有S3D完成实现保留，基线bbfa5815762f594e22dd5e02ca0882f5abee4ab2。不提交或推送。

验收点：

- 用权威V1 DDL检查全部claim/receipt字段、signed整数、长度/字符集/排序规则/NOT NULL/默认值/生成字段及独立完整唯一约束；拒绝额外字段/唯一键/约束，三表必须InnoDB基础表。容差仅整数显示宽度、字段顺序和非唯一索引/SDK唯一索引名，依据和限制同步架构S3E。
- lookup与claim均检查，无缓存；无效schema在claim/奖励/Charge/保存前拒绝，claim后/奖励前的并发DDL仍需部署fence，不宣称消除TOCTOU。
- 只读有界预检报告版本、观察签名、固定诊断和外部阻断；无DDL/激活/清理/自动回填/补偿/解冻能力，默认OFF。
- 全部既有194方法+新用例逐方法fresh执行；真实Game/Login验收及随机自有表DDL变体，不修改生产新表，不触及其他业务账号。配置每轮新获取、私有ACL、全字符Properties转义、finally删除；精确夹具冷查清空。

实现设计以doc/01_系统架构设计全景文档.md的S3E、操作/验证以doc/02_开发流程与研发规范手册.md的S3E为准。本功能没有现存已批准01/06文档需要重置，不补建T3规格。expected清单见game/src/test/resources/payment-schema-expected.json与payment-schema-database-expected.json；原expected文件不删减。evidence/fixture-plan.json按实际每方法夹具结构列计数，不替代真实JUnit/冷查。

独立控制器验证命令：`pwsh -NoProfile -File ./.ai-workspace/specs/features/ServerArchitectureAndAgentReadiness/tasks/s3e-payment-enable-preflight/evidence/run-review-tests.ps1 -Mode All`。原始日志/XML仅私有runtime；开发报告保留精确路径、input refs、计数及边界。独立审核由Studio与AGY gemini-3.8-flash-high执行，开发不替代审核、不关闭BUG。
