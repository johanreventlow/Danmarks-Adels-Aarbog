import { useCallback, useLayoutEffect, useRef, useState } from 'react';
import { HistoricalImage } from '../components/HistoricalImage';
import { RendererCache } from '../engine/cache';
import { memoryEstimate, synchronize } from '../engine/perf';
import { getMethod } from '../engine/registry';
import type { GradientPath, LabSettings, MethodId, RenderBackend } from '../engine/types';
import { MethodSelect } from './controls';
import { testImages } from './ImagePicker';

type Phase = 'forced' | 'lazy';

interface Run {
  id: number;
  phase: Phase;
  method: MethodId;
  requestedMethod: MethodId;
  count: number;
  width: number;
  settings: LabSettings;
  gradientPath: GradientPath;
}

interface Measurement {
  indlæsning: string;
  tidMs: number;
  billeder: number;
  renderstier: Partial<Record<RenderBackend, number>>;
  filfejl: number;
  cachetræf: number;
  cacheopslagUdenTræf: number;
  cacheposter: number;
  cacheBytes: number;
  hukommelseBytes: number;
  hukommelseskilde: string;
}

const modes: Record<Phase, string> = { forced: 'Alle tvunget', lazy: 'Doven indlæsning' };
const format = new Intl.NumberFormat('da-DK', { maximumFractionDigits: 1 });

function BenchmarkGrid({ run, onMeasured }: { run: Run; onMeasured: (run: Run, row: Measurement) => void }) {
  const { count, method, width, phase, settings, gradientPath } = run;
  const [cache] = useState(() => new RendererCache());
  const [start] = useState(() => performance.now());
  const [initial, setInitial] = useState<number[]>();
  const [visible, setVisible] = useState<Set<number>>(() => new Set());
  const [ready, setReady] = useState<Map<number, boolean>>(() => new Map());
  const container = useRef<HTMLDivElement>(null);
  const reported = useRef(false);

  useLayoutEffect(() => {
    const node = container.current;
    if (!node) return;
    const items = Array.from(node.querySelectorAll<HTMLElement>('[data-index]'));
    if (phase === 'forced' || typeof IntersectionObserver === 'undefined') {
      const indexes = Array.from({ length: count }, (_, i) => i);
      setInitial(indexes);
      setVisible(new Set(indexes));
      return;
    }
    const observer = new IntersectionObserver(entries => {
      const indexes = entries.filter(entry => entry.isIntersecting).map(entry => Number((entry.target as HTMLElement).dataset.index));
      if (!indexes.length) return;
      setInitial(previous => previous ?? indexes);
      setVisible(previous => new Set([...previous, ...indexes]));
      for (const index of indexes) observer.unobserve(items[index]);
    }, { root: node, rootMargin: '160px' });
    items.forEach(item => observer.observe(item));
    return () => observer.disconnect();
  }, [count, phase]);

  useLayoutEffect(() => {
    const node = container.current;
    if (!node || !initial || reported.current || !initial.every(index => ready.has(index))) return;
    let active = true;
    const targets = new Set(initial.map(String));
    void synchronize(node, image => targets.has(image.closest<HTMLElement>('[data-index]')?.dataset.index ?? '')).then(() => {
      if (!active || reported.current) return;
      reported.current = true;
      const stats = cache.stats();
      const memory = memoryEstimate(cache);
      const renderstier: Measurement['renderstier'] = {};
      for (const canvas of node.querySelectorAll<HTMLCanvasElement>('canvas[data-render-backend]')) {
        const index = canvas.closest<HTMLElement>('[data-index]')?.dataset.index;
        const backend = canvas.dataset.renderBackend as RenderBackend;
        if (index && targets.has(index)) renderstier[backend] = (renderstier[backend] ?? 0) + 1;
      }
      onMeasured(run, {
        indlæsning: modes[phase], tidMs: Math.round((performance.now() - start) * 10) / 10,
        renderstier, billeder: initial.length, filfejl: initial.filter(index => ready.get(index)).length,
        cachetræf: stats.hits, cacheopslagUdenTræf: stats.misses, cacheposter: stats.entries,
        cacheBytes: stats.bytes, hukommelseBytes: memory.bytes, hukommelseskilde: memory.source,
      });
    });
    return () => { active = false; };
  }, [cache, initial, onMeasured, phase, ready, run, start]);

  return (
    <>
      <p className="benchmark-progress" role="status">{modes[phase]} · {ready.size} af {count} billeder klar</p>
      <div className="benchmark-grid" ref={container} tabIndex={0} aria-label="Billeder i målingen">
        {Array.from({ length: count }, (_, index) => {
          const image = testImages[index % testImages.length];
          return (
            <div key={index} data-index={index} className="benchmark-cell"
              style={{ width, aspectRatio: image?.aspectRatio ?? 1 }}>
              {image && visible.has(index) && (
                <HistoricalImage src={image.src} alt={image.title} aspectRatio={image.aspectRatio}
                  width={width} profile="monochrome" method={method} settings={settings} gradientPath={gradientPath}
                  cache={cache} revealOriginal={method === 'original' ? 'none' : 'hover'} showNotice={false}
                  onPaint={error => setReady(previous => {
                    if (previous.has(index)) return previous;
                    return new Map(previous).set(index, !!error);
                  })} />
              )}
            </div>
          );
        })}
      </div>
    </>
  );
}

export function Benchmark({ method, onMethod, disabled, settings, gradientPath }: {
  method: MethodId; onMethod: (method: MethodId) => void; disabled: boolean;
  settings: LabSettings; gradientPath: GradientPath;
}) {
  const [count, setCount] = useState(20);
  const [width, setWidth] = useState(128);
  const [run, setRun] = useState<Run>();
  const [results, setResults] = useState<Measurement[]>([]);
  const [copyStatus, setCopyStatus] = useState('');
  const [showJson, setShowJson] = useState(false);
  const runId = useRef(0);

  const onMeasured = useCallback((completed: Run, row: Measurement) => {
    if (completed.id !== runId.current) return;
    setResults(previous => [...previous, row]);
    if (completed.phase === 'forced') setRun({ ...completed, phase: 'lazy' });
  }, []);

  useLayoutEffect(() => {
    if (!run) return;
    const effective = disabled ? 'original' : run.requestedMethod;
    if (run.method === effective) return;
    setResults([]);
    setRun({ ...run, id: ++runId.current, phase: 'forced', method: effective });
  }, [disabled, run]);

  const running = run !== undefined && results.length < 2;
  const json = JSON.stringify({ metode: run?.method, antal: run?.count, breddePx: run?.width, tvungetCPU: run?.settings.forceCpu, målinger: results }, null, 2);
  return (
    <>
      <div className="view-tools">
        <MethodSelect method={method} onChange={onMethod} />
        <label className="field">Antal billeder
          <select value={count} onChange={event => setCount(Number(event.currentTarget.value))}>
            <option>20</option><option>100</option>
          </select>
        </label>
        <label className="field">Bredde
          <select value={width} onChange={event => setWidth(Number(event.currentTarget.value))}>
            {[64, 128, 256, 384].map(size => <option key={size} value={size}>{size} px</option>)}
          </select>
        </label>
        <button type="button" className="primary" disabled={running || testImages.length === 0} onClick={() => {
          setResults([]);
          setCopyStatus('');
          setShowJson(false);
          setRun({
            id: ++runId.current, phase: 'forced', count, width, settings, gradientPath, requestedMethod: method,
            method: disabled ? 'original' : method,
          });
        }}>Mål ydeevne</button>
      </div>
      <p className="benchmark-info">Måler fra gitteret oprettes, til billederne er indlæst, og browseren har opdateret visningen. Doven indlæsning måler første gruppe nær visningsområdet.</p>
      {results.length > 0 && (
        <>
          <div className="table-scroll">
            <table>
              <caption>{run && getMethod(run.method).title} · {run?.count} billeder · {run?.width} px</caption>
              <thead><tr>
                <th scope="col">Indlæsning</th><th scope="col">Tid</th><th scope="col">Billeder</th>
                <th scope="col">Rendersti</th><th scope="col">Filfejl</th><th scope="col">Cache træf / uden træf</th>
                <th scope="col">Cache</th><th scope="col">Hukommelsesestimat</th>
              </tr></thead>
              <tbody>
                {results.map(row => (
                  <tr key={row.indlæsning}>
                    <th scope="row">{row.indlæsning}</th><td>{format.format(row.tidMs)} ms</td><td>{row.billeder}</td>
                    <td>{Object.entries(row.renderstier).map(([backend, count]) => `${backend} (${count})`).join(', ') || 'DOM'}</td>
                    <td>{row.filfejl}</td><td>{row.cachetræf} / {row.cacheopslagUdenTræf}</td>
                    <td>{row.cacheposter} · {format.format(row.cacheBytes / 1024 ** 2)} MiB</td>
                    <td>{format.format(row.hukommelseBytes / 1024 ** 2)} MiB ({row.hukommelseskilde})</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="button-row benchmark-copy">
            <button type="button" onClick={async () => {
              try {
                await navigator.clipboard.writeText(json);
                setCopyStatus('Resultaterne er kopieret.');
              } catch {
                setShowJson(true);
                setCopyStatus('Markér og kopiér resultatet fra tekstfeltet.');
              }
            }}>Kopiér resultater som JSON</button>
            {copyStatus && <span role="status">{copyStatus}</span>}
          </div>
          {showJson && <textarea aria-label="Resultater som JSON" readOnly value={json} rows={8} onFocus={event => event.currentTarget.select()} />}
        </>
      )}
      {run && <BenchmarkGrid key={`${run.id}-${run.phase}`} run={run} onMeasured={onMeasured} />}
    </>
  );
}
