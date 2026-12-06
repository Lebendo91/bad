import { ARTWORK_HEIGHT, ARTWORK_WIDTH, type ArtworkView, drawArtwork } from '@kokoro/shared';
import { useMemo } from 'react';

/**
 * Une création du personnage, redessinée à partir de son sujet et de sa graine (aucune image
 * stockée) : le même dessin que sur le chevalet et la corde à dessins de l'atelier.
 */
export function ArtworkImage({ artwork, className = '' }: { artwork: Pick<ArtworkView, 'subject' | 'seed' | 'title'>; className?: string }) {
  const drawing = useMemo(() => drawArtwork(artwork.subject, artwork.seed), [artwork.subject, artwork.seed]);
  return (
    <svg viewBox={`0 0 ${ARTWORK_WIDTH} ${ARTWORK_HEIGHT}`} role="img" aria-label={artwork.title} className={`block rounded-md ${className}`}>
      <rect width={ARTWORK_WIDTH} height={ARTWORK_HEIGHT} fill={drawing.background} />
      {drawing.shapes.map((shape, i) => (
        <path
          // L'ordre des formes est fixe pour un dessin donné : l'indice est une clé stable.
          // biome-ignore lint/suspicious/noArrayIndexKey: formes sans identifiant, ordre immuable.
          key={i}
          d={shape.d}
          fill={shape.fill ?? 'none'}
          stroke={shape.stroke ?? 'none'}
          strokeWidth={shape.strokeWidth}
          strokeLinecap="round"
          strokeLinejoin="round"
          opacity={shape.opacity ?? 1}
        />
      ))}
    </svg>
  );
}

/** Le dessin dans un petit cadre de bois clair, avec son titre. */
export function FramedArtwork({ artwork, caption = true }: { artwork: ArtworkView; caption?: boolean }) {
  return (
    <figure className="flex flex-col items-center gap-1.5">
      <div className="rounded-lg bg-[#e9d3b0] p-1.5 shadow-soft ring-1 ring-[#c9a77c]">
        <ArtworkImage artwork={artwork} className="w-full" />
      </div>
      {caption && <figcaption className="text-center text-sm font-bold leading-tight text-ink">{artwork.title}</figcaption>}
    </figure>
  );
}
