import type { LineChannels } from '../prefilter';
import { makeCanvas } from '../source';
import type { RenderCanvas } from '../types';
import { getGlContext } from './context';
import type { GlContext } from './context';
import { fragmentShader, vertexShader } from './line-shader';
import type { GlMethodId as LineMethodId } from './line-shader';

type GL = GlContext['gl'];
export type Uniforms = Record<string, number | readonly [number, number] | readonly [number, number, number]>;

interface Program {
  program: WebGLProgram;
  position: number;
  locations: Map<string, WebGLUniformLocation | null>;
}

interface Resources {
  quad: WebGLBuffer;
  textures: WebGLTexture[];
  maxSize: number;
  programs: Map<LineMethodId, Program | null>;
}

const sessions = new WeakMap<GlContext, Resources | null>();

function compile(gl: GL, type: number, source: string): WebGLShader {
  const shader = gl.createShader(type);
  if (!shader) throw new Error('Shaderen kunne ikke oprettes.');
  gl.shaderSource(shader, source);
  gl.compileShader(shader);
  if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
    const message = gl.getShaderInfoLog(shader);
    gl.deleteShader(shader);
    throw new Error(message ?? 'Shaderen kunne ikke kompileres.');
  }
  return shader;
}

function link(gl: GL, id: LineMethodId, webgl2: boolean): Program {
  const program = gl.createProgram();
  if (!program) throw new Error('Shaderprogrammet kunne ikke oprettes.');
  let vertex: WebGLShader | undefined;
  let fragment: WebGLShader | undefined;
  try {
    vertex = compile(gl, gl.VERTEX_SHADER, vertexShader(webgl2));
    fragment = compile(gl, gl.FRAGMENT_SHADER, fragmentShader(id, webgl2));
    gl.attachShader(program, vertex);
    gl.attachShader(program, fragment);
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
      throw new Error(gl.getProgramInfoLog(program) ?? 'Shaderprogrammet kunne ikke linkes.');
    }
    return { program, position: gl.getAttribLocation(program, 'a_position'), locations: new Map() };
  } catch (error) {
    gl.deleteProgram(program);
    throw error;
  } finally {
    if (vertex) gl.deleteShader(vertex);
    if (fragment) gl.deleteShader(fragment);
  }
}

function getResources({ gl }: GlContext): Resources {
  const quad = gl.createBuffer();
  const textures: WebGLTexture[] = [];
  if (!quad) throw new Error('WebGL-bufferen kunne ikke oprettes.');
  try {
    gl.bindBuffer(gl.ARRAY_BUFFER, quad);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    for (let unit = 0; unit < 3; unit++) {
      const texture = gl.createTexture();
      if (!texture) throw new Error('WebGL-teksturen kunne ikke oprettes.');
      textures.push(texture);
      gl.activeTexture(gl.TEXTURE0 + unit);
      gl.bindTexture(gl.TEXTURE_2D, texture);
      const filter = unit === 2 ? gl.LINEAR : gl.NEAREST;
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    }
    const [maxWidth, maxHeight] = gl.getParameter(gl.MAX_VIEWPORT_DIMS) as Int32Array;
    const maxSize = Math.min(maxWidth, maxHeight, gl.getParameter(gl.MAX_TEXTURE_SIZE));
    return { quad, textures, maxSize, programs: new Map() };
  } catch (error) {
    gl.deleteBuffer(quad);
    for (const texture of textures) gl.deleteTexture(texture);
    throw error;
  }
}

function uniformLocation(gl: GL, program: Program, name: string) {
  if (!program.locations.has(name)) program.locations.set(name, gl.getUniformLocation(program.program, name));
  return program.locations.get(name) ?? null;
}

function setUniforms(gl: GL, program: Program, uniforms: Uniforms) {
  for (const [name, value] of Object.entries(uniforms)) {
    const location = uniformLocation(gl, program, name);
    if (typeof value !== 'number') {
      if (value.length === 2) gl.uniform2f(location, ...value);
      else gl.uniform3f(location, ...value);
    } else if (name === 'u_layers') gl.uniform1i(location, value);
    else gl.uniform1f(location, value);
  }
}

function upload(gl: GL, unit: number, texture: WebGLTexture, width: number, height: number, format: number, data: Uint8Array) {
  gl.activeTexture(gl.TEXTURE0 + unit);
  gl.bindTexture(gl.TEXTURE_2D, texture);
  gl.texImage2D(gl.TEXTURE_2D, 0, format, width, height, 0, format, gl.UNSIGNED_BYTE, data);
}

export function renderGl(
  id: LineMethodId, pixels: ImageData, channels: LineChannels, palettes: Uint8Array, uniforms: Uniforms,
): RenderCanvas | undefined {
  const context = getGlContext();
  if (!context) return;
  const { gl, canvas, backend } = context;
  const { width, height, data } = pixels;

  try {
    if (!sessions.has(context)) {
      sessions.set(context, null);
      sessions.set(context, getResources(context));
    }
    const resources = sessions.get(context);
    if (!resources || width > resources.maxSize || height > resources.maxSize) return;
    if (!resources.programs.has(id)) {
      resources.programs.set(id, null);
      resources.programs.set(id, link(gl, id, backend === 'WebGL2'));
    }
    const program = resources.programs.get(id);
    if (!program) return;

    // 16-bit luminans i almindelige RGBA8-teksturer virker også uden float-teksturer i WebGL1.
    const tones = new Uint8Array(data.length);
    const source = new Uint8Array(data.length);
    for (let i = 0; i < channels.luma.length; i++) {
      const offset = i * 4;
      const light = Math.round(channels.toned[i] * 65535);
      const soft = Math.round(channels.soft[i] * 65535);
      const luma = Math.round(channels.luma[i] * 65535);
      tones[offset] = light >>> 8;
      tones[offset + 1] = light & 255;
      tones[offset + 2] = soft >>> 8;
      tones[offset + 3] = soft & 255;
      source[offset] = luma >>> 8;
      source[offset + 1] = luma & 255;
      source[offset + 2] = Math.round(channels.edges[i] * 255);
      source[offset + 3] = data[offset + 3];
    }

    if (canvas.width !== width) canvas.width = width;
    if (canvas.height !== height) canvas.height = height;
    if (gl.drawingBufferWidth !== width || gl.drawingBufferHeight !== height) return;
    gl.viewport(0, 0, width, height);
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
    upload(gl, 0, resources.textures[0], width, height, gl.RGBA, tones);
    upload(gl, 1, resources.textures[1], width, height, gl.RGBA, source);
    upload(gl, 2, resources.textures[2], 256, 2, gl.RGB, palettes);

    gl.useProgram(program.program);
    gl.uniform1i(uniformLocation(gl, program, 'u_tones'), 0);
    gl.uniform1i(uniformLocation(gl, program, 'u_source'), 1);
    gl.uniform1i(uniformLocation(gl, program, 'u_palette'), 2);
    setUniforms(gl, program, { ...uniforms, u_size: [width, height] });
    gl.bindBuffer(gl.ARRAY_BUFFER, resources.quad);
    gl.enableVertexAttribArray(program.position);
    gl.vertexAttribPointer(program.position, 2, gl.FLOAT, false, 0, 0);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    gl.finish();
    if (gl.getError() !== gl.NO_ERROR || gl.isContextLost()) return;

    // Kopiér synkront før næste billede får lov at bruge konteksten.
    const result = makeCanvas(width, height);
    result.ctx.drawImage(canvas, 0, 0);
    return Object.assign(result.canvas, { renderBackend: backend });
  } catch {
    // Kompilering, upload eller kopiering kan fejle på enkelte enheder.
    return undefined;
  }
}
