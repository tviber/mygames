<script setup lang="ts">
import { computed } from "vue";
import { uiStore } from "@/ui/store";
import OverlayHost from "@/ui/OverlayHost.vue";
import TitleScreen from "@/ui/screens/TitleScreen.vue";
import ExploreScreen from "@/ui/screens/ExploreScreen.vue";
import BattleScreen from "@/ui/screens/BattleScreen.vue";
import EndingScreen from "@/ui/screens/EndingScreen.vue";

const snapshot = computed(() => uiStore.value);
</script>

<template>
  <div
    id="game-root"
    class="game-root"
    :class="`screen-${snapshot.screen}`"
    :data-screen="snapshot.screen"
    :data-busy="snapshot.busy ? 'true' : 'false'"
  >
    <Transition name="screen-fade" mode="out-in">
      <TitleScreen
        v-if="snapshot.screen === 'title'"
        key="title"
        :snapshot="snapshot"
      />
      <ExploreScreen
        v-else-if="snapshot.screen === 'explore' && snapshot.state"
        key="explore"
        :snapshot="snapshot"
      />
      <BattleScreen
        v-else-if="snapshot.screen === 'battle' && snapshot.battle"
        key="battle"
        :snapshot="snapshot"
      />
      <EndingScreen
        v-else-if="snapshot.screen === 'ending' && snapshot.state"
        key="ending"
        :snapshot="snapshot"
      />
    </Transition>

    <OverlayHost :snapshot="snapshot" />
  </div>
</template>
