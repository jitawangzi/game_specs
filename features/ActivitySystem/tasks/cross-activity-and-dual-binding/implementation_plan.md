# Implementation Plan: ActivitySystem cross-activity-and-dual-binding (T3)

## 任务背景与执行概要
- **Feature**: `ActivitySystem`
- **TaskId**: `cross-activity-and-dual-binding`
- **Tier**: `T3`（继承人工选择）
- **类型**: `LEGACY_EXTENSION`
- **已完成门禁**: 需求 `01_server_rules.md` (APPROVED) + 设计 `06_design_contract.md` (APPROVED) + 审查 `07_design_review.md` (PASS_WITH_WARNINGS) + 影响 `04_change_impact.json` + 测试计划 `05_test_plan.md` & `05_test_coverage.json` (VALID)
- **核心次序要求**: 严守 `LEGACY_EXTENSION` 铁律：**Task 1 先编写并跑绿代表性旧行为表征测试（锁旧行为基线），锁定后再修改生产代码**。每个 Task 遵循 SDD：`implementation-engine` 实现 + 编译证据（`exitCode=0`）→ `implementation-auditor` + `logic-auditor` 双审 → 通过后推进。

---

## Task 划分总览

| Task | 审查单元名称 | 核心文件与范围 | 交付与验证方式 |
|---|---|---|---|
| **Task 1** | 旧行为表征测试（锁定既有基线） | `CrossActivityAndDualBindingTest.java` (新测试) | 在当前干净基线跑绿 `testLegacyPlayerCharacterizationWithColdReload`，获编译证据与双审 |
| **Task 2** | `ActivityBase` 瘦身、方法下沉与虚拟时钟收口 | `ActivityBase.java`, `PlayerActivityBase.java`, 4个子类, `AbstractActivityManager`, `ActivityHandler`, `DateUtil` 收口 | 编译通过，跑绿 Task 1 表征测试，双审通过 |
| **Task 3** | 一表双类双注册表、`ServerOpenRank` 并轨与 EX-05 容错 | `ClassManager.java`, `ActivityFactory.java`, `PlayerActivityManager.java`, `GlobalActivityManager.java`, `ServerOpenRankPlayerActivity.java`, `ActivityHandler.java`, `ActivityModule.java` | 编译通过，跑绿 `testDualBindingDedup` 与 `testLegacyType12SafeSkip`，双审通过 |
| **Task 4** | `GameGlobalActivityManager` 无状态收口与 Bug 修复 | `GlobalActivityManager.java` (`delete` by uid), `GameGlobalActivityManager.java`, `GameActivityService.java` | 编译通过，跑绿 `testGameStatelessLifecycle` 与 `testGameDeleteByUidFix`，双审通过 |
| **Task 5** | CrossServer 跨服活动分布式底座与路由持久闭环 | `CacheType.java`, `delete_if_match.lua`, `LuaScriptUtil.java`, `CrossActivityBase.java`, `CrossGlobalActivityManager.java`, `ServerContext.java`, `CrossServer.java`, `CrossActivityService.java`, `DistributedIDManager.java`, `ServerHelper.java`, `GameActivityMapper.java/xml`, `CrossActivityDataLoader.java`, `PlayerActivityBase.java` | 编译通过，跑绿全部跨服单元测试与并发邮箱测试，双审通过 |
| **Task 6** | 完整自动化测试套件与端到端回归闭环 | `CrossActivityAndDualBindingTest.java` 全量用例回归，支付既有单测回归 | 10 条测试用例全绿，`ValidateTestCoverage` 校验通过，`Task Run` 留证 |

---

## 详细 Task 规划

### Task 1: 编写并跑绿代表性旧行为表征测试（锁定既有基线）
- **目标**: 落实 `LEGACY_EXTENSION` 要求，在当前未动生产代码的干净基线上，编写针对纯玩家活动（`FirstCharge`、`SevenDaysSignin`、`ActivityLeiChong`、`ActivityMeiRiBaoLi` 等）的旧行为金样表征测试。
- **涉及文件**:
  - `game/src/test/java/cn/game/games/net/game/module/activity/CrossActivityAndDualBindingTest.java`
- **执行步骤**:
  1. 搭建轻量进程内测试脚手架（Mock/TestHelper、虚拟时钟与内存仓储）；
  2. 实现 `testLegacyPlayerCharacterizationWithColdReload`：
     - 测试未先发列表查询、直接发送领奖/购买协议请求（`bypassesPriorQuery=true`）；
     - 验证 `DateUtil` 推进时间后跨天 `NewDay` 刷新；
     - 包含冷重载持久化断言（`coldReloadEntity: PlayerActivityModule`，包含字面量存储重载方法调用 `reloadFrom` / `coldReload`）。
  3. 执行编译并运行该测试，确认在当前代码基线上**全绿通过（GREEN）**；
  4. 获取【编译证据】（`command`, `exitCode=0`, 摘录）；
  5. 派发 `implementation-auditor` 与 `logic-auditor` 进行合规性与逻辑审查。

---

### Task 2: `ActivityBase` 分层瘦身、方法下沉与虚拟时钟收口 (DC-03, DC-04, DC-05, BR-01)
- **目标**: 清除 `ActivityBase` 对玩家及客户端表现层抽象的依赖，下沉到 `PlayerActivityBase`；统一全活动链路的 `DateUtil` 虚拟时钟。
- **涉及文件**:
  - `game/src/main/java/cn/game/games/net/game/module/activity/ActivityBase.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/PlayerActivityBase.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/impl/player/ActivityQingShen.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/impl/player/ActivityMeiRiBaoLi.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/impl/player/ActivityLeiChong.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/impl/player/ActivityJQB.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/impl/global/ServerOpenRankActivity.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/impl/global/DaShengLeiTaiActivity.java`
  - `game/src/main/java/cn/game/games/net/common/module/activity/AbstractActivityManager.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/ActivityHandler.java`
  - `game/src/main/java/cn/game/games/net/game/helper/ServerHelper.java`
  - `game/src/main/java/cn/game/games/net/game/manager/ActivityStateManager.java`
  - `game/src/main/java/cn/game/games/net/game/module/quest/require/AccumulatedRechargeTotalDay.java`
- **执行步骤**:
  1. `ActivityBase.java`：保留公共元数据与生命周期，新增 `uid` getter/setter 与 `calcServerOpenDayDestroyTime`；下沉 `hasRed`、`buildActivityShowInfo`、`syncActivityInfo`、`receive`、`canReceive` 到 `PlayerActivityBase`；移除 `Player`、`QuestModule` 依赖；
  2. 同步更新 4 个子类调用 `canReceive(ids, rewardIdList)`（去除已无用的 `player` 参数）；
  3. 清理服务端子类（`ServerOpenRankActivity`、`DaShengLeiTaiActivity`）中失效的空方法覆写；
  4. 保证 `ActivityModule#get(int id)` 泛型 `<T extends ActivityBase> T get(int id)` 兼容；
  5. `AbstractActivityManager` 与 `ActivityHandler` 增加 `instanceof PlayerActivityBase` 安全判定；
  6. 替换原生时钟为 `DateUtil.currentTimeMillis()` 与 `DateUtil.nowDate()`；
  7. 编译并通过 Task 1 表征测试，留存【编译证据】，双审通过。

---

### Task 3: 一表双类注册表、工厂分桶与开服排行 2B 并轨与 EX-05 容错 (DC-06, DC-07, DC-08, DC-09, BR-02)
- **目标**: 将单一注册表拆为双注册表；并轨 `ServerOpenRank(11)`；容错 `type=12` 与隔离老存档 `ID=42`。
- **涉及文件**:
  - `game/src/main/java/cn/game/games/core/clazz/ClassManager.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/ActivityFactory.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/PlayerActivityManager.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/GlobalActivityManager.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/impl/player/ServerOpenRankPlayerActivity.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/ActivityHandler.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/ActivityModule.java`
- **执行步骤**:
  1. `ClassManager.java`：双注册表自动分桶与查询 API，同桶防重；
  2. `ActivityFactory.java`：分桶构造方法；
  3. `PlayerActivityManager` 与 `GlobalActivityManager` 的 `canOpen` 分流；
  4. `ServerOpenRankPlayerActivity` 改绑 `@ActivityType(type = ActivityTypeEnum.ServerOpenRank)`；
  5. `ActivityHandler#list` 三源合并去重与空安全 `isServerOnly` 过滤；
  6. `ActivityModule#initFromDbAfter` 剔除隔离历史 `ID=42`；
  7. 在 `CrossActivityAndDualBindingTest.java` 增加 `testDualBindingDedup` 与 `testLegacyType12SafeSkip` 并跑绿；
  8. 编译，留存【编译证据】，双审通过。

---

### Task 4: `GameGlobalActivityManager` 无状态收口与 Bug 修复 (DC-10, DC-11, BR-03)
- **目标**: 彻底停止 `GameGlobalActivityManager` 对 `t_game_activity` 读写删；修复 `GlobalActivityManager#delete` 误删 Bug；接入虚拟服与跨天调度。
- **涉及文件**:
  - `game/src/main/java/cn/game/games/net/game/module/activity/GlobalActivityManager.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/GameGlobalActivityManager.java`
  - `game/src/main/java/cn/game/games/net/common/module/activity/GameActivityService.java`
- **执行步骤**:
  1. `GlobalActivityManager#delete` 修复为 `delete.setId(activity.getUid())`；
  2. `GameGlobalActivityManager` 覆写 `afterActivityOpen` 与 `delete`，零写 DB；
  3. `GameActivityService` 移除 `loadAll` 中的 DB 查询，改用 `ServerHelper.getServerOpenMap()` 内存恢复；
  4. 接入 `ServerEventTypeEnum.NewDay` 跨天推进与到期定时器闭环；
  5. 在 `CrossActivityAndDualBindingTest.java` 增加 `testGameStatelessLifecycle` 与 `testGameDeleteByUidFix` 并跑绿；
  6. 编译，留存【编译证据】，双审通过。

---

### Task 5: CrossServer 跨服活动分布式底座与路由持久闭环 (DC-12 ~ DC-18, BR-04, BR-05)
- **目标**: 落地跨服活动分布式有状态底座，包含 Leader 协调分派、Redis 目录 Lua CAS、严格 P2P 路由、邮箱串行与故障重载。
- **涉及文件**:
  - `core/src/main/java/cn/game/core/cache/CacheType.java`
  - `core/src/main/java/cn/game/core/cache/id/DistributedObjectType.java`
  - `core/src/main/java/cn/game/core/base/ServerContext.java`
  - `game/src/main/resources/lua/delete_if_match.lua`
  - `util/src/main/java/cn/game/util/LuaScriptUtil.java`
  - `game/src/main/java/cn/game/games/net/common/module/activity/ActivityScopeResolver.java`
  - `game/src/main/java/cn/game/games/net/common/module/activity/DefaultActivityScopeResolver.java`
  - `game/src/main/java/cn/game/games/net/cross/activity/CrossActivityBase.java`
  - `game/src/main/java/cn/game/games/net/cross/activity/CrossGlobalActivityManager.java`
  - `game/src/main/java/cn/game/games/net/cross/activity/CrossActivityDirectory.java` & SPI 接口
  - `game/src/main/java/cn/game/games/net/cross/CrossServer.java` & `CrossServerImpl.java`
  - `game/src/main/java/cn/game/games/net/cross/activity/service/CrossActivityServiceInterface.java`
  - `game/src/main/java/cn/game/games/net/cross/activity/service/CrossActivityServiceImpl.java`
  - `game/src/main/java/cn/game/games/net/game/helper/ServerHelper.java`
  - `game/src/main/java/cn/game/games/cache/id/DistributedIDManager.java`
  - `game/src/main/java/cn/game/games/net/game/init/GameIdManagerInitializer.java`
  - `game/src/main/java/cn/game/games/net/data/mapper/GameActivityMapper.java` & `GameActivityMapper.xml`
  - `game/src/main/java/cn/game/games/net/cross/data/CrossActivityDataLoader.java`
  - `game/src/main/java/cn/game/games/net/game/module/activity/PlayerActivityBase.java`
- **执行步骤**:
  1. 新增 `CacheType`、`DistributedObjectType.CROSS_ACTIVITY` 及初始化；
  2. 实现 `delete_if_match.lua` 与 `LuaScriptUtil` 延迟加载（`StringCodec.INSTANCE` 对齐）；
  3. 实现 `ActivityScopeResolver`、`CrossActivityBase`、`CrossGlobalActivityManager`（以 `activityUid` 为主键及定时器键）；
  4. 扩展 `ServerContext` 选主监听，修正 `CrossServer` 启停顺序；
  5. 实现 `CrossActivityService`（6步防重创建、3s/15s锁、邮箱串行、定时脏写、`saveAll(true)` 强写）；
  6. 实现 `CrossActivityServiceImpl`（Spring 单例 `@Bean @Primary`）与 `ServerHelper#getCrossActivityProxy(uid)`（严格 P2P，拒漂移）；
  7. 扩展 `GameActivityMapper`（含 `ResultMapWithBLOBs`）与 `CrossActivityDataLoader`；
  8. 实现 `PlayerActivityBase#crossActivityUid` 绑定与 3 类入口防卫及路由失效重查；
  9. 在 `CrossActivityAndDualBindingTest.java` 增加 `testCrossConcurrentDedupCreate`、`testCrossMailboxSerialization`、`testCrossDirectoryCasAndNoDrift`、`testCrossShutdownSaveAndReload`、`testCrossRoutingIsolation` 并跑绿；
  10. 编译，留存【编译证据】，双审通过。

---

### Task 6: 完整自动化测试套件与端到端回归闭环 (TW-01 ~ TW-06, AC-01 ~ AC-05)
- **目标**: 运行全部 10 个测试用例，校验 04 影响分析与 05 覆盖闭环，执行既有支付测试套件回归，验证全部成功。
- **涉及文件**:
  - `CrossActivityAndDualBindingTest.java`
  - `05_test_coverage.json`
- **执行步骤**:
  1. 跑绿全部 10 个测试用例；
  2. 运行 `ValidateTestCoverage` 校验 100% 覆盖闭环；
  3. 执行 `Task Run` 留存真实运行证据；
  4. 触发收尾代码审查 `superpowers:requesting-code-review`；
  5. 核对全部验证无误后执行 `Task Complete`。
