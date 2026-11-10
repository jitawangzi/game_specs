# P2 验收依据

统一摘要曾只读取 finalization.tests，最新编译 FAILED/exitCode=1 仍可能 attentionCount=0。用户实际反例原样归档 [user-reproduction.json](evidence/user-reproduction.json)。本次默认 T2，不增加门禁，不改变 Complete 或发现记录写入工具。

- 遍历全部 latest 批次，非 PASSED、退出非0或输入不稳定必须有关注项，精确引用原始批次。
- 覆盖编译失败、超时、中断、PASSED但输入不稳定、PASSED但退出非0，以及测试失败。
- 同一批次后续成功不把历史失败当作最新失败；多个不同失败批次分别显示。
- 保留测试专用 tests 字段、全部历史与只读/非阻断语义。
- 真实 export 回归旧实现因目标断言失败（RED），修复后同一测试通过（GREEN）；不把执行器异常当作反例命中。
- 引擎自动发现完整套件按既有预算验证；宿主安装后运行相关导出回归、语法/契约及安装核对。源码未变不重复全量，明确区分完整引擎验收与安装后定向验证。
- Windows 实跑；Linux/macOS 未实跑。独立审核两位；原用户49/50的独立测试报告保留其历史结论，不改写为全量重跑通过。
