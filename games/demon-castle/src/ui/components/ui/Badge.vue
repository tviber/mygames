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
  neutral: "bg-white/[.055] text-[#b5a792]",
  gold: "bg-[#d8b879]/12 text-[#e8d1a2]",
  blood: "bg-[#b4475a]/14 text-[#eda0ab]",
  good: "bg-[#91b986]/12 text-[#c2ddba]",
  ice: "bg-[#83c7e0]/12 text-[#c0e3ee]",
};
</script>

<template>
  <span
    :class="
      cn(
        'inline-flex min-h-7 max-w-full items-center gap-1.5 rounded-full px-3 py-1 text-[13px] font-semibold leading-tight tracking-[.03em]',
        tones[tone],
        $props.class
      )
    "
  >
    <slot />
  </span>
</template>
