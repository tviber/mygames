<script setup lang="ts">
import { Compass, ScrollText } from "@lucide/vue";
import { computed } from "vue";
import { currentObjective, partyHeroes } from "@/game/state";
import type { UiSnapshot } from "@/ui/store";
import {
  Badge,
  Button,
  Dialog,
  DialogShell,
  ScrollArea,
} from "@/ui/components/ui";

const props = defineProps<{ snapshot: UiSnapshot }>();
const state = computed(() => props.snapshot.state!);
const progress = [
  ["boneSentinelDefeated", "门庭"],
  ["sigilIce", "霜印"],
  ["sigilFire", "炎印"],
  ["sigilDawn", "晨星"],
  ["asuraJoined", "无明"],
  ["draculaDefeated", "永夜"],
] as const;
</script>

<template>
  <Dialog title="此刻的旅途" size="md">
    <DialogShell
      title="此刻的旅途"
      description="当前目标与探索进度。"
    >
      <template #actions>
        <Badge tone="gold"><ScrollText class="size-3" /> 当前目标</Badge>
      </template>
    </DialogShell>
    <ScrollArea class="min-h-0 flex-1">
      <div class="dialog-body space-y-6">
      <div class="objective-callout">
        <span><Compass class="size-5" /></span>
        <p>{{ currentObjective(state) }}</p>
      </div>
      <div class="objective-track">
        <span
          v-for="([flag, label], index) in progress"
          :key="flag"
          :class="{ done: state.flags[flag] }"
        >
          <i>{{ state.flags[flag] ? "✓" : index + 1 }}</i>
          {{ label }}
        </span>
      </div>
      <div class="hint-strip">
        <Compass class="size-4" />
        <p>祈祷室可恢复队伍并传送到已探索的安全区域。战斗失败不会损失进度与金币。</p>
      </div>
      <div class="meta-row">
        <span>{{ partyHeroes(state).length }} 名同伴</span>
        <span>{{ Object.keys(state.visited).length }} 个已探索房间</span>
        <span>{{ state.gold }} G</span>
      </div>
      </div>
    </ScrollArea>
    <footer class="dialog-footer">
      <Button variant="ghost" data-overlay-action="close">
        <Compass class="size-4" /> 继续探索
      </Button>
      <Button variant="primary" data-overlay-action="menu-quests">
        <ScrollText class="size-4" /> 旅途记录
      </Button>
    </footer>
  </Dialog>
</template>
