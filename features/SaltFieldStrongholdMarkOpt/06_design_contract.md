# 技术设计契约 (06_design_contract.md)

## 1. 架构总览与系统交互

本功能针对盐场战场据点标记系统进行权限管控与标记互斥/替换规则优化。整体架构遵循既有战场的单线程调度与内存驱动模型：

- **单线程无锁串行执行**：标记（`BattleStrongholdMarkProcess`）与取消标记（`BattleStrongholdCancelMarkProcess`）继承自 `BattleBaseProcess`，统一通过 `SaltFieldBattleHelper.getInstance().processMsgSync(...)` 提交至战场的单线程队列执行，保障并发零锁与强一致性；
- **双重权限前置防卫**：在 `preCheck` 阶段提取参战军团实例，结合 `LegionHelper.isManager` 校验玩家职位（仅允许会长 `position == 1` 与官员 `position == 2` 执行），拦截普通成员请求；
- **原子替换与全局唯一**：在 `BattleLegion.getMarks()` 集合变异时，原子移除同据点旧标记以及同类型的旧据点标记，实现“跨据点图标转移”与“单据点图标覆盖”的一体化原子迁移；
- **持久化同步与数据隔离**：修改后同步调用 `SaltFieldBattleDao.saveLegionToDB` 落库 Redis，进场回包仅下发本军团标记，完全保持既有的跨军团隐私隔离。

---

## 2. 设计条款 (Design Contracts - DC)

- **DC-01 标记操作权限校验契约 (Mark Authority Check)**:
  - 引用依据：BR-01, EX-01, AC-01, AC-02
  - 在 `BattleStrongholdMarkProcess.java` 的 `preCheck(JSONObject result)` 中：
    ```java
    BattleLegion battleLegion = battle.getLegions().get(battlePlayer.getBelong());
    if (battleLegion == null) {
        result.put("STATE", "fail");
        result.put("code", AirParam.SALT_FIELD_ERROR_CODE_21003_您的军团已被淘汰);
        return false;
    }
    boolean isManager = LegionHelper.isManager(battleLegion.getLegionId(), battlePlayer.getPlayerId());
    if (!isManager) {
        result.put("STATE", "fail");
        result.put("code", AirParam.SALT_FIELD_ERROR_CODE_21108_无权限操作);
        return false;
    }
    ```
  - 普通成员（`position == 3`）或不在军团中拦截返回 21108，阻断进入 `process()`。

- **DC-02 取消标记操作权限校验契约 (Cancel Mark Authority Check)**:
  - 引用依据：BR-01, BR-04, EX-01, AC-01, AC-02
  - 在 `BattleStrongholdCancelMarkProcess.java` 的 `preCheck(JSONObject result)` 中增加与 DC-01 完全一致的权限校验逻辑，非首领/官员拦截返回 21108。

- **DC-03 图标全局唯一与跨据点转移契约 (Global Icon Singularity & Auto Move)**:
  - 引用依据：BR-02, AC-02
  - 在 `BattleStrongholdMarkProcess.process()` 中：
    - 若 `marks` 中存在 `mark.getMarkId() == req.getMarkId()` 且 `mark.getTileId() != req.getTileId()`，说明该图标之前已被使用在其他据点；
    - 执行自动移除原据点上的该标记，并转移至新据点 `req.getTileId()`。

- **DC-04 单据点单标记与图标覆盖契约 (Single Stronghold Replacement)**:
  - 引用依据：BR-03, AC-03, AC-04, EX-07
  - 在 `BattleStrongholdMarkProcess.process()` 中：
    - 幂等判定：遍历 `marks`，若已存在完全相同的 `(tileId == req.getTileId() && markId == req.getMarkId())`，直接返回 `result: 1` 和当前 `marks`；
    - 原子移除：执行 `marks.removeIf(mark -> mark.getTileId() == req.getTileId() || mark.getMarkId() == req.getMarkId());`，同时清除同据点的旧图标和同图标在其他据点的旧标记；
    - 容量防卫：移除原有的 `SALT_FIELD_ERROR_CODE_21115_该类型标记已使用` 拦截逻辑；若保留数量上限 `GameBaseParam.SALTFIELD_MARK_STRONGHOLD_MAX_NUM` 校验，必须置于 `removeIf` 之后（因 markId 范围 [1, 4] 且全局唯一，正常情况下自然保证 size <= 4，置于 removeIf 之后可杜绝满额时替换失败的假拦截）；
    - 新增标记：执行 `marks.add(new BattleLegion.StrongholdMark(req.getTileId(), req.getMarkId()));`。

- **DC-05 持久化与状态广播契约 (Persistence & Synchronization)**:
  - 引用依据：BR-05, BR-06, AC-05, AC-06
  - 标记或取消标记变更后，紧随调用 `SaltFieldBattleDao.saveLegionToDB(battleUid, battleLegion)` 同步更新 Redis；
  - 接口回包下发更新后的 `marks: [ { "tileId": int, "markId": int }, ... ]`；
  - 协议规范核对声明：本次优化为行为与权限优化，无新增或修改对外协议字段结构，入参出参完全兼容既有协议，符合 `proto-rules.md` §3.4 列表对象非裸 Map 规范及 §3.2 仅下发静态 ID 规范。

---

## 3. 设计规则与风险约束 (Design Rules - DR)

- **DR-01 零锁串行规范 (Single-threaded Execution)**:
  - 所有数据变异均在 `SaltFieldBattleHelper` 分发的单线程内执行，禁止引入外层分布式锁或本地锁，保持零锁高性能。
- **DR-02 权限防御严密规范 (Defense in Depth)**:
  - 权限判定必须依赖 `LegionHelper.isManager(legionId, playerId)`，该方法读取军团成员的真实 `position`（`1: 会长, 2: 官员`），杜绝客户端越权。
- **DR-03 军团数据隔离防泄露规范 (Privacy Isolation)**:
  - 保持 `BattleLegion.marks` 的 `@JSONField(serialize = false)` 注解，进场仅给本军团成员下发 marks，禁止向敌对军团泄露。
- **DR-04 标记状态原子迁移规范 (Atomic Mark Migration)**:
  - 在集合中必须使用 `removeIf` 进行原子清理后再 `add`，杜绝出现同一个 `markId` 出现在多个地块或同一个地块残留多个图标的中间脏状态。

---

## 4. 测试与工作流约定 (Test & Workflow - TW)

- **TW-01 单元测试更新与扩充契约 (Unit Test Enhancement)**:
  - 引用依据：AC-01 ~ AC-06
  - 更新 `TestSaltFieldStrongholdMark.java`：
    1. 重构历史用例 `testTC04_IdempotencyAndConflictValidation`，将其原有的“冲突拦截 21115”断言更新为新行为的“自动迁移与覆盖”断言，消除语义陈旧用例；
    2. 新增 `testTC09_MarkAuthorityCheck`: 验证会长（1）、官员（2）校验通过，普通成员（3）拦截返回 21108；
    3. 新增 `testTC10_CancelMarkAuthorityCheck`: 验证取消标记权限拦截，普通成员返回 21108；
    4. 新增 `testTC11_GlobalIconSingularityAndAutoMove`: 验证图标 1 从据点 1001 转移到据点 1002，据点 1001 标记自动清除；
    5. 新增 `testTC12_StrongholdMarkReplacement`: 验证据点 1001 标记从图标 1 直接替换为图标 2，原图标 1 被覆盖；
    6. 新增 `testTC13_CrossReplacementIntegration`: 验证据点 1001（图标 1）与据点 1002（图标 2），对据点 1001 标记图标 2 时，据点 1002 的图标 2 被清除，据点 1001 变为图标 2。
- **TW-02 自动化验证规范 (Automated Regression)**:
  - 使用 `.\gradlew test --tests test.saltfield.TestSaltFieldStrongholdMark` 定向执行测试，并确保全量 `compileJava` 与 `compileTestJava` 编译通过。
