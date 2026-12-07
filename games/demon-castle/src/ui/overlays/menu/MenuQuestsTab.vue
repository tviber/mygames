<script setup lang="ts">
import { computed } from "vue";
import {
  Check,
  Compass,
  Crown,
  Eye,
  MapPin,
  Skull,
  Sparkles,
  UsersRound,
} from "@lucide/vue";
import { AREAS, ROOMS, ROOM_LIST } from "@/game/data";
import { currentObjective, partyHeroes } from "@/game/state";
import type { UiSnapshot } from "@/ui/store";
import { Badge } from "@/ui/components/ui";

const props = defineProps<{ snapshot: UiSnapshot }>();
const state = computed(() => props.snapshot.state!);

const milestones = [
  {
    flag: "introGate",
    title: "血月门庭",
    text: "穿过风暴抵达恶魔城，寻找失散的圣血源战士。",
  },
  {
    flag: "boneSentinelDefeated",
    title: "最后一位守门人",
    text: "击败骨誓守卫，取得打开私葬墓室的骨质钥匙。",
  },
  {
    flag: "sigilIce",
    title: "沉水之下",
    text: "击败冰魔使徒，救出白鸢尾圣女芭芭拉，取得霜之圣印。",
  },
  {
    flag: "sigilFire",
    title: "灰烬钟声",
    text: "登上钟楼击败炎魔使徒，救出狮心战士辛普，取得炎之圣印。",
  },
  {
    flag: "sigilDawn",
    title: "晨星归位",
    text: "击碎黑刺、解放威廉，取得最后一道晨星之印。",
  },
  {
    flag: "asuraJoined",
    title: "无明之刃",
    text: "在忆之书库获得阿修罗的协助，打开通往下层的封印。",
  },
  {
    flag: "throneSealSeen",
    title: "永夜王座",
    text: "三道圣印齐鸣，踏入王座大殿终结德古拉。",
  },
  {
    flag: "draculaDefeated",
    title: "血月落尽",
    text: "击败永夜之主，追入时空门后的黑暗。",
  },
] as const;

const bosses = [
  ["boneSentinelDefeated", "骨誓守卫·奥列格"],
  ["iceApostleDefeated", "冰魔使徒·维洛妮卡"],
  ["fireApostleDefeated", "炎魔使徒·卡戎"],
  ["williamFreed", "堕落圣骑士·威廉"],
  ["draculaDefeated", "德古拉"],
] as const;

const firstUndone = computed(() =>
  milestones.findIndex((entry) => !state.value.flags[entry.flag])
);
</script>

<template>
  <div class="quest-layout">
    <section class="quest-main">
      <div class="current-oath">
        <div class="min-w-0 flex-1">
          <p class="modal-eyebrow">CURRENT OATH</p>
          <h3>{{ currentObjective(state) }}</h3>
          <p>建议等级与装备都已在祈祷室自动记录。即使战败，也可以免费再次挑战。</p>
        </div>
        <div class="oath-compass"><Compass class="size-6" /></div>
      </div>
      <div class="quest-meta">
        <Badge tone="gold">
          <MapPin class="size-3" />
          {{ AREAS[ROOMS[state.currentRoom].area].name }}
        </Badge>
        <Badge tone="neutral">
          <UsersRound class="size-3" /> {{ partyHeroes(state).length }} 名同伴
        </Badge>
        <Badge tone="neutral">
          <Crown class="size-3" /> {{ Object.keys(state.visited).length }} /
          {{ ROOM_LIST.length }} 房间
        </Badge>
      </div>

      <div class="section-heading mt-7">
        <div><span>血之章节</span><small>JOURNEY</small></div>
      </div>
      <div class="milestone-list">
        <div
          v-for="(entry, index) in milestones"
          :key="entry.flag"
          class="milestone-row"
          :class="{
            done: state.flags[entry.flag],
            current: !state.flags[entry.flag] && index === firstUndone,
          }"
        >
          <span class="milestone-node">
            <Check v-if="state.flags[entry.flag]" class="size-3" />
            <Sparkles
              v-else-if="index === firstUndone"
              class="size-3"
            />
            <template v-else>{{ index + 1 }}</template>
          </span>
          <div class="min-w-0 flex-1">
            <strong>{{ entry.title }}</strong>
            <small>{{ entry.text }}</small>
          </div>
          <em>
            {{
              state.flags[entry.flag]
                ? "已完成"
                : index === firstUndone
                  ? "进行中"
                  : "未解锁"
            }}
          </em>
        </div>
      </div>
    </section>

    <aside class="bestiary-panel">
      <div class="section-heading">
        <div><span>首领记录</span><small>BOSSES</small></div>
      </div>
      <div class="boss-list">
        <div
          v-for="[flag, name] in bosses"
          :key="flag"
          class="boss-row"
          :class="{ defeated: state.flags[flag] }"
        >
          <span>
            <Check v-if="state.flags[flag]" class="size-3.5" />
            <Skull v-else class="size-3.5" />
          </span>
          <div class="min-w-0">
            <strong>{{ name }}</strong>
            <small>{{ state.flags[flag] ? "已击破" : "尚未遭遇" }}</small>
          </div>
        </div>
      </div>
      <div class="bestiary-tip">
        <Eye class="size-4" />
        <p>在镜影画廊检查那朵染血蔷薇，能发现关于阿修罗与王座捷径的额外记录。</p>
      </div>
    </aside>
  </div>
</template>
