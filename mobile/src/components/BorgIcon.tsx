import type { ColorValue } from 'react-native';
import Svg, { Path } from 'react-native-svg';

// Borg A »Slot med spir og flag« fra lærredet »Aarbogen – mobil navigation« (tegningen Ikoner).
const STIER = [
  'M2.5 21V10L5 6l2.5 4v3H9V9l1.5-3h.75v1h1.5V6h.75L15 9v4h1.5v-3L19 6l2.5 4v11z',
  'M2.5 10h5M16.5 10h5M7.5 13h9M7.5 13v8M16.5 13v8',
  'M5 6V2.5h2.5v2H5M19 6V2.5h2.5v2H19',
  'M10.5 21v-2.5a1.5 1.5 0 0 1 3 0V21',
  'M5 14.5v2M19 14.5v2',
];

export function BorgIcon({ color, size }: { color: ColorValue; size: number }) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      {STIER.map((d) => (
        <Path key={d} d={d} fill="none" stroke={color} strokeWidth={1.6} strokeLinejoin="round" strokeLinecap="round" />
      ))}
    </Svg>
  );
}
