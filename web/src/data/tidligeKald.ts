// De kald, hver side med hele slægten begynder med (model.ts), sendt af startfilen, når appens fil er hentet, men før den kører (#622 trin 6).
// Appen spørger, som den altid gør; Supabase-klienten får startfilens svar i stedet for at spørge igen (supabase.ts), når både adressen og
// loginet er præcis det samme. Et svar kan derfor aldrig nå en anden læser end den, det er hentet for. Også databasens fejl gives videre,
// så appen ikke spørger en presset database en gang mere end ellers; kun ved et netudfald spørger den selv.
//
// Ligger i startfilen; ingen tunge imports her. Adresserne er låst til appens egne med en test (tidligeKald.test.ts).
import { forhaandsHentForsideData } from './forside/forhaand';
import { parseFolgesvendPath, SLAEGTER, type Slaegt } from './nav';
import { gemtLogin } from './tidligKreds';

const REST = `${import.meta.env.VITE_SUPABASE_URL}/rest/v1/`;
const NOEGLE: string = import.meta.env.VITE_SUPABASE_ANON_KEY;
const GYLDIG_MS = 30_000; // et svar, siden ikke fik brug for ved start, er forældet, når den spørger senere

const adresse = (tabel: string, valg: Record<string, string>) => `${tabel}?${new URLSearchParams(valg)}`; // samme skrivemåde som klientens
const alle = (tabel: string, select: string, orden: string) =>
  adresse(tabel, { select, order: orden.split(',').map((f) => `${f}.asc`).join(), offset: '0', limit: '1000' });
const FAELLES = [ // faellesTabeller.ts
  alle('lineage', 'id,source_id,kode,navn,canonical_label,slaegt_id,slaegtsnavn,parent_lineage_id', 'id'),
  alle('lineage_scheme', 'id,slaegt_id,source_id,kind', 'id'),
  alle('lineage_scheme_entry', 'id,scheme_id,code,label', 'id'),
  alle('lineage_scheme_entry_lineage', 'entry_id,lineage_id,relation_kind', 'entry_id,lineage_id,relation_kind'),
  alle('source', 'id,slags,titel,udgave,aar,ekstern', 'id'),
];
const SLAEGT = [
  'rpc/public_slaegt_personer', 'rpc/public_slaegt_familier', 'rpc/public_person_source_coordinates_samlet', ...FAELLES,
  alle('estate', 'id,navn,slags,sted_id,godssted_id', 'id'),
];
const UDSNIT = 'rpc/public_slaegt_udsnit'; // udsnit.ts
const SLAEGTSLISTEN = alle('slaegt', 'id,slug,navn,sorteringsnavn,status', 'id'); // slaegtRaekker.ts
const PINS = alle('feed_pin', 'kort_noegle,handling,oprettet_naar', 'oprettet_naar,kort_noegle'); // forsidens blade venter på dem
// Slægtssidens indledning, spurgt præcis som fetchAbout i public.ts, der stadig er læseren af teksten: dens største tekst og kun få kB, så den venter ikke på appens fil.
const INDLEDNING = [
  adresse('narrative', {
    select: 'id,subjekt_type,subjekt_id,source_id,tekst,source:source_id(slags,titel,aar,udgave)', subjekt_type: 'in.(slaegt,lineage)', privat: 'eq.false',
  }),
  adresse('lineage', { select: 'id,navn,kode,slaegt_id', order: 'kode.asc' }),
];

const paaVej = new Map<string, { login: string; tid: number; svar: Promise<Response | null> }>();

const sidenPaa = (sti: string, soeg: string) =>
  (sti === '/redaktion' || sti.startsWith('/redaktion/') ? { mode: 'redaktion', slaegt: null } : parseFolgesvendPath(sti, soeg, SLAEGTER, true));

function send(kaldene: string[]): void {
  const gemt = gemtLogin();
  if (gemt === undefined) return;
  const login = `Bearer ${gemt?.token ?? NOEGLE}`;
  for (const kald of kaldene) {
    const svar = fetch(REST + kald, { headers: { apikey: NOEGLE, Authorization: login } }).catch(() => null);
    paaVej.set(REST + kald, { login, tid: Date.now(), svar });
  }
}

// Slægtens side, kort og stamtræ begynder med slægtens udsnit (#622 punkt 1b). Adressen har slægtens navn, databasen vil have dens id, og det står i slægtslisten,
// som er sendt fra startfilens første linje. Står slægten der ikke, hentes intet.
const harUdsnit = ({ mode, slaegt }: { mode: string; slaegt: string | null }) => mode === 'about' || mode === 'kort' || (mode === 'tree' && !!slaegt);
const UDGIVET = ['active', 'historical']; // som erUdgivetSlaegt i @daa/core (låst af testen); en skjult slægts data spørges der ikke om
let udsnittet: Promise<void> | null = null; // mens listen læses, kan appen nå at spørge; så venter den på, at udsnittet er sendt
async function spoergUdsnit(sti: string, soeg: string): Promise<void> {
  const svar = await paaVej.get(REST + SLAEGTSLISTEN)!.svar;
  const liste = (await svar!.clone().json() as (Slaegt & { status: string })[]).filter((s) => UDGIVET.includes(s.status)); // en kopi: appen læser selv svaret
  const side = parseFolgesvendPath(sti, soeg, liste), { mode } = side;
  const id = liste.find((s) => s.slug === side.slaegt)?.id;
  if (id && harUdsnit(side)) send([`${UDSNIT}?p_slaegt_id=${id}`, ...(mode === 'tree' ? [] : ['rpc/public_besiddelse_slaegter']), ...FAELLES, ...(mode === 'about' ? [PINS] : [])]);
}

/**
 * Fra startfilens første linje, samtidig med appens fil. På en adresse med en slægt, koden ikke kender, spørges der kun om slægtslisten:
 * først når den siger, at slægten findes, hentes slægtens data.
 */
export function spoergIndledning(sti: string, soeg: string): void {
  const side = sidenPaa(sti, soeg);
  if (side.mode === 'about') send(INDLEDNING);
  if (side.mode === 'slaegtVenter' || harUdsnit(side)) send([SLAEGTSLISTEN]);
}

export function spoergTidligt(sti: string, soeg: string): void {
  const side = sidenPaa(sti, soeg), { mode } = side;
  if (mode === 'slaegtVenter' || harUdsnit(side)) {
    udsnittet = spoergUdsnit(sti, soeg).catch(() => {}); // appen spørger selv
    return;
  }
  if (mode === 'redaktion' || mode === 'person' || mode === 'ukendtSlaegt' || mode === 'ukendtSide') return; // personsiden har sin egen (tidligKreds.ts)
  send(mode === 'home' ? [...SLAEGT, SLAEGTSLISTEN, PINS] : [...SLAEGT, SLAEGTSLISTEN]);
}

let begyndt = false;
/** Sidens første kald, én gang pr. indlæsning: slægtens (ovenfor) og på sider med feedet forsidens færdigpakkede fil (#607 pkt 2). */
export function begyndSiden(): void {
  if (begyndt) return;
  begyndt = true;
  const { pathname, search } = window.location;
  spoergTidligt(pathname, search);
  forhaandsHentForsideData(pathname, search);
}

/** fetch til Supabase-klienten: giver startfilens svar på samme spørgsmål med samme login, højst én gang; ellers et almindeligt kald. */
export const hentMedTidlige: typeof fetch = async (input, init) => {
  if (udsnittet && typeof input === 'string' && input.includes(UDSNIT)) await udsnittet;
  const tidligt = typeof input === 'string' && (init?.method ?? 'GET') === 'GET' ? paaVej.get(input) : undefined;
  if (tidligt) {
    paaVej.delete(input as string);
    const hoveder = new Headers(init?.headers);
    // Et kald, der kan afbrydes eller beder om en anden form (.single()), har startfilen ikke stillet.
    const samme = hoveder.get('Authorization') === tidligt.login && !init?.signal && !hoveder.has('Accept');
    if (samme && Date.now() - tidligt.tid < GYLDIG_MS) {
      const svar = await tidligt.svar;
      if (svar) return svar;
    }
  }
  // Henter appen selv slægtslisten, hænger eller fejlede startfilens; så må udsnittet ikke vente på den (»Prøv igen«).
  if (input === REST + SLAEGTSLISTEN) udsnittet = null;
  return fetch(input, init);
};
