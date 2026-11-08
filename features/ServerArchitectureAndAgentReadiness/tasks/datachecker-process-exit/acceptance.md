# 独立 DataChecker 退出修复验收

默认 T2。依据用户要求，修复独立检查结束后 JVM 驻留，补齐正常及异常退出验证，同步文档、验收和两个独立只读审核；不改变档位或新增门禁。

## 修复与版本

根因是 ExcelMetaData 使用的 TaskManager 预启动非守护线程，独立 DataChecker.main 没有关闭线程池。main 现在在 finally 中 shutdown，原规则失败或读取异常继续向外抛出。没有 System.exit、吞异常或改变校验结果。notParse 保留原早退；库方法 check() 不接管调用方生命周期。完整 App 在检查之后无新解析任务，末尾重复关闭安全。

生成器源码提交 `b35345460e3617353aa40b4ba6bfddfa7e3ece26`，基线 `6af36d5d31e67acd1ed4717bfc46262e7c39153f`，仓库 `https://github.com/jitawangzi/dic_generate.git`。宿主基线 `3a46d3398d0507fc7ebfb5e8bf1cd78ae6a160af`，协议 `dd038dd7b90207879ef39405924516d371669790`。宿主输入摘要不覆盖兄弟生成器仓，不能只靠 task.json 的 inputDigest 证明生成器版本；本记录另外绑定干净检出的提交、安装包及测试输入摘要。

从最终提交干净检出，执行 `mvn -B clean package -DskipTests -Dproject.build.sourceEncoding=UTF-8`，使用 JDK 21.0.9 编译为 Java 11、Maven 3.8.1 和本机依赖缓存。成功记录为 `8268cdda07b740eeb738ac2c3e34b6e8`，原始日志与清单在 `evidence/clean-generator-final/`。没有执行会复制到旧目录的 install 或 Ant。

安装位置为 `D:/work-all/game/configs/Server/dic_generate/Gen.jar`，SHA256 `80ef1ade6974b7885ff0768e16702a5ee95ed44a00c5c7e3df49f5934ba58817`。38 个依赖 JAR 与原安装逐字节一致，未替换 Java 或依赖。旧主包 SHA256 `37de1cf184c793c778824e7032481b1308081d319dbddd3c563f62c98ea89012`，保留在 `D:/work-all/.tmp/datachecker-release-20261108/Gen.previous.jar`。安装前无导表进程，复制摘要复核后在同目录替换并核对安装摘要，详见 `evidence/deployment.json`。configs 当前不是 Git 仓库，本次是本地部署，不宣称二进制已推送到配置仓。

## 实际退出验证

最终提交中的 tests/process-exit.tests.ps1 直接调用安装目录 Java 11 和安装包，用 75 份业务 Excel 加 ExcelMeta、DataChecker 的副本启动真实子 JVM。独立正常及异常场景没有借助临时 shutdown 包装。每次调用同时校验自然退出、退出码及真实输出；超时强杀不能算通过。

| 场景 | 实际结果 | 耗时 |
|---|---|---|
| 正常独立引用检查 | 自然退出 0，数据检查通过 | 9.317 秒 |
| 将一条规则源表改为不存在的 EXIT_REGRESSION_MISSING_TABLE | 自然退出 1，缺失源表与“中断后续流程”异常 | 8.625 秒 |
| 删除副本 DataChecker.xlsx | 自然退出 1，FileNotFoundException | 4.689 秒 |
| 完整 App 全量生成并检查 | 自然退出 0，TS/XML/Java 完成且数据检查通过 | 23.523 秒 |

最终回归 runId `6d8f77a74bd34fb186937ff84fb08c5f`。`evidence/installed/results.json` 记录实际测试源码、安装包、Java、38 份依赖及配置输入摘要，原始 stdout/stderr 在同目录。首轮源码测试 `23795c4668d641098898dfb78550834e` 和中间干净构建保留历史，不替代最终安装结果。

配置和生成物只在测试副本中改写。生成器另使用 `C:/java_temp/exit_<guid>` 缓存，最终用例在启动前写 cases.json 登记归属，结果记录存在状态：前三项未产生目录，完整 App 的独占缓存保留。所有副本、缓存、原始日志及旧包备份均为主动保留，不报告为已清空磁盘。首轮脚本没有登记缓存分支，这是审核发现并修正的记录缺口；保留旧证据，不倒填未经确认的归属。所有已执行 JVM 均自然退出，无超时清理。

## 兼容性与结论范围

与前轮已成功六模块构建的输入相比，77 份源表摘要一致。新包全量生成 335 份 Java、180 份 XML、183 份 TS；XML/TS 及 334 份 Java 完全一致，ManagerHelper 的部分 import/load 调用顺序变化，属于已有并行填充映射后的遍历次序。详见 `evidence/output-comparison.json` 和 `evidence/manager-helper.diff`。本次没有顺带修改生成器排序逻辑或共享工程生成物。

退出测试不能证明所有 Excel 业务约束、客户端编译、运行时配置加载、热更新或数据库行为。notParse 与进程内复用仅做源码核对，没有新增动态测试。App 在进入 DataChecker 前的其他遗留异常路径不在此次退出保证范围。这里的 finally 关闭等待已有任务完成，不声称能终止永久阻塞的解析任务。

本轮生成物按 copy.bat 复制到前轮固定源码的隔离工程，copytotarget=0，随后重新 `mvn -B clean package -DskipTests`，六个业务模块全部 SUCCESS，runId `e1372b2ae54f44518aaaf4b10228ec96`。这是复用已固定源码副本后的生成物兼容构建，不冒充又新克隆了一次服务端；未执行 JUnit、业务服务或真实数据库验收。

宿主文档契约检查 106 项通过。两位独立只读审核者分别核对源码、构建与最终安装四场景，均 PASS；第二位指出的缓存副作用记录缺口已修正并复审通过。工具说明开头的初版版本描述另做纯文案澄清，未改变已安装包对应的生产源码或测试。详见 `reviews.md`。发现 `CONFIG-CHECKER-EXIT-001` 按修复提交、实际安装回归和独立审核关闭；其他历史发现保持原状态。
