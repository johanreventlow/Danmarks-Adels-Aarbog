import { createHash } from 'node:crypto';
import { describe, expect, test } from 'vitest';
import type { MatchFrame } from '@daa/core';
import { klyngPersonas, klyngeId, koerGate, registreringRun, REGISTRERING_RUN_NOEGLER, GATE_VERSION, type GateInput, type KlyngeCfg } from '../klynge';
import { personFrames, type PersonaExportRow } from '../frames';

// Alle navne og årstal er opdigtede.
const CFG: KlyngeCfg = { kandidat: 0.5, sikker: 0.7 };

const f = (id: string, nameKey: string, birth: number | null = null, birthMax: number | null = birth,
           death: number | null = null): MatchFrame => ({
  id, nameKey, birthMin: birth, birthMax, deathMin: death, deathMax: death, sex: 'ukendt',
});

const persona = (key: string, name: string | null, birth: string | null = null, death: string | null = null): PersonaExportRow & { persona_key: string } => ({
  source_persona_id: `uuid-${key}`, persona_key: key, name, name_origin: 'accepted_interpretation',
  birth_raw: birth, birth_origin: birth ? 'accepted_interpretation' : null,
  death_raw: death, death_origin: death ? 'accepted_interpretation' : null,
});

type Del = { persons: Array<{ id: number; visning_navn: string; koen: null }>; facts: Array<{ id: number; subjekt_id: number; faktatype: 'fødsel' | 'død' }>;
  concs: Array<{ target_id: number; valgt_assertion_id: number | null }>; assertions: Array<{ id: number; date_min: string | null; date_max: string | null }> };
// En prod-person med evt. fødselsår og dødsår: person + fakta + valgte påstande.
function prodMedAar(id: number, navn: string, foedt?: number, doed?: number): Del {
  const out: Del = { persons: [{ id, visning_navn: navn, koen: null }], facts: [], concs: [], assertions: [] };
  const tilfoej = (offset: number, type: 'fødsel' | 'død', aar: number) => {
    out.facts.push({ id: id * 10 + offset, subjekt_id: id, faktatype: type });
    out.concs.push({ target_id: id * 10 + offset, valgt_assertion_id: id * 100 + offset });
    out.assertions.push({ id: id * 100 + offset, date_min: `${aar}-01-01`, date_max: `${aar}-12-31` });
  };
  if (foedt != null) tilfoej(1, 'fødsel', foedt);
  if (doed != null) tilfoej(2, 'død', doed);
  return out;
}
function samlPayload(...dele: Del[]) {
  return {
    persons: dele.flatMap((d) => d.persons), facts: dele.flatMap((d) => d.facts), concs: dele.flatMap((d) => d.concs),
    assertions: dele.flatMap((d) => d.assertions), extIds: [],
  };
}
const gateInput = (personas: GateInput['personas'], ...dele: Del[]): GateInput => ({
  personas, persons: samlPayload(...dele), write_list: [], egne_personer: [],
});

describe('klyngPersonas', () => {
  test('samme_navn_og_aar_klynges', () => {
    const k = klyngPersonas([f('a', 'karen brandt', 1850), f('b', 'karen brandt', 1850), f('c', 'ole vedel', 1851)], CFG);
    const ab = k.find((x) => x.medlemmer.includes('a'))!;
    expect(ab.medlemmer).toEqual(['a', 'b']);
    expect(ab.udfald).toBe('sikker');
    expect(ab.par).toEqual([{ a: 'a', b: 'b', score: 0.8 }]);
    expect(k.find((x) => x.medlemmer.includes('c'))!.udfald).toBe('sikker');
  });

  test('samme_navn_uden_aar_usikker', () => {
    // To ord og samme efternavn uden årstal: kandidatpar (0,6), aldrig sikkert -> ingen klynge, begge usikre.
    const k = klyngPersonas([f('a', 'karen brandt'), f('b', 'karen brandt')], CFG);
    expect(k.map((x) => x.medlemmer)).toEqual([['a'], ['b']]);
    expect(k.every((x) => x.udfald === 'usikker')).toBe(true);
    expect(k[0].par).toEqual([{ a: 'a', b: 'b', score: 0.6 }]);
  });

  test('ét-ords navne uden årstal er ikke kandidatpar: ingen kort-oversvømmelse', () => {
    const k = klyngPersonas([f('a', 'anna'), f('b', 'anna'), f('c', 'anna')], CFG);
    expect(k).toHaveLength(3);
    expect(k.every((x) => x.udfald === 'sikker' && x.par.length === 0)).toBe(true);
  });

  test('C1: modstridende fødselsår (1850/1853) bliver aldrig sikker', () => {
    const k = klyngPersonas([f('a', 'frode lind', 1850), f('b', 'frode lind', 1853)], CFG);
    expect(k.map((x) => x.medlemmer)).toEqual([['a'], ['b']]);
    expect(k.some((x) => x.udfald === 'sikker' && x.medlemmer.length > 1)).toBe(false);
  });

  test('C1: samme navn og fødselsår men døde 1851/1900 bliver ikke én klynge', () => {
    const k = klyngPersonas([f('a', 'frode lind', 1850, 1850, 1851), f('b', 'frode lind', 1850, 1850, 1900)], CFG);
    expect(k.map((x) => x.medlemmer)).toEqual([['a'], ['b']]);
  });

  test('C1: forskellige navne med samme fødselsår (frode lind / frands holm) bliver ikke én klynge', () => {
    const k = klyngPersonas([f('a', 'frode lind', 1850), f('b', 'frands holm', 1850)], CFG);
    expect(k.map((x) => x.medlemmer)).toEqual([['a'], ['b']]);
    // Navnelighed < 0,95 er aldrig sikker, selv om standardscoren (0,6*sim+0,2) kunne nå 0,7.
    expect(k.every((x) => x.medlemmer.length === 1)).toBe(true);
  });

  test('N1: næsten ens navne med samme fødselsår er ikke sikre (kun identisk navnenøgle)', () => {
    for (const [x, y] of [['frederik lind', 'frederikke lind'], ['carl lind', 'carla lind'], ['christian lind', 'christiane lind']]) {
      const k = klyngPersonas([f('a', x, 1850), f('b', y, 1850)], CFG);
      expect(k.map((c) => c.medlemmer)).toEqual([['a'], ['b']]);
      expect(k.every((c) => c.udfald === 'usikker')).toBe(true);
    }
  });

  test('N1: identisk navn og samme år er sikker, også i led B samme_klynge kun ved identisk navn', () => {
    const k = klyngPersonas([f('a', 'frederik lind', 1850), f('b', 'frederik lind', 1850)], CFG);
    expect(k).toHaveLength(1);
    expect(k[0].udfald).toBe('sikker');
    const input = gateInput([persona('p1', 'Frederik Lind', '1850')], prodMedAar(900, 'Frederikke Lind', 1850));
    input.write_list = [900];
    input.egne_personer = [{ person_id: 900, persona_keys: ['pk'] }];
    expect(koerGate(input, 'B', CFG).klynger[0].udfald).toBe('kort');
  });

  test('komplet kobling: kæde a-b-c, hvor a og c har modstridende år, er usikker', () => {
    // b overlapper begge; a (1850) og c (1855) har kendte, ikke-overlappende år (veto).
    const k = klyngPersonas([f('a', 'karen brandt', 1850), f('b', 'karen brandt', 1850, 1855), f('c', 'karen brandt', 1855)], CFG);
    expect(k).toHaveLength(1);
    expect(k[0].medlemmer).toEqual(['a', 'b', 'c']);
    expect(k[0].udfald).toBe('usikker');
    expect(k[0].aarsag).toContain('ikke_alle_par_sikre');
  });

  test('grænsepar til en udenforstående gør klyngen usikker', () => {
    // c har samme navn uden årstal: kandidatpar (0,6) til a og b, men aldrig sikkert.
    const k = klyngPersonas([f('a', 'karen brandt', 1850), f('b', 'karen brandt', 1850), f('c', 'karen brandt')], CFG);
    const ab = k.find((x) => x.medlemmer.includes('a'))!;
    expect(ab.medlemmer).toEqual(['a', 'b']);
    expect(ab.udfald).toBe('usikker');
    expect(ab.aarsag).toContain('graensepar');
  });

  test('klynge_id_stabilt', () => {
    const a = klyngPersonas([f('b', 'karen brandt', 1850), f('a', 'karen brandt', 1850)], CFG)[0];
    const b = klyngPersonas([f('a', 'karen brandt', 1850), f('b', 'karen brandt', 1850)], CFG)[0];
    expect(a.id).toBe(b.id);
    expect(a.id).toBe(createHash('sha256').update(JSON.stringify(['a', 'b'])).digest('hex'));
    expect(klyngeId(['b', 'a'])).toBe(a.id);
    expect(klyngeId(['a', 'c'])).not.toBe(a.id);
  });

  test('ingen_selvpar_intet_topk_tab', () => {
    // 12 ens personas (mere end standardens topK = 10): alle 66 par skal med, intet selvpar.
    const frames = Array.from({ length: 12 }, (_, i) => f(`p${String(i).padStart(2, '0')}`, 'karen brandt', 1850));
    const k = klyngPersonas(frames, CFG);
    expect(k).toHaveLength(1);
    expect(k[0].medlemmer).toHaveLength(12);
    expect(k[0].par).toHaveLength(66);
    expect(k[0].par.every((p) => p.a !== p.b && p.a < p.b)).toBe(true);
    expect(k[0].udfald).toBe('sikker');
    expect(klyngPersonas([f('a', 'karen brandt', 1850)], CFG)[0].par).toEqual([]);
  });

  test('blocking er en del af kontrakten: andet forbogstav scores ikke', () => {
    const k = klyngPersonas([f('a', 'karen brandt', 1850), f('b', 'maren brandt', 1850)], CFG);
    expect(k.every((x) => x.par.length === 0)).toBe(true);
  });

  test('persona_key skal være unik', () => {
    expect(() => klyngPersonas([f('a', 'x', 1), f('a', 'y', 2)], CFG)).toThrow();
  });
});

describe('koerGate: B31 prod-kandidater', () => {
  test('positiv_kontrol_navn_uden_aar', () => {
    // Opdigtet: to ord, samme efternavn, ingen årstal; standardscore = 0,6 * navnelighed ≈ 0,56 -> kort.
    const out = koerGate(gateInput([persona('p1', 'Anna Krag')], prodMedAar(7, 'Anne Krag')), 'A', CFG);
    const k = out.klynger[0];
    expect(k.prod_kandidater).toHaveLength(1);
    expect(k.prod_kandidater[0].person_id).toBe(7);
    expect(k.prod_kandidater[0].score).toBeGreaterThanOrEqual(CFG.kandidat);
    expect(k.prod_kandidater[0].score).toBeLessThan(CFG.sikker);
    expect(k.prod_kandidater[0].score).toBeCloseTo(0.56, 2);
    expect(k.udfald).toBe('kort');
  });

  test('en_ords_navn_uden_aar_ingen_kandidat', () => {
    const out = koerGate(gateInput([persona('p1', 'Anna')], prodMedAar(7, 'Anna'), prodMedAar(8, 'Anna Krag')), 'A', CFG);
    expect(out.klynger[0].prod_kandidater).toEqual([]);
    expect(out.klynger[0].udfald).toBe('ny_person');
    expect(out.registrering).toEqual([]);
  });

  test('efternavn_giver_kandidat', () => {
    const out = koerGate(gateInput([persona('p1', 'Anna Krag')], prodMedAar(7, 'Anna Krag')), 'A', CFG);
    expect(out.klynger[0].prod_kandidater).toEqual([{ person_id: 7, score: 0.6 }]);
    expect(out.klynger[0].udfald).toBe('kort');
  });

  test('aarsoverlap_giver_kandidat', () => {
    const out = koerGate(gateInput([persona('p1', 'Anna', '1850')], prodMedAar(7, 'Anna', 1850)), 'A', CFG);
    expect(out.klynger[0].prod_kandidater).toEqual([{ person_id: 7, score: 0.8 }]);
    expect(out.klynger[0].udfald).toBe('kort');
    const doed = koerGate(gateInput([persona('p1', 'Anna', null, '1900')], prodMedAar(7, 'Anna', undefined, 1900)), 'A', CFG);
    expect(doed.klynger[0].prod_kandidater).toEqual([{ person_id: 7, score: 0.7 }]);
  });

  test('modsigende_aar_ingen_kandidat', () => {
    // Veto: kendt og ikke-overlappende år nedlægger kandidaten, også ved samme (to-ords) navn og efternavn.
    const out = koerGate(gateInput([persona('p1', 'Anna Krag', '1850')], prodMedAar(7, 'Anna Krag', 1860)), 'A', CFG);
    expect(out.klynger[0].prod_kandidater).toEqual([]);
    expect(out.klynger[0].udfald).toBe('ny_person');
    const doed = koerGate(gateInput([persona('p1', 'Anna Krag', '1850', '1900')], prodMedAar(7, 'Anna Krag', 1850, 1930)), 'A', CFG);
    expect(doed.klynger[0].prod_kandidater).toEqual([]);
  });

  test('negativ_kontrol_intet_traef', () => {
    const out = koerGate(gateInput([persona('p1', 'Karen Brandt', '1850')], prodMedAar(7, 'Ole Vedel', 1850)), 'A', CFG);
    expect(out.klynger[0].prod_kandidater).toEqual([]);
    expect(out.klynger[0].egne_kandidater).toEqual([]);
    expect(out.klynger[0].udfald).toBe('ny_person');
    expect(out.registrering).toEqual([]);
  });

  test('klynge uden kandidater men med flere medlemmer er ny_person med alle medlemmer', () => {
    const out = koerGate(gateInput([persona('p1', 'Karen Brandt', '1850'), persona('p2', 'Karen Brandt', '1850')],
      prodMedAar(7, 'Ole Vedel', 1850)), 'A', CFG);
    expect(out.klynger).toHaveLength(1);
    expect(out.klynger[0].medlemmer).toEqual(['p1', 'p2']);
    expect(out.klynger[0].klynge_id).toBe(klyngeId(['p1', 'p2']));
    expect(out.klynger[0].udfald).toBe('ny_person');
  });

  test('prod-kandidat på sikker klynge giver kort, og skriveliste-personer er ikke prod-kandidater', () => {
    const input = gateInput([persona('p1', 'Karen Brandt', '1850')], prodMedAar(7, 'Karen Brandt', 1850),
      prodMedAar(900, 'Karen Brandt', 1850));
    input.write_list = [900];
    const out = koerGate(input, 'A', CFG);
    expect(out.klynger[0].prod_kandidater.map((c) => c.person_id)).toEqual([7]);
    expect(out.klynger[0].udfald).toBe('kort');
  });

  test('usikker klynge giver kort selv uden kandidater', () => {
    const out = koerGate(gateInput([persona('p1', 'Karen Brandt'), persona('p2', 'Karen Brandt')],
      prodMedAar(7, 'Ole Vedel', 1850)), 'A', CFG);
    expect(out.klynger.map((k) => k.udfald)).toEqual(['kort', 'kort']);
  });

  test('uden_navn: persona uden brugbart navn giver kort', () => {
    for (const navn of [null, '', 'NN']) {
      const out = koerGate(gateInput([persona('p1', navn, '1850')], prodMedAar(7, 'Ole Vedel', 1850)), 'A', CFG);
      expect(out.klynger[0].udfald).toBe('kort');
      expect(out.klynger[0].aarsag).toContain('uden_navn');
      expect(out.klynger[0].uden_navn).toBe(true);
    }
  });

  test('registrering_kun_prod: Candidate-form, rang 1..n, tier på standardskalaen', () => {
    const input = gateInput([persona('p1', 'Karen Brandt', '1850')], prodMedAar(7, 'Karen Brandt', 1850),
      prodMedAar(8, 'Karen Brandt', 1851), prodMedAar(900, 'Karen Brandt', 1850));
    input.write_list = [900];
    input.egne_personer = [{ person_id: 900, persona_keys: ['pk-9'] }];
    const out = koerGate(input, 'B', CFG);
    expect(out.registrering.map((c) => [c.source_persona_id, c.candidate_person_id, c.rank])).toEqual([['uuid-p1', 7, 1]]);
    expect(out.registrering[0].score).toBe(0.8);
    expect(out.registrering[0].tier).toBe('review');   // standardscore 0,8 < autoCutoff 0,9
    expect(out.registrering[0].basis.signals).toEqual(['name', 'birth']);
    // Træf mod importens egne personer registreres aldrig.
    expect(out.registrering.some((c) => c.candidate_person_id === 900)).toBe(false);
  });

  test('registrering: rang uden huller når flere kandidater', () => {
    const out = koerGate(gateInput([persona('p1', 'Anna Krag')], prodMedAar(7, 'Anna Krag'), prodMedAar(8, 'Anne Krag')), 'A', CFG);
    expect(out.registrering.map((c) => [c.candidate_person_id, c.rank])).toEqual([[7, 1], [8, 2]]);
  });
});

describe('koerGate: led B', () => {
  const ledB = (egenNavn: string, egenAar: number | undefined, personaNavn: string, personaAar: string | undefined) => {
    const input = gateInput([persona('p1', personaNavn, personaAar ?? null)], prodMedAar(900, egenNavn, egenAar));
    input.write_list = [900];
    input.egne_personer = [{ person_id: 900, persona_keys: ['pk-hoved'] }];
    return input;
  };

  test('led_b_egne_kandidater_adskilt', () => {
    const input = ledB('Karen Brandt', 1850, 'Karen Brandt', '1850');
    const b = koerGate(input, 'B', CFG);
    expect(b.klynger[0].prod_kandidater).toEqual([]);
    expect(b.klynger[0].egne_kandidater).toEqual([{ person_id: 900, persona_keys: ['pk-hoved'], score: 0.8 }]);
    expect(b.klynger[0].udfald).toBe('samme_klynge');
    expect(b.registrering).toEqual([]);
    // Led A kender ikke importens egne personer.
    const a = koerGate(input, 'A', CFG);
    expect(a.klynger[0].egne_kandidater).toEqual([]);
    expect(a.klynger[0].udfald).toBe('ny_person');
  });

  test('led B: grænsetræf mod egen person giver kort', () => {
    expect(koerGate(ledB('Anne Krag', undefined, 'Anna Krag', undefined), 'B', CFG).klynger[0].udfald).toBe('kort');
  });

  test('led B: to sikre egne personer giver kort', () => {
    const input = gateInput([persona('p1', 'Karen Brandt', '1850')], prodMedAar(900, 'Karen Brandt', 1850), prodMedAar(901, 'Karen Brandt', 1850));
    input.write_list = [900, 901];
    input.egne_personer = [{ person_id: 900, persona_keys: ['a'] }, { person_id: 901, persona_keys: ['b'] }];
    expect(koerGate(input, 'B', CFG).klynger[0].udfald).toBe('kort');
  });

  test('led B: én egen person med to personas er ÉN egen kandidat (M2)', () => {
    const input = ledB('Karen Brandt', 1850, 'Karen Brandt', '1850');
    input.egne_personer = [{ person_id: 900, persona_keys: ['x', 'y'] }];
    const k = koerGate(input, 'B', CFG).klynger[0];
    expect(k.egne_kandidater).toEqual([{ person_id: 900, persona_keys: ['x', 'y'], score: 0.8 }]);
    expect(k.udfald).toBe('samme_klynge');
  });

  test('egen person uden for payload afvises', () => {
    const input = gateInput([persona('p1', 'Karen Brandt', '1850')], prodMedAar(7, 'Ole Vedel', 1850));
    input.egne_personer = [{ person_id: 900, persona_keys: ['x'] }];
    expect(() => koerGate(input, 'B', CFG)).toThrow();
  });
});

describe('koerGate: øvrigt', () => {
  test('tærskler valideres', () => {
    expect(() => koerGate(gateInput([]), 'A', { kandidat: 0.8, sikker: 0.7 })).toThrow();
  });

  test('persona uden persona_key bruger source_persona_id', () => {
    const { persona_key: _ignored, ...uden } = persona('p1', 'Karen Brandt', '1850');
    const out = koerGate(gateInput([uden], prodMedAar(7, 'Ole Vedel', 1850)), 'A', CFG);
    expect(out.klynger[0].medlemmer).toEqual(['uuid-p1']);
  });

  test('kort_hash_lokal', () => {
    const base = () => gateInput([persona('p1', 'Anna Krag', '1850')], prodMedAar(7, 'Anna Krag', 1850), prodMedAar(50, 'Ole Vedel', 1700));
    const h0 = koerGate(base(), 'A', CFG).klynger[0].kort_hash;
    // En urelateret prod-person (anden bogstav-blok) ændres, og en ny tilføjes: hashen er uændret.
    const uafh = base();
    uafh.persons.persons.find((p) => p.id === 50)!.visning_navn = 'Ole Vestergaard';
    uafh.persons.persons.push({ id: 51, visning_navn: 'Mette Vang', koen: null });
    expect(koerGate(uafh, 'A', CFG).klynger[0].kort_hash).toBe(h0);
    // Kandidatens navn ændres: hashen ændres.
    const kand = base();
    kand.persons.persons.find((p) => p.id === 7)!.visning_navn = 'Anna Kragh';
    expect(koerGate(kand, 'A', CFG).klynger[0].kort_hash).not.toBe(h0);
    // Medlemmets år ændres: hashen ændres.
    const medlem = base();
    medlem.personas[0] = persona('p1', 'Anna Krag', '1851');
    expect(koerGate(medlem, 'A', CFG).klynger[0].kort_hash).not.toBe(h0);
    // Tærskler er med i hashen.
    expect(koerGate(base(), 'A', { kandidat: 0.5, sikker: 0.8 }).klynger[0].kort_hash).not.toBe(h0);
  });

  test('kort_hash for egne personer er uafhængig af det lokale person-id', () => {
    const lav = (id: number) => {
      const input = gateInput([persona('p1', 'Karen Brandt', '1850')], prodMedAar(id, 'Karen Brandt', 1850));
      input.write_list = [id];
      input.egne_personer = [{ person_id: id, persona_keys: ['pk-hoved'] }];
      return koerGate(input, 'B', CFG).klynger[0].kort_hash;
    };
    expect(lav(900)).toBe(lav(901));
  });
});

describe('eksportens beskæring (M4)', () => {
  test('frames er uændrede, når same_as, family_context og faktatekst er fjernet', () => {
    const rig = {
      persons: [{ id: 1, visning_navn: 'Anna Krag', visning_fuldt_navn: 'Anna Marie Krag', koen: 'kvinde', staged: false }],
      facts: [{ id: 11, subjekt_id: 1, faktatype: 'fødsel' }, { id: 12, subjekt_id: 1, faktatype: 'titel' }],
      concs: [{ target_id: 11, valgt_assertion_id: 111 }, { target_id: 12, valgt_assertion_id: 112 }],
      assertions: [{ id: 111, date_min: '1850-01-01', date_max: '1850-12-31', vaerdi_tekst: 'noget' }, { id: 112, date_min: null, date_max: null, vaerdi_tekst: 'Baronesse' }],
      extIds: [{ person_id: 1, source_id: 3, linje: 'X', nr: 5 }],
    };
    const beskaaret = {
      persons: [{ id: 1, visning_navn: 'Anna Krag', koen: 'kvinde' }],
      facts: [{ id: 11, subjekt_id: 1, faktatype: 'fødsel' }],
      concs: [{ target_id: 11, valgt_assertion_id: 111 }],
      assertions: [{ id: 111, date_min: '1850-01-01', date_max: '1850-12-31' }],
      extIds: [],
    };
    expect(personFrames(beskaaret)).toEqual(personFrames(rig));
  });
});

describe('registreringRun (K1)', () => {
  test('har præcis serverens fem nøgler, gatens version og tærsklerne med led', () => {
    const run = registreringRun({ source_id: 3, input_spec: { a: 1 }, input_sha256: 'a'.repeat(64) }, 'B', CFG);
    expect(Object.keys(run).sort()).toEqual([...REGISTRERING_RUN_NOEGLER]);
    expect(run.generator_version).toBe(GATE_VERSION);
    expect(run.config).toEqual({ kandidat: 0.5, sikker: 0.7, led: 'B' });
    expect(run.source_id).toBe(3);
  });

  // Kontrakt: serveren sorterer gatekørsler fra på præfikset `import-gate-` (generator_version); en ændret konstant må ikke miste det.
  test('GATE_VERSION begynder med import-gate-', () => {
    expect(GATE_VERSION.startsWith('import-gate-')).toBe(true);
  });
});
