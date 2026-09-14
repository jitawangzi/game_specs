# RankListPlayerView 测试计划

## 1. 测试策略与范围

覆盖 `RankListPlayerView` 功能:`airRank` / `getTiTanRank` 排行榜下发加密 playerID(全员)+ 前3名 skin/skinLevel,以及复用 `getCurTeamPvpPlayerInfo` 协议查看他人当前编队详情。

**双路径策略**(AGENTS.md 验证须匹配声明):
- **路径 A(JUnit 纯逻辑)**:验证 playerID 加密-解密可逆、null 边界行为、`getPlayerIDFromUsername` 解析。已在 `src/test/game/TestRankListPlayerViewLogic.java` 实现(4 测试全 PASS)。循环本体字段下发因重依赖 Redis/Player/SkinDao 且项目无 mock 框架,无法纯 JUnit 隔离,走路径 B。
- **路径 B(JSP/GM 端到端)**:验证 airRank/getTiTanRank 返回 JSON 字段、点查链路、零改动回归。**需人工在 Tomcat/JSP 运行环境验证**(当前环境无运行游戏服 + 上榜玩家数据)。

## 2. 测试用例(TC)

> **编号映射说明**:01_server_rules.md / 06_design_contract.md 用 `BR-1.1`/`AC-1.1` 子编号(业务语义清晰),但 test-coverage schema 正则 `^(BR|EX|AC)-[A-Z0-9][A-Z0-9_-]*$` 不允许小数点。本测试计划 meta covers 把子点去掉作合规映射,对应关系:`BR-1.1→BR-11`、`BR-1.2→BR-12`、`BR-1.3→BR-13`、`BR-2.1→BR-21`...`AC-1.1→AC-11`... 等(数字拼接,schema 合规)。01/06 契约原文不动。

### TC-01: playerID 加密-解密可逆
<!-- meta: { "id": "TC-01", "title": "playerID 加密-解密可逆", "covers": ["BR-13", "DC-1", "DC-3", "EX-2"], "priority": "P0" } -->
- **前置条件**:真实 playerID 明文(如 "5000001")。
- **触发操作**:调 `IdHideHelper.getUniqueIDByPlayerID(realPlayerId)` 加密,再调 `IdHideHelper.getPlayerIDByUniqueID(uniqueId)` 解密。
- **断言预期**:加密串非 null 且不等于明文;解密还原回真实 playerID。支撑 EX-2 本人从排行榜拿加密串点查自己(解密分支可通)。
- **路径**:A(已实现 `testPlayerIdEncryptionReversible`,PASS)

### TC-02: getPlayerIDFromUsername null 边界
<!-- meta: { "id": "TC-02", "title": "getPlayerIDFromUsername null 边界", "covers": ["BR-13", "DC-1"], "priority": "P0" } -->
- **前置条件**:无 `#` 分隔的非法 username(如 "noSeparatorHere")。
- **触发操作**:调 `PlayerHelper.getPlayerIDFromUsername("noSeparatorHere")`。
- **断言预期**:返回 null(split 不成2段)。印证 DC-1 调用方必须判 null 发空串(否则 IdHideHelper 加密 null 得 "none" 致点查失败)。
- **路径**:A(已实现 `testGetPlayerIDFromUsernameReturnsNullOnBadFormat`,PASS)

### TC-03: IdHideHelper 加密 null 得 "none"
<!-- meta: { "id": "TC-03", "title": "IdHideHelper 加密 null 得 none", "covers": ["BR-13", "DC-1"], "priority": "P0" } -->
- **前置条件**:null 入参。
- **触发操作**:调 `IdHideHelper.getUniqueIDByPlayerID(null)`。
- **断言预期**:返回 "none"(非合法加密串)。印证 DC-1 null 边界约束的必要性。
- **路径**:A(已实现 `testIdHideHelperEncryptsNullAsNone`,PASS)

### TC-04: airRank 排行榜字段下发
<!-- meta: { "id": "TC-04", "title": "airRank 排行榜字段下发", "covers": ["BR-11", "BR-21", "BR-22", "BR-24", "BR-25", "DC-1", "DC-2", "AC-11", "AC-12", "AC-13", "AC-14"], "priority": "P1" } -->
- **前置条件**:GM 构造上榜玩家(含皮肤/不含皮肤各一),调 airRank 协议。
- **触发操作**:读取返回 `rankListDatas`。
- **断言预期**:
  1. 每项含 `playerID`(非空加密串,非明文);
  2. rank 1~3 含 `skin`(≥0);`skin>0` 时含 `skinLevel`;
  3. rank ≥4 不含 `skin`/`skinLevel`;
  4. 原 `rank/userName/userLv/userCombatPower/avatar` 字段不变。
- **路径**:B(待人工 JSP 验证)

### TC-05: getTiTanRank 排行榜字段下发
<!-- meta: { "id": "TC-05", "title": "getTiTanRank 排行榜字段下发", "covers": ["BR-12", "BR-23", "BR-24", "DC-3", "DC-4", "AC-21", "AC-22", "AC-23"], "priority": "P1" } -->
- **前置条件**:GM 构造泰坦上榜玩家,调 getTiTanRank 协议。
- **触发操作**:读取返回 `rankListDatas`。
- **断言预期**:
  1. 每项含 `playerID`(非空加密串);
  2. rank 1~3 含 `skin`/(`skinLevel`);
  3. rank ≥4 不含 `skin`/`skinLevel`;
  4. 原 `rank/userName/avatar/userCombatPower` 字段不变。
- **路径**:B(待人工 JSP 验证)

### TC-06: 点查链路(复用 getCurTeamPvpPlayerInfo)
<!-- meta: { "id": "TC-06", "title": "点查链路复用 getCurTeamPvpPlayerInfo", "covers": ["BR-41", "BR-42", "DC-5", "AC-41", "AC-42"], "priority": "P1" } -->
- **前置条件**:airRank/getTiTanRank 返回的 `playerID` 值。
- **触发操作**:以该 `playerID` 作 `targetPlayerID` 发 `getCurTeamPvpPlayerInfo` 请求。
- **断言预期**:成功返回该玩家当前编队详情(`fightId`/`equipData`/`skinId`/`power` 等非空)。印证复用链路通,无需新建协议。
- **路径**:B(待人工 JSP 验证)

### TC-07: 零改动回归(arenaPvpInfo / opeanGuild)
<!-- meta: { "id": "TC-07", "title": "零改动回归 arenaPvpInfo/opeanGuild", "covers": ["BR-32", "BR-43", "DC-5", "DC-6", "AC-31", "AC-43"], "priority": "P1" } -->
- **前置条件**:调 `arenaPvpInfo` 与 `opeanGuild` 协议。
- **触发操作**:对比返回结构与改动前。
- **断言预期**:
  1. `arenaPvpInfo` 字段/行为完全不变(零改动);
  2. `opeanGuild` 的 `memberList` 字段不变(`id` 本人真实/非本人加密保持)。
- **路径**:B(待人工 JSP 验证)

### TC-08: 编译回归
<!-- meta: { "id": "TC-08", "title": "编译回归", "covers": ["AC-51", "TW-3"], "priority": "P0" } -->
- **前置条件**:全量源码。
- **触发操作**:`./gradlew.bat compileJava --rerun-tasks`。
- **断言预期**:BUILD SUCCESSFUL,exit 0。
- **路径**:A(已验证,2026-08-31 BUILD SUCCESSFUL in 25s exit 0)

## 3. 路径 B 待验证说明

TC-04/05/06/07 需人工在 Tomcat/JSP 运行环境验证(当前 AI 环境无运行游戏服 + Redis + 上榜玩家数据)。验证后补结果证据。在路径 B 验证完成前,不得声称"功能验证完成",只能声称"路径 A + 编译已通过"。
