import { describe, expect, it, vi } from 'vitest';

const inject = vi.hoisted(() => vi.fn());
vi.mock('@vercel/speed-insights', () => ({ injectSpeedInsights: inject }));

import { startMaaling, stopMaaling, udenPersondata } from '../maaling';

const send = (sti: string) => udenPersondata({ type: 'vital', url: `https://eksempel.dk${sti}` })?.url.replace('https://eksempel.dk', '') ?? null;

describe('måling uden persondata (#622)', () => {
  it.each([
    ['/', '/'],
    ['/person/123', '/person/[id]'],
    ['/besiddelse/45', '/besiddelse/[id]'],
    ['/slaegt/reventlow', '/slaegt/reventlow'],
    ['/slaegt/reventlow/stamtrae?fokus=123', '/slaegt/reventlow/stamtrae'],
    ['/slaegt/reventlow/besiddelser', '/slaegt/reventlow/besiddelser'],
    ['/slaegt/reventlow/besiddelser?visning=kort', '/slaegt/reventlow/besiddelser/kort'],
    ['/slaegtskab?a=1&b=2', '/slaegtskab'],
    ['/soeg?q=Testnavn%20Testesen', '/soeg'],
    ['/min-side/bogmaerker#afsnit', '/min-side/bogmaerker'],
    ['/gods/45', '/besiddelse/[id]'],
  ])('%s sendes som %s', (ind, ud) => expect(send(ind)).toBe(ud));

  it.each(['/redaktion', '/redaktion/person/123', '/person/abc', '/slaegt/Testnavn', '/person/123/ekstra', '/%'])(
    '%s måles ikke', (ind) => expect(send(ind)).toBeNull());

  it('en adresse, der ikke kan læses, sendes ikke', () => {
    expect(udenPersondata({ type: 'vital', url: 'ikke en adresse' })).toBeNull();
  });

  it('starter ikke uden for produktionsbygget', () => {
    startMaaling();
    expect(inject).not.toHaveBeenCalled();
  });

  it('i produktionsbygget går hver måling gennem saneringen, og ruten sættes ikke', () => {
    vi.stubEnv('PROD', true);
    try {
      startMaaling();
      expect(inject).toHaveBeenCalledExactlyOnceWith({ beforeSend: udenPersondata });
    } finally { vi.unstubAllEnvs(); }
  });

  it('når redaktionen har været vist, sendes intet mere, heller ikke for læsersider', () => {
    expect(send('/person/123')).toBe('/person/[id]');
    stopMaaling();
    expect(send('/person/123')).toBeNull();
    expect(send('/')).toBeNull();
  });
});
