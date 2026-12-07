export type VaabenRaekke = { id: string; blasonering: string; note: string };
export type VaabenKobling = { ejerType: 'slaegt' | 'lineage'; ejerId: string; vaabenId: string };
export type VaabenLinje = { id: string; navn: string };
export type VaabenVisning<M> = { vaaben: VaabenRaekke; farve: M | null; maerke: M | null };
export type VaabenOversigt<M> = {
  slaegt: VaabenVisning<M> | null;
  linjer: { linje: VaabenLinje; vaaben: VaabenVisning<M> }[];
  oevrige: VaabenVisning<M>[];
  maerkeIder: Set<string>;
};

export function vaabenFarve<M extends { maerke?: boolean }>(
  medier: readonly M[], brugbar: (m: M) => boolean,
): M | null {
  return medier.find((m) => m.maerke !== true && brugbar(m)) ?? null;
}

export function vaabenOversigt<M extends { id: string; maerke?: boolean }>({
  vaaben, koblinger, medierPrVaaben, linjer, slaegtId, brugbar = () => true,
}: {
  vaaben: VaabenRaekke[]; koblinger: VaabenKobling[]; medierPrVaaben: Record<string, M[]>;
  linjer: VaabenLinje[]; slaegtId: string | null; brugbar?: (m: M) => boolean;
}): VaabenOversigt<M> {
  const maerkeIder = new Set(
    Object.values(medierPrVaaben).flat().filter((m) => m.maerke === true).map((m) => m.id),
  );
  const visninger = vaaben.map((raekke) => {
    const medier = medierPrVaaben[raekke.id] ?? [];
    const farve = vaabenFarve(medier, (m) => !maerkeIder.has(m.id) && brugbar(m));
    const maerke = medier.find((m) => m.maerke === true && brugbar(m)) ?? farve;
    return { vaaben: raekke, farve, maerke };
  });
  const prId = new Map(visninger.map((v) => [v.vaaben.id, v]));
  const koblet = new Set(koblinger.map((k) => k.vaabenId));
  const slaegtsKobling = koblinger.find((k) => k.ejerType === 'slaegt' && k.ejerId === slaegtId);
  const prLinje = new Map(koblinger.filter((k) => k.ejerType === 'lineage').map((k) => [k.ejerId, k.vaabenId]));

  return {
    slaegt: slaegtsKobling ? prId.get(slaegtsKobling.vaabenId) ?? null : null,
    linjer: linjer.flatMap((linje) => {
      const vaabenId = prLinje.get(linje.id);
      const visning = vaabenId == null ? undefined : prId.get(vaabenId);
      return visning ? [{ linje, vaaben: visning }] : [];
    }),
    oevrige: visninger.filter((v) => !koblet.has(v.vaaben.id)),
    maerkeIder,
  };
}
