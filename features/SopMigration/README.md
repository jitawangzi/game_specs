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
