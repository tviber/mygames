<script setup lang="ts">
import {
  DialogContent,
  DialogDescription,
  DialogOverlay,
  DialogPortal,
  DialogRoot,
  DialogTitle,
} from "reka-ui";
import { cn } from "@/lib/utils";
import { requestOverlayClose } from "@/ui/bridge";

type DialogSize = "sm" | "md" | "lg" | "xl";

const props = withDefaults(
  defineProps<{
    title: string;
    description?: string;
    size?: DialogSize;
    persistent?: boolean;
    class?: string;
  }>(),
  {
    size: "md",
    persistent: false,
  }
);

const sizeClass: Record<DialogSize, string> = {
  sm: "w-[min(29rem,calc(100vw-1.25rem))]",
  md: "w-[min(44rem,calc(100vw-1.25rem))]",
  lg: "w-[min(68rem,calc(100vw-1.5rem))]",
  xl: "w-[min(76rem,calc(100vw-1.75rem))]",
};

function handleOpenChange(open: boolean) {
  if (!open) requestOverlayClose();
}
</script>

<template>
  <DialogRoot :open="true" @update:open="handleOpenChange">
    <DialogPortal>
      <DialogOverlay
        class="dialog-overlay fixed inset-0 z-[100] bg-[#030305]/58 backdrop-blur-[7px]"
      />
      <DialogContent
        :class="
          cn(
            'dialog-content fixed left-1/2 top-1/2 z-[101] flex max-h-[min(89dvh,56rem)] -translate-x-1/2 -translate-y-1/2 flex-col overflow-hidden rounded-xl border border-[#d8b879]/18 bg-[#0c0a10]/82 text-[#f1e7d5] shadow-[0_40px_120px_-28px_rgba(0,0,0,.95),inset_0_1px_rgba(255,255,255,.05)] outline-none backdrop-blur-2xl max-sm:bottom-0 max-sm:top-auto max-sm:max-h-[93dvh] max-sm:w-[calc(100vw-.75rem)] max-sm:translate-y-0 max-sm:rounded-b-none max-sm:rounded-t-2xl',
            sizeClass[props.size],
            props.class
          )
        "
        @pointer-down-outside="
          props.persistent ? $event.preventDefault() : undefined
        "
        @escape-key-down="
          props.persistent ? $event.preventDefault() : undefined
        "
      >
        <DialogTitle class="sr-only">{{ title }}</DialogTitle>
        <DialogDescription class="sr-only">
          {{ description ?? title }}
        </DialogDescription>
        <slot />
      </DialogContent>
    </DialogPortal>
  </DialogRoot>
</template>
