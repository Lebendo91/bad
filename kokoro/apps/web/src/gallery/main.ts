import {
  type Accessory,
  type AnimationKey,
  type Appearance,
  DAY_PHASES,
  type DayPhase,
  EXPRESSIONS,
  type Expression,
  type HairStyle,
  type OutfitStyle,
  ROOM_IDS,
  ROOM_THEME_OPTIONS,
  ROOMS,
  type RoomId,
  type WorldView,
} from '@kokoro/shared';
import { PHASE_HOUR } from '../world/time/sky';
import { WorldRenderer } from '../world/WorldRenderer';
import { type AnimationPreset, buildCharacter, buildWorld, DECOR_SETS, DEFAULT_APPEARANCE, PRESETS } from './fixtures';
import { mountShowcase, type ShowcaseView } from './showcase';

/**
 * Galerie de développement du moteur de rendu. Tout l'état est lisible dans l'URL
 * pour permettre des captures automatisées, par exemple :
 * gallery.html?room=kitchen&phase=night&anim=read&expr=happy&hair=twintails&acc=beret
 */

const VIEWS = ['world', 'faces', 'hair', 'acc', 'anims', 'items'] as const;
type View = (typeof VIEWS)[number];
const HAIRS: HairStyle[] = ['bob', 'twintails', 'fluffy', 'spiky'];
const ACCESSORIES: Accessory[] = ['none', 'ribbon', 'beret', 'flower', 'cat_ears', 'star_clip', 'witch_hat'];
const OUTFITS: OutfitStyle[] = ['dress', 'witch', 'smock'];
const REACTIONS: { label: string; animation: AnimationKey; expression: Expression }[] = [
  { label: 'Joie', animation: 'joy', expression: 'joyful' },
  { label: 'Surprise', animation: 'surprise', expression: 'surprised' },
  { label: 'Tristesse', animation: 'sad', expression: 'sad' },
  { label: 'Colère', animation: 'angry', expression: 'angry' },
  { label: 'Timide', animation: 'idle', expression: 'shy' },
];

interface State {
  view: View;
  room: RoomId | 'follow';
  phase: DayPhase;
  hour: number | null;
  preset: string;
  expr: Expression;
  appearance: Appearance;
  set: number;
  decor: boolean;
  talk: boolean;
  think: boolean;
  reduced: boolean;
  ui: boolean;
  wall: string | null;
  floor: string | null;
}

const oneOf = <T extends string>(list: readonly T[], value: string | null, fallback: T): T =>
  value !== null && (list as readonly string[]).includes(value) ? (value as T) : fallback;

const color = (value: string | null, fallback: string): string => {
  if (!value) return fallback;
  const v = value.startsWith('#') ? value : `#${value}`;
  return /^#[0-9a-fA-F]{6}$/.test(v) ? v : fallback;
};

function readState(): State {
  const q = new URLSearchParams(location.search);
  const presetKeys = Object.keys(PRESETS);
  const anim = q.get('preset') ?? q.get('anim');
  const hour = q.get('hour');
  const room = q.get('room');
  return {
    view: oneOf(VIEWS, q.get('view'), 'world'),
    room: room === null || room === 'follow' ? 'follow' : oneOf(ROOM_IDS, room, 'bedroom'),
    phase: oneOf(DAY_PHASES, q.get('phase'), 'afternoon'),
    hour: hour !== null && Number.isFinite(Number(hour)) ? Number(hour) : null,
    preset: oneOf(presetKeys, anim, 'idle'),
    expr: oneOf(EXPRESSIONS, q.get('expr'), 'happy'),
    appearance: {
      hairStyle: oneOf(HAIRS, q.get('hair'), DEFAULT_APPEARANCE.hairStyle),
      accessory: oneOf(ACCESSORIES, q.get('acc'), DEFAULT_APPEARANCE.accessory),
      hairColor: color(q.get('hairColor'), DEFAULT_APPEARANCE.hairColor),
      eyeColor: color(q.get('eyeColor'), DEFAULT_APPEARANCE.eyeColor),
      skinTone: color(q.get('skin'), DEFAULT_APPEARANCE.skinTone),
      outfitColor: color(q.get('outfit'), DEFAULT_APPEARANCE.outfitColor),
      accentColor: color(q.get('accent'), DEFAULT_APPEARANCE.accentColor),
      outfitStyle: oneOf(OUTFITS, q.get('style'), DEFAULT_APPEARANCE.outfitStyle ?? 'dress'),
    },
    set: Math.max(0, Math.min(DECOR_SETS.length - 1, Number(q.get('set') ?? 0) || 0)),
    decor: q.get('decor') === '1',
    talk: q.get('talk') === '1',
    think: q.get('think') === '1',
    reduced: q.get('reduced') === '1',
    ui: q.get('ui') !== '0',
    wall: q.get('wall'),
    floor: q.get('floor'),
  };
}

function writeState(s: State): void {
  const q = new URLSearchParams();
  if (s.view !== 'world') q.set('view', s.view);
  q.set('room', s.room);
  q.set('phase', s.phase);
  if (s.hour !== null) q.set('hour', String(s.hour));
  q.set('anim', s.preset);
  q.set('expr', s.expr);
  q.set('hair', s.appearance.hairStyle);
  q.set('acc', s.appearance.accessory);
  if (s.appearance.outfitStyle) q.set('style', s.appearance.outfitStyle);
  const def = DEFAULT_APPEARANCE;
  if (s.appearance.hairColor !== def.hairColor) q.set('hairColor', s.appearance.hairColor.slice(1));
  if (s.appearance.eyeColor !== def.eyeColor) q.set('eyeColor', s.appearance.eyeColor.slice(1));
  if (s.appearance.skinTone !== def.skinTone) q.set('skin', s.appearance.skinTone.slice(1));
  if (s.appearance.outfitColor !== def.outfitColor) q.set('outfit', s.appearance.outfitColor.slice(1));
  if (s.appearance.accentColor !== def.accentColor) q.set('accent', s.appearance.accentColor.slice(1));
  if (s.set) q.set('set', String(s.set));
  if (s.decor) q.set('decor', '1');
  if (s.talk) q.set('talk', '1');
  if (s.think) q.set('think', '1');
  if (s.reduced) q.set('reduced', '1');
  if (!s.ui) q.set('ui', '0');
  if (s.wall) q.set('wall', s.wall);
  if (s.floor) q.set('floor', s.floor);
  history.replaceState(null, '', `${location.pathname}?${q.toString()}`);
}

const state = readState();
const panel = document.getElementById('panel') as HTMLElement;
const stage = document.getElementById('stage') as HTMLElement;
if (!state.ui) document.body.classList.add('no-ui');

let renderer: WorldRenderer | null = null;
let disposeShowcase: (() => void) | null = null;
let world: WorldView | null = null;
let travelTimer = 0;
const logLines: string[] = [];

function log(line: string): void {
  logLines.unshift(line);
  logLines.length = Math.min(logLines.length, 6);
  const el = document.getElementById('log');
  if (el) el.textContent = logLines.join('\n');
}

function themedRoom(): RoomId {
  return state.room === 'follow' ? (PRESETS[state.preset]?.room ?? 'bedroom') : state.room;
}

/**
 * Préréglage effectif : si une pièce précise est demandée (ex. `room=kitchen&anim=read`),
 * l'animation y est jouée, sans objet si celui du préréglage appartient à une autre pièce.
 */
function currentPreset(): AnimationPreset {
  const base = PRESETS[state.preset] ?? (PRESETS.idle as AnimationPreset);
  if (state.room === 'follow' || state.room === base.room) return base;
  const slotInRoom = base.object && ROOMS[state.room].slots.some((sl) => sl.id === base.object?.slotId);
  return { ...base, room: state.room, x: slotInRoom ? base.x : 0.5, object: slotInRoom ? base.object : undefined };
}

function applyWorld(): void {
  if (!renderer) return;
  const preset = currentPreset();
  const built = buildWorld({
    set: state.set,
    ensure: preset.object,
    theme: { room: themedRoom(), wallpaper: state.wall ?? undefined, floor: state.floor ?? undefined },
  });
  if (built.rejected.length) log(`Placements refusés : ${built.rejected.join(', ')}`);
  world = built.world;
  renderer.setWorld(world);
}

function applyCharacter(): void {
  if (!renderer || !world) return;
  const preset = currentPreset();
  window.clearTimeout(travelTimer);
  let from = { room: preset.room, x: 0.12 };
  let to = { room: preset.room, x: preset.x };
  const send = (): void => {
    if (!renderer || !world) return;
    const character = buildCharacter({
      appearance: state.appearance,
      expression: state.expr,
      phase: state.phase,
      preset,
      world,
      travelFrom: preset.travel ? from : undefined,
      travelTo: preset.travel ? to : undefined,
    });
    renderer.setCharacter(character);
    const travel = character.activity.travel;
    if (travel) {
      // Aller-retour en boucle pour observer la marche et la course.
      const ms = Date.parse(travel.arriveAt) - Date.now() + 700;
      travelTimer = window.setTimeout(() => {
        [from, to] = [to, from];
        send();
      }, ms);
    }
  };
  send();
}

function applyClock(): void {
  renderer?.setClock(state.phase, state.hour ?? PHASE_HOUR[state.phase]);
}

async function mount(): Promise<void> {
  disposeShowcase?.();
  disposeShowcase = null;
  renderer?.destroy();
  renderer = null;
  window.clearTimeout(travelTimer);
  stage.replaceChildren();
  delete document.body.dataset.ready;

  if (state.view !== 'world') {
    disposeShowcase = await mountShowcase(stage, state.view as ShowcaseView, state.appearance, state.expr, state.reduced);
  } else {
    renderer = await WorldRenderer.create({
      container: stage,
      reducedMotion: state.reduced,
      onObjectTap: (id, a) => log(`objet ${id} @ ${Math.round(a.x)},${Math.round(a.y)}`),
      onCharacterTap: (a) => {
        log(`personnage @ ${Math.round(a.x)},${Math.round(a.y)}`);
        renderer?.playReaction('joy', 'joyful', 1800);
      },
      onSlotTap: (room, slot) => log(`emplacement ${room}/${slot}`),
      onViewedRoomChange: (room) => {
        log(`pièce affichée : ${room}`);
        syncControls();
      },
    });
    applyWorld();
    applyClock();
    applyCharacter();
    renderer.setViewedRoom(state.room);
    renderer.setDecorMode(state.decor);
    renderer.setTalking(state.talk);
    renderer.setThinking(state.think);
  }
  requestAnimationFrame(() =>
    requestAnimationFrame(() => {
      document.body.dataset.ready = '1';
    }),
  );
}

// ——— Panneau de contrôle ———

const controls = new Map<string, HTMLSelectElement | HTMLInputElement>();

function select(parent: HTMLElement, key: string, text: string, options: readonly string[], value: string, onChange: (v: string) => void): void {
  const label = document.createElement('label');
  label.textContent = text;
  const el = document.createElement('select');
  el.name = key;
  for (const o of options) {
    const opt = document.createElement('option');
    opt.value = o;
    opt.textContent = o === '' ? '(par défaut)' : o;
    el.append(opt);
  }
  el.value = value;
  el.addEventListener('change', () => onChange(el.value));
  label.append(el);
  parent.append(label);
  controls.set(key, el);
}

function colorInput(parent: HTMLElement, key: keyof Appearance, text: string): void {
  const label = document.createElement('label');
  label.textContent = text;
  const el = document.createElement('input');
  el.type = 'color';
  el.name = key;
  el.value = String(state.appearance[key]);
  el.addEventListener('input', () => {
    state.appearance = { ...state.appearance, [key]: el.value };
    refreshCharacter();
  });
  label.append(el);
  parent.append(label);
  controls.set(key, el);
}

function button(parent: HTMLElement, text: string, onClick: () => void, pressed?: () => boolean): HTMLButtonElement {
  const b = document.createElement('button');
  b.type = 'button';
  b.textContent = text;
  const sync = (): void => {
    if (pressed) b.setAttribute('aria-pressed', String(pressed()));
  };
  sync();
  b.addEventListener('click', () => {
    onClick();
    sync();
  });
  parent.append(b);
  return b;
}

function group(title: string): HTMLFieldSetElement {
  const fs = document.createElement('fieldset');
  const lg = document.createElement('legend');
  lg.textContent = title;
  fs.append(lg);
  panel.append(fs);
  return fs;
}

function refreshCharacter(): void {
  writeState(state);
  if (state.view === 'world') applyCharacter();
  else void mount();
}

function syncControls(): void {
  const room = controls.get('room');
  if (room && renderer && state.room === 'follow') room.title = `affichée : ${renderer.getViewedRoom()}`;
}

function buildPanel(): void {
  const h1 = document.createElement('h1');
  h1.textContent = 'Galerie du monde';
  panel.append(h1);

  const scene = group('Scène');
  select(scene, 'view', 'Vue', VIEWS, state.view, (v) => {
    state.view = v as View;
    writeState(state);
    void mount();
  });
  select(scene, 'room', 'Pièce', ['follow', ...ROOM_IDS], state.room, (v) => {
    state.room = v as RoomId | 'follow';
    writeState(state);
    applyWorld();
    applyCharacter();
    renderer?.setViewedRoom(state.room);
  });
  select(scene, 'phase', 'Moment', DAY_PHASES, state.phase, (v) => {
    state.phase = v as DayPhase;
    state.hour = null;
    writeState(state);
    applyClock();
  });
  select(
    scene,
    'set',
    'Décor',
    DECOR_SETS.map((_, i) => String(i)),
    String(state.set),
    (v) => {
      state.set = Number(v);
      writeState(state);
      applyWorld();
      applyCharacter();
    },
  );
  const themes = ROOM_THEME_OPTIONS[themedRoom()];
  select(scene, 'wall', 'Papier peint', ['', ...themes.wallpapers], state.wall ?? '', (v) => {
    state.wall = v || null;
    writeState(state);
    applyWorld();
  });
  select(scene, 'floor', 'Sol', ['', ...themes.floors], state.floor ?? '', (v) => {
    state.floor = v || null;
    writeState(state);
    applyWorld();
  });

  const anim = group('Personnage');
  select(anim, 'anim', 'Animation', Object.keys(PRESETS), state.preset, (v) => {
    state.preset = v;
    writeState(state);
    applyWorld();
    applyCharacter();
  });
  select(anim, 'expr', 'Expression', EXPRESSIONS, state.expr, (v) => {
    state.expr = v as Expression;
    refreshCharacter();
  });
  select(anim, 'hair', 'Coiffure', HAIRS, state.appearance.hairStyle, (v) => {
    state.appearance = { ...state.appearance, hairStyle: v as HairStyle };
    refreshCharacter();
  });
  select(anim, 'acc', 'Accessoire', ACCESSORIES, state.appearance.accessory, (v) => {
    state.appearance = { ...state.appearance, accessory: v as Accessory };
    refreshCharacter();
  });
  colorInput(anim, 'hairColor', 'Cheveux');
  colorInput(anim, 'eyeColor', 'Yeux');
  colorInput(anim, 'skinTone', 'Peau');
  colorInput(anim, 'outfitColor', 'Tenue');
  colorInput(anim, 'accentColor', 'Accent');

  const react = group('Réactions');
  for (const r of REACTIONS) button(react, r.label, () => renderer?.playReaction(r.animation, r.expression, 2200));
  button(
    react,
    'Parle',
    () => {
      state.talk = !state.talk;
      writeState(state);
      renderer?.setTalking(state.talk);
    },
    () => state.talk,
  );
  button(
    react,
    'Réfléchit',
    () => {
      state.think = !state.think;
      writeState(state);
      renderer?.setThinking(state.think);
    },
    () => state.think,
  );

  const modes = group('Modes');
  button(
    modes,
    'Décoration',
    () => {
      state.decor = !state.decor;
      writeState(state);
      renderer?.setDecorMode(state.decor);
    },
    () => state.decor,
  );
  button(
    modes,
    'Mouvement réduit',
    () => {
      state.reduced = !state.reduced;
      writeState(state);
      renderer?.setReducedMotion(state.reduced);
    },
    () => state.reduced,
  );

  const logBox = group('Événements');
  const pre = document.createElement('div');
  pre.id = 'log';
  pre.setAttribute('aria-live', 'polite');
  logBox.append(pre);
}

declare global {
  interface Window {
    __gallery?: { renderer: () => WorldRenderer | null };
  }
}
window.__gallery = { renderer: () => renderer };

buildPanel();
writeState(state);
void mount();
