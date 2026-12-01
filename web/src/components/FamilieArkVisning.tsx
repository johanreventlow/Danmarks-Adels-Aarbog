// #556: familiearket — familien som egen indgang i redaktionen. Viser begge parter, vielse og skilsmisse med alle
// påstande (den valgte markeret), sted og kilde, børnene i rækkefølge og tvillingerne (samme par i en anden udgave).
// Børnene kan ordnes, have tillid sat og fjernes, og der kan tilføjes et barn — med de samme skrivekald som
// person-editoren. Vielse og skilsmisse er kun visning: web-redigering af datoer gemmer endnu ingen datogrænser.
// Komponenten skriver aldrig selv; alle kald går gennem `run` (dry-run/LIVE, skrivedialog).
import type { ReactNode } from 'react';
import { T } from '../theme';
import type { Change } from '../data/redaktionWrite';
import { nudgeOrdinal } from '../data/redaktionRead';
import type { FamilieArk } from '../data/familieArk';

const KONFIDENSER = ['sikker', 'sandsynlig', 'formodet', 'omstridt'] as const;
const ROLLE_TEKST: Record<string, string> = { barn: 'barn', adopteret_barn: 'adopteret', plejebarn: 'plejebarn', stedbarn: 'stedbarn' };

export function familieTitel(ark: FamilieArk, navn: (id: string) => string): string {
  if (ark.partnere.length === 0) return `Familie #${ark.familyId}`;
  if (ark.partnere.length === 1) return `${navn(ark.partnere[0].personId)} ⚭ (ukendt)`;
  return ark.partnere.map((p) => navn(p.personId)).join(' ⚭ ');
}

export function FamilieArkVisning({ ark, tvillinger, personInfo, kildeNavn, link, kanRedigere, run, onTilfoejBarn, onAendret }: {
  ark: FamilieArk;
  tvillinger: FamilieArk[];
  personInfo: (id: string) => { navn: string; aar: string };
  kildeNavn: (sourceId: number) => string;
  link: (entity: 'person' | 'family', id: string, tekst: string) => ReactNode;
  kanRedigere: boolean;
  run: (c: Change, titel: string) => Promise<{ dryRun: boolean } | undefined>;
  onTilfoejBarn: (familyId: string) => void;
  onAendret: () => void;
}) {
  const navn = (id: string) => personInfo(id).navn;
  const skriv = async (c: Change, titel: string) => { const r = await run(c, titel); if (r && !r.dryRun) onAendret(); };
  const sektion = (titel: string, mt = 24) => (
    <div style={{ marginTop: mt, fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk, marginBottom: 10 }}>{titel}</div>
  );
  const boks: React.CSSProperties = { background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '10px 15px' };
  const raekke: React.CSSProperties = { display: 'flex', alignItems: 'baseline', gap: 10, padding: '7px 0', borderTop: `1px solid ${T.line}` };
  const lilleKnap = (aktiv = true): React.CSSProperties => ({ border: 0, background: 'transparent', padding: '0 3px', fontSize: 13, color: aktiv ? T.bordeaux : T.inkMuted, cursor: aktiv ? 'pointer' : 'default' });
  const udgaver = ark.sourceIds.map(kildeNavn);

  return (
    <div style={{ padding: '24px 30px 60px', maxWidth: 760 }}>
      <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.12em', textTransform: 'uppercase', color: T.inkMuted }}>Familie #{ark.familyId}{ark.type ? ` · ${ark.type}` : ''}</div>
      <h1 style={{ margin: '2px 0 0', fontFamily: T.serif, fontSize: 28, fontWeight: 600, lineHeight: 1.1 }}>{familieTitel(ark, navn)}</h1>
      {udgaver.length > 0 && <div style={{ fontSize: 13, color: T.inkMuted, marginTop: 4 }}>Fra {udgaver.join(' · ')}</div>}

      {sektion('Parter')}
      <div style={boks}>
        {ark.partnere.length === 0 && <div style={{ fontSize: 13.5, color: T.inkMuted }}>Ingen parter registreret.</div>}
        {ark.partnere.map((p) => (
          <div key={p.personId} style={raekke}>
            <span style={{ flex: 1, fontSize: 14.5, fontWeight: 600 }}>{link('person', p.personId, navn(p.personId))}</span>
            <span style={{ fontSize: 12.5, color: T.inkMuted }}>{[personInfo(p.personId).aar, p.ordinal ? `${p.ordinal}. ægteskab` : null, p.konfidens].filter(Boolean).join(' · ')}</span>
          </div>
        ))}
        {ark.partnere.length === 1 && <div style={{ fontSize: 12.5, color: T.inkMuted, paddingTop: 6 }}>Den anden part tilføjes på personens side under Familie.</div>}
      </div>

      {sektion('Vielse og skilsmisse')}
      <div style={boks}>
        {ark.begivenheder.length === 0 && <div style={{ fontSize: 13.5, color: T.inkMuted }}>Ingen vielse eller skilsmisse registreret.</div>}
        {ark.begivenheder.map((b) => (
          <div key={b.factId} style={{ padding: '6px 0', borderTop: `1px solid ${T.line}` }}>
            <div style={{ fontSize: 13, fontWeight: 600, color: T.inkSecondary }}>{b.faktatype === 'vielse' ? 'Vielse' : 'Skilsmisse'}{b.sted ? ` · ${b.sted}` : ''}</div>
            {b.paastande.map((p) => (
              <div key={p.assertionId} style={{ display: 'flex', gap: 10, fontSize: 13.5, padding: '3px 0 0 10px', color: p.valgt ? T.ink : T.inkMuted }}>
                <span style={{ minWidth: 110, fontFamily: T.mono, fontSize: 12.5 }}>{p.dateRaw || 'uden dato'}</span>
                <span style={{ flex: 1 }}>{p.sourceIds.length ? p.sourceIds.map(kildeNavn).join(' · ') : 'Kilde ikke registreret'}</span>
                {p.valgt && <span style={{ fontFamily: T.mono, fontSize: 10, color: T.bordeaux }}>VALGT</span>}
              </div>
            ))}
            {b.paastande.length > 1 && <div style={{ fontSize: 12, color: T.inkMuted, padding: '4px 0 0 10px' }}>Udgaverne angiver forskellige datoer; den valgte vises for læseren.</div>}
          </div>
        ))}
        <div style={{ fontSize: 12, color: T.inkMuted, paddingTop: 6 }}>Vielse og skilsmisse kan endnu ikke rettes her.</div>
      </div>

      <div style={{ display: 'flex', alignItems: 'baseline' }}>
        {sektion(`Børn (${ark.boern.length})`)}
        <span style={{ flex: 1 }} />
        {kanRedigere && <button type="button" onClick={() => onTilfoejBarn(ark.familyId)} style={{ ...lilleKnap(), fontWeight: 600, fontSize: 12.5 }}>+ Tilføj barn</button>}
      </div>
      <div style={boks}>
        {ark.boern.length === 0 && <div style={{ fontSize: 13.5, color: T.inkMuted }}>Ingen børn registreret.</div>}
        {ark.boern.map((b, i) => {
          const op = nudgeOrdinal(ark.boern, i, 'op');
          const ned = nudgeOrdinal(ark.boern, i, 'ned');
          const base = { subjektType: 'person', subjektId: b.personId, familyId: ark.familyId, personId: b.personId, rolle: b.rolle } as const;
          return (
            <div key={`${b.personId}:${b.rolle}`} style={{ ...raekke, flexWrap: 'wrap' }}>
              <span style={{ fontFamily: T.mono, fontSize: 11, color: T.inkMuted, minWidth: 18 }}>{i + 1}.</span>
              <span style={{ flex: 1, minWidth: 180, fontSize: 14.5, fontWeight: 600 }}>{link('person', b.personId, navn(b.personId))}</span>
              <span style={{ fontSize: 12.5, color: T.inkMuted }}>{[ROLLE_TEKST[b.rolle] ?? b.rolle, personInfo(b.personId).aar].filter(Boolean).join(' · ')}</span>
              {kanRedigere ? (
                <span style={{ display: 'flex', alignItems: 'center', gap: 4 }}>
                  <button type="button" aria-label={`Flyt ${navn(b.personId)} op`} disabled={op == null} style={lilleKnap(op != null)}
                    onClick={() => op != null && void skriv({ art: 'setFamilieOrdinal', ...base, ordinal: op }, 'Flyt op')}>↑</button>
                  <button type="button" aria-label={`Flyt ${navn(b.personId)} ned`} disabled={ned == null} style={lilleKnap(ned != null)}
                    onClick={() => ned != null && void skriv({ art: 'setFamilieOrdinal', ...base, ordinal: ned }, 'Flyt ned')}>↓</button>
                  <select aria-label={`Tillid til ${navn(b.personId)} som barn`} value={b.konfidens ?? ''}
                    onChange={(e) => void skriv({ art: 'setFamilieKonfidens', ...base, konfidens: e.target.value || null } as Change, 'Tillid')}
                    style={{ fontSize: 12, border: `1px solid ${T.lineStrong}`, borderRadius: 6, padding: '2px 4px', background: '#fff' }}>
                    <option value="">tillid ikke angivet</option>
                    {KONFIDENSER.map((k) => <option key={k} value={k}>{k}</option>)}
                  </select>
                  <button type="button" aria-label={`Fjern ${navn(b.personId)} fra familien`} style={lilleKnap()}
                    onClick={() => void skriv({ art: 'sletFamilieLink', ...base }, 'Fjern barn')}>✕</button>
                </span>
              ) : (b.konfidens ? <span style={{ fontSize: 12, color: T.inkMuted }}>{b.konfidens}</span> : null)}
            </div>
          );
        })}
        {kanRedigere && ark.boern.length > 0 && (
          <div style={{ fontSize: 12, color: T.inkMuted, paddingTop: 6 }}>
            Et barn kan kun have én fødselsfamilie. Forældre-påstande afgøres og børn flyttes til en anden familie på barnets side.
          </div>
        )}
      </div>

      {tvillinger.length > 0 && (
        <>
          {sektion('Samme par i en anden udgave')}
          <div style={boks}>
            {tvillinger.map((t) => (
              <div key={t.familyId} style={raekke}>
                <span style={{ flex: 1, fontSize: 14 }}>{link('family', t.familyId, `Familie #${t.familyId}`)}</span>
                <span style={{ fontSize: 12.5, color: T.inkMuted }}>{[t.sourceIds.map(kildeNavn).join(' · '), `${t.boern.length} børn`].filter(Boolean).join(' · ')}</span>
              </div>
            ))}
            <div style={{ fontSize: 12, color: T.inkMuted, paddingTop: 6 }}>Hver udgave har sin egen familie-post; de flettes ikke, men parterne er koblet som samme person.</div>
          </div>
        </>
      )}

      <div style={{ fontSize: 12, color: T.inkMuted, marginTop: 18 }}>Ændringer af en familie står i historikken på den person, ændringen gjaldt.</div>
    </div>
  );
}
