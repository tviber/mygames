# My Games

个人小游戏合集。

## 游戏列表

### [恶魔城堡：血之召唤 HD](games/demon-castle)

以 2006 年 Java ME 手机游戏《恶魔城堡：血之召唤》为原型的非商业同人重制。

- 引擎：**Godot 4.7.2**（完整 78 房原版路线、67 种敌人定义（41 套动画表）/ 164 组遭遇、付费治疗 NPC、最终迷宫机关、时间之门试炼与 Android / 桌面导出）
- 类型：哥特风回合制 RPG

使用 Godot 4.7.2 运行：

```powershell
godot --path games/demon-castle/godot
```

也可以用 Godot 编辑器打开 `games/demon-castle/godot/project.godot`。
更多玩法、资源与验证说明见游戏目录中的 README。

### [召唤之夜 · 铸剑物语2（Godot 原作运行版）](games/swordcraft-2-plus)

Godot 原生宿主运行用户自备的简中《铸剑物语2》ROM，保留原作剧情事件、地图、人物与触发顺序，并提供经过 ROM 字段和事件资源逐字节校验的《铸剑物语3》装备数值融合版本。项目不包含或下载 ROM。

- 引擎：**Godot 4.7 + mGBA**（macOS ARM64）
- 当前三代移植：200 武器、19 消耗品、45 饰品、40 种矿石名称与售价、8 项已验证同义秘技消耗。
- 类型：原作 GBA 动作 RPG（240×160 画面保持原生 3:2 比例并整数放大）
- 完整的系统要求、按键、ROM 指纹和融合边界见[游戏说明](games/swordcraft-2-plus/README.md)。

使用 Godot 4.7.2 运行：

```powershell
godot --path games/swordcraft-2-plus/godot
```

## 说明

各游戏的版权与素材归属以其目录内的说明为准，仅供学习与交流使用。
