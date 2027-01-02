// ---- Slægtens våben ----
import { useState } from 'react';
import { baererTekst, type VaabenOversigt, type VaabenVisning } from '@daa/core';
import { T } from '../theme';
import { withUrl, type MediaItem } from '../data/media';
import { STANDARD_SLAEGT, type Slaegt } from '../data/nav';
import { useSlaegtsVaaben, useVaabenFejl } from '../data/useSlaegtsVaaben';
import { Lightbox } from './Lightbox';
import { ViewHeader, Label, MediaThumb } from './primitives';
import { KortFejl } from './KortFejl';

type VaabenKort = { id: string; titel: string; visning: VaabenVisning<MediaItem> };

function VaabenGruppe({ titel, kort, onAabn }: { titel: string; kort: VaabenKort[]; onAabn: (id: string) => void }) {
  if (!kort.length) return null;
  return (
    <section aria-label={titel}>
      <Label>{titel}</Label>
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill,minmax(130px,1fr))', gap: 12 }}>
        {kort.map(({ id, titel, visning: { farve } }) => (
          <div key={id} style={{ background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 12, padding: 11 }}>
            <div style={{ width: '100%', aspectRatio: '.82', borderRadius: 8, overflow: 'hidden', background: `repeating-linear-gradient(45deg,${T.surfaceSunken} 0 8px,#e2d8c8 8px 16px)` }}>
              {farve && <MediaThumb m={farve} w="100%" h="100%" radius={8} onClick={() => onAabn(farve.id)} />}
            </div>
            <div style={{ fontFamily: T.serif, fontSize: 15, fontWeight: 600, marginTop: 7, lineHeight: 1.1 }}>{titel}</div>
          </div>
        ))}
      </div>
    </section>
  );
}

export function ArmsView({ oversigt, galleri = null, slaegtNavn, fejl = false, onProevIgen }: {
  slaegtNavn?: string; oversigt: VaabenOversigt<MediaItem> | null; galleri?: MediaItem[] | null; fejl?: boolean; onProevIgen?: () => void;
}) {
  const [aabentMedieId, setAabentMedieId] = useState<string | null>(null);
  const main = oversigt?.slaegt?.vaaben;
  const mainCrest = oversigt?.slaegt?.farve;
  const linjer: VaabenKort[] = (oversigt?.linjer ?? []).map(({ linje, vaaben }) => ({ id: linje.id, titel: linje.navn, visning: vaaben }));
  const personer: VaabenKort[] = (oversigt?.personer ?? []).map(({ personId, baerer, vaaben }) => ({ id: personId, titel: baererTekst(baerer), visning: vaaben }));
  const oevrige: VaabenKort[] = (oversigt?.oevrige ?? []).map((visning) => {
    const { id, note, blasonering } = visning.vaaben;
    return { id, titel: note || blasonering.slice(0, 40) || 'variant', visning };
  });
  const valgte = withUrl([mainCrest, ...linjer.map((k) => k.visning.farve), ...personer.map((k) => k.visning.farve), ...oevrige.map((k) => k.visning.farve)]);
  const vist = new Set(valgte.map((m) => m.id));
  const galleriMedUrl = withUrl(galleri ?? []).filter((m) => !vist.has(m.id) && m.maerke !== true && !oversigt?.maerkeIder.has(m.id));
  // Et delt våben har flere kort, men kun én plads i lightboxen.
  const lightboxItems = [...new Map([...valgte, ...galleriMedUrl].map((m) => [m.id, m])).values()];
  const lightboxIndex = lightboxItems.findIndex((m) => m.id === aabentMedieId);
  return (
    <div style={{ padding: '30px clamp(16px, 4vw, 40px) 50px', maxWidth: 640 }}>
      <ViewHeader title="Slægtens våben" mb="18px" slaegt={slaegtNavn} />
      {fejl ? <KortFejl tekst="Våbnene kunne ikke hentes." onProevIgen={onProevIgen} /> : !oversigt ? <div style={{ color: T.inkMuted }}>Henter…</div> : (
        <>
          <div data-flade-moerk style={{ background: T.surfaceInverse, borderRadius: 16, padding: 26, display: 'flex', gap: 24, alignItems: 'center' }}>
            {mainCrest ? (
              <div style={{ flex: 'none' }}><MediaThumb loading="eager" m={mainCrest} w={150} h={185} radius={10} onClick={() => setAabentMedieId(mainCrest.id)} /></div>
            ) : (
              <div style={{ width: 150, height: 185, borderRadius: 10, background: 'repeating-linear-gradient(45deg,#3a352c 0 9px,#322d25 9px 18px)', border: '1px solid rgba(231,201,143,.2)', flex: 'none', display: 'flex', alignItems: 'center', justifyContent: 'center' }}><span style={{ fontFamily: T.mono, fontSize: 11, color: T.goldInk }}>våbenskjold</span></div>
            )}
            <div>
              <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldOnInverse }}>Blasonering</div>
              <div style={{ fontFamily: T.serif, fontSize: 17, fontStyle: 'italic', lineHeight: 1.45, color: T.inkOnInverse, marginTop: 14 }}>{main?.blasonering || 'Blasonering ikke registreret.'}</div>
              {main?.note && <div style={{ fontSize: 12.5, color: T.inkMutedOnInverse, marginTop: 10, lineHeight: 1.45 }}>{main.note}</div>}
            </div>
          </div>
          <VaabenGruppe titel="Linjernes våben" kort={linjer} onAabn={setAabentMedieId} />
          <VaabenGruppe titel="Personer og grene" kort={personer} onAabn={setAabentMedieId} />
          <VaabenGruppe titel="Øvrige gengivelser" kort={oevrige} onAabn={setAabentMedieId} />
          {galleriMedUrl.length > 0 && (
            <>
              <Label>Våben i Danmarks Adels Aarbog 2018-20</Label>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill,minmax(130px,1fr))', gap: 12 }}>
                {galleriMedUrl.map((m) => (
                  <div key={m.id} style={{ background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 12, padding: 11 }}>
                    <div style={{ width: '100%', aspectRatio: '.82', borderRadius: 8, overflow: 'hidden' }}>
                      <MediaThumb m={m} w="100%" h="100%" radius={8}
                        onClick={() => setAabentMedieId(m.id)} />
                    </div>
                    <div style={{ fontSize: 12.5, marginTop: 7, lineHeight: 1.3, color: T.inkSecondary }}>{m.titel}</div>
                  </div>
                ))}
              </div>
            </>
          )}
        </>
      )}
      {lightboxIndex >= 0 && (
        <Lightbox items={lightboxItems} index={lightboxIndex} onClose={() => setAabentMedieId(null)}
          onNavigate={(index) => setAabentMedieId(lightboxItems[index]?.id ?? null)} />
      )}
    </div>
  );
}

// Bogens galleri er ikke koblet til nogen slægt og bliver hos standardslægten, som de ukoblede våben.
export function SlaegtensArmsView({ slaegt, galleri }: { slaegt: Slaegt; galleri: MediaItem[] | null }) {
  const { fejl, proevIgen } = useVaabenFejl();
  return <ArmsView slaegtNavn={slaegt.navn} oversigt={useSlaegtsVaaben(slaegt.slug)} galleri={slaegt.slug === STANDARD_SLAEGT ? galleri : null} fejl={fejl} onProevIgen={proevIgen} />;
}
