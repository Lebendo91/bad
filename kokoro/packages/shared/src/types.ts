import type { ArtworkSubject } from './artwork.ts';

// Contrats partagés entre le serveur (simulation, IA) et le client (rendu, UI).
// Toutes les valeurs psychologiques sont normalisées : besoins 0..100, émotions et traits 0..1.

export const NEED_KEYS = ['hunger', 'thirst', 'energy', 'fun', 'social'] as const;
export type NeedKey = (typeof NEED_KEYS)[number];
/** 100 = besoin totalement satisfait, 0 = besoin criant. */
export type Needs = Record<NeedKey, number>;

export const EMOTION_KEYS = ['joy', 'sadness', 'loneliness', 'excitement', 'fatigue', 'curiosity', 'frustration', 'serenity'] as const;
export type EmotionKey = (typeof EMOTION_KEYS)[number];
export type Emotions = Record<EmotionKey, number>;

export const TRAIT_KEYS = ['shyness', 'curiosity', 'kindness', 'humor', 'energy', 'sociability', 'creativity', 'sensitivity'] as const;
export type TraitKey = (typeof TRAIT_KEYS)[number];
export type Traits = Record<TraitKey, number>;

export const INTEREST_TAGS = ['reading', 'drawing', 'nature', 'music', 'cooking', 'games', 'stars'] as const;
export type InterestTag = (typeof INTEREST_TAGS)[number];
export type Interests = Record<InterestTag, number>;

/** L'atelier est la pièce principale (la première qu'on découvre) ; les autres pièces suivent. */
export const ROOM_IDS = ['atelier', 'bedroom', 'living', 'kitchen', 'garden'] as const;
export type RoomId = (typeof ROOM_IDS)[number];

export const DAY_PHASES = ['morning', 'afternoon', 'evening', 'night'] as const;
export type DayPhase = (typeof DAY_PHASES)[number];

/** Animations corporelles. Le moteur de rendu doit toutes les implémenter. */
export const ANIMATION_KEYS = [
  'idle',
  'walk',
  'run',
  'sleep',
  'wake',
  'joy',
  'sad',
  'angry',
  'surprise',
  'think',
  'talk',
  'eat',
  'drink',
  'read',
  'draw',
  'play',
  'sit',
  'water',
  /** Regarder un objet de près (se pencher, main au menton). */
  'observe',
] as const;
export type AnimationKey = (typeof ANIMATION_KEYS)[number];

/** Expressions faciales, indépendantes de l'animation corporelle. */
export const EXPRESSIONS = [
  'neutral',
  'happy',
  'joyful',
  'sad',
  'angry',
  'surprised',
  'thinking',
  'sleepy',
  'asleep',
  'shy',
  'curious',
  'content',
  'bored',
] as const;
export type Expression = (typeof EXPRESSIONS)[number];

export const ACTIVITY_KINDS = [
  'idle',
  'sleep',
  'nap',
  'eat',
  'drink',
  'read',
  'draw',
  'play',
  'listen_music',
  'relax',
  'watch_clouds',
  'stargaze',
  'water_plants',
  'cook',
  'explore',
  'daydream',
  'greet_user',
  'observe',
] as const;
export type ActivityKind = (typeof ACTIVITY_KINDS)[number];

export type HairStyle = 'bob' | 'twintails' | 'fluffy' | 'spiky';
export type Accessory = 'none' | 'ribbon' | 'beret' | 'flower' | 'cat_ears' | 'star_clip' | 'witch_hat';
/** Coupe de la tenue (la couleur reste `outfitColor`). Absente des personnages plus anciens : `dress`. */
export type OutfitStyle = 'dress' | 'witch' | 'smock';
export const OUTFIT_STYLES: OutfitStyle[] = ['dress', 'witch', 'smock'];
export const HAIR_STYLES: HairStyle[] = ['bob', 'twintails', 'fluffy', 'spiky'];
export const ACCESSORIES: Accessory[] = ['none', 'ribbon', 'beret', 'flower', 'cat_ears', 'star_clip', 'witch_hat'];

export interface Appearance {
  hairStyle: HairStyle;
  hairColor: string;
  eyeColor: string;
  skinTone: string;
  outfitColor: string;
  accentColor: string;
  accessory: Accessory;
  outfitStyle?: OutfitStyle;
}

export interface Identity {
  /** Âge fictif, exprimé de façon poétique (« 7 printemps »). */
  ageLabel: string;
  pronoun: 'il' | 'elle' | 'iel';
  bio: string;
  likes: string[];
  dislikes: string[];
  dream: string;
  favoriteColor: string;
  catchphrase: string;
}

export interface TravelView {
  fromRoom: RoomId;
  fromX: number;
  departAt: string;
  arriveAt: string;
  mode: 'walk' | 'run';
}

export interface ActivityView {
  id: string;
  kind: ActivityKind;
  label: string;
  roomId: RoomId;
  objectId: string | null;
  /** Position horizontale normalisée (0 = bord gauche de la pièce, 1 = bord droit). */
  x: number;
  animation: AnimationKey;
  /** Début de la phase « en train de faire » (après le trajet). */
  startedAt: string;
  endsAt: string;
  travel: TravelView | null;
  /** Dessin en cours (activité « draw ») : la toile se remplit de startedAt à endsAt. */
  creation: CreationInProgress | null;
}

export interface MoodView {
  label: string;
  /** -1 (très négatif) .. 1 (très positif) */
  valence: number;
  /** 0 (calme) .. 1 (agité) */
  arousal: number;
  expression: Expression;
  dominant: EmotionKey;
}

export interface RelationshipView {
  affection: number;
  trust: number;
  familiarity: number;
  level: number;
  title: string;
  daysTogether: number;
  streakDays: number;
}

export interface CharacterView {
  id: string;
  name: string | null;
  status: 'egg' | 'alive';
  appearance: Appearance;
  identity: Identity;
  traits: Traits;
  interests: Interests;
  emotions: Emotions;
  needs: Needs;
  mood: MoodView;
  activity: ActivityView;
  relationship: RelationshipView;
  dayPhase: DayPhase;
  createdAt: string;
  serverTime: string;
}

/** Habitude marquante : activité fréquente à un moment de la journée. */
export interface HabitView {
  kind: ActivityKind;
  label: string;
  phase: DayPhase;
  count: number;
}

export interface ProfileView {
  temperament: string;
  traitLabels: Record<TraitKey, string>;
  passions: InterestTag[];
  habits: HabitView[];
  stats: {
    daysTogether: number;
    totalMessages: number;
    giftsReceived: number;
    memories: number;
    activitiesDone: number;
    bornAt: string | null;
  };
}

export interface WorldObjectView {
  id: string;
  itemId: string;
  roomId: RoomId;
  slotId: string;
  usesLeft: number | null;
  gifted: boolean;
}

/** Objet rangé dans une pièce : pas d'emplacement visible, mais toujours utilisable par le personnage. */
export interface StoredObjectView {
  id: string;
  itemId: string;
  roomId: RoomId;
  usesLeft: number | null;
  gifted: boolean;
}

export interface RoomView {
  id: RoomId;
  name: string;
  wallpaper: string;
  floor: string;
  /** Objets posés sur un emplacement visible (dessinés dans la scène). */
  objects: WorldObjectView[];
  stored: StoredObjectView[];
}

export interface WorldView {
  rooms: RoomView[];
  /** Dernières créations, épinglées sur la corde à dessins de l'atelier (la plus récente en premier). */
  artworks: ArtworkView[];
}

export interface InventoryItemView {
  id: string;
  itemId: string;
  quantity: number;
}

export interface AbsenceSummary {
  awayMinutes: number;
  highlights: string[];
}

export type MemoryType = 'episodic' | 'semantic' | 'personal';

export interface MemoryView {
  id: string;
  type: MemoryType;
  kind: string;
  content: string;
  importance: number;
  occurredAt: string;
  pinned: boolean;
}

export interface MessageView {
  id: string;
  role: 'user' | 'character' | 'system';
  content: string;
  expression: Expression | null;
  createdAt: string;
  initiative: boolean;
  /** 'ai' = réponse générée, 'script' = réaction écrite à l'avance (IA absente ou indisponible). */
  source: 'ai' | 'script' | 'user';
  /** Création montrée avec ce message (« Regarde ce que j'ai fait ! »). */
  artwork: ArtworkView | null;
}

/** Résultat d'un échange de conversation (fin du flux SSE). */
export interface ChatTurnView {
  userMessage: MessageView;
  reply: MessageView;
  character: CharacterView;
  /** Raison pour laquelle l'IA n'a pas répondu (null si elle a répondu). */
  aiFailure: string | null;
  /** Ce que le personnage a décidé de faire pendant l'échange (null : il n'a fait que parler). */
  action: ChatActionView | null;
}

/** Intention exprimée par le personnage, et si la simulation l'a réellement lancée. */
export interface ChatActionView {
  kind: ActivityKind;
  /** Sorte d'objet du catalogue (« easel »), ou null pour une activité sans objet. */
  itemId: string | null;
  /** false : l'intention n'était pas faisable à cet instant, rien n'a été lancé. */
  executed: boolean;
}

export interface NotificationView {
  id: string;
  kind: string;
  title: string;
  body: string;
  createdAt: string;
  readAt: string | null;
}

export interface UserSettings {
  timezone: string;
  notificationFrequency: 'off' | 'rare' | 'normal';
  reducedMotion: boolean;
  sound: boolean;
}

export interface UserView {
  id: string;
  email: string;
  displayName: string;
  stars: number;
  settings: UserSettings;
}

export interface AiStatusView {
  configured: boolean;
  /** Dernière erreur connue côté fournisseur, sans détail sensible. */
  degraded: boolean;
}

/** Bulle de parole courte affichée au-dessus du personnage. */
export interface BubbleView {
  text: string;
  expression: Expression;
  reaction: AnimationKey | null;
  /** 'ai' = généré par le modèle, 'script' = réplique écrite (mode sans IA ou réaction réflexe). */
  source: 'ai' | 'script';
  /** Le personnage montre une de ses créations (« Regarde ce que j'ai fait ! »). */
  artwork?: ArtworkView | null;
}

/** Une création réellement réalisée par le personnage (activité « dessiner » menée à son terme). */
export interface ArtworkView {
  id: string;
  subject: ArtworkSubject;
  /** Graine du dessin : avec le sujet, elle détermine entièrement l'image (voir drawArtwork). */
  seed: number;
  title: string;
  /** Objet avec lequel il a été fait (chevalet, carnet…), s'il existe encore. */
  itemId: string | null;
  createdAt: string;
}

/** Dessin en cours sur le chevalet (ou le carnet) : la toile se remplit avec l'avancement. */
export interface CreationInProgress {
  subject: ArtworkSubject;
  seed: number;
  title: string;
}

/** Ligne du journal de vie (narration discrète des événements importants). */
export interface JournalEntryView {
  id: string;
  at: string;
  kind: 'activity' | 'artwork' | 'passion' | 'discovery' | 'gift' | 'visit' | 'depleted';
  text: string;
  artworkId: string | null;
}

export interface ShopItemView {
  itemId: string;
  price: number;
  unlockLevel: number;
  unlocked: boolean;
  /** Quantité déjà possédée dans l'inventaire. */
  owned: number;
}

/** Réponse commune aux actions qui modifient le monde ou le personnage. */
export interface ActionResult {
  character: CharacterView;
  world: WorldView;
  inventory: InventoryItemView[];
  stars: number;
  bubble: BubbleView | null;
}

export type InteractionKind = 'pat' | 'suggest';

/** Messages poussés par le serveur sur le WebSocket. */
export type ServerEvent =
  | { type: 'state'; character: CharacterView }
  | { type: 'world'; world: WorldView }
  | { type: 'bubble'; bubble: BubbleView }
  | { type: 'message'; message: MessageView }
  | { type: 'notification'; notification: NotificationView }
  | { type: 'stars'; stars: number };

/** Ce qui s'est passé pendant l'absence de l'utilisateur (tiré de la simulation, jamais inventé). */
export interface AbsenceView {
  awayMinutes: number;
  /** Phrases à la première personne : passions, moments marquants, objets terminés. */
  highlights: string[];
  /** Activités terminées pendant l'absence, des plus fréquentes aux plus rares. */
  activities: { kind: ActivityKind; count: number }[];
  /** Notifications créées pendant l'absence. */
  newNotifications: number;
}

/** Récompense de la première visite du jour. */
export interface RewardView {
  gained: number;
  stars: number;
  streakDays: number;
}

/** Réponse à l'ouverture de l'application (ou au retour sur l'onglet). */
export interface VisitView {
  character: CharacterView | null;
  absence: AbsenceView | null;
  reward: RewardView | null;
  /** Accueil du personnage (généré si l'IA répond, sinon écrit à l'avance). */
  bubble: BubbleView | null;
  unreadNotifications: number;
}

/** Nouveautés à afficher : prises de parole spontanées et notifications non lues. */
export interface FeedView {
  messages: MessageView[];
  notifications: NotificationView[];
  unreadNotifications: number;
}
