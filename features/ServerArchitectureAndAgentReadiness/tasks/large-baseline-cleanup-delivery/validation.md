# 验收记录

本任务按默认 T2 执行，用户要求两位独立审核和分仓推送。默认完成条件、人工授权边界及测试 deadline 未改变。

## 交付内容

- 引擎：0b3ac03bc0b6b472111f7f9d14898557034acc70，树 9aa3f27929a569eb73a0b4dee7f61a0faab98f4d；225 个文件原始字节冻结见 evidence/source-freeze-correction.json。前一版本冻结记录保留。
- 宿主：2fd18cb092acdd6d4fe83390eb17b218d218dbd5，只有引擎子模块和锁定版本更新。
- context：a9b0d0444e5dc12d087c1ba084d26d98432b7072，项目预算配置及使用说明。
- specs：以包含本记录及 task.json 的提交为准，避免提交号自引用。

## 起点采集

本任务修改前显式完整起点 inputsRef=f2ce222c50e5e90646cf0a4f37b74064101d01f6b7d09ccde6735cf039fabad6，后续未重拍。新配置只影响新 T1/T2 Start；全量输入仍逐文件计算内容摘要，超限或格式错误记录 UNAVAILABLE，普通测试继续可用。

定向及全量回归覆盖默认 8MiB 拒绝 9MiB、项目预算成功、内容变化、字节/时间超限、null/数组/字符串/无效配置、真实 Start 持久化与 Resume 不重拍。

最终安装后真实宿主验收：15000ms/134217728 字节预算，5143ms CAPTURED，inputDigest=1777619a26360c941ad1d2756d8e88830cc969a371e30664c5694a51f319708e，见 evidence/installed-budget-final.json。独立验收调用不替换本任务起点；预算是协作式检查，不承诺底层单次 IO 的硬超时。

## 测试进程与交付材料

清理覆盖真实存活进程、登记前快速退出及独占打开输出文件、重复登记、身份不符、登记失败→补救失败→再次清理、旧六/七参类型同进程升级与报告写入失败。公共登记保存原始对象，成功项移除、失败项保留，输出资源也由统一收尾处理。

新增打包回归覆盖原始起点、缺失证据、索引入清单、任务不变、拒绝已有输出、发布竞争赢家不被覆盖，以及观察后输入清单变更。真实打包发现空日志被 PowerShell 条件块输出展开成 null，已修为分支内部直接赋值并补 0/1 字节日志回归；失败包 review-package 保留，修复包 review-package-repaired 的14引用全部COPIED、0不可用。材料按内容摘要命名，来源映射保存在 index.json；摘要匹配不代表测试语义正确。补充证据内部任意附件不会递归收集，缺口保留。

全量发现父任务 AI_SOP_INVOCATION_SESSION_ID 污染夹具身份，已仅在套件子进程隔离该变量。外来 controller 标识回归及真实 hook-dispatcher 反例复测通过，生产身份解析未改。

## 验证证据

- 引擎最终提交前全量：44/44，通过四路并行、每套 900 秒原预算；原始报告见 evidence/engine-full-empty-log-fix/results.json。前一版本提交前及安装后的44套通过报告分别保存在 engine-full-before-install 与 engine-full-installed。
- 干净检出：绑定 0b3ac03，四套定向回归通过，见 evidence/clean-checkout-final/result.json。只从提交检出，不依赖未跟踪新增源码。
- 安装 Verify：VERIFIED，changedProjections=[]，见 evidence/installation-final-verify.json。
- 最终宿主输入语法：workspace-syntax 502f9e0e52784ff7995a4fada8419252（29项）；engine-syntax ef0e75a965a44a3793e30f292da52bbb（93个脚本，检查引擎开发仓）；workspace-contract fb9c55e7d38249c38b94ca184122caf0（106项）。均 PASS、输入稳定。安装副本一致性由 Verify 单独证明。
- 最终宿主输入全量：eb9364ff5aec4c479ea07dcba2180bb8，44/44 PASS，exit=0、inputsStable=true，见 evidence/engine-full-final/results.json。

探索性首轮43/44因缺svnadmin失败，第二轮Task Run38/44暴露会话污染；两个原始报告目录均在 evidence 下保留。已补现有 SVN 工具并修复根因，没有删除失败历史或降低断言。

## 审核与结论范围

review_baseline_delivery 与 review_cleanup 分别审核、复审并核验提交前44套原始报告；引擎、宿主安装和context提交内容均PASS，详见 review.md。最终任务状态以 task.json 为准，远端状态以Git核对为准。

本轮为本机 PowerShell/Git/SVN 隔离测试与宿主安装验收，不涵盖真实支付平台、业务数据库或跨操作系统运行；既有平台契约与支付凭证容量待办保持原状。交付包保存 Complete 前的记录快照，最终状态仍读取外层 task.json。
