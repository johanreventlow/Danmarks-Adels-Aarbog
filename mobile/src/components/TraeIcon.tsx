import type { ColorValue } from 'react-native';
import Svg, { Path } from 'react-native-svg';

// R3 »Fem rødder i vifte«.
const STIER = [
  'M8 12c-2.5 0-4.3-1.5-4.3-3.4 0-1.5 1.1-2.7 2.7-3C6.8 3.8 9.1 2.5 12 2.5s5.2 1.3 5.6 3.1c1.6.3 2.7 1.5 2.7 3 0 1.9-1.8 3.4-4.3 3.4z',
  'M10 9.2l2 2 2-2M12 12v3.5',
  'M12 15.5c-1.5 1.4-4 2.2-7 2.4M12 15.5c1.5 1.4 4 2.2 7 2.4M12 15.5c-.8 2-2.2 3.6-4 5M12 15.5c.8 2 2.2 3.6 4 5M12 15.5V21',
];

export function TraeIcon({ color, size }: { color: ColorValue; size: number }) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      {STIER.map((d) => (
        <Path key={d} d={d} fill="none" stroke={color} strokeWidth={1.6} strokeLinejoin="round" strokeLinecap="round" />
      ))}
    </Svg>
  );
}
