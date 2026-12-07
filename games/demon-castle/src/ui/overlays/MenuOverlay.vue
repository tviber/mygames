<script setup lang="ts">
import { computed } from "vue";
import {
  Coins,
  FolderArchive,
  ScrollText,
  Settings2,
  Timer,
  UsersRound,
  X,
} from "@lucide/vue";
import { formatPlayTime } from "@/game/state";
import type { UiSnapshot } from "@/ui/store";
import { Badge, Dialog, ScrollArea } from "@/ui/components/ui";
import MenuPartyTab from "@/ui/overlays/menu/MenuPartyTab.vue";
import MenuItemsTab from "@/ui/overlays/menu/MenuItemsTab.vue";
import MenuQuestsTab from "@/ui/overlays/menu/MenuQuestsTab.vue";
import MenuSystemTab from "@/ui/overlays/menu/MenuSystemTab.vue";

const props = defineProps<{ snapshot: UiSnapshot }>();
const state = computed(() => props.snapshot.state!);

const tabs = [
  { id: "party", label: "队伍", icon: UsersRound },
  { id: "items", label: "行囊", icon: FolderArchive },
  { id: "quests", label: "旅途", icon: ScrollText },
  { id: "system", label: "系统", icon: Settings2 },
] as const;
</script>

<template>
  <Dialog
    title="队伍菜单"
    description="队伍、行囊与旅途记录"
    size="xl"
    class="menu-dialog"
  >
    <header class="menu-header">
      <div class="min-w-0 flex-1">
        <h2>队伍菜单</h2>
      </div>
      <div class="menu-meta">
        <Badge tone="gold"><Coins class="size-3" /> {{ state.gold }} G</Badge>
        <Badge tone="neutral">
          <Timer class="size-3" /> {{ formatPlayTime(state.playSeconds) }}
        </Badge>
        <button
          class="menu-close"
          data-overlay-action="close"
          aria-label="关闭菜单"
        >
          <X class="size-4" />
        </button>
      </div>
    </header>

    <nav class="menu-tabs" role="tablist" aria-label="菜单分类">
      <button
        v-for="tab in tabs"
        :key="tab.id"
        class="menu-tab"
        :class="{ active: snapshot.menuTab === tab.id }"
        role="tab"
        :aria-selected="snapshot.menuTab === tab.id"
        data-overlay-action="menu-tab"
        :data-tab="tab.id"
      >
        <component :is="tab.icon" class="size-4" />
        <span>{{ tab.label }}</span>
      </button>
    </nav>

    <ScrollArea class="min-h-0 flex-1">
      <div class="menu-content">
        <MenuPartyTab
          v-if="snapshot.menuTab === 'party'"
          :snapshot="snapshot"
        />
        <MenuItemsTab
          v-else-if="snapshot.menuTab === 'items'"
          :snapshot="snapshot"
        />
        <MenuQuestsTab
          v-else-if="snapshot.menuTab === 'quests'"
          :snapshot="snapshot"
        />
        <MenuSystemTab v-else :snapshot="snapshot" />
      </div>
    </ScrollArea>

  </Dialog>
</template>
