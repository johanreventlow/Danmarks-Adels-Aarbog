import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect, it } from 'vitest';

// Vercels Edge-bygger kan ikke slå workspace-pakkerne (@daa/*, kun TypeScript-kilde) op: deployet fejlede 24/11 med
// »The Edge Function "api/forside-data" is referencing unsupported modules: … kilder.js: @daa/core«, og igen 1/1 med api/fejl, der ikke
// stod på den daværende håndskrevne liste. Derfor følges importerne fra hver funktion i web/api; de må kun have type-importer fra @daa/*.
const web = fileURLToPath(new URL('../../../../', import.meta.url));
const IMPORT = /^(?:import|export)\s+(?!type\b)(?:[^;']*?\sfrom\s+)?'([^']+)'/gm;
const funktioner = readdirSync(resolve(web, 'api'), { recursive: true, encoding: 'utf-8' }).filter((f) => /\.tsx?$/.test(f));

/** Filen og alt, den tager med; `forbudt` er det, Edge ikke kan bruge. */
function graf(start: string) {
  const filer = new Set<string>(), forbudt: string[] = [];
  const besoeg = (fil: string) => {
    if (filer.has(fil)) return;
    filer.add(fil);
    for (const [, sti] of readFileSync(fil, 'utf-8').matchAll(IMPORT)) {
      if (sti.startsWith('@daa/') || /(^|\/)supabase$/.test(sti)) forbudt.push(`${fil.slice(web.length)}: ${sti}`); // supabase: den env-bundne klient
      if (!sti.startsWith('.')) continue;
      const maal = ['', '.ts', '.tsx', '/index.ts'].map((e) => resolve(dirname(fil), sti) + e).find((f) => /\.tsx?$/.test(f) && existsSync(f));
      if (!maal) throw new Error(`${fil}: ${sti} findes ikke`);
      besoeg(maal);
    }
  };
  besoeg(resolve(web, 'api', start));
  return { filer, forbudt };
}

it.each(funktioner)('api/%s og alt, den importerer, er uden værdier fra @daa/* og den env-bundne klient', (f) => {
  expect(graf(f).forbudt).toEqual([]);
});
it('grafen følges helt ud i kernens filer', () => {
  const navne = [...graf('forside-data.ts').filer].map((f) => f.split('/').pop());
  expect(navne).toEqual(expect.arrayContaining(['byg.ts', 'kilder.ts', 'feedAux.ts', 'orddeling.ts', 'score.ts', 'visDato.ts', 'levende.ts']));
});
