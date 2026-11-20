# Brainstorm 技术选型共识草稿：`ModuleAcceptancePlatform`

> **用途**：供当前设计会话与后续接管实现的高性价比模型（Takeover Model）共享技术选型、已排除方案与核心源码约束，实现“零认知损失”跨模型热切换。

## 1. 已确认范围与顶层定位
- **Feature 名称**：`ModuleAcceptancePlatform`（独立立项，避免背负 `GmAndTestPlatform` 批次 A~D 的历史条款包袱）。
- **TaskId**：`module-acceptance-v1`（档位：**T3**，由当前高阶模型完成 `01_server_rules.md`、`04_change_impact.json`、`06_design_contract.md`、`07_design_review.md`、`05_test_plan.md`、`05_test_coverage.json` 及 `.ai-workspace/skills/module-acceptance-tester/SKILL.md`，再交由高性价比模型接管完成 Java/JS 代码实现与测试验证）。
- **核心目标**：
  1. **双轨模块验收引擎（`game` 模块内建）**：
     - 轨道一（`CONTRACT`）：功能链路契约与状态机边界验收（正向主链路、余额/条件不足拦截、限购/冷却拦截、虚拟时钟跨天恢复、重复请求幂等拦截）；
     - 轨道二（`MATRIX_SCAN`）：多态业务策略分支（纵轴）× 正式配置表全集条目（横轴）二维遍历扫描，自动造数破障，统计多态分支命中率与配表条目通过率，支持单条失败用例/配置项一键重试。
  2. **项目自建独立 Skill 真源**：
     - 存放在 **`.ai-workspace/skills/module-acceptance-tester/SKILL.md`**（随 `.ai-workspace.git` 独立版本控制；**严禁直接修改投影目录 `.agents/` 与 `.ai-sop/`**）。
     - 不绑定日常开发主流程，在模块开发完成后按需手动触发生成模块的 `ModuleAcceptanceSuite`。
     - **Spec + Code 双源交叉比对与冲突三级裁决机制**：编写用例前优先检索 `.ai-workspace/specs/features/` 下关联的 `01_server_rules.md` / `06_design_contract.md` / `05_test_plan.md`，结合“文档的设计意图（Why & Should-Be）”与“源码/配表的物理实现（As-Is）”；遇到文档与代码不一致时，严格区分 **A) 代码漏实现/违背业务规则（按文档写断言暴露 Bug）** vs **B) 技术重构导致的文档过期漂移（按最新协议/类名调通入口并输出 `[DOC_DRIFT_WARNING]`）** vs **C) 无文档存量模块（基于源码+配表+通用业务规范推导）**。
  3. **首批两大标杆模块验收套件**：
     - `ItemModuleAcceptanceSuite`（`0x0b` 道具使用 `ItemUse` 多态分支与 `ItemSell` 分解出售全表扫描）；
     - `ShopModuleAcceptanceSuite`（`0x15` 商店模块普通商品、黑市刷新、月卡、章节礼包、基金通行证、限时礼包契约验收与 `ShopItemManager` 全表购买扫描）。

## 2. 源码级核心排雷结论与已排除的反模式（实现模型必读）
1. **排除“运行期反射猜配表字段名造数”反模式**：
   - 本项目配表消耗与条件结构多样（如 `ShopItemConfig.UnlockCondition` / `BuyCondition` 关联 `ConditionConfig` 多态条件表，`PurchaseParameter` 为 `{costType, itemId, count}`，且部分商店商品需先存在于 `ShopModule` 列表中）。
   - 采用 **“底座确定性原语（`ConditionSatisfier` + `CostProvisioner` + `SandboxResetter`）+ 编译期强类型 `ModuleAcceptanceSuite` 配方（由独立 Skill 读源码生成）”**。
2. **修正 `ShopHandler` 异步 `player.pay(...)` 与 RMB 直购卡死问题**：
   - `Player.pay(PayType, int, int[], int...)` 中：当 `costType == 1`（普通资源）或 `costType == 3`（广告）时，`promise.complete(true)` 同步完成，`PaymentCompletion.reward` 在当前玩家虚拟线程内同步发奖并回包；
   - 当 `costType == 2`（RMB 现金直购）时，若无代金券会调用 `player.getAccount().platform`（无 `Account` 会抛 NPE）并进入 `PaymentOrderPublisher.create` 挂起等待外部 SDK 支付回调；
   - **解决方案**：① 沙盒角色创建时必须初始化默认 `Account`（`sdkPayChannel = "0010"`, `platform = 1`）；② `CostProvisioner` 遇到 `costType == 2` 时自动为沙盒角色注入足额 **`Asset.Vouchers`（代金券，ID=`100023`）**，触发 `Player.java` 同步代金券抵扣与发奖，1ms 内完成全链路验证且不依赖外部 Login 服。
3. **修正 `PlayerSaveCoordinator` 沙盒免落盘设计（防 5 分钟 `WRITE_PROTECTED` 死锁与内存泄漏）**：
   - 若仅拦截 DB 写入而不推进 `PlayerSaveCoordinator` 中 `Lane` 的 `confirmedVersion`，则 `lane.version > lane.confirmedVersion`（`lane.risky() == true`）恒成立，5 分钟后触发 `WRITE_PROTECTED` 冻结，且 `PlayerManager.deletePlayer()` 调用 `PlayerSaveCoordinator.release()` 时会因 `lane.risky() == true` 拒绝释放，导致内存永久泄漏！
   - **解决方案**：定义沙盒专属玩家号段 `SANDBOX_PLAYER_ID_MIN = 900_000_000_000L`（`SandboxExecutionGuard.isSandboxPlayer(playerId)`）；在 `PlayerSaveCoordinator` 中对沙盒玩家号段执行**虚拟确认（`confirmedVersion = version`，清空 `dirtyAt` 与 `changes`，不投递真实 `PlayerSnapshotWriter`）**，并在独立表 `DAO`、全服广播 `PushService`、排行榜 `RankService` 入口对沙盒玩家号段做静默旁路。
4. **复用 `game` 模块进程内能力，不反向依赖 `simulationclient`**：
   - 在 `game` 模块 `cn.game.games.net.game.gm.acceptance` 包下构建 `InProcessAcceptanceKit`，底层直接委托 `ProtocolSimulationService`、`GmDispatcher`、`PlayerSnapshotService`、`PlayerInspectService` 和 `RequestTraceService`。
