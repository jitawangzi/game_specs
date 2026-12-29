# ZeroBugEngineKit — Wave 3 / S7 规格与测试同步说明

> 任务 ID：`wave3-s7-actor-eviction-and-snapshot-compat`（档位：T2，纯 `game/src/test/` 层，零生产代码修改）  
> 上游握手约定：`doc/03_第七章双轨并行与SPI握手约定.md` · `doc/03_代码质量保障体系专题文档.md`（第七、八章）

## 1. 交付范围与接口对齐

- **Orleans 式虚拟 Actor 离线驱逐在途回调对撞（`EVIL_EVICT_PLAYER_DURING_INFLIGHT`）**：
  - `ActorEvictionCollisionHarness`（`cn.game.games.core.dst`）：锁定标准不变量码 `ACTOR_EVICTION_INFLIGHT_CORRUPTION`，基于 `DeterministicClusterSim` 多节点确定性事件泵复现“源节点在途异步回调未返回 → 离线驱逐 → 目标节点立即上线并推进新写 → 旧回调滞后抵达”竞态窗口，提供无围栏反例（必捕幽灵覆写）与代次围栏正例（安全丢弃旧回调、新节点零污染）。
  - 联动 `HostActorScopeAdapter#evictEntity` 完成真实沙盒 `Player` 卸载与重新上线物理实例隔离校准。
- **历史版本存档二进制兼容语料库**：
  - 语料落点：`game/src/test/resources/snapshots/`（固化 3 份真实 CBOR+Snappy 历史二进制样本 `v1_minimal_legacy_player.cbor.snappy`、`v1_shop_active_state.cbor.snappy`、`v1_full_baseline_player.cbor.snappy` 及 SHA-256 清单 `corpus-manifest.json`）。
  - `SnapshotCompatCorpusVerifier`（`cn.game.games.core.dst`）：锁定标准不变量码 `SNAPSHOT_BACKWARD_COMPAT_BROKEN`，Fail-Closed 核验语料非空、SHA-256 摘要、真实 `CborSnappyUtil` 冷反序列化、`BasePlayerModule#checkModuleInvariants()` 与关键历史字段语义不回退。
- **锁定握手入口测试类**（供工作区 A Wave 3 合流接入 `dst-gate`）：
  - `cn.game.games.core.dst.ActorEvictionAndSnapshotCompatTest`（5 项可执行 JUnit 5 用例）。

## 2. 存量验收资产同步说明（T2 核对）

- 本任务仅新增 `game/src/test/` 下的 DST 生命周期对撞套件、历史快照兼容校验器与二进制语料样本，未修改 `src/main` 业务代码、协议、配表或 `arch-guard-baseline.json`，既有 GM 测试页与模块验收套件经核对无需变更。
