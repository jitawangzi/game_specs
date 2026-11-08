# 审查导出补充证据结构异常修复验收

默认 T2，修复 REVIEW-SUPPLEMENT-001。引擎提交 a488d46382d837be8ac60125d97066d9266433fa 已发布至 agent-sop.git/main 并通过正式安装器安装到宿主；宿主仅修改 .ai-sop 指针和 tools/ai-sop/ai-sop.lock.json 的 commit。源码发布前及安装后自动发现的全部 37 套均通过。两位独立最终复审均 PASS；宿主提交 c40b9036a381ed44e8d8d55e3b6527ddff164e32 已推 server.git/dev。规格仓本记录随任务收尾提交至 main。

## 行为与回归

evidence.json 解析结果必须是 IDictionary 且原始 JSON 顶层为对象，才赋给 supplement。原始首 token 判断防止 PowerShell 将单元素对象数组展开后误当对象。格式异常时仅该材料标为 UNAVAILABLE，附 SUPPLEMENTAL_EVIDENCE_UNREADABLE；清理与未验证范围保持 NOT_RECORDED，其他有效历史和发现继续输出，原文件不被改写。

回归覆盖 null、空数组、单元素对象数组、字符串、数字、布尔值和语法损坏七种形态，断言诊断、状态、不虚构结果、三条历史/两项最新批次及发现保留、原文件摘要不变。已有正常对象、路径边界、输入过期/损坏、清理失败可见性及干净检出测试继续执行。CLEAN_CHECKOUT_BUILD_FAILED 是缺依赖故障夹具的预期结果，不是宿主构建失败。

## 验证与版本绑定

| 阶段 | 原始记录 | 结果 |
|---|---|---|
| 引擎发布前完整串行 | 193ed7bb687445c98ae50667f7b9796e；evidence/engine-full-serial | 37/37 PASS，输入稳定 |
| 发布前两脚本 AST 解析 | 70a1a3ad21da47339aff9420c8f025b7 | PASS，输入稳定 |
| 安装后宿主语法 | a051a7b3974644d8a6a08a9a5da97865 | 24 项 PASS，输入稳定 |
| 安装后契约与安装 Verify | 57ae55bf94854334a0fa9248cba22ba4 | 106 项 PASS，安装 VERIFIED，输入稳定 |
| 安装副本定向回归 | 30df0680528e45a0a4571faf16043ea2 | PASS，输入稳定 |
| 安装后两脚本 AST 解析 | 88a0ac41e5224823ba94608bdc35c471 | PASS，输入稳定 |
| 安装副本完整串行 | e2c07e689ffa440eb1404664d6486a66；evidence/engine-full-installed | 37/37 PASS，输入稳定 |

以上 RunId 同名原始日志位于 evidence/。全部自动发现套件的结果和逐套 stdout/stderr 均保留。engine-full 与 engine-syntax 各自复用原批次，安装后未缩小验证范围。任务保持 ACTIVE 到安装复验结束，未拆任务以规避输入变化。

外部引擎源码不由宿主 inputDigest 单独涵盖：以基线 79a84c946604aeebb96e3daff0c0fa17c2e5b9e0、三修改文件摘要及差异、发布提交共同绑定。安装后通过 install-source-binding.json 核对源码与安装副本逐字节一致；最终完整测试直接运行宿主 .ai-sop 中的脚本。四项锁定组件按 Git 原始 blob 摘要核验，未使用工作树行尾转换后的摘要替代。宿主实际差异保留于 evidence/host-install.diff。

## 审核

review_rules 与 review_runtime 分别完成源码只读复审，核对语法、全部套件发现清单、执行结果、原始日志字节及三文件摘要，均 PASS 后才发布；详见 evidence/source-review.json。两人也独立确认安装身份及已完成定向回归，见 evidence/install-identity-review.json；完整安装结果最终复审亦为双 PASS，记录见 evidence/final-review.json；两位审核者独立核对自动发现套件、原始日志与归档、最新各批稳定输入及验收边界。

## 失败历史与边界

首轮并行 31/37：外层 Task Run 注入的 AI_SOP_INVOCATION_SESSION_ID 覆盖五套测试的夹具会话，另有一套缺少 svn/svnadmin。第二轮仅在测试子进程清除该环境变量、追加便携 SVN PATH；不改变系统 PATH、宿主会话或生产门禁。原临时 SVN 工具缺 DLL，退出 -1073741515；后取 VisualSVN 官方独立包，svnadmin 1.15.0 签名有效，来源与摘要见 evidence/test-environment.json。

第二轮并行 35/37：workflow-evidence-safety 的 expired 场景在加锁分支报 WORKFLOW_REGISTRY_IO_ERROR；workflow-task-scope 在应检查基线变动前报 WORKFLOW_DEADLINE_EXCEEDED。底层原因未证明，不能仅凭并行条件认定为锁等待超时；原日志与具体位置见 evidence/engine-full-parallel-retry 和 parallel-followup.json。独立证据安全复测及随后两次完整默认串行通过，不证明并行可靠。parallel-suite-intermittent 验证待办保持 OPEN，与本次 P2 分开跟踪。两轮失败及完整原日志均保留在 evidence/engine-full-initial、evidence/engine-full-parallel-retry。

本次未启动真实 Game/Login、未修改业务数据库，测试在临时夹具内执行；原始日志和便携工具作为验收材料保留。各套件执行自己的清理，但未额外证明整机所有临时资源均清空。另一项进程未知身份修复及其真实权限切换未验证边界见 ../runtime-unknown-process-identity/acceptance.md。导出摘要匹配仅证明材料对应，不代表测试语义或业务全覆盖。
