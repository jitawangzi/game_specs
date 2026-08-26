# 技术设计契约 (06_design_contract.md)

## 1. 架构总览与系统交互

盐场据点标记功能定位为战中轻量级协同指挥系统，基于服务器内部现有的单线程战场调度机制落地：

- **无锁串行执行**：所有标记与取消标记操作均封装为 `BattleBaseProcess.java`，通过 `SaltFieldBattleHelper.java:350-394` 提交至当前战场专属的单线程执行队列，天然消除并发竞态条件；
- **军团级隐私隔离**：`BattleLegion.java` 的 `marks` 字段显式标注 `@JSONField(serialize = false)`，杜绝 FastJSON 在进场广播军团列表时发生敌方标记泄露；
- **强一致性与掉线恢复**：在内存中完成增删与上限（5个）校验后，立即同步调用 `SaltFieldBattleDao.java` 刷入 Redis 持久化，支持战场恢复与断线重连。

---

## 2. 设计条款 (Design Contracts - DC)

- **DC-01 协议常量注册**：
  - 在 `PlayerOptionParam.java` 中注册两个战中协议常量：
    ```java
    @OptionFieldInfo(taReport = TAMonitorHelper.TA_RSP, rspSelfDef = 1)
    public static final String SF_BATTLE_STRONGHOLD_MARK = "SF_BATTLE_STRONGHOLD_MARK"; // 盐场战场-标记据点

    @OptionFieldInfo(taReport = TAMonitorHelper.TA_RSP, rspSelfDef = 1)
    public static final String SF_BATTLE_STRONGHOLD_MARK_CANCEL = "SF_BATTLE_STRONGHOLD_MARK_CANCEL"; // 盐场战场-取消标记据点
    ```

- **DC-02 错误码常量声明**：
  - 在 `AirParam.java` 中声明业务错误码：
    ```java
    public static final int SALT_FIELD_ERROR_CODE_21114_据点标记数量已达上限 = 21114;
    public static final int SALT_FIELD_ERROR_CODE_21116_无效的据点 = 21116;
    ```

- **DC-03 系统参数配置定义**：
  - 在 `GameBaseParam.java` 中新增标记上限参数（支持热更配置）：
    ```java
    /**
     * 盐场-单个军团最大标记据点数量
     */
    SALTFIELD_MARK_STRONGHOLD_MAX_NUM(1046, 5),
    ```

- **DC-04 协议 VO 模型**：
  - 在包 `com.joyfort.minigame.game.protocol.air.saltBattle` 下创建：
    1. `AirSaltBattleStrongholdMark.java`：
       - `Request extends AirCommonMessage`：含 `long battleUid`、`int tileId`；
       - `Response`：含 `int result`、`List<Integer> marks`。
    2. `AirSaltBattleStrongholdCancelMark.java`：
       - `Request extends AirCommonMessage`：含 `long battleUid`、`int tileId`；
       - `Response`：含 `int result`、`List<Integer> marks`。

- **DC-05 数据模型与持久化扩展**：
  - 在 `BattleLegion.java` 中扩展：
    ```java
    @JSONField(serialize = false)
    private Set<Integer> marks = new HashSet<>(); // 已标记据点地块 tileId 集合

    public Set<Integer> getMarks() {
        if (marks == null) {
            marks = new HashSet<>();
        }
        return marks;
    }
    ```
  - 在 `toRedisJSONString()` 中手动序列化：
    ```java
    json.put("marks", getMarks());
    ```

- **DC-06 Action 路由注册**：
  - 在 `SaltFieldBattleAction.java` 中注册 `@Command`：
    ```java
    @Command(value = PlayerOptionParam.SF_BATTLE_STRONGHOLD_MARK)
    public JSONObject saltBattleStrongholdMark(JSONObject request) {
        AirSaltBattleStrongholdMark.Request req = JSON.parseObject(request.toString(), AirSaltBattleStrongholdMark.Request.class);
        return SaltFieldBattleHelper.getInstance().processMsgSync(new BattleStrongholdMarkProcess(req));
    }

    @Command(value = PlayerOptionParam.SF_BATTLE_STRONGHOLD_MARK_CANCEL)
    public JSONObject saltBattleStrongholdMarkCancel(JSONObject request) {
        AirSaltBattleStrongholdCancelMark.Request req = JSON.parseObject(request.toString(), AirSaltBattleStrongholdCancelMark.Request.class);
        return SaltFieldBattleHelper.getInstance().processMsgSync(new BattleStrongholdCancelMarkProcess(req));
    }
    ```

- **DC-07 业务 Process 实现**：
  - 在包 `com.joyfort.minigame.game.saltfield.battle.process` 下创建：
    1. `BattleStrongholdMarkProcess`：
       - `preCheck`：继承基础检查；校验玩家参战资格（`isCanFight`）；校验军团是否淘汰（`legionIsEliminated -> 21003`）；校验据点有效性（`XLSSaltFieldTitlePos.buildingId > 0 -> 21116`）。
       - `process`：若当前未标记且 `marks.size() >= max`，返回错误码 21114；否则执行 `marks.add(tileId)`，调用 `SaltFieldBattleDao.saveLegionToDB(battleUid, battleLegion)` 落库，回包返回最新 marks 列表。
    2. `BattleStrongholdCancelMarkProcess`：
       - `preCheck`：继承基础检查与有效性校验。
       - `process`：执行 `marks.remove(tileId)`，调用 `SaltFieldBattleDao.saveLegionToDB(battleUid, battleLegion)` 落库，回包返回最新 marks 列表（幂等）。

- **DC-08 进场数据下发保障**：
  - 在 `BattleEnterProcess.java` 与 `BattleReEnterProcess.java` 的 `process()` 中，仅针对请求玩家所在的本军团加入：
    ```java
    result.put("marks", battleLegion != null ? battleLegion.getMarks() : Collections.emptyList());
    ```

---

## 3. 设计规则与风险约束 (Design Rules - DR)

- **DR-01 零锁串行规范**：必须统一通过 `SaltFieldBattleHelper.processMsgSync` 进行调度，禁止使用额外的分布式锁，保持极简高吞吐。
- **DR-02 隐私防御规范**：`BattleLegion.marks` 必须保留 `@JSONField(serialize = false)`，禁止在全局广播数据中携带。
- **DR-03 静态数据规范**：通过 `ServerEntrance.getXlsDataManager().getXLSSaltFieldTitlePosById` 读取地块配置，禁止标记无建筑（`buildingId <= 0`）地块。
- **DR-04 状态防丢规范**：每次 Process 修改 marks 后，必须紧随调用 `SaltFieldBattleDao.saveLegionToDB`，保证 Redis 与内存强同步。

---

## 4. 测试与工作流约定 (Test & Workflow - TW)

- **TW-01 单元测试覆盖**：编写 `SaltFieldStrongholdMarkTest`，通过 `ServerEntrance.getPlayerProcess().doHttpRequest` 模拟协议，覆盖：
  1. 标记据点成功与回包数据校验；
  2. 取消标记成功与幂等性校验；
  3. 达到 5 个上限后的第 6 个标记拦截（错误码 21114）；
  4. 无效据点地块拦截（错误码 21116）；
  5. 军团淘汰与观战状态拦截；
  6. 进场协议（`SF_BATTLE_ENTER`）回包数据下发及跨军团隐私隔离。
- **TW-02 自动化验证**：通过 `.\gradlew test` 验证整体回归无破坏。

---

## 附：design-reviewer 机器审查报告

```
【审查状态】：PASS
【审查轮次】：Round 2 (Closed Loop)
【发现分级】：BLOCKER: 0, MAJOR: 0, MINOR: 0, INFO: 1 (单元测试用例建议)
【审查结论】：方案在单线程零锁并发、数据隔离防护、Redis 持久化落库及异常边界防护上均满足架构规范，符合准入要求。
【审查 Subagent】：8afde302-3567-4201-8e4a-1985330e7aa3
```
