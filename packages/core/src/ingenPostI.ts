import { kunIAeldreTekst } from './kunIAeldre';
import type { FamilieModel, ModelPerson } from './types';

export type IngenPostI = { tekst: string; ider: ReadonlySet<string>; alle: boolean };

// Familie er samlet fra alle udgaver, også når læseren har valgt én. Her siges, hvilke af en børneflok den valgte udgave ikke har
// en post om (projektejeren 2026-12-28). Er vi i tvivl, siges intet: forælderen skal selv stå i udgavens stamtavle, og hver af
// barnets person-rækker skal have en kendt udgave. En nulevende, et barn født i eller efter udgivelsesåret og et barn, der
// allerede har mærket »Kun i …«, får ingen note.
export function ingenPostI(model: FamilieModel, foraelderId: string, boern: readonly ModelPerson[], udgaveId: string | null): IngenPostI | null {
  const udgave = udgaveId == null ? undefined : model.udgaver?.find((u) => u.sourceId === udgaveId);
  if (!udgave || !(model.bogNrBy?.[foraelderId] ?? []).some((n) => n.sourceId === udgaveId && n.stamtavle !== false)) return null;

  const raekker = new Map(boern.map((b) => [b.id, [b.id]]));
  for (const [raa, kanonisk] of Object.entries(model.canonicalIdById ?? {})) if (raa !== kanonisk) raekker.get(kanonisk)?.push(raa);

  const mangler = boern.filter((b) => {
    if (b.levende || (b.born != null && udgave.aar != null && b.born >= udgave.aar)) return false;
    const udgaver = raekker.get(b.id)!.map((id) => model.udgaveForPersonRaekke?.[id]);
    return udgaver.every((sid) => sid != null && sid !== udgaveId)
      && !(model.bogNrBy?.[b.id] ?? []).some((n) => n.sourceId === udgaveId)
      && !kunIAeldreTekst(model, b.id);
  });
  if (!mangler.length) return null;
  return { tekst: `Ingen post i ${udgave.label}`, ider: new Set(mangler.map((b) => b.id)), alle: mangler.length === boern.length };
}
