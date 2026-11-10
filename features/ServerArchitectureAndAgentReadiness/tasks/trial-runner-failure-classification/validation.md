# 验收记录

默认T2。修复提交8192bbfd4415c06a90e64306faf42c149b4c36b7位于specs仓库，修正版入口为本任务[evidence/run-trial.ps1](evidence/run-trial.ps1)，由配套trial-process-result.ps1负责运行器终态判定。旧behavior-contract-test-sensitivity是原始验收归档，未改写；宿主状态一致性说明已指向新入口。

P2根因是旧代码只排除exit0，故退出2、124、125即使是运行器故障，也可能结合已有匹配JUnit被计为变异命中。现在WaitForExit及Dispose之后归档process.json，先要求已完成、退出已知、无运行器/输出/清理故障且清理确认退出，再要求原版/恢复全部退出码0、变异全部恰为1，之后核对原有5方法和目标断言。未新增SOP门禁，未放宽超时或删除断言。

[分类结果](evidence/classification-results.json)：6个真实pwsh子进程先写入历史有效断言报告夹具，然后分别退出1、0、2、124、125或真实等待超时。历史脚本实际判定段接受报告后的真实超时124，修正版明确拒绝；真实夹具均确认清理。另10个终态替身覆盖清理未确认/诊断、输出排空/读取、未完成/未Dispose/退出未知和退出码不一致。共16项及健康原版/恢复0判定通过，替身不等于真实系统IO故障注入。

[完整业务复跑](evidence/trial-results.json)：新独立副本四阶段实际退出0/1/1/0，各执行5方法；原版和恢复全通过，变异各产生2个预期AssertFalse失败，无errors/skipped。四份process.json均记录FailureCode=0、无诊断、Dispose完成且清理确认退出，未把故意断言失败混作运行器故障。正式runId309e3e7ccb464167ab3251edd5a77216。奖励、存储仍是替身，durableStore=null，不代表真实钻石、数据库或支付平台验收。

最新正式语法11504658faa844c88693c89d3dfdc1da（4脚本）、分类7696e0071b924131a5053b59b2822bd2、宿主契约8eb679506216434db95aea4b9123a648（106项）均PASSED、inputsStable=true。任务命令及历史以task.json为准。[恢复核对](evidence/restoration.json)显示共享和恢复副本各2530摘要匹配，旧任务差异为空。首轮分类现场独立保留，最终脚本摘要见script-freeze.json。

发现TRIAL-RUNNER-FAILURE-001按修复提交、回归runId及[独立终审](final-review.md)关闭。保留旧0/1/1/0观察，不追认旧脚本未保存的新增终态条件。隔离源码/构建/报告有意保留，实际测试进程已收尾；未启动Game/Login、未连接业务数据库、未执行SVN提交。

引擎和业务源码未变，本轮未重跑49套引擎全量，也未扩大为跨平台验证。包为Complete前派生快照，后续以任务终态和提交/远端只读核对为准，不事后编辑历史证据。
