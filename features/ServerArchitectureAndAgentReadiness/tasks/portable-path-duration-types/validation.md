# 验收记录

默认T2。修复提交84792713d814e09172c7f24e825f71ff8308c0ad，冻结树7543676e9edfed1e9df78886f23204a5b53d448d，226文件摘要全量前后保持一致。

1. ATTACHMENT-NATIVE-PATH-001（P2）：绝对路径反例由本机临时目录生成并断言IsPathRooted，通过ConvertTo-Json保留单项数组及路径转义；原非法结构、上级越界和无输出断言均保留。Unix路径语义依据.NET源码（链接见acceptance.md）；本轮Windows实测，Linux/macOS未实际运行，不宣称Unix全量通过。
2. DURATION-BOOL-001（P3）：转换为double前拒绝bool。true/false均触发DURATION_REPORT_IGNORED，schedule.json保存NAME策略与诊断；原真实测试失败仍非零。旧87cc166运行器配新回归在隔离目录RED复现，日志及结果见evidence/bool-red.*。

修复后的附件/运行器/文档契约三套定向通过。完整自动发现45/45通过，四路并发、默认单套900秒不变，没有删减测试或放宽阈值。原始results、schedule、summary及逐套日志见evidence/engine-full。

安装Verify为VERIFIED、changedProjections=[]，gitlink和锁文件均绑定84792713。正式Task Run的宿主语法29项、引擎语法94项、契约106项，以及path-duration-regression三套全部通过、输入稳定，runId以task.json为准。同提交干净检出三套通过，克隆清单和原始日志见evidence/clean-checkout。

两位独立审核者review_cleanup、review_baseline_delivery已核验冻结源码和全量；最终材料结论见final-review.md。材料按显式附件清单收集，不把输入摘要匹配当作测试语义正确。审查包是Complete前派生快照，外层task.json是最终权威状态；Git原始字节和远端分别核对。未连接业务数据库，未执行SVN提交，不改写上一轮55.6秒历史测量。
