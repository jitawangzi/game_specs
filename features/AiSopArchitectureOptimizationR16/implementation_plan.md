# AiSopArchitectureOptimizationR16 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (- [ ]) syntax for tracking.

**Goal:** 落地 Markdown-First 测试覆盖契约瘦身、TDD 阶段解耦 (Phase-Aware)、VCS 未版本化代码交付硬阻断、Gradle 多模块产物嗅探与正向确认容差扩充。

**Architecture:** 改造 schemas/test-coverage.schema.json 放宽断言必填；升级 workflow-state.ps1 实现 Phase-Aware 校验与 VCS 扫描；同步全套文档与测试套件。

**Tech Stack:** PowerShell 7.0+, JSON Schema 2020-12, SVN CLI, Git CLI.

**Spec:** .ai-workspace/specs/features/AiSopArchitectureOptimizationR16/06_design_contract.md

## Global Constraints
- 维持现有 T3/T2/T1/FAST_TRACK 档位分层不变；
- 100% 向后兼容已有带完整 assertions 结构树的旧版 coverage JSON；
- VCS 扫描在非版本库或无 CLI 环境下安全降级；
- 14 套全量测试套件 100% 绿灯通过。

---

### Task 1: test-coverage.schema.json 契约精简 (Markdown-First Schema)
**Files:**
- Modify: schemas/test-coverage.schema.json
- Test: scripts/tests/workflow-state.tests.ps1

**Interfaces:**
- 	estCase definition: remove setup, 	rigger, ssertions, cleanup from equired.

- [ ] **Step 1: Write failing test for minimal coverage JSON schema validation**
- [ ] **Step 2: Run test and verify failure**
- [ ] **Step 3: Modify schemas/test-coverage.schema.json to make assertions optional**
- [ ] **Step 4: Run test and verify it passes**

---

### Task 2: workflow-state.ps1 Phase-Aware TDD 阶段解耦 & SyncCoverage 优化
**Files:**
- Modify: scripts/workflow-state.ps1
- Test: scripts/tests/workflow-state.tests.ps1

**Interfaces:**
- ValidateTestCoverage -Path <Path> [-Phase <PLAN|VERIFY>]
- SyncCoverage default status = "PLANNED", priority = "P1"

- [ ] **Step 1: Write failing test for ValidateTestCoverage -Phase PLAN and SyncCoverage default state**
- [ ] **Step 2: Run test and verify failure**
- [ ] **Step 3: Implement Phase-Aware logic and SyncCoverage update in scripts/workflow-state.ps1**
- [ ] **Step 4: Run test and verify it passes**

---

### Task 3: workflow-state.ps1 VCS 未跟踪代码硬阻断 & 多模块产物嗅探
**Files:**
- Modify: scripts/workflow-state.ps1
- Test: scripts/tests/workflow-state.tests.ps1

**Interfaces:**
- VerifyCompletion VCS scanning (svn status --ignore-externals & git status --porcelain -uall)
- Multi-module classes detection (**/build/classes/**/main, **/target/classes)

- [ ] **Step 1: Write failing test for VerifyCompletion untracked file rejection and multi-module classes detection**
- [ ] **Step 2: Run test and verify failure**
- [ ] **Step 3: Implement VCS scanner and multi-module classes detection in scripts/workflow-state.ps1**
- [ ] **Step 4: Run test and verify it passes**

---

### Task 4: 规则文档、模板与 Manifest 同步
**Files:**
- Modify: distribution/templates/root/AGENTS.md
- Modify: AGENTS.md
- Modify: SUPERPOWERS_MANUAL.md
- Modify: distribution/project-manifest.json
- Test: scripts/tests/doc-script-contract.tests.ps1

- [ ] **Step 1: Add positive approval words to AGENTS.md and templates**
- [ ] **Step 2: Update manifest SHA256 hashes**
- [ ] **Step 3: Run doc contract tests and verify pass**

---

### Task 5: 14 套全量回归测试与发布同步
**Files:**
- All scripts and tests

- [ ] **Step 1: Run pwsh -NoProfile -File .\scripts\run-all-tests.ps1 in D:\project\agent-sop**
- [ ] **Step 2: Verify 14/14 suites PASS**
- [ ] **Step 3: Git Commit & Push to origin/main**
- [ ] **Step 4: Pull submodule in d:\svn\server_new and update lock file**
- [ ] **Step 5: Run ai-sop.ps1 Doctor in d:\svn\server_new**