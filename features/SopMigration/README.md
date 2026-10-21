# 个人服务端 SOP 迁移

- 宿主：个人 Java 服务端 `server`；Feature：`SopMigration`；TaskId：`migrate-20261021`。
- 档位：T2（默认）。范围为治理安装、context 迁移、验证与独立 Git 同步，不涉及 Java 业务实现。
- `.ai-workspace` 使用 `ai-workspace.git/main`；specs 按用户确认复用 `game_specs.git/main`，保留既有历史和功能目录，新增 Dragon 旧需求。
- aircraft 的工作树不作修改；用户已确认其原 ai-workspace remote 后续自行调整。

## 验收点

1. `.ai-sop` 安装版本与锁一致，入口与 Hook 投影通过 Verify。
2. 工作区包含 context、schemas、scripts、specs、workflows；旧 8 份 context 均有知识去向和来源说明。
3. 引入跨项目经验，按个人项目 Maven/JDK 21/Protobuf/Module 保存模型适配，不污染通用引擎。
4. `.claude_old` 原件及宿主已有文件哈希保持不变；宿主源码不提交、不推送。
5. 工作区语法/Schema/链接/迁移契约检查通过；引擎修复按底座 AGENTS 运行全量套件。
6. Task Complete 成功，工作区与 specs 分别提交推送，远端提交与本地一致。

## 验证边界

工作区脚本的 compile 证据为 PowerShell 解析及 JSON/Schema 校验；test 证据为实际迁移契约与安装一致性校验。本任务没有修改 Java 源码，不将此结果宣称为 Maven 编译、游戏服务启动、数据库操作或业务联调通过。

引擎单独修复了 origin/HEAD 默认分支识别，保留 fork-point 及防止基线缩窄的校验。首轮全量运行因 PATH 缺 svn/svnadmin 为 32/33；补齐临时签名有效的工具后重新执行全量，不跳过测试或降低断言。

最终执行结果见本功能 `tasks/migrate-20261021/task.json` 与收尾补充。

## 2026-10-22 审查补充

独立任务 `audit-fixes-20261022`，T2（默认），承接用户提供的 Antigravity 报告。验收范围：补足旧 Skills 项目知识和跨项目模式、纠正源码不符的旧说明、修复 API 导出与 classpath、新增独立仓库同步入口及真实 Java 测试 Profile；底座修复免任务诊断和最小 Doctor，并由官方安装器同步。

完整问题处置在宿主 `.ai-workspace/workflows/migration-audit-20261022.md`。新增工具必须用临时本地 Git 仓库和真实 Java 类加载验证，知识文档与安装以工作区契约验证，JUnit Profile 必须产生实际测试记录而不是零测试 BUILD SUCCESS。原 `.claude_old`、已有 PlayerManager 修改及其他功能任务保持原样。机器执行与收尾见 `tasks/audit-fixes-20261022/`。

### 审查补充验证结果

- 引擎 `69181cf3a2315711bd9b1a97b27d76b855da7542`：自动发现的 34/34 套件通过，已推送并安装到两个宿主，manifest 与投影校验通过。aircraft 仅同步底座安装，其旧知识仓库和暂停任务未改动。
- 个人宿主实际 wrapper：在隔离的未登记及 INACTIVE 会话中，Verify、Doctor、Status、Inputs、Preflight、Help 均获准并执行成功，权限记录未改变；新增诊断尚未由 Antigravity 客户端现场复测。
- `java-unit-smoke`：core 的 TagManagerTest 实际执行 17 项，0 失败、0 错误、0 跳过，本轮产生 4 份 Surefire XML；相应 reactor 编译成功。运行 ID `3b9d0ca70b914aa6ad81aa172a8efa3f`。
- `workspace-syntax`：10 项通过；运行 ID `c92d57a2ed064624ad249ca54b5c3dac`。
- `workspace-contract`：92 项通过；运行 ID `78c6ff248e7c453ba23325da6ad56ee7`。
- `workspace-script-tests`：仅暂存内容提交/推送、脏树拒绝拉取、干净树 fast-forward，以及新 util 字节码优先于旧依赖 JAR 均通过；运行 ID `197c952cd0324c23a88281abaff0577e`。Git 测试仅使用临时本地远端。
- SHA-256 对比确认旧 `.claude_old` 全部 27 个文件、原 PlayerManager 修改、aircraft 暂停任务及 guard token 未变化。

以上四个宿主 Profile 均由 Task Run 保存 PASSED 且 inputsStable=true 的真实记录；RecordSync 与 Complete 结果以任务 JSON 为准。输入起点采集超出预算而为 UNAVAILABLE，采用正常验证完成，未申请豁免。全量游戏测试、联网模拟客户端、服务重启与数据库业务未验证。宿主 `run_client.ps1`、`export_api.bat` 修改保留本地，未提交宿主仓库；任务记录、输入证据与知识分别在 specs 和外层工作区提交。
