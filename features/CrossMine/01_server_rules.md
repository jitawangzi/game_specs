# 服务端业务规则：`CrossMine`（跨服矿脉争夺活动）

> **功能定位与架构背景**：
> - `CrossMine` 是基于 `CrossActivityBase` + `PlayerActivityBase` 一表双类跨服活动底座实现的**跨服资源点占领 / 跨服矿脉争夺**玩法。
> - 紧接既有 `CrossWorldBoss`（`ID=51` / `type=17` / `110004xx`）与 `CrossGuildWar`（`ID=52` / `type=18` / `110005xx`）之后分配独立号段，运行时与静态配置完全零冲突。

---

## 1. 业务需求（BR-*）

### BR-01 号段分配、一表双类注册与战区隔离（`scopeKey`）
1. **号段分配**：
   - `ActivityTypeEnum` 新增 `CrossMine(19, "CrossMine", "跨服矿脉争夺")`；
   - `Activity.xml` 新增跨服活动配置 `ID=53`（`type=19, isCross=true, isMultiplayer=true, openType=0, levelLimit=10`）；
   - `ActivityMsg.proto`（模块 `0x11`）分配 `11000601 ~ 1100060c`（扩展预留至 `11000620`）；
   - `Mail.xml` 分配 `ID=46` 作为跨服矿脉争夺收益结算/被抢保底/结束结算邮件模板；
   - `OpType` 新增 `CrossMine(312, "跨服矿脉争夺")`；
   - `ErrorMsgEnum` 新增 `461 ~ 465`（`cross_mine_node_invalid`、`cross_mine_already_owner`、`cross_mine_protected`、`cross_mine_not_owner`、`cross_mine_no_pending_reward`）；
   - 新增静态配置表 `ActivityCrossMine`（`ActivityCrossMine.xml`、`ActivityCrossMineConfig`、`ActivityCrossMineManager`、`CrossMineConfigValidator`）。
2. **一表双类双桶注册**：
   - Cross 侧：`CrossMineActivity extends CrossActivityBase`（`@ActivityType(type = ActivityTypeEnum.CrossMine)`）；
   - Game 侧：`CrossMinePlayerActivity extends PlayerActivityBase`（`@ActivityType(type = ActivityTypeEnum.CrossMine)`）。
3. **战区隔离**：
   - 复用 `DefaultActivityScopeResolver` 根据 `groupSize` 与 `zoneOverrides` 解析 `scopeKey = "group_<groupId>"`，同战区多逻辑服共享同一 `CrossMineActivity` 实例。

### BR-02 矿脉地图模型与跨服串行状态
1. **Cross 侧权威矿脉状态（`CrossMineActivity`）**：
   - 按配置初始化战区内全部矿脉节点（`mineId -> MineNodeState`）：包含 `mineId`、品质/名称、当前占领者 `ownerPlayerId`（`0` 为无主）、`ownerName`、`ownerServerId`、`ownerPower`、`occupyTime`、`lastSettleTime`、`protectEndTime`；
   - 维护玩家战区累计采集积分榜（`playerId -> MineScoreRecord(totalScore, name, serverId, updateTime)`）、最近战报记录列表（最多保留固定条数，如 50 条）及活动结束幂等结算标志 `finalSettled`。
2. **Game 侧玩家状态（`CrossMinePlayerActivity`）**：
   - 继承 `PlayerActivityBase#crossActivityUid` 绑定当前战区实例；
   - 持久化维护：今日已用免费/挑战次数 `dailyUsedCount`、今日已购额外次数 `dailyBoughtCount`、上次跨天日期 `lastResetDay`、本期累计已领产出积分镜像 `myTotalScore`。

### BR-03 挑战抢占规则与战斗判定
1. **前置校验（Game 侧）**：
   - 活动必须处于 `START` 状态；
   - 执行防卫性跨天重置（`lastResetDay != DateUtil.getDay()`）与 `ensureCrossActivityBinding()`（覆盖不先查询直接挑战 `bypassPriorQuery` 场景）；
   - 校验玩家等级 `levelLimit` 与剩余挑战次数（`dailyUsedCount < dailyFreeTimes + dailyBoughtCount`）；
   - 只要挑战真正进入战斗判定（非保护期、非自身占领、非活动状态或跨服路由错误拦截），无论胜负均递增 `dailyUsedCount`；被保护期、自身占领或跨服不可达拦截时不消耗次数。
2. **跨服邮箱串行判定与单人单矿约束（Cross 侧）**：
   - 校验 `mineId` 合法；
   - 先惰性结算全图或目标矿脉已达 `maxHoldMinutes` 的过期占领（释放矿位并发邮）；
   - 若 `ownerPlayerId == playerId`，拒绝返回 `cross_mine_already_owner`；
   - 若 `ownerPlayerId != 0 && now < protectEndTime`，拒绝返回 `cross_mine_protected`；
   - 计算攻防判定：无主矿脉对比配表守军战力 `guardPower`，有主矿脉对比守方快照战力 `ownerPower`（`attackerPower >= defenderPower` 判定胜出，或结合配置战力压制规则）；失败则不抢占矿位且记录战报；
   - **单人单矿约束**：若攻方当前已占领其他矿脉 `oldMineId`，抢占新矿成功时自动结算 `oldMineId` 未领收益并发邮（或转入回包奖励），同时释放 `oldMineId`；
   - 抢占成功：设置新矿脉 `ownerPlayerId = playerId`、`occupyTime = now`、`lastSettleTime = now`、`protectEndTime = now + protectSeconds * 1000`。

### BR-04 线性产出、主动收获/撤离、被抢掠夺与期满结算
1. **线性产出计算**：
   - 按 `elapsedMinutes = (effectiveEndTime - lastSettleTime) / 60_000` 计算完整分钟产出（`effectiveEndTime = min(now, occupyTime + maxHoldMinutes * 60_000)`），`lastSettleTime` 向前推进 `elapsedMinutes * 60_000`，确保整分钟余数不丢失。
2. **主动收获与撤离**：
   - `actionType = 1`（收获）：仅校验玩家当前确实占领了矿脉，结算自 `lastSettleTime` 至 `now`（封顶 `maxHoldMinutes`）的产出；若产出 `<= 0`（不足 1 分钟）则返回 `cross_mine_no_pending_reward(465)`；若已达最大占领时长则同时释放矿位；奖励在 Game 侧经 `PlayerHelper.addResources(..., OpType.CrossMine, false)` 发放（`long -> int` 安全封顶 `Integer.MAX_VALUE`）并由响应显式返回 `repeated RewardInfo rewards`；
   - `actionType = 2`（撤离）：结算当前产出（即使产出为 0 也允许撤离）并释放矿位（`ownerPlayerId = 0`），奖励经 Game 侧 `PlayerHelper.addResources(..., OpType.CrossMine, false)` 发放；非法 `actionType` 返回参数错误（`52`）。
3. **被抢占结算与掠夺**：
   - 当原占领者 B 的矿脉被 A 抢占时，Cross 侧计算 B 自 `lastSettleTime` 至 `now`（封顶 `maxHoldMinutes`）的待结算产出：
     - 若产出总量 `> 0`，按配置 `plunderPermille`（万分比，如 `1000` 表示 10%）计算掠夺份额归 A（随抢占成功回包由 Game 侧 `PlayerHelper.addResources(..., OpType.CrossMine, false)` 发奖给 A，并显式返回 `repeated RewardInfo rewards`）；
     - 剩余保底部分通过 `MailHelper.sendMail(B, mailId, goods, true)` **异步邮件发放**给 B（零产出时不发空邮件；严禁在邮箱内同步 `await` 等待 Game 返回）。
4. **积分口径、排行 Tie-breaker 与期满/结束结算（`onEnd`）**：
   - **采集积分口径**：每结算 1 单位产出道具计 1 点采集积分（主动收获/撤离、被抢掠夺份额、被抢保底邮件、期满/终场发邮均同步累加对应玩家在 `scoreRecords` 中的积分）；
   - **排行排序**：按 `totalScore` 降序 → `updateTime` 升序 → `playerId` 升序；
   - **活动结束结算**：到达 `endTime` 触发 `CrossMineActivity#onEnd()`：严格检查 `!finalSettled`，先结算所有仍在占领中的矿脉至 `endTime` 并累加积分、冻结 `finalRankList`、置 `finalSettled = true` 后立即 `flushActivityInMailbox(this)`（`saveOrThrow`）强刷落库（失败则回滚 `finalSettled = false` 并中止发邮），随后通过 `MailHelper.sendMail` 异步发放矿脉结算与排行结算邮件（`ID=46`），并释放全部矿位。

### BR-05 挑战次数刷新、购买与红点规则
1. **每日免费次数刷新与阶梯购买**：
   - 每日免费 `dailyFreeTimes` 次，`NewDay` 事件与写前防卫性日期比对双重保障刷新；
   - 每日最多购买 `dailyBuyLimit` 次（阶梯消耗 `buyCosts`），在 `START` 期先 `PlayerHelper.delResources` 扣费再递增 `dailyBoughtCount`。
2. **换期自愈与红点**：
   - 换期时 `onCrossPeriodChanged` 自动重置 `myTotalScore = 0` 并更新 `crossActivityUid`；
   - `hasRed()` 仅基于本地缓存/状态判定（`START` 期且有剩余免费挑战次数时为 `true`），严禁同步广播阻塞跨服 RPC。

### BR-06 客户端协议、测试面板与双轨验收
1. **Protobuf 协议（`11000601 ~ 1100060c`）**：
   - `11000601 / 11000602`：查询矿脉地图详情与个人状态；
   - `11000603 / 11000604`：发起挑战/抢占矿脉；
   - `11000605 / 11000606`：主动收获当前矿脉产出或撤离矿脉；
   - `11000607 / 11000608`：购买额外挑战次数；
   - `11000609 / 1100060a`：查询战区最近战报列表；
   - `1100060b / 1100060c`：分页查询战区矿脉采集积分榜。
2. **T4 业务测试页与双轨验收**：
   - 交付 `gm-console/panels/cross_mine.html` 业务测试页并通过 `gm-panel-check`；
   - 交付 `CrossMineModuleAcceptanceSuite` 挂载至 `ModuleAcceptanceEngine` 并通过 `live-acceptance`。

---

## 2. 异常与边界条件（EX-*）

- **EX-01 非法矿脉 ID 或无效状态**：传入不存在的 `mineId` 返回 `cross_mine_node_invalid`；活动处于 `CLOSE` / `NONE` 时拒绝挑战、收获与购买。
- **EX-02 保护期与自身占领拦截**：攻击自己占领矿脉返回 `cross_mine_already_owner`；攻击处于保护期内的他人矿脉返回 `cross_mine_protected`，且均不消耗挑战次数。
- **EX-03 不先查询直接写入（`bypassPriorQuery`）**：玩家登录后不调用详情接口直接发起挑战、收获或购买，必须自动触发 `ensureCrossActivityBinding()` 与跨天次数重置，不得因未初始化而报错或使用昨日次数。
- **EX-04 单向调用防死锁**：`CrossMineActivity` 邮箱内严禁向 `GameServer` 发起任何同步阻塞 RPC；被抢结算、满时释放与 `onEnd` 结算统一走异步 `MailHelper.sendMail` SPI。
- **EX-05 路由缺失禁止分裂写**：`GameServer` 必须通过 `ServerHelper.getCrossActivityProxy(crossActivityUid)` 点对点调用，路由缺失抛出 `CrossActivityRouteMissingException`，禁止降级 LoadBalancer。

---

## 3. 验收标准（AC-*）

- **AC-01** 启动与热重载阶段 `CrossMineConfigValidator.validateAll()` 校验通过；双端 `@ActivityType(CrossMine)` 正确注册且 `Activity.xml ID=53` 可正常创建战区实例。
- **AC-02** 战区玩家可查询矿脉地图、挑战无主/有主矿脉、触发保护期拦截、实现单人单矿自动切换、收获/撤离并真实入账资源。
- **AC-03** 占领超过 `maxHoldMinutes` 后惰性释放发邮、被抢占按 `plunderPermille` 掠夺并发放保底邮件、`onEnd()` 幂等全量结算发邮（冷重载/重复触发不重发）。
- **AC-04** `gm-panel-check` 与 `live-acceptance`（含 `CrossMineModuleAcceptanceSuite` 全分支及全量配表扫描）全部通过，Maven 编译与单元测试全绿。
