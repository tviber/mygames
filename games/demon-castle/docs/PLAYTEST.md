# 恶魔城试玩与合并验收

从 `codex/dc-issue-2-repair` 的 `3841d04` 延续，使用 Godot 4.7.2、Bash 和 Python 3.9+。以下命令从 `games/demon-castle` 执行。Godot 不在 PATH 时设置 `GODOT`，例如 macOS 的 `/Applications/Godot.app/Contents/MacOS/Godot`。启动器支持 macOS/Linux；测试使用一次性工程副本和独立 `user://`，不用日常存档。冷启动需要导入资源，请等窗口打开或命令输出结果。

## 人工巡图：看画面、找门、试交互

```sh
scripts/playtest-human.sh
```

- **F7 选房。** 按房名、房间 ID 或原场景号搜索。任选房间及场景态，到达后用正常键盘/触摸操作。忆之小屋 104/106 和水牢救援另有标明的快照。快速入口保留当前试玩进度；快照是为了看特定画面或交互，不是自然存档。
- **沿原路走出、再返回。** 朝相邻 NPC、宝箱、门走一格触发，不按互动键；未发现的藏物不会提前提示。门格、门锁、落脚和过场仍用正式逻辑；不出游荡怪。首次开锁先在门前看提示，关掉提示等门打开，再走一步。撞到原有回复光柱立即恢复，不进菜单。剧情战默认拦在结算之前，不发战利品、不写胜利旗标。需要检查实际剧情战时按 **F9** 放行，再重新触发。
- **F8 留证。** 终端提前打印留证目录。每次成功抓取写下 PNG 和同名 JSON，内含版本、房间、场景态、格子和最近操作。把两份文件一起给 Agent，补一句「应该怎样」，例如“这扇拱门从左格能进，右格应该也能进”。操作记录用于定位，不是可还原所有任务、背包和随机状态的存档。
- **建议的抽查顺序。** 只看本次改动房间及邻接房；先检查从门的所有可见格进门和回程，再看小地图、NPC/宝箱位置、过场和小屏。发版或大规模换图时，再按区域分批巡图。不用为了验地图反复刷级。

无窗口环境可以跑 `scripts/playtest-human.sh --verify`，只核查开发入口、隔离与选房/遇敌模式的运行状态，不算看过截图或完成真人试玩。

## Agent 回放：可失败的真实按键测试

```sh
scripts/playtest-agent.sh --report /tmp/dc-agent.json
scripts/playtest-agent.sh --case ice-prison --report /tmp/dc-ice.json
scripts/playtest-agent.sh --case feedback --report /tmp/dc-feedback.json
scripts/playtest-agent.sh --gui --screenshots /tmp/dc-views --report /tmp/dc-views.json
scripts/playtest-mutation.sh
```

用例只在开头设置明确的房间、场景态和必要旗标。之后发送真实 Godot 键盘按下/松开，经正式输入链走入门格，等待过场/转场与输入状态，并对照独立写下的预期。不会调用跳房、结算战斗或自动结束意外过场来换取通过。原有门路用例外，新增二楼藏书馆出入（两个回程门格）、教堂祈祷点不挡门、塔楼与炼金室相邻房间的门格，以及 `feedback`：从卧室实按方向键拒绝、重接、送达红精灵，验证木门锁前锁后、奖赏不重发和存档；还检查两家独立商店、场景 13 的隐蔽金币、回复光柱、原作前厅无附加服务点、桌上魔法书，以及初次开启魔法门。护送回放仅屏蔽游荡遭遇，不跳房或预发钥匙。可按组或报告里的具体用例 ID 运行。JSON 逐步展示初始状态、输入、预期与实际，以及首次失败发生时的状态。无图形环境默认不截图；`--gui` 的截图是取证，不含自动视觉判定。

`playtest-mutation.sh` 先跑干净冰牢回放，再在一次性副本里恢复旧的错误过场绑定。只有从正式输入抵达冰牢、且因实际启动过场而失败，负例才通过；启动失败或没走到不算。不会修改工作区或预期表。

## 每个 PR 与发版分别跑什么

| 时机 | 命令 | 可以证明什么 |
|---|---|---|
| 内容/门/NPC 改动 | `scripts/playtest-suite.sh` | 全部 8 个内容检查与 12 个 Godot 测试场景；不是键盘路线或画面巡检 |
| 路线或探索输入改动 | `scripts/playtest-agent.sh` | 固定路线的门格、落脚、场景态、回程和恢复输入；不是全图覆盖 |
| 修改回放、开发入口或导出 | `scripts/playtest-mutation.sh`、`scripts/playtest-check-export.sh` | 历史缺陷会导致失败；检查实际导出的数据包含正式资源且没有开发/测试资源（默认 Windows Desktop，其他 preset 可显式指定） |
| 发版 | `scripts/playtest-progression.sh natural` 与 `scripts/playtest-progression.sh assist` | 同种子、独立新档，分别报告终点、辅助、超时和访问房间；自然模式不能用辅助成绩代替 |

推进脚本可另外传输出父目录与真实秒数预算，例如 `scripts/playtest-progression.sh natural /tmp 600`。它使用已有的主线模拟器，不是逐键 UI 回放。只在达到第 9 章并击败时空之门守卫、无步进超时、自然模式无辅助时返回通过；预算耗尽保留报告并返回非零。体感、移动端触摸和全局原作一致性仍要另行验收。

合并前留三样证据：改动涉及哪些房间/场景态，失败前后对应的回放报告和截图，以及哪些没测。新增回放预期应来自 `reference/scene-events.json`、已核实的门格/画面，或用户确认的例外；不要从当前实现生成答案。Reviewer 看现实入口是否被绕过，也看是否能替换重复逻辑，而不是再加一条房间特判。
