# 独立审核记录

默认T2；本轮两位独立审核来自用户要求，不新增流程门禁。审核者为 `calibration_business_review` 与 `calibration_failure_review`，均为只读静态审核，未代替控制器运行测试。

| 轮次 | 结论及处理 |
|---|---|
| 首轮18文件 | 两位均FAIL：原run在kill请求后、close前拒绝，新增调度可提前释放名额。原反例见evidence/old-run-probe.json；旧冻结见evidence/source-freeze-before-repair.json。 |
| 补充兼容性核对 | 合法JSON数值零0.0/0e0/-0.0不应因CLR浮点类型误报；已补真实Schema→读取→export回归。 |
| 两组隔离及异常修复 | 第一位PASS；第二位指出真实unknown回归硬编码2，默认串行仅分配1，仍需修正。该版本未通过整体验收，完整运行已明确中断，20个已捕获所属进程退出。 |
| 最终21文件 | 两位分别PASS。容量继承1/2、capacity+1排队项、禁止继续派发及独立补救均核对；日志cleanup-1.log/cleanup-2.log通过。21/21冻结匹配，109个PS和6个JS语法运行bb333c17b6e347f099e9fd1195d94737通过。 |

最终实现保留原生命周期顺序、断言、189次Hook/28次任务/7次其他命令的待核对集合；两组使用独立工作区和注册表，当前冻结见 [source-freeze.json](evidence/source-freeze.json)。默认单名额走all原链，两名额走cursor/other隔离链；全局额度4，单调用25秒、套件900秒不变。额外2秒仅用于故障清理；未知退出保留PID、原错误及现场。

摘要共用记录事实，测试摘要仍只看test，关注项包括compile，不改关闭/Complete规则。工具路径版本为观察结果，不证明测试语义；缺Git/SVN不静默跳过。宿主context追加说明已纳入审核。

终审的PASS只覆盖源码与已有定向证据，不能提前代表最终全量、安装、性能或交付完成；后续实际结果见validation.md。首次51/51及中断运行均原样保留，不复用为最终通过。Windows之外未实跑，也不代表业务存储验收。
