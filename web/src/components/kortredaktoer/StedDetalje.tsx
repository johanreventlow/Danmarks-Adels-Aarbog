// Kortredaktøren (#602): højre rude — koordinatfelt, sikkerhed, nål på kortet, advarsler og Gem/Fjern.
// Komponenten skriver aldrig selv; Gem/Fjern leveres af siden (StedPlacering), som ejer submitChange.
import { Suspense, useState } from 'react';
import { formatKoordinat, muligvisByttet, parseKoordinat } from '@daa/core';
import { T } from '../../theme';
import { MapFallback, PlaceringsKort } from '../lazyMaps';
import type { Raekke } from './kortRaekke';

type Punkt = { lat: number; lon: number };
export type GemInput = { lat: number; lon: number; sikkerhed: 'sikker' | 'omtrentlig'; fjernQid: boolean };

const felt: React.CSSProperties = { width: '100%', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px' };
const knap = (aktiv: boolean, primaer = true): React.CSSProperties => ({
  border: primaer ? 0 : `1px solid ${T.lineStrong}`, fontSize: 13, fontWeight: 600, borderRadius: 7, padding: '8px 13px',
  cursor: aktiv ? 'pointer' : 'default', color: primaer ? T.onBordeaux : T.ink, background: primaer ? T.bordeaux : '#fff', opacity: aktiv ? 1 : 0.45,
});
const advarsel: React.CSSProperties = { fontSize: 13, color: T.ink, background: T.surfaceSunken, border: `1px solid ${T.lineStrong}`, borderRadius: 8, padding: '8px 10px', marginTop: 8 };

export function StedDetalje({ raekke, naboer, travl, fejl, besked, onGem, onFjern }: {
  raekke: Raekke;
  naboer: Punkt[];
  travl: boolean;
  fejl: string;
  besked: string;
  onGem: (input: GemInput) => void;
  onFjern: (fjernQid: boolean) => void;
}) {
  const eget = raekke.status === 'eget' && raekke.lat != null && raekke.lon != null;
  const [nål, setNål] = useState<Punkt | null>(eget ? { lat: raekke.lat as number, lon: raekke.lon as number } : null);
  const [tekst, setTekst] = useState(eget ? formatKoordinat(raekke.lat as number, raekke.lon as number) : '');
  const [sikkerhed, setSikkerhed] = useState<'sikker' | 'omtrentlig'>(raekke.sikkerhed === 'omtrentlig' ? 'omtrentlig' : 'sikker');
  const [fjernQid, setFjernQid] = useState(false);
  const [parseFejl, setParseFejl] = useState('');

  const fraKort = (p: Punkt) => { setNål(p); setTekst(formatKoordinat(p.lat, p.lon)); setParseFejl(''); };
  const fraTekst = (t: string) => {
    setTekst(t);
    if (t.trim() === '') { setParseFejl(''); return; }
    const svar = parseKoordinat(t);
    if ('fejl' in svar) { setParseFejl(svar.fejl); return; }
    setParseFejl('');
    setNål({ lat: svar.lat, lon: svar.lon });
  };

  const kanGemme = !raekke.laast && !travl && nål != null && parseFejl === '';
  const kanFjerne = !raekke.laast && !travl && raekke.kind === 'sted' && eget;
  const delt = raekke.kind === 'sted' && raekke.fakta + raekke.godser > 1;

  return (
    <div style={{ padding: '18px 22px' }}>
      <div style={{ fontFamily: T.serif, fontSize: 22, color: T.ink }}>{raekke.navn}</div>
      <div style={{ fontSize: 13, color: T.inkMuted, marginTop: 3 }}>
        {raekke.kind === 'gods' ? 'Gods' : 'Sted'} · {raekke.sub}
        {raekke.status === 'laant' ? ` · vises ved ${raekke.laantFra}` : ''}
        {raekke.status === 'mangler' ? ' · mangler på kortet' : ''}
      </div>

      {raekke.laast ? (
        <div style={advarsel}>Låst: ny import kan stadig fortrydes</div>
      ) : null}

      <div style={{ marginTop: 14 }}>
        <Suspense fallback={<MapFallback height={360} />}>
          <PlaceringsKort center={nål ? [nål.lon, nål.lat] : raekke.center} nål={nål} naboer={naboer} onNål={raekke.laast ? () => {} : fraKort} />
        </Suspense>
      </div>

      <label style={{ display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, margin: '14px 0 4px' }} htmlFor="kort-koordinat">Koordinat (bredde, længde)</label>
      <input id="kort-koordinat" style={felt} value={tekst} disabled={raekke.laast} placeholder="fx 55.123457, 10.876543"
        onChange={(e) => fraTekst(e.target.value)} />
      {parseFejl ? <div role="alert" style={{ fontSize: 12.5, color: T.danger, marginTop: 5 }}>{parseFejl}</div> : null}
      {nål && muligvisByttet(nål.lat, nål.lon) ? <div style={advarsel}>Byttet om på bredde og længde?</div> : null}

      <div style={{ display: 'flex', gap: 18, marginTop: 12, fontSize: 13.5, color: T.ink }}>
        <label><input type="radio" name="kort-sikkerhed" checked={sikkerhed === 'sikker'} disabled={raekke.laast} onChange={() => setSikkerhed('sikker')} /> præcis</label>
        <label><input type="radio" name="kort-sikkerhed" checked={sikkerhed === 'omtrentlig'} disabled={raekke.laast} onChange={() => setSikkerhed('omtrentlig')} /> omtrentlig</label>
      </div>

      {raekke.qid ? (
        <div style={{ marginTop: 12, fontSize: 13.5, color: T.ink }}>
          Wikidata:{' '}
          <a href={`https://www.wikidata.org/wiki/${raekke.qid}`} target="_blank" rel="noopener noreferrer" style={{ color: T.bordeaux, fontWeight: 600 }}>{raekke.qid}</a>
          {' '}— ID'et bevares
          <label style={{ display: 'block', marginTop: 6 }}>
            <input type="checkbox" checked={fjernQid} disabled={raekke.laast} onChange={(e) => setFjernQid(e.target.checked)} /> Wikidata-ID'et er forkert — fjern det
          </label>
        </div>
      ) : null}

      {delt ? (
        <div style={advarsel}>Punktet tilhører stedet {raekke.navn}, som også bruges af {raekke.fakta} fakta og {raekke.godser} godser</div>
      ) : null}
      {raekke.laanende > 0 ? <div style={advarsel}>{raekke.laanende} steder vises ved dette punkt</div> : null}

      {fejl ? <div role="alert" style={{ fontSize: 13, color: T.danger, marginTop: 12 }}>{fejl}</div> : null}
      {besked ? <pre style={{ fontSize: 12, color: T.inkMuted, marginTop: 12, whiteSpace: 'pre-wrap' }}>{besked}</pre> : null}

      <div style={{ display: 'flex', gap: 10, marginTop: 16 }}>
        {raekke.laast ? null : (
          <button type="button" disabled={!kanGemme} style={knap(kanGemme)}
            onClick={() => { if (nål) onGem({ lat: nål.lat, lon: nål.lon, sikkerhed, fjernQid }); }}>Gem</button>
        )}
        {kanFjerne ? <button type="button" disabled={!kanFjerne} style={knap(kanFjerne, false)} onClick={() => onFjern(fjernQid)}>Fjern punkt</button> : null}
      </div>
    </div>
  );
}
