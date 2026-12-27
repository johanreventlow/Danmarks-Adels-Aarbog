// @vitest-environment jsdom
// #622 trin 4, opgave 7: personsiden tegnet af personens kreds er den samme HTML som tegnet af hele slægtens model, for hver testperson i facitfilen
// (tests/fixtures/person-kreds-622.json; gæst og medlem får samme svar, se facitKreds.ts), mens detaljen hentes, når den er landet, og i hver
// udgave. Uden »Det er mig«: slægtskabslinjen kræver begge personers aner og får kun den fulde model.
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { type BioSourceVersionV2, type ParKilder, type PublicPersonFactRow, type VielsesSted } from '@daa/core';
import { afterAll, afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import type { Raekke } from '@daa/core/test/attrapBase';
import { facitBase, laesFacit, medFoldetStifter } from '../../data/__tests__/facitKreds';
import { personMemberIds } from '../../data/personMembers';
import type { PersonDetailData } from '../../data/public';
import type { KredsModel } from '../../data/kreds';
import type { AppModel, FamilieModel } from '../../data/types';
import type { Sb } from '../../data/forside/kilder';

const base = vi.hoisted(() => ({ nu: null as unknown as ReturnType<typeof import('../../data/__tests__/facitKreds').facitBase> }));
vi.mock('../../supabase', () => ({ supabase: { auth: { onAuthStateChange: () => {} }, from: (t: string) => base.nu.from(t), rpc: (f: string, a: Raekke) => base.nu.rpc(f, a) } }));
vi.mock('../../router', () => ({ navigate: vi.fn() }));
vi.mock('../../useSmalSkaerm', () => ({ useSmalSkaerm: () => false }));
// Kortet indlæses ellers dovent midt i sammenligningen; det prøves i kredsGeo.test.ts.
vi.mock('../lazyMaps', () => ({ ExpandableMiniMap: () => null, MapFallback: () => null }));
// Våbenet hentes for sig; her vises kun, hvilke linjer siden beder om det for.
vi.mock('../SlaegtsMaerke', () => ({ SlaegtsMaerke: ({ linjeIder }: { linjeIder?: readonly string[] }) => <span>mærke for {linjeIder?.join(',')}</span> }));
// Vielserne afhænger af familiens id, så en familie, der mangler i kredsen, kan ses. Ulige familier kommer fra 1901, lige fra 2001.
vi.mock('../../data/vielser', () => ({
  hentVielsesDatoer: async (ids: string[]) => Object.fromEntries(ids.map((id) => [id, `${10 + Number(id)}. maj 1825`])),
  hentVielsesSteder: async (ids: string[]): Promise<Record<string, VielsesSted>> => Object.fromEntries(ids.map((id) => [id,
    { sted: { stedId: Number(id), navn: `Prøvekirke ${id}`, detalje: null, faktatype: 'vielse', parentId: null, forfaedre: [] }, kilder: [Number(id) % 2 ? '1' : '2'] }])),
  hentParKilder: async (ids: string[]): Promise<Record<string, ParKilder>> => Object.fromEntries(ids.map((id) => {
    const kilde = [Number(id) % 2 ? '1' : '2'];
    return [id, { vielse: kilde, skilsmisse: kilde }];
  })),
}));

const { loadModel } = await import('../../data/model');
const { hentKreds, navneramme } = await import('../../data/kreds');
const { PersonSide } = await import('../PersonSide');
const { SlaegterProvider } = await import('../../data/useSlaegter');
const SLAEGTSLISTE = { slaegter: [{ id: '1', slug: 'vintermaane', navn: 'Vintermåne' }], klar: true, fejl: false, proevIgen: () => {} };

const facit = laesFacit();
const intet = () => {};
let fuld: AppModel;
beforeAll(async () => {
  vi.spyOn(console, 'warn').mockImplementation(intet);
  base.nu = facitBase(facit);
  fuld = await loadModel();
});
afterEach(cleanup);

const foraeldreUkendt = (p: string) => facit.fuld.foraeldre_ukendt.fakta.some((f) => String(f.subjekt_id) === p
  && facit.fuld.foraeldre_ukendt.konklusioner.some((k) => String(k.target_id) === String(f.id) && k.valgt_assertion_id != null));

// En opdigtet detalje, som Folgesvend ville give siden: tekst og fakta for personens egne poster, og modellens egen udgavekontekst. Biografien nævner
// en person uden for kredsen (60), en kopi (2) og en skjult person (40).
function lavDetalje(model: FamilieModel, id: string): PersonDetailData {
  const poster = personMemberIds(id, model.byId[id]);
  const kilde = (p: string) => facit.fuld.koordinater.find((k) => String(k.person_id) === p)?.source_id ?? null;
  const raekke = (p: string, nr: number, o: Partial<PublicPersonFactRow>): PublicPersonFactRow => ({
    person_id: Number(p), fact_id: Number(p) * 10 + nr, faktatype: 'død', conclusion_status: 'afklaret', assertion_id: Number(p) * 10 + nr, chosen: true, vaerdi_tekst: null,
    date_raw: null, date_min: null, date_max: null, date_qualifier: null, date_certainty: null, source_id: kilde(p), source_label: kilde(p) == null ? null : `Kilde ${kilde(p)}`,
    side: null, record_ref: `post-${p}`, record_label: null, citation_label: null, ...o,
  });
  const bio = (p: string): BioSourceVersionV2 => ({
    personId: Number(p), sourceId: Number(kilde(p)), sourceYear: null, recordOrder: null, sourceRecordRef: `post-${p}`, recordRef: `post-${p}`, sourceLabel: `Kilde ${kilde(p)}`,
    recordLabel: `Post ${p}`, citationLabel: '', provenanceKind: 'source_record',
    narrativeText: `Post ${p}. Nævnes med [[person:60|Jens Tågehorn]], [[person:2|Alff Vintermåne]] og [[person:40|en slægtning]].`,
  });
  return {
    bio: '', bioVersions: poster.filter((p) => kilde(p) != null).map(bio),
    offices: [{ label: 'Kammerherre ved prøvehoffet', period: '1840', rolle: 'kammerherre' }],
    estates: poster.map((p) => ({ id: `gods-${p}`, navn: `Prøvegods ${p}`, personId: p, period: '1850-60' })),
    media: [], sources: [{ work: 'Prøvebog uden linjer', ref: 's. 4' }], facts: [], factsError: false,
    faktaInput: {
      rows: poster.flatMap((p) => [
        raekke(p, 1, { faktatype: 'navn', vaerdi_tekst: `Prøvenavn ${p}` }), raekke(p, 2, { faktatype: 'fødsel', date_raw: `18${10 + (Number(p) % 80)}` }),
        raekke(p, 3, { faktatype: 'titel', vaerdi_tekst: 'Greve' }),
        // »Forældre ukendt« er ikke med i kredsen, men i de fakta, databasen giver siden.
        ...(foraeldreUkendt(p) ? [raekke(p, 4, { faktatype: 'forældre_ukendt', vaerdi_tekst: 'forælder ukendt' })] : []),
      ]),
      udgaver: model.udgaver ?? [], udgaveForPersonRaekke: model.udgaveForPersonRaekke ?? {}, fritekstKilde: {}, slukketEnighed: new Set(),
      stedForFakta: { [`${id}2`]: { stedId: 900, navn: 'Prøveby', detalje: null, faktatype: 'fødsel', parentId: null, forfaedre: [] } },
    },
  };
}

type Tegning = { henter: string; udgaver: Record<string, string> };
async function tegn(model: AppModel | KredsModel, id: string): Promise<Tegning> {
  const side = (detail: PersonDetailData | null) => (
    <SlaegterProvider value={SLAEGTSLISTE}><PersonSide model={model} focusId={id} detail={detail} detailError={null} onRetry={intet} onVisPerson={intet} onFindSlaegtskab={intet} onSlaegt={intet}
      loggetInd={false} onLogin={intet} erBogmaerket={false} onToggleBogmaerke={intet} /></SlaegterProvider>
  );
  const { container, rerender } = render(side(null));
  await act(async () => {}); // vielserne lander
  // Før detaljen er hentet, ved kun hele slægtens model, at forældrene er registreret som ukendte.
  const henter = container.innerHTML.replace('Forældrene kendes ikke ifølge bogen.', 'Ikke registreret endnu.');
  rerender(side(lavDetalje(model, id)));
  await act(async () => {});
  const udgaver: Record<string, string> = { standard: container.innerHTML };
  for (const knap of screen.queryByRole('group', { name: 'Udgave' })?.querySelectorAll('button') ?? []) {
    fireEvent.click(knap);
    udgaver[knap.textContent ?? ''] = container.innerHTML;
  }
  cleanup();
  return { henter, udgaver };
}

const tekst = (html: string) => { const d = document.createElement('div'); d.innerHTML = html; return d.textContent ?? ''; };

describe('et medlem af slægten uden linje', () => {
  const beggeSlaegter = [...SLAEGTSLISTE.slaegter, { id: '2', slug: 'taagehorn', navn: 'Tågehorn' }];
  const kortet = async (uden?: 'feltet') => {
    const svar = await hentKreds(facitBase(facit) as unknown as Sb, '72');
    if (!('kreds' in svar)) throw new Error('ingen kreds');
    const lineage = uden ? { ...svar.kreds.lineage!, udenLinje: undefined } : svar.kreds.lineage;
    render(<SlaegterProvider value={{ ...SLAEGTSLISTE, slaegter: beggeSlaegter }}><PersonSide model={{ ...svar.kreds, lineage }} focusId="72" detail={null} detailError={null} onRetry={intet}
      onVisPerson={intet} onFindSlaegtskab={intet} onSlaegt={intet} loggetInd={false} onLogin={intet} erBogmaerket={false} onToggleBogmaerke={intet} /></SlaegterProvider>);
    await act(async () => {});
    return { navn: screen.queryByText('Slægten Tågehorn'), vaaben: screen.queryByText('mærke for') };
  };

  it('får slægtens navn og slægtens eget våben på siden', async () => {
    const { navn, vaaben } = await kortet();
    expect(navn).not.toBeNull();
    expect(vaaben).not.toBeNull();
  });

  it('står som før, når databasen ikke har feltet', async () => {
    expect(await kortet('feltet')).toEqual({ navn: null, vaaben: null });
  });
});

describe('personsiden er den samme med kredsen som med hele slægtens model', () => {
  it.each(Object.keys(facit.kredse))('person %s', async (id) => {
    const svar = await hentKreds(facitBase(facit) as unknown as Sb, id);
    // Skjulte (findesIkke) og afviste grupper (brugFuld) tegnes ikke af en kreds; hvem det er, står i kreds.test.ts.
    if (!('kreds' in svar)) { expect(svar).toEqual('findesIkke' in svar ? { findesIkke: true } : { brugFuld: true, grund: 'afvist-gruppe' }); return; }
    const { kreds } = svar;
    expect(await tegn(kreds, kreds.fokusId)).toEqual(await tegn(fuld, kreds.fokusId));
  });

  // Kun her har kredsen en stifter med hans rå id (8), hvor den fulde model har den kanoniske (5); se kreds.test.ts. Det kan ikke ses på siden.
  describe('samme side, når en linjes stifter står uden for kredsen og er en foldet post', () => {
    const f = medFoldetStifter(facit);
    let hele: AppModel;
    beforeAll(async () => { base.nu = facitBase(f); hele = await loadModel(); });
    afterAll(() => { base.nu = facitBase(facit); });
    it.each(Object.keys(f.kredse))('person %s', async (id) => {
      const svar = await hentKreds(facitBase(f) as unknown as Sb, id);
      if (id === '60') expect(svar).toHaveProperty('kreds');
      if (!('kreds' in svar)) return;
      if (id === '60') expect(svar.kreds.lineage!.list[0].headId).not.toBe(hele.lineage!.list[0].headId); // her er forskellen
      expect(await tegn(svar.kreds, svar.kreds.fokusId)).toEqual(await tegn(hele, svar.kreds.fokusId));
    });
  });

  it('testen ser det, den skal: en familie med det hele, tegnet af kredsen', async () => {
    const svar = await hentKreds(facitBase(facit) as unknown as Sb, '3'); // et delt link til en post to led fra hovedposten
    if (!('kreds' in svar)) throw new Error('ingen kreds');
    const t = await tegn(svar.kreds, svar.kreds.fokusId);
    expect(tekst(t.henter)).toContain('Alf Vintermåne');
    const side = tekst(t.udgaver.standard);
    for (const s of ['Birger Vintermåne', 'Cilla Sommerfugl', 'Ditte Regnbue', 'Udgaverne er uenige om moderen', 'Else Havgus', 'skilt 2. april 1835', 'Helga Morgenrøde',
      'Finn Vintermåne', 'Ivar Vintermåne', 'omstridt', 'Alf den yngre Vintermåne', 'Jens Tågehorn', 'Alff Vintermåne', 'en slægtning', 'mærke for 11', 'Kammerherre, greve af Vintermåne']) {
      expect(side).toContain(s);
    }
    expect(side).not.toContain('Skjult');
    expect(Object.keys(t.udgaver).length).toBeGreaterThan(2);
  });

  it('»Det er mig« regnes aldrig ud af en kreds, men stadig af den fulde model', async () => {
    const svar = await hentKreds(facitBase(facit) as unknown as Sb, '11');
    if (!('kreds' in svar)) throw new Error('ingen kreds');
    const side = (model: AppModel | KredsModel) => {
      const { container } = render(
        <PersonSide model={model} focusId="11" detail={null} detailError={null} onRetry={intet} onVisPerson={intet} onFindSlaegtskab={intet} onSlaegt={intet}
          loggetInd={false} onLogin={intet} erBogmaerket={false} onToggleBogmaerke={intet} meId="1" />);
      return container.textContent;
    };
    expect(side(fuld)).toContain('Din søn');
    cleanup();
    expect(side(svar.kreds)).not.toContain('Din søn');
  });
});

describe('rammen, mens den næste persons kreds er på vej', () => {
  // Fra enhver kreds til enhver anden person i den: alt, rammen viser, er det samme, som når personens egen kreds er landet, så intet flytter sig.
  const viste: Record<string, KredsModel> = {};
  const naeste = (fra: KredsModel) => Object.keys(fra.byId).filter((til) => til !== fra.fokusId && viste[til]);
  beforeAll(async () => {
    for (const id of Object.keys(facit.kredse)) {
      const svar = await hentKreds(facitBase(facit) as unknown as Sb, id);
      if ('kreds' in svar) viste[svar.kreds.fokusId] = svar.kreds;
    }
  });
  it('der er mange par at prøve', () => { expect(Object.values(viste).flatMap(naeste).length).toBeGreaterThan(20); });
  it.each(Object.keys(facit.kredse))('navn, årstal, etiket og højre spalte er som på den færdige side, og familien siger kun »Henter …« (fra %s)', async (id) => {
    const fra = viste[id];
    if (fra) { // ellers findes hun ikke, er afvist eller er en post for en anden
      for (const til of naeste(fra)) {
        const side = (model: FamilieModel, ramme: boolean) => (
          <PersonSide model={model} ramme={ramme} focusId={til} detail={null} detailError={null} onRetry={intet} onVisPerson={intet} onFindSlaegtskab={intet} onSlaegt={intet}
            loggetInd onLogin={intet} erBogmaerket={false} onToggleBogmaerke={intet} />);
        const { container, rerender } = render(side(navneramme(fra, til)!, true));
        const h1 = container.querySelector('h1')!;
        const del = () => ({ sti: container.querySelector('nav')!.outerHTML, top: container.querySelector('header')!.children[0].outerHTML, navn: h1.outerHTML,
          aar: (h1.nextElementSibling as HTMLElement | null)?.style.fontFamily.includes('Mono') ? h1.nextElementSibling!.outerHTML : null, side: container.querySelector('aside')?.outerHTML });
        const familie = () => screen.getByRole('heading', { name: 'Familie' }).parentElement!;
        const foer = del();
        expect(foer.aar === null).toBe(!fuld.byId[til].years);
        expect(familie().textContent, `${fra.fokusId} → ${til}`).toBe('FamilieHenter …');
        expect(container.textContent).not.toMatch(/Ingen børn|Ikke registreret/);
        const { textContent: hoved } = container.querySelector('header')!; // hverken statuslinje eller noter: de kan afhænge af familien
        expect(hoved).toBe([container.querySelector('header')!.children[0], h1, ...(foer.aar ? [h1.nextElementSibling!] : [])].map((e) => e.textContent).join(''));
        rerender(side(viste[til], false));
        await act(async () => {});
        expect(container.querySelector('h1')).toBe(h1); // samme overskrift, ikke en ny
        expect(del(), `${fra.fokusId} → ${til}`).toEqual(foer);
        expect(familie().textContent).not.toContain('Henter …');
        cleanup();
      }
    }
  });
});

describe('»Det er mig« på kredsen', () => {
  it('linjens plads holdes, til hele slægtens model er landet', async () => {
    const svar = await hentKreds(facitBase(facit) as unknown as Sb, '11');
    if (!('kreds' in svar)) throw new Error('ingen kreds');
    const side = (slaegtModel: AppModel | null, venter: boolean) => (
      <PersonSide model={svar.kreds} slaegtModel={slaegtModel} slaegtskabVenter={venter} focusId="11" detail={null} detailError={null} onRetry={intet} onVisPerson={intet}
        onFindSlaegtskab={intet} onSlaegt={intet} loggetInd={false} onLogin={intet} erBogmaerket={false} onToggleBogmaerke={intet} meId="1" />);
    const { container, rerender } = render(side(null, true));
    const uden = container.textContent;
    expect(screen.getByTestId('slaegtskab-plads')).toBeTruthy();
    rerender(side(fuld, false));
    expect(screen.queryByTestId('slaegtskab-plads')).toBeNull();
    expect(screen.getByTestId('slaegtskab-kontekst').textContent).toContain('Din søn');
    rerender(side(null, false)); // baggrundshentningen fejlede
    expect(screen.queryByTestId('slaegtskab-plads')).toBeNull();
    expect(screen.queryByTestId('slaegtskab-kontekst')).toBeNull();
    expect(container.textContent!.replace(/\s/g, '')).toBe(uden!.replace(/\s/g, ''));
  });
});
