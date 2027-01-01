import { describe, expect, it, vi } from 'vitest';
import { lavFejlmelder, lavFejlmelding, rensFejlmelding } from '../fejlmelding';

const fejl = (message: string, stack: string, name = 'TypeError') => Object.assign(new Error(message), { name, stack });
const CHROME = `TypeError: Hans Testesen (*1990) findes ikke
    at Kort (https://eksempel.dk/assets/Person-Ab_1-x.js:12:3456)
    at https://eksempel.dk/assets/app-Zz9.js:1:22`;

describe('fejlmelding (#820 R38-34)', () => {
  it('sender kun sidetype, fejltype og steder i koden', () => {
    expect(lavFejlmelding('web', 'side', '/person/123?q=Hans', fejl('Hans Testesen (*1990) findes ikke', CHROME))).toEqual({
      app: 'web', del: 'side', side: 'person', type: 'TypeError', spor: ['Person-Ab_1-x.js:12:3456', 'app-Zz9.js:1:22'],
    });
  });

  it.each([
    ['Safari', 'f@https://eksempel.dk/assets/app-Zz9.js:1:22\n@https://eksempel.dk/assets/app-Zz9.js:3:4', ['app-Zz9.js:1:22', 'app-Zz9.js:3:4']],
    ['iPhone', 'Error: x\n    at f (address at /var/Bundle/ABC/app.app/main.jsbundle:1:998)', ['main.jsbundle:1:998']],
    ['udvikling', 'Error: x\n    at f (http://localhost:5173/src/app.js?t=17:5:6)', ['app.js:5:6']],
  ])('læser stakken fra %s', (_, stak, spor) => expect(lavFejlmelding('web', 'panel', '/', fejl('x', stak)).spor).toEqual(spor));

  it.each([
    'Hans Testesen',
    'kaldt fra a@b.dk\n    at Hans-Testesen.js:1:2',
    'person 4711\n@Hans.js:1:1',
  ])('fejlens tekst kommer aldrig med: %s', (tekst) => {
    const ud = JSON.stringify(lavFejlmelding('web', 'side', '/soeg/Hans', fejl(tekst, `Hans: ${tekst}\n    at f (https://x.dk/a.js:1:2)`, 'Hans')));
    expect(ud).toBe('{"app":"web","del":"side","side":"anden","type":"Error","spor":["a.js:1:2"]}'.replace('anden', 'soeg'));
  });

  it('en slægt nævnes ikke, og andet end en fejl kan kastes', () => {
    expect(lavFejlmelding('web', 'side', '/slaegt/testnavn', 'Hans')).toEqual({ app: 'web', del: 'side', side: 'slaegt', type: 'Error', spor: [] });
    expect(lavFejlmelding('mobil', 'side', 'person/[id]', null).side).toBe('person');
    expect(lavFejlmelding('mobil', 'side', '(tabs)', null).side).toBe('anden');
  });

  it('serveren afviser alt andet og fjerner ukendte felter', () => {
    const god = lavFejlmelding('web', 'kort', '/', fejl('x', CHROME));
    expect(rensFejlmelding({ ...god, navn: 'Hans' })).toEqual(god);
    for (const d of [null, 'x', [], {}, { ...god, side: 'Hans' }, { ...god, type: 'Hans' }, { ...god, spor: ['Hans Testesen'] },
      { ...god, spor: 'a.js:1:1' }, { ...god, spor: Array(9).fill('a.js:1:1') }]) expect(rensFejlmelding(d)).toBeNull();
  });

  it('uden adresse sendes intet; ellers én af hver slags og højst fem', async () => {
    const send = vi.fn(() => Promise.reject(new Error('intet net')));
    const m = (n: number) => fejl('x', `E\n at f (a.js:${n}:1)`);
    lavFejlmelder('web', undefined, send)('side', '/', m(1));
    lavFejlmelder('web', '', send)('side', '/', m(1));
    expect(send).not.toHaveBeenCalled();
    const meld = lavFejlmelder('web', '/api/fejl', send);
    for (const n of [1, 1, 2, 3, 4, 5, 6, 7]) meld('side', '/', m(n));
    expect(send).toHaveBeenCalledTimes(5);
  });

  it('en fejl i meldingen selv rammer ikke fejlskærmen', () => {
    expect(() => lavFejlmelder('web', '/x', () => { throw new Error('ingen fetch'); })('side', '/', new Error('x'))).not.toThrow();
    const ond = new Error('x');
    Object.defineProperty(ond, 'stack', { get() { throw new Error('ingen stak'); } });
    const send = vi.fn(() => Promise.resolve());
    expect(() => lavFejlmelder('web', '/x', send)('side', '/', ond)).not.toThrow();
  });
});
