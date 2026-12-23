// Hele slægtens model af de samme rækker, som kredsSvar.ts svarer med, bygget med appens egen bygger. Så er en forskel på siden aldrig testens data.
import { EMPTY_GEO } from '@daa/core';
import { bygModel } from '../data/bygModel';
import { modelRaekker } from '../data/kreds';
import type { AppModel } from '../data/types';
import type { Raekker } from './kredsSvar';

export const fuldModel = (r: Raekker, mere: Partial<AppModel> = {}): AppModel =>
  ({ ...bygModel(modelRaekker(r), { collapse: true }).model, geo: EMPTY_GEO, loadGeo: () => new Promise(() => {}), ...mere });
