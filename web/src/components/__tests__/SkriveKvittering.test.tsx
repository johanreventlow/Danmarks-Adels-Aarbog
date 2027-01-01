// @vitest-environment jsdom
// Kvitteringen nederst efter en skrivning (#552, etape 1, opgave 2).
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, test, vi } from 'vitest';
import { SkriveKvittering, byggKvittering, kvitteringFraSvar, type Kvittering } from '../SkriveKvittering';
import { saet } from '../../test/historikFixtur';

afterEach(cleanup);

const teknisk = 'rpc red_opdigtet\n{ "p_x": 1 }';
const gemt: Kvittering = { slags: 'gemt', tekst: 'Død rettet', teknisk };

describe('SkriveKvittering', () => {
  test('live-regionen er monteret, også tom, og samme element får indholdet bagefter', () => {
    const { rerender } = render(<SkriveKvittering kvittering={null} onLuk={() => {}} />);
    const region = screen.getByRole('status');
    expect(region.textContent).toBe('');
    rerender(<SkriveKvittering kvittering={gemt} onLuk={() => {}} />);
    expect(screen.getByRole('status')).toBe(region);
    expect(region.textContent).toContain('Død rettet');
  });

  test('gemt: role=status, teksten, og teknisk er foldet sammen', () => {
    render(<SkriveKvittering kvittering={gemt} onLuk={() => {}} />);
    const status = screen.getByRole('status');
    expect(status.textContent).toContain('Død rettet');
    const detaljer = status.querySelector('details') as HTMLDetailsElement;
    expect(detaljer).toBeTruthy();
    expect(detaljer.open).toBe(false);
    expect(detaljer.querySelector('summary')?.textContent).toBe('Teknisk');
    expect(detaljer.textContent).toContain('rpc red_opdigtet');
  });

  test('øvelse: »Øvetilstand: ville rette død til »1761«. Intet er gemt.«', () => {
    const k = byggKvittering('oevelse', { udfoert: 'Død rettet', villeGoere: 'rette død til »1761«' }, teknisk);
    expect(k.tekst).toBe('Øvetilstand: ville rette død til »1761«. Intet er gemt.');
    render(<SkriveKvittering kvittering={k} onLuk={() => {}} />);
    expect(screen.getByRole('status').textContent).toContain('Øvetilstand: ville rette død til »1761«. Intet er gemt.');
  });

  test('forslag kaldes ikke gemt, og gemt bruger den udførte tekst', () => {
    const t = { udfoert: 'Død rettet', villeGoere: 'rette død til »1761«' };
    const forslag = byggKvittering('forslag', t, teknisk);
    expect(forslag.slags).toBe('forslag');
    expect(forslag.tekst.toLowerCase()).not.toContain('gemt');
    expect(forslag.tekst).toContain('rette død til »1761«');
    expect(byggKvittering('gemt', t, teknisk).tekst).toBe('Død rettet');
  });

  test('kan lukkes, og uden kvittering vises intet', () => {
    const onLuk = vi.fn();
    const { rerender, container } = render(<SkriveKvittering kvittering={gemt} onLuk={onLuk} />);
    fireEvent.click(screen.getByRole('button', { name: 'Luk' }));
    expect(onLuk).toHaveBeenCalledTimes(1);
    rerender(<SkriveKvittering kvittering={null} onLuk={onLuk} />);
    // Live-regionen står altid i dokumentet (så skærmlæsere melder indholdet), men er tom uden kvittering.
    expect(screen.getByRole('status').textContent).toBe('');
    expect(container.innerHTML).toBe('');
  });

  test('ligger i en portal over billedvinduet (zIndex 190)', () => {
    const { container } = render(<SkriveKvittering kvittering={gemt} onLuk={() => {}} />);
    expect(container.querySelector('[role="status"]')).toBeNull();
    const status = screen.getByRole('status');
    expect(status.closest('[data-kvittering]')).toBeTruthy();
    expect((status.closest('[data-kvittering]') as HTMLElement).style.zIndex).toBe('190');
  });
});

// #552 M1: øvetilstand afgøres før »direkte«; et medlem i øvetilstand ville sende et forslag, og det siger teksten.
describe('kvitteringFraSvar', () => {
  const change = { art: 'redigerOplysning', subjektType: 'person', subjektId: '-1', felt: 'doed', vaerdi: '1761' } as never;
  const call = { fn: 'red_opdigtet' as never, args: { p_x: 1 } };
  test.each([
    ['redaktør, LIVE', { dryRun: false, direkte: true, call }, 'gemt', 'Død rettet'],
    ['redaktør, øvetilstand', { dryRun: true, direkte: true, call }, 'oevelse', 'Øvetilstand: ville rette død til »1761«. Intet er gemt.'],
    ['medlem, øvetilstand', { dryRun: true, direkte: false, call }, 'oevelse', 'Øvetilstand: ville sende forslag om at rette død til »1761«. Intet er sendt.'],
  ] as const)('%s', (_n, res, slags, tekst) => {
    const k = kvitteringFraSvar(change, res);
    expect(k.slags).toBe(slags);
    expect(k.tekst).toBe(tekst);
    expect(k.tekst).not.toMatch(/red_|\{/);
    expect(k.teknisk).toContain('red_opdigtet');
  });
  test('medlem, LIVE: et sendt forslag kaldes aldrig gemt', () => {
    const k = kvitteringFraSvar(change, { dryRun: false, direkte: false, call });
    expect(k.slags).toBe('forslag');
    expect(k.tekst.toLowerCase()).not.toContain('gemt');
  });
});

// #552, opgave 5: »Fortryd« og »Se historik«.
describe('knapperne i kvitteringen', () => {
  const post = { entity: 'person', id: '-7' };
  const vis = (k: Partial<Kvittering>) => {
    const onFortryd = vi.fn();
    const onSeHistorik = vi.fn();
    render(<SkriveKvittering kvittering={{ ...gemt, ...k }} onLuk={() => {}} onFortryd={onFortryd} onSeHistorik={onSeHistorik} />);
    return { onFortryd, onSeHistorik };
  };

  test('uden sæt: kun »Se historik«, med posten', () => {
    const { onSeHistorik } = vis({ post });
    expect(screen.queryByRole('button', { name: 'Fortryd' })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Se historik' }));
    expect(onSeHistorik).toHaveBeenCalledWith(post);
  });

  test('et sæt, der kan fortrydes: »Fortryd« med netop det, ved siden af »Se historik«', () => {
    const s = saet({ id: 900001 });
    const { onFortryd } = vis({ post, saet: s });
    fireEvent.click(screen.getByRole('button', { name: 'Fortryd' }));
    expect(onFortryd).toHaveBeenCalledWith(s);
    expect(screen.getByRole('button', { name: 'Se historik' })).toBeTruthy();
  });

  test('fortrudt: ingen knap ud over »Luk«', () => {
    vis({ post, saet: saet({ id: 900001 }), fortrudt: true });
    expect(screen.getAllByRole('button').map((b) => b.textContent)).toEqual(['Luk']);
  });

  test('uden post og sæt: ingen knap ud over »Luk«; linjerne står i live-regionen', () => {
    vis({ linjer: ['Eksempellinje en', 'Eksempellinje to'] });
    expect(screen.getAllByRole('button').map((b) => b.textContent)).toEqual(['Luk']);
    expect(screen.getByRole('status').textContent).toContain('Eksempellinje to');
  });
});

describe('tabt svar', () => {
  test('en gemt ændring, hvis svar gik tabt, siger det', () => {
    const k = kvitteringFraSvar({ art: 'redigerOplysning', subjektType: 'person', subjektId: '-1', felt: 'doed', vaerdi: '1761' } as never,
      { dryRun: false, direkte: true, call: { fn: 'red_opdigtet' as never, args: {} }, svarTabt: true });
    expect(k.tekst).toBe('Død rettet. Svaret gik tabt undervejs, men ændringen er gemt.');
  });
});
