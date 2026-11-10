# 两位独立审核记录

任务 version-probe-cleanup-evidence，默认 T2；用户追加双审核，未增加机器门禁。审核者分别只读相同冻结源码、适用规则、真实编译及定向执行日志，不修改任务、不自行执行测试。

## 第一轮（source-freeze-round1.json，6文件）
- calibration_business_review：FAIL。启动失败但底层已确认清理时，调用方没有返回句柄，默认 UNCONFIRMED 误报整体失败。静态确认；修复为启动异常附带原始错误、启动身份及最终清理事实，不能把无句柄一概视为安全。
- calibration_failure_review：PASS，未确认其他缺陷。结论不替代另一审核者发现，也不用于最终交付。

## 第二轮（source-freeze-round2.json，7文件）
- calibration_business_review：PASS，核对真实 missing-executable、启动后确认/未知/无事实和 Dispose 分支，编译 e843a550f6ea42e688bd23e897fa6878、测试 1400819ed40047e8a7eb2353168a14b1。
- calibration_failure_review：FAIL。清理诊断的 Write-Warning 在 WarningAction Stop 下会提前中断原错和异常附件传播，属本轮直接耦合的遗留异常链。改为显式 Continue，补充原函数启动失败→清理诊断/抛错→WarningAction Stop 回归。

## 最终轮（source-freeze.json，7文件）
- calibration_business_review：PASS。逐项7/7匹配，确认原错误、清理事实及失败记录保留；宿主 project-tooling.md 末尾说明准确。
- calibration_failure_review：PASS。原警告中断修复；新增组合回归经过原启动和真实清理后注入诊断/异常，记录原错和未知事实。
- 共同核对编译 eb3fe61019b6468e9c31dec199b0663a：退出0、110个PS解析成功；定向 53855a16fa0b4fa69b8c38babdc661ed：退出0、输入稳定，所有场景通过。两条警告为主动故障注入。

审核时全量、安装与交付核验待执行；结果另见 validation.md。只读审核不是跨平台验收，Linux/macOS 未实跑。
