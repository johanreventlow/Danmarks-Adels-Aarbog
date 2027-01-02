// @vitest-environment jsdom
// Det store stamtræ. Opdigtede personer og år. Hvor kortene står, prøves i @daa/core (stortTrae.test.ts).
import { fireEvent, render, screen, within } from '@testing-library/react';
import { buildModel, type AppPerson } from '@daa/core';
import { useState } from 'react';
import { describe, expect, it, vi } from 'vitest';
import type { Model } from '../../data/types';
import type { Ventende } from '../../data/traeResten';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
const { StortTrae } = await import('../StortTrae');
const { MigRolleContext } = await import('../../data/migRolle');

const P = (id: string, name: string, koen: 'mand' | 'kvinde', born: number): AppPerson => ({ id, name, born, died: null, years: `* ${born}`, title: '', bio: '', privat: false, koen });
const barn = (child: string, far: string, mor: string, union: string) => [{ child, parent: far, union }, { child, parent: mor, union }];
// Otto og Anna er fætter og kusine: Gamle Jens og Gamle Inger står derfor to steder i Ibs træ.
const model = buildModel({
  persons: [
    P('ib', 'Ib', 'mand', 1900), P('otto', 'Otto', 'mand', 1870), P('anna', 'Anna', 'kvinde', 1872), P('kone', 'Karen', 'kvinde', 1905), P('soes', 'Gerda', 'kvinde', 1902), P('barn', 'Ulla', 'kvinde', 1930),
    P('ff', 'Hans', 'mand', 1840), P('fm', 'Maren', 'kvinde', 1842), P('mf', 'Peder', 'mand', 1841), P('mm', 'Ellen', 'kvinde', 1843),
    P('jens', 'Gamle Jens', 'mand', 1800), P('inger', 'Gamle Inger', 'kvinde', 1805), P('ene', 'Fremmed Ove', 'mand', 1850),
  ],
  unions: [{ id: 'u1', p1: 'otto', p2: 'anna', p2_name: null, year: null }, { id: 'u2', p1: 'ff', p2: 'fm', p2_name: null, year: null }, { id: 'u3', p1: 'mf', p2: 'mm', p2_name: null, year: null },
    { id: 'u4', p1: 'jens', p2: 'inger', p2_name: null, year: null }, { id: 'u5', p1: 'ib', p2: 'kone', p2_name: null, year: null }],
  parentChild: [...barn('ib', 'otto', 'anna', 'u1'), ...barn('soes', 'otto', 'anna', 'u1'), ...barn('otto', 'ff', 'fm', 'u2'), ...barn('anna', 'mf', 'mm', 'u3'), ...barn('ff', 'jens', 'inger', 'u4'), ...barn('mm', 'jens', 'inger', 'u4'), ...barn('barn', 'ib', 'kone', 'u5')],
}) as unknown as Model;
model.indexes.konfByEdge = { 'ff|jens': 'formodet' };

type Props = Partial<Parameters<typeof StortTrae>[0]>;
const kald = { onFocus: vi.fn(), onMidte: vi.fn(), onOpen: vi.fn(), onNoter: vi.fn() };
// Siden omkring træet: den valgte person og visningen bor dér.
function Side({ start = 'ib', ...o }: Props & { start?: string }) {
  const [valgt, setValgt] = useState(start), [vis, setVis] = useState<'familie' | 'slaegt'>('familie'), [token, setToken] = useState(0);
  return (
    <>
      <button onClick={() => setVis('slaegt')}>Til Slægt</button>
      <button onClick={() => setValgt('ene')}>Søg Ove</button>
      <StortTrae model={model} valgt={valgt} meId="ib" vis={vis} onVis={setVis} nulstilToken={token} smal={false} personHref={(id) => `/person/${id}`} hasBookmark={() => false} onToggleBookmark={vi.fn()}
        onFocus={(id) => { kald.onFocus(id); setValgt(id); }} onNoter={kald.onNoter} onOpen={kald.onOpen} onMidte={(id) => { kald.onMidte(id); setValgt(id); setToken((t) => t + 1); }} {...o} />
    </>
  );
}
const vis = (o: Parameters<typeof Side>[0] = {}) => { Object.values(kald).forEach((f) => f.mockClear()); return render(<Side {...o} />); };
const knap = (name: string | RegExp) => screen.getByRole('button', { name });
const traeet = () => screen.getByRole('group', { name: /^Stamtræet/ });
const kort = (navn: string) => within(traeet()).queryAllByRole('link', { name: new RegExp(`^${navn}`) });
const midten = () => traeet().querySelector('.midte')!.textContent;

describe('StortTrae', () => {
  it('Familie viser bedsteforældre, forældre, søskende, ægtefælle og børn', () => {
    vis();
    for (const n of ['Hans', 'Maren', 'Peder', 'Ellen', 'Otto', 'Anna', 'Gerda', 'Karen', 'Ulla']) expect(kort(n)).toHaveLength(1);
    expect(kort('Gamle Jens')).toHaveLength(0);
  });

  it('et tryk vælger, og træet bliver stående; et tryk på den valgte åbner personsiden', () => {
    vis();
    fireEvent.click(kort('Otto')[0]);
    expect(kald.onFocus).toHaveBeenCalledWith('otto');
    expect(kald.onNoter).toHaveBeenCalledWith('otto');
    expect(midten()).toContain('Ib');
    fireEvent.click(kort('Otto')[0]);
    expect(kald.onOpen).toHaveBeenCalledWith('otto');
  });

  it('»Sæt i midten« bygger træet om personen, og Tilbage genskaber det forrige', () => {
    vis();
    fireEvent.click(kort('Otto')[0]);
    fireEvent.click(knap('Sæt i midten'));
    expect(midten()).toContain('Otto');
    fireEvent.click(knap('‹ Tilbage'));
    expect(midten()).toContain('Ib');
    expect(screen.queryByRole('button', { name: '‹ Tilbage' })).toBeNull();
  });

  it('personpanelet får handlingerne, forældre, ægtefælle og børn; et navn vælger personen', () => {
    const plads = document.body.appendChild(document.createElement('div'));
    vis({ panelPlads: plads });
    const p = within(plads);
    expect(within(p.getByRole('region', { name: 'Forældre' })).getAllByRole('link').map((l) => l.textContent)).toEqual(['Otto', 'Anna']);
    expect(within(p.getByRole('region', { name: 'Gift' })).getByRole('link', { name: 'Karen' })).toBeTruthy();
    fireEvent.click(within(p.getByRole('region', { name: 'Børn' })).getByRole('link', { name: 'Ulla' }));
    expect(kald.onFocus).toHaveBeenCalledWith('barn');
    expect(p.getByRole('button', { name: 'Sæt i midten' })).toBeTruthy();
    plads.remove();
  });

  it('en knap på kortet folder ud og ind igen', () => {
    vis();
    fireEvent.click(knap('Vis forældre til Hans'));
    expect(kort('Gamle Jens')).toHaveLength(1);
    fireEvent.click(knap('Skjul forældre til Hans'));
    expect(kort('Gamle Jens')).toHaveLength(0);
  });

  it('»I familie?« siger slægtskabet med ord og kan fortrydes med Luk', () => {
    vis();
    fireEvent.click(knap('I familie?'));
    expect(screen.getByRole('status').textContent).toContain('Hvem vil du sammenligne dig med?');
    fireEvent.click(kort('Ellen')[0]);
    expect(screen.getByRole('status').textContent).toMatch(/^Ellen var din bedstemor\./);
    fireEvent.click(knap('Luk'));
    expect(screen.queryByRole('status')).toBeNull();
    expect(midten()).toContain('Ib');
  });

  it('er den valgte en forfar, siger træet »Din forfar« og aldrig »dig« eller »din far«', () => {
    render(<MigRolleContext.Provider value="forfar"><Side /></MigRolleContext.Provider>);
    expect(within(traeet()).getByText('Din forfar')).toBeTruthy();
    expect(screen.queryByText('Dig')).toBeNull();
    fireEvent.click(kort('Otto')[0]);
    fireEvent.click(knap('I familie?'));
    expect(screen.getByText('Otto var Ibs far.')).toBeTruthy();
    expect(knap('Til din forfar')).toBeTruthy();
  });

  it('»I familie?« uden forbindelse siger det og viser intet slægtskab', () => {
    vis();
    fireEvent.click(knap('I familie?'));
    fireEvent.click(knap('Søg Ove'));
    expect(traeet().querySelectorAll('.paavej')).toHaveLength(0);
    expect(screen.getByRole('status').textContent).toMatch(/ingen/i);
  });

  it('en ane, der står to steder, kan følges ad begge veje, og den formodede siges med ord', () => {
    vis();
    fireEvent.click(knap('Til Slægt'));
    expect(kort('Gamle Jens')).toHaveLength(2);
    fireEvent.click(kort('Gamle Jens')[0]);
    fireEvent.click(knap('Vis begge veje'));
    const svar = screen.getByRole('status').textContent;
    expect(svar).toContain('Gamle Jens står to steder i dit stamtræ');
    expect(svar).toContain('formodet');
    expect(svar).not.toContain('Gamle Inger');
  });

  it('Følg mødrene går fra mor til mor', () => {
    vis();
    fireEvent.click(knap('Følg Ibs mødrene linje'));
    expect(screen.getByRole('status').textContent).toContain('Tre led op til Gamle Inger');
    expect([...traeet().querySelectorAll('.paavej')].map((k) => k.querySelector('b')!.textContent).sort()).toEqual(['Anna', 'Ellen', 'Gamle Inger', 'Ib']);
  });

  it('på telefonen samles de ældre led i grene, der åbnes én ad gangen', () => {
    vis({ smal: true });
    expect(kort('Hans')).toHaveLength(0);
    fireEvent.click(knap('Til Slægt'));
    fireEvent.click(knap(/^Farfars aner/));
    expect(within(screen.getByRole('group', { name: 'Grene' })).getByRole('button', { name: 'Farfars aner' }).getAttribute('aria-pressed')).toBe('true');
    expect(kort('Gamle Jens')).toHaveLength(1);
  });

  it('på telefonen får træet pladsen: personens linje kommer ved et tryk, og næste tryk åbner personsiden', () => {
    vis({ smal: true });
    const linjen = () => screen.queryByRole('group', { name: /^Valgt:/ });
    expect(linjen()).toBeNull();
    fireEvent.click(kort('Ib')[0]);
    expect(linjen()).toBeTruthy();
    expect(kald.onOpen).not.toHaveBeenCalled();
    fireEvent.click(kort('Ib')[0]);
    expect(kald.onOpen).toHaveBeenCalledWith('ib');
    fireEvent.click(knap('Til Slægt'));
    expect(linjen()).toBeNull();
  });

  it('piletasterne går mellem kortene', () => {
    vis();
    const ib = kort('Ib')[0];
    ib.focus();
    fireEvent.keyDown(ib, { key: 'ArrowRight' });
    expect(document.activeElement?.textContent).toContain('Karen');
  });

  it('»Kun i …« og en formentlig fejl i en udgave står på kortet', () => {
    const nr = (sourceId: string) => ({ sourceId, linje: 'V', nr: 1, nrLabel: null, stamtavle: true });
    const m: Model = {
      ...model, bogNrBy: { ib: [nr('20')], soes: [nr('10')], barn: [nr('10')] },
      udgaver: [{ sourceId: '20', label: 'DAA 2018-20', aar: 2018 }, { sourceId: '10', label: 'DAA 1939', aar: 1939 }],
      canonicalIdById: { soes: 'soes', barn: 'barn' },
      koordinatForPersonRaekke: { soes: { sourceId: '10', nr: null, side: '57', provenance: 'placement' }, barn: { sourceId: '10', nr: null, side: '58', provenance: 'placement' } },
      postMarkeringer: [{ fra: 'soes', til: 'barn', rolle: 'fejlpost_af' }],
    };
    vis({ model: m });
    expect(within(kort('Gerda')[0]).getByText('Formentlig fejl i DAA 1939').className).toContain('fejl');
    expect(within(kort('Ulla')[0]).getByText('Kun i DAA 1939').getAttribute('title')).toBe('Står i DAA 1939, men ikke i DAA 2018-20.');
  });

  describe('det, der kræver andre end slægten, venter', () => {
    // Siden omkring træet, mens resten er på vej: `ukendt` kendes ikke helt.
    function Venter({ ukendt, plads }: { ukendt: string; plads?: HTMLElement }) {
      const [venter, vent] = useState<Ventende | null>(null), [helt, setHelt] = useState(false);
      return <><button onClick={() => setHelt(true)}>Resten lander</button><Side panelPlads={plads} resten={{ helt, kender: (id) => helt || id !== ukendt, venter, henter: !!venter, fejlede: false, vent, proevIgen: vi.fn() }} /></>;
    }
    const aabn = (ukendt: string) => { Object.values(kald).forEach((f) => f.mockClear()); render(<Venter ukendt={ukendt} />); fireEvent.click(knap('Til Slægt')); };
    const veje = () => fireEvent.change(screen.getByLabelText('Aner, der står flere steder'), { target: { value: 'jens' } });
    it('flere veje til samme ane', () => {
      aabn('jens');
      veje();
      expect([screen.queryByText('Henter resten af stamtræet …') !== null, kald.onFocus.mock.calls.length]).toEqual([true, 0]);
      fireEvent.click(knap('Resten lander'));
      expect(screen.queryByText('Henter resten af stamtræet …')).toBeNull();
      expect(kald.onFocus).toHaveBeenCalledWith('jens');
    });
    it('en i personpanelets lister, som ikke står i træet', () => {
      const plads = document.body.appendChild(document.createElement('div'));
      try {
        Object.values(kald).forEach((f) => f.mockClear());
        render(<Venter ukendt="jens" plads={plads} />);
        fireEvent.click(kort('Hans')[0]);
        fireEvent.click(within(plads).getByRole('link', { name: 'Gamle Jens' }));
        expect([midten()!.includes('Ib'), screen.queryByRole('button', { name: '‹ Tilbage' }), kald.onFocus.mock.calls]).toEqual([true, null, [['ff']]]);
        fireEvent.click(knap('Resten lander'));
        expect([midten()!.includes('Gamle Jens'), kald.onFocus.mock.calls]).toEqual([true, [['ff'], ['jens']]]);
      } finally { plads.remove(); }
    });
    it('en gren, og den glemmes, når læseren folder noget ud eller går tilbage', () => {
      aabn('ff');
      fireEvent.change(screen.getByLabelText('Antal led op'), { target: { value: '4' } });
      fireEvent.click(knap('Vis i grene'));
      const gren = () => fireEvent.click(traeet().querySelector<HTMLElement>('button.st-gren, [data-noegle$="ff"] button')!);
      gren();
      expect(screen.queryByText('Henter resten af stamtræet …')).not.toBeNull();
      fireEvent.click(knap('‹ Tilbage'));
      expect(screen.queryByText('Henter resten af stamtræet …')).toBeNull();
      fireEvent.click(knap('Vis i grene'));
      gren();
      fireEvent.click(knap('Resten lander'));
      expect(screen.getByRole('group', { name: 'Grene' })).toBeTruthy();
    });
  });
});
