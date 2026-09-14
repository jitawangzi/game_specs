# Task 5 高风险逻辑审计（Mode A）

- **结论**: `PASS_WITH_WARNINGS`
- **Commit**: `89d3227` (`feat: fence caravan player commits`)
- **编译证据**: 派发包 `exitCode=0`，`BUILD SUCCESSFUL in 33s`（本轮未再编译）
- **审计模式**: Mode A（单方法/同链路关键方法）
- **专项规则**: 已启用 `.ai-workspace/context/logic-audit-game-server.md`（游戏服 / Redis 玩家锁 / 缓存与落库）
- **契约基线**: `.ai-workspace/specs/features/<Feature>/01|06|00` 本工作区未检出；以代码、单测断言与方法注释为行为契约代理。无 `[AUDIT-EXEMPT]` 命中项。
- **路由建议**: `QA_VERIFY`（无 BLOCKER/MAJOR；QA 前不必回 IMPLEMENTATION）

## 审计对象

| 锚点 | 路径 |
|---|---|
| `PlayerIDLockHelper#getPlayerIDLock` | `src/com/joyfort/minigame/game/helper/PlayerIDLockHelper.java` |
| `PlayerLockContext#resolveLeaseMillis` / `bind` | `src/com/joyfort/minigame/game/lock/PlayerLockContext.java` |
| `CaravanPlayerCommitFence#commit`（Lua token + 不回填） | `src/com/joyfort/minigame/game/caravanguard/service/CaravanPlayerCommitFence.java` |
| `PlayerMapperImpl#updateCaravanCritical` | `src/com/joyfort/minigame/persist/mybatis/game/mapper/impl/PlayerMapperImpl.java` |
| `CaravanPlayerDurabilityReconciler#reconcile` / `schedulePending` | `src/com/joyfort/minigame/game/caravanguard/service/CaravanPlayerDurabilityReconciler.java` |
| 请求锁生命周期 | `PlayerProcessImpl#doHttpRequest` finally |

## 逻辑契约摘要

- **输入**: 已大写的 `optionTypeUpper`、playerId、REDIS `PLAYER_LOCK` key/token；候选 `Player` + `operationId`。
- **输出**: 锁结果枚举；Lua `1` 才算 Redis 整档提交成功（boolean）；reconcile 是否在 MySQL 冷读见到同一 Receipt。
- **状态**: ThreadLocal 绑定 token/租期；Redis 锁值=token（PX 毫秒）；Player Redis 整档；AirData `crd` Receipt。
- **副作用**: 成功 Lua SET/HSET **不**回填入口 Player、**不**直写 MySQL；请求锁释放后再异步 fresh-lock 重读 Redis 强制 MySQL。

## 方法/链路清单

1. `doHttpRequest` 取锁 → `dispatchType` → finally `releaseRedisLock` → `schedulePending` → `PlayerLockContext.clear`
2. `getPlayerIDLock` 按协议解析租期 → `RedisUtils.getRedisLock`（PX）→ 成功才 `bind`
3. `updateCaravanCritical` → `CaravanPlayerCommitFence.commit`：ThreadLocal token 作 Lua ARGV[1]
4. `reconcile`：新 token 抢 30s PLAYER_LOCK + commit lock → `loadRedisPlayer`（禁止长请求 candidate）→ `forceMysql` → 冷读 Receipt

## 分支对照

### `getPlayerIDLock`

| 分支 | 返回 | 是否 bind | 租期 |
|---|---|---|---|
| `unlockOptionTypeSet` | `LOCK_NO_NEED` | 否 | — |
| 无 playerID 且协议不需要 | `LOCK_NO_NEED` | 否 | — |
| lockKey/UUID 空 | `LOCK_FAIL` | 否 | — |
| `openPlayerIDLock=false` | `LOCK_NO_NEED` | 否 | — |
| `SET NX PX` 成功 | `LOCK_SUCCESS` | 是 | `resolveLeaseMillis` |
| 抢锁失败 / 异常 | `LOCK_FAIL` | 否（异常时若 SET 已成功可能泄漏至 TTL，既有模式） | — |

`resolveLeaseMillis`：`CARAVAN_ROB_OPPONENT` → 90000；其它 `CARAVAN_*` → 30000；**其余（含 LOGIN / GET_PLAYER_INFO）→ `RedisLockEnum.PLAYER_LOCK.getLockTime()` = 8000 ms**。`startsWith("CARAVAN_")` 在 ROB 特判之后，不会把掠夺打成 30s。唯一生产调用方已 `toUpperCase()`。

`getRedisLock` / `tryGetDistributedLock` 使用 `PX` + 毫秒，与 8000/30000/90000 对齐。旧协议不会被 30s 误伤。

### Lua `commit`

| 分支 | 行为 |
|---|---|
| candidate/backend/operationId 非法 | false，不写 Redis |
| ThreadLocal 无 token | false |
| `eval` 异常 | false |
| `GET lock ~= token`（过期/被新请求覆盖） | 0 → false，**不 SET** |
| token 匹配 | SET 或 HSET 整档 JSON → `addPendingOperation` → true |

成功路径只写 Redis，返回 true，**没有任何把 candidate 赋回入口 Player 的语句**。`updateCaravanCritical` 仅转发。

过期 token 盖新写：Redis 锁值为新 token 时，旧 token Lua `GET` 失败。单测 `testExpiredLongRequestCannotWriteAfterNewPlayerUpdate` 覆盖该语义。

### reconciler

`schedulePending` 在 **已经 `releaseRedisLock`** 之后、`clear()` 之前快照 pending，异步执行。`reconcile` 用新 UUID 抢锁，`loadRedisPlayer` 现读 Redis，不接收请求期 candidate。`forceMysql` → `updateNow(player, true)`。

抢 fresh 锁 / commit 锁 / Redis 无档 / Redis 无 Receipt / MySQL 无 Receipt：false + warn，finally 释放已持锁。

## 维度结论

| 维度 | 结果 |
|---|---|
| 返回契约一致性 | PASS：锁枚举 / Lua boolean / reconcile boolean 各分支语义一致 |
| 分支与边界 | PASS：租期三档完整；null optionType 走 8s 默认 |
| 状态流转 | PASS：先放请求锁再调度耐久化；成功提交不回填入口对象 |
| 链路闭环 | PASS：写 Redis 用 token 门闩；MySQL 用当时 Redis 档 + Receipt |
| 幂等/补偿/重试 | PASS 主不变量；WARN 见下（抢锁失败不重试） |
| 变量语义 | PASS：lockUUID vs player JSON vs operationId 未混用 |
| 旧协议兼容 | PASS：非 `CARAVAN_` 仍 8s PX |

## 游戏服专项模式对照

| 模式 | 结论 |
|---|---|
| 并发重入与竞态 | PASS：请求锁串行；Lua 内 GET+SET 原子 |
| 分布式锁缺陷 | PASS：token 比较释放；reconcile 新 token；commit 用 `CARAVAN_PLAYER_COMMIT_LOCK` |
| 缓存与持久化不一致 | WARN：Redis-primary 故意晚刷 MySQL；Lua SET 无 EXPIRE，TTL 要等 `updateNow` 才按 `updatePlayerToRedis` 补回 |
| 缓存已更新持久化未完成 | 设计如此；崩溃窗口 Redis 有档、MySQL 可能落后，不构成过期 token 盖写 |
| 恶意输入/越权 | N/A（本 Task 无客户端字段信任变更） |
| 请求顺序与跨账号 | N/A |
| 测试入口误用 | N/A |
| 关键副作用非原子 | PASS：整档 Lua 一次提交；失败不写 |
| 奖励记录与回包 | N/A（本 Task 不组协议） |
| 补偿/重试不幂等 | WARN：`reconcile` 失败即返回，无重试队列 |
| 跨天重置 / LAZY_RESET / LIMIT_STATE_POISONING | N/A |
| 单测内存断言假象 | PASS：过期覆盖用例冷读 `reloadFreshPlayer`；不回填用例分断言入口 vs Redis |
| 重登重建 | N/A |
| 中断恢复/混跑 | PASS：过期 token 不能盖新 SET |
| 日志可追溯 | PASS：mismatch / lua error / reconcile fail 带 pid+op |
| 旧数据读取 | PASS：Receipt 仅新增 `crd` 简写键，单测禁止污染既有 AirData 键名 |
| 多节点滚更互相覆盖 | PASS：锁 token 门闩 |

## 红队推演

1. **乱序**：不先 QUERY 直接写——本 Task 不改入口校验；提交仍需持有当前 PLAYER_LOCK token。
2. **锁过期后新请求已写入**：旧请求 Lua 失败，Redis 保持新档。PASS。
3. **中间态**：Lua 成功、请求锁已放、reconcile 尚未跑：其它请求可抢锁并基于最新 Redis 再提交。旧 candidate 不能再 SET。PASS。reconcile 抢锁失败则 MySQL 延迟，见 MINOR。

## 发现

### W1 — Lua SET/HSET 不带 Player key TTL

- **级别**: MINOR
- **分类**: 链路闭环 / 缓存与持久化
- **证据**: `CaravanPlayerCommitFence.java` `LUA_LOCK_THEN_SET` / `LUA_LOCK_THEN_HSET` 仅 `SET`/`HSET`；对比 `PlayerHelper.updatePlayerToRedisV2` 带 `getPlayerRedisExpireTime()`。
- **风险**: 提交成功到 reconciler `updateNow` 之间 Player Redis key 可能无 TTL。reconcile 失败时窗口拉长。不会导致过期 token 盖新写。
- **修复建议**: Lua 在 token 匹配后 `SET` 同时 `PEXPIRE`（或 `SET key value EX/PX`），与 `updatePlayerToRedis` 对齐。非 QA 前门禁。
- **QA 前必须修复**: 否

### W2 — reconciler 抢锁失败丢任务

- **级别**: MINOR
- **分类**: 幂等补偿
- **证据**: `CaravanPlayerDurabilityReconciler#reconcile` 在 `tryFreshPlayerLock` / `tryCommitLock` 失败时 `return false`，无重试。`schedulePending` 只投递一次。
- **风险**: 高峰时 MySQL 缺 Receipt，直到后续某次成功 reconcile/`updateNow`。Redis 仍为真源，且持锁请求不会被旧 candidate 覆盖。
- **修复建议**: 有限次延迟重试或与既有异步落库汇合。非 QA 前门禁。
- **QA 前必须修复**: 否

### I1 — `playerMutationDeadline` / `hasRemainingLease` 未接入 commit

- **级别**: INFO
- **分类**: 契约一致性
- **证据**: `PlayerLockContext.bind(..., optionTypeUpper)` 为掠夺写入 `acquiredAt+75000`；`CaravanPlayerCommitFence.commit` 只校验 token，不读 mutation deadline。
- **风险**: Redis 锁仍有效时，超过 75s 预算的掠夺仍可能 Lua 成功。本 Task 点名的过期 token 不变量仍由 Redis GET 保证。
- **修复建议**: 若后续 DC 要求硬切 75s，在 Lua 前 `hasRemainingLease` 或把 deadline 纳入脚本。
- **QA 前必须修复**: 否

## 历史 vs 本次

- **本次引入**: 按协议租期、Lua token 门闩、不回填、释放锁后 fresh-lock 重读 Redis。
- **PRE_EXISTING_LEGACY**: `getPlayerIDLock` 异常路径可能已抢到锁却返回 FAIL 不释放（TTL 回收）；`PlayerMapperImpl.update` 半小时节流；`forceMysql` 走 `updateNow` 会顺带 `updatePlayerToRedis`。
- **PlayerProcessImpl / PlayerIDLockHelper 在 git 中显示为整文件新增**：审查按最终控制流，不把编码损坏注释当逻辑缺陷。

## 未验证盲区

- 未跑 JUnit（按审查纪律不重复套件）；建议 QA 跑 `TestCaravanPlayerCommitFence`。
- 未在真实 Jedis 上核对 `eval` 返回 `Integer` vs `Long`（代码已兼容 Number）。
- `ONE_PLAYER_ONE_KEY=false` 的 HSET 路径仅生产 `RedisLuaEvalBackend` 启用，单测 fixture 走 SET。

## 门禁

无 BLOCKER/MAJOR。结论 **`PASS_WITH_WARNINGS`**。可进入 QA 验证。
