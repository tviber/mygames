import type { GameSettings } from "./types";

type Theme = "title" | "explore" | "catacomb" | "battle" | "boss" | "safe" | "ending";
type Sfx =
  | "ui"
  | "confirm"
  | "back"
  | "attack"
  | "magic"
  | "holy"
  | "hit"
  | "heal"
  | "levelup"
  | "victory"
  | "defeat"
  | "door"
  | "shop";

interface ThemeConfig {
  root: number;
  notes: number[];
  pad: number[];
  beat: number;
  wave: OscillatorType;
  battle?: boolean;
}

const THEMES: Record<Theme, ThemeConfig> = {
  title: {
    root: 55,
    notes: [220, 261.63, 293.66, 329.63, 392],
    pad: [55, 82.41, 110],
    beat: 5200,
    wave: "sine",
  },
  explore: {
    root: 49,
    notes: [196, 233.08, 261.63, 293.66, 349.23],
    pad: [49, 73.42, 98],
    beat: 4300,
    wave: "triangle",
  },
  catacomb: {
    root: 43.65,
    notes: [174.61, 196, 220, 261.63, 293.66],
    pad: [43.65, 65.41, 87.31],
    beat: 5700,
    wave: "sine",
  },
  battle: {
    root: 55,
    notes: [220, 246.94, 293.66, 329.63, 349.23],
    pad: [55, 69.3, 110],
    beat: 2200,
    wave: "triangle",
    battle: true,
  },
  boss: {
    root: 41.2,
    notes: [164.81, 174.61, 207.65, 246.94, 277.18],
    pad: [41.2, 61.74, 82.41],
    beat: 1500,
    wave: "sawtooth",
    battle: true,
  },
  safe: {
    root: 65.41,
    notes: [261.63, 293.66, 329.63, 392, 440],
    pad: [65.41, 98, 130.81],
    beat: 6400,
    wave: "sine",
  },
  ending: {
    root: 65.41,
    notes: [261.63, 329.63, 392, 523.25, 659.25],
    pad: [65.41, 98, 164.81],
    beat: 5000,
    wave: "sine",
  },
};

export class AudioEngine {
  private context?: AudioContext;
  private master?: GainNode;
  private musicBus?: GainNode;
  private sfxBus?: GainNode;
  private reverb?: ConvolverNode;
  private theme?: Theme;
  private loopTimer?: number;
  private droneNodes: OscillatorNode[] = [];
  private settings: GameSettings = { music: true, sfx: true, autoBattle: false };
  private noteIndex = 0;

  updateSettings(settings: GameSettings): void {
    this.settings = { ...settings };
    if (this.musicBus && this.context) {
      this.musicBus.gain.setTargetAtTime(
        settings.music ? 0.6 : 0,
        this.context.currentTime,
        0.12
      );
    }
    if (this.sfxBus && this.context) {
      this.sfxBus.gain.setTargetAtTime(
        settings.sfx ? 0.8 : 0,
        this.context.currentTime,
        0.08
      );
    }
  }

  init(): void {
    if (this.context) {
      if (this.context.state === "suspended") void this.context.resume();
      return;
    }
    const AudioContextClass =
      window.AudioContext ??
      (window as typeof window & { webkitAudioContext?: typeof AudioContext })
        .webkitAudioContext;
    if (!AudioContextClass) return;
    const context = new AudioContextClass();
    this.context = context;
    this.master = context.createGain();
    this.master.gain.value = 0.22;
    this.master.connect(context.destination);

    this.musicBus = context.createGain();
    this.sfxBus = context.createGain();
    this.reverb = context.createConvolver();
    this.reverb.buffer = this.createImpulse(3.2, 2.4);
    const reverbGain = context.createGain();
    reverbGain.gain.value = 0.22;

    this.musicBus.connect(this.master);
    this.musicBus.connect(this.reverb);
    this.sfxBus.connect(this.master);
    this.reverb.connect(reverbGain);
    reverbGain.connect(this.master);
    this.updateSettings(this.settings);
    if (this.theme) this.startTheme(this.theme);
  }

  setTheme(theme: Theme): void {
    if (this.theme === theme) return;
    this.theme = theme;
    if (this.context) this.startTheme(theme);
  }

  sfx(name: Sfx): void {
    if (!this.context || !this.sfxBus || !this.settings.sfx) return;
    const now = this.context.currentTime;
    const destination = this.sfxBus;
    if (name === "ui") {
      this.tone(510, 0.055, "triangle", 0.045, now, destination, 360);
    } else if (name === "confirm") {
      this.tone(392, 0.1, "sine", 0.07, now, destination);
      this.tone(523.25, 0.22, "sine", 0.06, now + 0.075, destination);
    } else if (name === "back") {
      this.tone(330, 0.1, "triangle", 0.045, now, destination, 260);
    } else if (name === "attack") {
      this.noise(0.16, 0.2, now, destination, 1800);
      this.tone(110, 0.18, "sawtooth", 0.08, now, destination, 52);
    } else if (name === "magic") {
      this.tone(220, 0.48, "sine", 0.075, now, destination, 880);
      this.tone(330, 0.34, "triangle", 0.035, now + 0.06, destination, 990);
    } else if (name === "holy") {
      [523.25, 659.25, 783.99].forEach((freq, index) => {
        this.tone(freq, 0.7, "sine", 0.05, now + index * 0.08, destination);
      });
    } else if (name === "hit") {
      this.noise(0.13, 0.18, now, destination, 600);
      this.tone(74, 0.2, "sine", 0.11, now, destination, 46);
    } else if (name === "heal") {
      [392, 523.25, 659.25, 783.99].forEach((freq, index) => {
        this.tone(freq, 0.55, "sine", 0.045, now + index * 0.1, destination);
      });
    } else if (name === "levelup") {
      [261.63, 329.63, 392, 523.25, 659.25, 783.99].forEach((freq, index) => {
        this.tone(freq, 0.75, "triangle", 0.045, now + index * 0.08, destination);
      });
    } else if (name === "victory") {
      this.chord([220, 277.18, 329.63, 440], 2.6, 0.045, now, destination);
      this.chord([261.63, 329.63, 392, 523.25], 2.2, 0.035, now + 0.25, destination);
    } else if (name === "defeat") {
      [220, 196, 164.81, 130.81].forEach((freq, index) => {
        this.tone(freq, 1, "triangle", 0.06, now + index * 0.28, destination);
      });
    } else if (name === "door") {
      this.noise(0.55, 0.08, now, destination, 260);
      this.tone(82.41, 0.8, "sine", 0.06, now, destination, 55);
    } else if (name === "shop") {
      this.tone(880, 0.08, "triangle", 0.045, now, destination);
      this.tone(1174.66, 0.18, "triangle", 0.04, now + 0.07, destination);
    }
  }

  private startTheme(theme: Theme): void {
    if (!this.context || !this.musicBus) return;
    this.stopTheme();
    const config = THEMES[theme];
    const now = this.context.currentTime;
    this.droneNodes = config.pad.map((freq, index) => {
      const oscillator = this.context!.createOscillator();
      const gain = this.context!.createGain();
      const filter = this.context!.createBiquadFilter();
      oscillator.type = index === 0 ? "sine" : config.wave;
      oscillator.frequency.value = freq;
      oscillator.detune.value = index * 4 - 3;
      filter.type = "lowpass";
      filter.frequency.value = config.battle ? 540 : 360;
      gain.gain.value = 0;
      gain.gain.setTargetAtTime(index === 0 ? 0.026 : 0.012, now, 1.8);
      oscillator.connect(filter);
      filter.connect(gain);
      gain.connect(this.musicBus!);
      oscillator.start();
      return oscillator;
    });

    this.noteIndex = 0;
    const playBar = () => {
      if (!this.context || !this.musicBus || this.theme !== theme) return;
      const at = this.context.currentTime + 0.05;
      const noteCount = config.battle ? 4 : 2;
      for (let i = 0; i < noteCount; i++) {
        const note = config.notes[(this.noteIndex + i * 2) % config.notes.length];
        const octave = this.noteIndex % 3 === 0 && i === noteCount - 1 ? 2 : 1;
        this.tone(
          note * octave,
          config.battle ? 0.34 : 1.4,
          config.wave,
          config.battle ? 0.014 : 0.018,
          at + i * (config.battle ? 0.24 : 0.7),
          this.musicBus
        );
      }
      if (config.battle) {
        const beatCount = theme === "boss" ? 4 : 3;
        for (let i = 0; i < beatCount; i++) {
          this.drum(at + i * (config.beat / 1000 / beatCount), theme === "boss" ? 0.15 : 0.09);
        }
      }
      this.noteIndex += 1;
    };
    playBar();
    this.loopTimer = window.setInterval(playBar, config.beat);
  }

  private stopTheme(): void {
    if (this.loopTimer) window.clearInterval(this.loopTimer);
    this.loopTimer = undefined;
    const context = this.context;
    const now = context?.currentTime ?? 0;
    for (const oscillator of this.droneNodes) {
      try {
        oscillator.stop(now + 0.25);
      } catch {
        // The oscillator may already be stopped.
      }
    }
    this.droneNodes = [];
  }

  private tone(
    frequency: number,
    duration: number,
    wave: OscillatorType,
    volume: number,
    when: number,
    destination: AudioNode,
    endFrequency?: number
  ): void {
    if (!this.context) return;
    const oscillator = this.context.createOscillator();
    const gain = this.context.createGain();
    oscillator.type = wave;
    oscillator.frequency.setValueAtTime(Math.max(20, frequency), when);
    if (endFrequency) {
      oscillator.frequency.exponentialRampToValueAtTime(
        Math.max(20, endFrequency),
        when + duration
      );
    }
    gain.gain.setValueAtTime(0.0001, when);
    gain.gain.exponentialRampToValueAtTime(Math.max(0.0002, volume), when + 0.015);
    gain.gain.exponentialRampToValueAtTime(0.0001, when + duration);
    oscillator.connect(gain);
    gain.connect(destination);
    oscillator.start(when);
    oscillator.stop(when + duration + 0.03);
  }

  private chord(
    frequencies: number[],
    duration: number,
    volume: number,
    when: number,
    destination: AudioNode
  ): void {
    frequencies.forEach((frequency, index) => {
      this.tone(
        frequency,
        duration,
        "sine",
        volume,
        when + index * 0.03,
        destination
      );
    });
  }

  private noise(
    duration: number,
    volume: number,
    when: number,
    destination: AudioNode,
    cutoff: number
  ): void {
    if (!this.context) return;
    const frameCount = Math.ceil(this.context.sampleRate * duration);
    const buffer = this.context.createBuffer(1, frameCount, this.context.sampleRate);
    const data = buffer.getChannelData(0);
    for (let i = 0; i < data.length; i++) {
      data[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / data.length, 2);
    }
    const source = this.context.createBufferSource();
    const filter = this.context.createBiquadFilter();
    const gain = this.context.createGain();
    source.buffer = buffer;
    filter.type = "lowpass";
    filter.frequency.value = cutoff;
    gain.gain.value = volume;
    source.connect(filter);
    filter.connect(gain);
    gain.connect(destination);
    source.start(when);
  }

  private drum(when: number, volume: number): void {
    if (!this.context || !this.musicBus) return;
    const oscillator = this.context.createOscillator();
    const gain = this.context.createGain();
    oscillator.type = "sine";
    oscillator.frequency.setValueAtTime(86, when);
    oscillator.frequency.exponentialRampToValueAtTime(38, when + 0.18);
    gain.gain.setValueAtTime(volume, when);
    gain.gain.exponentialRampToValueAtTime(0.0001, when + 0.23);
    oscillator.connect(gain);
    gain.connect(this.musicBus);
    oscillator.start(when);
    oscillator.stop(when + 0.25);
  }

  private createImpulse(duration: number, decay: number): AudioBuffer {
    const context = this.context!;
    const length = Math.floor(context.sampleRate * duration);
    const impulse = context.createBuffer(2, length, context.sampleRate);
    for (let channel = 0; channel < 2; channel++) {
      const data = impulse.getChannelData(channel);
      for (let i = 0; i < length; i++) {
        data[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / length, decay);
      }
    }
    return impulse;
  }
}

export const audio = new AudioEngine();
