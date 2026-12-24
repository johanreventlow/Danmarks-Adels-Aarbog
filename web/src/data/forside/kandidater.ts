// Forside-filens personliste og de personer, filen henter biografier og livsdatoer for (#607 pkt 1c). Biografierne er
// den dyreste del af filen, og en person, der aldrig kan komme på forsiden (død som barn, død for under 25 år siden,
// ingen datoer), får aldrig et kort: feedet udtynder til forsideværdige personer, før noget kort bygges
// (kunForsideVaerdige i @daa/feed). Filen springer dem derfor over.
//
// Reglen skal give en OVERMÆNGDE af browserens forsideværdige personer, aldrig en undermængde:
// - Samme livsdato-regel som browseren (forsideLivsdatoOk) på samme datolæsning (livsdatoFelter).
// - Navnekravet springes over her (det kræver familien og visningsnavnet); browseren tager det.
// - Et år frem: filen kan bruges op til ~25 t efter, den er bygget, også hen over et nytår.
// - Browseren folder samme_som-rækker til én person og tager datoerne fra én af dem, mens biografien kan ligge på en
//   anden. Derfor kommer hele gruppen med, hvis én af rækkerne består — og alle relationer tæller, også de ikke
//   afklarede, så grupperne højst bliver for store. Kan relationerne ikke hentes, tages alle personer med.
// Kun relative importer af afhængighedsfrie kernefiler: Edge-bundtet kan ikke slå @daa/* op (edgeImporter.test.ts).
import { getAll } from '../../../../packages/core/src/getAll';
import { livsdatoFelter } from '../../../../packages/core/src/livsdatoFelter';
import { forsideLivsdatoOk } from '../../../../packages/feed/src/forsideLivsdato';
import type { Sb } from './kilder';

export type PersonDatoRaekke = { id: number | string; visning_foedt: string | null; visning_doed: string | null };
export type SammeSomRaekke = { subjekt_id: number | string; objekt_id: number | string };

const somTal = (ider: Iterable<number | string>): number[] =>
  [...ider].map(Number).filter(Number.isFinite).sort((a, b) => a - b);

// Navnet på den samme_som-gruppe, en person hører til (personen selv, hvis den står alene).
export function gruppeAf(sammeSom: readonly SammeSomRaekke[]): (id: number | string) => string {
  const far = new Map<string, string>();
  const rod = (id: string): string => {
    let r = id;
    for (let f = far.get(r); f !== undefined && f !== r; f = far.get(r)) r = f;
    return r;
  };
  for (const k of sammeSom) {
    const a = rod(String(k.subjekt_id));
    const b = rod(String(k.objekt_id));
    if (a !== b) far.set(a, b);
  }
  return (id) => rod(String(id));
}

export function forsideKandidater(
  personer: readonly PersonDatoRaekke[],
  sammeSom: readonly SammeSomRaekke[] | null,
  dagsAar: number,
): number[] {
  if (sammeSom === null) return somTal(personer.map((p) => p.id));
  const gruppe = gruppeAf(sammeSom);
  const godeGrupper = new Set(personer
    .filter((p) => forsideLivsdatoOk(livsdatoFelter(p.visning_foedt, p.visning_doed), dagsAar))
    .map((p) => gruppe(p.id)));
  return somTal(personer.filter((p) => godeGrupper.has(gruppe(p.id))).map((p) => p.id));
}

// personIder: alle person-id'er, gæsten (RLS) kan se — filen bærer dem, så browseren kan se, om filen dækker dens
// model. kandidater: dem, filen henter biografier og livsdatoer for. Personlisten kaster ved fejl (filen kan ikke
// bygges uden); samme_som-relationerne er kun en indsnævring og falder tilbage til alle personer. gruppe: null, når
// grupperne ikke kendes.
export async function hentForsideKandidater(sb: Sb, dagsAar: number): Promise<{
  personIder: number[]; kandidater: number[]; gruppe: ((id: number | string) => string) | null;
}> {
  const [personer, sammeSom] = await Promise.all([
    getAll<PersonDatoRaekke>(() => sb.from('person').select('id,visning_foedt,visning_doed').order('id')),
    getAll<SammeSomRaekke>(() => sb.from('relation').select('subjekt_id,objekt_id')
      .eq('rolle', 'samme_som').eq('subjekt_type', 'person').eq('objekt_type', 'person').order('id'))
      .catch((e: unknown) => {
        console.warn('[forside-data] samme_som-relationerne kunne ikke hentes — henter for alle personer:', e);
        return null;
      }),
  ]);
  return {
    personIder: somTal(personer.map((p) => p.id)),
    kandidater: forsideKandidater(personer, sammeSom, dagsAar),
    gruppe: sammeSom && gruppeAf(sammeSom),
  };
}
