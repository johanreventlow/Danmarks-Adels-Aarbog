# Redaktionen, etape 2c »Læserne ser redaktionens oplysninger« (web og mobil) — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** planen er godkendt af projektejeren 2026-12-23; bygges med underagenter (subagent-driven). Task 1 kan udføres straks; resten venter på, at 2a og 2b er merget.

**Ændret 2026-12-25:** læserne ser kun registrerede kilder; redaktørens note vises ikke på siden (spec 6.1, noten øverst). Task 1 er bortfaldet, og dens værktøj er slettet; det, planen siger om at vise kildeteksten, gælder ikke mere.

**Goal:** Læserne ser redaktionens oplysning med kilde under bogens ord, uanset hvilken udgave de har valgt.

**Architecture:** Reglen bor ét sted, i `@daa/core`'s `byggUdgaveFakta`. Den nuværende opbygning af linjer, noter og »Kun i« er uændret; til sidst hægtes redaktionens oplysninger på. Web og app udvider deres nuværende kildeopslag og viser de nye felter. Teksten før »Gem« beregnes ved at køre samme regel før og efter rettelsen. Ingen databaseændring.

**Tech Stack:** TypeScript, React, React Native, vitest, jest, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-23-redaktion-samlet-interface-design.md`, afsnit 6.1.

## Global Constraints

- Ingen ændring af `schema.sql`, `db-*.sql`, `public_person_facts` eller prod.
- Navn, fødenavn og tilnavn viser præcis det samme som før. Linjer uden redaktionel oplysning er uændrede; de nye felter er valgfri.
- Bogens ord står øverst og ændres ikke. Er kilden ukendt eller opslaget fejlet, sættes intet mærke.
- Web og mobil i samme PR. Reglen må kun stå i kernen.
- Udføres efter 2a (`byggRedaktionsLinjer`, `redaktionSvar.ts`) og 2b (`erstatEgen`). Gren `feat/redaktion-etape2c-laeservisning` fra opdateret main.
- Testdata er opdigtet: id'er fra 900001 eller negative, navne med »Eksempel«. Ingen `.env*`, `~/.private`, `work_presens*` eller `tmp/`.
- Scripts, der læser kildetekster, skriver kun antal på skærmen. En model åbner aldrig deres resultatfiler (invariant 8).
- Én commit pr. opgave: dansk Conventional Commits med `(#552)`, ingen attributionslinjer.

## Review Focus

1. **Kildeopslaget fejler, mens fakta lykkes.** Ingen linje skifter plads eller får mærke (Task 3, `opslag_fejlet_intet_maerke`; Task 5, `fejl_giver_flag`).
2. **Rettelsen ligger på den ældre bogs række, og læseren ser den nyeste.** Den vises alligevel (Task 3, `rettet_paa_aeldre_raekke`).
3. **Redaktionens oplysning ligger på en foldet omtale.** Den forsvinder ikke med omtalen (Task 3, `foldet_omtale`).
4. **En kildetekst nævner udgaven.** Bogens og redaktionens ord bytter ikke plads (Task 2, `fritekst_naevner_udgaven`).
5. **En gammel telefonudgave eller en åben, gammel fane.** Den bruger sin egen kode og er uændret; intet i databasen er ændret (Task 7, Step 2).

## Filer

| Fil | Ansvar |
|---|---|
| `packages/core/src/redaktionensOplysning.ts` (ny) | Hvad er redaktionens, og hvordan skrives kilden |
| `packages/core/src/editionFacts.ts` | Påhægtning på linjer og »Kun i« |
| `packages/core/src/faktaVisning.ts` | Den fælles tekst til web og app |
| `packages/core/src/redaktionSvar.ts` | »Læserne ser den …« beregnet af reglen |
| `web/src/data/public.ts`, `mobile/src/data/personFakta.ts` | Kildeopslaget |
| `web/src/components/PersonFakta.tsx`, `mobile/src/components/FaktaListe.tsx` | Visningen |
| `tools/maal-redaktionens-oplysninger/{maal.ts,maal.test.ts}` (nye) | Listen over nye mærker og byttede linjer |

---

### Task 0: Start på det rigtige grundlag (før Task 2)

- [ ] **Step 1:** Kontrollér, at 2a og 2b er merget. Er de ikke det, stoppes her.
- [ ] **Step 2:** Lav worktree med EnterWorktree fra opdateret main, kør `npm ci` og alle pakkers tests. Expected: grønne.
- [ ] **Step 3:** Kontrollér, at navnene under »Consumes« og »Modify« findes i main med samme form, og ret planen, før næste opgave begynder. Se især efter #622's rester (`feat/622-kreds-klient`), som ændrer `web/src/data/model.ts` og `web/src/components/personVisning.tsx`. Henter en tidlig fil personens fakta, før appen starter, skal kildeopslaget i Task 5 følge samme vej.

---

### Task 1: Gennemsyn af kildeteksterne (bortfaldet 2026-12-25)

**Files:**
- Slettet igen: `hent.sql` og `README.md`

- [ ] **Step 1: Skriv `hent.sql`.** Kun `SELECT`, i `BEGIN READ ONLY; … COMMIT;`. Én række pr. forskellig `citation.citat_tekst` på personers fakta, hvor teksten ikke er tom eller `(kilde mangler)`, og hvor citationen enten er uden `source_id` eller hører til en påstand med `uforanderlig = false`. Importens afskrifter af bogen er ikke med. Kolonner: tekst, antal, antal på personer, gæster kan se, og op til fem fakta-id'er. En person er synlig for gæster, når `levende` og `privat` er falsk og `staged` ikke er sand; NULL tæller som ikke synlig.
- [ ] **Step 2: Skriv README'en:** projektejeren kører filen i sin egen Terminal med sin `psql-prod.zsh` og sender resultatet til en fil uden for repoet. Der står, at resultatet ikke må indsættes i chatten, og hvordan en tekst rettes (»Ret« på oplysningen).
- [ ] **Step 3: Prøv den på en lokal base** med to opdigtede fakta med samme tekst, ét med `(kilde mangler)` og en importeret påstand med kilde. Expected: én række med antal 2.
- [ ] **Step 4: Commit** `chore(redaktion): liste over kildetekster til gennemsyn (#552)`.
- [ ] **Step 5: Stop.** Projektejeren kører den og bekræfter, at teksterne må vises, eller retter dem. Task 7's merge venter på det.

---

### Task 2: Hvad er redaktionens, og hvordan skrives kilden?

**Files:**
- Create: `packages/core/src/redaktionensOplysning.ts`, `packages/core/src/__tests__/redaktionensOplysning.test.ts`
- Modify: `packages/core/src/editionFacts.ts` (`UdgaveFaktaInput`, `erEgen`, `statement`), `packages/core/src/index.ts`

**Interfaces:**
- Produces:

```ts
// nye, valgfri felter på UdgaveFaktaInput
egneUdenKilde?: ReadonlySet<string>;  // påstande uden source_id og bogpost med assertion.uforanderlig = false
kildeopslagFejlet?: true;             // opslaget bag fritekstKilde og egneUdenKilde fejlede

export const REDAKTION_UNDTAGET: ReadonlySet<string>;   // navn, fødenavn, tilnavn
export type RedaktionensKilde = { tekst: string; vurdering: boolean };  // vurdering = vis ⓘ
export function erRedaktionens(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): boolean;
export function redaktionensKilde(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): RedaktionensKilde;
```

Regler:
- `erRedaktionens`: typen er ikke undtaget, og enten har påstanden mindst én række med kilde, og de har alle `udgavens_ord === false`, eller også har ingen række kilde eller bogpost, og påstandens id er i `egneUdenKilde`.
- `redaktionensKilde`, første der passer: kilde i `input.udgaver` → nuværende »jf. …«, `vurdering: true`; anden registreret kilde → »Kilde: <titel>[, s. <side>]«, `vurdering: false`; kildetekst → »Kilde: <tekst>«, flere samles med »; «; ellers »Kilde ikke registreret«. `(kilde mangler)` tæller som tom. Er `kildeopslagFejlet` sat, viser »Andre udsagn« »Kilden kunne ikke hentes« ved alle påstande uden kilde og bogpost; andre steder vises ingen kilde, fordi linjen da intet mærke får.
- `erEgen`: en påstand i `egneUdenKilde`, hvis type ikke er undtaget, bliver aldrig udgavens egen på grund af kildeteksten.
- `erEgen` for navn, fødenavn og tilnavn er helt uændret.
- `statement` (»Andre udsagn«) bruger `redaktionensKilde` for redaktionens påstande. `PersonFactSource`-formen er uændret (`label`, `vurdering`).

- [ ] **Step 1: Skriv testene** med `row()`-hjælperen fra `editionFacts.test.ts`:

| Test | Krav |
|---|---|
| `vurdering_er_redaktionens` | `udgavens_ord: false` → sand; tekst »jf. DAA 1939, s. 55«, `vurdering: true` |
| `kirkebog_uden_forklaring` | kilde uden for `udgaver`, `udgavens_ord: false` → »Kilde: Kirkebog for Eksempelby, s. 12«, `vurdering: false` |
| `egen_fritekst` | i `egneUdenKilde` med teksten »brev, 1747« → sand; »Kilde: brev, 1747« |
| `import_uden_kilde` | uden kilde og ikke i `egneUdenKilde` → falsk |
| `anden_bogs_ord` | citeret til DAA 1939 som bogens ord → falsk |
| `standardtekst_er_tom` | `(kilde mangler)` → »Kilde ikke registreret« |
| `opslag_fejlet` | flaget sat, ingen `egneUdenKilde` → falsk; kildetekst »Kilden kunne ikke hentes« |
| `navne_undtaget` | alle tre typer → falsk |
| `fritekst_naevner_udgaven` | bogen 1741, redaktørens valgte 1747 med »Kirkebog; DAA 2018-20 har trykfejl« → linjens `vaerdi` er 1741 |
| `fritekst_navn_uaendret` | samme på `navn` → samme output som før ændringen |
| `ikke_valgt_navn_uaendret` | en ældre, ikke valgt navnepåstand, hvis kildetekst nævner udgaven, og som er i `egneUdenKilde` → samme output som før |

- [ ] **Step 2:** `npm run test -w @daa/core -- redaktionensOplysning`. Expected: FAIL, modulet findes ikke.
- [ ] **Step 3: Implementér.** `fritekstKilde`s nuværende betydning er uændret.
- [ ] **Step 4:** `npm run test -w @daa/core`. Expected: PASS. Ændres en nuværende test, er det kun for en ikke-DAA-kilde under »Andre udsagn«; begrund den i commitbeskeden.
- [ ] **Step 5: Commit** `feat(core): afgør hvad der er redaktionens oplysning (#552)`.

---

### Task 3: Oplysningen på linjerne

**Files:**
- Modify: `packages/core/src/editionFacts.ts`, `packages/core/src/index.ts`
- Test: `packages/core/src/__tests__/editionFactsRedaktionens.test.ts` (ny)

**Interfaces:**
- Consumes: Task 2.
- Produces:

```ts
export type RedaktionensOplysning = { vaerdi: string; kilder: RedaktionensKilde[]; ved?: string };
// ved: bogens værdi, oplysningen hører til; kun i en »Kun i«-post med flere værdier
// UdgaveFaktaLinje
redaktionens?: RedaktionensOplysning[];   // vises under linjen
erRedaktionens?: RedaktionensKilde;       // linjens egen værdi er redaktionens
// KunIUdgave
redaktionens?: RedaktionensOplysning[];
```

Algoritmen, som et sidste trin i `byggUdgaveFakta`:
1. Saml oplysningerne fra `faktaRaa` med `raaVaerdi`, altså **før** relative datoer opløses og omtaler foldes: alle fakta i alle udgaver, hvor den valgte påstand er redaktionens og ikke tom.
2. Find værten for hver, første der passer:
   a. linjen, der er bygget af faktummet (linjens id'er). Er linjens værdi selv oplysningen, sættes `erRedaktionens`, men kun når alle linjens fakta er redaktionens;
   b. er faktummet foldet væk som omtale eller markeret post: værten for det faktum, der dækkede det. `udenDaekkedeOmtaler` returnerer derfor også, hvilket faktum der dækkede hvilket;
   c. er faktummet blevet en dæmpet note (`ogsaaSom` eller `daempet`): linjen, noten står på;
   d. linjen, som faktummet giver »enig« eller »skriver« på;
   e. ved fødsel, dåb, død, begravelse og bisættelse: den første linje af typen, som ikke er dæmpet;
   f. »Kun i«-posten, der rummer faktummet. Har posten flere værdier, sættes `ved` til den værdi, faktummet selv har i bogen;
   g. ellers en ny linje på typens plads med `erRedaktionens`, `noter: []` og `noegle` `<type>:<factId>`.
3. Spring over, når værdien er ens (`faktaVaerdierEns`) med værtens egen værdi: linjens `vaerdi`, eller i »Kun i« den værdi, faktummet selv har. Samme værdi vises én gang pr. vært, og kilderne samles i `kilder`, hver med sit eget `vurdering`. `RedaktionensOplysning` bærer ingen id'er i 2c; dem tilføjer 2d.
4. Rækkefølgen er efter påstandens id.

Uden valgt udgave (`valgt == null`) gælder kun 2a og 2g. `erRedaktionens` ændrer hverken `noter`, `kunI` eller »enig«. Et linjested (`sted`) er stadig bogens og berøres ikke. For en ny linje i 2g vises faktummets sted som på andre linjer.

- [ ] **Step 1: Skriv testene.** »18« er 2018-20 (nyeste), »39« er 1939; R er redaktørens valgte påstand med en kirkebog som kilde.

| Test | Rækker | Visning 18 | Visning 39 |
|---|---|---|---|
| `en_udgave` | 18: 1741, R 1747 | 1741, under: 1747 | — |
| `begge_enige` | 18: 1741, R 1747; 39: 1741 | 1741, under: 1747 | 1741, under: 1747 |
| `rettet_paa_aeldre_raekke` | 18: 1741; 39: 1741, R 1747 | 1741, under: 1747 | 1741, under: 1747 |
| `foelger_den_ene_bog` | 18: 1741, R 1747; 39: 1747 | 1741, note 1939, under: 1747 | 1747, intet under |
| `kun_i_aeldre` | 39: begravelse 1741, R 1747 | ifølge 2e/2f: »Kun i DAA 1939« med 1747 under | 1741, under: 1747 |
| `ingen_bog` | 18: kun R | 1747 med `erRedaktionens` | samme linje |
| `kun_paa_aeldre_uden_bog` | 39: kun R | 1747 med `erRedaktionens` | samme linje |
| `to_forskellige` | 18: 1741, R 1747; 39: 1741, R 1748 | under: 1747 og 1748 | samme |
| `to_ens` | begge R 1747 | under: 1747 én gang | samme |
| `titler_foelger_faktum` | 18: greve (R lensgreve), kammerherre; 39: greve | lensgreve under greve, intet under kammerherre | lensgreve under greve |
| `titel_kun_i_aeldre` | 39: greve (R lensgreve); 18: kammerherre | under »Kun i DAA 1939« | under greve |

  Uden for tabellen: `relativ_uoploest` (R »3. juni s.å.« vises ordret); `foldet_omtale_dato` og `foldet_omtale_titel` (R på en omtale, som `udenDaekkedeOmtaler` fjerner, står på den linje, der dækkede den, og giver ingen ny linje); `daempet_note` (R på en markeret post står på notens linje); `kun_i_to_vaerdier` (`ved` er den rigtige af de to titler); `samme_vaerdi_samme_faktum` (R 1741 med bedre kilde end bogens 1741 → hverken `redaktionens` eller `erRedaktionens`); `to_ens_to_kilder` (én oplysning, to kilder, kun den ene med ⓘ); `sted_er_bogens` (linjens `sted` er uændret, og R bærer intet sted); `omstridt_med_valg` (både `omstridt` og R); `blandet_linje` (én bogs og ét R-faktum med samme værdi → intet `erRedaktionens`); `anden_bogs_ord_intet`; `opslag_fejlet_intet_maerke`; `navn_uaendret`; `uden_redaktionelt_uaendret` (output er dybt lig med det fra før for alle inputs i `editionFacts.test.ts`, som ikke har en redaktionel påstand).
- [ ] **Step 2:** `npm run test -w @daa/core -- editionFactsRedaktionens`. Expected: FAIL.
- [ ] **Step 3: Implementér** som en egen funktion `haegtRedaktionensPaa`, så de nuværende trins output er uændret. »Kun i«-posterne bærer internt `factId` fra puljen.
- [ ] **Step 4:** `npm run test -w @daa/core`. Expected: PASS; `editionFacts.test.ts` og `editionFactsSted.test.ts` er uændrede bortset fra tests af et tilsidesat redaktørvalg, som nu har det nye felt.
- [ ] **Step 5: Commit** `feat(core): vis redaktionens oplysning på læserens linjer (#552)`.

---

### Task 4: Teksten før og efter »Gem«

**Files:**
- Modify: `packages/core/src/redaktionSvar.ts`, `packages/core/src/__tests__/redaktionSvar.test.ts`, `packages/core/src/__tests__/redaktionsLinjer.test.ts` (`facit_fra_databasen`), `web/src/redaktion/svar/{BedreOplysning,Tilfoej}.tsx` med tests, `web/e2e/redaktion-samlet.spec.ts` (ordlyden for »Død« er nu `side-og-leveaar`)

**Interfaces:**
- Consumes: `byggUdgaveFakta` (Task 3).
- Produces:

```ts
export type NyPaastand = { slags: 'ret' | 'opret'; personId: string; factId: string | null; faktatype: string;
  vaerdiTekst: string | null; dato: { raw: string; min: string | null; max: string | null } | null;
  kilde: { sourceId: number | null; sideTrykt: string; bogensOrd: boolean | null; note: string }; erstatEgen: boolean };
export function medNyPaastand(input: UdgaveFaktaInput, ny: NyPaastand): UdgaveFaktaInput;
export function sesPaaSiden(input: UdgaveFaktaInput, ny: NyPaastand, valgt: string | null): boolean;
```

`valgt` er den udgave, siden åbner på (`byggUdgaveVaelger`s standard); kalderen giver den. `medNyPaastand` tilføjer en valgt række med id'et `ny`, fjerner `chosen` fra de andre på faktummet og, ved `erstatEgen`, redaktørens gamle påstand. `sesPaaSiden` er sand, når visningen er ændret. `laeserVirkning` får resultatet som nyt felt `side: boolean`. 2a's svar oversættes sådan:

| 2a's svar | `side` sand | `side` falsk |
|---|---|---|
| `ikke-endnu` | `side` | `ikke` (nyt navn): »Læserne ser ingen forskel« |
| `leveaar` | `side-og-leveaar` | `leveaar` |
| `leveaar-maaske` | `side-leveaar-maaske` (nyt): »Læserne ser den på siden og måske i årene ved navnet« | `leveaar-maaske` |
| `titel` | `side-og-titel` (nyt): »Læserne ser den på siden og ved navnet øverst, hvis det er personens vigtigste titel« | `titel` |
| `navn` | `navn` | `navn` |
| `side`, `side-og-leveaar` | uændret | `ikke`, `leveaar` |

Reglerne for `mistet` er uændrede.

Formularen »Jeg har en bedre oplysning« beder om hele datoen, når der skrives en relativ dato (`erRelativDato`): »Skriv hele datoen, fx 3. juni 1747.« Den kan ikke gemmes før. »Stedet er forkert« siger før »Gem«: »Stedet flyttes for alle bøger, og det gamle vises ikke mere.«

- [ ] **Step 1: Skriv testene:** én pr. felt i tabellen; `relativ_dato_afvises`; `sted_forklares`; `begravelse_ses` (bog 1741, ny 1747 fra kirkebog → `side`); `doed_ses_begge_steder` → `side-og-leveaar`; `samme_vaerdi_bedre_kilde` → `ikke`; `anden_bogs_ord` → `ikke`; `paa_aeldre_raekke` → `side`; `erstat_egen` (den gamle er væk efter); `kilde_skifter_teksten` i webformularen; `facit_fra_databasen`: for `bedre_begravelse` har læserens linje nu den nye oplysning under bogens.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** `npm run test -w @daa/core` og `npm run test -w web`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): sig præcist hvad læserne ser (#552)`.

---

### Task 5: Kildeopslaget på web og mobil

**Files:**
- Modify: `web/src/data/public.ts` (`fetchFritekstKilde` → `fetchEgneKilder`), `web/src/data/__tests__/personDetail.udgaver.test.ts`, `web/src/components/personVisning.tsx` (`byggFaktaInput` fører felterne videre), `web/src/data/personDetaljeCache.ts`, `mobile/src/data/personFakta.ts`, `mobile/src/data/__tests__/personFakta.test.ts`, `web/e2e/fixtures.ts`, `web/e2e/person-facts.spec.ts`

**Interfaces:**
- Produces, ens på web og mobil:

```ts
type EgneKilder = { fritekstKilde: Record<string, string[]>; egneUdenKilde: ReadonlySet<string>; fejlet: boolean };
```

- Ét opslag afløser det nuværende: `from('assertion').select('id,uforanderlig,citation(citat_tekst,source_id)').in('id', ids)`. Begge tabeller er allerede åbne for gæster under samme RLS.
- `ids` er **alle** påstande uden `source_id` og `record_ref`, også de ikke-valgte, undtagen `FAKTA_UDELADT`. Er listen tom, sendes intet.
- `fritekstKilde` får kun citationer uden `source_id` og med ikke-tom tekst, og kun for valgte påstande eller redaktørens egne. For navn, fødenavn og tilnavn kun for **valgte** påstande, som i dag, så navnelinjerne ikke kan skifte. `egneUdenKilde` er uden den undtagelse. Ved fejl er begge tomme og `fejlet` sand.
- `web/src/data/personDetaljeCache.ts` gemmer ikke et svar med `fejlet`, så siden henter igen næste gang.
- Mobil henter i bidder på `CITATION_BID`; fejler én, er hele opslaget fejlet.

- [ ] **Step 1: Skriv testene**, samme navne på web og mobil: `uforanderlig_false_er_egen`; `import_er_ikke_egen`; `ikke_valgt_med`; `ingen_uden_kilde_intet_opslag`; `fejl_giver_flag`; `fejl_gemmes_ikke`; `ikke_valgt_navn_ikke_med`; `paastand_uden_citation` (stadig egen); `aldrig_mere_end_et_opslag` på web.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér; opslaget bliver i samme bølge som navnene i `public.ts`, så der ikke kommer en ekstra rundtur.
- [ ] **Step 4:** `npm run test -w web`, `npm test` i `mobile/` og `npm run test -w @daa/core -- paritet`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(fakta): hent hvem der har skrevet en oplysning (#552)`.

---

### Task 6: Visningen og teksten ved kildefelterne

**Files:**
- Modify: `packages/core/src/faktaVisning.ts`, `web/src/components/PersonFakta.tsx`, `mobile/src/components/FaktaListe.tsx`, `mobile/src/components/FaktaKilde.tsx`, `web/src/components/KildeFelt.tsx`, `web/src/Redaktion.tsx` (`FritekstKilde`), `mobile/src/app/redaktion/person/[id].tsx`, `mobile/src/components/redaktion/EkstraOplysninger.tsx`, `mobile/src/components/redaktion/FaktaKort.tsx`
- Test: `packages/core/src/__tests__/faktaVisning.test.ts`, `web/src/components/__tests__/PersonFakta.test.tsx`, `mobile/src/components/__tests__/FaktaListe.test.tsx`

**Interfaces:**
- Produces: `REDAKTIONENS = 'Redaktionens oplysning'`; `redaktionensTekst(o: RedaktionensOplysning): string` → »Redaktionens oplysning: 1747«, og med `ved` »Redaktionens oplysning til »greve«: lensgreve«; `KILDE_OFFENTLIG = 'Kilden kan ses af læserne'`.

- Under linjen: teksten og derefter kilden på egen linje, med ⓘ kun når `kilde.vurdering`. Den står efter bogens ord, noter og »Andre udsagn«.
- Er linjen selv redaktionens, står værdien som før og derunder »Redaktionens oplysning. <kilde>«.
- Under »Kun i«: samme form under den række, den hører til.
- `visningForFoedtISlaegten` bevarer felterne.
- `KILDE_OFFENTLIG` står ved **alle** frie kildefelter til personers oplysninger, også markeringen »forældre ukendt« på web og mobil. Listen findes med `git grep -nE "kildeFritekst|FritekstKilde|markKilde" -- web/src mobile/src` og skrives i PR'en; et felt uden teksten skal have en grund. `KildeFelt`s nuværende »Note (offentlig …)« erstattes kun, når der ikke er valgt en kilde; med kilde vises noten ikke for læserne, og etiketten er »Note (kun for redaktionen at se)«.

- [ ] **Step 1: Skriv testene** på web og mobil: `under_bogens_ord` (rækkefølgen i dokumentet); `linjen_selv`; `under_kun_i`; `info_kun_ved_vurdering`; `to_oplysninger`; `uden_felter_uaendret`; `kildefelt_siger_offentlig`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér med de nuværende farver og skriftstørrelser for noter; kilden skal kunne læses af en skærmlæser sammen med oplysningen.
- [ ] **Step 4:** Web-, mobil- og kernetests samt `tsc --noEmit` i `mobile/`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(person): vis redaktionens oplysning med kilde (#552)`.

---

### Task 7: Listen, kontrol og draft-PR

**Files:**
- Create: `tools/maal-redaktionens-oplysninger/{maal.ts,maal.test.ts}`, `web/e2e/redaktionens-oplysning.spec.ts`
- Modify: `docs/changelog.md`

- [ ] **Step 1: Skriv måleværktøjet** efter mønstret i `tools/maal-ensartede-datoer/maal.ts` (henter som gæst, grenens kerne mod merge-base, `udenForRepo`). `egneUdenKilde` gemmes som liste og læses ind som `Set`, og de nye felter føjes til dem, værktøjet kender. Forskellene er `nyt_maerke`, `ny_linje`, `under_linje` og `byttet` (linjens `vaerdi` er ændret). Skærmen viser kun antal pr. slags og type. Listen med navn, linje før og efter og kilde skrives som HTML uden for repoet. Exit 1, hvis et navn, fødenavn eller tilnavn er ændret, eller en linje er forsvundet. Test: hver slags og de to exit-grunde på opdigtede data.
- [ ] **Step 2: Projektejeren kører den** i sin egen Terminal på prod-data som gæst og sender kun skærmens antal videre. Expected: højst 116 nye mærker, exit 0. Projektejeren ser selv listen og siger til, hvis titlerne er støj; så tilføjes `titel` til de typer, der ikke mærkes, i én commit. En byttet linje, der var en læsefejl, rettes først som læsefejl.
- [ ] **Step 3: Skriv e2e** `bedre_oplysning_ses_paa_siden`: giv en bedre begravelsesdato på den samlede side, åbn læsersiden, se bogens dato øverst og redaktionens under, skift udgave, og se den stadig. Også ved 390 px.
- [ ] **Step 4:** Hele e2e-suiten og `python3 tools/ci-lokalt/ci_lokalt.py`. Mål gæsternes første indlæsning (samlet størrelse af de filer, `index.html` henter, komprimeret) før og efter; skriv tallene i PR'en. Mål også tiden, til personsidens fakta er vist, før og efter på samme måde som #622 (komprimeret, langsomt net). Expected: grønne, højst 2 kB mere og ingen målelig forsinkelse.
- [ ] **Step 5: Slutreview af grenen** med en uafhængig læser. Fund rettes i egne commits.
- [ ] **Step 6:** Push, og opret draft-PR efter skabelonen. Titlen har `[MERGE IKKE – gennemsyn først]`, til Task 1 Step 5 og Step 2 her er bekræftet. »mobil:«-linjen: »følger med her«.
- [ ] **Step 7: Projektejerens prøve** på web i preview og på telefonen. Merge efter ja.
