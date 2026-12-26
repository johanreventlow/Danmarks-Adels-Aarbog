// @vitest-environment jsdom
// Slægtskortets mærke på personsiden følger de viste linjer: hovedLinjeIder er de kanoniske lineage-id'er for den
// valgte udgave, som hovedLinjer er deres navne. 1939 placerer her personen i en anden linje end 2018-20 (opdigtet), så
// skiftet kan ses.
import { act, renderHook } from '@testing-library/react';
import { buildModel, type BioSourceVersionV2, type Udgave } from '@daa/core';
import { describe, expect, it } from 'vitest';
import type { PersonDetailData } from '../../data/public';
import type { Model } from '../../data/types';
import { usePersonVisning } from '../personVisning';

const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
const D39: Udgave = { sourceId: '3', label: 'DAA 1939', aar: 1939 };

const raekke = (sourceId: string, code: string, label: string, lineageId: string | null) => ({
  sourceId, udgave: sourceId === '1' ? 'DAA 2018-20' : 'DAA 1939', entry: { code, label }, lineageId, provenance: 'placement' as const,
});

const model = {
  ...buildModel({ persons: [{ id: '10', name: 'Prøveperson', born: 1800, died: null, years: '', title: '', bio: '', privat: false }], unions: [], parentChild: [] }),
  udgaver: [D18, D39],
  linjeRaekkerBy: { '10': [
    raekke('1', 'V', 'Den grevelige linje', '5'),
    raekke('1', 'X', 'Linje uden kanonisk lineage', null),
    raekke('3', 'VI', 'Den fyenske linje', '7'),
  ] },
} as unknown as Model;

const post = (sourceId: number, aar: number): BioSourceVersionV2 => ({
  personId: 10, sourceId, sourceYear: aar, recordOrder: null, sourceRecordRef: `r${sourceId}`, recordRef: `r${sourceId}`,
  sourceLabel: `DAA ${aar}`, recordLabel: 'post', narrativeText: `tekst ${aar}`, citationLabel: '', provenanceKind: 'source_record',
});
const detalje = { bio: '', offices: [], media: [], sources: [], facts: [], factsError: false, estates: [],
  bioVersions: [post(1, 2018), post(3, 1939)], faktaInput: null } as unknown as PersonDetailData;

describe('usePersonVisning — hovedLinjeIder', () => {
  it('følger den valgte udgave og udelader linjer uden kanonisk lineage', () => {
    const { result } = renderHook(() => usePersonVisning(model, '10', detalje));
    expect(result.current.hovedLinjeIder).toEqual(['5']);
    const idx1939 = result.current.vaelger.chips.findIndex((c) => c.sourceId === '3');
    act(() => result.current.vaelgChip(idx1939));
    expect(result.current.hovedLinjeIder).toEqual(['7']);
  });

  it('en linjegrundlægger vises kun i den linje, han er stamfar til', () => {
    const grundlaegger = { ...model,
      linjeRaekkerBy: { '10': [{ ...raekke('1', 'III', 'Den gamle linje', '4'), navn: 'Den gamle linje' }, { ...raekke('1', 'V', 'Den nye linje', '5'), navn: 'Den nye linje' }] },
      sourcesBy: { '10': [{ work: '', ref: '', sourceId: '1', lineageId: '4', slaegtled: 6 }, { work: '', ref: '', sourceId: '1', lineageId: '5', slaegtled: 1 }] },
    } as unknown as Model;
    const { result } = renderHook(() => usePersonVisning(grundlaegger, '10', detalje));
    expect(result.current.hovedLinjer).toEqual(['Den nye linje']);
    expect(result.current.hovedLinjeIder).toEqual(['5']);
  });
});
