# 历史并行异常的机制调查与修复验收

本轮继续原 T2 任务。不是以复跑通过关闭发现：分别构造了锁 IO、deadline 和 READY 前退出的受控反例，再修改对应实现。原历史事故未记录完整 HResult/时间点/输出，无法声称逐次还原；以下是已证实且与原失败分支相符的机制。

## 1. 释放后删除锁哨兵

旧版本在 Windows Dispose 后 File.Delete。另一调用可能在删除处理中 OpenOrCreate，获得 UnauthorizedAccessException / 0x80070005，进入原 REGISTRY_IO_ERROR 分支，并非正常 sharing IOException 重试。8线程原生实验10秒：删除16722次拒绝，保留0次；四个独立pwsh使用原SOP函数：删除66次IO错误，保留132752次获取、0错误。原始结果与诊断在 evidence/root-cause/actual-*、e47e*。

修复：所有平台保留空锁哨兵，仅释放句柄；授权索引与Hook关联锁同步处理，JSON过期清理不变。文件存在不表示锁被持有。回归覆盖默认策略、跨进程互斥、持锁子进程崩溃后再获取、真实只读属性拒绝和四进程连续复用。

## 2. 冷进程依赖初始化计入750ms操作预算

原scope断言对应的是新pwsh进程，父进程预加载不能替代子进程类型编译。对同一入口三次冷启动全部在首次Assert的workflow-state:864处WORKFLOW_DEADLINE_EXCEEDED；三次预加载均进入正常NO_STATE分支。cold-1截止10:03:56.8369570Z，首次检查10:03:56.9794428Z。探针breakpoint的events数组为空，不能用它声称各初始化阶段已计时；结论来自冷/暖对照与实际错误栈。材料在 evidence/root-cause/deadline-*。

修复：依赖和上下文初始化后才建立操作期限；预算数值和后续截止检查不变，外层进程超时仍覆盖启动。新回归既验冷进程正常分支，也在一次性脚本副本只替换截止时间构造，验证真实state入口仍拒绝已过期操作。

## 3. 轮询读者阻止初始RUNNING记录原子发布

恢复测试轮询task.json；旧ReadAllText不共享Delete，runner在真正启动测试前写RUNNING记录，Move覆盖可能失败。对基线c5cf6efa78fe026bcd1031a3c86e514f23fb6105执行真实Task Run并保持读句柄：退出1、无READY、事务辅助381行REGISTRY_IO_ERROR；修复后退出0且READY及RUN_RESULT:PASSED。材料 runner-before/after.json及同名目录。

最终修复：正式权威/镜像/共享清单读者使用Read/Delete共享（不开放Write，避免与legacy原地写并发读取部分内容）。Windows通过FileRenameInfoEx的REPLACE_IF_EXISTS|POSIX_SEMANTICS单步发布，Unix用原生Move覆盖；不先删除目标。可变状态仍依赖原有锁，镜像所有入口统一镜像锁。新reader夹具从正式函数仅插入开流后的暂停，再执行真实runner。

本轮没有把中间39/39当作收尾。第二轮冻结全量38/39，在原安全套件contention续租轮询处发现SESSION_NOT_FOUND。最小C#对照证实：5000次Move+共享Delete，4468次写拒绝、0读取缺失；5000次Replace+backup虽均写成功，却发生214488次FileNotFound、15023次sharing错误和215784次Exists=false。因此废弃Replace方案，不把NOT_FOUND重试掉。

原生单步发布原型遗漏UTF-16末尾NUL时出现123错误和错误目标名；该原型未交付。补终止符后同实验5000次发布、75948次读取，0缺失/0错误，精确目标为value-4999且无额外文件。成功运行的准确源另存AtomicRenameTerminatedExecuted.cs，旧原型及目录清单保留供复查。接入还发现并修复超过MAX_PATH时的CreateFile路径问题，最终实现支持扩展长路径，并增加中文长路径回归。

最终回归连续1000次发布，核对Exists与Open均无缺失、读取内容完整、精确最终值且无异常文件名；另测首次创建、并发同内容发布、旧句柄跨多次更新、真实ReadOnly属性拒绝后原目标和候选保留、恢复属性后发布成功。Windows只在本机NTFS验收，Linux/macOS、UNC、其他文件系统和32位未实跑。不支持原生语义时明确失败，不回退到Replace/delete+move。该发布沿用旧Move的元数据契约，不承诺File.Replace的目标ACL/附加流保留。中间1177补救实验已被替代，仅作为调查历史保存。

## 验收边界与记录

- boundaries-atomic-long.log：最终单步发布针对性回归PASS。boundaries-reviewed.log是已废弃Replace中间方案的回归，不能证明最终版本。此前boundaries-recovery.log保留了无锁不同内容写入冲突；原子替换不提供业务多写者序列化。本轮已检查正式调用并补齐镜像锁；无锁共享清单的实际同内容发布另测。
- 先前全量期间源码继续修正，属于诊断轮，不能绑定最终版本。最终全量将单独记录源码摘要、全部自动发现结果及宿主安装后的正式Task Run。
- 这些验证只操作隔离临时目录、注册表和本测试子进程；不连接Apollo或业务数据库。临时日志、恢复副本、空哨兵按设计保留，不等于残留运行进程。
- 历史原始证据不改写；既往167/115与更早444条交付清单保持原字节。默认T2及完成条件不变，无新增门禁。

## 已冻结的引擎交付

- 引擎提交：7dc0e9c545d5b50b44e520ffe3a5d4c5c9f3b344，已确认远端main相同；Git树940adee15d2590908d32d8ed7b3ea722863c695c。
- 最终全量：39/39自动发现套件通过，包括此前失败的evidence-safety；192个冻结文件无漂移，覆盖全部25个改动文件。原始报告在evidence/root-cause/full-atomic-final，清单source-atomic-frozen.json。
- 最终连续发布探针：1000次发布、52817次读取，零缺失/错误；精确最终值及无异常文件名、真实runner READY均通过，见boundaries-full-final和runner-full-final。
- 两位独立只读审核者review_rules、review_runtime均确认引擎最终PASS，未替代宿主安装与五批正式验收。
- 该具体提交干净检出新增回归PASSED，见evidence/root-cause/clean-checkout；证明新增原生辅助脚本和C#夹具均随提交交付。
- 宿主安装已VERIFIED为同一提交。首次安装后复跑期间校正context说明，将已废弃“补救失败”表述改为最终“发布拒绝后候选保留”；该轮业务子测试通过仍因输入变化正式FAILED，保留记录，重新跑全部五批，不复用旧输入通过结果。

宿主最终五批均通过，统一输入摘要 `6a618efafbc817e16f771ae562553218f9bcd4b79130ee4e806a36e913b98499`。三轮复跑9/9均executionState=COMPLETED、exitCode=0、cleanupConfirmed=true。安装再次VERIFIED，无投影漂移。

| 批次 | RunId | 结果 |
|---|---|---|
| workspace-syntax | e6331828b2f946e883b92b2bc2468046 | PASSED / stable=True |
| corrected-parallel-repeat | 040013adc49d4455bf5a2f1b2e9dee4f | PASSED / stable=True |
| repeat-runner-regression | 3be96831a22047c687055321cd006cc7 | PASSED / stable=True |
| root-cause-boundaries | 90e1ff6cdf33464abc060e371af9a6a0 | PASSED / stable=True |
| workspace-contract | 69d2144d0da546e0ac4c18cdb02c8f0f | PASSED / stable=True |

原始材料root-cause-manifest.json目前918项。旧evidence-manifest167项及path-fix-manifest115项逐字节未变。发现状态、Complete及最终仓库提交在收尾时记录。

## 当前最终状态

修复任务已由正式Complete置为DONE，两项相关历史verification FollowUp已由正式接口置为RESOLVED。PARALLEL-ROOT-CAUSE-001按已证实机制修复范围关闭；不声称逐次还原历史现场。两位独立审核者对引擎及宿主最终证据均PASS，918份新材料、167/115份旧材料均核对摘要一致。安装192文件与7dc0e9c对应Git blob逐字节相同；原开发工作树其中6文件的CRLF在Git检出时转为LF，不混称二者原始字节完全相等。文档和仓库推送收尾由root-cause-delivery-records承担，状态以其task.json为准。
