<script setup lang="ts">
import { computed } from "vue";
import { CHARACTERS } from "@/game/data";
import type { BattleEngine } from "@/game/battle";
import type { Combatant } from "@/game/types";
import { Progress } from "@/ui/components/ui";

const props = defineProps<{
  unit: Combatant;
  battle: BattleEngine;
  index?: number;
  version: number;
}>();

const isAlly = computed(() => props.unit.kind === "ally");
const targetable = computed(() => {
  void props.version;
  return (
    props.battle.mode === "target" &&
    props.battle.isTargetValid(props.unit.uid)
  );
});
const isHit = computed(() => {
  void props.version;
  return Boolean(props.battle.effect?.targetUids.includes(props.unit.uid));
});
const hit = computed(() => {
  void props.version;
  return props.battle.lastHits.find((entry) => entry.uid === props.unit.uid);
});
const color = computed(() =>
  props.unit.kind === "ally"
    ? CHARACTERS[props.unit.characterId].color
    : "#b4475a"
);
const artwork = computed(() =>
  props.unit.kind === "ally"
    ? CHARACTERS[props.unit.characterId].artwork
    : props.unit.artwork
);
const boss = computed(() => props.unit.kind === "enemy" && props.unit.boss);
</script>

<template>
  <article
    class="battle-unit-card"
    :class="{
      enemy: !isAlly,
      boss,
      dead: unit.hp <= 0,
      active: unit.uid === battle.activeUid,
      targetable,
      hit: isHit,
    }"
    :style="{
      '--unit-color': color,
      '--unit-index': index ?? 0,
    }"
  >
    <div class="status-strip">
      <span
        v-for="status in unit.statuses"
        :key="status.id"
        class="status-pill"
        :title="battle.statusInfo(status.id).description"
      >
        {{ battle.statusInfo(status.id).short }}
        <i>{{ status.turns }}</i>
      </span>
    </div>

    <button
      class="unit-stage"
      :data-action="targetable ? 'battle-target' : undefined"
      :data-uid="targetable ? unit.uid : undefined"
      :tabindex="targetable ? 0 : -1"
      :aria-label="targetable ? `选择目标：${unit.name}` : unit.name"
    >
      <span class="unit-orbit" />
      <img
        :src="artwork"
        :alt="unit.name"
        draggable="false"
        class="unit-art"
      />
      <span class="unit-shadow" />
      <span v-if="hit" class="hit-float" :class="hit.kind">
        {{ hit.kind === "heal" ? "+" : hit.kind === "crit" ? "!" : "-" }}{{
          hit.amount
        }}
        <small v-if="hit.text">{{ hit.text }}</small>
      </span>
      <span v-if="targetable" class="target-ring" />
    </button>

    <div class="unit-card-data">
      <div class="unit-name-row">
        <strong>{{ unit.name }}</strong>
        <small v-if="unit.kind === 'ally'">Lv.{{ unit.level }}</small>
        <small v-else-if="unit.boss" class="boss-label">首领</small>
        <small v-else>Lv.? </small>
      </div>
      <div class="unit-vitals">
        <Progress :value="unit.hp" :max="unit.maxHp" tone="hp" />
        <Progress
          v-if="unit.kind === 'ally'"
          :value="unit.mp"
          :max="unit.maxMp"
          tone="mp"
        />
      </div>
      <div class="unit-values">
        <span>HP {{ unit.hp }} / {{ unit.maxHp }}</span>
        <span v-if="unit.kind === 'ally'">MP {{ unit.mp }} / {{ unit.maxMp }}</span>
      </div>
    </div>
  </article>
</template>
