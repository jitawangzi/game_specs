# 独立源码审核

本任务按用户要求增加独立审核，档位仍为T2；不增设机器门禁。review_cleanup与review_baseline_delivery均只读，不修改源码、任务归属或状态。

两位审核者核验冻结树f26cead223f357fc02940feadf4b6a98264b5f81，231文件原始SHA256全部匹配。正式engine-syntax Run 9b7230b8bcd34ed398ee1ad8d1db2e96：97脚本解析通过，exitCode=0、inputsStable=true；命令及原始日志在task.json关联记录中。两位最终源码结论均PASS，未发现新的明确阻断缺陷；全量/安装/材料验收另行核对。

初审修复：

- 并发复制任一失败后其余复制仍可能写入：改为allSettled，所有写入结束后抛首个错误，新增故障替身验证另两项已完成、原错误保留。
- 增量比较漏掉上次已列、本次未选仓库：输出omittedPreviousRepositories/NOT_SELECTED，整体PARTIAL；空选择也不报告完整。补旧脏状态、相同提交、HEAD漂移、真实导出入口和异常参考报告回归。
- 新增注释按项目规范补中文参数/异常说明。

审核确认原Hook/Task真实进程、生命周期断言、20次性能样本、25秒调用及900秒套件超时保持，未增加测试进程并发。类型夹具保留旧反例并增加正向数字覆盖。文档正确说明旧工作树字节不可重建、参考报告不代表批准、摘要匹配不代表测试正确。

开发阶段准备测量五组交替执行，同一当前源码，运行时字节一致。中位160.7438ms→44.9796ms，仅约116ms准备收益；不能宣称整个慢套件显著提速。该原始样本保存为preparation-measurement-development.json。冻结后在四路全量负载下另作五组测量，原始样本为preparation-measurement.json；汇总见preparation-summary.json，不跨负载直接比较绝对时长。

定向开发过程中两次夹具错误保留在evidence/targeted-preinstall-attempt1.log和attempt2.log：新增参考报告放根目录使测试输入过期、最小任务夹具缺少必填字段。修正为specs下输出和完整合法task后，五套消费者/契约及Node准备回归通过，见targeted-preinstall.log；未改输入排除规则或降低断言。

用户重启Codex中断第一轮全量：19项已完成且通过，缺少全量summary；控制器及匹配测试进程已退出。该次全部现有输出归档engine-full-interrupted，原因见interruption.json。恢复时复核231文件和冻结树均一致，源码审核结论仍适用；另执行一次完整46套作为最终全量验收，不以中断轮次的部分PASS替代。
