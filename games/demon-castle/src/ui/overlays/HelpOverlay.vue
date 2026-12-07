<script setup lang="ts">
import {
  BookOpenText,
  Compass,
  Footprints,
  ScrollText,
  ShieldCheck,
  Swords,
  TrendingUp,
} from "@lucide/vue";
import { Badge, Button, Dialog, DialogShell, ScrollArea } from "@/ui/components/ui";
</script>

<template>
  <Dialog title="旅途卷轴" description="操作指南与重制说明" size="xl">
    <DialogShell
      kicker="TRAVELER'S SCROLL"
      title="旅途卷轴"
      description="探索、战斗与成长的全部关键规则。"
    >
      <template #actions>
        <Badge tone="gold"><BookOpenText class="size-3" /> GUIDE</Badge>
      </template>
    </DialogShell>

    <ScrollArea class="min-h-0 flex-1">
      <div class="help-layout">
        <section class="help-section">
          <header>
            <span class="help-icon"><Compass /></span>
            <div><strong>探索</strong><small>EXPLORATION</small></div>
          </header>
          <p>
            以房间为单位探索恶魔城。每次进入危险房间都会提高暗潮值，暗潮值越高，随机遭遇越容易出现。
          </p>
          <ul>
            <li><kbd>WASD</kbd> / 方向键：由底部出口按钮移动；数字键 <kbd>1</kbd>–<kbd>4</kbd> 可直达对应出口。</li>
            <li><kbd>E</kbd> 搜寻房间；<kbd>P</kbd> 在祈祷室休息与传送；<kbd>M</kbd> 打开队伍菜单。</li>
            <li>祈祷室会恢复所有生命与魔力、自动保存，并解除随机遭遇。</li>
          </ul>
        </section>

        <section class="help-section">
          <header>
            <span class="help-icon blood"><Swords /></span>
            <div><strong>战斗</strong><small>COMBAT</small></div>
          </header>
          <p>上阵队伍最多 3 人，按速度轮流行动。攻击、术式、道具与防御各有不同用途。</p>
          <ul>
            <li>点击敌人卡牌或底部目标列表选择目标。</li>
            <li>战斗中可用数字键 <kbd>1</kbd> 攻击、<kbd>2</kbd> 术式、<kbd>3</kbd> 道具、<kbd>4</kbd> 防御。</li>
            <li>自动战斗可随时开关；它会在队伍需要治疗时优先使用回复术式。</li>
            <li>首领战无法撤离。普通战可用道具「退魔烟」确保脱离。</li>
          </ul>
        </section>

        <section class="help-section">
          <header>
            <span class="help-icon good"><TrendingUp /></span>
            <div><strong>成长</strong><small>PROGRESSION</small></div>
          </header>
          <p>击败敌人获得经验与金币。所有已加入同伴都会获得经验，后备成员不会掉队。</p>
          <ul>
            <li>角色升级会自动解锁新的血源术式。</li>
            <li>在「队伍」中切换上阵成员，并为每个角色更换武器、护甲与圣遗物。</li>
            <li>消耗品与装备可以在渡鸦商人处购买；探索宝箱也能找到独特装备。</li>
          </ul>
        </section>

        <section class="help-section remake-note">
          <header>
            <span class="help-icon"><ShieldCheck /></span>
            <div><strong>现代重制说明</strong><small>REMAKE</small></div>
          </header>
          <p>本作保留原版探索、队伍战斗、圣血源与剧情主干，同时重制为横屏响应式浏览器游戏。</p>
          <ul>
            <li>彻底移除短信付费、付费开门、付费复活与金币购买限制。</li>
            <li>战败后可免费再战，或回到最近的祈祷室。</li>
            <li>正式画面均使用重新生成的高清美术；原版素材仅用于机制对照。</li>
            <li>非商业同人致敬作品，原作及相关权利归原权利人所有。</li>
          </ul>
        </section>
      </div>
    </ScrollArea>

    <footer class="dialog-footer">
      <span class="footer-note">
        <Footprints class="size-3.5" /> 自动存档 · 桌面 / 平板 / 手机 · 无需联网账号
      </span>
      <Button variant="primary" data-overlay-action="close">
        <ScrollText class="size-4" /> 合上卷轴
      </Button>
    </footer>
  </Dialog>
</template>
