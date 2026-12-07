<script setup lang="ts">
import { computed } from "vue";
import { ArrowRight, Coins, PackageOpen, Sparkles } from "@lucide/vue";
import { CHARACTERS, ITEMS } from "@/game/data";
import type { BattleReward } from "@/game/types";
import {
  Badge,
  Button,
  Dialog,
  DialogShell,
  ScrollArea,
} from "@/ui/components/ui";
import CrossSigil from "@/ui/components/CrossSigil.vue";

const props = defineProps<{ reward?: BattleReward }>();
const levelUps = computed(() => props.reward?.levels ?? []);
</script>

<template>
  <Dialog title="战斗胜利" description="战斗结算" size="sm" persistent>
    <div class="battle-result-hero">
      <div class="result-sigil"><CrossSigil /></div>
      <DialogShell
        kicker="VICTORY · BLOOD MOON RECEDES"
        title="战斗胜利"
        description="浓雾暂时退去，前路重新显现。"
        tone="victory"
        hide-close
      />
    </div>
    <ScrollArea class="min-h-0 flex-1">
      <div class="dialog-body">
        <template v-if="reward">
          <div class="reward-grid">
            <div>
              <span>经验</span>
              <strong>{{ reward.xp }}</strong>
              <small>XP</small>
            </div>
            <div>
              <span>金币</span>
              <strong>{{ reward.gold }}</strong>
              <small>G</small>
            </div>
          </div>

          <div v-if="levelUps.length" class="reward-block">
            <span class="block-label">LEVEL UP</span>
            <div class="reward-chips">
              <Badge v-for="entry in levelUps" :key="entry.hero" tone="good">
                <Sparkles class="size-3" />
                {{ CHARACTERS[entry.hero].name }} 达到 Lv.{{ entry.level }}
              </Badge>
            </div>
          </div>

          <div class="reward-block">
            <span class="block-label">SPOILS</span>
            <div class="reward-chips">
              <Badge
                v-for="([id, count], index) in Object.entries(reward.items)"
                :key="`${id}-${index}`"
                tone="gold"
              >
                <PackageOpen class="size-3" />
                {{ ITEMS[id]?.name ?? id }} ×{{ count }}
              </Badge>
              <Badge v-if="!Object.keys(reward.items).length" tone="neutral">
                敌人没有留下可用的战利品
              </Badge>
            </div>
          </div>
        </template>
        <p v-else class="body-copy">浓雾散去，前路重新显现。</p>
      </div>
    </ScrollArea>
    <footer class="dialog-footer">
      <Button variant="primary" class="w-full" data-overlay-action="victory-continue">
        继续深入 <ArrowRight class="size-4" />
      </Button>
    </footer>
  </Dialog>
</template>
