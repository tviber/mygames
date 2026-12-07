<script setup lang="ts">
import { computed } from "vue";
import {
  Coins,
  Eye,
  FlaskConical,
  Shield,
  ShoppingBag,
} from "@lucide/vue";
import { EQUIPMENT, ITEMS, SHOP_STOCK } from "@/game/data";
import { itemCount } from "@/game/state";
import type { UiSnapshot } from "@/ui/store";
import ItemIcon, { type ItemIconKind } from "@/ui/components/ItemIcon.vue";
import {
  Badge,
  Button,
  Dialog,
  DialogShell,
  ScrollArea,
} from "@/ui/components/ui";

const props = defineProps<{ snapshot: UiSnapshot }>();
const state = computed(() => props.snapshot.state!);

const statNames: Record<string, string> = {
  hp: "生命",
  hp_pct: "生命值上限",
  mp: "魔力",
  mp_pct: "魔法值上限",
  atk: "攻击",
  atk_pct: "物攻",
  def: "防御",
  def_pct: "物防",
  mag: "魔力强度",
  mag_pct: "魔攻",
  spd: "速度",
  spd_pct: "速度",
  luck: "幸运",
  crit: "重击",
  dodge: "闪避",
  flee: "逃跑",
};

function bonusSummary(bonus: Record<string, number | undefined>) {
  return Object.entries(bonus)
    .filter(([, value]) => typeof value === "number")
    .map(([key, value]) => {
      const percent = key.endsWith("_pct") || ["crit", "dodge", "flee"].includes(key);
      return `${statNames[key] ?? key} +${value}${percent ? "%" : ""}`;
    })
    .join(" · ");
}

function itemKind(id: string): ItemIconKind {
  const item = ITEMS[id];
  if (item?.use?.kind === "mana") return "mana";
  if (item?.use?.kind === "revive") return "revive";
  return "item";
}

function equipmentKind(slot: string): ItemIconKind {
  if (slot === "weapon") return "weapon";
  if (slot === "armor") return "armor";
  return "relic";
}
</script>

<template>
  <Dialog title="商店" description="购买物品与装备" size="lg">
    <DialogShell
      title="商店"
      description="购买药品、装备与饰品。交易使用游戏内金币。"
    >
      <template #actions>
        <Badge tone="gold"><Coins class="size-3" /> {{ state.gold }} G</Badge>
      </template>
    </DialogShell>

    <nav class="shop-tabs" aria-label="商店分类">
      <button
        class="shop-tab"
        :class="{ active: snapshot.shopTab === 'items' }"
        data-overlay-action="shop-tab"
        data-tab="items"
      >
        <FlaskConical class="size-4" /> 消耗品
      </button>
      <button
        class="shop-tab"
        :class="{ active: snapshot.shopTab === 'equipment' }"
        data-overlay-action="shop-tab"
        data-tab="equipment"
      >
        <Shield class="size-4" /> 饰品
      </button>
    </nav>

    <ScrollArea class="min-h-0 flex-1">
      <div class="shop-list">
        <template v-if="snapshot.shopTab === 'items'">
          <article
            v-for="id in SHOP_STOCK.items"
            :key="id"
            class="shop-row"
          >
            <span class="shop-icon">
              <ItemIcon :id="id" :kind="itemKind(id)" :size="22" />
            </span>
            <span class="min-w-0 flex-1">
              <strong>{{ ITEMS[id].name }}</strong>
              <small>{{ ITEMS[id].description }}</small>
              <em>持有 {{ itemCount(state, id) }}</em>
            </span>
            <Button
              variant="outline"
              size="sm"
              data-overlay-action="shop-buy-item"
              :data-id="id"
              :disabled="state.gold < ITEMS[id].price"
            >
              <Coins class="size-3.5" /> {{ ITEMS[id].price }}
            </Button>
          </article>
        </template>

        <template v-else>
          <article
            v-for="id in SHOP_STOCK.equipment"
            :key="id"
            class="shop-row"
            :class="{ sold: state.flags[`shop-sold-${id}`] }"
          >
            <span class="shop-icon">
              <ItemIcon
                :id="id"
                :kind="equipmentKind(EQUIPMENT[id].slot)"
                :size="22"
              />
            </span>
            <span class="min-w-0 flex-1">
              <strong>{{ EQUIPMENT[id].name }}</strong>
              <small>{{ EQUIPMENT[id].description }}</small>
              <em>{{ bonusSummary(EQUIPMENT[id].bonus) }}</em>
            </span>
            <Button
              variant="outline"
              size="sm"
              data-overlay-action="shop-buy-equipment"
              :data-id="id"
              :disabled="
                state.flags[`shop-sold-${id}`] ||
                state.gold < EQUIPMENT[id].price
              "
            >
              <template v-if="state.flags[`shop-sold-${id}`]">售罄</template>
              <template v-else>
                <Coins class="size-3.5" /> {{ EQUIPMENT[id].price }}
              </template>
            </Button>
          </article>
        </template>
      </div>
    </ScrollArea>

    <footer class="dialog-footer">
      <span class="footer-note">
        <Eye class="size-3.5" /> 购买后自动放入行囊。
      </span>
      <Button variant="ghost" data-overlay-action="close">
        <ShoppingBag class="size-4" /> 离开商店
      </Button>
    </footer>
  </Dialog>
</template>
