# 验收记录

默认T2。引擎46eb0256f23127b75eeb588a96e29869ea30d71c已落地轻量业务预期、按风险测试反证、已有审核先核对规则/断言、复用宿主验证运行器四项方法。仅4份说明/Skill改动，不新增模板、字段、审批、审核轮次或完成门禁。宿主context/state-integrity-testing.md保存具体用法及试用边界；官方安装产生gitlink/锁与两份已跟踪Skill投影更新。

试用选择真实ServerHandler.ship在线FirstCharge热凭证分支。生产邮箱、Charge和保存协调器参与，但奖励/存储用替身且durableStore=null。业务预期见[验收点](acceptance.md)，审核纠正及方法边界见[源码审核](source-review.md)。未发现需要修改生产业务源码的问题。

| 最终阶段 | 执行方法 | 结果 |
|---|---:|---|
| 原版 | 5 | 全部通过 |
| 去掉提交等待保护 | 5 | 2个预期AssertFalse失败，0 errors/skipped |
| 去掉完整凭证匹配 | 5 | 2个预期AssertFalse失败，0 errors/skipped |
| 恢复原版 | 5 | 全部通过 |

[四阶段摘要](evidence/trial-results.json)及各阶段junit.xml、原始输出和实际PayItem.java保留；初轮单独保存在initial-run。目标分别命中提交前凭证与错误玩家断言，版本化JSON断言也识别两类错误。错误退出不是生产缺陷统计，也不等于测试执行异常；外层只在预期断言、无跳过/错误、基线恢复成功及全部输入一致时通过。

最终正式试用runId a8c4c58d18a841139c2bd932c6a75d0b通过且输入稳定。共享工作区与恢复副本均2530/2530摘要匹配，原/恢复源码摘要相同。使用已有生成源码及Maven依赖缓存；初次副本不带target，本轮不是干净检出验收。隔离副本、构建输出和报告留存用于复核，受控测试子进程已收尾，未启动Game/Login或连接业务数据库。

[官方安装](evidence/installation.json)VERIFIED、changedProjections=[]；[9处指引](evidence/installed-guidance.json)核对通过。正式宿主语法29项、契约106项、文档契约15个旧命令及34个Task命令全部通过，最新各批输入摘要一致，runId及命令见task.json。引擎仅指导文字，按AGENTS文档范围验证，本轮未重跑49套全量，未沿用旧结果冒充本轮全量。

独立审核已通过实际断言、源码恢复、输入哈希和安装接入；文档投影路径问题在提交前修正并复审。见[终审](final-review.md)。最终包在Complete前生成，保留生成时状态；提交后只读核对Git字节和远端，不提前写入交付成功。

仅Windows实跑。直接凭证断言不证明提前RPC回包或所有错单入口均经过变异；不包含真实普通充值钻石、持久claim/receipt、数据库崩溃恢复、支付平台扣款或完整业务环境。本轮不修改这些历史验收或遗留发现的状态，不执行SVN提交。
