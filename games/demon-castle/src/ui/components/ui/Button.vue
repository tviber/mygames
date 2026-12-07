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
        "bg-[linear-gradient(180deg,#ecd5a4,#b98f54)] text-[#1d1209] shadow-[0_12px_30px_-14px_rgba(216,184,121,.68),inset_0_1px_0_rgba(255,255,255,.38)] hover:brightness-108",
      ghost:
        "bg-transparent text-[#c7b9a3] hover:bg-white/[.055] hover:text-[#f1e7d5]",
      outline:
        "bg-white/[.055] text-[#e6d9c2] shadow-[inset_0_1px_0_rgba(255,255,255,.035)] hover:bg-white/[.085] hover:text-[#fff5e1]",
      danger:
        "bg-[#6b202e]/72 text-[#f7e5e5] shadow-[inset_0_1px_0_rgba(255,255,255,.06)] hover:bg-[#7d2738]/82",
      subtle:
        "bg-white/[.045] text-[#c7b9a3] hover:bg-white/[.075] hover:text-[#f1e7d5]",
    })[props.variant]
);

const sizeClass = computed(
  () =>
    ({
      default: "h-11 px-4 text-[14px]",
      sm: "h-11 px-3 text-[14px]",
      lg: "h-12 px-6 text-[15px]",
      icon: "size-11 p-0",
    })[props.size]
);
</script>

<template>
  <button
    :type="type"
    :class="
      cn(
        'inline-flex shrink-0 touch-manipulation items-center justify-center gap-2 rounded-[14px] font-bold tracking-[.03em] transition-[color,background,box-shadow,transform,filter] duration-200 disabled:pointer-events-none disabled:opacity-40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#d8b879]/55 focus-visible:ring-offset-2 focus-visible:ring-offset-[#08070b] active:translate-y-px',
        variantClass,
        sizeClass,
        props.class
      )
    "
  >
    <slot />
  </button>
</template>
