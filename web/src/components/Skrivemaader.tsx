// Andre skrivemåder af et slægtsnavn (»Prøveflet« for »Prøvefleth«), kun for redaktionen. De hører til slægtens rod, så afsnittet er det samme på
// alle slægtens linjer. Skriver aldrig selv: alt går gennem Redaktionens `run`.
import { useEffect, useState } from 'react';
import { hentNavneformer, kanFortrydesTekst, type Navneform } from '@daa/core';
import type { SourceRow } from '../data/redaktionRead';
import type { Change } from '../data/redaktionWrite';
import { supabase } from '../supabase';
import { T } from '../theme';
import { bekraeftLinje, type BekraeftValg } from './BekraeftDialog';
import { useFormular } from './GodsRedigering';
import { KildeFelt, kildeFejlTekst, TOM_KILDE } from './KildeFelt';

const knap = { fontFamily: 'inherit', fontSize: 13, fontWeight: 600, borderRadius: 7, padding: '7px 13px', cursor: 'pointer' } as const;

export function Skrivemaader({ rod, revision, sources, kildelisteFejl, dryRun, run, spoerg }: {
  rod: { id: string; navn: string };
  revision: number; // stiger efter enhver skrivning og fortrydelse: listen hentes igen
  sources: SourceRow[]; kildelisteFejl: boolean; dryRun: boolean;
  run: (c: Change, titel: string, o?: { kastKildeFejl?: boolean }) => Promise<{ dryRun: boolean } | undefined>;
  spoerg: (valg: BekraeftValg) => void;
}) {
  const [former, setFormer] = useState<Navneform[] | null>(null);
  const [hentFejl, setHentFejl] = useState(false);
  const [forsoeg, setForsoeg] = useState(0);
  const [kildeFejl, setKildeFejl] = useState<string | null>(null);
  useEffect(() => {
    let aktuel = true;
    hentNavneformer(supabase).then(
      (alle) => { if (aktuel) { setFormer(alle.filter((f) => f.linjeId === rod.id)); setHentFejl(false); } },
      () => { if (aktuel) setHentFejl(true); },
    );
    return () => { aktuel = false; };
  }, [rod.id, revision, forsoeg]);

  const tom = { form: '', sourceId: '', side: '' };
  const { v, saet, gemmer, gem } = useFormular(`skrivemaade:${rod.id}`, `Skrivemåde af ${rod.navn}`, tom, (x) => [x.form, x.side]);
  const klar = v.form.trim() !== '' && v.sourceId !== '' && !gemmer;
  const tilfoej = () => {
    setKildeFejl(null);
    gem(() => run({ art: 'tilfoejNavneform', subjektType: 'lineage', subjektId: rod.id, vaerdi: v.form, kildeSourceId: Number(v.sourceId), kildeSideTrykt: v.side },
      'Skrivemåde', { kastKildeFejl: true }), tom, () => undefined)
      .catch((e) => setKildeFejl(kildeFejlTekst(String((e as Error)?.message ?? e))));
  };
  const fjern = (f: Navneform) => spoerg({
    titel: 'Fjern skrivemåden?',
    tekst: <>{bekraeftLinje('Skrivemåde', f.form)}<p>Personer, der er skrevet sådan i bogen, får igen »{rod.navn}« sat efter navnet.</p></>,
    knap: 'Fjern skrivemåden', fortrydelse: kanFortrydesTekst('red_tilbagetraek_fakta'), farlig: true,
    udfoer: () => run({ art: 'tilbagetraekFakta', subjektType: 'lineage', subjektId: rod.id, factId: f.factId }, 'Fjern skrivemåde'),
  });

  return (
    <section aria-label={`Skrivemåder af ${rod.navn}`} style={{ marginTop: 24, background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px', fontSize: 13.5 }}>
      <div style={{ fontWeight: 600, color: T.ink }}>Andre skrivemåder af »{rod.navn}«</div>
      <p style={{ margin: '4px 0 10px', color: T.inkMuted, lineHeight: 1.45 }}>
        Gælder hele slægten. Ender en persons navn på en af dem, sættes »{rod.navn}« ikke også på. Bogens ord ændres ikke.
      </p>
      {hentFejl ? (
        <p role="alert" style={{ color: T.danger }}>Skrivemåderne kunne ikke hentes. <button type="button" style={knap} onClick={() => setForsoeg((n) => n + 1)}>Prøv igen</button></p>
      ) : !former ? <p role="status" style={{ color: T.inkMuted }}>Henter skrivemåderne …</p> : former.length > 0 && (
        <ul style={{ listStyle: 'none', margin: '0 0 10px', padding: 0 }}>
          {former.map((f) => (
            <li key={f.factId} style={{ display: 'flex', alignItems: 'center', gap: 12, padding: '4px 0' }}>
              <span>{f.form}</span>
              <button type="button" aria-label={`Fjern skrivemåden ${f.form}`} onClick={() => fjern(f)} style={{ ...knap, padding: '4px 10px', color: T.danger, background: 'none', border: `1px solid ${T.lineStrong}` }}>Fjern</button>
            </li>
          ))}
        </ul>
      )}
      <fieldset disabled={gemmer} style={{ border: 0, padding: 0, margin: 0, minWidth: 0 }}>
        <label style={{ display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted }}>Ny skrivemåde, uden »von« eller »af«
          <input value={v.form} onChange={(e) => saet({ form: e.target.value })}
            style={{ display: 'block', width: '100%', marginTop: 4, fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '8px 10px' }} />
        </label>
        <KildeFelt kunBog sources={sources} kildelisteFejl={kildelisteFejl} dryRun={dryRun} fejl={kildeFejl}
          vaerdi={{ ...TOM_KILDE, sourceId: v.sourceId ? Number(v.sourceId) : null, sideTrykt: v.side }}
          onChange={(k) => { setKildeFejl(null); saet({ sourceId: k.sourceId == null ? '' : String(k.sourceId), side: k.sideTrykt }); }} />
        <button type="button" disabled={!klar} onClick={tilfoej}
          style={{ ...knap, marginTop: 10, border: 0, color: '#fff', background: T.bordeaux, opacity: klar ? 1 : 0.45 }}>Tilføj skrivemåde</button>
      </fieldset>
    </section>
  );
}
