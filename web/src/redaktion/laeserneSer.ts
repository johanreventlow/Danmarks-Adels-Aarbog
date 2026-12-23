// Hvor læserne ser en oplysning, som faktalisten ikke viser, når siden åbner (#552). Læserne har ingen samlet visning: de
// ser én udgave ad gangen, og leveår, navn og titel øverst følger personens rækker og ikke den valgte udgave.
import { byggRedaktionsLinjer, LAESER_TEKST, leveaarForGruppe, visningsFaktum, type LivsRaekke, type RedaktionsLinje, type Udgave, type UdgaveFaktaInput } from '@daa/core';

export type LaeserGrundlag = {
  input: UdgaveFaktaInput; egne: ReadonlySet<string>;
  udgaver: Udgave[]; // dem, læserne kan vælge
  raekker: LivsRaekke[]; // den nyeste først
};
type Oplysning = NonNullable<RedaktionsLinje['redaktionens']>;

// Rækken, årene tages fra: står netop denne slags dato i dem?
function iLeveaarene(o: Oplysning, faktatype: string, { input, raekker }: LaeserGrundlag): string | null {
  const { aar, kildeId } = leveaarForGruppe(raekker);
  if (!aar || kildeId !== o.personId) return null;
  const kun = (felt: 'foedt' | 'doed' | 'floruit') => leveaarForGruppe(raekker.map((r) =>
    ({ id: r.id, foedt: null, doed: null, floruit: null, ...(r.id === kildeId ? { [felt]: r[felt] } : {}) }))).aar;
  if (faktatype === 'fødsel' || faktatype === 'død') {
    const vist = visningsFaktum(input.rows, o.personId, faktatype) === o.factId && kun(faktatype === 'død' ? 'doed' : 'foedt') !== '';
    return vist ? LAESER_TEKST.leveaar : null;
  }
  // »Nævnes …« er spændet over rækkens øvrige daterede oplysninger; om netop denne flytter det, kan ikke ses her
  const dateret = input.rows.some((r) => String(r.assertion_id) === o.assertionId && (r.date_min || r.date_max));
  return dateret && kun('floruit') === aar ? LAESER_TEKST['leveaar-maaske'] : null;
}

function vedNavnet(o: Oplysning, faktatype: string, { input, raekker }: LaeserGrundlag): string | null {
  if (faktatype !== 'navn' && faktatype !== 'titel') return null;
  if (visningsFaktum(input.rows, o.personId, faktatype) !== o.factId) return null;
  const nyeste = raekker[0].id;
  if (faktatype === 'navn') return o.personId === nyeste ? LAESER_TEKST.navn : null;
  const nyesteTitel = visningsFaktum(input.rows, nyeste, 'titel');
  const nyesteHarTitel = input.rows.some((r) => String(r.fact_id) === nyesteTitel && r.chosen && r.conclusion_status === 'afklaret' && r.vaerdi_tekst);
  return o.personId === nyeste || !nyesteHarTitel ? LAESER_TEKST.titel : null;
}

/** Stederne som sætninger; tom = læserne ser oplysningen ingen steder. */
export function hvorLaeserneSer(l: RedaktionsLinje, g: LaeserGrundlag): string[] {
  const o = l.redaktionens;
  if (!o) return [];
  // Som visningForFoedtISlaegten: for en person født i slægten viser ingen udgave fødenavnet.
  const iUdgaver = g.input.foedtISlaegten && l.faktatype === 'fødenavn' ? [] : g.udgaver.filter((u) =>
    byggRedaktionsLinjer(g.input, u.sourceId, g.egne).some((x) => x.visesForLaesere
      && x.maal.some((m) => m.factId === o.factId && m.vistAssertionId === o.assertionId)));
  return [iLeveaarene(o, l.faktatype, g), vedNavnet(o, l.faktatype, g),
    iUdgaver.length ? `Læserne ser den kun, når de vælger ${iUdgaver.map((u) => u.label).join(' eller ')}` : null].filter((t) => t !== null);
}
