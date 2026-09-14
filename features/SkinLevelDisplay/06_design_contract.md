# SkinLevelDisplay 设计契约

## 1. 架构与设计概述
完善皮肤等级功能，支持客户端自主设置出战皮肤的形象展示等级（`level`）。新增专用请求协议类 `UseSkinMessage`，修改使用皮肤协议（`USE_SKIN`）入参，支持传入展示等级并进行严格的上限校验（不超过当前实际养成等级）；在穿戴同一皮肤但展示等级不同时放行更新；在 `SkinData` 中持久化记录当前展示等级；使用皮肤回包附带 `level`；登录协议下发的 `skinInfo` 中同步下发与 `use` 同层级的 `level`；底层 `SkinHelper.getPlayerUseSkinLevel` 与 `getVisibleUseSkinLevel` 返回该展示等级，使全服 10 大外观展示场景统一呈现该展示等级。

---

## 2. 协议字段设计核对表（依据 proto-rules.md §3.6）

| 协议 / 场景 | 字段名 | 类型 | 说明 | 只下发ID(§3.2) | 命名复用(§3.5) | 增量兼容(§7) |
|---|---|---|---|---|---|---|
| 使用皮肤请求入参 (`USE_SKIN`) | `level` | `int` | 客户端期望展示的皮肤等级 | 是（纯数值） | 是（标准小驼峰） | 可选参数，<=0 自动兜底最大等级 |
| 使用皮肤响应回包 (`USE_SKIN`) | `level` | `int` | 当前生效的展示等级 | 是（纯数值） | 是（标准小驼峰） | 穿戴返回 targetLevel，卸下返回 0 |
| 登录下发 `skinInfo` | `level` | `int` | 当前出战皮肤生效展示等级 | 是（纯数值） | 是（与 `use` 对齐） | 未穿戴为 0，穿戴为展示等级 |
| 1. 通用排行榜前3名 | `skinLevel` | `int` | 皮肤展示等级（>= 1） | 是（纯数值等级） | 是（标准驼峰） | 仅在 `skin > 0` 时下发 |
| 2. 关卡冲榜前3名 | `skinLevel` | `int` | 皮肤展示等级（>= 1） | 是（纯数值等级） | 是（标准驼峰） | 仅在 `skin > 0` 时下发 |
| 3. 竞技场排行榜前3名 | `skinLevel` | `int` | 皮肤展示等级（>= 1） | 是（纯数值等级） | 是（标准驼峰） | 仅在 `skin > 0` 时下发 |
| 4. 军团乱斗对手匹配数据 | `skinLevel` | `int` | 皮肤展示等级（>= 1） | 是（纯数值等级） | 是（标准驼峰） | 仅在 `skin > 0` 时下发 |
| 4. 军团乱斗挑战对象列表 | `skinLevel` | `int` | 皮肤展示等级（>= 1） | 是（纯数值等级） | 是（标准驼峰） | 仅在 `skin > 0` 时下发 |
| 4. 军团乱斗PVP攻击方覆盖 | `askl` / `atkSkinLevel` | `int` | 攻击方皮肤等级短名/全名 | 是（纯数值等级） | 是（对齐 `ask`/`atkSkin`） | 仅在 `skin > 0` 时下发 |
| 5. 虫洞组队成员详情 | `skinLevel` | `int` | 皮肤展示等级（>= 1） | 是（纯数值等级） | 是（标准驼峰） | 仅在 `skinId > 0` 时下发 |
| 6. 查看玩家PVP详情 | `skinLevel` | `int` | 皮肤展示等级（>= 1） | 是（纯数值等级） | 是（标准驼峰） | 仅在 `skin > 0` 时下发 |
| 6. PVP双方展示信息 | `askl` / `dskl` | `int` | 攻/守双方皮肤等级短名 | 是（纯数值等级） | 是（对齐 `ask`/`dsk`） | 仅在 `skin > 0` 时下发 |
| 6. PVP结算战报详情 | `atkSkinLevel` / `defSkinLevel` | `int` | 攻/守双方皮肤等级 | 是（纯数值等级） | 是（对齐 `atkSkin`/`defSkin`） | 仅在存在短名时回填 |
| 7. 星球大战批量/单个星球 | `skinLevel` | `int` | 星球占领者皮肤等级 | 是（纯数值等级） | 是（标准驼峰） | 仅在 `visibleSkin > 0` 时下发 |
| 8. 星际争霸成员列表通信 | `skinLevel` | `int` | 成员皮肤等级 | 是（纯数值等级） | 是（标准驼峰） | 仅在 `skin > 0` 时下发 |
| 9. 空港宝箱拥有者/抢劫者 | `boxOwnerSkinLevel` / `boxRobSkinLevel` | `int` | 运输者/掠夺者皮肤等级 | 是（纯数值等级） | 是（对齐 `boxOwnerSkin`） | 仅在对应 `Skin > 0` 时下发 |
| 10. 虫洞战场实时单元协议 | `skinLevel` | `int` | 战场单元皮肤等级 | 是（纯数值等级） | 是（标准驼峰） | 仅在 `skin > 0` 时下发 |

---

## 3. 设计契约条款（DC）

### DC-1：SkinHelper 等级获取与展示等级兜底契约（对应 BR-1, EX-1, EX-2, AC-4）
- 文件：`src/com/joyfort/minigame/game/helper/air/skin/SkinHelper.java`
- `getSkinLevel(SkinData skinData, int skinId)`：保持既有逻辑，返回该皮肤在 `slm` 中的最大养成等级（或 `skinList` 兜底 1 级）；
- `getPlayerUseSkinLevel(Player player)`：
  ```java
  public static int getPlayerUseSkinLevel(Player player) {
      if (!isOpen(player)) {
          return 0;
      }
      SkinData skinData = SkinDao.getSkinData(player);
      if (skinData == null || skinData.getUse_skin() <= 0) {
          return 0;
      }
      int maxLevel = getSkinLevel(skinData, skinData.getUse_skin());
      int showLevel = skinData.getUse_skin_level();
      if (showLevel <= 0) {
          return maxLevel; // 老数据或未单独设置展示等级时，兜底返回最大养成等级
      }
      return Math.min(showLevel, maxLevel); // 防御性截断，不得超过实际最大等级
  }
  ```
- `getVisibleUseSkinLevel(String viewerContentVersion, SkinData skinData)`：
  ```java
  public static int getVisibleUseSkinLevel(String viewerContentVersion, SkinData skinData) {
      if (skinData == null) {
          return 0;
      }
      int useSkin = skinData.getUse_skin();
      int visibleSkin = getVisibleUseSkin(viewerContentVersion, useSkin);
      if (visibleSkin <= 0) {
          return 0;
      }
      int maxLevel = getSkinLevel(skinData, useSkin);
      int showLevel = skinData.getUse_skin_level();
      if (showLevel <= 0) {
          return maxLevel;
      }
      return Math.min(showLevel, maxLevel);
  }
  ```
- `getVisibleUseSkinLevel` 其余重载方法统一内部调用上述重载或直接返回可见展示等级。

---

### DC-2 ~ DC-11：全服 10 大外观展示场景契约保持（对应 BR-2 ~ BR-10）
- **DC-2 通用排行榜**（`RankBaseHelp.java`）：`calRankTopList` 中前 3 名当 `skin > 0` 时下发 `skinLevel`；
- **DC-3 关卡冲榜**（`StageRankHelp.java`）：`calRankTopList` 中前 3 名当 `skin > 0` 时下发 `skinLevel`；
- **DC-4 竞技场**（`ArenaHelper.java`）：`getArenaRankList` 中前 3 名当 `skin > 0` 时下发 `skinLevel`；
- **DC-5 军团乱斗**（`MeleeBattleHelper.java` & `MeleePlayerMatch.java`）：`getMatchData` 及战报下发 `skinLevel` / `askl`；
- **DC-6 虫洞组队**（`WormholeTeamHelper.java`）：`getTeamMemberInfo` 队员信息下发 `skinLevel`；
- **DC-7 PVP 战斗与战报**（`PVPFightHelper.java` & `SimpleNameHelper.java`）：`buildPvpFightInfo` 与战报下发 `askl`/`dskl` 与 `atkSkinLevel`/`defSkinLevel`；
- **DC-8 军团星球大战**（`LegionHelper.java`）：`packageAirStarWarInfo` 与 `packageAirStarInfo` 下发 `skinLevel`；
- **DC-9 星际争霸**（`StarCraftFightHelper.java` & `StarCraftMemberMsgInfo.java`）：`getStarCraftMemberMsgInfo` 赋值 `skinLevel`；
- **DC-10 空港系统**（`PlayerAirPortHelper.java` & `AirPortBoxInfo.java`）：`packageBoxInfo` 下发 `boxOwnerSkinLevel` 与 `boxRobSkinLevel`；
- **DC-11 虫洞实时战场单元**（`EnterSceneOperation.java` & `BattleUnit.java`）：`transferUnit2Proto` 赋值 `skinLevel`。
上述 10 大场景既有实现的下发字段名与组装逻辑完全保持不变，通过底层 `SkinHelper.getPlayerUseSkinLevel` 和 `getVisibleUseSkinLevel` 自动无缝体现新的展示等级。

---

### DC-12：专用协议类规范定义（对应 BR-11, AC-1）
- 新建专用协议文件：`src/com/joyfort/minigame/game/protocol/air/skin/UseSkinMessage.java`
  - 彻底规避借用不相干协议（如 `DailyMissionCompleteMessage`）的分层混乱缺陷：
  ```java
  package com.joyfort.minigame.game.protocol.air.skin;

  import com.joyfort.minigame.game.protocol.AbstractMessage;
  import lombok.Getter;
  import lombok.Setter;

  import java.io.Serializable;

  /**
   * 使用/设置皮肤展示等级请求协议
   *
   * @author shuyongqiang
   */
  @Getter
  @Setter
  public class UseSkinMessage extends AbstractMessage implements Serializable {
      private static final long serialVersionUID = 1L;
      public String playerID;
      public String gameID;
      public int id;    // 皮肤ID（0代表卸下）
      public int level; // 皮肤展示等级（可选，<=0 自动回退最大养成等级）
  }
  ```
- 文件：`src/com/joyfort/minigame/game/helper/air/skin/SkinAction.java`
  ```java
  @Command(value = PlayerOptionParam.USE_SKIN, playerLock = true)
  public JSONObject useSkin(JSONObject request) {
      UseSkinMessage message = JSON.parseObject(request.toString(), UseSkinMessage.class);
      return SkinHelper.useSkin(message);
  }
  ```

---

### DC-13：使用皮肤业务逻辑与放行契约（对应 BR-11, BR-12, BR-14, EX-3, AC-1, AC-2）
- 文件：`src/com/joyfort/minigame/game/helper/air/skin/SkinHelper.java` 中的 `useSkin(UseSkinMessage message)` 方法：
  ```java
  public static JSONObject useSkin(UseSkinMessage message) {
      JSONObject result = new JSONObject();
      ProcessData processData = ProcessHelper.MessageCommonCheck(result, message, message.getPlayerID(), message.getGameID(), logger);
      if (!processData.getFlag()) {
          return result;
      }
      Player player = processData.getPlayer();
      try {
          if (!isOpen(player)) {
              logger.warn("pid:{},版本低不符合，不能请求该信息", player.getPlayerID());
              return failResult(result, AirParam.ERROR_CODE_30001_功能未开启);
          }
          int id = message.getId();
          if (id < 0) {
              logger.warn("pid:{},id:{}参数错误", player.getPlayerID(), id);
              return failResult(result, AirParam.ERROR_CODE_2006_参数错误);
          }
          SkinData data = SkinDao.getSkinData(player);
          if (id == 0) {
              if (data.getUse_skin() <= 0) {
                  logger.warn("pid:{},未穿戴皮肤，无需卸下", player.getPlayerID());
                  return failResult(result, AirParam.ERROR_CODE_30609_未穿戴皮肤);
              }
              data.setUse_skin(0);
              data.setUse_skin_level(0);
              SkinDao.saveSkinData(player, data, false);
              result.put("result", 1);
              result.put("use", 0);
              result.put("level", 0);
              return result;
          } else {
              XLSTransmogDef xlsDef = getSkinDef(player, id);
              if (xlsDef == null) {
                  logger.warn("pid:{},id:{}皮肤配置不存在", player.getPlayerID(), id);
                  return failResult(result, AirParam.ERROR_CODE_30600_皮肤配置不存在);
              }
              if (!hasSkin(data, id)) {
                  logger.warn("pid:{},玩家没有获得id:{}的皮肤", player.getPlayerID(), id);
                  return failResult(result, AirParam.ERROR_CODE_30607_皮肤未激活);
              }
              int maxLevel = getSkinLevel(data, id);
              int reqLevel = message.getLevel();
              int targetLevel;
              if (reqLevel > 0) {
                  if (reqLevel > maxLevel || reqLevel < 1) {
                      logger.warn("pid:{},展示等级level:{}超出最大养成等级:{}", player.getPlayerID(), reqLevel, maxLevel);
                      return failResult(result, AirParam.ERROR_CODE_2006_参数错误);
                  }
                  targetLevel = reqLevel;
              } else {
                  targetLevel = maxLevel; // 老客户端或未指定时默认使用最大等级
              }
              // 已穿戴放行机制：仅当穿戴同一皮肤且展示等级也完全一致时才判定重复操作
              if (data.getUse_skin() == id && data.getUse_skin_level() == targetLevel) {
                  logger.warn("pid:{},已穿戴皮肤：{}且展示等级相同：{}，重复操作", player.getPlayerID(), id, targetLevel);
                  return failResult(result, AirParam.ERROR_CODE_30610_皮肤已穿戴);
              }
              data.setUse_skin(id);
              data.setUse_skin_level(targetLevel);
              SkinDao.saveSkinData(player, data, false);
              result.put("result", 1);
              result.put("use", id);
              result.put("level", targetLevel);

              // TA 打点
              JSONObject ta = PlayerHelper.packagePlayerEventByTA(player);
              ta.put("fighter_id", DevelopFormationNewHelper.getCurrTeamFighterID(player));
              ta.put("skin", id);
              ta.put("skin_level", targetLevel);
              ThinkingDataUtils.trackFlyEvent(TAEventParam.S_USE_SKIN, player.getPlayerID(), ta);
              return result;
          }
      } catch (Exception e) {
          ExceptionHelper.serverExceptionMonitor("useSkin");
          logger.error("使用皮肤异常, pid:{}, ex: ", message.getPlayerID(), e);
          result.put("STATE", "fail");
          result.put("code", AirParam.ERROR_CODE_SERVER_ERROR_5001_服务器响应错误);
          ThinkingDataUtilsByServerException.sendException(e, "使用皮肤异常(useSkin)");
      }
      return result;
  }
  ```

---

### DC-14：数据持久化模型契约（对应 BR-13）
- 文件：`src/com/joyfort/minigame/game/helper/air/skin/SkinData.java`
  - 新增字段：
    ```java
    /** 玩家正在使用的皮肤展示等级（0代表未指定或跟随最大等级），简写 usl 节省 Redis/Mongo 存储空间 */
    private int usl = 0;
    ```
  - 支持 Lombok `@Getter @Setter`，自动参与序列化与反序列化。

---

### DC-15：登录协议下发展示等级契约（对应 BR-15, AC-3）
- 文件：`src/com/joyfort/minigame/game/helper/air/skin/SkinHelper.java` 中的 `getSkinInfoOnLogin(Player player)`：
  ```java
  public static JSONObject getSkinInfoOnLogin(Player player){
      SkinData skinData = SkinDao.getSkinData(player);
      JSONObject info = new JSONObject();
      int useSkin = skinData.getUse_skin();
      info.put("use", useSkin);//正在使用的皮肤（-1代表未上阵任何皮肤）
      info.put("level", useSkin > 0 ? getPlayerUseSkinLevel(player) : 0);//当前使用的展示等级
      if (useNewLoginProtocol(player)) {
          JSONArray skins = new JSONArray();
          for (Map.Entry<Integer, Integer> entry : skinData.getSlm().entrySet()) {
              JSONObject skin = new JSONObject();
              skin.put("id", entry.getKey());
              skin.put("lv", entry.getValue());
              skins.add(skin);
          }
          info.put("skins", skins);
      } else {
          info.put("skins", skinData.getSkinList());
      }
      info.put("achievementIds", skinData.getAids());
      info.put("hideSkins", getNeedHideSkins(player.getContentVersion()));
      return info;
  }
  ```

---

## 4. 风险与质量防御契约（DR）

### DR-1：兼容风险与防御（老客户端与历史数据）
- **老客户端不传 `level`**：新旧客户端混跑期间，老客户端请求包中无 `level` 字段，`UseSkinMessage.level` 默认为 0。服务端在 `reqLevel <= 0` 时自动取该皮肤的实际最大养成等级 `maxLevel`，实现 100% 平滑兼容；
- **历史老数据 `usl == 0`**：历史数据未设置过展示等级，底层计算方法（`getPlayerUseSkinLevel` 与 `getVisibleUseSkinLevel`）检测到 `usl <= 0` 时，自动兜底返回最大养成等级 `maxLevel`，绝不下发 0 级异常形象；
- **越界非法篡改防御**：若客户端恶意或异常传入大于实际拥有的等级（`reqLevel > maxLevel`）或小于 1 的值，服务端严格拦截并返回参数错误码，禁止超前展示未解锁外观。

### DR-2：并发与状态一致性
- `SkinAction.useSkin` 显式标注 `@Command(..., playerLock = true)`，同玩家请求由框架严格串行化，杜绝并发穿戴与状态竞态；
- `SkinDao.saveSkinData(player, data, false)` 立即更新 Redis 缓存并加入定时落地 Mongo，保证内存与分布式缓存强一致。

### DR-3：协议增量字段扩展安全性
- 登录协议 `skinInfo` 与使用皮肤回包均是在既有 JSON 结构中增量增加 `"level"` 字段，完全符合键值对自描述协议规则，对仅读取既有字段的老客户端零负面影响。

---

## 5. 测试性契约与边界造数手段（TW）

### TW-1：老数据兼容与兜底造数（对应 AC-4, EX-2）
- 造数场景：构造 `SkinData` 包含皮肤 1001，在 `slm` 中配置等级为 5，但 `usl` 设为 0（模拟历史老数据）；
- 验证手段：调用 `SkinHelper.getPlayerUseSkinLevel` 与 `getVisibleUseSkinLevel`，断言返回值为 5 而非 0。

### TW-2：等级越界拦截与合法设置测试（对应 AC-1, EX-3）
- 造数场景：玩家拥有 1001 皮肤最高等级为 3；
- 验证手段：
  - 发起 `useSkin(1001, 4)`：断言拦截失败，返回 `ERROR_CODE_2006_参数错误`，数据未被篡改；
  - 发起 `useSkin(1001, 2)`：断言成功，回包 `{"result": 1, "use": 1001, "level": 2}`，且 `data.getUsl()` 更新为 2；
  - 发起 `useSkin(1001, 0)`：断言成功，自动取最大等级，回包 `{"result": 1, "use": 1001, "level": 3}`。

### TW-3：已穿戴皮肤修改等级放行与重复操作校验（对应 AC-2）
- 造数场景：玩家已穿戴 1001 皮肤且展示等级为 2；
- 验证手段：
  - 发起 `useSkin(1001, 3)`（切换形象）：断言成功更新，回包 `"level": 3`；
  - 再次发起 `useSkin(1001, 3)`（完全相同）：断言拦截报错 `ERROR_CODE_30610_皮肤已穿戴`。

### TW-4：登录下发与全服 10 大场景端到端验证（对应 AC-3, AC-4）
- 验证手段：
  - 调用 `SkinHelper.getSkinInfoOnLogin`，断言 `"skinInfo"` 中包含 `"level": 3`（与当前展示等级完全一致）；
  - 验证排行榜 `RankBaseHelp`、竞技场 `ArenaHelper`、PVP `PVPFightHelper` 下发的 `skinLevel` 严格体现自主设置的 3 级而非最大 5 级。
