import { useState } from 'react';
import { methods } from '../engine/registry';
import type { MethodId } from '../engine/types';

const storageKey = 'historisk-billede.skjulte-metoder.v1';
const knownIds = new Set<string>(methods.map(method => method.id));

function readHidden(): MethodId[] {
  try {
    const saved: unknown = JSON.parse(localStorage.getItem(storageKey) ?? '[]');
    // Ukendte id'er (fx fra en ældre version af laboratoriet) ignoreres.
    return Array.isArray(saved) ? saved.filter((id): id is MethodId => typeof id === 'string' && knownIds.has(id)) : [];
  } catch {
    return [];
  }
}

/** Metoder, projektejeren har fravalgt i Sammenlign. Huskes i browseren (localStorage). */
export function useHiddenMethods() {
  const [hidden, setHidden] = useState<MethodId[]>(readHidden);
  function update(next: MethodId[]) {
    setHidden(next);
    try {
      localStorage.setItem(storageKey, JSON.stringify(next));
    } catch {
      // Kan browseren ikke gemme, virker valget stadig, indtil siden genindlæses.
    }
  }
  return {
    hidden,
    toggle: (id: MethodId) => update(hidden.includes(id) ? hidden.filter(other => other !== id) : [...hidden, id]),
    showAll: () => update([]),
  };
}

export function MethodFilter({ hidden, toggle, showAll }: ReturnType<typeof useHiddenMethods>) {
  const shown = methods.length - hidden.length;
  return (
    <details className="method-filter">
      <summary>Vis metoder ({shown} af {methods.length})</summary>
      <div className="method-filter-panel">
      <fieldset aria-label="Metoder i sammenligningen">
        {methods.map(method => (
          <label key={method.id}>
            <input type="checkbox" checked={!hidden.includes(method.id)} onChange={() => toggle(method.id)} />
            <span className="method-filter-letter">{method.letter}</span> {method.title}
          </label>
        ))}
      </fieldset>
      <button type="button" disabled={!hidden.length} onClick={showAll}>Vis alle</button>
      </div>
    </details>
  );
}
