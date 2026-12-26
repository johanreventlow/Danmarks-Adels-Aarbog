// Godsredigering (#555 / #554 trin 2): de fire arter bygger kald til #471-funktionerne, kan aldrig blive forslag,
// og databasens »ESTATE_…: forklaring« vises som forklaringen alene.
import { describe, expect, it, vi } from 'vitest';
import { buildRpcCall, fortrydFejlTekst, oversaetFejl, planCall, submitChange, type Change } from '../redaktionWrite';

vi.mock('../../supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } },
}));
vi.mock('../mediaUpload', () => ({ performUpload: vi.fn() }));

const ch = (c: Partial<Change> & Pick<Change, 'art'>): Change => ({ subjektType: 'estate', subjektId: '', ...c }) as Change;

describe('buildRpcCall for godser', () => {
  it('opretEstate: navn trimmes, art kun når valgt', () => {
    expect(buildRpcCall(ch({ art: 'opretEstate', payload: { navn: '  Prøvegård ', slags: 'gård' } })))
      .toEqual({ fn: 'red_opret_estate', args: { p_navn: 'Prøvegård', p_slags: 'gård' } });
    expect(buildRpcCall(ch({ art: 'opretEstate', payload: { navn: 'Prøvegård', slags: '' } })))
      .toEqual({ fn: 'red_opret_estate', args: { p_navn: 'Prøvegård' } });
    expect(buildRpcCall(ch({ art: 'opretEstate', payload: { navn: '   ' } }))).toBeNull();
  });

  it('saetEstate: id, navn og art (tom art = ukendt)', () => {
    expect(buildRpcCall(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: 'Prøvegård', slags: 'stamhus' } })))
      .toEqual({ fn: 'red_saet_estate', args: { p_estate_id: 12, p_navn: 'Prøvegård', p_slags: 'stamhus' } });
    expect(buildRpcCall(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: 'Prøvegård', slags: '' } })))
      .toEqual({ fn: 'red_saet_estate', args: { p_estate_id: 12, p_navn: 'Prøvegård', p_slags: null } });
    expect(buildRpcCall(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: '' } }))).toBeNull();
  });

  it('sammenlaegEstate: fra = subjektet, til = payload; aldrig i sig selv', () => {
    expect(buildRpcCall(ch({ art: 'sammenlaegEstate', subjektId: '12', payload: { tilId: '30' } })))
      .toEqual({ fn: 'red_sammenlaeg_estate', args: { p_fra: 12, p_til: 30 } });
    expect(buildRpcCall(ch({ art: 'sammenlaegEstate', subjektId: '12', payload: { tilId: '12' } }))).toBeNull();
    expect(buildRpcCall(ch({ art: 'sammenlaegEstate', subjektId: '12', payload: {} }))).toBeNull();
  });

  it('hoererUnder: kræver gård, majorat, kilde og citat; tom periode sendes som null', () => {
    const payload = { gaardId: '5', majoratId: '9', sourceId: 3, citat: ' under grevskabet ', periodeRaw: ' 1700-1800 ' };
    expect(buildRpcCall(ch({ art: 'hoererUnder', payload })))
      .toEqual({ fn: 'red_hoerer_under', args: { p_gaard: 5, p_majorat: 9, p_periode_raw: '1700-1800', p_source_id: 3, p_citat: 'under grevskabet' } });
    expect(buildRpcCall(ch({ art: 'hoererUnder', payload: { ...payload, periodeRaw: '' } }))?.args)
      .toMatchObject({ p_periode_raw: null });
    expect(buildRpcCall(ch({ art: 'hoererUnder', payload: { ...payload, citat: '  ' } }))).toBeNull();
    expect(buildRpcCall(ch({ art: 'hoererUnder', payload: { ...payload, sourceId: null } }))).toBeNull();
  });
});

describe('tilfoejEjerforhold (byejendom-ejerforhold)', () => {
  const payload = { personId: '7', rolle: 'medejer', periodeRaw: ' 1750-1790 ', sourceId: 3, sideTrykt: ' 55 ', citat: ' ejer af gården ' };
  it('bygger red_tilfoej_ejerforhold med trimmede felter', () => {
    expect(buildRpcCall(ch({ art: 'tilfoejEjerforhold', subjektId: '12', payload })))
      .toEqual({ fn: 'red_tilfoej_ejerforhold', args: { p_person_id: 7, p_estate_id: 12, p_rolle: 'medejer',
        p_periode_raw: '1750-1790', p_source_id: 3, p_side_trykt: '55', p_citat: 'ejer af gården' } });
  });
  it('tom periode og side sendes som null', () => {
    expect(buildRpcCall(ch({ art: 'tilfoejEjerforhold', subjektId: '12', payload: { ...payload, periodeRaw: ' ', sideTrykt: '' } }))?.args)
      .toMatchObject({ p_periode_raw: null, p_side_trykt: null });
  });
  it('tomt citat, manglende id, kilde eller rolle giver intet kald', () => {
    expect(buildRpcCall(ch({ art: 'tilfoejEjerforhold', subjektId: '12', payload: { ...payload, citat: '  ' } }))).toBeNull();
    expect(buildRpcCall(ch({ art: 'tilfoejEjerforhold', subjektId: '12', payload: { ...payload, personId: '' } }))).toBeNull();
    expect(buildRpcCall(ch({ art: 'tilfoejEjerforhold', subjektId: '', payload }))).toBeNull();
    expect(buildRpcCall(ch({ art: 'tilfoejEjerforhold', subjektId: '12', payload: { ...payload, sourceId: null } }))).toBeNull();
    expect(buildRpcCall(ch({ art: 'tilfoejEjerforhold', subjektId: '12', payload: { ...payload, rolle: '' } }))).toBeNull();
  });
  it('bliver aldrig et forslag', async () => {
    expect(() => planCall(ch({ art: 'tilfoejEjerforhold', subjektId: '12', payload: { ...payload, citat: '' } }), 'redaktion')).toThrow();
    await expect(submitChange(ch({ art: 'tilfoejEjerforhold', subjektId: '12', payload }), { dryRun: true, role: 'medlem' }))
      .rejects.toThrow(/Godsredigering kræver redaktør-rettigheder/);
  });
  it('databasens fejl vises som danske forklaringer uden kode', () => {
    expect(oversaetFejl('ESTATE_IKKE_GODS: gods 12 er markeret »ikke et gods« og kan ikke få ejerforhold'))
      .toBe('Posten er markeret »ikke et gods«, så det kan ikke lade sig gøre. Intet er gemt.');
    expect(oversaetFejl('EJERFORHOLD_PERIODE: perioden »x« indeholder intet årstal')).toBe('Perioden mangler et årstal. Skriv et årstal, eller lad feltet stå tomt.');
    expect(oversaetFejl('EJERFORHOLD_CITAT_TOMT: et ejerforhold skal have bogens formulering som citat'))
      .toBe('Et ejerforhold skal have bogens formulering som citat.');
    expect(oversaetFejl('EJERFORHOLD_ROLLE: rollen »x« er ikke ejer, medejer, panthaver, forpagter eller lejer'))
      .toBe('Kun forholdene ejer, medejer, panthaver, forpagter og lejer kan rettes her. Intet er gemt.');
    expect(oversaetFejl('PERSON_FINDES_IKKE: person 7 findes ikke')).toBe('Person 7 findes ikke.');
    expect(oversaetFejl('KILDE_SIDE_UDEN_FOR_SIDEKORT: side 999 (af »999«) findes ikke i sidekortet for X'))
      .toBe('Side 999 (af »999«) findes ikke i sidekortet for X.');
  });
});

describe('beskeder efter slutreviewet af etape 2b (#552)', () => {
  it('fortryd af et tilføjet forhold, der siden er rettet: hvad man gør i stedet, uden id', () => {
    const raa = 'Relation 13 har evidens og kan ikke slettes direkte';
    const tekst = 'Den er rettet siden. Fortryd rettelsen først, eller fjern den i stedet for at fortryde.';
    expect(oversaetFejl(raa)).toBe(tekst);
    expect(fortrydFejlTekst({ message: raa, code: 'P0001' })).toBe(tekst);
  });
  it('en påstand, der er væk, omtales uden databasens ord', () => {
    expect(oversaetFejl('Ukendt assertion 900301')).toBe('Oplysningen findes ikke længere. Hent siden igen.');
  });
});

describe('kildeløse godsrelationer afvises (#749)', () => {
  const estate = { objektType: 'estate', objektId: '3', rolle: 'ejer', periodeRaw: null };
  const org = { objektType: 'organisation', objektId: '3', rolle: 'medlem', periodeRaw: null };
  it.each(['tilfoejRelation', 'gods', 'relation', 'hverv'] as const)('%s med objektType estate giver intet kald', (art) => {
    expect(buildRpcCall(ch({ art, subjektType: 'person', subjektId: '7', payload: estate }))).toBeNull();
  });
  it('hverv/tilfoejRelation med organisation er uændret', () => {
    expect(buildRpcCall(ch({ art: 'tilfoejRelation', subjektType: 'person', subjektId: '7', payload: org })))
      .toMatchObject({ fn: 'red_tilfoej_relation' });
    expect(buildRpcCall(ch({ art: 'hverv', subjektType: 'person', subjektId: '7', payload: org })))
      .toMatchObject({ fn: 'red_relation' });
  });
  it('planCall kaster for estate og giver forslag for organisation', () => {
    expect(() => planCall(ch({ art: 'tilfoejRelation', subjektType: 'person', subjektId: '7', payload: estate }), 'redaktion')).toThrow();
    expect(() => planCall(ch({ art: 'gods', subjektType: 'person', subjektId: '7', payload: estate }), 'redaktion')).toThrow();
    for (const art of ['relation', 'hverv'] as const) {
      for (const rolle of ['redaktion', 'medlem'] as const) {
        expect(() => planCall(ch({ art, subjektType: 'person', subjektId: '7', payload: estate }), rolle)).toThrow();
      }
    }
    expect(planCall(ch({ art: 'tilfoejRelation', subjektType: 'person', subjektId: '7', payload: org }), 'medlem').fn).toBe('red_suggest');
  });
});

describe('godsredigering bliver aldrig et forslag', () => {
  it('et ufuldstændigt kald afvises i stedet for at falde igennem til red_suggest', () => {
    expect(() => planCall(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: '' } }), 'redaktion')).toThrow();
  });
  it('en ikke-redaktør kan ikke sende det som forslag', async () => {
    await expect(submitChange(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: 'Prøvegård' } }), { dryRun: true, role: 'medlem' }))
      .rejects.toThrow(/Godsredigering kræver redaktør-rettigheder/);
  });
});

describe('oversaetFejl for godsfunktionerne', () => {
  it('viser databasens forklaring uden koden', () => {
    expect(oversaetFejl('ESTATE_HAR_ANDRE_KOBLINGER: gods 12 har et narrativ, som ikke kan flyttes ved en sammenlægning; flyt eller fjern den først'))
      .toBe('Gods 12 har et narrativ, som ikke kan flyttes ved en sammenlægning; flyt eller fjern den først.');
    expect(oversaetFejl('KILDE_FINDES_IKKE: kilde 99 findes ikke')).toBe('Kilde 99 findes ikke.');
  });
  it('bogens udsagn og ændret-imens, samme tekst som mobilen (#552)', () => {
    expect(oversaetFejl('RELATION_BOGENS_UDSAGN: Bogens udsagn slettes ikke. Er det læst forkert, rettes det.'))
      .toBe('Bogens udsagn slettes ikke. Er det læst forkert, rettes det.');
    expect(oversaetFejl('STED_AENDRET_IMENS: stedet er ændret af en anden, siden du åbnede det'))
      .toBe('Stedet er ændret af en anden, siden du åbnede det.');
    expect(oversaetFejl('GODS_AENDRET_IMENS: godset er ændret af en anden, siden du åbnede det'))
      .toBe('Godset er ændret af en anden, siden du åbnede det.');
  });
});

describe('opretPerson (#553)', () => {
  it('sender kun udfyldte felter, som mobilen, og fødslens grænser, når datoen kan læses (#564)', () => {
    expect(buildRpcCall(ch({ art: 'opretPerson', subjektType: 'person', payload: {
      navn: ' Test Testesen ', koen: 'mand', levende: false, foedtRaw: ' 1777 (9. okt.) ', doedRaw: '', titelRaw: ' ' } })))
      .toEqual({ fn: 'red_opret_person', args: { p_navn: 'Test Testesen', p_koen: 'mand', p_levende: false,
        p_foedt_raw: '1777 (9. okt.)', p_foedt_date_min: '1777-10-09', p_foedt_date_max: '1777-10-09', p_foedt_date_qualifier: null } });
    expect(buildRpcCall(ch({ art: 'opretPerson', subjektType: 'person', payload: { navn: 'Test', koen: '' } })))
      .toEqual({ fn: 'red_opret_person', args: { p_navn: 'Test' } });
  });
  it('dødens grænser følger med; en dato, læseren ikke forstår, sendes kun som tekst (#564)', () => {
    expect(buildRpcCall(ch({ art: 'opretPerson', subjektType: 'person', payload: {
      navn: 'Test', foedtRaw: '3. maj s.å.', doedRaw: ' 1850 ' } })))
      .toEqual({ fn: 'red_opret_person', args: { p_navn: 'Test', p_foedt_raw: '3. maj s.å.',
        p_doed_raw: '1850', p_doed_date_min: '1850-01-01', p_doed_date_max: '1850-12-31', p_doed_date_qualifier: null } });
  });
  it('uden navn afvises den i stedet for at blive et forslag', async () => {
    expect(() => planCall(ch({ art: 'opretPerson', subjektType: 'person', payload: { navn: '  ' } }), 'redaktion')).toThrow();
    await expect(submitChange(ch({ art: 'opretPerson', subjektType: 'person', payload: { navn: 'Test' } }), { dryRun: true, role: 'medlem' }))
      .rejects.toThrow(/Oprettelse af person kræver redaktør-rettigheder/);
  });
});

// #552: versionsvagten i red_saet_estate.
describe('saetEstate: forventning', () => {
  const args = (forventet: { navn: string; slags: string | null }) =>
    buildRpcCall(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: 'Prøvegård', slags: 'gård', forventet } }))!.args;
  const grund = { p_estate_id: 12, p_navn: 'Prøvegård', p_slags: 'gård' };

  it('sender altid både navn og art; tom eller null art er »forventet uden art«', () => {
    expect(args({ navn: 'Eksempelgård', slags: 'stamhus' }))
      .toStrictEqual({ ...grund, p_forventet_navn: 'Eksempelgård', p_forventet_slags: 'stamhus' });
    expect(args({ navn: 'Eksempelgård', slags: '' })).toStrictEqual({ ...grund, p_forventet_navn: 'Eksempelgård', p_forventet_slags: null });
    expect(args({ navn: 'Eksempelgård', slags: null })).toStrictEqual({ ...grund, p_forventet_navn: 'Eksempelgård', p_forventet_slags: null });
  });
});

describe('retEjerforhold (#552)', () => {
  const ret = (over: Partial<Omit<Change, 'art'>> = {}) => ch({ art: 'retEjerforhold', subjektType: 'person', subjektId: '7', relationId: '900401', payload: { rolle: 'medejer', periodeRaw: '\n 1750-1790\u00a0' }, ...over });
  it('bygger red_ret_ejerforhold; blank tekst trimmes, og en tom periode er null', () => {
    expect(buildRpcCall(ret())).toEqual({ fn: 'red_ret_ejerforhold', args: { p_relation_id: 900401, p_rolle: 'medejer', p_periode_raw: '1750-1790' } });
    expect(buildRpcCall(ret({ payload: { rolle: 'ejer', periodeRaw: '\u00a0\n' } }))?.args).toMatchObject({ p_periode_raw: null });
  });
  it('uden id eller rolle sendes intet, og det bliver aldrig et forslag', async () => {
    for (const c of [ret({ relationId: '' }), ret({ payload: { rolle: ' ', periodeRaw: '1750' } })]) {
      expect(buildRpcCall(c)).toBeNull();
      expect(() => planCall(c, 'redaktion')).toThrow();
    }
    await expect(submitChange(ret(), { dryRun: true, role: 'medlem' })).rejects.toThrow(/kræver redaktør-rettigheder/);
  });
});

describe('redigerOplysning med erstatEgen (#552)', () => {
  const ret = (over: Partial<Omit<Change, 'art'>> = {}) => ch({ art: 'redigerOplysning', subjektType: 'person', subjektId: '7', assertionId: '900301', felt: 'titel', vaerdi: 'greve', ...over });
  it('sender kun parameteren, når den nye skal afløse den gamle', () => {
    expect(buildRpcCall(ret({ erstatEgen: true }))?.args).toMatchObject({ p_erstat_egen: true });
    expect(buildRpcCall(ret())?.args).not.toHaveProperty('p_erstat_egen');
    expect(buildRpcCall(ret({ erstatEgen: false }))?.args).not.toHaveProperty('p_erstat_egen');
  });
});
