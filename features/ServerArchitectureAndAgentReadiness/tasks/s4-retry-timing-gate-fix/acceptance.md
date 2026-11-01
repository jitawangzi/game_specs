# 独立重试计时修复（T2）

本任务依据用户明确授权，独立诊断审计 A `666a592f-389f-45f3-8b4d-35081cb9f033` 的新鲜 All 门禁失败。Feature 为 `ServerArchitectureAndAgentReadiness`，taskId 为 `s4-retry-timing-gate-fix`。不恢复或修改已完成的 `s4-mail-filter-pilot`，不提交、不推送、不关闭缺陷；最终独立外部审查由 controller 安排。

## 契约与验收点

- `ErrorPolicy.retryHeadWithDelay` 的正延迟表示一次失败处理后的最低相对等待，调度拥塞允许迟到。三次失败尝试对应两段等待，第三次直接丢弃；SQL 异常按原测试策略只调用一次并直接丢弃。
- 重试等待期间保留邮箱消费权，后续入队任务不能绕过延迟队首。最终丢弃后继续队列并归还消费权，不遗留额外重试。
- `SchedulerService.scheduleTask` 保留调用者的延迟及单位，交给既有底层相对调度执行器；不经过墙钟绝对时间，也不将亚毫秒精度截断。取消、关闭拒绝及既有 Throwable 日志策略保持有效。
- 保留 `TaskExecutorServiceTest#testRetry_whenException` 的方法身份和真实生产链路覆盖，按单调时间逐段检查至少三秒。有限超时用于暴露不完成；不得将耗时向下取整后与恰好六秒比较，也不以任意 100ms 上限代表 SQL 不重试。

## 诊断与修正边界

原失败目录为 `.ai-workspace/.runtime/mail-filter-pilot/333e6ad2d5b04e29906945d7ca472ac3`。原 gate 为 FAILED：Mail 20/20，Core 67 中 1 个失败（上述原方法），JUnit time=5.66，输出为三次尝试、整秒耗时 5；六模块编译通过。在 Core 门禁失败后立即退出，因此未进入后续创建 DB 凭证/夹具的分支，configRemoved=true；fixtureColdEmpty=false 不是遗留夹具证明。本任务不清理原失败或任何未知夹具。

旧一次性调度将 `System.currentTimeMillis() + unit.toMillis(delay)` 转成 Date，再由 Spring 5.3.32 `ThreadPoolTaskScheduler.schedule(Runnable, Date)` 减去其 `Clock.millis()`，最后交给相对执行器。跨转换期间的墙钟调整可缩短或放大等待，亚毫秒延迟也会被截断。隔离时钟测试实际复现：3 秒请求在 Spring 墙钟偏移 +1h 时变为 -3597 秒，-1h 时变为 3603 秒；500001ns 变为 0。生产修正只改变一次性相对调度入口，复用现有线程池和 Spring 异常装饰器；其他周期/cron API 未更改。

原失败没有逐段单调时间，也没有墙钟校准记录，无法仅凭旧 XML 证明当时是否真实提前触发或发生墙钟跳变。两类问题分开处理：已复现的生产转换缺陷须修复；恰好整秒的旧断言不属于最低延迟契约，需要加强为逐段单调时间断言，保留失败传播和丢弃覆盖。当前 DateUtil 毫秒时间委托系统墙钟；注入的 TaskExecutorService clock 仅用于监控，不决定生产延迟。

## 回归范围

`evidence/targeted-expected.json` 逐方法列出原 MailboxLifecycleTest 20、TaskAdmissionTest 10、TaskExecutorServiceTest 10，加本任务新增 7，共 47 个实际方法；RED 轮此前覆盖其中原 40 + 最初 4 个新增测试，3 个确定性断言失败，原方法通过。缺少清单的首轮工具预检失败也保留在本任务记录中。

新增 7 个方法见 `evidence/new-methods-expected.json`：墙钟前移、后移、亚毫秒精度；真实线程池三次复用的最低等待；取消及关闭拒绝；Throwable 后继续调度；虚拟时间下每段截止点及队列顺序。所有调度资源由测试独占，不关闭全局单例。现存 `SchedulerServiceTest#testShutdownAndReuse` 会关闭全局单例，但不在此次 All 的逐方法清单或定向范围内；原 Core 的服务 close 只取消其自有清理/监控，不关闭 SchedulerService。未将该不相关旧测试纳入或重写。

GREEN 定向回归通过后，使用已冻结的邮件证据脚本 `s4-mail-filter-pilot/evidence/run-review-tests.ps1 -Mode All` 做最终回归，保留基线 330 + 邮件 20 的独立计数；新 7 个方法由本任务清单单独证明，不能把定向重复执行数加到全量独立方法数上。编译、测试、同步与完成均记录在本任务 SOP。

## 冻结与交付

邮件绑定清单中的源码、协议、规格和历史任务记录逐文件 SHA-256 必须不变；原始 Git index 条目（含 .ai-sop 和原 specs staged additions）保持原样。新文件只按精确路径登记。任务专属报告位于 `.ai-workspace/.runtime/controller-reports/s4-retry-timing-gate-fix.json`，包含实际结果、哈希、证据、SOP 完成状态和限制。

参考实现契约：[Spring 5.3.32 调度实现](https://raw.githubusercontent.com/spring-projects/spring-framework/v5.3.32/spring-context/src/main/java/org/springframework/scheduling/concurrent/ThreadPoolTaskScheduler.java)、[JDK 21 相对调度契约](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ScheduledExecutorService.html)。本任务无协议或业务需求变更，不改动已批准的全功能规格或被冻结的邮件主文档。
