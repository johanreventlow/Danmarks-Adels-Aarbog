// @vitest-environment jsdom
// Ejerforholdets formular på personsiden (#552). Karakteriserer adfærden, så udskillelsen af den rene formular (2e) ikke
// ændrer den. Opdigtede data.
import { act, fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { PersonRelation } from '../../data/redaktionRead';

const mocks = vi.hoisted(() => ({ gentjek: vi.fn() }));
vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../samletData', async (o) => ({ ...(await o<typeof import('../samletData')>()), gentjekEjerforhold: mocks.gentjek }));

import { RetEjerforhold } from '../svar/EjerforholdForm';
import { ugemteFormularer } from '../../data/ugemt';
import { NY, relation, samlet } from './fixtur';

const gem = vi.fn();
const suppler = vi.fn();
const genhent = vi.fn();
const onGemt = vi.fn(async () => {});
const onLuk = vi.fn();

const vis = (raekker: PersonRelation[] = [relation(900402, NY, { periodeRaa: '1730–47' })]) => render(
  <RetEjerforhold raekker={raekker} navn="Eksempelgård" synlige={[NY]} samlet={samlet([], { relationer: raekker })}
    kontrakt={{ gem, forladSikkert: (f: () => void) => f() } as never} grundlag={null} udgaveNavn={() => null}
    genhentFejl={false} genhent={genhent} onGemt={onGemt} onLuk={onLuk} onGammel={vi.fn()}
    alt={{ linjer: [], rows: [] }} vistUdgave={null} henter={false} maalLeveaar={vi.fn()} onRetLinje={vi.fn()} navnPaa={() => ''} />,
);
const periode = () => screen.getByLabelText('Periode, som bogen skriver den (valgfri)') as HTMLInputElement;
const gemKnap = () => screen.getByRole('button', { name: 'Gem' });
const klikGem = () => act(async () => { fireEvent.click(gemKnap()); });

beforeEach(() => {
  vi.clearAllMocks();
  mocks.gentjek.mockResolvedValue('uaendret');
  gem.mockResolvedValue({ dryRun: false, suppler });
});

describe('personsiden_uaendret', () => {
  test('panelets tekster og felter; Gem er slået fra, til noget er ændret', () => {
    vis();
    expect(screen.getByRole('dialog', { name: 'Ret: Eksempelgård' })).toBeTruthy();
    expect((screen.getByRole('radio', { name: 'Vi har læst bogen forkert' }) as HTMLInputElement).checked).toBe(true);
    expect(screen.getByText('Retter vores afskrift, så den svarer til den trykte bog. Kilden er den samme.')).toBeTruthy();
    expect((screen.getByLabelText('Rolle') as HTMLSelectElement).value).toBe('ejer');
    expect(periode().value).toBe('1730–47');
    expect(gemKnap().getAttribute('aria-disabled')).toBe('true');
    expect(screen.getByRole('link', { name: 'Se ejerforholdet i den gamle visning' })).toBeTruthy();
  });

  test('Gem gentjekker, sender retEjerforhold, supplerer kvitteringen og lukker', async () => {
    vis();
    fireEvent.change(periode(), { target: { value: '1731–47' } });
    expect(ugemteFormularer()).toEqual([{ noegle: 'samlet:ejerforhold:900402', navn: 'Ejerforholdet til Eksempelgård' }]);
    await klikGem();
    expect(mocks.gentjek).toHaveBeenCalledTimes(1);
    expect(gem).toHaveBeenCalledWith({ art: 'retEjerforhold', subjektType: 'person', subjektId: NY, relationId: '900402',
      payload: { rolle: 'ejer', periodeRaw: '1731–47' } }, 'Ret ejerforhold', { onKonflikt: expect.any(Function) });
    expect(suppler).toHaveBeenCalledTimes(1);
    expect(onGemt).toHaveBeenCalledTimes(1);
    expect(ugemteFormularer()).toEqual([]);
  });

  test('øvetilstand: formularen bliver stående', async () => {
    gem.mockResolvedValue({ dryRun: true, suppler });
    vis();
    fireEvent.change(periode(), { target: { value: '1731–47' } });
    await klikGem();
    expect(onGemt).not.toHaveBeenCalled();
    expect(suppler).not.toHaveBeenCalled();
    expect(periode().value).toBe('1731–47');
  });

  test('ændret imens: intet sendes, siden hentes igen', async () => {
    mocks.gentjek.mockResolvedValue('aendret');
    vis();
    fireEvent.change(periode(), { target: { value: '1731–47' } });
    await klikGem();
    expect(gem).not.toHaveBeenCalled();
    expect(genhent).toHaveBeenCalledTimes(1);
    expect(screen.getByRole('alert').textContent).toBe('Ejerforholdet er ændret imens. Siden hentes igen…');
  });

  test('gentjekket fejler: intet sendes', async () => {
    mocks.gentjek.mockRejectedValue(new Error('nede'));
    vis();
    fireEvent.change(periode(), { target: { value: '1731–47' } });
    await klikGem();
    expect(gem).not.toHaveBeenCalled();
    expect(screen.getByRole('alert').textContent).toContain('Det kunne ikke kontrolleres, om ejerforholdet er ændret imens, så intet er sendt.');
  });

  test('to rækker: der vælges først; en række uden kilde kan ikke vælges', () => {
    vis([relation(900402, NY), relation(900403, NY, { rolle: 'medejer', rolleRaa: 'medejer', oprindelse: 'ingen' })]);
    expect(screen.getByRole('group', { name: 'Hvilket ejerforhold?' })).toBeTruthy();
    expect(screen.queryByLabelText('Rolle')).toBeNull();
    expect((screen.getByRole('radio', { name: 'medejer' }) as HTMLInputElement).disabled).toBe(true);
    expect(screen.getByText('Ejerforholdet har ingen kilde og kan ikke rettes her.')).toBeTruthy();
    fireEvent.click(screen.getByRole('radio', { name: 'ejer' }));
    expect((screen.getByLabelText('Rolle') as HTMLSelectElement).value).toBe('ejer');
  });
});
