import * as Location from 'expo-location';
import { useCallback, useEffect, useRef, useState } from 'react';

type KlarPlacering = { tilstand: 'klar'; lat: number; lon: number; noejagtighedM: number | null; omtrentlig: boolean };

export type Placering =
  | { tilstand: 'ukendt' }
  | { tilstand: 'spoerger'; sidste?: KlarPlacering }
  | { tilstand: 'afvist' }
  | { tilstand: 'slaaetFra' }
  | { tilstand: 'ingenPosition' }
  | KlarPlacering;

async function hentPosition(): Promise<Location.LocationObject | null> {
  let tidsfrist: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      Location.getCurrentPositionAsync({ accuracy: Location.Accuracy.Balanced, mayShowUserSettingsDialog: false }),
      new Promise<null>((resolve) => { tidsfrist = setTimeout(() => resolve(null), 10_000); }),
    ]);
  } finally {
    clearTimeout(tidsfrist);
  }
}

export function useMinPlacering(): { placering: Placering; find(spoerg?: boolean): Promise<void>; harTilladelse: boolean } {
  const [placering, setPlacering] = useState<Placering>({ tilstand: 'ukendt' });
  const [harTilladelse, setHarTilladelse] = useState(false);
  const aktivSoegning = useRef<Promise<void> | null>(null);
  const harSoegt = useRef(false);
  const monteret = useRef(false);

  useEffect(() => {
    monteret.current = true;
    let afbrudt = false;
    void Location.getForegroundPermissionsAsync().then(({ granted }) => {
      if (!afbrudt && !harSoegt.current) setHarTilladelse(granted);
    }, () => {});
    return () => {
      afbrudt = true;
      monteret.current = false;
    };
  }, []);

  const find = useCallback((spoerg = true) => {
    if (aktivSoegning.current) return aktivSoegning.current;

    harSoegt.current = true;
    setPlacering((forrige) => forrige.tilstand === 'klar'
      ? { tilstand: 'spoerger', sidste: forrige }
      : { tilstand: 'spoerger' });
    const soegning = (async () => {
      try {
        const tjenesterAktive = await Location.hasServicesEnabledAsync();
        if (!monteret.current) return;
        if (!tjenesterAktive) {
          setPlacering({ tilstand: 'slaaetFra' });
          return;
        }
        const tilladelse = await (spoerg
          ? Location.requestForegroundPermissionsAsync()
          : Location.getForegroundPermissionsAsync());
        if (!monteret.current) return;
        setHarTilladelse(tilladelse.granted);
        if (!tilladelse.granted) {
          setPlacering({ tilstand: 'afvist' });
          return;
        }
        const position = await hentPosition();
        if (!monteret.current) return;
        if (!position) {
          setPlacering({ tilstand: 'ingenPosition' });
          return;
        }
        const { latitude, longitude, accuracy } = position.coords;
        const omtrentlig = tilladelse.ios?.accuracy === 'reduced'
          || tilladelse.android?.accuracy === 'coarse'
          || (accuracy !== null && accuracy > 1000);
        setPlacering({ tilstand: 'klar', lat: latitude, lon: longitude, noejagtighedM: accuracy, omtrentlig });
      } catch {
        if (monteret.current) setPlacering({ tilstand: 'ingenPosition' });
      }
    })().finally(() => { aktivSoegning.current = null; });
    aktivSoegning.current = soegning;
    return soegning;
  }, []);

  return { placering, find, harTilladelse };
}
