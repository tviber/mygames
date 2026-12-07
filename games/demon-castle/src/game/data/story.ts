import type { CutsceneDef } from "../types";

export const CUTSCENES: Record<string, CutsceneDef> = {
  "intro-gate": {
    id: "intro-gate",
    title: "序幕",
    subtitle: "1779年，恶魔城复活",
    background: "/assets/backdrops/bg-gate.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "公元1779年，恶魔城复活，灾难降临人类世界。",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "五个拥有圣之血源的人类守护者接到召唤，从世界各地纷纷赶到恶魔城。",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "他们的职责就是消灭恶魔城里复活的魔王德古拉，维护人类世界的安宁。",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "大西洋中心，一座孤岛上……",
      },
    ],
    effects: [{ type: "flag", id: "introGate" }],
    flag: "introGate",
  },
  "bone-sentinel-pre": {
    id: "bone-sentinel-pre",
    title: "幽灵使徒",
    subtitle: "恶魔城入口",
    background: "/assets/backdrops/bg-gate.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "幽灵使徒挡住了通往城内的门。",
      },
      {
        speaker: "幽灵使徒",
        portrait: "enemy-bone-knight",
        text: "来者止步。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "让开。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "它是守卫这里的魔物。",
      },
    ],
  },
  "bone-sentinel-post": {
    id: "bone-sentinel-post",
    title: "铁门钥匙",
    subtitle: "城门已开",
    background: "/assets/backdrops/bg-gate.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "幽灵使徒被击败，门前的路打开了。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "它留下了铁门钥匙。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "继续前进。",
      },
    ],
  },
  "ice-apostle-pre": {
    id: "ice-apostle-pre",
    title: "冰魔使徒",
    subtitle: "沉水圣堂",
    background: "/assets/backdrops/bg-catacomb.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "芭芭拉被困在沉水圣堂的冰中。",
      },
      {
        speaker: "冰魔使徒",
        portrait: "boss-ice-apostle",
        text: "不准靠近。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "打倒它才能救人。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "动手。",
      },
    ],
  },
  "ice-apostle-post": {
    id: "ice-apostle-post",
    title: "芭芭拉加入",
    subtitle: "霜之圣印",
    background: "/assets/backdrops/bg-catacomb.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "冰层融化，芭芭拉恢复了行动。",
      },
      {
        speaker: "芭芭拉",
        portrait: "barbara",
        text: "谢谢你们。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "一起去讨伐德古拉。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "获得霜之圣印。",
      },
    ],
    effects: [
      { type: "recruit", id: "barbara" },
      { type: "flag", id: "sigilIce" },
      { type: "chapter", amount: 3 },
      { type: "equipment", id: "armor-helen-aurora" },
    ],
  },
  "fire-apostle-pre": {
    id: "fire-apostle-pre",
    title: "炎魔使徒",
    subtitle: "灰烬钟楼",
    background: "/assets/backdrops/bg-clocktower.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "辛普被囚禁在灰烬钟楼。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "你们终于来了。",
      },
      {
        speaker: "炎魔使徒",
        portrait: "boss-fire-apostle",
        text: "闯入者，受死。",
      },
      {
        speaker: "芭芭拉",
        portrait: "barbara",
        text: "先击败它。",
      },
    ],
  },
  "fire-apostle-post": {
    id: "fire-apostle-post",
    title: "辛普加入",
    subtitle: "炎之圣印",
    background: "/assets/backdrops/bg-clocktower.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "炎魔使徒被击败，辛普获救。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "我的斧头还在。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "获得炎之圣印。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "去镜影画廊找威廉。",
      },
    ],
    effects: [
      { type: "recruit", id: "simpe" },
      { type: "flag", id: "sigilFire" },
      { type: "chapter", amount: 4 },
      { type: "equipment", id: "weapon-simpe-lion" },
    ],
  },
  "gallery-oath-pre": {
    id: "gallery-oath-pre",
    title: "威廉",
    subtitle: "镜影画廊",
    background: "/assets/backdrops/bg-catacomb.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "威廉在镜影画廊等候。",
      },
      {
        speaker: "威廉",
        portrait: "boss-william",
        text: "你们不该来这里。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "威廉，清醒一点。",
      },
      {
        speaker: "威廉",
        portrait: "boss-william",
        text: "德古拉的力量已经控制了我。",
      },
      {
        speaker: "芭芭拉",
        portrait: "barbara",
        text: "他被黑暗控制了，先让他停下来。",
      },
    ],
  },
  "william-post": {
    id: "william-post",
    title: "威廉归队",
    subtitle: "晨星圣印",
    background: "/assets/backdrops/bg-catacomb.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "威廉摆脱了控制。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "是我大意了。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "归队吧。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "获得晨星圣印。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "书库里还有人愿意帮助我们。",
      },
    ],
    effects: [
      { type: "recruit", id: "william" },
      { type: "flag", id: "sigilDawn" },
      { type: "chapter", amount: 5 },
      { type: "equipment", id: "weapon-william-judgment" },
      { type: "equipment", id: "armor-william-redeemed" },
    ],
  },
  "asura-ambush-pre": {
    id: "asura-ambush-pre",
    title: "阿修罗",
    subtitle: "忆之书库",
    background: "/assets/backdrops/bg-library.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "阿修罗在忆之书库等候。",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "先证明你们的实力。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "让开。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "看来得打一场。",
      },
    ],
  },
  "asura-joins": {
    id: "asura-joins",
    title: "阿修罗加入",
    subtitle: "忆之书库",
    background: "/assets/backdrops/bg-library.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "阿修罗停止战斗。",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "我和你们一起讨伐德古拉。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "为什么？",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "目标相同，理由不重要。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "跟上。",
      },
    ],
    effects: [
      { type: "recruit", id: "asura" },
      { type: "flag", id: "asuraJoined" },
      { type: "chapter", amount: 6 },
      { type: "equipment", id: "weapon-asura-abyss" },
    ],
  },
  "throne-seal": {
    id: "throne-seal",
    title: "三道圣印",
    subtitle: "王座之门",
    background: "/assets/backdrops/bg-library.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "三道圣印打开通往王座的门。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "德古拉就在前面。",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "走吧。",
      },
    ],
    effects: [{ type: "flag", id: "throneSealSeen" }],
    flag: "throneSealSeen",
  },
  "dracula-pre": {
    id: "dracula-pre",
    title: "魔王德古拉",
    subtitle: "王座",
    background: "/assets/backdrops/bg-throne.webp",
    lines: [
      {
        speaker: "魔王德古拉",
        portrait: "boss-dracula",
        text: "你们还是来了。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "德古拉，你的野心到此为止。",
      },
      {
        speaker: "魔王德古拉",
        portrait: "boss-dracula",
        text: "人类无法消灭我。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "以圣之血源之名。",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "废话够多了。",
      },
    ],
  },
  "dracula-post": {
    id: "dracula-post",
    title: "恶魔城消失",
    subtitle: "时空门",
    background: "/assets/backdrops/bg-throne.webp",
    lines: [
      {
        speaker: "魔王德古拉",
        portrait: "boss-dracula",
        text: "你们只击败了这具身体。",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "恶魔城开始崩塌，时空门出现在王座后。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "城堡要进入时空门。",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "进去的人未必能回来。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "我去。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "箜！",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "箜进入时空门，恶魔城随之消失。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "我们会等你。",
      },
    ],
  },
};

export const ENDING_LINES = [
  {
    speaker: "旁白",
    text: "第二天清晨，海面恢复平静。",
  },
  {
    speaker: "旁白",
    text: "恶魔城从悬崖上消失。",
  },
  {
    speaker: "威廉",
    text: "圣血源仍在门的另一边。",
  },
  {
    speaker: "芭芭拉",
    text: "我们会守住这里。",
  },
  {
    speaker: "阿修罗",
    text: "他会回来。",
  },
  {
    speaker: "海伦",
    text: "只要有人持剑，恶魔城就无法真正复活。",
  },
  {
    speaker: "旁白",
    text: "——血之召唤 完——",
  },
];

export const INTRO_SLIDES = [
  {
    kicker: "序章",
    title: "恶魔城复活",
    text: "公元1779年，恶魔城复活，灾难降临人类世界。",
    background: "/assets/backdrops/key-art.webp",
  },
  {
    kicker: "圣之血源",
    title: "人类守护者",
    text: "五个拥有圣之血源的人类守护者接到召唤，从世界各地纷纷赶到恶魔城。",
    background: "/assets/backdrops/bg-gate.webp",
  },
  {
    kicker: "恶魔城",
    title: "使命",
    text: "他们的职责就是消灭恶魔城里复活的魔王德古拉，维护人类世界的安宁。",
    background: "/assets/backdrops/bg-gate.webp",
  },
  {
    kicker: "大西洋中心",
    title: "孤岛",
    text: "大西洋中心，一座孤岛上……",
    background: "/assets/backdrops/bg-gate.webp",
  },
];
