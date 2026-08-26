# ResourceRecycle TA 打点 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为 ResourceRecycle 的 `PURCHASE_SHOP_EXCHANGE_ITEM` 协议按 shopType 分流新增 2 个 TA 自定义事件（资源回收/商品购买），字段展平为单值，不改资源流水。

**Architecture:** 纯增量——新增 1 个 `TAOperationType.RECYCLE_SHOP`(282) 仅作 opType 字段 + 2 个 `TAEventParam` 事件名；TA 辅助方法 `reportRecycleShopTa` 归属 `ResourceRecycleShopHelper` 内（私有，不改 `TaHelper`），mutation 全成功后逐 goodsId 上报；为可测性抽 `buildRecycleShopTaJson`（public static 返回 JSONObject）承载字段组装逻辑；`XLSShopExchange.checkInitData` 对 type 10/11/12/13 加 `content.size()==1` 约束保证 gain 侧首条展平无歧义。资源流水 `S_ITEM_CHANGE` 维持 `PURCHASE_COMMON_SHOP_ITEM`(70) 零回归。

**Tech Stack:** Java 8、fastjson、JUnit 4.12（项目无 mockito，TA 字段组装逻辑走纯函数可测，静态 `trackFlyEvent` 上报验证走路径 B JSP）。

## Global Constraints

- Java 8 语法（无 lambda/var 等）。
- `TAOperationType` 枚举 type 值唯一，启动 `checkTAOperationTypeRepeat()` 强校验，重复 `System.exit(1)`。新增值取 282（现有最大 281，已核对空闲）。
- `TAEventParam` 事件名遵循 `S_` 前缀 + 大写蛇形，不与既有常量重名。
- 字段命名：`playerId`（与 `ItemTaHelper` 一致）、`opType`（BR-9 指定，非 `ItemTaHelper` 的 `type`）、`shopType`/`ctype`/`bid`/`costNum`/`get_type`/`id`/`num`。
- cost/gain 的 type/id 取配置表 `expend`/`content` 首条原始 `type`/`uid` 字段；数量经 `DropHelper.dropBaseResInfo` 解析取 `itemCount` 后 ×count 倍乘。
- type=13 舰炮：costType=13、costId=expend.uid、costNum=uids.size()（不走 drop、不×count）。
- 资源流水 `costOneBaseRes`/`addReward` 继续传 `PURCHASE_COMMON_SHOP_ITEM`(70)，**不传** RECYCLE_SHOP(282)。
- `expend` 经 checkInitData 既有约束必单条；`content` 对 type 10/11/12/13 必单条（DC-15 新增约束，与 expend 对称）。
- 新增枚举/常量不改既有项；既有协议/资源流水/周期商店零改动。

## 实现偏离说明（可测性细化，不改变业务语义）

设计契约 DC-13.1 把 TA 字段组装写在私有方法 `reportRecycleShopTa` 内联。但项目无 mockito（`build.gradle` 仅 `junit:junit:4.12`），无法 mock 静态 `ThinkingDataUtils.trackFlyEvent` 验证上报内容。为使路径 A（JUnit）可测字段组装逻辑（事件名映射、type/id/num 取值、type=13 特殊取值、count 倍乘），本计划把**字段组装**抽为 public static 纯函数 `buildRecycleShopTaJson(player, shopType, cfg, count, uids)` 返回 `JSONObject`（含 `eventName` 字段），`reportRecycleShopTa`（私有）调用它并 `trackFlyEvent`。字段组装逻辑、字段值、事件名映射与 DC-13.1/13.2/13.3 完全一致，仅结构拆分。实现完成后须回写 06_design_contract.md DC-13.1 注明此细化（Task 5）。

---

## File Structure

| 文件 | 职责 | 改动 |
|---|---|---|
| `src/com/joyfort/minigame/param/TAOperationType.java` | TA 操作类型枚举 | 新增 `RECYCLE_SHOP(282,...)` 枚举项（L218 之后） |
| `src/com/joyfort/minigame/param/TAEventParam.java` | TA 事件名常量 | 新增 `S_RESOURCE_RECYCLE` / `S_SHOP_PURCHASE`（L295 之后） |
| `src/com/joyfort/minigame/common/vo/xls/XLSShopExchange.java` | 静态配置校验 | checkInitData 新增 content 单条约束（仅 type 10/11/12/13，L65 之后） |
| `src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopHelper.java` | 回收商店业务 Helper | 新增 import 2 个 + `buildRecycleShopTaJson`(public static) + `reportRecycleShopTa`(private static) + buyShopItems mutation 后调用循环（L521） |
| `src/test/game/TestResourceRecycleShopLogic.java` | JUnit 测试 | 新增 TA 打点测试方法（常量 + 字段组装 + content 单条约束） |
| `.claude/specs/features/ResourceRecycle/06_design_contract.md` | 设计契约 | 回写 DC-13.1 可测性细化说明（Task 5） |

---

### Task 1: TAOperationType 新增 RECYCLE_SHOP

**Files:**
- Modify: `src/com/joyfort/minigame/param/TAOperationType.java:218`（在 `DEEP_SPACE_TREASURE_DRAW(281,...)` 之后、`GM(1001,...)` 之前插入）
- Test: `src/test/game/TestResourceRecycleShopLogic.java`

**Interfaces:**
- Consumes: `PlayerOptionParam.PURCHASE_SHOP_EXCHANGE_ITEM`（既有常量，`PlayerOptionParam.java:606`）
- Produces: `TAOperationType.RECYCLE_SHOP` 枚举常量，`getType()` 返回 282；供 Task 4 `buildRecycleShopTaJson` 引用 `TAOperationType.RECYCLE_SHOP.getType()`。

- [ ] **Step 1: Write the failing test**

在 `src/test/game/TestResourceRecycleShopLogic.java` 类内新增测试方法（import `com.joyfort.minigame.param.TAOperationType`）：

```java
@Test
public void testRecycleShopTaOperationType() {
    // DC-11: 新增 RECYCLE_SHOP(282)，启动 checkTAOperationTypeRepeat 强校验不重复
    assertEquals(282, TAOperationType.RECYCLE_SHOP.getType());
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `gradlew test --tests "test.game.TestResourceRecycleShopLogic.testRecycleShopTaOperationType"`
Expected: 编译失败，`TAOperationType.RECYCLE_SHOP` 符号不存在。

- [ ] **Step 3: Write minimal implementation**

在 `src/com/joyfort/minigame/param/TAOperationType.java` 的 L218 `DEEP_SPACE_TREASURE_DRAW(281, PlayerOptionParam.DEEP_SPACE_TREASURE_DO_DRAW), // 深空觅宝抽奖` 行之后、L219 空行之前插入：

```java
    RECYCLE_SHOP(282, PlayerOptionParam.PURCHASE_SHOP_EXCHANGE_ITEM),//资源回收商店购买兑换（shop_exchange type 10/11/12/13）
```

- [ ] **Step 4: Run test to verify it passes**

Run: `gradlew test --tests "test.game.TestResourceRecycleShopLogic.testRecycleShopTaOperationType"`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add src/com/joyfort/minigame/param/TAOperationType.java src/test/game/TestResourceRecycleShopLogic.java
git commit -m "feat(recycle): add TAOperationType.RECYCLE_SHOP(282) for recycle shop TA tracking"
```

---

### Task 2: TAEventParam 新增 2 个事件名

**Files:**
- Modify: `src/com/joyfort/minigame/param/TAEventParam.java:295`（在 `S_CYCLE_ACTIVITY_MISSION_REWARD` 之后、L296 空行之前插入）
- Test: `src/test/game/TestResourceRecycleShopLogic.java`

**Interfaces:**
- Consumes: 无
- Produces: `TAEventParam.S_RESOURCE_RECYCLE` = `"S_RESOURCE_RECYCLE"`；`TAEventParam.S_SHOP_PURCHASE` = `"S_SHOP_PURCHASE"`；供 Task 4 `buildRecycleShopTaJson` 按 shopType 选择事件名。

- [ ] **Step 1: Write the failing test**

在 `TestResourceRecycleShopLogic.java` 新增（import `com.joyfort.minigame.param.TAEventParam`）：

```java
@Test
public void testRecycleShopTaEventNames() {
    // DC-12: 资源回收(shopType 10/12) 与 商品购买(shopType 11/13) 两个独立事件名
    assertEquals("S_RESOURCE_RECYCLE", TAEventParam.S_RESOURCE_RECYCLE);
    assertEquals("S_SHOP_PURCHASE", TAEventParam.S_SHOP_PURCHASE);
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `gradlew test --tests "test.game.TestResourceRecycleShopLogic.testRecycleShopTaEventNames"`
Expected: 编译失败，`TAEventParam.S_RESOURCE_RECYCLE` 符号不存在。

- [ ] **Step 3: Write minimal implementation**

在 `src/com/joyfort/minigame/param/TAEventParam.java` 的 L295 `public static final String S_CYCLE_ACTIVITY_MISSION_REWARD = "S_CYCLE_ACTIVITY_MISSION_REWARD";` 之后、L296 空行之前插入：

```java
    public static final String S_RESOURCE_RECYCLE = "S_RESOURCE_RECYCLE";//资源回收（道具→代币，shop_exchange type 10/12）
    public static final String S_SHOP_PURCHASE = "S_SHOP_PURCHASE";//商品购买（代币→商品，shop_exchange type 11/13）
```

- [ ] **Step 4: Run test to verify it passes**

Run: `gradlew test --tests "test.game.TestResourceRecycleShopLogic.testRecycleShopTaEventNames"`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add src/com/joyfort/minigame/param/TAEventParam.java src/test/game/TestResourceRecycleShopLogic.java
git commit -m "feat(recycle): add TAEventParam S_RESOURCE_RECYCLE / S_SHOP_PURCHASE"
```

---

### Task 3: XLSShopExchange.checkInitData 加 content 单条约束

**Files:**
- Modify: `src/com/joyfort/minigame/common/vo/xls/XLSShopExchange.java:65`（在 content 逐条 `num>0` 校验 L66 之前插入新约束）
- Test: `src/test/game/TestResourceRecycleShopLogic.java`

**Interfaces:**
- Consumes: `AirParam.AIR_SHOP_TYPE_10_通用兑换商店` / `_11_通用商店` / `_12_机魂兑换商店` / `_13_机魂商店`（既有常量）
- Produces: `checkInitData` 对 type 10/11/12/13 的 `content.size()==1` 约束；保证 Task 4 gain 侧 `cfg.content.getJSONObject(0)` 首条展平无歧义。

- [ ] **Step 1: Write the failing test**

在 `TestResourceRecycleShopLogic.java` 新增（import `com.joyfort.minigame.common.vo.xls.XLSShopExchange`、`com.alibaba.fastjson.JSONArray`、`com.alibaba.fastjson.JSONObject`、`com.joyfort.minigame.param.AirParam`）：

```java
@Test
public void testCheckInitDataContentSingleEntryForRecycleShop() {
    // DC-15: type 10/11/12/13 content 必须且只能配置一种商品内容（与 expend 单条对称）
    // content 多条 → checkInitData 返回 false
    XLSShopExchange cfg = new XLSShopExchange();
    cfg.type = AirParam.AIR_SHOP_TYPE_10_通用兑换商店;
    cfg.buy_limit = -1;
    cfg.expend = JSONArray.parse("[{\"type\":1,\"uid\":412,\"num\":100}]");
    cfg.content = JSONArray.parse("[{\"type\":1,\"uid\":3001,\"num\":50},{\"type\":1,\"uid\":3002,\"num\":50}]"); // 多条
    cfg.parameter = 0;
    cfg.group = new JSONArray();
    assertFalse("content 多条应被拦截", cfg.checkInitData());

    // content 单条 → checkInitData 返回 true
    XLSShopExchange cfg2 = new XLSShopExchange();
    cfg2.type = AirParam.AIR_SHOP_TYPE_10_通用兑换商店;
    cfg2.buy_limit = -1;
    cfg2.expend = JSONArray.parse("[{\"type\":1,\"uid\":412,\"num\":100}]");
    cfg2.content = JSONArray.parse("[{\"type\":1,\"uid\":3001,\"num\":50}]"); // 单条
    cfg2.parameter = 0;
    cfg2.group = new JSONArray();
    assertTrue("content 单条应通过", cfg2.checkInitData());
}
```

> 注：`JSONArray.parse(String)` 为 fastjson 静态方法，返回 `JSONArray`。`XLSShopExchange` 字段（`type`/`buy_limit`/`expend`/`content`/`parameter`/`group`）均为 public（见类定义 L24-35）。若 `XLSShopExchange` 无公开无参构造或字段非 public，实现者须先读类定义调整 fixture 构造方式——以源码实际可访问性为准，保持断言意图（多条 false / 单条 true）。

- [ ] **Step 2: Run test to verify it fails**

Run: `gradlew test --tests "test.game.TestResourceRecycleShopLogic.testCheckInitDataContentSingleEntryForRecycleShop"`
Expected: FAIL——`content` 多条的 fixture 当前 `checkInitData` 返回 true（未约束条数），`assertFalse` 失败。

- [ ] **Step 3: Write minimal implementation**

在 `src/com/joyfort/minigame/common/vo/xls/XLSShopExchange.java` 的 `checkInitData` 方法内，L64 空行之后、L66 `for (int i = 0; i < content.size(); i++) {` 之前插入：

```java
		// DC-15: 回收商店(type 10/11/12/13) content 必须且只能配置一种商品内容，与 expend 单条约束对称。
		// 保证 TA gain 侧取 content 首条展平无歧义。
		if ((type == AirParam.AIR_SHOP_TYPE_10_通用兑换商店 || type == AirParam.AIR_SHOP_TYPE_11_通用商店
				|| type == AirParam.AIR_SHOP_TYPE_12_机魂兑换商店 || type == AirParam.AIR_SHOP_TYPE_13_机魂商店)
				&& content.size() != 1) {
			log.error("shop_exchange.xlsx表的content不合法,回收商店(type 10/11/12/13)必须且只能配置一种商品内容, id={}, type={}", id, type);
			return false;
		}
```

> 注：用 tab 缩进对齐既有 checkInitData 代码风格（既有用 tab）。`log`/`id`/`type`/`content` 既有可用。

- [ ] **Step 4: Run test to verify it passes**

Run: `gradlew test --tests "test.game.TestResourceRecycleShopLogic.testCheckInitDataContentSingleEntryForRecycleShop"`
Expected: PASS（多条 false、单条 true）。

- [ ] **Step 5: Commit**

```bash
git add src/com/joyfort/minigame/common/vo/xls/XLSShopExchange.java src/test/game/TestResourceRecycleShopLogic.java
git commit -m "feat(recycle): checkInitData enforces content.size()==1 for recycle shop types (DC-15)"
```

---

### Task 4: ResourceRecycleShopHelper TA 辅助方法 + 调用循环

**Files:**
- Modify: `src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopHelper.java`
  - import 新增 2 行（L22 `FeiShuUtils` 之后）
  - 新增 `buildRecycleShopTaJson`(public static) + `reportRecycleShopTa`(private static) 方法（类末尾，`containsExpendType13` 之前或之后均可）
  - `buyShopItems` mutation 区 L521（舰炮落库 try-catch L520 之后、`costList` 构造 L525 之前）插入 TA 上报循环
- Test: `src/test/game/TestResourceRecycleShopLogic.java`

**Interfaces:**
- Consumes: Task 1 `TAOperationType.RECYCLE_SHOP.getType()`；Task 2 `TAEventParam.S_RESOURCE_RECYCLE`/`S_SHOP_PURCHASE`；Task 3 `content` 单条保证（gain 侧 `getJSONObject(0)` 无歧义）；既有 `cfgs`/`counts`/`uidsCollected` 平行列表（buyShopItems 校验期收集）、`containsExpendType13(cfg.expend)`、`DropHelper.dropBaseResInfo(JSONArray, String)`、`player.getPlayerID()`、`player.getContentVersion()`。
- Produces: `buildRecycleShopTaJson(Player, int, XLSShopExchange, int, List<Integer>)` 返回 `JSONObject`（含 `eventName`/`playerId`/`opType`/`shopType`/`ctype`/`bid`/`costNum`/`get_type`/`id`/`num`），供 JUnit 直接断言字段组装逻辑；`reportRecycleShopTa`（私有）调用它并 `trackFlyEvent`；buyShopItems mutation 全成功后逐 goodsId 上报。

- [ ] **Step 1: Write the failing test**

在 `TestResourceRecycleShopLogic.java` 新增（import `com.joyfort.minigame.common.vo.xls.BaseResInfo`、`com.joyfort.minigame.persist.mybatis.game.model.Player`、`java.util.List`、`java.util.Arrays`）。

测试 `buildRecycleShopTaJson` 的字段组装逻辑（不依赖 mock，直接断言返回的 JSONObject）。需构造 `Player` 与 `XLSShopExchange` fixture——若 Player 构造复杂，实现者可先读 `Player` 与 `XLSShopExchange` 类定义，用最小可构造方式（如 `new Player()` + setPlayerID；`XLSShopExchange` 字段直接赋值）。若 Player 无法轻量构造，改用一个仅校验"纯字段组装"的辅助：把 `buildRecycleShopTaJson` 设计为不读 `player.getContentVersion()` 而接受 `contentVersion` 入参？——否，DC-13.1 签名是 `(Player, shopType, cfg, count, uids)`。实现者以源码实际可构造方式为准，保持断言意图（事件名映射、字段值）。

```java
@Test
public void testBuildRecycleShopTaJsonResourceRecycle() {
    // DC-13.1/13.2/13.3: shopType=10（资源回收）→ S_RESOURCE_RECYCLE
    // cost 取 expend 首条 type/uid，gain 取 content 首条 type/uid，num 经 drop 解析 ×count
    XLSShopExchange cfg = new XLSShopExchange();
    cfg.expend = JSONArray.parse("[{\"type\":1,\"uid\":412,\"num\":100}]");
    cfg.content = JSONArray.parse("[{\"type\":1,\"uid\":3001,\"num\":50}]");
    Player player = new Player(); // 最小 fixture；若需 setPlayerID 则补
    player.setPlayerID(1001L);

    JSONObject ta = ResourceRecycleShopHelper.buildRecycleShopTaJson(
            player, AirParam.AIR_SHOP_TYPE_10_通用兑换商店, cfg, 2, null);

    assertEquals("S_RESOURCE_RECYCLE", ta.getString("eventName"));
    assertEquals(1001L, ta.getLong("playerId"));
    assertEquals(282, ta.getIntValue("opType"));
    assertEquals(AirParam.AIR_SHOP_TYPE_10_通用兑换商店, ta.getIntValue("shopType"));
    // cost: type=1, id=412, num=100×2=200
    assertEquals(1, ta.getIntValue("ctype"));
    assertEquals(412, ta.getIntValue("bid"));
    assertEquals(200, ta.getIntValue("costNum"));
    // gain: type=1, id=3001, num=50×2=100
    assertEquals(1, ta.getIntValue("get_type"));
    assertEquals(3001, ta.getIntValue("id"));
    assertEquals(100, ta.getIntValue("num"));
}

@Test
public void testBuildRecycleShopTaJsonShopPurchase() {
    // shopType=11（商品购买）→ S_SHOP_PURCHASE
    XLSShopExchange cfg = new XLSShopExchange();
    cfg.expend = JSONArray.parse("[{\"type\":1,\"uid\":3001,\"num\":50}]"); // 消耗代币
    cfg.content = JSONArray.parse("[{\"type\":1,\"uid\":412,\"num\":1}]");  // 购买商品
    Player player = new Player();
    player.setPlayerID(1002L);

    JSONObject ta = ResourceRecycleShopHelper.buildRecycleShopTaJson(
            player, AirParam.AIR_SHOP_TYPE_11_通用商店, cfg, 3, null);

    assertEquals("S_SHOP_PURCHASE", ta.getString("eventName"));
    assertEquals(AirParam.AIR_SHOP_TYPE_11_通用商店, ta.getIntValue("shopType"));
    // cost(消耗代币): type=1, id=3001, num=50×3=150
    assertEquals(1, ta.getIntValue("ctype"));
    assertEquals(3001, ta.getIntValue("bid"));
    assertEquals(150, ta.getIntValue("costNum"));
    // gain(购买商品): type=1, id=412, num=1×3=3
    assertEquals(1, ta.getIntValue("get_type"));
    assertEquals(412, ta.getIntValue("id"));
    assertEquals(3, ta.getIntValue("num"));
}

@Test
public void testBuildRecycleShopTaJsonType13ShipGun() {
    // DC-13.2 type=13 舰炮: costType=13, costId=expend.uid, costNum=uids.size()（不走 drop、不×count）
    // gain 侧仍按 content
    XLSShopExchange cfg = new XLSShopExchange();
    cfg.expend = JSONArray.parse("[{\"type\":13,\"uid\":101,\"num\":100}]"); // 舰炮模板 uid=101
    cfg.content = JSONArray.parse("[{\"type\":1,\"uid\":412,\"num\":1}]");
    Player player = new Player();
    player.setPlayerID(1003L);
    List<Integer> uids = Arrays.asList(5001, 5002, 5003); // 3 个舰炮实例

    JSONObject ta = ResourceRecycleShopHelper.buildRecycleShopTaJson(
            player, AirParam.AIR_SHOP_TYPE_13_机魂商店, cfg, 1, uids);

    assertEquals("S_SHOP_PURCHASE", ta.getString("eventName")); // type=13 属商品购买
    assertEquals(13, ta.getIntValue("ctype"));
    assertEquals(101, ta.getIntValue("bid"));   // expend.uid
    assertEquals(3, ta.getIntValue("costNum"));    // uids.size()
    // gain 仍按 content: type=1, id=412, num=1×1=1
    assertEquals(1, ta.getIntValue("get_type"));
    assertEquals(412, ta.getIntValue("id"));
    assertEquals(1, ta.getIntValue("num"));
}

@Test
public void testBuildRecycleShopTaJsonZeroCost() {
    // DC-14 零元购: cost<=0 时 costNum=0，事件照常上报不跳过
    XLSShopExchange cfg = new XLSShopExchange();
    cfg.expend = JSONArray.parse("[{\"type\":1,\"uid\":412,\"num\":0}]"); // 0 消耗
    cfg.content = JSONArray.parse("[{\"type\":1,\"uid\":3001,\"num\":50}]");
    Player player = new Player();
    player.setPlayerID(1004L);

    JSONObject ta = ResourceRecycleShopHelper.buildRecycleShopTaJson(
            player, AirParam.AIR_SHOP_TYPE_10_通用兑换商店, cfg, 1, null);

    assertEquals("S_RESOURCE_RECYCLE", ta.getString("eventName"));
    assertEquals(0, ta.getIntValue("costNum"));  // 0×1=0，照常上报
    assertEquals(1, ta.getIntValue("ctype")); // type/id 仍按 expend 填入
    assertEquals(412, ta.getIntValue("bid"));
}
```

> 注：`buildRecycleShopTaJson` 内部调 `DropHelper.dropBaseResInfo`（需 `player.getContentVersion()`）。测试若因 `Player` fixture 无 contentVersion 导致 drop 解析异常，实现者须在 fixture 设置合理 contentVersion（读 `Player.getContentVersion()` 默认值/设置方式）。断言意图（字段值）不变。

- [ ] **Step 2: Run test to verify it fails**

Run: `gradlew test --tests "test.game.TestResourceRecycleShopLogic.testBuildRecycleShopTaJson*"`
Expected: 编译失败，`ResourceRecycleShopHelper.buildRecycleShopTaJson` 符号不存在。

- [ ] **Step 3: Write minimal implementation**

**3a. 新增 import**（在 `ResourceRecycleShopHelper.java` L22 `import com.joyfort.minigame.utils.FeiShuUtils;` 之后、L23 `import lombok.extern.slf4j.Slf4j;` 之前插入 2 行）：

```java
import com.joyfort.minigame.param.TAEventParam;
import com.joyfort.minigame.utils.ThinkingDataUtils;
```

**3b. 新增方法**（在类内 `containsExpendType13` 方法之前或之后，建议放 `buyShopItems` 之后、`containsExpendType13` 之前）：

```java
    /**
     * 组装回收商店 TA 自定义事件 JSONObject（DC-13.1，可测性公开）。
     * 字段组装逻辑承载于此纯函数，供 JUnit 直接断言；trackFlyEvent 调用在 {@link #reportRecycleShopTa}。
     *
     * @param player 玩家
     * @param shopType 商店类型 10/11/12/13
     * @param cfg 商品配置（expend/content 必单条：expend 由 checkInitData 既有约束、content 由 DC-15 约束）
     * @param count 购买数量（type=13 已归一为 1，DC-10）
     * @param uids type=13 舰炮实例 uid 列表（非 type=13 传 null）
     * @return 含 eventName + playerId/opType/shopType/ctype/bid/costNum/get_type/id/num 的 JSONObject；
     *         content 异常（null/empty/drop 返回空）时返回 null（调用方跳过上报）
     */
    public static JSONObject buildRecycleShopTaJson(Player player, int shopType,
                                                    XLSShopExchange cfg, int count, List<Integer> uids) {
        String contentVersion = player.getContentVersion();
        // --- cost 侧（DC-13.2）---
        int costType;
        int costId;
        int costNum;
        if (uids != null && containsExpendType13(cfg.expend)) {
            // type=13 舰炮：不走 drop 解析，costType=13, costId=expend.uid, costNum=uids.size()
            costType = 13;
            costId = cfg.expend.getJSONObject(0).getIntValue("uid");
            costNum = uids.size();
        } else {
            JSONObject exp0 = cfg.expend.getJSONObject(0);
            costType = exp0.getIntValue("type");
            costId = exp0.getIntValue("uid");
            BaseResInfo c = DropHelper.dropBaseResInfo(cfg.expend, contentVersion).get(0);
            costNum = (int)(c.getItemCount() * count);
        }
        // --- gain 侧（DC-13.3，统一不分 type=13）---
        if (cfg.content == null || cfg.content.isEmpty()) {
            log.warn("ResourceRecycleShopHelper TA content 为空,跳过上报, playerId={}, shopType={}, id={}",
                    player.getPlayerID(), shopType, cfg.id);
            return null;
        }
        JSONObject con0 = cfg.content.getJSONObject(0);
        int gainType = con0.getIntValue("type");
        int gainId = con0.getIntValue("uid");
        List<BaseResInfo> gains = DropHelper.dropBaseResInfo(cfg.content, contentVersion);
        if (gains == null || gains.isEmpty()) {
            log.warn("ResourceRecycleShopHelper TA content drop 解析为空,跳过上报, playerId={}, shopType={}, id={}",
                    player.getPlayerID(), shopType, cfg.id);
            return null;
        }
        int gainNum = (int)(gains.get(0).getItemCount() * count);

        // --- 组装（DC-13.1 字段名）---
        JSONObject ta = new JSONObject();
        ta.put("eventName", (shopType == AirParam.AIR_SHOP_TYPE_10_通用兑换商店
                || shopType == AirParam.AIR_SHOP_TYPE_12_机魂兑换商店)
                ? TAEventParam.S_RESOURCE_RECYCLE : TAEventParam.S_SHOP_PURCHASE);
        ta.put("playerId", player.getPlayerID());
        ta.put("opType", TAOperationType.RECYCLE_SHOP.getType());
        ta.put("shopType", shopType);
        ta.put("ctype", costType);
        ta.put("bid", costId);
        ta.put("costNum", costNum);
        ta.put("get_type", gainType);
        ta.put("id", gainId);
        ta.put("num", gainNum);
        return ta;
    }

    /**
     * 上报回收商店 TA 自定义事件（DC-13.1 上报入口，私有）。
     * 调用 {@link #buildRecycleShopTaJson} 组装字段后 trackFlyEvent；content 异常返回 null 时跳过。
     * 整体 try-catch：TA 失败仅 log.warn 不抛出，不影响购买主流程。
     */
    private static void reportRecycleShopTa(Player player, int shopType,
                                            XLSShopExchange cfg, int count, List<Integer> uids) {
        try {
            JSONObject ta = buildRecycleShopTaJson(player, shopType, cfg, count, uids);
            if (ta == null) {
                return;
            }
            String eventName = ta.getString("eventName");
            ta.remove("eventName"); // eventName 不进上报 payload，仅用于选事件名
            ThinkingDataUtils.trackFlyEvent(eventName, String.valueOf(player.getPlayerID()), ta);
        } catch (Exception e) {
            log.warn("ResourceRecycleShopHelper TA 上报失败, playerId={}, shopType={}, id={}",
                    player.getPlayerID(), shopType, cfg.id, e);
        }
    }
```

> 注：`eventName` 作为字段放进 JSONObject 是为可测性（测试断言事件名），`reportRecycleShopTa` 上报前 `remove("eventName")` 不进 TA payload（trackFlyEvent 的 eventName 已由第一个参数传入，payload 内不需要重复）。`cfg.id`、`player.getContentVersion()`、`player.getPlayerID()` 既有可用。

**3c. 新增调用循环**（在 `buyShopItems` 的 L520 舰炮落库 try-catch 块结束 `}` 之后、L522 `// DC-9.5: 不在此处写 result...` 注释之前插入）：

```java
        // DC-14: TA 自定义事件上报（mutation 全部成功 + 持久化之后，return BatchResult 之前）。
        // 校验失败/回滚分支不进此处。逐 goodsId 上报 1 条；type=13 落库异常视为购买成功照常上报。
        for (int i = 0; i < cfgs.size(); i++) {
            XLSShopExchange cfg = cfgs.get(i);
            int count = counts.get(i)[1];
            List<Integer> uids = uidsCollected.get(i); // null=非 type=13
            reportRecycleShopTa(player, shopType, cfg, count, uids);
        }
```

- [ ] **Step 4: Run test to verify it passes**

Run: `gradlew test --tests "test.game.TestResourceRecycleShopLogic.testBuildRecycleShopTaJson*"`
Expected: PASS（4 个测试：资源回收/商品购买事件名与字段、type=13 舰炮取值、零元购 costNum=0 照发）。

若 `Player` fixture 或 `getContentVersion` 导致 drop 解析失败，先修正 fixture（设置合理 contentVersion），不修改实现逻辑。

- [ ] **Step 5: Compile full project**

Run: `gradlew compileJava`
Expected: BUILD SUCCESS（确认无语法错误、import 完整）。

- [ ] **Step 6: Commit**

```bash
git add src/com/joyfort/minigame/game/helper/air/shop/recycle/ResourceRecycleShopHelper.java src/test/game/TestResourceRecycleShopLogic.java
git commit -m "feat(recycle): add recycle shop TA tracking (S_RESOURCE_RECYCLE/S_SHOP_PURCHASE) after mutation"
```

---

### Task 5: 回写设计契约 DC-13.1 可测性细化

**Files:**
- Modify: `.claude/specs/features/ResourceRecycle/06_design_contract.md`（DC-13.1 条款）

**Interfaces:**
- Consumes: Task 4 实现确认了 `buildRecycleShopTaJson`（public static 返回 JSONObject）+ `reportRecycleShopTa`（私有调用 + trackFlyEvent）的拆分。
- Produces: 设计契约 DC-13.1 注明可测性细化，与实现一致（消除"私有内联组装"与"项目无 mockito"的张力）。

- [ ] **Step 1: 编辑 DC-13.1**

在 `.claude/specs/features/ResourceRecycle/06_design_contract.md` 的 DC-13.1 条款开头补一段实现细化说明：

```markdown
#### DC-13.1 `reportRecycleShopTa` / `buildRecycleShopTaJson`（可测性细化）
- **结构拆分（实现期细化，不改变业务语义）**：项目无 mockito（仅 junit 4.12），无法 mock 静态 `trackFlyEvent` 验证上报内容。故把字段组装抽为 **public static `buildRecycleShopTaJson(Player, int shopType, XLSShopExchange cfg, int count, List<Integer> uids)` 返回 `JSONObject`**（含 `eventName` 字段，供 JUnit 直接断言事件名映射与字段值），`reportRecycleShopTa`（私有）调用它并 `trackFlyEvent`（上报前 `remove("eventName")`，eventName 不进 payload）。
- 字段组装逻辑、字段值、事件名映射与下方 DC-13.1 字段表 / DC-13.2 / DC-13.3 完全一致，仅结构拆分以支持路径 A 纯函数测试。
```

- [ ] **Step 2: Commit**

```bash
git add .claude/specs/features/ResourceRecycle/06_design_contract.md
git commit -m "docs(recycle): note DC-13.1 testability refinement (buildRecycleShopTaJson split)"
```

---

### Task 6: 编译 + 全量测试验证

**Files:**
- 无新文件（验证 Task 1-5 整体集成）

- [ ] **Step 1: Compile**

Run: `gradlew compileJava`
Expected: BUILD SUCCESS。

- [ ] **Step 2: Run all recycle tests**

Run: `gradlew test --tests "test.game.TestResourceRecycleShopLogic*"`
Expected: 全部 PASS（既有 3 个 + 本次新增 7 个：RECYCLE_SHOP 常量、事件名、content 单条、4 个 buildTaJson）。

- [ ] **Step 3: Run workflow aggregate test (if available)**

Run: `pwsh -NoProfile -File .\.claude\scripts\run-all-tests.ps1 -IncludeCompile`
Expected: exit 0（编译 + 工作流脚本测试全过）。

> 若该脚本因环境（Tomcat/JSP 路径 B 未配置）部分跳过，披露跳过项；路径 A JUnit 必须全过。

- [ ] **Step 4: Final commit (if any unstaged)**

```bash
git status --short
# 若有未提交改动，提交；否则跳过
```

---

## Self-Review

**1. Spec coverage（BR-9 / AC-12~14 → Task 映射）:**
- BR-9 新增 1 个 TAOperationType → Task 1（RECYCLE_SHOP=282）✅
- BR-9 新增 2 个 TAEventParam → Task 2（S_RESOURCE_RECYCLE/S_SHOP_PURCHASE）✅
- BR-9 字段展平（type/id 取配置表原始字段、num 取实际×count）→ Task 4 `buildRecycleShopTaJson` ✅
- BR-9 type=13 舰炮特殊取值（costType=13/costId=expend.uid/costNum=uids.size）→ Task 4 测试 `testBuildRecycleShopTaJsonType13ShipGun` ✅
- BR-9 打点粒度每 goodsId 1 条 + mutation 成功后触发 + 失败不发 → Task 4 调用循环（mutation 后）✅（失败不发由调用位置保证——校验失败 return null 不进循环）
- BR-9 零元购不跳过 → Task 4 测试 `testBuildRecycleShopTaJsonZeroCost` ✅
- BR-9 TA 方法归属 helper 内不改 TaHelper → Task 4（私有 reportRecycleShopTa + public buildRecycleShopTaJson，均在 helper 内）✅
- DC-15 content 单条约束 → Task 3 ✅
- DC-14 调用点 → Task 4.3c ✅
- AC-12 事件分流 + 字段展平 → Task 4 测试 ✅
- AC-13 批量多条 + 失败不发 + 零元购 → Task 4 零元购测试 ✅；批量多条/失败不发属 mutation 路径行为，路径 A 单测 buildTaJson 不覆盖 mutation 流程，由路径 B JSP 验证（TW-3 路径 B）——此为项目无 mockito 的已知覆盖边界，披露于 Task 6 Step 3 说明
- AC-14 type=13 取值 + 资源流水回归 → Task 4 type=13 测试 ✅；资源流水回归 type=70 不变由"不改 costOneBaseRes/addReward 调用"保证（Task 4 不动 L465/L483）✅
- DR-6 双轨、DR-8 设计规则 → 设计契约已含，实现不改资源流水 ✅

**2. Placeholder scan:** 无 TBD/TODO/空泛描述。所有步骤含实际代码与断言。Task 3/4 测试 fixture 对 `Player`/`XLSShopExchange` 构造方式留了"以源码实际可访问性为准"的弹性注解——这是因未读 Player 类定义的保守写法，非占位符；实现者第一步会读类定义确定 fixture 构造，断言意图明确。

**3. Type consistency:**
- `buildRecycleShopTaJson(Player, int, XLSShopExchange, int, List<Integer>)` → JSONObject：Task 4 定义，Task 4 测试调用，签名一致 ✅
- `reportRecycleShopTa(Player, int, XLSShopExchange, int, List<Integer>)` → void：Task 4 定义，Task 4 调用循环调用，签名一致 ✅
- `counts.get(i)[1]`（int count）、`uidsCollected.get(i)`（List<Integer> uids, null=非 type=13）：与源码 L347-359 收集结构一致 ✅
- `TAOperationType.RECYCLE_SHOP.getType()` 返回 int 282：Task 1 定义，Task 4 引用 ✅
- `TAEventParam.S_RESOURCE_RECYCLE`/`S_SHOP_PURCHASE`：Task 2 定义，Task 4 引用 ✅

**覆盖边界披露：**
- 路径 A（JUnit）覆盖：常量定义、content 单条约束、字段组装逻辑（事件名映射/type/id/num/type=13/零元购）。
- 路径 A 未覆盖（需路径 B JSP/Tomcat）：mutation 全成功才上报的流程时序、批量多条实际触发多条、校验失败 0 条、`trackFlyEvent` 实际上报内容、资源流水 type=70 回归。原因：项目无 mockito，无法 mock 静态 `trackFlyEvent`；这些依赖运行时业务闭环验证（TW-3 路径 B）。
- Task 6 Step 3 `run-all-tests.ps1 -IncludeCompile` 若环境缺 Tomcat/JSP 配置会跳过路径 B，须披露跳过项，不得声称路径 B 已验证。
