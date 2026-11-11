# 进程事实、交付衔接与失败保留验收

## 范围与不变量

默认T2，按用户顺序完成三项优化；不增加门禁，不减少原测试/断言，不放宽超时。版本探测10秒、全量单套900秒、失败注入子进程120秒、锁就绪100次100毫秒的既有预算保留。只涉及SOP脚本、测试、文档及安装，无业务数据库或区服操作。

## 变化

1. Get-AiSopProcessFacts只读采集退出码、原始诊断、是否完成/Dispose、清理确认及pending状态，不等待、不清理、不暴露Task对象。版本探测和全量运行器在Dispose后取同一份事实，分别保留本来业务判定；七个独立预期用例通过实际版本消费者检查，原真实异常组合回归保留。
2. 打包输出deliveryCheck.arguments供现有export-review直接使用，明确manifest-directory路径基准；工作区外包返回不可用及原因。真实临时Git提交后调用现有字节核对，校验COMMITTED。回归还验证GIT_*重定向/配置污染、外仓有暂存变更、链接祖先下写入，外仓全树字节和调用者环境不变。
3. 失败现场测试复制必需runtime、schemas、全部fixtures及目标安全套件，去掉不使用的其他测试源副本；仍执行原七个故障注入场景。新增准备/场景计时定位成本，不并发化共享场景，不删除原断言。cleanup/drain/pending使用受控结果注入，其余场景包含真实控制器和子进程；不冒充真实权限切换或业务环境验收。

## 发现和修复依据

PACK-FIXTURE-GIT-ENV-001来自初轮独立审核，子Git清除全部GIT_*且固定全局/系统配置和空hooks/template，实际仓库根匹配后才写。
OWNER-LOCK-READY-001来自第二轮真实失败：生产保留空锁文件，Test-Path不能判断已持锁。改为实际独占打开的冲突判断，新增残留/持锁/释放反例；保留原竞争流程和预算。
ATOMIC-PATH-IDENTITY-001来自同轮安全套件真实失败：读取task.json旧句柄遇到原子替换，被解析为$Extend/$Deleted而误报TASK_PATH_ESCAPE。atomic-path-probe.json记录确定性实测；归档旧提交原始C#和reproduce-retired-handle.ps1再次实测，original-reproduction.json保留结果；PhysicalPathV2只在卷号/文件索引证实变化后重试，最多三次。回归使用真实AtomicFile.Publish、连续替换拒绝、旧类型同进程升级和真实junction越界拒绝。

原始失败、初轮52/52、第二轮中止及清理记录均保留。中止轮的两项真实失败发生在中止之前；20个所属进程清理后无存活，原路径故障子进程按精确启动身份核对已退出。缺SVN PATH的正式state-race a8017d5b7d23462f8df08dd7b6fbe14c记录保留，补已存在工具环境后5fb2d340f1f5468194e490af5d641f3c整套通过。不能把这些历史失败改写成最终成功。

## 性能范围

同一最终源码、交替顺序五组准备复制：完整188文件/2657045字节，选择性130文件/1351740字节；所有复制字节核对一致。完整耗时中位260ms（225–271），选择性238ms（204–588）。准备材料减少约49%，准备耗时收益很小且波动，不能解释为整套显著提速。实际七个故障场景是主要成本，计时见全量stdout。上一任务248327ms和本轮初轮244996ms仅不同时间单次观察，不能作为因果收益。

## 审核与交付

两位独立源码审核已PASS，范围和修复轮次见evidence/review-rounds.md。最终全量、提交、干净检出及安装验证结果见下。材料在Complete前打包，包内任务状态仅代表打包时刻；最终任务状态以task.json为准，提交/推送以实际Git核对为准。

本轮Windows实跑，Linux/macOS未实跑。输入摘要匹配、代码审核、测试通过、清理确认、提交字节一致与远端可取分别核对，不互相替代。

## 最终全量与安装结果

引擎提交7931832068436f9b768dca158c24b4dcb7dd759e，已推送origin/main。最终自动发现53、执行53、通过53、失败0，原生退出0、全部套件无运行器诊断、准备清理未知0，耗时569634ms。完整报告保存在evidence/final-full；15个改动及254个源码文件摘要核对保持一致。原始工作树CRLF与提交规范化LF分别记录，不混为相同原始字节。

干净检出明确提交后，112个PS文件解析及当前原生辅助类型编译通过。正式安装Verify=VERIFIED；15/15本轮文件与提交原始字节完全一致。全部254文件中253个原始字节一致，未改动commit.cmd仅有声明的Windows检出CRLF转换，详见installed-all-source-check.json。

安装后七批次输入摘要一致、退出0、输入稳定：

- compile/engine-syntax：69ba0a8edfb04adbba5f1c92cbad3f68，PASSED。
- test/process-contract：dead5d8cba0947c7b16cab3ebf0fca12，PASSED。
- test/delivery-bridge：20447ccee6684c25ab546bd5c7720f3a，PASSED。
- test/physical-replacement：3b4c7aa402844e169ae30ac492000301，PASSED。
- test/state-race：4ccd5605bf184b08b67067949614495e，PASSED。
- compile/workspace-syntax：a45d51fa9eac41bb9b87da054decd585，PASSED。
- test/workspace-contract：110451d8a6634e898ef0064930fd3928，PASSED。

宿主语法36项、契约110项及安装一致性通过。完整state-race同批历史中的缺SVN失败保留，当前正式安装版通过。性能仅准备复制材料减少，整套569634ms不能与历史版本直接作因果比较。
