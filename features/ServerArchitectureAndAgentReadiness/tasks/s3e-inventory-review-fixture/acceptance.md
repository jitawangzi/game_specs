# Task5 关联测试夹具材料修正

按本轮明确授权登记独立 T2 任务 `s3e-inventory-review-fixture`，原 `s3e-payment-legacy-inventory` 保持 DONE，原报告、验证和失败材料均作为历史保留。本次仍属同一逻辑 Task5 的待审核源码，开发不提交、不推送、不关闭 BUG。

- 仅修改 `PaymentLegacyInventoryDatabaseIT.CliBridge` 的合成连接拒绝夹具：scheme jdbc、driver mysql、host 127.0.0.1、port 1、database unused。通过 URI 结构构造并断言最终运行值的组件、无用户信息/查询/片段及本机回环地址；保持实际 JDBC 拒绝连接和子 JVM 退出码 2 不变。真实配置加载、URL 校验及其余应用行为不变。
- 原 Task5 另外 11 个源码/资源/操作文档逐字节 SHA256 等于原报告；两份 expected 清单不变，仍为原 235 加新增 20，共 255 方法。不增加方法名，不掩盖缺失/跳过。
- 使用原 Task5 验证脚本经 Task Run 执行六模块 Compile 和 Database，覆盖修改后的真实子 JVM 分支、双库隔离夹具及冷清理；不读写真实业务账号、不使用生产命名新表。完整 All 255 的新独立 Studio gate 和指定 AGY 审核由控制器随后执行。
- 只读调用未修改的 Studio 实际材料 prepare，显式包含全部 12 个最终 Task5 文件；核对所有文件完整供应、哈希及逐行内容，无 POSSIBLE_SECRET_CONTENT。此检查是材料就绪证据，不是审核批准，不写入或移植 Studio 运行状态。
- 在忽略的 controller addendum 记录原开发与独立 255 gate、新命令与材料结果、精确源/spec/input artifact 清单、T2 RecordSync/Complete。主需求与设计未变，无需修改原已完成规格或生产操作文档。完整审核仍须检查整个 Task5；材料回执使用 exact materialPart.coverage，缺必要上下文时以 supplementalPaths 和非 APPROVED 结论返回。
