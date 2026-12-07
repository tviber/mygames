<script setup lang="ts">
import { computed, ref, watch } from "vue";
import {
  Flame,
  FlaskConical,
  Gem,
  KeyRound,
  MoonStar,
  Shield,
  Sparkles,
  Swords,
} from "@lucide/vue";

export type ItemIconKind =
  | "item"
  | "mana"
  | "revive"
  | "key"
  | "treasure"
  | "weapon"
  | "armor"
  | "relic";

const props = withDefaults(
  defineProps<{
    kind?: ItemIconKind;
    id?: string;
    art?: string;
    size?: number;
  }>(),
  { kind: "item", size: 20 }
);

const failed = ref(false);
watch(
  () => props.art,
  () => {
    failed.value = false;
  }
);

const icon = computed(() => {
  if (props.kind === "mana") return MoonStar;
  if (props.kind === "revive") return Flame;
  if (props.kind === "key") return KeyRound;
  if (props.kind === "treasure") return Sparkles;
  if (props.kind === "weapon") return Swords;
  if (props.kind === "armor") return Shield;
  if (props.kind === "relic") return Gem;
  return FlaskConical;
});

const artPath = computed(
  () => props.art ?? (props.id ? `/assets/ui/items/${props.id}.svg` : undefined)
);
</script>

<template>
  <span class="item-icon-art">
    <img
      v-if="artPath && !failed"
      :src="artPath"
      alt=""
      loading="lazy"
      decoding="async"
      @error="failed = true"
    />
    <component
      :is="icon"
      v-if="!artPath || failed"
      :size="size"
      aria-hidden="true"
    />
  </span>
</template>
