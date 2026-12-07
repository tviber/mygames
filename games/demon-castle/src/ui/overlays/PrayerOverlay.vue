<script setup lang="ts">
import { computed } from "vue";
import {
  ArrowRight,
  Check,
  Flame,
  LockKeyhole,
  MapPin,
  MoonStar,
  Sparkles,
} from "@lucide/vue";
import { AREAS, PRAYER_ROOMS, ROOMS } from "@/game/data";
import type { UiSnapshot } from "@/ui/store";
import { Badge, Button, Dialog, DialogShell, ScrollArea } from "@/ui/components/ui";
import CrossSigil from "@/ui/components/CrossSigil.vue";

const props = defineProps<{ snapshot: UiSnapshot }>();
const state = computed(() => props.snapshot.state!);
const current = computed(() => ROOMS[state.value.currentRoom]);
</script>

<template>
  <Dialog
    :title="`${current.name}的烛火`"
    description="休息与快速旅行"
    size="lg"
  >
    <DialogShell
      kicker="SANCTUARY · SAFE PASSAGE"
      :title="`${current.name}的烛火`"
      description="烛火不会替你抹去伤痛，但它会为下一次启程留一盏灯。"
      tone="sanctuary"
    >
      <template #actions>
        <Badge tone="ice"><MoonStar class="size-3" /> SAFE</Badge>
      </template>
    </DialogShell>

    <ScrollArea class="min-h-0 flex-1">
      <div class="dialog-body space-y-7">
        <div class="sanctuary-card">
          <div class="sanctuary-sigil"><CrossSigil /></div>
          <div class="min-w-0 flex-1">
            <span class="modal-eyebrow text-[#b9c7e3]">REST &amp; RESTORE</span>
            <h3>让圣血源重新燃起</h3>
            <p>恢复全队生命与魔力，解除负面状态并自动保存。</p>
          </div>
          <Button variant="primary" data-overlay-action="prayer-rest">
            <Sparkles class="size-4" /> 休息并保存
          </Button>
        </div>

        <section>
          <div class="section-heading">
            <div>
              <span>已点燃的祈祷之地</span>
              <small>FREE FAST TRAVEL</small>
            </div>
            <span class="section-note">不会触发随机遭遇</span>
          </div>
          <div class="travel-list">
            <button
              v-for="roomId in PRAYER_ROOMS"
              :key="roomId"
              class="travel-row"
              :class="{
                current: roomId === current.id,
                locked: !state.visited[roomId],
              }"
              data-overlay-action="prayer-travel"
              :data-id="roomId"
              :disabled="!state.visited[roomId] || roomId === current.id"
            >
              <span class="travel-glyph">
                <MapPin v-if="roomId === current.id" class="size-4" />
                <Flame v-else-if="state.visited[roomId]" class="size-4" />
                <LockKeyhole v-else class="size-4" />
              </span>
              <span class="min-w-0 flex-1 text-left">
                <strong>{{ ROOMS[roomId].name }}</strong>
                <small>
                  {{
                    roomId === current.id
                      ? "当前所在"
                      : state.visited[roomId]
                        ? AREAS[ROOMS[roomId].area].name
                        : "尚未抵达"
                  }}
                </small>
              </span>
              <Check v-if="roomId === current.id" class="size-4 text-[#9fc492]" />
              <ArrowRight v-else-if="state.visited[roomId]" class="size-4" />
            </button>
          </div>
        </section>
      </div>
    </ScrollArea>

    <footer class="dialog-footer">
      <Button variant="ghost" data-overlay-action="close">继续赶路</Button>
    </footer>
  </Dialog>
</template>
