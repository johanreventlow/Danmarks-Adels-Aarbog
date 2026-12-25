import { describe, expect, it, vi } from 'vitest';
import { createFeedStream, FORSIDE_MIN_BIO, kortBio, TEMP_DISABLED_KINDS, type FeedCard } from '@daa/feed';
import { rensOrddeling } from '@daa/core';
import { withFeedBios } from '../../feedAux';
import type { Model } from '../../types';
import { FORSIDE_DATA_VERSION, type ForsideData } from '../format';
import { gruppeAf } from '../kandidater';
import { kortTekst, maaneder, slankBios, slankHaendelser, slankLivsdato } from '../slank';
import { udpakForsideData } from '../udpak';

const NU = new Date('2026-12-24T10:00:00.000Z');

// En fast tilfældighed, så en fejl kan gentages.
function lod(seed: number) {
  let s = seed;
  return () => { s = (s * 1103515245 + 12345) % 2147483648; return s / 2147483648; };
}

// Opdigtede personer; hver femte har en dublet-række (samme_som). Browseren folder den ind i personen, men hver anden er i karantæne og står for sig.
function verden(seed: number) {
  const r = lod(seed);
  const tal = (n: number) => Math.floor(r() * n);
  const N = 120;
  const personer = Array.from({ length: N }, (_, k) => k + 1);
  const alias: Record<string, string> = {};
  const sammeSom: { subjekt_id: number; objekt_id: number }[] = [];
  const karantaene: number[] = [];
  for (const p of personer) if (p % 5 === 0) {
    sammeSom.push({ subjekt_id: 1000 + p, objekt_id: p });
    if (p % 10) alias[String(1000 + p)] = String(p); else karantaene.push(1000 + p);
  }
  const raekker = [...personer, ...sammeSom.map((k) => k.subjekt_id)];
  const dato = () => {
    const aar = 1500 + tal(300);
    const md = String([1, 6, 11, 12][tal(4)]).padStart(2, '0');
    const dag = String([23, 24, 25, 1 + tal(28), 1, 2, 30][tal(7)]).padStart(2, '0');
    return tal(3) ? { date_min: `${aar}-${md}-${dag}`, date_max: `${aar}-${md}-${dag}` } : { date_min: `${aar}-01-01`, date_max: `${aar}-12-31` };
  };
  const tekst = () => {
    const ord = Array.from({ length: [5, 25, 45, 400][tal(4)] }, () => ['ejede', 'gods­\nejer', 'Christians­ sæde', 'var amtmand.', 'og'][tal(5)]);
    return ord.join(' ');
  };
  const bios = {
    kontrakt: 2, fejlede: [] as number[],
    rows: raekker.filter(() => tal(3)).map((id) => ({
      person_id: id, source_id: 1 + tal(2), source_year: [1939, 2018, null][tal(3)], record_order: tal(3) || null, source_record_ref: `post-${tal(900)}`,
      source_label: 'DAA', record_label: 'Post', narrative_text: tekst(), citation_label: '', provenance_kind: tal(4) ? 'source_record' : 'legacy_narrative',
    })),
  };
  const haendelser = {
    rows: Array.from({ length: 300 }, (_, k) => ({
      id: k + 1, subjekt_id: raekker[tal(raekker.length)], narrative_id: 1 + tal(50), klausul: `Hændelse ${k} ${'x'.repeat(tal(80))}`, kategori: null,
      ...dato(), date_qualifier: null, date_raw: null, feed_status: tal(6) ? 'kandidat' : 'skjult', fact_id: tal(4) ? null : 7, relation_id: null,
    })),
    narrativer: Array.from({ length: 50 }, (_, k) => ({ id: k + 1, source_id: 1, side: k })),
    sources: [{ id: 1, udgave: '1939' }],
  };
  const facts = raekker.flatMap((id) => (['fødsel', 'død'] as const).filter(() => tal(4)).map((faktatype) => ({ subjekt_id: id, faktatype }))).map((f, k) => ({ id: k + 1, ...f }));
  const livsdato = {
    facts,
    conclusions: facts.map((f) => ({ target_id: f.id, valgt_assertion_id: tal(10) ? 5000 + f.id : null })),
    assertions: facts.map((f) => ({ id: 5000 + f.id, ...dato(), date_qualifier: null })),
  };
  const model = {
    persons: [...personer, ...karantaene].map((p) => ({
      id: String(p), name: tal(12) ? `Person ${p}` : '(Søn)', years: '1500–1560', title: tal(6) ? '' : 'greve', bio: '', born: 1500, died: tal(10) ? 1560 : 1510,
      levende: false, privat: false,
    })),
    canonicalIdById: alias,
    indexes: { unionById: {}, childrenByUnion: {}, parentsByChild: {}, partnersByUnion: {}, unionsByPerson: {} },
  } as unknown as Model;
  (model as { byId: unknown }).byId = Object.fromEntries(model.persons.map((p) => [p.id, p]));
  // Historierne peger på hændelser af alle slags, også skjulte og dem, der hører til et faktum.
  const historier = {
    rows: Array.from({ length: 12 }, (_, k) => ({
      id: k + 1, subjekt_id: personer[tal(N)], haendelse_id: tal(4) ? 1 + tal(300) : null, titel: `Historie ${k}`, tekst: 'Opdigtet.', date_min: null,
      date_max: null, date_qualifier: null, date_raw: '1700', status: 'publiceret', publiceret_dato: null, privat: false,
    })),
    kilder: [], sources: [],
  };
  const pins = [
    ...historier.rows.slice(0, 6).map((h) => `story:${h.id}`), ...[1, 2].map(() => `portrait:${personer[tal(N)]}`), `portrait:${karantaene[tal(karantaene.length)]}`,
  ].map((kortNoegle) => ({ kortNoegle, handling: 'pin' }));
  return { model, alias, raekker, sammeSom, bios, haendelser, livsdato, historier, pins };
}

function blade(v: ReturnType<typeof verden>, dele: Pick<ReturnType<typeof verden>, 'bios' | 'haendelser' | 'livsdato'>, todayISO: string, seed: number, pins: unknown[] = []): FeedCard[] {
  const del = <T>(data: T) => ({ komplet: true, data });
  const fil = {
    version: FORSIDE_DATA_VERSION, genereret: NU.toISOString(), personIder: v.raekker.map(String), bios: del(dele.bios), haendelser: del(dele.haendelser),
    livsdato: del(dele.livsdato), historier: del(v.historier), naevnt: del([[], [], []]), billeder: del(['3']),
  } as unknown as ForsideData;
  const u = udpakForsideData(fil, { canonicalIdById: v.alias, persons: v.model.persons });
  const stroem = createFeedStream(withFeedBios(v.model, u.bios!.bioBy), { godsListe: [], vaabenListe: [], officesBy: {} }, {
    seed, todayISO, meId: null, focusId: null, livsdatoBy: u.livsdatoBy, haendelserBy: u.haendelserBy, storieBy: u.storieBy, disabledKinds: TEMP_DISABLED_KINDS,
    forsideKrav: true, pins, personerMedBillede: u.personerMedBillede ?? undefined,
  } as Parameters<typeof createFeedStream>[2]);
  return stroem.next(500);
}

const historiers = (v: ReturnType<typeof verden>) => new Set(v.historier.rows.map((h) => String(h.haendelse_id)));
const slank = (v: ReturnType<typeof verden>, nu = NU) => {
  const gruppe = gruppeAf(v.sammeSom);
  const i = maaneder(nu);
  return {
    bios: slankBios(v.bios, gruppe) as typeof v.bios,
    haendelser: slankHaendelser(v.haendelser as never, v.bios, new Set(v.raekker.map(String)), gruppe, i, historiers(v)) as unknown as typeof v.haendelser,
    livsdato: slankLivsdato(v.livsdato as never, gruppe, i) as unknown as typeof v.livsdato,
  };
};

describe('den slanke forside-fil', () => {
  it('giver præcis de samme blade i samme rækkefølge som den fulde', () => {
    let portraetter = 0;
    let dage = 0;
    for (let seed = 1; seed <= 25; seed++) {
      const v = verden(seed);
      const s = slank(v);
      // Filen må bruges, til den er 48 timer gammel, også hen over en nats tidszoneforskel.
      for (const dag of ['2026-12-23', '2026-12-24', '2026-12-26', '2026-12-27']) {
        const fuld = blade(v, v, dag, seed);
        expect(blade(v, s, dag, seed)).toEqual(fuld);
        portraetter += fuld.filter((k) => k.kind === 'portrait').length;
        dage += fuld.filter((k) => k.kind === 'paadennedag').length;
      }
      expect(JSON.stringify(s).length).toBeLessThan(JSON.stringify({ bios: v.bios, haendelser: v.haendelser, livsdato: v.livsdato }).length * 0.75);
    }
    expect(portraetter).toBeGreaterThan(500);
    expect(dage).toBeGreaterThan(500);
  });

  it('også hen over et nytår', () => {
    for (let seed = 1; seed <= 10; seed++) {
      const v = verden(seed);
      const s = slank(v, new Date('2026-12-30T23:30:00.000Z'));
      for (const dag of ['2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02']) {
        const fuld = blade(v, v, dag, seed);
        expect(blade(v, s, dag, seed)).toEqual(fuld);
        if (dag.endsWith('01-01') || dag.endsWith('01-02')) expect(fuld.some((k) => k.kind === 'paadennedag')).toBe(true);
      }
    }
  });

  it('også når redaktionen har fastgjort portrætter og historier', () => {
    let historier = 0;
    for (let seed = 1; seed <= 25; seed++) {
      const v = verden(seed);
      const fuld = blade(v, v, '2026-12-24', seed, v.pins);
      expect(blade(v, slank(v), '2026-12-24', seed, v.pins)).toEqual(fuld);
      historier += fuld.filter((k) => k.kind === 'historie').length;
    }
    expect(historier).toBeGreaterThan(20);
  });

  it('kendes grupperne ikke, følger alle hændelser og livsdatoer med', () => {
    const v = verden(3);
    expect(slankHaendelser(v.haendelser as never, v.bios, new Set(), null, maaneder(NU), new Set())).toBe(v.haendelser);
    expect(slankLivsdato(v.livsdato as never, null, maaneder(NU))).toBe(v.livsdato);
  });

  it('mangler nogle biografier, beholder alle personer et bevis for deres hændelser', () => {
    const v = verden(4);
    const gruppe = gruppeAf(v.sammeSom);
    const alle = new Set(v.raekker.map(String));
    const med = slankHaendelser(v.haendelser as never, { ...v.bios, fejlede: [1] }, alle, gruppe, maaneder(NU), new Set());
    const kanBlad = v.haendelser.rows.filter((r) => r.feed_status !== 'skjult' && r.fact_id === null);
    expect(new Set(med.rows.map((r) => gruppe(r.subjekt_id)))).toEqual(new Set(kanBlad.map((r) => gruppe(r.subjekt_id))));
  });

  it('bladets korte tekst er den samme, hvor end teksten skæres', () => {
    for (let seed = 1; seed <= 40; seed++) {
      for (const { narrative_text: t } of verden(seed).bios.rows) {
        expect(kortBio(rensOrddeling(kortTekst(t)))).toBe(kortBio(rensOrddeling(t)));
      }
    }
    const kunOrddelinger = 'a­ \n'.repeat(3000);
    expect(kortBio(rensOrddeling(kortTekst(kunOrddelinger)))).toBe(kortBio(rensOrddeling(kunOrddelinger)));
  });

  it('månederne dækker et døgn før og tre døgn efter', () => {
    expect([...maaneder(NU)]).toEqual(['12']);
    expect([...maaneder(new Date('2026-12-29T10:00:00Z'))].sort()).toEqual(['01', '12']);
    expect([...maaneder(new Date('2026-03-01T10:00:00Z'))].sort()).toEqual(['02', '03']);
  });

  it('grænsen for en lang biografi er forsidens egen', () => {
    expect(FORSIDE_MIN_BIO).toBe(200);
  });

  it('tændes en bladtype, der bruger mere, følger det hele med', async () => {
    vi.resetModules();
    vi.doMock('../../../../../packages/feed/src/score', () => ({ TEMP_DISABLED_KINDS: new Set() }));
    const alt = await import('../slank');
    const v = verden(5);
    const gruppe = gruppeAf(v.sammeSom);
    expect(alt.slankBios(v.bios, gruppe)).toBe(v.bios);
    expect(alt.slankHaendelser(v.haendelser as never, v.bios, new Set(), gruppe, maaneder(NU), new Set())).toBe(v.haendelser);
    expect(alt.slankLivsdato(v.livsdato as never, gruppe, maaneder(NU))).toBe(v.livsdato);
    vi.doUnmock('../../../../../packages/feed/src/score');
  });
});
