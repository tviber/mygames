# AGENTS.md

本仓库包含多个经典游戏复刻项目；当前正在开发的是 **恶魔城（Demon Castle，`games/demon-castle`，Godot 4.7.2 / GDScript）**。

## 开发约定（摘要）

- 版本：`0.1.4`；后续补丁保持 `0.1.4`，不升版本号。
- 提交范围：仅提交 `games/demon-castle/**`（及根 `README.md`），不混入 `games/swordcraft-2-plus/**`、`godot-pure`、`skills/`、`.security/`。
- 原作一致性真源：`analysis/scene-events.json` 的 `transitions`（门连接）、`random_encounter`（遇敌）、场景文本。
- 大型任务：使用 subagent 并行 + 模拟验收（发现问题即修复并循环），重构允许对原作 ≤5% 偏差。
- 验证命令：`python3 games/demon-castle/scripts/validate_game_content.py --strict`；headless 测试位于 `games/demon-castle/godot/tests/`。

## 变更记录

- 恶魔城本轮全部改动（已提交 + 未提交）、验证结果与待办，见：
  **[games/demon-castle/docs/SESSION_CHANGELOG.md](games/demon-castle/docs/SESSION_CHANGELOG.md)**
