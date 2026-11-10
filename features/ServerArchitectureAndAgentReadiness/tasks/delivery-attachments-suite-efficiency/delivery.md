# 分仓交付

| 仓库 | 分支 | 已审核提交 |
| --- | --- | --- |
| agent-sop | main | 87cc166c687cbf86057d5ba4e3001b9c28307c10 |
| server | dev | 33f5ca7a74f8a24cb1f77dc1bd211fbd7e713cff |
| ai-workspace | main | 5c040b54cd4e0a9a35ff9be6865b7510a6efdd56 |
| game_specs | main | 本文件所在提交，仅当前任务和关联输入清单 |

前三仓已推送。规格在Complete后定向提交并推送，未作SVN提交，无关暂存及历史删除保留。使用attachments.json显式列出200个本任务补充文件，包括前后全量原始报告/逐套日志、外层计时、冻结源码清单、安装及干净检出材料；与任务引用合并进入evidence/review-package。清单和包均为派生材料，不替代外层任务状态。字节检查范围为evidence-checksums.json，完成后核对实际Git blob和远端，不以本地摘要一致冒充已交付。
