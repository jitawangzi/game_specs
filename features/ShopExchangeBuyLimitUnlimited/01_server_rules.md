# ShopExchangeBuyLimitUnlimited 服务端业务规则

## A. 功能概述

`shop_exchange.xlsx` 配置的 `XLSShopExchange.buy_limit`（最大可购买次数）此前在校验阶段一刀切拒绝 `<= 0` 的取值，导致无法配置"不限购"商品。

为支持新增的 4 个商店类型 `10 / 11 / 12 / 13`，现放宽校验：**仅对 `type == 10` 与 `type == 12` 的商品，允许 `buy_limit = -1`，语义为"不限购"（无购买次数上限）**。其余类型与取值规则保持不变。

本次改动**只涉及 `buy_limit` 的校验与限购语义**。商店类型 `10/11/12/13` 的常量定义、协议派发与路由由其它改动负责，不在本功能范围内。

## B. 范围边界

| 项 | 是否在范围内 |
|---|---|
| `XLSShopExchange.checkInitData` 对 `buy_limit` 的校验放宽 | 是 |
| 运行时将 `buy_limit == -1` 视为"不限购"的限购语义 | 是 |
| `AirParam` 中 `AIR_SHOP_TYPE_10` / `AIR_SHOP_TYPE_12` 常量新增（仅供本校验引用） | 是（纯增量） |
| 商店类型 `10/11/12/13` 的协议派发、路由、UI、新 Helper | 否（由其它改动负责） |
| `DeepSpaceTreasureShopHelper`、`PlayerProcessImpl` type 2/3 库存展示、`CameBackExchangeHelper` 改动 | 否（各自类型不在 {10,12}，永远拿不到合法 `-1`，改动无意义） |

## C. 业务规则

### BR-1 buy_limit 取值合法性
- `buy_limit > 0`：任意 `type` 均合法，表示限购次数（老逻辑不变）。
- `buy_limit == -1`：仅当 `type == 10` 或 `type == 12` 时合法，表示"不限购"。
- `buy_limit == 0`：任意 `type` 均非法。
- `buy_limit` 为其它负值（如 `-2`）：任意 `type` 均非法。
- 非法的 `buy_limit` 触发 `checkInitData()` 返回 `false`，启动流程 `System.exit(1)`。

### BR-2 不限购商品的购买语义
- 当 `buy_limit == -1` 时，购买次数校验恒通过（不因已购次数阻断购买）。
- 红点/可购买扫描：`buy_limit == -1` 的商品始终视为"可购买"，不被跳过。
- 库存量 `stock` 下发：`buy_limit == -1` 时 `stock = -1`（与项目既有 `-1 = 不限购` 约定一致）。

### BR-3 零元购 3 次上限仍然生效
- `buy_limit == -1` **不绕过**既有的"零消耗商品最多购买 3 次"防护。
- 即：`cost.getItemCount() <= 0 && buyNum >= 3` 仍触发限购失败，与 `buy_limit` 是否为 `-1` 无关。

### BR-4 老配置零影响
- 所有 `buy_limit > 0` 的既有配置行，其校验、购买、红点、库存展示行为完全不变。
- `checkInitData` 对非 `{10,12}` 类型拒绝 `buy_limit <= 0` 的行为不变。

## D. 例外声明

### EX-1 [AUDIT-EXEMPT: 仅校验引用，不承担路由]
`AIR_SHOP_TYPE_10` / `AIR_SHOP_TYPE_12` 常量仅用于 `checkInitData` 的类型判断，不代表本功能负责商店类型 `10/12` 的协议路由。路由由其它改动负责。已人工确认。

## E. 验收标准

- AC-1：`type=10, buy_limit=-1` 的配置行，`checkInitData()` 返回 `true`，服务器正常启动。
- AC-2：`type=12, buy_limit=-1` 的配置行，`checkInitData()` 返回 `true`。
- AC-3：`type=10, buy_limit=0` 返回 `false` 并打印非法日志。
- AC-4：`type=11, buy_limit=-1` 返回 `false`（11 不在允许集合）。
- AC-5：`type=8, buy_limit=-1` 返回 `false`（老类型不变）。
- AC-6：`type=2, buy_limit=5` 返回 `true`（老逻辑回归）。
- AC-7：`type=10, buy_limit=-1` 的商品，购买次数可超过任意正数上限，不被限购阻断；`stock` 下发为 `-1`。
- AC-8：`type=10, buy_limit=-1` 的零消耗商品，仍最多购买 3 次。
- AC-9：`type=2/3/8` 老商店的购买与库存展示行为不变。
