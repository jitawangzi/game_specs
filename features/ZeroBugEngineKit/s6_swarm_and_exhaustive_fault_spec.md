# ZeroBugEngineKit — Wave 3 / S6 规格与测试同步说明

> 任务 ID：`wave3-s6-swarm-and-exhaustive-fault`（档位：T2，纯 `game/src/test/java/` 层，零生产代码修改）  
> 上游握手约定：`doc/03_第七章双轨并行与SPI握手约定.md` · `doc/03_代码质量保障体系专题文档.md`（第七、八章）

## 1. 交付范围与接口对齐

- **TigerBeetle 式 Swarm 极小容量变异**：
  - `HostSwarmConfigAdapter`（`cn.game.games.core.guard.host`）：实现 `SwarmConfigSpi`，按确定性 `seed` 将 `ShopItemConfig.ShopItemQuota`、`GlobalConst.BoxAdvertNum`、`GlobalConst.HeishiFreeRefresh`、`GlobalConst.BoxAdvertTime` 动态压缩至 `[1, 3]`，返回幂等 `AutoCloseable` 还原句柄并在异常时逆序全量回滚，入口强制执行 `HostGuardPreconditions.requireNonProdNonPressure` Fail-Closed 门禁。
  - `SwarmConfigMutator`（`cn.game.games.core.guard.stateful`）：封装作用域执行与 `-Ddst.seed` / `-Dpbt.seed` 单种子重放解析。
- **SQLite 式第 $k$ 副作用切点确定性穷举故障循环**：
  - `HostPersistenceAndFaultAdapter`（`cn.game.games.core.guard.host`）：实现 `PersistenceAndFaultSpi`，提供真实 CBOR+Snappy 快照编解码校验，以及 Pass 0 切点录制（`recordFaultCutPoints`）与 Pass $k$ 精确故障注入（`TIMEOUT` / `COMMITTED_BUT_TIMEOUT` / `POWER_LOSS`）。
  - `ExhaustiveFaultCampaign`（`cn.game.games.core.dst`）：锁定标准不变量码 `EXHAUSTIVE_FAULT_RECONCILIATION_FAILED`，自动串联 Pass 0（零切点 Fail-Closed 拒假绿灯）+ Pass $1 \dots N$ 逐点狙击、恢复重试与总账守恒对账。
- **锁定握手入口测试类**（供工作区 A Wave 3 合流接入 `stateful-pbt` / `dst-gate`，支持 `-Ddst.seed=<long>` 单种子重放）：
  - `cn.game.games.core.dst.SwarmAndExhaustiveFaultTest`（6 项可执行 JUnit 5 用例）。

## 2. 存量验收资产同步说明（T2 核对）

- 本任务仅新增 `game/src/test/java/` 下的 Swarm 变异与 DST 穷举故障引擎，未修改 `src/main` 业务代码、协议或配表，既有 GM 测试页与模块验收套件经核对无需变更。
