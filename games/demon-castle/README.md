# 恶魔城·血之召唤 HD（Godot 重制）

基于 2006 年 Java ME 手机游戏《恶魔城RPG·血之召唤加强版》的非商业同人重制。
当前主实现使用 **Godot 4.7.2**，目标平台为 Windows、macOS 与 Android。

本项目与原始权利人无关。原作设定、音乐、地图与角色版权归原权利人所有；
重制代码、排版与新版美术仅用于学习与个人游玩。

## 当前状态

- 78 个原版地图房间已接入，66 个主流程可达，12 个原版不可达/变体房间保留为设计存档。
- 78/78 房间使用全房间高清重绘背景，运行时不再依赖低清 tile atlas。
- 6 名可操作角色、19 种敌人、36 组遭遇、5 名首领、付费治疗 NPC（场景 31/32/53）、最终迷宫捷径机关（`orig-61` → `orig-65`）、通关后时间之门试炼与完整结局。
- 支持触屏任意位置按住唤出的浮动圆形虚拟摇杆与连续平滑移动，左上角精简地名提示，区域与探索进度统一收纳进菜单。
- 暗雷式地图探索、回合制战斗、自动普通攻击、技能、道具、装备、商店、祈祷与存读档；升级经验采用适配 1–99 级的多项式曲线。
- 11 套基础敌人 4 帧战斗动画表由原版 `fighters -> sprite` 编号重绘生成，8 种新增中后期原版敌人通过 `sprite_id` 复用对应高清动画表。
- 6 名角色的战斗动画、剧情立绘与移动端界面均已接入。
- 桌面 1280×720 设计分辨率；手机 844×390 已完成 compact 布局与 20/22px 最小字号验证。

## 运行

使用仓库内自带 Godot：

```powershell
godot --path godot
```

首次打开需让编辑器导入资源。主场景为 `res://scenes/main.tscn`。

键盘操作：

- `WASD` / 方向键：移动
- `E` / `Space` / `Enter`：互动
- `M` / `Esc`：菜单
- 战斗中 `A`：开关自动普通攻击

详细构建、素材流水线、测试与 Android 说明见 `godot/README.md` 和 `godot/docs/`。

## 验证

```powershell
python -X utf8 scripts\validate_game_content.py --strict
godot --headless --path godot res://tests/integration_smoke.tscn
godot --headless --path godot res://scenes/exploration/smoke_test.tscn
```

## 桌面与 Android 构建

GitHub Actions（`.github/workflows/demon-castle.yml`）会构建并上传：

- `demon-castle-android-debug`：arm64 debug APK
- `demon-castle-windows-x86_64`：Windows x86_64 可执行目录
- `demon-castle-macos-universal`：macOS universal `.zip`
- `demon-castle-web`：Vite 静态站点

本机导出需要 Godot 4.7.2 export templates、JDK 17 与 Android
SDK/build-tools；Android 工具链与签名步骤见 `godot/docs/ANDROID.md`。

## 浏览器预览版（Vue 3，冻结为 26 房精选演示）

浏览器版定位为**冻结的 26 房精选主线 Web 预览 Demo**（完整 78 房原版复刻以 Godot 4.7.2 为唯一主线，Web 版仅同步关键数值与缺陷修复，不再扩建新房间）：

- 使用 **Vue 3 + Vite + Tailwind CSS 4 + Reka UI** 构建；
- `src/game/` 保留 26 房精选主线的状态机、战斗引擎、房间与剧情数据；
- `src/ui/` 负责页面与 Overlay，`store.ts` 通过不可变快照向 Vue 发布状态；
- `src/styles/` 与 `src/ui/components/ui/` 提供统一的玻璃拟态样式与基础组件。

```powershell
cd games/demon-castle
npm install
npm run dev
npm run build
```
