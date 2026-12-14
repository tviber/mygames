# 恶魔城 0.1.4 · Issue #2 交付说明

基线 `a0a5355`。本次仅修改 `games/demon-castle`，未升版本、恢复旧图集或修改其他游戏。以下区分已实现行为、测试覆盖和原作一致性仍未证实的部分。

## 实现

| 模块 | 主要入口 |
| --- | --- |
| 房间、场景与门 | `godot/data/rooms_walk.json`、`scripts/validate_original_portals.py`：67 房、分离地图号与场景号、旧伪房间读档归位、变体回程、宽门、三钥匙复用和十字架一次性扣除。进出门用百叶窗，跟随者沿队长走过的格子移动且不参与遇敌。 |
| 道具、成长、装备 | `scripts/build_original_equipment.py`、`build_original_chests.py`、`GameState`：装备三元组与职业校验，原始道具号和旧圣水别名，金瓶双回复，等级 1→2 为 55。保留 60 个宝箱。 |
| 任务、地图、服务 | `MissionDirector`、`map_panel.gd`、`build_original_services.py`：26 条任务、57 条状态指令，106 个带来源的 NPC 定义、12 组独立库存、7 项原版祈祷、魔法升阶与强化合成。任务 40/41 无可靠结束指令，不虚构条件。地图覆盖 67 房，沿用已有坐标并补足其余房间，支持分层和当前位置指示。 |
| 战斗 | `battle_backgrounds.json`、`battle.gd`、`battle_ui.gd`：导入 11 张 16:9 原版战斗背景、索引 164 组遭遇；入场逐敌显示并可跳过，移除防御指令，目标名和 HP 实时更新。仍然同格接触才开战。 |
| 存档 | `GameState`、`save_slots_overlay.gd`：标题和菜单「换档」、三槽互不覆盖、覆盖与删除确认、载入后重建世界。槽 0 保留旧路径，支持旧档迁移及损坏主档回退本槽备份。 |

## 自动化和画面

- Godot 4.7.2，先导入工程，随后使用隔离 XDG 存档目录。Issue 要求的 4 项检查、原始装备/NPC/战斗背景生成器检查和直接场景快照对照均通过。严格校验为 **0 错误、0 警告**；66/67 是静态可达性，不是完整游玩覆盖。
- Issue 指定的 9 个 headless 场景、`original_items_smoke` 和 `issue_2_regression`。新增覆盖钥匙永久开锁、变体读档、任务取消/成功、原价与限购、失败不扣款、三槽独立、损坏 JSON 和结构截断、目标切换及地图输入释放。
- 在 X11 软件渲染窗口查看了 1280×720 的标题、房间、任务、地图、三槽、战斗入场和 820×460 的地图/存档。小屏通过滚动看余下存档槽；键盘实测 1、小键盘 1、Tab、Enter 与 Esc。未进行 Android 真机触摸验收。
- 退出时部分 Godot 测试仍输出 ObjectDB/RID 残留；该现象在基线已存在，未作为测试通过标记。可用 `godot --headless --verbose --path godot res://tests/skill_fx_integration.tscn` 或完整模拟对比。首次冷导入可能先报字体缓存不存在；二次导入后再判断实际加载错误。

### 复现

在 `games/demon-castle` 中执行：

```sh
python3 scripts/validate_game_content.py --strict
python3 scripts/normalize_room_portals.py --check
python3 scripts/build_missions.py --check
python3 scripts/build_original_chests.py --check
python3 scripts/build_original_equipment.py --check
python3 scripts/build_original_services.py --check --place
python3 scripts/build_battle_backgrounds.py --check
python3 scripts/validate_original_portals.py
godot/tests/run_issue_2_regression.sh
```

## 原作核对边界

- [房门核对](PORTAL_FIDELITY.md) 记录了 71 条直接绑定命令（包含 28 条重点差异）、4 条脚本或传送排除和 2 处画面投影门格。源文件共有 244 个切场景指令，还包含同房间变体、战斗和传送，不能把分母当成 244 扇物理门。
- 战斗背景索引为 164/164 组保留来源或回退路径；其中 57 组至少有一个上下文不能可靠匹配原作背景。可在 `godot/data/battle_backgrounds.json` 的 `unmapped` 对照，尤其 `event-maid-alice`、`library-void` 的原始敌人组合与运行时不一致。
- 尚待精修的房间、字段、复现见 [房门核对](PORTAL_FIDELITY.md) 中 `clock-bell`、`gallery-portrait-hall` 和最终迷宫条目。未完成按全游戏样本计算的「偏差 ≤5%」验收。

## 主线模拟

两种模式使用独立存档目录、种子 `20261214`。自然模式无任何人工补给、等级或传送绕过；脚本从游戏实际入口走格，按 UI 路线与 NPC 交谈。续跑使用自然产生的原始自动存档，不用辅助档替代。

| 模式 | 结果与边界 |
| --- | --- |
| `SIM_ASSIST=0`，首次 90 秒、时间倍率 60 | 取得原版木钥匙；11/67 房、117 场战斗、队伍 Lv.7，耗尽本次时间预算。 |
| `SIM_ASSIST=0`，从上述原始存档续跑 | 120 秒内实战击败冰魔使徒，完成水牢救援，止于第 3 章炎魔使徒前。累计走过 17/67 房；续跑开启 169 场，166 胜、2 败、1 场超时截断时尚未结束。箜/海伦 Lv.11，芭芭拉 Lv.20，无辅助。另以原始自动存档短测实际祭坛休息 8 次、38 胜 0 败，未直接设置 HP/MP。 |
| `SIM_ASSIST=1` | **完成第 9 章并击败时空之门守卫**。42/67 房、27 场（21 胜、6 败、其中 1 场剧情败），65.316 秒，0 步进超时、0 跳门、0 代启动首领。共记录 28 次辅助：17 次补给采购、9 次等级补齐、2 次装备升级。 |

辅助模式修复并复测了结局后 `orig-70` 的魔法门：源场景 108 的 [7,5] 是门，不是回复 NPC。移除叠在门上的旧回复对象后，模拟实际走过 `orig-42 → orig-70 → orig-71 → orig-72 → orig-74`。严格检查新增实体挡门断言，回归场景实际迈入门格并验证钥匙未消耗。

例如，在新建隔离目录后运行（不要指向自己的日常存档）：

```sh
profile="$(mktemp -d)"
mkdir -p "$profile"/data "$profile"/cache "$profile"/config
XDG_DATA_HOME="$profile/data" XDG_CACHE_HOME="$profile/cache" \
XDG_CONFIG_HOME="$profile/config" SIM_SEED=20261214 SIM_ASSIST=0 \
SIM_TIME_SCALE=60 SIM_MAX_SECONDS=90 SIM_REPORT_PATH="$profile/report.json" \
SIM_STATE_OUT="$profile/end.json" \
godot --headless --path godot res://tests/manual/full_flow_sim.tscn
```

辅助模式重新创建隔离目录，再把 `SIM_ASSIST` 改为 `1`。自然模式完整通关与全局偏差验收仍是待办；不以辅助结果关闭 Issue #2。
