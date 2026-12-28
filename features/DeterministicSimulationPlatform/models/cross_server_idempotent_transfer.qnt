// 跨服幂等资产转移协议形式化模型（覆盖在途消息袋 pendingMsgs、取消墓碑 cancelledTxs、
// 退款后延迟旧 RPC 到达防双花、扣款后发 RPC 前崩溃、丢包/延迟超时与 COMMITTED_BUT_TIMEOUT 对账收敛）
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
  // CrossServer 已持久化写入的撤销/退款墓碑集合（阻断退款后延迟旧 RPC 到达导致双花）
  var cancelledTxs: Set[str]
  // 网络中尚未投递或延迟滞留的在途 RPC 消息袋
  var pendingMsgs: Set[str]
  // 每笔事务在 CrossServer 的实际入账次数计数（用于零双花验证）
  var txCommitCount: str -> int
  // GameServer 侧每笔事务状态：INIT / IN_FLIGHT / UNKNOWN_TIMEOUT / CONFIRMED / REFUNDED
  var txStatus: str -> str

  action init = all {
    gameBalance' = INITIAL_TOTAL,
    frozenEscrow' = 0,
    crossBalance' = 0,
    committedTxs' = Set(),
    cancelledTxs' = Set(),
    pendingMsgs' = Set(),
    txCommitCount' = TX_IDS.mapBy(_ => 0),
    txStatus' = TX_IDS.mapBy(_ => "INIT"),
  }

  // GameServer 预扣资产并冻结至托管槽，向网络投递跨服转账 RPC 至 pendingMsgs
  action initiateTransfer(txId: str): bool = all {
    txStatus.get(txId) == "INIT",
    gameBalance >= TX_AMOUNT,
    gameBalance' = gameBalance - TX_AMOUNT,
    frozenEscrow' = frozenEscrow + TX_AMOUNT,
    pendingMsgs' = pendingMsgs.union(Set(txId)),
    txStatus' = txStatus.set(txId, "IN_FLIGHT"),
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    cancelledTxs' = cancelledTxs,
    txCommitCount' = txCommitCount,
  }

  // 故障路径 0（扣款冻结落盘后、发出 RPC 前节点崩溃）：消息未入网，恢复后转入 UNKNOWN_TIMEOUT 对账
  action crashAfterDeductBeforeSend(txId: str): bool = all {
    txStatus.get(txId) == "INIT",
    gameBalance >= TX_AMOUNT,
    gameBalance' = gameBalance - TX_AMOUNT,
    frozenEscrow' = frozenEscrow + TX_AMOUNT,
    txStatus' = txStatus.set(txId, "UNKNOWN_TIMEOUT"),
    pendingMsgs' = pendingMsgs,
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    cancelledTxs' = cancelledTxs,
    txCommitCount' = txCommitCount,
  }

  // 正常路径：CrossServer 收到在途消息且未提交、未写入取消墓碑，幂等入账并成功回包确认
  action crossCommitAndReply(txId: str): bool = all {
    txStatus.get(txId) == "IN_FLIGHT",
    pendingMsgs.contains(txId),
    not(committedTxs.contains(txId)),
    not(cancelledTxs.contains(txId)),
    frozenEscrow >= TX_AMOUNT,
    frozenEscrow' = frozenEscrow - TX_AMOUNT,
    crossBalance' = crossBalance + TX_AMOUNT,
    committedTxs' = committedTxs.union(Set(txId)),
    pendingMsgs' = pendingMsgs.exclude(Set(txId)),
    txCommitCount' = txCommitCount.set(txId, txCommitCount.get(txId) + 1),
    txStatus' = txStatus.set(txId, "CONFIRMED"),
    gameBalance' = gameBalance,
    cancelledTxs' = cancelledTxs,
  }

  // 故障路径 1（COMMITTED_BUT_TIMEOUT）：CrossServer 消费在途消息真实入账，但调用方收到超时转入 UNKNOWN_TIMEOUT
  action crossCommitButTimeout(txId: str): bool = all {
    txStatus.get(txId) == "IN_FLIGHT",
    pendingMsgs.contains(txId),
    not(committedTxs.contains(txId)),
    not(cancelledTxs.contains(txId)),
    frozenEscrow >= TX_AMOUNT,
    frozenEscrow' = frozenEscrow - TX_AMOUNT,
    crossBalance' = crossBalance + TX_AMOUNT,
    committedTxs' = committedTxs.union(Set(txId)),
    pendingMsgs' = pendingMsgs.exclude(Set(txId)),
    txCommitCount' = txCommitCount.set(txId, txCommitCount.get(txId) + 1),
    txStatus' = txStatus.set(txId, "UNKNOWN_TIMEOUT"),
    gameBalance' = gameBalance,
    cancelledTxs' = cancelledTxs,
  }

  // 故障路径 2A（RPC_DROP_PARTITION）：在途消息被网络物理丢弃，调用方超时转入 UNKNOWN_TIMEOUT
  action rpcDropTimeout(txId: str): bool = all {
    txStatus.get(txId) == "IN_FLIGHT",
    pendingMsgs.contains(txId),
    not(committedTxs.contains(txId)),
    pendingMsgs' = pendingMsgs.exclude(Set(txId)),
    txStatus' = txStatus.set(txId, "UNKNOWN_TIMEOUT"),
    gameBalance' = gameBalance,
    frozenEscrow' = frozenEscrow,
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    cancelledTxs' = cancelledTxs,
    txCommitCount' = txCommitCount,
  }

  // 故障路径 2B（RPC_DELAY_TIMEOUT）：调用方先触发超时转入 UNKNOWN_TIMEOUT，但旧消息仍滞留在 pendingMsgs 随时晚到
  action rpcDelayTimeout(txId: str): bool = all {
    txStatus.get(txId) == "IN_FLIGHT",
    pendingMsgs.contains(txId),
    not(committedTxs.contains(txId)),
    txStatus' = txStatus.set(txId, "UNKNOWN_TIMEOUT"),
    pendingMsgs' = pendingMsgs,
    gameBalance' = gameBalance,
    frozenEscrow' = frozenEscrow,
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    cancelledTxs' = cancelledTxs,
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
    cancelledTxs' = cancelledTxs,
    pendingMsgs' = pendingMsgs,
    txCommitCount' = txCommitCount,
  }

  // 对账路径 B：幂等重试在 CrossServer 首次入账并确认（要求既未提交也未写入取消墓碑；
  // 保留网络中可能仍滞留的原始延迟消息 pendingMsgs，使 delayedRpcAfterCommitIgnored 真实可达并校验重复到达幂等丢弃）
  action reconcileIdempotentRetryCommit(txId: str): bool = all {
    txStatus.get(txId) == "UNKNOWN_TIMEOUT",
    not(committedTxs.contains(txId)),
    not(cancelledTxs.contains(txId)),
    frozenEscrow >= TX_AMOUNT,
    frozenEscrow' = frozenEscrow - TX_AMOUNT,
    crossBalance' = crossBalance + TX_AMOUNT,
    committedTxs' = committedTxs.union(Set(txId)),
    pendingMsgs' = pendingMsgs,
    txCommitCount' = txCommitCount.set(txId, txCommitCount.get(txId) + 1),
    txStatus' = txStatus.set(txId, "CONFIRMED"),
    gameBalance' = gameBalance,
    cancelledTxs' = cancelledTxs,
  }

  // 对账路径 C：先在 CrossServer 原子写入取消墓碑 cancelledTxs，再安全回滚退款至 GameServer
  action reconcileNotCommittedRefund(txId: str): bool = all {
    txStatus.get(txId) == "UNKNOWN_TIMEOUT",
    not(committedTxs.contains(txId)),
    not(cancelledTxs.contains(txId)),
    frozenEscrow >= TX_AMOUNT,
    frozenEscrow' = frozenEscrow - TX_AMOUNT,
    gameBalance' = gameBalance + TX_AMOUNT,
    cancelledTxs' = cancelledTxs.union(Set(txId)),
    txStatus' = txStatus.set(txId, "REFUNDED"),
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    pendingMsgs' = pendingMsgs,
    txCommitCount' = txCommitCount,
  }

  // 延迟旧 RPC 到达处理：退款完成后滞留旧消息抵达 CrossServer，被 cancelledTxs 墓碑拒绝并丢弃（零双花）
  action delayedRpcAfterRefundRejected(txId: str): bool = all {
    pendingMsgs.contains(txId),
    cancelledTxs.contains(txId),
    pendingMsgs' = pendingMsgs.exclude(Set(txId)),
    gameBalance' = gameBalance,
    frozenEscrow' = frozenEscrow,
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    cancelledTxs' = cancelledTxs,
    txCommitCount' = txCommitCount,
    txStatus' = txStatus,
  }

  // 延迟重复消息到达已提交事务：幂等丢弃（零双花）
  action delayedRpcAfterCommitIgnored(txId: str): bool = all {
    pendingMsgs.contains(txId),
    committedTxs.contains(txId),
    pendingMsgs' = pendingMsgs.exclude(Set(txId)),
    gameBalance' = gameBalance,
    frozenEscrow' = frozenEscrow,
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    cancelledTxs' = cancelledTxs,
    txCommitCount' = txCommitCount,
    txStatus' = txStatus,
  }

  // 终态滞留动作：全部事务到达终态且在途消息袋完全排空后允许空步推进
  action stutter = all {
    TX_IDS.forall(id => txStatus.get(id) == "CONFIRMED" or txStatus.get(id) == "REFUNDED"),
    pendingMsgs == Set(),
    gameBalance' = gameBalance,
    frozenEscrow' = frozenEscrow,
    crossBalance' = crossBalance,
    committedTxs' = committedTxs,
    cancelledTxs' = cancelledTxs,
    pendingMsgs' = pendingMsgs,
    txCommitCount' = txCommitCount,
    txStatus' = txStatus,
  }

  action step = {
    nondet txId = oneOf(TX_IDS)
    any {
      initiateTransfer(txId),
      crashAfterDeductBeforeSend(txId),
      crossCommitAndReply(txId),
      rpcDropTimeout(txId),
      rpcDelayTimeout(txId),
      crossCommitButTimeout(txId),
      reconcileCommitConfirmed(txId),
      reconcileIdempotentRetryCommit(txId),
      reconcileNotCommittedRefund(txId),
      delayedRpcAfterRefundRejected(txId),
      delayedRpcAfterCommitIgnored(txId),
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

  // 不变量 3：终态一致性（CONFIRMED 必在 committedTxs 且不在 cancelledTxs；REFUNDED 必在 cancelledTxs 且不在 committedTxs）
  val InvTerminalConsistency =
    TX_IDS.forall(id =>
      (txStatus.get(id) != "CONFIRMED" or (committedTxs.contains(id) and not(cancelledTxs.contains(id))))
        and (txStatus.get(id) != "REFUNDED" or (cancelledTxs.contains(id) and not(committedTxs.contains(id)))))

  // 不变量 4：墓碑与提交集合严格互斥（绝不允许退款后延迟旧 RPC 再次提交入账）
  val InvNoLateCommitAfterRefund =
    TX_IDS.forall(id => not(cancelledTxs.contains(id) and committedTxs.contains(id)))

  // 不变量 5（无死锁进度前提与托管守恒）：
  // 合法状态域 + 托管余额精确匹配在途/未提交超时笔数 + 每笔非终态事务与滞留消息均存在至少一条使能推进前提
  val InvNoDeadlock =
    TX_IDS.forall(id => Set("INIT", "IN_FLIGHT", "UNKNOWN_TIMEOUT", "CONFIRMED", "REFUNDED").contains(txStatus.get(id)))
      and (frozenEscrow == TX_IDS.filter(id =>
        txStatus.get(id) == "IN_FLIGHT"
          or (txStatus.get(id) == "UNKNOWN_TIMEOUT" and not(committedTxs.contains(id)))
      ).size() * TX_AMOUNT)
      and TX_IDS.forall(id =>
        (txStatus.get(id) != "INIT" or gameBalance >= TX_AMOUNT)
          and (txStatus.get(id) != "IN_FLIGHT" or (pendingMsgs.contains(id) and frozenEscrow >= TX_AMOUNT))
          and (txStatus.get(id) != "UNKNOWN_TIMEOUT" or committedTxs.contains(id) or (not(cancelledTxs.contains(id)) and frozenEscrow >= TX_AMOUNT))
          and (not(pendingMsgs.contains(id)) or txStatus.get(id) == "IN_FLIGHT" or txStatus.get(id) == "UNKNOWN_TIMEOUT" or committedTxs.contains(id) or cancelledTxs.contains(id)))
}
