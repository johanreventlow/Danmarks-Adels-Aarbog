// Redaktionens linjelister (web og mobil): hver linje står under sin slægt, også når slægten ikke er udgivet.
import type { PersonKvalitetsarkRow } from './ocrKvalitet';
import { erTekniskLinje } from './lineage';
import { linjerDerErSlaegten, slaegtIdAfNoegle } from './slaegtsregister';
import { STANDARDSLAEGT, type LaeserSlaegt } from './slaegtsvisning';
import type { LinjeEntry } from './types';

export type Slaegtsgruppe<L> = { slaegt: LaeserSlaegt | null; linjer: L[] };

/**
 * Linjerne delt pr. slægt i slægtslistens orden. En linje uden slægt (ældre rækker) er standardslægtens. Er listen ikke
 * hentet, eller er slægten ikke i den, står linjen i en sidste gruppe uden slægt: Redaktionen må ikke miste en linje.
 */
export function linjerUnderSlaegt<L>(slaegter: readonly LaeserSlaegt[], linjer: readonly L[], slaegtIdAf: (l: L) => string | null): Slaegtsgruppe<L>[] {
  const standard = slaegter.find((s) => s.slug === STANDARDSLAEGT.slug && s.id != null) ?? null;
  const slaegtAf = (l: L) => {
    const id = slaegtIdAf(l);
    return id == null ? standard : slaegter.find((s) => s.id === id) ?? null;
  };
  return [...slaegter, null]
    .map((slaegt) => ({ slaegt, linjer: linjer.filter((l) => slaegtAf(l) === slaegt) }))
    .filter((g) => g.linjer.length > 0);
}

/** Modellens linjer pr. slægt, til linjefiltre. En linje, der ikke er oprettet i registret, har ingen kendt slægt. */
export const filterlinjerUnderSlaegt = (slaegter: readonly LaeserSlaegt[], list: readonly LinjeEntry[]): Slaegtsgruppe<LinjeEntry>[] =>
  linjerUnderSlaegt(slaegter, list, (l) => (erTekniskLinje(l.linje) ? '' : slaegtIdAfNoegle(l.linje)));

export type RedLinjeRaekke = {
  id: number | string; source_id?: number | string | null; kode: string | null; navn: string | null; slaegt_id?: number | string | null;
};
const slaegtId = (l: Pick<RedLinjeRaekke, 'slaegt_id'>) => (l.slaegt_id == null ? null : String(l.slaegt_id));

/** Id'erne på de linjerækker, der kun er slægten selv (en slægt uden egne linjer i bogen). */
export function slaegtsraekker(linjer: readonly RedLinjeRaekke[], slaegter: readonly Pick<LaeserSlaegt, 'id' | 'navn'>[]): Set<string> {
  return linjerDerErSlaegten(
    linjer.filter((l) => l.kode && l.slaegt_id != null).map((l) => ({ id: String(l.id), slaegtId: String(l.slaegt_id), navne: l.navn ? [l.navn] : [] })),
    Object.fromEntries(slaegter.filter((s) => s.id != null).map((s) => [s.id!, [s.navn]])),
  );
}

export type Linjevalg = { id: string; kode: string; label: string; sub: string; slaegt: LaeserSlaegt | null };

/**
 * Linjerne til en vælger, samlet pr. slægt. Slægtsrødderne (uden kode) er ikke linjer og er ikke med; en linje, der kun er
 * slægten selv, hedder som slægten.
 */
export function linjevalg(linjer: readonly RedLinjeRaekke[], slaegter: readonly LaeserSlaegt[]): Linjevalg[] {
  const hele = slaegtsraekker(linjer, slaegter);
  return linjerUnderSlaegt(slaegter, linjer.filter((l) => !!l.kode), slaegtId).flatMap(({ slaegt, linjer: egne }) => egne.map((l) => {
    const kode = l.kode!;
    return slaegt && hele.has(String(l.id))
      ? { id: String(l.id), kode: '', label: slaegt.navn, sub: 'hele slægten', slaegt }
      : { id: String(l.id), kode, label: l.navn ?? `Linje ${kode}`, sub: `Linje ${kode}`, slaegt };
  }));
}

/**
 * De linjer, Redaktionen kan skrive tekster til. En linjetekst er offentlig med det samme og spærrer for at fortryde importen,
 * så linjen er først med, når dens slægt er udgivet. Er slægtslisten ikke hentet, kan det ikke vides, og så er den ikke med.
 * En række uden slægt (ældre baser) er standardslægtens.
 */
export const linjerTilTekst = (linjer: readonly RedLinjeRaekke[], slaegter: readonly LaeserSlaegt[]): Linjevalg[] =>
  linjevalg(linjer.filter((l) => l.slaegt_id == null || slaegter.some((s) => s.id === String(l.slaegt_id) && !s.ikkeUdgivet)), slaegter);

/** Kvalitetsarkets rækker med linjens slægt, slået op på udgave og kode. Koden alene er ikke nok: flere slægter har en linje I. */
export function medLinjensSlaegt(
  rows: readonly PersonKvalitetsarkRow[], linjer: readonly RedLinjeRaekke[], slaegter: readonly LaeserSlaegt[],
): PersonKvalitetsarkRow[] {
  const valg = new Map(linjevalg(linjer, slaegter).map((v) => [v.id, v]));
  const opslag = new Map(linjer.filter((l) => l.kode).map((l) => [`${l.source_id}:${l.kode}`, valg.get(String(l.id))]));
  return rows.map((r) => {
    const v = r.linje == null ? undefined : opslag.get(`${r.sourceId}:${r.linje}`);
    return v?.slaegt?.id == null ? r : { ...r, slaegt: { id: v.slaegt.id, navn: v.slaegt.navn, hele: v.kode === '' } };
  });
}
