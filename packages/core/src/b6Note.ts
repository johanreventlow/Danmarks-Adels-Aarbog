// 6e-2 (spec §12.4): hovedet viser linjenavne pr. valgt udgave, og B6-noten sammenligner med de andre udgaver.
import type { SourceRef } from './types';

// Ligger i appens lokale kopi: et nyt felt kræver en ny KOPI_FORMAT_VERSION (mobile/src/data/lokalKopi/format.ts).
export type LinjeRaekke = {
  sourceId: string;
  udgave: string;
  entry: { code: string; label: string | null };
  // Linjens navn til læseren (linjeVisningsnavn): uden romertal, undtagen ved forveksling.
  navn: string;
  lineageId: string | null;
  provenance: 'placement' | 'legacy_external_id';
};

// Den valgte udgaves linjenavne, unikke, i rækkefølgen af første forekomst. Rækker bygges kun, når koden findes
// i kildens stamtavleskema (web/src/data/linjeRaekker.ts), så placement og legacy tæller ens her.
export function linjerForUdgave(raekker: LinjeRaekke[], sourceId: string): string[] {
  const ud: string[] = [];
  for (const r of raekker) {
    if (r.sourceId !== sourceId) continue;
    if (!ud.includes(r.navn)) ud.push(r.navn);
  }
  return ud;
}

// Den udgaves linjerækker, der gælder personen. En linjegrundlægger står to gange i bogen: sidst i linjen, han er født i, og
// først i sin egen. Den, hvor han står i lavest slægtled, gælder (samme orden som sorterKilder; decisions 2026-12-26).
// Kan slægtleddene ikke skille linjerne, gælder de alle.
export function gaeldendeLinjeRaekker(raekker: readonly LinjeRaekke[], kilder: readonly SourceRef[] | undefined, sourceId: string): LinjeRaekke[] {
  const iUdgave = raekker.filter((r) => r.sourceId === sourceId);
  const led = (lineageId: string | null) => Math.min(...(kilder ?? [])
    .filter((k) => k.sourceId === sourceId && k.lineageId != null && k.lineageId === lineageId)
    .map((k) => k.slaegtled ?? Number.POSITIVE_INFINITY));
  const lavest = Math.min(...iUdgave.map((r) => led(r.lineageId)));
  return iUdgave.filter((r) => led(r.lineageId) === lavest);
}

// En note pr. anden kilde med placement (legacy giver aldrig en note): samme kanoniske linje → bekræftelse,
// ellers hvor den anden udgave placerer personen.
export function b6Noter(raekker: LinjeRaekke[], valgtSourceId: string): string[] {
  const valgte = new Set(raekker.filter((r) => r.sourceId === valgtSourceId && r.lineageId != null).map((r) => r.lineageId));
  const udgaver: string[] = [];
  for (const r of raekker) if (r.sourceId !== valgtSourceId && r.provenance === 'placement' && !udgaver.includes(r.sourceId)) udgaver.push(r.sourceId);
  return udgaver.map((sid) => {
    const rs = raekker.filter((r) => r.sourceId === sid && r.provenance === 'placement');
    const udgave = rs[0].udgave;
    const samme = rs.find((r) => r.lineageId != null && valgte.has(r.lineageId));
    return samme
      ? `✓ også i ${udgave} (${samme.navn})`
      : `${udgave} placerer i: ${[...new Set(rs.map((r) => r.navn))].join(', ')}`;
  });
}
