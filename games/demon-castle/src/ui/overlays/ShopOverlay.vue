<script setup lang="ts">
import { computed } from "vue";
import {
  Coins,
  Eye,
  Flame,
  FlaskConical,
  Gem,
  MoonStar,
  Shield,
  ShoppingBag,
  Sparkles,
  Swords,
} from "@lucide/vue";
import { EQUIPMENT, ITEMS, SHOP_STOCK } from "@/game/data";
import { itemCount } from "@/game/state";
import type { UiSnapshot } from "@/ui/store";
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

function itemIcon(id: string) {
  const item = ITEMS[id];
  if (item?.use?.kind === "mana") return MoonStar;
  if (item?.use?.kind === "revive") return Flame;
  return FlaskConical;
}
</script>

<template>
  <Dialog title="渡鸦商人的临时摊位" description="购买物品与装备" size="lg">
    <DialogShell
      kicker="THE RAVEN MERCHANT"
      title="渡鸦商人的临时摊位"
      description="“我卖药品、旧圣物，也收购没人敢讲的故事。价格公道——至少对还活着的人来说。”"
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
        <Shield class="size-4" /> 圣遗物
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
              <component :is="itemIcon(id)" class="size-5" />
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
              <Swords v-if="EQUIPMENT[id].slot === 'weapon'" class="size-5" />
              <Shield
                v-else-if="EQUIPMENT[id].slot === 'armor'"
                class="size-5"
              />
              <Gem v-else class="size-5" />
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
        <Eye class="size-3.5" /> 全部交易使用游戏内金币，购买后自动放入行囊。
      </span>
      <Button variant="ghost" data-overlay-action="close">
        离开摊位 <ShoppingBag class="size-4" />
      </Button>
    </footer>
  </Dialog>
</template>
