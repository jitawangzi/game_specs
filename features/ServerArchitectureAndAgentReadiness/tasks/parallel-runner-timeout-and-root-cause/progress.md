# 分阶段执行记录

下方原有记录属于复跑超时及相对路径修复阶段；其中未完成、ACTIVE和不Complete是当时结论，不能用作本轮最终状态。本轮因果调查、引擎修复及完整验收见 [root-cause.md](root-cause.md)。原始失败和通过证据均保留。

## 前阶段记录（历史）

# 复跑超时修复及根因续办（ACTIVE）

本任务承接 parallel-suite-root-cause 未完成目标，不将旧 DONE 当作根因已修复。原始证据与444条摘要均保留；旧两次9/9只证明清理前原生退出码，不能证明超时、输出收尾及清理成功。全量run-all-tests本身调用Poll，不受此包装器缺陷影响。

## 已确认的脚本缺陷
旧包装只轮询HasExited，既不驱动timeout/drain，也不设置Completed；即便原生退出0，随后的Dispose会设置PROCESS_INTERRUPTED/125，而已写入结果仍是0。新宿主持久入口scripts/run-sop-repeat.ps1持续Poll，逐句柄清理后记录最终退出码、清理确认和诊断；部分启动失败、未启动项、Poll/Dispose/结果属性异常均不能被遗漏或记成功。临时repeat两个入口已改为调用该实现，旧归档副本只作历史证据，不作为执行入口。

## 根因调查：未完成
- 锁IO：旧错误落在File.Open非IOException分支，不能按锁超时或普通竞争归因。缺底层异常类型/HResult及当时路径/ACL；已安装诊断版可在再现时捕获类型/HResult。
- deadline：源码证实750ms预算在依赖加载前启动，OWNER的15000ms不覆盖该预算。冷加载/竞争只是待证假设；尚无失败时的准确触发checkpoint/调用栈证据。
- runner提前退出：原断言HasExited=True，不能解释为仅等待20秒耗尽。启动前验证、输入采集、首次租约、运行后checkpoint等均可能导致退出；旧失败没有runner退出码及两路输出，不能选择其中一个当根因。

新包装器修复不是这三类历史错误的根因修复。将使用修正后的入口重复相同三套测试；通过只说明本轮没有再现，不关闭OPEN根因发现，也不Complete本续办任务。

中间复跑733e4246929548988ef9b03764c51ccc：九个套件进程退出0且清理确认，但期间修复独立审核发现，输入变更使Task Run正式判FAILED；保留结果，不用作最终版本通过证据。

进一步核对历史原版本a488d463：scope套件父进程确实已预加载task-context，但历史断言Legacy baseline mismatch was ignored对应的调用是新pwsh -NoProfile -File子进程，并不继承父进程已编译类型。冷加载计入预算适用于这条特定失败链；仍缺当次阶段时间与checkpoint，不能据此判定根因。

最终冻结版本：语法28项f47e7c0943054be59d1bd125b07de058、故障回归0b1b0283df194fcbb459d91598084bce、契约106项0526dd852ca44c8fb8cfac508e70380e、修正后重复9/9 c3e1a51b8b9a4c5282c9ff48c5b32ded均PASSED且输入稳定。九次进程均Poll完成、最终退出0且清理确认。本轮未再现历史三类错误，不能关闭根因发现；本任务保持ACTIVE。

相对路径定向复审发现的新P2另见[path-fix.md](path-fix.md)。原入口修复提交a9dad991并不覆盖此后发现的路径基准缺陷，本次重新修复并使用原四批次验收。

## 当前最终状态

修复任务已由正式Complete置为DONE，两项相关历史verification FollowUp已由正式接口置为RESOLVED。PARALLEL-ROOT-CAUSE-001按已证实机制修复范围关闭；不声称逐次还原历史现场。两位独立审核者对引擎及宿主最终证据均PASS，918份新材料、167/115份旧材料均核对摘要一致。安装192文件与7dc0e9c对应Git blob逐字节相同；原开发工作树其中6文件的CRLF在Git检出时转为LF，不混称二者原始字节完全相等。文档和仓库推送收尾由root-cause-delivery-records承担，状态以其task.json为准。
