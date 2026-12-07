<script setup lang="ts">
import { computed } from "vue";
import { ArrowRight } from "@lucide/vue";
import { INTRO_SLIDES } from "@/game/data";
import type { UiSnapshot } from "@/ui/store";
import { Button } from "@/ui/components/ui";

defineProps<{
  snapshot: UiSnapshot;
  slideIndex: number;
}>();

const slides = computed(() =>
  INTRO_SLIDES.filter(
    (slide) =>
      !/现代重制|付费|短信|浏览器|重新生成/.test(
        `${slide.kicker ?? ""} ${slide.text ?? ""}`
      )
  )
);
</script>

<template>
  <section class="cinematic-screen" role="dialog" aria-modal="true" aria-label="序章">
    <div
      class="cinematic-bg"
      :style="{ backgroundImage: `url('${slides[slideIndex].background}')` }"
    />
    <div class="cinematic-wash" />
    <div class="cinematic-grain" />
    <div class="cinematic-vignette" />

    <header class="cinematic-header">
      <span>序章</span>
      <button class="text-link" data-overlay-action="intro-skip">
        跳过序章 <ArrowRight class="size-4" />
      </button>
    </header>

    <div class="cinematic-rule top" />
    <main class="intro-copy">
      <p class="modal-eyebrow">{{ slides[slideIndex].kicker }}</p>
      <h2>{{ slides[slideIndex].title }}</h2>
      <p class="intro-body">{{ slides[slideIndex].text }}</p>
    </main>
    <div class="cinematic-rule bottom" />

    <footer class="intro-footer">
      <div class="intro-progress" aria-hidden="true">
        <i
          v-for="(_, index) in slides"
          :key="index"
          :class="{ active: index === slideIndex }"
        />
      </div>
      <span class="cinematic-counter">
        {{ String(slideIndex + 1).padStart(2, "0") }} /
        {{ String(slides.length).padStart(2, "0") }}
      </span>
      <Button
        variant="primary"
        size="lg"
        data-overlay-action="intro-next"
        class="min-w-40"
      >
        {{ slideIndex === slides.length - 1 ? "进入恶魔城" : "继续" }}
        <ArrowRight class="size-4" />
      </Button>
    </footer>
  </section>
</template>
