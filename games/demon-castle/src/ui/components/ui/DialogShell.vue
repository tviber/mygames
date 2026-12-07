<script setup lang="ts">
import { X } from "@lucide/vue";
import Button from "./Button.vue";
import { cn } from "@/lib/utils";

withDefaults(
  defineProps<{
    kicker: string;
    title: string;
    description?: string;
    tone?: "normal" | "danger" | "victory" | "sanctuary";
    hideClose?: boolean;
    headerClass?: string;
  }>(),
  {
    tone: "normal",
    hideClose: false,
  }
);

const toneClass = {
  normal: "text-[#d8b879]",
  danger: "text-[#df6b7b]",
  victory: "text-[#dfc58b]",
  sanctuary: "text-[#b9c7e3]",
};
</script>

<template>
  <header
    :class="
      cn(
        'dialog-shell-header relative flex shrink-0 items-start justify-between gap-4 border-b border-white/[.07] px-6 py-5 sm:px-7',
        headerClass
      )
    "
  >
    <div class="min-w-0">
      <p
        :class="
          cn(
            'mb-1.5 text-[10px] font-semibold uppercase tracking-[.24em]',
            toneClass[tone]
          )
        "
      >
        {{ kicker }}
      </p>
      <h2
        class="text-balance font-serif text-[clamp(1.45rem,2.6vw,2.15rem)] font-medium leading-tight tracking-[.045em] text-[#f1e7d5]"
      >
        {{ title }}
      </h2>
      <p v-if="description" class="mt-1.5 max-w-2xl text-pretty text-[12px] leading-relaxed text-[#a99b88]">
        {{ description }}
      </p>
    </div>
    <div class="flex shrink-0 items-center gap-2">
      <slot name="actions" />
      <Button
        v-if="!hideClose"
        variant="ghost"
        size="icon"
        data-overlay-action="close"
        aria-label="关闭"
        class="rounded-full border border-white/8"
      >
        <X class="size-4" />
      </Button>
    </div>
  </header>
</template>
