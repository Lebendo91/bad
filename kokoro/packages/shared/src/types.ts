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

export const ROOM_IDS = ['bedroom', 'living', 'kitchen', 'garden'] as const;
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
] as const;
export type ActivityKind = (typeof ACTIVITY_KINDS)[number];

export type HairStyle = 'bob' | 'twintails' | 'fluffy' | 'spiky';
export type Accessory = 'none' | 'ribbon' | 'beret' | 'flower' | 'cat_ears' | 'star_clip';

export interface Appearance {
  hairStyle: HairStyle;
  hairColor: string;
  eyeColor: string;
  skinTone: string;
  outfitColor: string;
  accentColor: string;
  accessory: Accessory;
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
}

/** Résultat d'un échange de conversation (fin du flux SSE). */
export interface ChatTurnView {
  userMessage: MessageView;
  reply: MessageView;
  character: CharacterView;
  /** Raison pour laquelle l'IA n'a pas répondu (null si elle a répondu). */
  aiFailure: string | null;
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
