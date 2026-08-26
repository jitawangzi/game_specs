# 深空觅宝（DeepSpaceTreasure）自动化测试计划

## 1. 功能点清单

1. 活动主界面信息获取
2. 心仪大奖选择与切换
3. 单次觅宝主流程
4. 保底中大奖
5. 请求十连时的部分执行
6. 活动结束后的手牌回收与个人数据清理
7. 深空觅宝累计大奖进度、自选与领奖
8. 抽奖协议逐抽返回字段（`drawCount` / `consume_items` / `drawResultList[].collected_*`）
9. 抽奖完成后的 `grandPrizeHitCount` 刷新
10. 多次觅宝命中大奖后立即停止后续抽奖
11. 深空觅宝商店积分门槛
12. 深空觅宝商店按 round 过滤商品
13. 深空觅宝商店自选商品锁定
14. 深空觅宝任务初始化、领奖与按服务器自然日跨天重置
15. 深空觅宝模块内 redPoint bit 聚合与入口红点联动
16. 深空觅宝 GM 批量抽奖统计工具

## 2. 状态流转说明

### 2.1 活动状态

1. `closed`：不可进入、不可觅宝
2. `open`：可查看、可选大奖、可觅宝

当前正式配置只使用 `open` 阶段，本轮不覆盖展示阶段专属行为。

当前 `DEEP_SPACE_TREASURE_DO_DRAW` 协议保留玩家状态字段与 `drawCount / consume_items / drawResultList`，其中每次抽奖结果直接下发通用奖励字段 `collected_items / collected_equip_comps / collected_gem_comps / collected_ms_equips`，不再额外下发顶层奖励汇总字段。

### 2.2 玩家玩法状态

1. 初始状态：未选大奖，大奖进度为 0，本期积分为 0，今日积分为 0
2. 选择大奖后：记录当前心仪大奖，但不改变大奖进度与积分
3. 非大奖觅宝后：大奖进度 +1，积分增加，累计次数增加
4. 大奖命中后：大奖进度清零，当前心仪大奖清空，对应大奖命中次数 +1，剩余次数按配置动态减少
5. 商店购买时：购买资格取决于本期累计积分，购买记录按活动轮次隔离，商品列表还要按 `group#[]` 与当前 `round` 过滤
6. 自选商品首次购买后：锁定当前 `selfSelect`，后续购买不能切换
7. 活动结束后：深空手牌、积分、大奖进度、大奖选择、累计次数全部清空

## 3. 覆盖矩阵

| 维度 | 场景 | 是否覆盖 | 自动化载体 | 不适用说明 |
| :--- | :--- | :---: | :--- | :--- |
| 初始化与开启 | 首次进入活动、活动开放态读取 | 是 | `ai_deepspacetreasure_auto_verify.jsp` | |
| 主流程 | 先选大奖，再单抽 | 是 | `ai_deepspacetreasure_auto_verify.jsp` | |
| 状态流转 | 未选择 -> 已选择 -> 已觅宝 -> 大奖命中 | 是 | `ai_deepspacetreasure_auto_verify.jsp` | |
| 阶段/分组推进 | 展示阶段、分组切换 | 否 | - | 当前正式配置仅有开放阶段，无额外分组逻辑 |
| 追补/补偿 | 新任务晚开启补完成 | 否 | - | 深空觅宝任务当前按“每日任务式初始化 + 事件驱动进度”实现，不额外补历史进度 |
| 显示与协议一致性 | 主界面字段、redPoint bit、选大奖回包、逐抽奖励明细回包、商店自选锁定回包 | 是 | `ai_deepspacetreasure_auto_verify.jsp` | |
| 副作用与联动 | 道具消耗、奖励发放、玩家状态保存、商店库存与自选锁定保存、任务重置 | 是 | `ai_deepspacetreasure_auto_verify.jsp` | |
| 边界与异常 | 未选大奖不可抽、部分执行、连抽中大奖中断、商店积分不足、累计大奖未自选不可领奖、活动结束不补发 | 是 | `ai_deepspacetreasure_auto_verify.jsp` | |
| 回归保护 | 活动结束回收与重置链路 | 是 | `ai_deepspacetreasure_auto_verify.jsp` | |

## 4. Case -> 自动化 JSP / 脚本映射

| Case | JSP / 脚本 | 说明 |
| :--- | :--- | :--- |
| Case 1 ~ Case 10 | `WebRoot\air\ai_deepspacetreasure_auto_verify.jsp` | 统一串行跑完整业务闭环 |
| Case 11 | `WebRoot\air\ai_deepspacetreasure_gm_auto_verify.jsp` | 验证深空觅宝 GM 统计页可自动处理心仪大奖选择与大奖耗尽重置 |
| 活动结束清理 / 重登录结算回归 | `WebRoot\air\ai_deepspacetreasure_settlement_verify.jsp` | 根因回归：前置断言 `getRecycleMailKeyEnum()` 非 null；CLOSED 与跨轮次开启两场景走真实 `checkPlayerRound→finishPlayerRound→checkRecycleItems`，断言深空手牌（item 603）清空、新增 1 封钻石补偿邮件（itemType=14，50 券×100=5000 钻）、个人数据 reset |
| 外部部署与执行 | `.\ai_lab_scheduler.ps1 -TestJsp "ai_deepspacetreasure_auto_verify.jsp"` | 自动编译、部署、启动 Tomcat、请求 JSP |

## 5. 详细测试用例

### Case 1：主界面初始化

- **覆盖维度**：初始化与开启、显示与协议一致性
- **测试目标**：验证玩家首次进入活动时能拿到正确的初始状态
- **进入条件 / 前置条件**
  1. 创建或复用测试玩家
  2. 将深空觅宝活动置为 `open`
  3. 初始化玩家深空觅宝数据
- **详细步骤**
  1. 创建测试活动对象并保存为当前轮次
  2. 初始化玩家 token、版本与基础数据
  3. 调用 `GET_DEEP_SPACE_TREASURE_INFO`
- **预期协议结果**
  1. `result=1`
  2. `activityId=7`
  3. `round=当前活动轮次`
  4. `startTime=活动开始秒时间戳`
  5. `endTime=活动结束秒时间戳`
  6. `selectedGrandPrizeIndex=0`
  7. `grandPrizeProgress=0`
  8. `totalDrawCount=0`
  9. `totalPoints=0`
  10. `todayPoints=0`
  11. `claimedMilestones` 数组存在
  12. `redPoint` 的 `1 << 3` 与当前是否存在可领取的深空免费礼包保持一致
  13. `redPoint` 的 `1 << 5` 与 `1 << 0 / 1 << 1 / 1 << 2` 的聚合结果一致
  14. 顶层 `list` 存在，且内容与 `ACT_ACHIEVEMENT_GET_INFO.list` 一致
- **预期服务端结果**
  1. 玩家深空觅宝数据已存在
  2. 当期大奖命中次数初始为空，剩余次数由配置动态计算
  3. 本地玩法红点聚合结果包含 `1 << 0`（抽奖道具）
- **预期副作用**
  1. 无额外奖励发放
  2. 深空觅宝入口总红点存在
  3. 无异常状态残留
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 协议：`GET_DEEP_SPACE_TREASURE_INFO`
  3. 时间手段：直接构造活动开放态

### Case 2：选择心仪大奖并单次觅宝

- **覆盖维度**：主流程、状态流转、显示与协议一致性
- **测试目标**：验证必须先选大奖，且单抽后协议与服务端状态都正确
- **进入条件 / 前置条件**
  1. 玩家拥有足够的深空手牌
  2. 当前轮至少存在一个可选大奖
- **详细步骤**
  1. 调用 `DEEP_SPACE_TREASURE_SET_GRAND_PRIZE` 选择第 1 个大奖
  2. 调用 `DEEP_SPACE_TREASURE_DO_DRAW`，`drawType=1`
  3. 读取玩家深空觅宝数据
- **预期协议结果**
  1. 选大奖返回 `STATE=success`
  2. 回包中的 `selectedGrandPrizeIndex=1`
  3. 单抽回包 `STATE=success`
  4. `drawCount=1`
  5. `totalDrawCount=1`
  6. `todayPoints=10`
  7. `totalPoints=10`
  8. `consume_items` 等于本次实际单抽消耗
  9. `drawResultList` 长度为 1
  10. `drawResultList[0].collected_items` 字段存在
  11. `drawResultList[0].smallRewardConfig` 与 `grandPrize` 标记一致
  12. 返回中的 `grandPrizeHitCount` 字段存在
  13. 返回中的顶层 `list` 与最新 `ACT_ACHIEVEMENT_GET_INFO.list` 一致
- **预期服务端结果**
  1. 玩家当前心仪大奖为 1
  2. 玩家累计次数为 1
  3. 玩家本期积分与今日积分都为 10
- **预期副作用**
  1. 消耗 1 次手牌
  2. 发放本次奖励
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 协议：`DEEP_SPACE_TREASURE_SET_GRAND_PRIZE`、`DEEP_SPACE_TREASURE_DO_DRAW`

### Case 3：保底中大奖

- **覆盖维度**：主流程、状态流转、边界与异常
- **测试目标**：验证大奖保底规则和中大奖后的状态重置
- **进入条件 / 前置条件**
  1. 玩家已选择心仪大奖
  2. 玩家大奖进度被设置为 `guaranteeTimes`
- **详细步骤**
  1. 直接设置玩家大奖进度到保底阈值，验证下一抽触发保底大奖
  2. 调用 `DEEP_SPACE_TREASURE_DO_DRAW`，`drawType=1`
  3. 读取玩家深空觅宝数据
- **预期协议结果**
  1. `STATE=success`
  2. `drawCount=1`
  3. `grandPrizeProgress=0`
- **预期服务端结果**
  1. 玩家大奖进度被清零
  2. 玩家当前心仪大奖被清空
  3. 选中大奖的命中次数增加 1，剩余次数按配置动态减少
- **预期副作用**
  1. 发放当前心仪大奖奖励
  2. 累计次数与积分正常增加
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 协议：`DEEP_SPACE_TREASURE_DO_DRAW`
  3. 服务端准备：直接写入玩家玩法数据

### Case 4：十连请求的部分执行

- **覆盖维度**：边界与异常、主流程、副作用与联动
- **测试目标**：验证资源不足十次时按可支付次数执行，不整单失败
- **进入条件 / 前置条件**
  1. 玩家已选择心仪大奖
  2. 玩家只拥有 5 次单抽手牌
- **详细步骤**
  1. 将玩家手牌数量设置为 5
  2. 调用 `DEEP_SPACE_TREASURE_DO_DRAW`，`drawType=10`
  3. 读取玩家玩法数据
- **预期协议结果**
  1. `STATE=success`
  2. `drawCount=5`
  3. `totalDrawCount=5`
  4. `todayPoints=70`
  5. `totalPoints=70`
  6. `consume_items` 等于 5 次实际执行的总消耗
  7. `drawResultList` 长度为 5
  8. 每个逐抽结果都包含 `collected_items`
- **预期服务端结果**
  1. 玩家累计次数增加 5
  2. 玩家积分增加 50
- **预期副作用**
  1. 消耗完 5 张手牌
  2. 发放 5 次奖励
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 协议：`DEEP_SPACE_TREASURE_DO_DRAW`

补充验证点：
- 活动通过 GM 关开切到新 round 后，深空觅宝任务要按新期重新初始化，不能保留上一期已领取状态。

### Case 5：连抽命中大奖后立即停止

- **覆盖维度**：边界与异常、状态流转、显示与协议一致性
- **测试目标**：验证多次觅宝过程中如果命中心仪大奖，会在命中当次后停止后续抽奖，并返回最新大奖命中次数
- **进入条件 / 前置条件**
  1. 玩家已选择心仪大奖
  2. 玩家拥有足够的多次觅宝消耗
  3. 玩家大奖进度被设置为“距离保底触发还差 2 次”或当前配置允许的最小等价值
- **详细步骤**
  1. 直接设置玩家大奖进度，使第 3 次（或配置允许的对应次数）触发保底大奖
  2. 调用 `DEEP_SPACE_TREASURE_DO_DRAW`，`drawType=10`
  3. 读取回包中的 `drawCount / grandPrizeHitCount / drawResultList`
  4. 读取玩家深空觅宝数据
- **预期协议结果**
  1. `STATE=success`
  2. `drawCount` 等于实际执行次数，而不是 10
  3. 最后一次逐抽结果 `grandPrize=true`
  4. `grandPrizeHitCount` 已反映本次新增的大奖命中次数
  5. `selectedGrandPrizeIndex=0`
  6. `consume_items` 仅等于实际执行次数的消耗
- **预期服务端结果**
  1. 玩家累计次数只增加到实际执行次数
  2. 玩家大奖进度被清零
  3. 玩家当前心仪大奖被清空
  4. 玩家大奖命中次数增加 1
- **预期副作用**
  1. 后续未执行的觅宝不会发奖
  2. 本期积分与今日积分仅按实际执行次数增加
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 协议：`DEEP_SPACE_TREASURE_DO_DRAW`
  3. 服务端准备：直接写入玩家玩法数据

### Case 6：深空觅宝累计大奖

- **覆盖维度**：主流程、状态流转、显示与协议一致性、边界与异常
- **测试目标**：验证深空觅宝抽奖会累计活动成就进度；若累计大奖配置了自选奖励则必须先选后领，若未配置自选奖励则可直接领奖；且活动结束后不补发
- **进入条件 / 前置条件**
  1. `achievements.xlsx` 存在 `modelType=3` 的深空觅宝累计大奖配置
- **详细步骤**
  1. 调用 `ACT_ACHIEVEMENT_GET_INFO` 读取当前累计大奖进度
  2. 再执行 1 次真实深空觅宝抽奖
  3. 再次调用 `ACT_ACHIEVEMENT_GET_INFO`，确认进度 `+1`
  4. 通过成就事件链路把进度补到目标档位
  5. 将活动切到 `closed`，执行活动成就结束补发检查
  6. 验证深空觅宝累计大奖未被自动补发
  7. 活动切回 `open` 后，直接调用 `ACT_ACHIEVEMENT_TAKE_REWARD`
  8. 若目标档位包含 `type=996`，先校验直接领奖失败，再调用 `ACT_ACHIEVEMENT_REWARD_SELECT` 保存合法自选
  9. 若目标档位包含 `type=996`，再次调用 `ACT_ACHIEVEMENT_GET_INFO`，确认返回里带有该档 `selfSelect`，且结构为 `[{xlsId,selfSelect}]`
  10. 执行正式领奖
  11. 将活动 round 调到“未配置累计大奖的新 round”，再次调用 `ACT_ACHIEVEMENT_GET_INFO`
- **预期协议结果**
  1. `ACT_ACHIEVEMENT_GET_INFO` 回包 `result=1`
  2. `ACT_ACHIEVEMENT_GET_INFO` 在深空觅宝类型下顶层返回 `param`，其值等于本次命中的 achievements round；当当前 round 无配置时，`param` 回退为最后一期已配置 round
  3. 累计大奖可领奖时，主界面 `redPoint` 包含 `1 << 2`
  4. 真实抽奖后累计大奖进度增加 1
  5. 未先自选时，`ACT_ACHIEVEMENT_TAKE_REWARD` 回包失败
  6. `ACT_ACHIEVEMENT_REWARD_SELECT` 回包 `result=1` 且回显保存后的选择结果
  7. 自选后再次 `ACT_ACHIEVEMENT_GET_INFO`，对应档位能看到 `selfSelect` list 项
  8. 领奖成功后，`ACT_ACHIEVEMENT_TAKE_REWARD` 返回奖励字段与最新 `xlsId`
  9. 领奖成功后再次 `ACT_ACHIEVEMENT_GET_INFO`，已领奖档位仍保留原 `selfSelect` 用于历史展示
  10. 新 round 未配置累计大奖时，`ACT_ACHIEVEMENT_GET_INFO` 仍成功，并兜底读取最后一期已配置 round
- **预期服务端结果**
  1. 深空觅宝累计大奖进度与真实抽奖次数一致
  2. 活动结束补发检查不会推进深空觅宝累计大奖领奖进度
  3. 领奖成功后，已领奖档位推进，且该档位的自选结果继续保留用于历史展示
  4. 当前 round 无累计大奖配置时，服务端会回退到最后一期 achievements param(round)
- **预期副作用**
  1. 累计大奖的固定奖励与自选奖励一起发放
  2. 活动结束后不补发累计大奖
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 协议：`ACT_ACHIEVEMENT_GET_INFO`、`ACT_ACHIEVEMENT_REWARD_SELECT`、`ACT_ACHIEVEMENT_TAKE_REWARD`
  3. 服务端准备：直接切活动 open/closed，并复用成就事件链路补足进度

### Case 7：活动结束清理

- **覆盖维度**：回归保护、副作用与联动、状态流转
- **测试目标**：验证活动结束时手牌和玩法数据都会被清理
- **进入条件 / 前置条件**
  1. 玩家仍有剩余深空手牌
  2. 玩家玩法数据中存在积分和大奖选择
- **详细步骤**
  1. 先让玩家执行若干次觅宝，产生积分与进度
  2. 调用活动结束清理逻辑
  3. 检查玩家手牌与深空觅宝数据
- **预期协议结果**
  1. 本 Case 不以协议回包为主，重点验证服务端收尾结果
- **预期服务端结果**
  1. 手牌数量变为 0
  2. `totalPoints=0`
  3. `todayPoints=0`
  4. `grandPrizeProgress=0`
  5. `selectedGrandPrizeIndex=0`
  6. `totalDrawCount=0`
- **预期副作用**
  1. 当前轮数据被完整重置
  2. 不补发累计奖励
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 服务端准备：直接调用当前轮结束逻辑

### Case 8：商店积分门槛

- **覆盖维度**：主流程、边界与异常、显示与协议一致性
- **测试目标**：验证深空觅宝商店商品的兑换资格由本期累计积分 `totalPoints` 控制，并且只返回当前活动 round 可见的商品
- **进入条件 / 前置条件**
  1. 深空觅宝活动与商店子活动均处于开放态
  2. 存在至少 1 个 `parameter > 0` 的深空觅宝商店商品
- **详细步骤**
  1. 调用 `GET_COMMON_SHOP_ITEMS`，`shopType=8`
  2. 将玩家本期累计积分设置到商品门槛以下
  3. 调用 `PURCHASE_COMMON_SHOP_ITEM` 尝试购买该商品
  4. 读取玩家深空觅宝数据
- **预期协议结果**
  1. 商店信息回包 `result=1`
  2. 若配置中存在 `group#[]` 命中当前活动 `round` 的商品，则这些商品优先按当前 round 展示
  3. 购买回包 `STATE=fail`
  4. 失败码为“购买条件不足”
- **预期服务端结果**
  1. 玩家本期累计积分保持不变
  2. 商品购买次数不增加
- **预期副作用**
  1. 不扣除商店货币
  2. 不发放任何奖励
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 协议：`GET_COMMON_SHOP_ITEMS`、`PURCHASE_COMMON_SHOP_ITEM`
  3. 服务端准备：直接写入玩家深空觅宝积分

### Case 9：商店自选商品锁定

- **覆盖维度**：主流程、状态流转、副作用与联动
- **测试目标**：验证自选商品可先通过独立协议保存 `selfSelect`，首次购买后会锁定，后续不能切换
- **进入条件 / 前置条件**
  1. 存在至少 1 个 `content` 中包含 `{"type":996,...}` 的深空觅宝商店商品
  2. 玩家本期累计积分满足该商品的 `parameter` 门槛
  3. 玩家拥有足够的商店货币
- **详细步骤**
  1. 调用 `SELECT_COMMON_SHOP_ITEM`，`shopType=8`，为目标商品保存 `selfSelect`
  2. 检查选择协议回包是否已直接返回整页商店数据，且目标商品返回当前 `selfSelect`
  3. 调用 `GET_COMMON_SHOP_ITEMS`，检查该商品是否返回当前 `selfSelect`
  4. 调用 `PURCHASE_COMMON_SHOP_ITEM` 首次购买该商品，不再传 `selfSelect`
  5. 再次调用 `GET_COMMON_SHOP_ITEMS`，检查该商品是否返回锁定的 `selfSelect`
  6. 再次调用 `SELECT_COMMON_SHOP_ITEM`，尝试把同一商品切换到不同 `selfSelect`
  7. 读取商店库存、暂存记录与锁定记录
- **预期协议结果**
  1. 选择协议回包 `result=1`，并返回与 `GET_COMMON_SHOP_ITEMS` 一致格式的整页商店数据
  2. 选择协议回包中，目标商品返回当前 `selfSelect`
  3. 选择后商店信息回包中，该商品返回当前 `selfSelect`
  4. 首次购买回包 `result=1`，且包含奖励字段与 `consume_items`
  5. 购买后商店信息回包中，该商品返回已锁定的 `selfSelect`
  6. 锁定后再次调用选择协议切换 `selfSelect` 时回包 `STATE=fail`
- **预期服务端结果**
  1. 首次购买前，商品暂存的 `selfSelect` 与选择协议保存的一致
  2. 商品购买次数增加 1
  3. 商品锁定的 `selfSelect` 与首次保存 / 首次购买生效的一致
  4. 首次购买后，暂存记录被清理
  5. 第二次切换选择失败后，锁定结果不变
- **预期副作用**
  1. 选择协议只改商店选择态，不扣货币、不发奖
  2. 首次购买正常扣货币并发奖
  3. 第二次切换选择失败时不扣货币、不发奖
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 协议：`GET_COMMON_SHOP_ITEMS`、`SELECT_COMMON_SHOP_ITEM`、`PURCHASE_COMMON_SHOP_ITEM`
  3. 服务端准备：直接写入玩家深空觅宝积分和商店货币

### Case 10：深空觅宝任务

- **覆盖维度**：初始化与开启、状态流转、边界与异常、副作用与联动
- **测试目标**：验证深空觅宝任务复用通用任务协议、能初始化 `type=17` 任务、可领奖并按自然日重置
- **进入条件 / 前置条件**
  1. 深空觅宝活动开放
  2. 深空觅宝每日任务子活动开放，且参数绑定 `17`
  3. `daily_mission_def.type=17` 至少存在 1 条配置
- **详细步骤**
  1. 调用 `GET_QUEST_INFO`，`type=17`
  2. 检查任务列表是否与 `daily_mission_def.type=17` 配置数量一致
  3. 直接将其中 1 条任务置为可领奖状态后，调用 `COLLECT_QUEST_AWARD`，`type=17`
  4. 将该任务类型玩家数据的最近重置时间回拨到昨天，再次调用 `GET_QUEST_INFO`
- **预期协议结果**
  1. `GET_QUEST_INFO` 回包 `result=1`、`type=17`
  2. `quests` 列表数量与 `daily_mission_def.type=17` 一致
  3. 任务可领奖时，主界面 `redPoint` 包含 `1 << 1`
  4. `COLLECT_QUEST_AWARD` 回包 `result=1`、`type=17`，并带有奖励字段 `items`
  5. 跨天后的 `GET_QUEST_INFO` 仍然成功，且被回拨的任务状态恢复为未完成
- **预期服务端结果**
  1. 首次请求后玩家存在 `type=17` 的通用任务存档
  2. 领奖后目标任务状态变为已领取
  3. 跨天重置后任务列表重新按默认未完成态初始化
- **预期副作用**
  1. 领奖时正常发放任务奖励
  2. 跨天重置只影响任务数据，不影响深空觅宝主玩法积分和大奖进度
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_auto_verify.jsp`
  2. 协议：`GET_QUEST_INFO`、`COLLECT_QUEST_AWARD`
  3. 服务端准备：直接写入通用任务存档的最近重置时间

### 红点专项补充

1. 商店存在任一当前轮次可兑换商品时，主界面 `redPoint` 必须包含 `1 << 4`。
2. 若当前存在可领取的深空免费礼包，主界面 `redPoint` 必须包含 `1 << 3`；否则该 bit 必须为 0。
3. 当抽奖道具、可领奖任务、可领奖累计大奖、可兑换商店商品都被清空后，主界面 `redPoint` 仅允许保留仍未领取的免费礼包 bit；若免费礼包也不存在，则 `redPoint=0`，且入口总红点移除。
4. `redPoint` 的 `1 << 5` 仅受 `1 << 0 / 1 << 1 / 1 << 2` 影响；商店与免费礼包红点不能单独点亮它。

### Case 11：深空觅宝 GM 批量抽奖统计工具

- **覆盖维度**：主流程、边界与异常、显示与协议一致性、回归保护
- **测试目标**：验证深空觅宝 GM 统计页能批量走正式抽奖协议、统计大奖与道具概率，并自动处理“未选大奖”和“大奖已耗尽”两种测试前置
- **进入条件 / 前置条件**
  1. 深空觅宝活动开放
  2. 测试玩家存在且功能已解锁
  3. 玩家拥有足够深空手牌
- **详细步骤**
  1. 创建测试玩家并开启深空觅宝功能
  2. 发放足量深空手牌，确保批量抽奖过程中不会因资源不足中断
  3. 场景 A：保持 `selectedGrandPrizeIndex=0`，调用 `air_deepspacetreasure_gm.jsp?action=batchDraw`
  4. 检查页面是否返回“统计完成”、并展示大奖次数、自动设奖次数、概率统计表
  5. 场景 B：预先把所有大奖命中次数写满到配置上限，再次调用同一 GM 页面
  6. 检查页面是否自动重置轮次个人数据后继续完成统计
- **预期协议结果**
  1. GM 页面请求成功返回 HTML
  2. 页面中包含“统计完成”文案
  3. 页面中包含“道具获取概率统计”与“大奖命中明细”
- **预期服务端结果**
  1. 场景 A 中页面能自动补设可用心仪大奖
  2. 场景 B 中页面能自动重置大奖已耗尽的个人数据后继续抽奖
  3. 批量抽奖完成后玩家深空觅宝个人数据与抽奖次数正常累加
- **预期副作用**
  1. 玩家真实消耗深空手牌
  2. 玩家真实获得奖励
  3. 页面统计结果与实际抽奖执行次数一致
- **涉及的 GM / JSP / 协议 / 时间修改手段**
  1. JSP：`ai_deepspacetreasure_gm_auto_verify.jsp`
  2. JSP：`air_deepspacetreasure_gm.jsp`
  3. 协议：`DEEP_SPACE_TREASURE_SET_GRAND_PRIZE`、`DEEP_SPACE_TREASURE_DO_DRAW`
  4. 服务端准备：直接写入深空觅宝个人数据、活动状态与手牌库存

## 6. 当前环境备注

1. 外部 Excel 环境要求 `config\json\config\AirExcelConfig.json` 中 `isOnLine=true`
2. 当前测试依赖 `D:\project\aircraft\data\server-data\data\haiwai\` 下的正式仿真资源
3. 当前环境已临时修复 `shop_exchange.xlsx` 中 `id=701` 的非法价格数据，否则 Tomcat/JUnit 启动阶段会被全量配置校验阻塞
