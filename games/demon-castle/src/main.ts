import "./style.css";
import { GameApp } from "./game/app";

const app = new GameApp();
app.init();

if (import.meta.env.DEV) {
  (
    window as unknown as { __DEMON_CASTLE_DEV__?: GameApp }
  ).__DEMON_CASTLE_DEV__ = app;
}
