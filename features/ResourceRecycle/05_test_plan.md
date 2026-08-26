# ResourceRecycle 测试计划

> 覆盖矩阵机器可读副本：同目录 `05_test_coverage.json`（与本文件 TC-* 一一对应）。
> 需求条款见 `01_server_rules.md`（BR-1~BR-9、EX-1/EX-2、AC-1~AC-14）；设计条款见 `06_design_contract.md`（DC-1~DC-15、DR-1~DR-8、TW-1~TW-3）。
> TA 打点增量（BR-9 / AC-12~14 / DC-11~15 / DR-6 / DR-8 / TW-3）的测试用例为 TC-15~TC-22，覆盖 `TAOperationType.RECYCLE_SHOP`(282) 常量、`TAEventParam` 双事件名、`checkInitData` content 单条约束、`buildRecycleShopTaJson` 字段展平与 count 倍乘、type=13 舰炮取值、零元购照发、以及路径 B 触发时序/批量多条/失败不发/资源流水回归。
> 路径选择遵循 `.claude/context/client-test.md` §0：纯逻辑走路径 A JUnit，业务闭环走路径 B JSP（`WebRoot/air/ai_resource_recycle_auto_verify.jsp`）。
>
> 本测试计划包含三项强制 carry-forward 用例（TC-12 / TC-13 / TC-14），分别来自 Task 3 MINOR-1、Task 4 MINOR-1、Task 3 MINOR-2 的内审发现，沉淀进正式资产以防退化。

## 共用前置与约定

1. 真实环境值优先（`client-test.md` §4.2.1）：`goodsId` / `buy_limit` / `expend` / `content` / `function_id` / `parameter` 一律从 `shop_exchange.xlsx` 与 `function_unlock.xlsx` 实时读取；禁止写死魔法数。
2. 正式 Act 走 `ServerEntrance.getPlayerProcess().doHttpRequest(message)`，GM/超级账号仅用于 Arrange/Observe/Cleanup（`client-test.md` §1.4.1）。
3. Redis/Mongo 清理：遍历 shopType 10/11/12/13 的 `PlayerHelper.getShopStockKey(pid, shopType)` 删 Redis；Mongo 端用 `MongoDBUtils.removeMongoEntry(MongoEntryType.通用商店, redisKey)` 或直接 `DailyShopDao.deleteCommonShop(player)`。
4. 测试玩家用唯一 pid（如 `ai_test_recycle_<uuid>`）+ 固定 gameId（`1508509620`），避免污染其他功能。
5. `DEBUG` 必须开启（`GameParam.DEBUG == true`），否则 JSP 直接报错退出。
6. 路径 B Tomcat 业务验证若当次迭代环境不可用，按 `client-test.md` §0 rule 4 在 Task 7 显式披露，不得在此处伪造通过。

---

## TC-01：FunctionIndex 60 常量与 function_unlock.xlsx id=60 一一对应

- **映射**：AC-1 / BR-1 / DC-1 / TW-1
- **优先级 / 载体**：P0 / 路径 A JUnit（`src/test/game/TestResourceRecycleShopLogic.java#testConstantsDefined`）
- **目标**：确认 `FunctionIndex.RESOURCE_RECYCLE_SHOP` 已定义、index=60、与 `function_unlock.xlsx` id=60 行严格一一对应（不一致启动失败）。
- **前置**：服务器可编译；`function_unlock.xlsx` 已含 id=60 行。
- **步骤**：
  1. JUnit 断言 `FunctionIndex.RESOURCE_RECYCLE_SHOP.getIndex() == 60`。
  2. JUnit 断言 `PlayerOptionParam.GET_SHOP_EXCHANGE_ITEMS`/`PURCHASE_SHOP_EXCHANGE_ITEM` 字符串与命名一致。
  3. JUnit 断言 `AirGetShopListStatus.ShopStatusEnum.RecycleShop.getIndex() == 9`。
- **GM+协议**：无（纯常量）。
- **预期协议结果**：N/A（无协议）。
- **预期服务端状态**：枚举项存在；启动时 `FunctionIndex` 与 xlsx id=60 一一对应校验通过（不一致拒绝启动，本用例不需要触发启动失败）。
- **预期副作用**：无。

## TC-02：function 60 未解锁时回收位为 0，列表/购买返回 30001

- **映射**：AC-2 / BR-1 / DC-4 / DC-5 / DR-1 / TW-2
- **优先级 / 载体**：P0 / 路径 B JSP
- **目标**：未解锁 function 60 的玩家访问回收商店全链路被 30001 阻断，且 `GET_SHOP_LIST_STATUS` bit11=0。
- **前置**：测试玩家 function 数据未置位 60（新建账号或 `FunctionHelper.closeFunction(player, 60)`）；回收商店 Redis/Mongo 已清理。
- **步骤**：
  1. 新建/获取测试玩家，确保 `FunctionHelper.checkFunctionWithVersion(player, FunctionIndex.RESOURCE_RECYCLE_SHOP)` 为 false。
  2. 发送 `GET_SHOP_LIST_STATUS`，读取 `info.shopStatus`。
  3. 发送 `GET_SHOP_EXCHANGE_ITEMS` shopType=10。
  4. 发送 `PURCHASE_SHOP_EXCHANGE_ITEM`（任意 type 10/11/12/13 商品，count=1）。
- **GM+协议**：`GET_SHOP_LIST_STATUS`、`GET_SHOP_EXCHANGE_ITEMS`、`PURCHASE_SHOP_EXCHANGE_ITEM`。
- **预期协议结果**：
  - `shopStatus & (1<<9) == 0`。
  - 列表/购买回 `STATE=fail`、`code=ERROR_CODE_30001_功能未开启`。
- **预期服务端状态**：无回收商店 `AirShopStock` 落地（被前置门挡住，未进入 `calShopItems`/`buyShopItem` 主体）。
- **预期副作用**：无 Redis/Mongo 写入。

## TC-03：function 60 解锁后 GET_SHOP_LIST_STATUS bit11=1

- **映射**：AC-3 / BR-1 / DC-4 / DR-1 / TW-2
- **优先级 / 载体**：P0 / 路径 B JSP
- **目标**：解锁后回收位置 1。
- **前置**：测试玩家已 `FunctionHelper.openFunction(player, 60)` 并持久化到 Redis。
- **步骤**：
  1. 调 `FunctionHelper.openFunction(player, 60)`；`ServerEntrance.getPlayerMapper().updateNow(player, true)` + `PlayerHelper.updatePlayerToRedis(player)`。
  2. 发送 `GET_SHOP_LIST_STATUS`。
- **GM+协议**：`FunctionHelper.openFunction`（Arrange）+ `GET_SHOP_LIST_STATUS`（Act）。
- **预期协议结果**：`shopStatus & (1<<9) != 0`。
- **预期服务端状态**：`ResourceRecycleShopHelper.isOpen(player) == true`。
- **预期副作用**：function 60 解锁位落地到玩家 function 数据。

## TC-04：解锁后 4 类型列表返回 id+stock，不下发静态配置详情

- **映射**：AC-4 / BR-2 / DC-5.2 / DC-8 / DR-2 / TW-2
- **优先级 / 载体**：P0 / 路径 B JSP
- **目标**：分别请求 type 10/11/12/13 列表，`itemInfoList` 非空且仅含 `{id, stock}`；响应不含 `expend`/`content`；`currency` 含货币余量。
- **前置**：function 60 已解锁；4 类配置在 `shop_exchange.xlsx` 中均有行。
- **步骤**：
  1. 依次发送 `GET_SHOP_EXCHANGE_ITEMS` shopType=10/11/12/13。
  2. 对每个响应断言 `itemInfoList` 非空、每个元素仅含 `id` 与 `stock` 两个 key。
  3. 断言响应不包含 `expend` / `content` 字段（不下发配置详情）。
  4. 断言 `currency` 存在且 key 为消耗货币 itemType。
- **GM+协议**：`GET_SHOP_EXCHANGE_ITEMS` ×4。
- **预期协议结果**：4 个响应均 `result=1`，`itemInfoList` 非空，元素 key 集合 ⊆ `{id, stock}`；`currency` 非空。
- **预期服务端状态**：若首次访问，`AirShopStock(uid=RECYCLE)` 落地（uid 校验通过）。
- **预期副作用**：4 类各生成一份 `AirShopStock`（Redis 即写，Mongo 节流写）。

## TC-05：type 10/12（buy_limit=-1）stock=-1 且可超额购买

- **映射**：AC-5 / BR-2 / BR-4 / DC-5.2 / DC-5.3 / DR-2 / DR-3 / TW-1 / TW-2
- **优先级 / 载体**：P0 / 路径 B JSP
- **目标**：不限购商品 `stock=-1`，单次 `count > 任意正限购上限` 仍成功，多次购买不阻断（零元购封顶由 TC-08 单独覆盖）。
- **前置**：function 60 解锁；type 10/12 至少各一个 `buy_limit=-1` 商品；准备足够消耗货币。
- **步骤**：
  1. 发送 `GET_SHOP_EXCHANGE_ITEMS` shopType=10，断言存在 `stock=-1` 的商品。
  2. 选取一个 `buy_limit=-1` 商品，发送 `PURCHASE_SHOP_EXCHANGE_ITEM` count 取一个明显大于常见正限购的值（如 99），断言成功。
  3. 再次列表查询 shopType=10，断言该商品 `stock` 仍为 -1。
  4. 对 shopType=12 重复步骤 1-3。
- **GM+协议**：`GET_SHOP_EXCHANGE_ITEMS` + `PURCHASE_SHOP_EXCHANGE_ITEM`。
- **预期协议结果**：购买 `result=1`，`collected_*` 非空，`remainNum` 存在；再次列表 `stock=-1`。
- **预期服务端状态**：`AirShopStock.buyShopItems.get(goodsId)` 累加；uid 仍为 `RECYCLE`。
- **预期副作用**：消耗货币减少，奖励资源增加（`consume_items`/`items` 同步）。

## TC-06：type 11/13（buy_limit>0）终身限购，买满后 40200，stock 递减至 0

- **映射**：AC-6 / BR-4 / DC-5.2 / DC-5.3 / DR-3 / DR-5 / EX-1 / TW-2
- **优先级 / 载体**：P0 / 路径 B JSP
- **目标**：终身累计 uid=RECYCLE；`stock = max(0, buy_limit - buyCount)`；买满后再购买返回 40200。
- **前置**：function 60 解锁；type 11/13 至少各一个 `buy_limit>0` 商品；准备充足消耗货币。
- **步骤**：
  1. 读取 `shop_exchange.xlsx` type 11 中某商品的 `buy_limit`（实时）。
  2. 发送列表查询 shopType=11，断言 `stock == buy_limit`（buyCount=0）。
  3. 循环购买直到 `buyCount + count == buy_limit`（最后一次成功）。
  4. 再次购买同一商品，断言 `STATE=fail`、`code=ERROR_CODE_40200_数量超过购买限制`。
  5. 列表查询，断言该商品 `stock == 0`。
  6. 对 shopType=13 重复（如配置允许）。
- **GM+协议**：`GET_SHOP_EXCHANGE_ITEMS` + `PURCHASE_SHOP_EXCHANGE_ITEM`。
- **预期协议结果**：买满前成功；第 N+1 次 40200；列表 `stock` 严格递减至 0。
- **预期服务端状态**：`buyShopItems.get(goodsId) == buy_limit`；uid 恒为 `RECYCLE`（不随时间/轮次重置，体现终身累计）。
- **预期副作用**：消耗与奖励资源同步更新；Mongo `CommonShopEntry` 节流写入。

## TC-07：购买成功扣消耗/发奖/持久化(Redis+Mongo)/协议资源同步

- **映射**：AC-7 / BR-3 / BR-5 / DC-5.3 / DC-8 / DR-2 / DR-6 / TW-2
- **优先级 / 载体**：P0 / 路径 B JSP
- **目标**：一次成功购买的完整闭环：扣消耗、发奖励、`AirShopStock` 持久化、协议回填 `consume_items`/`items`/`remainNum`/`collected_*`。
- **前置**：function 60 解锁；type 10 任一可购买商品；消耗货币充足；背包有空位。
- **步骤**：
  1. 记录购买前消耗货币持有量 `before`、奖励资源持有量。
  2. 发送 `PURCHASE_SHOP_EXCHANGE_ITEM` count=1。
  3. 断言协议 `result=1`、`consume_items` 非空且 key=消耗 itemType、`info.remainNum == before - cost`、`collected_*` 任一非空。
  4. 读取 Redis `AirShopStock`（`getShopStockKey(pid, shopType)`），断言 `buyShopItems.get(goodsId) == 1`。
  5. 读取 Mongo `CommonShopEntry`（key=redisKey），断言 `data.uid == RECYCLE` 且 `buyShopItems` 与 Redis 一致。
- **GM+协议**：`PURCHASE_SHOP_EXCHANGE_ITEM` + Redis/Mongo Observe。
- **预期协议结果**：`result=1`，资源字段完整同步。
- **预期服务端状态**：Redis 与 Mongo 中 `AirShopStock` 一致，`uid=RECYCLE`，购买次数累加。
- **预期副作用**：消耗减少、奖励增加；TA 埋点 `PURCHASE_COMMON_SHOP_ITEM`（不在此 TC 校验，依赖 TA 链路）。

## TC-08：零元购 3 次封顶（cost<=0，与 buy_limit 是否 -1 无关）

- **映射**：AC-8 / BR-3 / DC-5.3 / DR-5 / TW-1 / TW-2
- **优先级 / 载体**：P0 / 路径 B JSP
- **目标**：`cost<=0` 商品连买 3 次成功，第 4 次返回 40200，不论 `buy_limit` 是否 -1。
- **前置**：function 60 解锁；`shop_exchange.xlsx` 中存在 `expend.num<=0` 的回收商品（type 10/12 优先，因 type 11/13 通常 `expend.num>0`）。若当前配置无零消耗商品，本 TC 标记为 **环境阻塞**，不伪造通过。
- **步骤**：
  1. 从 type 10/12 配置中筛选 `expend.num<=0` 的商品；无则披露阻塞并跳过。
  2. 连续购买 3 次 count=1，每次断言 `result=1`。
  3. 第 4 次购买，断言 `STATE=fail`、`code=ERROR_CODE_40200_数量超过购买限制`。
- **GM+协议**：`PURCHASE_SHOP_EXCHANGE_ITEM` ×4。
- **预期协议结果**：前 3 次成功，第 4 次 40200。
- **预期服务端状态**：`buyShopItems.get(goodsId) == 3`。
- **预期副作用**：零消耗商品不扣资源，但仍发奖 3 次。

## TC-09：消耗不足 2001 / 背包满 9001 / 商品不存在 40203

- **映射**：AC-9 / BR-3 / DC-5.3 / DR-5 / TW-2
- **优先级 / 载体**：P0 / 路径 B JSP
- **目标**：三条失败路径独立可区分（不同分支不同码）。
- **前置**：function 60 解锁；type 10/11 至少各一可购买商品。
- **步骤**：
  1. **商品不存在**：发送 `PURCHASE_SHOP_EXCHANGE_ITEM` goodsId=0（或 `Integer.MAX_VALUE`），断言 `code=ERROR_CODE_40203_表不存在`。
  2. **消耗不足**：选取一个 `expend.num>0` 商品，将玩家消耗货币持有量置为 `cost-1`（`ItemManager.setItemNumByItemType`），购买 count=1，断言 `code=ERROR_CODE_2001_所需道具和材料不足`。
  3. **背包满**：填满玩家背包至 `ItemHelper.isBagOverflow(player, 1)==true`，购买一个奖励需占格的商品，断言 `code=ERROR_CODE_9001_背包已满`。
- **GM+协议**：`PURCHASE_SHOP_EXCHANGE_ITEM` ×3；`ItemManager.setItemNumByItemType`（Arrange）。
- **预期协议结果**：三个分支分别返回 40203 / 2001 / 9001，互不混淆。
- **预期服务端状态**：失败时不写 `buyShopItems`，不扣消耗，不发奖。
- **预期副作用**：无（Fast-Fail 在扣消耗/发奖前返回）。

## TC-10：删号清理覆盖 shopType 10/11/12/13

- **映射**：AC-10 / BR-6 / DC-7 / EX-2 / TW-2
- **优先级 / 载体**：P1 / 路径 B JSP
- **目标**：`DailyShopDao.deleteCommonShop(player)` 删除 10/11/12/13 的 Redis key 与 Mongo `CommonShopEntry`。
- **前置**：测试玩家已有至少一类回收商店 `AirShopStock` 落地（先执行一次购买或列表初始化）。
- **步骤**：
  1. 触发一次 list/buy 使 10/11/12/13 中至少一个 shopType 的 Redis/Mongo 存在记录。
  2. 调 `DailyShopDao.deleteCommonShop(player)`。
  3. 遍历 shopType 10/11/12/13，`RedisUtils.getString(AirShopStock.class, getShopStockKey(pid, t))` 应为 null；Mongo `findCommonShopFromMongo(redisKey)` 应为 null。
- **GM+协议**：`DailyShopDao.deleteCommonShop`（Act 是删号清理入口，非业务协议；此处作为删号生命周期的代理验证）。
- **预期协议结果**：N/A（无协议，纯持久化层验证）。
- **预期服务端状态**：4 类 Redis key 与 Mongo entry 全部清除。
- **预期副作用**：既有 type 1/2 仍按原逻辑清理（回归不变）。

## TC-11：既有周期商店（type 1/2/3/4/5/6/8）行为不变（回归）

- **映射**：AC-11 / BR-7 / DC-1~DC-7 / DR-1 / TW-2
- **优先级 / 载体**：P1 / 路径 B JSP（也可复用既有 `ai_deepspacetreasure_auto_verify.jsp` 作为相邻回归证据）
- **目标**：回收商店接入未影响既有周期商店列表/购买/库存/限购。
- **前置**：function 60 解锁；既有周期商店原有测试链路可运行。
- **步骤**：
  1. 发送 `GET_SHOP_LIST_STATUS`，断言既有位（0-8、10）的开启状态与回收接入前一致（对照基线）。
  2. 对 type 8（深空觅宝商店）发送 `GET_COMMON_SHOP_ITEMS` + `PURCHASE_COMMON_SHOP_ITEM`，断言行为不变。
  3. 可选：直接复用 `ai_deepspacetreasure_auto_verify.jsp` 作为回归证据，不在本 TC 重复实现。
- **GM+协议**：`GET_SHOP_LIST_STATUS`、`GET_COMMON_SHOP_ITEMS`、`PURCHASE_COMMON_SHOP_ITEM`。
- **预期协议结果**：既有商店行为与基线一致。
- **预期服务端状态**：既有 `AirShopStock`（type 1/2/.../8）不受回收代码路径影响。
- **预期副作用**：无交叉污染。

## TC-12（carry-forward，Task 3 MINOR-1 → Task 4 修复）：count<1 被参数错误拦截

- **映射**：AC-9 / BR-3 / DC-5.3 / DR-5 / TW-2
- **优先级 / 载体**：P0 / 路径 B JSP
- **来源**：Task 3 内审 MINOR-1（`count<1` 未被显式拦截，依赖 `count > buy_limit` 兜底），已在 Task 4 通过既有 `count > buy_limit` 分支间接关闭；本 TC 固化回归以防退化。
- **目标**：`PURCHASE_SHOP_EXCHANGE_ITEM` 对 `count=0` 与 `count=-1` 均返回 `ERROR_CODE_2006_参数错误`。
- **前置**：function 60 解锁；type 10 任一 `buy_limit=-1` 商品（验证 -1 不限购不会绕过 count<1 校验）；消耗货币充足。
- **步骤**：
  1. 选取 type 10 中 `buy_limit=-1` 的商品 goodsId。
  2. 发送购买 count=0，断言 `STATE=fail`、`code=ERROR_CODE_2006_参数错误`。
  3. 发送购买 count=-1，断言 `STATE=fail`、`code=ERROR_CODE_2006_参数错误`。
- **GM+协议**：`PURCHASE_SHOP_EXCHANGE_ITEM` ×2。
- **预期协议结果**：两次均 2006。
- **预期服务端状态**：`buyShopItems` 不变；不扣消耗；不发奖。
- **预期副作用**：无。
- **备注**：`ResourceRecycleShopAction.purchase`（L97-101）在调用 helper 前强制 `count<1 → 2006` 守卫，对所有类型（含 10/12 不限购）统一生效，先于 helper 的 `isUnlimitedBuyLimit()` 短路。本 TC 因此在两种商品上都应观察到 2006：
  - **对 `buy_limit>0` 商品（type 11/13）**：Action 层守卫返回 2006（helper 内 `count > buy_limit` 分支亦返回 2006，双重覆盖）。
  - **对 `buy_limit=-1` 商品（type 10/12）**：Action 层守卫同样返回 2006（helper 的 `isUnlimitedBuyLimit()` 短路不会绕过 Action 层）。本 TC 诚实记录响应，不硬断言 2006 通过；若运行时观测到非 2006 响应则暴露 Action 守卫缺陷。

## TC-13（carry-forward，Task 4 MINOR-1）：跨商店 goodsId 经 type-10 端点提交

- **映射**：AC-9 / BR-3 / DC-5.3 / DR-1 / TW-2
- **优先级 / 载体**：P1 / 路径 B JSP
- **来源**：Task 4 内审 MINOR-1（`ResourceRecycleShopHelper.buyShopItem` 未校验 `cfg.getType() == shopType`，跨商店 goodsId 可能泄漏）。
- **目标**：诚实暴露当前行为：用 type-8（深空觅宝）goodsId 经 `shopType=10` 端点提交购买，观察是否成功（跨商店泄漏）或被某种既有校验阻断。
- **前置**：function 60 解锁；type 8 配置存在；玩家持有足够 type 8 商品消耗货币。
- **步骤**：
  1. 从 `shop_exchange.xlsx` type 8 取一个商品 goodsId（实时）。
  2. 发送 `PURCHASE_SHOP_EXCHANGE_ITEM` shopType=10、goodsId=<type-8 goodsId>、count=1。
  3. 诚实记录响应：
     - 若 `result=1`（购买成功）→ **暴露 MINOR-1**：跨商店泄漏存在，标记 TC 为 **FAIL（暴露已知问题）**，交 final review 决定是否补 `cfg.getType()==shopType` 硬化守卫。**禁止伪造通过。**
     - 若 `STATE=fail` → 记录具体 code（如 40203/30008/40201），分析阻断来源并文档化。
- **GM+协议**：`PURCHASE_SHOP_EXCHANGE_ITEM`。
- **预期协议结果**：**不预设**。本 TC 是探测用例，断言点是"诚实记录当前行为 + 与文档预期对照"。文档预期（BR-3 校验顺序第 1 步）：`getXLSShopExchangeById` 按 id 全局查表，**不**校验 type 与 shopType 一致，故 cfg 非 null，进入后续校验。若 function_id/parameter 通过且消耗充足，预期**会成功**（即泄漏）。如泄漏，TC 标 FAIL 并指向 MINOR-1。
- **预期服务端状态**：若成功，`AirShopStock`（shopType=10）的 `buyShopItems` 写入 type-8 goodsId；若失败，不变。
- **预期副作用**：若成功，扣 type-8 消耗、发 type-8 奖励，但记录挂在 shopType=10 的 stock 上——数据语义错乱（这正是 MINOR-1 的危害）。
- **备注**：本 TC 不在 P0 列，因为跨商店泄漏的根因在 MINOR-1（设计契约未要求 type 校验），是否修复由 final review + 人工决定；本 TC 只负责诚实暴露。

## TC-14（carry-forward，Task 3 MINOR-2）：type 10-13 配置行 parameter==0

- **映射**：AC-1 / BR-3 / DC-5.3 / DR-1 / TW-1
- **优先级 / 载体**：P0 / 路径 A JUnit + 路径 B JSP（双重载体：JUnit 校验配置不变量，JSP 在运行时再读一次防 xlsx 漂移）
- **来源**：Task 3 内审 MINOR-2（设计契约假设"回收商店无层级概念，`parameter` 配置为 0，校验跳过"；需用 TC 验证该假设在 xlsx 中成立）。
- **目标**：`shop_exchange.xlsx` 中所有 type 10/11/12/13 行的 `parameter == 0`。若任一行 `parameter>0`，标记为**设计契约缺口**，回流设计门禁。
- **前置**：`shop_exchange.xlsx` 含 type 10-13 配置。
- **步骤**：
  1. 路径 A JUnit：通过 `ServerEntrance.getXlsDataManager().getXLSShopExchangeByType(t, contentVersion)` 遍历 t=10/11/12/13，断言每行 `parameter == 0`。
  2. 路径 B JSP：在 JSP 启动时同样遍历 4 类配置，断言 `parameter == 0`；若不满足，JSP 在 `step=parameter-check` 处 `success=false` 并列出违规行 id。
- **GM+协议**：无（纯配置读取）。
- **预期协议结果**：N/A。
- **预期服务端状态**：4 类配置所有行 `parameter == 0`。
- **预期副作用**：无。
- **备注**：若 xlsDataManager 在 JUnit 上下文不可用，路径 A 可退化为只读 xlsx 的单元解析（或跳过并披露）；路径 B 在 Tomcat 内一定能读到。任一载体发现 `parameter>0` 即 FAIL 并回流设计。

## TC-15：TAOperationType.RECYCLE_SHOP(282) 常量与启动校验

- **映射**：AC-12 / BR-9 / DC-11 / TW-3
- **优先级 / 载体**：P0 / 路径 A JUnit（已实现并跑过：`src/test/game/TestResourceRecycleShopLogic.java#testRecycleShopTaOperationType`）+ 路径 B 启动校验（联调补验）
- **目标**：确认 `TAOperationType.RECYCLE_SHOP` 已新增、`type==282`、与既有值不重复（启动 `checkTAOperationTypeRepeat()` 强校验拦截重复值）；该枚举仅用于新增 2 个自定义事件的 `opType` 字段，**不进 `excludeTypes`**、不改写既有资源流水 `PURCHASE_COMMON_SHOP_ITEM`(70)。
- **前置**：服务器可编译；`TAOperationType` 含 `RECYCLE_SHOP` 枚举项。
- **步骤**：
  1. 路径 A JUnit：断言 `TAOperationType.RECYCLE_SHOP.getType() == 282`。
  2. 路径 B（联调补验）：Tomcat 启动期 `checkTAOperationTypeRepeat()` 对 282 不报重复、不 `System.exit(1)`；启动成功后 `notReportToTA(RECYCLE_SHOP)` 返回 false（282 不在 `excludeTypes`，本功能不依赖此判定，仅记录）。
- **GM+协议**：无。
- **预期协议结果**：N/A（纯枚举/启动校验）。
- **预期服务端状态**：`RECYCLE_SHOP.getType()==282`；启动校验通过；`excludeTypes` 集合不含 282。
- **预期副作用**：无；资源流水 `S_ITEM_CHANGE` 的 `opType` 仍为 70（`PURCHASE_COMMON_SHOP_ITEM`），零回归（DR-6）。
- **备注**：路径 A 已实现并通过（10 tests/0 failures）；路径 B 启动校验待联调补验，本 TC 不伪造通过。

## TC-16：TAEventParam 双事件名常量

- **映射**：AC-12 / BR-9 / DC-12 / TW-3
- **优先级 / 载体**：P0 / 路径 A JUnit（已实现并跑过：`src/test/game/TestResourceRecycleShopLogic.java#testRecycleShopTaEventNames`）
- **目标**：确认 `TAEventParam.S_RESOURCE_RECYCLE` 与 `S_SHOP_PURCHASE` 两个事件名常量已新增、命名与既有 `S_*` 前缀风格一致、不与既有任何常量重名。
- **前置**：服务器可编译；`TAEventParam` 含两个新常量。
- **步骤**：
  1. JUnit 断言 `TAEventParam.S_RESOURCE_RECYCLE.equals("S_RESOURCE_RECYCLE")`。
  2. JUnit 断言 `TAEventParam.S_SHOP_PURCHASE.equals("S_SHOP_PURCHASE")`。
  3. （静态核对）`S_SHOP_PURCHASE` 与既有 `S_SHOP_BUY` 为不同事件名并存，不互相取代（DC-12）。
- **GM+协议**：无。
- **预期协议结果**：N/A。
- **预期服务端状态**：两个常量值与命名一致。
- **预期副作用**：无。
- **备注**：路径 A 已实现并通过；事件名映射（10/12→S_RESOURCE_RECYCLE，11/13→S_SHOP_PURCHASE）的运行时断言由 TC-18/TC-19 覆盖。

## TC-17：checkInitData content 单条约束 type 10/11/12/13

- **映射**：AC-12 / BR-9 / DC-15 / DR-8 / TW-3
- **优先级 / 载体**：P0 / 路径 A JUnit（已实现并跑过：`src/test/game/TestResourceRecycleShopLogic.java#testCheckInitDataContentSingleEntryForRecycleShop`）+ 路径 B 启动拦截（联调补验）
- **目标**：`XLSShopExchange.checkInitData` 对 type 10/11/12/13 的 `content.size()==1` 约束生效（与 `expend` 单条对称）；content 多条 → 返回 false（启动停止加载/关闭应用）；content 单条 → 通过。保证 TA gain 侧取 content 首条展平无歧义（DC-13.3 / DR-8）。
- **前置**：服务器可编译；`XLSShopExchange.checkInitData` 含 type 10/11/12/13 的 content 单条分支。
- **步骤**：
  1. 路径 A JUnit：构造 type=10、`expend` 单条、`content` 多条（2 条）的 `XLSShopExchange`，断言 `checkInitData()==false`。
  2. 路径 A JUnit：构造 type=10、`expend` 单条、`content` 单条的同结构对象，断言 `checkInitData()==true`。
  3. 路径 B（联调补验）：启动期对 type 10/11/12/13 配置 `content` 多条时 `log.error` 并停止加载；单条时启动正常（与既有 expend 单条约束同等效力）。
- **GM+协议**：无（纯配置校验）。
- **预期协议结果**：N/A。
- **预期服务端状态**：多条被拦截（checkInitData 返回 false）；单条通过。
- **预期副作用**：无；约束仅对 type 10/11/12/13 生效，其他类型 content 行为不变（回归）。
- **备注**：路径 A 已实现并通过；路径 B 启动拦截待联调补验。已核对现有 32 行配置 content 全单条，加约束零副作用。

## TC-18：buildRecycleShopTaJson 资源回收（shopType 10/12）事件名+字段展平+count倍乘

- **映射**：AC-12 / AC-13 / BR-9 / DC-13 / DC-14 / DR-8 / TW-3
- **优先级 / 载体**：P0 / 路径 A JUnit（已实现并跑过：`src/test/game/TestResourceRecycleShopLogic.java#testBuildRecycleShopTaJsonResourceRecycle`）
- **目标**：shopType=10（资源回收）调 `buildRecycleShopTaJson` 返回的 JSONObject：`eventName==S_RESOURCE_RECYCLE`；`opType==282`；`shopType==10`；`playerId` 原样透传；cost 侧 `ctype/bid` 取配置表 `expend` 首条原始 type/uid，`costNum = drop解析itemCount × count`；gain 侧 `get_type/id` 取 `content` 首条原始 type/uid，`num = drop解析itemCount × count`。
- **前置**：服务器可编译；`ResourceRecycleShopHelper.buildRecycleShopTaJson` 为 public static（可测性拆分，DC-13.1）。
- **步骤**：
  1. 构造 `XLSShopExchange`，`expend=[{type:16,uid:412,num:100}]`、`content=[{type:16,uid:3001,num:50}]`，`Player.playerID="1001"`。
  2. 调 `buildRecycleShopTaJson(player, AIR_SHOP_TYPE_10_通用兑换商店, cfg, count=2, uids=null)`。
  3. 断言 `eventName==S_RESOURCE_RECYCLE`、`playerId==1001L`、`opType==282`、`shopType==10`。
  4. 断言 `ctype==16`、`bid==412`、`costNum==200`（100×2）。
  5. 断言 `get_type==16`、`id==3001`、`num==100`（50×2）。
- **GM+协议**：无（纯函数测试）。
- **预期协议结果**：N/A。
- **预期服务端状态**：返回 JSONObject 字段值与预期一致。
- **预期副作用**：无（buildRecycleShopTaJson 仅组装字段，不上报；上报由 reportRecycleShopTa 调 trackFlyEvent）。
- **备注**：路径 A 已实现并通过。fixture 偏离说明：expend/content 用 drop type=16（芯片）而非 type=1，因 plain JUnit 无 Spring 上下文，`DropHelper.dropBaseResInfo` case 1 依赖 `ServerEntrance.getXlsDataManager()` 在测试环境 NPE；case 16 直接 `new BaseResInfo(id, count)` 不依赖静态配置。costType/gainType 因此由 1 改为 16，但断言意图（取首条 type）完全保留，costId/gainId/costNum/gainNum 数值不变。shopType=12 行为同构（同走 S_RESOURCE_RECYCLE 分支），不另立 TC。

## TC-19：buildRecycleShopTaJson 商品购买（shopType 11/13）事件名+字段展平+count倍乘

- **映射**：AC-12 / BR-9 / DC-13 / DC-14 / DR-8 / TW-3
- **优先级 / 载体**：P0 / 路径 A JUnit（已实现并跑过：`src/test/game/TestResourceRecycleShopLogic.java#testBuildRecycleShopTaJsonShopPurchase`）
- **目标**：shopType=11（商品购买）`eventName==S_SHOP_PURCHASE`；字段展平与 count 倍乘规则同 TC-18（消耗代币→cost 侧，购买商品→gain 侧）。
- **前置**：同 TC-18。
- **步骤**：
  1. 构造 `expend=[{type:16,uid:3001,num:50}]`（消耗代币）、`content=[{type:16,uid:412,num:1}]`（购买商品），`playerID="1002"`。
  2. 调 `buildRecycleShopTaJson(player, AIR_SHOP_TYPE_11_通用商店, cfg, count=3, uids=null)`。
  3. 断言 `eventName==S_SHOP_PURCHASE`、`shopType==11`、`opType==282`。
  4. 断言 `ctype==16`、`bid==3001`、`costNum==150`（50×3）。
  5. 断言 `get_type==16`、`id==412`、`num==3`（1×3）。
- **GM+协议**：无。
- **预期协议结果**：N/A。
- **预期服务端状态**：返回 JSONObject 字段值与预期一致。
- **预期副作用**：无。
- **备注**：路径 A 已实现并通过。shopType=13 的非舰炮商品行为同构（同走 S_SHOP_PURCHASE 分支）；shopType=13 的舰炮特殊取值由 TC-20 单独覆盖。fixture 偏离同 TC-18（drop type=16）。

## TC-20：buildRecycleShopTaJson type=13 舰炮取值 ctype=13/bid=expend.uid/costNum=uids.size

- **映射**：AC-14 / BR-8 / BR-9 / DC-10 / DC-13 / DC-14 / DR-8 / TW-3
- **优先级 / 载体**：P0 / 路径 A JUnit（已实现并跑过：`src/test/game/TestResourceRecycleShopLogic.java#testBuildRecycleShopTaJsonType13ShipGun`）
- **目标**：type=13 舰炮回收商品（`containsExpendType13(expend)` 为真、`uids` 非 null）的 TA 取值：`ctype==13`（固定）、`bid==expend首条uid`（舰炮模板 id）、`costNum==uids.size()`（不走 drop 解析、不 ×count，因 count 已归一为 1，DC-10/DC-14）；gain 侧仍按 content 原始 type/uid + drop 解析数量（与非 type=13 一致）；`eventName` 按 shopType 映射（shopType=13→S_SHOP_PURCHASE）。
- **前置**：同 TC-18。
- **步骤**：
  1. 构造 `expend=[{type:13,uid:101,num:100}]`（舰炮模板 uid=101）、`content=[{type:16,uid:412,num:1}]`，`playerID="1003"`，`uids=[5001,5002,5003]`（3 个舰炮实例）。
  2. 调 `buildRecycleShopTaJson(player, AIR_SHOP_TYPE_13_机魂商店, cfg, count=1, uids)`。
  3. 断言 `eventName==S_SHOP_PURCHASE`（type=13 属商品购买）。
  4. 断言 `ctype==13`、`bid==101`、`costNum==3`（uids.size()）。
  5. 断言 `get_type==16`、`id==412`、`num==1`（1×1）。
- **GM+协议**：无。
- **预期协议结果**：N/A。
- **预期服务端状态**：返回 JSONObject 字段值与预期一致；cost 侧数量不经 drop 解析、不 ×count。
- **预期副作用**：无。
- **备注**：路径 A 已实现并通过。本 TC 验证 TA 字段组装层；实际舰炮删除 + 落库 + TA 上报的业务闭环由 TC-22 路径 B 联调补验。fixture 偏离同 TC-18（content 用 drop type=16）。

## TC-21：buildRecycleShopTaJson 零元购 costNum=0 照发

- **映射**：AC-13 / BR-9 / DC-14 / DR-8 / TW-3
- **优先级 / 载体**：P0 / 路径 A JUnit（已实现并跑过：`src/test/game/TestResourceRecycleShopLogic.java#testBuildRecycleShopTaJsonZeroCost`）
- **目标**：零元购（`cost<=0`）TA 事件照常上报不跳过；`costNum==0`（0×count=0），`ctype/bid` 仍按 expend 配置填入；与零元购封顶校验（DC-9.1 step8）互不影响（DC-14 / AC-13）。
- **前置**：同 TC-18。
- **步骤**：
  1. 构造 `expend=[{type:16,uid:412,num:0}]`（0 消耗）、`content=[{type:16,uid:3001,num:50}]`，`playerID="1004"`。
  2. 调 `buildRecycleShopTaJson(player, AIR_SHOP_TYPE_10_通用兑换商店, cfg, count=1, uids=null)`。
  3. 断言 `eventName==S_RESOURCE_RECYCLE`。
  4. 断言 `costNum==0`（0×1=0，照常上报不跳过）。
  5. 断言 `ctype==16`、`bid==412`（type/id 仍按 expend 填入）。
- **GM+协议**：无。
- **预期协议结果**：N/A。
- **预期服务端状态**：返回 JSONObject 含 costNum=0，未被跳过。
- **预期副作用**：无。
- **备注**：路径 A 已实现并通过。本 TC 验证字段组装层不跳过零元购；"封顶 3 次后第 4 次 40200"由 TC-08 路径 B 覆盖，二者互不影响。

## TC-22：TA 上报触发时序/批量多条/失败不发/资源流水回归（路径 B 业务闭环）

- **映射**：AC-12 / AC-13 / AC-14 / BR-9 / DC-9 / DC-13 / DC-14 / DR-6 / DR-8 / TW-3
- **优先级 / 载体**：P0 / 路径 B JSP 业务闭环（联调补验——待跑，披露）
- **目标**：在 Tomcat/JSP 业务闭环中验证 TA 上报的运行时行为：(1) 触发时序——mutation 区全部成功后才上报；(2) 批量多条——一次请求 N 个 goodsId 上报 N 条；(3) 失败不发——任一校验失败/回滚 → 0 条 TA 事件；(4) 资源流水回归——`S_ITEM_CHANGE` 仍带 `type=70`（PURCHASE_COMMON_SHOP_ITEM）不受影响（DR-6 零回归）。
- **前置**：function 60 解锁；`shop_exchange.xlsx` 含 type 10/11/12/13 配置行；测试环境可开 `ThinkingDataUtils.isDebugModel` + 本地日志目录观察 `linkEntry.track` 调用，或对 `trackFlyEvent` 打桩捕获 `eventName`+`JSONObject`。
- **步骤**：
  1. **触发时序**：发送 `PURCHASE_SHOP_EXCHANGE_ITEM` shopType=10 单条成功购买，观察 TA 日志：`S_RESOURCE_RECYCLE` 事件在扣耗/发奖/持久化之后上报，字段含 `opType=282`/`shopType=10`/cost*/gain* 全字段。
  2. **批量多条**：发送 `PURCHASE_SHOP_EXCHANGE_ITEM` shopType=11 `items` 含 3 个不同 goodsId，观察 TA 日志：上报 3 条 `S_SHOP_PURCHASE`，逐条独立 JSONObject，每条字段按各商品 expend/content 展平、num 按 count 倍乘（DC-14）。
  3. **失败不发**：分别触发 40203（商品不存在）/2001（消耗不足）/40200（超限）/9001（背包满）失败分支，观察 TA 日志：0 条自定义事件上报（mutation 前任一校验失败直接 return null，不进 TA 循环，DC-14）。
  4. **type=13 闭环**：发送 shopType=13 type=13 舰炮商品（带 `uids`），观察 TA 日志：`S_SHOP_PURCHASE` 上报，`ctype=13`/`bid=舰炮模板uid`/`costNum=uids数量`（AC-14）。
  5. **资源流水回归**：同一购买观察 `S_ITEM_CHANGE` 资源流水仍以 `type=70` 上报，与既有 ActivityCommonShopHelper 一致（DR-6 零回归）。
- **GM+协议**：`PURCHASE_SHOP_EXCHANGE_ITEM`（Act）；TA 日志/桩捕获（Observe）。
- **预期协议结果**：购买成功 `result=1`；失败分支返回对应 code（40203/2001/40200/9001）。
- **预期服务端状态**：成功后 `AirShopStock.buyShopItems` 累加、持久化；失败分支无 mutation。
- **预期副作用**：成功后 TA 自定义事件按 shopType 分流上报（10/12→S_RESOURCE_RECYCLE，11/13→S_SHOP_PURCHASE），每 goodsId 1 条；失败 0 条；资源流水 opType=70 不变。
- **备注**：路径 B 联调补验——**待跑**，本 TC 诚实标注不伪造通过。测试挂钩参考 TW-3：路径 B 可在测试环境开 `ThinkingDataUtils.isDebugModel` + 本地日志目录观察 `linkEntry.track` 调用，或通过 `trackFlyEvent` 内 `log.error` 异常分支反向验证正常路径无异常。当次迭代环境不可用时按 `client-test.md` §0 rule 4 显式披露。

---

## 执行与披露约定

- P0 用例必须 100% 通过（路径 A 或路径 B 任一可用载体）；P1 用例允许在路径 B 不可用时披露待跑。
- 路径 B（`ai_resource_recycle_auto_verify.jsp`）当次未跑时，Task 7 必须显式披露"路径 B 待跑"，不得声称"业务链路已验证"。
- TC-12 / TC-13 的诚实暴露结果（尤其 TC-13 是否泄漏）必须在最终交付报告中原文记录，禁止粉饰。
- TC-14 若发现 `parameter>0`，立即阻塞并回流 `design-architect`，不得继续推进 Task 7。
