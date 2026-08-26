# 04_logic_instructions.md (StageRank - 逻辑详细拆解)

## 1. 动态分组与性能优化
*   **Fast-Fail 登录逻辑**: 优先进行 `dayDiff` 范围判断，过滤非活动玩家，保护数据库。
*   **TypeGroup 3 分区**: 严格按 `JoinDateKey` 隔离。晚间保底期不再触发 ZSet 创建逻辑。

## 2. 阶梯任务流转逻辑 (Phased Mission Logic)

### 2.1 基于 Type 与 Period 的过滤
在 `S_MISSION_LIST` 协议下发时执行：
1.  **分桶**: 按任务所属 `type` (例如 15) 进行筛选。
2.  **过滤**:
    - 若 `XLSDailyMissionDef.period == 0`: 始终下发。
    - 若 `XLSDailyMissionDef.period > 0`: 仅当 `ActivityMissionHelper.getTypePeriod(player,type) == period` 时下发（即仅展示当前阶段任务）。

### 2.2 自动晋级触发
在任务状态更新或 `S_GET_MISSION_AWARD` 成功领奖后触发：
1.  **锁定范围**: 获取该任务对应的 `type` 和 `period`。
2.  **全清检查**:
    - 统计该 `type` 下所有 `period` 相等的配置任务。
    - 检查玩家是否已全部达到完成条件（状态至少为 `COMPLETED`）。
3.  **晋级与刷新**:
    - 若全清，则 `ActivityMissionHelper.updateTypePeriod(player,type, period + 1)`。
    - 自动触发下一阶段的任务初始化：`ActivityMissionHelper.initMissionsByPeriod(player, type, period + 1)`。

## 3. 关卡战令 (BattlePass) 初始化
1.  在玩家首次分配分区时，由 `StageRankHelp` 触发。
2.  **结束时间对齐**: 使用 `getActivityDisplayEndTime` 动态计算，确保战令与排行榜同步结束。

## 4. 排序算法与同步
*   **积分计算**: 使用 `ActivityTeamRankValueHelp` 方案。
    - **输入**: 关卡层级 (Layer = msid % 10000)、波次 (Wave)、同分排序秒数 (TimeSec)。
    - **TimeSec 计算**: `remainSeconds = Math.max(0, activityEndTime - reachTime)`。
*   **实时同步**: 每次 `onStageFinish` 提升成绩时，强制刷新 Redis 中的 `AirPlayerRank` 缓存，确保他人看到的战斗力实时准确。
