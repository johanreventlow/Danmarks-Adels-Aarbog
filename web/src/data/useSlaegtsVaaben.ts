import { useMemo, useSyncExternalStore } from 'react';
import { vaabenOversigt, type VaabenOversigt, type VaabenRaekke } from '@daa/core';
import { supabase } from '../supabase';
import type { MediaItem } from './media';
import { STANDARD_SLAEGT } from './nav';
import { fetchVaabenGrundlag, fetchVaabenRaekker, TOMT_VAABENGRUNDLAG, type VaabenGrundlag } from './public';

let brugerId: string | null | undefined;
type VaabenData = { grundlag: VaabenGrundlag; vaaben: VaabenRaekke[] };
let vaabenData: VaabenData | null = null;
let hentning: Promise<VaabenGrundlag> | null = null;
const lyttere = new Set<() => void>();

function hent() {
  if (hentning) return;
  const igang = fetchVaabenGrundlag();
  hentning = igang;
  void igang.then(async (grundlag) => {
    if (hentning !== igang) return;
    vaabenData = { grundlag, vaaben: grundlag.vaaben };
    lyttere.forEach((opdater) => opdater());
    if (grundlag !== TOMT_VAABENGRUNDLAG) return;
    const vaaben = await fetchVaabenRaekker();
    if (hentning !== igang) return;
    vaabenData = { grundlag, vaaben };
    lyttere.forEach((opdater) => opdater());
  });
}

// Del én hentning på tværs af sider og mærker. Ved brugerskift kan RLS levere andre billeder.
supabase.auth.onAuthStateChange((event, session) => {
  const id = session?.user.id ?? null;
  if (event === 'INITIAL_SESSION' && brugerId === undefined) {
    brugerId = id;
    return;
  }
  if (id === brugerId && event !== 'SIGNED_OUT' && event !== 'USER_UPDATED') return;
  brugerId = id;
  vaabenData = null;
  hentning = null;
  lyttere.forEach((opdater) => opdater());
  // Supabase-kald må først starte, når auth-callbacken er afsluttet.
  if (lyttere.size) setTimeout(() => { if (lyttere.size) hent(); }, 0);
});

function abonner(opdater: () => void) {
  lyttere.add(opdater);
  hent();
  return () => { lyttere.delete(opdater); };
}

const afvent = () => () => {};
const snapshot = () => vaabenData;

export function useVaabenData(aktiv = true): VaabenData | null {
  return useSyncExternalStore(aktiv ? abonner : afvent, snapshot);
}

// Hentningen faldt tilbage til tomt: så ved vi ikke, om slægten har et våben (#820, R38-12).
export function useVaabenFejl(): { fejl: boolean; proevIgen: () => void } {
  return { fejl: useVaabenData()?.grundlag === TOMT_VAABENGRUNDLAG, proevIgen };
}

function proevIgen() {
  vaabenData = null;
  hentning = null;
  lyttere.forEach((opdater) => opdater());
  hent();
}

export function useSlaegtsVaaben(slug: string): VaabenOversigt<MediaItem> | null {
  const data = useVaabenData()?.grundlag;
  return useMemo(() => data ? vaabenOversigt({
    ...data,
    slaegtId: data.slaegtIdBySlug[slug] ?? null,
    brugbar: (m) => !!m.url,
    medOevrige: slug === STANDARD_SLAEGT, // våben uden kobling hører ikke til en bestemt slægt (spec 2.1 D)
  }) : null, [data, slug]);
}
