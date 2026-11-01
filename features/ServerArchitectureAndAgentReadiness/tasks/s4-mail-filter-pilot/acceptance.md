# 邮件筛选试点（T2）

依据用户授权实现ALL/UNREAD/HAS_CLAIMABLE_ATTACHMENT。Controller另行安排两次实际外部独立评审；本开发任务不派审、不提交推送、不关闭bug。

## 行为与边界

- 仅当前IN_GAME连接且Player仍持有该连接可查询；请求不接受玩家ID。未认证、替换连接和退出中拒绝，缓存旧序号重放之前也核对当前连接。
- 旧空请求仍返回完整ALL列表，这是保留的全量兼容路径，不宣称有页大小上限。新客户端显式设置ALL或任何分页字段启用有界分页：未设置page_size默认50，显式1..100有效，0/负数/超限拒绝。未知枚举拒绝，不能降级ALL。
- ALL只排除已删除和非当前玩家邮件，保持旧可见范围，不额外剔除已读、已领或过期。缺配置邮件响应配置ID使用既有0值安全展示，不改写实体配置ID。UNREAD额外要求see=false。查询不调用登录清理、标记已读、领取、发奖、Charge、DAO写入或其他模块初始化。
- CLAIMABLE与receive入口共用MailRewards：排除已领、已删除、未来发送、公告（实体或配置Type=1）、缺失非零MailConfig、负有效期和过期。截止秒仍有效，过期加法用long。显式有效附件优先；空附件才回退MailConfig.Reward。配表奖励为非空完整偶数数组，ID/数量均正。坏JSON、非数组、null元素、非整数/非正ID数量、超65536字符附件不能回退配置。重复JSON字段也视为畸形；解析不填充Mail的attachmentList缓存。资格仅判断邮件自身条件，不预执行奖励模块，不保证后续资源系统无故障。
- 固定createTime、id倒序。新分页候选内存至多pageSize+1，单次O(n log pageSize)扫描当前内存，不访问DB或任意玩家。旧全量路径O(n log n)。
- 游标92字符，HMAC绑定版本、玩家、筛选、起始上界和末项。格式错、超长、篡改和跨玩家/筛选以原52错误码及可辨识MAIL_*原因拒绝。密钥只在进程内；重启或跨节点必须重新开始，不承诺游标跨节点有效。
- 页间按当前状态筛选：起始上界以前的新邮件留给刷新；上界以内末项之后的新邮件可以出现。读、领、删除、配置/时间变更会改变后页；锚点删除仍可继续。已越过游标的邮件重新符合条件不会倒退补回。数据和时间资格不变时重复页稳定，不承诺变更期间不漏项或快照一致。

## 协议字段核对

发布须先完成服务端升级再启用新客户端筛选；旧服务端会忽略新增请求字段，不能宣称支持新筛选。旧客户端发送空请求继续获得完整ALL；此试点没有自动启用或修改部署配置。

| 字段/编号 | 来源/权限 | 类型/缺省 | 兼容与断言 |
|---|---|---|---|
| request.filter=1 | 客户端意图，服务端校验 | optional enum ALL=0/UNREAD=1/HAS_CLAIMABLE_ATTACHMENT=2 | presence区分旧空与新ALL，未知值52 |
| request.page_size=2 | 客户端意图 | optional int32，未设50，显式1..100 | 显式0拒绝，旧客户端不发 |
| request.cursor=3 | 服务端原样回传 | string，空第一页 | 绑定当前玩家/相同筛选，重启失效 |
| response.mails=1 | 当前玩家内存Mail | repeated MailInfo，稳定倒序 | 原tag/类型不变，旧空仍完整ALL |
| response.next_cursor=2 | 本页边界 | string，空到尾 | 旧客户端忽略，新客户端顺序翻页 |

## 验证与证据

`evidence/generate-mail-protocol.ps1`以protoc 3.12.1在独有目录生成MailMsg.java和包含依赖的MailMsg.desc，逐字节核对存档。protobuf-java为3.12.2。PbProtocol注册ID不变，不运行会覆盖人工Handler的全量PbProtocolGenerator，记录其源输入哈希。

`evidence/run-review-tests.ps1 -Mode All`全新clean/test-compile六模块含simulationclient；保留timing任务330个逐方法目标（Core67/Timing6/Game194/Login13/DatabaseGame45/DatabaseLogin4/Benchmark1）各一次，增加20个邮件方法。新Surefire XML核对精确方法集合，无缺失、额外、重复、跳过。Compile/Test/Database/E2E/MailTest支持定向运行，失败和私有完整日志保留。

新JVM A仅INSERT两个专用t_user账号和15行t_mail，使用正式MailMapper持久化，经独占loopback、真实protobuf注册/编解码、IdVirtualThreadProcessor玩家邮箱、MailHandler、MailModule执行实际ClientMailFilterTest。A退出后新JVM B用新物理连接及MailMapper装入新的Player/MailModule，重跑三种筛选、全页遍历、重复页、边界拒绝、跨玩家/筛选游标和隔离断言，并明确拒绝A进程签发的旧游标。各进程精确ALL=13/UNREAD=11/CLAIMABLE=4；查询前后新连接读取全部列原始字节摘要须一致。mails为JsonIgnore，不能以聚合快照冒充Mail持久化。

B finally及独立Cleanup进程按唯一ID逐行验证player_id/sender/title或账号username/third_uid后精确删除，再以新的Game/Login连接确认均空。无DDL、不触碰支付表/历史凭证/业务账号。Apollo只读获取凭据，逐字符Java Properties转义，当前身份私有ACL临时文件经S2_DB_CONFIG传入并finally删除；Log4j使用file URI，原始日志不回显。

限制：loopback是自有TCP封装，物理WebSocket写入为夹具，保留真实GameClient编码/缓存/计时；IN_GAME认证由夹具显式建立。配置经正式MailConfig XML构造器生成进程内夹具，不改共享XML。MailMapper冷读后只装载邮件，不执行会写库的登录清理阶段。不验证完整Login/Game启动、真实登录鉴权、生产集群/路由或真实策划配置。

可执行隔离客户端示例：`pwsh -NoProfile -File .ai-workspace/specs/features/ServerArchitectureAndAgentReadiness/tasks/s4-mail-filter-pilot/evidence/run-review-tests.ps1 -Mode E2E`。已确认专用完整环境后，同一场景可由`pwsh -NoProfile -File ./run_client.ps1 -TestClass cn.game.simulation.test.ai.ClientMailFilterTest`执行；本任务不盲目启动完整环境。
