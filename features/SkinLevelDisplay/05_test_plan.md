# SkinLevelDisplay 测试计划

## 1. 测试策略与范围
覆盖 `SkinLevelDisplay` 功能涉及的 `SkinHelper` 核心方法以及 10 大外观展示场景。通过单元测试验证在有皮肤且可见时正确下发 `skinLevel`，在无皮肤或版本不可见时严格缺省 `skinLevel`，并验证老数据兼容与状态清理无脏数据残留。

## 2. 测试用例（TC）

### TC-01: SkinHelper 等级获取与兼容读取
<!-- meta: { "id": "TC-01", "title": "SkinHelper 等级获取与兼容读取", "covers": ["BR-1", "DC-1"], "priority": "P0" } -->
- **前置条件**：构造 `SkinData` 对象，分别设置包含 `slm: {1001: 3}`、仅包含 `skinList: [1002]`、空数据。
- **触发操作**：
  1. 调用 `SkinHelper.getSkinLevel(skinData, 1001)`；
  2. 调用 `SkinHelper.getSkinLevel(skinData, 1002)`；
  3. 调用 `SkinHelper.getSkinLevel(skinData, 9999)`；
  4. 调用 `SkinHelper.getSkinLevel(null, 1001)`。
- **断言预期**：
  1. 1001 等级返回 3；
  2. 1002 兜底返回 1；
  3. 未拥有 9999 返回 0；
  4. null 返回 0。

### TC-02: SkinHelper 可见性等级过滤
<!-- meta: { "id": "TC-02", "title": "SkinHelper 可见性等级过滤", "covers": ["BR-1", "DC-1"], "priority": "P0" } -->
- **前置条件**：构造支持与不支持某皮肤版本的内容版本字符串。
- **触发操作**：调用各重载版本的 `getVisibleUseSkinLevel`。
- **断言预期**：当 `getVisibleUseSkin(...) > 0` 时返回皮肤对应等级；当 `getVisibleUseSkin(...) <= 0` 时返回 0。

### TC-03: 通用与关卡冲榜排行榜皮肤等级展示
<!-- meta: { "id": "TC-03", "title": "排行榜前3名皮肤等级展示", "covers": ["BR-2", "DC-2"], "priority": "P1" } -->
- **前置条件**：排行榜前3名玩家分别设置穿戴皮肤（等级2）与未穿戴皮肤。
- **触发操作**：执行排行榜列表组装。
- **断言预期**：穿戴皮肤玩家 JSON 中包含 `"skin": skinId` 与 `"skinLevel": 2`；未穿戴皮肤玩家包含 `"skin": 0` 且不包含 `skinLevel` 键。

### TC-04: 竞技场排行榜皮肤等级展示
<!-- meta: { "id": "TC-04", "title": "竞技场排行榜前3名皮肤等级展示", "covers": ["BR-3", "DC-3"], "priority": "P1" } -->
- **前置条件**：竞技场前3名玩家分别设置穿戴皮肤与未穿戴。
- **触发操作**：调用 `ArenaHelper.getArenaRankList`。
- **断言预期**：有皮肤玩家下发 `skinLevel`，无皮肤玩家不下发 `skinLevel`。

### TC-05: 军团乱斗对手匹配与挑战列表皮肤等级展示
<!-- meta: { "id": "TC-05", "title": "军团乱斗对手匹配与挑战列表皮肤等级展示", "covers": ["BR-4", "DC-4"], "priority": "P1" } -->
- **前置条件**：初始化 `MeleePlayerMatch` 并设置出战皮肤与等级。
- **触发操作**：调用 `getMatchData` 组装返回数据。
- **断言预期**：`result` 中包含 `skin` 与 `skinLevel`；`challengePlayer` 中包含 `skin` 与 `skinLevel`。

### TC-06: 虫洞组队成员详情皮肤等级展示
<!-- meta: { "id": "TC-06", "title": "虫洞组队成员详情皮肤等级展示", "covers": ["BR-5", "DC-5"], "priority": "P1" } -->
- **前置条件**：玩家在队伍中穿戴皮肤。
- **触发操作**：调用 `WormholeTeamHelper.getTeamMemberInfo`（`detail = true`）。
- **断言预期**：`memberInfo` 中包含 `skinId` 与 `skinLevel`。

### TC-07: PVP 详情、双方战斗信息与战报结算皮肤等级
<!-- meta: { "id": "TC-07", "title": "PVP 详情与战斗双方及战报结算皮肤等级", "covers": ["BR-6", "DC-6"], "priority": "P1" } -->
- **前置条件**：双方玩家配置出战皮肤。
- **触发操作**：调用 `getPVPPlayerViewInfo`、`buildPvpFightInfo` 与 `finishFight` 组装。
- **断言预期**：`getPVPPlayerViewInfo` 包含 `skinId` 与 `skinLevel`；`buildPvpFightInfo` 包含 `askl` / `dskl`；`finishFight` 战报包含 `atkSkinLevel` / `defSkinLevel`。

### TC-08: 军团星球大战占领者皮肤等级展示
<!-- meta: { "id": "TC-08", "title": "军团星球大战占领者皮肤等级展示", "covers": ["BR-7", "DC-7"], "priority": "P1" } -->
- **前置条件**：星球占领者有皮肤数据。
- **触发操作**：调用 `packageAirStarWarInfo` 与 `packageAirStarInfo`。
- **断言预期**：JSON 中 `visibleSkin > 0` 时包含 `skinLevel`。

### TC-09: 星际争霸成员列表通信数据皮肤等级
<!-- meta: { "id": "TC-09", "title": "星际争霸成员列表通信数据皮肤等级", "covers": ["BR-8", "DC-8"], "priority": "P1" } -->
- **前置条件**：成员拥有出战皮肤。
- **触发操作**：调用 `StarCraftFightHelper.getStarCraftMemberMsgInfo`。
- **断言预期**：`StarCraftMemberMsgInfo.skinLevel` 正确赋值。

### TC-10: 空港运输与掠夺皮肤等级记录与展示
<!-- meta: { "id": "TC-10", "title": "空港运输与掠夺皮肤等级记录与展示", "covers": ["BR-9", "DC-9"], "priority": "P1" } -->
- **前置条件**：设置 `AirPortBoxInfo` 的 `ownerSkin` 与 `ownerSkinLevel`。
- **触发操作**：调用 `PlayerAirPortHelper.packageBoxInfo`。
- **断言预期**：JSON 包含 `boxOwnerSkin` 与 `boxOwnerSkinLevel`，当未穿戴时不下发等级。

### TC-11: 虫洞战场单元进入与协议序列化
<!-- meta: { "id": "TC-11", "title": "虫洞战场单元进入与协议序列化", "covers": ["BR-10", "DC-10"], "priority": "P1" } -->
- **前置条件**：构建 `EnterSceneOperation` 并传入 `useSkin` 与 `useSkinLevel`。
- **触发操作**：执行 `transferUnit2Proto`。
- **断言预期**：`AirEnterScene.BattleUnitInfo` 中 `skin` 与 `skinLevel` 正确设置。

### TC-12: 皮肤自定义展示等级设置、形象切换放行、老数据兜底与登录协议验证
<!-- meta: { "id": "TC-12", "title": "皮肤自定义展示等级设置、形象切换放行、老数据兜底与登录协议验证", "covers": ["BR-11", "BR-12", "BR-13", "BR-14", "BR-15", "AC-1", "AC-2", "AC-3", "AC-4", "AC-5", "AC-6", "EX-1", "EX-2", "EX-3", "DC-1", "DC-11", "DC-12", "DC-13", "DC-14", "DC-15", "DR-1", "DR-2", "DR-3", "TW-1", "TW-2", "TW-3", "TW-4"], "priority": "P0" } -->
- **前置条件**：构造包含多级皮肤配置与展示等级的 SkinData 与 UseSkinMessage。
- **触发操作**：运行 TestSkinDisplayLevelSelection 全部测试。
- **断言预期**：合法等级设置成功，超上限拦截，同皮肤不同等级放行，卸下重置，老数据兜底最大等级，登录协议下发与 use 同级 level。

