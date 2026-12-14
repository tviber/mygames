# 恶魔城·血之召唤 HD（Godot 重制）

基于 2006 年 Java ME 手机游戏《恶魔城RPG·血之召唤加强版》的非商业同人重制。
当前主实现使用 **Godot 4.7.2**，目标平台为 Windows、macOS 与 Android。
国内发布与下载：[CNB · tviber/mygames](https://cnb.cool/tviber/mygames)。

本项目与原始权利人无关。原作设定、音乐、地图与角色版权归原权利人所有；
重制代码、排版与新版美术仅用于学习与个人游玩。

## 当前状态

- 当前版本：v0.1.4。
- 78 个原版地图房间已接入，66 个主流程可达，12 个原版不可达/变体房间保留为设计存档。
- 78/78 房间使用全房间高清重绘背景，运行时不再依赖低清 tile atlas。
- 6 名可操作角色、67 种敌人定义（41 套动画表，其中 33 个 orig-* 原版路线变体、7 个 event 变体）、164 组遭遇、5 名首领、付费治疗 NPC（场景 31/32/53）、最终迷宫捷径机关（`orig-61` → `orig-65`）、通关后时间之门试炼与完整结局。
- 支持触屏任意位置按住唤出的浮动圆形虚拟摇杆与连续平滑移动，左上角精简地名提示，区域与探索进度统一收纳进菜单。
- 明雷（可见巡游怪）地图探索、回合制战斗、自动普通攻击、技能、道具、装备、商店、祈祷与存读档；升级经验公式为通用多项式/表驱动（可用于更高等级计算），但游戏等级上限为 25（原版封顶）。
- 41 套敌人 4 帧战斗动画表（6 基础敌人 + 5 首领 + 30 个 orig-* 原版路线变体）由原版 `fighters -> sprite` 编号重绘生成，其余敌人定义通过 `sprite_id` 复用对应高清动画表。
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
- 朝相邻人物、物件或门移动一步：交谈、调查或开门。空格 / 回车：确认消息。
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

`main` 分支构建成功后，会把产物以固定文件名发布到腾讯 CNB 的 `latest`
Release（不再创建带版本号的 GitHub Release）：

- `BloodSummonHD-latest-android-debug.apk`
- `BloodSummonHD-latest-windows-x86_64.zip`
- `BloodSummonHD-latest-macos-universal.zip`

CNB 仓库：<https://cnb.cool/tviber/mygames>

国内直连下载：

```text
https://cnb.cool/tviber/mygames/-/releases/download/latest/BloodSummonHD-latest-windows-x86_64.zip
https://cnb.cool/tviber/mygames/-/releases/download/latest/BloodSummonHD-latest-macos-universal.zip
https://cnb.cool/tviber/mygames/-/releases/download/latest/BloodSummonHD-latest-android-debug.apk
```

### CNB 发布配置

1. 在 [CNB](https://cnb.cool) 导入/镜像本仓库，确保 CNB 仓库路径与
   `tviber/mygames` 一致；如果不同，在 GitHub 仓库的 Actions variables 中设置
   `CNB_REPO`。
2. 在 <https://cnb.cool/profile/token> 创建访问令牌，授予 `repo-release:rw`、
   `repo-code:rw`、`repo-contents:rw`，授权范围包含该仓库。
3. 在 GitHub 仓库的 Actions secrets 中添加 `CNB_TOKEN`。
4. 可选：CNB 默认分支不是 `main` 时，设置 Actions variable `CNB_BRANCH`。

流水线会创建或复用 tag 为 `latest` 的 Release，并覆盖同名附件；不要用会裁剪
标签的 `git push --mirror` 方式同步到 CNB，否则 `latest` 标签可能被删除。
CNB 仓库需要设为公开，未登录用户才能直接下载这些链接。

本机导出需要 Godot 4.7.2 export templates、JDK 17 与 Android
SDK/build-tools；Android 工具链与签名步骤见 `godot/docs/ANDROID.md`。
