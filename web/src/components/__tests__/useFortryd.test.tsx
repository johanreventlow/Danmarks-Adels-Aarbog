// @vitest-environment jsdom
// Den fælles fortrydelse (#552): hvornår der spørges, og hvad kalderen får tilbage, når der ikke svares ja.
import { act, fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import { useFortryd, type FortrydUdfald } from '../useFortryd';
import { flerePoster, saet } from '../../test/historikFixtur';

const udfoer = vi.fn(async (): Promise<FortrydUdfald> => 'ok');
let api!: ReturnType<typeof useFortryd>;
function Proeve() {
  api = useFortryd(udfoer);
  return <>{api.dialog}</>;
}
const valgt = { type: 'person', id: -7 };
const spoerg = (s = flerePoster(2), force?: boolean) => {
  let p!: Promise<FortrydUdfald>;
  act(() => { p = api.fortryd(s, valgt, force); });
  return p;
};

beforeEach(() => { vi.clearAllMocks(); window.history.pushState(null, '', '/redaktion/person/-7'); });

test('den viste post alene: udføres uden dialog', async () => {
  render(<Proeve />);
  await expect(spoerg(saet())).resolves.toBe('ok');
  expect(screen.queryByRole('dialog')).toBeNull();
  expect(udfoer).toHaveBeenCalledWith(saet(), false, expect.anything());
});

test('tvang spørger ikke igen', async () => {
  render(<Proeve />);
  await expect(spoerg(flerePoster(2), true)).resolves.toBe('ok');
  expect(screen.queryByRole('dialog')).toBeNull();
  expect(udfoer).toHaveBeenCalledWith(flerePoster(2), true, expect.anything());
});

test('bekræftet: udfaldet kommer fra udførelsen', async () => {
  udfoer.mockResolvedValueOnce('konflikt');
  render(<Proeve />);
  const p = spoerg();
  fireEvent.click(screen.getByRole('button', { name: 'Fortryd hele ændringen' }));
  await expect(p).resolves.toBe('konflikt');
});

test('Escape og afmontering giver »afbrudt« uden kald', async () => {
  const { unmount } = render(<Proeve />);
  const p = spoerg();
  fireEvent.keyDown(screen.getByRole('dialog'), { key: 'Escape' });
  await expect(p).resolves.toBe('afbrudt');
  const q = spoerg();
  unmount();
  await expect(q).resolves.toBe('afbrudt');
  expect(udfoer).not.toHaveBeenCalled();
});

test('et nyt spørgsmål afløser det gamle, som giver »afbrudt«', async () => {
  render(<Proeve />);
  const foerste = spoerg();
  spoerg(flerePoster(3));
  await expect(foerste).resolves.toBe('afbrudt');
  expect(screen.getByRole('button', { name: 'Fortryd hele ændringen' })).toBeTruthy();
});
