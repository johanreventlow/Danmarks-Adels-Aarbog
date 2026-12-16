import { render } from '@testing-library/react-native';
import Svg, { Circle, Path, Rect } from 'react-native-svg';
import { SkjoldIcon } from '../../SkjoldIcon';

const FARVE = '#123456';

test('ikonerne tegnes med den givne farve', () => {
  const { TraeIcon } = jest.requireActual<typeof import('../../TraeIcon')>('../../TraeIcon');
  const { GenerationerIkon, SlaegtledIkon, SlaegtskabIkon } =
    jest.requireActual<typeof import('../ikoner')>('../ikoner');

  for (const Ikon of [TraeIcon, SkjoldIcon, GenerationerIkon, SlaegtledIkon, SlaegtskabIkon]) {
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

const BG = '#fbf8f1';

test.each(['FamilieIkon', 'SlaegtIkon', 'IFamilieIkon'] as const)('%s tegnes fast i farven og blandinger mod baggrunden', (navn) => {
  const Ikon = jest.requireActual<typeof import('../ikoner')>('../ikoner')[navn];
  const ikon = render(<Ikon color={FARVE} size={24} baggrund={BG} />);
  expect(ikon.UNSAFE_getByType(Svg).props).toMatchObject({ width: 24, height: 24, viewBox: '0 0 24 24' });
  const former = [...ikon.UNSAFE_queryAllByType(Path), ...ikon.UNSAFE_queryAllByType(Circle)];
  const farver = former.flatMap(({ props }) => [props.stroke, props.fill]).filter((f) => f && f !== 'none');
  expect(farver).toContain(FARVE);
  expect(farver).toContain(BG);
  for (const { props } of former) {
    expect(props.opacity).toBeUndefined();
    expect(props.fillOpacity).toBeUndefined();
  }
});

test('Slægt har 13 figurer i rækkerne 6-4-2-1', () => {
  const { SlaegtIkon } = jest.requireActual<typeof import('../ikoner')>('../ikoner');
  const hoveder = render(<SlaegtIkon color={FARVE} size={24} baggrund={BG} />).UNSAFE_queryAllByType(Circle)
    .filter(({ props }) => props.fill !== BG);
  expect(hoveder).toHaveLength(13);
});

test('I familie? har to figurer og et spørgsmålstegn', () => {
  const { IFamilieIkon } = jest.requireActual<typeof import('../ikoner')>('../ikoner');
  const ikon = render(<IFamilieIkon color={FARVE} size={24} baggrund={BG} />);
  expect(ikon.UNSAFE_queryAllByType(Path).some(({ props }) => props.d?.startsWith('M10 9.6a2 2'))).toBe(true);
});

test('skjoldet er et rent skjold uden hjerte', () => {
  const skjold = render(<SkjoldIcon color={FARVE} size={24} />);
  const stier = skjold.UNSAFE_getAllByType(Path);
  expect(stier).toHaveLength(1);
  expect(stier[0].props).toMatchObject({ fill: 'none', stroke: FARVE });
});
