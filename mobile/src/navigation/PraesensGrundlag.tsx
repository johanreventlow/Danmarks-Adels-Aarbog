import { buildPresensListe, kanoniserPresensGrundlag, samlIds } from '@daa/core';
import { useSegments } from 'expo-router';
import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';
import { fetchPresensGrundlag, type PresensGrundlag } from '../data/presens';
import { useStore } from '../store/useStore';

type Svar = {
  ejer: string;
  epoch: number;
  grundlag: PresensGrundlag | null;
  fejl: string | null;
};

function useHentPraesens() {
  const ejer = useStore((s) => s.rolle === 'redaktion' ? s.session?.user.id : undefined);
  const epoch = useStore((s) => s.loadEpoch);
  const modelKlar = useStore((s) => s.status === 'ready');
  const rawModel = useStore((s) => s.model);
  const canonicalIdById = useStore((s) => s.canonicalIdById);
  const [svar, setSvar] = useState<Svar | null>(null);
  const aktueltSvar = svar && svar.ejer === ejer && svar.epoch === epoch ? svar : null;
  const side = useSegments().at(-1);
  const vises = side === '[slug]' || side === 'praesens';

  useEffect(() => {
    if (!ejer || !modelKlar || !vises || aktueltSvar) return;
    let aktiv = true;
    fetchPresensGrundlag().then(
      (grundlag) => { if (aktiv) setSvar({ ejer, epoch, grundlag, fejl: null }); },
      (error: unknown) => {
        if (aktiv) setSvar({ ejer, epoch, grundlag: null, fejl: error instanceof Error ? error.message : String(error) });
      },
    );
    return () => { aktiv = false; };
  }, [ejer, epoch, modelKlar, vises, aktueltSvar]);

  // Mobil-storen holder canonicalIdById separat fra den kollapsede model.
  const model = useMemo(() => rawModel && { ...rawModel, canonicalIdById }, [rawModel, canonicalIdById]);
  const grundlag = aktueltSvar?.grundlag;
  const data = useMemo(() => {
    if (!model || !grundlag) return null;
    const { ankre, levendeById } = kanoniserPresensGrundlag(model, grundlag.ankre, grundlag.levendeById);
    const liste = buildPresensListe(model, ankre, levendeById);
    const ids = new Set<string>();
    for (const gren of liste.grene) {
      samlIds(gren.ankerBlok, ids);
      for (const gruppe of gren.grupper) {
        for (const rod of gruppe.roedder) samlIds(rod, ids);
      }
    }
    const alleIds = [...ids];
    return { liste, alleIds, harNulevende: alleIds.some((id) => levendeById[id] === true) };
  }, [model, grundlag]);

  return { model, grundlag, data, fejl: aktueltSvar?.fejl };
}

const PraesensContext = createContext<ReturnType<typeof useHentPraesens> | null>(null);

// Slægtens felt og præsensskærmen bruger det samme redaktionsgrundlag i slægtens stak.
export function PraesensProvider({ children }: { children: ReactNode }) {
  const value = useHentPraesens();
  return <PraesensContext.Provider value={value}>{children}</PraesensContext.Provider>;
}

export function usePraesensGrundlag() {
  const grundlag = useContext(PraesensContext);
  if (!grundlag) throw new Error('Præsensgrundlaget hører til under en slægt');
  return grundlag;
}
