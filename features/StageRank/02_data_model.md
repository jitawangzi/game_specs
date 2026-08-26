# 02_data_model.md (StageRank - 数据模型)

## 1. 关卡排行数据 (`AirStageRankData.java`)
数据挂载于 `AirData` 下，使用简写字段名以节省 Redis/MongoDB 存储空间。

| 字段 | 含义 | 说明 |
| :--- | :--- | :--- |
| **`aid`** | ActivityId | 活动 ID (5)。 |
| **`jdd`** | JoinDayDiff | 加入时的注册天数。 |
| **`jdk`** | JoinDateKey | 加入时的日期 (`yyyyMMdd`)。用于分组隔离。 |
| **`pt`** | PayerType | 首日付费标记。 |
| **`gid`** | GroupId | 对应的 `CycleActivityZone` ID。 |
| **`msid`** | MaxStageId | 最高通关关卡。 |
| **`mw`** | MaxWave | 最高波数。 |
| **`rt`** | ReachTime | 达成最高进度的时间戳 (毫秒)。 |

## 2. 通用阶梯任务扩展 (`ActivityMissionDocument.java`)
任务阶段逻辑已下沉至任务模块，支持按 `MissionType` 独立追踪。

*   **存储字段**: `Map<Integer, Integer> typePeriods` (记录类型与当前阶段的映射)。
*   **字段语义**:
    - **Key**: `XLSDailyMissionDef.type` (如 15 代表关卡排行任务)。
    - **Value**: 该类型当前激活的 `period` (阶段)。
    - **默认值**: 若 Map 中无记录，默认为 `0`。
*   **配置关联**: 
    - `period == 0`: 常驻任务，始终可见。
    - `period > 0`: 阶梯任务，需满足 `CurrentPeriod >= ConfigPeriod` 才解锁。

## 3. Redis 存储结构 (排行榜)
*   **Key**: `RANK:STAGE_RANK:{jdk}:{gid}:{round}`
*   **Score**: `(msid * 100000) + mw + timeTieScore`。
*   **形象缓存**: 每次通关强制同步 `AirPlayerRank` (含战斗力 `power`)。
