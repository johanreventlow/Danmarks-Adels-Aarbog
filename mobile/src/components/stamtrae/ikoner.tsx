import type { ColorValue } from 'react-native';
import Svg, { Circle, G, Path, Rect } from 'react-native-svg';

type IkonProps = { color: ColorValue; size: number };

/** Stamtræets figurikoner: farverne blandes mod baggrunden, så der ingen gennemsigtighed er. */
export type StamtraeIkonProps = { color: string; size: number; baggrund: string };

const STREG = { fill: 'none', strokeWidth: 1.6, strokeLinecap: 'round', strokeLinejoin: 'round' } as const;

/** Blander hex-farven `a` mod `b`; t = 0 giver `a`, t = 1 giver `b`. */
function bland(a: string, b: string, t: number) {
  const pa = [1, 3, 5].map((i) => parseInt(a.slice(i, i + 2), 16));
  const pb = [1, 3, 5].map((i) => parseInt(b.slice(i, i + 2), 16));
  return '#' + pa.map((x, i) => Math.round(x + (pb[i] - x) * t).toString(16).padStart(2, '0')).join('');
}

/** Én figur (hoved + krop) med en smal luftkant i baggrundsfarven, så den skilles fra figurerne bag den. */
function Figur({ x, y, s = 1, farve, baggrund }: { x: number; y: number; s?: number; farve: string; baggrund: string }) {
  const r = 2 * s, w = 2.6 * s, top = y + 5.2 * s, bund = y + 9.1 * s, ry = 2.08 * s;
  const krop = `M${x - w} ${bund}V${top}a${w} ${ry} 0 0 1 ${2 * w} 0V${bund}z`;
  return (
    <>
      <Circle cx={x} cy={y} r={r} fill={baggrund} stroke={baggrund} strokeWidth={1.8} />
      <Path d={krop} fill={baggrund} stroke={baggrund} strokeWidth={1.8} />
      <Circle cx={x} cy={y} r={r} fill={farve} />
      <Path d={krop} fill={farve} />
    </>
  );
}

/** Familie: to forældre bagved, barnet forrest. */
export function FamilieIkon({ color, size, baggrund }: StamtraeIkonProps) {
  const fig = (x: number, y: number, t: number, s: number) => (
    <Figur key={`${x}-${y}`} x={x} y={y} s={s} farve={bland(color, baggrund, t)} baggrund={baggrund} />
  );
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      {[5.6, 18.4].map((x) => fig(x, 3.6, 0.32, 1.3))}
      {fig(12, 11.8, 0, 1.1)}
    </Svg>
  );
}

/** Slægt: én forrest, så 2, 4 og 6 bagved, lysere for hver række. */
export function SlaegtIkon({ color, size, baggrund }: StamtraeIkonProps) {
  const fig = (x: number, y: number, t: number, s = 1) => (
    <Figur key={`${x}-${y}`} x={x} y={y} s={s} farve={bland(color, baggrund, t)} baggrund={baggrund} />
  );
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      {[0, 1, 2, 3, 4, 5].map((i) => fig(1.6 + i * 4.16, 2, 0.7, 0.62))}
      {[4.2, 9.4, 14.6, 19.8].map((x) => fig(x, 4.6, 0.5, 0.78))}
      {[8.6, 15.4].map((x) => fig(x, 8, 0.28, 0.9))}
      {fig(12, 12.4, 0)}
    </Svg>
  );
}

/** I familie?: to figurer med et spørgsmålstegn mellem og over hovederne. */
export function IFamilieIkon({ color, size, baggrund }: StamtraeIkonProps) {
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24">
      <Figur x={4.6} y={11.9} s={1.2} farve={color} baggrund={baggrund} />
      <Figur x={19.4} y={11.9} s={1.2} farve={color} baggrund={baggrund} />
      <G transform="translate(12 2.6) scale(1.05) translate(-12 -7.6)">
        <Path d="M10 9.6a2 2 0 1 1 2.8 1.9c-.5.2-.8.6-.8 1.1v.6" stroke={color} {...STREG} />
        <Circle cx={12} cy={15.6} r={0.95} fill={color} />
      </G>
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
