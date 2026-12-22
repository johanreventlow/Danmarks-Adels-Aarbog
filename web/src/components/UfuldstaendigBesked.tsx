// Linjen under sidehovedet, når en del af opstartens hentninger faldt tilbage til tomt (#444 §3): læseren skal vide,
// at der kan mangle noget, og kunne prøve igen uden at miste siden.
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { tilstandSekundaer } from './Tilstand';

export function UfuldstaendigBesked({ henter, onProevIgen }: { henter: boolean; onProevIgen: () => void }) {
  const smal = useSmalSkaerm();
  return (
    <div role="status" style={{ flex: 'none', display: 'flex', flexWrap: 'wrap', alignItems: 'center', justifyContent: 'center', gap: '6px 14px', padding: '6px 16px', background: T.surfaceSunken, borderBottom: `1px solid ${T.line}`, fontFamily: T.sans, fontSize: 13.5, lineHeight: '20px', color: T.inkSecondary }}>
      <span style={{ minWidth: 0 }}>Nogle oplysninger kunne ikke hentes, så der kan mangle noget på siden.</span>
      <button type="button" onClick={onProevIgen} disabled={henter} style={{ ...tilstandSekundaer, fontSize: 13, padding: '4px 12px', borderRadius: 8, minHeight: smal ? 44 : 30, cursor: henter ? 'default' : 'pointer', color: henter ? T.inkMuted : T.ink }}>
        {henter ? 'Henter …' : 'Prøv igen'}
      </button>
    </div>
  );
}
