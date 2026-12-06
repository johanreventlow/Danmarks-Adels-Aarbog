import { useState } from 'react';
import { presets } from '../engine/presets';
import { availableMethods, getMethod } from '../engine/registry';
import { mergeSettings, parseSettings, parseSettingsWithWarnings, serializeSettings } from '../engine/settings-io';
import type { LabSettings, MethodId } from '../engine/types';
import { download } from './files';

const storageKey = 'historisk-billede.indstillinger.v1';
interface SavedPreset {
  title: string;
  method: MethodId;
  settings: LabSettings;
}

function readPresets(): { items: SavedPreset[]; error?: string } {
  try {
    const saved: unknown = JSON.parse(localStorage.getItem(storageKey) ?? '[]');
    if (!Array.isArray(saved)) throw new Error();
    const items = saved.map((item: unknown) => {
      if (!item || typeof item !== 'object' || !('title' in item) || typeof item.title !== 'string'
        || !('method' in item) || !('settings' in item)) throw new Error();
      const method = availableMethods.find(method => method.id === item.method);
      if (!method) throw new Error();
      return { title: item.title, method: method.id, settings: parseSettings(JSON.stringify(item.settings)) };
    });
    return { items };
  } catch {
    return { items: [], error: 'De gemte forvalg kunne ikke læses i denne browser.' };
  }
}

export function PresetPanel({ settings, method, onApply, onImport }: {
  settings: LabSettings; method: MethodId; onApply: (s: LabSettings, method: MethodId) => void;
  onImport: (s: LabSettings) => void;
}) {
  const [saved, setSaved] = useState(readPresets);
  const [selection, setSelection] = useState('builtin:0');
  const [title, setTitle] = useState('');
  const [message, setMessage] = useState('');
  const own = selection.startsWith('own:');
  const index = Number(selection.split(':')[1]);
  const selected = (own ? saved.items : presets)[index];

  function persist(items: SavedPreset[]): boolean {
    try {
      localStorage.setItem(storageKey, JSON.stringify(items));
      setSaved({ items });
      return true;
    } catch {
      setMessage('Browseren kunne ikke gemme forvalgene lokalt.');
      return false;
    }
  }

  return (
    <details className="panel-section" open>
      <summary>Forvalg og indstillingsfiler</summary>
      <div className="section-fields">
        <label className="field">Forvalg
          <select value={selection} onChange={event => setSelection(event.currentTarget.value)}>
            <optgroup label="Indbyggede">
              {presets.map((preset, i) => <option key={preset.title} value={`builtin:${i}`}>{preset.title}</option>)}
            </optgroup>
            {saved.items.length > 0 && <optgroup label="Mine forvalg">
              {saved.items.map((preset, i) => <option key={preset.title} value={`own:${i}`}>{preset.title}</option>)}
            </optgroup>}
          </select>
        </label>
        <div className="button-row">
          <button type="button" className="primary" onClick={() => {
            if (selected) {
              onApply(mergeSettings(selected.settings), selected.method);
              // Et forvalg er indstillinger til en eksisterende metode; sig hvilket kort, der viser det.
              const target = getMethod(selected.method);
              setMessage(`${selected.title} er indlæst i ${target.letter} · ${target.title}.`);
            }
          }}>Indlæs</button>
          <button type="button" disabled={!own} onClick={() => {
            if (persist(saved.items.filter((_, i) => i !== index))) {
              setSelection('builtin:0');
              setMessage('Forvalget er slettet.');
            }
          }}>Slet</button>
        </div>
        <form className="section-fields" onSubmit={event => {
          event.preventDefault();
          const name = title.trim();
          if (!name) return;
          const items = [...saved.items];
          const position = items.findIndex(item => item.title === name);
          items[position < 0 ? items.length : position] = { title: name, method, settings };
          if (persist(items)) {
            setSelection(`own:${items.findIndex(item => item.title === name)}`);
            setTitle('');
            setMessage(`${name} er gemt.`);
          }
        }}>
          <label className="field">Navn på forvalg
            <input value={title} onChange={event => setTitle(event.currentTarget.value)} />
          </label>
          <button type="submit" disabled={!title.trim()}>Gem som…</button>
        </form>
        <button type="button" onClick={() =>
          download(new Blob([serializeSettings(settings)], { type: 'application/json' }), 'historiske-billedindstillinger.json')
        }>Eksportér indstillinger som JSON</button>
        <label className="field">Importér indstillinger fra JSON
          <input type="file" accept=".json,application/json" onChange={async event => {
            const file = event.currentTarget.files?.[0];
            event.currentTarget.value = '';
            if (!file) return;
            try {
              const { settings: imported, warnings } = parseSettingsWithWarnings(await file.text());
              onImport(imported);
              // Gamle filer (version 1) med farver uden for temaet får nærmeste temafarve, og det siges her.
              setMessage(['Indstillingerne er importeret.', ...warnings].join(' '));
            } catch (error) {
              setMessage((error as Error).message);
            }
          }} />
        </label>
        {(message || saved.error) && <p className="status" role="status">{message || saved.error}</p>}
      </div>
    </details>
  );
}
