import { linearRgbToOklab, srgbToLinear } from '../../color';

export interface PixelData {
  data: Uint8ClampedArray;
  width: number;
  height: number;
}

const LINEAR = Float32Array.from({ length: 256 }, (_, i) => srgbToLinear(i / 255));

/** Skriver pixlens OKLab ind i buf[off..off+2]. */
export function labInto(data: Uint8ClampedArray, pixel: number, buf: Float64Array, off: number): void {
  const o = pixel * 4;
  const [l, a, b] = linearRgbToOklab([LINEAR[data[o]], LINEAR[data[o + 1]], LINEAR[data[o + 2]]]);
  buf[off] = l;
  buf[off + 1] = a;
  buf[off + 2] = b;
}

/** Skriver pixlens OKLab ind i buf[off..off+2]; falsk, hvis pixlen ikke findes. */
export type LabReader = (pixel: number, buf: Float64Array, off: number) => boolean;

export interface Blend {
  a: number;
  b: number;
  t: number;
  d: number;
}

const DIRECTIONS: readonly (readonly [number, number])[] = [[1, 0], [0, 1], [1, 1], [1, -1]];
const MIN_DISTANCE = 0.1;

/**
 * En blandingspixel (antialiaseret overgang) ligger på linjestykket mellem to modstående naboer,
 * der selv er tydeligt forskellige: p ≈ a + t·(b − a) med 0,12 < t < 0,88. En 2 px bred streg er
 * IKKE en blanding (den ligger tæt ved den ene nabo, t ≈ 1), så tynde streger bevares i
 * klyngedannelsen. Nabopar afprøves i afstand 1 og 2, så også opskalerede overgange findes.
 */
export function findBlend(read: LabReader, width: number, height: number, x: number, y: number, out: Blend, scratch: Float64Array): boolean {
  const p = y * width + x;
  if (!read(p, scratch, 0)) return false;
  let found = false;
  out.d = 0;
  for (const [dx, dy] of DIRECTIONS) {
    for (let r = 1; r <= 2; r++) {
      const xa = x - dx * r;
      const ya = y - dy * r;
      const xb = x + dx * r;
      const yb = y + dy * r;
      if (xa < 0 || ya < 0 || xb < 0 || yb < 0 || xa >= width || xb >= width || ya >= height || yb >= height) continue;
      const a = ya * width + xa;
      const b = yb * width + xb;
      if (!read(a, scratch, 3) || !read(b, scratch, 6)) continue;
      const ux = scratch[6] - scratch[3];
      const uy = scratch[7] - scratch[4];
      const uz = scratch[8] - scratch[5];
      const d2 = ux * ux + uy * uy + uz * uz;
      if (d2 < MIN_DISTANCE * MIN_DISTANCE) continue;
      const d = Math.sqrt(d2);
      if (d <= out.d) continue;
      const px = scratch[0] - scratch[3];
      const py = scratch[1] - scratch[4];
      const pz = scratch[2] - scratch[5];
      const t = (px * ux + py * uy + pz * uz) / d2;
      if (t <= 0.12 || t >= 0.88) continue;
      const rx = px - t * ux;
      const ry = py - t * uy;
      const rz = pz - t * uz;
      if (Math.sqrt(rx * rx + ry * ry + rz * rz) > 0.25 * d + 0.01) continue;
      out.a = a;
      out.b = b;
      out.t = t;
      out.d = d;
      found = true;
    }
  }
  return found;
}
