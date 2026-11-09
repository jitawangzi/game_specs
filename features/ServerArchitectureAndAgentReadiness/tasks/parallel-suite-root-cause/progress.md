# 三项改进执行记录（更正：根因验收未完成）

用户授权依次调查并行失败、执行真实权限切换验收、增加声明交付材料的只读完整性提示。默认 T2，不增加完成门禁。
> 2026-11-09 审核更正：本任务历史 DONE 仅表明当时机器完成检查通过，不能代表原目标“查清并修复历史根因”完成，该目标仍未完成。旧 repeat.ps1/repeat-installed.ps1 未调用 Poll，并在 Dispose 前记结果；文中两次 9/9 均只表示清理前观察到退出码 0，撤回其完整生命周期验收含义。历史原始副本与摘要清单不修改；权限验收、正确 Poll 的全量入口和交付检查结论不因该包装器缺陷失效。续办为 [parallel-runner-timeout-and-root-cause](../parallel-runner-timeout-and-root-cause/progress.md)，保持 ACTIVE，根因查明并修复验证前不 Complete。

## 并行失败调查
原版本 a488d463 四路全量 36/37，新增 workflow-task-recovery 提前退出失败；旧锁 IO 和 deadline 两项本轮通过。原日志缺少底层异常及 runner 输出，无法还原历史根因。已补失败时保留 runner 输出、退出码、堆栈及夹具，以及锁失败底层类型/HResult、过期截止时间诊断。诊断版全量 37/37，最终诊断代码三套相关测试连续三轮并行 9/9。没有改变原预算、错误码或断言。最终源码自动发现全量 38/38 通过（52bfd43276ec4a8485b269b3734c3a6c）。

源码确认 workflow-state 在依赖冷加载前启动默认 750ms 预算；依赖包含首次 Add-Type。这里只记录调用顺序，不把 CPU 竞争写成已证实根因。普通 Windows File.Delete 待删除实验没有复现打开失败，不按猜测修改锁策略。历史锁错误、deadline 和新增提前退出根因仍未证明，原 parallel-suite-intermittent 待办继续保留。

## 真实权限恢复
已在真实 Windows JVM 进程上执行 intent-only、registered-only 两类恢复。新观察者实际 OpenProcess 返回错误 5、CIM 命令行不可读。Status 与 Stop 返回失败/不完整，重复 Stop 不误报成功；可识别同次进程被清理，异次进程保留，恢复登记字节不变。原创建句柄持有的 DACL 恢复后 Stop 成功，重复 Stop 成功，监督者清理全部夹具进程。95e5b5eb35bf4aa6a0bff584a926b058 为此前正式成功运行，原始材料在 evidence/permissions-final。最终参数引用/平台检查修正已在安装版本 c5cf6ef 上重跑通过（6efbe1aeab0c4f77b7741545eb05af99），归档 evidence/permissions-installed；已确认该次专用 JVM 无残留。

夹具仅加载独立编译的休眠类，不连接 Apollo、业务数据库或真实区服。该结果证明真实进程访问拒绝下的恢复分支，不等于真实业务数据验收。

## 交付材料完整性
export-review 新增可选 DeliveryManifest，从声明摘要清单比较本地字节与各自仓库固定 HEAD 的原始 blob。输出 COMMITTED、LOCAL、CHANGED、MISSING、UNKNOWN；清单不可用或 Git 错误不丢失其他审查材料。只读 Git 禁用继承环境覆盖、懒加载、外部过滤器和子模块工作树递归；保留提交指针差异。没有添加新门禁或第二套权威状态。

正式 delivery-review 9fdedae906a946c4a2eb6b7e314cad17 通过。测试覆盖二进制、换行转换、嵌套仓库/worktree、环境覆盖、缺 Git、符号链接/gitlink、HEAD 漂移、真实子模块过滤器写哨兵及子进程超时/管道保留。摘要匹配不证明测试语义、推送或远端可用。

## 独立审核及绑定边界
review_rules、review_runtime 最终源码复审 PASS；最终源码全量 38/38、安装 VERIFIED、安装后权限/交付/语法/契约均通过，安装后重复并行 9/9（64f9bd67d3494d9d8a7df1216e6212f9），全量 38/38（a0b9ada5cfb4419bba71a8ddb3e14edc），七个原批次全部通过且输入稳定。引擎源码以 evidence/engine-source.json 及逐文件副本记录；安装前宿主输入指纹不包含外部引擎源码，不能仅用 inputsStable 声称该源码已被自动绑定。安装后同版本再验收。
