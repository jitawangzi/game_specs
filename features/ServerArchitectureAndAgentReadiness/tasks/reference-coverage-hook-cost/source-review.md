# 源码审核与修正

默认 T2 的独立只读审核，不新增完成条件。两位审核者分别检查引用覆盖与交付说明、Hook 与原生加载。当前冻结树为47be5b0030d36a9629c948e5eef2f68a635920be，240个文件；正式编译e7b664b624a042c186b02f2830e53535的104项语法检查通过，exitCode=0、inputsStable=true。

同目标变体由独立夹具生成，在真实消费者中检查缺失、创建、再次删除和越界行为，旧反例保留。引用扫描保留原始行列，区分已核对、代码、外部协议、锚点及已识别的不支持语法，不声称完整Markdown覆盖。完整历史仍输出，提示保持非阻断，不将文件存在或摘要匹配当作测试语义正确。

Hook已有可信入口身份时省去冗余猜测，但仍完整解析事件并校验身份。两段C#与原版归一化逐字一致；冷进程合并编译，部分类型已加载时只补缺失类型。未引入持久编译缓存或权限缓存。曾试验的套件拆分会改变原共享900秒边界，已撤回；最终runner与native-harness-adapters套件均无改动。

独立审核发现新原生加载用Add-Type -Path可能把安装目录方括号解释为通配符。实际含方括号、空格目录产生加载错误；初次直接执行脚本为非终止错误，进程仍exit0，保留在[native-path-red.json](evidence/native-path-red.json)和日志中，不能只凭退出码判定成功。严格错误模式的[反例](evidence/native-path-red-terminating.json)exit1。修复改为-LiteralPath，新回归从真实`[native] source`目录在全新进程中分别冷加载、预加载任一类型、重复加载，并验证原子替换与物理路径，见[通过记录](evidence/native-types-literal-regression.log)。此P2已修复并独立复审PASS。

修复前全量精准停止本任务拥有的进程树，原始部分结果另存engine-interrupted-before-native-path-fix，不计为最终验收。修复后的全量及安装结论以validation.md和原始报告为准。仅Windows实际执行，Linux/macOS未实跑。
安装后定向入口首次直接执行测试，正式runId 7c0daa12dbcd49e58ffa10362d988f0e失败。原因由源码链确认：workflow-task临时注入AI_SOP_INVOCATION_SESSION_ID，workflow-session优先读取该值，覆盖hook-dispatcher夹具的AI_SESSION_ID，因此正确拒绝了不一致的会话。标准run-all-tests已经只对子进程清除此临时调用身份，且有既有隔离回归。修复本任务run-targeted入口，复用标准运行器；不改生产授权校验、不移除断言，Task整体300秒预算保持。原失败日志单独归档，后续通过记录不能抹去此次失败。
