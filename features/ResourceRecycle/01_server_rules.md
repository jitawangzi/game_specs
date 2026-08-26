# ResourceRecycle 服务端业务规则

## A. 功能概述

实现"资源回收"功能：将玩家多余的资源转化为其他类型的资源。复用既有商店体系（`shop_exchange.xlsx` + `XLSShopExchange`），在 `shop_exchange.type` 上新增 4 个类型代表 4 个回收商店：

| type | 常量 | 名称 | 限购 | 本期重置语义 |
|---|---|---|---|---|
| 10 | `AirParam.AIR_SHOP_TYPE_10` | 通用兑换商店 | 不限购（`buy_limit=-1`） | 不适用 |
| 11 | `AirParam.AIR_SHOP_TYPE_11` | 通用商店 | 限购（`buy_limit>0`） | 终身累计 |
| 12 | `AirParam.AIR_SHOP_TYPE_12` | 机魂兑换商店 | 不限购（`buy_limit=-1`） | 不适用 |
| 13 | `AirParam.AIR_SHOP_TYPE_13` | 机魂商店 | 限购（`buy_limit>0`） | 终身累计 |

四个商店统称"回收商店"，由 `function_unlock.xlsx` 中 id=60 的功能解锁，解锁后**常驻可用**（不绑定任何周期活动，不随周期活动轮次重置）。

通用（10/11）与机魂（12/13）**共享同一解锁条件**（function 60），二者区别仅在 `shop_exchange.xlsx` 配置的商品与消耗货币池（机魂相关资源），服务端不区分额外解锁逻辑。

## B. 范围边界

| 项 | 是否在范围内 |
|---|---|
| `FunctionIndex` 新增 id=60 枚举项 | 是（纯增量） |
| 4 个回收商店的列表/购买协议入口（新 Action + 新命令） | 是 |
| `GET_SHOP_LIST_STATUS` 新增回收商店开启位 | 是 |
| 回收商店列表/购买业务 Helper（常驻、非周期绑定） | 是 |
| 复用 `DailyShopDao.getCommonShop/saveCommonShop` 持久化（shopType=10/11/12/13） | 是 |
| 终身累计限购（固定 uid） | 是 |
| 删号清理覆盖 shopType 10/11/12/13 | 是 |
| type 11/13 的刷新机制 | **否**（本期不做。未来刷新功能上线时再实现"随刷新重置"语义） |
| 修改 `ActivityCommonShopHelper` 或既有周期商店逻辑 | 否（常驻商店不走周期路径） |
| `buy_limit=-1` 的校验与限购语义 | 否（已由 ShopExchangeBuyLimitUnlimited 功能完成） |
| 客户端配置/展示 | 否 |

## C. 业务规则

### BR-1 商店性质与解锁
- 回收商店为**常驻商店**：玩家一旦满足 `function_unlock.xlsx` id=60 解锁条件即常驻可用，不依赖任何周期活动开启状态、不随周期活动轮次重置。
- 四个类型（10/11/12/13）共享 function 60 解锁；服务端不对通用/机魂做差异化解锁判断。
- `GET_SHOP_LIST_STATUS` 中回收商店的开启位 = function 60 是否解锁（解锁即置位，不解锁即不置位）。

### BR-2 列表展示
- 列表按 `shopType`（10/11/12/13）读取 `getXLSShopExchangeByType(shopType, contentVersion)`。
- 每个商品下发：商品 `id`（配置 ID，客户端自行查本地配置）、`stock`（库存量）。
  - `buy_limit=-1`（type 10/12）：`stock = -1`，表示不限购。
  - `buy_limit>0`（type 11/13）：`stock = max(0, buy_limit - 已购次数)`。
- 协议不下发 `expend`/`content` 等静态配置详情，仅下发配置 ID。
- 列表不下发货币余量（`currency`）；下发 `endTime`（临时 -1，后续按 shopType 返回结束时间）。

### BR-3 购买语义（批量兑换）
- 购买入参：`shopType` + `items`（list of `{goodsId, count}`）。一次请求在同一商店下兑换多种商品。
- **不支持自选商品**：回收商店为固定兑换（消耗 A 资源→获得 B 资源），`content` 不含可选奖励，`selfSelect` 入参忽略，奖励按 `content` 直接解析。
- `items` 约束：非空且 size≥1；`goodsId` 不可重复；逐条 `count>=1`。违反任一 → `ERROR_CODE_2006_参数错误`。
- **整体原子**：任一条校验失败 → 整批回滚，不扣耗不发奖。
- 校验顺序（Fast-Fail，轻量检查在前；详见 DC-9.1）：
  1. `shopType` 白名单 {10,11,12,13}；`items` 非空、`count>=1`、`goodsId` 不重复 → 失败 `ERROR_CODE_2006`。
  2. function 60 解锁 → 否则 `ERROR_CODE_30001_功能未开启`。
  3. 逐项：商品配置存在 → 否则 `ERROR_CODE_40203_表不存在`；商品类型==shopType（F2）→ 否则 `40203`；`parameter>0` fail-closed（F3）→ 否则 `40201`；`function_id>0` → `FunctionHelper.checkFunctionWithVersion(player, FunctionIndex.getById(function_id))` 失败 → `ERROR_CODE_30008_不符合购买条件`（F-A 安全网：回收商店设计设 function_id=0，本检查恒为 no-op，防御 xlsx 误配）。
  4. 取玩家购买记录（固定 uid，终身累计，单流程复用）。
  5. 逐项总限购：`!isUnlimitedBuyLimit() && 已购[goodsId]+count>buy_limit` → `ERROR_CODE_40200`。
  6. 逐项零元购封顶：`cost<=0 && 已购[goodsId]+count>3` → `ERROR_CODE_40200`（与 buy_limit 无关；F-B 批量放大封堵，单次大批量不可绕过 3 次封顶）。
  7. 聚合消耗校验：按 itemType 合并所有条目消耗 → 一次性 `isEnough` → 不足 `ERROR_CODE_2001_所需道具和材料不足`。
  8. 聚合发奖 + 背包溢出整体校验 → `ERROR_CODE_9001_背包已满`。
- 通过校验后：聚合扣耗（`costOneBaseRes`）→ 聚合发奖（`addReward`）→ 逐项累加购买记录 → 持久化（`saveCommonShop`）→ 回填 `consume_items`（与 collected_items 同构）+ `collected_*`（聚合奖励）平铺到 result 顶层，无 info 嵌套，不下发 Map。

### BR-4 限购与重置
- type 10/12（`buy_limit=-1`）：不限购，购买次数校验恒通过（不因已购次数阻断）。零元购 3 次封顶仍生效。
- type 11（`buy_limit>0`）：限购。购买记录**按自然月重置**——uid 拼当月 `yyyyMM`（`getShopStockUid` 返回 `UID_LIFETIME + "_" + DateUtil.getIntMonth()`），月初 uid 变化后 `getCommonShop` 取不到当月 stock 即新建（buyItems 空），实现每月月初刷新购买次数。`endTime` 返回下月 1 号 0 点秒时间戳。
- type 13（`buy_limit=-1`）：不限购，固定 uid 终身累计，无需刷新。
- `getShopStockUid(shopType)`：type 11 返回 `"RECYCLE_yyyyMM"`，其他返回 `"RECYCLE"`。
- `getEndTime(shopType)`：type 11 返回下月 1 号 0 点秒时间戳，其他返回 -1。

### BR-5 持久化
- 复用 `AirShopStock` + `DailyShopDao.getCommonShop/saveCommonShop`，shopType=10/11/12/13。
- Redis key 由 `PlayerHelper.getShopStockKey(playerID, shopType)` 按 shopType 隔离（既有机制，无需新 key）。Mongo `CommonShopEntry` `@Id=redisKey`。
- `AirShopStock.uid`：type 11 用 `"RECYCLE_yyyyMM"`（按月刷新），其他用固定 `"RECYCLE"`（终身累计/不限购）。

### BR-6 删号生命周期
- `DailyShopDao.deleteCommonShop` 须覆盖 shopType 10/11/12/13，删除对应 Redis key 与 Mongo `CommonShopEntry`，禁止留残留。
- 注：`deleteCommonShop` 当前仅遍历 `{type_1, type_2}`（既有历史覆盖不全，非本功能引入）。本功能只增量补齐 10/11/12/13 的清理，不追溯修复既有 3/4/5/6/8 的清理缺口（超出本功能范围，遵循 A1 旧代码例外）。

### BR-7 兼容性
- 纯新增：新协议命令、新 `ShopStatusEnum` 位、新 `FunctionIndex` 项、新 Helper/Action。对既有协议与既有商店零改动。
- 服务端滚更期间，旧客户端命中新服务端时：旧客户端不识别新命令/新位，忽略即可，不影响既有商店行为。

### BR-8 type=13 舰炮回收（特殊消耗）
- `shop_exchange.xlsx` 的 `expend` 配 type=13 时，表示该商品消耗舰炮（不是普通道具/碎片）。
- type=13 的 `uid`/`num` **忽略**（仅占位）；实际消耗的舰炮由客户端在 `items[].uids`（舰炮 uuid 数组）传入，服务端按 uuid 从 `MotherShipEquipData.ownedEquips` 批量删除。
- type=13 与其他 expend type **互斥**：一个商品的 `expend` 要么全是 type=13，要么全不是；混配 → `ERROR_CODE_2006`。
- type=13 商品必传非空 `uids`（uuid 不重复）→ 否则 `2006`。
- 校验玩家拥有所有 `uids` 的舰炮 → 否则 `ERROR_CODE_2001`（舰炮不存在）。
- type=13 商品的 `count` 恒按 1 处理（批量删除由 `uids` 数量决定，不按 count 倍乘）；count>1 记 warn 并按 1 处理。
- type=13 删除舰炮后 `MotherShipHelper.saveMotherShipEquipData(playerID, data, true)` 强制落库；不进 `costAgg`/`consume_items`（舰炮删除无"数量"语义）。
- 一个请求 `items` 可混合 type=13 与非 type=13 商品，整体原子（所有校验通过后才 mutation）。

### BR-9 TA 打点（PURCHASE_SHOP_EXCHANGE_ITEM 按商店类型分流）
- 回收商店购买（`PURCHASE_SHOP_EXCHANGE_ITEM`）协议虽然是一个笼统的购买/兑换协议，实际按 `shopType` 分为两类业务：**资源回收**（道具转代币，shopType 10 通用回收 / 12 机魂回收）与**商品购买**（代币购商品，shopType 11 通用商店 / 13 机魂商店）。两类各对应一个独立的 TA 事件，按 shopType 选择事件名上报。
- **新增 1 个操作归属**：`TAOperationType.RECYCLE_SHOP`（type 值取下一个空闲值，实现时核对不与现有值重复，启动 `checkTAOperationTypeRepeat` 强校验）。仅用于本次新增的 2 个自定义事件，**不改写**既有资源流水 `S_ITEM_CHANGE`（`costOneBaseRes`/`addReward` 仍用 `PURCHASE_COMMON_SHOP_ITEM`=70，保持既有资源流水归属不变，零回归）。
- **新增 2 个 TA 事件名**（`TAEventParam`）：
  - `S_RESOURCE_RECYCLE`（资源回收，shopType∈{10,12}）
  - `S_SHOP_PURCHASE`（商品购买，shopType∈{11,13}）
- **字段（展平为单字段，不沿用配置表数组形态）**：每次购买单商品上报 1 条记录，两事件字段同构，仅语义不同。字段名采用"最大化复用既有 TA 重名 + 必要时新造"方案（经人工设计门禁确认，详见 06 DC-13.4 命名合规说明）：
  | 字段名 | 资源回收(10/12) 语义 | 商品购买(11/13) 语义 |
  |---|---|---|
  | `shopType` | 商店类型 10/12 | 商店类型 11/13 |
  | `ctype` | 回收道具类型 | 消耗代币类型（type=13 时固定 13） |
  | `bid` | 回收道具 ID | 消耗代币 ID（type=13 时取 expend 的 uid） |
  | `costNum` | 回收道具数量（×count 倍乘） | 消耗代币数量（×count 倍乘；type=13 时为 uids 数量） |
  | `get_type` | 转化代币类型 | 购买商品类型 |
  | `id` | 转化代币 ID | 购买商品 ID |
  | `num` | 转化代币数量（×count 倍乘） | 购买商品数量（×count 倍乘） |
  - `playerId`、`opType`（=RECYCLE_SHOP.getType()）随事件上报。
  - **字段命名来源**：`ctype`/`bid`/`id`/`num` 复用既有 TA 重名（用户已知悉同名异义风险并决定复用），`get_type` 为本次新造（全代码库 0 匹配，下划线风格），`costNum` 复用 `S_SHOP_BUY`（语义一致），`shopType`/`opType`/`playerId` 复用既有范式。详见 06 DC-13.4。
- **字段取值来源**：type/id 取配置表原始字段——消耗侧（cost*）payload `ctype=配置表expend首条.type`、`bid=配置表expend首条.uid`；产出侧（gain*）payload `get_type=配置表content首条.type`、`id=配置表content首条.uid`。数量取实际数量——`costNum`/`num` 经 `DropHelper.dropBaseResInfo` 解析取 `itemCount` 后 ×count 倍乘。`expend` 经 `checkInitData` 既有约束必为单条；`content` 对 type 10/11/12/13 必为单条（由 DC-15 新增的 `checkInitData` 对 type 10/11/12/13 `content.size()==1` 约束保证，与 expend 对称），首条展平无歧义。与配置表 `[{"type":1,"uid":412,"num":100}]` 字段一一对应，普通道具/代币也有具体 uid（非 0）。
- **type=13 舰炮特殊取值**：该商品 `containsExpendType13(expend)` 为真时，消耗侧 payload `ctype=13`、`bid=<expend 配置的 uid>`、`costNum=<该商品 uids 数量>`（数量不走 drop 解析、不 ×count，因 type=13 count 已归一为 1）；产出侧仍按 `content` 原始 type/uid + 实际数量。
- **打点粒度**：每 goodsId 上报 1 条。批量请求（一次多个 goodsId）发多条；同一请求 shopType 相同，事件名一致。
- **触发时机**：在 `buyShopItems` mutation 区**全部成功后**（聚合扣耗 + 舰炮删除 + 聚合发奖 + 购买记录累加 + 持久化之后，return BatchResult 之前）逐 goodsId 上报。**校验失败/回滚不发**（mutation 前任一校验失败直接 return null，不进 TA 循环），保证打点与实际资源变化一致（不打点却没扣/没发）。
- **零元购（cost<=0）**：cost 侧字段仍按 expend 配置展平记录（costNum 可能为 0），如实反映"免费兑换"，不因 costNum=0 跳过打点。
- **舰炮落库失败**：现有设计 `saveMotherShipEquipData` 失败仅 log+飞书 alert 不回滚 purchase（多给玩家方向）；此时 TA 仍按"已回收"上报（mutation 已执行，舰炮已 in-memory 删除），打点反映业务意图，与资源流水一致。
- **实现归属**：TA 辅助方法与调用均在 `ResourceRecycleShopHelper` 内（私有静态方法），不修改 `TaHelper`（项目既有业务模块自带独立 TA 方法的先例）。
- **影响面**：纯增量——`TAOperationType`(+1)、`TAEventParam`(+2)、`ResourceRecycleShopHelper`(+1 方法 +1 调用循环)。零改动既有协议/资源流水/周期商店。

### BR-10 回收条件校验（expend 对应系统满级判断）
- 购买时，对商品的每条 `expend` 条目，按 `type`+`uid` 映射到对应系统，校验该系统是否已满级/满星。不满级 → `ERROR_CODE_40201_购买条件不足`。
- **type=1（普通道具）**：uid 是 `item_def.xlsx` 的 id，查表取 `type`（真正的 ITEM_TYPE），按 ITEM_TYPE 分派条件：
  | item_def type | 策划类型 | 满级条件 |
  |---|---|---|
  | 167（科研点数） | 科研点数 | 科技中心所有势力（含未解锁）的所有**基础**科技（`CampTechEnum.NORMAL_TECH`=1）满级 |
  | 175（科技秘典） | 科技秘典 | 科技中心所有势力（含未解锁）的所有**进阶**科技（`CampTechEnum.MIDDLE_TECH`=2）满级 |
  | 134（母舰零件） | 母舰零件 | 母舰满级（`getMotherShipLevelsById(row.id+1)==null`） |
  | 135（动能装置） | 动能装置 | 母舰满级（同上） |
  | 156（荣誉值） | 荣誉值 | 军衔满级（`playerMilitaryInfo.lv >= max(xlsMilitaryRankLvupMap.keySet())`） |
  | 59（军团积分） | 军团科技点 | 军团所有科技满级（`record.lv >= xlsGuildTech.max_level`） |
  | 29-33（经验卡Ⅰ-Ⅴ） | 指挥官经验卡 | 所有指挥官（含未解锁）满级（`getXlsCurrentActorDefAttrLevel(id, lv+1)==null`） |
  | 19（合金） | 合金材料 | 所有飞机（含未解锁）满级（`getXLSFighterDefAttrLevels(id, lv+1)==null`） |
  | 8/9/10/11/15（升级模组） | 升级模组 | 对应部位有一件装备满阶（`getXlsEquipStage(group, gr+1)==null && lv>=maxLevel`） |
  | 413（机魂回收代币） | 代币 | **不校验**（纯代币，无满级条件） |
- **type=5（装备碎片）**：按碎片所属部位，校验该部位有一件装备满阶。
- **type=10（指挥官碎片）**：按碎片对应指挥官，校验该指挥官满星。
- **type=13（舰炮）**：校验至少有 1 个 6 阶舰炮装备等级满级。
- **type=14（舰炮零件）**：校验每个部位至少有一个 6 阶舰炮装备等级满级。
- **type=21（机魂碎片）**：按碎片对应机魂，校验该机魂满级。
- 校验时机：在 `buyShopItems` 的逐项轻校验阶段（DC-9.1 step5），与 `parameter`/`function_id` 校验同层，先于 mutation。
- 整体原子：任一条 expend 条目的回收条件不满足 → 整批回滚。
- 碎片→实体映射（type=5/10/14/21 的 uid → 装备部位/指挥官 id/机魂 id）在实现时通过读取对应碎片配置表确认。

## D. 例外声明

### EX-1 [AUDIT-EXEMPT: 13 不刷新；11 按自然月刷新]
- type 13（机魂商店）：配置为不限购（`buy_limit=-1`），固定 uid 终身累计，无需刷新。
- type 11（通用商店）：已实现按自然月刷新（`getShopStockUid` 返回 `"RECYCLE_yyyyMM"`，月初自动重置购买次数）。此刷新机制已在 BR-4 中定义，不再是"本期不做"。
- 本 AUDIT-EXEMPT 仅覆盖 type 13 的"不限购故不刷新"决策（已人工确认）。

### EX-2 [AUDIT-EXEMPT: 不追溯修复 deleteCommonShop 历史缺口]
`DailyShopDao.deleteCommonShop` 历史仅覆盖 type 1/2，本功能只增量补齐 10/11/12/13，不修复既有 3/4/5/6/8 的清理缺口（超出本功能范围）。已人工确认。

## E. 验收标准

- AC-1：`FunctionIndex` 新增 `RESOURCE_RECYCLE_SHOP(60)`，服务器正常启动，与 `function_unlock.xlsx` id=60 一一对应。
- AC-2：function 60 未解锁时，`GET_SHOP_LIST_STATUS` 回收位为 0；列表/购买协议返回 `ERROR_CODE_30001_功能未开启`。
- AC-3：function 60 解锁后，`GET_SHOP_LIST_STATUS` 回收位置 1。
- AC-4：解锁后，分别请求 type 10/11/12/13 列表，返回商品 `id` 与 `stock`；不下发静态配置详情。
- AC-5：type 10/12（`buy_limit=-1`）`stock=-1`，可超额购买，不被限购阻断；零元购 3 次封顶仍生效（AC-8）。
- AC-6：type 11/13（`buy_limit>0`）购买累计达到 `buy_limit` 后，再购买返回 `ERROR_CODE_40200`；`stock` 随已购递减至 0。
- AC-7：购买成功后扣消耗、发奖励、购买记录持久化（Redis + Mongo），协议回填资源变化字段（`consume_items` / `collected_*` 平铺 result 顶层）。
- AC-8：零消耗商品（`cost<=0`）购买满 3 次后，再购买返回 `ERROR_CODE_40200`，与 `buy_limit` 是否 -1 无关。
- AC-9：消耗不足返回 `ERROR_CODE_2001`；背包满返回 `ERROR_CODE_9001`；商品不存在返回 `ERROR_CODE_40203`。
- AC-10：删号后，shopType 10/11/12/13 的 Redis key 与 Mongo `CommonShopEntry` 被清除。
- AC-11：既有周期商店（type 1/2/3/4/5/6/8）的列表/购买/库存/限购行为不变（回归）。
- AC-12：`PURCHASE_SHOP_EXCHANGE_ITEM` 购买成功后，按 shopType 上报对应 TA 事件——shopType 10/12 发 `S_RESOURCE_RECYCLE`、11/13 发 `S_SHOP_PURCHASE`；事件含 `playerId/opType(=RECYCLE_SHOP)/shopType/ctype/bid/costNum/get_type/id/num` 全字段（字段名复用既有 TA 重名/新造，详见 06 DC-13.4）。
- AC-13：批量请求（多 goodsId）上报多条（每 goodsId 1 条），字段按各商品 expend/content 展平且数量字段（`costNum`/`num`）已按 count 倍乘；校验失败/整批回滚时无 TA 事件上报。
- AC-14：type=13 舰炮回收购买成功后，事件 payload `ctype=13`、`bid=expend 配置的 uid`、`costNum=uids 数量`，gain* 仍按 content 展平；既有资源流水 `S_ITEM_CHANGE` 仍带 type=70（PURCHASE_COMMON_SHOP_ITEM）不受影响（回归）。
