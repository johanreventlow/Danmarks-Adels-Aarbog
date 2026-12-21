// Delt visning af godser (web + mobil): godsets art (`estate.slags`).

// Samme seks koder som `vocab` (scheme `estate_slags`), som databasens trigger håndhæver; db-verify.sql låser
// rækkerne til denne liste. Et nyt gods-slags = en vocab-række + en linje her (#471).
export const ESTATE_SLAGS = ['gård', 'byejendom', 'grevskab', 'baroni', 'stamhus', 'ikke_gods'] as const;
export type EstateSlags = (typeof ESTATE_SLAGS)[number];

// »Ikke et gods«: bogen nævner intet gods (fx en forlening eller en skænkning). Rækken og dens ejerforhold bliver i
// databasen, men skjules fra lister, søgning, feed, kort og personsider; direkte link viser den stadig (#471).
export function erIkkeGods(slags: string | null | undefined): boolean {
  return slags === 'ikke_gods';
}

// Majoraterne: de bundne formuer (ikke en almindelig gård eller en byejendom).
export const MAJORAT_SLAGS: ReadonlySet<EstateSlags> = new Set<EstateSlags>(['grevskab', 'baroni', 'stamhus']);

const ETIKETTER: Record<EstateSlags, string> = { gård: 'Gård', byejendom: 'Byejendom', grevskab: 'Grevskab', baroni: 'Baroni', stamhus: 'Stamhus', ikke_gods: 'Ikke et gods' };

// Label til visning; NULL og ukendte koder giver null (ingen art at vise).
export function estateArtEtiket(slags: string | null): string | null {
  return slags !== null && Object.prototype.hasOwnProperty.call(ETIKETTER, slags) ? ETIKETTER[slags as EstateSlags] : null;
}

// Følger »sammenlagt_i« fra et sammenlagt gods til det gods, det blev lagt ind i (id'er som tekst). Et id uden indgang
// er sit eget. Vagten i databasen forhindrer kæder og kredse, så ét skridt er normalt. Ender vejen ikke på et gods, der
// selv er uden indgang (en kreds, eller en kæde på over 10 skridt), er det ingen sammenlægning: id'et er sit eget, så
// rækken forbliver synlig med sine ejere i stedet for at forsvinde. Samme regel i web og mobil (#471, #529).
export function estateKanonisk(id: string, sammenlagt: ReadonlyMap<string, string>): string {
  const set = new Set<string>([id]);
  let nu = id;
  for (let i = 0; i < 10; i++) {
    const naeste = sammenlagt.get(nu);
    if (naeste === undefined) return nu;
    if (set.has(naeste)) return id;
    set.add(naeste);
    nu = naeste;
  }
  return sammenlagt.has(nu) ? id : nu;
}

// Er rækken lagt sammen i et andet gods (efter reglen i estateKanonisk)? Så står den ikke i lister og på kort.
export function estateErSammenlagt(id: string, sammenlagt: ReadonlyMap<string, string>): boolean {
  return estateKanonisk(id, sammenlagt) !== id;
}

// Godserne, der får en nål på kortene (web + mobil): ikke »ikke et gods«, og ikke en sammenlagt række — den beholder
// sit sted_id i databasen, men ejere og billeder er flyttet til den overlevende, så en nål ville vise en dublet (#471).
// Uden gods→gods-relationerne (fejlet pynt-lag) udelades kun »ikke et gods«. En kreds er ingen sammenlægning (estateKanonisk).
export function godserPaaKortet<E extends { id: number | string; slags?: string | null }>(
  estates: readonly E[],
  godsRelationer: readonly { subjekt_id: number | string; objekt_id: number | string; rolle?: string | null }[],
): E[] {
  const sammenlagt = new Map<string, string>();
  godsRelationer.forEach((r) => { if (r.rolle === 'sammenlagt_i') sammenlagt.set(String(r.subjekt_id), String(r.objekt_id)); });
  return estates.filter((e) => !erIkkeGods(e.slags) && !estateErSammenlagt(String(e.id), sammenlagt));
}

// Rollerne en person kan have over et gods (relation.rolle). Besiddelse = ejer, medejer og panthaver; forpagter og lejer
// bruger blot godset og tæller ikke som besiddelse (#471 fase 2).
export const GODS_ROLLER = ['ejer', 'medejer', 'panthaver', 'forpagter', 'lejer'] as const;
export const BESIDDELSE_ROLLER: readonly string[] = ['ejer', 'medejer', 'panthaver'];

// Besiddelsesreglen, fælles for web og mobil; ukendt rolle og NULL er ikke besiddelse.
export function erBesiddelse(rolle: string | null | undefined): boolean {
  return rolle != null && BESIDDELSE_ROLLER.includes(rolle.toLowerCase());
}
