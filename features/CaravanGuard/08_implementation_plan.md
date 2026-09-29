# CaravanGuard 6档品质、奖励轻量存储与全新掠夺损失重构实施计划 (08_implementation_plan.md)

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 按照最新确认的需求真源与设计契约，全量重构商队护送功能：支持完整 6 档品质（1~6：白/绿/蓝/紫/橙/红）、商车奖励格子轻量化存储（从 `RewardItem` 中剔除 `numRob`，改用 `storeSonId + subId + remainNum` 运行时查表解析）、启动强门禁校验（store_son 缺少 id 阻断）、以及全新掠夺扣减规则（固定物品 100% 扣除 + 随机物品最多 2 件分两次独立判定）。

**Architecture:**
- **配置与数据模型层**：
  - 还原 `RewardItem.java`，彻底移除侵入的 `numRob` 字段，保持通用实体纯洁性；
  - 重构 `CaravanRewardSlot.java`：仅保留 `slotIndex`、`storeSonId`、`subId`、`remainNum`、`isRandom` 五个轻量属性（标注 FastJSON `@JSONField` 与 Mongo `@Field` 规范简写 `idx, ssi, sub, rn, rnd`）；
  - 更新 4 个配置 VO 类（`XLSCaravanGuardQualityRate`, `XLSCaravanGuardQuality`, `XLSCaravanGuardStore`, `XLSCaravanGuardStoreSon`），完整支持 6 档品质与子条目 `id` 解析；
  - 改造 `XLSDataManager.checkCaravanConfig`：强校验 `caravan_guard_quality` 包含 1~6 档行、`caravan_guard_quality_rate` 为 6 元素权重、`caravan_guard_store_son` 中所有奖励条目必须显式配置正整数 `"id"`（决策点 3-B 强门禁，缺失抛异常阻断启动）、以及 `game_base_param` 520/521/522 参数合法性；
- **领域与业务层**：
  - `CaravanQualityRewardGenerator`：
    - `rollQuality(int refreshCount)`：读取 `caravan_guard_quality_rate`，按 6 元素权重数组完全随机抽取品质 1~6（可升可降），第 6 次及以上保底 5 档红车；
    - `generateRewardSlots(int quality)`：随机格子在前（1 ~ randomNum），固定格子在后（randomNum+1 ~ randomNum+3），生成 8~12 个轻量化 `CaravanRewardSlot`；
    - `flattenRewards(List<CaravanRewardSlot> slots)`：遍历格子，运行时动态根据 `storeSonId` 与 `subId` 检索配置获取原始属性 `type, uid`，实例化纯粹标准的 `RewardItem(type, uid, remainNum)`，合并同类项返回；
  - `CaravanCommandService`：
    - `prepareCar`：初始 `refreshCount = 1`，调用 `rollQuality(1)` 抽取 1~6 档初始品质，生成轻量格子并调用 `flattenRewards` 填充 `originalRewards` 与 `remainRewards`；
    - `refreshQuality`：移除最高档封顶拦截（品质 6 仍可消耗材料继续刷新），`refreshCount++`，按 `rollQuality(refreshCount)` 抽取品质（可升可降），无论品质是否改变均重新完整生成一套奖励格子并重算奖励列表，通过 Mongo CAS 更新；
  - `CaravanRobService`：
    - `createDeductPlan`：
      - 固定物品：100% 损失奖励，遍历车上所有固定格子（`isRandom == false`），直接扣除配置的 `numRob`（扣完即止，`actualDeduct = Math.min(remainNum, numRob)`）；
      - 随机物品：最多被抢 2 件，分两次独立判定：
        - 判定 1：读取 ID 520 `caravan_guard_rob_1_rate` 判定通过率。若通过，按 ID 522 `caravan_guard_rob_quality_weight` 抽取目标品质（1~6）；从当前车上属于该品质且 `remainNum > 0` 的随机格中随机抽取 1 格扣除 `numRob`；若抽出品质未匹配到有效随机格，本次未抢到（决策点 1-A 丢弃，不顺延不重抽）；
        - 判定 2：读取 ID 521 `caravan_guard_rob_2_rate` 判定通过率。若通过，同理按 ID 522 权重抽取目标品质；从符合品质且 `remainNum > 0` 的随机格中随机抽取 1 格扣除 `numRob`；允许命中判定 1 已扣过的同一格子只要扣后 `remainNum > 0`（决策点 2-A）；
      - 战利品结算：攻击方获得的实际战利品，严格等于所有固定格子实际扣量与所有随机格子实际扣量之和。

**Tech Stack:** Java 8, Spring, JUnit 4, FastJSON, MongoDB, Redis, Apache POI

**Spec:**
- 需求契约: [01_server_rules.md](file:///D:/svn/server_skin/.ai-workspace/specs/features/CaravanGuard/01_server_rules.md) (状态: APPROVED)
- 设计契约: [06_design_contract.md](file:///D:/svn/server_skin/.ai-workspace/specs/features/CaravanGuard/06_design_contract.md) (状态: APPROVED)
- 审查报告: [07_design_review.md](file:///D:/svn/server_skin/.ai-workspace/specs/features/CaravanGuard/07_design_review.md) (状态: PASS_WITH_WARNINGS)

## Global Constraints
- **代码文档作者**: 统一标注 `@author shuyongqiang`
- **两道门禁要求**: `requirement` 与 `design` 门禁保持 `APPROVED` 状态
- **Fail-Closed 防卫**: 配置缺失或异常时，记录 FATAL 日志并安全兜底，杜绝 NPE
- **通用模型纯洁性**: 严禁在 `RewardItem` 中添加 `numRob` 等特定业务扩展字段
- **PVP 引擎隔离**: 仅在 `pvpType == CARAVAN_PVP` 分支执行商队逻辑，非商队既有玩法 100% 保持原有行为

---

### Task 1: 基础模型净化与配置强门禁改造 (DC-1.1, DC-4.1, BR-4.1)

**Files:**
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\common\vo\xls\RewardItem.java`
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\game\caravanguard\model\CaravanRewardSlot.java`
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\common\vo\xls\XLSCaravanGuardQualityRate.java`
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\common\vo\xls\XLSCaravanGuardQuality.java`
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\common\vo\xls\XLSCaravanGuardStore.java`
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\common\vo\xls\XLSCaravanGuardStoreSon.java`
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\game\manager\XLSDataManager.java`
- Modify: `D:\svn\server_skin\src\test\game\caravanguard\TestCaravanQualityRewardGenerator.java`

**Interfaces:**
- `RewardItem`: 还原为仅包含 `type`, `uid`, `num`（移除 `numRob`）。
- `CaravanRewardSlot`:
  ```java
  @JSONField(name = "idx") @Field("idx") private int slotIndex;
  @JSONField(name = "ssi") @Field("ssi") private int storeSonId;
  @JSONField(name = "sub") @Field("sub") private int subId;
  @JSONField(name = "rn")  @Field("rn")  private int remainNum;
  @JSONField(name = "rnd") @Field("rnd") private boolean isRandom;
  ```
- `XLSCaravanGuardQualityRate`: 提供 `int[] getWeightArray()` 解析 6 元素权重数组。
- `XLSCaravanGuardStoreSon`: 每个条目解析包含 `id` (subId), `weight`, `type`, `uid`, `num`, `numRob`, `quality`。
- `XLSDataManager.checkCaravanConfig`: 强校验 1~6 档品质配置存在；校验 `store_son` 中所有奖励条目必须带有显式正整数 `"id"`（若缺失抛出 `IllegalStateException` 阻断启动）。

- [x] **Step 1: 编写/更新失败测试 (Red Test)**
  在 `TestCaravanQualityRewardGenerator.java` 中增加针对 6 档配置与 `store_son` 校验的测试：
  - 测试 `XLSDataManager` 加载 6 档品质配置；
  - 测试当 `store_son` 条目缺失 `id` 时 `checkCaravanConfig` 抛出异常。
  运行命令：`.\gradlew test --tests com.joyfort.minigame.TestCaravanQualityRewardGenerator`
  预期：红（编译失败或断言失败）。

- [x] **Step 2: 净化 RewardItem 并重构 CaravanRewardSlot**
  - 在 `RewardItem.java` 中彻底移除 `private int numRob` 及其 getter/setter；
  - 在 `CaravanRewardSlot.java` 中调整字段为 `slotIndex, storeSonId, subId, remainNum, isRandom`，添加 FastJSON 与 Mongo 注解。

- [x] **Step 3: 更新 4 个配置 VO 类**
  - `XLSCaravanGuardQualityRate.java`：解析 6 元素权重数组；
  - `XLSCaravanGuardQuality.java`：支持 1~6 档品质；
  - `XLSCaravanGuardStoreSon.java`：定义内部类 `RewardSonEntry` 承载 `id, weight, type, uid, num, numRob, quality`。

- [x] **Step 4: 改造 XLSDataManager.checkCaravanConfig 落地强门禁**
  - 强校验 `caravan_guard_quality` 包含 1~6 档配置行；
  - 强校验 `caravan_guard_store_son` 每一行的每个奖励条目均包含正整数 `id`，缺失直接抛出 `IllegalStateException` 阻断；
  - 校验 `game_base_param` 520, 521, 522 存在且合法。

- [x] **Step 5: 运行定向测试验证通过 (Green Test)**
  运行命令：`.\gradlew compileJava`

---

### Task 2: 领域生成器与准备/刷新业务重构 (DC-4.5, DC-7.0, DC-7.2, BR-3)

**Files:**
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\game\caravanguard\service\CaravanQualityRewardGenerator.java`
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\game\caravanguard\service\CaravanCommandService.java`
- Modify: `D:\svn\server_skin\src\test\game\caravanguard\TestCaravanQualityRewardGenerator.java`
- Modify: `D:\svn\server_skin\src\test\game\caravanguard\TestCaravanPrepareCar.java`

**Interfaces:**
- `CaravanQualityRewardGenerator`:
  - `public static int rollQuality(int refreshCount)`: 映射 1~6 档品质（按 6 元素权重），第 6 次及以上保底 5 档红车；
  - `public static List<CaravanRewardSlot> generateRewardSlots(int quality)`: 生成 `randomNum + 3` 个轻量化格子（随机在前，固定在后）；
  - `public static List<RewardItem> flattenRewards(List<CaravanRewardSlot> slots)`: 动态读表组装标准纯粹 `RewardItem(type, uid, remainNum)` 并合并同类项返回；
  - `public static XLSCaravanGuardStoreSon.RewardSonEntry getStoreSonEntry(int storeSonId, int subId)`: 辅助查表方法。
- `CaravanCommandService`:
  - `prepareCar`: 调用 `rollQuality(1)`，生成轻量格子，`flattenRewards` 填充 `originalRewards` 与 `remainRewards`；
  - `refreshQuality`: 取消最高档 6 的拦截（任意品质均可刷新），`refreshCount++`，`rollQuality` 抽取品质（可升可降），重洗轻量格子并重算奖励列表，Mongo CAS 原子更新。

- [x] **Step 1: 编写领域生成器与刷新命令测试 (Red Test)**
  在 `TestCaravanQualityRewardGenerator.java` 与 `TestCaravanPrepareCar.java` 中增加用例：
  - 测试 `rollQuality` 随机抽取 1~6 档品质，当 `refreshCount >= 6` 时 100% 抽取到品质 5（红车）；
  - 测试 `generateRewardSlots` 生成 8~12 个轻量格子，断言 `isRandom` 标志（前 randomNum 个为 true，后 3 个为 false），断言 `storeSonId` 与 `subId` 对应配置中的有效条目；
  - 测试 `flattenRewards` 生成的 `RewardItem` 列表仅包含有效道具类型与剩余数量，属性与配表完全对齐；
  - 测试 `prepareCar` 与 `refreshQuality`：最高档品质 6 仍能继续刷新，每次刷新格子均重新随机洗牌。
  运行命令：`.\gradlew test --tests com.joyfort.minigame.TestCaravanQualityRewardGenerator`
  预期：红。

- [x] **Step 2: 重构 CaravanQualityRewardGenerator**
  - 实现 6 档权重的 `rollQuality(int refreshCount)`；
  - 实现轻量化格子生成的 `generateRewardSlots(int quality)`（随机在前序号 1~randomNum，固定在后序号 randomNum+1~randomNum+3）；
  - 实现基于 `storeSonId + subId` 动态查表解析的 `flattenRewards(List<CaravanRewardSlot> slots)`，生成干净标准的三要素 `RewardItem`。

- [x] **Step 3: 重构 CaravanCommandService**
  - `prepareCar`：使用新生成器逻辑组装初始车辆；
  - `refreshQuality`：彻底移除品质上限判断，消耗道具后自增 `refreshCount`，抽取新品质直接赋值（可升可降），强制调用 `generateRewardSlots` 与 `flattenRewards` 刷新车上物资，CAS 落盘。

- [x] **Step 4: 运行定向测试验证通过 (Green Test)**
  运行命令：`.\gradlew test --tests com.joyfort.minigame.TestCaravanQualityRewardGenerator`
  运行命令：`.\gradlew test --tests com.joyfort.minigame.TestCaravanPrepareCar`
  预期：全部 PASSED。

---

### Task 3: 全新掠夺损失结算规则落地 (DC-4.1, DC-4.2, BR-7)

**Files:**
- Modify: `D:\svn\server_skin\src\com\joyfort\minigame\game\caravanguard\service\CaravanRobService.java`
- Modify: `D:\svn\server_skin\src\test\game\caravanguard\TestCaravanRobStateMachine.java`

**Interfaces:**
- `CaravanRobService.createDeductPlan`:
  - 入参: `CaravanCarModel car`
  - 固定物品扣除: 遍历 `car.rewardSlots` 中所有 `isRandom == false` 的固定格子，读取配置 `entry.getNumRob()`，扣除 `actual = Math.min(slot.getRemainNum(), entry.getNumRob())`，扣完即止；
  - 随机物品扣除（最多 2 件，分两次独立判定）:
    - 判定 1: 读取 `game_base_param` ID 520 `caravan_guard_rob_1_rate`，随机命中后按 ID 522 权重数组抽取 `targetQuality`（1~6）。从车上属于该品质且 `remainNum > 0` 的随机格中随机抽取 1 格扣除 `entry.getNumRob()`（扣完即止）。若未匹配到有效随机格，本次未抢到（决策点 1-A 丢弃，不顺延不重抽）；
    - 判定 2: 读取 `game_base_param` ID 521 `caravan_guard_rob_2_rate`，随机命中后同理按 ID 522 权重抽取目标品质；从符合品质且当前 `remainNum > 0` 的随机格中随机抽取 1 格扣除 `entry.getNumRob()`（允许命中判定 1 已扣过的同一有效随机格，决策点 2-A）；
  - 战利品: 汇总所有固定格子实际扣量与所有随机格子实际扣量，合并生成 `List<RewardItem>` 返回。

- [x] **Step 1: 编写全新掠夺扣减规则单测 (Red Test)**
  在 `TestCaravanRobStateMachine.java` 中增加用例：
  - 测试固定物品 100% 扣除，各固定格扣除其 `numRob` 直至 0；
  - 测试判定 1 抽出品质未匹配到当前车有效随机格时丢弃不重抽（决策点 1-A）；
  - 测试判定 2 允许复选判定 1 已扣过的有效随机格（只要当前 `remainNum > 0`，决策点 2-A）；
  - 测试战利品总量严格等于车上所有格子实际扣除的货物总量之和。
  运行命令：`.\gradlew test --tests com.joyfort.minigame.TestCaravanRobStateMachine`
  预期：红。

- [x] **Step 2: 重构 CaravanRobService.createDeductPlan**
  - 读取 `game_base_param` ID 520, 521, 522；
  - 遍历固定格子执行 100% `numRob` 扣减；
  - 执行两次独立的随机物品概率判定与品质轮盘抽取；
  - 根据抽取结果对目标随机格子进行 `numRob` 扣减并更新 `slot.remainNum`；
  - 动态调用 `flattenRewards` 重新计算车上 `remainRewards`；
  - 汇总实际扣除的物资明细作为战利品返回。

- [x] **Step 3: 运行定向测试验证通过 (Green Test)**
  运行命令：`.\gradlew test --tests com.joyfort.minigame.TestCaravanRobStateMachine`
  预期：全部 PASSED。

---

### Task 4: 全量编译与完整回归验证 (Verification Before Completion)

**Files:**
- Test All: 全量测试类

- [x] **Step 1: 全工程编译验证**
  运行命令：`.\gradlew compileJava`
  预期：BUILD SUCCESSFUL, exitCode=0。

- [x] **Step 2: 全量单测回归**
  运行命令：
  `.\gradlew test --tests com.joyfort.minigame.TestCaravanQualityRewardGenerator`
  `.\gradlew test --tests com.joyfort.minigame.TestCaravanRobStateMachine`
  `.\gradlew test --tests com.joyfort.minigame.TestCaravanPrepareCar`
  `.\gradlew test --tests test.game.caravanguard.TestCaravanRefreshAndClaimReset`
  预期：全部用例 PASSED, exitCode=0。
