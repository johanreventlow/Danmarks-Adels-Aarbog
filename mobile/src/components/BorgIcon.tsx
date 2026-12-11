import type { ColorValue } from 'react-native';
import Svg, { Path } from 'react-native-svg';

// Hjem 7 »Tårne med løgkupler« (trefløjet herregård efter Clausholm) fra lærredet »Aarbogen – mobil
// navigation« (tegningen Ikoner-Clausholm). Afløser Borg A »Slot med spir og flag«.
const STIER = [
  'M2 20V9h5.5v11zM16.5 20V9H22v11z',
  'M7.5 20h9M7.5 12h9',
  'M2 9C2 7.2 3.2 6.8 4 5.8C4.5 5.2 4.75 4.6 4.75 4C4.75 4.6 5 5.2 5.5 5.8C6.3 6.8 7.5 7.2 7.5 9M16.5 9C16.5 7.2 17.7 6.8 18.5 5.8C19 5.2 19.25 4.6 19.25 4C19.25 4.6 19.5 5.2 20 5.8C20.8 6.8 22 7.2 22 9',
  'M4.75 4V2.75M19.25 4V2.75',
  'M7.5 12l2-3.5h5l2 3.5',
  'M11 20v-2.5h2V20',
  'M4.75 11.5v1.5M4.75 15.5v1.5M19.25 11.5v1.5M19.25 15.5v1.5M9.5 14.5v1.5M14.5 14.5v1.5',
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
