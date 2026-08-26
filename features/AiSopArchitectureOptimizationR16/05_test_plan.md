# 测试计划：AiSopArchitectureOptimizationR16 (SOP 流程架构与交付防御优化)

## 测试用例矩阵 (Test Cases)

<!-- meta: { "id": "TC-01", "title": "test-coverage.schema.json 契约精简与纯元数据模式验证", "covers": ["BR-01", "DC-01", "DR-02"], "priority": "P1", "carrier": ".ai-sop/scripts/tests/workflow-state.tests.ps1" } -->
### TC-01: test-coverage.schema.json 契约精简与纯元数据模式验证
- 前置条件: 准备不含 setup/trigger/assertions/cleanup 的纯元数据 coverage JSON 文件。
- 触发操作: 使用 Read-JsonObject 结合 schemas/test-coverage.schema.json 进行校验。
- 断言预期: 校验通过无异常，Schema 不再强制要求深层 assertions 结构树。

<!-- meta: { "id": "TC-02", "title": "ValidateTestCoverage 在 PLAN 阶段放行未创建测试类的覆盖计划", "covers": ["BR-02", "DC-02", "AC-01"], "priority": "P1", "carrier": ".ai-sop/scripts/tests/workflow-state.tests.ps1" } -->
### TC-02: ValidateTestCoverage 在 PLAN 阶段放行未创建测试类的覆盖计划
- 前置条件: 准备覆盖矩阵文件，其中用例指向的 Java 测试类尚未在磁盘上创建，且状态为 PLANNED。
- 触发操作: 执行 workflow-state.ps1 -Operation ValidateTestCoverage -Path ... -Phase PLAN。
- 断言预期: 脚本输出 VALID，对尚未创建的 Carrier 仅记录 Warn/Info，不抛出阻断错误，破除 TDD 前置死锁。

<!-- meta: { "id": "TC-03", "title": "ValidateTestCoverage 在 VERIFY 阶段严格校验 Carrier 物理存在性与 @Test", "covers": ["BR-02", "DC-02"], "priority": "P1", "carrier": ".ai-sop/scripts/tests/workflow-state.tests.ps1" } -->
### TC-03: ValidateTestCoverage 在 VERIFY 阶段严格校验 Carrier 物理存在性与 @Test
- 前置条件: 准备覆盖矩阵文件，其中用例指向不存在的测试文件或无 @Test 注解的类。
- 触发操作: 执行 workflow-state.ps1 -Operation ValidateTestCoverage -Path ... -Phase VERIFY。
- 断言预期: 脚本输出 INVALID_PLACEHOLDERS 并返回非零错误，明确指出缺失的 Carrier 文件。

<!-- meta: { "id": "TC-04", "title": "SyncCoverage 自动生成初始状态为 PLANNED 的纯元数据骨架", "covers": ["BR-03", "DC-03"], "priority": "P1", "carrier": ".ai-sop/scripts/tests/workflow-state.tests.ps1" } -->
### TC-04: SyncCoverage 自动生成初始状态为 PLANNED 的纯元数据骨架
- 前置条件: 准备包含标准 metadata 注释块的 05_test_plan.md。
- 触发操作: 执行 workflow-state.ps1 -Operation SyncCoverage -Path ...。
- 断言预期: 自动生成的 JSON 文件中，用例状态默认为 PLANNED，优先级为 P1，且不再填充冗余伪 assertions 结构。

<!-- meta: { "id": "TC-05", "title": "VerifyCompletion 在存在未跟踪源码文件时硬阻断交付", "covers": ["BR-04", "DC-04", "DR-01", "EX-01", "AC-02"], "priority": "P1", "carrier": ".ai-sop/scripts/tests/workflow-state.tests.ps1" } -->
### TC-05: VerifyCompletion 在存在未跟踪源码文件时硬阻断交付
- 前置条件: 在 Git/SVN 工作区新建未被 git add / svn add 的测试类 src/com/game/NewTestClass.java。
- 触发操作: 执行 workflow-state.ps1 -Operation VerifyCompletion -Path ...。
- 断言预期: 脚本输出 VERIFY_COMPLETION_FAIL，检查列表中显示 [X] 存在未加入版本控制的代码文件，退出码为 1。

<!-- meta: { "id": "TC-06", "title": "CheckCompletion 与 VerifyCompletion 递归探测 Gradle 多模块编译产物", "covers": ["BR-05", "DC-05"], "priority": "P1", "carrier": ".ai-sop/scripts/tests/workflow-state.tests.ps1" } -->
### TC-06: CheckCompletion 与 VerifyCompletion 递归探测 Gradle 多模块编译产物
- 前置条件: 在子模块路径 core/build/classes/java/main 创建编译产物。
- 触发操作: 执行 workflow-state.ps1 -Operation VerifyCompletion -Path ...。
- 断言预期: 产物检查判定为 [v] 编译产物存在，成功识别多模块目录。

<!-- meta: { "id": "TC-07", "title": "人工确认正向自然语言词库规范与全量 14 套测试套件回归", "covers": ["BR-06", "DC-06", "TW-01", "AC-03"], "priority": "P1", "carrier": ".ai-sop/scripts/tests/workflow-state.tests.ps1" } -->
### TC-07: 人工确认正向自然语言词库规范与全量 14 套测试套件回归
- 前置条件: 完成全部代码与文档修改。
- 触发操作: 运行 pwsh -NoProfile -File .\scripts\run-all-tests.ps1。
- 断言预期: 14 套测试套件 100% 全部通过（PASS）。