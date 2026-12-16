import type { ColorValue } from 'react-native';
import Svg, { Circle, Path, Rect } from 'react-native-svg';

type IkonProps = { color: ColorValue; size: number };

const STREG = { fill: 'none', strokeWidth: 1.6, strokeLinecap: 'round', strokeLinejoin: 'round' } as const;

export function FamilieIkon({ color, size }: IkonProps) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      <Circle cx={5.2} cy={5.6} r={2.3} stroke={color} {...STREG} />
      <Path d="M1.9 18.5V12.84a3.3 2.64 0 0 1 6.6 0V13.4" stroke={color} {...STREG} />
      <Circle cx={18.8} cy={5.6} r={2.3} stroke={color} {...STREG} />
      <Path d="M15.5 13.4V12.84a3.3 2.64 0 0 1 6.6 0V18.5" stroke={color} {...STREG} />
      <Circle cx={12} cy={12.4} r={2} fill={color} />
      <Path d="M9.4 21.5V17.6a2.6 2.08 0 0 1 5.2 0V21.5z" fill={color} />
    </Svg>
  );
}

export function GenerationerIkon({ color, size }: IkonProps) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      <Rect x={9} y={1} width={6} height={3.2} rx={1.2} stroke={color} {...STREG} />
      <Rect x={9} y={6.4} width={6} height={3.2} rx={1.2} stroke={color} {...STREG} />
      <Rect x={8.5} y={11.8} width={7} height={4.4} rx={1.2} stroke={color} {...STREG} fill={color} />
      <Rect x={9} y={18.6} width={6} height={3.2} rx={1.2} stroke={color} {...STREG} />
      <Rect x={1.5} y={12.4} width={4} height={3.2} rx={1.2} stroke={color} opacity={0.45} {...STREG} />
      <Rect x={18.5} y={12.4} width={4} height={3.2} rx={1.2} stroke={color} opacity={0.45} {...STREG} />
      <Path d="M12 4.2v2.2M12 9.6v2.2M12 16.2v2.4" stroke={color} {...STREG} />
    </Svg>
  );
}

export function SlaegtledIkon({ color, size }: IkonProps) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      <Path d="M1.8 6h4.4M1.8 12h4.4M1.8 18h4.4M17.8 6h4.4M17.8 12h4.4M17.8 18h4.4"
        stroke={color} opacity={0.45} {...STREG} />
      <Path d="M9 6h6M9 18h6" stroke={color} {...STREG} />
      <Rect x={8.6} y={10.2} width={6.8} height={3.6} rx={1.8} fill={color} />
    </Svg>
  );
}

export function SlaegtskabIkon({ color, size }: IkonProps) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      <Circle cx={12} cy={4} r={1.9} stroke={color} {...STREG} />
      <Circle cx={5} cy={19} r={2.4} fill={color} />
      <Circle cx={19} cy={19} r={2.4} fill={color} />
      <Path d="M10.4 5.2C7 8 5 11.5 5 16.4M13.6 5.2C17 8 19 11.5 19 16.4"
        stroke={color} strokeDasharray={[1.4, 1.9]} {...STREG} />
    </Svg>
  );
}
