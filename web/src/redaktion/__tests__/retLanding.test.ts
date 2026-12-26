// @vitest-environment jsdom
// Landingen (#552, etape 2d) med de id'er, læserens linjer selv udsender. Opdigtede data.
import { describe, expect, test, vi } from 'vitest';
import { byggUdgaveFakta, type PublicPersonFactRow } from '@daa/core';

vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

import { byggFaktaInput } from '../../components/personVisning';
import type { FeltEvidens, PersonRelation } from '../../data/redaktionRead';
import { findLanding, kandidaterI } from '../retLanding';
import { feltForFaktatype } from '../samletData';
import { GAMMEL, NY, detalje, model, raekke, redaktoerens, relation, samlet } from './fixtur';

const tekst = (person: string, type: string, v: string, fact: number, over: Partial<PublicPersonFactRow> = {}) =>
  raekke(person, type, v, { fact_id: fact, assertion_id: fact + 100, ...over });
const ROWS = [
  tekst(NY, 'fødsel', '1702', 900501), tekst(GAMMEL, 'fødsel', '1702', 900502), // ens
  tekst(NY, 'død', '1747', 900503), tekst(GAMMEL, 'død', '1741', 900504), // uenige
  tekst(GAMMEL, 'begravelse', 'Eksempelkirken', 900505), // kun 1939
  tekst(NY, 'titel', 'kammerherre', 900508), tekst(GAMMEL, 'titel', 'greve', 900509, redaktoerens), // redaktionens på den anden række
];

function opsaet(rows: PublicPersonFactRow[], relationer: PersonRelation[] = []) {
  const evidens = new Map<string, FeltEvidens[]>([[NY, []], [GAMMEL, []]]);
  for (const r of rows) {
    evidens.get(String(r.person_id))!.push({ felt: feltForFaktatype(r.faktatype)!, faktatype: r.faktatype, factId: Number(r.fact_id), konklusionAssertionId: Number(r.assertion_id), uenig: false, stedId: null, stedNavn: null,
      oplysninger: [{ assertionId: Number(r.assertion_id), vaerdi: r.vaerdi_tekst ?? '', kilder: [], erKonklusion: true, uforanderlig: r.source_id !== null }] });
  }
  const egne = new Set(rows.filter((r) => r.source_id === null).map((r) => String(r.assertion_id)));
  const s = samlet(rows, { evidens, egne, relationer });
  const input = byggFaktaInput(model(), NY, detalje(rows))!;
  const udgaveAf: Record<string, string> = { [NY]: '8', [GAMMEL]: '7' };
  const i = (udgave: string | null) => kandidaterI({ input, samlet: s, standard: '8', udgave, relationer: relationer.filter((r) => udgave === null || udgaveAf[r.personId] === udgave) });
  return { input, i };
}

/** Hver linje, læseren ser i udgaven `valgt`, og hvor »Ret« på den lander. */
function landinger(valgt: string) {
  const { input, i } = opsaet(ROWS);
  const v = byggUdgaveFakta(input, valgt);
  const linjer = [...v.linjer.map((l) => ({ navn: `${l.faktatype}: ${l.vaerdi}`, ider: l.factIds! })),
    ...v.kunI.map((k) => ({ navn: `kun i ${k.udgave.label}: ${k.vaerdier.join(', ')}`, ider: k.factIds! }))];
  return Object.fromEntries(linjer.map(({ navn, ider }) => {
    const l = findLanding({ udgave: valgt, fakta: ider }, valgt, i);
    return [navn, `${ider.join('+')} → ${l.udgave ?? 'Samlet'}: ${l.kandidater.map((k) => k.tekst).join(' | ')}`];
  }));
}

describe('læserens egne id’er', () => {
  test.each(['8', '7'])('udgave %s: hver linje lander på præcis én linje', (valgt) => {
    const alle = landinger(valgt);
    expect(Object.keys(alle).length).toBeGreaterThan(2);
    for (const [navn, maal] of Object.entries(alle)) expect(`${navn} = ${maal}`).toMatch(/→ (Samlet|7|8): [^|]+$/);
  });
  test.each(['8', '7'])('udgave %s: også noternes og redaktionens id’er rammer en linje', (valgt) => {
    const { input, i } = opsaet(ROWS);
    const v = byggUdgaveFakta(input, valgt);
    const ekstra = [...v.linjer.flatMap((l) => [...(l.ogsaaSom ?? []), ...(l.redaktionens ?? [])]), ...v.kunI.flatMap((k) => k.redaktionens ?? [])];
    for (const x of ekstra) expect(findLanding({ udgave: valgt, fakta: x.factIds! }, valgt, i).kandidater.length).toBeGreaterThan(0);
  });
  test('et embede i begge udgaver lander på én linje i Samlet; et i én udgave bliver i udgaven', () => {
    const embede = (id: number, personId: string) => relation(id, personId, { art: 'hverv', objektType: 'organisation', objektId: '900060', navn: 'Eksempelamt', rolle: 'amtmand', valgtAssertionId: '900901' });
    const { i } = opsaet(ROWS, [embede(900021, NY), embede(900022, GAMMEL)]);
    const begge = findLanding({ udgave: '8', relation: ['900021', '900022'] }, '8', i);
    expect([begge.udgave, begge.kandidater.length]).toEqual([null, 1]);
    const en = findLanding({ udgave: '8', relation: ['900021'] }, '8', i);
    expect([en.udgave, en.kandidater.length]).toEqual(['8', 1]);
  });
});
