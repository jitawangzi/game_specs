# 验收记录

## 引擎最终版本

最终源码冻结216个已登记文件，Git待提交树e6c3303a345f68ad4286133beb22f9ca4407711e。全量前后逐项SHA-256一致，原始清单见evidence/engine/source-freeze.json。Git可能规范化CRLF，不能把本机冻结字节与提交blob混称完全相同；交付绑定该索引树，并通过干净检出验证提交内容。

自动发现40套测试，四路并行，40/40通过；原始结果及标准输出/错误见evidence/engine/full/results.json和同目录日志，顶层调度日志见evidence/engine/full-suite.log。未调整900秒套件预算，未删除已有断言。独立child清理仍有2秒调用预算，后台本机清理沿用已有实现。

新增故障测试覆盖：运行中失败、wrapper先退出、已完成runner清理失败、输出排空未知、未完成清理Task、foreign身份不匹配、正常路径child仍存活。检查原始异常与现场保留、未知清理不能通过、无关进程存活、补救前失败断言、补救后退出，以及控制器自身清理确认。故障注入的failure.json中false/unknown是预期反例，不是实际整套验收失败；不要把这些材料改写成true。

evidence/engine/fixture-index.json逐项说明归档范围：顶层诊断及实际场景task记录，完整夹具仍保留在原临时目录；不宣称归档了每个中间文件。全部实际完整测试由正常成功退出确认，注入的清理未知使用受控替身；本轮未切换真实操作系统权限。

## 定向历史及性能

evidence/targeted保留实现过程的定向日志。retained-attached-red.log及attached-red-fixture.zip是附加Process句柄误读StartInfo的真实失败，后由Attached模式修复；不计入最终通过数。压缩保存239份原始夹具文件并逐文件校验相等，避免把超长路径直接放进Git造成检出失败；原临时现场仍保留。retained-final.log是补齐最后控制器收尾之前的定向结果，最终结论以冻结版本全量中的retained-fixture.tests为准。其他定向测试分别针对输入诊断、审查导出、隐藏进程和文档契约，不冒充业务验收。

evidence/performance保存优化前后只读测量脚本及数据；文件集合/内容/策略一致，完整诊断4.280秒→1.841秒是本机单次对照。默认500ms/8MiB约束不变，三次起点预算测试均按bytes拒绝，没有把85MiB工程标为已捕获。

## 交付边界

当前工作不涉及Java业务、Apollo或真实数据库。没有扩展T2完成条件；只读导出提示不授权跳过测试。任务Complete结果以task.json为准，安装版本以宿主锁文件和子模块提交为准，各仓交付以Git提交及远端核对为准。

引擎提交caf0420fd24e780b5301d429fea14c87c8c9b4a5已推送origin/main，提交树与上述冻结索引一致。宿主锁和子模块均安装该提交，安装后Verify=VERIFIED、changedProjections为空。216文件中215项原始字节与Git blob一致，commit.cmd仅为.gitattributes显式eol=crlf转换；无其他内容差异，原始比较及分类记录均保留于evidence/installation。

干净检出该提交后，input-diagnostics、review-quality、retained-fixture三个真实套件通过。未复制本机未跟踪文件或旧产物；PowerShell/Git/SVN等本机工具属于已说明环境依赖。清单快照、版本、命令及原始报告见evidence/clean-checkout；这不是第二轮40套全量。

宿主通过正式Task Run登记三批，全部PASSED且inputsStable=true，输入摘要统一为663a0514cca1bb81e22e7835b386c5e0a8797b86f588fc4bd4a15bae7dee79a5：

| 批次 | runId | 结果 |
| --- | --- | --- |
| workspace-syntax | 90ae2ce32cf144e98ff0f889cd36578c | 28项语法检查通过 |
| workspace-contract | 625edba97d244c69b2cc0ceaca9754d6 | 106项契约及安装检查通过 |
| installed-efficiency | 6c44e816020a4777b9f4b1a04b35f23b | 已安装输入诊断、审查导出、隐藏进程回归通过 |

原始日志见evidence/host；只读review-before-sync.json证明当时三批均MATCH，提示只要求同步和完成前记录，没有新增门禁。RecordSync及Complete之后的状态由task.json记录，不手写复制。各仓提交仅包括本任务路径，原有4项暂存资料和其他不相关改动保持独立。
