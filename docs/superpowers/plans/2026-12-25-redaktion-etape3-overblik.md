# Redaktionen, etape 3 »Overblik, fælles søgning og ny menu« — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** godkendt af projektejeren 2026-12-25, inklusive `red_sted_navneformer_alle`. Uafhængigt gennemgået to gange (begge: GO med rettelser, indarbejdet). Ikke begyndt; se »Venter på« nedenfor. Hver merge og databaseændringen kræver særskilt ja.

**Goal:** Redaktøren åbner redaktionen og ser, hvad der venter, og hvad der sidst blev ændret. Ét søgefelt finder alle slags poster, og listerne husker filter og søgning.

**Architecture:** Én fælles beskrivelse pr. slags post i `web/src/redaktion/` fodrer menu, lister og søgning. Rammen følger både stien og det efter `?`. To nye læsefunktioner giver de seneste gemte handlinger og stedernes navneformer. De skærme, hvor man retter, flyttes ikke.

**Tech Stack:** TypeScript, React, Vite, vitest, Playwright; PostgreSQL 17; React Native og jest til én ændring i appen.

**Spec:** `docs/superpowers/specs/2026-12-25-redaktion-etape3-overblik-design.md` (»designet«). Er plan og design uenige, gælder designet, undtagen den ekstra læsefunktion til stedernes navneformer (Task 5).

## Tre PR'er

| PR | Opgaver | Gren | Venter på | Prod |
|---|---|---|---|---|
| **3a** Lister | 0-4 | `feat/redaktion-etape3a-lister` | 2d ([#921](https://github.com/johanreventlow/Danmarks-Adels-Aarbog/pull/921)) og 2e ([#903](https://github.com/johanreventlow/Danmarks-Adels-Aarbog/pull/903)) er merget | nej |
| **3b** Læsefunktioner | 5-6 | `feat/redaktion-etape3b-seneste-db` | intet; kan bygges samtidig med 3a | ja, særskilt ja |
| **3c** Ramme, Overblik, søgning | 7-12 | `feat/redaktion-etape3c-overblik` | 3a er merget, og 3b er i prod | nej |

I en cloudsession bruges den gren, sessionen har fået, i stedet for navnene ovenfor. Redaktions-delen af flere slægter
([#916](https://github.com/johanreventlow/Danmarks-Adels-Aarbog/pull/916), dens senere PR 2) må ikke bygges samtidig med 3a eller 3c: begge ændrer `web/src/Redaktion.tsx`.

## Global Constraints

- 3a og 3c ændrer ikke `schema.sql`, `db-*.sql` eller prod. 3b ændrer ingen data.
- Alle nuværende adresser virker. En adresse med id åbner den samme post som før. Kun `/redaktion` og lister uden id ændrer adfærd.
- Alle skrivninger, kvitteringer, »Fortryd« og advarslen om ugemt tekst går gennem de nuværende veje i `Redaktion.tsx`. Ingen ny skrivevej.
- Ny kode ligger i `web/src/redaktion/` og `web/src/data/`. `Redaktion.tsx` må kun blive kortere eller få ledninger til de nye filer.
- Andre end rollen `redaktion` får hverken antal, Overblik eller seneste ændringer, og der sendes ingen af de opslag for dem.
- En liste siger altid »Henter…«, at den er tom, eller at den ikke kunne hentes, med »Prøv igen«. En fejl må aldrig ligne en tom liste.
- Redaktionens kode må ikke komme i læsernes startpakke (`web/scripts/byg.test.mjs`).
- Testdata er opdigtet: negative id'er og navne med »Eksempel«. Hvor skrivelaget afviser negative id'er, bruges id'er fra 900001.
- Ingen `.env*`, `~/.private`, `work_presens*`, `tmp/` eller prod-forbindelse. Aldrig `dropdb`.
- Efter hver webopgave: berørte tests, `npm run build -w web` og `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json`.
- Én commit pr. opgave: dansk Conventional Commits med `(#552)`, ingen attributionslinjer, aldrig »fix: #552«.

## Review Focus

1. **Et filterskift ved siden af en åben, ugemt formular.** Teksten står der stadig, og der spørges ikke. I Kildepersonaer spørges der, før begrundelsen ryddes (Task 2 `filter_bevarer_formular`, Task 4 `kildepersona_filter_spoerger`).
2. **Listen ændrer sig, mens man går fra post til post.** Forrige/Næste følger listen, som den så ud, da posten blev åbnet (Task 3, `naeste_efter_post_falder_ud`).
3. **Tallet på Overblik og listen bag linket.** Samme funktion, også for personer, der aldrig er afgjort, og for dem med »forældre ukendt« (Task 7, `tal_er_lig_liste`).
4. **Et opslag fejler.** Kun den ene linje siger det; et 0 og en fejl ser forskellige ud (Task 7, `fejl_er_ikke_nul`).
5. **To redaktørers handlinger ligger flettet.** Hver handling er én række på præcis én side (Task 5, `flettede_handlinger`).
6. **»Fortryd« fra Overblik giver konflikt eller mister svaret.** Samme spørgsmål og svar som i postens egen historik, og rækken bliver ikke stående som gemt (Task 8, `konflikt`, `tabt_svar`).

## Tallene fra prod

Kørt 25/12; svarene står i designets afsnit 9. Antallene ændrer ikke planen. Svartiden var 1.473 ms for det første kald og 164-182 ms for de næste, målt på kun 2 sæt.
**Kravet er derfor ændret af projektejeren 25/12:** i prod højst 2 sekunder for det første kald i en ny forbindelse og højst 700 ms for de næste. Lokalt gælder 700 ms for alle kald.
Overholdes kravet i prod ikke efter Task 6, stoppes der, før Task 8 bygges.
**Afgjort 26/12:** første kald blev målt til 2,0 og 2,3 sekunder, og projektejeren hævede kravet til højst 3 sekunder. Task 8 må bygges.

## Filer

| Fil | Ansvar | PR |
|---|---|---|
| `web/src/redaktion/slags.ts` (ny) | Den fælles beskrivelse pr. slags post og menuens pladser | 3a |
| `web/src/redaktion/adresse.ts` (ny) | Læs og skriv redaktionens adresser. `parseRedaktionPath` og `redaktionPath` flyttes hertil | 3a |
| `web/src/data/redaktionLister.ts` (ny) | Henter rækkerne til listerne | 3a |
| `web/src/redaktion/PostListe.tsx` (ny) | Den fælles liste, bred og smal | 3a |
| `web/src/redaktion/listeRaekkefoelge.ts` (ny) | Husker den åbnede listes rækkefølge og plads, så længe fanen er åben | 3a |
| `web/src/redaktion/PostNavigation.tsx` (ny) | »2 af 7 · Forrige · Næste · Tilbage til listen« | 3a |
| `web/src/redaktion/ForaeldreListe.tsx` (ny) | Listen flyttes ud af `Redaktion.tsx` og får filter | 3a |
| `schema.sql`, `db-migrations.sql`, `db-rls.sql`, `db-verify.sql`, tests, værktøj, runbook | De to læsefunktioner | 3b |
| `web/src/redaktion/Ramme.tsx` (ny) | Topmenu, faner, bundmenu på telefon | 3c |
| `web/src/data/overblik.ts` (ny) | Tallene til »Kræver din stilling« | 3c |
| `web/src/redaktion/{Overblik,KraeverStilling,SenesteAendringer}.tsx` (nye) | Overblik og dets to dele | 3c |
| `web/src/data/redaktionSoeg.ts`, `web/src/redaktion/Soegning.tsx` (nye) | Søgning på tværs | 3c |
| `mobile/src/data/{handling,redaktionWrite,mediaDedup}.ts` | Appen sender handlingens nummer | 3c |

---

# PR 3a: Lister

### Task 0: Start på det rigtige grundlag

- [ ] **Step 1:** Kontrollér med `gh api repos/johanreventlow/danmarks-adels-aarbog/pulls/921` og `…/903`, at begge er merget. Er de ikke det, stoppes her.
- [ ] **Step 2:** Start fra opdateret main, kør `npm ci` og alle pakkers tests. Expected: grønne.
- [ ] **Step 3:** Kontrollér, at disse navne findes med samme betydning; afviger en, rettes planen først: `ENTITIES`, `parseRedaktionPath`, `redaktionPath`, `openRecord(entity, id, behold)`, `goToEntity`, `forladSikkert(fortsaet, praefiks)`, `visGodsliste`, `personBrowse`, `renderList`, `ForaeldreKonflikterListe` (alle i `web/src/Redaktion.tsx`), `navigate(path, {replace, state, forbiVagt})` og `useLocation` (`web/src/router.ts`), `fetchEntityRecords`, `fetchRedaktionPersoner`, `buildBrowse`.
- [ ] **Step 4:** Notér, hvilke nuværende tests der regner med en post, der åbnes af sig selv (`Redaktion.*.test.tsx`, `web/e2e/redaktion-*.spec.ts`). De får en adresse med id i Task 2; deres påstande ændres ikke.

---

### Task 1: Den fælles beskrivelse og adresserne

**Files:**
- Create: `web/src/redaktion/slags.ts`, `web/src/redaktion/adresse.ts`, `web/src/redaktion/__tests__/{slags,adresse}.test.ts`
- Modify: `web/src/Redaktion.tsx` (bruger de to filer; `ENTITIES` erstattes)

**Interfaces:**
```ts
// slags.ts
export type Plads = 'personer' | 'godser' | 'steder' | 'billeder' | 'overblik' | 'mere';
export type ListeRaekke = {
  id: string; navn: string; noegle: string;        // »1710-1780«, »baroni«
  sted: string;                                    // hvor posten står eller bruges
  maerker: string[];                               // nøgler i Slags.maerker
  soegetekst: string[]; aar: number[];             // til filter og søgning; aar = [] når slagsen ikke har årstal
};
export type Slags = {
  key: string; ental: string; flertal: string; ikon: string; plads: Plads; iMenu: boolean;
  bedstPaaComputer: boolean;
  liste: null | { maerker: { key: string; label: string }[]; sorteringer: { key: string; label: string }[] };
};
export const SLAGS: readonly Slags[];              // de 16 nøgler fra ENTITIES, samme key
export const slagsFor: (key: string) => Slags | undefined;

// adresse.ts
export type RedAdresse = { entity: string; recordId: string | null; visning: 'samlet' | 'kvalitetsark' | null;
  q: string; filter: string | null; sortering: string | null; linje: string | null; bogstav: string | null };
export function laesAdresse(path: string, search: string): RedAdresse;   // ukendte værdier → null
export function skrivAdresse(a: Partial<RedAdresse> & { entity: string }): string;  // udelader tomme og standardværdier
```
`liste` er `null` for skærme med egen liste (Steder, Billeder, Kildepersonaer, Sammenlign udgaver, Feed-styring, Slettede personer) og for `narrative`. Hentningen hører til Task 2, så menuen kan læses uden datalaget. Beskrivelsen får ingen felter til arbejdsbordet.

- [ ] **Step 1: Skriv testene:** `seksten_noegler_uaendret`; `hver_noegle_har_en_plads`; `gammel_adresse_giver_samme_post` (alle nøgler, med og uden id, `/samlet`); `samlet_kun_for_person`; `ukendt_filter_ignoreres`; `tur_retur` (skriv → læs er ens, også med æ, ø, å og `&` i søgningen); `kvalitetsark_kun_uden_id`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér; den gamle sidebjælke læser `SLAGS`, og intet synligt ændrer sig. **Step 4:** `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `refactor(redaktion): fælles beskrivelse af postslags og adresser (#552)`.

---

### Task 2: Den fælles liste med søgning og filter i adressen

**Files:**
- Create: `web/src/data/redaktionLister.ts`, `web/src/redaktion/PostListe.tsx` og deres tests
- Modify: `web/src/Redaktion.tsx` (`renderList` bruger `PostListe` undtagen for medier; det automatiske valg af den første person og den første record fjernes)

**Interfaces:**
```ts
// redaktionLister.ts — alle undtagen hentRaekker er rene funktioner, så listen, Overblik og søgningen bruger de samme rækker og regler
export function personRaekker(p: RedPerson[]): ListeRaekke[];                                          // aar = fødsel og død
export function familieRaekker(ark: FamilieArk[], navnAf: (id: string) => string, kilder: SourceRow[]): ListeRaekke[];  // aar = vielse
export function hentRaekker(slags: string): Promise<{ records: EntityRecord[]; raekker: ListeRaekke[] }>;  // øvrige slags; Task 2b lægger kolonner, mærker og kilders år på
export function soegRaekker(r: readonly ListeRaekke[], q: string, slags: string): ListeRaekke[];      // matchNavn, matchPersonnavn og delAarstal fra @daa/core
export function filtrer(r: readonly ListeRaekke[], slags: string, a: Pick<RedAdresse, 'q' | 'filter' | 'sortering'>): ListeRaekke[];  // bruger soegRaekker

// PostListe.tsx
export function PostListe(p: { slags: Slags; tilstand: 'henter' | 'fejl' | 'klar'; raekker: ListeRaekke[]; adresse: RedAdresse;
  valgtId: string | null; bred: boolean; onProevIgen: () => void; onAabn: (id: string) => void; overListen?: ReactNode }): JSX.Element;
```

Regler:
- **Ét sted, der henter.** `hentRaekker(slags)` er den eneste hentning af godser, majorater, organisationer, kilder, våben og linjer. `Redaktion.tsx` fylder `recCache` gennem den, så listen følger `refreshGodser`, `godsAendret` og fortrydelser som i dag, og Overblik og søgningen kalder den samme funktion. Personer og familier bygges af `persons` og `familieArk`. Fejler hentningen af en liste, huskes det pr. slags i stedet for at blive skjult.
- **Adressen.** `usePath` er fortsat kilden til, hvilken post der er åben, og effekten på `path` ændres ikke; den nulstiller formularer. Kun listen læser `useLocation()`. Søgning, filter og sortering skrives med `navigate(…, { replace: true, forbiVagt: true })`, og søgetekst først 250 ms efter det sidste tastetryk, fordi en browser kan afvise mange udskiftninger i træk.
- **Med en post åben** bærer postens adresse også listens `q`, `filter`, `sortering`, `linje` og `bogstav`. Rækkeklik går gennem `openRecord`, som får et valg om at beholde dem. Links til andre slags poster bærer dem ikke.
- **Bred** (ingen post valgt) viser alle kolonner; **smal** (ved siden af en post) viser navn og nøgleoplysning. Den samlede personside og kvalitetsarket har fuld bredde som i dag.
- **Personer** filtreres først med `filtrer`; resultatet går til `buildBrowse` med tom søgning, som fortsat står for linje, sortering og bogstaver. Ellers får listen og den fælles søgning to forskellige regler.
- Overskriften viser antal, fx »Godser · 118«, og med søgning eller filter »12 af 118«. »+ Opret person« og »+ Opret gods« bruger det, der står i søgefeltet. »Forklaringer« bliver i toplinjen, til den nye ramme kommer (Task 10).
- **Kvalitetsarket:** `visKvalitetsark` kræver, at der ikke er et id i adressen. Adressen `?visning=kvalitetsark` viser arket, og det gemte valg gælder kun `/redaktion/person` helt uden parametre. De tre `setPersonVisning('liste')`, der i dag overskriver valget, når en person åbnes, fjernes. »Liste« og »Kvalitetsark« skifter adresse gennem den nuværende advarsel.

- [ ] **Step 1: Skriv testene:** `henter_tom_og_fejl_er_forskellige`; `proev_igen_henter_kun_den_slags`; `filter_staar_i_adressen`; `filter_udskifter_trin` (historikkens længde er uændret); `filter_bevarer_formular`; `raekkeklik_beholder_filter`; `ingen_post_aabnes_af_sig_selv`; `adresse_med_id_som_foer`; `liste_foelger_gem`; `liste_foelger_fortryd`; `reventlov_finder_reventlow`; `navn_og_aarstal`; `opret_bruger_soegefeltet`; `linje_og_bogstav_bevaret`; `antal_med_filter`; `kvalitetsark_gemt_men_person_aabnes`; `kvalitetsark_valg_huskes`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): fælles liste med søgning og filter i adressen (#552)`.

---

### Task 2b: Kolonner og mærker

**Files:**
- Modify: `web/src/data/redaktionLister.ts`, `web/src/data/redaktionRead.ts` (`fetchRedaktionPersoner` henter også `staged`, og `RedPerson` får `staged: boolean`; `fetchEntityRecords` henter de felter, tabellen kræver), `web/src/redaktion/PostListe.tsx` og deres tests

| Slags | Hvor kolonnen kommer fra |
|---|---|
| Person: udgave, linje, nummer | `model.lineage` og `model.bogNrBy`, som allerede er hentet. Indtil modellen er klar, er kolonnen tom |
| Person: mærker | `staged`, `levende` og `privat` på personen; »Forældre ikke afgjort« kobles på i Task 4 |
| Familie: udgave, børn | `FamilieArk.sourceIds` og `boern` |
| Gods, majorat: sted, majorat, ejere | `estate.sted_id` og `godssted_id` slået op i `place`; `relation` `hører_under`; antal ejere er `relation` person → gods med rollerne i `GODS_ROLLER` |
| Organisation: antal personer | forskellige personer i `relation` person → organisation |
| Kilde: udgave, år | `source.udgave` og `source.aar` |
| Våben: slægt eller linje | `fetchVaabenEjere` |

»Uden sted« gives til godser og majorater uden både sted og godssted, men ikke til arten `ikke_gods`. Bi-hentningerne sker, når listen vises i fuld bredde, eller når et filter eller en sortering kræver dem, og igen efter gem (`skriveRevision`) og fortryd (`aendringsRevision`). Fejler en af
dem, er kolonnen tom, listen siger det, og resten vises. Et filter, der bygger på den fejlede hentning, viser »Kunne ikke hentes« i stedet for en tom liste.

- [ ] **Step 1: Skriv testene:** `staged_giver_ikke_publiceret`; `kilde_viser_udgave_og_aar`; `gods_uden_sted`; `godssted_taeller_som_sted`; `ikke_gods_uden_maerke`; `sammenlagt_gods_ikke_med`; `org_taeller_personer_en_gang`; `smal_liste_med_filter_efter_genindlaesning`; `bifejl_viser_listen`; `bifejl_filter_ikke_tomt`; `to_udgaver_to_raekker`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): kolonner og mærker i listerne (#552)`.

---

### Task 3: Forrige, Næste og Tilbage til listen

**Files:**
- Create: `web/src/redaktion/listeRaekkefoelge.ts`, `web/src/redaktion/PostNavigation.tsx` og deres tests
- Modify: `web/src/Redaktion.tsx`, `web/src/redaktion/PostListe.tsx`

**Interfaces:**
```ts
export type AabnetListe = { entity: string; ids: string[]; tilbage: string; rul: number };  // tilbage = listens fulde adresse
export function huskListe(l: AabnetListe): void;         // sessionStorage; fejler det, vises linjen blot ikke
export function plads(entity: string, id: string): { nr: number; af: number; forrige: string | null; naeste: string | null; tilbage: string } | null;
```
`huskListe` kaldes, når en post åbnes fra en liste. Forrige/Næste går gennem `openRecord`, som får et valg om at udskifte adressen, og **uden** `forbiVagt`, så advarslen om ugemt tekst kommer. De beholder listens parametre som et rækkeklik. Er man på den samlede side,
åbnes den næste også samlet. Åbnes en post direkte, vises linjen ikke. Et link til en post på en anden måde end fra listen rydder ikke den huskede liste, men linjen vises kun, når posten står i den.

- [ ] **Step 1: Skriv testene:** `to_af_syv`; `naeste_efter_post_falder_ud`; `foerste_og_sidste`; `direkte_link_uden_linje`; `ugemt_spoerger_ved_naeste`; `naeste_beholder_filter`; `tilbageknap_foerer_til_listen` efter tre gange Næste; `tilbage_giver_samme_filter_og_plads`; `samlet_bliver_samlet`; `uden_sessionstorage`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): gå fra post til post i den liste, man kom fra (#552)`.

---

### Task 4: Køerne læser filteret fra adressen, og 3a afsluttes

**Files:**
- Create: `web/src/redaktion/ForaeldreListe.tsx` og test
- Modify: `web/src/data/redaktionRead.ts`, `web/src/components/KildepersonaKo.tsx`, `web/src/components/kortredaktoer/StedPlacering.tsx`, `web/src/data/redaktionLister.ts`, `web/src/Redaktion.tsx`; `web/e2e/redaktion-lister.spec.ts` (ny)

**Interfaces:**
```ts
// redaktionRead.ts — fetchForaeldreKonfliktAntal beholder navnet, men tæller med samme regel
export type ForaeldreKonflikt = { …som i dag…; ukendt: boolean };          // markeret »forældre ukendt« med afklaret konklusion
export async function fetchForaeldreKonflikter(o?: { medNavne?: boolean }): Promise<ForaeldreKonflikt[]>;   // alle rækker, også over 1.000; standard: med navne
export async function fetchForaeldreKonfliktAntal(): Promise<number>;     // samme hentning uden navneopslaget, talt med manglerAfgoerelse
export const manglerAfgoerelse = (k: ForaeldreKonflikt): boolean => k.status !== 'afklaret' && !k.ukendt;
```
Rækkerne hentes side for side med `getAll` og en fast orden, og navnene slås op i portioner. Markeringen læses efter samme regel som i `web/src/data/slaegtTabeller.ts`
(faktatype `forældre_ukendt` med afklaret konklusion). Fejler det opslag, fejler hele hentningen, så tallet aldrig er forkert.

Adresserne: `foraeldre-konflikter?filter=mangler|alle` (standard: `mangler`), `kildepersonaer?filter=<status>`, `media?filter=<kø>`, `steder?q=…` og `steder/<id>`. `steder?q=` sætter også filteret til »alle«, for kortredaktøren starter ellers med kun at vise steder uden punkt. Kildepersonaer skifter fortsat
filter gennem sin egen advarsel (`skift`), og adressen udskiftes først, når der er svaret ja. Steders id vælges, når listen er hentet; findes stedet ikke, siger skærmen det. Tallet i den gamle menu bliver antallet, der mangler afgørelse. Det hentes nu ved åbning og efter gem og fortryd (`skriveRevision` og `aendringsRevision`), ikke ved hvert skift af menupunkt.

Personlisten får mærket »Forældre ikke afgjort« af de samme rækker, hentet uden navne og filtreret med `manglerAfgoerelse`. Fejler hentningen, viser filteret »Kunne ikke hentes«.

- [ ] **Step 1: Skriv testene:** `over_tusind_raekker`; `tom_status_mangler`; `ukendt_er_ikke_med`; `markering_fejler_giver_fejl`; `mangler_og_alle`; `maerke_foraeldre_ikke_afgjort`; `tal_falder_efter_afgoerelse`; `media_filter_fra_adressen`; `kildepersona_filter_fra_adressen`; `kildepersona_filter_spoerger`; `kildepersona_bliv_beholder_adressen`; `sted_fra_adressen`; `sted_soegning_viser_alle`; `ukendt_sted_siges`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): arbejdskøernes filtre kan åbnes med et link (#552)`.
- [ ] **Step 6: E2E** i 1280×800 og 390×844: liste → filter → post → Næste → tilbageknap giver samme liste; gammel adresse med id åbner posten.
- [ ] **Step 7:** Hele e2e-suiten og `python3 tools/ci-lokalt/ci_lokalt.py` (i skyen `tools/ci-lokalt/i-skyen.sh`). Expected: grønne. Slutreview af grenen; fund rettes i egne commits.
- [ ] **Step 8:** Draft-PR med skærmbilleder (opdigtede data). »mobil:«-linjen: »ikke relevant, fordi appens redaktion har egne lister; de følger i etape 7 (#781)«. Notér i `docs/changelog.md`.
- [ ] **Step 9: Projektejerens prøve:** find en person med filter, gå til den næste, og gå tilbage til listen. Merge efter ja.

---

# PR 3b: Læsefunktionerne

### Task 5: `red_seneste_aendringer` og `red_sted_navneformer_alle`

**Files:**
- Modify: `schema.sql`, `db-migrations.sql` (blok `redaktion-etape3` sidst i filen; ACL-listen), `db-rls.sql` (`red_*`-listen), `db-verify.sql` (`$public_red_acl_verify$` og enheden `redaktion-etape3`), `.github/workflows/ci.yml`
- Create: `tests/sql/test-redaktion-seneste.sql`

**Den første** har kontrakten i designets afsnit 6. Den er prøvet på en lokal testbase med 402 handlinger: hver handling kom med præcis én gang, en gæst og et kald uden bruger blev afvist. Et medlem uden redaktørrolle er ikke prøvet endnu.

```sql
CREATE OR REPLACE FUNCTION public.red_seneste_aendringer(p_foer_id bigint DEFAULT NULL, p_limit integer DEFAULT 20, p_noegle uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
DECLARE v_ids bigint[]; v_naeste bigint; v_raekker jsonb;
BEGIN
  IF auth.uid() IS NULL OR public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'Kun redaktion' USING ERRCODE = '42501';
  END IF;
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'SENESTE_GRAENSE: p_limit skal være 1-50 (fik %)', p_limit USING ERRCODE = '22023';
  END IF;
  -- Grupperingen sker før afgrænsningen: en handling står på sit nyeste sæts plads og deles aldrig mellem to sider.
  SELECT coalesce(array_agg(r.id ORDER BY r.id DESC), '{}') INTO v_ids
    FROM (SELECT max(cs.id) AS id FROM public.change_set cs
           WHERE cs.handling_noegle IS NOT NULL AND (p_noegle IS NULL OR cs.handling_noegle = p_noegle)
           GROUP BY cs.handling_noegle, CASE WHEN p_noegle IS NOT NULL THEN cs.id END
          HAVING p_foer_id IS NULL OR max(cs.id) < p_foer_id
           ORDER BY 1 DESC LIMIT p_limit + 1) r;
  IF cardinality(v_ids) > p_limit THEN
    v_ids := v_ids[1:p_limit];
    v_naeste := v_ids[p_limit];
  END IF;
  WITH andre AS MATERIALIZED (
    SELECT h.change_set_id AS sid, h.post_type AS t, h.post_id AS i FROM private.historik_event_poster(v_ids) h
     WHERE h.post_type IN ('family','source','coat_of_arms','lineage','slaegt') AND h.post_id IS NOT NULL
    UNION
    SELECT cs.id, cs.subjekt_type, cs.subjekt_id FROM public.change_set cs
     WHERE cs.id = ANY (v_ids) AND cs.subjekt_type IN ('family','source','coat_of_arms','lineage','slaegt') AND cs.subjekt_id IS NOT NULL
  ), nummereret AS (
    SELECT a.sid, a.t, a.i, row_number() OVER (PARTITION BY a.sid ORDER BY a.t COLLATE "C", a.i) AS nr FROM andre a
  ), poster AS (
    SELECT n.sid, jsonb_agg(jsonb_build_object('type', n.t, 'id', n.i, 'findes', private.historik_post_findes(n.t, n.i)) ORDER BY n.nr) AS andre
      FROM nummereret n WHERE n.nr <= 10 GROUP BY n.sid
  ), antal AS (
    SELECT v.id AS sid, count(*) AS antal,
           count(*) FILTER (WHERE EXISTS (SELECT 1 FROM public.change_set f WHERE f.reverterer_id = a.id)) AS fortrudt
      FROM public.change_set v JOIN public.change_set a ON a.handling_noegle = v.handling_noegle AND (p_noegle IS NULL OR a.id = v.id)
     WHERE v.id = ANY (v_ids) GROUP BY v.id
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object('noegle', cs.handling_noegle, 'antal', antal.antal, 'antal_fortrudt', antal.fortrudt,
                                               'saet', j.saet, 'andre_poster', coalesce(poster.andre, '[]'::jsonb)) ORDER BY cs.id DESC), '[]'::jsonb)
    INTO v_raekker
    FROM private.historik_side_json(v_ids, NULL, NULL) j
    JOIN public.change_set cs ON cs.id = j.change_set_id
    JOIN antal ON antal.sid = cs.id
    LEFT JOIN poster ON poster.sid = cs.id;
  RETURN jsonb_build_object('raekker', v_raekker, 'naeste_foer_id', v_naeste);
END $$;
REVOKE ALL ON FUNCTION public.red_seneste_aendringer(bigint,integer,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.red_seneste_aendringer(bigint,integer,uuid) TO authenticated;
```

Fortrydes en offentliggjort bogtekst, får fortrydelsen sin egen række og tælles ikke i `antal_fortrudt`, for den er en almindelig handling i databasen.

**Den anden** er ny i forhold til designet. Designet lover, at steder også findes på deres navneformer, men databasen kan i dag kun give dem for ét sted ad gangen
(`red_sted_navneformer`), og tabellen er lukket for klienterne. Svaret er `{"<sted-id>": ["navneform", …]}`. Målt lokalt: 7 ms for 7.600 navneformer.

```sql
CREATE OR REPLACE FUNCTION public.red_sted_navneformer_alle()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  IF auth.uid() IS NULL OR public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'Kun redaktion' USING ERRCODE = '42501';
  END IF;
  RETURN coalesce((SELECT jsonb_object_agg(x.place_id, x.former)
    FROM (SELECT n.place_id, jsonb_agg(n.navneform ORDER BY n.navneform, n.id) AS former
            FROM public.place_navneform n GROUP BY n.place_id) x), '{}'::jsonb);
END $$;
REVOKE ALL ON FUNCTION public.red_sted_navneformer_alle() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.red_sted_navneformer_alle() TO authenticated;
```

Blokken følger etape 2's ramme (`SET LOCAL lock_timeout`, `statement_timeout`, `search_path`, nulstilling, `NOTIFY pgrst, 'reload schema'`, ingen BEGIN/COMMIT). Begge funktioner står på de tre lister over `red_*`-funktioner.
Verify-enheden kontrollerer krop, SECURITY DEFINER, STABLE, `search_path` og EXECUTE. Der oprettes ingen tabel, kolonne eller indeks. Køen i Kildepersonaer er under 100, så
der kommer ingen optælling med i blokken.

- [x] **Step 1: Skriv testen** i `tests/sql/test-redaktion-seneste.sql` efter mønsteret i `test-tillid-historik.sql`, med opdigtede sæt i egen transaktion: `gaest_afvist` og `medlem_afvist` (42501); `graenser` (0, 51 og NULL giver 22023); `uden_nummer_ikke_med`; `fortrydelse_ikke_egen_raekke`; `flettede_handlinger` (A, B, A, B giver to rækker, hver på én side, med rigtigt `antal`); `alle_sider_uden_overlap`; `udfoldning_viser_alle`, også en anden redaktørs; `delvist_fortrudt`; `familie_og_kilde_i_andre_poster`; `slettet_post_findes_falsk`; `hoejst_ti_andre_poster`; `summary_ikke_i_svaret`; `ingen_saet` giver tom liste og `naeste_foer_id` null; `tekstfortrydelse_er_egen_raekke`; `andre_poster_kun_for_vist_saet`. For navneformerne: `navneformer_gaest_og_medlem_afvist`; `navneformer_pr_sted`; `ingen_navneformer` giver `{}`.
- [x] **Step 2:** Expected: FAIL (funktionerne findes ikke). **Step 3:** Læg funktionerne i `schema.sql` og blokken, og opdatér listerne, verify og CI-trinnet.
- [x] **Step 4:** Byg en ny lokal base. Expected: testen er grøn, `run-db-verify-disposable.sql` uden `VERIFY_FAILED`, `db-migrations.sql` kan køres to gange, og dækningsguarden `test_ci_sql_r_coverage.py` er grøn.
- [x] **Step 5:** Mål på `tests/sql/maal-historik-syntetisk.sql` med numre på alle sæt: første kald i en ny forbindelse, en midterside, en handling med 50 sæt og en side med 60.000 numre i alt. Expected: højst 700 ms hver. (Foreløbigt målt: 66 ms for det første kald med 60.000 numre.) **Målt 26/12:** 54 ms, 65 ms (midterside), 345 ms (50 sæt) og 107 ms (side med 50 sæt); navneformer 12 ms. Er et af dem over, stoppes der; et nyt indeks kræver projektejerens ja. Skriv tallene i PR'en.
- [x] **Step 6: Commit** `feat(db): læsefunktioner til redaktionens overblik og søgning (#552)`.

---

### Task 6: Opgraderingstest, tilbagerulning, runbook og prod

**Files:**
- Create: `tests/sql/test-redaktion-etape3-upgrade.sh`, `tools/redaktion-etape3-ddl/{foer.sql,koer-blok.zsh}`, `docs/runbooks/<dato>-redaktion-etape3-ddl.md` og `-fortryd.sql`
- Modify: `.github/workflows/ci.yml`, `tests/ikke-i-ci.txt`

Bygges efter `fakta-laeseregel`'s filer, som er nyere end etape 2's. Backup og generalprøve bruger den faste sikkerhedskopi. `PROD_SQL` er det commit, hvis SQL er i prod den dag. Kommer en anden databaseændring i prod først, skiftes det, før PR'en merges. Tilbagerulningen fjerner kun
de to funktioner. Før-kontrollen stopper, hvis en af dem allerede findes med en anden krop, eller hvis `private.historik_side_json`, `private.historik_event_poster` eller
`private.historik_post_findes` afviger fra repoet. Testen af `fakta-laeseregel` pensioneres, fordi den kræver, at dens egen blok står sidst (`tests/ikke-i-ci.txt`).

- [x] **Step 1:** Skriv opgraderingstesten: blokken to gange på prods SQL svarer til en frisk base; tilbagerulning giver prods katalog; hele `db-verify.sql` er rød før og grøn efter.
- [ ] **Step 2:** Hele lokal CI. Expected: grøn. Uafhængigt review af SQL, rettigheder og persondata.
- [ ] **Step 3: Commit** `feat(db): opgradering, tilbagerulning og runbook til etape 3 (#552)`, push og draft-PR `[MERGE IKKE – prod-DDL først]`.
- [x] **Step 4: Prod, fra Mac'en og kun efter projektejerens udtrykkelige ja:** `kopi`, generalprøve på kopien, før-kontrol, blokken, efterkontrol som gæst, medlem og redaktør, og svartid i en ny forbindelse: første kald højst 2 sekunder, medianen af de næste højst 700 ms. Notér i `docs/database-current-state.md` og `docs/database-historik.md`. Merge efter ja.

---

# PR 3c: Overblik, søgning og ramme

Delene bygges først og rammen til sidst, så ingen commit har en menu, der peger på en tom side. Indtil Task 10 kan Overblik og søgningen nås med adressen, men står ikke i menuen.

### Task 7: »Kræver din stilling«

**Files:**
- Create: `web/src/data/overblik.ts`, `web/src/redaktion/{Overblik,KraeverStilling}.tsx` og tests
- Modify: `web/src/data/redaktionRead.ts`, `web/src/Redaktion.tsx` (viser Overblik på `/redaktion/overblik` for redaktører; Task 10 lader `/redaktion` vise det samme)

**Interfaces:**
```ts
export type Tal = { slags: 'tal'; antal: number; mindst?: boolean } | { slags: 'fejl' };    // mindst → »100 eller flere«
export type Linje = { key: string; label: string; til: string; hent: () => Promise<Tal> };
export const LINJER: readonly Linje[];
```

| Linje | Kilde | Link |
|---|---|---|
| Forældre, der ikke er afgjort | `fetchForaeldreKonfliktAntal` | `foraeldre-konflikter?filter=mangler` |
| Kildepersonaer: forslag, uafklarede, uafklarede dubletter | `red_source_persona_queue` med `p_page_size` 100, én linje pr. status | `kildepersonaer?filter=<status>` |
| Billeder uden rettigheder eller ikke offentliggjort | `media` med kun `id, upload_status, rettigheder_status, maa_publiceres`; reglen trækkes ud af `klassificerMedie` som `erIRettighedskoe` og bruges begge steder. Hele billedbiblioteket hentes ikke, for det laver også et link til hver fil | `media?filter=rettigheder` |
| Godser uden sted | `hentRaekker('estate')`, talt på mærket »Uden sted«. Sammenlagte er ikke i listen, og arten `ikke_gods` får ikke mærket | `estate?filter=uden-sted` |
| Filer, der venter på sletning | `red_person_purge_udbakke`; vises kun over 0 eller ved fejl | `slettede-personer` |

Godslisten rummer også majorater, så tallet dækker begge. Hver linje henter for sig. 0 vises som »Ingen lige nu« og en fejl som
»Kunne ikke hentes« med »Prøv igen«. Under linjerne står et link til Sammenlign udgaver uden tal. Tallene hentes igen, når Overblik åbnes, og efter en fortrydelse.

- [ ] **Step 1: Skriv testene:** `tal_er_lig_liste` (for hver linje med en liste, inkl. tom status og »forældre ukendt«); `fejl_er_ikke_nul`; `en_fejl_paavirker_ikke_andre`; `nul_ingen_lige_nu`; `hundrede_eller_flere`; `filer_kun_naar_der_er_nogen`; `ikke_gods_taelles_ikke`; `ikke_redaktoer_ingen_kald`; `sammenlign_uden_tal`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): overblik over det, der kræver stillingtagen (#552)`.

---

### Task 8: »Seneste ændringer«

**Files:**
- Create: `web/src/redaktion/SenesteAendringer.tsx` og test
- Modify: `web/src/data/historik.ts`, `web/src/redaktion/Overblik.tsx`, `web/src/Redaktion.tsx`, `packages/core/src/__tests__/paritet.test.ts` (`red_seneste_aendringer: web('mobilen følger i #781')`), `web/e2e/fixtures.ts`

**Interfaces:**
```ts
export type AndenPost = { type: 'family' | 'source' | 'coat_of_arms' | 'lineage' | 'slaegt'; id: number; findes: boolean };
export type SenesteRaekke = { noegle: string; antal: number; antal_fortrudt: number; saet: HistorikSaet; andre_poster: AndenPost[] };
export async function hentSenesteAendringer(o?: { foerId?: number | null; noegle?: string }): Promise<{ raekker: SenesteRaekke[]; naeste_foer_id: number | null }>;
```

- Teksten bygges med `historikTekst`, valget af »Fortryd« med `fortrydValg`, og fortrydelsen går gennem den fælles `fortryd(saet, null)` i `Redaktion.tsx`. Med `null` som valgt post viser `useFortryd` posterne først, når ændringen rører flere.
- Posten nævnes altid, også når der kun er én. Andre poster skrives »En familie«, »En kilde«, »Et våben«, »En linje« og »En slægt«, med link, når posten findes. Er der ingen post, står kun, hvad der skete.
- `antal` over 1: »12 ændringer i samme handling« og »3 af 12 fortrudt«, uden »Fortryd«. Udfoldning henter med `noegle`, 20 ad gangen med »Vis flere«, og hver ændring har sin egen »Fortryd«.
- »Vis ældre« lægger til og fjerner gengangere på `noegle`. Efter en fortrydelse, også en uafklaret, hentes de viste rækker igen.
- Mangler funktionen i databasen, viser delen »Kunne ikke hentes«, og resten af Overblik virker. Listen er næsten tom ved starten. Under den står, at kun ændringer gemt med en knap siden 25/12 er med, og at ændringer fra appen kommer med, når den nye app er installeret.

- [ ] **Step 1: Skriv testene:** `posten_naevnes_altid`; `familie_med_link`; `slettet_post_uden_link`; `flere_aendringer_foldes_ud`; `ingen_fortryd_paa_samlet_raekke`; `delvist_fortrudt`; `vis_aeldre_uden_gengangere`; `fortryd_gemt`; `konflikt`; `allerede_fortrudt`; `tabt_svar`; `oevetilstand_intet_kald`; `ugemt_spoerger_ved_link`; `manglende_funktion`; `tom_liste_forklares`; `teknisk_navn_vises_ikke`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web` og `npm run test -w @daa/core -- paritet`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): se og fortryd de seneste ændringer (#552)`.

---

### Task 9: Fælles søgning

**Files:**
- Create: `web/src/data/redaktionSoeg.ts`, `web/src/redaktion/Soegning.tsx` og tests
- Modify: `web/src/data/kortredaktoer.ts` (`hentAlleNavneformer()`), `web/src/components/kortredaktoer/{StedPlacering.tsx,kortRaekke.ts}`, `web/src/Redaktion.tsx` (adressen `/redaktion/soeg`), `packages/core/src/__tests__/paritet.test.ts`, `web/e2e/fixtures.ts`

**Interfaces:**
```ts
export type SoegeGruppe = { slags: string; tilstand: 'henter' | 'fejl' | 'klar'; traef: ListeRaekke[]; iAlt: number };
export function byggGrupper(kilder: Record<string, ListeRaekke[] | 'henter' | 'fejl'>, q: string): SoegeGruppe[];   // soegRaekker fra Task 2, pr. slags
export function hentAlleNavneformer(): Promise<Map<string, string[]>>;                                             // red_sted_navneformer_alle
```

Grupperne er Personer, Familier, Godser (med majorater), Steder, Organisationer og Kilder, højst fem i hver og »Vis alle«, som åbner listen med samme søgning. Listerne bruger
samme `soegRaekker`, så listen bag »Vis alle« har samme antal. Årstal gælder personers fødsel og død, familiers vielse og kilders år. Er der kun skrevet et årstal, siger de andre grupper, at de ikke er med. Familier, godser,
organisationer, kilder og steder hentes først, når søgningen åbnes: familier ved at `Redaktion.tsx` også henter `familieArk` på `/redaktion/soeg`, resten med `hentRaekker` og kortredaktørens liste. Stederne er dem fra kortredaktørens liste (uden lande og regioner) med deres navneformer, som i kortredaktøren hentes sammen med listen og igen, hver gang den genhentes.
»Vis alle« åbner kortredaktøren med samme søgning; dens søgning bruger derefter `soegRaekker` og navneformerne, og antallet gælder rækker af typen sted, fordi listen også viser godser uden punkt. Kan navneformerne ikke hentes, søges der kun på stednavnet, og gruppen siger det. Gruppen Steder vises ikke for andre end redaktører, som ikke må kalde funktionerne. Personer slås op med redaktionens rå navne, og to udgaver giver to rækker.

- [ ] **Step 1: Skriv testene:** `navneform_finder_sted`; `navneform_i_kortredaktoeren`; `ny_navneform_kan_soeges`; `navneformer_fejler_navne_virker`; `steder_kun_for_redaktoer`; `familie_paa_begge_partnere`; `aarstal_alene`; `gods_siger_ikke_med_ved_aarstal`; `hoejst_fem_og_vis_alle_samme_antal`; `en_gruppe_fejler`; `intet_hentes_foer_soegningen_aabnes`; `tom_soegning`; `soegning_i_adressen_uden_nyt_trin`; `ugemt_spoerger_ved_soeg`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web` og `npm run test -w @daa/core -- paritet`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): søg på tværs af personer, familier, godser og steder (#552)`.

---

### Task 10: Den nye ramme

**Files:**
- Create: `web/src/redaktion/Ramme.tsx` og test
- Modify: `web/src/Redaktion.tsx` (`renderTopBar` og `renderSidebar` afløses), `web/src/__tests__/Redaktion.menu.test.tsx`

**Interfaces:**
```ts
export function Ramme(p: { adresse: RedAdresse; rolle: Rolle; bruger: string; dryRun: boolean; dryRunLaast: boolean; onDryRun: (til: boolean) => void;
  onGaaTil: (sti: string) => void;          // går gennem forladSikkert
  onLogout: () => void; children: ReactNode }): JSX.Element;
```

- Topmenuen er `Overblik · Personer · Godser · Steder · Billeder · Mere`, søgefeltet og »Til Aarbogen«. Alle punkter er rigtige links. Faner: Personer/Familier og Godser/Majorater; Kvalitetsark er en visning under Personer.
- `Mere` har Slægten, Organisationer, Våben, Kilder, Feed-styring og Slettede personer. Forældre-konflikter, Kildepersonaer og Sammenlign udgaver nås for redaktører fra Overblik. For andre står de under `Mere`, fordi de ikke ser Overblik.
- I højst 720 px (`useSmalSkaerm`) er der en bundmenu med Overblik, Søg og Mere, og `Mere` rummer alle punkter. En skærm med `bedstPaaComputer` siger det øverst. Liste og post vises ikke samtidig.
- `Ramme` og hver plads i den står i `PanelGraense` som i dag, så en fejl i menuen ikke fjerner ugemt tekst.
- `/redaktion` er Overblik for redaktører og Personer for andre.
- »Forklaringer« flytter til den gamle personskærm, og »Reventlow ▾« fjernes. »Ventende filsletninger« flytter fra sidebjælken til Slettede personer.

- [ ] **Step 1: Skriv testene:** `alle_punkter_kan_naas` (15 punkter og den skjulte adresse); `gamle_adresser`; `punkter_er_links`; `ikke_redaktoer_lander_paa_personer`; `ugemt_spoerger_ved_menu_soeg_og_tilbageknap`; `bliv_beholder_tekst`; `oevetilstand_baand_paa_alle_sider`; `telefon_bundmenu`; `telefon_liste_eller_post`; `forklaringer_kun_paa_gammel_person`; `fejl_i_menuen_bevarer_siden`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w web`. Expected: PASS. Et ændret opslag i en gammel test (hvor knappen sidder) er i orden; en ændret påstand er ikke.
- [ ] **Step 5: Commit** `feat(redaktion): ny menu med seks pladser (#552)`.

---

### Task 11: Appen sender handlingens nummer

**Files:**
- Create: `mobile/src/data/handling.ts` og test
- Modify: `mobile/src/data/redaktionWrite.ts` (`submitChange`), `mobile/src/data/mediaDedup.ts` (`executeMediaDedupResume`) og deres tests

**Interfaces:** `nyHandling(): string` (`Crypto.randomUUID()` fra `expo-crypto`, som allerede er i appen) og `medNoegle(kald, noegle)` som i `web/src/data/handling.ts`.

Alle skrivekald i samme handling får samme nummer, også de tre kald ved et nyt billede. Øvetilstand sender intet. Appen får ingen af webbens regler om tabte svar; de følger i #781.

- [ ] **Step 1: Skriv testene:** `hvert_kald_har_nummer`; `billede_tre_kald_samme_nummer`; `to_handlinger_to_numre`; `genoptaget_billede_samme_nummer`; `oevetilstand_intet_kald`; `fejl_uaendret`; `alle_skriveveje_daekket` (en `red_*`-skrivning uden om de to filer gør testen rød).
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm test` og `tsc --noEmit` i `mobile/`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(mobil): ændringer fra appen kommer med i seneste ændringer (#552)`.

---

### Task 12: Kontrol, prøve og afslutning

- [ ] **Step 1: E2E** `web/e2e/redaktion-overblik.spec.ts` i 1280×800 og 390×844: Overblik → link → listen har samme antal; fortryd seneste ændring; søg → post → tilbage; ét opslag fejler, resten vises; en gæst får ingen redaktionskode.
- [ ] **Step 2:** Hele e2e-suiten og lokal CI. Expected: grønne, også `byg.test.mjs`.
- [ ] **Step 3:** Slutreview af grenen mod designets afsnit 7. Fund rettes i egne commits.
- [ ] **Step 4:** Push og draft-PR med skærmbilleder i begge bredder (opdigtede data). »mobil:«-linjen: »nummeret på handlinger følger med her; overblik og søgning følger i etape 7 (#781)«. Notér i `docs/changelog.md`.
- [ ] **Step 5: Projektejerens prøve** i en prøveudgave (`preview/…`, som projektejeren siger ja til), på computer og telefon: åbn redaktionen, find din seneste ændring og fortryd den, søg en person og et sted, og gå fra en linje i Overblik til listen. Merge efter ja.
- [ ] **Step 6:** Byg appen til telefonen fra Mac'en (`/phone-build`), og kontrollér, at en ændring fra telefonen står under »Seneste ændringer«. Fjern derefter linjen om appen i næste webændring.

**Tilbagerulning:** 3a og 3c rulles tilbage ved at rulle hjemmesiden tilbage. Funktionerne fra 3b kan stå. Appens nummer er uden virkning på en ældre hjemmeside.

## Efter etape 3

Etape 4 er prøven på den fælles beskrivelse: godser og familier skal kunne tilføjes i arbejdsbordet uden ændringer i menu, søgning og lister. Kræver den det alligevel, rettes beskrivelsen dér, ikke før.
