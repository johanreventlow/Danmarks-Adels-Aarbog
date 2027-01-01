// »Ret« på læsernes personside (#552, spec 2026-12-23 §6.2). Kun for redaktionen: filen hentes først, når kontakten slås til.
// Valget af, hvilken post eller familie en knap fører til, bor her, så gæster ikke henter det.
import { useId, useState, type CSSProperties } from 'react';
import {
  byggStatuslinje, erKunSlaegten, faktaTypeNavn, leveaarForGruppe, samlingsRaekkefoelge, udgaveForKilder, vaelgTitelKilde, type FamilieModel, type ParKilder, type PublicPersonFactRow,
  type Udgave, type UdgaveChip, type UdgaveFaktaLinje,
} from '@daa/core';
import { Link } from '../../Link';
import type { RetSted } from '../PersonFakta';
import { retAdresse, retVejForAfsnit } from '../../data/retAdresse';
import { T } from '../../theme';
import { useSmalSkaerm } from '../../useSmalSkaerm';

type Afsnit = Parameters<typeof retVejForAfsnit>[0];
type Kilde = { navn: string; ider: string[]; relation?: boolean };

export type RetPlads =
  | { slags: 'sted'; sted: RetSted; linjer: UdgaveFaktaLinje[]; foedt: boolean; raekker?: PublicPersonFactRow[] }
  | { slags: 'fakta'; ider: string[]; navn: string; faktatype?: string; raekker?: PublicPersonFactRow[] }
  | { slags: 'relation'; ider: string[]; navn: string }
  | { slags: 'afsnit'; afsnit: Afsnit; id: string; navn: string; tekst?: string }
  | { slags: 'biografi'; chip: UdgaveChip | null }
  | { slags: 'billeder'; navn: string; media: { personId?: string }[]; model: FamilieModel }
  | { slags: 'vielse'; navn: string; familier: string[]; valgt?: string; kilder: Record<string, ParKilder>; udgaver: readonly Udgave[] }
  | { slags: 'beregnet'; kilder: Kilde[]; forklaring: string; navn: string }
  | { slags: 'leveaar'; aar: string; model: FamilieModel; raekker?: PublicPersonFactRow[]; tilstand?: 'henter' | 'fejl' }
  | { slags: 'statuslinje'; linje: string; model: FamilieModel; hofKilder: readonly string[] | null; raekker?: PublicPersonFactRow[]; embeder: { label?: string; rolle: string | null; relationIds?: string[] }[] };

/** De slags, redaktionens formularer kender (FELT_FAKTATYPE; en test holder dem ens uden at hente skrivelaget hertil). */
export const KENDTE_FAKTATYPER: ReadonlySet<string> = new Set(['navn', 'fødenavn', 'fødsel', 'død', 'titel', 'dåb', 'begravelse',
  'floruit', 'naturalisering', 'overhoved', 'dekoration', 'dødsårsag', 'klosterindgang', 'tilnavn', 'adling',
  'slægtsnavn', 'slægtsnavn_personligt']);

const KNAP: CSSProperties = { display: 'inline-flex', alignItems: 'center', alignSelf: 'flex-start', fontFamily: T.sans, fontSize: 13, lineHeight: '18px', fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: 0, cursor: 'pointer', textDecoration: 'underline' };
const TEKST: CSSProperties = { alignSelf: 'flex-start', fontFamily: T.sans, fontSize: 12, color: T.inkMuted };

type Beregnet = Extract<RetPlads, { slags: 'beregnet' }>;

// Årene og titlen ved navnet følger ikke udgavevælgeren: de tages fra den samme person-række uanset valget. Rækken findes
// med kernens regel, og linkene går til dens fakta; står den i en anden udgave end den valgte, nævnes udgaven.
// Kun afklarede, valgte rækker, som databasens visning_* og hofKilder i PersonSide.
function postensRaekker(raekker: PublicPersonFactRow[], personId: string, gruppe: string[] = []) {
  const valgte = raekker.filter((r) => r.chosen && r.conclusion_status === 'afklaret');
  return samlingsRaekkefoelge(personId, [...gruppe, ...valgte.map((r) => String(r.person_id))])
    .map((id) => ({ id, egne: valgte.filter((r) => String(r.person_id) === id) }));
}
// Årsspændet over de daterede påstande, som regen_person_floruit (vielserne står ikke i rækkerne).
const dateret = (r: PublicPersonFactRow) => r.faktatype !== 'fødsel' && r.faktatype !== 'død' && !!(r.date_min || r.date_max);
function floruit(egne: PublicPersonFactRow[]): string | null {
  const aar = egne.filter(dateret).flatMap((r) => [r.date_min, r.date_max]).flatMap((d) => (d ? [parseInt(d, 10)] : []));
  if (!aar.length) return null;
  const lo = Math.min(...aar), hi = Math.max(...aar);
  return lo === hi ? `${lo}` : `${lo}–${hi}`;
}
function linksTil(raekker: PublicPersonFactRow[], udgave: string | null): Kilde[] {
  const prType = new Map<string, PublicPersonFactRow[]>();
  for (const r of raekker) prType.set(r.faktatype, [...(prType.get(r.faktatype) ?? []), r]);
  return [...prType].map(([type, rows]) => {
    // En anden udgave nævnes kun, når ingen af rækkerne hører til den valgte.
    const anden = rows.some((r) => String(r.source_id) === udgave) ? undefined : rows.find((r) => r.source_id != null);
    return { navn: `${faktaTypeNavn(type, {})}${anden?.source_label ? `, i ${anden.source_label}` : ''}`, ider: [...new Set(rows.map((r) => String(r.fact_id)))] };
  });
}

// Leveårene bygger på fødsels- og dødsposterne; er de kun »nævnt«, på de daterede. Uden fakta påstås intet.
function leveaar(p: Extract<RetPlads, { slags: 'leveaar' }>, id: string, udgave: string | null): Beregnet {
  const svar = (kilder: Kilde[], forklaring: string): Beregnet => ({ slags: 'beregnet', navn: 'Leveår', kilder, forklaring });
  if (p.tilstand) return svar([], p.tilstand === 'henter' ? 'Henter …' : 'Oplysningerne kunne ikke hentes.');
  // Hele den foldede gruppe: kernen skriver årene forskelligt for én og for flere poster.
  const gruppe = Object.entries(p.model.canonicalIdById ?? {}).filter(([, canon]) => canon === id).map(([alias]) => alias);
  const poster = postensRaekker(p.raekker ?? [], id, gruppe);
  const { aar, kildeId } = leveaarForGruppe(poster.map(({ id: personId, egne }) => {
    // Fødsel og død er bogens dato (date_raw), som databasens visning_foedt og visning_doed.
    const dato = (type: string) => egne.find((r) => r.faktatype === type)?.date_raw || null;
    const foedt = dato('fødsel'), doed = dato('død');
    return { id: personId, foedt, doed, floruit: foedt || doed ? null : floruit(egne), udgaveAar: p.model.udgaveAarForPersonRaekke?.[personId] ?? null };
  }));
  // Passer de udregnede år ikke med årene ved navnet, påstås intet.
  const egne = aar === p.aar ? poster.find((x) => x.id === kildeId)!.egne : [];
  const liv = linksTil(egne.filter((r) => (r.faktatype === 'fødsel' || r.faktatype === 'død') && r.date_raw), udgave);
  if (liv.length) return svar(liv, 'Årene bygger på:');
  if (/^Nævn/.test(p.aar) && egne.some(dateret)) return svar(linksTil(egne.filter(dateret), udgave), 'Årene er de første og sidste, personen er nævnt i.');
  return svar([], 'Årene står ikke på en linje på siden.');
}

// Statuslinjens dele findes ved at spørge byggStatuslinje uden den enkelte kilde; reglen står kun dér.
function statusforklaring(p: Extract<RetPlads, { slags: 'statuslinje' }>, id: string, udgave: string | null): Beregnet {
  const med = (hof: readonly string[] | null, model: FamilieModel = p.model) => byggStatuslinje(model, id, hof);
  const uden = med(null);
  const harHof = uden !== p.linje;
  const embeder = harHof ? p.embeder.filter((o) => !!o.rolle && med([o.rolle]) === p.linje) : [];
  const egen = !!uden && !/^Gift /.test(uden);
  const titel = egen || (harHof && !embeder.length);
  const andet = (over: Partial<FamilieModel>) => med(p.hofKilder, { ...p.model, ...over }) !== p.linje;
  // En linje, der kun er slægten selv, vises ikke på siden: dér er det navnet, delen kommer fra.
  const linjer = [id, ...(p.model.indexes.spousesBy[id] ?? []).flatMap((s) => s.id ?? [])].flatMap((x) => p.model.lineage?.byPerson[x] ?? []);
  const linjeOrd = linjer.length && linjer.every((k) => erKunSlaegten(p.model.lineage, k)) ? 'navn' : 'linje';
  const dele = [
    titel && 'titel', embeder.length > 0 && 'embede',
    andet({ lineage: undefined }) ? linjeOrd : andet({ slaegtsnavn: undefined, slaegtsnavne: undefined, foedenavne: undefined }) && 'navn',
    /(^|, )gift /i.test(p.linje) && 'ægteskab',
  ].filter((x): x is string => !!x);
  // Titlen ved navnet tages fra én række; en hoftitel kan stå på en anden.
  const titler = postensRaekker(p.raekker ?? [], id).map((x) => {
    const rows = x.egne.filter((r) => r.faktatype === 'titel' && r.vaerdi_tekst);
    return { rows, title: rows[0]?.vaerdi_tekst };
  });
  const titelRaekker = !titel ? [] : [
    ...(egen ? vaelgTitelKilde(titler)?.rows ?? [] : []),
    ...(harHof && !embeder.length ? titler.flatMap((x) => x.rows).filter((r) => med([r.vaerdi_tekst!]) === p.linje) : []),
  ];
  return {
    slags: 'beregnet', navn: 'Statuslinje',
    forklaring: `Sat sammen af ${dele.length > 1 ? `${dele.slice(0, -1).join(', ')} og ${dele[dele.length - 1]}` : dele[0] ?? 'oplysningerne på siden'}.`,
    kilder: [
      ...linksTil(titelRaekker, udgave),
      ...embeder.filter((o) => o.label && o.relationIds?.length).map((o) => ({ navn: o.label!, ider: o.relationIds!, relation: true })),
    ],
  };
}

// Linjen, noten, »Kun i«-rækken eller redaktionens oplysning: fakta og navnet til skærmlæsere (unikt på siden).
function fraSted({ sted: { linje: l, note: o, kunI: k, egen }, linjer, foedt, raekker }: Extract<RetPlads, { slags: 'sted' }>): Extract<RetPlads, { slags: 'fakta' }> {
  const linjeNavn = (x: UdgaveFaktaLinje) => faktaTypeNavn(x.faktatype, { foedtISlaegten: foedt, fornavne: x.fornavne != null, medSlaegtsnavn: x.valgtNavn?.medSlaegtsnavn === true });
  const faktatype = (l ?? k!).faktatype;
  // Værdien kommer kun med, når navnet ellers ville gå igen.
  let navn = l ? linjeNavn(l) : `${faktaTypeNavn(faktatype, { foedtISlaegten: foedt })}, kun i ${k!.udgave.label}`;
  if (l && !o && linjer.filter((x) => linjeNavn(x) === navn).length > 1) navn = `${navn}: ${l.vaerdi}`;
  if (o) {
    const flere = l!.ogsaaSom!.filter((x) => x.udgave.sourceId === o.udgave.sourceId).length > 1;
    return { slags: 'fakta', faktatype, raekker, ider: o.factIds ?? [], navn: `noten om ${navn} i ${o.udgave.label}${flere ? `, ${o.vaerdi}` : ''}` };
  }
  const flere = !!egen && (!!l?.erRedaktionens || (l ?? k!).redaktionens!.length > 1);
  return {
    slags: 'fakta', faktatype, raekker, ider: (egen ?? l ?? k!).factIds ?? [],
    navn: egen || l?.erRedaktionens ? `redaktionens oplysning: ${navn}${flere && egen?.vaerdi ? `, ${egen.vaerdi}` : ''}` : navn,
  };
}

export default function RetKnap({ plads: valgt, personId, udgave }: { plads: RetPlads; personId: string; udgave: string | null }) {
  const plads = valgt.slags === 'sted' ? fraSted(valgt) : valgt;
  const smal = useSmalSkaerm();
  // På telefon står ordet øverst i trykfladen, så det flugter med linjen ved siden af.
  const stil: CSSProperties = smal ? { ...KNAP, alignItems: 'flex-start', minHeight: 44, minWidth: 44 } : KNAP;
  const [aaben, setAaben] = useState(false);
  const boks = useId();
  const gammel = (p: Extract<RetPlads, { slags: 'afsnit' }>) => {
    const vej = retVejForAfsnit(p.afsnit, p.id);
    if (vej.vej === 'ikke-endnu' || !p.id) return <span style={TEKST}>Kan ikke rettes endnu</span>;
    if (vej.vej === 'gammel' && smal) return <span style={TEKST}>Rettes på computer</span>;
    return <Link href={vej.href} aria-label={`Ret ${p.navn}`} style={stil}>{p.tekst ?? 'Ret'}</Link>;
  };
  // Flere mulige mål: ét link til hvert, med udgavens navn. På telefon siges det kun én gang.
  const flere = (afsnit: Afsnit, navn: string, maal: { id: string; udgave: string }[]) => {
    const post = (m: { id: string; udgave: string }) => gammel({ slags: 'afsnit', afsnit, id: m.id, navn: `${navn}, ${m.udgave}`, tekst: `Ret (${m.udgave})` });
    if (smal) return post(maal[0]);
    return <span style={{ display: 'inline-flex', flexWrap: 'wrap', gap: 12 }}>{maal.map((m) => <span key={m.id}>{post(m)}</span>)}</span>;
  };

  if (plads.slags === 'biografi') {
    const version = plads.chip?.art === 'post' ? (plads.chip.version as { personId?: number | string }) : null;
    return gammel({ slags: 'afsnit', afsnit: 'biografi', id: String(version?.personId ?? personId), navn: 'biografien' });
  }
  if (plads.slags === 'billeder') {
    const raekker = [...new Set(plads.media.map((m) => m.personId ?? personId))];
    if (raekker.length < 2) return gammel({ slags: 'afsnit', afsnit: 'billeder', id: raekker[0] ?? personId, navn: plads.navn });
    const navnPaa = (r: string) => plads.model.udgaver?.find((u) => u.sourceId === plads.model.udgaveForPersonRaekke?.[r])?.label;
    return flere('billeder', plads.navn, raekker.map((id, i) => ({ id, udgave: navnPaa(id) ?? `post ${i + 1}` })));
  }
  if (plads.slags === 'vielse') {
    const en = plads.familier.length < 2 ? plads.familier[0] ?? '' : plads.valgt;
    if (en !== undefined) return gammel({ slags: 'afsnit', afsnit: 'familie', id: en, navn: plads.navn });
    const navne = plads.familier.map((f) => udgaveForKilder(plads.kilder[f]?.vielse ?? [], plads.udgaver)?.udgave.label);
    return flere('familie', plads.navn, plads.familier.map((id, i) => ({
      id, udgave: navne[i] && navne.indexOf(navne[i]) === navne.lastIndexOf(navne[i]) ? navne[i]! : `familie ${i + 1}`,
    })));
  }
  const beregnet = plads.slags === 'leveaar' ? leveaar(plads, personId, udgave) : plads.slags === 'statuslinje' ? statusforklaring(plads, personId, udgave)
    : plads.slags === 'beregnet' ? plads : null;
  if (beregnet) {
    return (
      <span style={{ display: 'flex', flexDirection: 'column', gap: 4, alignItems: 'flex-start' }}>
        <button type="button" aria-label={`Hvor kommer det fra? ${beregnet.navn}`} aria-expanded={aaben} aria-controls={aaben ? boks : undefined} onClick={() => setAaben((a) => !a)} style={stil}>
          Hvor kommer det fra?
        </button>
        {aaben && (
          <span id={boks} style={{ display: 'flex', flexWrap: 'wrap', alignItems: smal ? 'flex-start' : 'center', gap: '4px 14px' }}>
            <span style={TEKST}>{beregnet.forklaring}</span>
            {beregnet.kilder.map((k) => <Link key={k.ider.join(',')} href={retAdresse(personId, k.relation ? { udgave, relation: k.ider } : { udgave, fakta: k.ider })} style={stil}>{k.navn}</Link>)}
          </span>
        )}
      </span>
    );
  }
  const p = plads as Extract<RetPlads, { slags: 'fakta' | 'relation' | 'afsnit' }>;
  if (p.slags === 'afsnit') return gammel(p);
  // Uden id'er eller formular fører »Ret« til den gamle skærm, på faktummets egen række, hvis den kendes.
  if (!p.ider.length || (p.slags === 'fakta' && p.faktatype && !KENDTE_FAKTATYPER.has(p.faktatype))) {
    const raekke = p.slags === 'fakta' ? p.raekker?.find((r) => String(r.fact_id) === p.ider[0])?.person_id : undefined;
    return gammel({ slags: 'afsnit', afsnit: 'anden-faktatype', id: String(raekke ?? personId), navn: p.navn });
  }
  return <Link href={retAdresse(personId, p.slags === 'fakta' ? { udgave, fakta: p.ider } : { udgave, relation: p.ider })} aria-label={`Ret ${p.navn}`} style={stil}>Ret</Link>;
}
