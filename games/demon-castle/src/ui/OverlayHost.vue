<script setup lang="ts">
import type { UiSnapshot } from "@/ui/store";
import IntroOverlay from "@/ui/overlays/IntroOverlay.vue";
import DialogueOverlay from "@/ui/overlays/DialogueOverlay.vue";
import ConfirmOverlay from "@/ui/overlays/ConfirmOverlay.vue";
import LootOverlay from "@/ui/overlays/LootOverlay.vue";
import ObjectiveOverlay from "@/ui/overlays/ObjectiveOverlay.vue";
import PrayerOverlay from "@/ui/overlays/PrayerOverlay.vue";
import ShopOverlay from "@/ui/overlays/ShopOverlay.vue";
import HelpOverlay from "@/ui/overlays/HelpOverlay.vue";
import RewardOverlay from "@/ui/overlays/RewardOverlay.vue";
import DefeatOverlay from "@/ui/overlays/DefeatOverlay.vue";
import MenuOverlay from "@/ui/overlays/MenuOverlay.vue";

defineProps<{ snapshot: UiSnapshot }>();
</script>

<template>
  <IntroOverlay
    v-if="snapshot.overlay.kind === 'intro'"
    :snapshot="snapshot"
    :slide-index="snapshot.overlay.slideIndex"
  />
  <DialogueOverlay
    v-else-if="snapshot.overlay.kind === 'dialogue'"
    :scene-id="snapshot.overlay.sceneId"
    :line-index="snapshot.overlay.lineIndex"
  />
  <ConfirmOverlay
    v-else-if="snapshot.overlay.kind === 'confirm'"
    :purpose="snapshot.overlay.purpose"
  />
  <LootOverlay
    v-else-if="snapshot.overlay.kind === 'loot'"
    :title="snapshot.overlay.title"
    :messages="snapshot.overlay.messages"
  />
  <ObjectiveOverlay
    v-else-if="snapshot.overlay.kind === 'objective'"
    :snapshot="snapshot"
  />
  <PrayerOverlay
    v-else-if="snapshot.overlay.kind === 'prayer'"
    :snapshot="snapshot"
  />
  <ShopOverlay
    v-else-if="snapshot.overlay.kind === 'shop'"
    :snapshot="snapshot"
  />
  <HelpOverlay v-else-if="snapshot.overlay.kind === 'help'" />
  <RewardOverlay
    v-else-if="snapshot.overlay.kind === 'reward'"
    :reward="snapshot.overlay.reward"
  />
  <DefeatOverlay v-else-if="snapshot.overlay.kind === 'defeat'" />
  <MenuOverlay
    v-else-if="snapshot.overlay.kind === 'menu'"
    :snapshot="snapshot"
  />
</template>
