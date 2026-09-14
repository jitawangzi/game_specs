# CaravanGuard → Cursor 开发交接（2026-09-13）

## 1. 接管目标

继续执行已批准的 CaravanGuard（押镖/商队护送）T3 实施，不重新做需求或设计。当前停在 Superpowers SDD 的 **Task 1：旧 PVP 行为表征**，尚未进入任何 CaravanGuard 生产代码 Task。

Cursor 接管后必须先完成 Task 1 的修复、双审和复验；Task 1 未双审通过前，不得开始 Task 2。

## 2. 权威文档与门禁

- 需求：`01_server_rules.md`，`APPROVED`，SHA-256 `60866ca774b78780f74dee9c0868654ac71e091885bce052610b34725f370533`
- 设计：`06_design_contract.md`，`APPROVED`，SHA-256 `da815297352e05f7a805a3ffa618a20d6486b04c5481a04bac0d3b5af1f0378c`
- 设计审查：`07_design_review.md`，最终 `PASS`
- 行为影响：`04_change_impact.json`
- 测试计划/矩阵：`05_test_plan.md`、`05_test_coverage.json`
- 实施计划：`D:\svn\server_new\docs\superpowers\plans\2026-09-12-caravan-guard.md`
- SDD ledger：`D:\svn\server_new\.superpowers\sdd\2026-09-12-caravan-guard\progress.md`
- Task 1 brief/report：同目录 `task-1-brief.md`、`task-1-report.md`
- 跨工具状态：`feature-state.json`（phase=`IMPLEMENTING`）

`01`/`06` 当前哈希与门禁匹配。不要修改它们；如果确需改变业务/契约语义，必须先按 AGENTS.md 执行 `ResetApproval` 并重新人工确认。

## 3. 工作区与版本控制

- 物理工作区：`D:\svn\server_new`，必须在此带 `.svn` 的工作副本继续。
- SVN 是团队真源；本地 Git 仅用于 SDD 检查点/review diff，禁止把 Git commit 当成 SVN 交付，禁止推送项目代码。
- SDD 总基线：`191e6b48a66e832b67868b1849fd4158ee9e4705`
- 当前 Git HEAD：`b018444cb533187314209bbea7da7bb7b54205c9`
- Task 1 已有检查点：
  - `8548b8d` — 初始旧 PVP 表征
  - `0fb9675` — 第一轮审查修复
  - `5a12a8d` — 确定性 Guard / StarCraft 分层断言
  - `b018444` — 刷新 04 真实 digest

当前 HEAD 之上有 **Repair Loop 3 的部分未提交修改**，必须保留并先审阅：

- `M .ai-workspace/specs/features/CaravanGuard/05_test_plan.md`
- `M src/test/game/caravanguard/CaravanProtocolTestFixture.java`
- `M src/test/game/caravanguard/TestCaravanPvpLegacyCharacterization.java`

它们已经：

- 将 StarCraft 的假备用 member 改为通过正式 fixture 创建的真实第三名 Player，并纳入清理；
- 把 StarCraft 冷读断言改为兼容 attacker-win / defender-win 两种合法随机结果；
- 更新 05 中对应 Given/Then 描述。

这些修改尚未完成测试、SyncCoverage、门禁、提交或复审。不要 reset/checkout/覆盖。

无关工作树内容，禁止纳入任何提交：

- `M .ai-sop`：部署副本已快进到 agent-sop 源仓提交 `85b36cf`，属于已知独立改动；
- `?? gen_stats.py`：用户原有无关文件。

如需修改 `.ai-sop`，源文件只能改 `D:\project\agent-sop`，提交/push 后再由 `D:\svn\server_new\.ai-sop` pull/fast-forward；禁止直接在部署副本维护。

## 4. Owner 接管

当前 Owner 仍为 ACTIVE CODEX，专门保留给跨工具 `Transfer`：

- Feature：`CaravanGuard`
- Workflow：`SUPERPOWERS`
- 原 ownerId（不可更换）：`SUPERPOWERS_CODEX_CaravanGuard_20260912_01`
- 当前 agent：`CODEX`

Cursor 启动并取得自己的 session/grant 后，应读取 `.workflow-owner.json`，自动执行：

```powershell
pwsh -NoProfile -File ./.ai-sop/scripts/workflow-owner.ps1 -Operation Transfer `
  -SpecDirectory ".ai-workspace/specs/features/CaravanGuard" `
  -Feature "CaravanGuard" -Workflow SUPERPOWERS `
  -Agent "CURSOR" -OwnerId "SUPERPOWERS_CODEX_CaravanGuard_20260912_01"
```

不要 ForceRelease；凭证与 ownerId 都存在，正常路径是 Transfer。若 Cursor hook 提示归属冲突，用户口令“接管任务”即授权它自动 Transfer。

## 5. Task 1 已确认成立的结果

以下问题已修复并经最近一轮审查确认：

- Arena/StarCraft 唯一业务 Act 走正式 `ServerEntrance.getPlayerProcess().doHttpRequest(message)`；GM/DAO 仅 Arrange/Observe/Cleanup。
- Guard null 分支使用确定性双槽旧数据：主槽为缺失正数 UUID、辅助槽为真实 Guard；旧 formation 装载保留 `guardUUIDs[0]=missing` 并将辅助配置压缩为 `guardXLSIDs[0]>0`，因此排除早退并稳定命中 `PVPFightHelper` 的 `GuardHelper.getGuard(...) == null -> continue`。
- Act 内已无后台线程、Redis/DAO 时序切换或 `Thread.yield` 竞态。
- StarCraft fresh scenario 的第一条业务协议是 `SC_BATTLE`；查询/回放均在 battle 与冷读之后。
- Mongo cold read 与 Redis-current 断言已区分旧 120 秒节流语义。
- Arena `bypassesPriorQuery=false`；全局 bypass 由 StarCraft Case 提供。
- 04/05 已按批准的 TW-1.8 收敛为 Arena + StarCraft 两个代表旧键；未抽样同质类型用 `excludedWithReason` 声明；完整 `behaviorVariants` 保留。
- AC-8 已由独立 PLANNED `TC-CARAVAN-SNAPSHOT-IMMUTABLE` 承接，不再由旧 PVP Case 冒领。
- 跨 JVM Redis 锁、唯一 ID、Arena/StarCraft `finally` 恢复、逐玩家清理与 suppressed failure 汇总已实现。

## 6. 系统化判责结论（不要推翻重做）

StarCraft 曾出现正式 `SC_BATTLE` 成功但 Mongo 冷读 `atked=0`。系统化复现与调用链判责为 `[TEST_ERROR]`：

- defender-win：`PVPFightHelper:489-490` 先保存 energy，消耗 `lastToDB=0` 的即时 Mongo 写；随后 `subMemberHpP` 才 `atked++`，第二次保存仅写 Redis；
- attacker-win：`PVPFightHelper:438-445` 先保存 `energy=0`，随后才 `subMemberHpP`/`atked++`，第二次保存同样被 120 秒 Mongo 节流；
- 06 明确要求不改变旧 StarCraft 保存顺序，因此禁止修改生产代码或 Act 后强刷 Mongo。

正确断言：

- 两种胜负的 Mongo 首存均为 `atked=0`；
- defender-win：Mongo `energy == response.defEnergy` 且 `1 <= energy < arrangedEnergy`；
- attacker-win：Mongo `energy == response.defEnergy == 0`；
- 两支最终都用正式 Redis-first getter 断言最新 `atked=1`、`energy == response.defEnergy`。

当前未提交 Java diff 已按此方向实现，但尚未运行验证。

## 7. Cursor 的第一段续跑步骤

1. 完整阅读根 `AGENTS.md`、Superpowers `subagent-driven-development`、项目 `implementation-engine` / `implementation-auditor` / `logic-auditor`，以及本交接列出的 brief/report/ledger/01/04/05/06。
2. 完成 Owner `Transfer`，然后 `Validate`。
3. 检查当前 Repair Loop 3 diff，确认真实第三名 Player 的军团/成员/战斗记录与 cleanup 全链一致；确认测试对两种 `fight.win` 分支的冷读断言符合上节调用顺序。
4. 先运行：

```powershell
.\gradlew.bat compileTestJava --no-daemon
.\gradlew.bat test --tests test.game.caravanguard.TestCaravanPvpLegacyCharacterization --no-daemon
```

建议至少再运行一次聚焦类以验证随机胜负不会造成假失败；不要做无界高频循环。

5. 检查测试 XML：不得再出现由 fixture 创建的“备用成员 Player 不存在”错误；既有 Logback/Janino 与 shutdown 噪音记录为 `PRE_EXISTING_LEGACY`，不要越权改生产关闭流程。
6. 05 已修改而 coverage 尚未同步。当前 `05_test_plan.md` SHA 为 `e7777af67c1ed63f64910b8714e163b52ab54842f772f035f7c98b54ebf76414`，coverage 仍记录旧 SHA `8045d8919ac5601949b5cbcd42465e5fbe4773331b93c928c4262930d52410da`。必须重新运行 `SyncCoverage`，再补回 schema 无法推断的 `entryPointIds/variantKeys/facetIds/invariantIds/bypassesPriorQuery/persistenceColdReload/serverState`，禁止手写伪 executionEvidence。
7. 运行：

```powershell
pwsh -NoProfile -File .ai-sop/scripts/workflow-state.ps1 -Operation ValidateTestCoverage `
  -Path .ai-workspace/specs/features/CaravanGuard/05_test_coverage.json -Phase PLAN `
  -OwnerWorkflow SUPERPOWERS -OwnerAgent CURSOR `
  -OwnerId SUPERPOWERS_CODEX_CaravanGuard_20260912_01

pwsh -NoProfile -File .ai-sop/scripts/workflow-state.ps1 -Operation ValidateChangeImpact `
  -Path .ai-workspace/specs/features/CaravanGuard/04_change_impact.json `
  -OwnerWorkflow SUPERPOWERS -OwnerAgent CURSOR `
  -OwnerId SUPERPOWERS_CODEX_CaravanGuard_20260912_01
```

如 commit 后 digest 改变，按真实工作树重新 AssessRisk/刷新 04，再复验；不得伪造 digest。

8. 用显式路径创建 Task 1 修复检查点，只允许 04/05 与两个测试 Java；绝不包含 `.ai-sop`、`gen_stats.py`。更新 `task-1-report.md` 与 ledger。
9. 从总基线 `191e6b4` 到新 HEAD 生成 fresh review package；派独立 `implementation-auditor` 与 `logic-auditor Mode E` 复审。两边 PASS/PASS_WITH_WARNINGS 前不得关闭 Task 1。
10. Task 1 双审通过后，按实施计划从 Task 2 开始逐任务执行：每个 Task 均为 fresh implementer → implementation audit → logic audit → fix/re-review。全部完成后显式执行 `requesting-code-review` 与 `verification-before-completion`，最后走 SVN 交付，不是 Git push。

## 8. 可直接交给 Cursor 的首条提示词

```text
接管并继续 CaravanGuard T3 开发。先完整阅读 AGENTS.md 和
.ai-workspace/specs/features/CaravanGuard/CURSOR_HANDOFF.md，读取 feature-state.json、
docs/superpowers/plans/2026-09-12-caravan-guard.md 以及 .superpowers/sdd/2026-09-12-caravan-guard/ 下的 brief/report/ledger。

用原 ownerId SUPERPOWERS_CODEX_CaravanGuard_20260912_01 将 ACTIVE Owner 从 CODEX Transfer 到 CURSOR；不要 ForceRelease。保留当前 HEAD b018444 之上的 Repair Loop 3 未提交修改，禁止 reset/checkout，禁止提交无关 .ai-sop 和 gen_stats.py。

当前只完成 Task 1：核验真实第三名备用 Player 与 attacker-win/defender-win 条件冷读断言，运行 compileTestJava 和聚焦 CHARACTERIZATION（建议两次），重新 SyncCoverage 并细化 05_test_coverage.json，跑 PLAN coverage 与 ValidateChangeImpact，显式路径提交，再派 implementation-auditor + logic-auditor Mode E 双审。双审通过前不要进入 Task 2；通过后严格按实施计划继续全部任务、最终 code review、verification-before-completion 和 SVN 交付。
```

