// Læserfladen må kun sige, hvad der er registreret, aldrig hvad bogen ikke nævner: importen kan have overset noget, bogen
// faktisk skriver. Udtrykkene her er de gamle påstande; kommer en af dem igen i web, mobil eller kernen, falder testen.
// Redaktionens egne skærme er undtaget, for de handler om bogens ord. Også undtaget: »ifølge bogen«, som kun står ved en oplysning, der er registreret fra bogen.
import { describe, expect, it } from 'vitest';
import { readFileSync, readdirSync } from 'node:fs';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROD = fileURLToPath(new URL('../../../../', import.meta.url));
const FLADER = ['web/src', 'mobile/src', 'packages/core/src', 'packages/feed/src'];
const PAASTAND = [
  /\b(ikke|ingen|intet)\b[^.«»'"`]*\b(angivet|nævnt|oplyst) i (aar)?bogen/i,
  /\b(aar)?bogen ikke (har|nævner|viser|angiver)/i,
  /\b(aar)?bogen (viser|nævner|angiver|har)( endnu)? (ikke|ingen|intet)/i,
  /\b(ægteskab|periode) ikke angivet/i,
  /\b(ingen|intet|ikke) [^.«»'"`]*\b(i|fra) aarbogen/i,
];
const UNDTAGET = new Set(['redaktion', 'Redaktion.tsx', 'kortredaktoer', '__tests__', 'test', 'node_modules']);
const uden = (kode: string) => kode.replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, '')).replace(/(^|[\s;{(,])\/\/.*$/gm, '$1');

function filer(mappe: string): string[] {
  return readdirSync(mappe, { withFileTypes: true }).flatMap((f) => {
    if (UNDTAGET.has(f.name)) return [];
    const sti = join(mappe, f.name);
    return f.isDirectory() ? filer(sti) : /\.tsx?$/.test(f.name) && !/\.test\.tsx?$/.test(f.name) ? [sti] : [];
  });
}

describe('neutrale tekster, når noget mangler', () => {
  it('kender de gamle tekster igen, men ikke de nye', () => {
    const fanget = (t: string) => PAASTAND.some((r) => r.test(t));
    for (const t of ['Ikke angivet i Aarbogen.', 'Ingen børn angivet i bogen', 'Aarbogen nævner ingen ejere af', 'Aarbogen har endnu ingen indledning',
      'Bogen angiver ikke, hvilket ægteskab', 'Ingen blodsforbindelse i Aarbogen', 'Ingen steder fra Aarbogen inden for 50 km', 'Besiddelsen findes ikke i Aarbogen']) expect(fanget(t), t).toBe(true);
    for (const t of ['Ikke registreret endnu.', 'Forældrene kendes ikke ifølge bogen', 'Henter blade fra Aarbogen …']) expect(fanget(t), t).toBe(false);
  });

  it('ingen læserflade påstår, at bogen ikke nævner noget', () => {
    const fund = FLADER.flatMap((f) => filer(join(ROD, f))).flatMap((sti) =>
      uden(readFileSync(sti, 'utf8')).split('\n').flatMap((linje, i) =>
        PAASTAND.some((r) => r.test(linje)) ? [`${relative(ROD, sti)}:${i + 1}: ${linje.trim().slice(0, 160)}`] : []));
    expect(fund).toEqual([]);
  });
});
