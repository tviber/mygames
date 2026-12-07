<script setup lang="ts">
import { MapPin, Swords } from "@lucide/vue";
import { Button, Dialog, DialogShell } from "@/ui/components/ui";
import CrossSigil from "@/ui/components/CrossSigil.vue";
</script>

<template>
  <Dialog title="战斗失败" description="全队倒下" size="sm" persistent>
    <div class="battle-result-hero defeat">
      <div class="result-sigil moon"><CrossSigil /></div>
      <DialogShell
        title="战斗失败"
        description="全队倒下。可以重新挑战或返回祈祷室。"
        tone="danger"
        hide-close
      />
    </div>
    <div class="dialog-body">
      <div class="dialog-actions">
        <Button variant="primary" data-overlay-action="defeat-retry">
          <Swords class="size-4" /> 重新挑战
        </Button>
        <Button variant="ghost" data-overlay-action="defeat-retreat">
          <MapPin class="size-4" /> 返回祈祷室
        </Button>
      </div>
    </div>
  </Dialog>
</template>
