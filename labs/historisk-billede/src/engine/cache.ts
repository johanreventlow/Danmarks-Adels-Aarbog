import { glGeneration } from './gl/context';
import { pixelWidth } from './source';
import type { LabSettings, MethodDescriptor, RenderResult, SourceImage } from './types';

function ordered(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(ordered);
  if (typeof value !== 'object' || value === null) return value;
  const object = value as Record<string, unknown>;
  return Object.fromEntries(Object.keys(object).sort().map(key => [key, ordered(object[key])]));
}

export function stableHash(value: unknown): string {
  const json = JSON.stringify(ordered(value)) ?? 'undefined';
  let hash = 0x811c9dc5;
  for (let i = 0; i < json.length; i++) hash = Math.imul(hash ^ json.charCodeAt(i), 0x01000193);
  return (hash >>> 0).toString(16);
}

export class RenderCache<T> {
  private entries = new Map<string, { value: T; bytes: number }>();
  private hits = 0;
  private misses = 0;
  private bytes = 0;

  constructor(private readonly maxEntries = 64, private readonly maxBytes = 200 * 1024 ** 2) {}

  get(key: string): T | undefined {
    const entry = this.entries.get(key);
    if (!entry) {
      this.misses++;
      return undefined;
    }
    this.hits++;
    this.entries.delete(key);
    this.entries.set(key, entry);
    return entry.value;
  }

  set(key: string, value: T, bytes: number): void {
    this.remove(key);
    if (bytes > this.maxBytes || this.maxEntries < 1) return;
    this.entries.set(key, { value, bytes });
    this.bytes += bytes;
    while (this.entries.size > this.maxEntries || this.bytes > this.maxBytes) {
      const oldest = this.entries.keys().next();
      if (oldest.done) break;
      this.remove(oldest.value);
    }
  }

  private remove(key: string): void {
    const entry = this.entries.get(key);
    if (!entry) return;
    this.bytes -= entry.bytes;
    this.entries.delete(key);
  }

  protected deleteWhere(matches: (key: string) => boolean): void {
    for (const key of this.entries.keys()) {
      if (matches(key)) this.remove(key);
    }
  }

  clear(): void {
    this.entries.clear();
    this.hits = this.misses = this.bytes = 0;
  }

  stats() {
    return { hits: this.hits, misses: this.misses, bytes: this.bytes, entries: this.entries.size };
  }
}

export class RendererCache extends RenderCache<RenderResult> {
  private pending = new Map<string, Promise<RenderResult>>();
  private glRevision = glGeneration();

  private discardOldGlResults(): void {
    const revision = glGeneration();
    if (revision === this.glRevision) return;
    this.glRevision = revision;
    // Ryd også automatisk CPU-fallback, så genoprettet WebGL kan vælges igen.
    const outdated = (key: string) => key.startsWith('gl:') && !key.startsWith(`gl:${revision}|`);
    this.deleteWhere(outdated);
    for (const key of this.pending.keys()) {
      if (outdated(key)) this.pending.delete(key);
    }
  }

  override get(key: string) {
    this.discardOldGlResults();
    return super.get(key);
  }

  override stats() {
    this.discardOldGlResults();
    return super.stats();
  }

  render(source: SourceImage, method: MethodDescriptor, settings: LabSettings, width: number, dpr: number) {
    const key = renderKey(source, method, settings, width, dpr);
    const cached = this.get(key);
    if (cached) return Promise.resolve(cached);
    const existing = this.pending.get(key);
    if (existing) return existing;
    const start = performance.now();
    const pending = method.renderToCanvas(source, settings, width, dpr).then(canvas => {
      const result = { canvas, timeMs: performance.now() - start };
      this.discardOldGlResults();
      if (this.pending.get(key) === pending) this.set(key, result, canvas.width * canvas.height * 4);
      return result;
    }).finally(() => {
      if (this.pending.get(key) === pending) this.pending.delete(key);
    });
    this.pending.set(key, pending);
    return pending;
  }

  override clear(): void {
    super.clear();
    this.pending.clear();
  }
}

export function renderKey(source: SourceImage, method: MethodDescriptor, settings: LabSettings, width: number, dpr: number) {
  const generation = method.kind === 'canvas' && !settings.forceCpu ? `gl:${glGeneration()}|` : 'render|';
  return `${generation}${source.key}|${method.id}|${stableHash(method.paramsKey(settings))}|${pixelWidth(width, dpr)}|${dpr}`;
}

export const renderCache = new RendererCache();
