<script setup lang="ts">
import {
  Compass,
  ScrollText,
  Swords,
  TrendingUp,
} from "@lucide/vue";
import { Button, Dialog, DialogShell, ScrollArea } from "@/ui/components/ui";
</script>

<template>
  <Dialog title="操作说明" description="操作、战斗与成长规则" size="xl">
    <DialogShell
      title="操作说明"
      description="探索、战斗与成长的基本规则。"
    />

    <ScrollArea class="min-h-0 flex-1">
      <div class="help-layout">
        <section class="help-section">
          <header>
            <span class="help-icon"><Compass /></span>
            <div><strong>操作</strong></div>
          </header>
          <ul>
            <li>点击底部出口或地图上的相邻房间移动。</li>
            <li>键盘可用 <kbd>WASD</kbd> / 方向键移动，数字键选择出口。</li>
            <li><kbd>E</kbd> 搜寻，<kbd>P</kbd> 打开祈祷室，<kbd>M</kbd> 打开队伍菜单。</li>
            <li>触屏可在房间画面上向出口方向滑动。</li>
          </ul>
        </section>

        <section class="help-section">
          <header>
            <span class="help-icon blood"><Swords /></span>
            <div><strong>战斗</strong></div>
          </header>
          <ul>
            <li>上阵队伍最多 3 人，按速度轮流行动。</li>
            <li>点击敌人或目标列表选择目标，再选择攻击、术式、道具或防御。</li>
            <li>数字键 <kbd>1</kbd>–<kbd>4</kbd> 可快速选择指令，<kbd>A</kbd> 开关自动战斗。</li>
            <li>首领战不能撤退。普通战可选择撤退。</li>
          </ul>
        </section>

        <section class="help-section">
          <header>
            <span class="help-icon good"><TrendingUp /></span>
            <div><strong>成长</strong></div>
          </header>
          <ul>
            <li>战斗获得经验与金币，所有已加入的同伴都会获得经验。</li>
            <li>升级会解锁术式。在队伍菜单中更换武器、防具与饰品。</li>
            <li>祈祷室恢复全队并自动保存。商店和宝箱可获得消耗品与装备。</li>
          </ul>
        </section>
      </div>
    </ScrollArea>

    <footer class="dialog-footer">
      <span class="footer-note">
        © 2026 非商业同人作品。原作及相关权利归原权利人所有。
      </span>
      <Button variant="primary" data-overlay-action="close">
        <ScrollText class="size-4" /> 关闭
      </Button>
    </footer>
  </Dialog>
</template>
