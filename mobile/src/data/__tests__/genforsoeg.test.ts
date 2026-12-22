// Spejl af webbens genforsoeg.ts (#444 §3). Falske timere, så ventetiden kan måles uden at suiten venter.
import { kanGaaOver, medGenforsoeg } from '../genforsoeg';

let warn: jest.SpyInstance;
beforeEach(() => { jest.useFakeTimers(); warn = jest.spyOn(console, 'warn').mockImplementation(() => {}); });
afterEach(() => { jest.useRealTimers(); warn.mockRestore(); });

test.each(['42P01', '42703', 'PGRST205', 'PGRST204', '42501'])('%s kan ikke gå over', (code) => {
  expect(kanGaaOver({ code })).toBe(false);
});

test.each([{ code: '57014' }, { code: '' }, { message: 'uden kode' }, new Error('net'), null, undefined])('%p kan gå over', (fejl) => {
  expect(kanGaaOver(fejl)).toBe(true);
});

test('lykkes første gang → ét kald, ingen ventetid og ingen advarsel', async () => {
  const kald = jest.fn().mockResolvedValue('ok');
  await expect(medGenforsoeg('noget', 500, kald)).resolves.toBe('ok');
  expect(kald).toHaveBeenCalledTimes(1);
  expect(jest.getTimerCount()).toBe(0);
  expect(warn).not.toHaveBeenCalled();
});

test('venter ventMs før det ene genforsøg og logger med opstartens præfiks', async () => {
  const kald = jest.fn().mockRejectedValueOnce({ code: '57014' }).mockResolvedValue('ok');
  const p = medGenforsoeg('noget', 500, kald);
  await jest.advanceTimersByTimeAsync(499);
  expect(kald).toHaveBeenCalledTimes(1);
  await jest.advanceTimersByTimeAsync(1);
  await expect(p).resolves.toBe('ok');
  expect(kald).toHaveBeenCalledTimes(2);
  expect(warn).toHaveBeenCalledWith('[loadFromSupabase] noget fejlede — prøver igen:', { code: '57014' });
});

test('to fejl → afviser med den sidste fejl', async () => {
  const kald = jest.fn().mockRejectedValueOnce({ code: '57014' }).mockRejectedValue({ code: '500' });
  await expect(medGenforsoeg('noget', 0, kald)).rejects.toEqual({ code: '500' });
  expect(kald).toHaveBeenCalledTimes(2);
});

test('proevIgen=false → ét forsøg, ingen ventetid', async () => {
  const kald = jest.fn().mockRejectedValue({ code: '42501' });
  await expect(medGenforsoeg('noget', 500, kald, kanGaaOver)).rejects.toEqual({ code: '42501' });
  expect(kald).toHaveBeenCalledTimes(1);
});
