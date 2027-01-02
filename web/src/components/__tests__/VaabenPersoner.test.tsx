// @vitest-environment jsdom
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import type { PersonVaabenKobling } from '@daa/core';
import { VaabenPersoner } from '../VaabenPersoner';

const personer = [{ id: '7', navn: 'Opdigtet Prøvesen', aar: '1701-1750' }, { id: '8', navn: 'Anden Prøvesen', aar: '' }];
const kobling: PersonVaabenKobling = { ejerType: 'person', ejerId: '7', vaabenId: '9',
  baerer: { relationId: '70', navn: 'Opdigtet Prøvesen', nedarves: true, slaegtIder: ['2'] } };
const gemt = { dryRun: false };
const vis = (run: ReturnType<typeof vi.fn>, koblinger = [kobling], vaabenId = '9') => {
  const onAendret = vi.fn();
  render(<VaabenPersoner vaabenId={vaabenId} koblinger={koblinger} personer={personer} run={run as never} onAendret={onAendret} />);
  return onAendret;
};
const udfyld = (soeg: string, knap: RegExp, rolle: string) => {
  fireEvent.change(screen.getByLabelText('Find person'), { target: { value: soeg } });
  fireEvent.click(screen.getByRole('button', { name: knap }));
  fireEvent.change(screen.getByLabelText('Våbnet gælder'), { target: { value: rolle } });
};

it('sætter våbnet på en person, når både person og omfang er valgt', async () => {
  const run = vi.fn().mockResolvedValue(gemt);
  const onAendret = vis(run);
  udfyld('anden', /Anden Prøvesen/, '');
  expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Sæt våben' }).disabled).toBe(true);
  fireEvent.change(screen.getByLabelText('Våbnet gælder'), { target: { value: 'vaaben_personligt' } });
  fireEvent.click(screen.getByRole('button', { name: 'Sæt våben' }));
  await waitFor(() => expect(onAendret).toHaveBeenCalledOnce());
  expect(run).toHaveBeenCalledExactlyOnceWith({ art: 'relation', subjektType: 'person', subjektId: '8',
    payload: { objektType: 'coat_of_arms', objektId: '9', rolle: 'vaaben_personligt' } }, 'Sæt våben på person');
});

it('erstatter: det nye gemmes, før det gamle fjernes; fejler det nye, røres det gamle ikke', async () => {
  const run = vi.fn().mockResolvedValueOnce(undefined).mockResolvedValue(gemt);
  const onAendret = vis(run, [kobling], '10');
  udfyld('opdigtet', /Opdigtet Prøvesen/, 'vaaben');
  expect(screen.getByText('Erstatter Opdigtet Prøvesens nuværende våben.')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Sæt våben' }));
  await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Sæt våben' }).disabled).toBe(false));
  expect(run).toHaveBeenCalledOnce();
  fireEvent.click(screen.getByRole('button', { name: 'Sæt våben' }));
  await waitFor(() => expect(onAendret).toHaveBeenCalledOnce());
  expect(run.mock.calls.map(([c]) => [c.art, c.relationId])).toEqual([['relation', undefined], ['relation', undefined], ['sletRelation', '70']]);
});

it('viser omfanget og fjerner våbnet; en øvelse ændrer ikke listen', async () => {
  const run = vi.fn().mockResolvedValueOnce({ dryRun: true }).mockResolvedValue(gemt);
  const onAendret = vis(run);
  expect(screen.getByText('Opdigtet Prøvesen og efterkommerne i mandslinjen')).toBeTruthy();
  const fjern = screen.getByRole<HTMLButtonElement>('button', { name: 'Fjern våbnet fra Opdigtet Prøvesen' });
  fireEvent.click(fjern);
  await waitFor(() => expect(fjern.closest('fieldset')!.disabled).toBe(false));
  expect(onAendret).not.toHaveBeenCalled();
  fireEvent.click(fjern);
  await waitFor(() => expect(onAendret).toHaveBeenCalledOnce());
  expect(run).toHaveBeenLastCalledWith({ art: 'sletRelation', subjektType: 'person', subjektId: '7', relationId: '70', relationsart: 'vaaben' }, 'Fjern våben fra person');
});
