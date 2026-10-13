# CaravanGuard 槽位解耦与全生命周期车模型实施计划 (08_implementation_plan.md)

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 完成个人押镖领域模型重构（槽位 `CaravanSlot` 纯容器化，`CaravanCarModel` 统一全生命周期 `PREP → RUNNING → FINISHED → SETTLED`）、新增【准备镖车】（`CARAVAN_PREPARE_CAR`）协议链路、改造品质刷新为 Mongo CAS 写入、以及领奖后槽位复位为 `STATUS_EMPTY`（空闲无车）。

**Architecture:** 基于已批准的 `01_server_rules.md` 与 `06_design_contract.md`：
- **模型层**：`CaravanSlot` 仅保留 `slotId`、`status`（`0=LOCKED, 1=EMPTY, 2=OCCUPIED`）、`carId`；移出 `previewQuality`、`previewRewardSlots`、`guaranteeCount`；`CaravanCarModel` 承载完整生命周期（0=PREP, 1=RUNNING, 2=FINISHED, 3=CLAIMING, 4=SETTLED），收拢品质与奖励；
- **业务层**：
  - 新增 `CaravanCommandService.prepareCar`：空槽创建 `STATUS_PREP` 车实体并落库 Mongo，槽位绑定 `carId` 并跃迁为 `OCCUPIED`；
  - 改造 `CaravanCommandService.refreshQuality`：对处于 `STATUS_PREP` 的车辆，通过 `CaravanCarDao.compareAndSet` 进行 Mongo CAS 更新并驱逐 Redis 缓存；
  - 改造 `CaravanCommandService.startEscort`：严格校验 `STATUS_OCCUPIED` 与车辆 `STATUS_PREP`，发车后车辆流转为 `STATUS_RUNNING` 入池；
  - 改造 `CaravanClaimService.claimReward`：领奖后车辆进入终态 `STATUS_SETTLED`（30 天 TTL），槽位解绑并复位为 `STATUS_EMPTY = 1`（`carId = null`），不自动产生新车；
- **协议层**：`PlayerOptionParam` 新增 `CARAVAN_PREPARE_CAR`；`CaravanGuardAction` 适配全协议对外 JSON 组包（`slots` 展开为 `slot_id`, `status: 0=LOCKED, 1=EMPTY, 2=OCCUPIED`, `car_id`, `car_info`）。

**Tech Stack:** Java 8, Spring, JUnit 4, FastJSON, MongoDB, Redis

**Spec:**
- 需求契约: [01_server_rules.md](file:///d:/svn/server_new/.ai-workspace/specs/features/CaravanGuard/01_server_rules.md) (状态: APPROVED)
- 设计契约: [06_design_contract.md](file:///d:/svn/server_new/.ai-workspace/specs/features/CaravanGuard/06_design_contract.md) (状态: APPROVED)
- 审查报告: [07_design_review.md](file:///d:/svn/server_new/.ai-workspace/specs/features/CaravanGuard/07_design_review.md) (状态: PASS_WITH_WARNINGS)

## Global Constraints
- **代码文档作者**: 统一标注 `@author shuyongqiang`
- **两道门禁要求**: `requirement` 与 `design` 门禁保持 `APPROVED` 状态
- **存储键规范**: 严格遵循 DC-1.1/DC-1.2 存储简写总则（`CaravanSlot` 用 `sid`, `ss`, `cid`；`CaravanCarModel` 增加 `gc` 简写）
- **PVP 兼容约束**: 保持老玩法 PVP 逻辑 100% 零修改零回归

---

### Task 1: 领域模型重构（CaravanSlot 纯容器化与 CaravanCarModel 统一） (DC-1.1, DC-1.2, BR-2)

**Files:**
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\model\CaravanSlot.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\model\CaravanCarModel.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\model\CaravanPlayerModel.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\service\CaravanGuardHelper.java`
- Test: `d:\svn\server_new\src\test\game\caravanguard\TestCaravanPlayerSlotHealing.java`

**Interfaces:**
- `CaravanSlot`: 常量 `STATUS_LOCKED = 0`, `STATUS_EMPTY = 1`, `STATUS_OCCUPIED = 2`；字段 `slotId` (`sid`), `status` (`ss`), `carId` (`cid`)。移除 `previewQuality`、`previewRewardSlots`、`guaranteeCount`。
- `CaravanCarModel`: 新增字段 `guaranteeCount` (`gc`)，初始化 `status = STATUS_PREP (0)`。
- `CaravanPlayerModel.initSlots()`: 槽位 1、2 初始化为 `STATUS_EMPTY = 1`，`carId = null`。

- [ ] **Step 1: 编写模型重构与初始槽位容器单测 (Red Test)**
- [ ] **Step 2: 重构 CaravanSlot、CaravanCarModel 与 CaravanPlayerModel**
- [ ] **Step 3: 运行单测验证其通过 (Green Test)**

---

### Task 2: 新增准备镖车协议与业务链路（CARAVAN_PREPARE_CAR） (BR-2.1, DC-7.0)

**Files:**
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\param\PlayerOptionParam.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\service\CaravanCommandService.java`
- Create: `d:\svn\server_new\src\test\game\caravanguard\TestCaravanPrepareCar.java`

**Interfaces:**
- `PlayerOptionParam.CARAVAN_PREPARE_CAR = "CARAVAN_PREPARE_CAR"`
- `CaravanCommandService.prepareCar(Player player, int slotId)`:
  - 校验功能开启、槽位存在且已解锁、`slot.status == STATUS_EMPTY`；
  - 创建 `CaravanCarModel`（`status = STATUS_PREP`, roll 随机初始品质（实际使用 2~6 档：2=G, 3=N, 4=R, 5=SR, 6=SSR）, 抽取 8~12 个奖励格子, `guaranteeCount = 1`）；
  - 调用 `CaravanCarDao.insertCar` 插入 Mongo 并建立 Redis 缓存；
  - `slot.setStatus(STATUS_OCCUPIED)`, `slot.setCarId(carId)`, 保存玩家数据；若失败回滚删除车辆；
  - 返回生成车辆数据。

- [ ] **Step 1: 编写准备镖车单测用例 (Red Test)**
- [ ] **Step 2: 在 PlayerOptionParam 登记命令字**
- [ ] **Step 3: 在 CaravanCommandService 实现 prepareCar 方法**
- [ ] **Step 4: 运行单测验证其通过 (Green Test)**

---

### Task 3: 品质刷新业务链路重构（基于 CaravanCarModel Mongo CAS） (BR-3, DC-7.1~7.3)

**Files:**
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\dao\CaravanCarDao.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\service\CaravanCommandService.java`
- Test: `d:\svn\server_new\src\test\game\caravanguard\TestCaravanRefreshAndClaimReset.java`

**Interfaces:**
- `CaravanCommandService.refreshQuality(Player player, int slotId)`:
  - 校验功能开启、`slot.status == STATUS_OCCUPIED`、读取绑定车且 `car.status == STATUS_PREP`（高品质不设封顶仍可继续刷新洗格子）；
  - 扣除道具 `ItemHelper.cost`；
  - 刷新计数自增，roll 品质（自由波动，第 6 次及以上保底 5 档 SR）；无论品质是否改变均重新生成一套 8~12 个 `rewardSlots`；
  - 使用 `CaravanCarDao.compareAndSet` 进行 Mongo CAS 更新并驱逐 Redis 缓存；
  - 返回更新后车辆品质与格子。

- [ ] **Step 1: 编写品质刷新 Mongo CAS 单测用例 (Red Test)**
- [ ] **Step 2: 改造 CaravanCommandService.refreshQuality**
- [ ] **Step 3: 运行单测验证其通过 (Green Test)**

---

### Task 4: 发车与领奖清槽业务链路重构 (BR-4, BR-8, DC-8.3, DC-8.4)

**Files:**
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\service\CaravanCommandService.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\service\CaravanClaimService.java`
- Test: `d:\svn\server_new\src\test\game\caravanguard\TestCaravanStartEscortRules.java`
- Test: `d:\svn\server_new\src\test\game\caravanguard\TestCaravanClaimService.java`

**Interfaces:**
- `CaravanCommandService.startEscort(Player player, int slotId)`:
  - 校验今日发车 < 4、在途车辆 < 2、`slot.status == STATUS_OCCUPIED`、绑定车 `car.status == STATUS_PREP`；
  - 冻结防守快照、计算品质运送耗时、生成 `originalRewards`/`remainRewards`；
  - CAS 更新车辆为 `STATUS_RUNNING`，扣发车次数，车 ID 投入分桶 ZSet。
- `CaravanClaimService.claimReward(Player player, int slotId)`:
  - 校验 `slot.status == STATUS_OCCUPIED`，绑定车处于 `STATUS_FINISHED`（或到期）；
  - 发放 `remainRewards` 到背包；
  - CAS 更新车辆为 `STATUS_SETTLED`（写入 30 天 TTL）；
  - **清空槽位绑定并复位**：`slot.setCarId(null)`, `slot.setStatus(STATUS_EMPTY)`，保存玩家数据，不自动产出新车。

- [ ] **Step 1: 编写发车与领奖槽位复位单测用例 (Red Test)**
- [ ] **Step 2: 重构 startEscort 与 claimReward**
- [ ] **Step 3: 运行单测验证其通过 (Green Test)**

---

### Task 5: 协议分发入口与对外组包适配 (DC-11 协议核对表)

**Files:**
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\action\CaravanGuardAction.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\service\CaravanGuardHelper.java`
- Test: `d:\svn\server_new\src\test\game\caravanguard\TestCaravanGuardProtocols.java`

**Interfaces:**
- `CaravanGuardAction.process()`:
  - 分发 `CARAVAN_PREPARE_CAR` 到 `prepareCar`；
  - 适配 `CARAVAN_GET_INFO` 中的 `slots` 数组序列化（`slot_id`, `status: 0/1/2`, `car_id`, `car_info`）；
  - 适配 `CARAVAN_PREPARE_CAR`、`CARAVAN_REFRESH_QUALITY`、`CARAVAN_START_ESCORT`、`CARAVAN_CLAIM_REWARD` 回包格式。

- [ ] **Step 1: 编写协议入口驱动测试用例 (Red Test)**
- [ ] **Step 2: 在 CaravanGuardAction 与 Helper 中实现协议分发与组包**
- [ ] **Step 3: 运行协议单测验证其通过 (Green Test)**

---

### Task 6: 去兜底、开服强校验门禁与协议参数强校验 (DC-4.1, DC-4.5, DC-8.3)

**Files:**
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\service\CaravanGuardHelper.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\service\CaravanQualityRewardGenerator.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\caravanguard\action\CaravanGuardAction.java`
- Modify: `d:\svn\server_new\src\com\joyfort\minigame\game\manager\XLSDataManager.java`
- Test: `d:\svn\server_new\src\test\game\caravanguard\TestCaravanConfigLoading.java`
- Test: `d:\svn\server_new\src\test\game\caravanguard\TestCaravanQualityRewardGenerator.java`
- Test: `d:\svn\server_new\src\test\game\caravanguard\TestCaravanGuardProtocols.java`

**Interfaces & Requirements:**
- `CaravanGuardHelper.defaultPersonRefreshCost`: 彻底移除道具 411 兜底，严格读取 `GameBaseParam.CARAVAN_GUARD_PERSON_REFRESH_COST`，缺失返回空列表由调用方拦截报错；
- `CaravanQualityRewardGenerator`: 彻底废除 `buildFallbackSlots`（伪造货物），配置缺失直接 Fast-Fail 返回空列表，由调用方拦截报错 `30009`；
- `XLSDataManager.checkCaravanConfig`: 增加开服对 `GameBaseParam` 504, 505, 511, 512, 516, 520, 521, 522 的强门禁校验，缺失拦截开服；
- `CaravanGuardAction.startEscort`: 彻底移除 `teamId <= 0` 兜底为 1 的回退逻辑，客户端未传或非法直接 Fast-Fail 返回 `AirParam.ERROR_CODE_2006_参数错误`。

- [x] **Step 1: 编写去兜底与开服强门禁测试用例 (TestCaravanConfigLoading & TestCaravanGuardProtocols)**
- [x] **Step 2: 改造 CaravanGuardHelper 与 CaravanQualityRewardGenerator 移除所有伪造兜底**
- [x] **Step 3: 改造 CaravanGuardAction.startEscort 实行 team_id 严格校验**
- [x] **Step 4: 改造 XLSDataManager.checkCaravanConfig 落地开服强校验门禁**
- [x] **Step 5: 运行定向单元测试验证其通过 (Green Test)**

---

### Task 7: 全量编译构建与完整测试套件回归验证

**Files:**
- Compile & Test Verification

- [x] **Step 1: 运行全量代码编译**
  Command: `.\gradlew compileJava`
  Expected: BUILD SUCCESSFUL
- [x] **Step 2: 运行押镖模块全量单元测试**
  Command: `.\gradlew test --tests *Caravan*`
  Expected: ALL TESTS PASS
