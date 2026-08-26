# 盐场据点标记功能需求规范 (01_server_rules.md)

## 1. 业务背景与概述

盐场争霸是以军团为单位的跨服据点争夺玩法。为方便军团成员在战中协同作战、集火目标，新增据点标记功能：

- 参加盐场战场的军团成员，可在战场地图中对关键据点进行“标记”或“取消标记”；
- 标记信息仅本军团内参加该战场的成员可见；
- 军团整体在单场战斗中最大标记据点数量为 5（支持系统参数配置）；
- 依托 `SaltFieldBattleHelper` 战场单线程执行机制，保证串行化零锁安全与强一致性。

---

## 2. 业务规则 (Business Requirements - BR)

- **BR-01 标记与取消标记权限**：
  - 属于当前战场内正常参战军团的成员，均可对战场据点进行标记与取消标记操作，无会长/官员职位限制。
  - 玩家不属于该战场或军团已全员淘汰时禁止操作。
- **BR-02 军团标记数量上限控制**：
  - 每个军团在战场中同时被标记的据点最大数量为 `MAX_MARKS`（默认 5，读取 `GameBaseParam.java`）。
  - 当军团已标记数量达到 5 时，继续标记未标记的据点将被拦截并返回错误码 21114。
- **BR-03 可见性与数据隔离**：
  - 标记数据按军团（`BattleLegion`）独立存储；
  - 仅本军团成员在进入战场（`SF_BATTLE_ENTER` / `SF_BATTLE_RE_ENTER`）或操作标记时获取本军团标记，敌方军团完全隔离。
- **BR-04 有效据点范围校验**：
  - 仅允许对地图上配置的有效据点建筑（`XLSSaltFieldTitlePos.java` 中 `buildingId > 0` 的地块）进行标记；普通空地或不存在的地块 ID 禁止标记。
- **BR-05 单线程串行执行与一致性**：
  - 标记相关操作作为 `BattleBaseProcess` 提交至 `SaltFieldBattleHelper.processMsgSync`，在战场绑定的单线程内顺序执行，内存更新天然线程安全，并同步刷入 Redis 备份（支持断线/重启恢复）。
- **BR-06 协议与下发规范**：
  - `SF_BATTLE_ENTER` / `SF_BATTLE_RE_ENTER`：回包下发 `marks: [tileId1, tileId2, ...]`（本军团已标记地块列表）。
  - `SF_BATTLE_STRONGHOLD_MARK`：入参 `{ "battleUid": long, "tileId": int }`，回包 `{ "result": 1, "marks": [...] }`。
  - `SF_BATTLE_STRONGHOLD_MARK_CANCEL`：入参 `{ "battleUid": long, "tileId": int }`，回包 `{ "result": 1, "marks": [...] }`。

---

## 3. 异常边界与处理 (Exceptions - EX)

- **EX-01 玩家不属于该战场或战场未开启**：
  - 触发条件：`battleUid` 不匹配、战场未开启或玩家不在该战场。
  - 处理方式：返回失败，错误码 `SALT_FIELD_ERROR_CODE_21001_盐场战斗未开启`。
- **EX-02 军团已被淘汰**：
  - 触发条件：玩家所在军团大本营已被攻陷淘汰（`battleLegion.getOutTime() > 0`）。
  - 处理方式：返回失败，错误码 `SALT_FIELD_ERROR_CODE_21003_您的军团已被淘汰`。
- **EX-03 标记数量达到上限**：
  - 触发条件：军团已标记 5 个据点，尝试标记第 6 个不同据点。
  - 处理方式：返回失败，错误码 `SALT_FIELD_ERROR_CODE_21114_据点标记数量已达上限`。
- **EX-04 幂等操作**：
  - 触发条件：重复标记同一个已标记据点，或取消未标记的据点。
  - 处理方式：视为幂等成功，返回当前 marks 列表，不报错。
- **EX-05 地块非有效据点**：
  - 触发条件：`tileId` 不在地图配置中，或 `XLSSaltFieldTitlePos.buildingId <= 0`。
  - 处理方式：返回失败，错误码 `SALT_FIELD_ERROR_CODE_21116_无效的据点`。

---

## 4. 验收标准 (Acceptance Criteria - AC)

- **AC-01 标记成功**：未满 5 个标记时，军团成员标记有效据点成功，`BattleLegion` 内存与 Redis 记录该地块 ID，回包返回最新 marks 列表。
- **AC-02 取消标记成功**：军团成员取消标记已标记据点成功，地块 ID 被移出，回包返回更新后 marks 列表。
- **AC-03 上限精确拦截**：已标记 5 个据点时，继续标记第 6 个据点被拦截（错误码 21114），已标记集合保持 5 个不变。
- **AC-04 进入/重连下发**：进入战场（`SF_BATTLE_ENTER`）与重连（`SF_BATTLE_RE_ENTER`）回包均准确下发本军团当前 marks 列表。
- **AC-05 军团数据隔离**：军团 A 的标记仅军团 A 成员可见，军团 B 成员完全不可见军团 A 的标记。
- **AC-06 配置支持热更**：`GameBaseParam.SALTFIELD_MARK_STRONGHOLD_MAX_NUM` 配置修改后，上限规则动态生效。
