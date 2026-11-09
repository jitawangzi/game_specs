# 升级兼容性验收

## 根因与修复绑定

真实旧7dc0e9c脚本先加载，再加载caf0420：Dispose找不到七参Begin重载，Disposed=true且两次调用后子进程仍活。原始red.json、复现脚本和旧夹具见evidence/targeted，正式回归修复前失败现场见evidence/red-fixture；探针均用独立持有句柄补救清理。历史复现脚本记录当时caf0420工作树，不能用它对已修版本不再复现的结果否认原问题。

修复提交9a9853d3bcdf4d52ef99181032eb294350c3a36f，已推送引擎main。冻结219个文件，索引树3168e666108ac3b58baa36d735aad3b7d32e29c9与提交树一致。源码摘要见evidence/source-freeze.json；Git换行规范化与工作树原始字节分开核对。

## 最终全量与定向证据

自动发现41套，四路并行全部通过；没有放宽900秒套件超时或删除已有断言。evidence/full/results.json与83份原始全量材料逐字节复制，调度日志见evidence/full-suite.log。新增升级套件覆盖旧六参/七参ABI两组各7个生命周期检查，以及有/无主错时报告再次写入失败。旧六参是冻结的真实脚本，七参明确为其ABI变体。

既有hidden-process套件继续验证输出排空、进程树超时、阻塞清理预算和重复Dispose不重试；新句柄仅在清理尚未启动便失败时允许再次清理。正常进程在等待前登记独立救援句柄，退出后再次登记确定性验证已退出分支。

evidence/targeted/report-diagnostic-red.log及evidence/report-red-fixture保留测试实现阶段曾遗漏无主错报告诊断的失败，已修后重新通过；这些历史失败不改写成成功。最终结论绑定冻结版本全量，较早regression-green.log只代表当时定向范围。

## 真实安装后同一父进程自检

已审脚本evidence/installation/install-hot.ps1由同一个父PowerShell（记录PID 38864）先加载旧六参类型并创建旧句柄，再通过官方CLI子进程实际安装9a9853d。安装完成时旧子进程仍存活，然后父进程加载新版helper：旧类型仍为六参，新命名空间为七参；旧/新句柄均清理成功，元数据探针保留真实exit=7和输出，直接在该父进程调用安装Verify也成功。结果及安装输出见该目录result.json、same-process-verify.json和controller.log。

before、fresh和安装进程各有身份核对后的独立救援，最终全部confirmed/exited，异常诊断为空或预期的主动PROCESS_INTERRUPTED；cleanupConfirmed=true，cleanupErrors为空。输出排空未知及其他基础设施失败不能由confirmed字段单独掩盖。

219份安装文件中218份与提交原始blob一致，commit.cmd仅为.gitattributes显式eol=crlf转换，未发现其他差异。独立空目录干净检出同一提交后，升级与既有清理两个套件通过；旧版夹具随提交交付，不依赖历史Git或本地未跟踪文件。清单/命令/原始报告见evidence/clean-checkout。

## 宿主正式批次

三批Task Run均PASSED、inputsStable=true，统一输入摘要22c070482a2734fe43d2af5e5ac78ad10091a8d582a23cb9984043c1a6037192；原始日志见evidence/host。

| 批次 | runId | 实际范围 |
| --- | --- | --- |
| workspace-syntax | 0d3d60e82e0140c9ba337b0d13f74fb4 | 28项宿主脚本语法 |
| workspace-contract | 9d4f3ed5ed204f6aba5bc5b36fb64d2b | 106项契约、安装一致性 |
| installed-cleanup-upgrade | 6298984864c54a33886d5d2bea3325bc | 已安装升级回归及原有清理回归 |

## 限制与收尾事实

本轮未验证Linux/macOS、跨权限进程或业务数据库。升级不会迁移旧对象已有ScriptMethod，也不会自动修复此前被旧代码误标Disposed=true的对象；该类既存故障应按已知身份补救处理。本轮支持升级前仍有效的句柄在加载修复后正常清理。

宿主约85MiB超过默认8MiB起点预算的问题仍未解决；500ms/8MiB约束未改，也未重拍本任务Start基线。不把清理P2关闭扩大成默认起点可用。任务Complete结果以task.json、版本交付以各仓Git及远端核对为准，保留其他四项暂存内容。
