# 本轮验收记录

引擎提交 `48bb6905ddec562045e0a4b7b5f23f61cf7f1194` 已安装，安装结果VERIFIED。默认T2、完成条件、全部原测试及执行超时保持；最终任务状态见 [task.json](task.json)。

## 改进与范围

准备提示、测试摘要和关注项统一解释记录字段，同时保留各自范围，不从记录通过推导整体PASS。实际export覆盖compile/test的通过、失败、超时、中断、运行中、输入不稳定、非零退出码，同批恢复和多批失败；合法数值零走TASK Schema→读取→export，不合规类型仍拒绝。历史和任务原文件不变。

Hook测试两组使用独立临时工作区及独立注册表，组内保持原串行生命周期。两组合计189次Hook、28次任务操作、7次其他命令，和基线一致。共享既有4名额，每组实际peakCalls=1；默认单名额执行原all链。单调用25秒、套件900秒不变，额外2秒只用于失败后的清理。真实异常回归覆盖正常/非零、超时与stdin错误后延迟退出、终止请求失败、停止新派发及独立恢复，分别在1/2名额通过。

入口支持已有工具目录，按调用者位置解析，子进程继承选定PATH、调用者环境不变。记录pwsh/git/node/rg/svn/svnadmin路径与版本，缺依赖不静默跳过。未下载工具、未改机器PATH。环境回归包含显式相对目录、缺失、真实子进程继承、失败传播和全局预留额度。

## 实际验证

- 最终引擎自动发现全量 **51/51**，4名额、每套900秒，退出0、无运行器诊断。[结果](evidence/engine-full/results.json)、[汇总](evidence/engine-full/summary.json)、[环境](evidence/engine-full/environment.json)、[控制台](evidence/full-console.log)。
- 安装后实际执行review-quality、hook-command的1/2名额、test-execution-environment三个定向回归，通过；未把安装后定向检查写成再次全量。
- 安装源码语法109个PS与6个JS通过；宿主语法36项、契约110项及安装一致性通过。[安装结果](evidence/install.json)。
- 两位最终独立审核PASS，过程中的失败结论和修正保留于 [review.md](review.md)。21个文件与 [冻结清单](evidence/source-freeze.json) 一致；[安装源码比对](evidence/installed-source-match.json) 证明安装文件与引擎提交Git原始字节一致。工作树正常行尾归一化不冒充内容修改。

| 最新任务验证 | 结果 | runId |
|---|---|---|
| compile/engine-syntax | PASSED / 0 / 输入稳定 | `a8bebcf8f0784fd9b1ed70d302526d80` |
| compile/workspace-syntax | PASSED / 0 / 输入稳定 | `84d4a65c65484b618343d47b484d40a3` |
| test/review-export | PASSED / 0 / 输入稳定 | `895ffacfb8564b11b9c4aca2cfc4963e` |
| test/hook-cleanup | PASSED / 0 / 输入稳定 | `32ec9f1e9b0d4065ab867ab2cc426c7b` |
| test/execution-environment | PASSED / 0 / 输入稳定 | `e1dcd1699ef24f78a2a62cf9eff03f46` |
| test/workspace-contract | PASSED / 0 / 输入稳定 | `82be18bdc0084a69b7b65f2b55fcf83b` |

最新六批输入摘要相同。完整引擎在独立开发仓执行，不在宿主默认输入扫描内；额外依据为冻结源码、实际全量日志、引擎提交及安装字节映射。宿主摘要相同不证明任意外部仓都经过测试。

## 性能：保留反效果，不扩大收益

| 单次本机观察 | 既有基线 | 初版预留两名额 | 最终隔离分组 |
|---|---:|---:|---:|
| Hook阶段 | 449.333秒 | 375.175秒 | 295.664秒 |
| native-harness-adapters整套 | 506.057秒 | 426.441秒 | 345.746秒 |
| 自动发现全量 | 568.309秒，50套 | 646.835秒，51套 | 607.466秒，51套 |

[原始对比](evidence/performance.json)。慢套件阶段有改善，但最终全量仍比既有记录多39.157秒，**本轮没有证明全量加速**。新增环境套件、故障回归和版本观察，运行负载也不同；这不是严格相同工作量的A/B，不把差异全部归因于分组。初版固定预留但多数串行造成空闲名额，因此改为独立分组；保留初版正常51/51记录，不把它作为最终修复验收。

## 发现、收尾和限制

`HOOK-WORKER-EXIT-001` 覆盖提前释放名额及回归自身串行额度遗漏；`VERIFICATION-NUMERIC-ZERO-001` 覆盖合法数值零误报。通过正式发现写入器关闭，关联本引擎提交、实际安装后回归及两位审核；实际状态以feature findings记录为准。

原函数真实延迟终止反例见 [复现](evidence/old-run-probe.json)。修复中的旧冻结运行明确INTERRUPTED，20个已捕获所属进程均退出，[中断收尾](evidence/interrupted-run.json)；旧全量、旧冻结和不完整结果保留，不将中断冒充通过。最终51套正常退出且无运行器诊断，两个Hook组无退出未知记录；故障注入的已知子进程均独立补救。清理结论限于本轮控制器/夹具已登记进程，失败现场保留，不是全系统进程或目录清理审计。

本轮仅Windows实跑；Linux/macOS未实跑。没有连接游戏服、Apollo或业务数据库，不构成业务验收。收尾文档在Complete前定稿，包保留完成前快照；提交字节与远端核对随后独立执行，不回写历史报告。[版本快照](evidence/installed-versions.json) 明确为安装后、交付提交前。
