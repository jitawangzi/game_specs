# ResourceRecycle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Per CLAUDE.md, this project mandates subagent-driven-development (not executing-plans); each Task must pass dual internal review (`implementation-auditor` + `logic-auditor`), then final `requesting-code-review`.

**Goal:** Wire up 4 permanent "resource recycle" shops (shop_exchange type 10/11/12/13) — list, buy, status bit, function-unlock gating, lifetime-limit persistence, delete-player cleanup — without touching existing cycle-shop logic.

**Architecture:** New sibling helper `ResourceRecycleShopHelper` + new `ResourceRecycleShopAction` (permanent shops, not cycle-activity-bound). Reuses `DailyShopDao`/`AirShopStock`/`CommonShopEntry` persistence with a fixed lifetime uid; reuses `XLSShopExchange.isUnlimitedBuyLimit()` for type 10/12 unlimited. Pure-increment changes to `FunctionIndex`, `PlayerOptionParam`, `AirGetShopListStatus.ShopStatusEnum`, `CommonShopHelper`, `DailyShopDao.deleteCommonShop`.

**Tech Stack:** Java 8, Spring, Action-Help-Mongo/Redis, fastjson, JUnit 4 + Spring Test (path A), JSP/Tomcat (path B).

## Global Constraints

- Java 8; no static imports (use `AirParam.XXX` / `FunctionIndex.XXX` explicit references).
- Static data via `ServerEntrance.getXlsDataManager().getXLSShopExchangeByType/ById(..., player.getContentVersion())`.
- Redis keys via existing `PlayerHelper.getShopStockKey(playerID, shopType)` — no new keys.
- Time via `DateUtil`; no `System.currentTimeMillis()`.
- Non-`@Override` methods need JavaDoc; 修改他人既有代码须在注释中加作者名与修改原因.
- 错误码复用 `AirParam` 通用码：30001/40203/2006/40200/2001/9001/30008/5001.
- Production-code edits require an active SUPERPOWERS owner (pre-edit guard hook).
- SVN is delivery truth; local Git for isolation/checkpoints only.

**Verified signatures (do not re-guess):**
- `ItemHelper.isEnough(Player, BaseResInfo)` L558; `costOneBaseRes(Player, BaseResInfo, TAOperationType, boolean...)` L2335; `addReward(Player, List<BaseResInfo>, AirCommonRewardsMessage, TAOperationType)` L6241 returns `OverflowData`; `getNoRandomRes(List<BaseResInfo>, Player)` L3205 returns `List<BaseResInfo>`; `countNeedBlankSize(List<BaseResInfo>, Player)` L5975; `isBagOverflow(Player, int)` L5930; `getItemCount(Player, BaseResInfo)` L5939.
- `AirCommonRewardsMessage` getters (Lombok @Getter/@Setter): `getCollected_equip_comps()` / `getCollected_items()` / `getCollected_gem_comps()` / `getCollected_fighters()` / `getCollected_ms_equips()`.
- `DropHelper.dropBaseResInfo(JSONArray, String contentVersion)` returns `List<BaseResInfo>`.
- `DailyShopDao.getCommonShop(Player, int shopType, String uid)` L148 / `saveCommonShop(Player, int, AirShopStock)` L169 / `deleteCommonShop(Player)` L195.
- `AirShopStock`: `getUid()` / `getBuyShopItems()` (Map<Integer,Integer>) / `getLastToDB()` / `setLastToDB(int)`.
- `ResultInfo` (`shop.ActivityShop`): `setShopStock` / `setCost(BaseResInfo)` / `setCostNum(int)` / `setRemainNum(int)` / `getRemainNum()` / `getCost()`.
- `ProcessHelper.MessageCommonCheck(JSONObject result, AirCommonMessage req, String playerID, String gameID, Logger)` returns `ProcessData` (`getFlag()`, `getPlayer()`).

**Spec refs:** `01_server_rules.md` (BR-1~BR-7, EX-1/EX-2, AC-1~AC-11); `06_design_contract.md` (DC-1~DC-8, DR-1~DR-7, TW-1/TW-2).

---

## File Structure

**Create:**
- `src/com/joyfort/minigame/game/protocol/air/shop/AirGetResourceRecycleShopItems.java` — list request/response
- `src/com/joyfort/minigame/game/protocol/air/shop/AirPurchaseResourceRecycleShopItem.java` — buy request/response
- `src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopHelper.java` — core business
- `src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopAction.java` — `@Action` `@Command` entry
- `src/test/game/TestResourceRecycleShopLogic.java` — path-A JUnit
- `WebRoot/air/ai_resource_recycle_auto_verify.jsp` — path-B business closed-loop

**Modify:**
- `src/com/joyfort/minigame/game/function/FunctionIndex.java` — add `RESOURCE_RECYCLE_SHOP(60,...)`
- `src/com/joyfort/minigame/param/PlayerOptionParam.java` — add 2 command constants
- `src/com/joyfort/minigame/game/protocol/air/shop/AirGetShopListStatus.java` — add `RecycleShop(11)` enum
- `src/com/joyfort/minigame/game/helper/air/shop/CommonShopHelper.java` — add `case RecycleShop`
- `src/com/joyfort/minigame/game/helper/air/shop/dao/DailyShopDao.java` — extend `deleteCommonShop` array

---

### Task 1: FunctionIndex + command constants + status enum (pure increment scaffolding)

**Files:**
- Modify: `src/com/joyfort/minigame/game/function/FunctionIndex.java` (after L74 `DEEP_SPACE_TREASURE`)
- Modify: `src/com/joyfort/minigame/param/PlayerOptionParam.java` (after L604 `GET_SHOP_LIST_STATUS`)
- Modify: `src/com/joyfort/minigame/game/protocol/air/shop/AirGetShopListStatus.java` (enum, after L56 `DeepSpaceTreasure(10),`)
- Test: `src/test/game/TestResourceRecycleShopLogic.java` (new)

**Interfaces:**
- Produces: `FunctionIndex.RESOURCE_RECYCLE_SHOP` (index 60); `PlayerOptionParam.GET_SHOP_EXCHANGE_ITEMS` / `PURCHASE_SHOP_EXCHANGE_ITEM` (String); `AirGetShopListStatus.ShopStatusEnum.RecycleShop` (index 11).

- [ ] **Step 1: Write the failing test**

Create `src/test/game/TestResourceRecycleShopLogic.java`:
```java
package test.game;

import com.joyfort.minigame.game.function.FunctionIndex;
import com.joyfort.minigame.game.protocol.air.shop.AirGetShopListStatus;
import com.joyfort.minigame.param.PlayerOptionParam;
import org.junit.Test;
import static org.junit.Assert.*;

public class TestResourceRecycleShopLogic {
    @Test
    public void testConstantsDefined() {
        assertEquals(60, FunctionIndex.RESOURCE_RECYCLE_SHOP.getIndex());
        assertEquals("GET_SHOP_EXCHANGE_ITEMS", PlayerOptionParam.GET_SHOP_EXCHANGE_ITEMS);
        assertEquals("PURCHASE_SHOP_EXCHANGE_ITEM", PlayerOptionParam.PURCHASE_SHOP_EXCHANGE_ITEM);
    }
    @Test
    public void testRecycleShopEnumIndex() {
        assertEquals(9, AirGetShopListStatus.ShopStatusEnum.RecycleShop.getIndex());
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `.\gradlew test --tests "test.game.TestResourceRecycleShopLogic"`
Expected: COMPILE FAIL — symbols not defined.

- [ ] **Step 3: Add FunctionIndex enum entry**

In `FunctionIndex.java`, after `DEEP_SPACE_TREASURE(59, "DEEP_SPACE_TREASURE", "1.7.830", "2026.1.140"),` (L74) add:
```java
    RESOURCE_RECYCLE_SHOP(60, "RESOURCE_RECYCLE_SHOP"),//资源回收商店 // Claude 2026-08 新增：对应 function_unlock.xlsx id=60
```
> Verify `function_unlock.xlsx` id=60 row's version columns. If a version门槛 is configured, switch to the four-arg form `(60, "RESOURCE_RECYCLE_SHOP", "<客户端版本>", "<内容版本>")` matching `DEEP_SPACE_TREASURE`'s pattern. Default two-arg if no version门槛.

- [ ] **Step 4: Add PlayerOptionParam constants**

In `PlayerOptionParam.java`, after `GET_SHOP_LIST_STATUS` (L604) add:
```java
	public static final String GET_SHOP_EXCHANGE_ITEMS = "GET_SHOP_EXCHANGE_ITEMS"; //获取资源回收商店列表
	public static final String PURCHASE_SHOP_EXCHANGE_ITEM = "PURCHASE_SHOP_EXCHANGE_ITEM"; //购买资源回收商店商品
```

- [ ] **Step 5: Add ShopStatusEnum entry**

In `AirGetShopListStatus.java`, after `DeepSpaceTreasure(10),` (L56) add:
```java
        /**
         * 资源回收商店
         */
        RecycleShop(11),
```

- [ ] **Step 6: Run test to verify it passes**

Run: `.\gradlew test --tests "test.game.TestResourceRecycleShopLogic"`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add src/com/joyfort/minigame/game/function/FunctionIndex.java src/com/joyfort/minigame/param/PlayerOptionParam.java src/com/joyfort/minigame/game/protocol/air/shop/AirGetShopListStatus.java src/test/game/TestResourceRecycleShopLogic.java
git commit -m "feat(recycle): add FunctionIndex 60, recycle shop commands, ShopStatusEnum.RecycleShop(11)"
```

---

### Task 2: Protocol message classes

**Files:**
- Create: `src/com/joyfort/minigame/game/protocol/air/shop/AirGetResourceRecycleShopItems.java`
- Create: `src/com/joyfort/minigame/game/protocol/air/shop/AirPurchaseResourceRecycleShopItem.java`

**Interfaces:**
- Produces: `AirGetResourceRecycleShopItems.Request{shopType}` / `.Response{itemInfoList(JSONArray), currency(JSONObject)}`; `AirPurchaseResourceRecycleShopItem.Request{goodsId,count,shopType}` / `.Response extends AirCommonRewardsMessage` (adds `remainNum`).

- [ ] **Step 1: Write list protocol class**

Create `AirGetResourceRecycleShopItems.java`:
```java
package com.joyfort.minigame.game.protocol.air.shop;

import com.alibaba.fastjson.JSONArray;
import com.alibaba.fastjson.JSONObject;
import com.joyfort.minigame.game.protocol.air.AirCommonMessage;
import lombok.Getter;
import lombok.Setter;

/**
 * 资源回收商店列表协议
 */
public class AirGetResourceRecycleShopItems {
    @Getter
    @Setter
    public static class Request extends AirCommonMessage {
        private int shopType; //商店类型 10/11/12/13
    }

    @Getter
    @Setter
    public static class Response {
        private JSONArray itemInfoList; //商品列表 [{id, stock}]，stock=-1 不限购
        private JSONObject currency; //货币余量 {costType: remainCount}
    }
}
```

- [ ] **Step 2: Write buy protocol class**

Create `AirPurchaseResourceRecycleShopItem.java`:
```java
package com.joyfort.minigame.game.protocol.air.shop;

import com.joyfort.minigame.game.protocol.air.AirCommonMessage;
import com.joyfort.minigame.game.protocol.air.AirCommonRewardsMessage;
import lombok.Getter;
import lombok.Setter;

/**
 * 购买资源回收商店商品协议
 */
public class AirPurchaseResourceRecycleShopItem {
    @Getter
    @Setter
    public static class Request extends AirCommonMessage {
        private int goodsId; //shop_exchange.xlsx id
        private int count;   //购买数量
        private int shopType; //10/11/12/13
    }

    @Getter
    @Setter
    public static class Response extends AirCommonRewardsMessage {
        private int remainNum; //消耗货币剩余数量
    }
}
```

- [ ] **Step 3: Compile**

Run: `.\gradlew compileJava`
Expected: BUILD SUCCESS.

- [ ] **Step 4: Commit**

```bash
git add src/com/joyfort/minigame/game/protocol/air/shop/AirGetResourceRecycleShopItems.java src/com/joyfort/minigame/game/protocol/air/shop/AirPurchaseResourceRecycleShopItem.java
git commit -m "feat(recycle): add list/buy protocol message classes"
```

---

### Task 3: ResourceRecycleShopHelper (core business)

**Files:**
- Create: `src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopHelper.java`
- Modify: `src/test/game/TestResourceRecycleShopLogic.java` (append logic test)

**Interfaces:**
- Consumes: `XLSShopExchange.isUnlimitedBuyLimit()`/`getBuy_limit()`/`getFunction_id()`/`getId()`/`expend`/`content`; `DailyShopDao.getCommonShop/saveCommonShop`; `DropHelper.dropBaseResInfo`; `ItemHelper.isEnough/costOneBaseRes/addReward/getNoRandomRes/getItemCount/isBagOverflow/countNeedBlankSize`; `FunctionHelper.checkFunctionWithVersion`; `FunctionIndex.getById`; `ResultInfo`.
- Produces: `ResourceRecycleShopHelper.isOpen(Player)`; `calShopItems(Player,int,JSONObject,JSONArray,JSONObject)`; `buyShopItem(Player,int,int,int,JSONObject,ResultInfo)`; `UID_LIFETIME`.

- [ ] **Step 1: Append failing logic test**

Append to `TestResourceRecycleShopLogic.java` (add import `com.joyfort.minigame.game.helper.air.shop.recycle.ResourceRecycleShopHelper;`):
```java
    @Test
    public void testUidLifetimeConstant() {
        assertEquals("RECYCLE", ResourceRecycleShopHelper.UID_LIFETIME);
    }
```

- [ ] **Step 2: Run test to verify it fails**

Run: `.\gradlew test --tests "test.game.TestResourceRecycleShopLogic"`
Expected: COMPILE FAIL — `ResourceRecycleShopHelper` not defined.

- [ ] **Step 3: Write the helper**

Create `src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopHelper.java`:
```java
package com.joyfort.minigame.game.helper.air.shop.recycle;

import com.alibaba.fastjson.JSONArray;
import com.alibaba.fastjson.JSONObject;
import com.joyfort.minigame.common.vo.xls.BaseResInfo;
import com.joyfort.minigame.common.vo.xls.XLSShopExchange;
import com.joyfort.minigame.game.ServerEntrance;
import com.joyfort.minigame.game.function.FunctionHelper;
import com.joyfort.minigame.game.function.FunctionIndex;
import com.joyfort.minigame.game.helper.air.DropHelper;
import com.joyfort.minigame.game.helper.air.ItemHelper;
import com.joyfort.minigame.game.helper.air.shop.ActivityShop.ResultInfo;
import com.joyfort.minigame.game.helper.air.shop.dao.DailyShopDao;
import com.joyfort.minigame.game.protocol.air.AirCommonRewardsMessage;
import com.joyfort.minigame.param.AirParam;
import com.joyfort.minigame.param.TAOperationType;
import com.joyfort.minigame.persist.mybatis.game.model.Player;
import com.joyfort.minigame.persist.mybatis.game.model.ext.air.AirShopStock;
import lombok.extern.slf4j.Slf4j;
import java.util.List;
import java.util.Map;

/**
 * 资源回收商店（常驻，非周期活动绑定）。shop_exchange.type 10/11/12/13。
 * type 10/12 buy_limit=-1 不限购；type 11/13 buy_limit>0 终身累计限购。
 * 本期无刷新；未来刷新换 uid 即重置。
 */
@Slf4j
public class ResourceRecycleShopHelper {

    /** 终身累计固定 uid（不随日期/轮次变化）。未来刷新换 uid 即清空已购。 */
    public static final String UID_LIFETIME = "RECYCLE";

    /**
     * 回收商店是否解锁（function_unlock id=60）。
     * @param player 玩家
     * @return true=已解锁
     */
    public static boolean isOpen(Player player) {
        return FunctionHelper.checkFunctionWithVersion(player, FunctionIndex.RESOURCE_RECYCLE_SHOP);
    }

    /**
     * 列表。不下发静态配置详情，仅下发 id + stock。
     * @param player 玩家
     * @param shopType 10/11/12/13
     * @param result 失败时写入 STATE/code
     * @param itemInfoList 输出商品列表
     * @param currency 输出货币余量
     * @return true=成功
     */
    public static boolean calShopItems(Player player, int shopType, JSONObject result,
                                       JSONArray itemInfoList, JSONObject currency) {
        if (!isOpen(player)) {
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_30001_功能未开启);
            return false;
        }
        List<XLSShopExchange> shops = ServerEntrance.getXlsDataManager()
                .getXLSShopExchangeByType(shopType, player.getContentVersion());
        if (shops == null || shops.isEmpty()) {
            log.warn("ResourceRecycleShopHelper::calShopItems 商品不存在, pid:{}, shopType:{}",
                    player.getPlayerID(), shopType);
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_40203_表不存在);
            return false;
        }
        AirShopStock stock = DailyShopDao.getCommonShop(player, shopType, UID_LIFETIME);
        if (!stock.getUid().equals(UID_LIFETIME)) {
            stock = new AirShopStock(UID_LIFETIME, player.getPlayerID());
            DailyShopDao.saveCommonShop(player, shopType, stock);
        }
        Map<Integer, Integer> buyItems = stock.getBuyShopItems();
        BaseResInfo cost = null;
        for (XLSShopExchange good : shops) {
            JSONObject itemInfo = new JSONObject();
            itemInfo.put("id", good.getId());
            int buyCount = buyItems.getOrDefault(good.getId(), 0);
            int stockNum = good.isUnlimitedBuyLimit() ? -1 : Math.max(0, good.buy_limit - buyCount);
            itemInfo.put("stock", stockNum);
            itemInfoList.add(itemInfo);
            if (cost == null) {
                cost = DropHelper.dropBaseResInfo(good.expend, player.getContentVersion()).get(0);
            }
        }
        if (cost != null) {
            currency.put(cost.getItemType() + "", ItemHelper.getItemCount(player, cost));
        }
        return true;
    }

    /**
     * 购买。回收商店不支持自选商品，selfSelect 忽略，奖励按 content 直接 drop。
     * @param player 玩家
     * @param goodsId shop_exchange.xlsx id
     * @param shopType 10/11/12/13
     * @param count 购买数量
     * @param result 失败时写入 STATE/code；成功时写入 collected_* 资源字段
     * @param resultInfo 透出 cost/costNum/remainNum/shopStock
     * @return true=成功
     */
    public static boolean buyShopItem(Player player, int goodsId, int shopType, int count,
                                      JSONObject result, ResultInfo resultInfo) {
        XLSShopExchange cfg = ServerEntrance.getXlsDataManager()
                .getXLSShopExchangeById(goodsId, player.getContentVersion());
        if (cfg == null) {
            log.warn("ResourceRecycleShopHelper::buyShopItem 商品不存在, pid:{}, goodsId:{}",
                    player.getPlayerID(), goodsId);
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_40203_表不存在);
            return false;
        }
        if (!cfg.isUnlimitedBuyLimit() && count > cfg.getBuy_limit()) {
            log.error("商店购买数量限制错误, pid:{}, goodsId:{}, count:{}", player.getPlayerID(), goodsId, count);
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_2006_参数错误);
            return false;
        }
        if (!isOpen(player)) {
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_30001_功能未开启);
            return false;
        }
        if (cfg.getFunction_id() > 0) {
            if (!FunctionHelper.checkFunctionWithVersion(player, FunctionIndex.getById(cfg.getFunction_id()))) {
                log.warn("ResourceRecycleShopHelper::buyShopItem 条件不足, pid:{}, functionId:{}, goodsId:{}",
                        player.getPlayerID(), cfg.function_id, goodsId);
                result.put("STATE", "fail");
                result.put("code", AirParam.ERROR_CODE_30008_不符合购买条件);
                return false;
            }
        }
        AirShopStock shopStock = DailyShopDao.getCommonShop(player, shopType, UID_LIFETIME);
        if (!shopStock.getUid().equals(UID_LIFETIME)) {
            shopStock = new AirShopStock(UID_LIFETIME, player.getPlayerID());
        }
        resultInfo.setShopStock(shopStock);
        Map<Integer, Integer> buyItems = shopStock.getBuyShopItems();
        int buyNum = buyItems.getOrDefault(goodsId, 0);
        if (!cfg.isUnlimitedBuyLimit() && buyNum + count > cfg.getBuy_limit()) {
            log.error("ResourceRecycleShopHelper::buyShopItem 超过限购, pid:{}, goodsId:{}, buyNum:{}, count:{}, limit:{}",
                    player.getPlayerID(), goodsId, buyNum, count, cfg.getBuy_limit());
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_40200_数量超过购买限制);
            return false;
        }
        BaseResInfo cost = DropHelper.dropBaseResInfo(cfg.expend, player.getContentVersion()).get(0);
        cost.setItemCount(cost.getItemCount() * count);
        resultInfo.setCost(cost);
        resultInfo.setCostNum((int) cost.getItemCount());
        if (!ItemHelper.isEnough(player, cost)) {
            log.error("ResourceRecycleShopHelper::buyShopItem 消耗不足, pid:{}, goodsId:{}, need:{}",
                    player.getPlayerID(), goodsId, cost.getItemCount());
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_2001_所需道具和材料不足);
            return false;
        }
        // 零元购 3 次封顶（复用既有防护，与 buy_limit 是否 -1 无关）
        if (cost.getItemCount() <= 0 && buyNum >= 3) {
            log.error("ResourceRecycleShopHelper::buyShopItem 零元购超 3 次, pid:{}, goodsId:{}, buyNum:{}",
                    player.getPlayerID(), goodsId, buyNum);
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_40200_数量超过购买限制);
            return false;
        }
        List<BaseResInfo> rewards = DropHelper.dropBaseResInfo(cfg.content, player.getContentVersion());
        for (BaseResInfo info : rewards) {
            info.setItemCount(info.getItemCount() * count);
        }
        List<BaseResInfo> rewardsGain = ItemHelper.getNoRandomRes(rewards, player);
        int needBlank = ItemHelper.countNeedBlankSize(rewardsGain, player);
        if (ItemHelper.isBagOverflow(player, needBlank)) {
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_9001_背包已满);
            return false;
        }
        ItemHelper.costOneBaseRes(player, cost, TAOperationType.PURCHASE_COMMON_SHOP_ITEM);
        AirCommonRewardsMessage msg = new AirCommonRewardsMessage();
        ItemHelper.addReward(player, rewardsGain, msg, TAOperationType.PURCHASE_COMMON_SHOP_ITEM);
        buyItems.put(cfg.getId(), buyNum + count);
        DailyShopDao.saveCommonShop(player, shopType, shopStock);
        result.put("collected_equip_comps", msg.getCollected_equip_comps());
        result.put("collected_items", msg.getCollected_items());
        result.put("collected_gem_comps", msg.getCollected_gem_comps());
        result.put("collected_fighters", msg.getCollected_fighters());
        result.put("collected_ms_equips", msg.getCollected_ms_equips());
        resultInfo.setRemainNum(ItemHelper.getItemCount(player, cost));
        return true;
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `.\gradlew test --tests "test.game.TestResourceRecycleShopLogic"`
Expected: PASS.

- [ ] **Step 5: Compile**

Run: `.\gradlew compileJava`
Expected: BUILD SUCCESS.

- [ ] **Step 6: Commit**

```bash
git add src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopHelper.java src/test/game/TestResourceRecycleShopLogic.java
git commit -m "feat(recycle): add ResourceRecycleShopHelper (list/buy, unlimited+lifetime limit)"
```

---

### Task 4: CommonShopHelper status case + ResourceRecycleShopAction

**Files:**
- Modify: `src/com/joyfort/minigame/game/helper/air/shop/CommonShopHelper.java` (import + switch)
- Create: `src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopAction.java`

**Interfaces:**
- Consumes: `ResourceRecycleShopHelper.isOpen/calShopItems/buyShopItem`; `AirGetResourceRecycleShopItems`/`AirPurchaseResourceRecycleShopItem`; `ProcessHelper.MessageCommonCheck`; `PlayerOptionParam.GET_SHOP_EXCHANGE_ITEMS`/`PURCHASE_SHOP_EXCHANGE_ITEM`; `ResultInfo`.

- [ ] **Step 1: Add status case**

In `CommonShopHelper.java`, add import:
```java
import com.joyfort.minigame.game.helper.air.shop.recycle.ResourceRecycleShopHelper;
```
In the switch (after `case DeepSpaceTreasure:` block, before the closing `}` of switch), add:
```java
                    case RecycleShop:
                        openFlag = ResourceRecycleShopHelper.isOpen(player);
                        break;
```

- [ ] **Step 2: Write the Action**

Create `src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopAction.java`:
```java
package com.joyfort.minigame.game.helper.air.shop.recycle;

import com.alibaba.fastjson.JSON;
import com.alibaba.fastjson.JSONArray;
import com.alibaba.fastjson.JSONObject;
import com.joyfort.minigame.common.annotation.Action;
import com.joyfort.minigame.common.annotation.Command;
import com.joyfort.minigame.game.helper.air.ProcessData;
import com.joyfort.minigame.game.helper.air.ProcessHelper;
import com.joyfort.minigame.game.helper.air.shop.ActivityShop.ResultInfo;
import com.joyfort.minigame.game.protocol.air.shop.AirGetResourceRecycleShopItems;
import com.joyfort.minigame.game.protocol.air.shop.AirPurchaseResourceRecycleShopItem;
import com.joyfort.minigame.param.AirParam;
import com.joyfort.minigame.param.PlayerOptionParam;
import com.joyfort.minigame.persist.mybatis.game.model.Player;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * 资源回收商店协议入口。
 */
@Action
public class ResourceRecycleShopAction {
    private static final Logger logger = LoggerFactory.getLogger(ResourceRecycleShopAction.class);

    /**
     * 获取资源回收商店列表。
     */
    @Command(value = PlayerOptionParam.GET_SHOP_EXCHANGE_ITEMS, playerLock = true)
    public JSONObject getItems(JSONObject request) {
        JSONObject result = new JSONObject();
        AirGetResourceRecycleShopItems.Request req = JSON.parseObject(request.toString(), AirGetResourceRecycleShopItems.Request.class);
        ProcessData pd = ProcessHelper.MessageCommonCheck(result, req, req.getPlayerID(), req.getGameID(), logger);
        if (!pd.getFlag()) {
            return result;
        }
        Player player = pd.getPlayer();
        try {
            JSONArray itemInfoList = new JSONArray();
            JSONObject currency = new JSONObject();
            if (!ResourceRecycleShopHelper.calShopItems(player, req.getShopType(), result, itemInfoList, currency)) {
                return result;
            }
            AirGetResourceRecycleShopItems.Response resp = new AirGetResourceRecycleShopItems.Response();
            resp.setItemInfoList(itemInfoList);
            resp.setCurrency(currency);
            result.put("result", 1);
            result.put("info", resp);
        } catch (Exception e) {
            logger.error("getItems 异常, pid:{}, ex:{}", req.getPlayerID(), e);
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_SERVER_ERROR_5001_服务器响应错误);
        }
        return result;
    }

    /**
     * 购买资源回收商店商品。
     */
    @Command(value = PlayerOptionParam.PURCHASE_SHOP_EXCHANGE_ITEM, playerLock = true)
    public JSONObject purchase(JSONObject request) {
        JSONObject result = new JSONObject();
        AirPurchaseResourceRecycleShopItem.Request req = JSON.parseObject(request.toString(), AirPurchaseResourceRecycleShopItem.Request.class);
        ProcessData pd = ProcessHelper.MessageCommonCheck(result, req, req.getPlayerID(), req.getGameID(), logger);
        if (!pd.getFlag()) {
            return result;
        }
        Player player = pd.getPlayer();
        try {
            ResultInfo resultInfo = new ResultInfo();
            if (!ResourceRecycleShopHelper.buyShopItem(player, req.getGoodsId(), req.getShopType(), req.getCount(), result, resultInfo)) {
                return result;
            }
            // collected_* 已由 buyShopItem 写入 result；Response 仅承载 remainNum，consume_items 在此补充
            AirPurchaseResourceRecycleShopItem.Response resp = new AirPurchaseResourceRecycleShopItem.Response();
            resp.setRemainNum(resultInfo.getRemainNum());
            JSONObject consumeItems = new JSONObject();
            if (resultInfo.getCost() != null) {
                consumeItems.put(resultInfo.getCost().getItemType() + "", resultInfo.getCostNum());
            }
            result.put("consume_items", consumeItems);
            result.put("result", 1);
            result.put("info", resp);
        } catch (Exception e) {
            logger.error("purchase 异常, pid:{}, ex:{}", req.getPlayerID(), e);
            result.put("STATE", "fail");
            result.put("code", AirParam.ERROR_CODE_SERVER_ERROR_5001_服务器响应错误);
        }
        return result;
    }
}
```

- [ ] **Step 3: Compile**

Run: `.\gradlew compileJava`
Expected: BUILD SUCCESS.

- [ ] **Step 4: Run path-A tests (regression)**

Run: `.\gradlew test --tests "test.game.TestResourceRecycleShopLogic"`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add src/com/joyfort/minigame/game/helper/air/shop/CommonShopHelper.java src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopAction.java
git commit -m "feat(recycle): wire ShopStatusEnum.RecycleShop case + ResourceRecycleShopAction"
```

---

### Task 5: deleteCommonShop cleanup coverage

**Files:**
- Modify: `src/com/joyfort/minigame/game/helper/air/shop/dao/DailyShopDao.java` (L201)

**Interfaces:**
- Consumes: `AirParam.AIR_SHOP_TYPE_10`/`_11`/`_12`/`_13`.

- [ ] **Step 1: Extend the cleanup array**

In `DailyShopDao.deleteCommonShop` (L201), replace:
```java
            Integer shopTypes[] = {AirParam.AIR_SHOP_TYPE_1_星际争霸, AirParam.AIR_SHOP_TYPE_2_盐场};
```
with:
```java
            // Claude 2026-08 增量补齐回收商店 10/11/12/13 删号清理（不追溯 3/4/5/6/8 历史缺口，见 EX-2）
            Integer shopTypes[] = {
                    AirParam.AIR_SHOP_TYPE_1_星际争霸, AirParam.AIR_SHOP_TYPE_2_盐场,
                    AirParam.AIR_SHOP_TYPE_10, AirParam.AIR_SHOP_TYPE_11,
                    AirParam.AIR_SHOP_TYPE_12, AirParam.AIR_SHOP_TYPE_13
            };
```

- [ ] **Step 2: Compile**

Run: `.\gradlew compileJava`
Expected: BUILD SUCCESS.

- [ ] **Step 3: Commit**

```bash
git add src/com/joyfort/minigame/game/helper/air/shop/dao/DailyShopDao.java
git commit -m "feat(recycle): cover shopTypes 10/11/12/13 in deleteCommonShop cleanup"
```

---

### Task 6: Test plan + coverage matrix + path-B JSP verifier

**Files:**
- Create: `.claude/specs/features/ResourceRecycle/05_test_plan.md`
- Create: `.claude/specs/features/ResourceRecycle/05_test_coverage.json`
- Create: `WebRoot/air/ai_resource_recycle_auto_verify.jsp`

**Interfaces:**
- Consumes: full protocol path via `ServerEntrance.getPlayerProcess().doHttpRequest(message)`; GM fixtures.

- [ ] **Step 1: Write test plan**

Create `05_test_plan.md` with TC-* cases mapping to AC-1~AC-11 (per `client-test.md` §1.5): each TC has 目标/前置/步骤/GM+协议/预期协议结果/预期服务端状态/预期副作用, P0/P1 指定自动化载体 (路径A JUnit / 路径B JSP). Cover: function 60 未解锁/解锁、4 类型列表 stock、10/12 不限购超额、11/13 终身限购买满 40200、零元购 3 次封顶、消耗不足 2001、背包满 9001、商品不存在 40203、删号清理、既有周期商店回归。

- [ ] **Step 2: Write coverage matrix**

Create `05_test_coverage.json` with `{ target, operator, expected }` structures per `client-test.md` §1.5, each TC referencing BR-*/EX-*/AC-* and DC-*/DR-*/TW-*; N/A layers state reason in `expected`.

- [ ] **Step 3: Write the JSP verifier**

Create `WebRoot/air/ai_resource_recycle_auto_verify.jsp` following `client-test.md` §1.4 template (returns JSON `success/feature/step/expected/actual/detail`, stops at first failure). Encoded steps:
1. Cleanup recycle Redis/Mongo for test pid (iterate shopType 10/11/12/13 keys via `PlayerHelper.getShopStockKey`).
2. Prepare player; GM-unlock function 60 (set function data bit via `FunctionHelper.openFunction(player, 60)` or GM).
3. Send `GET_SHOP_LIST_STATUS`; assert bit 11 set (AC-3).
4. Send `GET_SHOP_EXCHANGE_ITEMS` shopType=10; assert `itemInfoList` non-empty, `stock=-1` for `buy_limit=-1` goods (AC-4/AC-5).
5. Send `PURCHASE_SHOP_EXCHANGE_ITEM` (type 10, buy_limit=-1) with count exceeding any positive limit; assert success, `collected_items` non-empty, `remainNum` present (AC-5/AC-7).
6. Send `GET_SHOP_EXCHANGE_ITEMS` shopType=11; assert `stock = buy_limit - buyCount` (AC-6).
7. Send purchase type 11 until buy_limit exceeded; assert `code=40200` (AC-6).
8. Zero-cost good: purchase 4th time; assert `code=40200` (AC-8).
9. Send purchase with insufficient cost; assert `code=2001` (AC-9).
10. Cleanup recycle keys.
> Use real environment values (read shop_exchange.xlsx live for goodsId/buy_limit/cost) per `client-test.md` §4.2.1; do not hardcode.

- [ ] **Step 4: Run path-B (when Tomcat runtime available)**

Run:
```powershell
pwsh -NoProfile -File .\ai_lab_scheduler.ps1 -Feature "ResourceRecycle" -TestJsp "ai_resource_recycle_auto_verify.jsp" -WorkspacePath $PWD
```
Expected: exit 0, JSP `success=true`.
> If path-B runtime unavailable this iteration, run path-A only and explicitly disclose path-B pending (per `client-test.md` §0 rule 4 — do not claim full business-chain verified).

- [ ] **Step 5: Commit**

```bash
git add .claude/specs/features/ResourceRecycle/05_test_plan.md .claude/specs/features/ResourceRecycle/05_test_coverage.json WebRoot/air/ai_resource_recycle_auto_verify.jsp
git commit -m "test(recycle): add test plan, coverage matrix, path-B JSP verifier"
```

---

### Task 7: Final review + verification gate

- [ ] **Step 1: Full compile + path-A suite**

Run: `pwsh -NoProfile -File .\.claude\scripts\run-all-tests.ps1 -IncludeCompile`
Expected: exit 0.

- [ ] **Step 2: Test coverage validation**

Run:
```powershell
pwsh -NoProfile -File .\.claude\scripts\workflow-state.ps1 -Operation ValidateTestCoverage -Path ".claude\specs\features\ResourceRecycle\05_test_coverage.json"
```
Expected: validation pass.

- [ ] **Step 3: requesting-code-review (final, via Skill)**

Invoke `superpowers:requesting-code-review` Skill — independent final review of whole implementation (must not skip even though internal dual review passed).

- [ ] **Step 4: Disclose actual coverage in completion summary**

State which scenarios passed (path-A + path-B if run); explicitly list any check not run. Per CLAUDE.md: "已覆盖场景通过", not "功能绝对无缺陷".
