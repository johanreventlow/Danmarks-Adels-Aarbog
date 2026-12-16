import { render } from '@testing-library/react-native';
import Svg, { Circle, Path, Rect } from 'react-native-svg';
import { SkjoldIcon } from '../../SkjoldIcon';

const FARVE = '#123456';

test('ikonerne tegnes med den givne farve', () => {
  const { TraeIcon } = jest.requireActual<typeof import('../../TraeIcon')>('../../TraeIcon');
  const { FamilieIkon, GenerationerIkon, SlaegtledIkon, SlaegtskabIkon } =
    jest.requireActual<typeof import('../ikoner')>('../ikoner');

  for (const Ikon of [TraeIcon, SkjoldIcon, FamilieIkon, GenerationerIkon, SlaegtledIkon, SlaegtskabIkon]) {
    const ikon = render(<Ikon color={FARVE} size={24} />);
    expect(ikon.UNSAFE_getByType(Svg).props).toMatchObject({ width: 24, height: 24, viewBox: '0 0 24 24' });

    const farver = [
      ...ikon.UNSAFE_queryAllByType(Path),
      ...ikon.UNSAFE_queryAllByType(Circle),
      ...ikon.UNSAFE_queryAllByType(Rect),
    ].flatMap(({ props }) => [props.stroke, props.fill]).filter((farve) => farve && farve !== 'none');

    expect(farver).toContain(FARVE);
    expect(new Set(farver)).toEqual(new Set([FARVE]));
    ikon.unmount();
  }
});

test('skjoldet er et rent skjold uden hjerte', () => {
  const skjold = render(<SkjoldIcon color={FARVE} size={24} />);
  const stier = skjold.UNSAFE_getAllByType(Path);
  expect(stier).toHaveLength(1);
  expect(stier[0].props).toMatchObject({ fill: 'none', stroke: FARVE });
});
