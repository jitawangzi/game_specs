# 分仓交付

| 仓库 | 分支 | 已审核提交 |
| --- | --- | --- |
| agent-sop | main | be86dc07a1b03780745aa84d0095dbc3a9d67793 |
| server | dev | e4e4ca810bee95ed6f369f55a89edb4d28ed9aa6 |
| ai-workspace | main | 2c231b6fdbd0d131f677d166fbe0f72fac8cfa19 |
| game_specs | main | 本文件所在提交；仅当前任务、三项发现及其输入清单 |

前三仓已推送；规格提交在Complete后创建并推送，不写入自引用提交哈希。未做SVN提交。无关未跟踪文件、历史删除及先前暂存材料不在本次提交范围。

材料按任务 evidence-checksums.json 声明；全量原始报告、逐套日志、RED反例、安装和干净检出、任务执行引用的日志与输入清单均保留。review-package 为完成前只读派生快照，不是另一份权威任务状态；包外 task.json 保存 Complete 结果。摘要一致仅证明字节对应，不证明断言语义或远端交付；收尾另检查 Git 原始 blob 及远端分支头。
