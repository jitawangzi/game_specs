# 验收记录

本次实现与文档位于引擎提交 `91528600f3a89a05dbe856a4a65206bb2af47354`，已安装到宿主。默认 T2，保持 Complete、审批、授权边界不变。任务最终状态看 [task.json](task.json)，本文件不维护第二份状态。

## 实际执行

| 范围 | 结果 | 原始报告 |
|---|---|---|
| 引擎提交前完整自动发现 | 50/50，4 路并行，645.318 秒 | [结果](evidence/engine-full-before-install/results.json)、[汇总](evidence/engine-full-before-install/summary.json) |
| 已安装版本完整自动发现 | 50/50，4 路并行，572.018 秒 | [结果](evidence/engine-full-installed/results.json)、[汇总](evidence/engine-full-installed/summary.json) |
| 宿主语法 | 36 项通过 | 下表 workspace-syntax |
| 宿主契约及安装一致性 | 110 项通过，VERIFIED | 下表 workspace-contract、[安装结果](evidence/install.json) |
| 改动语法 | 6 个 PowerShell、2 个 JSON 通过 | 下表 engine-syntax |

第二轮因宿主版本锁改变输入而重新执行，使用已安装引擎；历史时长仅决定启动次序，两轮套件名单相同，每套仍 900 秒、外层仍 3600 秒。耗时为单次观测，不归因为本次功能提速。原结果和失败历史保留，未复用旧 PASS 或改写摘要。

| 最新任务运行 | 结果 | runId |
|---|---|---|
| compile/engine-syntax | PASSED，退出 0，输入稳定 | `c1754a5d5f194263b38bf8b91f42d531` |
| test/engine-full | PASSED，退出 0，输入稳定 | `98e8fcda969045218b907cc5546e7d9b` |
| compile/workspace-syntax | PASSED，退出 0，输入稳定 | `de8e23fe8c174dcdbafee8f9c088296e` |
| test/workspace-contract | PASSED，退出 0，输入稳定 | `aa85c48b0b074f28baf54b07d6b5ca4b` |

所有最新批次 inputDigest 相同。引擎开发目录不属于宿主默认输入扫描；其额外源码依据是 [8 文件冻结清单](evidence/source-freeze.json)、[真实差异](evidence/engine.patch)、[安装版本](evidence/installed-versions.json) 与 [安装源码比对](evidence/installed-source-match.json)，不能把宿主摘要 MATCH 说成已覆盖任意外部仓库。安装后全量从 Git 检出版本自动发现执行，包含新增套件；未复制未跟踪实现或旧编译产物。

## 覆盖的边界

发现入口：创建/更新/关闭/驳回/重开；坏顶层 JSON；禁止改编号与历史；两种终态须先重开；不存在、失败及 PASSED/非零退出矛盾的回归引用；完整关闭结构被真实 export 读取；任务原字节不变；旧摘要拒绝；事务锁内比较；在首写者释放锁后插入第二真实写者，首响应不采纳第二版摘要；PREPARED 未写入回滚、目标已全写入/COMMITTED 前滚、重复恢复。

收尾摘要：真实 export 保留测试已通过但发现不可读的反例；覆盖不完整、补充材料非法、清理失败/未知、无运行证据、未查包和远端分别提示；不产生整体 PASS，不回写记录，不新增完成要求。原始材料引用与诊断仍保留。

审核过程与四类发现修复见 [两位独立审核](review.md)。两位复审均 PASS，源码冻结后未再改动；自动化结果由上述真实运行提供，不把静态审核说成测试执行。

## 资源与局限

两轮控制器均正常退出；50 个套件均退出 0，运行器没有未确认清理诊断。测试使用隔离文件、Git/SVN 仓库和子进程，没有连接游戏服务或业务数据库。该清理结论限于本轮运行器与夹具已登记资源，不是全系统进程审计。

Windows 实跑；Linux/macOS 未实跑。中断恢复是在实际事务落盘点注入异常，未作断电或权限切换故障注入。引用校验不证明修复语义、提交内容或审核批准。首次新增测试中的恢复预期错误及保留现场见 [验收依据](acceptance.md)。

results.json 保留原临时路径不改写；每份 stdout/stderr 按原文件名归档在同级目录，跨机查看以归档目录对应文件为准。打包是完成前派生快照；Complete、提交字节和远端版本各自核对，包内状态不追写。
