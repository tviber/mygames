<script setup lang="ts">
import { computed } from "vue";
import {
  ArrowLeft,
  BookOpenText,
  Coins,
  LibraryBig,
  Map,
  Save,
  Sparkles,
  Timer,
  Volume2,
  VolumeX,
  WandSparkles,
} from "@lucide/vue";
import { ROOM_LIST } from "@/game/data";
import { formatPlayTime } from "@/game/state";
import type { UiSnapshot } from "@/ui/store";
import { Badge, Button } from "@/ui/components/ui";

const props = defineProps<{ snapshot: UiSnapshot }>();
const state = computed(() => props.snapshot.state!);
const roman = ["", "I", "II", "III", "IV", "V", "VI"];

const settings = computed(() => [
  {
    id: "music",
    label: "环境音律",
    description: "恶魔城的背景音乐",
    value: state.value.settings.music,
    icon: state.value.settings.music ? Volume2 : VolumeX,
  },
  {
    id: "sfx",
    label: "战斗音效",
    description: "攻击、技能与界面反馈",
    value: state.value.settings.sfx,
    icon: Sparkles,
  },
  {
    id: "autoBattle",
    label: "默认自动战斗",
    description: "进入战斗后自动接管行动",
    value: state.value.settings.autoBattle,
    icon: WandSparkles,
  },
] as const);
</script>

<template>
  <div class="system-layout">
    <section class="system-progress">
      <div class="section-heading">
        <div><span>旅程记录</span><small>PROGRESS</small></div>
        <Badge tone="gold">{{ roman[state.chapter] ?? "I" }}</Badge>
      </div>
      <div class="system-stats">
        <div>
          <Map class="size-4" /><span>探索房间</span>
          <strong>{{ Object.keys(state.visited).length }} / {{ ROOM_LIST.length }}</strong>
        </div>
        <div>
          <Timer class="size-4" /><span>游玩时间</span>
          <strong>{{ formatPlayTime(state.playSeconds) }}</strong>
        </div>
        <div>
          <Coins class="size-4" /><span>旅途金币</span>
          <strong>{{ state.gold }} G</strong>
        </div>
        <div>
          <LibraryBig class="size-4" /><span>当前章节</span>
          <strong>CHAPTER {{ roman[state.chapter] ?? "I" }}</strong>
        </div>
      </div>
      <Button variant="primary" class="w-full" data-overlay-action="menu-save">
        <Save class="size-4" /> 保存此刻的血之记忆
      </Button>
      <p class="footer-note mt-3">
        游戏也会在进入房间、完成剧情、休息与战斗后自动存档。
      </p>
    </section>

    <section class="settings-panel">
      <div class="section-heading">
        <div><span>设置</span><small>OPTIONS</small></div>
      </div>
      <div class="settings-list">
        <button
          v-for="item in settings"
          :key="item.id"
          class="setting-row"
          data-overlay-action="menu-setting"
          :data-setting="item.id"
        >
          <span class="setting-icon">
            <component :is="item.icon" class="size-4" />
          </span>
          <span class="min-w-0 flex-1 text-left">
            <strong>{{ item.label }}</strong>
            <small>{{ item.description }}</small>
          </span>
          <em :class="{ on: item.value }">
            {{ item.value ? "开启" : "关闭" }}
          </em>
        </button>
        <button class="setting-row" data-overlay-action="menu-help">
          <span class="setting-icon"><BookOpenText class="size-4" /></span>
          <span class="min-w-0 flex-1 text-left">
            <strong>操作与系统说明</strong>
            <small>查看完整旅途卷轴</small>
          </span>
          <em>查看</em>
        </button>
      </div>
    </section>

    <section class="exit-panel">
      <div class="section-heading">
        <div><span>离开旅途</span><small>EXIT</small></div>
      </div>
      <p class="body-copy text-sm">
        返回标题前会保留当前自动存档。之后可以从「继续未完之旅」恢复。
      </p>
      <Button variant="danger" class="w-full" data-overlay-action="menu-title">
        <ArrowLeft class="size-4" /> 返回标题画面
      </Button>
    </section>
  </div>
</template>
