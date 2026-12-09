# 召唤之夜：铸剑物语2 · Godot 原作运行版

这个项目把 **Godot 当作 GBA 的宿主**，使用未经改写的 mGBA libretro 核心运行用户自行提供的《铸剑物语2》简中 ROM。原作脚本解释器继续驱动剧情、地图、角色、战斗和事件条件，因而不会再用手写假剧情替代 E00～E34 等事件流程。游戏画面从原版 GBA 的 240×160 帧最近邻放大，按整数比例显示，并保留 3:2 画幅。原版 ROM 画面、音频和操作都由核心还原；Godot 外层菜单用于版本选择和存档操作。

默认版本会在原作 ROM 的内存副本上应用经逐字节验证的《铸剑物语3》数据移植，并把强化、强化解除、强刃、解体、再锻造和技能写入接入二代原生武器库存。地图、事件、执行代码、道具 ID、角色和剧情触发仍由二代 ROM 执行。菜单可在「原版」与「强化版」之间切换；两个版本使用独立存档目录。

## 系统要求

- macOS Apple Silicon（ARM64）和 Godot 4.7 或更新版本。
- 用户已持有的二代简中 BSKJ ROM 与三代繁中 B3CJ ROM，分别放在 `original/` 的 zip 包中。项目不会下载或分发 ROM。
- 本地 Godot 执行文件，例如仓库的 `games/demon-castle/.tools/godot/godot`。
- 首次本机运行 `scripts/build_native_runtime.py` 需要网络访问，以取得校验哈希已固定的 mGBA 和 godot-cpp 开源依赖。检查许可证见 [native/THIRD_PARTY.md](godot/native/THIRD_PARTY.md)。

## 构建与运行

在仓库根目录执行：

```sh
python3 games/swordcraft-2-plus/scripts/build_native_runtime.py
games/demon-castle/.tools/godot/godot --path games/swordcraft-2-plus/godot
```

构建器先验证两个输入 ROM 的 SHA-256，生成 [sc3_patch.json](godot/data/sc3_patch.json)，编译并签署 Godot GDExtension。改动不会写入任何原 ROM 或 `.sav` 文件。若 ROM 版本不符，游戏将停止启动，而不会盲目移植。

默认启动的目标 ROM 指纹为 `eddcaaf0709ffe0228bbf9b74547fca83dac39bea8b68799ff3335912ca6746b`；数据来源 ROM 指纹为 `faacf52d72af812774b7db0ef21b108b1a57b4f09ae74a0d0c8c1000ceb614b0`。若你持有的是其他汉化或区域版本，当前偏移和补丁不适用。

## 输入与存档

| 输入 | 原作操作 |
|---|---|
| 方向键 / WASD | 移动 |
| J / Z / 空格 | A / 确定 |
| K / X | B / 返回 |
| Enter | Start |
| Shift | Select |
| Q / E | L / R |
| Tab | 临时 3 倍运行 |
| Esc | 打开或关闭宿主菜单 |
| F1 | 显示或隐藏控制提示 |
| F5 / F8 | 即时保存 / 读取即时存档 |
| F11 | 全屏切换 |

原作读取 EEPROM 并识别容量后，存档内容会自动写入 `user://faithful_sc2/<ROM指纹>/<版本>/game.sav`。原 GBA `.sav` 可以在菜单通过文件选择器导入；来源文件不会修改，导入前当前 8 KiB 存档会备份为 `before-import.sav`。F5/F8 即时档与原作游戏内存档分开存放，并按补丁 SHA 与核心版本隔离，避免旧快照恢复过期字体指针。

当前 `original/` 自带的 `.sav` 是全 `FF` 的空白 EEPROM，没有可继续的进度，导入器会提示并保留现有存档。存档字节测试使用它验证容量、读取、拒绝坏档与原文件保护，不能证明已有剧情进度可继续；有效游戏存档的继续流程仍需另行验收。

## 《铸剑物语3》移植范围

补丁移入 200 把同类武器、19 项有已验证对应记录的消耗品、45 件饰品的确定价格/攻击/防御/敏捷字段、40 种对应矿石的三代名称与售价，以及 8 项同义秘技的武器耐久消耗。正式补丁 SHA-256 为 `df256724506e29e71d74413f55376fde3f21b8e098dfe82bd5ae464e6a895274`。二代原有武器类别、ID、动作槽和剧情分支保持不变。

宿主侧锻冶工坊位于 `F2`，道具与饰品页位于 `F3`：

- 武器、强化素材、矿石、消耗品和饰品在列表中使用 32×32 像素图标；武器与道具详情使用整数 4 倍、128×128 的最近邻预览。
- 选择强化素材后，“当前”和“强化后”武器预览并排显示；强化后图标与预览边框会按素材属性着色，并列出实际数值变化。
- 物品页读取当前原作背包中的已移植消耗品和饰品，显示名称、持有数量、图标、恢复效果或攻击／防御／敏捷变化。
- 强化、强化解除、强刃、解体、再锻造和素材兑换先校验 detached companion 副本，再以二代库存 root + CRC 的单一事务提交；失败不会消费素材或留下半完成状态。
- 三个强化槽、锻造等级、XP、TEC255 强刃、解体继承、再生锻造和完整 28 字节武器实例均保存在伴随存档中。
- 只有已接入原生战斗分派的技能才出现在工坊技能选择中；当前确认可用的是 `防御强化`、`攻击强化`、`DUR分配` 与 `HP转换`（技术编号 37／38／42／43）。尚未映射的技能会明确拒绝，不再静默写成空技能。

锻造页和道具页使用项目完整的 32×32 RGBA 像素资产，数量和来源边界见 [godot/assets/sc3_icons/README.md](godot/assets/sc3_icons/README.md)。这些图标覆盖全部已移植条目，但当前没有证据把它们描述为直接从《铸剑物语3》菜单图集裁出。

## 已知限制

- 主线事件、地图和原作角色由原 ROM 引擎忠实运行；还没有另写跨平台剧情 VM 或独立地图重制器。
- 已移植记录使用三代真实名称，并通过字形逐位匹配与新增字库完成转码。
- SC3 技能 35、36、39、40、41 仍未完成活动玩家门控、状态生命周期与线上战斗回归，暂不开放。未接线的旧技能准备界面已移到 `archive/non-production/skill-queue/`，生产菜单只保留有原生动作映射的武器技能。
- 37／38／42／43 已在正常首战快照和隔离普通武器夹具中通过原生 R 选择、B 发动、扣费、动画与清理测试；它们在正常剧情流程中的自然取得路径尚未验证。
- 被动效果尚未接入二代战斗，工坊不会把它展示为可用能力；原生背包和商店中的同义道具仍可能使用二代图标。
- 三代 u16 耐久保存在 companion 中，写入二代原生武器时仍受 0～255 上限约束。
- 40 件三代弓记录、三代弓攻击动作、剩余三代独有消耗品，以及 37／38／42／43 的自然习得／完整装备路径仍需后续验收。
- 画面目前是二代原生 240×160 framebuffer 的整数倍最近邻放大，不是独立高清地图与角色渲染。
- 目前构建仅提供本仓库 mGBA 对应的 macOS ARM64 native 扩展。

## 原作证据与项目审计

- [ROM 事件与时间线审计](analysis/sc2_events/TIMELINE.md)：按玩家阶段记录第 0 话 15 步已知流程，并用机器台账保留 301 个入口、132 个场景脚本和 201 份地图资源的证据与未解析边界。
- [旧版本真实试玩报告](analysis/sc2_playtest_baseline.md)：含复测前改编版的实际问题；该版本现已封存。
- [新入口独立试玩复测](analysis/sc2_playtest_retest.md)：记录实际按键走过的标题、命名、木桥开场、菜单修复和模式隔离，未测范围单列。
- [事件脚本索引](analysis/sc2_events/scripts.json)：保留原始日文／汉化 PSI3 资源、ROM 偏移和脚本调用。
- [地图与角色资源审计](analysis/sc2_resource_audit/REVIEW.md)：逐项审查真实 ROM 地图、调色板、动画资源与旧角色映射。
- [无损资源清单](analysis/sc2_resource_audit/archive_inventory.json)：记录嵌套 archive 中的 MD/SC4/CG4/ANP/SCA 等资源。
- [二代数据表](analysis/sc2_database.json)、[三代技能兼容证据](analysis/sc3_arts_compatibility.json)、[三代消耗品兼容证据](analysis/sc3_consumables_compatibility.json)、[矿石与配方关联证据](analysis/sc3_ores_compatibility.json)。
- [独立运行审查](analysis/independent_runtime_review.json)：数值移植版的事件脚本、地图和角色资源逐字节保留审计。名称字体版另外单列获准变更的字体指针、名称字段与附加数据域。
- [最终补丁独立校验](analysis/faithful_patch_verification.json)：独立于生成器核对实际名称、字段、原作脚本与资源保护。
- [原作字形函数实测](analysis/sc2_font_runtime_verification.json)：在 mGBA 中调用二代原字形函数，488 个字码全部取回正确位图。
- [独立存档测试](analysis/independent_sram_runtime.json)：原版和融合版各运行 6,000 帧验证导入与确定性读档，并确认用户原 `.sav` 未变。
- [封存的旧 Godot 改编原型](archive/README.md)：保留本次修复前的素材、对白和测试以供对照，但已移出默认游戏入口。

## 可复现验证

```sh
python3 games/swordcraft-2-plus/scripts/build_sc3_patch.py
python3 games/swordcraft-2-plus/scripts/verify_faithful_patch.py
python3 games/swordcraft-2-plus/scripts/verify_sc2_font_runtime.py
python3 games/swordcraft-2-plus/scripts/extract_sc2_events.py
python3 games/swordcraft-2-plus/scripts/build_sc2_timeline_ledger.py
python3 games/swordcraft-2-plus/scripts/verify_sc2_timeline_ledger.py
python3 games/swordcraft-2-plus/scripts/extract_sc2_database.py
python3 games/swordcraft-2-plus/scripts/audit_sc2_rom_resources.py
games/demon-castle/.tools/godot/godot --headless --path games/swordcraft-2-plus/godot res://tests/faithful_runtime.tscn
games/demon-castle/.tools/godot/godot --headless --path games/swordcraft-2-plus/godot --script res://tests/independent_sram.gd
games/demon-castle/.tools/godot/godot --headless --path games/swordcraft-2-plus/godot --script res://tests/sc3_forge_runtime.gd
games/demon-castle/.tools/godot/godot --headless --path games/swordcraft-2-plus/godot --script res://tests/sc3_collection_panel.gd
games/demon-castle/.tools/godot/godot --headless --path games/swordcraft-2-plus/godot --script res://tests/sc3_skill_queue.gd
games/demon-castle/.tools/godot/godot --headless --path games/swordcraft-2-plus/godot --script res://tests/sc2_inventory_projection.gd
```

核心回归使用原版和融合版本运行相同按键，并逐帧对照 7,200 帧中的画面 SHA-256；另外验证 240×160 framebuffer、立体音频、8 KiB SRAM 导入／坏存档拒绝、即时存档序列化与确定性恢复。成功时输出 `FAITHFUL_RUNTIME_PASS`。
