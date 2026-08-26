# 技术契约：AiSopArchitectureOptimizationR16 (SOP 流程架构与交付防御优化)

## 1. 架构与契约条款 (Design Contracts)

### DC-01: test-coverage.schema.json 精简 [依据: BR-01]
- 修改 .ai-sop/schemas/test-coverage.schema.json，移除 testCase 中对 setup、trigger、assertions、cleanup 的必填限制；
- 必填项收敛为：id、title、priority、testTypes、requirementIds、designIds、automationCarrier；
- status 枚举保持 ["PLACEHOLDER", "PLANNED", "IMPLEMENTED", "VERIFIED"]。

### DC-02: ValidateTestCoverage 阶段解耦 (Phase-Aware) [依据: BR-02, AC-01]
- .ai-sop/scripts/workflow-state.ps1 的 ValidateTestCoverage 接收 -Phase 参数（可选 PLAN 或 VERIFY）；
- 若未显式传入 -Phase，脚本自动从 feature-state.json 的 phase 字段推导：
  - 若 phase 为 PLANNING、REQUIREMENT_*、DESIGN_* 或 unknown，推导为 PLAN；
  - 其余推导为 VERIFY；
- 在 PLAN 阶段：Get-CoveragePlaceholderWarnings 仅生成 Warnings/Info，不产生阻止构建的 Errors，只要条款追溯完整且 SHA 一致即返回 VALID；
- 在 VERIFY 阶段：严格检查 P0/P1 用例不可为 PLACEHOLDER，且 automationCarrier 指向的文件必须真实存在并包含 @Test。

### DC-03: SyncCoverage 初始骨架生成优化 [依据: BR-03]
- SyncCoverage 操作生成的用例初始状态设为 "PLANNED"，优先级默认为 "P1"，不强行填入冗余的伪 assertions 树。

### DC-04: VerifyCompletion VCS 未跟踪代码文件硬阻断 [依据: BR-04, EX-01, AC-02]
- .ai-sop/scripts/workflow-state.ps1 的 VerifyCompletion 在释放归属前执行 VCS 状态扫描：
  - SVN: 执行 svn status --ignore-externals，检查处于 ? 状态的文件；
  - Git: 执行 git status --porcelain -uall 确保递归展开所有未跟踪子目录中的文件；
  - 路径规范化: 统一将路径分隔符转换为标准斜杠 / 进行匹配；
  - 过滤与白名单: 仅检查代码与配置扩展名（.java, .groovy, .kt, .xml, .properties, .proto, .ps1），且仅限 src/, test/, scripts/, distribution/, config/ 目录；自动豁免 .log、.tmp、build/、.gradle/、.svn/、.git/ 等构建与临时文件；
  - 若发现未版本化代码文件，添加 failure 并输出：unversioned code files found: <file_list>。

### DC-05: 编译产物多模块递归嗅探 [依据: BR-05]
- CheckCompletion 与 VerifyCompletion 在检查编译产物时，支持扫描 **/build/classes/**/main 与 **/target/classes（扫描深度建议限制在 4 层以内），避免 Gradle/Maven 多子模块工程静态误判。

### DC-06: 人工确认正向自然语言关键词契约 [依据: BR-06]
- 在 .ai-sop/distribution/templates/root/AGENTS.md、AGENTS.md、SUPERPOWERS_MANUAL.md 的人工确认容差规则中固化正向确认词库：没问题、可以、按这个搞、OK 写吧、没意见、冲、通过、批准、Proceed、LGTM；
- AI 识别到以上正向确认意图且无转向词时，自动触发门禁写入。

## 2. 设计规则与风险控制 (Design Rules)

### DR-01: VCS 检查降级与健壮性 [依据: BR-04, EX-01]
- 若工作区未安装 SVN/Git CLI 或并非版本控制工作副本，VCS 检查输出 [?] 建议项，不因命令缺失抛出异常导致流程卡死。

### DR-02: 兼容旧版 coverage JSON [依据: BR-01]
- 对已有包含完整 assertions 结构树的旧版 05_test_coverage.json 保持 100% 向后兼容。

## 3. 测试与工作流约定 (Test & Workflow)

### TW-01: 自动化测试覆盖 [依据: AC-01, AC-02, AC-03]
- 在 .ai-sop/scripts/tests/workflow-state.tests.ps1 中编写并运行覆盖以下场景的测试：
  1. ValidateTestCoverage -Phase PLAN 放行未创建 Carrier 的测试计划；
  2. ValidateTestCoverage -Phase VERIFY 严格拦截缺失 Carrier；
  3. VerifyCompletion 拦截未版本化的新 Java 类；
  4. 精简 Schema 校验通过性。