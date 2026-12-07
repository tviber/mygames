<script setup lang="ts">
import { cn } from "@/lib/utils";

withDefaults(
  defineProps<{
    value: number;
    max?: number;
    tone?: "hp" | "mp" | "xp" | "danger";
    class?: string;
  }>(),
  { max: 100, tone: "hp" }
);

const tones = {
  hp: "from-[#b4475a] to-[#e47a83]",
  mp: "from-[#526d9c] to-[#89b8dc]",
  xp: "from-[#aa874f] to-[#e1c280]",
  danger: "from-[#8f2535] to-[#d65365]",
};
</script>

<template>
  <div :class="cn('h-1.5 overflow-hidden rounded-full bg-white/[.06]', $props.class)">
    <i
      :class="cn('block h-full rounded-full bg-gradient-to-r transition-[width] duration-300', tones[tone])"
      :style="{ width: `${Math.max(0, Math.min(100, (value / Math.max(1, max)) * 100))}%` }"
    />
  </div>
</template>
