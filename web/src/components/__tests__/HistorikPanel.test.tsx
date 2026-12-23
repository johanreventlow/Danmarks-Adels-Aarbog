// @vitest-environment jsdom
// Ændringshistorikken (#552): panelet viser `red_historik` i almindeligt dansk og har »Fortryd«. Det skriver aldrig selv:
// fortrydelsen går gennem `useFortryd`, som spørger først, når ændringen rører andet end den viste post.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { ComponentProps } from 'react';
import type { HistorikSaet } from '@daa/core';
import { HistorikPanel } from '../HistorikPanel';
import { useFortryd, type FortrydUdfald } from '../useFortryd';
import { hentHistorik } from '../../data/historik';
import { flerePoster, linje, post, saet } from '../../test/historikFixtur';

// Fuldt mock: den rigtige data/historik kalder databasen.
vi.mock('../../data/historik', () => ({ hentHistorik: vi.fn() }));
const hent = vi.mocked(hentHistorik);

type Udfoer = (s: HistorikSaet, force: boolean) => Promise<FortrydUdfald>;
type Props = Partial<Omit<ComponentProps<typeof HistorikPanel>, 'fortryd'>> & { udfoer?: Udfoer };
const ingen: Udfoer = async () => 'ok';
function Panel({ udfoer = ingen, ...props }: Props) {
  const { fortryd, dialog } = useFortryd(udfoer);
  return <><HistorikPanel type="person" id="-7" revision={0} {...props} fortryd={fortryd} />{dialog}</>;
}
const side = (saetListe: HistorikSaet[], naeste: number | null = null) => ({ saet: saetListe, naeste_foer_id: naeste });
const udsat = <T,>() => {
  let loes!: (v: T) => void;
  const loefte = new Promise<T>((r) => { loes = r; });
  return { loefte, loes };
};
const knap = (navn: string | RegExp) => screen.getByRole<HTMLButtonElement>('button', { name: navn });
const klikFortryd = async () => fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
const dialogen = () => screen.getByRole('dialog', { name: 'Fortryd ændringen?' });

beforeEach(() => {
  vi.clearAllMocks();
  window.history.pushState(null, '', '/redaktion/person/-7');
  hent.mockResolvedValue(side([saet()]));
});

describe('listen', () => {
  test('viser sætninger på dansk, resten som antal, status og ingen id\'er', async () => {
    hent.mockResolvedValue(side([
      saet({ id: 987601, linjer: [linje(), linje({ felt: 'levende', foer: 'true', efter: 'false' })], antal_linjer: 6,
        poster: [post(987654, 'Eksempel Et')] }),
      saet({ id: 987602, reverteret_af: 987603 }),
      saet({ id: 987604, handling: null, antal_poster: 12, poster: [post(987655)] }),
    ]));
    const { container } = render(<Panel id="987654" />);
    expect(await screen.findAllByText('Rettede køn: mand → kvinde')).toHaveLength(3);
    expect(screen.getByText('Rettede levende: ja → nej')).toBeTruthy();
    expect(screen.getByText('+ 4 ændringer mere')).toBeTruthy();
    expect(screen.getByText('Fortrudt')).toBeTruthy();
    expect(screen.getByText('Samlet ændring af 12 poster. Kan ikke fortrydes herfra.')).toBeTruthy();
    expect(screen.getAllByText(/^Eksempelredaktør · /)).toHaveLength(3);
    expect(screen.getAllByRole('button', { name: 'Fortryd' })).toHaveLength(1);
    expect(container.textContent).not.toMatch(/9876\d\d/);
    expect(hent).toHaveBeenCalledWith('person', '987654', null);
  });

  test('tom historik viser ærlig tom-tilstand', async () => {
    hent.mockResolvedValue(side([]));
    render(<Panel />);
    expect(await screen.findByText('Ingen ændringer registreret.')).toBeTruthy();
  });

  test('fejl ved hentning vises i panelet', async () => {
    hent.mockRejectedValue(new Error('Kun redaktion'));
    render(<Panel />);
    expect((await screen.findByRole('alert')).textContent).toBe('Kræver redaktør-rettigheder.');
  });

  test('vis_aeldre: næste side lægges til uden dubletter, og en genhentning beholder begge sider', async () => {
    const a = saet({ id: -3, linjer: [linje({ efter: 'A' })] });
    const b = saet({ id: -2, linjer: [linje({ efter: 'B' })] });
    const c = saet({ id: -1, linjer: [linje({ efter: 'C' })] });
    hent.mockImplementation(async (_t, _i, foer) => (foer == null ? side([a, b], -2) : side([b, c])));
    const { rerender } = render(<Panel />);
    fireEvent.click(await screen.findByRole('button', { name: 'Vis ældre' }));
    await screen.findByText('Rettede køn: mand → C');
    expect(screen.getAllByTestId('historik-raekke')).toHaveLength(3);
    expect(hent).toHaveBeenLastCalledWith('person', '-7', -2);
    expect(screen.queryByRole('button', { name: 'Vis ældre' })).toBeNull();
    rerender(<Panel revision={1} />);
    await waitFor(() => expect(hent).toHaveBeenCalledTimes(4));
    expect(screen.getAllByTestId('historik-raekke')).toHaveLength(3);
  });

  test('»Vis ældre« under en genhentning taber ikke den nyeste række', async () => {
    const gammel = saet({ id: -3, linjer: [linje({ efter: 'gammel' })] });
    const nyeste = saet({ id: -4, linjer: [linje({ efter: 'nyeste' })] });
    const aeldste = saet({ id: -1, linjer: [linje({ efter: 'ældste' })] });
    hent.mockResolvedValue(side([gammel], -3));
    const { rerender } = render(<Panel />);
    await screen.findByText('Rettede køn: mand → gammel');
    const genhentning = udsat<ReturnType<typeof side>>();
    const aeldre = udsat<ReturnType<typeof side>>();
    hent.mockImplementation((_t, _i, foer) => (foer == null ? genhentning.loefte : aeldre.loefte));
    rerender(<Panel revision={1} />);
    fireEvent.click(knap('Vis ældre'));
    await act(async () => genhentning.loes(side([nyeste, gammel], -3)));
    await act(async () => aeldre.loes(side([aeldste])));
    expect(screen.getByText('Rettede køn: mand → nyeste')).toBeTruthy();
    // Bagefter virker knappen på den nye liste.
    fireEvent.click(knap('Vis ældre'));
    await screen.findByText('Rettede køn: mand → ældste');
    expect(screen.getAllByTestId('historik-raekke')).toHaveLength(3);
  });

  test('»Vis ældre« efter en fejlet genhentning henter fra den viste liste og fjerner fejlen', async () => {
    const gammel = saet({ id: -3, linjer: [linje({ efter: 'gammel' })] });
    const aeldste = saet({ id: -1, linjer: [linje({ efter: 'ældste' })] });
    hent.mockResolvedValue(side([gammel], -3));
    const { rerender } = render(<Panel />);
    await screen.findByText('Rettede køn: mand → gammel');
    hent.mockRejectedValueOnce(new Error('Kun redaktion'));
    rerender(<Panel revision={1} />);
    await screen.findByRole('alert');
    expect(screen.getByText('Rettede køn: mand → gammel')).toBeTruthy();
    expect(knap('Vis ældre').disabled).toBe(false);
    hent.mockResolvedValue(side([aeldste]));
    fireEvent.click(knap('Vis ældre'));
    await screen.findByText('Rettede køn: mand → ældste');
    expect(hent).toHaveBeenLastCalledWith('person', '-7', -3);
    expect(screen.getAllByTestId('historik-raekke')).toHaveLength(2);
    expect(screen.queryByRole('alert')).toBeNull();
  });

  test('sent_svar_for_forrige_post: hverken første side eller »Vis ældre« lander på den nye post', async () => {
    const forste = udsat<ReturnType<typeof side>>();
    const gammel = saet({ id: -5, linjer: [linje({ efter: 'gammel post' })] });
    const ny = saet({ id: -6, linjer: [linje({ efter: 'ny post' })] });
    hent.mockImplementation((_t, id) => (id === '-7' ? forste.loefte : Promise.resolve(side([ny]))));
    const { rerender } = render(<Panel />);
    rerender(<Panel id="-8" />);
    await screen.findByText('Rettede køn: mand → ny post');
    await act(async () => forste.loes(side([gammel])));
    expect(screen.queryByText('Rettede køn: mand → gammel post')).toBeNull();

    const aeldre = udsat<ReturnType<typeof side>>();
    hent.mockImplementation((_t, id, foer) => (id !== '-7' ? Promise.resolve(side([ny]))
      : foer == null ? Promise.resolve(side([saet()], -900)) : aeldre.loefte));
    rerender(<Panel />);
    fireEvent.click(await screen.findByRole('button', { name: 'Vis ældre' }));
    rerender(<Panel id="-8" />);
    await screen.findByText('Rettede køn: mand → ny post');
    await act(async () => aeldre.loes(side([gammel])));
    expect(screen.queryByText('Rettede køn: mand → gammel post')).toBeNull();
    expect(screen.getAllByTestId('historik-raekke')).toHaveLength(1);
  });

  test('panel_genhentes_efter_gem: ny revision henter igen, og rækkerne står imens', async () => {
    const { rerender } = render(<Panel />);
    await screen.findByText('Rettede køn: mand → kvinde');
    const nyt = udsat<ReturnType<typeof side>>();
    hent.mockReturnValue(nyt.loefte);
    rerender(<Panel revision={1} />);
    expect(screen.getByText('Rettede køn: mand → kvinde')).toBeTruthy();
    expect(screen.queryByText('Henter historik…')).toBeNull();
    await act(async () => nyt.loes(side([saet({ id: -901, linjer: [linje({ efter: 'mand', foer: 'kvinde' })] }), saet()])));
    expect(screen.getByText('Rettede køn: kvinde → mand')).toBeTruthy();
  });

  test('tekstpublicering uden fortrydelsesret viser begrundelsen uden knap', async () => {
    hent.mockResolvedValue(side([saet({ tekstpublicering: [{ event_id: 'e1', event_type: 'reversal', source_record_ref: null,
      legacy_publication_ref: null, kan_fortrydes: false, blokering: 'Kan ikke rulles tilbage.' }] })]));
    render(<Panel />);
    expect(await screen.findByText('Kan ikke rulles tilbage.')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Fortryd' })).toBeNull();
  });
});

describe('»Fortryd«', () => {
  test('en_post_uden_dialog: den viste post fortrydes straks, uden tvang', async () => {
    const udfoer = vi.fn<Udfoer>().mockResolvedValue('ok');
    render(<Panel udfoer={udfoer} />);
    await klikFortryd();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(udfoer.mock.calls).toEqual([[saet(), false, expect.anything()]]);
  });

  test('der fortrydes det sæt, der blev klikket på', async () => {
    hent.mockResolvedValue(side([saet({ id: -1 }), saet({ id: -2 })]));
    const udfoer = vi.fn<Udfoer>().mockResolvedValue('ok');
    render(<Panel udfoer={udfoer} />);
    await screen.findAllByRole('button', { name: 'Fortryd' });
    fireEvent.click(screen.getAllByRole('button', { name: 'Fortryd' })[1]);
    expect(udfoer.mock.calls[0][0].id).toBe(-2);
  });

  test('flere_poster_dialog: 10 synlige, »Vis alle 12«, Annullér sender intet og frigiver knappen', async () => {
    hent.mockResolvedValue(side([flerePoster(12)]));
    const udfoer = vi.fn<Udfoer>().mockResolvedValue('ok');
    render(<Panel udfoer={udfoer} />);
    await klikFortryd();
    expect(within(dialogen()).getAllByRole('listitem')).toHaveLength(10);
    fireEvent.click(within(dialogen()).getByRole('button', { name: 'Vis alle 12' }));
    expect(within(dialogen()).getAllByRole('listitem')).toHaveLength(12);
    expect(within(dialogen()).getByRole('button', { name: 'Fortryd hele ændringen' })).toBeTruthy();
    fireEvent.click(within(dialogen()).getByRole('button', { name: 'Annullér' }));
    await waitFor(() => expect(knap('Fortryd').disabled).toBe(false));
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(udfoer).not.toHaveBeenCalled();
  });

  test('bekræftelsen sender ét kald for det viste sæt', async () => {
    hent.mockResolvedValue(side([flerePoster(2)]));
    const udfoer = vi.fn<Udfoer>().mockResolvedValue('ok');
    render(<Panel udfoer={udfoer} />);
    await klikFortryd();
    fireEvent.click(screen.getByRole('button', { name: 'Fortryd hele ændringen' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(udfoer.mock.calls).toEqual([[flerePoster(2), false, expect.anything()]]);
  });

  test('en anden post end den viste spørger med knappen »Fortryd«', async () => {
    hent.mockResolvedValue(side([saet({ poster: [post(-8, 'Eksempel Otte')] })]));
    render(<Panel />);
    await klikFortryd();
    expect(within(dialogen()).getByText('Eksempel Otte')).toBeTruthy();
    expect(within(dialogen()).getByRole('button', { name: 'Fortryd' })).toBeTruthy();
  });

  const tillaeg: Array<[string, string, string]> = [
    ['publicering_dialog_taeller', 'red_publicer_udgave', '3 personer sættes tilbage til ikke-publiceret.'],
    ['publicering_dialog_taeller', 'red_publicer_personer', '3 personer sættes tilbage til ikke-publiceret.'],
    ['samme_person_dialog', 'red_samme_som', 'Synligheden af de andre poster i gruppen kan ændre sig.'],
    ['samme_person_dialog', 'red_fjern_samme_som', 'Synligheden af de andre poster i gruppen kan ændre sig.'],
    ['flyt_barn_dialog', 'red_flyt_barn', 'Barnet flyttes tilbage til den familie, det kom fra.'],
  ];
  for (const [navn, handling, tekst] of tillaeg) {
    test(`${navn}: ${handling}`, async () => {
      hent.mockResolvedValue(side([flerePoster(3, { handling })]));
      render(<Panel />);
      await klikFortryd();
      expect(within(dialogen()).getByText(tekst)).toBeTruthy();
    });
  }

  test('et sideskift lukker dialogen uden kald', async () => {
    hent.mockResolvedValue(side([flerePoster(2)]));
    const udfoer = vi.fn<Udfoer>().mockResolvedValue('ok');
    render(<Panel udfoer={udfoer} />);
    await klikFortryd();
    await act(async () => { window.history.pushState(null, '', '/redaktion/person/-8'); window.dispatchEvent(new PopStateEvent('popstate')); });
    expect(screen.queryByRole('dialog')).toBeNull();
    await waitFor(() => expect(knap('Fortryd').disabled).toBe(false));
    expect(udfoer).not.toHaveBeenCalled();
  });

  test('konflikt_kraever_valg: tvang sendes kun efter »Fortryd alligevel«; Annullér sender intet', async () => {
    const udfoer = vi.fn<Udfoer>().mockResolvedValue('konflikt');
    const { rerender } = render(<Panel udfoer={udfoer} />);
    await klikFortryd();
    await screen.findByText(/Nyere ændring rører samme data/);
    // En genhentning (den afviste skrivning tæller også revision op) må ikke tage valget væk.
    rerender(<Panel udfoer={udfoer} revision={1} />);
    await waitFor(() => expect(hent).toHaveBeenCalledTimes(2));
    await act(async () => {});
    expect(screen.getByText(/Nyere ændring rører samme data/)).toBeTruthy();
    expect(udfoer).toHaveBeenCalledTimes(1);
    fireEvent.click(knap('Annullér'));
    expect(screen.queryByText(/Nyere ændring rører samme data/)).toBeNull();
    expect(udfoer.mock.calls.map((c) => c[1])).toEqual([false]);
    await klikFortryd();
    udfoer.mockResolvedValue('ok');
    fireEvent.click(await screen.findByRole('button', { name: 'Fortryd alligevel' }));
    await waitFor(() => expect(screen.queryByText(/Nyere ændring rører samme data/)).toBeNull());
    expect(udfoer.mock.calls.map((c) => c[1])).toEqual([false, false, true]);
  });

  test('er sættet fortrudt i den nye liste, forsvinder konfliktvalget', async () => {
    const udfoer = vi.fn<Udfoer>().mockResolvedValue('konflikt');
    const { rerender } = render(<Panel udfoer={udfoer} />);
    await klikFortryd();
    await screen.findByRole('button', { name: 'Fortryd alligevel' });
    hent.mockResolvedValue(side([saet({ reverteret_af: -950 })]));
    rerender(<Panel udfoer={udfoer} revision={1} />);
    await screen.findByText('Fortrudt');
    expect(screen.queryByRole('button', { name: 'Fortryd alligevel' })).toBeNull();
  });

  test('fælles travlhed spærrer Fortryd og et åbent konfliktvalg', async () => {
    const udfoer = vi.fn<Udfoer>().mockResolvedValue('konflikt');
    const { rerender } = render(<Panel udfoer={udfoer} />);
    await klikFortryd();
    await screen.findByText(/Nyere ændring rører samme data/);
    rerender(<Panel udfoer={udfoer} travl />);
    expect(knap('Fortryd alligevel').disabled).toBe(true);
    expect(knap('Annullér').disabled).toBe(true);
    rerender(<Panel udfoer={udfoer} />);
    expect(knap('Fortryd alligevel').disabled).toBe(false);
    expect(udfoer).toHaveBeenCalledTimes(1);
  });

  test('et sent udfald for en forrige post giver intet konfliktvalg på den nye', async () => {
    const svar = udsat<FortrydUdfald>();
    const udfoer: Udfoer = () => svar.loefte;
    const { rerender } = render(<Panel udfoer={udfoer} />);
    await klikFortryd();
    hent.mockResolvedValue(side([saet({ poster: [post(-8)] })]));
    rerender(<Panel udfoer={udfoer} id="-8" />);
    await screen.findByRole('button', { name: 'Fortryd' });
    await act(async () => svar.loes('konflikt'));
    expect(screen.queryByText(/Nyere ændring rører samme data/)).toBeNull();
    expect(knap('Fortryd').disabled).toBe(false);
  });
});
