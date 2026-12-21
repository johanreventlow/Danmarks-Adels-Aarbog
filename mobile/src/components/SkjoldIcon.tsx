import type { ColorValue } from 'react-native';
import Svg, { Path } from 'react-native-svg';

// Skjold A »Rent skjold« fra lærredet »Aarbogen – mobil navigation« (tegningen Ikoner).
export function SkjoldIcon({ color, size }: { color: ColorValue; size: number }) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      <Path
        d="M4.5 4h15v7c0 5.2-3.4 8.7-7.5 10-4.1-1.3-7.5-4.8-7.5-10z"
        fill="none" stroke={color} strokeWidth={1.6} strokeLinejoin="round"
      />
    </Svg>
  );
}
