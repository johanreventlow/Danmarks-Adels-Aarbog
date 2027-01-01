import { describe, test, expect } from 'vitest';
import { byggUdgaveAar, byggUdgaveModel } from '../udgaver';
import { postSted, postFrase } from '../postMarkeringer';
import type { RawExtId, RawSource } from '../types';

const kilde = (id: number): RawSource => ({ id, slags: 'DAA-udgave', udgave: `U${id}`, titel: null, aar: 2000 + id, ekstern: null });

describe('byggUdgaveModel: koordinatForPersonRaekke', () => {
  const extIds: RawExtId[] = [
    { person_id: 7, source_id: 3, linje: 'IV', nr: 1, nr_label: '1', provenance: 'placement' },
    { person_id: 7, source_id: 1, linje: 'V', nr: 2, nr_label: '2', provenance: 'placement' },
    { person_id: 8, source_id: 3, linje: '1939', nr: 94, nr_label: null, provenance: 'legacy_external_id', trykt_side: ' 15 ' },
    { person_id: 9, source_id: 1, linje: 'III', nr: 104, nr_label: '104', provenance: 'placement', trykt_side: null },
    { person_id: 10, source_id: 1, linje: null, nr: null, trykt_side: '' },
    { person_id: 11, source_id: 99, linje: 'X', nr: 1 },
  ];
  const m = byggUdgaveModel([kilde(1), kilde(3)], extIds);

  test('første række vinder, som udgaveForPersonRaekke', () => {
    expect(m.koordinatForPersonRaekke['7']).toEqual({ sourceId: '3', nr: 'IV-1', side: null, provenance: 'placement' });
    expect(m.udgaveForPersonRaekke['7']).toBe('3');
  });
  test('side fra trykt_side (trimmet), nr falder tilbage til nr', () => {
    const k = m.koordinatForPersonRaekke['8'];
    expect(k).toEqual({ sourceId: '3', nr: '1939-94', side: '15', provenance: 'legacy_external_id' });
    expect(postSted(k)).toBe('s. 15');
    expect(postFrase(k)).toBe('på s. 15');
  });
  test('uden side bruges nr', () => {
    expect(postFrase(m.koordinatForPersonRaekke['9'])).toBe('som III-104');
  });
  test('tom side og manglende linje giver null', () => {
    expect(m.koordinatForPersonRaekke['10']).toEqual({ sourceId: '1', nr: null, side: null, provenance: null });
  });
  test('ukendt udgave udelades', () => {
    expect(m.koordinatForPersonRaekke['11']).toBeUndefined();
  });
  test('tom eller blank nr_label falder tilbage til nr', () => {
    const t = byggUdgaveModel([kilde(1)], [
      { person_id: 20, source_id: 1, linje: 'II', nr: 7, nr_label: '' },
      { person_id: 21, source_id: 1, linje: 'II', nr: 8, nr_label: '  ' },
      { person_id: 22, source_id: 1, linje: 'II', nr: null, nr_label: '' },
    ]);
    expect(t.koordinatForPersonRaekke['20'].nr).toBe('II-7');
    expect(t.koordinatForPersonRaekke['21'].nr).toBe('II-8');
    expect(t.koordinatForPersonRaekke['22'].nr).toBeNull();
  });
});

describe('byggUdgaveAar', () => {
  const ext = (person_id: number, source_id: number): RawExtId => ({ person_id, source_id, linje: 'I', nr: 1 });
  test('egen post, ellers partnerens bog, når den er entydig', () => {
    const unions = [{ p1: '1', p2: '3' }, { p1: '1', p2: '4' }, { p1: '2', p2: '4' }] as Parameters<typeof byggUdgaveAar>[2];
    expect(byggUdgaveAar([kilde(1), kilde(3)], [ext(1, 1), ext(2, 3), ext(6, 99)], unions))
      .toEqual({ 1: 2001, 2: 2003, 3: 2001, 4: null, 6: null });
  });
  test('står partneren selv i to bøger, er ægtefællens bog ukendt', () => {
    const unions = [{ p1: '1', p2: '3' }] as Parameters<typeof byggUdgaveAar>[2];
    expect(byggUdgaveAar([kilde(1), kilde(3)], [ext(1, 1), ext(1, 3)], unions)).toEqual({ 1: 2003, 3: null });
  });
});
