# CrossMine 头脑风暴阶段共识草稿

- **Feature**: `CrossMine`
- **TaskId**: `cross-mine-v1`
- **档位**: `T4`（用户 `/goal` 显式指定）
- **决策共识（自主 `/goal` 模式采用推荐方案）**：
  1. **生命周期与战区归属（1A）**：复用 `CrossActivityBase` + `PlayerActivityBase` 一表双类跨服活动底座，通过 `DefaultActivityScopeResolver` 按 `scopeKey = "group_<groupId>"` 划分战区，与 `CrossWorldBoss`（ID=51）、`CrossGuildWar`（ID=52）平行隔离，分配 `ActivityTypeEnum.CrossMine(19)`、`Activity.xml ID=53`。
  2. **占领与争夺判定（2A）**：个人占领 + 服务端权威战力/镜像异步判定。挑战无主矿脉对阵配表守军战力；挑战有主矿脉检查保护期与自身非占领态，战力判定胜出后向 `CrossServer` 发起邮箱串行抢占；单人同时最多占领 1 座矿脉（占新自动结算并释放旧矿）。
  3. **收益结算与被抢机制（3A）**：按占领分钟数线性产出，设单次最大占领时长上限 `maxHoldMinutes`；支持主动收获/撤离、满时惰性释放发邮；被抢占时按 `plunderPermille` 掠夺少量已产出归攻方，剩余保底通过 `MailHelper.sendMail` 异步邮件发给原占领者；`onEnd()` 幂等全量结算发邮。
- **排除方案**：
  - 常驻独立跨服系统（1B）：需额外新增 `DistributedObjectType` 与独立装载器，改造成本高且不利于赛季重置。
  - 公会共有矿点（2C）：与已有 `CrossGuildWar` 玩法定位重叠，个人抢矿更能补充跨服个人 PVP/资源竞争维度。
