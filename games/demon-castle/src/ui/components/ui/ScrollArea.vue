<script setup lang="ts">
import {
  ScrollAreaCorner,
  ScrollAreaRoot,
  ScrollAreaScrollbar,
  ScrollAreaThumb,
  ScrollAreaViewport,
} from "reka-ui";
import { cn } from "@/lib/utils";

defineProps<{ class?: string }>();
</script>

<template>
  <ScrollAreaRoot :class="cn('scroll-area relative flex min-h-0 min-w-0 flex-col overflow-hidden', $props.class)">
    <ScrollAreaViewport class="min-h-0 w-full flex-1 rounded-[inherit] focus-visible:outline-none">
      <slot />
    </ScrollAreaViewport>
    <ScrollAreaScrollbar
      orientation="vertical"
      class="flex w-2 touch-none select-none p-[2px]"
    >
      <ScrollAreaThumb class="relative flex-1 rounded-full bg-[#d8b879]/28" />
    </ScrollAreaScrollbar>
    <ScrollAreaCorner />
  </ScrollAreaRoot>
</template>
