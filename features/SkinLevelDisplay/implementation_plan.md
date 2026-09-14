# SkinLevelDisplay 自定义展示等级 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 增加客户端自主设置出战皮肤展示等级 `level` 的协议入参、合法性校验、存储持久化、展示等级替换最大等级、使用皮肤回包带 `level`、登录协议下发与 `use` 同层级的 `level`。

**Architecture:** 
新建专有协议请求类 `UseSkinMessage` 规范协议定义；在 `SkinData` 扩展 `usl` (Use Skin Level) 持久化字段（按规范简写）；在 `SkinHelper.useSkin` 增加 $1 \le level \le maxLevel$ 上限校验与老版本缺省兜底，放行已穿戴皮肤修改形象；`SkinHelper.getPlayerUseSkinLevel` 与 `getVisibleUseSkinLevel` 统一改为获取展示等级并做好防御截断与老数据兜底；在登录 `getSkinInfoOnLogin` 中同步下发展示等级；通过单元测试验证全流程闭环。

**Tech Stack:** Java 8, Spring Framework, FastJSON, Redis, JUnit 4, Gradle 7.6.4.

**Spec:** [06_design_contract.md](file:///D:/svn/server_new/.ai-workspace/specs/features/SkinLevelDisplay/06_design_contract.md)

## Global Constraints
- **代码规范**: 注释 @author 统一使用 `shuyongqiang`，协议字段遵循驼峰命名，杜绝下划线与大写。内部持久化存储字段按规范简写（如 `usl`）。
- **并发安全**: `SkinAction.useSkin` 必须保留 `@Command(value = PlayerOptionParam.USE_SKIN, playerLock = true)`。
- **老数据兼容**: 若 `usl <= 0`，底层读取方法必须安全兜底返回该皮肤当前最大养成等级，严禁下发 0 级异常形象。
- **协议兼容**: 客户端请求若未传 `level` 或传入 $\le 0$，自动回退取当前该皮肤的最大养成等级。
- **测试证据**: 声称完成前必须通过 `.\gradlew compileJava` 编译及全套单元测试 100% PASS。

---

### Task 1: 专有协议类定义与存储模型扩展 (DC-12, DC-14)

**Files:**
- Create: `src/com/joyfort/minigame/game/protocol/air/skin/UseSkinMessage.java`
- Modify: `src/com/joyfort/minigame/game/helper/air/skin/SkinData.java`
- Modify: `src/com/joyfort/minigame/game/helper/air/skin/SkinAction.java`

**Interfaces:**
- Produces: `UseSkinMessage` 类，包含 `public int id;` 与 `public int level;`
- Produces: `SkinData.getUsl()` 与 `SkinData.setUsl(int usl)`

- [x] **Step 1: 创建专有协议类 UseSkinMessage.java**
  在 `src/com/joyfort/minigame/game/protocol/air/skin/UseSkinMessage.java` 写入：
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

- [x] **Step 2: 扩展 SkinData.java 增加 usl 字段**
  在 `src/com/joyfort/minigame/game/helper/air/skin/SkinData.java` 增加：
  ```java
  /** 玩家正在使用的皮肤展示等级（0代表未指定或跟随最大等级），简写 usl 节省 Redis/Mongo 存储空间 */
  private int usl = 0;
  ```

- [x] **Step 3: 更新 SkinAction.java 解析 UseSkinMessage**
  在 `src/com/joyfort/minigame/game/helper/air/skin/SkinAction.java` 调整 `useSkin` 方法入参解析：
  ```java
  import com.joyfort.minigame.game.protocol.air.skin.UseSkinMessage;
  ...
  @Command(value = PlayerOptionParam.USE_SKIN, playerLock = true)
  public JSONObject useSkin(JSONObject request) {
      UseSkinMessage message = JSON.parseObject(request.toString(), UseSkinMessage.class);
      return SkinHelper.useSkin(message);
  }
  ```

- [x] **Step 4: 适配 SkinHelper.useSkin 方法签名并执行编译**
  将 `SkinHelper.useSkin(DailyMissionCompleteMessage message)` 调整为 `SkinHelper.useSkin(UseSkinMessage message)`。
  运行编译命令：
  `.\gradlew compileJava`
  预期输出：`BUILD SUCCESSFUL`

---

### Task 2: 使用皮肤业务校验、形象切换放行与登录下发 (DC-1, DC-13, DC-15)

**Files:**
- Modify: `src/com/joyfort/minigame/game/helper/air/skin/SkinHelper.java`

**Interfaces:**
- Consumes: `UseSkinMessage`, `SkinData.getUse_skin_level()`, `SkinData.setUse_skin_level()`
- Produces: `SkinHelper.useSkin(UseSkinMessage message)`
- Produces: `SkinHelper.getPlayerUseSkinLevel(Player player)` (返回生效展示等级)
- Produces: `SkinHelper.getVisibleUseSkinLevel(...)` (返回生效展示等级)
- Produces: `SkinHelper.getSkinInfoOnLogin(Player player)` (下发 `"level": showLevel`)

- [x] **Step 1: 实现 SkinHelper.useSkin 核心校验与放行逻辑**
  在 `SkinHelper.useSkin` 中严格落实契约 DC-13：
  1. `int id = message.getId();`
  2. `if (id < 0) return failResult(result, AirParam.ERROR_CODE_2006_参数错误);`
  3. 当 `id == 0`（卸下）：
     - 校验 `if (data.getUse_skin() <= 0) return failResult(result, AirParam.ERROR_CODE_30609_未穿戴皮肤);`
     - 重置 `data.setUse_skin(0); data.setUse_skin_level(0);`
     - 保存 `SkinDao.saveSkinData(player, data, false);`
     - 回包 `{"result": 1, "use": 0, "level": 0}`。
  4. 当 `id > 0`（穿戴/切形象）：
     - 校验配置 `xlsDef != null` 与拥有 `hasSkin(data, id)`；
     - 获取最大养成等级 `int maxLevel = getSkinLevel(data, id);`
     - 获取请求等级 `int reqLevel = message.getLevel();`
     - 计算目标等级：
       ```java
       int targetLevel;
       if (reqLevel > 0) {
           if (reqLevel > maxLevel || reqLevel < 1) {
               logger.warn("pid:{},展示等级level:{}超出最大养成等级:{}", player.getPlayerID(), reqLevel, maxLevel);
               return failResult(result, AirParam.ERROR_CODE_2006_参数错误);
           }
           targetLevel = reqLevel;
       } else {
           targetLevel = maxLevel;
       }
       ```
     - 校验重复操作（同皮肤改等级放行）：
       ```java
       if (data.getUse_skin() == id && data.getUse_skin_level() == targetLevel) {
           logger.warn("pid:{},已穿戴皮肤：{}且展示等级相同：{}，重复操作", player.getPlayerID(), id, targetLevel);
           return failResult(result, AirParam.ERROR_CODE_30610_皮肤已穿戴);
       }
       ```
     - 持久化更新：
       ```java
       data.setUse_skin(id);
       data.setUse_skin_level(targetLevel);
       SkinDao.saveSkinData(player, data, false);
       ```
     - 回包注入 `result.put("result", 1); result.put("use", id); result.put("level", targetLevel);`
     - TA 打点添加 `ta.put("skin_level", targetLevel);`

- [x] **Step 2: 改造 getPlayerUseSkinLevel 与 getVisibleUseSkinLevel 替换为展示等级**
  在 `SkinHelper.getPlayerUseSkinLevel` 与 `getVisibleUseSkinLevel` 中严格落实契约 DC-1：
  ```java
  int maxLevel = getSkinLevel(skinData, useSkin);
  int showLevel = skinData.getUse_skin_level();
  if (showLevel <= 0) {
      return maxLevel; // 老数据或未单独设置展示等级时，兜底返回最大养成等级
  }
  return Math.min(showLevel, maxLevel); // 防御性截断，不得超过实际最大等级
  ```

- [x] **Step 3: 改造 getSkinInfoOnLogin 登录协议下发展示等级**
  在 `SkinHelper.getSkinInfoOnLogin` 中严格落实契约 DC-15：
  ```java
  int useSkin = skinData.getUse_skin();
  info.put("use", useSkin);
  info.put("level", useSkin > 0 ? getPlayerUseSkinLevel(player) : 0);
  ```

- [x] **Step 4: 编译验证**
  运行：`.\gradlew compileJava`
  预期：`BUILD SUCCESSFUL`

---

### Task 3: 编写专项单元测试与全量回归 (TW-1 ~ TW-4, AC-1 ~ AC-6)

**Files:**
- Create: `src/test/game/TestSkinDisplayLevelSelection.java`
- Modify: `src/test/game/TestSkinLevelDisplay.java`

**Interfaces:**
- Consumes: `SkinAction`, `SkinHelper.useSkin`, `SkinHelper.getSkinInfoOnLogin`, `SkinHelper.getPlayerUseSkinLevel`
- Produces: 自动化回归测试报告与 `05_test_coverage.json`

- [x] **Step 1: 编写 TestSkinDisplayLevelSelection.java 覆盖核心用例**
  覆盖以下测试场景：
  1. **合法指定展示等级**：拥有 1001 皮肤等级 5，请求 `useSkin(1001, 3)`，断言回包 `level=3`，`SkinData.usl=3`，`getPlayerUseSkinLevel=3`；
  2. **超上限非法等级拦截**：请求 `useSkin(1001, 6)`，断言返回 `ERROR_CODE_2006_参数错误`，数据未变；
  3. **缺省等级向下兼容**：请求 `useSkin(1001, 0)`，断言回包 `level=5`（最大等级）；
  4. **已穿戴同皮肤切换展示等级放行**：已穿戴 1001 展示 3 级，请求 `useSkin(1001, 4)` 断言成功更新为 4 级；再次请求 `useSkin(1001, 4)` 断言拦截报错 `ERROR_CODE_30610_皮肤已穿戴`；
  5. **卸下皮肤**：请求 `useSkin(0, 0)`，断言 `use=0, level=0`；
  6. **老数据未设置展示等级兜底**：直接构造 `use_skin=1001, usl=0`，断言 `getPlayerUseSkinLevel` 兜底返回 5；
  7. **登录下发协议验证**：调用 `SkinHelper.getSkinInfoOnLogin`，断言 `skinInfo` 包含 `"level": 3`（与生效展示等级一致），未穿戴为 0。

- [x] **Step 2: 运行专项测试并确保通过**
  运行命令：
  `.\gradlew test --tests "test.game.TestSkinDisplayLevelSelection"`
  预期输出：`BUILD SUCCESSFUL (All Passed)`

- [x] **Step 3: 运行全量回归测试**
  运行命令：
  `.\gradlew test --tests "test.game.TestSkinDisplayLevelSelection" --tests "test.game.TestResourceRecycleShopLogic" --tests "test.game.TestRankListPlayerViewLogic"`
  预期输出：`BUILD SUCCESSFUL (100% Tests Passed)`

- [x] **Step 4: 更新 05_test_coverage.json 同步测试状态**
