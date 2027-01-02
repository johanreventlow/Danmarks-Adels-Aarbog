// Bogmærke-lager (konto-bogmærker, spec 2026-07-06). Login-eksklusivt: Supabase-backet
// repository + auth-gated hook. Erstatter den lokale localStorage-PoC (web v3 Slice 1).
// person_id sendes ALTID som streng til PostgREST (bigint > 2^53 korrumperes af Number() —
// dual-review 21 N2).
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { supabase } from '../supabase';
import { dbId, compareDanish } from '@daa/core';
import type { Model, ModelPerson } from './types';
import { kanoniskeLinjer } from './lineage';

export interface BookmarkRepository {
  list(): Promise<string[]>;
  add(personId: string): Promise<void>;
  remove(personId: string): Promise<void>;
}

export function createRemoteBookmarkRepository(): BookmarkRepository {
  return {
    list: async () => {
      const { data, error } = await supabase.from('bookmark').select('person_id').order('oprettet', { ascending: false });
      // Review 37 W12: en fejl er ikke »ingen bogmærker« — kalderen skal kunne vise fejlen og prøve igen.
      if (error) throw new Error(error.message);
      return (data ?? []).map((r: { person_id: string | number }) => String(r.person_id));
    },
    add: async (personId) => {
      const { error } = await supabase.from('bookmark').upsert(
        { person_id: dbId(personId) },
        { onConflict: 'user_id,person_id', ignoreDuplicates: true },
      );
      if (error) throw new Error(error.message);
    },
    remove: async (personId) => {
      const { error } = await supabase.from('bookmark').delete().eq('person_id', dbId(personId));
      if (error) throw new Error(error.message);
    },
  };
}

function sameOrder(a: string[], b: string[]): boolean {
  return a.length === b.length && a.every((v, i) => v === b[i]);
}

// Auth-gated hook. Udlogget: tom, canSave=false, toggle no-op (kaldstedet gater FØR toggle —
// se onRequireLogin-mønstret i Folgesvend.tsx). Logget-ind: hent-ved-mount, optimistisk toggle
// m. write-generation-guard (H2): et in-flight-refetch klobrer ikke en igangværende skrivning.
//
// Tager `userId: string | null` (IKKE et session-objekt) og det stabile kanon-map fra modellen.
// Hydreringsversionen bumpes kun efter en afsluttet repository-læsning; UI'et kan dermed fryse
// et snapshot, som opdateres ved bruger-/modelskift, men ikke ved live toggles.
export function useBookmarks(
  userId: string | null,
  canonicalIdById: Record<string, string>,
): {
  viste: ReadonlySet<string>; // som ids, men bliver stående, mens samme brugers liste hentes igen
  ids: Set<string>; has(id: string): boolean; canSave: boolean; ready: boolean; hydrationVersion: number;
  fejl: boolean; genindlaes(): void; toggle(id: string): void;
} {
  const repoRef = useMemo(() => createRemoteBookmarkRepository(), []);
  const [idsList, setIdsList] = useState<string[]>([]);
  const pendingRef = useMemo(() => new Set<string>(), []); // id'er med in-flight write (H2-guard)
  const raaRef = useRef<string[]>([]); // id'erne, som de er gemt: et bogmærke kan stå på en kopi (samme_som)
  const skrevetRef = useRef(new Map<string, boolean>()); // gemt/fjernet, siden listen sidst blev bestilt: svaret kan være læst før
  const lastUserIdRef = useRef<string | null>(null); // seneste userId effekten faktisk fetchede for
  const [loadedFor, setLoadedFor] = useState<{
    userId: string;
    canonicalIdById: Record<string, string>;
  } | null>(null);
  const [hydrationVersion, setHydrationVersion] = useState(0);
  // Review 37 W12: hentningen fejlede. ready bliver alligevel sand (med tom liste), så feedet ikke venter for
  // evigt på et bogmærke-snapshot; bogmærkesiden viser fejlen og kan prøve igen via genindlaes().
  const [fejl, setFejl] = useState(false);
  const [forsoeg, setForsoeg] = useState(0);
  const genindlaes = useCallback(() => setForsoeg((n) => n + 1), []);
  const canon = useMemo(() => (id: string) => canonicalIdById[id] ?? id, [canonicalIdById]);

  useEffect(() => {
    if (!userId) {
      // Funktionel updater: returnér SAMME reference når allerede tom, så React bail'er i stedet
      // for at re-rendere — ellers giver en ustabil canon-reference (uden useCallback hos
      // kaldstedet) en uendelig effekt-loop (setIdsList([]) → nyt canon-ref → effekt igen).
      setIdsList((prev) => (prev.length === 0 ? prev : []));
      lastUserIdRef.current = null;
      setLoadedFor(null);
      setFejl(false);
      return;
    }
    // Ryd KUN ved et REELT brugerskift (review 22 N2-mitigering), sporet via ref — ikke ved
    // hvert effekt-genkør (fx pga. en ustabil canon-reference), som ellers ville genskabe
    // samme uendelig-render-loop-mønster som null-grenen allerede er hærdet mod. RLS scoper
    // under alle omstændigheder reelle skrivninger til auth.uid() (ingen faktisk data-læk —
    // kun et misvisende UI-glimt uden denne rydning).
    if (lastUserIdRef.current !== userId) {
      setIdsList((prev) => (prev.length === 0 ? prev : []));
      // Den forrige brugers hentefejl gælder ikke den nye. (Ved »Prøv igen« står fejlen, til svaret kommer,
      // så siden ikke blinker »Ingen bogmærker endnu«.)
      setFejl(false);
    }
    lastUserIdRef.current = userId;
    let alive = true;
    const skrevet = skrevetRef.current = new Map<string, boolean>();
    repoRef.list().then((raw) => {
      if (!alive) return;
      setFejl(false);
      const nye = [...skrevet].filter(([id, gemt]) => gemt && !raw.some((x) => canon(x) === id)).map(([id]) => id);
      raaRef.current = [...nye, ...raw.filter((x) => skrevet.get(canon(x)) !== false)];
      const norm = raaRef.current.map(canon);
      // Merge: behold optimistisk tilstand for id'er der har en in-flight write (H2).
      setIdsList((prev) => {
        const merged = norm.filter((id) => !pendingRef.has(id) || prev.includes(id));
        for (const id of prev) if (pendingRef.has(id) && !merged.includes(id)) merged.unshift(id);
        return sameOrder(merged, prev) ? prev : merged;
      });
      setLoadedFor({ userId, canonicalIdById });
      setHydrationVersion((version) => version + 1);
    }, (e: unknown) => {
      if (!alive) return;
      console.warn('[bookmarks] hentning fejlede:', e);
      setFejl(true);
      setLoadedFor({ userId, canonicalIdById });
      setHydrationVersion((version) => version + 1);
    });
    return () => { alive = false; };
  }, [userId, canon, canonicalIdById, repoRef, pendingRef, forsoeg]);

  const ready = userId == null || (
    loadedFor?.userId === userId && loadedFor.canonicalIdById === canonicalIdById
  );
  const ids = useMemo(
    () => (userId && ready ? new Set(idsList) : new Set<string>()),
    [userId, ready, idsList],
  );

  // Det, has() og toggle() svarer ud fra: samme brugers liste bliver stående, mens den hentes igen med et nyt id-kort. På en personside lander
  // den fulde model i baggrunden (#622), og »Gemt« må ikke kort blive til »Gem«. ids og ready følger fortsat den seneste hentning.
  const erLaest = userId != null && loadedFor?.userId === userId;
  const kendte = useMemo(() => (erLaest ? new Set(idsList.map(canon)) : new Set<string>()), [erLaest, idsList, canon]);

  const toggle = useCallback(
    (id: string) => {
      if (!userId) return; // no-op udlogget — kaldstedet skal gate FØR dette kaldes
      const cid = canon(id);
      if (pendingRef.has(cid)) return; // review 22 M1: ignorér gentaget tryk mens en skrivning er in-flight
      const wasIn = kendte.has(cid);
      pendingRef.add(cid);
      skrevetRef.current.set(cid, !wasIn);
      setIdsList((prev) => (wasIn ? prev.filter((x) => canon(x) !== cid) : [cid, ...prev]));
      const gemt = raaRef.current.filter((x) => canon(x) === cid);
      raaRef.current = wasIn ? raaRef.current.filter((x) => canon(x) !== cid) : [cid, ...raaRef.current];
      const op = wasIn ? Promise.all((gemt.length ? gemt : [cid]).map((x) => repoRef.remove(x))) : repoRef.add(cid);
      op.then(
        () => pendingRef.delete(cid),
        () => {
          pendingRef.delete(cid);
          skrevetRef.current.delete(cid);
          raaRef.current = wasIn ? [...gemt, ...raaRef.current] : raaRef.current.filter((x) => x !== cid);
          setIdsList((prev) => (wasIn ? [cid, ...prev] : prev.filter((x) => x !== cid))); // rollback
        },
      );
    },
    [userId, canon, kendte, repoRef, pendingRef],
  );

  return {
    ids, viste: kendte, has: (id) => kendte.has(canon(id)), canSave: userId != null,
    ready, hydrationVersion, fejl: userId != null && fejl, genindlaes, toggle,
  };
}

export type BookmarkSort = 'linje' | 'navn';

// Ren funktion til den fulde bogmærke-visning (sortérbar), testbar uden komponent (spec §3.2).
export function buildBookmarkList(
  ids: string[],
  model: Model,
  sort: BookmarkSort,
): { linje: string | null; navn: string; people: ModelPerson[] }[] {
  const people = ids.map((id) => model.byId[id]).filter((p): p is ModelPerson => p != null);

  if (sort === 'navn') {
    return [{ linje: null, navn: '', people: [...people].sort((a, b) => compareDanish(a.name, b.name)) }];
  }

  // sort === 'linje': lineage.byPerson er string[] uden primær-markør — personen placeres
  // deterministisk i gruppen for sin FØRSTE linje-kode (ren display-placering, ikke en
  // påstand om primaritet). Personer uden nogen linje-kode havner i "Uden linje" sidst.
  // Kanoniske linjer (slutreview I-1): én gruppe pr. linje på tværs af udgaver, samme nøgler som listefladerne.
  const linjeNavn = model.lineage?.navn ?? {};
  const grouped = new Map<string, ModelPerson[]>();
  const uden: ModelPerson[] = [];
  for (const p of people) {
    // tekniske linjenøgler (legacy-source:…) bliver aldrig en gruppe/overskrift (spec §5.7, final review C7)
    const codes = kanoniskeLinjer(model.lineage, p.id);
    const kode = codes.length > 0 ? codes[0] : null;
    if (kode == null) { uden.push(p); continue; }
    if (!grouped.has(kode)) grouped.set(kode, []);
    grouped.get(kode)!.push(p);
  }
  const kodeOrder = [...grouped.keys()].sort(compareDanish);
  const result = kodeOrder.map((kode) => ({
    linje: kode,
    navn: linjeNavn[kode] ?? `Linje ${kode}`,
    people: grouped.get(kode)!.sort((a, b) => compareDanish(a.name, b.name)),
  }));
  if (uden.length > 0) {
    result.push({ linje: 'Uden linje', navn: 'Uden linje', people: uden.sort((a, b) => compareDanish(a.name, b.name)) });
  }
  return result;
}
