import { kunIAeldreUdgave } from './kunIAeldreUdgave';
import { postFrase, postSted } from './postMarkeringer';
import type { FamilieModel } from './types';

// kunISourceIds: de udgaver (source-id), barnet står i — personsiden gør navnet til et link, når en af dem er valgt.
export type KunIAeldreTekst = { maerke: string; forklaring: string; linje: string; kunISourceIds: string[]; fejl?: boolean; rigtigId?: string };

// En nulevende står også i den nyere udgave (projektejeren 2026-11-21): aldrig »kun i« for en levende.
export function kunIAeldreTekst(model: FamilieModel, personId: string): KunIAeldreTekst | null {
  if (model.byId[personId]?.levende) return null;
  const fejl = fejlTekst(model, personId);
  if (fejl) return fejl;
  const resultat = kunIAeldreUdgave(personId, model.indexes.parentsByChild[personId] ?? [], model.bogNrBy, model.udgaver);
  if (!resultat) return null;
  const labels = new Map((model.udgaver ?? []).map((u) => [u.sourceId, u.label]));
  const kendte = resultat.kunI.filter((sid) => labels.has(sid));
  const kun = kendte.map((sid) => labels.get(sid)!).join(' og ');
  const ikke = labels.get(resultat.ikkeI);
  if (!kun || ikke == null) return null;
  return {
    maerke: `Kun i ${kun}`,
    forklaring: `Står i ${kun}, men ikke i ${ikke}.`,
    linje: `Nævnes kun i ${kun} og er ikke med i ${ikke}.`,
    kunISourceIds: kendte,
  };
}

// #541: en fejlpost_af-markering mellem to rækker, der IKKE er samme person i modellen (X = fejlen, Y = den rigtige).
type FejlPar = { label: string; sourceId: string; x: string; y: string; stedX: string; stedY: string; frasX: string };

function kanon(model: FamilieModel, id: string): string {
  return model.canonicalIdById?.[id] ?? id;
}

function fejlPar(model: FamilieModel, fra: string, til: string): FejlPar | null {
  const kx = model.koordinatForPersonRaekke?.[fra];
  const ky = model.koordinatForPersonRaekke?.[til];
  if (!kx || !ky || kx.sourceId !== ky.sourceId) return null;
  const label = (model.udgaver ?? []).find((u) => u.sourceId === kx.sourceId)?.label;
  const stedX = postSted(kx);
  const stedY = postSted(ky);
  const frasX = postFrase(kx);
  if (!label || !stedX || !stedY || !frasX) return null;
  return { label, sourceId: kx.sourceId, x: kanon(model, fra), y: kanon(model, til), stedX, stedY, frasX };
}

function pronomen(model: FamilieModel, id: string): string {
  const koen = model.byId[id]?.koen;
  return koen === 'mand' ? 'ham' : koen === 'kvinde' ? 'hende' : 'personen';
}

const foedt = (model: FamilieModel, id: string): number | null => model.byId[id]?.born ?? null;

function fejlTekst(model: FamilieModel, personId: string): KunIAeldreTekst | null {
  for (const m of model.postMarkeringer ?? []) {
    if (m.rolle !== 'fejlpost_af') continue;
    const p = fejlPar(model, m.fra, m.til);
    if (!p || p.x !== personId || p.y === personId) continue;
    const aarX = foedt(model, p.x);
    const aarY = foedt(model, p.y);
    const del = (aar: number | null, sted: string) => (aar != null ? `født ${aar} (${sted})` : `(${sted})`);
    const tekst = `${p.label} nævner ${pronomen(model, p.x)} to gange: ${del(aarX, p.stedX)} og ${del(aarY, p.stedY)}. Redaktionen vurderer, at den første er en fejl.`;
    return { maerke: `Formentlig fejl i ${p.label}`, forklaring: tekst, linje: tekst, kunISourceIds: [p.sourceId], fejl: true, rigtigId: p.y };
  }
  return null;
}

export function fejlpostSpejl(model: FamilieModel, personId: string): { tekst: string; fejlId: string }[] {
  const ud: { tekst: string; fejlId: string }[] = [];
  const set = new Set<string>();  // én linje pr. fejlpost (to medlemsrækker gav ellers samme linje og React-nøgle to gange)
  for (const m of model.postMarkeringer ?? []) {
    if (m.rolle !== 'fejlpost_af') continue;
    const p = fejlPar(model, m.fra, m.til);
    if (!p || p.y !== personId || p.x === personId || !model.byId[p.x] || set.has(p.x)) continue;
    set.add(p.x);
    const aarX = foedt(model, p.x);
    const tekst = `${p.label} nævner også ${pronomen(model, p.y)} ${p.frasX}${aarX != null ? ` (født ${aarX})` : ''}; redaktionen vurderer, at den post er en fejl.`;
    ud.push({ tekst, fejlId: p.x });
  }
  return ud;
}
