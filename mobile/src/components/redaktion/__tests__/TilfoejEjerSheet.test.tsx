import { Modal } from 'react-native';
import { fireEvent, render } from '@testing-library/react-native';

jest.mock('../../../store/useStore', () => ({
  useStore: (sel: (s: unknown) => unknown) => sel({
    redaktionAux: { kildeListe: [{ id: '12', titel: 'Testbogen', slags: 'bog', udgave: 'DAA 1900' }] },
  }),
}));
jest.mock('../PersonPicker', () => {
  const { Text } = require('react-native');
  return { PersonPicker: () => <Text>PICKER-ÅBEN</Text> };
});

import { TilfoejEjerSheet } from '../TilfoejEjerSheet';

describe('TilfoejEjerSheet (#749)', () => {
  it('arkets Modal er skjult, mens personvælgeren er åben (én native Modal ad gangen)', () => {
    const view = render(<TilfoejEjerSheet onClose={jest.fn()} onGem={jest.fn()} />);
    expect(view.UNSAFE_getByType(Modal).props.visible).toBe(true);
    expect(view.queryByText('PICKER-ÅBEN')).toBeNull();
    fireEvent.press(view.getByText('Vælg person'));
    expect(view.UNSAFE_getByType(Modal).props.visible).toBe(false);
    expect(view.getByText('PICKER-ÅBEN')).toBeTruthy();
  });

  it('Gem er synligt deaktiveret og viser hvad der mangler', () => {
    const view = render(<TilfoejEjerSheet onClose={jest.fn()} onGem={jest.fn()} />);
    expect(view.getByText(/Mangler: person, kilde, bogens ordlyd/)).toBeTruthy();
  });

  it('Gem er deaktiveret til person, kilde og ordlyd er udfyldt, og gem sender payload', () => {
    const onGem = jest.fn();
    const view = render(
      <TilfoejEjerSheet forvalgtPerson={{ personId: '7', navn: 'Testperson' }} onClose={jest.fn()} onGem={onGem} />,
    );
    expect(view.getByText('Testperson')).toBeTruthy();
    fireEvent.press(view.getByText('Gem'));
    expect(onGem).not.toHaveBeenCalled();

    fireEvent.press(view.getByText('Testbogen · DAA 1900'));
    fireEvent.press(view.getByText('Gem'));
    expect(onGem).not.toHaveBeenCalled(); // mangler stadig bogens ordlyd

    fireEvent.changeText(view.getByPlaceholderText('Bogens ordlyd'), 'ejede gården');
    fireEvent.changeText(view.getByPlaceholderText('Periode (valgfri)'), '1700-1720');
    fireEvent.changeText(view.getByPlaceholderText('Side (valgfri)'), '12');
    fireEvent.press(view.getByText('Gem'));
    expect(onGem).toHaveBeenCalledTimes(1);
    const p = onGem.mock.calls[0][0];
    expect(p).toEqual({
      personId: '7', rolle: expect.any(String), periodeRaw: '1700-1720', sourceId: '12', sideTrykt: '12', citat: 'ejede gården',
    });
    expect(p.rolle).not.toBe('');
  });
});
