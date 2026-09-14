# SkinLevelDisplay 需求规则

## 目标
完善皮肤等级功能，支持客户端自主选择并设置出战皮肤的形象展示等级（`level`），以替代原本直接下发的皮肤最大等级。同时在客户端“使用皮肤协议”中增加 `level` 参数与合法性校验，在“使用皮肤回包”与“登录下发 skinInfo”中同步下发当前生效的展示等级 `level`，全服所有外观展示场景统一以该展示等级进行形象呈现。

## 背景
皮肤形象通常按等级阶梯逐步解锁（例如 3、6、9 级各解锁一个进阶形象）。此前服务端仅下发了皮肤当前养成的最大等级，导致玩家即便解锁了多个形象，也只能被动展示最高等级外观，无法自由选择展示心仪的历史进阶形象。因此需要支持客户端在穿戴皮肤时主动指定展示等级，并由服务端完成合法性校验、持久化存储以及全链路下发展示。

---

## 需求条款（BR）

### BR-1：SkinHelper 皮肤等级与可见性核心计算升级
- `SkinHelper.getSkinLevel(SkinData skinData, int skinId)`：获取指定皮肤的实际养成最大等级。
  - 优先从 `skinData.getSlm()` 获取；若无但存在于旧版 `skinList` 则兜底为 1；若未拥有返回 0。
- `SkinHelper.getPlayerUseSkinLevel(Player player)`：获取玩家当前出战皮肤的**展示等级**。
  - 若玩家未开启功能或未穿戴皮肤，返回 0；
  - 优先读取 `skinData.getUsl()`；
  - **防御与老数据兼容兜底**：若 `usl <= 0`（老数据或未单独设置展示等级），自动兜底返回该皮肤的最大养成等级 `getSkinLevel(skinData, useSkin)`；若 `usl > 最大养成等级`，自动截断为最大养成等级。
- `SkinHelper.getVisibleUseSkinLevel` 系列重载方法：
  - 各重载方法计算被查看方的出战皮肤等级时，统一改为使用其**展示等级**（而非单纯最大等级）；
  - 当皮肤对查看方版本不可见（跨版本未开放，`getVisibleUseSkin(...) <= 0`）时，统一返回 0；可见时返回有效展示等级（>= 1）。

### BR-2 ~ BR-10：10 大外观场景统一生效（保持协议字段不变）
- 保持已实现的全部 10 大外观展示场景契约不变：
  - **BR-2** 排行榜（`RankBaseHelp` / `StageRankHelp`）前 3 名 `skinLevel`；
  - **BR-3** 竞技场（`ArenaHelper`）前 3 名 `skinLevel`；
  - **BR-4** 军团乱斗（`MeleeBattleHelper` & `MeleePlayerMatch`）`skinLevel` / `askl`；
  - **BR-5** 虫洞组队（`WormholeTeamHelper`）`skinLevel`；
  - **BR-6** PVP 战斗与战报（`PVPFightHelper`）`skinLevel` / `atkSkinLevel` / `defSkinLevel` / `askl` / `dskl`；
  - **BR-7** 军团星球大战（`LegionHelper`）`skinLevel`；
  - **BR-8** 星际争霸（`StarCraftFightHelper` & `StarCraftMemberMsgInfo`）`skinLevel`；
  - **BR-9** 空港运输掠夺（`PlayerAirPortHelper` & `AirPortBoxInfo`）`boxOwnerSkinLevel` / `boxRobSkinLevel`；
  - **BR-10** 虫洞实时战场单元（`EnterSceneOperation` & `BattleUnit`）`skinLevel`。
- 底层统一通过 `SkinHelper.getPlayerUseSkinLevel` 或 `SkinHelper.getVisibleUseSkinLevel` 获取，全部自动无缝切换为玩家自定义的展示等级。

### BR-11：SkinAction 使用皮肤协议入参扩展与校验
- `PlayerOptionParam.USE_SKIN` 协议新增展示等级入参 `level`（整型）。
- 入参校验规则：
  - 当 `id > 0`（穿戴皮肤）时：
    - 若客户端传入了有效的 `level > 0`：必须满足 1 <= level <= 玩家该皮肤拥有的最大养成等级。
      - 若 `level > 最大养成等级` 或 `level < 1`，判定为参数非法，拦截并返回错误码 `AirParam.ERROR_CODE_2006_参数错误`；
      - 若合法，以客户端传入的 `level` 作为该皮肤的生效展示等级。
    - 若客户端未传 `level` 或传入 `level <= 0`（兼容老客户端请求）：自动回退使用玩家该皮肤的当前最大养成等级。
  - 当 `id == 0`（卸下皮肤）时：展示等级自动重置为 0。

### BR-12：已穿戴皮肤修改展示等级机制放行
- 原逻辑中若 `data.getUse_skin() == id` 会直接报 `ERROR_CODE_30610_皮肤已穿戴`；
- 调整规则：
  - 当穿戴相同皮肤（`data.getUse_skin() == id`）时，若传入的展示等级与当前保存的展示等级不一致（`level != data.getUsl()`），允许更新并保存新的展示等级；
  - 仅当皮肤 ID 相同且展示等级也完全相同时，才判定为重复操作并返回 `ERROR_CODE_30610_皮肤已穿戴`。

### BR-13：存储结构持久化扩展（SkinData）
- `SkinData` 新增持久化字段 `private int usl = 0;`（玩家当前使用皮肤的展示等级，按项目规范简写为 usl 以节省 Redis/Mongo 存储）；
- 在 `SkinHelper.useSkin` 穿戴成功时记录 `data.setUsl(targetLevel)`，卸下时重置为 0，并保存至 Redis/Mongo。

### BR-14：使用皮肤协议回包补充展示等级
- `SkinAction.useSkin` 请求处理成功后，在返回结果 JSON 中增加字段 `"level"`：
  - 穿戴成功回包：`{"result": 1, "use": skinId, "level": targetLevel}`；
  - 卸下成功回包：`{"result": 1, "use": 0, "level": 0}`。

### BR-15：玩家登录协议下发展示等级
- 在 `PlayerHelper` 登录下发的主协议包中，`SkinHelper.getSkinInfoOnLogin(player)` 组装的 `"skinInfo"` 对象内，补充与 `"use"` 同层级的展示等级字段 `"level"`：
  - 穿戴皮肤时下发当前生效的展示等级（>= 1）；
  - 未穿戴皮肤（`use <= 0`）时下发 0；
  - 示例结构：`"skinInfo": {"use": 1001, "level": 3, "skins": [...], "achievementIds": [...], "hideSkins": [...]}`。

---

## 例外与约束（EX）

- **EX-1：同显同隐铁律**：当且仅当目标玩家穿戴皮肤且该皮肤对查看方版本可见（`skin > 0`）时，才向其他玩家下发展示等级 `skinLevel`；未穿戴或不可见时严格不下发 `skinLevel` 键或置 0。
- **EX-2：老数据与无损平滑兼容**：
  - 对于未曾通过新协议指定过展示等级的历史玩家数据（`usl <= 0`），统一默认展示其当前拥有的最大养成等级，杜绝出现等级为 0 或空形象异常；
  - 登录下发的 `skinInfo.level` 即使历史老账号无新字段，也通过上述兼容规则自动返回当前生效等级。
- **EX-3：等级越界严防**：
  - 客户端不得通过请求篡改展示高于其实际拥有的皮肤等级形象；即便本地包体有更高阶模型，服务端严格以 `slm` 中的最大拥有等级为上限进行硬性校验拦截。

---

## 验收标准（AC）

- **AC-1**：`SkinAction.useSkin` 接收 `id` 与 `level`，正确执行等级边界校验（超上限报错、合法成功、缺省回退最大等级）；
- **AC-2**：已穿戴皮肤请求不同 `level` 能成功更新展示等级并回包 `"level": level`；相同 `id` 与相同 `level` 正确报错重复操作；
- **AC-3**：玩家登录下发的 `skinInfo` 中包含与 `use` 同层级的 `level`，数值与出战展示等级一致；
- **AC-4**：全服 10 大外观场景通过 `SkinHelper` 获取到的 `skinLevel` 正确体现玩家自主设置的展示等级；
- **AC-5**：全工程编译（`.\gradlew compileJava`）无警告无报错；
- **AC-6**：编写针对性的完整单元测试并通过 100% 回归。
