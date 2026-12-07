<script setup lang="ts">
import { MapPin, Moon, Swords } from "@lucide/vue";
import { Button, Dialog, DialogShell } from "@/ui/components/ui";
import CrossSigil from "@/ui/components/CrossSigil.vue";
</script>

<template>
  <Dialog title="血之誓约未断" description="战斗失败" size="sm" persistent>
    <div class="battle-result-hero defeat">
      <div class="result-sigil moon"><CrossSigil /></div>
      <DialogShell
        kicker="THE BLOOD OATH REMAINS"
        title="血之誓约未断"
        description="圣血源会在黎明前重新燃起。没有付费复活，也不会失去金币与进度。"
        tone="danger"
        hide-close
      />
    </div>
    <div class="dialog-body">
      <div class="defeat-oath">
        <Moon class="size-5" />
        <p>再次挑战时，队伍将以完整状态开始。</p>
      </div>
      <div class="dialog-actions">
        <Button variant="primary" data-overlay-action="defeat-retry">
          <Swords class="size-4" /> 再战一次
        </Button>
        <Button variant="ghost" data-overlay-action="defeat-retreat">
          <MapPin class="size-4" /> 返回祈祷之地
        </Button>
      </div>
    </div>
  </Dialog>
</template>
