// Er den valgte person læseren selv eller en forfar? Som i appen (mobile/src/store/useStore.ts). Visningerne læser det her, så ordene
// »dig« og »dine« kun bruges om læseren selv.
import { createContext, useContext } from 'react';

export type MigRolle = 'mig' | 'forfar';
export const MigRolleContext = createContext<MigRolle>('mig');
export const useErForfar = () => useContext(MigRolleContext) === 'forfar';
