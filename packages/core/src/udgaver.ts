// 6e-1: udgaveoplysninger til faktalæseren (Model.udgaver / udgaveForPersonRaekke) + slukket enighed.
import type { Udgave } from './editionFacts';
import type { RawExtId, RawSource, Union } from './types';
import { udledKilderForAegtefaeller } from './matchUdgaver';
import { udgaveAarOpslag } from './sammeSomRetning';
import type { Koordinat } from './postMarkeringer';

// Faktatyper uden »✓ også« (spec §5.4). Tom indtil projektejerens dom over stikprøven i Task 5 er faldet
// (docs/evidensbaseret-genimport/laeserflade-6e1-maaling.md); sættes derefter her.
export const SLUKKET_ENIGHED: ReadonlySet<string> = new Set<string>();

export function byggUdgaveModel(sources: RawSource[], extIds: RawExtId[]): {
  udgaver: Udgave[];
  udgaveForPersonRaekke: Record<string, string>;
  koordinatForPersonRaekke: Record<string, Koordinat>;
} {
  const udgaver: Udgave[] = sources
    .filter((s) => s.slags === 'DAA-udgave')
    .map((s) => ({ sourceId: String(s.id), label: s.udgave ?? s.titel ?? String(s.id), aar: s.aar ?? null }));
  const kendt = new Set(udgaver.map((u) => u.sourceId));
  const udgaveForPersonRaekke: Record<string, string> = {};
  const koordinatForPersonRaekke: Record<string, Koordinat> = {};
  for (const x of extIds) {
    const pid = String(x.person_id);
    const sid = String(x.source_id);
    if (kendt.has(sid) && !(pid in udgaveForPersonRaekke)) {
      udgaveForPersonRaekke[pid] = sid;
      // tom eller blank nr_label falder tilbage til nr (som null)
      const delnr = x.nr_label?.trim() || (x.nr != null ? String(x.nr) : null);
      koordinatForPersonRaekke[pid] = {
        sourceId: sid,
        nr: x.linje && delnr ? `${x.linje}-${delnr}` : null,
        side: x.trykt_side?.trim() || null,
        provenance: x.provenance ?? null,
      };
    }
  }
  return { udgaver, udgaveForPersonRaekke, koordinatForPersonRaekke };
}

/** Bogens årstal pr. person-række, til leveårene (vaelgDatoKilde). En ægtefælle uden egen post får partnerens bog, når
 *  partnerne peger på netop én. Rækker uden kendt årstal er ikke med. */
export function byggUdgaveAar(
  personIds: readonly string[], sources: RawSource[], extIds: RawExtId[], unions: Union[],
): Record<string, number> {
  const kilder = sources.filter((s) => s.slags === 'DAA-udgave').map((s) => ({ id: Number(s.id), aar: s.aar }));
  const kendt = new Set(kilder.map((k) => k.id));
  const kilderAf = new Map<string, number[]>(personIds.map((id) => [id, []]));
  for (const x of extIds) if (kendt.has(Number(x.source_id))) kilderAf.get(String(x.person_id))?.push(Number(x.source_id));
  const personer = udledKilderForAegtefaeller([...kilderAf].map(([id, sourceIds]) => ({ id, sourceIds })), unions);
  const opslag = udgaveAarOpslag(personer, kilder);
  return Object.fromEntries(personer.flatMap(({ id }) => { const aar = opslag(id); return aar == null ? [] : [[id, aar]]; }));
}
