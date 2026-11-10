# 验收记录

默认 T2，三项优化均落在引擎提交b68b4668505be9c9f5eddd6b3767160a9f78cc1d，已推送main；冻结树47be5b0030d36a9629c948e5eef2f68a635920be的240文件在最终全量前后及独立审核时摘要一致。宿主说明同步到context/project-tooling.md，完成条件保持不变。

1. 等价边界输入：对同一真实目标生成相对、绝对、file URI和本机Windows表达，覆盖带空格、百分号、括号、中文及特殊字符，检查缺失→创建→删除与越界行为；旧反例全部保留，夹具不共用生产解析器作为预期结果。
2. 引用检查覆盖：每份已扫描Markdown显示识别候选、核对尝试、跳过数量/原因及原始行列。零支持链接明确NO_SUPPORTED_LOCAL_LINKS；代码、外部协议、锚点和已识别不支持语法分别解释。只读提示非阻断，文件存在不等于正文引用全部正确。
3. Hook开销：已有可信入口身份时省去冗余猜测解析；两段Windows原生代码保持原算法、冷进程合并编译，兼容已加载其中任一类型。原测试链、断言、真实子进程、共享900秒套件限制和单次25秒预算全部保留，无持久编译或权限缓存。详见[性能证据](performance.md)。

最终自动发现全量 **49/49通过，540826ms**，并发4、每套900秒。完整[结果](evidence/engine-full/results.json)、[汇总](evidence/engine-full/summary.json)及98份stdout/stderr归档；与自动发现集合完全一致。上一轮563590ms，本轮新增一套，差值不能全部归因于优化，更不承诺稳定百分比收益。

独立源码审核发现含方括号安装路径会被Add-Type -Path解释为通配符，已真实复现并改为LiteralPath，特殊目录冷/部分/重复加载及物理解析、原子替换通过。发现NATIVE-SOURCE-LITERAL-PATH-001按修复提交和正式回归关闭。详细调用链、非终止错误exit0与严格RED exit1区分见[源码审核](source-review.md)，修复前中断的全量未作为最终证据。

官方[安装核对](evidence/installation.json)为VERIFIED、changedProjections=[]。新增C#与辅助文件通过[确切提交干净检出](evidence/clean-checkout/result.json)的native-types、review-finalization、doc-script-contract三套；这是独立交付完整性验证，不称为第二轮全量。

正式安装后Task Run：工作区语法29项、引擎语法104项、宿主契约106项通过。五套定向回归（review-finalization、review-quality、native-types、hook-dispatcher、doc-script-contract）最终runId为7e196fb01462404d961bbcce0f72e2d4，exitCode=0、inputsStable=true；当前摘要9c45b4e916c02da7d619def1a52ce085e7f27b85a70269dd9bcd9a6d2fbc3181。原始子报告归档于evidence/installed-targeted，命令及全部历史以task.json为准。

首次定向入口直接执行测试，继承父任务会话标识导致夹具身份冲突；7c0daa12dbcd49e58ffa10362d988f0e失败记录保留。已修正任务验收入口复用标准运行器隔离，不改变权限校验或断言，整体Task300秒限制保持。review-quality中的刻意失败子夹具由断言验证，不能与实际干净检出成功混为一谈。

两位独立审核者已核对最终源码、49套集合、冻结摘要与原预算。最终宿主/材料复审另见[终审](final-review.md)。文档先定稿再一次打包；包为Complete前派生快照，外层task.json保留最终状态。当前输入、提交字节与远端为不同观察事实；提交后执行只读核对，不提前写已通过。

仅Windows实跑，Linux/macOS未实跑。未连接Apollo或业务数据库、未执行SVN提交。最终受控测试正常结束；反例源码、失败剖析和中断输出有意保留以便复核，未将其标为通过。所有历史失败和旧发现仍按各自状态保留，不因本任务完成自动关闭。
