# 设计方案审查结论

审查对象：D:/svn/server_new/.ai-workspace/specs/features/CaravanGuard/06_design_contract.md
审查对象 sha256：61fe1b59923d96d786d6996804645ec7ccd8621774af84030deba77b298f6210
审查状态：PASS_WITH_WARNINGS
审查轮次：原机器闭环2 / 2已熔断；本次为人工裁决后指定修正复核，不是自动续开的第三轮。

## 审查历史与本次授权

- 第1轮（06 SHA `2d43fbe07c3970c0ab04e4f7544e9d536df5bde2bac0e5a60b550a32b5205962`）：NEEDS_FIX，M1保存接口与失败语义、M2匹配内删号恢复成本、M3同iv正式重建入口；N1跨阶段高品质预算建议。
- 第2轮（06 SHA `dadeed46a8017760265d6761e29983f18b35306c674031a2f80e94eb4e7c8b84`）：M1原问题及M2/M3/N1关闭，但M1修正引入M4“业务已提交后元数据缓存失败触发旧发车回滚”；另有N2恢复期回包口径残留。结论NEEDS_FIX，已按2轮上限停止机器闭环并交人工。
- 用户随后明确裁决：“按推荐修正，复审通过后继续实现”。本次仅核对该指定修正（M4、N2）及直接耦合影响，不将人工裁决伪装成未发生熔断的自动机器轮次。
- 本次只写07；不修改设计/需求/04/生产/测试，不写审批，不替代controller执行门禁。

哈希使用 workflow-state.ps1 / Get-AiSopArtifactHash 同算法：去BOM、CRLF/CR转LF、去行尾空格/Tab、TrimEnd后补一个LF、UTF-8无BOM SHA-256。

## 发现处置与关闭证据

| 编号 | 状态 | 独立复核证据 |
|---|---|---|
| M1 保存接口与假成功 | CLOSED | DC-2.6保留继承的两参节流入口→Caravan三参override，不再把三参false当120秒节流；必要Redis/Mongo结果均检查，Mongo失败lastToDB=0可重试，不修改通用父类/Entry/Mapper。 |
| M2 匹配内删号恢复无界 | CLOSED | DC-2.3禁止同步或投递删号恢复、逐owner MySQL及历史车辆扫描；DELETING仅暂时过滤，原删号职责及单playerId维护保留，TW-2.3有无调用断言。 |
| M3 同iv旧READY误启用 | CLOSED | DC-2.9明确管理JSP Prepare/Status、md锁、token+gn提交、保留nx、正式rg、release_epoch精确匹配；发布全节点检查、同iv从头重建、观察本轮READY再启用均可执行。 |
| N1 高品质跨阶段预算 | CLOSED | DC-2.4明确R=(3-s)×H与M=min(品质缺口,remainingBudget-R)，按SR/SSR优先、再低品质最低/总量分配；TW-2.1有近层全过滤、远层高品质仍获机会的断言。 |
| M4 已提交业务被元数据失败误回滚 | CLOSED（本次指定复核） | DC-2.6、DC-2.7、DR-3.3已精确区分必要业务写与末次lastToDB缓存更新；后者仅在首次Redis和Mongo均已明确成功后才容许告警返回true，同请求对象恢复lastToDB=0，不触发业务回滚。TW-2.5增加正式START_ESCORT故障与Redis/Mongo/车辆冷读。04登记CARAVAN_START_ESCORT_METADATA_FAILURE、INV-CARAVAN-SAVE-METADATA-NO-ROLLBACK和相应用例。 |
| N2 恢复期回包歧义 | CLOSED（本次指定复核） | DC-2.7/2.8/2.9、DR-3.1、TW-2.3和04统一：资格/进度丢失、轮次不匹配或未正式READY→30401；正式gn=rg=release_epoch且READY仍有效、仅部分索引键缺失→可成功少显示并后台修复。 |

### M4按真实调用者复核

读取并核对：

- `src/com/joyfort/minigame/persist/mongo/dao/AbsSinglePlayerModelMongoDao.java:156`：两参入口先检查lastToDB==0或严格大于120秒，再虚调用三参。
- `src/com/joyfort/minigame/game/caravanguard/dao/CaravanPlayerDao.java:90`：当前待改的三参override；约110行 `save(pid,model)` 明确委托三参true；约154行 `findFresh` 可供冷读验证。
- `src/com/joyfort/minigame/game/caravanguard/service/CaravanCommandService.java:796`：增加发车次数并调用save；false分支在约798～807行减回内存次数且把车回PREP，成功分支继续入索引。

新契约下，首次Redis与Mongo业务保存已成功且末次元数据更新失败时，DAO返回true，因此上述false分支不会执行。车辆保持RUNNING、已保存的次数增加1、继续入索引，消除了M4的“失败发车仍消耗次数”轨迹。lastToDB恢复0作用于同一请求模型，后续两参保存必进入Mongo重试判断；这只是幂等保存，不再次增加业务次数。Mongo中成功时间与Redis中的0可不同，但业务字段一致。

### 必要失败与元数据失败分支核对

| 分支 | 新契约结果 | 复核结论 |
|---|---|---|
| 未到Mongo节流点，Redis业务写失败 | false | 不以元数据告警豁免必要业务保存。 |
| 到点/强制保存，首次Redis业务写失败 | false；不写Mongo；内存lastToDB=0 | 明确停止，不误称Mongo成功。 |
| 首次Redis成功，Mongo返回false/抛错 | false；内存恢复0，首次Redis已存0 | 下次两参可重试，不能沿用父类提前设置的成功时间。 |
| Redis与Mongo成功，末次时间回写成功 | true；Redis/Mongo记录成功时间 | 成功时间更新闭环。 |
| Redis与Mongo成功，仅末次lastToDB回写失败 | 告警带pid；内存恢复0；保留可重试时间；true | 不再触发已有发车/其他业务的失败回滚。 |
| 上一分支后刷新witness写失败 | 刷新失败；不得成功下发，无witness不能授权 | DAO业务成功与攻击授权成功分开，未将必要授权失败也豁免。 |

TW-2.2覆盖刷新witness组合；TW-2.5通过正式START_ESCORT验证成功回包、RUNNING、槽位绑定、计数只加1、Redis与Mongo冷读，并验证后续幂等保存。设计没有声称这些测试已经编写或通过。

## 当前发现（按级别）

### BLOCKER

- 无。

### MAJOR

- 无未关闭项。

### MINOR

- 无新增项。

### INFO

- **I1 — 验证责任仍在实现阶段。** `06_design_contract.md` TW-2.2/TW-2.5及04的新增用例和不变量必须实际落地；当前源码仍是待修改基线，本次设计通过不等于DAO/算法已实现或新测试已运行。30/30旧基线也不证明本轮新故障路径通过。
- **I2 — 异常响应未知结果与确定未写入应在实施测试中分开记录。** DC-2.6末次元数据回写失败时，即使网络结果不确定、Redis实际已写成功时间，业务仍已成功、不能回滚；同请求模型恢复0确保本次后续调用可重试。TW-2.5“Redis保留0”应以确定未写入的false故障夹具验证，不应把它解释成网络异常能证明服务器绝未落写。无需增加补偿系统，也不改变已确认的成功语义。
- **I3 — 正式发布全节点双写检查仍属人工运维步骤。** DC-2.9的prepare/status提供轮次证据，不自动证明拓扑升级完成；按原设计保留人工检查，未额外要求通用协调平台。

以上仅为实施/证据提示，不阻断设计通过。

## 专项检查覆盖

### A：宏观规范守门

- **A1架构**：Action→功能Helper/服务→功能DAO保持，管理JSP只作索引Arrange/Observe，原业务链不重写。
- **A2存储与配置**：新字段简写、Mongo真源/Redis派生、XLSDataManager统一加载保持；保存仍走AbsSinglePlayerModelMongoDao与Entry/Mapper/MongoDBUtils。本次仅精确处理已提交业务后的lastToDB元数据，不用“成功”掩盖必要业务写失败，符合coding-style B3.1.4与A1的局部扩展约束。
- **A4时间/A5 Key**：DateUtil、既定TTL、GameParam/RedisKeyEnum与md锁不变，没有新增硬编码key或跨模块时间源。
- **A6协议**：opponents列表及字段、guild_train=null、today_rob_count形态不变；不新增配置下发/裸Map/资源字段；维护30401与既有5001语义分支明确。
- **A7边界/A8无损扩展**：匹配不触发删号重操作，PVP/奖励/配置主加载框架不重构；M4修正保护已有强制保存调用者，scope未扩大。

### B：设计完整性

- **B1条款**：DC-2.6/2.7/2.9、DR-3.3、TW-2.2/2.3/新增TW-2.5与04对应，保存真假失败和恢复期条件明确，无待定占位。
- **B2生命周期**：发车/掠满/运抵/领奖/删号索引收口、候选/witness清理、个人过滤不删共享索引不变。
- **B3故障**：必要写false、纯元数据告警true、witness独立失败、同对象lastToDB重试已闭环；N2成功少显示与维护分支已消歧。
- **B4影响面/B5可测性**：新增测试覆盖真实START_ESCORT调用者，冷读车和玩家业务字段；04补旧路径/invariant/case，未只测DAO返回值或刷新回包。
- **B6旧系统扩展覆盖**：保持原8切面、品质2～6/品质1排除、公会占位及旧PVP兄弟声明；正式查询/写入/重置/补偿与管理入口不漏，代表旧PVP表征仍保留。

### C：已知设计缺陷模式

- 快照自包含：仍从冻结sp派生新层，不改ds/sp/rev，不引入实时防守查询。
- 状态清理：候选/witness与索引全部生命周期保持，gn/rg/nx轮次管理无新增清理漏洞。
- 锁内重操作：请求无Mongo重建/删号恢复；后台页200、maxTimeMS3000、5秒锁token+gn提交仍有效。
- 集群隔离：md锁和nx限制同大服所有版本总页速率，最多2iv；正式发布代次检查保持。
- 异步时序：prepare→本轮READY→启用顺序不变；资格丢失从头恢复维护与局部索引修复分离。
- 缓存一致性：业务已提交后元数据失败不误触发旧回滚；必要失败不生成授权witness，同秒名单/冷读保护保持。
- 旧数据兼容：历史bid、滚更enabled0、同iv正式再建、新名单witness边界保持。
- 补偿幂等：修正避免新增错误补偿，后续lastToDB=0只引起同模型幂等保存，不重复推进计数。

### 算法/性能与语义范围复核

与上一轮已审内容对照，本次指定修正未改变30候选/600秒、12展示、SR/SSR各最多2、品质2～6、冻结车主战力、120默认ID预算（含重复）/已有候选30另计、R预算预留、近多远少按层抽样、30秒补查、软储备、无机器人/SSR全0产出或40层边界。后台索引、发布轮次与Mongo分页参数保持。新增实质语义仅为用户裁决的M4失败结果分类；N2为已有恢复门禁的明确分支，其他增量为对应测试/04追溯，不引入额外业务或通用基础设施改造。

N/A：本次无新增资源奖励、活动赛季、TA字段、客户端业务协议、核心Player字段或存储迁移。不要求为指定修正新增这些产物，不扩大无关旧系统审计。

## 结论

**PASS_WITH_WARNINGS**：M1～M4、N1/N2均关闭，无BLOCKER/MAJOR/MINOR未决；仅保留实施与证据INFO。用户指定修正已在06/04闭环，可由controller按用户授权和现有门禁推进后续实现；本报告本身不写Approve，也不宣称已实现或新测试通过。

原2/2熔断历史保持真实。本次为用户明确裁决后的独立指定复核，没有隐瞒追加自动机器审查。

## 独立派发证据

- subagent_type：design-reviewer，独立于controller。
- subagent session/run id：canonical task `/root/refresh_design_review`。
- 证据引用：原 `collaboration.spawn_agent(task_name="refresh_design_review")`；本次独立 NEW_TASK 明确用户裁决“按推荐修正，复审通过后继续实现”并授权M4/N2指定复核。
- 本次重新打开 `.ai-sop/skills/design-reviewer/SKILL.md`、`.ai-workspace/context/coding-style.md` 原文，读取最新06/04并核对真实DAO/父类/startEscort；其余proto/config/project-summary/business-pattern上下文已在前两轮完整读取，未靠技能摘要替代。未读取Superpowers上游全文，未接管编排。
- 写报告前owner校验：SUPERPOWERS / CODEX / antigravity-caravan-t3 / T3；`workflow-owner.ps1 -Operation Validate` 返回 `VALID`。
- 只更新本07；无生产/测试/01/06/04、owner、审批修改，无回滚/提交。未伪造transcript路径或测试运行证据。
