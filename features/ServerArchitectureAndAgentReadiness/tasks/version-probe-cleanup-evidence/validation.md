# 版本探测清理未知修复验收

## 需求及边界

用户在引擎48bb690的真实隔离反例确认：版本工具父进程退出0、后代仍持有输出管道，底层诊断被吞为UNAVAILABLE，运行器误返回0。原始用户报告与独立回收记录见 evidence/user-*.json。

本任务默认T2。保留测试自动发现、每套900秒、版本探测10秒、原排空/清理预算和四路名额；不改变完成条件、不减少用例、不引入审批门禁。不连接游戏服务、业务数据库或真实区服。

## 修复与证据契约

- 每次版本探测持久保存最终probe和原生failure：有效/原始退出码、原始诊断、可得PID与启动时间、stdout/stderr及清理状态。
- Dispose之后才判定终态。OUTPUT_DRAIN_TIMED_OUT表示后代未确认，不因父进程退出0或局部Cleanup.confirmed=true抹除。
- 普通版本非零、空版本、启动失败但清理确认仍仅UNAVAILABLE。启动异常携带是否启动、身份及最终清理事实；无事实不推断安全。清理诊断或清理异常不覆盖原始启动错误，WarningAction Stop也不截断原错误及附件。
- 运行器执行全部发现套件；suite的passed/failed仍是实际套件数。准备清理未知使summary.outcome=FAILED、environmentCleanupUnconfirmed>0、运行器exit1；Quiet同样展示诊断。生产入口不会按进程名/裸PID自动杀未知后代。

## 定向回归

正式测试 53855a16fa0b4fa69b8c38babdc661ed，exit0、输入稳定。包括正常版本/空版本/非零23，真实父退出0且后代持管道，真实missing-executable，启动后confirmed/unknown/absent事实，Dispose迟发/抛错，以及真实启动失败后清理诊断/抛错+WarningAction Stop组合。

真实orphan在独立回收前检查子PID与启动ticks，观察native runner原始退出1、内部probe有效125/原始0、原生failure保留。外层夹具也可能继承管道，此诊断明确校验、不视作目标测试失败或成功的替代。随后按同一身份回收并等待未完成清理；初始调试失败原文和早期后代退出核对留在 evidence/initial-fixture-*。精确替身部分只证明对应错误传播与分类，不冒充真实权限切换。

当前源码语法 eb3fe61019b6468e9c31dec199b0663a，110个PS文件解析成功。运行器原有回归 dda7091a281144aabb4f9681e4ca531d通过；安装后将以当前输入重跑同批。

## 独立审核

calibration_business_review、calibration_failure_review均对最终7文件freeze给出PASS；本轮先发现启动清理确认误报、再发现WarningAction Stop覆盖原错，均在后续同范围修复及复审。详见 evidence/review-rounds.md，原轮冻结未覆盖改写。审核为只读，不代替实际测试。

## 全量与安装

引擎提交 c2aae7573732dc4012a46144c82ecd38df82d4bf，已推送origin/main并核对远端。最终全部自动发现套件51/51通过，执行51、失败0、原生退出0、无套件运行器诊断，耗时580521ms；summary.outcome=PASSED，environmentCleanupUnconfirmed=0。原报告目录 C:/Users/jitaw/AppData/Local/Temp/ai-sop-tests-97d415804a714438bf99aa797ff3d4b1，完整复制到 evidence/engine-full，命令及摘要见 evidence/full-run.json。冻结源码无变化。此耗时为本机一次观测，不作性能收益归因。

安装Verify=VERIFIED；7/7实际文件与提交原始字节一致，见 evidence/installed-source-check.json。Git规范化换行后的提交字节与工作区原冻结摘要分别记录，没有混用。

当前安装副本五个最新批次均退出0、输入稳定且摘要一致：
- compile/engine-syntax：4694825ffee74aa1a02b2a4ae0260a7a，110个PS文件。
- compile/workspace-syntax：c7068df7628f43ddb42b2e9b1ac62b6a，36项。
- test/version-environment：5dd3634a0d3c48f2902dddcf6c3fb711，真实四场景及异常/组合回归。
- test/runner-regression：b489d6c83237456fa8681b7121f22c1d，原运行器回归。
- test/workspace-contract：5e6ad9259a2b43f8923555df76edeb8c，110项及安装投影一致性。

发现通过官方写入入口关闭，须在实际审查导出中可读取；记录包含repair.feature/taskId/commits/regressionRunIds与closure。task.json是完成状态权威；提交与远端以Git核对结果为准。

## 适用范围

本轮Windows实跑；Linux/macOS夹具分支只作静态检查，未宣称跨平台实测。工具版本观察不证明依赖功能、业务逻辑或集群验收。源码冻结绑定实际被测外部引擎；宿主Task Run的输入摘要不单独证明外部目录源码。安装后再以正式提交与宿主当前输入验证。
