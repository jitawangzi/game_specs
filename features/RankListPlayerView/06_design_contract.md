# RankListPlayerView — 设计契约

> 对应需求:`01_server_rules.md`。本设计覆盖 airRank / getTiTanRank 加 playerID+前3名皮肤,以及复用 getCurTeamPvpPlayerInfo 查看他人当前编队详情。

## 1. 整体架构

改动分三块,互不耦合:

| 块 | 改动点 | 服务端改动量 |
|---|---|---|
| A1 | `airRank` 加 playerID(全员)+ skin/skinLevel(前3名) | 改 PlayerProcessImpl:3465 循环 |
| A2 | `getTiTanRank`→`TitanBossHelper.getAllTitanRankInfo` 加 playerID(全员)+ skin/skinLevel(前3名) | 改 TitanBossHelper:90 循环 |
| B  | 查看他人数据复用 getCurTeamPvpPlayerInfo | **零改动**(协议已存在,前端直发) |
| C  | 工会成员列表 | **零改动**(id 字段保持现状) |

**不新建协议、不抽公共 Helper、不动 arenaPvpInfo、不动 getCurTeamPvpPlayerInfo、不动 getLegionMembersInfo。**

### 1.1 协议字段设计核对表(对应 proto-rules §3.6)

本次仅**新增对外下发字段**,不新增协议、不改请求结构。新增字段均为 scalar(整型/字符串),复用既有命名:

| 字段名 | 对外形态 | proto-rules 依据 | 复用既有关键字来源 | 备注 |
|---|---|---|---|---|
| `playerID` | scalar(加密字符串) | §3.1 业务结果 + §3.5 复用命名 + §7.1 增量扩展 | StageRankHelp:1320 `playerJS.put("playerID", uniquePlayerId)` | 排行榜全员下发;旧客户端忽略新字段不出错(§7 兼容) |
| `skin` | scalar(整型,≥0) | §3.1 业务结果 + §3.5 复用命名 + §7.1 增量扩展 | StageRankHelp:1342 `playerJS.put("skin", skin)` | 仅前3名下发;§3.2 只下发 ID 不塞配置 |
| `skinLevel` | scalar(整型,≥1) | §3.1 业务结果 + §3.5 复用命名 + §7.1 增量扩展 | StageRankHelp:1344 `playerJS.put("skinLevel", ...)` | 仅前3名且 `skin>0` 时下发;§3.4 非裸 Map(scalar) |

**§7.4 兼容性五问**:
1. 新增字段旧客户端能否忽略不出错?**是**,JSON 新增字段旧客户端解析时忽略,无破坏。
2. 是否复用既有关键字?**是**,三字段名与 StageRankHelp 完全一致。
3. 是否下发裸 Map?**否**,均为 scalar。
4. 是否塞配置表全量?**否**,skin 只下发当前使用皮肤 ID,不下发皮肤配置。
5. 是否新增协议/请求结构?**否**,仅扩展现有协议(airRank/getTiTanRank)的返回字段。

## 2. 设计契约(DC)

### DC-1 airRank 循环内加 playerID(全员)[覆盖 BR-1.1/BR-1.3, AC-1.1/AC-1.4]
- **位置**:`PlayerProcessImpl.airRank`(PlayerProcessImpl.java:3465 起,rank 项组装循环约 3580-3598)。
- **现状**:循环里已对每个 member 做 `element.split("_")` 得 `infos`,`infos[2]` 是 username;已调 `getPlayerIDFromUsername(infos[2])` 得真实 playerID(仅用于查头像 `multiAvatar`)。
- **改动**:在组装 `oneMember` 的循环内,**复用**已反解的真实 playerID,加密后下发:
  ```java
  String realPlayerId = getPlayerIDFromUsername(infos[2]);   // 循环内已有,提取复用
  oneMember.put("playerID", IdHideHelper.getUniqueIDByPlayerID(realPlayerId));
  ```
- **约束**:
  - playerID 对所有上榜玩家下发(含本人),全员加密 uniqueId。
  - **null 边界(关键)**:`getPlayerIDFromUsername`(PlayerHelper.java:3968)在 split 不成2段时返回 **null**(非空串);而 `IdHideHelper.getUniqueIDByPlayerID(null)` 返回 `"none"`(IdHideHelper:33-34),`"none"` 非合法加密串,前端拿去点查会解密失败。故**必须在加密前判 null**:
    ```java
    oneMember.put("playerID", realPlayerId == null ? "" : IdHideHelper.getUniqueIDByPlayerID(realPlayerId));
    ```
  - `infos.length <= 2` 的兜底分支(原 avatar 兜底为 "" 处)playerID 下发空串 `""`,与 avatar 兜底口径一致(避免前端读不到字段报错)。

### DC-2 airRank 前3名加 skin/skinLevel[覆盖 BR-2.1/BR-2.2/BR-2.4/BR-2.5, AC-1.2/AC-1.3]
- **位置**:同 DC-1 循环内,在 `i < 3` 条件下追加(参考 StageRankHelp:1342-1346):
  ```java
  if (i < 3) {
      int skin = SkinHelper.getVisibleUseSkin(player, realPlayerId);  // viewer=请求者player
      oneMember.put("skin", skin);
      if (skin > 0) {
          oneMember.put("skinLevel", SkinHelper.getVisibleUseSkinLevel(player, realPlayerId));
      }
  }
  ```
- **约束**:
  - `viewer` 必须用 `player`(airRank 方法体的请求者 Player 对象,已 `PlayerHelper.findPlayer` 取得),**不可**用被查看者。
  - `targetPlayerId` 必须用 `realPlayerId`(**真实** playerID),**不可**用加密后的 uniqueId(SkinHelper 内部按真实 playerID 查 SkinDao)。
  - **null 边界**:`realPlayerId == null` 时(见 DC-1)跳过 skin/skinLevel 下发(不下发即前端视为无皮肤),不调 SkinHelper。
  - `skin == 0` 时**不下发** `skinLevel`(与 StageRankHelp 一致)。
  - `skin`/`skinLevel` 字段名口径与 StageRankHelp 一致(字段名 `skin`、`skinLevel`,非 `skinId`)。

### DC-3 getTiTanRank 循环内加 playerID(全员)[覆盖 BR-1.2/BR-1.3, AC-2.1/AC-2.3]
- **位置**:`TitanBossHelper.getAllTitanRankInfo`(TitanBossHelper.java:90,rank 项组装循环 133-150)。
- **现状**:循环里 `element.split("_")` 得 `infos`,`infos[1]` 即被查看者**真实 playerID**(member 格式 `username_playerID_version_rankLevel_rankGroup_playerName[_division]`)。已用 `infos[1]` 查 `avatarInfoMap`。
- **改动**:在组装 `oneMember` 循环内追加:
  ```java
  if (infos.length > 1) {
      String realPlayerId = infos[1];   // 已是真实 playerID
      oneMember.put("playerID", IdHideHelper.getUniqueIDByPlayerID(realPlayerId));
  }
  ```
- **约束**:全员加密 uniqueId,含本人。`infos.length <= 1` 的兜底分支不下发 playerID。

### DC-4 getTiTanRank 前3名加 skin/skinLevel[覆盖 BR-2.1/BR-2.2/BR-2.3/BR-2.4/BR-2.5, AC-2.2/AC-2.3]
- **位置**:同 DC-3 循环内,`i < 3` 条件下追加,口径与 DC-2 完全一致:
  ```java
  if (i < 3 && infos.length > 1) {
      String realPlayerId = infos[1];
      int skin = SkinHelper.getVisibleUseSkin(player, realPlayerId);  // viewer=请求者player(getAllTitanRankInfo 入参)
      oneMember.put("skin", skin);
      if (skin > 0) {
          oneMember.put("skinLevel", SkinHelper.getVisibleUseSkinLevel(player, realPlayerId));
      }
  }
  ```
- **约束**:`getAllTitanRankInfo(Player player)` 的入参 `player` 就是请求者,直接作 viewer。`realPlayerId` 用 `infos[1]`(真实),不可用加密串。`infos[1]` 为空时跳过 skin 下发(同 DC-2 null 边界口径)。

### DC-5 查看他人数据复用 getCurTeamPvpPlayerInfo(零改动)[覆盖 BR-4.1/BR-4.2/BR-4.3, AC-4.1/AC-4.2/AC-4.3]
- **协议**:`CycleActivityAction.getCurTeamPvpPlayerInfo`(命令字 `GET_CUR_TEAM_PVP_PLAYER_INFO`),请求 `AirGetCurTeamPvpInfo.Request`(`playerID + gameID + targetPlayerID`)。
- **行为**:服务端 `CycleActivitySubHelper:607`(方法注释起 605)解密 `targetPlayerID`→`findPlayerByPlayerID`→`getPVPDevFormation(PVE_0)`→补 guildName。`PVE_0` 的 `defCurrTeamID=true` 取被查看者**当前编队**,无玩法开启校验。
- **前端用法**:排行榜前端拿 airRank/getTiTanRank 下发的加密 `playerID` 作为 `targetPlayerID` 直发;工会前端拿 `id`(本人真实/非本人加密)按本人与否发对应形态(与 getCurTeamPvpPlayerInfo 消息约定一致)。
- **本人点查分支说明(实现/QA 知悉)**:
  - **工会场景**(本人发真实 playerID):`CycleActivitySubHelper:617` 的 `targetPlayerID.equals(player.getPlayerID())` 为 true(真实ID比对),走"看自己"短路分支,`beSeePlayerLocked=true`,**不解密**。
  - **排行榜场景**(本人也发加密串):`:617` equals 为 false(加密串≠真实ID),走 else 解密分支(`:621`),`getPlayerIDByUniqueID(加密串)` 解密回真实ID→`findPlayerByPlayerID` 查到自己,`beSeePlayerLocked=false`。
  - 两条路径都能查到自己,但**锁行为不同**(true/false),此为既有协议既有行为,本次不改。
- **约束**:**不改** getCurTeamPvpPlayerInfo、**不改** arenaPvpInfo。设计文档须注明:点查返回的是被查看者**当前编队**实时数据,其 `power` 可能与排行榜历史最高战力不一致(见 01 EX-1),属合理业务语义。

### DC-6 工会成员列表零改动[覆盖 BR-3.1/BR-3.2, AC-3.1]
- `LegionHelper.getLegionMembersInfo` 的 `id` 字段(本人真实/非本人加密)保持现状,不加皮肤,不改实现。前端用此 `id` 作 `targetPlayerID` 发 getCurTeamPvpPlayerInfo。

## 3. 设计规则与风险(DR)

### DR-1 viewer 与 targetPlayerId 不可传错(高风险)
SkinHelper 两参签名 `(Player viewer, String targetPlayerId)`:
- `viewer` = 请求者(查看方),用于版本兼容过滤(老客户端查新皮肤返回 0);
- `targetPlayerId` = 被查看者**真实** playerID(用于查 SkinDao)。
**若把加密 uniqueId 当 targetPlayerId 传入,SkinDao 按 uniqueId 查 Redis `PLAYER_SKIN:uniqueId` 查不到,返回 0/空皮肤**。实现时必须确保传 `realPlayerId`(airRank 从 username 反解、TitanBoss 从 `infos[1]`)。

### DR-2 airRank 就地反解,不动 rankKey/Redis
airRank 的 rankKey 格式 `玩家名_等级_username` 与 Redis ZSet 读取逻辑**保持不变**,playerID 只在返回 JSON 组装时反解+加密。**禁止**为加 playerID 改造走 RedisRankHelper 体系(会动到上榜/下榜逻辑,风险高,超本次范围)。

### DR-3 前3名皮肤性能
前3名每人调 `SkinHelper.getVisibleUseSkin`+`getVisibleUseSkinLevel`,两个方法各自独立调用 `SkinDao.getSkinData`(`SkinHelper.java:195` 和 `:290` 各查一次),即每人前3名查 SkinDao **2 次**(Redis `PLAYER_SKIN:playerID`,Mongo 兜底)。与 StageRankHelp:1342-1345 既有模式一致(线上验证),仅 3 人共 6 次 SkinDao 访问,性能可接受。

### DR-4 getTiTanRank member 格式兼容
TitanBoss member 有新旧两版格式(6段/7段),但 playerID 都在 `infos[1]`(新旧一致),playerID 加密逻辑不受格式差异影响。`userName` 取值原有 `infos.length>5 ? infos[5] : infos[0]` 逻辑不动。

### DR-5 playerID 字段名一致性
排行榜新增字段名用 `playerID`(I大写 D大写),与 StageRankHelp:1320 `playerJS.put("playerID", uniquePlayerId)` 完全一致,与工会成员列表的 `id` 字段名不同(工会保持 `id` 不改)。前端需知:排行榜点查用 `playerID` 字段值,工会点查用 `id` 字段值,两者都作 `targetPlayerID` 发 getCurTeamPvpPlayerInfo。

## 4. 测试/工作流约定(TW)

### TW-1 路径 A(JUnit)验证
- 对 airRank / getAllTitanRankInfo 写/补 JUnit,断言:每个 rank 项含 `playerID`(非空加密串);前3名含 `skin`、`skin>0` 时含 `skinLevel`;第4名起无 skin/skinLevel;原字段不丢。
- Mock SkinDao / AvatarHelper 返回固定值,断言字段值正确。

### TW-2 路径 B(JSP 业务验证,按需)
- 若需端到端验证:JSP/GM 构造上榜玩家(含/不含皮肤、本人/他人),调 airRank/getTiTanRank 查看返回 JSON,再用返回的 playerID 发 getCurTeamPvpPlayerInfo 验证点查链路通。
- 性能可接受性观察:前3名皮肤查询耗时无明显劣化。

### TW-3 回归
- arenaPvpInfo / getCurTeamPvpPlayerInfo / opeanGuild 三个协议原有调用方行为不变(零改动回归)。
- 编译通过(`gradlew compileJava` exit 0)。

### TW-4 覆盖矩阵
- 见 `05_test_plan.md` + `05_test_coverage.json`(SyncCoverage 从 05 生成)。

## 5. 影响面

| 文件 | 改动类型 | 说明 |
|---|---|---|
| `src/com/joyfort/minigame/game/service/impl/PlayerProcessImpl.java` | 修改 | airRank 循环加 playerID + 前3名 skin/skinLevel(DC-1/DC-2) |
| `src/com/joyfort/minigame/game/helper/air/TitanBossHelper.java` | 修改 | getAllTitanRankInfo 循环加 playerID + 前3名 skin/skinLevel(DC-3/DC-4) |
| `CycleActivityAction` / `CycleActivitySubHelper` | 不改 | 复用 getCurTeamPvpPlayerInfo(DC-5) |
| `ArenaAction` / `ArenaHelper` | 不改 | arenaPvpInfo 保持原样 |
| `LegionHelper` | 不改 | getLegionMembersInfo 保持原样(DC-6) |

## 6. 触及的高危语义触发器(对应 T3 升档依据)

1. **协议字段变更**:airRank/getTiTanRank 下发结构新增 playerID/skin/skinLevel 字段(协议兼容性)。
2. **公共分发相关**:改动在排行榜公共组装循环,影响所有上榜玩家的返回。
3. **状态与存储读取**:SkinHelper 读 Redis `PLAYER_SKIN`+Mongo 兜底;airRank 读 Redis ZSet。
未触及:类型/枚举扩展、新老数据反序列化兼容、跨天重置、奖励发放、分布式锁。
