# RankListPlayerView — 服务端需求规则

> 功能:给 airRank / getTiTanRank 排行榜加 playerID 与前3名皮肤信息;并让排行榜/工会成员列表可复用现有 `getCurTeamPvpPlayerInfo` 协议查看他人当前编队详情。

## 1. 背景与目标

客户端在排行榜界面与工会成员列表界面,需要:
1. 在排行榜前3名上展示该玩家的"当前皮肤 id 与等级";
2. 拿到一个稳定的玩家标识(playerID),用于点查该玩家的详细编队数据。

当前 `airRank`(PlayerProcessImpl:3465)与 `getTiTanRank`→`TitanBossHelper.getAllTitanRankInfo`(TitanBossHelper:90)下发的 rank 项**均不含 playerID、不含皮肤**,客户端无法点查、也无法展示皮肤。工会成员列表(`LegionHelper.getLegionMembersInfo`)已下发 `id`(本人真实/非本人加密),但无皮肤。

"查看他人数据"已有成熟协议 `getCurTeamPvpPlayerInfo`(CycleActivityAction:26,PVPType=PVE_0,取被查看者**当前编队**,无玩法开启校验),适合被排行榜/工会直接复用,无需新建协议。

## 2. 业务需求(BR)

### BR-1 排行榜所有玩家下发加密 playerID
- **BR-1.1** `airRank` 下发的每个 rank 项新增字段 `playerID`,值为该玩家的**加密 uniqueId**(经 `IdHideHelper.getUniqueIDByPlayerID(真实playerID)`)。
- **BR-1.2** `getTiTanRank` 下发的每个 rank 项新增字段 `playerID`,值为加密 uniqueId,口径与 BR-1.1 一致。
- **BR-1.3** playerID 必须是加密形态,严禁下发真实 playerID(与 StageRankHelp / 工会成员列表现有加密体系一致,防泄露)。

### BR-2 排行榜前3名下发皮肤信息
- **BR-2.1** `airRank` 排行榜前3名(rank 1~3)每个 rank 项新增字段 `skin`(皮肤 id,整型)。
- **BR-2.2** `airRank` 前3名当 `skin > 0` 时新增字段 `skinLevel`(皮肤等级,整型);`skin == 0` 时不下发 `skinLevel`。
- **BR-2.3** `getTiTanRank` 排行榜前3名同 BR-2.1/BR-2.2 口径。
- **BR-2.4** 皮肤取值走 `SkinHelper.getVisibleUseSkin(viewer, 真实playerID)` 与 `SkinHelper.getVisibleUseSkinLevel(viewer, 真实playerID)`,与 StageRankHelp:1342-1346 完全一致(含查看方版本兼容过滤:查看方客户端不识别的皮肤返回 0)。
- **BR-2.5** `skin`/`skinLevel` 仅前3名下发;第4名及以后不下发这两个字段。

### BR-3 工会成员列表不加皮肤,playerID 保持现状
- **BR-3.1** `opeanGuild`→`LegionHelper.getLegionMembersInfo` **不新增皮肤字段**(成员列表无"前3名"概念,皮肤走点查详情)。
- **BR-3.2** 成员列表已下发的 `id` 字段**保持现状**:本人发真实 playerID、非本人发加密 uniqueId。不改 getLegionMembersInfo。

### BR-4 查看他人数据复用 getCurTeamPvpPlayerInfo(服务端零改动)
- **BR-4.1** 排行榜/工会成员列表前端,拿到下发的 playerID(加密 uniqueId 或本人真实)后,直接发 `getCurTeamPvpPlayerInfo` 请求(`playerID + gameID + targetPlayerID`)查看该玩家当前编队详情。
- **BR-4.2** **不新建任何协议**,不修改 `getCurTeamPvpPlayerInfo`、不修改 `arenaPvpInfo`。
- **BR-4.3** 查看他人详情**不走 `arenaPvpInfo`**:arenaPvpInfo 写死 `竞技场_4` 且带三重竞技场功能开启校验,未开竞技场的玩家会被挡返回空;`getCurTeamPvpPlayerInfo` 用 `PVE_0` 无玩法校验,任何玩家可查。

## 3. 例外(EX)

### EX-1 排行榜点查战力与排行榜战力可能不一致 [AUDIT-EXEMPT: 业务语义,非 bug]
- 点查 `getCurTeamPvpPlayerInfo` 返回的 `power` 是被查看者**当前编队**算出的实时战力;排行榜上的战力(`airRank` 的 `userCombatPower`、`airRankInfo.getPower()`)是**历史最高战力快照**。玩家更换装备后当前战力变化,但历史最高不变,两者数字可能不一致。此为合理业务语义,非缺陷。

### EX-2 本人点查自己时 targetPlayerID 形态分叉
- `getCurTeamPvpPlayerInfo` 消息约定:查看自己时前端发**未加密的 playerID**,查看他人时发**加密 uniqueId**。工会成员列表 `id` 字段现状(本人真实/非本人加密)与此约定天然对齐,前端按"是不是本人"决定发什么形态。排行榜因 BR-1 统一全员加密,本人点查自己时前端发的也是加密串,走 `getCurTeamPvpPlayerInfo` 解密分支(解密回真实 ID 再 `findPlayerByPlayerID` 查到自己),逻辑可通。

## 4. 验收标准(AC)

### AC-1 airRank 字段验收
- **AC-1.1** 调用 airRank,返回 `rankListDatas` 中每个 rank 项包含 `playerID` 字段,且为非空加密串(非真实 playerID 明文)。
- **AC-1.2** rank 1~3 的项包含 `skin` 字段(整型,≥0);`skin>0` 时同时含 `skinLevel`。
- **AC-1.3** rank ≥4 的项不含 `skin`/`skinLevel` 字段。
- **AC-1.4** 原 `rank/userName/userLv/userCombatPower/avatar` 字段保持不变,新增字段不影响既有结构。

### AC-2 getTiTanRank 字段验收
- **AC-2.1** 调用 getTiTanRank,返回 `rankListDatas` 中每个 rank 项包含 `playerID` 字段(加密 uniqueId)。
- **AC-2.2** rank 1~3 的项包含 `skin`/(`skinLevel`);rank ≥4 不含。
- **AC-2.3** 原 `rank/userName/avatar/userCombatPower` 字段保持不变。

### AC-3 工会成员列表验收
- **AC-3.1** 调用 opeanGuild,`memberList` 结构与改动前完全一致(字段集不变、id 形态不变)。此条为"零改动"回归验证。

### AC-4 查看他人数据验收
- **AC-4.1** 用 airRank 返回的某 rank 项的 `playerID`,作为 `targetPlayerID` 发 `getCurTeamPvpPlayerInfo`,能成功返回该玩家当前编队详情(fightId/equipData/skinId/power 等字段非空)。
- **AC-4.2** 用 getTiTanRank 返回的 `playerID` 同 AC-4.1,能成功点查。
- **AC-4.3** `arenaPvpInfo` 与 `getCurTeamPvpPlayerInfo` 协议入口、请求字段、实现体均无任何改动(回归:原有调用方行为不变)。

### AC-5 编译与回归
- **AC-5.1** `gradlew compileJava` 编译通过(BUILD SUCCESSFUL, exit 0)。
- **AC-5.2** 现有排行榜/工会相关自动化测试无回归失败。

## 5. 范围外(明确不做)

- 不新建"查看玩家数据"通用协议(getCurTeamPvpPlayerInfo 已是通用协议,直接复用)。
- 不抽公共 `PlayerViewHelper` 装配方法(改动面过大,触及 PVP 装配核心,风险高,本次不做)。
- 不给工会成员列表加皮肤(无前3名概念,皮肤走点查详情)。
- 不改 airRank 的 rankKey 格式 / Redis 读取逻辑(就地反解 username 加密,不动存储)。
- 不改 getCurTeamPvpPlayerInfo / arenaPvpInfo / getLegionMembersInfo 任何实现。
