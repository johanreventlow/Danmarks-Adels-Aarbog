import { useEffect, useRef } from 'react';
import { TINCTURES, TINCTURE_NAMES } from '../engine/line-settings';
import { heraldicColors } from '../engine/methods/heraldic';
import { buildSpec, coverage, patternKind } from '../engine/methods/heraldic/patterns';
import type { LabSettings, Tincture } from '../engine/types';

const TILE_W = 44;
const TILE_H = 30;

function Tile({ tincture, settings }: { tincture: Tincture; settings: LabSettings }) {
  const ref = useRef<HTMLCanvasElement>(null);
  const s = settings.methods.heraldic;
  useEffect(() => {
    const canvas = ref.current;
    const ctx = canvas?.getContext('2d');
    if (!canvas || !ctx) return;
    const dpr = window.devicePixelRatio || 1;
    const width = Math.round(TILE_W * dpr);
    const height = Math.round(TILE_H * dpr);
    canvas.width = width;
    canvas.height = height;
    const colors = heraldicColors(settings, 'transparent');
    const spec = buildSpec(patternKind(tincture, s), s, dpr);
    const lattice = spec.kind === 'lattice' && s.latticeFill !== 'paper';
    const base = !lattice ? colors.paper : s.latticeFill === 'tincture' ? colors.fills[tincture]
      : colors.paper.map((value, c) => value + (colors.ink[c] - value) * 0.4);
    const image = ctx.createImageData(width, height);
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const edge = x === 0 || y === 0 || x === width - 1 || y === height - 1;
        const c = edge ? 1 : coverage(spec, x + 0.5, y + 0.5);
        const o = (y * width + x) * 4;
        for (let k = 0; k < 3; k++) image.data[o + k] = base[k] + (colors.ink[k] - base[k]) * c;
        image.data[o + 3] = 255;
      }
    }
    ctx.putImageData(image, 0, 0);
  }, [settings, s, tincture]);
  return <canvas ref={ref} style={{ width: TILE_W, height: TILE_H }} role="img" aria-label={`Mønster for ${TINCTURE_NAMES[tincture].toLowerCase()}`} />;
}

/** Tegnforklaring: de syv tinkturer i det aktuelle mønstersæt, genereret med samme mønsterkode. */
export function HeraldicLegend({ settings }: { settings: LabSettings }) {
  return (
    <div className="heraldic-legend" aria-label="Tegnforklaring for heraldisk skravering">
      {TINCTURES.map(tincture => (
        <figure key={tincture}>
          <Tile tincture={tincture} settings={settings} />
          <figcaption>{TINCTURE_NAMES[tincture]}</figcaption>
        </figure>
      ))}
    </div>
  );
}
