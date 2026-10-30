# S4 request timing baseline — T2

需求依据为本轮明确Task2授权。Feature=ServerArchitectureAndAgentReadiness，TaskId=s4-request-timing-baseline，Agent=CODEX，nativeSessionId=01a18364-532c-73e0-b09e-f7db1331d52d；新任务Start成功后才修改。源基线5196006d，protocol95bd316保持不变。StudioTask1由控制器报告已提交9a2ff09并加载；开发不修改Studio。没有给定BUG编号，不发明编号或关闭BUG。

验收/设计同步在现有doc/01与doc/02新增S4段，不重置其他历史T3批准、不重写整套规格：

- 固定维度有界单调计时默认关闭；生产路径不执行可注入observer/日志，不增加线程/队列/业务身份索引。争用丢样明确计数，拉取复用ExecutionMonitor。既有监控重复采样累计错误一并修正为当前邮箱合计。
- 严格区分实际边界：已解码入口至首个同连接/seq相邻响应或错误帧写入完成；排队/每次execute/实际提交/等待；worker排队/实际工作/等待；专用连接/SQL调用；保存事务；唯一快照JSON；RPC传输及解码。相邻响应限制、异步脱离作用域、未完成写、NO_RESPONSE/REJECTED边界、重叠范围与计数/直方图近似均在架构说明。
- mailbox串行/fast/retry/reject/ErrorOrigin、等待超时不取实际执行权、保存FIFO及UNKNOWN、支付保留/持久去重/归档默认OFF全部沿用。无数据库或执行器重构、协议/DDL/池/安全/远程开关变更。
- 确定性注入时钟、并发CAS结束/重置/快照、遥测故障、响应跨连接/序号及嵌套/异常清理、无响应/写失败、队列满/关闭/业务异常、真实worker超时迟到结果、RPC解码/同步失败/超时分类回归；所有旧255方法及所需core精确并集保留。
- 新JVM固定1/4/16并发×热点/分散×OFF/ON，每配置warmup128+measured512。真实执行器/协议/心跳/GameClient帧，传输为明确本地替身。7680原始纳秒及24窗口可重算分位数/计数，逐阶段count+dropped、资源退出和执行类输入哈希检查；10ms比例单独报告，不做主机延迟阈值门禁。
- fresh六模块编译，真实双库旧全回归和新增专有保存计时冷读。配置fresh readonly Apollo、当前身份ACL、逐字符转义、finally删除；精确fixture和冷清理沿用原守卫。新增库方法仅使用独有聚合玩家行，不创建生产新表。

独立运行evidence/run-review-tests.ps1 -Mode All。core-expected.json为六个既有core清单的去重方法并集，TaskExecutorServiceTest类目标按实际@Test展开；游戏侧相关旧方法已在原Game194清单。新增metrics/timing/database/benchmark期望为逐方法列表，fixture-plan按实际构造组数核对冷空标记。旧runner/期望门禁不减弱；本脚本复用最新s3e安全验收方法并支持绝对或相对期望清单。

开发验证与限制以runtime controller-reports/s4-request-timing-baseline.json和引用的私有gate.json为准。计时基线不等于生产E2E或真实支付平台验收；空心跳没有DB/RPC/快照样本。独立Studio gate和AGY Gemini4ArgonHigh审核均由控制器执行；仅控制器在显式quota耗尽时可采用已授权Flash回退。开发不提交/推送，不借用会话，不改已有失败证据、无关暂存或未跟踪资产。