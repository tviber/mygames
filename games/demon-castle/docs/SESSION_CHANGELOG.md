# 恶魔城（Demon Castle）本轮改动记录

> 项目：`games/demon-castle`（Godot 4.7.2 / GDScript）
> 版本：**0.1.4**（本记录中的后续补丁仍保持 0.1.4，不升版本号）
> 提交策略：仅提交 `games/demon-castle/**`（及根 README），不混入 swordcraft 等其它项目
> 记录日期：2026-12-12

本文件汇总本轮会话中用户要求的全部改动，分为「已提交」与「未提交（工作区）」两部分，并附验证结果、已知待办与架构改进方向。

---

## 一、已提交（git）

### 1. `e0fd9e3` Release Demon Castle v0.1.4

主题：工程化整改（P1 正确性 / P2 性能与包体 / P3 架构）+ 文档同步 + 测试清理，使用多个 subagent 并行完成，并经「模拟验收 → 修复 → 复审」循环。

- **P1 存档健壮性**（`scripts/core/game_state.gd`）
  - `save_game()` 改为原子写：先写 `.tmp` → JSON 校验 → rename 覆盖，并保留 `.bak` 备份；
  - `load_game()` 主档损坏时回退 `.bak`；`clear_save()` 清理 `.bak/.tmp`；
  - 新增 `_migrate_payload()`，支持 v1/缺失版本旧档迁移到 v2；`import_save_json()` 同样走迁移；
  - 新增回归测试 `tests/save_robustness_probe.*`（覆盖保存/损坏恢复/迁移/导入导出往返）。
- **战斗模块重构与性能**（`scripts/battle/*`）
  - `battle.gd` 3040 → 约 2049 行，UI 构建迁出到新文件 `battle_ui.gd`；
  - 修复 `_pick_enemy_move` 中「AI sequence 项为 Dictionary 时用 `str(entry)` 匹配招式名失败、静默回退随机」的 bug；
  - 战斗 UI 增量刷新：回合 chip 对象池化、StyleBox/卡片样式缓存复用，消除高频重建与 GC 抖动。
- **探索/主流程拆分与复用**（`scripts/exploration/*`、`scripts/core/main.gd`）
  - `exploration.gd` 2220 → 约 1272 行，拆出 `room_renderer.gd`、`roam_controller.gd`、`interaction_resolver.gd`、`encounter_director.gd`；
  - `party_menu.gd` 1064 → 约 618 行，视图拆到 `party_menu_views.gd`；
  - `main.gd` 复用 `UIStyle` 工厂、合并重复的控件样式代码；
  - 合并「换房间时探索层与 main 各保存一次」的重复写盘。
- **包体与导出**（`export_presets.cfg`、`project.godot`）
  - 各导出预设加 `exclude_filter="assets/maps/tilesets/*"`（排除运行时已不用的低清图集）；
  - 保持 `textures/vram_compression/import_etc2_astc=true`。
- **文档同步**
  - README / `docs/CONTENT_AUDIT.md` 数据同步为真实值（如 67 个敌人定义、164 组遭遇、57 装备、22 道具、15 技能、28 段剧情、41 套敌人动画表）；
  - 「暗雷式」→「明雷（可见巡游怪）+ 兼容暗雷」；澄清等级上限 25 与经验曲线描述；
  - 版本号统一升到 `0.1.4`（project / export_presets / README / ANDROID.md）。
- **测试清理**
  - 删除过时截图工具测试 `capture_flow.*`、`skill_fx_battle_capture.*`；
  - 手动 E2E 工具 `full_flow_sim` 归档到 `tests/manual/`（不纳入 CI）；
  - 冒烟测试 `smoke_test.gd` 针对新明雷数据做了最小适配。

### 2. `d801049` Fix Demon Castle exit wiring and original encounter fidelity

主题：以原作场景数据 `analysis/scene-events.json` 中每房间 `transitions`（原作门连接）为准，修复出口连错与遇敌不一致。

- **出口连错（用户报告：失落前厅向下走到了沉水石阶）**
  - `gate-hall` 删除非原作的 `down → catacomb-stairs`（它与「回外庭 gate-bailey」挤在同一底部开口）；
  - 移除 `catacomb-stairs → gate-hall` 反向门；沉水石阶改为经 `orig-42 → catacomb-cistern → catacomb-stairs` 可达（连通性仍为 66 房）；
  - 采用精准修复而非「全量按 transitions 重排」：实测全量重排会把原作门格嫁接到现有美术/碰撞上，导致 `library-seal` 等房间内寻路打转，故回退为外科式修复。
- **遇敌与原作一致（7 个房间补回明雷）**
  - `gate-hall`、`clock-bridge`、`gallery-rest`、`library-atrium`、`orig-40`、`orig-41`、`throne-antechamber`；
  - 设置 `safe=false`，挂回既有 `orig-map-N-a/b` 遭遇定义，并生成 `randomEncounter.records`（按原作 `weights_for_enemy_counts` 映射，剔除事件女仆 fighter 67 的单权重记录）；原有祈祷/商店/搜索/治疗 NPC 保留。
- **校验器增强**（`scripts/validate_game_content.py`）
  - 出口目标存在性 + 落脚点可走（error）；
  - 出口-原作 transitions 差异、方向互反（信息级 note，避免误伤手绘路线）；
  - 遇敌-原作 `random_encounter` 一致性（error）；
  - `gate-hall` 不得连 `catacomb-stairs`、`down/south → gate-bailey`、`catacomb-stairs` 不得连 `gate-hall` 等专项回归（error）。

---

## 二、未提交（当前工作区）

以下改动尚未 commit（共 7 个文件）：
`data/game_data.json`、`scripts/core/main.gd`、`scripts/exploration/exploration.gd`、`scripts/exploration/encounter_director.gd`、`scripts/exploration/roam_controller.gd`、`scripts/exploration/party_menu.gd`、`scripts/exploration/party_menu_views.gd`。

### A. 菜单增加「返回标题」
- 菜单 → 系统（存档与音频设置）页新增 **「返回标题画面」** 按钮，两步确认（首次点击变「确认返回标题？（会先保存进度）」）；
- 信号链：`party_menu.title_requested` → `exploration.title_requested` → `main._on_title_requested()`：先 `GameState.save_game()` 再 `_show_title()`，标题页「继续游戏」可回到当前房间。

### B. 序章剧情忠实原作 + 删除 AI slop 旁白
- 忠实原作演出：**威廉先独自走到城堡前，辛普/芭芭拉随后到达**；**第一场战斗打完后阿修罗才走来**（移除了战前舞台里提前出现的 asura）。
- 删除全部这类「AI 旁白」文本（原作没有、且文案必须自明），例如「他停在紧闭着的城门前，静静等待同伴」「威廉独自一人，沿着通往恶魔城的道路走来」「不多时……」「魔物被击退后……」。
- **新增可复用演出原语（框架/抽象/复用）**（`main.gd`）：
  - `beat` 行：无文本的舞台节拍，不显示对话框，自动计时推进；
  - `walk: true`：同一房间、同一组演员时，用补间把角色平滑移动到新格（真正的「走位」），而非瞬移；
  - 序章改用「4 个开场走位节拍 + 2 个阿修罗走来节拍」，无需任何旁白。

### C. 明雷触发的「惯性」修复
- 根因：明雷接触检测只在 `_process` 末尾的 `_update_roam_monsters` 执行，而 `_finish_step`（一步落地回调）会先判断「仍按住方向就继续下一步」，导致触发到锁定之间有 1–2 步惯性。
- 修复：
  - `exploration._finish_step()` 落地时**同步**做一次 `_check_roam_contact()`，接触则锁停并 `return`，不再启动下一步；
  - `encounter_director._trigger_room_encounter()` 设置 `_encounter_locked` 后立即调用 `exp._halt_step_motion()`（`kill` 在途 tween、`_moving=false`、吸附回当前格中心）；
  - `roam_controller` 新增同步 `_check_player_contact()`。

---

## 三、验证结果

- `python3 scripts/validate_game_content.py --strict`：`VALIDATION OK errors=0 warnings=0`（reachable=66）。
- 6 个 headless 测试全部通过：`SAVE_ROBUSTNESS_OK`、`INTEGRATION_OK`、`BATTLE_FEEDBACK_OK`、`SKILL_FX_OK`、`SKILL_FX_INTEGRATION_OK`、`SMOKE_OK`。
- 辅助模式通关模拟（`tests/manual/full_flow_sim`）：`status=completed`，第九章「时空之门」，0 脚本错误；序章事件顺序正确（`intro-gate → 战斗 hall-mobs → intro-asura-guide(阿修罗走来) → 德古拉单挑 → 分身 → 两天以后`）。
- 临时探针（验证后已删除）：
  - 菜单「返回标题」经真实路径触发 `title_requested`（`MENU_TITLE_OK`）；
  - 明雷触发后 `stopped=true / moving=false`，触发后不再前进（`ENC_PAUSE_OK`）。

---

## 四、已知待办 / 待确认

1. **「焚钟楼（clock-bell）无法往上走」尚未定案**：数据层已扫描全部房间「出口触发格可走/可达」「房间连通成分与入口/出口一致性」均为 0 异常；但发现 `clock-bell` 的出口与原作 `transitions` 不符（原作含 `north→gallery-mirror-hall`、`east→clock-bridge`、`west→clock-sanctum` 等，当前只有 `south/ north(错接到 clock-bridge)/ west(orig-49)`，且原作北门格 `[19,5]` 在当前碰撞图为墙）。因截图以内联方式提供、本机无法读取（`analyzeImage` 上传失败），需确认画面里「向上」的具体位置后，再按 `transitions` 重建该房间门并做「门格吸附到相邻可行走格」。
2. 包体进一步优化：`fullroom/backgrounds` 纹理 VRAM 压缩、844/1280 双分辨率重导出（需资源管线与重导入），尚未执行。
3. i18n（全中文硬编码）与大规模 Variant 类型化未做（收益/风险权衡，暂缓）。
4. 自然模式（非 assist）刷级偏慢，属数值/节奏议题。
5. 本轮新增脚本可能未生成 `.uid`（打开 Godot 编辑器会自动补齐）。
6. `games/swordcraft-2-plus/**`、`godot-pure`、`skills/`、`.security/` 按约定不纳入恶魔城提交。

---

## 五、架构改进方向（先搭框架、抽象、复用，避免重复踩坑）

1. **单一真源构建管线**：以 `analysis/scene-events.json` 的 `transitions`（门连接）、`random_encounter`（遇敌）、场景文本为唯一真源，自动生成 `rooms_walk.exits` 与 `cutscenes`；门格缺失时按「最近的可行走、同连通格」自动吸附，并产出「无法自动对齐」清单交人工确认。
2. **校验门槛（CI 阻断）**：出口集合=原作门集合、遇敌=原作、门格可走可达、剧情无空白台词、`beat` 行必须无 `text`、禁止解释性旁白。
3. **演出原语**：`beat/walk`（已落地）作为统一角色走位方式，杜绝再用旁白解释画面。
4. **UI 工厂**：把散落的 `_make_button/_make_label/_panel_style` 收敛到 `UIStyle`，统一视觉与减少重复。
