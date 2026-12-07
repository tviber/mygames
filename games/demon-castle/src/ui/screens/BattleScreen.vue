<script setup lang="ts">
import { computed } from "vue";
import {
  ArrowLeft,
  ArrowRight,
  Crosshair,
  Crown,
  Flame,
  FlaskConical,
  Gem,
  Heart,
  MoonStar,
  ScrollText,
  Shield,
  ShieldCheck,
  Skull,
  Sparkles,
  Swords,
  WandSparkles,
  Wind,
  Zap,
} from "@lucide/vue";
import { CHARACTERS, ITEMS, SKILLS } from "@/game/data";
import type { BattleEngine } from "@/game/battle";
import type { UiSnapshot } from "@/ui/store";
import BattleUnitCard from "@/ui/components/BattleUnitCard.vue";
import CrossSigil from "@/ui/components/CrossSigil.vue";
import ItemIcon, { type ItemIconKind } from "@/ui/components/ItemIcon.vue";

const props = defineProps<{ snapshot: UiSnapshot }>();
const battle = computed(() => props.snapshot.battle as BattleEngine);
const actor = computed(() => {
  void props.snapshot.version;
  return battle.value.activeAlly;
});
const targetMode = computed(() => {
  void props.snapshot.version;
  return battle.value.phase === "choose" && battle.value.mode === "target";
});
const validTargets = computed(() => {
  void props.snapshot.version;
  return battle.value.allCombatants.filter((unit) =>
    battle.value.isTargetValid(unit.uid)
  );
});

function skillIcon(element: string) {
  if (element === "ice") return Sparkles;
  if (element === "fire") return Flame;
  if (element === "holy") return Gem;
  if (element === "dark") return MoonStar;
  if (element === "arcane") return Zap;
  return Swords;
}

function itemKind(id: string): ItemIconKind {
  const item = ITEMS[id];
  if (item?.use?.kind === "mana") return "mana";
  if (item?.use?.kind === "revive") return "revive";
  return "item";
}

const pendingLabel = computed(() => {
  void props.snapshot.version;
  const pending = battle.value.pendingAction;
  if (!pending) return "普通攻击";
  if (pending.type === "skill") return SKILLS[pending.id]?.name ?? "术式";
  if (pending.type === "item") return ITEMS[pending.id]?.name ?? "道具";
  return "普通攻击";
});

function orderArt(uid: string): string | undefined {
  const unit = battle.value.combatantByUid(uid);
  if (!unit) return undefined;
  return unit.kind === "ally"
    ? CHARACTERS[unit.characterId].artwork
    : unit.artwork;
}
</script>

<template>
  <section class="battle-shell" :class="{ 'boss-battle': battle.boss }">
    <div
      class="battle-backdrop"
      :style="{ backgroundImage: `url('${battle.encounter.bg}')` }"
    />
    <div class="battle-wash" />
    <div class="battle-grain" />
    <div class="battle-vignette" />

    <header class="battle-topbar">
      <div class="battle-heading">
        <span>{{ battle.boss ? "首领战" : "遭遇战" }} · 第 {{ battle.round || 1 }} 回合</span>
        <h1>{{ battle.encounter.name }}</h1>
        <p>{{ battle.encounter.subtitle }}</p>
      </div>
      <div class="battle-tools">
        <button
          class="battle-tool"
          :class="{ active: battle.auto }"
          data-action="battle-auto"
          :aria-pressed="battle.auto"
        >
          <WandSparkles class="size-4" />
          <span>AUTO {{ battle.auto ? "ON" : "OFF" }}</span>
        </button>
        <button
          class="battle-tool"
          :class="{ active: battle.logsExpanded }"
          data-action="battle-logs"
        >
          <ScrollText class="size-4" />
          <span>战报</span>
        </button>
      </div>
    </header>

    <div class="battle-order-strip">
      <span class="order-label">行动顺序</span>
      <div class="order-tokens">
        <span
          v-for="uid in battle.orderUids"
          :key="uid"
          class="order-token"
          :class="{
            enemy: battle.combatantByUid(uid)?.kind === 'enemy',
            current: uid === battle.activeUid,
            dead: (battle.combatantByUid(uid)?.hp ?? 0) <= 0,
          }"
          :title="battle.combatantByUid(uid)?.name"
        >
          <img
            v-if="orderArt(uid)"
            :src="orderArt(uid)"
            alt=""
            draggable="false"
          />
          <Skull v-else class="size-3" />
        </span>
      </div>
      <span class="order-phase">
        <template v-if="battle.phase === 'choose'">轮到我方</template>
        <template v-else-if="battle.phase === 'victory'">战斗胜利</template>
        <template v-else-if="battle.phase === 'defeat'">全队倒下</template>
        <template v-else>行动中</template>
      </span>
    </div>

    <main class="battle-field">
      <section class="battle-side enemy-side">
        <div class="side-label">
          <strong>{{ battle.boss ? "强敌" : "敌人" }}</strong>
        </div>
        <div class="battle-team">
          <BattleUnitCard
            v-for="(enemy, index) in battle.enemies"
            :key="enemy.uid"
            :unit="enemy"
            :battle="battle"
            :index="index"
            :version="snapshot.version"
          />
        </div>
      </section>

      <div class="versus-mark" aria-hidden="true">
        <span />
        <CrossSigil />
        <span />
      </div>

      <section class="battle-side ally-side">
        <div class="side-label">
          <strong>圣血源</strong>
        </div>
        <div class="battle-team">
          <BattleUnitCard
            v-for="(ally, index) in battle.allies"
            :key="ally.uid"
            :unit="ally"
            :battle="battle"
            :index="index"
            :version="snapshot.version"
          />
        </div>
      </section>

      <div v-if="battle.effect" class="battle-effect">
        <span>{{ battle.effect.label }}</span>
      </div>

      <div v-if="targetMode" class="target-banner">
        <Crosshair class="size-4" />
        选择目标
        <button class="text-link" data-action="battle-back">取消</button>
      </div>

      <aside class="battle-log" :class="{ expanded: battle.logsExpanded }">
        <header>
          <span>战斗记录</span>
          <button class="text-link" data-action="battle-logs">
            {{ battle.logsExpanded ? "收起" : "展开" }}
          </button>
        </header>
        <div class="battle-log-scroll">
          <p
            v-for="entry in battle.logsToShow"
            :key="entry.id"
            :class="`log-${entry.tone ?? 'normal'}`"
          >
            {{ entry.text }}
          </p>
        </div>
      </aside>
    </main>

    <section class="battle-command-dock">
      <div class="command-panel">
        <template v-if="battle.phase === 'choose' && actor">
          <template v-if="battle.mode === 'root'">
            <div class="command-root-head">
              <span class="actor-avatar">
                <img :src="CHARACTERS[actor.characterId].artwork" alt="" />
              </span>
              <div>
                <strong>{{ actor.name }}</strong>
                <small>
                  {{ CHARACTERS[actor.characterId].title }} · Lv.{{ actor.level }}
                </small>
              </div>
            </div>
            <div class="command-grid">
              <button class="combat-command primary" data-action="battle-attack">
                <Swords class="size-5" />
                <span>攻击</span>
              </button>
              <button class="combat-command" data-action="battle-skills">
                <WandSparkles class="size-5" />
                <span>术式</span>
              </button>
              <button class="combat-command" data-action="battle-items">
                <FlaskConical class="size-5" />
                <span>道具</span>
              </button>
              <button class="combat-command" data-action="battle-defend">
                <ShieldCheck class="size-5" />
                <span>防御</span>
              </button>
              <button
                class="combat-command subtle"
                data-action="battle-flee"
                :disabled="battle.boss"
              >
                <Wind class="size-5" />
                <span>{{ battle.boss ? "不可撤退" : "撤退" }}</span>
              </button>
            </div>
          </template>

          <template v-else-if="battle.mode === 'skills'">
            <div class="command-subhead">
              <button class="back-link" data-action="battle-back">
                <ArrowLeft class="size-4" /> 返回
              </button>
              <div>
                <span>血源术式</span>
                <small>{{ actor.name }} · 魔力 {{ actor.mp }} / {{ actor.maxMp }}</small>
              </div>
            </div>
            <div class="choice-grid">
              <button
                v-for="skill in battle.actorSkills"
                :key="skill.id"
                class="choice-card"
                :class="{ disabled: skill.mp > actor.mp }"
                data-action="battle-skill"
                :data-id="skill.id"
                :disabled="skill.mp > actor.mp"
              >
                <span class="choice-icon">
                  <component :is="skillIcon(skill.element)" class="size-4" />
                </span>
                <span class="min-w-0 flex-1">
                  <strong>{{ skill.name }} <em>{{ skill.mp }} 魔力</em></strong>
                  <small>{{ skill.description }}</small>
                </span>
                <ArrowRight class="size-4" />
              </button>
            </div>
          </template>

          <template v-else-if="battle.mode === 'items'">
            <div class="command-subhead">
              <button class="back-link" data-action="battle-back">
                <ArrowLeft class="size-4" /> 返回
              </button>
              <div><span>道具</span><small>战斗道具</small></div>
            </div>
            <div class="choice-grid">
              <button
                v-for="{ item, count } in battle.actorItems"
                :key="item.id"
                class="choice-card"
                data-action="battle-item"
                :data-id="item.id"
              >
                <span class="choice-icon">
                  <ItemIcon :id="item.id" :kind="itemKind(item.id)" :size="18" />
                </span>
                <span class="min-w-0 flex-1">
                  <strong>{{ item.name }} <em>×{{ count }}</em></strong>
                  <small>{{ item.description }}</small>
                </span>
                <ArrowRight class="size-4" />
              </button>
              <p v-if="!battle.actorItems.length" class="empty-command">
                行囊里没有可在战斗中使用的道具。
              </p>
            </div>
          </template>

          <template v-else-if="battle.mode === 'target'">
            <div class="command-subhead">
              <button class="back-link" data-action="battle-back">
                <ArrowLeft class="size-4" /> 返回
              </button>
              <div>
                <span>选择目标</span>
                <small>{{ pendingLabel }}</small>
              </div>
            </div>
            <div class="target-choice-grid">
              <button
                v-for="target in validTargets"
                :key="target.uid"
                class="target-choice"
                data-action="battle-target"
                :data-uid="target.uid"
              >
                <span>
                  <Skull v-if="target.kind === 'enemy'" class="size-4" />
                  <Heart v-else class="size-4" />
                </span>
                <span class="min-w-0 flex-1 text-left">
                  <strong>{{ target.name }}</strong>
                  <small>{{ target.hp }} / {{ target.maxHp }} HP</small>
                </span>
                <ArrowRight class="size-4" />
              </button>
            </div>
          </template>
        </template>

        <template v-else-if="battle.phase === 'victory'">
          <div class="command-waiting victory">
            <Crown class="size-5" />
            <div><strong>战斗胜利</strong></div>
          </div>
        </template>
        <template v-else-if="battle.phase === 'defeat'">
          <div class="command-waiting defeat">
            <MoonStar class="size-5" />
            <div><strong>圣血源熄灭</strong></div>
          </div>
        </template>
        <template v-else-if="battle.phase === 'fled'">
          <div class="command-waiting">
            <Wind class="size-5" />
            <div><strong>脱离战斗</strong></div>
          </div>
        </template>
        <template v-else>
          <div class="command-waiting">
            <span class="pulse-dot" />
            <div>
              <strong>{{
                battle.activeCombatant?.kind === "enemy"
                  ? "敌方行动"
                  : "行动流转中"
              }}</strong>
            </div>
          </div>
        </template>
      </div>
    </section>
  </section>
</template>
