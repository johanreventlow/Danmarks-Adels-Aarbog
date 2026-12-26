// Slægter, alle må se. Skrives af slægtslisten (useSlaegter.ts) og læses af målingen, som ikke skal trække databaseklienten med ind.
import { SLAEGTER, type Slaegt } from './nav';

let offentlige: readonly Slaegt[] = SLAEGTER;

export const offentligeSlaegter = (): readonly Slaegt[] => offentlige;
export function saetOffentligeSlaegter(slaegter: readonly Slaegt[] | null): void { offentlige = slaegter ?? SLAEGTER; }
