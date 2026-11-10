# Git 隔离验收

修复提交：工作区 main `5db14a3057207ec2c5e5990ea60bb4ab4809b8cb`。宿主Java与引擎版本保持不变。

修复继承 GIT_DIR/GIT_WORK_TREE 等变量导致正式工具提交其他仓库的 P2。Git 与 Maven 进入独立子进程前边界统一，子进程真正删除所有继承 GIT_*，固定空用户/系统配置与模板；Git初始化提交前及每阶段Maven前核对仓库身份，空提交不得包含其他暂存文件。父调用者不清空环境。

- 语法36项、契约110项及安装校验通过。
- 原有分类16项、非法报告6项及健康原版/恢复版通过；新增3种真实Git回归：目录/工作树重定向，多种索引/对象/配置重定向组合，测试退出2失败。外部HEAD、索引原始字节、Git状态、工作树文件及调用者环境保持；两成功场景完整执行合成四阶段，失败场景正确拒绝。
- 带重定向变量执行真实Maven四阶段：0/1/1/0，每阶段5个方法，两变异各2处预期断言失败，无error/skipped；Git初始化及四个测试进程收尾健康。2531输入恢复且源/副本匹配。
- 真实Maven验收前后外部仓库HEAD、索引原始字节、暂存哨兵文件和未暂存文件摘要一致，调用者环境一致。

[最终批次](evidence/final-runs.json)、[Git回归原始结果](evidence/git-regression/results.json)、[真实四阶段](evidence/real-trial/trial-results.json)、[外部仓库核对](evidence/real-external-repository.json)、[源码恢复](evidence/real-trial/restoration.json)、[仓库身份](evidence/real-trial/git-isolation.json)、[独立审核](review.md)。用户原始复现保留在 evidence/user-probe-result.json；旧任务证据未改写。

首次本地回归失败12afeed保留：SetEnvironmentVariable(null)在本机仍留下空Git变量，改为Remove-Item Env真正删除后同批次f1326e通过。最新四批次输入摘要一致且inputsStable=true；不能以新通过擦掉历史失败。

Git回归的Java报告是合成夹具；真实Maven另记99ebcd75。业务Java和引擎均未改，本轮不重新宣称首充校准3/3或引擎全量已执行。仍仅覆盖Windows，未连接Apollo、业务存储或支付平台。目录和日志有意保留，源码恢复报告单独不证明Git隔离。默认T2、完成条件及原1800秒测试阶段上限不变；初始化Git新增60秒有界等待。
