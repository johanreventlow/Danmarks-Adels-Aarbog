import { useEffect, useRef, useState } from 'react';
import type { CSSProperties } from 'react';
import { loadExtraSamples, PREFERRED_DEFAULT_ID } from '../samples';
import { useSource } from '../components/useSource';
import { SURFACE_NAMES, SURFACES, surfaceHex } from '../engine/theme';
import { mergeSettings } from '../engine/settings-io';
import type { GradientPath, LabSettings, MethodId } from '../engine/types';
import { Benchmark } from './Benchmark';
import { Parameters } from './controls';
import { ImagePicker, testImages, toLabImage, uploadedImage } from './ImagePicker';
import type { LabImage } from './ImagePicker';
import { PresetPanel } from './PresetPanel';
import { BeforeAfter, Compare, References, Sizes, Zoom } from './views';

const tabs = [
  ['compare', 'Sammenlign'], ['split', 'Før/efter'], ['sizes', 'Størrelser'],
  ['performance', 'Ydeevne'], ['reference', 'Om/reference'],
] as const;
type Tab = typeof tabs[number][0];


export function App() {
  const [settings, setSettings] = useState<LabSettings>(() => mergeSettings());
  const [selected, setSelected] = useState(testImages[0].id);
  const [uploads, setUploads] = useState<LabImage[]>([]);
  const [uploadError, setUploadError] = useState('');
  const [globalOff, setGlobalOff] = useState(false);
  const [method, setMethod] = useState<MethodId>('gradient');
  const [gradientPath, setGradientPath] = useState<GradientPath>('css');
  const [tab, setTab] = useState<Tab>('compare');
  const [width, setWidth] = useState(256);
  const [zoom, setZoom] = useState<{ method: MethodId; trigger: HTMLButtonElement }>();
  const tabsRef = useRef<HTMLDivElement>(null);
  const uploadBatch = useRef(0);
  const [extra, setExtra] = useState<LabImage[]>([]);
  const userPicked = useRef(false);

  // Lokale, gitignorerede testbilleder (web-appens billeder og projektejerens egne), hvis de findes.
  useEffect(() => {
    let alive = true;
    void loadExtraSamples().then(list => {
      if (!alive) return;
      const loaded = list.map(toLabImage);
      setExtra(loaded);
      if (!userPicked.current && loaded.some(image => image.id === PREFERRED_DEFAULT_ID)) setSelected(PREFERRED_DEFAULT_ID);
    });
    return () => { alive = false; };
  }, []);

  const images = [...extra, ...testImages, ...uploads];
  const selection = images.find(image => image.id === selected) ?? testImages[0];
  const { source } = useSource(selection.src, tab === 'compare' || tab === 'split' || tab === 'sizes');
  const image = source ? { ...selection, aspectRatio: source.width / source.height } : selection;
  const view = { image, settings, method, gradientPath, disabled: globalOff };

  async function upload(files: File[]) {
    if (!files.length) return;
    const batch = ++uploadBatch.current;
    setUploadError('');
    const results = await Promise.allSettled(files.map(uploadedImage));
    const valid = results.flatMap(result => result.status === 'fulfilled' ? [result.value] : []);
    if (valid.length) {
      setUploads(previous => [...previous, ...valid]);
      if (batch === uploadBatch.current) setSelected(valid[0].id);
    }
    const failed = files.filter((_, i) => results[i].status === 'rejected');
    if (failed.length && batch === uploadBatch.current) {
      setUploadError(`Kunne ikke åbne ${failed.map(file => file.name).join(', ')} som billede.`);
    }
  }

  return (
    <div className="app">
      <header className="app-header">
        <h1>Historisk billedlaboratorium</h1>
        <label className="filter-toggle">
          <input type="checkbox" role="switch" checked={globalOff} onChange={event => setGlobalOff(event.currentTarget.checked)} />
          Slå alle filtre fra
        </label>
      </header>
      <div className="lab-layout">
        <aside className="sidebar" aria-label="Kontrolpanel">
          <ImagePicker images={images} selected={selected}
            onSelect={id => { userPicked.current = true; setSelected(id); }} onUpload={files => void upload(files)}
            onRemove={id => {
              setUploads(previous => previous.filter(image => image.id !== id));
              if (selected === id) setSelected(testImages[0].id);
            }} />
          {uploadError && <p className="error" role="alert">{uploadError}</p>}
          <PresetPanel settings={settings} method={method} onApply={(value, id) => {
            setSettings(value);
            setMethod(id);
          }} onImport={setSettings} />
          <Parameters settings={settings} onChange={setSettings} method={method} onMethod={setMethod}
            gradientPath={gradientPath} onPath={setGradientPath} source={source} />
        </aside>

        {/* Fladen vises i billedfelterne (lab.css: .card-result, .split-image, .size-strip), ikke bag fanerne,
            så mørk flade ikke gør laboratoriets egen tekst ulæselig. */}
        <main className="work-area" data-surface={settings.global.background}
          style={{ '--lab-surface': surfaceHex(settings.global.background) } as CSSProperties}>
          <div className="work-header">
            <div className="tabs" role="tablist" aria-label="Visninger" ref={tabsRef}>
              {tabs.map(([id, title], index) => (
                <button key={id} type="button" role="tab" id={`tab-${id}`} aria-controls={`panel-${id}`}
                  aria-selected={tab === id} tabIndex={tab === id ? 0 : -1} onClick={() => setTab(id)}
                  onKeyDown={event => {
                    const positions: Record<string, number> = {
                      ArrowRight: (index + 1) % tabs.length, ArrowLeft: (index + tabs.length - 1) % tabs.length,
                      Home: 0, End: tabs.length - 1,
                    };
                    const next = positions[event.key];
                    if (next === undefined) return;
                    event.preventDefault();
                    setTab(tabs[next][0]);
                    tabsRef.current?.querySelectorAll('button')[next]?.focus();
                  }}>{title}</button>
              ))}
            </div>
            <fieldset className="background-options">
              <legend>Flade</legend>
              <div className="segments">
                {SURFACES.map(id => (
                  <label key={id}>
                    <input type="radio" name="baggrund" checked={settings.global.background === id}
                      onChange={() => setSettings(previous => ({ ...previous, global: { ...previous.global, background: id } }))} />
                    <span>{SURFACE_NAMES[id]}</span>
                  </label>
                ))}
              </div>
            </fieldset>
          </div>

          {source?.pixelError && <p className="error cors-error" role="status">{source.pixelError}</p>}
          {tabs.map(([id]) => (
            <section key={id} id={`panel-${id}`} role="tabpanel" aria-labelledby={`tab-${id}`} hidden={tab !== id}
              className="work-panel">
              {tab === id && id === 'compare' && <Compare {...view} width={width} onWidth={setWidth} source={source}
                onZoom={(method, trigger) => setZoom({ method, trigger })} />}
              {tab === id && id === 'split' && <BeforeAfter {...view} onMethod={setMethod} />}
              {tab === id && id === 'sizes' && <Sizes {...view} onMethod={setMethod} />}
              {tab === id && id === 'performance' && <Benchmark method={method} onMethod={setMethod} disabled={globalOff}
                settings={settings} gradientPath={gradientPath} />}
              {tab === id && id === 'reference' && <References />}
            </section>
          ))}
        </main>
      </div>
      {zoom && <Zoom {...view} method={zoom.method} returnFocus={zoom.trigger} onClose={() => setZoom(undefined)} />}
    </div>
  );
}
