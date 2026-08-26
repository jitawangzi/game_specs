# AiSopLayering 设计契约

## DC-001 分层模型
SOP 分两层：(A) **标准流程层** — 持续演进的核心资产，在 `.claude` 子模块仓；(B) **项目领域层** — 随项目漂移，在项目根 `.ai-workspace/`（根 Git 跟踪）。判据：是否值得跨项目长期演进、git 历史是否要干净。

## DC-002 迁移内容映射
| 源（.claude 子模块） | 目标（根 Git） | 性质 |
|---|---|---|
| `context/`（全部） | `.ai-workspace/context/` | 项目领域 |
| `specs/`（全部 features） | `.ai-workspace/specs/` | 需求/设计 |
| `scripts/cleanup-tomcat-by-base.ps1` | `.ai-workspace/scripts/` | 项目部署 |
| `scripts/tomcat-instance.ps1` | `.ai-workspace/scripts/` | 项目部署 |
| `workflows/parallel-development.md` | `.ai-workspace/workflows/` | 项目专属（Tomcat 隔离） |
| `workflows/agent-routing.md` 项目专属段 | `.ai-workspace/workflows/agent-routing-project.md` | 项目专属 |
子模块保留：`skills/ agents/ workflows/(标准部分) schemas/ scripts/(门禁) distribution/ config/ specs/features/AiSopLayering`(本功能 spec)。

## DC-003 skills 对 context 的引用
skills（标准流程层）引用 context（项目领域层）是"流程引用领域知识"，属合理跨层引用。迁移后 skills 内 `.claude/context/` 路径引用改为 `.ai-workspace/context/`。skills 仍属标准流程层（教 agent 如何加载领域知识，非领域知识本身）。路径改为 `.ai-workspace/context/` 不破坏 skills 的标准流程属性——它只是把"领域知识在哪"这个可配置点指向项目层。

## DC-004 spec 路径校验
`Assert-CanonicalSpecDirectory`（workflow-owner.ps1）当前硬校验父链为 `.claude/specs/features`。改为校验"存在 `specs/features/<Feature>` 结构"，父根允许 `.claude` 或 `.ai-workspace`，由 `SERVER_NEW_AI_SOP_SPEC_ROOT` env 或固定逻辑决定。过渡期兼容 `.claude/specs/features`（本功能 spec 迁移前）与 `.ai-workspace/specs/features`（迁移后）。

## DC-005 迁移顺序（避免门禁死锁）
1. 先改 `Assert-CanonicalSpecDirectory` 兼容新路径（代码先行，不迁移内容）。
2. 在根 Git 创建 `.ai-workspace/{context,specs,scripts,workflows}/`。
3. 用 `git mv`（子模块内）把 context/specs/tomcat scripts/parallel-development.md 标记删除（子模块不再跟踪）；内容复制到根 Git `.ai-workspace/`。
4. 改 skills/workflows 内路径引用 `.claude/context`→`.ai-workspace/context`、`.claude/specs`→`.ai-workspace/specs`。
5. 本功能 spec `AiSopLayering/` 也迁到 `.ai-workspace/specs/features/AiSopLayering/`（最后，避免迁移中自身门禁失效）。
6. 全量测试 + Approve 流程对新路径验证。

## DC-006 SHA 门禁过渡
已批准 spec（AiSopPortabilityP0 的 01/06）内容不变，只动位置。`00_workflow_state.json` 的 specDirectory 字段更新到新路径；SHA 不变。门禁脚本对 spec 路径的读取从 `.claude/specs` 改读 `.ai-workspace/specs`，校验 SHA 仍匹配。

## DC-007 .gitignore 与根 Git
根 Git `.gitignore` 不得忽略 `.ai-workspace/`。`.ai-workspace/` 全部内容由根 Git 跟踪。子模块 `.gitignore` 不需改（context/specs 迁出后子模块不再有它们）。

## DC-008 workflows 标准部分保留
`workflows/agent-routing.md`、`workflows/superpowers-adapter.md`、`workflows/shared-artifacts.md` 中与项目无关的标准流程编排留在子模块。仅 `parallel-development.md`（整文件项目专属）与 `agent-routing.md` 项目专属段迁出。`superpowers-adapter.md` 中的"游戏服务端"举例属标准流程说明，保留。

## DC-009 不变量测试
- 迁移后 `workflow-state Approve/ValidateTestCoverage` 对 `.ai-workspace/specs/features/AiSopLayering/` 正常。
- skills 引用路径更新后，skill 加载与 context 引用一致。
- 全量测试套件绿。

## DC-010 范围排除
本功能不改名 `.claude`→`.ai-sop`（后续独立阶段）、不做 `.agents/` 多 agent 适配（后续独立阶段）、不碰游戏代码、不改其他 feature 的 spec 内容。
