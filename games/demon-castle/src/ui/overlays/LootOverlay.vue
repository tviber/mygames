<script setup lang="ts">
import { PackageOpen, Sparkles } from "@lucide/vue";
import { Button, Dialog, DialogShell, ScrollArea } from "@/ui/components/ui";

defineProps<{ title: string; messages: string[] }>();
</script>

<template>
  <Dialog :title="title" description="房间搜寻结果" size="sm">
    <DialogShell
      :title="title"
      description="这些物品已经收入你的行囊。"
    >
      <template #actions>
        <span class="confirm-emblem">
          <PackageOpen class="size-4" />
        </span>
      </template>
    </DialogShell>
    <ScrollArea class="min-h-0 flex-1">
      <div class="dialog-body">
        <div v-if="messages.length" class="loot-rows">
          <div v-for="message in messages" :key="message">
            <Sparkles class="size-4" />
            <span>{{ message }}</span>
          </div>
        </div>
        <p v-else class="body-copy text-center">只有一层薄薄的灰尘。</p>
      </div>
    </ScrollArea>
    <footer class="dialog-footer">
      <Button variant="primary" data-overlay-action="close">
        <PackageOpen class="size-4" /> 收入行囊
      </Button>
    </footer>
  </Dialog>
</template>
