<script setup lang="ts">
import {
  ArrowRight,
  BookOpenText,
  LockKeyhole,
  Moon,
  Play,
  Sparkles,
  Volume2,
  VolumeX,
} from "@lucide/vue";
import CrossSigil from "@/ui/components/CrossSigil.vue";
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
          <strong>DEMON CASTLE</strong>
          <small>ANNO DOMINI 1779</small>
        </span>
      </div>
      <button
        type="button"
        class="glass-pill"
        data-action="title-audio"
        :aria-label="snapshot.titleSettings.music ? '关闭声音' : '开启声音'"
      >
        <component
          :is="snapshot.titleSettings.music ? Volume2 : VolumeX"
          class="size-4"
        />
        <span>{{
          snapshot.titleSettings.music ? "声音已开启" : "静默模式"
        }}</span>
      </button>
    </header>

    <main class="title-main">
      <div class="title-copy">
        <div class="eyebrow-line">
          <span />
          <p>A MODERN GOTHIC RPG TRIBUTE</p>
          <span />
        </div>

        <div class="title-lockup">
          <p class="title-prelude">恶 魔 城</p>
          <h1 id="game-title">血之召唤</h1>
          <div class="title-english">BLOOD <i>SUMMON</i></div>
        </div>

        <div class="title-sigil">
          <span />
          <CrossSigil />
          <span />
        </div>

        <p class="title-tagline">
          旧血会再次醒来。四名圣血源战士，
          <br class="hidden sm:block" />
          将被同一道召唤重新聚拢。
        </p>

        <nav class="title-actions" aria-label="主菜单">
          <button
            type="button"
            class="title-action title-action-primary"
            data-action="title-new"
          >
            <span class="title-action-index">I</span>
            <span class="title-action-copy">
              <strong>开始新的血契</strong>
              <small>NEW JOURNEY</small>
            </span>
            <ArrowRight class="size-4" />
          </button>
          <button
            type="button"
            class="title-action"
            data-action="title-continue"
            :disabled="!snapshot.saveAvailable"
          >
            <span class="title-action-index">II</span>
            <span class="title-action-copy">
              <strong>继续未完之旅</strong>
              <small>{{
                snapshot.saveAvailable ? "RESUME MEMORY" : "NO MEMORY RECORDED"
              }}</small>
            </span>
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
            <span class="title-action-index">III</span>
            <span class="title-action-copy">
              <strong>翻阅旅途卷轴</strong>
              <small>GUIDE &amp; CREDITS</small>
            </span>
            <BookOpenText class="size-4" />
          </button>
        </nav>
      </div>

      <aside class="title-aside">
        <div class="aside-rule" />
        <div class="aside-content">
          <span class="aside-kicker">THE CURSE AWAKENS</span>
          <p>当血月悬在塔尖，<br />没有谁能够独自离开。</p>
          <small><Moon class="size-3.5" /> 午夜 · 1779</small>
        </div>
      </aside>
    </main>

    <footer class="title-footer">
      <div class="title-meta">
        <span class="status-dot" />
        浏览器原生 RPG · 自动存档 · 桌面 / 平板 / 手机
      </div>
      <div class="title-stats">
        <span><Sparkles /> 探索</span>
        <i />
        <span>回合战斗</span>
        <i />
        <span>多角色编队</span>
        <i />
        <span>重新演绎</span>
      </div>
    </footer>
  </section>
</template>
