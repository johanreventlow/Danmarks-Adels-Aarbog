import { original } from './methods/original';
import { css } from './methods/css-filter';
import { gradient } from './methods/svg-gradient-map';
import type { MethodDescriptor, MethodId } from './types';

function placeholder(id: MethodId, letter: MethodDescriptor['letter'], title: string, description: string): MethodDescriptor {
  return {
    id, letter, title, description, kind: 'canvas', available: false,
    async renderToCanvas() { throw new Error('Metoden er endnu ikke tilgængelig.'); },
    paramsKey: () => ({}),
  };
}

export const methods: MethodDescriptor[] = [
  original, css, gradient,
  placeholder('hatch', 'D', 'Skravering', 'Skraverede linjer, der følger billedets toner.'),
  placeholder('engraving', 'E', 'Gravering', 'Tegner billedets former med graverede streger.'),
  placeholder('heraldic', 'F', 'Heraldisk bogtryk', 'Til våbenbilleder med tydelige heraldiske farver.'),
];

export const availableMethods = methods.filter(method => method.available);

export function getMethod(id: MethodId): MethodDescriptor {
  const method = methods.find(method => method.id === id);
  if (!method) throw new Error('Ukendt billedmetode.');
  return method;
}
