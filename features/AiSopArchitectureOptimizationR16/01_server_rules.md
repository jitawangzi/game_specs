# 需求规则：AiSopArchitectureOptimizationR16 (SOP 流程架构与交付防御优化)

## 1. 业务需求条款 (Business Requirements)

### BR-01: Markdown-First 测试覆盖契约与 Schema 瘦身
- `05_test_plan.md` 作为测试计划人类可读唯一真源；
- `05_test_coverage.json` 瘦身为纯元数据矩阵（包含 `id`, `title`, `priority`, `status`, `testTypes`, `requirementIds`, `designIds`, `automationCarrier`）；
- `schemas/test-coverage.schema.json` 将 `assertions`, `setup`, `trigger`, `cleanup` 调整为可选（Optional）字段，废弃深层 AST 结构树的必填要求。

### BR-02: TDD 阶段解耦的测试覆盖校验 (Phase-Aware Coverage Verification)
- `ValidateTestCoverage` 接收 `-Phase <PLAN|VERIFY>` 参数（未传时自动从 `feature-state.json` 的 `phase` 字段推导）；
- 在 `PLAN` 阶段（设计/测试计划期），仅校验需求/设计条款是否 100% 覆盖及哈希一致性，对 `status="PLANNED"` 或尚未创建的 Carrier 文件仅记 `INFO`/`WARN` 并返回 `VALID`，彻底破除 TDD 前置死锁；
- 在 `VERIFY` 阶段（最终交付验收期），严格校验 P0/P1 用例状态不可为 `PLACEHOLDER`，且 `automationCarrier` 必须在磁盘物理存在并包含 `@Test` 注解。

### BR-03: SyncCoverage 骨架生成优化
- `SyncCoverage` 生成初始用例骨架时，状态默认设为 `"PLANNED"`，优先级默认为 `"P1"`，不强行填充生硬的假断言。

### BR-04: VCS 交付前未版本化代码文件机检
- `VerifyCompletion` 在 SVN 工作副本下执行 `svn status --ignore-externals`，在 Git 仓库下执行 `git status --porcelain`；
- 若在 `src/`、`test/`、`scripts/`、`distribution/`、`config/` 目录下发现状态为 `?`（SVN 未跟踪）或 `??`（Git 未跟踪）的代码/配置文件（`.java`, `.groovy`, `.kt`, `.xml`, `.properties`, `.proto`, `.ps1`），直接判定 `FAIL` 阻止 Complete，并输出待添加文件清单。

### BR-05: 编译产物探测增强
- `CheckCompletion` 与 `VerifyCompletion` 增加对 Gradle 多模块编译路径（如 `**/build/classes/java/main`、`**/build/classes/groovy/main`、`**/target/classes`）的递归嗅探，避免多模块工程静态误判。

### BR-06: 扩充人工确认正向自然语言关键词
- 在文档与规则中明确扩充正向确认词库（`没问题`、`可以`、`按这个搞`、`OK 写吧`、`没意见`、`冲`、`通过`、`批准`、`Proceed`、`LGTM`）。

## 2. 例外与边界 (Exceptions)

### EX-01: 临时与构建缓存文件白名单豁免
- VCS 未跟踪检查自动过滤 `.log`、`.tmp`、`build/`、`.gradle/`、`.svn/`、`.git/` 等构建缓存和临时日志文件，不产生误报。

## 3. 验收标准 (Acceptance Criteria)

### AC-01: TDD 设计期测试覆盖校验放行
- 执行 `workflow-state.ps1 -Operation ValidateTestCoverage -Path ... -Phase PLAN` 时，即便 Carrier 测试类尚未创建，返回 `VALID`。

### AC-02: 交付期未跟踪代码文件硬阻断
- 当源码目录下存在未执行 `svn add` 或 `git add` 的新 `.java` 文件时，`VerifyCompletion` 返回非零退出码并输出阻断提示。

### AC-03: 全量测试套件绿灯
- 运行 `run-all-tests.ps1`，全部 14 套测试套件 100% 通过。