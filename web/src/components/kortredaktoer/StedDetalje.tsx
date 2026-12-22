// Kortredaktøren (#602): højre rude — koordinatfelt, sikkerhed, nål på kortet, advarsler og Gem/Fjern.
// Komponenten skriver aldrig selv; Gem/Fjern leveres af siden (StedPlacering), som ejer submitChange.
import { Suspense, useMemo, useState } from 'react';
import { formatKoordinat, muligvisByttet, parseKoordinat, UDEN_NAVN } from '@daa/core';
import { useFletning } from '../../data/fletning';
import type { Change } from '../../data/redaktionWrite';
import { ugemteLinjer, useMeldGemt, useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import { AendretImens } from '../AendretImens';
import { bekraeftUgemt, spoergKunForRedaktionen, useBekraeft } from '../BekraeftDialog';
import { MapFallback, PlaceringsKort } from '../lazyMaps';
import { TekniskFold } from './Dialog';
import { StedSoeg } from './StedSoeg';
import type { Raekke } from './kortRaekke';

type Punkt = { lat: number; lon: number };
export const placeringNoegle = (raekke: string) => `kort:placering:${raekke}`;
export type GemInput = { lat: number; lon: number; sikkerhed: 'sikker' | 'omtrentlig' };
/** Stedets egne værdier, som databasen forventes at have dem (versionsvagten i red_placer_sted). */
export type Forventet = NonNullable<Change['forventet']>;
const forventetFra = (r: Raekke): Forventet => ({ lat: r.lat, lon: r.lon, sikkerhed: r.koordSikkerhed, qid: r.qid });
// Det, red_placer_sted efterlader. En flytning på højst 1e-6 grader beholder de gamle koordinater.
function efterPlacering(f: Forventet, p: GemInput | null): Forventet {
  if (!p) return { ...f, lat: null, lon: null, sikkerhed: null };
  const flyttet = f.lat == null || f.lon == null || Math.abs(p.lat - f.lat) > 1e-6 || Math.abs(p.lon - f.lon) > 1e-6;
  return { ...f, lat: flyttet ? p.lat : f.lat, lon: flyttet ? p.lon : f.lon, sikkerhed: p.sikkerhed };
}

const felt: React.CSSProperties = { width: '100%', boxSizing: 'border-box', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px' };
const knap = (aktiv: boolean, primaer = true): React.CSSProperties => ({
  border: primaer ? 0 : `1px solid ${T.lineStrong}`, fontSize: 13, fontWeight: 600, borderRadius: 7, padding: '8px 13px',
  cursor: aktiv ? 'pointer' : 'default', color: primaer ? T.onBordeaux : T.ink, background: primaer ? T.bordeaux : '#fff', opacity: aktiv ? 1 : 0.45,
});
const advarsel: React.CSSProperties = { fontSize: 13, color: T.ink, background: T.surfaceSunken, border: `1px solid ${T.lineStrong}`, borderRadius: 8, padding: '8px 10px', marginTop: 8 };

// Punkt og sikkerhed er én værdi: »omtrentlig« gælder netop dette punkt og må ikke ende på et andet.
type Placering = { nål: Punkt | null; tekst: string; sikkerhed: GemInput['sikkerhed'] };
const koordinat = (p: Punkt) => ({ nål: p, tekst: formatKoordinat(p.lat, p.lon) });
const INTET_PUNKT: Placering = { nål: null, tekst: '', sikkerhed: 'sikker' };
const placeringFra = (r: Raekke): Placering => ({
  ...(r.status === 'eget' && r.lat != null && r.lon != null ? koordinat({ lat: r.lat, lon: r.lon }) : INTET_PUNKT),
  sikkerhed: r.sikkerhed === 'omtrentlig' ? 'omtrentlig' : 'sikker',
});
// Koordinater sammenlignes som tal med de viste seks decimaler: »55,1; 10,2« er det samme som »55.100000, 10.200000«.
const sammePunkt = (a: string, b: string) => {
  const tal = (t: string) => { const k = parseKoordinat(t); return 'fejl' in k ? t.trim() : formatKoordinat(k.lat, k.lon); };
  return tal(a) === tal(b);
};
const ensPlacering = (a: Placering, b: Placering) => sammePunkt(a.tekst, b.tekst) && a.sikkerhed === b.sikkerhed;
const sikkerhedNavn = (s: GemInput['sikkerhed']) => (s === 'sikker' ? 'præcis' : 'omtrentlig');

export function StedDetalje({ raekke, naboer, travl, role, vistVed = null, godsstedFor = 0, fejl, besked, teknisk = '', handlinger, brug, onGem, onFjern, onFejl, onFjernQid }: {
  raekke: Raekke;
  naboer: Punkt[];
  travl: boolean;
  /** Kun redaktionen advares om et ugemt punkt og spørges, før punktet fjernes. */
  role: string;
  /** Det overordnede sted, stedet vises ved, hvis punktet fjernes (vistVedUdenPunkt). */
  vistVed?: string | null;
  /** Antal godser, der har stedet som godssted: de falder på læsernes kort tilbage til sognets eller herredets punkt. */
  godsstedFor?: number;
  fejl: string;
  besked: string;
  /** Øvetilstandens tekniske kald (foldet sammen under »Teknisk«). */
  teknisk?: string;
  handlinger?: React.ReactNode;
  brug?: React.ReactNode;
  /** naarSkrevet kaldes, så snart databasen har bekræftet (aldrig i øvetilstand), før listen hentes igen. */
  onGem: (input: GemInput & { forventet: Forventet }, naarSkrevet: () => void) => void;
  onFjern: (forventet: Forventet, naarSkrevet: () => void) => Promise<void>;
  onFejl: (tekst: string) => void;
  onFjernQid: (forventet: Forventet, naarSkrevet: () => void) => void;
}) {
  const eget = raekke.status === 'eget' && raekke.lat != null && raekke.lon != null;
  const data = useMemo(() => ({ placering: placeringFra(raekke) }), [raekke]);
  const fletning = useFletning(data, ensPlacering);
  const { start: { placering: start }, v: { placering } } = fletning;
  const { nål, tekst, sikkerhed } = placering;
  const saet = (del: Partial<Placering>) => fletning.saet({ placering: { ...placering, ...del } });
  // Forventningen følger rækken. Efter et bekræftet gem rettes den straks, så næste gem ikke afhænger af en ny liste.
  const [vagt, setVagt] = useState(() => ({ raekke, forventet: forventetFra(raekke) }));
  if (vagt.raekke !== raekke) setVagt({ raekke, forventet: forventetFra(raekke) });
  const { forventet } = vagt;
  const ret = (aendring: (f: Forventet) => Forventet) => setVagt((nu) => ({ ...nu, forventet: aendring(nu.forventet) }));
  const [fokus, setFokus] = useState<Punkt | null>(null);
  const [vistTekst, setVistTekst] = useState(data.placering.tekst);
  if (vistTekst !== data.placering.tekst) { setVistTekst(data.placering.tekst); setFokus(null); }

  const laast = raekke.laast || travl; // felterne er låst, mens der skrives eller hentes
  const punktAendret = !sammePunkt(tekst, start.tekst);
  // Sikkerheden gælder et punkt: uden et er der intet at gemme.
  const aendret = role === 'redaktion' && (punktAendret || (nål !== null && sikkerhed !== start.sikkerhed));
  const noegle = placeringNoegle(raekke.noegle);
  const meldGemt = useMeldGemt();
  useUgemt({
    noegle, navn: `Punkt: ${raekke.navn}`, aendret, nulstil: fletning.nulstil,
    tekst: punktAendret ? tekst : sikkerhedNavn(sikkerhed),
  });
  const { spoerg, dialog } = useBekraeft(raekke.noegle);

  const afkodet = tekst.trim() === '' ? null : parseKoordinat(tekst);
  const parseFejl = afkodet && 'fejl' in afkodet ? afkodet.fejl : '';
  const fraKort = (p: Punkt) => saet(koordinat(p));
  const fraTekst = (t: string) => {
    // Sat tilbage til det gemte: så er nålen også det gemte punkt, ikke et afrundet eller et tidligere skrevet.
    if (sammePunkt(t, start.tekst)) { saet({ nål: start.nål, tekst: t }); return; }
    if (t.trim() === '') { saet({ nål: null, tekst: t }); return; } // et tomt felt må ikke sende det gamle punkt
    const svar = parseKoordinat(t);
    saet({ nål: 'fejl' in svar ? nål : { lat: svar.lat, lon: svar.lon }, tekst: t });
  };

  const gem = () => {
    if (!nål || !kanGemme) return;
    const input: GemInput = { lat: nål.lat, lon: nål.lon, sikkerhed };
    onGem({ ...input, forventet }, () => {
      ret((f) => efterPlacering(f, input));
      fletning.gemt({ placering });
      meldGemt(noegle);
    });
  };
  // Fjernes punktet, forsvinder også en ugemt ændring af det; ellers ville næste Gem genskabe det.
  const fjern = () => onFjern(forventet, () => {
    ret((f) => efterPlacering(f, null));
    fletning.gemt({ placering: INTET_PUNKT });
    meldGemt(noegle);
  });
  // Kun Wikidata-ID'et fjernes: en ugemt koordinat bliver stående som ugemt.
  // Uden punkt sendes et tomt punkt med, og så nulstiller databasen også sikkerheden.
  const fjernQid = () => onFjernQid(forventet, () => ret((f) => ({ ...(f.lat == null ? efterPlacering(f, null) : f), qid: null })));
  const spoergFjern = () => spoergKunForRedaktionen(role, spoerg, (_titel, besked) => onFejl(besked))({
    titel: `Fjern punktet fra ${raekke.navn}?`,
    tekst: (
      <>
        {vistVed === null
          ? (godsstedFor > 0 ? 'Stedet får ikke længere et eget punkt på kortet for læserne.' : 'Stedet vises ikke længere på kortet for læserne.')
          : `Stedet vises derefter ved ${vistVed || 'det overordnede sted'} på kortet for læserne.`}
        {/* Forbeholdet hører kun til, når stedets sogn er ukendt: ellers siger sætningen ovenfor allerede, hvor stedet vises. */}
        {vistVed === null && godsstedFor > 0 ? ' Godser, der har stedet som godssted, kan stadig blive vist ved sognets eller herredets punkt, hvis et af dem har et.' : ''}
        {bekraeftUgemt(ugemteLinjer(noegle))}
      </>
    ),
    knap: 'Fjern punktet',
    fortrydelse: `Kan fortrydes under Historik.${aendret ? ' Det gælder ikke den ugemte ændring.' : ''}`,
    udfoer: fjern,
  });

  const kanGemme = !raekke.laast && !travl && nål != null && parseFejl === '' && !fletning.konflikt('placering');
  const harFjern = !raekke.laast && raekke.kind === 'sted' && eget; // bliver stående under en skrivning, så fokus kan vende tilbage
  const kanFjerneQid = !raekke.laast && !travl;
  const delt = raekke.kind === 'sted' && raekke.fakta + raekke.godser > 1;

  return (
    <div style={{ display: 'flex', flexDirection: 'column', flex: 1, height: '100%', boxSizing: 'border-box', padding: '12px 22px 0' }}>
      <div style={{ flexShrink: 0 }}>
        <div style={{ fontFamily: T.serif, fontSize: 22, color: T.ink }}>{raekke.navn}</div>
        <div style={{ fontSize: 13, color: T.inkMuted, marginTop: 3 }}>
          {raekke.kind === 'gods' ? 'Gods' : 'Sted'} · {raekke.sub}
          {raekke.status === 'laant' ? ` · vises ved ${raekke.laantFra}` : ''}
          {raekke.status === 'mangler' ? ' · mangler på kortet' : ''}
        </div>
        {handlinger}

        {raekke.laast ? (
          <div style={advarsel}>Låst: ny import kan stadig fortrydes</div>
        ) : null}

        <div style={{ display: 'flex', flexWrap: 'wrap', gap: '8px 14px', alignItems: 'start', marginTop: 8 }}>
          <StedSoeg startTekst={raekke.navn === UDEN_NAVN ? '' : raekke.navn} naer={raekke.center} onVaelg={(h) => setFokus({ lat: h.lat, lon: h.lon })} />
          <div style={{ flex: '1 1 220px', minWidth: 0 }}>
            <label style={{ display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, marginBottom: 4 }} htmlFor="kort-koordinat">Koordinat (bredde, længde)</label>
            <input id="kort-koordinat" style={felt} value={tekst} disabled={laast} placeholder="fx 55.123457, 10.876543"
              onChange={(e) => fraTekst(e.target.value)} />
          </div>
        </div>
        {parseFejl ? <div role="alert" style={{ fontSize: 12.5, color: T.danger, marginTop: 5 }}>{parseFejl}</div> : null}
        {fletning.konflikt('placering') ? (
          <AendretImens nu={start.nål ? `${start.tekst} (${sikkerhedNavn(start.sikkerhed)})` : 'intet punkt'} laast={laast}
            onBehold={() => fletning.behold('placering')} onBrugNy={() => fletning.brugNy('placering')} />
        ) : null}
        {nål && muligvisByttet(nål.lat, nål.lon) ? <div style={advarsel}>Byttet om på bredde og længde?</div> : null}

        {raekke.qid ? (
          <div style={{ marginTop: 12, fontSize: 13.5, color: T.ink }}>
            Wikidata:{' '}
            <a href={`https://www.wikidata.org/wiki/${raekke.qid}`} target="_blank" rel="noopener noreferrer" style={{ color: T.bordeaux, fontWeight: 600 }}>{raekke.qid}</a>
            {' '}— ID'et bevares
            <button type="button" disabled={!kanFjerneQid} style={{ ...knap(kanFjerneQid, false), marginTop: 6 }} onClick={fjernQid}>
              Fjern Wikidata-ID
            </button>
          </div>
        ) : null}

        {delt ? (
          <div style={advarsel}>Punktet tilhører stedet {raekke.navn}, som også bruges af {raekke.fakta} fakta og {raekke.godser} godser</div>
        ) : null}
        {raekke.laanende > 0 ? <div style={advarsel}>{raekke.laanende} steder vises ved dette punkt</div> : null}

        {fejl ? <div role="alert" style={{ fontSize: 13, color: T.danger, marginTop: 12 }}>{fejl}</div> : null}
        {besked ? <pre style={{ fontSize: 12, color: T.inkMuted, marginTop: 12, whiteSpace: 'pre-wrap' }}>{besked}</pre> : null}
        {besked && teknisk ? <TekniskFold tekst={teknisk} /> : null}

        <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 8, marginTop: 8 }}>
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: '4px 12px', fontSize: 13.5, color: T.ink }}>
            <label><input type="radio" name="kort-sikkerhed" checked={sikkerhed === 'sikker'} disabled={laast} onChange={() => saet({ sikkerhed: 'sikker' })} /> præcis</label>
            <label><input type="radio" name="kort-sikkerhed" checked={sikkerhed === 'omtrentlig'} disabled={laast} onChange={() => saet({ sikkerhed: 'omtrentlig' })} /> omtrentlig</label>
          </div>
          {raekke.laast ? null : (
            <button type="button" disabled={!kanGemme} style={knap(kanGemme)}
              onClick={gem}>Gem</button>
          )}
          {harFjern ? <button type="button" disabled={travl} style={knap(!travl, false)} onClick={spoergFjern}>Fjern punkt</button> : null}
        </div>
        {brug}
      </div>
      {dialog}
      {/* Kortet ligger absolut i en boks, der vokser med ruden: så afhænger dets højde ikke af procenthøjder i flex-kæden. */}
      <div style={{ position: 'relative', flex: 1, minHeight: 400, marginTop: 10 }}>
        <div style={{ position: 'absolute', inset: 0 }}>
          <Suspense fallback={<MapFallback height="100%" />}>
            <PlaceringsKort center={raekke.center} nål={nål} naboer={naboer} fokus={fokus} onNål={laast ? () => {} : fraKort} />
          </Suspense>
        </div>
      </div>
    </div>
  );
}
