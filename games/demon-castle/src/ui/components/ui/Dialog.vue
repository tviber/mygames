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
  sm: "w-[min(30rem,calc(100vw-1.5rem))]",
  md: "w-[min(46rem,calc(100vw-1.5rem))]",
  lg: "w-[min(68rem,calc(100vw-2rem))]",
  xl: "w-[min(72rem,calc(100vw-2rem))]",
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
            'dialog-content fixed left-1/2 top-1/2 z-[101] flex max-h-[min(88dvh,54rem)] -translate-x-1/2 -translate-y-1/2 flex-col overflow-hidden rounded-2xl text-[#f1e7d5] outline-none backdrop-blur-2xl max-sm:bottom-0 max-sm:top-auto max-sm:max-h-[92dvh] max-sm:w-[calc(100vw-.75rem)] max-sm:translate-y-0 max-sm:rounded-b-none max-sm:rounded-t-[20px]',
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
