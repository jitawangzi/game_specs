# Task4 / s3e-payment-database-timeout-boundaries

本次T2默认；需求依据为当前明确Task4授权，源基线cff01a4a、规格基线d674e18。Task3已DONE不接管；不提交、不推送、不修改Apollo/生产DDL/开关/真实平台/业务账号，无历史盘点或自动补偿/解冻/重放。

验收依据与设计在既有架构/研发手册Task4段落，未修改已批准01/06语义，不补建T3全套。验收点：

- 核实Game实际SpringApolloLoader/Hikari/版本和配置优先级，保留池60000ms配置，不以Login Druid推断Game。有限本地acquire/network/query/total预算，非法配置及不支持边界在Mapper前失败；未知数据源/驱动不假装有保证。
- 每个操作共用一个单调截止点，包括schema各SELECT、聚合写入、凭证及commit/rollback。JDBC和Spring保持原工厂/数据源绑定身份与聚合+receipt同连接原子事务，不修改共享工厂或池。
- Mapper前明确失败可NOT_WRITTEN；Mapper/commit后失败或迟到确认保守UNKNOWN，真实调用退出前不完成实际Future，不释放保存写权/允许重放；已确认提交不因资源恢复失败抹除。失败或未结束事务禁止autocommit恢复隐式提交。
- 网络/自动提交/只读/隔离级别及连接私有查询取消策略恢复并核对，失败必须物理废弃。Hikari摘除先于物理强制关闭，不在摘除后再次关闭代理。生产诊断不以Future.cancel替代JDBC终止；12秒为共享数据库预算，DNS/驱动/OS暂停/池自身物理创建线程无硬实时或回滚证明。
- fresh全部既有213方法及新15单元/7数据库方法，共235方法；精确expected无缺失/额外/重复/skip。实际Hikari饱和、真实锁socket等待和慢SQL超时，与提交ack丢失/迟到、驱动不支持和恢复故障注入分别记录；两条事务路由均覆盖。
- 真实两库回归每轮新读Apollo jdbc，私有ACL配置全字符Properties转义、finally删除、Log4j file:///私有日志。随机32hex表+owner注释、唯一player/order fixture、按归属清理并新连接冷查；失败证据永久保留。

独立控制器命令：`pwsh -NoProfile -File ./.ai-workspace/specs/features/ServerArchitectureAndAgentReadiness/tasks/s3e-payment-database-timeout-boundaries/evidence/run-review-tests.ps1 -Mode All`。Compile为fresh六模块clean test-compile，Test为181 Game+13 Login，Database为37 Game+4 Login。Fixture计划按每方法实际循环计算，不沿用旧成功。

首次单元失败为URL/Properties优先级假设与本机8.0.26不符，已按实际驱动解析结果实现双层验证；失败记录保留。首次真实库失败暴露Hikari摘除后代理close恢复异常及测试未等待异步失败通知，修复与复测记录保留。旧失败轮留下三个本任务归属随机表（runtime gate ad83af2e153a4f3c82a767cbb055c0ea）；精确清理命令被自动审批以blocked by policy拒绝，未绕过，详见私有controller报告。当前轮fixtureColdEmpty只声明该轮已执行的夹具，不隐藏旧轮遗留。

独立Studio gate及指定AGY gemini-3.8-flash-high只读审核由控制器执行，开发不宣称审核通过、不关闭BUG。报告位于.ai-workspace/.runtime/controller-reports/s3e-payment-database-timeout-boundaries.json，包含源/spec/input路径和哈希、实测范围及限制；runtime不进入源提交，保留原.ai-sop暂存及用户原有未跟踪目录。
