// Testhjælp (#552, opgave 5): giver en komponent, der tager `spoerg`, en rigtig bekræftelsesdialog ved siden af sig,
// som Arbejdsbord gør i appen. `noegle` er dialogens nøgle (et skift lukker en åben dialog).
import type { ComponentType } from 'react';
import { useBekraeft, type BekraeftValg } from '../BekraeftDialog';

export function medBekraeft<P extends { spoerg: (valg: BekraeftValg) => void }>(Komp: ComponentType<P>, noegle = 'test') {
  return function MedBekraeft(props: Omit<P, 'spoerg'>) {
    const { spoerg, dialog } = useBekraeft(noegle);
    return <><Komp {...(props as unknown as P)} spoerg={spoerg} />{dialog}</>;
  };
}
