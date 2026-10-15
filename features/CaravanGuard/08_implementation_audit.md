# CaravanGuard 实现审计：分桶战力改为历史最高战力（差量）

- 审计模式：Single-Class Audit（主审 `CaravanCommandService`，含直接联动文件）。非类型/策略扩展，不触发 Protocol Trace。
- 变更基线：`svn diff` 当前 WORKING（`CaravanCommandService`、`CaravanMatchService`、`air_caravan_batch_generator.jsp`、新增 `TestCaravanHistoricalMaxPower`）；`CaravanBucketPoolHelper` 本次无改动，仅核对联动。
- 契约基线：`00_workflow_state.json` 两道门禁 `APPROVED` 且 `hashMatch=MATCH`。
- 【编译证据】：派发包已提供，`exitCode=0`，证据之后生产代码未再改。**注意：证据只跑了新测试，未跑既有 caravanguard 回归**。

## 结论

**审查状态：PASS_WITH_RISKS**（BLOCKER 0 / MAJOR 0 / MINOR 3 / INFO 3）。无阻断项。
路由建议：`QA_VERIFY`。该差量只是取值来源替换，无状态机、发奖或多分支结算，不要求追加 `LOGIC_AUDIT`。

## 审计范围与约束覆盖

- 纳入：`CaravanCommandService`（`snapshotPower` 接口默认方法与 `ProductionCommandRuntime` 实现、`homeBucketId`、`startEscort` 取战力与 CAS 写 `sp`/`bid`/`ds` 段落）、`CaravanMatchService.ProductionMatchStore.currentPower`、`CaravanBucketPoolHelper.maintainCar`、`CaravanGuardHelper` 里 `homeBucketId` 调用与协议 `power` 下发点、JSP、新测试。
- 规则来源：`coding-style.md`（A1/A2/A3、B2、B3.3/B3.4/B3.5、B4）、`proto-rules.md`（协议字段未变）、`01` 第 84/90/101/113/133/144 行、`06` 第 128/153/319/766/768/828/838 行。
- `coding-style.md` 逐项结果：
  - A1 外科手术：PASS，只换取值来源，并删除两处不再使用的 import（`PVPFightAttrsManager`、`DevelopFormationDao`）。
  - A2 注释：基本 PASS，新注释说明了冻结与编队无关的原因；见 MINOR-2。
  - A3 日志：见 MINOR-1。
  - B2 错误码：N/A，无新增错误码；`bucketId<=0` 仍返回 30009。
  - B3.1 / B3.7 / B3.8：N/A，无新增存储字段，`sp`/`bid` 沿用原有简写与语义。
  - B3.3 对象复用：PASS，直接读已加载的 `player`，比原先的 `PVPFightAttrsManager` 查询更轻。
  - B3.4 / B3.5 Fast-Fail：PASS，取战力不再经 Redis/PVP 缓存。
  - B4：PASS，未新增时间 API 或静态导入。
- 协议边界：对外 `power` 字段名未变，仍由 `car.getSnapshotPower()` 下发（`CaravanGuardHelper.java:872`、`:946`），符合 `01` 第 144 行和 `06` 第 828/838 行。

## 契约对照

| 契约点 | 实现落点 | 结论 |
|---|---|---|
| 发车分桶用 `AirRankInfo.maxPower` | `CaravanCommandService.java:1345-1362` | 符合 |
| 发车瞬间冻结进 `sp`，`bid` 同值派生，与 `teamId` 无关 | `CaravanCommandService.java:785-806`（一次取值，`bid` 与 `sp` 同源，`teamId` 只进 `tid` 和 `ds`） | 符合 |
| 失败回滚和成功入池用同一份冻结值 | `CaravanCommandService.java:829-830`、`:845-853` | 符合 |
| 新索引层号由 `car.snapshotPower` 重算 | `CaravanBucketPoolHelper.java:150`，该文件本次无改动 | 符合 |
| 攻击方匹配取历史最高战力 | `CaravanMatchService.java:82` 经 `:421` 默认实现走 `ProductionCommandRuntime.snapshotPower(player)`；旧桶经 `CaravanGuardHelper.java:436` 走 `homeBucketId` | 符合 |
| 协议 `power` 下发冻结战力 | `CaravanGuardHelper.java:872`、`:946` | 符合 |

## 发现

### MINOR-1（可维护性/A3）AirRankInfo 链缺失时静默按 0 战力冻结
- `src/com/joyfort/minigame/game/caravanguard/service/CaravanCommandService.java:1351-1356`
- 表现：`roledata/airData/airRunData/airRankInfo` 任一为 null 时直接 `return 0L`，没有日志。`startEscort` 随后把 0 当成合法战力，车辆被冻结进最低分桶。
- 危害：数据异常时静默入错桶，事后难以定位。原先 PVP 缓存缺失同样返回 0，所以不是新增放大的行为，但这里正好改写了该分支。
- 修复：该分支补一条带 `playerId` 的 `logger.warn`。如需严格，在 `startEscort` 对此情形 fail-fast，但这属于语义变更，需另行决定。
- QA 前必须修复：否。

### MINOR-2（可维护性/A2.6）直接调用点注释仍写"当前战力"
- `src/com/joyfort/minigame/game/caravanguard/service/CaravanGuardHelper.java:435`
- 表现：注释"获取玩家当前战力归属的分桶编号"。取值来源已改为历史最高战力，注释与行为不一致。
- 修复：改成"获取玩家历史最高战力归属的分桶编号……"。
- QA 前必须修复：否。

### MINOR-3（测试覆盖）新测试只覆盖 getter，未覆盖契约的冻结与派生
- `src/test/com/joyfort/minigame/game/caravanguard/service/TestCaravanHistoricalMaxPower.java:12-32`
- 表现：只断言 `snapshotPower` 读 `maxPower`。既有 `TestCaravanConfigLoading.java:593`、`:621` 等用例用 Proxy/Fake 替换了 `snapshotPower`，没有走生产实现。因此以下契约点没有自动化证据：
  - `startEscort` 的 `sp` 和 `bid` 同源于 `maxPower`，且换 `teamId` 不改变二者；
  - 发车后 `maintainCar` 的新索引层号由 `sp` 派生；
  - 攻击方 `currentPower` 默认实现读 `maxPower`。
- 修复：补一个不替换 `snapshotPower` 的用例。使用同一玩家，分别以 `team_id=1`、`2` 发车，冷读断言 `sp==maxPower` 且 `bid` 一致；再让玩家当前编队战力不等于 `maxPower` 作为反例。
- QA 前必须修复：否，建议在 QA 阶段补齐。

### INFO-1 `maxPower` 的刷新时机
- `src/com/joyfort/minigame/game/service/impl/PlayerProcessImpl.java:10749-10750`（范围外，只读核对）
- `AirRankInfo.maxPower` 当前只在该登录流程里按 `power` 抬升。会话内战力增长后，发车和攻击方分桶要到下次登录才反映。这与已批准契约"历史最高战力 = `AirRankInfo.maxPower`"一致，不判缺陷，QA 验收脚本需知晓。

### INFO-2 JSP 写入会覆盖账号上已有的更高 `maxPower`
- `WebRoot/air/air_caravan_batch_generator.jsp:443-452`
- `maxPower>0` 时直接 `setMaxPower`，可能把已有更高值改低。这是测试工具的预期用途（模拟战力段），页面文案已写明"填 0 表示不修改"。落库用了 `updateNow(player, true)` 加 `updatePlayerToRedis`，发车前已完成，且复用同一 `player` 对象，链路正确。
- 副作用：不填 `maxPower` 时，新建账号 `maxPower=0`，勾选"高战力神装切片"不再改变分桶。页面说明已同步。

### INFO-3 范围外历史问题（PRE_EXISTING_LEGACY，不阻断）
- `src/com/joyfort/minigame/game/caravanguard/service/CaravanCommandService.java:826`、`:850`：既有注释带 AI 工具名前缀 `Codex：`，违反 A2.3/A2.4。不在本次 diff 内，也未被放大。建议后续清理，不要求在本差量内修改。

## 历史问题边界

- 本次引入或放大：MINOR-1（改写了该分支但未补日志）、MINOR-2、MINOR-3。
- `PRE_EXISTING_LEGACY`：INFO-3。
- 范围外观察：INFO-1。

## 编译与验证备注

- 编译证据有效，生产代码在证据后未再改。
- 未见新增的未捕获异常、警告噪声或无效断言。
- 证据只覆盖新测试。建议 controller 在 `VerifyCompletion` 前补跑既有 caravanguard 回归，确认 Proxy 型用例未受影响。

## 路由建议

`QA_VERIFY`（无 BLOCKER/MAJOR；3 条 MINOR 不阻断，可在 QA 中并行收口）。
