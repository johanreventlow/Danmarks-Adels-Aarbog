import { useLayoutEffect, useRef, useState } from 'react';
import type { CSSProperties, PointerEvent } from 'react';
import { HistoricalImage } from '../components/HistoricalImage';
import { exportPng } from '../engine/export';
import { getMethod, methods } from '../engine/registry';
import type { ExportMode, GradientPath, LabSettings, MethodId, RenderResult, SourceImage } from '../engine/types';
import { sampleUrl, samples } from '../samples';
import { MethodSelect } from './controls';
import { download } from './files';
import { HeraldicLegend } from './HeraldicLegend';
import { MethodFilter, useHiddenMethods } from './MethodFilter';
import type { LabImage } from './ImagePicker';

export interface ViewProps {
  image: LabImage;
  settings: LabSettings;
  disabled: boolean;
  gradientPath: GradientPath;
  method: MethodId;
}

export function ResultImage({ image, settings, disabled, gradientPath, method, width, reveal = true, showScaleNotice, onRender }: ViewProps & {
  width: number; reveal?: boolean; showScaleNotice?: boolean; onRender?: (result?: RenderResult) => void;
}) {
  return (
    <HistoricalImage src={image.src} alt={image.title} aspectRatio={image.aspectRatio}
      profile="monochrome" method={disabled ? 'original' : method} width={width}
      settings={settings} gradientPath={gradientPath}
      revealOriginal={reveal && !disabled ? 'hover' : 'none'} showNotice={false}
      showScaleNotice={showScaleNotice} onRender={onRender} />
  );
}

function CompareWidth({ width, onChange }: { width: number; onChange: (width: number) => void }) {
  return (
    <label className="field">Kortbredde
      <select value={width} onChange={event => onChange(Number(event.currentTarget.value))}>
        {[128, 256, 384].map(size => <option key={size} value={size}>{size} px</option>)}
      </select>
    </label>
  );
}

function MethodCard({ method, width, source, mode, onZoom, ...view }: Omit<ViewProps, 'method'> & {
  method: MethodId; width: number; source?: SourceImage; mode: ExportMode; onZoom: (id: MethodId, trigger: HTMLButtonElement) => void;
}) {
  const descriptor = getMethod(method);
  const [render, setRender] = useState<RenderResult>();
  const [status, setStatus] = useState('');
  const [exporting, setExporting] = useState(false);
  const actual = view.disabled ? getMethod('original') : descriptor;
  return (
    <article className="method-card" aria-label={`Metode ${descriptor.letter}: ${descriptor.title}`}>
      <h3><span>{descriptor.letter}</span>{descriptor.title}</h3>
      <p className="method-description">{descriptor.description}</p>
      {descriptor.available ? (
        <>
          <div className="card-result">
            <ResultImage {...view} method={method} width={width} showScaleNotice onRender={setRender} />
          </div>
          <div className="card-meta">
            <p>{actual.kind === 'dom' ? 'Live i browseren'
              : !render ? 'Beregner…'
                : `${render.canvas.renderBackend} · ${render.timeMs.toLocaleString('da-DK', { maximumFractionDigits: 1 })} ms`}</p>
            <div className="button-row">
              <button type="button" onClick={event => onZoom(method, event.currentTarget)}>Forstør</button>
              <button type="button" className="primary" disabled={!source || !!source.pixelError || exporting}
                onClick={async () => {
                  if (!source) return;
                  setExporting(true);
                  setStatus('');
                  try {
                    const blob = await exportPng(source, actual, view.settings, width, mode);
                    const name = view.image.filename.replace(/\.[^.]+$/, '');
                    download(blob, `${name}-${actual.id}-${width}px.png`);
                  } catch (error) {
                    setStatus((error as Error).message);
                  } finally {
                    setExporting(false);
                  }
                }}>{exporting ? 'Danner PNG…' : 'Eksportér PNG'}</button>
            </div>
            {status && <p className="status" role="status">{status}</p>}
            {method === 'heraldic' && !view.disabled && <HeraldicLegend settings={view.settings} />}
          </div>
        </>
      ) : <p className="method-pending">Kommer i næste skive</p>}
    </article>
  );
}

export function Compare({ width, onWidth, source, onZoom, ...props }: Omit<ViewProps, 'method'> & {
  width: number; onWidth: (width: number) => void; source?: SourceImage; onZoom: (id: MethodId, trigger: HTMLButtonElement) => void;
}) {
  const [mode, setMode] = useState<ExportMode>('shown');
  const filter = useHiddenMethods();
  return (
    <>
      <div className="view-tools">
        <CompareWidth width={width} onChange={onWidth} />
        <label className="field">PNG-baggrund
          <select value={mode} onChange={event => setMode(event.currentTarget.value as ExportMode)}>
            <option value="shown">Som vist</option>
            <option value="transparent">Transparent</option>
          </select>
        </label>
        <MethodFilter {...filter} />
      </div>
      {filter.hidden.length === methods.length && <p className="method-pending">Alle metoder er fravalgt.</p>}
      <div className="compare-scroll">
        <div className="method-grid" style={{ '--comparison-width': `${width + 26}px` } as CSSProperties}>
          {methods.filter(method => !filter.hidden.includes(method.id)).map(method => (
            <MethodCard key={`${props.image.id}|${method.id}`} {...props} method={method.id} width={width}
              source={source} mode={mode} onZoom={onZoom} />
          ))}
        </div>
      </div>
    </>
  );
}

function useMeasuredWidth(fallback: number) {
  const ref = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(fallback);
  useLayoutEffect(() => {
    const node = ref.current;
    if (!node) return;
    function measure() {
      if (node) setWidth(Math.max(1, node.clientWidth));
    }
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  return { ref, width };
}

export function BeforeAfter({ onMethod, ...props }: ViewProps & { onMethod: (id: MethodId) => void }) {
  const [position, setPosition] = useState(50);
  const { ref, width } = useMeasuredWidth(640);
  const update = (event: PointerEvent<HTMLDivElement>) => {
    const bounds = event.currentTarget.getBoundingClientRect();
    setPosition(Math.round(Math.min(100, Math.max(0, (event.clientX - bounds.left) / bounds.width * 100))));
  };
  return (
    <>
      <div className="view-tools"><MethodSelect method={props.method} onChange={onMethod} /></div>
      <div className="split-controls">
        <span>Original</span>
        <input type="range" min="0" max="100" value={position} aria-label="Skillelinje mellem original og resultat"
          onChange={event => setPosition(event.currentTarget.valueAsNumber)} />
        <span>Resultat</span>
      </div>
      <div className="split-image" ref={ref} style={{ '--split': `${position}%` } as CSSProperties}
        onPointerDown={event => {
          if (event.button !== 0) return;
          event.currentTarget.setPointerCapture(event.pointerId);
          update(event);
        }}
        onPointerMove={event => { if (event.currentTarget.hasPointerCapture(event.pointerId)) update(event); }}>
        <ResultImage {...props} width={width} reveal={false} />
        <div className="split-overlay" aria-hidden="true">
          <ResultImage {...props} method="original" width={width} reveal={false} />
        </div>
        <div className="split-line" aria-hidden="true" />
      </div>
    </>
  );
}

export function Sizes({ onMethod, ...props }: ViewProps & { onMethod: (id: MethodId) => void }) {
  return (
    <>
      <div className="view-tools"><MethodSelect method={props.method} onChange={onMethod} /></div>
      <div className="size-strip" tabIndex={0} aria-label="Billeder i fem bredder">
        {[64, 128, 256, 512, 1024].map(width => (
          <figure key={width}>
            <figcaption>{width} px</figcaption>
            <ResultImage {...props} width={width} showScaleNotice />
          </figure>
        ))}
      </div>
    </>
  );
}

export function Zoom({ onClose, returnFocus, ...props }: ViewProps & { onClose: () => void; returnFocus: HTMLButtonElement }) {
  const ref = useRef<HTMLDialogElement>(null);
  const closeButton = useRef<HTMLButtonElement>(null);
  const title = getMethod(props.disabled ? 'original' : props.method).title;
  const ratio = props.image.aspectRatio ?? 1;
  const [width, setWidth] = useState(() => zoomWidth(ratio));
  useLayoutEffect(() => {
    const dialog = ref.current;
    dialog?.showModal();
    closeButton.current?.focus();
    return () => {
      dialog?.close();
      returnFocus.focus();
    };
  }, [returnFocus]);
  useLayoutEffect(() => {
    const resize = () => setWidth(zoomWidth(ratio));
    window.addEventListener('resize', resize);
    resize();
    return () => window.removeEventListener('resize', resize);
  }, [ratio]);
  return (
    <dialog ref={ref} className="zoom-dialog" aria-label={`Forstørret ${title.toLowerCase()}`}
      onCancel={event => { event.preventDefault(); onClose(); }}>
      <div className="dialog-heading">
        <h2>{title}</h2><button type="button" onClick={onClose} ref={closeButton}>Luk</button>
      </div>
      <ResultImage {...props} width={width} />
    </dialog>
  );
}

function zoomWidth(ratio: number): number {
  return Math.max(1, Math.floor(Math.min(1100, window.innerWidth - 68, (window.innerHeight - 130) * ratio)));
}

function ReferenceImage({ file, alt }: { file: string; alt: string }) {
  const [missing, setMissing] = useState(false);
  return missing
    ? <p className="reference-missing">{alt} · fil mangler</p>
    : <img src={sampleUrl(file)} alt={alt} onError={() => setMissing(true)} />;
}

export function References() {
  const images = ['reventlow', 'reventlow-sepia'].map(id => samples.find(sample => sample.id === id));
  return (
    <div className="reference-view">
      <div className="reference-images">
        {images.map((sample, i) => sample && (
          <figure key={sample.id}>
            <ReferenceImage file={sample.file} alt={sample.title} />
            <figcaption><strong>{i === 0 ? 'Original' : 'AI-reference'}</strong><br />{sample.note}</figcaption>
          </figure>
        ))}
      </div>
      <h3>Prompten bag AI-referencen</h3>
      <blockquote>
        Konvertér våbenet til gråtoner og gen-farv det som en duotone/gradient map fra mørk til lys: skygger → blæk #221f1a, mørke mellemtoner → #6f675b, lyse mellemtoner → #9a8f78 og #cabfa9 (evt. guld #b9a06a som varm mellemtone), højlys → papir #fbf8f1; render med mix-blend-mode: multiply på papirbaggrunden, så det ligner en bogtrykt gravering frem for et farvefoto.
      </blockquote>
      <p>Referencen viser det ønskede udtryk. Den skal ikke reproduceres pixel for pixel.</p>
    </div>
  );
}
