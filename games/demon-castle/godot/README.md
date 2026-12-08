# 恶魔城：血之召唤 HD

以 2006 年 Java ME 游戏《恶魔城：血之召唤》为原型的非商业同人重制。
当前唯一主线实现为 **Godot 4.7.2**（完整 78 房原版复刻）；上级目录的 Vue 3 / TypeScript / Vite 版本冻结为 26 房精选浏览器预览 Demo。

本项目与原始权利方无关。原版设定、音乐、地图和角色版权归原权利方所有。

## 当前状态

- 78 个原版地图房间已接入：66 个主流程可达，12 个原版不可达/变体房间保留为设计存档。
- 主线覆盖 78 个房间、原版商店、祈祷点、付费治疗 NPC（场景 31/32/53）、最终迷宫机关捷径（`orig-61` → `orig-65`）、通关后时间之门试炼遭遇、宝箱、区域遇敌与 Boss 剧情。
- 6 名可操作角色、19 种敌人、36 组遭遇；11 套基础敌人 4 帧战斗表由原版精灵双姿态重绘生成，8 种新增中后期原版敌人通过 `sprite_id` 显式复用对应动画表。
- 暗雷式地图探索、回合制战斗、自动普通攻击、技能、道具、装备、商店、祈祷、存读档。
- 78/78 房间均使用全房间高清重绘背景（`atlas=0`），不再依赖低清 tile atlas 兜底。
- 17 首原版 MIDI 转制 OGG 音乐、13 个音效，已接入 `AudioManager`。
- 1280x720 设计分辨率，手机横屏 844x390 已做 compact 布局与 20/22px 最小字号检查。
- Android 导出预设已写好，目标 arm64 APK、GL Compatibility；本机仍缺 Godot
  Android export templates、JDK 17 与 Android SDK，尚不能实际产出 APK。

更细的说明：

- `docs/AUDIO.md`
- `docs/ANDROID.md`
- `docs/CONTENT_AUDIT.md`
- `docs/CONTRACT.md`
- `docs/SERVICES.md`

## 运行

在 Godot 4.7.2 中打开 `godot/`，或使用仓库内自带控制台版：

```powershell
godot --path godot
```

首次打开需要让编辑器导入资源。主场景为 `res://scenes/main.tscn`。

键盘操作：

- `WASD` / 方向键：移动
- `E` / `Space` / `Enter`：互动
- `M` / `Esc`：菜单
- 战斗中的 `A`：自动普通攻击

触屏操作由探索 HUD、战斗按钮和菜单提供。

## 音频

音乐与音效位于 `godot/assets/audio/`。重建全部音频：

```powershell
python scripts/audio/build_music.py --force
```

只校验现有文件：

```powershell
python scripts/audio/build_music.py --verify-only
```

构建器使用/下载 FluidSynth 2.6.3 与 GeneralUser GS 2.0.3 到临时目录，不会把
32 MB SoundFont 提交进仓库。音轨映射、构建与验证 API 见 `docs/AUDIO.md`。

运行时音频管理器：

```text
res://scripts/core/audio_manager.gd
```

已注册为 autoload；标题、序章、探索、战斗、Boss、结局和音量设置均已接线。

## 验证

导入并编译：

```powershell
godot --headless --path godot --editor --quit
```

集成冒烟：

```powershell
godot --headless --path godot res://tests/integration_smoke.tscn
```

UI 截图与字号审计（手机横屏）：

```powershell
$env:CAPTURE_WIDTH='844'
$env:CAPTURE_HEIGHT='390'
$env:CAPTURE_UI_EXTRAS='1'
godot --path godot res://tests/capture_flow.tscn
```

探索冒烟：

```powershell
godot --headless --path godot res://scenes/exploration/smoke_test.tscn
```

内容一致性校验：

```powershell
python scripts\validate_game_content.py --strict
```

## 地图与内容构建

合并原版 78 房路线：

```powershell
python scripts\merge_original_route.py
python scripts\migrate_boss_rooms.py
python scripts\build_godot_maps.py
```

从原版 `.map`/`mappic` 生成 78 房碰撞与可走数据；已存在的
`assets/maps/fullroom/<room>.webp` 作为唯一运行时背景来源，78/78 房间均已生成：

```powershell
python scripts\build_godot_maps.py
```

只重建指定房间的图片资产：

```powershell
python scripts\build_godot_maps.py --rooms gate-approach,orig-5
```

敌人动画以原版 `fighters` 表中的 `sprite` 编号为唯一映射来源，不以战斗角色编号代替。
参考图只使用原版双姿态精灵，生成后统一抠底并写入 4 帧战斗表：

```powershell
python scripts\art-godot\build-reference-art.py
python scripts\art-godot\process-enemy-animations.py --prepare-references
node scripts\art-godot\generate-enemy-animations.mjs --only=boss-william --force=true --concurrency=1
python scripts\art-godot\process-enemy-animations.py
```

## 字体与战斗背景资产

区域战斗背景由 `scripts/art-godot/process-area-backgrounds.py` 生成，输出为
`assets/backgrounds/<area>.webp`（1920×1080 RGB，WebP quality 90）。脚本会清理同名旧
`.png` 与 `.png.import`；运行时仍支持 `.png` fallback。重跑后若新增了区域，记得在
Godot 中导入一次再导出。

中文字体使用 `assets/ui/fonts/NotoSansSC-Regular.otf`（正文）、
`NotoSansSC-Medium.otf`（中强调）与 `NotoSansSC-Bold.otf`（标题/按钮）。当前字体已按
项目文本子集化；新增中文对白、房间描述、UI 文案或 `.tscn` 文本后必须重新子集化，
否则新字符可能显示为方框：

```powershell
pip install fonttools
python scripts\subset_font.py --dry-run
python scripts\subset_font.py --apply
```

脚本会扫描 `data/`、`scripts/`、`scenes/`、`themes/` 与 `project.godot`；
`--apply` 默认会写字体备份，备份文件已被 `godot/.gitignore` 忽略。

## Android

导出预设：

```text
res://export_presets.cfg
```

包名为 `com.demoncastle.bloodsummon`，默认 arm64 APK，使用 GL Compatibility，
固定横屏（`display/window/handheld/orientation=0`）。仓库 CI 在安装
Godot 4.7.2 导出模板、JDK 17 和 Android SDK 后构建 debug APK；本机导出同样
需要这套工具链。

工具链安装、签名、导出命令和设备检查见 `docs/ANDROID.md`。

## 目录

```text
godot/
  assets/       生成的音乐、音效、角色、敌人、动画、地图、战斗背景、UI
  data/         游戏内容数据、可走地图数据、房间地图清单
  docs/         音频、Android、内容审计与契约文档
  scenes/       主界面、战斗、探索、冒险布局
  scripts/      游戏逻辑
  tests/        集成测试与截图流程
scripts/
  audio/        MIDI 清单与音频构建器
  merge_original_route.py
  build_godot_maps.py
  validate_game_content.py
original/       原版只读素材
analysis/       路线计划、场景解析、美术生成报告与验证快照
```

## 版权

本仓库是非商业同人作品。原版 MIDI、地图、角色与设定版权归原权利方所有；
生成的 OGG 仅是对原 MIDI 的重新配器，不构成原创授权。GeneralUser GS 按其
许可用于本项目；无法 100% 追溯来源的第三方素材不应作为商业发行依据。
