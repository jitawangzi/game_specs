# AiSopLayering 需求规则

## 目标
将 AI SOP 拆分为两个清晰的分层，使"标准流程"作为跨项目持续演进的核心资产、"项目领域知识"作为随项目漂移的本地层，二者 git 历史各自干净、互不污染。

## 背景
当前 `.claude`（独立子模块仓）混合了三类内容：
1. **标准流程**（skills/agents/workflows-流程编排部分/schemas/门禁scripts/distribution）— 值得长期演进、跨项目共享
2. **项目领域知识**（context/、specs/features/、workflows 的 Tomcat 隔离部分、tomcat 部署脚本）— 随项目更换失效、本地漂移
3. 历史原因三类混在同一 git 历史，导致标准流程的演进被项目领域的频繁改动淹没。

本功能把第 2 类迁出子模块、进入项目根 Git（`.ai-workspace/`），让子模块只剩第 1 类。

## 需求（BR）
- BR-1：`context/` 及其全部内容从 `.claude` 子模块迁出，移到项目根 `.ai-workspace/context/`，由根 Git 跟踪。
- BR-2：`specs/` 及其全部 features 从 `.claude` 子模块迁出，移到项目根 `.ai-workspace/specs/`，由根 Git 跟踪。
- BR-3：项目专属脚本 `scripts/cleanup-tomcat-by-base.ps1`、`scripts/tomcat-instance.ps1` 从子模块迁出到 `.ai-workspace/scripts/`。
- BR-4：`workflows/parallel-development.md`、`workflows/agent-routing.md` 中项目专属部分（Tomcat 端口/Redis/mongo/ai_lab_scheduler）抽离到 `.ai-workspace/workflows/`，子模块内 workflows 只保留与项目无关的标准流程编排。
- BR-5：子模块脚本里写死 `.claude/context`、`.claude/specs` 的路径引用改为 `.ai-workspace/context`、`.ai-workspace/specs`（保留 `.claude/specs/features/AiSopLayering` 自身的 spec 路径在迁移期不阻断）。
- BR-6：`workflow-state.ps1` 的 `Assert-CanonicalSpecDirectory` 与 spec 目录约定更新：spec 根从 `.claude/specs/features` 改为 `.ai-workspace/specs/features`，但必须保持已批准 spec 的 SHA 门禁不因路径迁移而误触发（迁移本身是一次设计批准的合法变更）。
- BR-7：不修改任何游戏代码（`src/com`、`WebRoot`、`config`）、不修改已批准的其他功能 spec 内容（只迁移位置）。
- BR-8：迁移后子模块 git 历史不再含项目领域知识提交；根 Git 历史承载项目领域演进。

## 约束
- `.claude` 子模块名暂不改（改名 `.ai-sop` 是后续独立阶段，不在本功能范围）。
- `context/`、`specs/` 迁移用 `git mv`（子模块内）/新增（根 Git）保留可追溯，不丢内容。
- 已批准 spec（如 AiSopPortabilityP0 的 01/06）SHA 不变（内容不动，只动位置），门禁脚本对 spec 路径的校验需兼容新旧位置过渡。
- 本功能 spec 自身（AiSopLayering/01/06）放在迁移后的 `.ai-workspace/specs/features/AiSopLayering/`（或在迁移前临时放 `.claude/specs/`，迁移时一并移动）。

## 验收（AC）
- AC-1：迁移后 `.claude/context/`、`.claude/specs/` 不存在；内容在 `.ai-workspace/context/`、`.ai-workspace/specs/`。
- AC-2：子模块 `git log` 近期提交不含 context/specs 内容改动（迁出后）。
- AC-3：`workflow-state.ps1 Approve/ValidateTestCoverage` 对 `.ai-workspace/specs/features/*` 正常工作。
- AC-4：全量测试套件绿，门禁脚本路径引用更新后功能不变。
- AC-5：根 Git 跟踪 `.ai-workspace/`；`.gitignore` 不误忽略它。
- AC-6：项目专属 Tomcat 部署脚本与流程在 `.ai-workspace/`，子模块 workflows 不再含 Tomcat/Redis/mongo 项目专属描述。
