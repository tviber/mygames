<script setup lang="ts">
import { computed } from "vue";
import { cn } from "@/lib/utils";

const props = withDefaults(
  defineProps<{
    variant?: "primary" | "ghost" | "outline" | "danger" | "subtle";
    size?: "default" | "sm" | "lg" | "icon";
    type?: "button" | "submit" | "reset";
    class?: string;
  }>(),
  {
    variant: "outline",
    size: "default",
    type: "button",
  }
);

const variantClass = computed(
  () =>
    ({
      primary:
        "border-[#d8b879]/55 bg-[linear-gradient(180deg,#ead19b,#b98f54)] text-[#1d1209] shadow-[0_10px_30px_-12px_rgba(216,184,121,.55)] hover:brightness-110",
      ghost:
        "border-transparent bg-transparent text-[#c7b9a3] hover:border-white/8 hover:bg-white/[.04] hover:text-[#f1e7d5]",
      outline:
        "border-white/10 bg-white/[.035] text-[#e6d9c2] hover:border-[#d8b879]/35 hover:bg-white/[.065] hover:text-[#fff5e1]",
      danger:
        "border-[#b4475a]/45 bg-[#651d2b]/55 text-[#f5dddd] hover:border-[#df6b7b]/65 hover:bg-[#7a2434]/65",
      subtle:
        "border-transparent bg-white/[.035] text-[#c7b9a3] hover:bg-white/[.065] hover:text-[#f1e7d5]",
    })[props.variant]
);

const sizeClass = computed(
  () =>
    ({
      default: "h-10 px-4 text-[13px]",
      sm: "h-8 px-3 text-[12px]",
      lg: "h-12 px-6 text-[14px]",
      icon: "size-9 p-0",
    })[props.size]
);
</script>

<template>
  <button
    :type="type"
    :class="
      cn(
        'inline-flex shrink-0 items-center justify-center gap-2 rounded-[7px] border font-medium tracking-[.045em] transition-[color,background,border-color,transform,filter] duration-200 disabled:pointer-events-none disabled:opacity-40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#d8b879]/55 focus-visible:ring-offset-2 focus-visible:ring-offset-[#08070b] active:translate-y-px',
        variantClass,
        sizeClass,
        props.class
      )
    "
  >
    <slot />
  </button>
</template>
