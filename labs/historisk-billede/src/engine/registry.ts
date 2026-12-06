import { original } from './methods/original';
import { css } from './methods/css-filter';
import { gradient } from './methods/svg-gradient-map';
import { hatch } from './methods/hatch';
import { engraving } from './methods/engraving';
import { heraldic } from './methods/heraldic';
import { halftone } from './methods/halftone';
import { lithograph } from './methods/lithograph';
import { mezzotint } from './methods/mezzotint';
import { woodEngraving } from './methods/wood-engraving';
import type { MethodDescriptor, MethodId } from './types';

export const methods: MethodDescriptor[] = [
  original, css, gradient, hatch, engraving,
  heraldic, woodEngraving, mezzotint, lithograph, halftone,
];

export const availableMethods = methods.filter(method => method.available);

export function getMethod(id: MethodId): MethodDescriptor {
  const method = methods.find(method => method.id === id);
  if (!method) throw new Error('Ukendt billedmetode.');
  return method;
}
