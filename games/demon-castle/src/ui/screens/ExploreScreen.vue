<script setup lang="ts">
import { computed } from "vue";
import {
  ArrowRight,
  BookOpenText,
  Check,
  ChevronRight,
  Compass,
  Coins,
  Crown,
  DoorOpen,
  Eye,
  Flame,
  Footprints,
  HeartPulse,
  LockKeyhole,
  Menu,
  MoonStar,
  Save,
  ScrollText,
  Shield,
  ShoppingBag,
  Sparkles,
  Skull,
  Swords,
  UsersRound,
  Waypoints,
} from "@lucide/vue";
import {
  AREAS,
  CHARACTERS,
  PRAYER_ROOMS,
  ROOMS,
  ROOM_LIST,
} from "@/game/data";
import {
  activeHeroes,
  currentObjective,
  effectiveHeroStats,
  formatPlayTime,
  meetsRequirement,
  partyHeroes,
} from "@/game/state";
import type { ExitDirection } from "@/game/types";
import type { UiSnapshot } from "@/ui/store";
import { Badge, Progress } from "@/ui/components/ui";

const props = defineProps<{ snapshot: UiSnapshot }>();

const state = computed(() => props.snapshot.state!);
const room = computed(() => ROOMS[state.value.currentRoom]);
const area = computed(() => AREAS[room.value.area]);
const party = computed(() => partyHeroes(state.value));
const active = computed(() => activeHeroes(state.value));
const leaderId = computed(() => active.value[0] ?? party.value[0]);
const leader = computed(() =>
  leaderId.value ? CHARACTERS[leaderId.value] : undefined
);
const risk = computed(() =>
  room.value.safe
    ? 0
    : Math.round(
        Math.min(
          1,
          room.value.danger * 0.55 + state.value.encounterMeter * 0.07
        ) * 100
      )
);
const eventPending = computed(
  () => Boolean(room.value.event && !state.value.flags[room.value.event.flag])
);
const searched = computed(
  () => Boolean(room.value.search && state.value.explored[room.value.search.id])
);
const areaRooms = computed(() =>
  ROOM_LIST.filter((entry) => entry.area === room.value.area)
);
const mapLines = computed(() => {
  const links = new Set<string>();
  const lines: { x1: number; y1: number; x2: number; y2: number }[] = [];
  for (const current of areaRooms.value) {
    for (const exit of current.exits) {
      const target = ROOMS[exit.room];
      if (!target || target.area !== room.value.area) continue;
      const key = [current.id, target.id].sort().join("|");
      if (links.has(key)) continue;
      links.add(key);
      lines.push({
        x1: current.map.x,
        y1: current.map.y,
        x2: target.map.x,
        y2: target.map.y,
      });
    }
  }
  return lines;
});

const roman = ["", "I", "II", "III", "IV", "V", "VI"];
const chapter = computed(() => roman[Math.max(1, Math.min(6, state.value.chapter))]);

const directionIcons: Record<ExitDirection, typeof ArrowRight> = {
  north: ArrowRight,
  south: ArrowRight,
  east: ArrowRight,
  west: ArrowRight,
  up: ArrowRight,
  down: ArrowRight,
};

function directionRotation(direction: ExitDirection): string {
  if (direction === "west") return "-rotate-180";
  if (direction === "north" || direction === "up") return "-rotate-90";
  if (direction === "south" || direction === "down") return "rotate-90";
  return "";
}

function hpPct(id: keyof typeof CHARACTERS) {
  const hero = state.value.party[id]!;
  const stats = effectiveHeroStats(state.value, id);
  return Math.round((hero.hp / Math.max(1, stats.hp)) * 100);
}

function mpPct(id: keyof typeof CHARACTERS) {
  const hero = state.value.party[id]!;
  const stats = effectiveHeroStats(state.value, id);
  return Math.round((hero.mp / Math.max(1, stats.mp)) * 100);
}

function exitState(exit: (typeof room.value.exits)[number]) {
  return meetsRequirement(state.value, exit.requires);
}
</script>

<template>
  <section
    class="explore-shell"
    :style="{ '--area-accent': area.accent }"
    aria-label="恶魔城探索"
  >
    <div
      class="explore-backdrop"
      :style="{ backgroundImage: `url('${room.bg}')` }"
      aria-hidden="true"
    />
    <div class="explore-wash" aria-hidden="true" />
    <div class="explore-grain" aria-hidden="true" />
    <div class="explore-vignette" aria-hidden="true" />

    <header class="explore-topbar">
      <button class="topbar-crest" data-action="menu" aria-label="打开菜单">
        <Crown class="size-5" />
      </button>
      <div class="topbar-location">
        <span>CHAPTER {{ chapter }} · {{ area.english }}</span>
        <strong>
          <span class="location-area">{{ area.name }}</span>
          <i />
          <span class="location-room">{{ room.name }}</span>
        </strong>
      </div>
      <div class="topbar-tools">
        <button
          class="objective-pill"
          data-action="objective"
          title="查看当前目标"
        >
          <ScrollText class="size-4" />
          <span>{{ currentObjective(state) }}</span>
        </button>
        <span class="resource-pill">
          <Coins class="size-4" />
          <strong>{{ state.gold }}</strong>
          <small>G</small>
        </span>
        <button
          class="icon-glass"
          data-action="quick-save"
          title="快速保存"
        >
          <Save class="size-4" />
        </button>
        <button class="icon-glass" data-action="menu" title="菜单">
          <Menu class="size-4" />
        </button>
      </div>
    </header>

    <main class="explore-main">
      <section class="scene-panel">
        <div class="scene-heading">
          <div class="scene-kicker">
            <span class="area-numeral">{{ area.numeral }}</span>
            <span>{{ area.name }} · {{ area.description }}</span>
          </div>
          <div class="scene-title-row">
            <div>
              <p>{{ room.subtitle }}</p>
              <h1>{{ room.name }}</h1>
            </div>
            <Badge :tone="room.safe ? 'ice' : risk > 55 ? 'blood' : 'gold'">
              <Shield class="size-3" />
              {{ room.safe ? "安全区域" : `危险度 ${risk}%` }}
            </Badge>
          </div>
          <p class="scene-description">{{ room.description }}</p>
          <div class="scene-tags">
            <Badge v-if="room.safe" tone="ice">
              <MoonStar class="size-3" /> 可供休息
            </Badge>
            <Badge v-if="state.visited[room.id]" tone="neutral">
              <Footprints class="size-3" /> 已探索
            </Badge>
            <Badge v-if="eventPending" tone="blood">
              <Skull class="size-3" /> 战斗尚未结束
            </Badge>
          </div>
        </div>

        <div class="scene-visual">
          <div class="risk-rail">
            <span>ENCOUNTER RISK</span>
            <div class="risk-rail-track">
              <i :style="{ height: `${room.safe ? 8 : risk}%` }" />
            </div>
            <strong>{{ room.safe ? "SAFE" : `${risk}%` }}</strong>
          </div>
          <div
            v-if="leader"
            class="hero-figure"
            :style="{ '--hero-color': leader.color }"
          >
            <div class="hero-aura" />
            <img :src="leader.artwork" :alt="leader.name" draggable="false" />
            <div class="hero-nameplate">
              <span>{{ leader.english }}</span>
              <strong>{{ leader.name }}</strong>
              <small>
                Lv.{{ state.party[leader.id]?.level ?? 1 }} · {{ leader.role }}
              </small>
            </div>
          </div>
          <div class="scene-corner-note">
            <span>{{ formatPlayTime(state.playSeconds) }}</span>
            <i />
            <span>
              已探索 {{ Object.keys(state.visited).length }} / {{ ROOM_LIST.length }}
            </span>
          </div>
        </div>
      </section>

      <aside class="explore-rail">
        <section class="rail-card map-panel">
          <header class="rail-heading">
            <div>
              <span>区域地图</span>
              <small>{{ area.english }}</small>
            </div>
            <Compass class="size-4 text-[#d8b879]" />
          </header>
          <div class="map-plot">
            <svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
              <line
                v-for="(line, index) in mapLines"
                :key="index"
                :x1="line.x1"
                :y1="line.y1"
                :x2="line.x2"
                :y2="line.y2"
              />
            </svg>
            <div
              v-for="entry in areaRooms"
              :key="entry.id"
              class="map-node"
              :class="{
                visited: state.visited[entry.id],
                current: entry.id === room.id,
              }"
              :style="{ left: `${entry.map.x}%`, top: `${entry.map.y}%` }"
              :title="entry.name"
            >
              <i />
              <span v-if="entry.id === room.id">{{ entry.name }}</span>
            </div>
            <div class="map-compass"><Compass class="size-6" /></div>
          </div>
          <div class="map-legend">
            <span><i class="current" />当前位置</span>
            <span><i class="visited" />已探索</span>
            <span><i />未知</span>
          </div>
        </section>

        <section class="rail-card party-panel">
          <header class="rail-heading">
            <div>
              <span>圣血源</span>
              <small>{{ party.length }} / 6 MEMBERS</small>
            </div>
            <UsersRound class="size-4 text-[#d8b879]" />
          </header>
          <div class="party-list">
            <button
              v-for="id in party"
              :key="id"
              class="party-row"
              :class="{
                active: state.activeParty.includes(id),
                fallen: state.party[id]!.hp <= 0,
              }"
              data-action="menu"
              :data-hero="id"
              :title="`查看 ${CHARACTERS[id].name}`"
            >
              <span class="party-avatar">
                <img :src="CHARACTERS[id].artwork" alt="" />
                <i v-if="state.activeParty.includes(id)">
                  <Check class="size-2.5" />
                </i>
              </span>
              <span class="min-w-0 flex-1">
                <span class="party-name">
                  <strong>{{ CHARACTERS[id].name }}</strong>
                  <small>Lv.{{ state.party[id]!.level }}</small>
                </span>
                <span class="party-bars">
                  <Progress :value="hpPct(id)" tone="hp" class="flex-1" />
                  <Progress :value="mpPct(id)" tone="mp" class="flex-1" />
                </span>
              </span>
              <ChevronRight class="size-3.5 text-white/25" />
            </button>
          </div>
          <button class="party-footer" data-action="menu">
            <HeartPulse class="size-3.5" />
            管理队伍
            <ArrowRight class="size-3.5" />
          </button>
        </section>
      </aside>
    </main>

    <footer class="explore-dock">
      <section class="dock-section dock-paths">
        <div class="dock-label"><span>出口</span><small>PATHS</small></div>
        <div class="exit-grid">
          <button
            v-for="exit in room.exits"
            :key="`${exit.room}-${exit.direction}`"
            class="exit-tile"
            :class="{ locked: !exitState(exit).ok }"
            data-action="move"
            :data-room="exit.room"
            :data-locked="exitState(exit).ok ? 'false' : 'true'"
            :data-message="
              exitState(exit).ok ? '' : exit.lockedMessage ?? exitState(exit).message
            "
          >
            <span class="exit-icon">
              <DoorOpen class="size-4" />
              <ArrowRight
                class="absolute size-3"
                :class="directionRotation(exit.direction)"
              />
            </span>
            <span class="min-w-0 flex-1 text-left">
              <small>{{ ROOMS[exit.room]?.name ?? exit.room }}</small>
              <strong>{{ exit.label }}</strong>
            </span>
            <LockKeyhole v-if="!exitState(exit).ok" class="size-3.5" />
            <ArrowRight v-else class="size-3.5" />
          </button>
        </div>
      </section>

      <section class="dock-section dock-actions">
        <div class="dock-label"><span>行动</span><small>ACTIONS</small></div>
        <div class="action-grid">
          <button
            v-if="room.search"
            class="action-tile"
            data-action="search"
            :disabled="searched"
          >
            <Eye class="size-4" />
            <span>
              <strong>{{ searched ? "搜寻完毕" : room.search.label }}</strong>
              <small>{{ searched ? "NOTHING LEFT" : "SEARCH" }}</small>
            </span>
          </button>
          <button v-if="room.prayer" class="action-tile" data-action="prayer">
            <Flame class="size-4" />
            <span><strong>祈祷与传送</strong><small>SANCTUARY</small></span>
          </button>
          <button v-if="room.shop" class="action-tile" data-action="shop">
            <ShoppingBag class="size-4" />
            <span><strong>渡鸦商店</strong><small>TRADE</small></span>
          </button>
          <button
            v-if="eventPending"
            class="action-tile action-danger"
            data-action="trigger-event"
          >
            <Swords class="size-4" />
            <span><strong>直面未竟之战</strong><small>ENCOUNTER</small></span>
          </button>
          <button class="action-tile" data-action="menu">
            <UsersRound class="size-4" />
            <span><strong>整备队伍</strong><small>PARTY</small></span>
          </button>
          <button class="action-tile" data-action="objective">
            <Waypoints class="size-4" />
            <span><strong>当前目标</strong><small>OBJECTIVE</small></span>
          </button>
        </div>
      </section>
    </footer>
  </section>
</template>
