# 06_design_contract.md (StageRank - 最终设计契约)

本契约汇总了 `StageRank` 功能的所有技术决策，作为 `implementation-engine` 的唯一执行输入。

## 1. 核心技术决策 (Key Decisions)
*   **架构模式**: **深度复用** 现有基础设施。
    *   **排行榜**: 继承 `RankBaseHelp`。
    *   **任务**: 复用 `MissionManager` 及 `daily_mission_config.xlsx`。
    *   **战令/基金**: 复用 `FundManager` 及 `fund_config.xlsx`。
*   **配置简化**: 仅新增 `stage_ranking.xlsx` 用于定义活动元数据及关联 ID（`fund_id`, `mission_type`）。
*   **身份标签**: 
    - `Player.payerType == 0`: 首日未充值（默认）。
    - `Player.payerType == 1`: 首日付费（注册当天产生过充值）。
*   **排序算法**: `Score = (stageId * 10000) + wave + (1 - (reachTime - activityStartTime) / 2000000000.0)`。
*   **任务逻辑**: 采用阶梯式触发，**不追溯历史**，通过 `mission_type` 映射。

## 2. 文件清单 (File Manifest)

### A. 现有类修改 (Infrastructure Promotion)
1.  **`XLSDataManager.java`**: 
    - 增加 `XLSStageRankConfig` 加载逻辑 (`stage_ranking.xlsx`)。
2.  **`AirData.java`**: 
    - 新增 `AirStageRankData stageRankData = new AirStageRankData()` 成员。
3.  **`Player.java`**: 
    - `payerType` 逻辑确认（0: 默认, 1: 首日付费）。
4.  **`SysConfigMessage.java`**: 
    - 增加 `stageRank` 节点下发活动状态及关联配置 (`fundId`, `missionType`)。

### B. 新增类 (Activity Logic)
1.  **`com.joyfort.minigame.game.activity.stagerank.StageRankHelp`**: 核心业务逻辑。
2.  **`com.joyfort.minigame.game.activity.stagerank.StageRankAction`**: 协议分发。
3.  **`com.joyfort.minigame.persist.mybatis.game.model.ext.air.AirStageRankData`**: 持久化 POJO。

## 3. 核心逻辑流 (Logic Flow)

### 3.1 分组逻辑 (`checkAndAssignGroup`)
- 直接读取 `payerType`：
    - `0`: 对应 `free_limit`；
    - `1`: 对应 `paid_limit`。

### 3.2 进度同步 (`onProgressUpdate`)
- 触发 `MissionManager.onTaskTrigger(player, missionType, ...)`。
- 触发 `FundManager.addProgress(player, fundId, ...)`。

## 4. 验收标准
- [ ] 注册当天充值过的玩家 (`payerType=1`) 在 22:00 前进入的分组中，付费位占位正确。
- [ ] 注册当天未充值的玩家 (`payerType=0`) 在 22:00 前进入的分组中，免费位占位正确。
- [ ] 活动界面正确拉取关联的 `fund_id` 和 `mission_type` 奖励及进度。

---
**CONTRACT FINALIZED**: 已按用户反馈修正 `payerType` 为 0/1 状态。请 `implementation-engine` 严格执行此方案。
