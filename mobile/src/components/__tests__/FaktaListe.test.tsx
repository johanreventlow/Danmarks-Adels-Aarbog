// #537 variant B (paritet med web's PersonFakta): en ingifts navne-linje med udskilte fornavne vises som
// »Fornavne« + egen »Fødenavn«-række; uden fornavne »Navn«; født i slægten »Fornavne« og ingen Fødenavn-række.
// Opdigtede navne og udgaver.
import { render } from '@testing-library/react-native';
import type { UdgaveFaktaLinje, UdgaveFaktaVisning } from '@daa/core';
import { FaktaListe } from '../FaktaListe';

const linje = (faktatype: string, vaerdi: string, ekstra: Partial<UdgaveFaktaLinje> = {}): UdgaveFaktaLinje => ({
  noegle: `${faktatype}:${vaerdi}`, faktatype, vaerdi, kilder: [], omstridt: false, andre: [], noter: [], ...ekstra,
});
const visning = (...linjer: UdgaveFaktaLinje[]): UdgaveFaktaVisning => ({ linjer, kunI: [] });

test('ingift med fødenavn: »Fornavne: Anna« og »Fødenavn: Hansen«', () => {
  const v = render(<FaktaListe visning={visning(linje('navn', 'Anna Hansen', { fornavne: 'Anna' }), linje('fødenavn', 'Hansen'))} />);
  expect(v.getByText('Fornavne')).toBeTruthy();
  expect(v.getByText('Anna')).toBeTruthy();
  expect(v.getByText('Fødenavn')).toBeTruthy();
  expect(v.getByText('Hansen')).toBeTruthy();
  expect(v.queryByText('Navn')).toBeNull();
  expect(v.queryByText('Anna Hansen')).toBeNull();
});

test('ingift uden fødenavn: »Navn: Anna Hansen« (variant A)', () => {
  const v = render(<FaktaListe visning={visning(linje('navn', 'Anna Hansen'))} />);
  expect(v.getByText('Navn')).toBeTruthy();
  expect(v.getByText('Anna Hansen')).toBeTruthy();
  expect(v.queryByText('Fornavne')).toBeNull();
});

test('født i slægten: »Fornavne« og ingen Fødenavn-række eller deling', () => {
  const v = render(<FaktaListe foedt visning={visning(linje('navn', 'Carl Hansen', { fornavne: 'Carl' }), linje('fødenavn', 'Hansen'))} />);
  expect(v.getByText('Fornavne')).toBeTruthy();
  expect(v.getByText('Carl Hansen')).toBeTruthy();
  expect(v.queryByText('Fødenavn')).toBeNull();
});
