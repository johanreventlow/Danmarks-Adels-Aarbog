export interface GlContext {
  gl: WebGL2RenderingContext | WebGLRenderingContext;
  canvas: OffscreenCanvas | HTMLCanvasElement;
  backend: 'WebGL2' | 'WebGL1';
}

const subscribers = new Set<() => void>();
let generation = 0;
// undefined betyder, at siden endnu ikke har forsøgt at oprette konteksten.
let shared: GlContext | null | undefined;
let lost = false;

export const glGeneration = () => generation;
export function subscribeToGl(listener: () => void): () => void {
  subscribers.add(listener);
  return () => { subscribers.delete(listener); };
}

function notify() {
  generation++;
  for (const listener of subscribers) listener();
}

function createContext(canvas: GlContext['canvas']): GlContext | null {
  const attributes: WebGLContextAttributes = {
    alpha: true, premultipliedAlpha: false, antialias: false, depth: false, stencil: false,
  };
  const gl2 = canvas.getContext('webgl2', attributes);
  if (gl2) return { gl: gl2, canvas, backend: 'WebGL2' };
  const gl1 = canvas.getContext('webgl', attributes);
  return gl1 ? { gl: gl1, canvas, backend: 'WebGL1' } : null;
}

function usable({ gl, backend }: GlContext) {
  return backend === 'WebGL2' || (!!gl.getExtension('OES_standard_derivatives')
    && !!gl.getShaderPrecisionFormat(gl.FRAGMENT_SHADER, gl.HIGH_FLOAT)?.precision);
}

export function getGlContext(): GlContext | null {
  if (shared !== undefined) return !lost && shared && !shared.gl.isContextLost() ? shared : null;
  try {
    let candidate: GlContext | null = null;
    if (typeof OffscreenCanvas !== 'undefined') {
      try {
        candidate = createContext(new OffscreenCanvas(1, 1));
      } catch {
        // Nogle browsere understøtter kun WebGL på HTMLCanvasElement.
      }
    }
    candidate ??= createContext(document.createElement('canvas'));
    if (candidate) {
      // Genbrug det samme lærred efter tab. En ny session ejer de nye programmer og teksturer.
      const context = candidate;
      context.canvas.addEventListener('webglcontextlost', event => {
        event.preventDefault();
        lost = true;
        notify();
      });
      context.canvas.addEventListener('webglcontextrestored', () => {
        lost = false;
        shared = usable(context) ? { ...context } : null;
        notify();
      });
    }
    shared = candidate && usable(candidate) ? candidate : null;
  } catch {
    shared = null;
  }
  return shared;
}
