# CaravanGuard 头脑风暴草稿

> 跨工具热切换用。已确认决策不可回退为「未讨论」；未决问题保持开放。

## 已确认决策

| 时间 | 决策 | 选择 | 备注 |
|---|---|---|---|
| 2026-09-11 | 范围策略 | 个人 + 公会一起设计，避免公会上线时重构个人；实现可分期 | 首轮 1C |
| 2026-09-11 | 存储 | Mongo 真源 + Redis 热缓存/可重建索引 | 2A |
| 2026-09-11 | 免战 | 仅「成功掠夺」满 N 次（默认 3，可配）出池，不可再打 | 失败不计入 |
| 2026-09-11 | 超时邮件 | **不做**。未领奖一直保留到玩家手动领取 | 无 overdue、无补偿邮件 |
| 2026-09-11 | 本期实现切面 | **只上个人可玩**；公会建完整数据模型，**不开公会业务协议** | Q1=C |
| 2026-09-11 | 公会防守快照 | 发车时冻结**车长当前阵容**到 `defenseSnapshot`；二期护卫队只替换该字段内容 | Q2=A |
| 2026-09-11 | 公会占用 | 公会**不能同时发多个车**；未领取的 FINISHED 车仍占占用位，必须领完才能发下一辆（含次日免费车/特快） | Q3=A + 用户补充 |
| 2026-09-13 | TA 编号 | 295–298；294 留给现网 `GET_AB_CHANGE_NAME_REWARD` | Task2 缺口 A |
| 2026-09-13 | Redis 前缀 | `caravan:player:` / `caravan:car:` / `caravan:bucket:` / `caravan:bucket-empty:` / `caravan:replay:` / `caravan:deleted-player:` / `caravan:guild:`；重建锁 `CARAVAN_BUCKET_REBUILD_LOCK:` | Task2 缺口 2=是 |
| 2026-09-13 | 锁 TTL | `CARAVAN_CAR_LOCK` / `COMMIT` / `GUILD_OCCUPY` / `BUCKET_REBUILD` 均为 5000ms | Task2 缺口 3=是 |

## 已排除方案

- 盐场式有状态战斗服 / JVM 进程内房间
- Redis 当镖车主存、领奖后才落 Mongo
- 个人与公会共用同一个战力分桶池、同一套扣奖公式
- 直接调用 `ArenaHelper.starArenaBattle`
- 运抵后超时自动邮件 / 自动释放槽位或占用位
- 本期实现公会准备期/排队/掠夺/领奖协议

## 架构倾向（写入 01 后由 06 落技术契约）

- 运输实体 `Transport`：`type=PERSONAL|GUILD`，状态机 `PREP → RUNNING → FINISHED`（个人跳过 PREP）
- 公会占用位：同一公会在 `{PREP, RUNNING, FINISHED}` 至多 1 辆；领取后才释放
- 掠夺：车级锁 + Double-Check；战报挂在车上
- 战斗：`PVPFightHelper.calOnePVPFight` + 冻结的 `defPvpFightCache`
- 匹配：个人分桶索引 + 公会独立索引；刷新 = N 辆个人 + 1 辆公会（本期公会位为空）
- 扣奖：个人=原始奖励比例+保底；公会=随机 3 格货物（本期协议不开，模型要能表达格子）
- 玩家模块独立 Mongo，不挂 `Player` 大对象
- 军团职位映射：需求 R4/R5 → 本游戏 `position` 1 会长 / 2 官员

## 归属

- Feature: `CaravanGuard`
- ownerId: `SUPERPOWERS_ANTIGRAVITY_CaravanGuard_20260911_01`（agent=CURSOR）
- tier: T3
## 2026-09-15 简化改造共识

- 用户确认：CaravanGuard 采用“正常请求与常规并发正确，极端基础设施故障不自动恢复”的复杂度边界。
- 保留：统一玩家锁、车级互斥、车锁内二次校验、`CaravanCarModel.rev` Mongo CAS、失败日志和人工补偿能力。
- 删除方向：历史奖励补发、登录/GET_INFO 扫描攻击方 operation、Player Receipt、durability reconciler、PendingCaravanCommand、quota/lease/heartbeat 等极端故障恢复机制。
- `CaravanPlayerModel.rev`：目标架构中删除；前提是删除异步写者，所有玩家押镖模型修改均位于统一玩家锁内。
- `CaravanCarModel.rev`：保留；运输实体存在多攻击者、车主领奖、到期与删号等跨玩家并发写入。
- 详细拆分与验证要求见 `08_simplification_plan.md`。

## 2026-10-13 匹配刷新改造共识与接管

- 用户已确认整体讨论方向，并要求继续实现；另明确授权从 Antigravity 接管，当前 CODEX 沿用不可变 ownerId `antigravity-caravan-t3`。
- 需求已整理到 BR-5、EX-10/11、AC-13～19：30 车/600 秒候选、12 车展示、品质 2～6、SR/SSR 恰好各 2、缺失以低品质补位且可不足/空。
- 战力分层不改原理，以车主冻结战力而非护卫战力匹配；距离按层名额偏近，品质优先。
- ±2 → ±4 → ±6 → 全部层只补缺口；全层索引统计不等于全车扫描。候选 ID 读取统一有预算（建议 120），缺车补查限频（建议 30 秒），不延长原始缓存到期时间。
- 公共索引按匹配范围/战力版本/层/品质组织，失效车全局清理；个人冷却、自己/同军团只过滤。索引恢复须分页、限流，与请求内无限重建分离。
- 仅本次实际展示 ID 是攻击白名单。战斗、奖励、跨天、公会占位协议沿用原行为。
- 原始品质概率表的 SSR 权重全为 0，本次不擅自调整发车品质产出；战力表当前 40 层，后续按线上数据调边界，切换需版本重建。
- 因本轮改变已批准业务语义，已按规则 ResetApproval(requirement)，同步作废旧 design 批准；新规范文档门禁仍为 DRAFT，未把接管授权冒记为文档批准。
- 改造前基线：2026-10-13 执行 `gradlew compileJava test --tests test.game.caravanguard.TestCaravanStartAndMatching --tests test.game.caravanguard.TestCaravanGuardProtocols --tests test.game.caravanguard.TestCaravanRefreshAndClaimReset`，exitCode=0，BUILD SUCCESSFUL（2m6s）；JUnit XML 共 30 项（11/10/9），失败/错误/跳过均为 0。日志 `refresh-baseline-test.log`；这是改造前证据，不得替代实现后的验证。
- 代码考古：`CaravanBucketPoolHelper#handleEmptyBucket` 在刷新请求中同步循环重建页；`CaravanGuardHelper#getOpponents` 先保存抽样白名单、再二次过滤组包，改造需白名单严格等于最终展示；`CaravanBucketPoolHelper#isMatchable` 用发车军团快照，而 `CaravanRobService` 用当前军团，匹配需对齐后者。生产代码尚未修改。

### 本轮需求批准与设计审查进度

- 用户已正式回复“确认”，controller 已执行 Approve(requirement)：SHA `2b9fb4a8bb0f4c14481b3f8415895177fbcef3d3441309ba39223063d828e8f2`；设计仍 DRAFT。
- 独立架构师 `/root/refresh_design` 更新了 06/04；独立审查者 `/root/refresh_design_review` 第1轮结论 NEEDS_FIX，见07。三项 MAJOR：两参DAO节流与三参保存结果必须区分；请求不得调用会扫车主全部历史车的DELETING恢复；滚更后同iv重建须有明确触发与新轮READY识别。
- controller 已回派同一架构师统一修正，随后进行最多第2轮独立审查；未进入写实施计划或生产代码阶段，未将旧审查/基线测试冒作新实现验证。
- 执行中出现本会话生命周期过期，已使用官方 RebindSession 恢复，ownerId不变；没有绕过归属保护或伪造审批。
- 第2轮设计审查已完成：M1/M2/M3与N1关闭，但修正引入M4（末次仅lastToDB缓存回写失败仍返回false，会让旧发车路径回滚已成功提交的业务并残留次数），报告仍NEEDS_FIX；另N2为恢复期间少显示/维护失败措辞消歧。已到2轮上限，停止自动修正并交人工。
- 提请人工的具体最小修正：DC-2.6首次Redis保存和Mongo保存均成功后，末次仅lastToDB元数据回写失败仅告警、保留可重试时间，业务返回true；必要存档失败仍false。补正式发车入口、刷新白名单及冷读故障断言。N2明确整份进度丢失返回维护30401，发布资格仍有效而部分索引恢复允许少显示。该建议尚未修改06、未复审，不得标PASS。
- 若用户选择“按推荐修正，复审通过后继续实现”，其含义为人工裁决退回修正并有条件批准本次已呈递设计；先更新06/04并重新独立复审，PASS/PASS_WITH_WARNINGS后才由controller记录design批准与新SHA并进入writing-plans。复审未通过或发生其他实质设计变更则再次呈递，不自动假定批准。

### 人工裁决后的指定修正
- 用户明确答复：按推荐修正，复审通过后继续实现。该授权覆盖已呈递06整体设计及M4/N2指定修正，须独立复核通过后才记录design批准。
- 架构师已修正06/04，增加TW-2.5正式发车故障与witness边界；当前由独立reviewer复核，尚未记录design批准或修改生产代码。

- 人工指定复核PASS_WITH_WARNINGS，M4/N2关闭；design已APPROVED SHA61fe1b59923d96d786d6996804645ec7ccd8621774af84030deba77b298f6210；当前Status两门均MATCH。
- 改生产前再次回归21/21通过（PVP旧代表2、押镖Action协议10、品质/领奖重置9）；日志refresh-preimplementation-regression.log与-evidence.json。完整Tomcat业务验证仍待实现后执行。
- 本轮工作区Git安全基线为9b997b617b034a01c7b87842d02862e22f89964b，ref refs/codex/caravan-refresh-01a13336-baseline；使用临时私有index和commit-tree保存当前已跟踪文件，不改变HEAD和用户真实暂存区。后续Task同法创建明确文件范围检查点和diff，不打包无关暂存。
- QA确认历史计次漂移：01 AC-4/06 DC-4.2写胜败均计次，但CaravanRobService现有if(atkWin)才递增，旧testRobDefeatDoesNotConsumeCountAndRecordsFailCount也锁战败不扣。本轮按DR3.1保护实际计次行为，不改PVP/奖励，记录PRE_EXISTING_LEGACY；不得虚报旧矛盾条款已验证。
- 08_refresh_implementation_plan由架构师编写，controller将自审；QA已只读梳理，待计划就绪写05/SyncCoverage。

## 仅业务维护索引（用户已确认）
用户明确玩法未上线，接受漏写索引使单车/受影响在途车不可见，选择业务同步维护＋刷新有效性校验＋异常日志，取消自动重建/巡检、READY/epoch门槛、对应Spring及运维入口。30/600/12、配额、距离权重、掠夺授权不变。用户原话：按推荐的最终方案来修改。此为本轮变更授权；不据此扩展成通用兼容清理或自动恢复系统。

