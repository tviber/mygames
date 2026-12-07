export type IconName =
  | "sword"
  | "staff"
  | "shield"
  | "skull"
  | "moon"
  | "castle"
  | "compass"
  | "north"
  | "south"
  | "east"
  | "west"
  | "up"
  | "down"
  | "chest"
  | "bag"
  | "team"
  | "gear"
  | "save"
  | "sound"
  | "mute"
  | "close"
  | "menu"
  | "attack"
  | "magic"
  | "item"
  | "defend"
  | "flee"
  | "auto"
  | "arrow"
  | "heart"
  | "flask"
  | "star"
  | "key"
  | "eye"
  | "play"
  | "book"
  | "flame"
  | "snow"
  | "crown"
  | "lock"
  | "check"
  | "sparkle"
  | "map"
  | "scroll"
  | "pray"
  | "shop";

const paths: Record<IconName, string> = {
  sword: '<path d="M14.5 3.5 21 3l-.5 6.5-9.2 9.2-4-4 7.2-11.2Z"/><path d="m4.8 14.8 4.4 4.4M3 21l4-4M6.2 13.8l4 4"/>',
  staff: '<path d="M12 21V8"/><circle cx="12" cy="5.5" r="2.7"/><path d="M7.5 15.5h9M8 21h8"/>',
  shield: '<path d="M12 3 20 6v5c0 5-3.4 8.3-8 10-4.6-1.7-8-5-8-10V6l8-3Z"/><path d="M9 11.5 11 14l4.5-5"/>',
  skull: '<path d="M7 10a5 5 0 1 1 10 0c0 2-1 3-1 5H8c0-2-1-3-1-5Z"/><path d="M8 18h8v3H8z"/><circle cx="9.5" cy="10" r=".8" fill="currentColor"/><circle cx="14.5" cy="10" r=".8" fill="currentColor"/><path d="M11 13h2"/>',
  moon: '<path d="M20.2 15.2A8.7 8.7 0 0 1 8.8 3.8 9 9 0 1 0 20.2 15.2Z"/>',
  castle: '<path d="M4 21V8h4V4l4 2 4-2v4h4v13H4Z"/><path d="M8 21v-5h8v5M4 11h16M9 8h6"/>',
  compass: '<circle cx="12" cy="12" r="9"/><path d="m15.5 8.5-2 5-5 2 2-5 5-2Z"/><circle cx="12" cy="12" r="1" fill="currentColor"/>',
  north: '<path d="M12 20V4M6 10l6-6 6 6"/>',
  south: '<path d="M12 4v16M6 14l6 6 6-6"/>',
  east: '<path d="M4 12h16M14 6l6 6-6 6"/>',
  west: '<path d="M20 12H4M10 6l-6 6 6 6"/>',
  up: '<path d="M12 21V6M5 13l7-7 7 7"/><path d="M5 3h14"/>',
  down: '<path d="M12 3v15M5 11l7 7 7-7"/><path d="M5 21h14"/>',
  chest: '<path d="M3 9h18v11H3V9Z"/><path d="M4 9V6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v3M3 13h18M12 9v7"/><path d="M10.5 12h3v2h-3z" fill="currentColor"/>',
  bag: '<path d="M5 8h14l1.5 13h-17L5 8Z"/><path d="M9 8V6a3 3 0 0 1 6 0v2M9 12v5M15 12v5"/>',
  team: '<circle cx="9" cy="8" r="3"/><path d="M3 20v-2a6 6 0 0 1 12 0v2M16 5a3 3 0 0 1 0 6M17 14a5 5 0 0 1 4 5v1"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M12 2v3M12 19v3M4.2 4.2l2.1 2.1M17.7 17.7l2.1 2.1M2 12h3M19 12h3M4.2 19.8l2.1-2.1M17.7 6.3l2.1-2.1"/><circle cx="12" cy="12" r="8"/>',
  save: '<path d="M4 3h13l3 3v15H4V3Z"/><path d="M8 3v6h8V3M8 21v-7h8v7"/>',
  sound: '<path d="M4 9v6h4l5 4V5L8 9H4Z"/><path d="M16 8a5 5 0 0 1 0 8M18.5 5.5a8 8 0 0 1 0 13"/>',
  mute: '<path d="M4 9v6h4l5 4V5L8 9H4Z"/><path d="m16 9 5 5M21 9l-5 5"/>',
  close: '<path d="M5 5l14 14M19 5 5 19"/>',
  menu: '<path d="M4 6h16M4 12h16M4 18h16"/>',
  attack: '<path d="m4 20 5-5M6 4l14 14M18 2l4 4M13 4l7 7M15 2l7 7"/>',
  magic: '<path d="m12 3 1.7 5.3L19 10l-5.3 1.7L12 17l-1.7-5.3L5 10l5.3-1.7L12 3Z"/><path d="m19 15 .8 2.2L22 18l-2.2.8L19 21l-.8-2.2L16 18l2.2-.8L19 15Z"/>',
  item: '<path d="M8 3h8M10 3v5l-5 9a3 3 0 0 0 2.6 4.5h8.8A3 3 0 0 0 19 17l-5-9V3"/><path d="M7 15h10"/>',
  defend: '<path d="M12 3 20 6v5c0 5-3.4 8.3-8 10-4.6-1.7-8-5-8-10V6l8-3Z"/><path d="M8 12h8"/>',
  flee: '<path d="M4 20 10 8l4 4 6-8"/><path d="M14 4h6v6"/>',
  auto: '<path d="M4 12a8 8 0 0 1 13.6-5.7L20 8"/><path d="M20 4v4h-4M20 12a8 8 0 0 1-13.6 5.7L4 16"/><path d="M4 20v-4h4"/>',
  arrow: '<path d="M5 12h14M14 7l5 5-5 5"/>',
  heart: '<path d="M12 20s-8-4.7-8-11a4 4 0 0 1 7-2.7L12 7l1-1.7A4 4 0 0 1 20 9c0 6.3-8 11-8 11Z"/>',
  flask: '<path d="M9 3h6M10 3v6l-4 8a2.5 2.5 0 0 0 2.2 4h7.6a2.5 2.5 0 0 0 2.2-4l-4-8V3"/><path d="M8 15h8M12 12v6M9 18h6"/>',
  star: '<path d="m12 3 2.8 5.7 6.2.9-4.5 4.4 1.1 6.2L12 17.3l-5.6 2.9 1.1-6.2L3 9.6l6.2-.9L12 3Z"/>',
  key: '<circle cx="8" cy="15" r="4"/><path d="m11 12 9-9M16 7l3 3M14 9l2 2"/>',
  eye: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z"/><circle cx="12" cy="12" r="3"/>',
  play: '<path d="m8 4 12 8-12 8V4Z"/>',
  book: '<path d="M4 4h6a3 3 0 0 1 3 3v14a4 4 0 0 0-3-2H4V4ZM20 4h-4a3 3 0 0 0-3 3v14a4 4 0 0 1 3-2h4V4Z"/>',
  flame: '<path d="M13 2c1 4-3 5-3 9a2 2 0 1 0 4 0c0-1 .5-2 1-2 2 2 4 4 4 7a7 7 0 0 1-14 0c0-5 6-6 8-14Z"/>',
  snow: '<path d="M12 2v20M4 6l16 12M20 6 4 18M8 4l4 2 4-2M8 20l4-2 4 2M4 10l3 2-3 2M20 10l-3 2 3 2"/>',
  crown: '<path d="m3 7 5 4 4-7 4 7 5-4-2 12H5L3 7Z"/><path d="M6 16h12"/>',
  lock: '<rect x="5" y="10" width="14" height="11" rx="1"/><path d="M8 10V7a4 4 0 0 1 8 0v3M12 14v3"/>',
  check: '<path d="m4 12 5 5L20 6"/>',
  sparkle: '<path d="m12 2 2 7 7 2-7 2-2 7-2-7-7-2 7-2 2-7ZM19 2v4M21 4h-4"/>',
  map: '<path d="m3 5 6-2 6 2 6-2v16l-6 2-6-2-6 2V5Z"/><path d="M9 3v16M15 5v16"/>',
  scroll: '<path d="M6 3h12v15a3 3 0 0 0 3 3H7a3 3 0 0 1-3-3V5a2 2 0 0 1 2-2Z"/><path d="M6 6a2 2 0 1 0 0 4h2M10 8h6M10 12h6M10 16h4"/>',
  pray: '<path d="M8 21V9l4-6 4 6v12M4 21h16M10 14h4M12 12v4"/>',
  shop: '<path d="M4 10h16l-1-5H5l-1 5ZM5 10v11h14V10M9 21v-6h6v6"/><path d="M4 10c1.5 2 3.5 2 5 0 1.5 2 4.5 2 6 0 1.5 2 3.5 2 5 0"/>',
};

export function icon(name: IconName, size = 18, className = ""): string {
  return `<svg class="icon ${className}" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths[name]}</svg>`;
}
