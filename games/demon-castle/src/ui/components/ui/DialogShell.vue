<script setup lang="ts">
import { X } from "@lucide/vue";
import Button from "./Button.vue";
import { cn } from "@/lib/utils";

withDefaults(
  defineProps<{
    kicker?: string;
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
        'dialog-shell-header relative flex shrink-0 items-start justify-between gap-4 px-6 py-5 sm:px-7',
        headerClass
      )
    "
  >
    <div class="min-w-0">
      <p
        v-if="kicker"
        :class="
          cn(
            'mb-1.5 text-[13px] font-bold tracking-[.04em]',
            toneClass[tone]
          )
        "
      >
        {{ kicker }}
      </p>
      <h2
        class="text-balance text-[clamp(1.75rem,2.7vw,2.3rem)] font-bold leading-tight tracking-[.035em] text-[#f6eddf]"
      >
        {{ title }}
      </h2>
      <p v-if="description" class="mt-2 max-w-2xl text-pretty text-[14px] font-medium leading-relaxed text-[#c4b5a0]">
        {{ description }}
      </p>
    </div>
    <div class="flex min-w-0 shrink-0 items-center gap-2">
      <slot name="actions" />
      <Button
        v-if="!hideClose"
        variant="ghost"
        size="icon"
        data-overlay-action="close"
        aria-label="关闭"
        class="rounded-full bg-white/[.045]"
      >
        <X class="size-4" />
      </Button>
    </div>
  </header>
</template>
