import { lineageIdAfNoegle } from './adelsnavn';
import type { GenCoord } from './generations';
import { columnLabel, type GenCoords, type TreeColumn } from './tree';
import type { Model } from './types';

export type SlaegtledTal = { lokal: number; gennem: number | null; linje: string };

export type KolonneVisning = {
  slaegtskab: string | null;
  tal: SlaegtledTal | null;
  afvigendeLinjenavn: string | null;
};

export type SlaegtledVisning = {
  baand: { linje: string; navn: string } | null;
  kolonner: Record<string, KolonneVisning>;
};

export function slaegtledTalTekst(t: Pick<SlaegtledTal, 'lokal' | 'gennem'>): string {
  return t.gennem == null ? `${t.lokal}. slægtled` : `${t.lokal}. (${t.gennem}.) slægtled`;
}

function linjeForKoordinat(model: Model, personId: string, c: GenCoord): string | null {
  const lineageIds = new Set<string>();
  for (const r of model.linjeRaekkerBy?.[personId] ?? []) {
    if (r.sourceId === c.sourceId && r.entry.code === c.linje && r.lineageId != null) {
      lineageIds.add(r.lineageId);
    }
  }
  if (lineageIds.size !== 1) return null;
  const [lineageId] = lineageIds;
  const poster = model.lineage?.list.filter((post) => lineageIdAfNoegle(post.linje) === lineageId) ?? [];
  return poster.length === 1 ? poster[0].linje : null;
}

function faellesTal(tal: SlaegtledTal[], kraevGennemEnighed = false): SlaegtledTal | null {
  const [foerste] = tal;
  if (!foerste || !tal.every((t) => t.linje === foerste.linje && t.lokal === foerste.lokal)) return null;
  if (tal.every((t) => t.gennem === foerste.gennem)) return foerste;
  return kraevGennemEnighed ? null : { ...foerste, gennem: null };
}

type UdgaveTal = SlaegtledTal & { sourceId: string; aar: number };

function nyesteTal(raekker: UdgaveTal[]): SlaegtledTal | null {
  const aar = Math.max(...raekker.map((r) => r.aar));
  const nyeste = raekker.filter((r) => r.aar === aar);
  if (new Set(nyeste.map((r) => r.sourceId)).size !== 1) return null;
  return faellesTal(nyeste.map(({ linje, lokal, gennem }) => ({ linje, lokal, gennem })));
}

export function slaegtledVisning(
  model: Model, cols: TreeColumn[], genCoords: GenCoords | undefined, anchorId: string,
): SlaegtledVisning {
  const aarPrUdgave = new Map((model.udgaver ?? []).map((u) => [u.sourceId, u.aar ?? Number.NEGATIVE_INFINITY]));
  const linjeliste = model.lineage?.list ?? [];
  const koordinater = (personId: string) => genCoords?.[personId] ?? [];
  const gyldigLinje = (personId: string, c: GenCoord) =>
    aarPrUdgave.has(c.sourceId) ? linjeForKoordinat(model, personId, c) : null;

  // Unummererede koordinater bidrager også til ankerets linjebånd.
  const ankerlinjer = new Set(koordinater(anchorId).map((c) => gyldigLinje(anchorId, c)));
  ankerlinjer.delete(null);
  const baandposter = linjeliste.filter((post) =>
    ankerlinjer.has(post.linje) && (ankerlinjer.size === 1 || post.headId === anchorId),
  );
  const baandpost = baandposter.length === 1 ? baandposter[0] : null;
  const baand = baandpost?.navn != null ? { linje: baandpost.linje, navn: baandpost.navn } : null;

  const talPrLinje = (personId: string): SlaegtledTal[] => {
    const prLinje = new Map<string, UdgaveTal[]>();
    for (const c of koordinater(personId)) {
      if (c.lokal == null) continue;
      const aar = aarPrUdgave.get(c.sourceId);
      if (aar == null) continue;
      const linje = linjeForKoordinat(model, personId, c);
      if (linje == null) continue;
      const raekker = prLinje.get(linje) ?? [];
      raekker.push({ linje, lokal: c.lokal, gennem: c.gennem, sourceId: c.sourceId, aar });
      prLinje.set(linje, raekker);
    }
    return [...prLinje.values()].map(nyesteTal).filter((t) => t != null);
  };

  const kolonneTal = (col: TreeColumn): SlaegtledTal | null => {
    if (col.kind === 'anchor' && baand) {
      return talPrLinje(anchorId).find((t) => t.linje === baand.linje) ?? null;
    }
    const prPerson = new Map<string, SlaegtledTal>();
    for (const p of col.people) {
      const tal = talPrLinje(p.id);
      const iSammenhaeng = tal.find((t) => t.linje === baand?.linje) ?? (tal.length === 1 ? tal[0] : null);
      if (iSammenhaeng) prPerson.set(p.id, iSammenhaeng);
    }
    return faellesTal([...prPerson.values()]) ?? (col.selectedId != null ? prPerson.get(col.selectedId) ?? null : null);
  };

  const kandidatTal = (col: TreeColumn): SlaegtledTal | null => {
    const markeretId = col.depth === 1 ? anchorId
      : cols.find((c) => c.kind === 'ancestor' && c.depth === col.depth - 1)?.selectedId;
    if (markeretId == null) return null;

    // Brug samme kilde, rå lineage-id og lokale slægtled som ved dannelsen af kandidatringen.
    const markerede = koordinater(markeretId);
    const tal: SlaegtledTal[] = [];
    for (const p of col.people) {
      for (const c of koordinater(p.id)) {
        if (c.lokal == null || c.lineageId == null) continue;
        const matcher = markerede.some((m) =>
          m.sourceId === c.sourceId && m.lineageId === c.lineageId && m.lokal != null
          && m.lokal > 1 && c.lokal === m.lokal - 1,
        );
        if (!matcher) continue;
        const linje = gyldigLinje(p.id, c);
        if (linje != null) tal.push({ linje, lokal: c.lokal, gennem: c.gennem });
      }
    }
    return faellesTal(tal, true);
  };

  const kolonner: Record<string, KolonneVisning> = {};
  for (const col of cols) {
    const tal = col.candidate ? kandidatTal(col) : kolonneTal(col);
    const slaegtskab = col.candidate || col.kind === 'anchor' || (col.depth > 4 && tal != null)
      ? null
      : columnLabel({ kind: col.kind, depth: col.depth, slaegtled: null, linje: null });
    const afvigendeLinjenavn = baand && tal && tal.linje !== baand.linje
      ? linjeliste.find((post) => post.linje === tal.linje)?.navn ?? null
      : null;
    kolonner[col.key] = { slaegtskab, tal, afvigendeLinjenavn };
  }
  return { baand, kolonner };
}
