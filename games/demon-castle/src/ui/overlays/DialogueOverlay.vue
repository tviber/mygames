<script setup lang="ts">
import { computed } from "vue";
import { ArrowRight, Sparkles } from "@lucide/vue";
import { CUTSCENES } from "@/game/data";
import { portraitPath } from "@/ui/portraits";

const props = defineProps<{
  sceneId: string;
  lineIndex: number;
}>();

const scene = computed(() => CUTSCENES[props.sceneId]);
const line = computed(() => scene.value.lines[props.lineIndex]);
const portrait = computed(() => portraitPath(line.value?.portrait));
const narration = computed(
  () => line.value?.narration || !line.value?.speaker
);

const toneClass = computed(() => {
  const tone = line.value?.tone;
  if (tone === "danger") return "tone-danger";
  if (tone === "holy") return "tone-holy";
  if (tone === "soft") return "tone-soft";
  return "tone-normal";
});
</script>

<template>
  <section
    v-if="scene && line"
    class="cinematic-screen dialogue-screen"
    :class="toneClass"
    role="dialog"
    aria-modal="true"
    :aria-label="scene.title"
  >
    <div
      class="cinematic-bg dialogue-bg"
      :style="{
        backgroundImage: `url('${scene.background ?? '/assets/backdrops/key-art.webp'}')`,
      }"
    />
    <div class="cinematic-wash dialogue-wash" />
    <div class="cinematic-grain" />
    <div class="cinematic-vignette dialogue-vignette" />

    <header class="cinematic-header">
      <div class="story-chapter">
        <span>{{ scene.title }}</span>
        <small v-if="scene.subtitle">{{ scene.subtitle }}</small>
      </div>
      <button class="text-link" data-overlay-action="story-skip">
        跳过 <ArrowRight class="size-4" />
      </button>
    </header>

    <main class="story-stage" :class="{ narration }">
      <div
        v-if="!narration && portrait"
        class="story-portrait"
        :style="{ backgroundImage: `url('${portrait}')` }"
      >
        <div class="story-portrait-glow" />
      </div>

      <article class="story-dialogue" :class="{ narration }">
        <span class="dialogue-glyph"><Sparkles class="size-3.5" /></span>
        <p v-if="narration" class="speaker-name narration">旁 白</p>
        <p v-else class="speaker-name">{{ line.speaker }}</p>
        <p class="dialogue-text">{{ line.text }}</p>
        <footer class="dialogue-footer">
          <span>{{ lineIndex + 1 }} / {{ scene.lines.length }}</span>
          <button class="text-link" data-overlay-action="story-next">
            {{ lineIndex === scene.lines.length - 1 ? "合上这一页" : "继续" }}
            <ArrowRight class="size-4" />
          </button>
        </footer>
      </article>
    </main>

    <div class="cinematic-rule bottom" />
  </section>
</template>
