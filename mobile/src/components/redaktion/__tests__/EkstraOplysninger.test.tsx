// #558: de fem sjældne oplysninger (dekoration, tilnavn, adling, klosterindgang, dødsårsag) vises KUN, når personen har
// dem, og tilføjes via ét samlet valg »+ Tilføj anden oplysning«. Alle navne og datoer er opdigtede.
import { fireEvent, render } from '@testing-library/react-native';
jest.mock('../../../lib/supabase', () => ({ supabase: null }));
import { EkstraOplysninger } from '../EkstraOplysninger';
import type { FeltEvidens } from '../../../data/redaktionRead';

const fe = (felt: string, factId: number, vaerdi: string, dato?: string): FeltEvidens => ({
  felt, faktatype: felt, factId, konklusionAssertionId: factId * 10, uenig: false, stedId: null, stedNavn: null,
  oplysninger: [{ assertionId: factId * 10, vaerdi, erKonklusion: true, kilder: [],
    dato: dato ? { min: null, max: null, qualifier: null, raw: dato } : undefined }],
});

describe('EkstraOplysninger (#558)', () => {
  it('intet tomt kort, når personen ingen af de fem har: kun »+ Tilføj anden oplysning«', () => {
    const { queryByText, getByText } = render(<EkstraOplysninger skjult={false} felter={{}} onAction={jest.fn()} onOpret={jest.fn()} />);
    expect(getByText('+ Tilføj anden oplysning')).toBeTruthy();
    for (const label of ['Orden/dekoration', 'Tilnavn', 'Adling', 'Klosterindgang', 'Dødsårsag']) {
      expect(queryByText(label.toUpperCase())).toBeNull();
    }
    expect(queryByText('— ingen oplysninger')).toBeNull();
  });

  it('viser to ordener samtidig som hvert sit kort, og ingen kort for typer personen mangler', () => {
    const { getByText, queryByText } = render(<EkstraOplysninger skjult={false} onAction={jest.fn()} onOpret={jest.fn()}
      felter={{ dekoration: [fe('dekoration', 1, 'Opdigtet Orden A', '1801'), fe('dekoration', 2, 'Opdigtet Orden B')],
        tilnavn: [fe('tilnavn', 3, 'den Lange')] }} />);
    expect(getByText('Opdigtet Orden A')).toBeTruthy();
    expect(getByText('Opdigtet Orden B')).toBeTruthy();
    expect(getByText('den Lange')).toBeTruthy();
    expect(queryByText('ADLING')).toBeNull();
  });

  it('valget tilbyder kun manglende typer, men altid »Endnu en« dekoration', () => {
    const { getByText, queryByText } = render(<EkstraOplysninger skjult={false} onAction={jest.fn()} onOpret={jest.fn()}
      felter={{ dekoration: [fe('dekoration', 1, 'Opdigtet Orden A')], tilnavn: [fe('tilnavn', 3, 'den Lange')] }} />);
    fireEvent.press(getByText('+ Tilføj anden oplysning'));
    expect(getByText('Endnu en orden/dekoration')).toBeTruthy();
    expect(getByText('Adling')).toBeTruthy();
    expect(getByText('Klosterindgang')).toBeTruthy();
    expect(getByText('Dødsårsag')).toBeTruthy();
    expect(queryByText('Tilnavn')).toBeNull();
  });

  it('opretter en ny orden med tekst og dato adskilt', () => {
    const onOpret = jest.fn();
    const { getByText, getByPlaceholderText } = render(<EkstraOplysninger skjult={false} felter={{}} onAction={jest.fn()} onOpret={onOpret} />);
    fireEvent.press(getByText('+ Tilføj anden oplysning'));
    fireEvent.press(getByText('Orden/dekoration'));
    fireEvent.changeText(getByPlaceholderText('Værdi'), 'Opdigtet Orden');
    fireEvent.changeText(getByPlaceholderText('Dato, som kilden skriver den — valgfri'), '1801');
    fireEvent.changeText(getByPlaceholderText('Kilde (valgfri)'), 'side 3');
    fireEvent.press(getByText('Registrér'));
    expect(onOpret).toHaveBeenCalledWith('dekoration', 'Opdigtet Orden', '1801', 'side 3');
  });

  it('kildefeltet siger, hvad læserne ser', () => {
    const { getByText, queryByText, getByPlaceholderText } = render(<EkstraOplysninger skjult={false} felter={{}} onAction={jest.fn()} onOpret={jest.fn()} />);
    expect(queryByText('Læserne ser oplysningen. Noten vises ikke på siden — skriv intet fortroligt.')).toBeNull();
    fireEvent.press(getByText('+ Tilføj anden oplysning'));
    fireEvent.press(getByText('Tilnavn')); // får ikke et mærke hos læserne
    expect(getByPlaceholderText('Kilde (valgfri)').props.accessibilityHint).toBe('Noten vises ikke på siden — skriv intet fortroligt.');
    fireEvent.press(getByText('Annullér'));
    fireEvent.press(getByText('+ Tilføj anden oplysning'));
    fireEvent.press(getByText('Dødsårsag'));
    expect(getByText('Læserne ser oplysningen. Noten vises ikke på siden — skriv intet fortroligt.')).toBeTruthy();
    expect(getByPlaceholderText('Kilde (valgfri)').props.accessibilityHint).toBe('Læserne ser oplysningen. Noten vises ikke på siden — skriv intet fortroligt.');
  });

  it('tilnavn har intet datofelt, og tom værdi opretter intet', () => {
    const onOpret = jest.fn();
    const { getByText, queryByPlaceholderText } = render(<EkstraOplysninger skjult={false} felter={{}} onAction={jest.fn()} onOpret={onOpret} />);
    fireEvent.press(getByText('+ Tilføj anden oplysning'));
    fireEvent.press(getByText('Tilnavn'));
    expect(queryByPlaceholderText('Dato, som kilden skriver den — valgfri')).toBeNull();
    fireEvent.press(getByText('Registrér'));
    expect(onOpret).not.toHaveBeenCalled();
  });

  it('redigering af kun teksten sender den eksisterende dato med', () => {
    const onAction = jest.fn();
    const { getByText, getByDisplayValue } = render(<EkstraOplysninger skjult={false} onAction={onAction} onOpret={jest.fn()}
      felter={{ adling: [fe('adling', 4, 'Opdigtet adling', '1801')] }} />);
    fireEvent.press(getByText('Opdigtet adling')); // åbn kortet
    fireEvent.press(getByText('✎'));
    expect(getByDisplayValue('1801')).toBeTruthy();
    fireEvent.changeText(getByDisplayValue('Opdigtet adling'), 'Rettet tekst');
    fireEvent.press(getByText('Registrér'));
    expect(onAction).toHaveBeenCalledWith(expect.objectContaining({ type: 'redigér', felt: 'adling', vaerdi: 'Rettet tekst', dato: '1801' }));
  });

  it('datoen vises ved siden af teksten, men ikke to gange, når påstanden kun har en dato', () => {
    const { getByText, queryByText } = render(<EkstraOplysninger skjult={false} onAction={jest.fn()} onOpret={jest.fn()}
      felter={{ adling: [fe('adling', 4, 'Opdigtet adling', '1801')], klosterindgang: [fe('klosterindgang', 5, '1802', '1802')] }} />);
    fireEvent.press(getByText('Opdigtet adling'));
    fireEvent.press(getByText('1802'));
    expect(getByText(/dato: 1801/)).toBeTruthy();
    expect(queryByText(/dato: 1802/)).toBeNull();
  });

  it('tømt datofelt siger, at den gamle dato beholdes', () => {
    const { getByText, queryByText, getByDisplayValue } = render(<EkstraOplysninger skjult={false} onAction={jest.fn()} onOpret={jest.fn()}
      felter={{ adling: [fe('adling', 4, 'Opdigtet adling', '1801')] }} />);
    fireEvent.press(getByText('Opdigtet adling'));
    fireEvent.press(getByText('✎'));
    expect(queryByText(/den gamle dato/)).toBeNull();
    fireEvent.changeText(getByDisplayValue('1801'), '');
    expect(getByText('Tomt datofelt: den gamle dato (1801) beholdes.')).toBeTruthy();
  });
});
