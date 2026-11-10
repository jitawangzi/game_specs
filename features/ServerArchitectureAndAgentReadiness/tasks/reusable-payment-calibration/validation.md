# 验收结果

最终源码：宿主 dev `6130fa1bf6e33e7d5c5dfc4eee3ec2bbe5a0ad17`；工作区 main `aa19896a3c863991a9488604511d56bfa88ab3fa`。引擎保持 `46eb0256f23127b75eeb588a96e29869ea30d71c`，无引擎代码改动，本轮未重跑49套引擎全量。

- FirstChargeCalibrationTest：3/3，三种契约各走替身与真实 buy；test-compile 与 Surefire 3.5.2 成功，购买 Future 正常/异常终态均有断言。
- payment-trial-tools：六个真实进程（含写报告后超时）、十个终态替身、六个非法报告；另核对健康原版/恢复版。输出排空/捕获故障为终态替身，不冒充实际IO故障注入。
- workspace-syntax：34项；workspace-contract：109项，安装 Verify 通过。
- 正式反证最终批次：原版、提前凭证、身份匹配缺失、恢复版退出0/1/1/0，每阶段五个精确方法，两种变异各两处预期断言失败，无错误/跳过。四进程收尾与清理健康，2531个源/副本输入恢复匹配。

所有最新批次通过且 inputsStable=true，输入摘要相同，见 [批次索引](evidence/final-runs.json)、[反证结果](evidence/payment-trial-final/trial-results.json)、[恢复核对](evidence/payment-trial-final/restoration.json)、[校准JUnit](evidence/first-charge-calibration-final.xml)、[脚本回归](evidence/classification-final/classification-results.json)。原始 Task 日志和输入清单由最终交付包归档。

首次校准编译失败因夹具错误调用生成配置的无参构造器；改为生成类既有 XML 构造接口后复测通过，失败记录8ebbce5保留。首轮通过和新增终态断言后的最终复测分别保留，不改写旧证据。源码冻结见 evidence/source-freeze.json，初版另存 source-freeze-initial.json。

配置及 writer 是隔离夹具，活动快照解码不是数据库冷读。不覆盖下单前校验、领取发奖、完整Game/Login、平台、跨节点恢复和Linux/macOS。现有本机日志配置诊断保留在原始输出中；不声称测试覆盖日志系统正确性。临时源码/报告有意保留，未连接Apollo或业务存储。

两位独立审核及增强断言复审均PASS，见 [审核记录](review.md)。第3项状态序列测试按人工约定留到下次状态链路修改，当前未新增框架、门禁或档位要求。
