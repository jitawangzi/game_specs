# 测量方法

基线：be86dc07a1b03780745aa84d0095dbc3a9d67793，D:/work-all/.tmp/suite-efficiency-before 干净本地克隆。执行 `pwsh -NoProfile -File scripts/run-all-tests.ps1 -Parallel -MaxParallel 4`，45/45，562422ms。原始结果与逐套输出见 evidence/before-full；总耗时外层Stopwatch记录于 evidence/before-timing.json。

候选：冻结树 f673184df210cd4787ea9052528b201ee0ceaade，226文件摘要见 evidence/source-freeze.json。保持相同工具、SVN路径、并发及默认单套900秒，增加 `-DurationReport <before-full/results.json>`，只改变排队顺序。等基线进程退出后再启动，避免两轮全量争用CPU。

两轮不是严格性能实验：基线期间曾并行执行少量开发定向测试；环境缓存与系统负载可能不同，新版本还增加了附件/调度回归。因此耗时差只能说明本机本次完整执行结果，不能把全部差值归因调度或宣称稳定加速比例。调度机制由隔离回归验证，具体效果另用原始总耗时与每套数据评价。

不减少套件/断言/性能采样，不放宽超时，不复用历史PASS，不为达到收益目标排除慢套件。新增阶段计时仅记录原始执行时间，不影响结果。若没有实测收益，如实保留结果并继续定位。
