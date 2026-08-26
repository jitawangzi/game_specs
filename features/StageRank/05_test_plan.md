# 05_test_plan.md (StageRank - 详细业务测试计划)

本计划用于约束测试覆盖与执行步骤。计划完成后，由 AI 自动实现 `ai_stagerank_auto_verify.jsp` 或拆分为多个自动验证 JSP，并执行审计、验证和修复回归。

## 1. 测试设计原则

1. 优先复用现有能力：
   - 协议：`ServerEntrance.getPlayerProcess().doHttpRequest(...)`
   - GM：`GMCmdHelper.gmCmd(...)`
   - 超级账号：`PlayerHelper.gmSuperPlayer(player)`
   - 活动时间调整：`CycleActivityScheduler.resetActivityStateTime(...)`
   - 活动状态推进：`CycleActivityScheduler.changeActivityStateNext(...)`
2. 不依赖真实等待 7 天，优先通过：
   - 修改玩家注册时间
   - 修改活动状态时间
   - 重新登录触发 `CycleActivityPlayerHelper.checkPlayerRound(...)`
3. 每个用例都必须覆盖：
   - 协议返回
   - 服务端状态
   - 关键副作用（排行、邮件、奖励、任务、基金等）

## 2. 测试环境准备

### 2.1 公共准备
1. 清理 StageRank 相关 Redis / Mongo / 缓存数据。
2. 确保活动 `activityId=5` 可被开启。
3. 准备可复用的测试玩家创建方法。
4. 准备可复用的 GM / 测试入口：
   - 修改玩家注册时间
   - 修改玩家通关进度
   - 修改活动状态时间
   - 重新登录
   - 查询邮件列表

### 2.2 相关依赖
1. 若涉及任务联动，准备 `daily_mission_config` 对应配置。
2. 若涉及基金/战令联动，准备对应配置项。
3. 若涉及奖励邮件，确认测试环境可查询玩家邮件列表。

## 3. 详细测试用例

### Case 1: 进入条件 - 创建角色第二天通关第一关后可见活动

**测试目标**
- 验证玩家满足“创建角色第二天，通关第一关”后，可以在活动列表中看到 `activityId=5`。

**进入条件 / 前置条件**
- 玩家为新建账号。
- StageRank 活动已开启。
- 玩家初始未满足第二天条件。

**详细步骤**
1. 创建角色 `P1`。
2. 首次登录 `P1`，确认初始活动列表中不出现 `activityId=5`。
3. 通过 GM 或测试入口，将 `P1.createTime` 修改为昨天。
4. 通过 GM 或测试入口，将 `P1` 的当前通关进度修改为第一关。
5. 重新登录 `P1`。
6. 发送 `CYCLE_ACTIVITY_RANK_LIST` 协议。
7. 解析返回协议中的活动列表。

**涉及的 GM / 协议 / 页面**
- 修改注册时间
- 修改通关关卡
- 登录协议
- `CYCLE_ACTIVITY_RANK_LIST`

**预期协议结果**
- 返回成功。
- 返回中存在 `activityId=5` 的活动项。

**预期服务端结果**
- `StageRankHelp.onPlayerLogin(...)` 已生效。
- 玩家已写入 StageRank 相关分组/玩家数据。

**预期副作用**
- 玩家被分配到正确分区。

---

### Case 2: 分组逻辑 - 付费/免费用户进入不同组

**测试目标**
- 验证 `payerType` 对分组的影响正确。

**进入条件 / 前置条件**
- 活动已开启。
- 分组缓存已清理。

**详细步骤**
1. 创建角色 `P2_paid`。
2. 将 `P2_paid.createTime` 修改为满足活动进入条件的日期。
3. 通过 GM 设置 `P2_paid` 为付费用户。
4. 设置 `P2_paid` 通关到第一关。
5. 登录 `P2_paid`，触发活动进入。
6. 创建角色 `P3_free`。
7. 将 `P3_free.createTime` 修改为同一批次日期。
8. 保持 `P3_free` 为免费用户。
9. 设置 `P3_free` 通关到第一关。
10. 登录 `P3_free`，触发活动进入。
11. 查询玩家对应的 StageRank 分组信息。

**涉及的 GM / 协议 / 页面**
- 修改注册时间
- 修改付费状态
- 修改关卡进度
- 登录协议
- StageRank 数据查询

**预期协议结果**
- 两个玩家登录成功，活动进入成功。

**预期服务端结果**
- 两个玩家都拥有 StageRank 玩家数据。
- `payerType` 与分组结果对应正确。

**预期副作用**
- 分区人数统计正确累加。

---

### Case 3: 22:00 后分组逻辑

**测试目标**
- 验证 22:00 之后新进入玩家的分组策略正确。

**进入条件 / 前置条件**
- 活动已开启。
- 已有一批当日玩家形成基础分区。

**详细步骤**
1. 先准备若干白天进入的测试玩家，形成基础分组。
2. 通过活动时间控制入口，将活动相关判断时间推进到 22:00 之后的测试状态。
3. 创建角色 `P4_late`。
4. 将 `P4_late.createTime` 修改为满足进入条件。
5. 设置 `P4_late` 通过第一关。
6. 登录 `P4_late`。
7. 查询其分组与分区结果。

**涉及的 GM / 协议 / 页面**
- 活动状态时间修改
- 修改注册时间
- 修改关卡进度
- 登录协议

**预期协议结果**
- 登录成功，活动进入成功。

**预期服务端结果**
- 玩家进入 22:00 后应落入的预期分区策略结果。

**预期副作用**
- 分区计数与缓存一致。

---

### Case 4: 排行榜平局规则 - Stage > Wave > Time

**测试目标**
- 验证 `Stage > Wave > ReachTime` 的排序优先级正确。

**进入条件 / 前置条件**
- 活动已开启。
- 三个测试玩家均已进入同一榜单。

**详细步骤**
1. 创建角色 `P5`、`P6`、`P7`。
2. 通过测试入口确保三者进入同一分区。
3. 依次设置并触发：
   - `P5`: 100 关 10 波，较早到达
   - `P6`: 100 关 10 波，较晚到达
   - `P7`: 101 关 1 波
4. 分别触发通关更新逻辑。
5. 请求排行榜列表协议或直接读取榜单结果。

**涉及的 GM / 协议 / 页面**
- 修改注册时间
- 修改关卡进度
- 通关触发
- 排行榜查询协议

**预期协议结果**
- 排行榜接口返回成功。

**预期服务端结果**
- 排名顺序为 `P7 > P5 > P6`。

**预期副作用**
- Redis 排行数据与协议显示一致。

---

### Case 5: 结算与邮件发放

**测试目标**
- 验证活动结束后，玩家重新登录可触发结算与奖励邮件发放。

**进入条件 / 前置条件**
- 玩家已进入活动并产生有效排行。
- 活动尚未结算。

**详细步骤**
1. 开启活动并让玩家 `P8` 完成可上榜的关卡进度。
2. 记录 `P8` 当前排行与活动轮次。
3. 通过活动时间工具，将活动当前状态开始时间调整到结束点之前的足够早时间，确保活动可进入结束态。
4. 如有必要，调用活动状态切换接口，将活动推进到 `CLOSED`。
5. 重新登录 `P8`，触发 `CycleActivityPlayerHelper.checkPlayerRound(...)`。
6. 查询 `P8` 的邮件列表。
7. 查询 `P8` 的奖励领取状态、活动轮次完成状态。

**涉及的 GM / 协议 / 页面**
- 活动状态时间修改
- 活动状态推进
- 登录协议
- 邮件列表查询
- 奖励状态查询

**预期协议结果**
- 登录成功。
- 若有奖励相关协议，返回可领取或已发放结果正确。

**预期服务端结果**
- 玩家本轮活动被正确 finish。
- 奖励记录已生成或已标记。

**预期副作用**
- 邮件列表中存在 StageRank 奖励邮件。

---

### Case 5A: Bug 回归 - 上榜玩家在活动结算后登录未收到结算邮件

**测试目标**
- 复现并验证修复以下问题：玩家只要在 StageRank 排行榜上有名次，活动结算后重新登录，应收到结算奖励邮件。

**进入条件 / 前置条件**
- 使用新建测试账号，避免历史邮件与历史排行干扰。
- StageRank 活动处于可进入状态。
- 奖励门槛满足第一关即可触发上榜验证。

**详细步骤**
1. 创建角色 `P_bug_mail`。
2. 通过 GM 或测试入口，将 `P_bug_mail.createTime` 修改为昨天。
3. 通过 GM 或测试入口，将 `P_bug_mail` 的当前通关关卡修改为第一关。
4. 重新登录 `P_bug_mail`，触发活动进入与分组。
5. 发送排行榜协议 `CYCLE_ACTIVITY_RANK_LIST`，参数：
   - `rankType = 12`
   - `type = 2`
6. 验证排行榜请求返回成功，并记录自己的名次。
7. 通过时间修改入口推进结算：
   - 若按个人窗口结算，则修改玩家注册/创建时间到结算窗口之后
   - 若按活动状态结算，则修改活动状态时间或推进到 `CLOSED`
8. 再次登录 `P_bug_mail`，触发 `CycleActivityPlayerHelper.checkPlayerRound(...)`。
9. 发送获取邮件列表协议 `FETCH_MAIL_LIST`。
10. 检查邮件列表中是否存在闯关排行榜结算奖励邮件。

**涉及的 GM / 协议 / 页面**
- 创建角色 / 登录协议
- 修改玩家注册时间
- 修改玩家通关进度
- `CYCLE_ACTIVITY_RANK_LIST`
- 活动状态时间修改或玩家时间修改
- `FETCH_MAIL_LIST`

**预期协议结果**
- `CYCLE_ACTIVITY_RANK_LIST` 返回成功。
- `myRank.rank > 0`。
- `FETCH_MAIL_LIST` 返回成功。

**预期服务端结果**
- 玩家结算后已执行轮次收尾逻辑。
- 奖励记录状态正确。

**预期副作用**
- 邮件列表中存在 `MAIL_REWARD_TYPE_STAGE_RANK_REWARD` 类型邮件。
- 或邮件标题/内容命中闯关排行榜奖励邮件。

---

### Case 5B: STAGE_RANK_GET_INFO 红点聚合

**测试目标**
- 验证 `STAGE_RANK_GET_INFO` 协议正确返回 StageRank 首页红点位图。
- 验证 `StageRankHelp.checkRedPoint(player)` 与协议返回保持一致。

**进入条件 / 前置条件**
- 玩家满足 StageRank 活动显示条件。
- 已准备可写入的活动任务数据与闯关排行战令数据。

**详细步骤**
1. 创建角色 `P_stage_rank_info`。
2. 将 `P_stage_rank_info.createTime` 修改为昨天，并保证当前登录时间为今天。
3. 使用超级账号或测试入口，确保 `P_stage_rank_info` 满足 StageRank 功能与关卡开放条件。
4. 登录 `P_stage_rank_info`，确保 `activityId=5` 对该玩家可见。
5. 先清空 StageRank 任务与闯关排行战令的可领奖状态。
6. 发送 `STAGE_RANK_GET_INFO`，校验：
   - `result = 1`
   - `redPoint = 0`
7. 向类型为 `15` 的 StageRank 活动任务中写入一条“已完成未领取”的任务。
8. 再次发送 `STAGE_RANK_GET_INFO`，校验：
   - `redPoint` 命中 `1 << 0`
9. 清空任务红点，向 `BattlePassHelper.BATTLE_PASS_TYPE_闯关排行战令_10` 写入“等级已达成但奖励未领取”的战令状态。
10. 再次发送 `STAGE_RANK_GET_INFO`，校验：
   - `redPoint` 命中 `1 << 1`
11. 同时保留任务红点与战令红点，再次发送 `STAGE_RANK_GET_INFO`，校验：
   - `redPoint = (1 << 0) | (1 << 1)`
12. 分别调用 `StageRankHelp.checkRedPoint(player)`，验证其布尔结果与协议红点位图一致。

**涉及的 GM / 协议 / 页面**
- 创建角色 / 登录协议
- 修改玩家注册时间
- 超级账号或关卡进度修改
- `STAGE_RANK_GET_INFO`
- 活动任务数据写入
- BattlePass 数据写入

**预期协议结果**
- `STAGE_RANK_GET_INFO` 返回成功。
- 不同造数场景下 `redPoint` 位图严格匹配：
  - 无红点：`0`
  - 仅任务：`1 << 0`
  - 仅战令：`1 << 1`
  - 同时存在：`3`

**预期服务端结果**
- 类型为 `15` 的 StageRank 任务在“已完成未领取”时被识别为任务红点。
- `BattlePassHelper.BATTLE_PASS_TYPE_闯关排行战令_10` 在奖励可领取时被识别为战令红点。

**预期副作用**
- `StageRankHelp.checkRedPoint(player)` 对外返回值与协议位图含义保持一致。

---

### Case 5C: Bug 回归 - StageRank 战令 endTime 必须跟随玩家个人 7 天活动窗口

**测试目标**
- 验证 `GET_BP_INFO_NEW_BY_TYPE` 返回的 `type=10` 战令 `endTime` 与 StageRank 的个人活动展示结束时间一致，不能错误显示为全局长周期时间。

**进入条件 / 前置条件**
- 使用新建测试账号，避免历史 BattlePass 数据污染。
- StageRank 活动处于可进入状态。
- 玩家满足“创建角色第二天，通关第一关”的进入条件。

**详细步骤**
1. 创建角色 `P_bug_bp_end_time`。
2. 将 `P_bug_bp_end_time.createTime` 修改为昨天起始时间。
3. 将 `P_bug_bp_end_time.loginTime` 设置为当前时间，确保满足 StageRank 第二天进入条件。
4. 通过 GM 或测试入口，将玩家推进到可进入 StageRank 的最小关卡。
5. 重新登录玩家，触发 `StageRankHelp.onPlayerLogin(...)` 与活动分组初始化。
6. 清理玩家已有的 `type=10` 战令数据，避免复用历史错误 `endTime`。
7. 调用 `GET_BP_INFO_NEW_BY_TYPE`，参数：
   - `types=[10]`
8. 读取返回 `infos[0].endTime`。
9. 同时在服务端计算该玩家的 StageRank 个人展示结束时间：
   - `StageRankHelp.getActivityDisplayEndTime(player, activity) / 1000`
10. 比较协议返回的 `endTime` 与服务端计算值是否完全一致。

**涉及的 GM / 协议 / 页面**
- 创建角色 / 登录协议
- 修改玩家注册时间 / 登录时间
- 修改通关进度
- `GET_BP_INFO_NEW_BY_TYPE`
- StageRank 服务端时间计算辅助方法

**预期协议结果**
- `GET_BP_INFO_NEW_BY_TYPE` 返回成功。
- `infos` 中存在 `type=10` 的战令信息。
- `infos[0].endTime` 为玩家个人 7 天 StageRank 窗口的结束时间。

**预期服务端结果**
- `type=10` 战令初始化或刷新时，结束时间来自 StageRank 玩家个人活动窗口，而不是全局活动长周期。

**预期副作用**
- 后续战令界面、红点与结算展示时间一致，不会再出现 50 多天的异常 `endTime`。

---

### Case 5D: 阶梯任务流转 - 第一阶段展示与领奖后自动切换下一阶段

**测试目标**
- 验证 StageRank `type=15` 任务在玩家入榜后自动激活第一阶段。
- 验证任务列表只展示当前阶段任务。
- 验证当前阶段全部领取后，会自动流转到下一阶段并刷新展示。

**进入条件 / 前置条件**
- `daily_mission_config` 中 `type=15` 至少存在 `period=1` 和 `period=2` 两组任务。
- 玩家满足“创建角色第二天，通关第一关”的 StageRank 进入条件。
- 玩家使用全新账号，避免历史任务缓存干扰。

**详细步骤**
1. 创建角色 `P_stage_rank_phase`。
2. 将 `P_stage_rank_phase.createTime` 修改为昨天起始时间，并设置 `loginTime` 为当前时间。
3. 使用超级账号或测试入口，确保玩家满足 StageRank 功能与关卡开放条件。
4. 清空玩家已有 `type=15` 任务缓存和 `typePeriods` 阶段缓存。
5. 登录并触发 `StageRankHelp.onPlayerLogin(...)`，使玩家加入 StageRank。
6. 读取 `ActivityMissionBean.typePeriods[15]`，校验当前阶段被初始化为 `1`。
7. 调用任务列表构建逻辑 `missionBean.build(player, 15)`，检查返回任务：
   - 包含 `period=0` 常驻任务
   - 包含 `period=1` 当前阶段任务
   - 不包含 `period=2` 后续阶段任务
8. 将所有 `period=1` 任务状态改为“已领取”。
9. 触发阶段晋级检查：
   - `ActivityMissionHelper.checkAndPromoteTypePeriod(player, 15, 1)`
10. 再次读取 `ActivityMissionBean.typePeriods[15]`，校验已变为 `2`。
11. 再次构建任务列表，检查返回任务：
   - 仍包含 `period=0`
   - 已切换为 `period=2`
   - 不再展示 `period=1`

**涉及的 GM / 协议 / 页面**
- 创建角色 / 登录协议
- 修改玩家注册时间 / 登录时间
- 超级账号或关卡进度修改
- `StageRankHelp.onPlayerLogin(...)`
- `ActivityMissionBean`
- `ActivityMissionHelper.checkAndPromoteTypePeriod(...)`

**预期协议结果**
- 自动验证页返回成功。
- 阶段切换前后任务列表中的 `period` 集合符合预期。

**预期服务端结果**
- 玩家加入 StageRank 后，`typePeriods[15] = 1`。
- 当前阶段全部完成后，`typePeriods[15]` 自动推进为 `2`。
- 下一阶段任务已完成初始化。

**预期副作用**
- 客户端任务面板不会同时展示多个阶段的阶梯任务。
- 玩家在最后一个当前阶段任务达成完成条件后，可无缝看到下一阶段任务；未领奖不阻塞晋级。

---

### Case 5E: StageRank 专用任务协议 - 获取列表与领取奖励

**测试目标**
- 验证 `GET_STAGE_RANK_QUEST` 返回当前可见的 StageRank 任务列表。
- 验证 `GET_STAGE_RANK_QUEST_REWARD` 可领取指定任务奖励，并返回最新 `redPoint`。
- 验证当最后一个当前阶段任务达到完成条件后，协议会返回下一阶段任务列表。

**进入条件 / 前置条件**
- `type=15` 的 StageRank 任务配置存在。
- 玩家满足 StageRank 进入条件并已入榜。
- 测试账号无历史 StageRank 任务污染。

**详细步骤**
1. 创建角色 `P_stage_rank_quest_protocol`。
2. 将 `createTime` 修改为昨天起始时间，`loginTime` 设置为当前时间。
3. 使用超级账号或测试入口，确保满足 StageRank 功能与关卡条件。
4. 登录并触发 `StageRankHelp.onPlayerLogin(...)`，初始化玩家 StageRank 数据。
5. 调用 `GET_STAGE_RANK_QUEST`，检查返回：
   - `result = 1`
   - `quests` 非空
   - 仅包含当前阶段任务
6. 将当前阶段最后一个未领奖任务造为 `state=2`，其余同阶段任务造为 `state=3`。
7. 调用 `GET_STAGE_RANK_QUEST_REWARD`，传入该任务 `id`。
8. 检查返回：
   - `result = 1`
   - `collected_items` 正常返回
   - `redPoint` 为最新红点位图
   - `quests` 已切换为下一阶段可见任务

**涉及的 GM / 协议 / 页面**
- 创建角色 / 登录协议
- 修改玩家注册时间 / 登录时间
- 超级账号或关卡进度修改
- `GET_STAGE_RANK_QUEST`
- `GET_STAGE_RANK_QUEST_REWARD`

**预期协议结果**
- 任务列表协议返回成功，且返回当前阶段任务。
- 领奖协议返回成功，并同步 `collected_items` 与 `redPoint`。

**预期服务端结果**
- 指定任务状态从 `2` 更新到 `3`。
- 若该任务为当前阶段最后一个可领奖任务，则 `typePeriods[15]` 自动推进。

**预期副作用**
- 客户端可直接用 `redPoint` 刷新 StageRank 首页红点。
- 客户端任务面板在领奖后无需重登即可切到下一阶段。

---

### Case 5F: 战力展示回归 - StageRank 榜单读取最新公共展示战力

**测试目标**
- 验证 StageRank 榜单中的 `power` 不再长期停留在旧缓存值。
- 验证当 `KEY_APP_PLAYER_RANK` 中的旧战力被人工污染后，玩家重新登录可自动修正榜单展示战力。

**进入条件 / 前置条件**
- 玩家已进入 StageRank 且已上榜。
- 玩家当前真实战力大于 0。

**详细步骤**
1. 创建角色 `P_stage_rank_power`。
2. 将 `createTime` 修改为昨天，并构造满足 StageRank 条件的通关进度。
3. 登录并进入 StageRank，确认玩家已上榜。
4. 读取玩家真实战力 `airRankInfo.power`。
5. 手工将 `KEY_APP_PLAYER_RANK + playerId` 中的 `power` 改成明显错误的旧值，例如 `1`。
6. 重新登录玩家，触发登录后的公共展示缓存修正逻辑。
7. 发送 `CYCLE_ACTIVITY_RANK_LIST`，参数：
   - `rankType = 12`
   - `type = 2`
8. 在返回榜单中找到当前玩家，校验其 `power` 是否已恢复为真实战力。

**涉及的 GM / 协议 / 页面**
- 创建角色 / 登录协议
- 修改玩家注册时间
- 修改玩家通关进度
- `CYCLE_ACTIVITY_RANK_LIST`
- Redis 展示缓存修改

**预期协议结果**
- 排行榜协议返回成功。
- 返回榜单中当前玩家的 `power` 等于真实战力。

**预期服务端结果**
- 登录后 `KEY_APP_PLAYER_RANK + playerId` 的 `power` 被修正为最新战力。

**预期副作用**
- StageRank 榜单与 `myRank.power` 的战力展示保持一致。

---

### Case 5G: StageRank 战令回归 - 消耗体力增加 type=10 战令经验

**测试目标**
- 验证玩家在 StageRank 活动个人周期内消耗体力后，`BATTLE_PASS_TYPE_闯关排行战令_10` 的经验会增加。
- 验证旧通行证逻辑保留的同时，新增的 StageRank 战令经验补发逻辑生效。

**进入条件 / 前置条件**
- 玩家已进入 StageRank 并已初始化 type=10 战令。
- StageRank 个人周期未结束，战令仍可购买。
- 玩家体力足够，且存在可触发 `updateAirItemData(...)` 的战斗结算流程。

**详细步骤**
1. 创建角色 `P_stage_rank_bp_exp`。
2. 将 `createTime` 修改为昨天，并构造满足 StageRank 条件的通关进度。
3. 登录并触发 StageRank 初始化，确保 type=10 战令已生成。
4. 读取当前 type=10 战令经验 `dailyExp` 作为基线。
5. 构造一次包含 `consumed_energy > 0` 的离线/结算数据，走 `PlayerHelper.updateAirItemData(...)` 所在链路。
6. 重新读取 type=10 战令经验。
7. 校验新经验大于旧经验，且增量等于本次消耗体力。

**涉及的 GM / 协议 / 页面**
- 创建角色 / 登录协议
- 修改玩家注册时间
- 修改玩家通关进度
- 战斗结算入口 / `updateAirItemData(...)`
- `GET_BP_INFO_NEW_BY_TYPE`

**预期协议结果**
- 查询战令信息协议返回成功。
- type=10 的 `curExp` / `dailyExp` 在体力消耗后上涨。

**预期服务端结果**
- `BattlePassInfo.data[type=10].dailyExp` 被正确增加。

**预期副作用**
- StageRank 首页红点与战令等级进度可基于最新经验继续刷新。

---

### Case 5H: StageRank 任务回归 - executeQuestList 同步 type=15 任务组

**测试目标**
- 验证 `QuestHelper.executeQuestList(...)` 收到任务事件后，会同步更新 StageRank 的任务组 `type=15`。
- 验证该更新只影响当前可见的 StageRank 任务，不干扰其他活动任务组。

**进入条件 / 前置条件**
- 玩家已进入 StageRank，且 `ActivityMissionBean.typePeriods[15] > 0`。
- `daily_mission_config` 中已配置 StageRank 任务组(type=15)及对应 `missionType`。
- 玩家当前存在至少一个可通过业务事件推进的 StageRank 可见任务。

**详细步骤**
1. 创建角色 `P_stage_rank_quest_hook` 并满足 StageRank 开启条件。
2. 登录并触发 StageRank 任务初始化，记录当前可见 type=15 任务进度。
3. 构造一次会进入 `QuestHelper.executeQuestList(...)` 的业务事件，事件中的 `missionType` 命中当前 StageRank 任务。
4. 再次读取 StageRank 任务列表。
5. 校验对应任务的 `curNum` / 完成状态已按事件结果变化。
6. 同时确认每日任务、回归任务、其他活动任务未出现异常联动。

**涉及的 GM / 协议 / 页面**
- StageRank 任务查询协议
- 对应业务事件入口（如通关、星星、次数类事件）
- `QuestHelper.executeQuestList(...)`

**预期协议结果**
- StageRank 任务查询成功。
- 命中的 type=15 任务进度正确增加或进入完成状态。

**预期服务端结果**
- `ActivityMissionBean` 中当前可见 StageRank 任务状态被更新并落库。
- 非 StageRank 任务数据保持原有逻辑不变。

**预期副作用**
- 若任务达到领奖条件，StageRank 任务页应出现可领奖状态或红点提示。

---

### Case 5I: Bug 回归 - 同一 playerId 删号后重新参加 StageRank，第二次结算仍应发奖励

**测试目标**
- 验证同一 `playerId` 第一次参加 StageRank 并正常结算后，删号重建同 ID 角色再次参加活动时：
  - 旧的 StageRank 排行成员会被清理；
  - 旧的排行榜领奖记录会被清理；
  - 第二次结算时仍能正常收到 StageRank 结算奖励邮件。

**进入条件 / 前置条件**
- 使用 `gm_` 前缀测试账号，允许快速进入活动。
- StageRank 活动处于可进入状态，且当前轮次有效。
- 测试环境允许直接调用删号入口或复用现有删号 JSP/Helper。

**详细步骤**
1. 创建角色 `P_stage_rank_delete_rejoin`，记录其 `playerId`。
2. 将 `createTime` 修改为昨天起始时间，确保满足 StageRank 开启窗口。
3. 使用超级账号或测试入口，让该角色达到 StageRank 最低可上榜关卡。
4. 登录角色，触发 StageRank 入组。
5. 发送 `CYCLE_ACTIVITY_RANK_LIST`，校验已成功上榜，并记录：
   - 当前 `round`
   - 当前 `gid`
   - 当前 `jdk`
6. 通过修改 `jdk` 或推进时间，使该角色进入个人结算窗口之后。
7. 再次登录角色，触发第一次结算。
8. 发送 `FETCH_MAIL_LIST`，校验存在 1 封 StageRank 结算奖励邮件。
9. 校验当前 `playerId + round` 对应的排行榜奖励记录已存在，并已标记为已领奖。
10. 调用删号逻辑删除该角色。
11. 校验删号后以下残留已清理：
    - StageRank 玩家数据（Redis / Mongo）
    - 当前进行中榜单中的该成员
    - `playerId + round` 对应的排行榜奖励记录（Redis / Mongo）
12. 使用**同一个 `playerId`** 重新创建角色。
13. 再次将 `createTime` 修改为昨天起始时间，并重新满足 StageRank 上榜条件。
14. 登录角色，触发第二次 StageRank 入组。
15. 发送 `CYCLE_ACTIVITY_RANK_LIST`，校验第二次参加后仍能正常上榜。
16. 发送 `FETCH_MAIL_LIST`，校验此时新角色邮件列表中还没有新的 StageRank 结算奖励邮件。
17. 再次通过修改 `jdk` 或推进时间，使第二次参加进入个人结算窗口之后。
18. 登录角色，触发第二次结算。
19. 发送 `FETCH_MAIL_LIST`，校验出现新的 StageRank 结算奖励邮件。
20. 校验第二次结算后的轮次收尾状态、奖励记录与邮件副作用均正确。

**涉及的 GM / 协议 / 页面**
- 创建角色 / 登录协议
- 修改玩家注册时间 / 创建时间
- 超级账号或关卡进度修改
- `CYCLE_ACTIVITY_RANK_LIST`
- `FETCH_MAIL_LIST`
- 删号入口（`PlayerHelper.deletePlayer(...)` 或现有删号 JSP）
- StageRank Redis / Mongo / 排行 / 奖励记录查询

**预期协议结果**
- 两次 `CYCLE_ACTIVITY_RANK_LIST` 均返回成功，且 `myRank.rank > 0`。
- 两次结算触发登录均返回成功。
- 第二次结算后 `FETCH_MAIL_LIST` 中存在 StageRank 结算奖励邮件。

**预期服务端结果**
- 删号前第一次结算会生成 StageRank 已领奖记录。
- 删号时旧的 StageRank 数据、旧榜单成员、旧领奖记录都会被正确清除。
- 第二次参加时会重新生成新的 StageRank 入组数据。
- 第二次结算后新的奖励记录会重新生成并标记为已领奖。

**预期副作用**
- 删除旧角色后，旧榜单中不再保留该 `playerId` 的成员信息。
- 第二次参加不会被第一次参加留下的领奖记录误拦截。
- 第二次结算会正常产生 StageRank 奖励邮件。

---

### Case 6: 任务联动 (Mission Integration)

**测试目标**
- 验证通关行为会同步任务进度。

**进入条件 / 前置条件**
- 任务配置中存在与 StageRank 相关的 missionType。

**详细步骤**
1. 创建角色 `P9` 并满足活动进入条件。
2. 调用任务查询协议，记录初始任务进度。
3. 让 `P9` 完成多次有效通关。
4. 再次调用任务查询协议。

**涉及的 GM / 协议 / 页面**
- 任务查询协议
- 通关触发

**预期协议结果**
- 任务查询成功。
- 任务进度按预期增长。

**预期服务端结果**
- 任务系统中对应进度已更新。

**预期副作用**
- 若任务完成，应出现可领奖状态。

---

### Case 7: 战令 / 基金联动 (Fund Integration)

**测试目标**
- 验证 StageRank 相关行为可同步战令或基金进度。

**进入条件 / 前置条件**
- 已配置测试用基金 / 战令。

**详细步骤**
1. 创建角色 `P10` 并满足活动进入条件。
2. 查询基金或战令初始进度。
3. 执行与 StageRank 绑定的业务行为。
4. 再次查询基金或战令进度。

**涉及的 GM / 协议 / 页面**
- 基金/战令查询协议
- StageRank 相关行为触发

**预期协议结果**
- 查询成功。
- 进度字段正确变化。

**预期服务端结果**
- 对应 Manager 的进度数据已更新。

**预期副作用**
- 若达到领奖条件，应出现对应奖励状态。

## 4. 自动化实现建议

计划完成后，按以下方式自动落地：

1. 将公共造数、活动时间修改、登录、协议发送、邮件查询封装为 JSP 内部辅助方法。
2. 将 `Case 1 ~ Case 5` 作为第一批自动化核心用例。
3. 将 `Case 6 ~ Case 7` 作为联动扩展用例。
4. 每个 Case 失败时返回：
   - `step`
   - `expected`
   - `actual`
   - `detail`
5. 针对删号重进回归，新增独立 JSP：`ai_stagerank_delete_rejoin_settlement_auto_verify.jsp`，避免与普通结算场景共用状态。

## 5. 验收方式

### 阶段一：覆盖自检
- AI 检查本测试计划是否覆盖：
  - 进入条件
  - 分组逻辑
  - 排行规则
  - 结算发奖
  - 联动系统

### 阶段二：AI 自动实现、审计并回归
- 实现 `ai_stagerank_auto_verify.jsp` 或拆分后的多个自动验证 JSP。
- 完成实现审计，并在高风险路由命中时执行逻辑专项审计。
- 执行 `.\ai_lab_scheduler.ps1 -TestJsp "ai_stagerank_auto_verify.jsp"`。
- 外部 Tomcat 访问路径按统一上下文验证：`http://<host>:8099/miniGameFB_aircraftTrunk/air/`
- 若失败，AI 按断言与日志自动修复并重跑。
