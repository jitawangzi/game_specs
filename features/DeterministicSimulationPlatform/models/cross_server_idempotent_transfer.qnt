// 跨服幂等资产转移协议形式化模型（覆盖 RPC 丢包超时与 COMMITTED_BUT_TIMEOUT 对账收敛）
// 关联设计契约：.ai-specs/features/DeterministicSimulationPlatform/06_design_contract.md（INV-03, STM-06）

module CrossServerIdempotentTransfer {
  pure val INITIAL_TOTAL: int = 300
  pure val TX_AMOUNT: int = 100
  pure val TX_IDS: Set[str] = Set("tx1", "tx2", "tx3")

  // GameServer 本地可用余额
  var gameBalance: int
  // GameServer 已预扣冻结、待跨服终态收敛的托管余额
  var frozenEscrow: int
  // CrossServer 权威持久账本余额
  var crossBalance: int
  // CrossServer 已持久化提交的幂等事务键集合
  var committedTxs: Set[str]
  // 每笔事务在 CrossServer 的实际入账次数计数（用于零双花验证）
  var txCommitCount: str -> int
  // GameServer 侧每笔事务状态：INIT / IN_FLIGHT / UNKNOWN_TIMEOUT / CONFIRMED / REFUNDED
  var txStatus: str -> str

  action init = all {
    gameBalance' = INITIAL_TOTAL,
    frozenEscrow' = 0,
    crossBalance' = 0,
    committedTxs' = Set(),
    txCommitCount' = TX_IDS.mapBy(_ => 0),
    txStatus' = TX_IDS.mapBy(_ => "INIT"),
  }

  // GameServer 预扣资产并冻结至托管槽，发起跨服转账 RPC
  action initiateTransfer(txId: str): bool = all {
    txStatus.get(txId) == "INIT",
    gameBalance >= TX_AMOUNT,
    gameBalance' = gameBalance - TX_AMOUNT,
    frozenEscrow' = frozenEscrow + TX_AMOUNT,
    txStatus' = txStatus.set(txId, "IN_FLIGHT"),
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    txCommitCount' = txCommitCount,
  }

  // 正常路径：CrossServer 幂等入账并成功回包确认
  action crossCommitAndReply(txId: str): bool = all {
    txStatus.get(txId) == "IN_FLIGHT",
    not(committedTxs.contains(txId)),
    frozenEscrow >= TX_AMOUNT,
    frozenEscrow' = frozenEscrow - TX_AMOUNT,
    crossBalance' = crossBalance + TX_AMOUNT,
    committedTxs' = committedTxs.union(Set(txId)),
    txCommitCount' = txCommitCount.set(txId, txCommitCount.get(txId) + 1),
    txStatus' = txStatus.set(txId, "CONFIRMED"),
    gameBalance' = gameBalance,
  }

  // 故障路径 1（COMMITTED_BUT_TIMEOUT）：CrossServer 真实提交入账，但调用方收到超时转入 UNKNOWN_TIMEOUT
  action crossCommitButTimeout(txId: str): bool = all {
    txStatus.get(txId) == "IN_FLIGHT",
    not(committedTxs.contains(txId)),
    frozenEscrow >= TX_AMOUNT,
    frozenEscrow' = frozenEscrow - TX_AMOUNT,
    crossBalance' = crossBalance + TX_AMOUNT,
    committedTxs' = committedTxs.union(Set(txId)),
    txCommitCount' = txCommitCount.set(txId, txCommitCount.get(txId) + 1),
    txStatus' = txStatus.set(txId, "UNKNOWN_TIMEOUT"),
    gameBalance' = gameBalance,
  }

  // 故障路径 2（RPC_DROP_PARTITION）：请求丢包远端未提交，调用方超时转入 UNKNOWN_TIMEOUT
  action rpcDropTimeout(txId: str): bool = all {
    txStatus.get(txId) == "IN_FLIGHT",
    not(committedTxs.contains(txId)),
    txStatus' = txStatus.set(txId, "UNKNOWN_TIMEOUT"),
    gameBalance' = gameBalance,
    frozenEscrow' = frozenEscrow,
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    txCommitCount' = txCommitCount,
  }

  // 对账路径 A：幂等查询发现 CrossServer 已提交，安全收敛为 CONFIRMED（绝不重复入账、绝不退款）
  action reconcileCommitConfirmed(txId: str): bool = all {
    txStatus.get(txId) == "UNKNOWN_TIMEOUT",
    committedTxs.contains(txId),
    txStatus' = txStatus.set(txId, "CONFIRMED"),
    gameBalance' = gameBalance,
    frozenEscrow' = frozenEscrow,
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    txCommitCount' = txCommitCount,
  }

  // 对账路径 B：幂等重试在 CrossServer 首次入账并确认（处理丢包超时后的幂等重试）
  action reconcileIdempotentRetryCommit(txId: str): bool = all {
    txStatus.get(txId) == "UNKNOWN_TIMEOUT",
    not(committedTxs.contains(txId)),
    frozenEscrow >= TX_AMOUNT,
    frozenEscrow' = frozenEscrow - TX_AMOUNT,
    crossBalance' = crossBalance + TX_AMOUNT,
    committedTxs' = committedTxs.union(Set(txId)),
    txCommitCount' = txCommitCount.set(txId, txCommitCount.get(txId) + 1),
    txStatus' = txStatus.set(txId, "CONFIRMED"),
    gameBalance' = gameBalance,
  }

  // 对账路径 C：明确核实 CrossServer 未提交后执行安全回滚退款至 GameServer
  action reconcileNotCommittedRefund(txId: str): bool = all {
    txStatus.get(txId) == "UNKNOWN_TIMEOUT",
    not(committedTxs.contains(txId)),
    frozenEscrow >= TX_AMOUNT,
    frozenEscrow' = frozenEscrow - TX_AMOUNT,
    gameBalance' = gameBalance + TX_AMOUNT,
    txStatus' = txStatus.set(txId, "REFUNDED"),
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    txCommitCount' = txCommitCount,
  }

  // 终态滞留动作：全部事务均到达终态（CONFIRMED 或 REFUNDED）后允许空步推进
  action stutter = all {
    TX_IDS.forall(id => txStatus.get(id) == "CONFIRMED" or txStatus.get(id) == "REFUNDED"),
    gameBalance' = gameBalance,
    frozenEscrow' = frozenEscrow,
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    txCommitCount' = txCommitCount,
    txStatus' = txStatus,
  }

  action step = {
    nondet txId = oneOf(TX_IDS)
    any {
      initiateTransfer(txId),
      crossCommitAndReply(txId),
      rpcDropTimeout(txId),
      crossCommitButTimeout(txId),
      reconcileCommitConfirmed(txId),
      reconcileIdempotentRetryCommit(txId),
      reconcileNotCommittedRefund(txId),
      stutter,
    }
  }

  // 不变量 1：全服资产总账绝对守恒（Game 余额 + 托管冻结余额 + Cross 账本余额 == 初始总资产）
  val InvGlobalAssetConservation =
    gameBalance >= 0 and frozenEscrow >= 0 and crossBalance >= 0
      and (gameBalance + frozenEscrow + crossBalance == INITIAL_TOTAL)

  // 不变量 2：每笔事务幂等键在 CrossServer 至多提交入账一次（绝对零双花）
  val InvNoDoubleSpend =
    TX_IDS.forall(id => txCommitCount.get(id) <= 1)

  // 不变量 3：终态一致性（CONFIRMED 必在 committedTxs 中；REFUNDED 必不在 committedTxs 中）
  val InvTerminalConsistency =
    TX_IDS.forall(id =>
      (txStatus.get(id) != "CONFIRMED" or committedTxs.contains(id))
        and (txStatus.get(id) != "REFUNDED" or not(committedTxs.contains(id))))

  // 不变量 4（状态域与多笔托管精确匹配安全不变量，非时态活性 <>）：
  // 全部事务均处于合法状态域，且 frozenEscrow 精确等于全部在途/未提交超时事务笔数之和乘以单笔金额，确保多笔并发对账或退款路径可达
  val InvNoDeadlock =
    TX_IDS.forall(id => Set("INIT", "IN_FLIGHT", "UNKNOWN_TIMEOUT", "CONFIRMED", "REFUNDED").contains(txStatus.get(id)))
      and (frozenEscrow == TX_IDS.filter(id =>
        txStatus.get(id) == "IN_FLIGHT"
          or (txStatus.get(id) == "UNKNOWN_TIMEOUT" and not(committedTxs.contains(id)))
      ).size() * TX_AMOUNT)
}
