import { describe, expect, it } from 'vitest';
import { byggFoedenavne } from '../foedenavn';

describe('byggFoedenavne', () => {
  const facts = [{ id: 1, subjekt_id: 10 }, { id: 2, subjekt_id: 11 }, { id: 3, subjekt_id: 12 }, { id: 4, subjekt_id: 13 }];
  const assertions = [{ id: 100, vaerdi_tekst: ' von Probstein ' }, { id: 101, vaerdi_tekst: 'Testrup' }, { id: 102, vaerdi_tekst: '  ' }];
  it('afklaret valgt påstand giver værdien (trimmet); omstridt, manglende og tom udelades', () => {
    const conclusions = [
      { target_id: 1, valgt_assertion_id: 100 },
      { target_id: 2, valgt_assertion_id: null },
      { target_id: 4, valgt_assertion_id: 102 },
    ];
    expect(byggFoedenavne(facts, conclusions, assertions)).toEqual({ '10': 'von Probstein' });
  });
  it('første afklarede værdi pr. person', () => {
    const f = [{ id: 1, subjekt_id: 10 }, { id: 2, subjekt_id: 10 }];
    const c = [{ target_id: 1, valgt_assertion_id: 101 }, { target_id: 2, valgt_assertion_id: 100 }];
    expect(byggFoedenavne(f, c, assertions)).toEqual({ '10': 'Testrup' });
  });
});
