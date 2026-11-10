# 验收记录

- 默认 T2；需求来源为用户对 0b3ac03 的三项审查发现。未增加门禁或改变完成条件。
- 原版本 RED：三个独立反例均失败，见 evidence/red-results.json 与 red-*.log。
- 修复版本 be86dc07a1b03780745aa84d0095dbc3a9d67793；源码树 6e387350d7bc6629c07421bc1a4f0ab9028cde87。226 个源码文件在全量前后保持冻结摘要一致。
- 引擎全量：自动发现 45/45，四路并行全部 PASSED，默认单套 900 秒未放宽。报告 evidence/engine-full/results.json，逐套 stdout/stderr 同目录。使用本机 PowerShell 7、Git 与既有 SVN 工具路径；没有用遗漏 SVN 依赖的结果代替通过。
- 安装一致性：evidence/installation.json 为 VERIFIED、changedProjections=[]，锁文件及 gitlink 均指向上述提交。
- 安装后真实 Task Run：宿主语法 29 项、引擎脚本语法 94 项、宿主契约 106 项通过；review-boundaries 四套通过（owned-process、owned-process-drain、pack-review-evidence、hidden-process-upgrade）。runId、输入摘要和原始日志引用见 task.json，日志另随审查包保存。
- 干净检出：evidence/clean-checkout/result.json PASSED，从已提交的上述版本克隆，只执行检出的四套相关测试，没有复制工作树未跟踪源码。命令清单及克隆/执行日志一并保留。仅绑定本次 Windows 环境，不声明跨平台或无外部环境依赖。

清理场景覆盖真实仍存活孙进程＋本地Cleanup.confirmed=true＋排空超时，包含调用者已经轮询、尚未轮询以及重复清理。未知诊断和登记持续保留；测试只凭已核验 PID/启动时间的可信句柄独立回收探针。组合异常测试在实际救援及句柄释放后注入次级错误，验证原异常保留、剩余清理继续执行；未模拟真实操作系统拒绝 Kill。

打包回归直接提取文档示例路径，完整输入摘要保持相同；项目普通根目录为负对照，摘要确实变化。Case.log/case.log 使用 Windows 路径映射替身并绑定不同内容；尚未实跑 Linux 大小写敏感文件系统。

本轮未连接业务数据库，未扩大业务运行验收；没有将摘要匹配解释为测试语义正确。只关闭这三项关联发现，不改动无关历史 OPEN 记录。审查包为完成前派生快照，最终状态以本任务外层 task.json 为准。各仓版本和最终审核另见 delivery.md 与 final-review.md。
