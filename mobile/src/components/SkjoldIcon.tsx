import type { ColorValue } from 'react-native';
import Svg, { Path } from 'react-native-svg';

export function SkjoldIcon({ color, size }: { color: ColorValue; size: number }) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      <Path
        d="M12 3l7.5 2.6V11c0 5-3.2 8.6-7.5 10-4.3-1.4-7.5-5-7.5-10V5.6z M12 7v10M8 11h8"
        fill="none" stroke={color} strokeWidth={1.6} strokeLinejoin="round"
      />
    </Svg>
  );
}
