import { createApp } from "vue";
import "./style.css";
import App from "./ui/App.vue";
import { GameApp } from "./game/app";

createApp(App).mount("#app");

const app = new GameApp();
app.init();

if (import.meta.env.DEV) {
  (
    window as unknown as { __DEMON_CASTLE_DEV__?: GameApp }
  ).__DEMON_CASTLE_DEV__ = app;
}
