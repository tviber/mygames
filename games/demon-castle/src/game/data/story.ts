import type { CutsceneDef } from "../types";

export const CUTSCENES: Record<string, CutsceneDef> = {
  "intro-gate": {
    id: "intro-gate",
    title: "第一幕 · 血月门庭",
    subtitle: "1779 年，恶魔城复活之夜",
    background: "/assets/backdrops/bg-gate.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "公元 1779 年，恶魔城自血月中复活。风暴越过黑海，将灾难带向人类世界。",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "五名拥有圣之血源的守护者接到召唤。当箜与海伦抵达时，其中三人已经失散。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "恶魔城堡……久违了。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "别用这种语气和一座刚刚杀死数万人的城堡打招呼。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "我只是在提醒它。上一次见面时，我把它烧掉了一半。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "我们的圣血源只剩五分之二，战斗力不到从前的一半。芭芭拉和辛普失联，威廉也不知所踪。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "但我们是五为一体的圣血源战士。一起作战的时候，才是最强的。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "那就把他们一个个带回来。门开了。",
      },
    ],
    effects: [{ type: "flag", id: "introGate" }],
    flag: "introGate",
  },
  "bone-sentinel-pre": {
    id: "bone-sentinel-pre",
    title: "血门守将",
    subtitle: "誓言比死亡更长",
    background: "/assets/backdrops/bg-gate.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "雨幕被一股锈蚀的寒气劈开。门洞深处，一具穿戴着旧式铠甲的骸骨缓缓站起。",
      },
      {
        speaker: "骨誓守卫·奥列格",
        portrait: "enemy-bone-knight",
        text: "归……还……者……止步。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "你已经死了。誓言不该把亡者困在门口。",
      },
      {
        speaker: "骨誓守卫·奥列格",
        portrait: "enemy-bone-knight",
        text: "誓言……没有……期限。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "他的执念被恶魔城当成了养料。箜，让他休息吧。",
      },
    ],
  },
  "bone-sentinel-post": {
    id: "bone-sentinel-post",
    title: "归还誓言",
    subtitle: "守门者终于放下剑",
    background: "/assets/backdrops/bg-gate.webp",
    lines: [
      {
        speaker: "骨誓守卫·奥列格",
        portrait: "enemy-bone-knight",
        text: "门……开了。原来……已经……不需要我了。",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "骸骨化作一捧铁锈与灰。风穿过门洞，像一声迟到数百年的叹息。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "他留下了一把旧钥匙。上面刻着地下墓穴的徽记。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "先去前厅。芭芭拉的水牢，应该就在下面。",
      },
    ],
  },
  "ice-apostle-pre": {
    id: "ice-apostle-pre",
    title: "沉水圣堂",
    subtitle: "永冬拒绝一切告别",
    background: "/assets/backdrops/bg-catacomb.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "整座圣堂被一层透明的冰封住。祭坛前，芭芭拉跪在冰中，嘴唇仍在无声地念着祷词。",
      },
      {
        speaker: "冰魔使徒·维洛妮卡",
        portrait: "boss-ice-apostle",
        text: "不要打扰她。只要冰不融化，她就不会死，也不会离开。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "你把自己的恐惧变成了囚笼，还称它为慈悲。",
      },
      {
        speaker: "冰魔使徒·维洛妮卡",
        portrait: "boss-ice-apostle",
        text: "慈悲？不。我只是终于学会了，如何让重要的东西永远属于我。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "那就由我们教你最后一课：有些东西，从不属于你。",
      },
    ],
  },
  "ice-apostle-post": {
    id: "ice-apostle-post",
    title: "冰层之下",
    subtitle: "第一道圣印",
    background: "/assets/backdrops/bg-catacomb.webp",
    lines: [
      {
        speaker: "冰魔使徒·维洛妮卡",
        portrait: "boss-ice-apostle",
        text: "原来……冰融化的声音……和春天一样。",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "冰层崩解。芭芭拉咳出一口白雾，睁开眼时，先看到的是一柄指向她的剑。",
      },
      {
        speaker: "芭芭拉",
        portrait: "barbara",
        text: "如果你们是来补刀的，能不能等我做完最后的祷告？",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "我们是来带你回去的。",
      },
      {
        speaker: "芭芭拉",
        portrait: "barbara",
        text: "……那比补刀更麻烦。不过，我正好有一笔账要和德古拉算。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "霜之圣印。第一把通向王座的钥匙，已经到手了。",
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
    title: "灰烬钟楼",
    subtitle: "每一声钟响都在焚烧记忆",
    background: "/assets/backdrops/bg-clocktower.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "钟楼内部像一只燃烧的巨兽。辛普被赤热锁链吊在钟摆之下，衣甲焦黑，却仍在笑。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "哈！你们再晚一点，我就把这串破钟拆下来当腰带了。",
      },
      {
        speaker: "炎魔使徒·卡戎",
        portrait: "boss-fire-apostle",
        text: "沉默。你只是炉膛里一块还不肯裂开的矿石。",
      },
      {
        speaker: "芭芭拉",
        portrait: "barbara",
        text: "矿石先生，请再坚持一下。我们马上把炉子关掉。",
      },
      {
        speaker: "炎魔使徒·卡戎",
        portrait: "boss-fire-apostle",
        text: "钟声响起时，所有名字都会变成灰。你们也一样。",
      },
    ],
  },
  "fire-apostle-post": {
    id: "fire-apostle-post",
    title: "火后的寂静",
    subtitle: "第二道圣印",
    background: "/assets/backdrops/bg-clocktower.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "齿轮终于停止转动。火焰退去后，钟楼里只剩下雨点敲击铁皮的声音。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "我的斧头呢？我的斧头没被烧弯吧？",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "你先关心一下自己断掉的三根肋骨。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "它们会自己长好。斧头可不会。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "炎之圣印。还差威廉的那一道晨星。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "画像长廊的镜子不太对劲。进去之后，别相信镜子里的自己。",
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
    title: "镜影画廊",
    subtitle: "旧友在镜中等待",
    background: "/assets/backdrops/bg-gallery.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "长廊里排列着无数面镜子。每一面都映出不同的过去：胜利、失败、没能伸出的一只手。",
      },
      {
        speaker: "威廉",
        portrait: "boss-william",
        text: "你们终于来了。我一直在想，若我当时没有下令撤退，结局会不会不同。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "那不是你的错。",
      },
      {
        speaker: "威廉",
        portrait: "boss-william",
        text: "当然是我的错。每一个死者都在镜子里这样说。",
      },
      {
        speaker: "芭芭拉",
        portrait: "barbara",
        text: "他被黑刺控制了。先击碎那些刺，别伤及他的心脏。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "说得容易。那家伙可是我们里最硬的。",
      },
    ],
  },
  "william-post": {
    id: "william-post",
    title: "晨星归位",
    subtitle: "第三道圣印",
    background: "/assets/backdrops/bg-gallery.webp",
    lines: [
      {
        speaker: "威廉",
        portrait: "william",
        text: "没有用了。我们都是圣血源的战士，死亡是必须面对的。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "面对不等于接受。现在还轮不到你死。",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "最后一道黑刺断裂。威廉跪倒在地，晨星长剑上的污黑被一点点照成金色。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "我看见了王座……德古拉正在恢复完整的力量。我们得赶在血月升到最高之前。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "晨星之印、霜之印、炎之印。三道封印都齐了。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "还有一个人在前面的忆之书库等我们。他并不属于圣血源，但他知道王座的捷径。",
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
    title: "忆之书库",
    subtitle: "不请自来的向导",
    background: "/assets/backdrops/bg-library.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "观星室的穹顶裂开一道黑缝。无数书页像被惊起的白鸟，从深渊中飞出。",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "喂。你们走路的声音，比这些书还吵。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "让开。",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "不急。先帮我砍两只看门狗，再说要不要砍我。",
      },
      {
        speaker: "辛普",
        portrait: "simpe",
        text: "我喜欢这个提议。后半句可以取消。",
      },
    ],
  },
  "asura-joins": {
    id: "asura-joins",
    title: "无明之刃",
    subtitle: "不完整的五人，加上一个异类",
    background: "/assets/backdrops/bg-library.webp",
    lines: [
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "刀不错。可惜挥刀的人太讲道理。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "你是谁？",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "一个本来打算看德古拉把你们全杀掉，后来觉得那样太无聊的半魔。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "你为什么要帮我们？",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "你只要知道我们有一个共同的目标，就是打败德古拉。理由不重要。",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "阿修罗把一枚漆黑的钥匙抛给箜。钥匙落地时，书库尽头的封印发出低沉的鸣响。",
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
    subtitle: "通往永夜王座",
    background: "/assets/backdrops/bg-library.webp",
    lines: [
      {
        speaker: "旁白",
        narration: true,
        text: "霜、炎、晨星，三道圣印依次嵌入石门。门后传来王座殿深处缓慢而有力的心跳。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "血月即将升到最高点。德古拉的圣血源会完全恢复。",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "所以要在那之前砍掉他的头。很简单。",
      },
      {
        speaker: "芭芭拉",
        portrait: "barbara",
        text: "每次都这么说。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "走吧。这次不会让他再看到下一次日出。",
      },
    ],
    effects: [{ type: "flag", id: "throneSealSeen" }],
    flag: "throneSealSeen",
  },
  "dracula-pre": {
    id: "dracula-pre",
    title: "永夜王座",
    subtitle: "最终之战",
    background: "/assets/backdrops/bg-throne.webp",
    lines: [
      {
        speaker: "德古拉",
        portrait: "boss-dracula",
        text: "五名圣血源战士，半魔，和一个已经死过一次的骑士。你们把最后的力量凑在一起，只为了再输一次。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "不。我们不是来输的。",
      },
      {
        speaker: "德古拉",
        portrait: "boss-dracula",
        text: "我拥有不死之身。只要人类还需要恐惧，你们永远消灭不了我。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "那就让我们成为你第一次真正害怕的东西。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "以五道圣血源之名。",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "别念了。他听得懂刀。",
      },
    ],
  },
  "dracula-post": {
    id: "dracula-post",
    title: "血月落尽",
    subtitle: "并非所有门都通向归途",
    background: "/assets/backdrops/bg-throne.webp",
    lines: [
      {
        speaker: "德古拉",
        portrait: "boss-dracula",
        text: "你们杀死的……不过是一具容器。城堡仍然活着，恐惧仍然活着……",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "王座崩塌，血月出现第一道裂痕。城堡正在从内部坠入另一个世界。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "时空门！它想把自己移走，连同所有被它囚禁的灵魂！",
      },
      {
        speaker: "阿修罗",
        portrait: "asura",
        text: "门后面没有光。进去的人不一定回得来。",
      },
      {
        speaker: "箜",
        portrait: "kong",
        text: "那就回来之后再说。",
      },
      {
        speaker: "威廉",
        portrait: "william",
        text: "箜！",
      },
      {
        speaker: "旁白",
        narration: true,
        text: "箜追入黑暗。血月熄灭，恶魔城从人间消失。留在原地的五人，听见门后传来一声遥远的拔剑声。",
      },
      {
        speaker: "海伦",
        portrait: "helen",
        text: "我们会等你。无论那扇门通向哪里。",
      },
    ],
  },
};

export const ENDING_LINES = [
  {
    speaker: "旁白",
    text: "血月落尽后的第一个清晨，海面风平浪静。",
  },
  {
    speaker: "旁白",
    text: "恶魔城从悬崖上消失，只留下空无一物的地基，以及五道朝向大海的脚印。",
  },
  {
    speaker: "威廉",
    text: "圣血源没有消失。它只是跟着他去了门的另一边。",
  },
  {
    speaker: "芭芭拉",
    text: "那我们就守着这边的灯。总得有人替他照路。",
  },
  {
    speaker: "阿修罗",
    text: "别摆出葬礼的脸。那家伙连死都嫌麻烦。",
  },
  {
    speaker: "海伦",
    text: "恶魔城不会永远消失。但只要还有愿意握住剑的人，它就无法真正复活。",
  },
  {
    speaker: "旁白",
    text: "——血之召唤 · 第一部 完 ——",
  },
];

export const INTRO_SLIDES = [
  {
    kicker: "公元 1779 年",
    title: "血月再临",
    text: "恶魔城自黑海中重现。城堡的钟声越过风暴，唤醒了沉睡五百年的永夜之主。",
    background: "/assets/backdrops/key-art.webp",
  },
  {
    kicker: "五道圣血源",
    title: "最后的守护者",
    text: "拥有圣之血源的人类曾将德古拉封印。如今，他们只剩残缺的力量，以及彼此。",
    background: "/assets/backdrops/bg-gate.webp",
  },
  {
    kicker: "恶魔城 · 外庭",
    title: "雨夜叩门",
    text: "箜与海伦抵达城堡。失散的同伴尚在城中某处，而血月正一寸寸升向王座。",
    background: "/assets/backdrops/bg-gate.webp",
  },
  {
    kicker: "现代重制 · 非商业同人",
    title: "重新点燃烛火",
    text: "探索、队伍战斗、装备与成长全部保留。所有付费门、付费复活与短信机制已移除。",
    background: "/assets/backdrops/key-art.webp",
  },
];
