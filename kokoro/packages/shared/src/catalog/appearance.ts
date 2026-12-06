/**
 * Teintes proposées pour l'apparence. La petite sorcière de départ pioche dans les premières
 * (cheveux bleus, tenue violette) ; le panneau de personnalisation propose toutes les teintes.
 * Le serveur n'accepte que ces valeurs : pas de couleur arbitraire envoyée par le client.
 */
export const WITCH_HAIR_COLORS = ['#8FB8E8', '#A3C4F3', '#7FA8DE', '#9CC9EE'] as const;
export const WITCH_OUTFIT_COLORS = ['#B9A0E0', '#A88BD8', '#C3ADE8', '#B49BE3'] as const;
export const WITCH_ACCENT_COLORS = ['#F7D774', '#F4B6C2', '#FFF1C2'] as const;

export const HAIR_COLORS = [...WITCH_HAIR_COLORS, '#F4B6C2', '#B9A5E3', '#A9D6E5', '#F9C6A8', '#F3E3B5', '#8D6E63', '#B5E0C8', '#5D4E6D'] as const;
export const EYE_COLORS = ['#7A6BC4', '#7E57C2', '#4FA3D9', '#C98A3D', '#E26D8F', '#4CAF8E', '#6B5B95'] as const;
export const SKIN_TONES = ['#FFE8D9', '#FCE3D6', '#F9D9C4', '#EEC3A3', '#D7A47F', '#B98260'] as const;
export const OUTFIT_COLORS = [...WITCH_OUTFIT_COLORS, '#F8C9D8', '#D8CCF0', '#C9E4F6', '#FDE7DC', '#FFFFFF', '#CDEBDD'] as const;
export const ACCENT_COLORS = [...WITCH_ACCENT_COLORS, '#F4A98A', '#EE93AA', '#8A72C4', '#7FB8D8'] as const;

/** Libellés de l'écran de personnalisation. */
export const OUTFIT_LABELS = { dress: 'Robe', witch: 'Robe de sorcière', smock: 'Blouse de peintre' } as const;
export const HAIR_LABELS = { bob: 'Carré', twintails: 'Couettes', fluffy: 'Bouclés', spiky: 'En épis' } as const;
export const ACCESSORY_LABELS = {
  none: 'Aucun',
  ribbon: 'Ruban',
  beret: 'Béret',
  flower: 'Fleur',
  cat_ears: 'Oreilles de chat',
  star_clip: 'Barrette étoile',
  witch_hat: 'Chapeau de sorcière',
} as const;
