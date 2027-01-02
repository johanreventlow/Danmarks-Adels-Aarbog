// De slægter, læseren følger og har besøgt, kun på denne enhed (ikke på en konto). Hjem viser dem først (forsideSlaegter i @daa/core).
import AsyncStorage from '@react-native-async-storage/async-storage';
import { laesSlugs, noterSenestSet, skiftFulgt } from '@daa/core';
import { create } from 'zustand';

const FULGTE_KEY = 'daa_fulgte_slaegter';
const BESOEGTE_KEY = 'daa_besoegte_slaegter';

export const useEgneSlaegter = create<{ fulgte: string[]; besoegte: string[] }>(() => ({ fulgte: [], besoegte: [] }));

// Kan lageret ikke læses eller skrives, huskes intet, men valget gælder, mens appen er åben.
const laest = Promise.all([FULGTE_KEY, BESOEGTE_KEY].map((k) => AsyncStorage.getItem(k).catch(() => null)))
  .then(([fulgte, besoegte]) => useEgneSlaegter.setState({ fulgte: laesSlugs(fulgte), besoegte: laesSlugs(besoegte) }));

export async function skiftFulgtSlaegt(slug: string): Promise<void> {
  await laest;
  const fulgte = skiftFulgt(useEgneSlaegter.getState().fulgte, slug);
  useEgneSlaegter.setState({ fulgte });
  await AsyncStorage.setItem(FULGTE_KEY, fulgte.join()).catch(() => undefined);
}

export async function noterBesoegtSlaegt(slug: string): Promise<void> {
  await laest;
  const besoegte = noterSenestSet(useEgneSlaegter.getState().besoegte, slug);
  useEgneSlaegter.setState({ besoegte });
  await AsyncStorage.setItem(BESOEGTE_KEY, besoegte.join()).catch(() => undefined);
}
