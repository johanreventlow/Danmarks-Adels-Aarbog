// Paritet for besiddelsesreglen (#471 fase 2): web og mobil skal bruge den delte regel fra @daa/core
// (erBesiddelse / BESIDDELSE_ROLLER), ikke et lokalt »rolle = ejer«. Læser kildefilerne som tekst.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { describe, expect, it } from 'vitest';

const ROD = fileURLToPath(new URL('../../../../', import.meta.url));
const FILER = { web: 'web/src/data/public.ts', mobil: 'mobile/src/data/buildAux.ts' } as const;

const udenKommentarer = (t: string) => t.replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '').replace(/\s\/\/ .*$/gm, '');

describe.each(Object.entries(FILER))('besiddelsesregel: %s', (_app, fil) => {
  const tekst = udenKommentarer(readFileSync(path.join(ROD, fil), 'utf-8'));

  it('henter erBesiddelse eller BESIDDELSE_ROLLER fra @daa/core', () => {
    const importer = [...tekst.matchAll(/import\s*(?:type\s*)?\{([^}]*)\}\s*from\s*'@daa\/core'/g)].map((m) => m[1]).join(',');
    expect(importer).toMatch(/\b(erBesiddelse|BESIDDELSE_ROLLER)\b/);
  });

  it('har ingen hårdkodet »rolle er ejer«', () => {
    expect(tekst).not.toMatch(/\.eq\(\s*['"]rolle['"]\s*,\s*['"]ejer['"]\s*\)/);
    expect(tekst).not.toMatch(/===?\s*['"]ejer['"]/);
    expect(tekst).not.toMatch(/['"]ejer['"]\s*===?/);
  });
});
