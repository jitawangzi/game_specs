# ResourceRecycle 服务端设计契约

## 1. 文档目的

沉淀"资源回收"4 个常驻回收商店（`shop_exchange.type` 10/11/12/13）的路由、列表、购买、状态位、持久化与删号清理的技术口径。确保在**不改动既有周期商店逻辑**的前提下落地常驻商店能力，复用既有 `buy_limit=-1` 不限购语义（ShopExchangeBuyLimitUnlimited 已完成）与 `DailyShopDao` 通用商店持久化链路。

## 2. 影响面分析

| 路径 | 文件 | 是否改动 | 原因 |
|---|---|---|---|
| 功能解锁枚举 | `FunctionIndex.java` | 是 | 新增 id=60 枚举项（纯增量） |
| 命令常量 | `PlayerOptionParam.java` | 是 | 新增 2 个命令常量（纯增量） |
| 状态枚举 | `AirGetShopListStatus.java` | 是 | 新增 `RecycleShop(11)` 枚举位（index 11 当前空闲） |
| 状态聚合 | `CommonShopHelper.java` | 是 | switch 新增 `case RecycleShop`（纯增量分支） |
| 业务 Helper | `ResourceRecycleShopHelper.java`（新建） | 是 | 常驻商店列表/购买核心逻辑 |
| 协议入口 | `ResourceRecycleShopAction.java`（新建） | 是 | `@Command` 列表/购买 |
| 删号清理 | `DailyShopDao.deleteCommonShop` | 是 | 数组补齐 10/11/12/13（纯增量） |
| `ActivityCommonShopHelper` | — | 否 | 常驻商店不走周期路径，零改动 |
| `XLSShopExchange.checkInitData`（buy_limit 段）/ `isUnlimitedBuyLimit` | — | 否 | 已由 ShopExchangeBuyLimitUnlimited 完成 |
| `XLSShopExchange.checkInitData`（content 段） | — | 是 | 新增 content 单条约束，仅 type 10/11/12/13 生效（DC-15） |
| `AirShopStock` / `CommonShopEntry` | — | 否 | 结构复用，不扩展字段（无刷新，无需 refreshNum） |
| 既有周期商店（type 1/2/3/4/5/6/8） | — | 否 | 类型集合与 {10,11,12,13} 不相交 |
| TA 操作类型枚举 | `TAOperationType.java` | 是 | 新增 `RECYCLE_SHOP(282)` 枚举项（纯增量，不进 `excludeTypes`，不改资源流水 opType） |
| TA 事件名常量 | `TAEventParam.java` | 是 | 新增 `S_RESOURCE_RECYCLE` / `S_SHOP_PURCHASE` 2 个事件名常量（纯增量） |
| 业务 Helper（TA 增量） | `ResourceRecycleShopHelper.java` | 是（纯增量方法） | 新增私有 TA 辅助方法 + `buyShopItems` 末尾逐 goodsId 上报循环；不改 mutation 主链路与既有方法签名 |
| `TaHelper` / `ItemTaHelper` | — | 否 | 不修改；TA 方法归属本 Helper 内（项目既有业务模块自带独立 TA 方法先例） |

## 3. 设计契约

### DC-1 FunctionIndex 枚举新增（纯增量）
- 在 `FunctionIndex` 新增：
```java
RESOURCE_RECYCLE_SHOP(60, "RESOURCE_RECYCLE_SHOP"),//资源回收商店
```
- 若 `function_unlock.xlsx` id=60 行配置了客户端大版本/内容版本门槛，则按 `DAILY_SHOP`/`DEEP_SPACE_TREASURE` 模式补传 version 参数（以 xlsx 实际配置为准；若无需版本门槛则用两参构造）。
- index=60 必须与 `function_unlock.xlsx` id=60 一一对应（`FunctionIndex` 既有约束：不一致禁止启动）。
- 不删除/不修改任何既有枚举项。

### DC-2 PlayerOptionParam 命令常量新增（纯增量）
- 新增：
  - `GET_SHOP_EXCHANGE_ITEMS`（列表）
  - `PURCHASE_SHOP_EXCHANGE_ITEM`（购买）
- 命名遵循既有 `GET_*` / `PURCHASE_*` 模式。

### DC-3 AirGetShopListStatus 状态枚举扩展（纯增量）
- `ShopStatusEnum` 新增：
```java
RecycleShop(11)//资源回收商店
```
- index=11 当前空闲（既有枚举 DeepSpaceTreasure=10，9 也空闲但本功能采用 11）。
- `getIndex()` 返回 11，bitmap 位 `1 << 11`。
- 不改动既有枚举的 index。

### DC-4 CommonShopHelper.getShopListStatus 新增分支（纯增量）
- 在 switch 新增：
```java
case RecycleShop:
    openFlag = ResourceRecycleShopHelper.isOpen(player);
    break;
```
- `isOpen(player)` = `FunctionHelper.checkFunctionWithVersion(player, FunctionIndex.RESOURCE_RECYCLE_SHOP)`。
- 不改动既有 case 分支。

### DC-5 ResourceRecycleShopHelper（新建）
- 包：`com.joyfort.minigame.game.helper.air.shop.recycle`
- 不继承 `ActivityCommonShopHelper`（避免继承周期活动耦合），独立实现列表/购买。
- **常量**：
  - `UID_LIFETIME = "RECYCLE"`（固定 uid，终身累计；未来刷新换 uid 即重置）。
- **方法**：

#### DC-5.1 `isOpen(Player player)`
```java
return FunctionHelper.checkFunctionWithVersion(player, FunctionIndex.RESOURCE_RECYCLE_SHOP);
```

#### DC-5.2 `calShopItems(Player, int shopType, JSONObject result, JSONArray itemInfoList, JSONObject currency)`
- Fast-Fail 顺序：
  1. `isOpen(player)` → 否则 `ERROR_CODE_30001_功能未开启`，return false。
  2. `getXLSShopExchangeByType(shopType, contentVersion)` → 空则 `ERROR_CODE_40203_表不存在`，return false。
- 取 `AirShopStock commonShopStock = DailyShopDao.getCommonShop(player, shopType, UID_LIFETIME)`。
  - 若 `!commonShopStock.getUid().equals(UID_LIFETIME)` → `new AirShopStock(UID_LIFETIME, playerID)` + `saveCommonShop`（首次初始化）。
- 逐商品：
  - `stock = good.isUnlimitedBuyLimit() ? -1 : Math.max(0, good.buy_limit - buyCount)`。
  - `itemInfo.put("id", good.getId())`、`itemInfo.put("stock", stock)`。
  - 不下发 `expend`/`content`。
  - **不支持自选商品**：`appendItemInfo` 等价空实现（对应基类 L361-363 默认 no-op），不下发自选相关字段。
  - 货币余量：取首个商品 `DropHelper.dropBaseResInfo(good.expend, contentVersion).get(0)`，`currency.put(costType, ItemHelper.getItemCount(player, cost))`。
- 单流程对象复用：`commonShopStock` 在列表与购买中均通过参数下传，不重复获取（B3.3）。

#### DC-5.3 `buyShopItem(Player, int goodsId, int shopType, int count, JSONObject result, ResultInfo resultInfo)`
- Fast-Fail 顺序（轻量在前，BR-3）：
  1. `shopExchangeConfig = getXLSShopExchangeById(goodsId, contentVersion)` → null 则 `ERROR_CODE_40203`。
  2. `!isUnlimitedBuyLimit() && count > buy_limit` → `ERROR_CODE_2006`。
  3. `!isOpen(player)` → `ERROR_CODE_30001`。
  4. 逐行条件：`function_id>0` → `FunctionHelper.checkFunctionWithVersion(player, FunctionIndex.getById(function_id))`，失败 → `ERROR_CODE_30008_不符合购买条件`。
  5. `parameter>0` → 校验层级/进度（参照既有 `calRule` 模式；回收商店若无层级概念则 `parameter` 配置为 0，校验跳过），失败 → `ERROR_CODE_40201_购买条件不足`。
  6. `shopStock = DailyShopDao.getCommonShop(player, shopType, UID_LIFETIME)`；uid 不匹配则 new。
  7. `!isUnlimitedBuyLimit() && buyNum + count > buy_limit` → `ERROR_CODE_40200`。
  8. `cost = DropHelper.dropBaseResInfo(expend, contentVersion).get(0)`；`cost.setItemCount(cost.getItemCount() * count)`。
  9. `!ItemHelper.isEnough(player, cost)` → `ERROR_CODE_2001`。
  10. `cost.getItemCount() <= 0 && buyNum >= 3` → `ERROR_CODE_40200`（零元购封顶，复用既有防护）。
  11. 构造奖励 `rewards`：**回收商店不支持自选商品**，`selfSelect` 入参忽略，奖励按 `shopExchangeConfig.getContent()` 直接 `DropHelper.dropBaseResInfo(content, contentVersion)`（对应基类 `buildPurchaseRewards` 默认实现 L369-372），`count` 倍后 `ItemHelper.getNoRandomRes` 开随机；背包溢出 → `ERROR_CODE_9001`。`tss`/`ss` 自选固化字段不使用，`afterPurchaseSuccess` 等价空实现（基类 L378-381 默认 no-op）。
- 通过后：
  - `ItemHelper.costOneBaseRes(player, cost, TAOperationType.PURCHASE_COMMON_SHOP_ITEM)`。
  - `ItemHelper.addReward(player, rewardsGain, airCommonRewardsMessage, TAOperationType.PURCHASE_COMMON_SHOP_ITEM)`。
  - 累加 `buyItems.put(goodsId, buyNum + count)`。
  - `DailyShopDao.saveCommonShop(player, shopType, shopStock)`（Redis 即写 + Mongo 节流写）。
  - 回填协议：`collected_*` 字段、`consume_items`、`items`、货币余量 `remainNum = ItemHelper.getItemCount(player, cost)`。
- 单流程对象复用：`shopStock` 设入 `resultInfo`，不重复获取。

### DC-6 ResourceRecycleShopAction（新建）
- 包：`com.joyfort.minigame.game.helper.air.shop.recycle`（或 `action` 子包，对齐既有 `shop.action` 习惯）
- `@Action`，`@Command`（playerLock 参数已废弃，默认锁机制已覆盖，见 project-summary.md）：
  - `GET_SHOP_EXCHANGE_ITEMS` → 解析 `shopType`，调 `ResourceRecycleShopHelper.calShopItems`。
  - `PURCHASE_SHOP_EXCHANGE_ITEM` → 解析 `goodsId`/`count`/`shopType`，调 `buyShopItem`。
- Action 仅做协议解析与基础校验，核心业务在 Helper（proto-rules 2.1/2.2）。

### DC-7 DailyShopDao.deleteCommonShop 补齐（纯增量）
- 现状：`Integer shopTypes[] = {AIR_SHOP_TYPE_1_星际争霸, AIR_SHOP_TYPE_2_盐场}`（L201）。
- 改为：
```java
Integer shopTypes[] = {
    AirParam.AIR_SHOP_TYPE_1_星际争霸, AirParam.AIR_SHOP_TYPE_2_盐场,
    AirParam.AIR_SHOP_TYPE_10, AirParam.AIR_SHOP_TYPE_11,
    AirParam.AIR_SHOP_TYPE_12, AirParam.AIR_SHOP_TYPE_13
};
```
- 仅增量补齐本功能 4 个类型，不追溯修复既有 3/4/5/6/8（EX-2）。
- 清理动作不变：删 Redis key + Mongo `通用商店` entry。

### DC-8 协议设计
- `GET_SHOP_EXCHANGE_ITEMS`：
  - 请求：`shopType`(int, 10/11/12/13)。
  - 响应（字段平铺 result 顶层，无 info 嵌套）：`itemInfoList`（list of `{id, stock}`，stock=-1 不限购）、`endTime`（临时 -1，后续按 shopType 返回结束时间）。不下发 `currency`。
- `PURCHASE_SHOP_EXCHANGE_ITEM`（批量兑换，DC-9）：
  - 请求：`shopType`(int, 10/11/12/13) + `items`（list of `{goodsId, count}`，size≥1，goodsId 不可重复）。
  - 响应（字段平铺 result 顶层，无 info 嵌套）：`consume_items`（与 `collected_items` 同构：`{item_pieces:[{id,count,piece_type}...], items:[itemType,count,...]}`，由 `PlayerHelper.getAirItem` 生成）、`collected_*`（聚合奖励）。`consume_items` 复用既有 `getAirItem` 结构，与 `collected_items` 一致。
- `GET_SHOP_LIST_STATUS`：bitmap bit 11 = 回收商店开启位。
- 不下发 Map 结构，`itemInfoList` 为 list（proto-rules 3.4）。
- 仅下发配置 ID，不下发静态配置详情（proto-rules 3.2）。
- 资源变化显式同步（proto-rules 5）。

### DC-9 批量兑换扩展（PURCHASE_SHOP_EXCHANGE_ITEM）
**语义**：一次请求在同一 `shopType` 下兑换多种商品。`shopType` 顶层不变；`items` 为多条 `{goodsId, count}`。
**约束（人工确认）**：
- `items` 非空、size≥1，否则 `ERROR_CODE_2006`（BR-3 step 0）。
- `items` 内 `goodsId` 不可重复，否则 `ERROR_CODE_2006`（BR-3 step 0）。
- **整体原子**：任一条校验失败 → 整批回滚，不扣耗不发奖（DC-9.1）。
- 扣耗/发奖**聚合后一次性执行**：按货币类型聚合所有条目消耗 → 一次性 `isEnough` + `costOneBaseRes`；所有奖励 drop 合并 → 一次性 `addReward`（DC-9.4）。
- 背包溢出**整体校验**：合并所有奖励算 needBlank，不足 → `9001`（DC-9.4）。
- `consume_items` 支持多货币，复用 `PlayerHelper.getAirItem` 结构（与 `collected_items` 同构，含 `item_pieces` + `items` 扁平数组），不下发违规 Map（proto-rules §3.4）。

**DC-9.1 批量校验顺序（Fast-Fail，整体原子）**
1. `shopType` 白名单 {10,11,12,13}（F1 守卫，Action 层）。
2. `items` 非空且 size≥1；逐条 `count>=1`（F4 守卫，Action 层）→ 失败 `2006`。
3. `items` 内 `goodsId` 不可重复 → 失败 `2006`。
4. `isOpen(player)`（function 60）→ 失败 `30001`。
5. 逐项轻校验（helper 层，循环）：`getXLSShopExchangeById` 存在 → 否则 `40203`；`cfg.getType()==shopType`（F2）→ 否则 `40203`；`cfg.getParameter()>0` fail-closed（F3）→ 否则 `40201`；`cfg.getFunction_id()>0` → `FunctionHelper.checkFunctionWithVersion(player, FunctionIndex.getById(function_id))` 失败 → `30008`（F-A 安全网：回收商店设计设 function_id=0，本检查恒为 no-op，防御 xlsx 误配）。
6. 取 `AirShopStock`（固定 uid，单流程复用）。
7. 逐项总限购：`!unlimited && 已购[goodsId]+count>buy_limit` → `40200`。
8. 逐项零元购封顶：`cost<=0 && 已购[goodsId]+count>3` → `40200`（与 buy_limit 无关；F-B 批量放大封堵，单次大批量不可绕过 3 次封顶）。
9. 聚合消耗：按 itemType 合并所有 cost（单价×count）→ 一次性 `ItemHelper.isEnough` → 不足 `2001`。
10. 聚合发奖：所有 `content` drop、`count` 倍、`getNoRandomRes` 合并 → 背包溢出整体校验 → `9001`。
11. 通过后：一次性 `costOneBaseRes`（按货币聚合）、`addReward`（聚合）、逐项累加 `buyItems`、`saveCommonShop`、回填协议（DC-9.5）。

**DC-9.2 重复 goodsId 检测**
- 用 `Set<Integer>` 记录遍历到的 `goodsId`，命中重复立即 `2006`。
- 不做合并（用户选"禁止"）；客户端需自行去重。

**DC-9.3 单流程对象复用**
- `AirShopStock` 一次 getCommonShop，整个批量流程复用同一对象；逐项 mutate `buyShopItems`，最后一次性 `saveCommonShop`（B3.3）。

**DC-9.4 聚合扣耗与发奖**
- 消耗聚合：`Map<Integer,Long> costAgg`（itemType → 总消耗量）；逐项 `cost = dropBaseResInfo(expend).get(0)` × count 累加。
- 一次性扣：构造每个 itemType 的 `BaseResInfo`，`ItemHelper.costOneBaseRes` 逐货币调用（或聚合调用）；isEnough 改为对聚合后总量校验。
- 发奖聚合：`List<BaseResInfo> rewardsAgg`，逐项 `dropBaseResInfo(content)` × count 后 addAll；`getNoRandomRes(rewardsAgg, player)`；`countNeedBlankSize` 整体；`addReward` 一次性。
- 设计原因：保证整体原子——任一校验失败时无任何 mutation 已发生。

**DC-9.5 协议回填**
- helper 成功返回 `BatchResult{msg, costList}` 载体（不写 `result` 顶层回填字段）；失败返回 null 并写 STATE/code。Action 用 BatchResult 平铺字段到 result 顶层，避免违规 Map 中间态下发、避免 `collected_*` typed List 经 JSONObject 往返丢类型。
- 响应字段平铺在 `result` 顶层（无 `info` 嵌套）：`consume_items` / `collected_*`。
- `consume_items`：与 `collected_items` 同构，复用 `PlayerHelper.getAirItem(player, costList)` 生成 `{item_pieces:[{id,count,piece_type}...], items:[itemType,count,...]}`，不另造结构（与既有奖励结构一致，客户端按统一路径解析）。
- `collected_*`：聚合后的奖励（`AirCommonRewardsMessage`，typed List 直接从 msg 取，不经 JSON 往返）。
- 不下发 `remainNums`/`remainNum`（已废弃；客户端如需余量，通过 `collected_items`/`consume_items` 的 items 数组自行对比，或另行查询）。
- 不下发任何顶层 Map 中间态。

**DC-9.6 兼容性**
- 协议结构变更（`goodsId/count` → `items`）属破坏式变更。但本协议为本次新增、未上线，无旧客户端依赖，故直接替换，无需双协议（proto-rules 7.3：新协议无历史依赖时可直接定稿）。
- `GET_SHOP_EXCHANGE_ITEMS` 不变。`GET_SHOP_LIST_STATUS` 不变。

### DC-10 type=13 舰炮回收（特殊消耗）
**语义**：`shop_exchange.xlsx` 的 `expend` 配 type=13（如 `[{"type":13,"uid":101,"num":100}]`）时，表示该商品消耗舰炮。type=13 的 `uid`/`num` **忽略**（仅占位表示"消耗舰炮"），实际消耗的舰炮由客户端在请求 `items[].uids` 传入——服务端按这些 uuid 从 `MotherShipEquipData.ownedEquips` 批量删除。

**约束（人工确认）**：
- type=13 与其他 expend type（1/5/21 等）**互斥**：一个商品的 `expend` 要么全是 type=13，要么全不是。
- `items[].uids`（`int[]`，每商品独立）：仅当该商品 expend 含 type=13 时必传；非 type=13 商品忽略此字段。
- type=13 商品 `count` 仍 ≥1，但语义为"执行几次舰炮回收"——本期约定 count 恒为 1（批量删除由 uids 数量决定，不按 count 倍乘）。若 count>1，服务端按 1 处理并记录 warn（避免误用）。

**DC-10.1 请求扩展**
- `AirPurchaseResourceRecycleShopItem.Item` 新增字段 `uids`（`List<Integer>`，舰炮 uuid 数组）。
- type=13 商品必传 `uids`（非空）；非 type=13 商品此字段忽略。

**DC-10.2 校验（buyShopItems 内，type=13 商品的特殊校验）**
- 该商品 expend 解析后，若任一条 type==13 → 判定该商品为舰炮回收商品。
- 校验该商品 expend **全是** type=13（互斥）；若混配其他 type → `ERROR_CODE_2006_参数错误`。
- 校验 `uids` 非空 → 否则 `ERROR_CODE_2006_参数错误`。
- 校验 `uids` 内 uuid 不重复 → 否则 `2006`。
- 校验玩家 `MotherShipEquipData.ownedEquips` 拥有所有 `uids` → 否则 `ERROR_CODE_2001_所需道具和材料不足`（舰炮不存在）。

**DC-10.3 执行（mutation 区，type=13 商品的特殊扣除）**
- 不走 `costOneBaseRes`/`costOnePiece`（不按 itemType/pieceType 聚合）。
- 从 `MotherShipEquipData.ownedEquips` 逐个 `remove(uuid)`，然后 `MotherShipHelper.saveMotherShipEquipData(playerID, data, true)` 持久化（强制写 DB，舰炮删除是高价值操作）。
- type=13 商品的消耗**不进 `costAgg`/`costList`**（不参与聚合扣耗 + 不进 `consume_items` 回填——舰炮删除无"数量"语义，回填 `collected_ms_equips` 由发奖侧处理；若需回填删除的舰炮，单独考虑，本期不回填删除明细）。

**DC-10.4 混合批量**
- 一个请求的 `items` 里可同时含 type=13 商品和非 type=13 商品（各自独立扣除，整体原子）。
- 整体原子性不变：所有校验（含 type=13 舰炮拥有校验 + 普通消耗 isEnough）通过后才执行任何 mutation。

**DC-10.5 落库**
- type=13 舰炮删除后：`MotherShipHelper.saveMotherShipEquipData(playerID, data, true)`（舰炮数据独立落库，强制写 DB）。
- 普通 Player 对象资源变更仍走 `getPlayerMapper().update(player)`（DC-9.5）。
- 两者分别落库（舰炮数据在 `MotherShipEquipData`，不在 `Player` 对象内）。

### DC-11 TAOperationType 新增 RECYCLE_SHOP（纯增量，BR-9 / AC-12）
- 在 `TAOperationType` 枚举尾部（`DEEP_SPACE_TREASURE_DRAW(281,...)` 之后、`GM(1001,...)` 之前）新增：
```java
RECYCLE_SHOP(282, PlayerOptionParam.PURCHASE_SHOP_EXCHANGE_ITEM),//资源回收商店购买兑换（shop_exchange type 10/11/12/13）
```
- `type=282` 当前空闲（既有最大值为 281，无 282 占用）。`checkTAOperationTypeRepeat()` 启动强校验会拦截重复值，重复即 `System.exit(1)`，故上线前重复会暴露于测试环境启动阶段。
- 枚举 `des` 取 `PlayerOptionParam.PURCHASE_SHOP_EXCHANGE_ITEM`（与既有同源协议命名一致；该常量已存在，见 `PlayerOptionParam.java:606`）。
- **不进 `excludeTypes`**：`excludeTypes` 仅控制资源流水 `S_ITEM_CHANGE` 是否上报；`RECYCLE_SHOP` 不传入 `ItemHelper.costOneBaseRes/addReward`，不进入资源流水路径，故无需也不应加入 `excludeTypes`。
- **不改写既有 `PURCHASE_COMMON_SHOP_ITEM`（=70）**：资源流水路径（`costOneBaseRes`/`addReward`）继续传 70，零回归。
- 不删除/不修改任何既有枚举项；不改动 `notReportToTA` 判定逻辑。

### DC-12 TAEventParam 新增 2 个事件名（纯增量，BR-9 / AC-12）
- 在 `TAEventParam` 新增 2 个 `public static final String` 常量：
```java
public static final String S_RESOURCE_RECYCLE = "S_RESOURCE_RECYCLE";//资源回收（道具→代币，shop_exchange type 10/12）
public static final String S_SHOP_PURCHASE = "S_SHOP_PURCHASE";//商品购买（代币→商品，shop_exchange type 11/13）
```
- 命名遵循既有 `S_` 前缀 + 大写蛇形风格（与 `S_SHOP_BUY`/`S_ITEM_CHANGE`/`S_ACTIVITY_RECYCLE` 一致）。
- 已核对全文件：`S_RESOURCE_RECYCLE` / `S_SHOP_PURCHASE` 与既有任何常量不重名、不冲突。注意 `S_SHOP_PURCHASE` 与既有 `S_SHOP_BUY` 为不同事件名（语义不同：`S_SHOP_BUY`=商店购买通用，`S_SHOP_PURCHASE`=回收商店商品购买单据），二者并存不互相取代。
- 不删除/不修改任何既有事件名常量。

### DC-13 ResourceRecycleShopHelper 新增 TA 辅助方法（纯增量，BR-9 / AC-12~14）
- 在 `ResourceRecycleShopHelper` 内新增**私有静态**方法，不修改 `TaHelper`/`ItemTaHelper`（项目既有业务模块自带独立 TA 方法的先例，如各 activity helper 内的 TA 上报）。
- 调用 `ThinkingDataUtils.trackFlyEvent(eventName, playerId, json)`（签名：`trackFlyEvent(String eventName, String username, JSONObject json)`，见 `ThinkingDataUtils.java:276`；内部已注入 `server`/`#time`/`#zone_offset`/`isDebug`/`local_ip`，本方法无需再填这些公共字段）。

##### 可测性结构拆分说明（实现期细化，非独立 DC 条款）
- **结构拆分（不改变业务语义）**：项目无 mockito（仅 junit 4.12），无法 mock 静态 `trackFlyEvent` 验证上报内容。故把字段组装抽为 **public static `buildRecycleShopTaJson(Player, int shopType, XLSShopExchange cfg, int count, List<Integer> uids)` 返回 `JSONObject`**（含 `eventName` 字段，供 JUnit 直接断言事件名映射与字段值），`reportRecycleShopTa`（私有）调用它并 `trackFlyEvent`（上报前 `remove("eventName")`，eventName 不进 payload）。
- 字段组装逻辑、字段值、事件名映射与下方 DC-13.1 字段表 / DC-13.2 / DC-13.3 完全一致，仅结构拆分以支持路径 A 纯函数测试。
- 引用说明：DR-8 / TW-3 / AC-12 等跨条引用「DC-13.1」时，一律指向下方 `#### DC-13.1` 签名+字段表+组装代码主体；本小节为该主体的可测性细化说明，不作为独立可引用契约。

#### DC-13.1 `reportRecycleShopTa(Player player, int shopType, XLSShopExchange cfg, int count, List<Integer> uids)`
- 单个 goodsId 上报 1 条事件。`uids` 非 null 表示该商品为 type=13 舰炮回收商品（DC-10）。
- **TA payload 字段表**（字段名最终方案，经人工设计门禁确认，详见 DC-13.4 命名合规说明）：
  | 局部变量 | TA 字段名(key) | 值类型 | 值语义 |
  |---|---|---|---|
  | `playerId` | `playerId` | int | 玩家 ID（全项目统一复用） |
  | `opType` | `opType` | int | 282（`RECYCLE_SHOP.getType()`） |
  | `shopType` | `shopType` | int | 10/11/12/13（入参原样透传） |
  | `costType` | `ctype` | int | 配置表 expend 首条 type（含 type=13 舰炮） |
  | `costId` | `bid` | int | 配置表 expend 首条 uid |
  | `costNum` | `costNum` | int | 消耗数量（复用 `S_SHOP_BUY`，语义一致） |
  | `gainType` | `get_type` | int | 配置表 content 首条 type |
  | `gainId` | `id` | int | 配置表 content 首条 uid |
  | `gainNum` | `num` | int | 产出数量 |
- 字段组装（JSONObject，字段名遵循 BR-9 字段表，与 `ItemTaHelper.ta_change_item` 的 `playerId` 字段同名保持数据端解析一致。**注意**：`put` 的字符串 key 使用既有 TA 重名/复用名（`ctype`/`bid`/`get_type`/`id`/`num`），局部变量名保持 `costType`/`costId`/`gainType`/`gainId`/`gainNum` 不变以减少改动面——局部变量仅在本方法内赋值与传参，不对外暴露，名称不影响 payload）：
```java
JSONObject ta = new JSONObject();
ta.put("playerId", player.getPlayerID());
ta.put("opType", TAOperationType.RECYCLE_SHOP.getType()); // 282
ta.put("shopType", shopType); // 10/11/12/13
// cost 侧（局部变量名不变，仅 put 的 key 改为既有 TA 重名）
ta.put("ctype", costType);
ta.put("bid", costId);
ta.put("costNum", costNum);
// gain 侧（局部变量名不变，仅 put 的 key 改为既有 TA 重名/本次新造）
ta.put("get_type", gainType);
ta.put("id", gainId);
ta.put("num", gainNum);
String eventName = (shopType == AirParam.AIR_SHOP_TYPE_10_通用兑换商店
        || shopType == AirParam.AIR_SHOP_TYPE_12_机魂兑换商店)
        ? TAEventParam.S_RESOURCE_RECYCLE   // 10/12 资源回收
        : TAEventParam.S_SHOP_PURCHASE;     // 11/13 商品购买
ThinkingDataUtils.trackFlyEvent(eventName, player.getPlayerID(), ta);
```
- 事件名映射：shopType 10/12 → `S_RESOURCE_RECYCLE`；shopType 11/13 → `S_SHOP_PURCHASE`。映射用常量判定，不硬编码数值（shopType 入参已由 Action 层白名单 {10,11,12,13} 守卫，DC-9.1 step1）。
- 整个方法体包 `try-catch`，异常仅 `log.warn` 不抛出（TA 上报失败不得影响购买主流程；与 `ItemTaHelper.ta_change_item` 的 catch-and-log 策略一致）。

#### DC-13.2 cost 侧取值规则
- **命名约定**：本节 `costType`/`costId`/`costNum` 为**局部变量名**（保持不变以减少改动面），其值分别作为 payload 字段 `ctype`/`bid`/`costNum` 上报（DC-13.1 字段表）。取值逻辑不变，只改 payload key。
- 取值原则：**type/id 直接读配置表 `cfg.expend` 首条原始字段，数量经 `DropHelper.dropBaseResInfo` 解析取 `itemCount` 后 ×count 倍乘**。与配置表 `[{"type":1,"uid":412,"num":100}]` 字段一一对应，普通道具/代币也有具体 uid（非 0）。
- **非 type=13 商品**：
  - `JSONObject exp0 = cfg.expend.getJSONObject(0);`（expend 经 `checkInitData` 约束必为单条 size==1，首条展平无歧义）
  - `costType = exp0.getIntValue("type");`（配置表原始 type）
  - `costId = exp0.getIntValue("uid");`（配置表原始 uid；普通道具/代币即具体物品 id，非 0）
  - `BaseResInfo c = DropHelper.dropBaseResInfo(cfg.expend, contentVersion).get(0);`
  - `costNum = (int)(c.getItemCount() * count);`（`c.getItemCount()` 为单价，`×count` 倍乘取实际数量；`BaseResInfo.itemCount` 为 double，回收商店资源均为整数，强转 int）
- **type=13 商品**（`containsExpendType13(cfg.expend)` 为真，`uids` 非 null）：
  - `costType = 13;`（固定，舰炮 drop type）
  - `costId = cfg.expend.getJSONObject(0).getIntValue("uid");`（取 expend 配置原始 uid，即舰炮模板 id）
  - `costNum = uids.size();`（本次删除的舰炮数量；type=13 的 `count` 已归一为 1（DC-10），批量删除由 uids 数量决定，数量不经 drop 解析、不 ×count）

#### DC-13.3 gain 侧取值规则（统一，不分 type=13）
- **命名约定**：本节 `gainType`/`gainId`/`gainNum` 为**局部变量名**（保持不变以减少改动面），其值分别作为 payload 字段 `get_type`/`id`/`num` 上报（DC-13.1 字段表）。取值逻辑不变，只改 payload key。
- **content 必为单条**：由 DC-15（checkInitData 对 type 10/11/12/13 的 `content.size()==1` 约束）保证，与 `expend` 单条对称，gain 侧取首条展平无歧义。
- 取值原则与 cost 侧一致：**type/id 直接读配置表 `cfg.content` 首条原始字段，数量经 `DropHelper.dropBaseResInfo` 解析取 `itemCount` 后 ×count 倍乘**。
- `JSONObject con0 = cfg.content.getJSONObject(0);`
  - `gainType = con0.getIntValue("type");`（配置表原始 type）
  - `gainId = con0.getIntValue("uid");`（配置表原始 uid；普通道具/代币即具体物品 id，非 0）
- `BaseResInfo g = DropHelper.dropBaseResInfo(cfg.content, contentVersion).get(0);`
  - `gainNum = (int)(g.getItemCount() * count);`（`g.getItemCount()` 为单价 ×count 倍乘取实际数量）
- type=13 商品的 gain 侧同此规则（BR-9 / AC-14）：type=13 仅 cost 侧特殊取值，gain 侧统一按 content 原始 type/uid + 实际数量。
- **content 为空/首条缺失的兜底**：若 `cfg.content` 为 null/empty 或 `dropBaseResInfo` 返回空列表，跳过该 goodsId 上报并 `log.warn`（防御 xlsx 误配；正常商品由 checkInitData 保证 content 非空且单条（DC-15），此分支仅作防御性兜底，运行期不期望进入）。

#### DC-13.4 字段命名合规说明（B6，BR-9）
本节满足 `coding-style.md` B6（L332-338）"字段名必须在设计阶段确认 / 字段名优先复用 / 未确认不得落地"约束，对 DC-13.1 字段表的命名来源与值类型决策逐条留痕。本说明为纯合规补充，不改变 DC-13.1/DC-13.2/DC-13.3 既定字段值或取值逻辑。

- **命名方案概述**：本次 payload 字段名采用"最大化复用既有 TA 重名 + 必要时新造"策略。原对称驼峰名（`costType`/`costId`/`gainType`/`gainId`/`gainNum`）改为既有 TA 重名（`ctype`/`bid`/`get_type`/`id`/`num`），`costNum`/`shopType`/`opType`/`playerId` 不变。**本字段名方案经人工设计门禁确认；用户已知悉 `ctype`/`bid`/`id`/`num` 的同名异义风险并决定复用，以最大化复用既有字段名、降低数据端新增 schema 字段数。**

- **复用既有字段（语义一致，B6"字段名优先复用"）**：
  - `playerId`：全项目统一约定（`ItemTaHelper.java:71` `ta.put("playerId", playerId)`、`SaltFieldTAHelper` 等同类 TA 方法均用此名），本事件直接复用，保持账号关联与数据端解析一致。
  - `costNum`：`S_SHOP_BUY` 既有字段（`DailyShopHelper.java:399` `ta.put("costNum", cost.getItemCount())`、`ActivityTAHelper.java:176` 同名），语义同为"消耗数量"，直接复用。✅ 语义一致，无同名异义风险。

- **复用既有 TA 重名（同名异义，用户已知悉并决定承担风险，经设计门禁确认）**：
  - `ctype`：本次语义=配置表 expend 首条 type（物品类型，含 type=13 舰炮）。既有语义=①`ItemTaHelper.ta_change_item` 的 `cType`（增减方向 1减/2增）②盐场 `SaltFieldTAHelper` 的 `ctype`（比赛类型 1周赛/2月赛）。与本次"物品类型"同名异义。用户决定复用。
  - `bid`：本次语义=配置表 expend 首条 uid（物品模板 id）。既有语义=战场服 id / 战斗唯一 id / 邮件业务 id（实体域不同）。用户决定复用。
  - `id`：本次语义=配置表 content 首条 uid（产出物品 uid）。既有语义=高度重载（各事件主体主键）。用户决定复用为 gain 物品 uid。
  - `num`：本次语义=产出数量。既有语义=严重重载（变化量/积分/层数/人数等）。用户决定复用为产出数量。

- **本次新造字段（既有不存在，B6"未确认不得落地"已满足）**：
  - `get_type`：全代码库 0 匹配（grep 核实不存在），本次新造。用户指定采用下划线风格（与既有 `get_type` 不冲突，因不存在）。语义=配置表 content 首条 type。新造理由：gain 侧需要一个未重名的 type 字段名，用户指定此名。
  - 注意：本次新造仅 `get_type` 1 个；`ctype`/`bid`/`id`/`num` 均为复用既有重名（非新造）。

- **字段名复用既有范式（值类型与既有同类约定一致）**：
  - `shopType`：字段名复用 `S_SHOP_BUY` 既有范式（`DailyShopHelper.java:395` `ta.put("shopType","daily")`、`ActivityTAHelper.java:172` `ta.put("shopType", shopTypeEnum.getType())`）。值类型差异说明见下方"值类型决策"——本次为 int(10/11/12/13)，既有 `S_SHOP_BUY` 内部本就混用字符串（DailyShopHelper）与 int（ActivityTAHelper via `ShopTypeEnum.getType()`），字段名复用符合 B6，值类型差异由独立事件 schema 解析承载。
  - `opType`：字段名复用 `TaHelper.ta_s_xxx` 范式（既有自定义事件 `opType` 字段约定）。值为 int `TAOperationType.RECYCLE_SHOP.getType()`=282，与 `TaHelper` 字符串值（"S_xxx"）不同，理由同 `shopType`——独立事件 schema 解析（见下方"值类型决策"）。

- **展平决策（非命名问题）**：BR-9 要求"cost/gain 两侧各展平为单值（type/id/num 三字段）"，而既有产出侧范式全是结构化对象（`add_items` / `collected_items` / `code_rewards` 等 list/object 形态），无展平单值先例可复用。展平决策（方案 A，见 DR-8"字段展平单字段"）使 cost/gain 各需 3 个单值字段名——本节解决的是这 6 个字段的命名来源（复用重名 vs 新造），展平本身的合理性见 DR-8。

- **值类型决策（经设计门禁确认）**：
  - `shopType` 用 int（10/11/12/13）：与 `AirParam` 常量（`AIR_SHOP_TYPE_10_通用兑换商店` 等）值类型一致，业务代码全程 int（Action 白名单、helper 入参、XLSShopExchange.type 均为 int），避免 string↔int 转换。
  - `opType` 用 int（282）：取 `TAOperationType.RECYCLE_SHOP.getType()`，与 `ItemTaHelper.java:72` `ta.put("type", type.getType())` 的"枚举 .getType() 取 int"值类型范式一致（字段名不同见 DR-8，值类型范式一致）。
  - 数据端为 `S_RESOURCE_RECYCLE`（shopType 10/12）/ `S_SHOP_PURCHASE`（shopType 11/13）两个独立新事件各自声明独立 schema（int 值），不与 `S_SHOP_BUY`（混用 string/int）/ `TaHelper` 字符串值事件混用——独立事件名即独立 schema 边界，值类型差异不跨事件污染。**同名异义风险缓解**：`ctype`/`bid`/`id`/`num` 的同名异义通过独立事件名 `S_RESOURCE_RECYCLE`/`S_SHOP_PURCHASE` 隔离 schema 边界，数据端按事件名解析各自字段集，不与 `S_ITEM_CHANGE`/`S_SHOP_BUY`/盐场等事件的同名字段混用。此决策经设计门禁确认。

- **留痕**：
  - 本字段名方案（`ctype`/`bid`/`costNum`/`get_type`/`id`/`num` + 不变的 `shopType`/`opType`/`playerId`）经人工设计门禁确认。
  - 用户已知悉 `ctype`（ItemTaHelper cType 增减方向 / 盐场 ctype 比赛类型）、`bid`（战场/战斗/邮件业务 id）、`id`（各事件主体主键）、`num`（变化量/积分/层数/人数）的同名异义风险，并决定复用以最大化复用既有字段名。
  - `get_type` 为本次新造（全代码库 0 匹配），用户指定下划线风格。
  - `costNum` 复用 `S_SHOP_BUY`，语义一致，无同名异义风险。

- **证据索引**：
  - `coding-style.md` B6（L332-338）：字段命名三约束（设计阶段确认 / 优先复用 / 未确认不得落地）。
  - `ItemTaHelper.java:71-78`：`playerId` / `type`（.getType() int）/ `cType`（增减方向，非物品类型）/ `itemType` / `num` 字段约定，证明 `playerId` 全项目统一 + int 值范式先例 + `cType` 既有语义（增减方向，本次 `ctype` 同名异义）。
  - `DailyShopHelper.java:395-403`：`S_SHOP_BUY` 的 `shopType`（string）+ `costNum` 字段范式。
  - `ActivityTAHelper.java:169-179`：`S_SHOP_BUY` 的 `shopType`（int via `ShopTypeEnum.getType()`）+ `costNum` 字段范式，证明 `shopType` 字段名跨值类型复用先例。
  - `SaltFieldTAHelper`：`ctype`（比赛类型 1周赛/2月赛）既有语义，证明本次 `ctype`（物品类型）同名异义。
  - grep 核实：`get_type` 全代码库 0 匹配（本次新造）；`ctype`/`bid`/`id`/`num` 既有重名已核实。
  - DR-8"opType 字段名差异"（见下节）：`opType` 字段名由 BR-9 指定、独立事件不混用，本说明段补充"经设计门禁确认"，与本条一致无冲突。

### DC-14 buyShopItems 调用点（mutation 成功后逐 goodsId 上报，BR-9 / AC-12~14）
- **触发位置**：`buyShopItems` mutation 区全部成功并持久化之后、`return new BatchResult(msg, costList)` 之前（即现有代码 L520 舰炮落库 try-catch 之后、L525 `costList` 构造之前）。校验失败/聚合扣耗前/`update(player)` 失败回滚/舰炮落库异常（已落库不回滚）的任何失败分支**均不发** TA 事件——TA 上报仅在"购买完整成功"后触发，保证单据与实际生效一致。
- **上报循环**：遍历 `cfgs`/`counts`/`uidsCollected` 三张平行列表（已在 DC-9.1 step5 校验期收集），逐 goodsId 调 `reportRecycleShopTa`：
```java
// DC-14: TA 自定义事件上报（mutation 全部成功 + 持久化之后）
for (int i = 0; i < cfgs.size(); i++) {
    XLSShopExchange cfg = cfgs.get(i);
    int count = counts.get(i)[1];
    List<Integer> uids = uidsCollected.get(i); // null=非 type=13
    reportRecycleShopTa(player, shopType, cfg, count, uids);
}
```
- **count 倍乘说明**：循环内 `count` 取 `counts.get(i)[1]`——该值在 DC-10.2 已对 type=13 商品归一为 1（非 type=13 保持原 count）。`costNum`/`num`（payload 字段名，局部变量为 `costNum`/`gainNum`）的 `×count` 倍乘（DC-13.2/DC-13.3）均使用此归一后的 count，与 mutation 区实际扣耗/发奖的 count 一致（mutation 区 type=13 走 uids 删除、非 type=13 走 `×count` 聚合，TA 上报语义对齐）。
- **零元购处理**（BR-9 / AC-13）：cost 字段仍按 expend 展平记录，不跳过打点。零元购 `cost<=0` 时 `dropBaseResInfo(expend).get(0).getItemCount()=0`，`costNum = 0 × count = 0`，`ctype`/`bid`（局部变量 `costType`/`costId`）仍按 expend 配置填入。TA 事件照常上报（记录"零消耗兑换"单据），与零元购封顶校验（DC-9.1 step8）互不影响。
- **批量多条**：一个请求内 `items` 含 N 条 goodsId → 上报 N 条 TA 事件，每条独立 JSONObject（不聚合、不合并）；逐条 `trackFlyEvent` 调用。批量原子性不影响 TA——mutation 全成功才进循环，故 N 条要么全发要么不发。
- **不重复解析性能**：`dropBaseResInfo(cfg.expend/content)` 在 TA 循环内重新调用一次/goodsId（mutation 区已调过但未保留 per-goods 结果）。回收商店单请求 N 较小（客户端批量大小有限），重新解析成本可接受；若未来 N 增大可优化为复用 mutation 区已解析的 `itemCosts`/per-goods rewards，本期不预先优化。

### DC-15 XLSShopExchange.checkInitData 扩展（content 单条约束，纯增量）
- 对 type 10/11/12/13（`AirParam.AIR_SHOP_TYPE_10_通用兑换商店` / `AIR_SHOP_TYPE_11_通用商店` / `AIR_SHOP_TYPE_12_机魂兑换商店` / `AIR_SHOP_TYPE_13_机魂商店`）新增 `content.size()==1` 约束，与既有 `expend.size()==1` 约束（checkInitData L49-53）对称。
- **约束位置**：置于 checkInitData 现有 content 逐条 `num>0` 校验（L66-71）之前；仅对回收商店 4 类型生效，其他类型 content 仍按现状（逐条 `num>0`，不约束条数）。
- **判断条件**：`type ∈ {10,11,12,13} && content.size() != 1`。
- **失败处理风格**：与既有 expend 单条约束一致——
```java
if ((type == AirParam.AIR_SHOP_TYPE_10_通用兑换商店 || type == AirParam.AIR_SHOP_TYPE_11_通用商店
        || type == AirParam.AIR_SHOP_TYPE_12_机魂兑换商店 || type == AirParam.AIR_SHOP_TYPE_13_机魂商店)
        && content.size() != 1) {
    log.error("shop_exchange.xlsx表的content不合法,回收商店(type 10/11/12/13)必须且只能配置一种商品内容, id={}, type={}", id, type);
    return false;
}
```
`checkInitData` 返回 false 会停止加载并关闭应用（与既有 expend 约束同等效力，见类注释 L37-38）。
- **影响面**：纯增量校验，仅 type 10/11/12/13 生效；已核对现有 32 行配置 content 全单条、expend 全单条，加约束零副作用、启动不报错；服务端策划目录当前无 type 10-13 配置行，约束对未来同步过来的配置生效。
- **目的**：保证 TA gain 侧取 `content` 首条展平无歧义（与 expend 对称），支撑 DC-13.3 / DR-8 的"首条展平"取值规则。
- 引用：BR-9（字段取值来源 content 首条）、AC-12（字段展平）。与 DC-11~14 / DR-6 / DR-8 / TW-3 在"content 单条"表述上一致。

## 4. 设计规则

### DR-1 常驻商店与周期商店隔离
- 回收商店不继承、不调用 `ActivityCommonShopHelper`，不依赖 `CycleActivitySubHelper`/`XLSActivityCycleSubConfig`/`calIssueNo`/`isPlayerActivityRoundLatest`。
- `isOpen` 仅判 function 60，不判周期活动开启。

### DR-2 复用而非重写
- 持久化复用 `DailyShopDao.getCommonShop/saveCommonShop` + `AirShopStock` + `CommonShopEntry`。
- 不限购判定复用 `XLSShopExchange.isUnlimitedBuyLimit()`（DR-1 of ShopExchangeBuyLimitUnlimited）。
- 资源操作复用 `ItemHelper.isEnough/costOneBaseRes/addReward`、`DropHelper.dropBaseResInfo`。
- 不新增 Redis key（复用 `PlayerHelper.getShopStockKey`，按 shopType 隔离）。
- 不新增 Mongo collection（复用 `CommonShopEntry`）。

### DR-3 uid 固定实现终身累计
- `UID_LIFETIME = "RECYCLE"` 固定串，不随日期/轮次变化。
- 未来刷新机制：刷新动作换 uid（如刷新号/时间戳）即清空已购记录，实现"随刷新重置"。本期不实现刷新，故 uid 恒定。

### DR-4 不扩展 AirShopStock
- 本期无刷新，`AirShopStock` 现有字段（`uid`/`buyShopItems`/`tss`/`ss`/`lastToDB`）足够。
- 不新增 `refreshNum`/`refreshTime` 字段（避免持久化结构变更与兼容负担）。未来刷新功能再评估是否扩展或新建模型。
- `tss`/`ss` 自选固化字段本功能不使用（回收商店不支持自选商品，见 DR-7），`buyShopItems` 为唯一使用的购买记录字段。

### DR-7 回收商店不支持自选商品
- 回收商店商品为固定兑换（消耗 A 资源→获得 B 资源），不支持 `content` 含可选奖励的自选机制。
- `selfSelect` 入参忽略；`appendItemInfo`/`afterPurchaseSuccess` 等价基类默认空实现；`tss`/`ss` 不读写。
- 奖励按 `content` 直接 `DropHelper.dropBaseResInfo`（对应基类 `buildPurchaseRewards` 默认实现）。
- 若未来策划需要自选商品，须回到设计门禁评估是否继承/复用自选链路，不在本期实现。

### DR-5 错误码复用
- 不新增业务错误码，全部复用通用码（B2.2）：30001/40203/2006/40200/2001/9001/30008/40201/5001。
- 同方法不同失败分支不复用同一码（B2.1）：单次超限=2006、总限购超限=40200、零元购封顶=40200（语义同为"数量超限"，与既有 ActivityCommonShopHelper 一致）。

### DR-6 TA 埋点（资源流水 + 自定义事件双轨）
- **资源流水（S_ITEM_CHANGE）不变**：`costOneBaseRes` / `addReward` 仍传 `TAOperationType.PURCHASE_COMMON_SHOP_ITEM`（=70，与 ActivityCommonShopHelper 一致），既有资源增减打点零回归。`PURCHASE_COMMON_SHOP_ITEM` 不在 `excludeTypes`，资源流水照常上报。
- **新增独立自定义 TA 事件**（BR-9 / AC-12~14）：为 `PURCHASE_SHOP_EXCHANGE_ITEM` 按 shopType 分流两类自定义事件，详见 DC-11~DC-14、DR-8。新增 `TAOperationType.RECYCLE_SHOP`（=282）仅用于这 2 个新事件的 `opType` 字段，不传入 `ItemHelper.costOneBaseRes/addReward`（资源流水路径不走 282）。
- 两条路径职责分离：资源流水记"玩家资源增减明细"，自定义事件记"回收/购买业务单据（含 shopType/cost/gain 展平）"，数据端各按独立事件解析。

### DR-8 TA 打点设计规则（BR-9 / AC-12~14）
- **不改资源流水**：`RECYCLE_SHOP`(282) 仅用于自定义事件的 `opType` 字段；`costOneBaseRes`/`addReward` 继续传 `PURCHASE_COMMON_SHOP_ITEM`(70)，资源流水 `S_ITEM_CHANGE` 路径与既有行为完全一致（零回归）。
- **TA 方法归属 helper 内**：新增 TA 辅助方法为 `ResourceRecycleShopHelper` 私有静态方法，不修改 `TaHelper`/`ItemTaHelper`。理由：项目既有业务模块（多个 activity helper）自带独立 TA 上报方法为先例；本功能 TA 字段（shopType/cost/gain 展平）与 `ItemTaHelper.ta_change_item` 的资源增减语义不同，强行上浮到 `ItemTaHelper` 会污染通用物品流水方法。
- **触发时机约束**：仅在 `buyShopItems` mutation 区全部成功（聚合扣耗 + 舰炮 in-memory 删除 + 聚合发奖 + 购买记录累加 + `saveCommonShop` + `update(player)` + 舰炮落库）之后上报。任何校验失败分支、`update(player)` 失败回滚分支均不发；舰炮落库异常（player 已落库不回滚）分支视为购买成功，照常上报（购买已生效，TA 单据应反映生效结果）。
- **type=13 取值规则**：cost 侧 type/id 取配置表 `expend` 原始字段（payload 字段 `ctype=13`、`bid=expend.uid`，局部变量 `costType`/`costId`），数量不走 drop 解析，直接 `costNum=uids.size()`；gain 侧与非 type=13 一致（取 `content` 原始 type/uid + drop 解析数量）。type=13 的 `count` 已归一为 1（DC-10），`costNum` 直接取 `uids.size()`，不额外 ×count。
- **字段展平单字段**：payload 字段 `ctype`/`get_type`（局部变量 `costType`/`gainType`）取配置表原始 type，`bid`/`id`（局部变量 `costId`/`gainId`）取配置表原始 uid（普通道具/代币也有具体 uid，非 0），`costNum`/`num`（局部变量 `costNum`/`gainNum`）经 `DropHelper.dropBaseResInfo` 解析取 `itemCount` 后 ×count 倍乘；与配置表 `[{"type":1,"uid":412,"num":100}]` 字段一一对应。不沿用配置表数组形态，展平为单字段；每 goodsId 上报 1 条事件。`expend`/`content` 必为单条（expend 由 checkInitData 既有约束、content 由 DC-15 对 type 10/11/12/13 新增约束，二者对称），gain 侧取首条展平无歧义。content 为空的异常配置跳过上报 + `log.warn`（防御，运行期不期望进入）。
- **零元购不跳过打点**：cost<=0 时 `costNum`=0，`ctype`/`bid`（局部变量 `costType`/`costId`）仍按 expend 配置填入，TA 事件照常上报（记录零消耗兑换单据）。
- **opType 字段名差异**：本事件 `opType` 字段名（BR-9 字段表指定）与 `ItemTaHelper.ta_change_item` 的 `type` 字段名不同——这是 BR-9 明确要求的自定义事件字段命名，数据端按 `S_RESOURCE_RECYCLE`/`S_SHOP_PURCHASE` 两个独立事件名各解析其字段集，不与 `S_ITEM_CHANGE` 混用。`playerId` 字段名与 `ItemTaHelper` 一致，保持账号关联。

## 5. 回归与验证

### TW-1 路径 A（JUnit，纯逻辑）
- `ResourceRecycleShopHelper.isOpen`：function 60 解锁/未解锁两种返回。
- `stock` 计算：`buy_limit=-1` → -1；`buy_limit>0` → max(0, limit-buyCount)。
- 限购校验：`!isUnlimitedBuyLimit() && buyNum+count>limit` 命中；`-1` 跳过。
- 零元购封顶：`cost<=0 && buyNum>=3` 命中，与 `buy_limit` 无关。
- 对应 AC-1、AC-5（部分）、AC-6（部分）、AC-8。

### TW-2 路径 B（JSP/Tomcat，业务闭环）
- function 60 未解锁：列表/购买返回 30001；`GET_SHOP_LIST_STATUS` bit11=0（AC-2）。
- 解锁后：4 类型列表 stock 正确、不下发配置详情（AC-4）。
- 10/12 不限购可超额购买、stock=-1（AC-5）。
- 11/13 终身限购买满后 40200、stock 递减至 0（AC-6）。
- 购买后扣消耗/发奖/持久化(Redis+Mongo)/协议资源同步（AC-7）。
- 零元购 3 次封顶（AC-8）。
- 消耗不足 2001、背包满 9001、商品不存在 40203（AC-9）。
- 删号后 Redis/Mongo 清除（AC-10）。
- 既有周期商店行为不变（AC-11，回归）。
- **前置依赖**：`function_unlock.xlsx` id=60 行已配置（需求已确认）；`shop_exchange.xlsx` 含 type 10/11/12/13 配置行；`FunctionIndex` id=60 与 xlsx 一致（否则启动失败）。

### TW-3 路径 A/B TA 打点测试要点（BR-9 / AC-12~14）
- **路径 A（JUnit，纯逻辑，mock `ThinkingDataUtils.trackFlyEvent`）**：
  - 事件名映射：shopType=10/12 → `S_RESOURCE_RECYCLE`；shopType=11/13 → `S_SHOP_PURCHASE`（DC-13.1）。
  - 字段展平：cost/gain 的 type/id 取配置表 `expend`/`content` 首条原始 type/uid 字段（payload：`ctype=配置表expend.type`、`bid=配置表expend.uid`、`get_type=配置表content.type`、`id=配置表content.uid`，局部变量名 `costType`/`costId`/`gainType`/`gainId`），`costNum`/`num`（局部变量 `costNum`/`gainNum`）经 drop 解析取 `itemCount×count`（DC-13.2/DC-13.3）；type=13 时 `costNum=uids.size()`。
  - type=13 取值：payload `ctype=13`、`bid=配置表expend.uid`、`costNum=uids.size()`；gain 侧取配置表 content 原始 type/uid + 实际数量不变（DC-13.2/AC-14）。
  - count 倍乘：非 type=13 `costNum`/`num`（局部变量 `costNum`/`gainNum`）= 单价 × count；type=13 `count` 归一为 1，`costNum=uids.size()` 不额外倍乘（DC-14）。
  - 批量多条：`items` 含 N 条 goodsId → 上报 N 条事件，逐条独立 JSONObject（DC-14）。
  - 失败不发：校验失败（40203/2006/40200/2001/9001/30001/30008/40201）、`update(player)` 失败回滚 → 0 条 TA 事件（DC-14 触发位置约束）。
  - 零元购：cost<=0 时 costNum=0，事件照常上报不跳过（DC-14 / AC-13）。
  - opType=282（`RECYCLE_SHOP.getType()`）、`playerId=player.getPlayerID()`、`shopType` 入参原样透传。
  - 对应 AC-12（事件名映射 + 字段展平）、AC-13（零元购打点）、AC-14（type=13 取值）。
- **路径 B（JSP/Tomcat，业务闭环）**：
  - 启动校验：`TAOperationType.checkTAOperationTypeRepeat()` 对新增 282 不报重复退出（启动成功）；282 不在 `excludeTypes`（`notReportToTA(RECYCLE_SHOP)=false`，虽本功能不依赖此判定）。
  - 启动期 content 单条拦截（DC-15）：type 10/11/12/13 配置 `content` 多条时，`XLSShopExchange.checkInitData` 返回 false 并 `log.error`，系统停止加载/关闭应用（与既有 expend 单条约束同等效力）；type 10/11/12/13 配置 content 单条时启动正常。保证运行期 content 恒单条，支撑 DC-13.3/DR-8 首条展平取值无歧义。
  - 资源流水回归：购买后 `S_ITEM_CHANGE` 仍以 `type=70`（`PURCHASE_COMMON_SHOP_ITEM`）上报，与既有 ActivityCommonShopHelper 一致（DR-6 零回归）。
  - 业务闭环：shopType 10/12 购买触发 `S_RESOURCE_RECYCLE`、11/13 购买触发 `S_SHOP_PURCHASE`，字段值与实际扣耗/发奖一致（人工抽检 TA 日志或 mock 桩）。
  - type=13 舰炮回收闭环：`uids` 删除成功后 `S_RESOURCE_RECYCLE`（shopType=12）或 `S_SHOP_PURCHASE`（shopType=13）上报，payload `ctype=13`/`bid=舰炮模板uid`/`costNum=uids数量`（AC-14）。
- **测试挂钩**：路径 A 用 `Mockito.spy(ThinkingDataUtils.class)` 或对 `trackFlyEvent` 打桩捕获 `eventName`+`JSONObject` 参数断言；`ThinkingDataUtils.trackFlyEvent` 为静态方法，建议用 `mockito-inline` 静态 mock（项目既有静态工具 mock 先例）。路径 B 可在测试环境开 `ThinkingDataUtils.isDebugModel` + 本地日志目录观察 `linkEntry.track` 调用，或通过 `trackFlyEvent` 内 `log.error` 异常分支反向验证正常路径无异常。

## 6. 风险点

- 风险：`function_unlock.xlsx` id=60 若配置了版本门槛，`FunctionIndex` 枚举须用带 version 的构造，否则 `checkFunctionWithVersion` 版本判断异常。缓解：实现时核对 xlsx id=60 行的版本列，对齐 `DEEP_SPACE_TREASURE` 模式。
- 风险：`ShopStatusEnum` index=9 必须确认当前确实空闲（既有枚举 DeepSpaceTreasure=10，9 被跳过）。缓解：DC-3 已核实；实现时再次确认枚举无 index=9 项。
- 风险：回收商店若误被配置 `function_id` 指向未定义 FunctionIndex，`FunctionIndex.getById` 返回 ERROR，校验异常。缓解：依赖 `XLSShopExchange.checkDependentData` 跨表校验（既有）；本期不新增该校验。
- 风险：未来刷新功能上线时若直接复用 `AirShopStock` 加 `refreshNum` 字段，需处理新旧节点混跑兼容（B3.7）。缓解：DR-4 本期不扩展字段，将兼容评估推迟到刷新功能设计阶段。
