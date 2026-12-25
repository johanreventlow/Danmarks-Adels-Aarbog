import { useState } from 'react';
import { T } from '../../theme';
import { Lightbox } from '../Lightbox';
import type { WebFeedMediaItem } from '../../data/feedMedia';
import { SignedImg } from '../SignedImg';
import { AARBOGSFOTO_FILTER_ID } from './AarbogsfotoFilter';

// Nødbremse ved visningsproblemer med SVG-filteret i feedet (kræver en ny deploy).
// Filtret defineres af <AarbogsfotoFilter/> i FeedStreamView. Bruges striben et andet sted, skal filtret monteres
// dér også: et url(#…) til et filter, der ikke findes, kan få billedet til at forsvinde i browseren.
const VIS_AARBOGSFOTO_I_FEED = true;

export function FeedMediaStrip({ media }: { media: WebFeedMediaItem[] }) {
  const [openIndex, setOpenIndex] = useState<number | null>(null);
  if (media.length === 0) return null;

  return (
    <>
      <div style={{ display: 'flex', overflowX: 'auto', scrollSnapType: 'x mandatory', gap: 8, overscrollBehaviorInline: 'contain', marginTop: 14 }}>
        {media.map((item, index) => {
          const label = item.titel || item.slags || 'medie';
          // Alle billedtyper får tonen, også våben (ét samlet udtryk); lightboxen viser originalen.
          const filter = VIS_AARBOGSFOTO_I_FEED ? `url(#${AARBOGSFOTO_FILTER_ID})` : undefined;
          return (
            <button
              key={item.id}
              type="button"
              aria-label={`Åbn billede: ${label}`}
              onClick={(event) => { event.stopPropagation(); setOpenIndex(index); }}
              style={{ flex: '0 0 auto', minWidth: 80, maxWidth: '100%', border: `1px solid ${T.line}`, padding: 0, background: T.surfaceSunken, borderRadius: 10, cursor: 'zoom-in', overflow: 'hidden', scrollSnapAlign: 'start' }}
            >
              {/* Højden er fast, så billedet hentes først, når læseren nærmer sig bladet (#622). */}
              <SignedImg loading="lazy" src={item.mediumUrl} alt={item.altTekst || label} style={{ width: 'auto', maxWidth: '100%', height: 240, maxHeight: '42vh', objectFit: 'contain', display: 'block', filter }} />
            </button>
          );
        })}
      </div>
      {openIndex !== null ? <div onClick={(event) => event.stopPropagation()}>
        <Lightbox
          items={media.map((item) => ({ id: item.id, url: item.largeUrl, titel: item.titel, kunstner: item.kunstner, datering: item.datering, altTekst: item.altTekst }))}
          index={openIndex}
          onClose={() => setOpenIndex(null)}
          onNavigate={setOpenIndex}
        />
      </div> : null}
    </>
  );
}
