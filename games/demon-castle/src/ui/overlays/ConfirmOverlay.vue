<script setup lang="ts">
import { AlertTriangle, LogOut } from "@lucide/vue";
import { Button, Dialog, DialogShell } from "@/ui/components/ui";

defineProps<{ purpose: "overwrite" | "return-title" }>();
</script>

<template>
  <Dialog
    :title="purpose === 'overwrite' ? '抹去旧的血之记忆？' : '返回标题画面？'"
    size="sm"
  >
    <DialogShell
      kicker="MEMORY CHECKPOINT"
      :title="purpose === 'overwrite' ? '抹去旧的血之记忆？' : '返回标题画面？'"
      :tone="purpose === 'overwrite' ? 'danger' : 'normal'"
      hide-close
    >
      <template #actions>
        <span class="confirm-emblem">
          <AlertTriangle v-if="purpose === 'overwrite'" class="size-4" />
          <LogOut v-else class="size-4" />
        </span>
      </template>
    </DialogShell>
    <div class="dialog-body text-pretty">
      <p v-if="purpose === 'overwrite'" class="body-copy">
        新的血契会覆盖当前存档。已获得的角色、装备与旅途记录都将消失，且无法恢复。
      </p>
      <p v-else class="body-copy">
        当前进度会先写入血之记忆。之后可以从标题界面继续未完的旅途。
      </p>
      <div class="dialog-actions">
        <Button
          v-if="purpose === 'overwrite'"
          variant="ghost"
          data-overlay-action="close"
        >
          返回
        </Button>
        <Button
          v-else
          variant="ghost"
          data-overlay-action="return-title-no"
        >
          留在恶魔城
        </Button>
        <Button
          v-if="purpose === 'overwrite'"
          variant="danger"
          data-overlay-action="confirm-new"
        >
          开始新的血契
        </Button>
        <Button
          v-else
          variant="danger"
          data-overlay-action="return-title-yes"
        >
          保存并返回
        </Button>
      </div>
    </div>
  </Dialog>
</template>
