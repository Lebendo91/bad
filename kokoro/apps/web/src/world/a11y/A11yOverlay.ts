/** Cible accessible : zone (pixels CSS du conteneur), libellé et action. */
export interface A11yTarget {
  key: string;
  label: string;
  x: number;
  y: number;
  w: number;
  h: number;
  activate(): void;
}

const FOCUS_RING = '0 0 0 3px #fffbf6, 0 0 0 6px #7a62c9';

/**
 * Calque de boutons transparents posés sur les éléments du canevas.
 * Le canevas n'est pas atteignable au clavier : ces boutons rendent le personnage,
 * les objets et les emplacements focalisables (Tab) et activables (Entrée, Espace),
 * avec un nom lisible par les lecteurs d'écran. La souris passe au travers.
 */
export class A11yOverlay {
  readonly element: HTMLDivElement;
  private readonly buttons = new Map<string, { el: HTMLButtonElement; target: A11yTarget; style: string }>();
  private order = '';

  constructor(label: string) {
    this.element = document.createElement('div');
    this.element.setAttribute('role', 'group');
    this.element.setAttribute('aria-label', label);
    Object.assign(this.element.style, { position: 'absolute', inset: '0', pointerEvents: 'none', overflow: 'hidden' });
  }

  sync(targets: readonly A11yTarget[]): void {
    const seen = new Set<string>();
    for (const target of targets) {
      seen.add(target.key);
      let entry = this.buttons.get(target.key);
      if (!entry) {
        entry = { el: this.createButton(target.key), target, style: '' };
        this.buttons.set(target.key, entry);
      }
      entry.target = target;
      if (entry.el.getAttribute('aria-label') !== target.label) entry.el.setAttribute('aria-label', target.label);
      const style = `${Math.round(target.x)},${Math.round(target.y)},${Math.round(target.w)},${Math.round(target.h)}`;
      if (style !== entry.style) {
        entry.style = style;
        Object.assign(entry.el.style, {
          left: `${Math.round(target.x)}px`,
          top: `${Math.round(target.y)}px`,
          width: `${Math.max(24, Math.round(target.w))}px`,
          height: `${Math.max(24, Math.round(target.h))}px`,
        });
      }
    }
    for (const [key, entry] of this.buttons) {
      if (!seen.has(key)) {
        entry.el.remove();
        this.buttons.delete(key);
      }
    }
    // Ordre de tabulation = ordre visuel (gauche → droite), sans déplacer l'élément focalisé inutilement.
    const order = targets.map((t) => t.key).join('|');
    if (order !== this.order) {
      this.order = order;
      for (const t of targets) {
        const entry = this.buttons.get(t.key);
        if (entry) this.element.append(entry.el);
      }
    }
  }

  destroy(): void {
    this.buttons.clear();
    this.element.remove();
  }

  private createButton(key: string): HTMLButtonElement {
    const el = document.createElement('button');
    el.type = 'button';
    el.dataset.worldTarget = key;
    Object.assign(el.style, {
      position: 'absolute',
      margin: '0',
      padding: '0',
      border: '0',
      borderRadius: '18px',
      background: 'transparent',
      color: 'transparent',
      pointerEvents: 'none',
      outline: 'none',
      cursor: 'pointer',
    });
    el.addEventListener('focus', () => {
      el.style.boxShadow = FOCUS_RING;
    });
    el.addEventListener('blur', () => {
      el.style.boxShadow = 'none';
    });
    el.addEventListener('click', (e) => {
      e.preventDefault();
      this.buttons.get(key)?.target.activate();
    });
    return el;
  }
}
