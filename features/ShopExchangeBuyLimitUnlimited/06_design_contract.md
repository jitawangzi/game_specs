# ShopExchangeBuyLimitUnlimited 服务端设计契约

## 1. 文档目的

沉淀"仅对 `type 10/12` 允许 `XLSShopExchange.buy_limit = -1` 表示不限购"的技术口径，确保校验、运行时限购语义、库存展示三处一致，且对老逻辑零影响。

## 2. 影响面分析

`XLSShopExchange.buy_limit` 在运行时被强制的路径全量清单：

| 路径 | 文件 | 是否改动 | 原因 |
|---|---|---|---|
| 校验 | `XLSShopExchange.checkInitData` L42 | 是 | 放行 type 10/12 的 -1 |
| 红点/可购扫描 | `ActivityCommonShopHelper` L88 | 是 | -1 不应被跳过 |
| 库存展示 | `ActivityCommonShopHelper` L159 | 是 | -1 下发 stock=-1 |
| 单次数量上限校验 | `ActivityCommonShopHelper` L184 | 是 | count > -1 恒真，-1 需跳过 |
| 购买限购校验 | `ActivityCommonShopHelper` L247 | 是 | -1 不阻断购买 |
| 零元购 3 次上限 | `ActivityCommonShopHelper` L270 | 否 | 按需求仍生效 |
| 红点/库存/购买 | `DeepSpaceTreasureShopHelper` L101/204/320/360/378 | 否 | 仅 type 8，-1 永不合法 |
| 库存展示 | `PlayerProcessImpl` L25560/25596 | 否 | 仅 type 2/3，-1 永不合法 |
| 限购校验 | `CameBackExchangeHelper` L59/155 | 否 | 用 `XLSShopExchangeConfig`(type==1)，-1 永不合法 |

`DeepSpaceTreasureShopHelper`、`PlayerProcessImpl` type 2/3、`CameBackExchangeHelper` 三者的类型集合与 {10,12} 不相交，`checkInitData` 保证它们运行时 `buy_limit` 必为正数，故不动，避免引入无意义改动与风险。

## 3. 设计契约

### DC-1 AirParam 常量（纯增量）
- 新增：
  - `AIR_SHOP_TYPE_10 = 10`
  - `AIR_SHOP_TYPE_12 = 12`
- 仅用于 `checkInitData` 类型判断。不在此处定义 11/13（不在本功能范围）。
- 不删除/不修改任何既有常量。

### DC-2 XLSShopExchange 不限购判定方法
- 新增实例方法：
```java
/** buy_limit == -1 表示不限购（仅 type 10/12 合法，由 checkInitData 保证） */
public boolean isUnlimitedBuyLimit() {
    return buy_limit == -1;
}
```
- 设计意图：集中 `-1` 语义，供 `ActivityCommonShopHelper` 复用，避免 `-1` 魔法值散落；未来若新商店路由到新 Helper 亦可复用。

### DC-3 checkInitData 校验改写
- 原逻辑（L42）：
```java
if (buy_limit <= 0) {
    log.error("shop_exchange.xlsx表的buy_limit不合法");
    return false;
}
```
- 新逻辑：
```java
// buy_limit：正数=限购次数；仅 type 10/12 允许 -1 表示不限购
if (buy_limit <= 0 && !(buy_limit == -1
        && (type == AirParam.AIR_SHOP_TYPE_10 || type == AirParam.AIR_SHOP_TYPE_12))) {
    log.error("shop_exchange.xlsx表的buy_limit不合法, id={}, type={}, buy_limit={}", id, type, buy_limit);
    return false;
}
```
- 语义等价性：`buy_limit > 0` 时 `buy_limit <= 0` 为 false，短路直接通过，老逻辑不变。

### DC-4 ActivityCommonShopHelper 红点扫描（L88）
- 原：`if(buyCount >= good.buy_limit){ continue; }`
- 新：`if(!good.isUnlimitedBuyLimit() && buyCount >= good.buy_limit){ continue; }`
- `-1` 商品永不跳过（始终可购买）。

### DC-5 ActivityCommonShopHelper 库存展示（L159）
- 原：`itemInfo.put("stock", Math.max(0, good.buy_limit - buyCount));`
- 新：
```java
int stock = good.isUnlimitedBuyLimit() ? -1 : Math.max(0, good.buy_limit - buyCount);
itemInfo.put("stock", stock);
```
- 与项目既有 `-1 = 不限购` 约定（`LIMIT_BUY_TYPE_不限购 = -1`、`AirItemRecord.buyLimit = -1`）对齐。

### DC-6 ActivityCommonShopHelper 单次数量上限校验（L184）
- 原：
```java
if (count > shopExchangeConfig.getBuy_limit()) {
    log.error("商店购买数量限制错误，PlayerId:{},goodsId:{},num{}", player.getPlayerID(), goodsId, count);
    result.put("STATE", "fail");
    result.put("code", AirParam.ERROR_CODE_2006_参数错误);
    return false;
}
```
- 新：
```java
int buyLimit = shopExchangeConfig.getBuy_limit();
if (buyLimit != -1 && count > buyLimit) {
    log.error("商店购买数量限制错误，PlayerId:{},goodsId:{},num{}", player.getPlayerID(), goodsId, count);
    result.put("STATE", "fail");
    result.put("code", AirParam.ERROR_CODE_2006_参数错误);
    return false;
}
```
- `buy_limit == -1` 时跳过单次数量上限比较，否则 `count > -1` 恒真会拒绝一切购买。

### DC-7 ActivityCommonShopHelper 购买限购校验（L247）
- 原：
```java
if (buyNum + count > shopExchangeConfig.getBuy_limit()) { ... 失败 ... }
```
- 新：
```java
int limit = shopExchangeConfig.getBuy_limit();
if (limit != -1 && buyNum + count > limit) { ... 失败 ... }
```
- `limit == -1` 时跳过限购比较，恒通过。零元购 3 次上限（L270）不动。

## 4. 设计规则

### DR-1 `-1` 语义集中化
- `buy_limit == -1` 的判定统一走 `XLSShopExchange.isUnlimitedBuyLimit()`（校验内因需要同时判 type，使用内联表达式）。
- 禁止在运行时强制点再散落 `buy_limit == -1` 字面判断。

### DR-2 不动非 {10,12} 路径
- 不为 `DeepSpaceTreasureShopHelper`、`PlayerProcessImpl` type 2/3、`CameBackExchangeHelper` 添加 `-1` 处理分支。

### DR-3 不引入系统时间与 Redis key
- 本功能不涉及时间逻辑与 Redis key 变更。

## 5. 回归与验证

### TW-1 校验回归（路径 A，JUnit）
- `checkInitData` 各类型/取值组合的合法性（对应 AC-1 ~ AC-6）。

### TW-2 运行时回归（路径 B，JSP/Tomcat）
- `ActivityCommonShopHelper` 下 type 10/12 + `buy_limit=-1`：可超额购买、stock=-1、零元购 3 次封顶（AC-7、AC-8）。
- 老类型 type 2/3/8 购买与库存展示不变（AC-9）。
- **前置依赖**：本功能只改 `buy_limit` 语义，不负责 type 10/12 的协议派发/路由。TW-2 运行时用例需在"type 10/12 已被路由到 `ActivityCommonShopHelper`"的前提下才可执行。若该路由尚未由其它改动提供，TW-2 暂列为阻塞待办，先以 TW-1（校验层 JUnit）作为本功能可独立验证的最低保证。

## 6. 风险点

- 风险：若其它改动把 type 10/12 路由到非 `ActivityCommonShopHelper` 的新 Helper，则该新 Helper 需自行复用 `isUnlimitedBuyLimit()` 处理 `-1`。已通过 `isUnlimitedBuyLimit()` 公共方法降低该风险。
- 风险：`stock=-1` 的客户端展示依赖客户端识别 `-1` 为不限购。需客户端侧对齐（非本服务端范围）。
