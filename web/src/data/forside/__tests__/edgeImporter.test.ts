import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

// Vercels Edge-bygger kan ikke slå workspace-pakkerne (@daa/*, kun TypeScript-kilde) op: deployet fejlede 24/11 med
// »The Edge Function "api/forside-data" is referencing unsupported modules: … kilder.js: @daa/core«. Funktionens
// importgraf må derfor kun have type-importer fra @daa/*.
const fil = (rel: string) => readFileSync(fileURLToPath(new URL(rel, import.meta.url)), 'utf-8');
const vaerdiImportFraDaa = /^import\s+(?!type\b)[^;]*from\s+'@daa\//m;
const vaerdiImportAfKlient = /^import\s+(?!type\b)[^;]*from\s+'(\.\.?\/)+supabase'/m;

describe('forside-data-funktionens importgraf (Edge)', () => {
  it.each([
    '../../../../api/forside-data.ts', '../byg.ts', '../format.ts', '../kilder.ts', '../../feedAux.ts', '../../haendelser.ts',
    // #607 pkt 1c: kandidat-filtret og de kerne- og feed-filer, det tager med relativ sti (også deres egne importer).
    '../kandidater.ts', '../slank.ts', '../../../../../packages/core/src/orddeling.ts', '../../../../../packages/feed/src/score.ts',
    '../../../../../packages/core/src/livsdatoFelter.ts', '../../../../../packages/core/src/fields.ts',
    '../../../../../packages/core/src/relativeDates.ts', '../../../../../packages/core/src/factEquality.ts',
    '../../../../../packages/core/src/visDato.ts',
    '../../../../../packages/feed/src/forsideLivsdato.ts', '../../../../../packages/feed/src/levende.ts',
  ])('%s importerer ikke værdier fra @daa/* eller den env-bundne klient', (rel) => {
    expect(fil(rel)).not.toMatch(vaerdiImportFraDaa);
    expect(fil(rel)).not.toMatch(vaerdiImportAfKlient);
  });
});
