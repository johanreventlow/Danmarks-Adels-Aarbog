import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { expect, it } from 'vitest';

// Vercel har en grænse for byg pr. døgn, som hjemmesiden deler med prøveudgaverne (decisions 2026-12-22). Er en gren ramt
// af flere regler, vinder true; en gren uden regel bygges. Derfor skal "**" stå på false, og main på true.
it('kun main og preview-grene bygges automatisk', () => {
  const config = JSON.parse(readFileSync(resolve(process.cwd(), 'vercel.json'), 'utf8')) as { git?: { deploymentEnabled?: unknown } };
  expect(config.git?.deploymentEnabled).toEqual({ '**': false, main: true, 'preview/**': true });
});
