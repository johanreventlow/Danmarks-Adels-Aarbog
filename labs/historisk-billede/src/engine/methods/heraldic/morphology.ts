const INF = 1e20;

function edt1d(f: Float64Array, n: number, out: Float64Array, v: Int32Array, z: Float64Array): void {
  // Felzenszwalb & Huttenlocher: nedre envelope af parabler.
  let k = 0;
  v[0] = 0;
  z[0] = -INF;
  z[1] = INF;
  for (let q = 1; q < n; q++) {
    let s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
    while (s <= z[k]) {
      k--;
      s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
    }
    k++;
    v[k] = q;
    z[k] = s;
    z[k + 1] = INF;
  }
  k = 0;
  for (let q = 0; q < n; q++) {
    while (z[k + 1] < q) k++;
    const d = q - v[k];
    out[q] = d * d + f[v[k]];
  }
}

/** Kvadreret euklidisk afstand fra hver pixel til nærmeste pixel med feature[i] = 1 (INF, hvis ingen). */
export function distanceSquared(feature: Uint8Array, width: number, height: number): Float32Array {
  const grid = new Float32Array(width * height);
  for (let i = 0; i < grid.length; i++) grid[i] = feature[i] ? 0 : INF;
  const size = Math.max(width, height);
  const f = new Float64Array(size);
  const out = new Float64Array(size);
  const v = new Int32Array(size + 1);
  const z = new Float64Array(size + 2);
  for (let x = 0; x < width; x++) {
    for (let y = 0; y < height; y++) f[y] = grid[y * width + x];
    edt1d(f, height, out, v, z);
    for (let y = 0; y < height; y++) grid[y * width + x] = out[y];
  }
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) f[x] = grid[y * width + x];
    edt1d(f, width, out, v, z);
    for (let x = 0; x < width; x++) grid[y * width + x] = out[x];
  }
  return grid;
}

/**
 * Morfologisk åbning med en skive af radius r: erosion (afstand til nærmeste ikke-sort pixel > r)
 * efterfulgt af dilation (afstand til nærmeste overlevende ≤ r). Streger tyndere end ca. 2r
 * forsvinder; flader overlever uændret. Uden for billedet regnes som sort.
 */
export function open(mask: Uint8Array, width: number, height: number, radius: number): Uint8Array {
  const outside = new Uint8Array(mask.length);
  for (let i = 0; i < mask.length; i++) outside[i] = mask[i] ? 0 : 1;
  const toBackground = distanceSquared(outside, width, height);
  const r2 = radius * radius;
  const eroded = new Uint8Array(mask.length);
  let any = false;
  for (let i = 0; i < mask.length; i++) {
    if (mask[i] && toBackground[i] > r2) {
      eroded[i] = 1;
      any = true;
    }
  }
  const result = new Uint8Array(mask.length);
  if (!any) return result;
  const toEroded = distanceSquared(eroded, width, height);
  for (let i = 0; i < mask.length; i++) if (mask[i] && toEroded[i] <= r2) result[i] = 1;
  return result;
}
