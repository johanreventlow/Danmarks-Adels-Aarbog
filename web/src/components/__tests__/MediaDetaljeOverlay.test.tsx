// @vitest-environment jsdom
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MediaDetaljeOverlay as MediaDetaljeOverlayRaa, type MediaFletResultat } from '../MediaDetaljeOverlay';
import type { MediaFakta } from '../../data/media';
import { medBekraeft } from './spoergHarness';
import { ugemteFormularer } from '../../data/ugemt';
import { UgemtDialog } from '../UgemtDialog';

// Overlayet spørger gennem `spoerg`; i appen ejes dialogen af Arbejdsbord, her af en lille ramme med samme dialog.
const MediaDetaljeOverlay = medBekraeft(MediaDetaljeOverlayRaa);

const baseMedia = {
  id: '9223372036854775807', slags: 'foto', titel: 'Kopi', storagePath: 'large.jpg',
  kunstner: null, datering: null, rettighederStatus: 'ukendt', mimeType: 'image/jpeg',
  byteSize: 100, bredde: 10, hoejde: 20, originalFilnavn: 'kopi.jpg', uploadStatus: 'fjernet',
  maaPubliceres: false, createdAt: null, url: 'signed:large', thumbUrl: 'signed:thumb', sha256: null, primaer: false,
};
const candidate = { ...baseMedia, id: '9007199254740992', titel: 'Original', uploadStatus: 'klar' };
const noop = () => {};

function props(overrides: Record<string, unknown> = {}) {
  return {
    media: baseMedia,
    anvendelse: { afbildet: [], mentions: [] },
    fletKandidater: [candidate],
    // fakta/onGemFakta/onFjernFakta er REQUIRED props (Task 5 — strammet fra optionelle, se
    // MediaDetaljeOverlay.tsx). Default her til en tom, "indlæst" fakta-sats + no-op handlers, så
    // de øvrige describe-blokke (der ikke handler om kilde/beskrivelse) ikke skal kende til dem.
    fakta: {} as MediaFakta, onGemFakta: noop, onFjernFakta: noop,
    onClose: noop, onPreview: noop, onGemMetadata: noop, onGemRettigheder: noop,
    onFjern: noop, onSlet: noop, onGenopret: noop,
    ...overrides,
  };
}

describe('MediaDetaljeOverlay — sikker fletdialog', () => {
  it('har et associeret label på original-picker', () => {
    render(<MediaDetaljeOverlay {...props()} onFlet={async () => ({ kind: 'completed', lines: [] } as MediaFletResultat)} />);
    fireEvent.click(screen.getByRole('button', { name: 'Flet ind i…' }));
    expect(screen.getByLabelText('Original · beholdes')).toBeTruthy();
  });

  it('låser alle mutationer, genopret og dismiss mens fletningen kører', async () => {
    let resolve!: (value: MediaFletResultat) => void;
    const pending = new Promise<MediaFletResultat>((r) => { resolve = r; });
    const onFlet = vi.fn(() => pending);
    const onGenopret = vi.fn();
    const onClose = vi.fn();
    render(<MediaDetaljeOverlay {...props({ onFlet, onGenopret, onClose })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Flet ind i…' }));
    const original = screen.getByLabelText('Original · beholdes') as HTMLSelectElement;
    fireEvent.change(original, { target: { value: candidate.id } });
    fireEvent.click(screen.getByRole('button', { name: 'Kør blød flet' }));
    await waitFor(() => expect(onFlet).toHaveBeenCalledTimes(1));

    expect(original.disabled).toBe(true);
    expect(screen.getByDisplayValue('Kopi').matches(':disabled')).toBe(true);
    expect(screen.getByRole('button', { name: 'Genopret' }).matches(':disabled')).toBe(true);
    expect((screen.getByRole('button', { name: '×' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByRole('button', { name: 'Genopret' }));
    fireEvent.click(screen.getByRole('button', { name: '×' }));
    expect(onGenopret).not.toHaveBeenCalled();
    expect(onClose).not.toHaveBeenCalled();

    resolve({ kind: 'completed', lines: [] } as MediaFletResultat);
    await waitFor(() => expect(original.disabled).toBe(false));
  });

  it('øvelsesresultatet viser trinnene på dansk; RPC-navnene står kun foldet under »Teknisk« (#552)', async () => {
    const onFlet = vi.fn().mockResolvedValue({ kind: 'dry-run', lines: ['Flyt kopi #7 til papirkurven'],
      teknisk: ['Flyt kopi #7 til papirkurven: rpc red_fjern_media'] });
    render(<MediaDetaljeOverlay {...props({ onFlet })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Flet ind i…' }));
    fireEvent.change(screen.getByLabelText('Original · beholdes'), { target: { value: candidate.id } });
    fireEvent.click(screen.getByRole('button', { name: 'Kør blød flet' }));
    const trin = await screen.findByText('Flyt kopi #7 til papirkurven');
    expect(trin.closest('details')).toBeNull();
    const teknisk = screen.getByText(/rpc red_fjern_media/).closest('details') as HTMLDetailsElement;
    expect(teknisk.open).toBe(false);
  });

  it('viser et ændret autoritativt mention-snapshot og kræver et nyt klik', async () => {
    const changed = [{ kildeType: 'narrative', kildeId: '9223372036854775807', subjektNavn: 'Ny person' }];
    const onFlet = vi.fn()
      .mockResolvedValueOnce({ kind: 'mentions-changed', mentions: changed })
      .mockResolvedValueOnce({ kind: 'completed', lines: ['færdig'] });
    render(<MediaDetaljeOverlay {...props({ onFlet })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Flet ind i…' }));
    fireEvent.change(screen.getByLabelText('Original · beholdes'), { target: { value: candidate.id } });
    fireEvent.click(screen.getByRole('button', { name: 'Kør blød flet' }));

    expect(await screen.findByText(/Mentions er ændret siden din første gennemgang/)).toBeTruthy();
    expect(screen.getByText(/narrative #9223372036854775807 på Ny person/)).toBeTruthy();
    expect(onFlet).toHaveBeenCalledTimes(1);
    fireEvent.click(screen.getByRole('button', { name: 'Gennemgået — kør blød flet' }));
    await waitFor(() => expect(onFlet).toHaveBeenCalledTimes(2));
    expect(onFlet.mock.calls[1][1]).toEqual(changed);
  });

  it('låser også preview-navigation mens fletningen kører', async () => {
    let resolve!: (value: MediaFletResultat) => void;
    const pending = new Promise<MediaFletResultat>((r) => { resolve = r; });
    const onPreview = vi.fn();
    render(<MediaDetaljeOverlay {...props({
      media: { ...baseMedia, uploadStatus: 'klar' }, onPreview, onFlet: () => pending,
    })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Flet ind i…' }));
    fireEvent.change(screen.getByLabelText('Original · beholdes'), { target: { value: candidate.id } });
    fireEvent.click(screen.getByRole('button', { name: 'Kør blød flet' }));
    // Review 37 W8: forhåndsvisningen er en knap, der slås fra under fletningen.
    const preview = screen.getByRole('button', { name: 'Vis Kopi i fuld størrelse' }) as HTMLButtonElement;
    await waitFor(() => expect(preview.disabled).toBe(true));
    fireEvent.click(preview);
    expect(onPreview).not.toHaveBeenCalled();
    await act(async () => resolve({ kind: 'completed', lines: [] }));
  });

  it('flet-advarslen nævner at metadata-fakta på kopien ikke flyttes (MM-04)', () => {
    render(<MediaDetaljeOverlay {...props()} onFlet={async () => ({ kind: 'completed', lines: [] } as MediaFletResultat)} />);
    expect(screen.getByText(/Metadata-fakta på kopien flyttes ikke og bliver stående/)).toBeTruthy();
  });
});

// Task 4 (medie-metadata): kilde/beskrivelse-feltgrupper + præudfyld (MM-03/MM-11/MM-12).
const fv = (factId: string, vaerdi: string): MediaFakta[keyof MediaFakta] =>
  ({ factId, vaerdi, dateMin: null, dateMax: null, dateQualifier: null, dateRaw: null });

function faktaProps(fakta: MediaFakta | undefined, overrides: Record<string, unknown> = {}) {
  return props({ fakta, onGemFakta: noop, onFjernFakta: noop, ...overrides });
}

describe('MediaDetaljeOverlay — kilde og beskrivelse', () => {
  it('præudfylder kilde-felter fra fakta-prop', () => {
    render(<MediaDetaljeOverlay {...faktaProps({ kilde_url: fv('10', 'https://x') })} />);
    expect((screen.getByLabelText('Kilde-URL') as HTMLInputElement).value).toBe('https://x');
  });

  it('viser henter-tilstand og ingen gem-knap når fakta ikke er indlæst', () => {
    render(<MediaDetaljeOverlay {...faktaProps(undefined)} />);
    expect(screen.getByText('Henter kildefelter…')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Gem kilde & beskrivelse' })).toBeNull();
  });

  it('Gem er disabled uden ændringer', () => {
    render(<MediaDetaljeOverlay {...faktaProps({ fotograf: fv('77', 'Sönke Ehlert') })} />);
    expect((screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('Gem sender kun ændrede felter', () => {
    const onGemFakta = vi.fn();
    render(<MediaDetaljeOverlay {...faktaProps({ kilde_institution: fv('4', 'Det Kgl. Bibliotek') }, { onGemFakta })} />);
    fireEvent.change(screen.getByLabelText('Fotograf'), { target: { value: 'Sönke Ehlert' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));
    expect(onGemFakta).toHaveBeenCalledWith([{ faktatype: 'fotograf', vaerdi: 'Sönke Ehlert' }], '');
  });

  it('tømt felt der havde værdi medtages IKKE i payload', () => {
    const onGemFakta = vi.fn();
    render(<MediaDetaljeOverlay {...faktaProps({ fotograf: fv('77', 'Sönke Ehlert') }, { onGemFakta })} />);
    fireEvent.change(screen.getByLabelText('Fotograf'), { target: { value: '' } });
    fireEvent.change(screen.getByLabelText('Teknik'), { target: { value: 'Daguerreotypi' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));
    expect(onGemFakta).toHaveBeenCalledWith([{ faktatype: 'teknik', vaerdi: 'Daguerreotypi' }], '');
  });

  it('Fjern kalder onFjernFakta med factId', () => {
    const onFjernFakta = vi.fn();
    render(<MediaDetaljeOverlay {...faktaProps({ fotograf: fv('77', 'Sönke Ehlert') }, { onFjernFakta })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Fjern Fotograf' }));
    expect(onFjernFakta).toHaveBeenCalledWith('77');
  });

  it('ugyldig kilde_url giver fejl og udelades af payload (MM-11)', () => {
    const onGemFakta = vi.fn();
    render(<MediaDetaljeOverlay {...faktaProps({}, { onGemFakta })} />);
    fireEvent.change(screen.getByLabelText('Kilde-URL'), { target: { value: 'ftp://arkiv.dk/x' } });
    fireEvent.change(screen.getByLabelText('Fotograf'), { target: { value: 'Sönke Ehlert' } });
    expect(screen.getByText(/Kilde-URL skal starte med http:\/\/ eller https:\/\//)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));
    expect(onGemFakta).toHaveBeenCalledWith([{ faktatype: 'fotograf', vaerdi: 'Sönke Ehlert' }], '');
  });

  it('datering sender rå tekst + kvalifikator med kanonisk engelsk value og dansk label (MM-07)', () => {
    const onGemFakta = vi.fn();
    render(<MediaDetaljeOverlay {...faktaProps({}, { onGemFakta })} />);
    const select = screen.getByLabelText('Datering kvalifikator') as HTMLSelectElement;
    expect([...select.options].map((o) => [o.value, o.text])).toEqual([
      ['', 'ikke sat'], ['about', 'ca.'], ['before', 'før'], ['after', 'efter'],
    ]);
    fireEvent.change(screen.getByLabelText('Datering (rå tekst)'), { target: { value: 'ca. 1850' } });
    fireEvent.change(select, { target: { value: 'about' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));
    expect(onGemFakta).toHaveBeenCalledWith([
      { faktatype: 'datering', vaerdi: 'ca. 1850', dateMin: null, dateMax: null, dateQualifier: 'about' },
    ], '');
  });

  it('kildenote sendes med som fritekst', () => {
    const onGemFakta = vi.fn();
    render(<MediaDetaljeOverlay {...faktaProps({}, { onGemFakta })} />);
    fireEvent.change(screen.getByLabelText('Fotograf'), { target: { value: 'Sönke Ehlert' } });
    fireEvent.change(screen.getByLabelText('Kildenote'), { target: { value: 'Arkivets e-mail 2026-08-01' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));
    expect(onGemFakta).toHaveBeenCalledWith([{ faktatype: 'fotograf', vaerdi: 'Sönke Ehlert' }], 'Arkivets e-mail 2026-08-01');
  });

  it('gamle rettighedsfelter præudfyldes fra fakta (MM-12)', () => {
    render(<MediaDetaljeOverlay {...faktaProps({ licens: fv('5', 'CC-BY-4.0'), kildehenvisning: fv('6', 'DAA 1939') })} />);
    expect(screen.getByDisplayValue('CC-BY-4.0')).toBeTruthy();
    expect(screen.getByDisplayValue('DAA 1939')).toBeTruthy();
  });

  it('Gem rettigheder sender IKKE uændrede fritekstfelter (MM-03)', () => {
    const onGemRettigheder = vi.fn();
    render(<MediaDetaljeOverlay {...faktaProps({ licens: fv('5', 'CC-BY-4.0') }, { onGemRettigheder })} />);
    fireEvent.click(screen.getByRole('button', { name: 'licenseret' }));
    fireEvent.click(screen.getByRole('button', { name: 'Gem rettigheder' }));
    expect(onGemRettigheder).toHaveBeenCalledTimes(1);
    const payload = onGemRettigheder.mock.calls[0][0];
    expect(payload.status).toBe('licenseret');
    expect(payload).not.toHaveProperty('licens');
    expect(payload).not.toHaveProperty('kildehenvisning');
    expect(payload).not.toHaveProperty('gengivelsestilladelse');
  });

  it('Gem rettigheder sender et ÆNDRET fritekstfelt', () => {
    const onGemRettigheder = vi.fn();
    render(<MediaDetaljeOverlay {...faktaProps({ licens: fv('5', 'CC-BY-4.0') }, { onGemRettigheder })} />);
    fireEvent.change(screen.getByDisplayValue('CC-BY-4.0'), { target: { value: 'CC0' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem rettigheder' }));
    expect(onGemRettigheder.mock.calls[0][0].licens).toBe('CC0');
  });
});

describe('MediaDetaljeOverlay — våbenmærke', () => {
  const afbildet = { type: 'coat_of_arms', id: '9', navn: 'Månegran-våbenet', relationId: '4', primaer: false };

  it.each([
    { maerke: false, knap: 'Sæt som mærke', mediaId: '7' },
    { maerke: true, knap: 'Fjern mærke-valg', mediaId: null },
  ])('$knap på et klart våbenbillede', async ({ maerke, knap, mediaId }) => {
    const onSaetVaabenmaerke = vi.fn().mockResolvedValue(undefined);
    render(<MediaDetaljeOverlay {...props({
      media: { ...baseMedia, id: '7', uploadStatus: 'klar' },
      anvendelse: { afbildet: [{ ...afbildet, maerke }], mentions: [] },
    })} onSaetVaabenmaerke={onSaetVaabenmaerke} />);

    expect(Boolean(screen.queryByText('Mærke'))).toBe(maerke);
    fireEvent.click(screen.getByRole('button', { name: knap }));
    await waitFor(() => expect(onSaetVaabenmaerke).toHaveBeenCalledExactlyOnceWith('9', mediaId));
  });

  it.each([['fjernet', 'coat_of_arms'], ['klar', 'person']])('tilbyder intet mærkevalg for %s / %s', (uploadStatus, type) => {
    render(<MediaDetaljeOverlay {...props({
      media: { ...baseMedia, uploadStatus },
      anvendelse: { afbildet: [{ ...afbildet, type, maerke: false }], mentions: [] },
    })} onSaetVaabenmaerke={vi.fn()} />);
    expect(screen.queryByRole('button', { name: 'Sæt som mærke' })).toBeNull();
  });
});

// Opgave 5 (#552): billedvinduet spørger én gang ved sletning, og når en fil er valgt til erstatning.
describe('MediaDetaljeOverlay — spørg først', () => {
  const klarMedia = { ...baseMedia, uploadStatus: 'klar', titel: 'Testfoto' };
  const aaben = () => screen.findByRole('dialog');

  it('slet billede (ikke i brug): dialogen spørger, Annullér sender intet, bekræft sender ét kald', async () => {
    const onSlet = vi.fn().mockResolvedValue(undefined);
    render(<MediaDetaljeOverlay {...props({ media: klarMedia, onSlet })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Slet billede' }));
    let d = await aaben();
    expect(within(d).getByRole('heading', { name: 'Slet billedet?' })).toBeTruthy();
    expect(d.textContent).toContain('Testfoto');
    expect(d.textContent).toContain('Kan genoprettes med »Genopret«.');
    expect(onSlet).not.toHaveBeenCalled();
    expect(document.activeElement).toBe(within(d).getByRole('button', { name: 'Annullér' }));
    fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(onSlet).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Slet billede' }));
    d = await aaben();
    fireEvent.click(within(d).getByRole('button', { name: 'Slet billedet' }));
    await waitFor(() => expect(onSlet).toHaveBeenCalledTimes(1));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  it('slet billede (i brug): ét klik åbner dialogen med advarslen; det gamle dobbeltklik-mønster er væk', async () => {
    const onSlet = vi.fn().mockResolvedValue(undefined);
    render(<MediaDetaljeOverlay {...props({
      media: klarMedia, onSlet,
      anvendelse: { afbildet: [{ type: 'person', id: '9', navn: 'Anna Eksempel', relationId: '4', primaer: false }],
        mentions: [{ kildeType: 'narrative', kildeId: '-60', subjektNavn: 'Bent Eksempel' }] },
    })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Slet billede' }));
    const d = await aaben();
    expect(d.textContent).toContain('Bruges på 1 tilknytning og i 1 narrativ — slet alligevel? Mentions bliver stående som inaktive tokens.');
    expect(onSlet).not.toHaveBeenCalled();
    // Knappen i vinduet skifter ikke længere tekst til advarslen, og et andet klik på den sletter ikke.
    const knap = screen.getByRole('button', { name: 'Slet billede' });
    expect(knap.textContent).toBe('Slet billede');
    expect(knap.getAttribute('title')).toBeNull();
    fireEvent.click(knap);
    expect(onSlet).not.toHaveBeenCalled();
  });

  it('Escape i dialogen lukker kun dialogen, ikke billedvinduet', async () => {
    const onClose = vi.fn(); const onSlet = vi.fn();
    render(<MediaDetaljeOverlay {...props({ media: klarMedia, onClose, onSlet })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Slet billede' }));
    await aaben();
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(onClose).not.toHaveBeenCalled();
    expect(onSlet).not.toHaveBeenCalled();
    expect(screen.getByRole('button', { name: 'Slet billede' })).toBeTruthy();
  });

  it('et klik i dialogen lukker ikke billedvinduet', async () => {
    const onClose = vi.fn();
    render(<MediaDetaljeOverlay {...props({ media: klarMedia, onClose })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Slet billede' }));
    const d = await aaben();
    fireEvent.click(d); // klik inde i dialogen
    fireEvent.click(d.parentElement!); // klik på dialogens baggrund = Annullér
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(onClose).not.toHaveBeenCalled();
  });

  describe('erstat fil', () => {
    const fil = () => new File(['x'], 'nyt-billede.jpg', { type: 'image/jpeg' });
    const filfelt = () => document.querySelector('input[type="file"]') as HTMLInputElement;

    it('spørger, når filen er valgt, og sender først ved bekræftelse', async () => {
      const onErstatFil = vi.fn().mockResolvedValue(undefined);
      render(<MediaDetaljeOverlay {...props({ media: klarMedia, onErstatFil })} />);
      const f = fil();
      await userEvent.upload(filfelt(), f);
      const d = await aaben();
      expect(within(d).getByRole('heading', { name: 'Erstat billedet alle steder?' })).toBeTruthy();
      expect(d.textContent).toContain('nyt-billede.jpg');
      expect(d.textContent).toContain('Kan ikke fortrydes med en knap. Det gamle billede kan lægges ind igen som ny fil.');
      expect(onErstatFil).not.toHaveBeenCalled();
      fireEvent.click(within(d).getByRole('button', { name: 'Erstat billedet' }));
      await waitFor(() => expect(onErstatFil).toHaveBeenCalledTimes(1));
      expect(onErstatFil.mock.calls[0][0]).toBe(f);
      await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    });

    it('annulleret filvalg rydder filfeltet, så samme fil kan vælges igen', async () => {
      const onErstatFil = vi.fn().mockResolvedValue(undefined);
      render(<MediaDetaljeOverlay {...props({ media: klarMedia, onErstatFil })} />);
      const f = fil();
      await userEvent.upload(filfelt(), f);
      fireEvent.click(within(await aaben()).getByRole('button', { name: 'Annullér' }));
      expect(screen.queryByRole('dialog')).toBeNull();
      expect(onErstatFil).not.toHaveBeenCalled();
      expect(filfelt().files).toHaveLength(0);
      expect(filfelt().value).toBe('');
      // Samme fil igen: browseren melder en ændring, og dialogen spørger påny.
      await userEvent.upload(filfelt(), f);
      const d = await aaben();
      fireEvent.click(within(d).getByRole('button', { name: 'Erstat billedet' }));
      await waitFor(() => expect(onErstatFil).toHaveBeenCalledTimes(1));
      expect(onErstatFil.mock.calls[0][0]).toBe(f);
    });

    // M7: »Erstat fil…« er en rigtig knap, der åbner filvælgeren; fokus kan derfor vende tilbage dertil efter »Annullér«.
    it('er en knap, der åbner filvælgeren, og fokus vender tilbage til den efter Annullér', async () => {
      const onErstatFil = vi.fn().mockResolvedValue(undefined);
      render(<MediaDetaljeOverlay {...props({ media: klarMedia, onErstatFil })} />);
      const knap = screen.getByRole('button', { name: 'Erstat fil…' });
      const aabnVaelger = vi.spyOn(filfelt(), 'click').mockImplementation(() => {});
      fireEvent.click(knap);
      expect(aabnVaelger).toHaveBeenCalledTimes(1);
      knap.focus();
      fireEvent.change(filfelt(), { target: { files: [fil()] } });
      const d = await aaben();
      fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
      expect(screen.queryByRole('dialog')).toBeNull();
      expect(document.activeElement).toBe(knap);
      expect(onErstatFil).not.toHaveBeenCalled();
    });
  });
});

// Rettelsesrunde 1 (S1): permanent sletning af filerne spørger i dialogen, ikke med et dobbeltklik.
describe('MediaDetaljeOverlay — slet permanent spørger først', () => {
  const preview = (over: Record<string, unknown> = {}) => ({
    uploadStatus: 'fjernet', kanUdrenses: true, blokeringer: [], antalTilknytninger: 0, antalMentions: 0, antalFakta: 0,
    antalStories: 0, antalNarrativer: 0, antalNoter: 0, antalForslag: 0, tilknytninger: [], mentions: [], fakta: [], stories: [],
    narrativer: [], noter: [], forslag: [], stier: [{ bucket: 'media', sti: 'a.jpg', kilde: 'large' }, { bucket: 'media', sti: 'b.jpg', kilde: 'thumb' }], ...over,
  });
  const aabn = () => screen.findByRole('dialog');

  it('et klik spørger med antal filer; Annullér sletter intet; bekræft sletter én gang', async () => {
    const onUdrens = vi.fn().mockResolvedValue(undefined);
    render(<MediaDetaljeOverlay {...props({ onUdrens, udrensPreview: preview() })} />);
    const knap = screen.getByRole('button', { name: 'Slet permanent…' });
    fireEvent.click(knap);
    let d = await aabn();
    expect(within(d).getByRole('heading', { name: 'Slet billedet permanent?' })).toBeTruthy();
    expect(d.textContent).toContain('2 fil(er) slettes permanent — bytes kan IKKE genskabes.');
    expect(d.textContent).toContain('Kan ikke fortrydes.');
    expect(document.activeElement).toBe(within(d).getByRole('button', { name: 'Annullér' }));
    expect(onUdrens).not.toHaveBeenCalled();
    // Knappen i vinduet bliver ikke til advarslen, og et nyt klik sletter ikke.
    expect(screen.getByRole('button', { name: 'Slet permanent…' }).textContent).toBe('Slet permanent…');
    fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(onUdrens).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Slet permanent…' }));
    d = await aabn();
    const bekraeft = within(d).getByRole('button', { name: 'Slet permanent' });
    fireEvent.click(bekraeft); fireEvent.click(bekraeft);
    await waitFor(() => expect(onUdrens).toHaveBeenCalledTimes(1));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(onUdrens).toHaveBeenCalledTimes(1);
  });

  it('to hurtige klik på knappen sletter ikke', async () => {
    const onUdrens = vi.fn().mockResolvedValue(undefined);
    render(<MediaDetaljeOverlay {...props({ onUdrens, udrensPreview: preview() })} />);
    const knap = screen.getByRole('button', { name: 'Slet permanent…' });
    fireEvent.click(knap); fireEvent.click(knap);
    await aabn();
    expect(onUdrens).not.toHaveBeenCalled();
  });

  it('forhåndsvisningen (dry-run) skal være hentet, før der kan spørges; blokeret udrensning kan ikke åbne dialogen', async () => {
    const onUdrens = vi.fn();
    const { rerender } = render(<MediaDetaljeOverlay {...props({ onUdrens, udrensPreview: undefined })} />);
    expect((screen.getByRole('button', { name: 'Kontrollerer…' }) as HTMLButtonElement).disabled).toBe(true);
    rerender(<MediaDetaljeOverlay {...props({ onUdrens, udrensPreview: preview({ kanUdrenses: false, blokeringer: ['Bruges i en publiceret historie'] }) })} />);
    const blokeret = screen.getByRole('button', { name: 'Slet permanent (blokeret)' }) as HTMLButtonElement;
    expect(blokeret.disabled).toBe(true);
    fireEvent.click(blokeret);
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(onUdrens).not.toHaveBeenCalled();
  });
});

// Opgave 7A (#552): hvert felt i billedvinduet melder sig for sig, og nye data overskriver kun uændrede felter.
describe('MediaDetaljeOverlay — ugemte ændringer', () => {
  const billede = { ...baseMedia, id: '-71', titel: 'Opdigtet foto', uploadStatus: 'klar' };
  const ugemte = () => ugemteFormularer().map((f) => f.noegle);
  const vaerdi = (navn: string) => (screen.getByLabelText(navn) as HTMLInputElement).value;
  const skriv = (navn: string, v: string) => fireEvent.change(screen.getByLabelText(navn), { target: { value: v } });
  const gemFakta = () => fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));
  const p = (over: Record<string, unknown> = {}) => props({ media: billede, ...over });

  it('åbn: ingen; skriv: feltet; sæt tilbage: ingen — for metadata, kilde, datering og rettigheder', () => {
    render(<MediaDetaljeOverlay {...p({ fakta: { fotograf: fv('1', 'Opdigtet fotograf'), licens: fv('2', 'Opdigtet licens') } })} />);
    expect(ugemte()).toEqual([]);
    const proev = (el: HTMLElement, ny: string, noegle: string) => {
      const foer = (el as HTMLInputElement).value;
      fireEvent.change(el, { target: { value: ny } });
      expect(ugemte()).toEqual([noegle]);
      fireEvent.change(el, { target: { value: foer } });
      expect(ugemte()).toEqual([]);
    };
    proev(screen.getByDisplayValue('Opdigtet foto'), 'Ny titel', 'billede:-71:titel');
    proev(screen.getByLabelText('Fotograf'), 'Ny fotograf', 'billede:-71:fotograf');
    proev(screen.getByLabelText('Datering tidligst'), '1801-01-01', 'billede:-71:vaerk_datering');
    proev(screen.getByDisplayValue('Opdigtet licens'), 'Ny licens', 'billede:-71:licens');
    fireEvent.click(screen.getByRole('checkbox', { name: 'Må publiceres' }));
    expect(ugemte()).toEqual(['billede:-71:maa_publiceres']);
    expect(ugemteFormularer()[0].navn).toBe('Billede »Opdigtet foto«: Må publiceres');
  });

  it('metadata: øvelse (false) → stadig ugemt; gemt (true) → ikke ugemt, og felterne er låst imens', async () => {
    let loes!: (v: boolean) => void;
    const onGemMetadata = vi.fn().mockResolvedValueOnce(false).mockReturnValueOnce(new Promise<boolean>((r) => { loes = r; }));
    render(<MediaDetaljeOverlay {...p({ onGemMetadata })} />);
    const titel = screen.getByDisplayValue('Opdigtet foto') as HTMLInputElement;
    fireEvent.change(titel, { target: { value: 'Ny titel' } });
    const gem = () => fireEvent.click(screen.getByRole('button', { name: 'Gem metadata' }));
    gem();
    await waitFor(() => expect(titel.matches(':disabled')).toBe(false));
    expect(ugemte()).toEqual(['billede:-71:titel']);
    gem();
    expect(titel.matches(':disabled')).toBe(true);
    expect(screen.getByLabelText('Fotograf').matches(':disabled')).toBe(false); // kun den sektion, der gemmes
    await act(async () => loes(true));
    expect(ugemte()).toEqual([]);
    expect(titel.value).toBe('Ny titel');
    expect((screen.getByRole('button', { name: 'Gem metadata' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('rettigheder: gemt rydder licens og status; et tømt felt sendes ikke og er stadig ugemt', async () => {
    const onGemRettigheder = vi.fn().mockResolvedValue(true);
    render(<MediaDetaljeOverlay {...p({ onGemRettigheder, fakta: { licens: fv('2', 'Opdigtet licens'), kildehenvisning: fv('3', 'Opdigtet henvisning') } })} />);
    fireEvent.click(screen.getByRole('button', { name: 'licenseret' }));
    fireEvent.change(screen.getByDisplayValue('Opdigtet licens'), { target: { value: 'Ny licens' } });
    fireEvent.change(screen.getByDisplayValue('Opdigtet henvisning'), { target: { value: '' } });
    expect(ugemte().sort()).toEqual(['billede:-71:kildehenvisning', 'billede:-71:licens', 'billede:-71:status']);
    fireEvent.click(screen.getByRole('button', { name: 'Gem rettigheder' }));
    await waitFor(() => expect(ugemte()).toEqual(['billede:-71:kildehenvisning']));
    expect(onGemRettigheder.mock.calls[0][0]).toMatchObject({ status: 'licenseret', licens: 'Ny licens' });
    expect(onGemRettigheder.mock.calls[0][0].kildehenvisning).toBeUndefined();
  });

  it('et tømt felt gemmes ikke: ved feltet står, at »Fjern« skal bruges, og knappen findes (M1)', () => {
    const onFjernFakta = vi.fn();
    render(<MediaDetaljeOverlay {...p({ onFjernFakta, fakta: { fotograf: fv('1', 'Opdigtet fotograf'), licens: fv('2', 'Opdigtet licens'), datering: fv('3', 'ca. 1801') } })} />);
    const hjaelp = () => screen.queryAllByText('Brug »Fjern« for at slette værdien.');
    expect(hjaelp()).toHaveLength(0);
    for (const [navn, factId] of [['Fotograf', '1'], ['Licens', '2'], ['Datering (rå tekst)', '3']]) {
      const foer = vaerdi(navn);
      skriv(navn, ' ');
      expect(hjaelp()).toHaveLength(1);
      expect(hjaelp()[0].parentElement!.contains(screen.getByLabelText(navn))).toBe(true);
      fireEvent.click(screen.getByRole('button', { name: `Fjern ${navn}` }));
      expect(onFjernFakta).toHaveBeenLastCalledWith(factId);
      skriv(navn, foer);
      expect(hjaelp()).toHaveLength(0);
    }
    skriv('Teknik', 'x'); skriv('Teknik', ''); // havde ingen værdi
    expect(hjaelp()).toHaveLength(0);
  });

  it('kun mellemrum er ikke en ændring, og det, der er ugemt, er det, der kan gemmes (M3)', () => {
    const { rerender } = render(<MediaDetaljeOverlay {...p({ fakta: { fotograf: fv('1', 'Opdigtet fotograf'), licens: fv('2', 'Opdigtet licens') } })} />);
    const knap = (navn: string) => screen.getByRole('button', { name: navn }) as HTMLButtonElement;
    fireEvent.change(screen.getByDisplayValue('Opdigtet foto'), { target: { value: 'Opdigtet foto ' } });
    skriv('Fotograf', ' Opdigtet fotograf'); skriv('Teknik', '  '); fireEvent.change(screen.getByDisplayValue('Opdigtet licens'), { target: { value: 'Opdigtet licens ' } }); skriv('Datering (rå tekst)', ' ');
    skriv('Kildenote', ' ');
    expect(ugemte()).toEqual([]);
    expect(knap('Gem metadata').disabled).toBe(true);
    expect(knap('Gem kilde & beskrivelse').disabled).toBe(true);
    // Et uændret felt følger stadig serveren.
    rerender(<MediaDetaljeOverlay {...p({ fakta: { fotograf: fv('1', 'Serverens fotograf'), licens: fv('2', 'Opdigtet licens') } })} />);
    expect(vaerdi('Fotograf')).toBe('Serverens fotograf');
    expect(ugemte()).toEqual([]);
  });

  it('»Slet permanent« stiller ét spørgsmål, som nævner den ugemte tekst; den står, til sletningen er bekræftet (M4)', async () => {
    const onUdrens = vi.fn().mockResolvedValue(undefined);
    const udrensPreview = { kanUdrenses: true, blokeringer: [], stier: [{ bucket: 'media', sti: 'a.jpg', kilde: 'large' }] };
    render(<><MediaDetaljeOverlay {...p({ media: { ...billede, uploadStatus: 'fjernet' }, onUdrens, udrensPreview })} /><UgemtDialog /></>);
    skriv('Teknik', 'Ugemt teknik');
    fireEvent.click(screen.getByRole('button', { name: 'Slet permanent…' }));
    const d = await screen.findByRole('dialog', { name: 'Slet billedet permanent?' });
    expect(d.textContent).toContain('Ugemt teknik');
    fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
    expect(vaerdi('Teknik')).toBe('Ugemt teknik');
    expect(ugemte()).toEqual(['billede:-71:teknik']);
    fireEvent.click(screen.getByRole('button', { name: 'Slet permanent…' }));
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Slet permanent' }));
    await waitFor(() => expect(onUdrens).toHaveBeenCalledTimes(1));
    expect(vaerdi('Teknik')).toBe('Ugemt teknik'); // ejeren lukker først vinduet, når sletningen er lykkedes
  });

  // Punkt d: kun det, der ikke er gemt, sendes igen.
  it('første felt gemt, næste fejler: et nyt Gem sender kun det, der mangler', async () => {
    const onGemFakta = vi.fn().mockResolvedValueOnce(['kilde_institution']).mockResolvedValueOnce(['fotograf']);
    render(<MediaDetaljeOverlay {...p({ onGemFakta })} />);
    skriv('Kilde-institution', 'Opdigtet arkiv');
    skriv('Fotograf', 'Opdigtet fotograf');
    skriv('Kildenote', 'Opdigtet note');
    gemFakta();
    await waitFor(() => expect(ugemte().sort()).toEqual(['billede:-71:fakta_note', 'billede:-71:fotograf']));
    expect(vaerdi('Kilde-institution')).toBe('Opdigtet arkiv');
    gemFakta();
    await waitFor(() => expect(onGemFakta).toHaveBeenCalledTimes(2));
    expect(onGemFakta.mock.calls[1]).toEqual([[{ faktatype: 'fotograf', vaerdi: 'Opdigtet fotograf' }], 'Opdigtet note']);
    await waitFor(() => expect(ugemte()).toEqual([])); // alt er gemt, også noten
  });

  it('nye fakta opdaterer kun de felter, der ikke er ændret; fakta undefined rører intet', () => {
    const foer = { fotograf: fv('1', 'Opdigtet fotograf'), teknik: fv('2', 'Opdigtet teknik') };
    const { rerender } = render(<MediaDetaljeOverlay {...p({ fakta: foer })} />);
    skriv('Teknik', 'Min teknik');
    rerender(<MediaDetaljeOverlay {...p({ fakta: { teknik: fv('2', 'Serverens teknik') } })} />);
    expect(vaerdi('Fotograf')).toBe('');
    expect(vaerdi('Teknik')).toBe('Min teknik');
    expect(ugemte()).toEqual(['billede:-71:teknik']);
    rerender(<MediaDetaljeOverlay {...p({ fakta: undefined })} />);
    rerender(<MediaDetaljeOverlay {...p({ fakta: { teknik: fv('2', 'Serverens teknik') } })} />);
    expect(vaerdi('Teknik')).toBe('Min teknik');
  });

  it('nye metadata overskriver ikke en ugemt titel', () => {
    const { rerender } = render(<MediaDetaljeOverlay {...p()} />);
    fireEvent.change(screen.getByDisplayValue('Opdigtet foto'), { target: { value: 'Min titel' } });
    rerender(<MediaDetaljeOverlay {...p({ media: { ...billede, kunstner: 'Opdigtet kunstner', titel: 'Serverens titel' } })} />);
    expect(screen.getByDisplayValue('Min titel')).toBeTruthy();
    expect(screen.getByDisplayValue('Opdigtet kunstner')).toBeTruthy();
  });

  it('et sent svar fra et lukket vindue melder ikke det nye vindues tekst gemt', async () => {
    let loes!: (v: boolean) => void;
    const { unmount } = render(<MediaDetaljeOverlay {...p({ onGemMetadata: () => new Promise<boolean>((r) => { loes = r; }) })} />);
    fireEvent.change(screen.getByDisplayValue('Opdigtet foto'), { target: { value: 'Første' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem metadata' }));
    unmount();
    render(<MediaDetaljeOverlay {...p()} />);
    fireEvent.change(screen.getByDisplayValue('Opdigtet foto'), { target: { value: 'Anden' } });
    await act(async () => loes(true));
    expect(ugemte()).toEqual(['billede:-71:titel']);
  });
});
