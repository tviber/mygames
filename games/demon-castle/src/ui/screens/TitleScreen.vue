<script setup lang="ts">
import {
  ArrowRight,
  BookOpenText,
  LockKeyhole,
  Play,
  RotateCcw,
  Volume2,
  VolumeX,
} from "@lucide/vue";
import GameCrest from "@/ui/components/GameCrest.vue";
import type { UiSnapshot } from "@/ui/store";

defineProps<{ snapshot: UiSnapshot }>();
</script>

<template>
  <section class="title-shell" aria-labelledby="game-title">
    <div class="title-art" aria-hidden="true" />
    <div class="title-wash" aria-hidden="true" />
    <div class="title-grain" aria-hidden="true" />
    <div class="title-vignette" aria-hidden="true" />

    <header class="title-topbar">
      <div class="brand-lockup">
        <span class="brand-crest">
          <GameCrest />
        </span>
        <span class="flex min-w-0 flex-col">
          <strong>恶魔城</strong>
          <small>公元 1779 年</small>
        </span>
      </div>
      <button
        type="button"
        class="title-audio"
        data-action="title-audio"
        :aria-label="snapshot.titleSettings.music ? '关闭声音' : '开启声音'"
      >
        <component
          :is="snapshot.titleSettings.music ? Volume2 : VolumeX"
          class="size-4"
        />
        <span>{{ snapshot.titleSettings.music ? "声音" : "静音" }}</span>
      </button>
    </header>

    <main class="title-main">
      <div class="title-copy">
        <div class="title-lockup">
          <p class="title-prelude">恶魔城</p>
          <h1 id="game-title">血之召唤</h1>
        </div>

        <p class="title-fact">公元1779年，恶魔城复活。</p>
        <span class="title-divider" aria-hidden="true" />

        <nav class="title-actions" aria-label="主菜单">
          <button
            type="button"
            class="title-action title-action-primary"
            data-action="title-new"
          >
            <Play class="size-5" />
            <span class="title-action-copy">开始游戏</span>
            <ArrowRight class="size-4" />
          </button>
          <button
            type="button"
            class="title-action"
            data-action="title-continue"
            :disabled="!snapshot.saveAvailable"
          >
            <RotateCcw class="size-5" />
            <span class="title-action-copy">继续游戏</span>
            <component
              :is="snapshot.saveAvailable ? Play : LockKeyhole"
              class="size-4"
            />
          </button>
          <button
            type="button"
            class="title-action"
            data-action="title-help"
          >
            <BookOpenText class="size-5" />
            <span class="title-action-copy">操作说明</span>
            <ArrowRight class="size-4" />
          </button>
        </nav>
      </div>
    </main>

    <footer class="title-footer">
      <p>© 2026 非商业同人作品。原作及相关权利归原权利人所有。</p>
    </footer>
  </section>
</template>
