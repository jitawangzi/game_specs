# GradlePublishScript 验证记录

- T2 构建/发布脚本维护；未修改生产 Java、业务协议、存储或 IDEA 配置。
- Owner：codex-gradle-publish-20261009；Claim 和 Validate 成功。
- `publish_gradle.bat -DryRun`：exit 0，正确定位 BAT 所在 haiwai-test 目录。
- 在临时发布目录运行 `pwsh -NoProfile -File publish_gradle.ps1 -PublishDir <临时目录>`：exit 0。
- 实际执行 `gradlew.bat -p D:\svn\server_new compileJava`：BUILD SUCCESSFUL in 12s，1 task executed。现有 PlayerHelper 有 5 条 varargs 编译警告。
- 逐文件 SHA256 核对：3,047 个 class、133 个目录内配置/JAR，以及单独列出的配置文件和 Web 文件均匹配。
- 目标 db.properties 与 data/target-only.txt 哨兵内容未改变。
- 无效 JDK：exit 1；以源码目录作为发布目录：exit 1。
- 自审：复制清单与旧 publish.bat 一致，class 改用 Gradle 输出；compile 失败在复制前退出；robocopy >=8 视为失败；Copy-Item 异常会返回失败；无递归删除或服务启停。
- 本次为脚本维护，以真实编译、临时目录复制和哈希核对作为定向回归，未运行业务 JUnit/数据库链路。
- haiwai-test 只新增 BAT，未更新应用文件、启动服务或提交 SVN。临时目录位置保存在 verification-stage.txt；自动审批策略拒绝了包含清理临时目录的命令，保留临时文件供复核。
- PUBLISH_GRADLE.md 已更新；团队发布手册若另有副本，待同步新入口。

- Complete 未通过：风险扫描命中工作区既有 CaravanGuard 等业务改动的 TYPE_EXTENSION/STATE_PERSISTENCE_MUTATION/STRUCTURAL_CONFIG，owner 保持 ACTIVE，未绕过门禁。本次只新增发布脚本及文档。

## sqlmap 资源遗漏修复（2026-10-13）

- [IMPL_FAILURE] 修复前真实发布到临时空目录，脚本返回成功但 PlayerMapper.xml 缺失；复现断言 exit 1。
- 根因：compileJava 只生成 bytecode，MyBatis XML 在 processResources 的 build/resources/main/com 中；先前脚本未执行资源任务或合并资源。
- 发布脚本与本地启动入口改为 classes（compileJava + processResources），合并 resources/main/com；发布前校验全部 mapper resource 引用。
- classes 构建成功；另执行 processResources --rerun-tasks 强制生成资源，exit 0。
- 重新运行发布脚本，exit 0；全部 13 个配置引用的 mapper、13 个 src/com 非 Java 资源逐一 SHA256 匹配；ServerEntrance.class 存在；目标 db.properties 哨兵保持不变。
- 本地启动脚本 dry-run 通过，新增 xcopy 命令在临时目录验证成功；未启停本地 Tomcat，未实际更新 haiwai-test 应用目录。
- 使用说明 PUBLISH_GRADLE.md 已同步更新。
