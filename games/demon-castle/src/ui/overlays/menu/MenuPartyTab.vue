<script setup lang="ts">
import { computed } from "vue";
import {
  ArrowLeft,
  ArrowRight,
  Check,
  Flame,
  Gem,
  Shield,
  Sparkles,
  Swords,
} from "@lucide/vue";
import {
  CHARACTERS,
  EQUIPMENT,
  SKILLS,
  xpForNextLevel,
} from "@/game/data";
import {
  effectiveHeroStats,
  equipmentForSlot,
  partyHeroes,
} from "@/game/state";
import type { CharacterId } from "@/game/types";
import type { UiSnapshot } from "@/ui/store";
import { Badge, Button, Progress } from "@/ui/components/ui";

const props = defineProps<{ snapshot: UiSnapshot }>();
const state = computed(() => props.snapshot.state!);
const party = computed(() => partyHeroes(state.value));
const selected = computed(() => {
  const id =
    props.snapshot.menuHero && state.value.party[props.snapshot.menuHero]
      ? props.snapshot.menuHero
      : party.value[0];
  return id as CharacterId;
});
const def = computed(() => CHARACTERS[selected.value]);
const hero = computed(() => state.value.party[selected.value]!);
const stats = computed(() => effectiveHeroStats(state.value, selected.value));
const active = computed(() => state.value.activeParty.includes(selected.value));
const nextXp = computed(() =>
  hero.value.level >= 20 ? 0 : xpForNextLevel(hero.value.level)
);
const xpPct = computed(() =>
  hero.value.level >= 20
    ? 100
    : Math.round((hero.value.xp / Math.max(1, nextXp.value)) * 100)
);
const equipSlot = computed(() => props.snapshot.menuEquipSlot);
const equipmentOptions = computed(() =>
  equipSlot.value
    ? equipmentForSlot(state.value, selected.value, equipSlot.value)
    : []
);
const currentEquipment = computed(() => {
  const id = equipSlot.value
    ? hero.value.equipment[equipSlot.value]
    : undefined;
  return id ? EQUIPMENT[id] : undefined;
});
const slots = [
  { id: "weapon", label: "武器", icon: Swords },
  { id: "armor", label: "护甲", icon: Shield },
  { id: "relic", label: "圣遗物", icon: Sparkles },
] as const;

const statNames: Record<string, string> = {
  hp: "生命",
  mp: "魔力",
  atk: "攻击",
  def: "防御",
  mag: "魔力强度",
  spd: "速度",
  luck: "幸运",
};

function bonusSummary(bonus: Record<string, number | undefined>) {
  return Object.entries(bonus)
    .filter(([, value]) => typeof value === "number")
    .map(([key, value]) => `${statNames[key] ?? key} +${value}`)
    .join(" · ");
}

function skillIcon(element: string) {
  if (element === "ice") return Sparkles;
  if (element === "fire") return Flame;
  if (element === "holy") return Gem;
  return Swords;
}
</script>

<template>
  <div class="party-layout">
    <aside class="roster-column">
      <div class="section-heading">
        <div><span>圣血源名录</span><small>MEMBERS {{ party.length }}/6</small></div>
        <span class="hidden text-[10px] text-white/30 sm:inline">最多 3 人上阵</span>
      </div>
      <div class="roster-list">
        <button
          v-for="id in party"
          :key="id"
          class="roster-card"
          :class="{
            selected: id === selected,
            active: state.activeParty.includes(id),
          }"
          data-overlay-action="menu-hero"
          :data-id="id"
        >
          <span class="roster-avatar">
            <img :src="CHARACTERS[id].artwork" alt="" />
          </span>
          <span class="min-w-0 flex-1 text-left">
            <span class="flex items-baseline justify-between gap-2">
              <strong>{{ CHARACTERS[id].name }}</strong>
              <small>Lv.{{ state.party[id]!.level }}</small>
            </span>
            <span class="roster-role">{{ CHARACTERS[id].role }}</span>
            <Progress
              :value="
                (state.party[id]!.hp /
                  Math.max(1, effectiveHeroStats(state, id).hp)) *
                100
              "
              tone="hp"
              class="mt-2"
            />
          </span>
          <span v-if="state.activeParty.includes(id)" class="active-check">
            <Check class="size-3" />
          </span>
        </button>
      </div>
      <p class="roster-note">
        <Sparkles class="size-3.5" />
        上阵角色参与战斗；后备成员同样获得经验。
      </p>
    </aside>

    <section class="hero-detail">
      <template v-if="!equipSlot">
        <div class="hero-summary">
          <div class="hero-art" :style="{ '--hero-color': def.color }">
            <img :src="def.artwork" :alt="def.name" />
          </div>
          <div class="min-w-0 flex-1">
            <div class="flex flex-wrap items-start justify-between gap-3">
              <div>
                <p class="modal-eyebrow">{{ def.english }}</p>
                <h3>{{ def.name }}</h3>
                <p class="hero-subtitle">{{ def.title }} · {{ def.role }}</p>
              </div>
              <Badge :tone="active ? 'good' : 'neutral'">
                {{ active ? "当前上阵" : "后备待命" }}
              </Badge>
            </div>
            <p class="hero-description">{{ def.description }}</p>
            <div class="flex flex-wrap items-center gap-2">
              <Badge tone="gold">
                <Sparkles class="size-3" /> 圣血源：{{ def.bloodSource }}
              </Badge>
              <Button
                :variant="active ? 'ghost' : 'primary'"
                size="sm"
                data-overlay-action="menu-toggle-active"
                :data-id="def.id"
                :disabled="!active && state.activeParty.length >= 3"
              >
                {{ active ? "移出上阵队伍" : "加入上阵队伍" }}
              </Button>
            </div>
          </div>
        </div>

        <div class="level-strip">
          <div class="flex items-baseline justify-between gap-3">
            <strong>Lv.{{ hero.level }}</strong>
            <span>{{ hero.xp }} / {{ hero.level >= 20 ? "MAX" : nextXp }} XP</span>
          </div>
          <Progress :value="xpPct" tone="xp" />
        </div>

        <div class="stat-grid">
          <div class="stat-tile">
            <span>生命</span><strong>{{ stats.hp }}</strong>
            <small>{{ hero.hp }} / {{ stats.hp }}</small>
          </div>
          <div class="stat-tile">
            <span>魔力</span><strong>{{ stats.mp }}</strong>
            <small>{{ hero.mp }} / {{ stats.mp }}</small>
          </div>
          <div class="stat-tile">
            <span>攻击</span><strong>{{ stats.atk }}</strong>
          </div>
          <div class="stat-tile">
            <span>防御</span><strong>{{ stats.def }}</strong>
          </div>
          <div class="stat-tile">
            <span>魔力强度</span><strong>{{ stats.mag }}</strong>
          </div>
          <div class="stat-tile">
            <span>速度</span><strong>{{ stats.spd }}</strong>
          </div>
          <div class="stat-tile">
            <span>幸运</span><strong>{{ stats.luck }}</strong>
          </div>
        </div>

        <div class="detail-columns">
          <section>
            <div class="section-heading">
              <div><span>装备</span><small>EQUIPMENT</small></div>
            </div>
            <div class="equipment-list">
              <button
                v-for="slot in slots"
                :key="slot.id"
                class="equipment-row"
                data-overlay-action="menu-slot"
                :data-slot="slot.id"
              >
                <span class="equipment-icon">
                  <component :is="slot.icon" class="size-4" />
                </span>
                <span class="min-w-0 flex-1 text-left">
                  <small>{{ slot.label }}</small>
                  <strong>
                    {{
                      hero.equipment[slot.id]
                        ? EQUIPMENT[hero.equipment[slot.id]!]?.name
                        : "未装备"
                    }}
                  </strong>
                  <em>
                    {{
                      hero.equipment[slot.id]
                        ? bonusSummary(
                            EQUIPMENT[hero.equipment[slot.id]!].bonus
                          )
                        : "点击选择装备"
                    }}
                  </em>
                </span>
                <ArrowRight class="size-3.5 text-white/30" />
              </button>
            </div>
          </section>
          <section>
            <div class="section-heading">
              <div><span>血源术式</span><small>ARCANA</small></div>
            </div>
            <div class="skill-list">
              <div
                v-for="unlock in def.unlocks"
                :key="unlock.skill"
                class="skill-row"
                :class="{ locked: hero.level < unlock.level }"
              >
                <span class="skill-icon">
                  <component
                    :is="
                      hero.level >= unlock.level
                        ? skillIcon(SKILLS[unlock.skill].element)
                        : Shield
                    "
                    class="size-3.5"
                  />
                </span>
                <span class="min-w-0 flex-1">
                  <strong>
                    {{ SKILLS[unlock.skill].name }}
                    <em>{{ SKILLS[unlock.skill].mp }} MP</em>
                  </strong>
                  <small>
                    {{
                      hero.level >= unlock.level
                        ? SKILLS[unlock.skill].description
                        : `Lv.${unlock.level} 解锁`
                    }}
                  </small>
                </span>
              </div>
            </div>
          </section>
        </div>
      </template>

      <template v-else>
        <button class="back-link" data-overlay-action="menu-equip-back">
          <ArrowLeft class="size-4" /> 返回角色
        </button>
        <div class="section-heading">
          <div>
            <span>选择{{ equipSlot === "weapon" ? "武器" : equipSlot === "armor" ? "护甲" : "圣遗物" }}</span>
            <small>{{ def.name }} · EQUIPMENT</small>
          </div>
        </div>
        <div class="current-equipment">
          <span class="equipment-icon"><Swords class="size-4" /></span>
          <div class="min-w-0 flex-1">
            <small>当前装备</small>
            <strong>{{ currentEquipment?.name ?? "未装备" }}</strong>
            <p>
              {{
                currentEquipment
                  ? bonusSummary(currentEquipment.bonus)
                  : "该装备位为空。"
              }}
            </p>
          </div>
          <Button
            v-if="currentEquipment"
            variant="ghost"
            size="sm"
            data-overlay-action="menu-unequip"
            :data-id="def.id"
            :data-slot="equipSlot"
          >
            卸下
          </Button>
        </div>
        <div class="equipment-options">
          <button
            v-for="option in equipmentOptions"
            :key="option.equipment.id"
            class="equipment-option"
            data-overlay-action="menu-equip"
            :data-id="def.id"
            :data-equipment="option.equipment.id"
          >
            <span class="equipment-icon"><Gem class="size-4" /></span>
            <span class="min-w-0 flex-1 text-left">
              <strong>
                {{ option.equipment.name }}
                <em v-if="option.count > 1">×{{ option.count }}</em>
              </strong>
              <small>{{ option.equipment.description }}</small>
              <p>{{ bonusSummary(option.equipment.bonus) }}</p>
            </span>
            <ArrowRight class="size-4 text-white/30" />
          </button>
          <div v-if="!equipmentOptions.length" class="empty-panel">
            <Gem class="size-6" />
            <p>行囊里没有适合该装备位的物品。</p>
            <small>探索宝箱与渡鸦商店可获得更好的装备。</small>
          </div>
        </div>
      </template>
    </section>
  </div>
</template>
