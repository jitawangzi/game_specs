# 盐场据点标记优化需求规范 (01_server_rules.md)

## 1. 业务背景与概述

盐场据点标记是军团战中协同作战、指挥集火的关键系统。针对战场指挥权的规范性与操作便捷性，本次对标记功能进行如下优化：

1. **指挥权限收归**：仅联盟的首领（会长）和官员拥有据点标记与取消标记权限，普通军团成员禁止操作，防止普通成员误触或恶意改动指挥标记；
2. **标记类型全局唯一与自动替换（图标单开/转移）**：每种标记类型图标（1~4）在军团当前战场中全局至多使用一次。若某图标已被使用在据点 A，点击其他据点 B 相同图标时，自动将该图标从据点 A 移除并转移至据点 B；
3. **单个据点标记覆盖**：每个据点至多显示 1 个标记图标。若据点已有图标，使用其他图标标记该据点时，直接覆盖替换为新图标（新图标若之前在其他据点使用，也会同步清除原据点标记）。

---

## 2. 业务规则 (Business Requirements - BR)

- **BR-01 标记与取消标记权限管控**：
  - 仅当前战场参战军团的**首领（会长）**（`position == 1`）与**官员**（`position == 2`）有权执行标记据点（`SF_BATTLE_STRONGHOLD_MARK`）与取消标记据点（`SF_BATTLE_STRONGHOLD_MARK_CANCEL`）。
  - 普通军团成员（`position == 3`）或未在军团成员列表中的玩家执行标记或取消标记操作，服务端统一拦截并返回错误码 `SALT_FIELD_ERROR_CODE_21108_无权限操作` (21108)。
  - 权限通过 `LegionHelper.isManager(legionId, playerId)` 进行判定。
  - 处于观战状态（`!battlePlayer.isCanFight()`）或军团已全员淘汰（`battlePlayer.legionIsEliminated(battle)`）时同样禁止操作。

- **BR-02 标记图标全局唯一与自动迁移 (Global Icon Singularity & Auto Move)**：
  - 标记类型 `markId`（1、2、3、4），在同一军团当前战场内全局至多存在 1 个。
  - 若 `req.markId` 此前已被标记在某个据点 `tileId_A`（`tileId_A != req.tileId`），执行新标记操作后，自动清除 `tileId_A` 上的该标记，并将其设置到新据点 `req.tileId` 上。

- **BR-03 单据点单标记与覆盖机制 (Single Stronghold Single Icon & Replacement)**：
  - 每个据点至多同时保留 1 个标记图标。
  - 若目标据点 `req.tileId` 此前已被标记为图标 `oldMarkId`（`oldMarkId != req.markId`），执行新标记操作后，新图标 `req.markId` 直接覆盖替换该据点原有的 `oldMarkId`。
  - 综合 BR-02 与 BR-03：执行标记 `(tileId, markId)` 时：
    1. 移除本军团已标记列表中地块为 `tileId` 的任意旧标记；
    2. 移除本军团已标记列表中类型为 `markId` 的任意旧标记；
    3. 将新的 `(tileId, markId)` 加入军团标记列表；
    4. 若传入完全相同的 `(tileId, markId)`，视为幂等成功，列表无变化直接返回。

- **BR-04 取消标记规则**：
  - 首领/官员对目标据点 `tileId` 执行取消标记（`SF_BATTLE_STRONGHOLD_MARK_CANCEL`）时，若该据点存在标记，将其从军团标记列表中移除。
  - 若该据点原本未标记，视为幂等成功直接返回当前标记列表。

- **BR-05 单线程执行与数据强一致性**：
  - 标记与取消标记均通过 `SaltFieldBattleHelper.getInstance().processMsgSync` 提交至战场单线程队列串行执行，确保并发无锁安全。
  - 每次标记列表变更后，同步调用 `SaltFieldBattleDao.saveLegionToDB(battleUid, battleLegion)` 持久化到 Redis，确保掉线恢复与状态一致。

- **BR-06 协议与回包规范**：
  - `SF_BATTLE_STRONGHOLD_MARK`：入参 `{ "battleUid": long, "tileId": int, "markId": int }`，回包 `{ "result": 1, "marks": [ { "tileId": int, "markId": int }, ... ] }`。
  - `SF_BATTLE_STRONGHOLD_MARK_CANCEL`：入参 `{ "battleUid": long, "tileId": int }`，回包 `{ "result": 1, "marks": [ { "tileId": int, "markId": int }, ... ] }`。

---

## 3. 异常边界与处理 (Exceptions - EX)

- **EX-01 职位权限不足**：
  - 触发条件：操作者职位为普通成员（非会长、非官员）。
  - 处理方式：返回失败，错误码 `SALT_FIELD_ERROR_CODE_21108_无权限操作` (21108)。
- **EX-02 战场未开启或玩家不属于该战场**：
  - 触发条件：`battleUid` 不匹配、战场未开启或玩家不在该战场。
  - 处理方式：返回失败，错误码 `SALT_FIELD_ERROR_CODE_21001_盐场战斗未开启` (21001)。
- **EX-03 军团已淘汰**：
  - 触发条件：玩家所在军团已被攻陷淘汰（`battlePlayer.legionIsEliminated(battle)`）。
  - 处理方式：返回失败，错误码 `SALT_FIELD_ERROR_CODE_21003_您的军团已被淘汰` (21003)。
- **EX-04 观战状态禁止操作**：
  - 触发条件：玩家为观战人员（`!battlePlayer.isCanFight()`）。
  - 处理方式：返回失败，错误码 `ERROR_CODE_SERVER_ERROR_5001_服务器响应错误` (5001)。
- **EX-05 非法标记类型**：
  - 触发条件：`markId < 1 || markId > 4`。
  - 处理方式：返回失败，错误码 `ERROR_CODE_SERVER_ERROR_5001_服务器响应错误` (5001)。
- **EX-06 无效据点地块**：
  - 触发条件：`tileId` 不在配置中或建筑类型为 0（`posConf == null || posConf.getBuildingId() <= 0`）。
  - 处理方式：返回失败，错误码 `SALT_FIELD_ERROR_CODE_21116_无效的据点` (21116)。
- **EX-07 幂等操作处理**：
  - 触发条件：重复对同一据点设置相同标记类型，或取消未被标记的据点。
  - 处理方式：视为幂等成功，返回 `result: 1` 及当前 marks 列表。

---

## 4. 验收标准 (Acceptance Criteria - AC)

- **AC-01 权限校验拦截**：普通成员调用标记或取消标记协议，被严格拦截并返回错误码 21108；会长和官员调用均可成功执行。
- **AC-02 图标跨据点自动转移**：据点 1001 标记图标 1，接着对据点 1002 标记图标 1，据点 1001 的标记被清除，据点 1002 成功标记图标 1，marks 列表中仅有 `[{tileId: 1002, markId: 1}]`。
- **AC-03 同一据点图标覆盖**：据点 1001 标记图标 1，接着对据点 1001 标记图标 2，据点 1001 图标变为 2，marks 列表中仅有 `[{tileId: 1001, markId: 2}]`。
- **AC-04 跨据点交叉覆盖综合场景**：据点 1001 标记图标 1，据点 1002 标记图标 2；此时对据点 1001 标记图标 2，则据点 1002 上的图标 2 被清除，据点 1001 原有的图标 1 被覆盖为图标 2，marks 列表中仅有 `[{tileId: 1001, markId: 2}]`。
- **AC-05 取消标记成功与幂等**：官员或会长对已标记据点取消标记成功，marks 相应移除；重复取消返回成功且数据无误。
- **AC-06 进场数据与持久化一致**：标记变动后 Redis 数据同步更新；进场协议 `SF_BATTLE_ENTER` 下发正确的最新 marks 列表。
