# 03_protocol_design.md (StageRank - 通信协议设计)

本功能通过复用通用排行榜协议，并新增 StageRank 专用任务协议实现。


## 2. 核心排名协议 (STAGE_RANK_LIST)
**用途**: 拉取本分组排行榜。复用通用排行榜协议 `CYCLE_ACTIVITY_RANK_LIST`。

*   **Request 参数**:
    - `rankType`: `12` (StageRank 系统)
    - `type`: `1` (默认活动类型)
*   **Response 字段**:
    - `result`: `1`
    - `rank`: 排行榜列表字符串 (JSONArray)
    - `myRank`: 个人排行信息字符串 (JSONObject)
    - `rankType`: `12`
    - `type`: `1`

## 3. StageRank 首页信息协议 (STAGE_RANK_GET_INFO)
**用途**: 获取 StageRank 首页聚合红点信息。

*   **Request 参数**:
    - `opType`: `STAGE_RANK_GET_INFO`
    - 基础字段
*   **Response 字段**:
    - `result`: `1`
    - `redPoint`: 二进制红点位图
        - `1 << 0`: 任务可领奖
        - `1 << 1`: 战令可领奖

## 4. 推关竞速任务列表协议 (GET_STAGE_RANK_QUEST)
**用途**: 获取当前 StageRank 可见任务列表。

*   **Request 参数**:
    - `opType`: `GET_STAGE_RANK_QUEST`
    - 基础字段
*   **Response 字段**:
    - `result`: `1`
    - `quests`: 当前可见任务列表
        - `id`: 任务 id
        - `type`: 任务类型，固定为 `15`
        - `progress`: 当前进度
        - `state`: 任务状态
            - `1`: 未完成
            - `2`: 已完成
            - `3`: 已领取

## 5. 推关竞速任务领奖协议 (GET_STAGE_RANK_QUEST_REWARD)
**用途**: 领取指定 StageRank 任务奖励，并回传最新红点状态。

*   **Request 参数**:
    - `opType`: `GET_STAGE_RANK_QUEST_REWARD`
    - `id`: 任务 id
    - 基础字段
*   **Response 字段**:
    - `result`: `1`
    - `quests`: 领奖后的当前可见任务列表
    - `collected_items`: 本次获得的普通道具
    - `collected_equip_comps` / `collected_gem_comps` / `collected_ms_equips`: 本次获得的特殊背包装备
    - `got_items` / `got_equips` / `got_gems` / `got_ms_equips`: 为兼容客户端背包即时刷新链路返回的奖励别名
    - `redPoint`: 二进制红点位图
        - `1 << 0`: 任务可领奖
        - `1 << 1`: 战令可领奖
*   **补充说明**:
    - 当当前阶段任务全部达到完成条件后，服务端会自动推进到下一阶段，并在 `quests` 中返回新的可见阶段任务；不要求先领取当前阶段奖励。

## 6. 关键设计规范
1.  **协议复用**: 前端直接使用现有的 `Fund` 界面组件，仅需在请求时传入 `stage_ranking.xlsx` 下发的  `fundId`。
2.  **数据安全**: 排行榜下发的 `playerID` 必须加密。
