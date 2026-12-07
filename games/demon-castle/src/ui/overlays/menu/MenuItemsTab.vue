<script setup lang="ts">
import { computed } from "vue";
import {
  ArrowRight,
  FlaskConical,
  HeartPulse,
  KeyRound,
  Sword,
} from "@lucide/vue";
import { CHARACTERS, ITEM_LIST } from "@/game/data";
import {
  effectiveHeroStats,
  itemCount,
  partyHeroes,
} from "@/game/state";
import type { CharacterId } from "@/game/types";
import type { UiSnapshot } from "@/ui/store";
import { Badge, Button, Progress } from "@/ui/components/ui";
import ItemIcon, { type ItemIconKind } from "@/ui/components/ItemIcon.vue";

const props = defineProps<{ snapshot: UiSnapshot }>();
const state = computed(() => props.snapshot.state!);
const party = computed(() => partyHeroes(state.value));
const target = computed(() => {
  const id =
    props.snapshot.menuItemTarget && state.value.party[props.snapshot.menuItemTarget]
      ? props.snapshot.menuItemTarget
      : props.snapshot.menuHero ?? party.value[0];
  return id as CharacterId;
});
const consumables = computed(() =>
  ITEM_LIST.filter(
    (item) =>
      item.category === "consumable" && itemCount(state.value, item.id) > 0
  )
);
const keys = computed(() =>
  ITEM_LIST.filter(
    (item) =>
      item.category !== "consumable" && itemCount(state.value, item.id) > 0
  )
);
const bagEquipmentCount = computed(() =>
  Object.values(state.value.equipmentBag).reduce((sum, count) => sum + count, 0)
);

function itemKind(item: (typeof ITEM_LIST)[number]): ItemIconKind {
  if (item.use?.kind === "mana") return "mana";
  if (item.use?.kind === "revive") return "revive";
  if (item.category === "key") return "key";
  if (item.category === "treasure") return "treasure";
  return "item";
}
</script>

<template>
  <div class="items-layout">
    <section class="items-main">
      <div class="section-heading">
        <div><span>消耗品</span></div>
        <Badge tone="gold">{{ consumables.length }} 种</Badge>
      </div>

      <div class="target-strip">
        <span>使用对象</span>
        <div class="target-list">
          <button
            v-for="id in party"
            :key="id"
            class="target-card"
            :class="{
              selected: id === target,
              fallen: state.party[id]!.hp <= 0,
            }"
            data-overlay-action="menu-item-target"
            :data-id="id"
          >
            <span class="target-avatar">
              <img :src="CHARACTERS[id].artwork" alt="" />
            </span>
            <strong>{{ CHARACTERS[id].name }}</strong>
            <small>
              {{ state.party[id]!.hp }}/{{
                effectiveHeroStats(state, id).hp
              }}
            </small>
          </button>
        </div>
      </div>

      <div class="item-list">
        <article v-for="item in consumables" :key="item.id" class="item-row">
          <span class="item-icon">
            <ItemIcon :id="item.id" :kind="itemKind(item)" :size="20" />
          </span>
          <span class="min-w-0 flex-1">
            <span class="item-name">
              <strong>{{ item.name }}</strong>
              <em>×{{ itemCount(state, item.id) }}</em>
            </span>
            <small>{{ item.description }}</small>
          </span>
          <Button
            variant="outline"
            size="sm"
            data-overlay-action="menu-use-item"
            :data-id="item.id"
          >
            <FlaskConical class="size-3.5" /> 使用
          </Button>
        </article>
        <div v-if="!consumables.length" class="empty-panel">
          <FlaskConical class="size-6" />
          <p>行囊里没有可使用的消耗品。</p>
          <small>渡鸦商店会出售常用药品。</small>
        </div>
      </div>
    </section>

    <aside class="items-side">
      <div class="section-heading">
        <div><span>钥匙与信物</span></div>
      </div>
      <div class="key-list">
        <div v-for="item in keys" :key="item.id" class="key-row">
          <span><ItemIcon :id="item.id" :kind="itemKind(item)" :size="18" /></span>
          <div class="min-w-0">
            <strong>{{ item.name }}</strong>
            <small>{{ item.description }}</small>
          </div>
        </div>
        <div v-if="!keys.length" class="empty-panel compact">
          <KeyRound class="size-5" />
          <p>尚未找到特殊信物。</p>
        </div>
      </div>

      <div class="bag-summary">
        <span class="bag-icon"><Sword class="size-5" /></span>
        <div class="min-w-0 flex-1">
          <small>未装备物品</small>
          <strong>{{ bagEquipmentCount }} 件</strong>
          <p>在「队伍 → 角色 → 装备」中更换。</p>
        </div>
        <ArrowRight class="size-4 text-white/30" />
      </div>

      <div class="target-vitals">
        <div class="flex items-center justify-between">
          <span>{{ CHARACTERS[target].name }}</span>
          <HeartPulse class="size-4 text-[#df8d96]" />
        </div>
        <Progress
          :value="state.party[target]!.hp"
          :max="effectiveHeroStats(state, target).hp"
          tone="hp"
        />
        <Progress
          :value="state.party[target]!.mp"
          :max="effectiveHeroStats(state, target).mp"
          tone="mp"
        />
        <div class="vital-values">
          <span>
            HP {{ state.party[target]!.hp }} /
            {{ effectiveHeroStats(state, target).hp }}
          </span>
          <span>
            MP {{ state.party[target]!.mp }} /
            {{ effectiveHeroStats(state, target).mp }}
          </span>
        </div>
      </div>
    </aside>
  </div>
</template>
