// #775: faktakortet viser faktummets sted og »Skift sted« (kun for faktatyper med sted). Alle navne er opdigtede.
import { fireEvent, render } from '@testing-library/react-native';
jest.mock('../../../lib/supabase', () => ({ supabase: null }));
import { FaktaKort } from '../FaktaKort';
import type { FeltEvidens } from '../../../data/redaktionRead';

const fe = (over: Partial<FeltEvidens> = {}): FeltEvidens => ({
  felt: 'foedt', faktatype: 'fødsel', factId: 90311, konklusionAssertionId: 501, uenig: false,
  stedId: 101, stedNavn: 'Opdigtby Kirke',
  oplysninger: [{ assertionId: 501, vaerdi: '1700', erKonklusion: true, kilder: [] }],
  ...over,
});
const aabn = (view: ReturnType<typeof render>) => fireEvent.press(view.getByText('1 oplysn.'));

describe('FaktaKort — sted (#775)', () => {
  it('viser nuværende sted og sender skiftSted med faktum og nuværende sted', () => {
    const onAction = jest.fn();
    const view = render(<FaktaKort felt="foedt" evidens={fe()} onAction={onAction} label="Født" />);
    aabn(view);
    expect(view.getByText('Sted: Opdigtby Kirke')).toBeTruthy();
    fireEvent.press(view.getByText('Skift sted'));
    expect(onAction).toHaveBeenCalledWith({ type: 'skiftSted', factId: 90311, stedId: 101, stedNavn: 'Opdigtby Kirke', label: 'Født' });
  });

  it('faktum uden sted viser »Sted: intet«', () => {
    const view = render(<FaktaKort felt="foedt" evidens={fe({ stedId: null, stedNavn: null })} onAction={jest.fn()} />);
    aabn(view);
    expect(view.getByText('Sted: intet')).toBeTruthy();
    expect(view.getByText('Skift sted')).toBeTruthy();
  });

  it('titel (faktatype uden sted) har hverken sted eller knap', () => {
    const view = render(<FaktaKort felt="titel" evidens={fe({ felt: 'titel', faktatype: 'titel', stedId: null, stedNavn: null })} onAction={jest.fn()} />);
    aabn(view);
    expect(view.queryByText('Skift sted')).toBeNull();
    expect(view.queryByText(/^Sted:/)).toBeNull();
  });

  it('pladsholder uden faktum (factId ≤ 0) har ingen sted-linje', () => {
    const view = render(<FaktaKort felt="foedt" evidens={fe({ factId: -1, stedId: null, stedNavn: null })} onAction={jest.fn()} />);
    aabn(view);
    expect(view.queryByText('Skift sted')).toBeNull();
  });
});

describe('FaktaKort — to_tekster_ved_kildefelt (#552)', () => {
  it('både »Ret« og »Tilføj oplysning« siger, hvad læserne ser', () => {
    const view = render(<FaktaKort felt="foedt" evidens={fe()} onAction={jest.fn()} label="Født" />);
    aabn(view);
    expect(view.queryByText('Læserne ser oplysningen, men ikke noten')).toBeNull();
    const hint = () => view.getByPlaceholderText('Kilde (valgfri)').props.accessibilityHint;
    fireEvent.press(view.getByText('✎'));
    expect(view.getByText('Læserne ser oplysningen, men ikke noten')).toBeTruthy();
    expect(hint()).toBe('Læserne ser oplysningen, men ikke noten');
    fireEvent.press(view.getByText('+ Tilføj oplysning'));
    expect(view.getByText('Læserne ser oplysningen, men ikke noten')).toBeTruthy();
    expect(hint()).toBe('Læserne ser oplysningen, men ikke noten');
  });
  it('navne har intet mærke hos læserne: kun, at noten ikke ses', () => {
    const view = render(<FaktaKort felt="foedenavn" evidens={fe()} onAction={jest.fn()} label="Fødenavn" />);
    aabn(view);
    fireEvent.press(view.getByText('+ Tilføj oplysning'));
    expect(view.getByText('Læserne ser ikke noten')).toBeTruthy();
  });
});
