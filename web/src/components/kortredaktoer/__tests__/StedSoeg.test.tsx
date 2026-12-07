// @vitest-environment jsdom
import { cleanup, render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, expect, it, vi } from 'vitest';
import { StedsoegFejl, type StedHit, type soegSted } from '../../../data/stedsoeg';
import { StedSoeg } from '../StedSoeg';

afterEach(cleanup);

const naer: [number, number] = [11, 55];
const hit: StedHit = { navn: 'Testgård', type: 'herregård', omraade: 'Testsogn', lat: 55.5, lon: 11.25 };
const felt = () => screen.getByRole<HTMLInputElement>('textbox', { name: 'Søg sted på kortet' });

it('forudfylder navnet, søger på Enter og lader redaktøren vælge et krediteret resultat', async () => {
  const soeg = vi.fn<typeof soegSted>().mockResolvedValue([hit]);
  const onVaelg = vi.fn();
  render(<StedSoeg startTekst="Testgård" naer={naer} onVaelg={onVaelg} soeg={soeg} />);
  expect(felt().value).toBe('Testgård');
  expect(soeg).not.toHaveBeenCalled();
  await userEvent.type(felt(), '{Enter}');
  expect(soeg).toHaveBeenCalledExactlyOnceWith('Testgård', { naer });
  const resultat = await screen.findByRole('button', { name: 'Testgård · herregård · Testsogn' });
  expect(screen.getByText('Søgning: © OpenStreetMap')).toBeTruthy();
  await userEvent.click(resultat);
  expect(onVaelg).toHaveBeenCalledExactlyOnceWith(hit);
});

it('sender ingen opslag under indtastning eller ved blank søgning', async () => {
  const soeg = vi.fn<typeof soegSted>();
  render(<StedSoeg startTekst="" naer={null} onVaelg={vi.fn()} soeg={soeg} />);
  await userEvent.type(felt(), 'Testgård');
  await userEvent.clear(felt());
  await userEvent.type(felt(), '  {Enter}');
  expect(soeg).not.toHaveBeenCalled();
  expect(screen.queryByRole('alert')).toBeNull();
});

it('spærrer søgeknappen under opslaget og viser en besked ved tomt svar', async () => {
  let afslut!: (hits: StedHit[]) => void;
  const soeg = vi.fn<typeof soegSted>(() => new Promise((resolve) => { afslut = resolve; }));
  render(<StedSoeg startTekst="Testgård" naer={null} onVaelg={vi.fn()} soeg={soeg} />);
  const knap = screen.getByRole<HTMLButtonElement>('button', { name: 'Søg' });
  await userEvent.click(knap);
  expect(knap.disabled).toBe(true);
  afslut([]);
  expect(await screen.findByText('Intet fundet.')).toBeTruthy();
  expect(knap.disabled).toBe(false);
});

it('viser søgefejlen læsbart', async () => {
  const besked = 'Søgningen svarer ikke lige nu. Prøv igen om lidt.';
  const soeg = vi.fn<typeof soegSted>().mockRejectedValue(new StedsoegFejl(besked));
  render(<StedSoeg startTekst="Testgård" naer={null} onVaelg={vi.fn()} soeg={soeg} />);
  await userEvent.click(screen.getByRole('button', { name: 'Søg' }));
  expect((await screen.findByRole('alert')).textContent).toBe(besked);
});
