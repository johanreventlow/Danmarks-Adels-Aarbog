// Kortredaktøren (#602): højre rude — koordinatfelt, sikkerhed, nål på kortet, advarsler og Gem/Fjern.
// Komponenten skriver aldrig selv; Gem/Fjern leveres af siden (StedPlacering), som ejer submitChange.
import { Suspense, useState } from 'react';
import { formatKoordinat, muligvisByttet, parseKoordinat } from '@daa/core';
import { useFletning } from '../../data/fletning';
import { ugemteLinjer, useMeldGemt, useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import { AendretImens } from '../AendretImens';
import { bekraeftLinje, bekraeftUgemt, useBekraeft } from '../BekraeftDialog';
import { MapFallback, PlaceringsKort } from '../lazyMaps';
import { TekniskFold } from './Dialog';
import { StedSoeg } from './StedSoeg';
import type { Raekke } from './kortRaekke';

type Punkt = { lat: number; lon: number };
export const placeringNoegle = (raekke: string) => `kort:placering:${raekke}`;
export type GemInput = { lat: number; lon: number; sikkerhed: 'sikker' | 'omtrentlig' };

const felt: React.CSSProperties = { width: '100%', boxSizing: 'border-box', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px' };
const knap = (aktiv: boolean, primaer = true): React.CSSProperties => ({
  border: primaer ? 0 : `1px solid ${T.lineStrong}`, fontSize: 13, fontWeight: 600, borderRadius: 7, padding: '8px 13px',
  cursor: aktiv ? 'pointer' : 'default', color: primaer ? T.onBordeaux : T.ink, background: primaer ? T.bordeaux : '#fff', opacity: aktiv ? 1 : 0.45,
});
const advarsel: React.CSSProperties = { fontSize: 13, color: T.ink, background: T.surfaceSunken, border: `1px solid ${T.lineStrong}`, borderRadius: 8, padding: '8px 10px', marginTop: 8 };

type Koordinat = { nål: Punkt | null; tekst: string };
type Placering = { punkt: Koordinat; sikkerhed: GemInput['sikkerhed'] };
const koordinat = (p: Punkt): Koordinat => ({ nål: p, tekst: formatKoordinat(p.lat, p.lon) });
const INTET_PUNKT: Placering = { punkt: { nål: null, tekst: '' }, sikkerhed: 'sikker' };
const placeringFra = (r: Raekke): Placering => ({
  punkt: r.status === 'eget' && r.lat != null && r.lon != null ? koordinat({ lat: r.lat, lon: r.lon }) : INTET_PUNKT.punkt,
  sikkerhed: r.sikkerhed === 'omtrentlig' ? 'omtrentlig' : 'sikker',
});
const somTekst = (x: Placering[keyof Placering]) => (typeof x === 'string' ? x : x.tekst.trim());
const ensPlacering = (a: Placering[keyof Placering], b: Placering[keyof Placering]) => somTekst(a) === somTekst(b);

export function StedDetalje({ raekke, naboer, travl, advar = false, fejl, besked, teknisk = '', handlinger, brug, onGem, onFjern, onFjernQid }: {
  raekke: Raekke;
  naboer: Punkt[];
  travl: boolean;
  /** Redaktionen advares om et ugemt punkt. */
  advar?: boolean;
  fejl: string;
  besked: string;
  /** Øvetilstandens tekniske kald (foldet sammen under »Teknisk«). */
  teknisk?: string;
  handlinger?: React.ReactNode;
  brug?: React.ReactNode;
  /** naarSkrevet kaldes, så snart databasen har bekræftet (aldrig i øvetilstand), før listen hentes igen. */
  onGem: (input: GemInput, naarSkrevet: () => void) => void;
  onFjern: (naarSkrevet: () => void) => Promise<void>;
  onFjernQid: () => void;
}) {
  const eget = raekke.status === 'eget' && raekke.lat != null && raekke.lon != null;
  const data = placeringFra(raekke);
  const fletning = useFletning(data, ensPlacering);
  const { start, v: { punkt: { nål, tekst }, sikkerhed } } = fletning;
  const saetPunkt = (punkt: Koordinat) => fletning.saet({ punkt });
  const [fokus, setFokus] = useState<Punkt | null>(null);
  const [vistTekst, setVistTekst] = useState(data.punkt.tekst);
  if (vistTekst !== data.punkt.tekst) { setVistTekst(data.punkt.tekst); setFokus(null); }

  const laast = raekke.laast || travl; // felterne er låst, mens der skrives eller hentes
  const punktAendret = fletning.aendret('punkt');
  // Sikkerheden gælder et punkt: uden et er der intet at gemme.
  const aendret = advar && (punktAendret || (nål !== null && fletning.aendret('sikkerhed')));
  const noegle = placeringNoegle(raekke.noegle);
  const meldGemt = useMeldGemt();
  useUgemt({
    noegle, navn: `Punkt: ${raekke.navn}`, aendret, nulstil: fletning.nulstil,
    tekst: punktAendret ? tekst : sikkerhed === 'sikker' ? 'præcis' : 'omtrentlig',
  });
  const { spoerg, dialog } = useBekraeft(raekke.noegle);

  const afkodet = tekst.trim() === start.punkt.tekst.trim() || tekst.trim() === '' ? null : parseKoordinat(tekst);
  const parseFejl = afkodet && 'fejl' in afkodet ? afkodet.fejl : '';
  const fraKort = (p: Punkt) => saetPunkt(koordinat(p));
  const fraTekst = (t: string) => {
    // Sat tilbage til det gemte: så er nålen også det gemte punkt, ikke et afrundet eller et tidligere skrevet.
    if (t.trim() === start.punkt.tekst.trim()) { saetPunkt({ nål: start.punkt.nål, tekst: t }); return; }
    if (t.trim() === '') { saetPunkt({ nål: null, tekst: t }); return; } // et tomt felt må ikke sende det gamle punkt
    const svar = parseKoordinat(t);
    saetPunkt({ nål: 'fejl' in svar ? nål : { lat: svar.lat, lon: svar.lon }, tekst: t });
  };

  const gem = () => {
    if (!nål || !kanGemme) return;
    onGem({ lat: nål.lat, lon: nål.lon, sikkerhed }, () => {
      fletning.gemt({ punkt: { nål, tekst }, sikkerhed });
      meldGemt(noegle);
    });
  };
  // Fjernes punktet, forsvinder også en ugemt ændring af det; ellers ville næste Gem genskabe det.
  const fjern = () => onFjern(() => {
    fletning.gemt(INTET_PUNKT);
    meldGemt(noegle);
  });
  const spoergFjern = () => {
    if (!aendret) { void fjern(); return; }
    spoerg({
      titel: 'Fjern punktet fra kortet?', tekst: <>{bekraeftLinje('Sted', raekke.navn)}{bekraeftUgemt(ugemteLinjer(noegle))}</>,
      knap: 'Fjern punktet', fortrydelse: 'Fjernelsen kan fortrydes i stedets historik. Den ugemte ændring kan ikke.', udfoer: fjern,
    });
  };

  const kanGemme = !raekke.laast && !travl && nål != null && parseFejl === '' && !fletning.konflikt('punkt') && !fletning.konflikt('sikkerhed');
  const kanFjerne = !raekke.laast && !travl && raekke.kind === 'sted' && eget;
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
          <StedSoeg startTekst={raekke.navn === '(uden navn)' ? '' : raekke.navn} naer={raekke.center} onVaelg={(h) => setFokus({ lat: h.lat, lon: h.lon })} />
          <div style={{ flex: '1 1 220px', minWidth: 0 }}>
            <label style={{ display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, marginBottom: 4 }} htmlFor="kort-koordinat">Koordinat (bredde, længde)</label>
            <input id="kort-koordinat" style={felt} value={tekst} disabled={laast} placeholder="fx 55.123457, 10.876543"
              onChange={(e) => fraTekst(e.target.value)} />
          </div>
        </div>
        {parseFejl ? <div role="alert" style={{ fontSize: 12.5, color: T.danger, marginTop: 5 }}>{parseFejl}</div> : null}
        {fletning.konflikt('punkt') ? (
          <AendretImens nu={start.punkt.tekst || 'intet punkt'} laast={laast} onBehold={() => fletning.behold('punkt')} onBrugNy={() => fletning.brugNy('punkt')} />
        ) : null}
        {nål && muligvisByttet(nål.lat, nål.lon) ? <div style={advarsel}>Byttet om på bredde og længde?</div> : null}

        {raekke.qid ? (
          <div style={{ marginTop: 12, fontSize: 13.5, color: T.ink }}>
            Wikidata:{' '}
            <a href={`https://www.wikidata.org/wiki/${raekke.qid}`} target="_blank" rel="noopener noreferrer" style={{ color: T.bordeaux, fontWeight: 600 }}>{raekke.qid}</a>
            {' '}— ID'et bevares
            <button type="button" disabled={!kanFjerneQid} style={{ ...knap(kanFjerneQid, false), marginTop: 6 }} onClick={onFjernQid}>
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
            <label><input type="radio" name="kort-sikkerhed" checked={sikkerhed === 'sikker'} disabled={laast} onChange={() => fletning.saet({ sikkerhed: 'sikker' })} /> præcis</label>
            <label><input type="radio" name="kort-sikkerhed" checked={sikkerhed === 'omtrentlig'} disabled={laast} onChange={() => fletning.saet({ sikkerhed: 'omtrentlig' })} /> omtrentlig</label>
          </div>
          {raekke.laast ? null : (
            <button type="button" disabled={!kanGemme} style={knap(kanGemme)}
              onClick={gem}>Gem</button>
          )}
          {kanFjerne ? <button type="button" disabled={!kanFjerne} style={knap(kanFjerne, false)} onClick={spoergFjern}>Fjern punkt</button> : null}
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
