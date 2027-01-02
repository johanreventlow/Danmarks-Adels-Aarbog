// De slægter, læseren følger og har besøgt, kun i denne browser. localStorage kan kaste (privat vindue): så huskes intet.
import { laesSlugs } from '@daa/core';

const FULGTE = 'daa_fulgte_slaegter';
const BESOEGTE = 'daa_senest_slaegt'; // før A2 kun én; den læses som en liste med én

const laes = (k: string): string[] => { try { return laesSlugs(window.localStorage.getItem(k)); } catch { return []; } };
const gem = (k: string, slugs: readonly string[]): void => { try { window.localStorage.setItem(k, slugs.join()); } catch { /* huskes ikke */ } };

export const laesFulgte = () => laes(FULGTE);
export const gemFulgte = (slugs: readonly string[]) => gem(FULGTE, slugs);
export const laesBesoegte = () => laes(BESOEGTE);
export const gemBesoegte = (slugs: readonly string[]) => gem(BESOEGTE, slugs);
