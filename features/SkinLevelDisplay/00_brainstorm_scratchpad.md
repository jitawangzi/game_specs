# SkinLevelDisplay Brainstorm Scratchpad

## 功能概述
为皮肤功能增加下发皮肤等级（`skinLevel`），在所有对外展示玩家皮肤ID的地方同步下发对应的皮肤等级，方便客户端展示不同等级皮肤的外观与特效。

## 关键约束
1. 只有在目标玩家显示皮肤ID（`skin > 0` / `skinId > 0`）且对查看方数据版本可见时，才同时下发皮肤等级（`skinLevel`）。
2. 若目标玩家未穿戴皮肤、未激活皮肤或对查看方版本不可见（即 `skin == 0` 或 `skin <= 0`），则不显示皮肤等级（字段缺省/不下发）。
3. 覆盖全服所有显示其他玩家或自身出战皮肤ID的业务系统，杜绝遗漏。

## 涉及场景梳理
1. **SkinHelper 核心工具层**：
   - 增加 `getVisibleUseSkinLevel` 重载系列方法，支持 `(Player viewer, String targetPlayerId)`、`(Player viewer, SkinData skinData)`、`(String viewerContentVersion, SkinData skinData)`、`(String viewerContentVersion, int useSkin, int skinLevel)` 等；
   - 增加 `getPlayerUseSkinLevel(Player player)` 获取玩家自身当前使用皮肤等级；
   - 增加 `getSkinLevel(SkinData skinData, int skinId)` 获取指定皮肤等级（优先从 `slm` 读取，兜底 1 级）。
2. **通用排行榜系统 (`RankBaseHelp`)**：前三名展示中，当 `skin > 0` 时补充下发 `skinLevel`。
3. **关卡冲榜系统 (`StageRankHelp`)**：前三名展示中，当 `skin > 0` 时补充下发 `skinLevel`。
4. **竞技场系统 (`ArenaHelper`)**：前三名展示中，当 `skin > 0` 时补充下发 `skinLevel`。
5. **军团乱斗系统 (`MeleeBattleHelper` & `MeleePlayerMatch`)**：
   - `MeleePlayerMatch` 补充 `skinLevel` 字段；
   - `reqMeleeMatch` / `reqMeleeRandom` 匹配时保存玩家使用中的 `skinLevel`；
   - `getMatchData` 军团匹配对手数据展示时下发 `skinLevel`；
   - 可选挑战对象列表（`challengePlayer`）下发 `skinLevel`；
   - `reqMeleeFight` 覆盖攻击方战斗信息时注入 `atkSkinLevel`。
6. **虫洞组队系统 (`WormholeTeamHelper`)**：队伍成员详情中，当 `skinId > 0` 时补充下发 `skinLevel`。
7. **PVP系统 (`PVPFightHelper` & `SimpleNameHelper`)**：
   - `getPVPPlayerViewInfo` 查看玩家详情时，当 `skin > 0` 补充 `skinLevel`；
   - `buildPvpFightInfo` 构建PVP双方数据时，新增 `SimpleNameHelper.SimpleName.atkSkinLevel` ("askl") 和 `defSkinLevel` ("dskl")；
   - `finishFight` 结算战报中解析并注入 `atkSkinLevel` 与 `defSkinLevel`。
8. **军团星球大战 (`LegionHelper`)**：
   - `packageAirStarWarInfo`（批量星球占领者）：当 `visibleSkin > 0` 时补充 `skinLevel`；
   - `packageAirStarInfo`（单个星球占领者）：当 `visibleSkin > 0` 时补充 `skinLevel`。
9. **星际争霸系统 (`StarCraftFightHelper` & `StarCraftMemberMsgInfo`)**：
   - `StarCraftMemberMsgInfo` 补充 `skinLevel` 字段；
   - `getStarCraftMemberMsgInfo` 组装成员信息时，当 `skin > 0` 赋值 `skinLevel`。
10. **空港/运输机掠夺系统 (`PlayerAirPortHelper` & `AirPortBoxInfo` & `PlayerProcessImpl`)**：
    - `AirPortBoxInfo` 补充 `ownerSkinLevel` 和 `robSkinLevel` 字段；
    - `PlayerProcessImpl` 在玩家开始运输/抢夺时记录当前的 `ownerSkinLevel` / `robSkinLevel`；
    - `PlayerAirPortHelper.packageBoxInfo` 组装箱子信息时，当 `boxOwnerSkin > 0` 下发 `boxOwnerSkinLevel`，当 `boxRobSkin > 0` 下发 `boxRobSkinLevel`。
11. **虫洞战场实时单元 (`EnterSceneOperation` & `BattleUnit` & `AirEnterScene.BattleUnitInfo` & `OperationCreator`)**：
    - `BattleUnit` 与 `AirEnterScene.BattleUnitInfo` 补充 `skinLevel` 字段；
    - `OperationCreator` 创建 `EnterSceneOperation` 时传入玩家使用皮肤的等级；
    - `EnterSceneOperation.transferUnit2Proto` 协议转换时当 `skin > 0` 设置 `skinLevel`。
