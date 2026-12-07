import {
  useEffect, useId, useLayoutEffect, useMemo, useRef, useState, useSyncExternalStore,
} from 'react';
import type { CSSProperties } from 'react';
import { renderCache, renderKey, stableHash } from '../engine/cache';
import type { RendererCache } from '../engine/cache';
import { glGeneration, subscribeToGl } from '../engine/gl/context';
import { pixelWidth } from '../engine/source';
import { cssFilterString, cssToneLut } from '../engine/methods/css-filter';
import { LUMA_MATRIX } from '../engine/methods/svg-gradient-map';
import { gradientLut, toTableValues } from '../engine/palette';
import { grainAmount, grainFrequency } from '../engine/gradient-grain';
import { backgroundCss } from '../engine/paper';
import { effectiveBlend } from '../engine/theme';
import { profiles } from '../engine/profiles';
import { getMethod } from '../engine/registry';
import { mergeSettings } from '../engine/settings-io';
import type {
  Background, GradientPath, LabSettings, MethodId, ProfileId, RenderResult, SettingsOverride, SourceImage,
} from '../engine/types';
import { useSource } from './useSource';
import './historical-image.css';

interface HistoricalImageProps {
  src: string | File;
  alt: string;
  profile: ProfileId;
  width: number;
  settings?: SettingsOverride;
  // Temaets flade billedet vises på: raised (standard), ground, sunken eller inverse (indsat tryk på mørk flade).
  background?: Background;
  revealOriginal?: 'hover' | 'none';
  aspectRatio?: number;
  method?: MethodId;
  gradientPath?: GradientPath;
  cache?: RendererCache;
  showNotice?: boolean;
  showScaleNotice?: boolean;
  onPaint?: (error?: boolean) => void;
  onRender?: (result?: RenderResult) => void;
}

function useFrameValue<T>(value: T): T {
  const [frameValue, setFrameValue] = useState(value);
  const latest = useRef(value);
  const frame = useRef<number>();
  useLayoutEffect(() => {
    latest.current = value;
    if (frame.current === undefined && value !== frameValue) {
      frame.current = requestAnimationFrame(() => {
        frame.current = undefined;
        setFrameValue(latest.current);
      });
    }
  }, [value, frameValue]);
  useLayoutEffect(() => () => {
    if (frame.current !== undefined) cancelAnimationFrame(frame.current);
    frame.current = undefined;
  }, []);
  return frameValue;
}

function useDevicePixelRatio(): number {
  const [dpr, setDpr] = useState(() => window.devicePixelRatio || 1);
  useEffect(() => {
    const query = window.matchMedia(`(resolution: ${dpr}dppx)`);
    const update = () => setDpr(window.devicePixelRatio || 1);
    query.addEventListener('change', update);
    window.addEventListener('resize', update);
    update();
    return () => {
      query.removeEventListener('change', update);
      window.removeEventListener('resize', update);
    };
  }, [dpr]);
  return dpr;
}

const ignoreGl = () => () => {};
const noGlGeneration = () => 0;

function useCanvasResult(
  source: SourceImage | undefined, id: MethodId, settings: LabSettings, width: number, dpr: number, cache: RendererCache,
) {
  const method = getMethod(id);
  const automatic = method.kind === 'canvas' && !settings.forceCpu;
  useSyncExternalStore(automatic ? subscribeToGl : ignoreGl, automatic ? glGeneration : noGlGeneration);
  const key = source && method.kind === 'canvas' && method.available
    ? renderKey(source, method, settings, width, dpr) : undefined;
  const [state, setState] = useState<{ key: string; result?: RenderResult; error?: string }>();
  const request = useRef({ source, settings, width, dpr });
  useLayoutEffect(() => {
    request.current = { source, settings, width, dpr };
  }, [source, settings, width, dpr]);
  useEffect(() => {
    const input = request.current;
    if (!key || !input.source) return;
    let active = true;
    cache.render(input.source, method, input.settings, input.width, input.dpr).then(
      result => { if (active) setState({ key, result }); },
      error => { if (active) setState({ key, error: (error as Error).message }); },
    );
    return () => { active = false; };
  }, [cache, key, method]);
  return state?.key === key ? state : undefined;
}

/** Gradientkortets korn i filtret: styrke (lysheds-udsving) og feTurbulence-frekvens i filtrets egne enheder. */
interface FilterGrain { amount: number; frequency: number }

function FilterDefinition({ id, tables, opacity, grain }: {
  id: string; tables: string[]; opacity?: number; grain?: FilterGrain;
}) {
  return (
    <defs>
      <filter id={id} colorInterpolationFilters="sRGB" x="0%" y="0%" width="100%" height="100%">
        <feColorMatrix type="matrix" values={LUMA_MATRIX} result="luma" />
        {grain && (
          // Korn på lysheden før paletten (som i engine/gradient-grain.ts): luma + styrke·(2n − 1).
          // Til sidst »in« kildens alfa, så gennemsigtige områder forbliver gennemsigtige.
          <>
            <feTurbulence type="fractalNoise" baseFrequency={grain.frequency} numOctaves={2} seed={7} result="noise" />
            <feColorMatrix in="noise" type="matrix" result="grain"
              values="1 0 0 0 0  1 0 0 0 0  1 0 0 0 0  0 0 0 0 1" />
            <feComposite in="luma" in2="grain" operator="arithmetic" k1={0} k2={1} k3={2 * grain.amount} k4={-grain.amount} />
            <feComposite in2="SourceAlpha" operator="in" />
          </>
        )}
        <feComponentTransfer>
          <feFuncR type="table" tableValues={tables[0]} />
          <feFuncG type="table" tableValues={tables[1]} />
          <feFuncB type="table" tableValues={tables[2]} />
        </feComponentTransfer>
        {opacity !== undefined && <feComponentTransfer><feFuncA type="linear" slope={opacity} /></feComponentTransfer>}
      </filter>
    </defs>
  );
}

function CanvasView({ result, alt, onPaint }: { result: RenderResult; alt: string; onPaint?: () => void }) {
  const ref = useRef<HTMLCanvasElement>(null);
  const notify = useRef(onPaint);
  useLayoutEffect(() => { notify.current = onPaint; }, [onPaint]);
  useLayoutEffect(() => {
    const ctx = ref.current?.getContext('2d');
    if (!ctx) return;
    ctx.clearRect(0, 0, result.canvas.width, result.canvas.height);
    ctx.drawImage(result.canvas, 0, 0);
    notify.current?.();
  }, [result]);
  return <canvas ref={ref} width={result.canvas.width} height={result.canvas.height}
    data-render-backend={result.canvas.renderBackend} role="img" aria-label={alt} />;
}

export function HistoricalImage({
  src, alt, profile, width, settings: override, background, revealOriginal = 'hover', aspectRatio,
  method: methodOverride, gradientPath = 'css', cache = renderCache, showNotice = true,
  showScaleNotice = false, onPaint, onRender,
}: HistoricalImageProps) {
  const profileConfig = profiles[profile];
  const method = getMethod(methodOverride ?? profileConfig.method);
  // background (temaets flade, standard raised) har forrang for settings.global.background.
  const merged = useMemo(
    () => mergeSettings(
      background ? { ...override, global: { ...override?.global, background } } : override,
      mergeSettings(profileConfig.settings),
    ),
    [override, profileConfig, background],
  );
  const settings = useFrameValue(merged);
  const { source, error } = useSource(src);
  const dpr = useDevicePixelRatio();
  const rendered = useCanvasResult(source, method.id, settings, width, dpr, cache);
  const upscaled = showScaleNotice && source && pixelWidth(width, dpr) > source.width;
  const ratio = aspectRatio ?? (source ? source.width / source.height : 1);
  const [hovered, setHovered] = useState(false);
  const [focused, setFocused] = useState(false);
  const [toggle, setToggle] = useState<boolean>();
  const [readyKey, setReadyKey] = useState('');
  const [failedKey, setFailedKey] = useState('');
  const isGradient = method.id === 'gradient';
  const isCss = method.id === 'css';
  const isInline = isGradient && gradientPath === 'svg';
  const instance = useId().replace(/[^\w-]/g, '_');
  const tables = useMemo(() => {
    const lut = isGradient ? gradientLut(settings) : isCss ? cssToneLut(settings.global) : undefined;
    return lut ? [0, 1, 2].map(channel => toTableValues(lut, channel)) : undefined;
  }, [settings, isGradient, isCss]);
  // Korn kun i gradientkortet. Inline-SVG'ens enheder er kildens pixels, så frekvensen omregnes fra CSS-px.
  const grain = isGradient && settings.methods.gradient.grain > 0 ? {
    amount: grainAmount(settings.methods.gradient),
    frequency: grainFrequency(settings.methods.gradient) * (isInline && source ? width / source.width : 1),
  } : undefined;
  const filterId = `historisk-${instance}-${stableHash([tables, settings.global.opacity, grain])}`;
  const contentKey = source ? `${source.url}|${method.id}|${isInline}` : '';

  const imageFailed = !!contentKey && failedKey === contentKey;
  const failure = error ?? rendered?.error ?? (imageFailed ? 'Billedet kunne ikke vises i denne tilstand.' : undefined);
  const interactive = revealOriginal === 'hover' && !!source && !failure;
  const reveal = interactive && (toggle ?? (hovered || focused));
  useEffect(() => { if (failure) onPaint?.(true); }, [failure, onPaint]);
  useEffect(() => { onRender?.(rendered?.result); }, [rendered?.result, onRender]);

  function markReady() {
    setReadyKey(contentKey);
    onPaint?.();
  }

  const style: CSSProperties = { ...backgroundCss(settings.global), width, aspectRatio: ratio };
  const filter = isCss
    ? `${tables ? `url(#${filterId}) ` : ''}${cssFilterString(settings.methods.css)}`
    : isGradient && !isInline ? `url(#${filterId})` : undefined;

  return (
    <>
      <div
        className="historical-image"
        style={style}
        data-surface={settings.global.background}
        data-reveal={reveal}
        tabIndex={interactive ? 0 : undefined}
        role={interactive ? 'button' : undefined}
        aria-label={interactive ? `${alt}. Skift mellem original og resultat` : undefined}
        aria-pressed={interactive ? reveal : undefined}
        onPointerEnter={interactive ? event => {
          if (event.pointerType === 'mouse') setHovered(true);
        } : undefined}
        onPointerLeave={() => { setHovered(false); }}
        onFocus={interactive ? event => { setFocused(event.currentTarget.matches(':focus-visible')); } : undefined}
        onBlur={() => { setFocused(false); setToggle(undefined); }}
        onClick={interactive ? event => {
          // Musen bruger hover. Berøring og syntetiske klik skifter visning.
          const pointer = (event.nativeEvent as PointerEvent).pointerType;
          if (pointer === 'mouse' || (!pointer && hovered && event.detail > 0)) return;
          if (pointer === 'touch' || pointer === 'pen' || event.detail > 0) {
            setHovered(false);
            setFocused(false);
            setToggle(!toggle);
          } else setToggle(!reveal);
        } : undefined}
        onKeyDown={interactive ? event => {
          if (event.key !== ' ' && event.key !== 'Enter') return;
          event.preventDefault();
          if (!event.repeat) setToggle(!reveal);
        } : undefined}
      >
        {failure
          ? <span className="image-placeholder" role="status">{error ? `${alt} · fil mangler eller kan ikke åbnes` : failure}</span>
          : (!source || (method.kind === 'canvas' ? !rendered?.result : readyKey !== contentKey))
            && <span className="image-placeholder" role="status">Indlæser {alt}…</span>}
        {source && !failure && (
          <>
            {tables && !isInline && (
              <svg width="0" height="0" className="image-filter-def" aria-hidden="true">
                <FilterDefinition id={filterId} tables={tables} opacity={isGradient ? settings.global.opacity : undefined} grain={grain} />
              </svg>
            )}
            <div className="image-layer image-processed" style={{
              mixBlendMode: method.id === 'original' ? 'normal' : effectiveBlend(settings.global),
            }}>
              {method.kind === 'canvas' && rendered?.result && (
                <CanvasView result={rendered.result} alt={alt} onPaint={markReady} />
              )}
              {isInline && tables && (
                <svg viewBox={`0 0 ${source.width} ${source.height}`} role="img" aria-label={alt}>
                  <FilterDefinition id={filterId} tables={tables} opacity={settings.global.opacity} grain={grain} />
                  <image
                    key={contentKey}
                    href={source.url} width={source.width} height={source.height}
                    filter={`url(#${filterId})`} onLoad={markReady} onError={() => setFailedKey(contentKey)}
                  />
                </svg>
              )}
              {method.kind === 'dom' && !isInline && (
                <img
                  key={contentKey} src={source.url} alt={alt} draggable={false} onLoad={markReady}
                  onError={() => setFailedKey(contentKey)}
                  style={{ filter, opacity: isCss ? settings.global.opacity : undefined }}
                />
              )}
            </div>
            {interactive && (
              <>
                <div className="image-layer image-original" aria-hidden="true">
                  <img src={source.url} alt="" draggable={false} />
                </div>
                {reveal && <span className="image-original-label" aria-hidden="true">Original</span>}
              </>
            )}
          </>
        )}
      </div>
      {upscaled && <small className="image-notice">Opskaleret — kilden er kun {source.width} px bred</small>}
      {showNotice && source?.pixelError && !failure && <small className="image-notice" role="status">{source.pixelError}</small>}
    </>
  );
}
