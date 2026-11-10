# 验收记录

默认 T2。修复提交87a2445c1344a73359f46a25eb7f7a534d7c004a，冻结树3dcf3a5f9f16f551807d1a4005c80c1283273047，235文件摘要在全量前后及独立审核时均一致。

修复Windows盘符绝对本地链接误当网址的问题，同时避免将绝对目标拼接到文档目录；本地file:///及/C:/表达进入受限本地解析。缺失为MISSING，越界、网络共享、带主机名file URI及无法解释的异平台盘符为UNAVAILABLE，正常网址/锚点/示例保持跳过。提示仍非阻断，不改变默认T2、完成条件或批量Git核对。根因、旧实现RED、修复GREEN及独立源码审核见 [源码审核](source-review.md)。

最终自动发现全量48/48通过，563590ms，四路并行、每套900秒不变；[原始结果](evidence/engine-full/results.json) 与96份输出日志完整归档。新的绝对路径回归包含正反斜线、/C:/、file URI、真实带空格文件、存在/缺失/越界、网络及localhost拒绝、正常外部协议。原有全部用例保留。两位审核者核对套件集合与冻结摘要，源码PASS仍对应最终版本。

官方安装 [Verify](evidence/installation.json) 为VERIFIED、changedProjections=[]；实际引擎、gitlink和锁一致。正式Task Run：工作区语法29、引擎语法101、契约106及absolute-local-links三套（review-finalization、review-quality、doc-script-contract）通过，exitCode=0、inputsStable=true，命令和runId以task.json为准。review-quality日志中的刻意构造的干净检出失败保留并由断言验证，不冒充实际验收成功。

发现FINALIZATION-ABSOLUTE-LINK-001关联真实修复提交、回归runId和审核依据后关闭，不改写上一任务的历史PASS。最终 [独立复审](final-review.md) 及文档先定稿，再一次打包；包为Complete前的派生快照，外层task.json保留最终状态。Git字节和远端将在真实提交后只读核对，不提前把它们写成通过。

仅Windows实跑，Linux/macOS未实跑。本轮引擎未新增依赖或源码文件，未额外执行整仓干净检出；全量及安装后回归包含已有隔离检出用例，但它们不等于整仓跨平台验收。未连接Apollo或业务数据库、未执行SVN提交。仍限于简单正文内联Markdown，字节摘要不代表测试语义正确。
