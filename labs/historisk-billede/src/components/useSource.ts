import { useEffect, useState } from 'react';
import { loadSource, sourceKey } from '../engine/source';
import type { SourceImage } from '../engine/types';

type SourceState = { source?: SourceImage; error?: string };
interface Entry {
  promise: Promise<SourceImage>;
  users: number;
}

const sources = new Map<string, Entry>();

export function useSource(input: string | File, enabled = true): SourceState {
  const key = enabled ? sourceKey(input) : '';
  const [result, setResult] = useState<{ entry: Entry; value: SourceState }>();
  useEffect(() => {
    if (!enabled) return;
    let entry = sources.get(key);
    if (!entry) {
      entry = { promise: loadSource(input), users: 0 };
      sources.set(key, entry);
    }
    const current = entry;
    current.users++;
    let active = true;
    current.promise.then(
      source => { if (active) setResult({ entry: current, value: { source } }); },
      error => { if (active) setResult({ entry: current, value: { error: (error as Error).message } }); },
    );
    return () => {
      active = false;
      current.users--;
      // Andre instanser kan overtage billedet i samme React-opdatering.
      queueMicrotask(() => {
        if (current.users || sources.get(key) !== current) return;
        sources.delete(key);
        void current.promise.then(source => source.dispose(), () => undefined);
      });
    };
  }, [enabled, input, key]);
  return result && sources.get(key) === result.entry ? result.value : {};
}
