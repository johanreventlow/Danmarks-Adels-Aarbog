// Bogen står allerede med oplysningen, men et andet sted end i den åbne formular (#552): vej til »Ret« på dens linje i Samlet.
import type { PublicPersonFactRow } from '@daa/core';
import { redaktionPersonPath } from '../../data/nav';
import { Link } from '../../Link';
import type { SideProps } from '../HvadErGalt';
import { rettemaalMedEvidens } from '../samletData';
import { LINK, LINKKNAP } from '../udseende';
import { tekstAf } from './kildebogen';

export function BogenStaarMed({ p, bog, raekke }: { p: SideProps; bog: string; raekke: PublicPersonFactRow }) {
  const factId = String(raekke.fact_id);
  const personId = String(raekke.person_id);
  const linje = p.alt.linjer.find((l) => rettemaalMedEvidens(l, p.samlet.evidens).some((m) => m.maal.factId === factId));
  return (
    <>
      {bog} står allerede med {tekstAf(raekke)}. Er det læst forkert, så ret det dér.{' '}
      {linje ? <button type="button" onClick={() => p.onRetLinje(linje)} style={LINKKNAP}>Ret linjen »{p.navnPaa(linje)}«</button>
        : <Link href={redaktionPersonPath(personId)} onNavigate={() => p.onGammel(personId)} style={LINK}>Åbn den gamle visning</Link>}
    </>
  );
}
