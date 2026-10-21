# 共享功能规格与任务

本仓库为 `game_specs.git/main`。按用户确认保留原有功能历史，个人项目新增 Dragon 资料及 SopMigration 任务；历史目录存在不代表个人服务端已实现相同业务。

在个人宿主使用 `ai-sop.ps1 Task -Operation Discover -Feature <目标功能>` 缩小范围。其他项目的 LEGACY/PAUSED 任务仅作历史查询，不因发现列表出现而自动恢复；权限不随 Git 同步。

`commit.cmd -Message "说明"` 仅提交手动暂存内容并推送；先 `git add -- <本任务文件>` 与审阅 `git diff --cached`。`pull.cmd` 要求工作树干净且只做 fast-forward。两个入口固定在此仓库运行，不提交外层 context，不注入本机代理；失败时保留当前工作树与提交，按错误处理。

任务记录及 `.artifacts/` 随本仓库保存，本机 Session/Grant/owner 和宿主 `.runtime/` 不作为可迁移权限。当前迁移及后续审查见 [SopMigration](features/SopMigration/README.md)。
