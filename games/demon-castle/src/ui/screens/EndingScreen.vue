<script setup lang="ts">
import { computed } from "vue";
import { ArrowLeft, Compass, Moon } from "@lucide/vue";
import { CHARACTERS, ENDING_LINES, ROOM_LIST } from "@/game/data";
import { formatPlayTime, partyHeroes } from "@/game/state";
import type { UiSnapshot } from "@/ui/store";
import CrossSigil from "@/ui/components/CrossSigil.vue";

const props = defineProps<{ snapshot: UiSnapshot }>();
const state = computed(() => props.snapshot.state!);
const members = computed(() => partyHeroes(state.value));
</script>

<template>
  <section class="ending-shell" aria-labelledby="ending-title">
    <div class="ending-backdrop" aria-hidden="true" />
    <div class="ending-wash" aria-hidden="true" />
    <div class="ending-grain" aria-hidden="true" />
    <div class="ending-vignette" aria-hidden="true" />
    <div class="ending-moon" aria-hidden="true" />

    <header class="ending-header">
      <span>DEMON CASTLE · BLOOD SUMMON</span>
      <span>FIN · 1779</span>
    </header>

    <main class="ending-main">
      <div class="ending-title-block">
        <p>THE FIRST CHAPTER ENDS</p>
        <h1 id="ending-title">血月将息</h1>
        <div class="title-sigil">
          <span />
          <CrossSigil />
          <span />
        </div>
      </div>

      <div class="ending-narrative">
        <p
          v-for="(line, index) in ENDING_LINES"
          :key="index"
          :class="line.speaker === '旁白' ? 'narration' : 'spoken'"
          :style="{ '--line-index': index }"
        >
          <strong v-if="line.speaker !== '旁白'">{{ line.speaker }}</strong>
          <span>{{ line.text }}</span>
        </p>
      </div>

      <div class="ending-stats">
        <div>
          <span>旅途时间</span>
          <strong>{{ formatPlayTime(state.playSeconds) }}</strong>
        </div>
        <div>
          <span>探索房间</span>
          <strong>{{ Object.keys(state.visited).length }} / {{ ROOM_LIST.length }}</strong>
        </div>
        <div>
          <span>旅途金币</span>
          <strong>{{ state.gold }} G</strong>
        </div>
        <div>
          <span>同行成员</span>
          <strong>{{ members.length }} / 6</strong>
        </div>
      </div>

      <div class="ending-roster">
        <div
          v-for="id in members"
          :key="id"
          class="ending-hero"
          :style="{ '--hero-color': CHARACTERS[id].color }"
        >
          <span><img :src="CHARACTERS[id].artwork" alt="" /></span>
          <strong>{{ CHARACTERS[id].name }}</strong>
          <small>Lv.{{ state.party[id]?.level ?? 1 }}</small>
        </div>
      </div>

      <div class="ending-actions">
        <button class="title-action title-action-primary" data-action="ending-explore">
          <Compass class="size-4" />
          <span class="title-action-copy">
            <strong>再次踏入恶魔城</strong>
            <small>CONTINUE EXPLORING</small>
          </span>
        </button>
        <button class="title-action" data-action="ending-title">
          <ArrowLeft class="size-4" />
          <span class="title-action-copy">
            <strong>回到标题</strong>
            <small>RETURN TO TITLE</small>
          </span>
          <Moon class="size-4" />
        </button>
      </div>

      <p class="ending-credits">
        致敬 2006 年 Java ME 手机游戏《恶魔城RPG · 血之召唤》的非商业同人重制。
        <span>全部正式画面使用重新生成的美术素材；原作及相关权利归原权利人所有。</span>
      </p>
    </main>
  </section>
</template>
