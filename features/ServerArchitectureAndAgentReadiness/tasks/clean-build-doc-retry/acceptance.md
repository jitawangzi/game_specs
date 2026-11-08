# 按更新手册重试干净构建

默认 T2。按《02_开发流程与研发规范手册》第 3.9、4.3 节，核验已经提交的生成器解耦修复；本任务未修改业务源码、原始配置或共享生成物。

server 固定为 `3a46d3398d0507fc7ebfb5e8bf1cd78ae6a160af`，protocol 固定为 `dd038dd7b90207879ef39405924516d371669790`。新目录只克隆提交，未复制原工程的 target 或被忽略的生成 Java。协议生成器从源码编译，随后执行 protoc 和路由生成，成功产出协议代码。没有使用文档中的临时空桩兜底。

配置部分快照原始 Excel、ExcelMeta、DataChecker 和部署工具 Gen.jar/lib/bin，258 份文件的 SHA256 见 `evidence/config-inputs.json`。用 fast=false 全量生成 TS/XML/Java，数据引用检查通过，再用既有 copy.bat 复制本轮生成物，copytotarget=0。之后 `mvn -B clean package -DskipTests` 的 util、protocol、core、game、login、simulationclient 六模块全部 SUCCESS。

额外检查六模块 JAR 有实际编译类，protocol 包含 PbProtocol，Game/Login 包含 GlobalConst.xml；258 份输入在生成后未变化。产物摘要见 `evidence/artifacts.json`。原始运行输出、执行脚本和每次结果见 `evidence/` 与 `task.json`。

保留两次失败：首次隔离副本未建立 configs/Proto，协议生成在写客户端文件时失败，补齐布局后在新的干净检出重新通过；产物检查首次假定 game/login 使用默认 Maven JAR 名，按其 POM finalName 修正后通过。这些失败不被删除，也不解释为原业务代码缺陷。

结论仅证明这两个源码提交和这些配置/工具输入按完整生成流程可以干净构建。配置目录没有可识别的 Git 版本，本轮以文件摘要绑定；使用了本机 Java/protoc 和 Maven 缓存，不能声称完整环境可复现。JUnit 按手册跳过，没有运行真实服务或访问游戏数据库。生成器的客户端测试开关仍为 false，本次通过不代表生成了 Handler 桩或执行了业务测试。

旧任务的失败记录继续保留为历史事实；本次结果用于复核 `BUILD-GENERATION-001`。这不是证明“空目录直接 Maven 就能构建”，完整配置输入、工具和生成步骤仍是前提。

两位独立审核确认上述边界内的构建问题可关闭。复核还检查了实际部署 Gen.jar 的退出语义：引用检查失败会使完整 App 失败退出，因此原正常退出足以支持检查通过。为补充清晰日志，另以 UTF-8 独立执行 DataChecker：首次 JVM 参数未整体引用导致启动失败，修正后输出检查通过但线程池未关闭，180 秒超时；临时源文件包装在 finally 中调用 App 使用的 shutdown 后检查通过并正常退出。三次补充结果全部归档，未修改部署工具；直接入口的驻留问题另记为 `CONFIG-CHECKER-EXIT-001 OPEN`，不混入已关闭的原构建问题。
