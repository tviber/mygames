# 恶魔城改动记录

> 版本 0.1.4（后续补丁不升版本号）
> 只提交 `games/demon-castle/**` 和根 `README.md`
> 最后更新：2026-12-14

## Issue #2 重构

实现与验收数据见 [Issue #2 交付说明](ISSUE_2_DELIVERY.md)。下文保留交接基线和历史记录。

## 试玩验收工具

- 从 `codex/dc-issue-2-repair` 继续：新增独立存档的人工巡图、真实键盘路线回放、冰牢历史缺陷负例、既有全套回归、发布包检查和自然/辅助主线报告。操作与覆盖边界见 [试玩与合并验收](PLAYTEST.md)。

## 已提交

### e0fd9e3 v0.1.4 工程化整改

- 存档改原子写（`.tmp` → 校验 → 覆盖），保留 `.bak` 并在损坏时回退；支持 v1→v2 旧档迁移；新增存档回归测试。
- 战斗：`battle.gd` 3040 → 2049 行，UI 拆到 `battle_ui.gd`；修复敌人 AI 招式名匹配失败；UI 改为对象池复用。
- 探索：`exploration.gd` 2220 → 1272 行，拆出 `room_renderer` / `roam_controller` / `interaction_resolver` / `encounter_director`；`party_menu.gd` 1064 → 618 行。
- 导出排除未使用的图集；文档数据同步为真实值；版本统一为 0.1.4。
- 删除过时截图测试；`full_flow_sim` 移到 `tests/manual/`。

### d801049 出口与遇敌对齐原作

- `gate-hall` 删掉非原作的向下门；沉水石阶改为经 `orig-42 → catacomb-cistern → catacomb-stairs` 抵达。
- 7 个房间补回明雷：`gate-hall`、`clock-bridge`、`gallery-rest`、`library-atrium`、`orig-40`、`orig-41`、`throne-antechamber`，遇敌按原作权重。
- 校验器增加出口目标、落脚点、遇敌一致性检查。

### ee9bbe9 序章演出、明雷锁停、返回标题

- 菜单加「返回标题」，两步确认，先存档。
- 序章按原作走位：威廉先到城门，辛普、芭芭拉随后，阿修罗战后再登场；删除自创旁白。
- 新增舞台原语：`beat`（无文本节拍）和 `walk`（同房间补间走位）。
- 明雷接触改为落地同步检测并立即锁停，去掉触发前的惯性步。

## 2026-12-14 复刻重构交接基线

### 共享核心与数据

- `DataDB` 已加载原作宝箱和任务，增加房间显示名、任务、战斗背景路径及分场景商店查询。新增地图键 1、数字键盘 1、Tab。
- `GameState` 增加任务状态与信号、三个存档槽及 v3 存档格式，槽 0 保留旧路径。存档测试用当前版本号判断迁移结果，另测 v2 迁移和更高版本拒绝。
- 探索层支持按旗标永久开门，已预留进房、交互和打开地图的调用点。任务导演、地图界面、三槽菜单和门锁数据仍需接入。
- `scripts/build_missions.py` 从 111 个场景生成 26 条任务定义。场景 125 的注册文本不代表任务已经开始，实际状态由 57 条 `smission` 控制。
- `reference/battle/raw-101.png` 至 `raw-111.png` 是已渲染的 960×1088 战斗地图，供后续制作横屏背景。运行时仍使用原有背景。
- `reference/scene-events.json` 是本轮与本机分析文件逐字节核对的场景快照。当前 78 个房间仍包含 11 张战斗地图。合并同图场景并排除同图跳转后，26 个房间的出口目标与场景跳转集合有差异，须区分剧情、传送与普通门。

### 用户试玩反馈的修复

1. **明雷触发格**（`roam_controller.gd`）
   原来按半径判定，走到相邻格就触发。现改为玩家必须踏进怪物所在的那一格才开战，周围 8 格和更远都不触发，四个方向一致；`roam_contact_smoke` 覆盖同格必触发与整圈相邻格不触发。

2. **熄灭的炉座与焚钟楼门**（`rooms_walk.json`、`exploration.gd`）
   炉座上拱门原本指向墙体上方的孤岛格 `[7,2]`，玩家走不上去；现改为拱门内沿 `[7,5]`（落脚 `[7,6]`），通往忆之中央圆厅，圆厅侧门为 `[14,19]`。炉座下行改回焚钟楼：门格 `[12,16]`、落脚 `[12,15]`，不会再把玩家带去熔铁祷台；原作没有的「炉座 ↔ 熔铁祷台」门已删除。焚钟楼左上拱门门格 `[4,4]`、落脚 `[4,5]`，进门后落在 `[12,15]`。

3. **忆之小屋传送**（新增 `fairy_service_overlay.gd`）
   原作付费小精灵可以恢复、存档、传送回小屋，此前没接。现有 4 个小精灵接上，目标是 `orig-50`。

4. **商店货品**（`data_db.gd`）
   原来只映射 4 个原作商品，装备店全卖同一套。改为从 `equipment.originalItemId` 和 `orig-item-*` 派生，50 种原作商品可解析 46 种，各店卖各自的原作货品和原价。

5. **退出游戏按钮**（`main.gd`、`party_menu_views.gd`）
   标题界面和系统页各加一个「退出游戏」；系统页需两步确认，先存档再退出。

6. **房间连接契约（全量扫描）**（`normalize_room_portals.py`、`exploration.gd`）
   - 新增 `scripts/normalize_room_portals.py`：门格、门内侧格、方向、到达格全部由几何推导。缺失的回程门按原作 transition 补回（齿轮室→门厅、私葬墓室→orig-18、沉没蓄水室→orig-42）；原作单向或几扇门共用一个热点、引擎无法按场景态区分时显式标 `one_way`。
   - 宽门触发格由原作热点宽度派生（`reference/scene-events.json` 中同一 transition 的 `coords` 垂直跨度），不写任何逐房清单：外庭北拱门四格 `(9..12,9)`、南门四格、钟楼齿轮室门等 48 扇门都按实际开口登记 `tiles`。展开后若会封死同房其他出口（如王座厅宽门后叠着的旧出口、前厅东侧壁龛），该门自动退回单格门格，保证每扇门都还能走到。
   - 运行时不再信任手写到达格：到达点固定取目标房回程门的内侧格，方向由门格与内侧格推导。今后即使手改数据，也不会再出现「从别处冒出来」的落点。
   - `validate_game_content.py` 把门契约违规升级为错误：门格不可走或不在主连通区、内侧格不相邻、方向与几何不符、缺回程且未标 `one_way`、到达格不是回程落脚、`tiles` 不在主连通区/不含门格/含落脚格/与门格不共线/与其他门重叠，都会失败。
   - 门契约的唯一全量回归点是 `validate_game_content.py` 的 `validate_specific_regression_sites`（钟楼/门厅/齿轮室/私葬墓室/蓄水室/外庭拱门的门格、落脚格、`tiles` 断言；到达格落在门格上已升级为错误）。运行时走门由 `portal_traverse_smoke` 覆盖；原先重复整套契约的 `portal_smoke` 已删除。

7. **恢复原作宝箱，初始关闭且可开启**（`build_original_chests.py`、`original_chests.json`、`data_db.gd`、`room_renderer.gd`、`interaction_resolver.gd`、`rooms_walk.json`、`game_data.json`）
   - 根因：fullroom 背景把原作「打开的宝箱」地图 tile 烘焙进去，但从未叠加原作关闭宝箱 sprite，也没有交互，导致宝箱一进房就是开的。
   - 新增 `scripts/build_original_chests.py`：从 `reference/scene-events.json` 的 `sprite 30` 对象提取全部 60 个原作宝箱（31 个房间），按原作坐标、loot、`binary_fields[3]`（frame 1 红金 / frame 3 暗紫）生成 `godot/data/original_chests.json`；过滤祈祷/赌博精灵，封印宝箱去掉付费门槛但保留 loot；每个宝箱用独立 id 作开启 flag（`trigger` 在多个宝箱间复用，不能直接当 flag）。`--check` 可校验生成文件是否最新。
   - 新增三张原作素材：`assets/props/chest_closed_1.png`（红金关闭）、`chest_closed_3.png`（暗紫关闭）、`chest_open.png`（地图 tile 18 的打开态）；均为从 `original/sprite/30.png` 与 `original/mappic/3.png` 提取并放大到 64×64 的 1 tile。
   - `data_db.gd` 运行时把宝箱作为 `chest` interactable 注入房间，跳过已有交互物的 tile；`room_renderer.gd` 用原作 sprite 渲染，按 flag 在关闭/打开间切换，其它 `search` 点不再画通用宝箱（只留微光）。
   - `interaction_resolver.gd` 新增 `chest` 交互：开启时发放 loot、写 flag、存档、刷新 marker，支持 `requiresFlag` 门槛；已开启的宝箱不再响应。
   - `orig-74` 两个终极宝箱（scene 113 的 `event[98]` 门槛）由 `search` 升级为 `chest`，保留丰富 loot 与 `finalWeaponSynth` 门槛，flag 沿用旧值兼容存档。
   - `game_data.json` 补 10 个原作道具（6 种果实 + 4 本魔法书），使全部宝箱 loot 可解析；校验确认 60 个宝箱 tile 合法可达、loot 引用 0 缺失。

8. **遭遇战怪物大小统一**（`battle_ui.gd`）
   - 问题：敌人视图尺寸按数量分档（1 只 270×300、2 只 215×275、3 只 178×242），单只特别大、三只最小。
   - `layout_fighters`（桌面）与 `layout_compact_fighters`（紧凑）改为固定尺寸（184×248 / 98×125，再乘 UI 缩放），`enemy_size` 不再随 `enemies.size()` 变化；数量只影响站位错落，不影响每只怪物的绘制大小。

9. **修复冰牢封印错误触发王座前庭过场**（`rooms_walk.json`）
   - 问题：从熄灭的炉座上行进冰牢封印时，先播放威廉「德古拉就在前面」的 `throne-seal` 过场（舞台画面是王座前庭），对话完才落回冰牢封印，看起来像房间乱跳。
   - 原作真源：`reference/scene-events.json` 的 scene 31（地下室水牢＝冰牢封印）入场只有 `info 地下室水牢`，没有任何过场；scene 60（最终迷宫＝王座前庭）入场也没有过场。「德古拉就在前面」是二创过场，不该绑在冰牢封印入场。
   - 修复：删除 `library-seal` 的 `onEnter: throne-seal` / `onEnterFlag: throneSealSeen` 绑定，进入冰牢封印恢复为干净的房间切换。过场数据保留在 `game_data.json`（未被引用，不触发）。另两处 `onEnter`（序章 `gate-approach`、最终迷宫 `orig-63`）舞台与触发房间一致或有意为之，未改动。

### 剧情

1. 删除 11 条原作没有的旁白；4 条带演出/特效的改为无文本节拍。
2. 舞台走位不再依赖 `walk` 标记：同房间自动补间，新演员从台下走入，离场淡出，换房间也走入。开场威廉等人的瞬移由此解决。

### 工程清理（删除无用代码与重复回归）

1. **音频 API**（`audio_manager.gd`）：删除无人监听的 `theme_changed`、从未使用的 `battle_alt`/`prologue` 曲目、5 个从未播放的音效键、`SFX_ALIASES` 别名表，以及暂停/停止/开关等死方法。保留数据里真实引用的 `dracula`、`sanctuary`。`AUDIO.md` 同步改正（此前误称 AudioManager 不是 autoload）。
2. **UIStyle / HUD / 战斗**：删除 `ui_style.gd` 中无人引用的常量与 15 个死辅助函数（各使用方都自带局部颜色别名）；删除 HUD 的 `interact_pressed` 信号与互动按钮残留、`battle.gd` 的死回调与未用字体缓存。
3. **暗雷计量彻底移除**：删除 `encounter_meter`（状态、存档字段、迁移、重置点）、`_try_random_encounter` 与测试脚手架；遇敌只剩明雷踏格。`rooms_walk.json` 删除 78 个无人读取的 `danger` 字段。`CONTRACT.md` 明确「不存在隐藏随机计量」。
4. **测试收敛**：删除与校验器重复实现门契约的 `portal_smoke`（独有断言移入 `validate_specific_regression_sites`，并实测篡改数据能报 6 条具名错误）；`skill_fx_integration` 重写为真实断言（技能经战斗管线确实扣敌血/回我血，用 999999 HP 保证确定性）；冒烟测试去掉危险度/计量残留。
5. **原作真源统一**：`scripts/extract_scene_events.py` 输出改为 `reference/scene-events.json`（入库、可由脚本一键再生），不再指向不入库的 `analysis/`；`SERVICES.md`、`CONTENT_AUDIT.md`、`original_services.json`、校验器报错文案中的旧路径全部改正。
6. **导出**：移除旧图集后，三个平台的导出预设均显式保留空的 `exclude_filter`，避免 Godot 读取缺失的配置键。
7. **一次性美术流水线**：`scripts/art-godot/generate-fullroom-maps.py` 动态导入已删除的 `build_godot_maps.py`，在当前树中无法启动；78 张 fullroom 背景均已入库，且无任何文档/CI 引用该脚本，故一并删除（可从 git 历史恢复）。

## 验证

- `python3 scripts/normalize_room_portals.py --check`：`PORTAL CHECK OK (0 problems)`。
- `python3 scripts/validate_game_content.py --strict`：`errors=0 warnings=0`，78 房、66 房可达。
- 9 个 headless 场景全部通过：`integration`、`battle_feedback`、`skill_fx`、`skill_fx_integration`、`save_robustness`、`roam_contact`、`stage_walk`、`portal_traverse`、`exploration/smoke_test`。
  `integration` 同时断言标题界面与系统页的「退出游戏」按钮存在。
- 以上为本地 Godot 4.7.2 在隔离工程、独立存档目录下的结果。首次导入时自定义主题先于字体缓存加载并报错，复导入正常。部分测试退出时仍报 ObjectDB 或 RID 残留。此次提交不含工作流改动。
- `python3 scripts/build_original_chests.py --check`：`CHEST CHECK OK`，60 个宝箱覆盖 31 房；脚本复核 60 个宝箱 tile 全部合法可达、loot 引用 0 缺失。
- 房间/过场改动后 `validate_game_content.py --strict`、`normalize_room_portals.py --check` 仍全部 OK；过场绑定审计确认仅剩序章与最终迷宫两处合理的 `onEnter`。
- `python3 scripts/build_missions.py --check` 通过。已补齐脚本 UID 与宝箱纹理导入设置。
- `reference/scene-events.json` 已用 `python3 scripts/extract_scene_events.py` 重新生成（111 场景），生成后校验器仍为 0 错误。
- 早前记录（本轮未重跑）：`SIM_ASSIST=1` 全流程通关第 9 章，17 段剧情完成，路线实际经过「焚钟楼 → 熄灭的炉座 → 忆之中央圆厅」；自然模式仍在冰使徒阶段刷级偏慢。

## 待办

- 焚钟楼右侧原作东门需要补美术落脚格。
- 自然模式刷级偏慢。
- i18n、包体压缩、Variant 类型化未做。
- 复查首次导入的字体加载顺序及 headless 退出时的资源释放。
- `swordcraft-2-plus`、`godot-pure`、`skills/`、`.security/` 不纳入恶魔城提交。

## 2026-12-14 Issue #2 下一轮整改

### 修复

- 原作互动点与战斗按 `originalSourceScene` 过滤，避免同一张背景图映射多个原作场景时跨场景重复注入；宝箱生成器以「场景 + 坐标」去重，保留时空门场景变体的独立宝箱。
- 原作服务数据补齐场景 40 的冰魔法书来源；`orig-74` 的五个恐惧领主、龙骑士和公爵战斗绑定具体原作场景及触发点。图书馆长桌房门需先将炼金书放回书架事件（`original-event-80`）才能开启。
- 精灵存档服务写入当前存档槽；入场任务提示通过 HUD 显示；HUD 提示排队，避免同时触发时互相覆盖。
- NPC 条件对白遵循原作事件条件和 `halt` 控制，避免获救提示与后续兜底对白重复显示。战斗触发记录来源场景与触发点。
- 扩展 Issue #2 回归，覆盖场景特定宝箱/互动点、精灵存档、冰书服务、条件对白、入场提示、HUD 队列和炼金书密室门。测试副本使用唯一项目名与临时目录，不接触玩家存档。
- 新增无辅助视频流程模拟，覆盖序章、入口补给、存档精灵、护送任务、密室门、图书馆提示和火焰书任务。

### 验证

- `python3 scripts/build_original_services.py --check --place`：107 条原作 NPC 记录、12 组商店。
- `python3 scripts/build_original_chests.py --check`：`CHEST CHECK OK`。
- `python3 scripts/validate_game_content.py --strict`：`VALIDATION OK errors=0 warnings=0`；67 房可达 66 房。
- `python3 scripts/normalize_room_portals.py --check`：`PORTAL CHECK OK (0 problems)`。
- Godot 4.7.2 隔离回归 `issue_2_regression.tscn`、`integration_smoke.tscn` 均通过（`ISSUE_2_REGRESSION_OK`、`INTEGRATION_OK`）。
- 无辅助视频流程模拟运行至 15:23 检查点：`VIDEO_FLOW_CHECKPOINT_OK`，`SIM_RESULT` 为 `completed`、`issues=[]`、`assumptions=[]`。此检查点到达后停止，未覆盖后续完整通关路线。
- Godot 首次导入会先输出字体缓存缺失提示，随后资产导入正常完成；headless 退出仍有 RID/ObjectDB 清理告警。
