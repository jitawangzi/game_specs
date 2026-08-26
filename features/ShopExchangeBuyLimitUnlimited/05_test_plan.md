# ShopExchangeBuyLimitUnlimited 测试计划

## 路径说明
- **路径 A（JUnit）**：本功能可独立验证的最低保证。覆盖 `checkInitData` 校验（AC-1~AC-6）与运行时 `-1` 语义等价性（DC-4/DC-5）。
- **路径 B（Tomcat/JSP）**：运行时 `buyShopItem` 端到端回归（AC-7~AC-9）。**前置依赖**：type 10/12 已被路由到 `ActivityCommonShopHelper`（由其它改动提供）。路由就绪前列为阻塞待办。

## 用例清单

### TC-1 type=10 buy_limit=-1 校验通过
- 覆盖：AC-1、BR-1；设计 DC-3；路径 A；自动化 JUnit；状态 PASS
- 构造 type=10,buy_limit=-1 合法行，调用 checkInitData()，断言返回 true。

### TC-2 type=12 buy_limit=-1 校验通过
- 覆盖：AC-2、BR-1；设计 DC-3；路径 A；JUnit；PASS
- 构造 type=12,buy_limit=-1 合法行，断言 checkInitData() 返回 true。

### TC-3 type=10 buy_limit=0 校验失败
- 覆盖：AC-3、BR-1；设计 DC-3；路径 A；JUnit；PASS
- 构造 type=10,buy_limit=0，断言 checkInitData() 返回 false 且日志含 buy_limit不合法。

### TC-4 type=11 buy_limit=-1 校验失败
- 覆盖：AC-4、BR-1；设计 DC-3；路径 A；JUnit；PASS
- 11 不在允许集合，断言返回 false。

### TC-5 type=8 buy_limit=-1 校验失败
- 覆盖：AC-5、BR-1；设计 DC-3；路径 A；JUnit；PASS
- 老类型不变，断言返回 false。

### TC-6 type=2 buy_limit=5 校验通过
- 覆盖：AC-6、BR-4；设计 DC-3；路径 A；JUnit；PASS
- 老逻辑回归，断言返回 true。

### TC-7 type=10 buy_limit=-2 校验失败
- 覆盖：BR-1；设计 DC-3；路径 A；JUnit；PASS
- 其它负值非法，断言返回 false。

### TC-8 isUnlimitedBuyLimit 仅 -1 为真
- 覆盖：BR-2；设计 DC-2；路径 A；JUnit；PASS
- -1 返回 true，正数返回 false。

### TC-9 红点扫描 -1 不跳过 / 正限购达上限跳过
- 覆盖：BR-2；设计 DC-4；路径 A；JUnit；PASS
- 断言 !isUnlimitedBuyLimit() && buyCount>=buy_limit 的跳过条件。

### TC-10 库存 -1 下发 -1 / 正限购正常
- 覆盖：BR-2；设计 DC-5；路径 A；JUnit；PASS
- 断言 isUnlimitedBuyLimit()?-1:Math.max(0,buy_limit-buyCount)。

### TC-11 type=10/12 -1 商品超额购买不被阻断
- 覆盖：AC-7、BR-2；设计 DC-6/DC-7；路径 B；JSP/Tomcat；阻塞（待路由）
- 前置：type 10/12 路由到 ActivityCommonShopHelper。正式协议 buyShopItem 多次超额购买成功，stock=-1。

### TC-12 type=10/12 -1 零消耗商品仍 3 次封顶
- 覆盖：AC-8、BR-3；设计 DC-6；路径 B；JSP/Tomcat；阻塞（待路由）
- 零元购第 4 次失败，code=ERROR_CODE_40200_数量超过购买限制。

### TC-13 type=2/3/8 老商店购买与库存不变
- 覆盖：AC-9、BR-4；设计 DC-3；路径 B；JSP/Tomcat；阻塞（待路由）
- 老类型全链路回归，stock 与限购行为不变。

## 验证声明（匹配实际运行级别）
- 编译通过（gradlew compileJava exit 0）。
- 路径 A：TC-1~TC-10 全部 PASS（8+4=12 用例，0 失败 0 错误，XML 已确认）。
- 路径 B：TC-11~TC-13 因 type 10/12 路由未由本功能提供，**未运行**，列为阻塞待办。不把路径 A 通过等同于业务链路通过。
