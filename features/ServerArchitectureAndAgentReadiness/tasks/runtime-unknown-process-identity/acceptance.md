# 未知进程身份与 Stop 恢复验收

默认 T2。依据用户报告修复 RUNTIME-DISCOVERY-001：原枚举候选命令行为空时直接跳过，未登记且仍存活的进程会被遗漏。审查又确认恢复候选和旧登记路径的静默 Get-Process 可能把查询被拒绝当作不存在，本任务同时修复这些直接相关分支。

工作区基线 12661aef898ae18fb0d6d28d924d34e605fa8c8f。空或空白命令行候选先做保守存活判断；仍活或查询异常时记录 CANDIDATE_IDENTITY_UNKNOWN，最终返回 LOCAL_RUNTIME_STOP_INCOMPLETE。只有明确 ObjectNotFound 或已退出才算结束。所有停止操作仍要求完整身份与固定进程句柄；未知候选和外部进程不会因名称/PID被终止。其他可核验的本轮进程继续处理，启动意图与既有登记文件保持原字节，以便另一执行者再 Stop。

验证使用真实独立 pwsh 控制器、持久状态业务进程夹具；没有启动 Game/Login、连接业务存储或模拟真实操作系统权限切换。保留原启动并发、登记失败、清理再失败、PID前崩溃及伪 argv 等用例；新增八组发现分支及四组旧登记分支：null、空白、空命令行候选消失、空命令行且查询拒绝、可匹配候选查询拒绝、明确 ObjectNotFound、未知外部进程、Status 只读，以及只有旧登记时 Stop 查询拒绝、Status 命令行 null/空白/CIM 拒绝。每组核对其他本轮进程继续处理、未知/外部进程不被误杀、记录保留，以及新执行者恢复可读身份后 Stop 和重复 Stop。

最终 workspace-syntax run 26740eba11d149acb8ddeea89e7072d3：24 项通过；runtime-concurrency-tests run 230f7cc322ed44d0bf6f42ce3437722a：所有旧用例及新增分支通过；workspace-contract run f0f6830454f241449f12130b314d87fd：106 项通过。真实子控制器返回与预期一致，三批输入稳定。首轮成功记录 e9adf507、4a24d6f2、de0600b4 保留，未当作审后版本的最终证据。成功夹具目录按已有受限清理逻辑移除，失败则保留；不将受控业务夹具说成真实权限切换验收。

独立审核促成两处补充：review_rules 发现只有旧登记时 Status 仍可把不可读身份显示为 ownedRunning=false，已改为明确身份不可用并逐条汇总失败，追加三组旧登记 Status 回归；review_runtime 指出明确 ObjectNotFound 捕获分支也须按项目规范留下诊断，已记录 LOCAL_RUNTIME_PROCESS_EXITED，仍保持已退出的成功语义。两位复审以最终代码和上述最终批次为依据。

未知候选也可能是无关 Java 进程：若当前权限无法读取其身份，保守报告发现不完整；不自动提权、不猜归属、不误杀。其他历史发现保持自身状态。最终修复提交 6466e923310c6a59e5dcf1302ca32be39bef82a9，review_rules 和 review_runtime 均复审 PASS，核对最终三批原始日志、输入稳定性与 source-hashes.json。RUNTIME-DISCOVERY-001 据此关闭；引擎补充证据导出属于另一个尚待全量串行复验的任务，不能据本任务 PASS 宣称整体已收尾。
