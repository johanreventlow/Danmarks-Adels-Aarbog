// En personside-test på kredsen må ikke blive grøn, fordi siden faldt tilbage til hele slægtens model (#622). Kald den i filens top; tests, der
// skal prøve tilbagefaldet, bruger `tilladTilbagefald()`.
import { afterEach, beforeEach, expect, vi } from 'vitest';

const rigtig = console.warn.bind(console);
let tilladt = false;
export const tilladTilbagefald = () => { tilladt = true; };
export function vogtTilbagefald(): void {
  let fald: string[] = [];
  beforeEach(() => {
    tilladt = false;
    fald = [];
    vi.spyOn(console, 'warn').mockImplementation((...a: unknown[]) => { if (String(a[0]).includes('bruger den fulde model')) fald.push(String(a[0])); else rigtig(...a); });
  });
  afterEach(() => { if (!tilladt) expect(fald).toEqual([]); });
}
