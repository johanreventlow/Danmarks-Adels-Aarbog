// Personens poster i andre årbøger (#552): redaktøren retter én post ad gangen, så siden skal sige, hvad der står på de andre.
import { useEffect, useState } from 'react';
import type { FamilieUnion, Model, PersonFamilie, SammeSomLink } from '@daa/core';
import { fetchPersonFamilie, fetchSammeSomPar } from '../data/redaktionRead';

type Par = { aId: string; bId: string };

/** Alle poster for samme person, også dem, der kun er koblet gennem en tredje post. Den spurgte selv er med. */
export function sammePerson(par: readonly Par[], id: string): Set<string> {
  const fundet = new Set([id]);
  for (const p of fundet) { // et Set gennemløber også det, der lægges til undervejs
    for (const { aId, bId } of par) {
      if (aId === p) fundet.add(bId);
      if (bId === p) fundet.add(aId);
    }
  }
  return fundet;
}

/** Forhold på den anden post, som mangler her: parten står ikke her, eller et barn gør ikke. Samme person i to årbøger tæller som én. */
export function kunPaaAndenPost(her: PersonFamilie, anden: PersonFamilie, par: readonly Par[]): FamilieUnion[] {
  const med = (personer: { personId: string }[]) => new Set(personer.flatMap((p) => [...sammePerson(par, p.personId)]));
  const parter = med(her.somPartner.flatMap((u) => u.partnere));
  const boern = med(her.somPartner.flatMap((u) => u.boern));
  return anden.somPartner.flatMap((u) => {
    const mangler = u.boern.filter((b) => !boern.has(b.personId));
    return mangler.length || u.partnere.some((p) => !parter.has(p.personId)) ? [{ ...u, boern: mangler }] : [];
  });
}

export type AndenPost = { id: string; familie: PersonFamilie };
export type AndrePoster = { par: Par[]; poster: AndenPost[] };

/** null = ingen andre poster, eller de hentes. `koblinger` er personens egne; er der ingen, hentes intet. */
export function useAndrePoster(id: string | null, koblinger: readonly SammeSomLink[], model: Model | null) {
  const [svar, setSvar] = useState<{ id: string; data: AndrePoster | 'fejl' } | null>(null);
  const [forsoeg, setForsoeg] = useState(0);
  useEffect(() => {
    if (!id || !koblinger.length) { setSvar(null); return; }
    let alive = true;
    (async () => {
      const par = await fetchSammeSomPar();
      const ider = [...sammePerson(par, id)].filter((x) => x !== id);
      return { par, poster: await Promise.all(ider.map(async (x) => ({ id: x, familie: await fetchPersonFamilie(x, model) }))) };
    })().then((data) => { if (alive) setSvar({ id, data }); }, () => { if (alive) setSvar({ id, data: 'fejl' }); });
    return () => { alive = false; };
  }, [id, koblinger, model, forsoeg]);
  return { andre: svar?.id === id ? svar.data : null, proevIgen: () => setForsoeg((n) => n + 1) };
}

/** Årbogen, en post er fra, og dens plads i den. null = ikke fra en årbog (fx oprettet i Redaktionen), eller modellen mangler. */
export function aarbogFor(model: Model | null, id: string): { navn: string; plads: string } | null {
  const kilde = model?.udgaveForPersonRaekke?.[id];
  const navn = model?.udgaver?.find((u) => u.sourceId === kilde)?.label;
  const nr = model?.bogNrBy?.[id]?.find((n) => n.sourceId === kilde);
  return navn ? { navn, plads: nr ? `linje ${nr.linje}, nr. ${nr.nrLabel ?? nr.nr}` : '' } : null;
}
