import type { ColorValue } from 'react-native';
import Svg, { Path } from 'react-native-svg';

// Skjold med det sænkede H1-hjerte.
export function SkjoldIcon({ color, size }: { color: ColorValue; size: number }) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      <Path
        d="M4.5 4h15v7c0 5.2-3.4 8.7-7.5 10-4.1-1.3-7.5-4.8-7.5-10z"
        fill="none" stroke={color} strokeWidth={1.6} strokeLinejoin="round"
      />
      <Path
        d="M12 14.2c-2.3-1.55-3.3-2.7-3.3-3.9a1.65 1.65 0 0 1 3.3-.45a1.65 1.65 0 0 1 3.3.45c0 1.2-1 2.35-3.3 3.9z"
        fill={color}
      />
    </Svg>
  );
}
