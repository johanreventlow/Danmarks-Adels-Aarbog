import type { ColorValue } from 'react-native';
import Svg, { Path } from 'react-native-svg';

export function BorgIcon({ color, size }: { color: ColorValue; size: number }) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      <Path
        d="M3 21V7h2v2h2V7h2v5h6V7h2v2h2V7h2v14z M10 21v-3.5a2 2 0 0 1 4 0V21 M12 12V9"
        fill="none" stroke={color} strokeWidth={1.6} strokeLinejoin="round"
      />
    </Svg>
  );
}
