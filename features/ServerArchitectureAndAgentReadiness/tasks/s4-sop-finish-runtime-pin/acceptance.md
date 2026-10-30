# SOP 运行时固定维护

本次依据用户明确授权，按 T2 处理独立安装维护；目标提交为 `78658f0eb68752edd9322a0f890ea9077ea746b6`，旧版本为 `69181cf3a2315711bd9b1a97b27d76b855da7542`。不恢复已完成的业务任务，不关闭缺陷。

验收点：

- 仅在 `.ai-sop` 执行普通本地 fetch 和精确 detached checkout，更新既有锁的 commit 与四个官方摘要，保留 sourceUrl 和其他字段。不得运行 Install/Update 覆盖投影。
- 安装版本、锁 Schema、官方摘要链及官方 Verify 的退出码和结构化 VERIFIED 结果必须同时通过；不能以旧版安装正常代替目标安装完成。
- 父索引原字节及旧暂存 gitlink、18 个实际投影、根指令、21 个业务文件、9 个旧规格文件及 8 个旧输入清单保持不变。备份与哈希位于私有 `.runtime/sop-finish-runtime-pin/before.json`。
- `evidence/verify-runtime.ps1 -Mode Basic` 执行真实 PowerShell AST 与配置 Schema 基础检查；默认 All 另验证精确目标、冻结状态、官方 Verify、已安装的 69 条 finish 回归及实际安装路径的 dispatcher JSON 决策与无生命周期写入。
- 编译类基础检查和相关测试通过 Task Run 保存。相同目标重测使用同一 Kind/Batch，保留失败；RecordSync 后满足门禁才 Complete。阻塞只能暂停，不能伪造 DONE。
- 独立 AGY Gemini4 HIGH 的真实宿主 native finish、严格结构化审核结果及后续提交由 controller 执行。本脚本不调用模型，不构造审核回执。

源码批准依据由 Studio 的 `sop-finish-commit.json`、`sop-utc-commit.json` 提供，归属 Studio；归档兼容性报告仅作为升级计划。安装任务不重新宣称源码审核或完整 36 套测试。Java、协议、业务文档、数据库及网络服务不在本次维护范围；业务 330 方法 gate 后续单独刷新。

续做记录：首次普通 fetch 被保护元数据权限拒绝，已保留失败和暂停记录。同一开发会话续做后，通过受审查的精确提权运行 `evidence/apply-runtime-pin.ps1`，已完成本地 fetch、目标 detached checkout 和官方锁摘要刷新；官方 Verify 返回目标提交、退出码 0 和 VERIFIED。该脚本只允许旧净 checkout 与原锁作为起点，校验冻结状态；失败仅回退自己的 checkout 与锁，不可盲目重放。

安装验证与独立审核分开记录：维护任务的基础检查、已安装的 69 条 finish 断言和实际 dispatcher 无生命周期写入检查通过后，按 T2 收尾；真实宿主 AGY 审核及业务 330 方法 gate 仍由 controller 执行，不作为本开发会话已经完成的审核证明。
