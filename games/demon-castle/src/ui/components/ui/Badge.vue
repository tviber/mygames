<script setup lang="ts">
import { cn } from "@/lib/utils";

withDefaults(
  defineProps<{
    tone?: "neutral" | "gold" | "blood" | "good" | "ice";
    class?: string;
  }>(),
  { tone: "neutral" }
);

const tones = {
  neutral: "border-white/8 bg-white/[.035] text-[#a99b88]",
  gold: "border-[#d8b879]/22 bg-[#d8b879]/8 text-[#e3ca95]",
  blood: "border-[#b4475a]/28 bg-[#b4475a]/10 text-[#e996a2]",
  good: "border-[#91b986]/25 bg-[#91b986]/8 text-[#b9d7b2]",
  ice: "border-[#83c7e0]/22 bg-[#83c7e0]/8 text-[#b7deea]",
};
</script>

<template>
  <span
    :class="
      cn(
        'inline-flex items-center gap-1.5 rounded-full border px-2.5 py-1 text-[10px] font-medium tracking-[.08em]',
        tones[tone],
        $props.class
      )
    "
  >
    <slot />
  </span>
</template>
