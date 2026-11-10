# 两位独立审核

对象：引擎工作树相对 46eb025；最终冻结见 [source-freeze.json](evidence/source-freeze.json)。默认 T2，独立审核是用户已约定的交付要求，不增加机器门禁。两位首轮不共享结论，均只读，没有认领、修改或自行执行测试。

## 首轮与修复

| 审核者 | 发现 | 修复与回归 |
|---|---|---|
| calibration_business_review、calibration_failure_review | P2：锁释放后读取返回摘要，可能采纳另一写者版本 | 返回本次 canonical JSON 精确摘要；断点在响应前插入第二真实事务，核对首响应不采纳新摘要，后续陈旧写入被拒绝 |
| calibration_business_review | P2：终态可直接再次关闭/驳回 | 终态统一仅允许 Reopen；覆盖 CLOSED/DISMISSED 的 Update/Close/Dismiss 拒绝 |
| calibration_business_review | P2：PASSED 与非零退出码矛盾记录可接受 | 同时检查 exitCode=0；补矛盾成功记录反例 |
| calibration_failure_review | P3：无日志及报告引用时摘要漏提示 | UNVERIFIED/RUN_EVIDENCE_NOT_RECORDED；实际 export 回归 |

## 修复后独立复审

两位各自核对 8/8 文件冻结摘要、当前源码、回归断言和真实语法记录 36574d59ab204456b7d977de5ecf336d（6 个脚本、2 JSON、PASSED、退出 0、输入稳定）。两位均给 PASS，范围是本次修正源码及已核验语法证据，未发现新的可证实缺陷。未把审核 PASS 写成全量验收通过；全量与安装后记录由控制器补入 validation.md 和 task.json。

Linux/macOS 未实跑；事务中断为实际落盘边界异常注入，不宣称断电/权限切换验收。引用校验只证明结构、任务归属和记录自洽，不证明原始业务回归语义、提交内容或人工批准。
