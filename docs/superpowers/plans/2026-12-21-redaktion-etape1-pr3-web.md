# Redaktionen, etape 1, PR 3 (web) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redaktøren kan fortryde lige det, der er gemt, se postens historik i almindeligt dansk, trække sit eget ejerforhold tilbage og bliver advaret, når en anden har ændret det samme; øvetilstand er slået fra som standard.

**Architecture:** To rene moduler i `packages/core` (hvad kan fortrydes; historik som tekst) bygger på JSON-kontrakten fra PR 2. Web får én skrivevej med en nøgle pr. brugerhandling, ét fælles fortrydelsesforløb (`useFortryd`) for kvittering og historik, og ét historikpanel til alle posttyper. Kortredaktørens egen kvittering forsvinder.

**Tech Stack:** React 18, TypeScript, Vite, vitest + Testing Library, Playwright, supabase-js 2.110, SQL-test (psql).

**Spec:** `docs/superpowers/specs/2026-12-20-redaktion-etape1-tillid-design.md` (afsnit 1 (klienten), 2, 3, 3b, 3c, 4 og »PR 3«). **JSON-kontrakten** står i `docs/superpowers/plans/2026-12-20-redaktion-etape1-pr2-db.md`, afsnittet »Kontrakten«; læs den før Task 1, 2, 4 og 5.

## Afgørelser i denne plan (projektejeren kan ændre dem)

1. **Gamle sæt, der har en `handling`, men rører flere poster (16 + 19 i prod), får »Fortryd«, men altid med en dialog, der nævner alle berørte poster og antallet.** Sæt uden `handling` får aldrig knap. Et sæt fortrydes altid helt, og `poster` er fuld, når `handling` er sat, så redaktøren ser præcis, hvad der rulles tilbage. Der er intet loft over antal poster: et loft ville også ramme en ny, lovlig flytning af mange oplysninger. (Fordelingen pr. handling kan ikke læses med læseadgangen; `private.historik_handling_for` er lukket.)
2. **De 7 bogforbindelser uden for spærringen** (`henviser_til` 4, `fejlpost_af` 2, `gren_af` 1) får ingen knap noget sted. Databasen ændres ikke.
3. **»Fortryd« gives kun til handlinger, som en SQL-test har fortrudt** (Task 1). Fejler en handling testen, ryger den af listen.
4. **Et svar, der ikke er kommet efter 30 sekunder**, behandles som et tabt svar: der slås op, om ændringen blev gemt. Kaldet afbrydes ikke.
5. **Fletrækkefølge:** #785 (skift sted) flettes ind, før Task 3 begynder, hvis den er merget; ellers løses konflikten, når den bliver det. #777 (slet sted) giver en ny operation, som databasen ikke kender en `handling` for, så den får ingen knap; det skrives på #777.

   > **Afløst 2026-12-22:** #777 blev merget, og databasen kender handlingen `red_slet_sted`, så den får »Fortryd«. Der
   > skrives intet på #777 (`docs/decisions.md` 2026-12-22).

## Global Constraints

- Ingen ændringer i `schema.sql`, `db-*.sql` eller `mobile/`. Task 1 ændrer kun en testfil i `tests/sql/`.
- Kun rollen `redaktion` får ny adfærd. For andre roller starter `dryRun` fortsat som `true`, og de kalder ingen af de nye læsefunktioner.
- Header: `x-daa-handling`, værdi `crypto.randomUUID()`. **Én nøgle pr. brugerhandling**, ikke pr. kald; delskrivninger genbruger nøglen.
- `antal === 1` er ikke nok til »Fortryd«: `handling` skal være på listen, `reverteret_af` og `reverterer_id` null, og `antal_linjer > 0`, undtagen ved `red_publicer_personer`/`red_publicer_udgave` (kildens egen historik har ingen linjer).
- Et opslag, der fejler, gør aldrig en gemt ændring til en fejl; der vises »Se historik«.
- Tvang (`force`) vælges aldrig automatisk og aldrig fra kvitteringen.
- Rå id'er, RPC-navne og `operation` vises aldrig i hovedlinjen. `felt`, `om` og `handling`, koden ikke kender, giver en neutral tekst, aldrig et nedbrud.
- `null` i `foer`/`efter` kan betyde »skjult«; der skrives aldrig »fjernet« eller »tom« på det grundlag. `om` og `modpart` kan være null.
- Faste tekster: »Fortryd«, »Se historik«, »Samlet ændring af N poster. Kan ikke fortrydes herfra.«, »Erstat filen igen«, »Tilføjet af redaktionen«, »Træk tilbage«, »Fra bogen«, »Bogens udsagn slettes ikke. Er det læst forkert, rettes det.«, »Du har ugemte ændringer« (uændret).
- Testdata er opdigtede, negative id'er, »Eksempel«-navne; tests af sletninger bruger positive, opdigtede id'er fra 900001, fordi skriveren afviser negative. Ingen Claude-attribution. Commits: dansk Conventional Commits med `(#552)`, én pr. opgave, `git add` og `git commit` som to kald.
- Efter hver opgave fra roden: berørte tests, `npm run build -w web`, `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json`, og ved ændring i core `npm run test -w @daa/core`. Ingen `.env*`, `~/.private`, `work_presens*` eller prod.

## Review Focus

1. Redaktøren gemmer på person A, går til person B og trykker »Fortryd« i kvitteringen: A's ændring fortrydes, B's side røres ikke, og »Se historik« åbner A (Task 5, `kvittering_foelger_posten`).
2. To hurtige gem: opslaget for det første svarer efter det andet er begyndt. Det må ikke sætte »Fortryd« på den anden kvittering (Task 5, `sent_opslag_kasseres`).
3. Logger en anden bruger ind, mens et billede lægges op, skrives intet under den nye brugers navn (Task 3, `brugerskift_midt_i_upload`).
4. Historien gemmes i to kald, og kun teksten lykkes eller ændres: aldrig »Fortryd« (Task 5, `historie_i_to_kald`).
5. »Fortryd« af en nyoprettet person eller et nyt gods, mens posten er åben: siden viser ikke en død post, og ugemt tekst i andre formularer går ikke tabt uden spørgsmål (Task 4, `fortrudt_oprettelse`).

## Filer

| Fil | Ansvar |
|---|---|
| Ny `packages/core/src/fortrydelse.ts` | Typerne for et historiksæt; listen over handlinger, der kan fortrydes; hvilken knap et sæt får |
| Ny `packages/core/src/historikTekst.ts` | Sæt og linjer → dansk |
| Ny `web/src/data/handling.ts` | Nøgle, header, opslag, tabt svar |
| Ny `web/src/components/useFortryd.tsx` | Ét forløb: dialog, kald, konflikt, fejl |
| `web/src/data/historik.ts`, `web/src/components/HistorikPanel.tsx` | Omskrives til `red_historik` |
| `web/src/components/SkriveKvittering.tsx` | »Fortryd«, »Se historik«, detaljelinjer |
| `web/src/data/redaktionWrite.ts` | `submitChange` får nøgle, brugertjek og versionsvagt |
| `web/src/Redaktion.tsx` og komponenter | Kobler det på |
| Slettes: `kortredaktoer/Kvittering.tsx`, `vaelgFortrydPost` | Afløst |

---

### Task 1: Hvad kan fortrydes (core + SQL-bevis)

**Files:**
- Create: `packages/core/src/fortrydelse.ts`; eksport i `packages/core/src/index.ts`
- Modify: `tests/sql/test-tillid-historik.sql` (`pg_temp.th_h`, linje ~1319, og opgørelsen ~1638)
- Test: `packages/core/src/__tests__/fortrydelse.test.ts`

**Interfaces — Produces:**

```ts
export type HistorikLinje = { slags: string; op: 'INSERT' | 'UPDATE' | 'DELETE'; om: string | null; modpart: string | null; felt: string; foer: string | null; efter: string | null };
export type HistorikPostRef = { type: 'person' | 'estate' | 'place' | 'organisation' | 'media'; id: number; navn: string | null };
export type Tekstpublicering = { event_id: string; event_type: string; source_record_ref: string | null; legacy_publication_ref: string | null; kan_fortrydes: boolean; blokering: string | null };
export type HistorikSaet = { id: number; tidspunkt: string; aktoer: string | null; operation: string; handling: string | null; reverteret_af: number | null; reverterer_id: number | null; antal_poster: number; poster: HistorikPostRef[]; linjer: HistorikLinje[]; antal_linjer: number; tekstpublicering: Tekstpublicering[] };
export const HANDLINGER_MED_FORTRYD: ReadonlySet<string>;
export const HANDLINGER_UDEN_FORTRYD: ReadonlySet<string>;   // red_erstat_media_fil, red_upload_media, red_bekraeft_media_upload, red_udrens_media (filerne følger ikke med) + dem, der fejler SQL-beviset
export type FortrydValg = { slags: 'fortryd' } | { slags: 'tekst'; publicering: Tekstpublicering } | { slags: 'ingen'; tekst: string | null };
export function fortrydValg(s: HistorikSaet): FortrydValg;
export function skalVisePoster(s: HistorikSaet, valgt: { type: string; id: number } | null): boolean;
export function kanFortrydesTekst(handling: string, o?: { historieMedKilder?: boolean }): string;
```

`kanFortrydesTekst`: en sletning, der kan ramme en historie (`red_slet_relation`, `red_slet_medierelation_uden_evidens`, `red_fjern_samme_som`, `red_fjern_ikke_samme_som`, `red_saet_vaaben`, `red_slet_story`) → »Kan normalt fortrydes under Historik.«; `red_slet_story` med `historieMedKilder: true` og alt i `HANDLINGER_UDEN_FORTRYD` → »Kan ikke fortrydes.«; øvrige → »Kan fortrydes i kvitteringen og under Historik.« (#784 er grunden til »normalt«).

> **Afløst 2026-12-22:** #784 er rettet, og parameteren `historieMedKilder` er fjernet. En slettet historie med kilder kan
> fortrydes.

- [ ] **Step 1: SQL-bevis.** Udvid `th_h`: efter `th_lig` og INSERT i `th_proeve` prøves fortrydelsen i en undertransaktion, der altid rulles tilbage (`BEGIN … RAISE EXCEPTION 'TH_RUL_TILBAGE' … EXCEPTION WHEN …`): først `SET CONSTRAINTS ALL IMMEDIATE` (en fejl her er en fejl i testens egne data og standser testen med `RAISE`), så `SET CONSTRAINTS ALL DEFERRED`, `red_fortryd_change_set(r.cs, false)` som redaktør og `SET CONSTRAINTS ALL IMMEDIATE` igen. For hver række i sættet (første hændelses `foer` pr. `tabel`, `row_pk`) skal `_version_current_row(tabel, row_pk)` være lig `foer` (begge null, når rækken blev oprettet i sættet). Resultatet (`ok` eller fejlteksten) gemmes uden for undertransaktionen i en ny kolonne `th_proeve.fortrydelse`. I opgørelsen: hver handling, hvor alle grene er `ok`, udskrives som `FORTRYDELSE_OK <handling>`; testen har to faste lister: `v_filer` (de fire mediehandlinger, hvor databasen kan genskabe rækken, men ikke filen) og `v_kan`, og kræver, at `v_kan` er præcis de målte `ok` minus `v_filer`. Beviset gælder de grene, testen prøver.
- [ ] **Step 2: Kør** testfilens gruppe `handling` på en frisk lokal testbase (opskriften i PR 2-planens Global Constraints, nyt navn `e1p3_t1`). Forventet: udskriften giver den målte liste. Skriv den i `v_kan` og kør igen → `OK test-tillid-historik`. Forventningen er 63. Fejler en handling, udelades den af `v_kan` og føjes til `HANDLINGER_UDEN_FORTRYD`, og fejlteksten skrives i rapporten.
- [ ] **Step 3: Vitest**, som skal fejle først:

```ts
const saet = (p: Partial<HistorikSaet>): HistorikSaet => ({ id: -1, tidspunkt: '2020-01-01T00:00:00Z', aktoer: 'Eksempel', operation: 'red_edit_oplysning', handling: 'red_edit_oplysning', reverteret_af: null, reverterer_id: null, antal_poster: 1, poster: [{ type: 'person', id: -1, navn: 'Anna Eksempel' }], linjer: [], antal_linjer: 1, tekstpublicering: [], ...p });
it('en almindelig rettelse kan fortrydes', () => expect(fortrydValg(saet({}))).toEqual({ slags: 'fortryd' }));
it('allerede fortrudt', () => expect(fortrydValg(saet({ reverteret_af: -2 }))).toEqual({ slags: 'ingen', tekst: 'Fortrudt' }));
it('en fortrydelse', () => expect(fortrydValg(saet({ reverterer_id: -3, handling: null }))).toEqual({ slags: 'ingen', tekst: null }));
it('intet ændret', () => expect(fortrydValg(saet({ antal_linjer: 0 }))).toEqual({ slags: 'ingen', tekst: null }));
it('samlet ændring', () => expect(fortrydValg(saet({ handling: null, antal_poster: 12 }))).toEqual({ slags: 'ingen', tekst: 'Samlet ændring af 12 poster. Kan ikke fortrydes herfra.' }));
it('én post uden handling', () => expect(fortrydValg(saet({ handling: null, antal_poster: 1 }))).toEqual({ slags: 'ingen', tekst: 'Kan ikke fortrydes herfra.' }));
it('udskiftet fil', () => expect(fortrydValg(saet({ handling: 'red_erstat_media_fil' }))).toEqual({ slags: 'ingen', tekst: 'Erstat filen igen' }));
it('andre uden fortryd', () => expect(fortrydValg(saet({ handling: 'red_udrens_media' }))).toEqual({ slags: 'ingen', tekst: 'Kan ikke fortrydes herfra.' }));
it('ukendt handling giver ingen knap', () => expect(fortrydValg(saet({ handling: 'red_ny_ting' })).slags).toBe('ingen'));
it('tekstpublicering går sin egen vej', () => { /* tekstpublicering med kan_fortrydes: true → { slags: 'tekst', publicering }, med false → { slags: 'ingen', tekst: blokering } */ });
it('antal_linjer 0 på en post uden egne linjer', () => { /* red_publicer_udgave set fra kilden: antal_linjer 0, antal_poster 4 → fortryd */ });
```

  Også en udgave med én person (`antal_poster: 1`, `antal_linjer: 0`) giver fortryd. `skalVisePoster`: sand ved `antal_poster > 1`, eller når den ene post ikke er `valgt`; falsk ved præcis den valgte; `valgt = null` (kvittering) og én post → falsk.
  Drifttest: navnene i `private.historik_handling_regel()` læses af `schema.sql` (som `paritet.test.ts` gør), og mængden er lig foreningen af de to lister, som er disjunkte; `HANDLINGER_MED_FORTRYD` er lig `v_kan` læst af `tests/sql/test-tillid-historik.sql`.
- [ ] **Step 4: Implementér, kør** `npm run test -w @daa/core` → grøn.
- [ ] **Step 5: Commit** `feat(core): hvilke ændringer der kan fortrydes, bevist mod databasen (#552)`

### Task 2: Historikken på dansk (core)

**Files:** Create `packages/core/src/historikTekst.ts` + eksport; Test `packages/core/src/__tests__/historikTekst.test.ts`

**Interfaces:**
- Consumes: typerne fra Task 1, `faktaTypeNavn` fra `./faktaVisning`.
- Produces: `historikLinje(l: HistorikLinje): string`; `historikTekst(s: HistorikSaet): { overskrift: string; linjer: string[]; flere: number }` (`overskrift` = første linje, eller sætningen for sættet, når der ingen linjer er; `linjer` = resten; `flere` = `antal_linjer` minus de viste).

- [ ] **Step 1: Tabeltest**, som skal fejle først. Hver linje er `[slags, op, om, modpart, felt, foer, efter] → tekst`:

| Ind | Ud |
|---|---|
| oplysning UPDATE død ∅ død 1760 1761 | `Rettede død: 1760 → 1761` |
| oplysning INSERT titel ∅ titel ∅ `kammerherre (1760)` | `Tilføjede titel: kammerherre (1760)` |
| oplysning DELETE død ∅ død 1760 ∅ | `Slettede død: 1760` |
| oplysning UPDATE død ∅ død 1760 1760 | `Rettede kilden til død` |
| oplysning UPDATE død ∅ død 1760 ∅ | `Rettede død (var 1760)` |
| oplysning UPDATE død ∅ død ∅ ∅ og felt `tekst` | `Rettede død: tekst ændret` |
| oplysning UPDATE ∅ ∅ tekst ∅ ∅ | `Rettede en oplysning: tekst ændret` |
| oplysning UPDATE død ∅ status åben afklaret | `Rettede død, status: åben → afklaret` |
| relation DELETE ejer Eksempelgård ejer ∅ ∅ | `Slettede forbindelse: Eksempelgård, ejer` |
| relation INSERT ejer `en slettet post` ejer ∅ ∅ | `Tilføjede forbindelse: en slettet post, ejer` |
| relation UPDATE ∅ ∅ konfidens sikker formodet | `Rettede forbindelse, sikkerhed: sikker → formodet` |
| familie INSERT barn `Anna Eksempel og Bent Eksempel` barn ∅ ∅ | `Tilføjede familieforbindelse: Anna Eksempel og Bent Eksempel, barn` |
| person UPDATE ∅ ∅ privat false true | `Rettede privat: nej → ja` |
| person UPDATE ∅ ∅ staged true false | `Publicerede personen` |
| oplysning UPDATE død ∅ dato 1760 1761 | `Rettede død, dato: 1760 → 1761` |
| sted UPDATE ∅ ∅ lat 55.1 55.2 | `Flyttede punktet på kortet` (lat og lon i samme sæt giver én linje) |
| tekst UPDATE ∅ ∅ tekst ∅ ∅ | `Tekst ændret` |
| noget_nyt UPDATE ∅ ∅ et_felt a b | `Ændring` (og `Ændring af gods` for kendt slags med ukendt felt) |

  Sæt: ingen linjer og `handling` null → `Samlet ændring`; `reverterer_id` sat → `Fortrydelse af en tidligere ændring`; `tekstpublicering` ikke tom → `Tekst publiceret` (`reversal` → `Publicering af tekst fortrudt`, `withdraw*` → `Tekst taget ned`); `antal_linjer` 14 med 10 givne → `flere = 4`.
  Drifttest: hver værdi i kolonnen `felt` i `felter`-listen i `private.historik_linjer_for` (læst af `schema.sql`) har et dansk navn i modulet; det samme har `dato`, `periode` og `tekst`, som grenene uden for listen giver.
- [ ] **Step 2: Se dem fejle. Step 3: Implementér** (feltnavne: faktatyper via `faktaTypeNavn`, i småt; kolonner i en `Record` i modulet; `true`/`false` → `ja`/`nej`). Ingen værdi afkortes eller gættes.
- [ ] **Step 4: Kør core-tests → grøn. Step 5: Commit** `feat(core): historikken som almindeligt dansk (#552)`

### Task 3: Skrivevejen: nøgle, tabt svar og brugerskift

**Files:**
- Create: `web/src/data/handling.ts`, `web/src/test/rpcSvar.ts`
- Modify: `web/src/data/redaktionWrite.ts` (`KRAEVER_GYLDIGT_KALD`, `submitChange`), `web/src/data/personKvalitetsark.ts` (`retOcrFelt`), `web/src/Redaktion.tsx:390-396`, `web/src/data/mediaUdrens.ts`, `web/src/data/personPurge.ts` (`executePurgeOprydning`)
- Test: `web/src/data/__tests__/handling.test.ts`, `redaktionWrite.test.ts` + `.gods`/`.steder`/`.narrativ`

**Interfaces — Produces:**

```ts
export const nyHandling: () => string;                                              // crypto.randomUUID()
export function medNoegle<B extends { setHeader(n: string, v: string): B }>(kald: B, noegle: string): B;
export async function hentMinHandling(noegle: string): Promise<{ saet: HistorikSaet[]; antal: number }>;
export class UafklaretFejl extends Error {}                                         // svaret kom aldrig, og intet blev fundet
export class GemtUdenSvarFejl extends Error {}                                    // ændringen er fundet, men svaret, kalderen skal bruge, er tabt
// submitChange(c, opts: { dryRun; role?; noegle?: string; erAktuel?: () => boolean })
//   → som i dag, plus noegle: string og svarTabt?: true på et direkte svar
```

Regler:
- `submitChange` laver selv en nøgle, når `noegle` mangler, sætter headeren på alle handlingens skrivekald (også `red_registrer_media_variant` og `red_bekraeft_media_upload`) og returnerer den. `retOcrFelt(input, noegle)` sender den også. `sourcePersona.ts` og `resumeMediaUpload` sender ingen (deres operationer har ingen handling); de får kvittering uden »Fortryd«.
- **Tabt svar** er: intet svar efter 30 s; eller en fejl **uden kode** (`!error.code`; supabase-js giver `code: ''`, ikke et manglende felt) med HTTP-status 0, 502, 503, 504 eller 520-599. `submitChange` læser derfor `status` fra svaret. En fejl med Postgres- eller PostgREST-kode er aldrig et tabt svar.
- Så kaldes `hentMinHandling`, som selv har en grænse på 10 s. **Modulet tæller pr. nøgle, hvor mange kald der allerede er bekræftet;** ændringen er kun gemt, når `antal` er større end det tal. Ellers kunne et tidligere delkald med samme nøgle få en tabt delskrivning til at ligne gemt.
  - Fundet, og arten bruger ikke svaret: returnér `{ dryRun: false, direkte: true, call, noegle, result: undefined, svarTabt: true }`. Listen `KLARER_SIG_UDEN_SVAR` er positiv: `redigerOplysning`, `retLaesefejl`, `sletOplysning`, `setKonklusion`, `setPrivat`, `setLevende`, `sletRelation`, `relation`, `setFamilieKonfidens`, `setFamilieOrdinal`, `sletFamilieLink`, `redigerStory`, `setStoryStatus`, `setStoryKilder`, `sletStory`, `saetEstate`, `placerSted`, `retSted`, `fjernSammeSom`, `fjernIkkeSammeSom`, `tilbagetraekFakta`, `fortryd`. En art, hvis kalder læser `result`, må ikke stå der; udvikleren kontrollerer hver kalder.
  - Fundet, men arten bruger svaret (fx `opretPerson`, `opretKilde`, `opretSted`, `sammeSom`, `placerGods`, alle upload-arter): `GemtUdenSvarFejl('Ændringen er gemt, men svaret gik tabt. Hent siden igen, før du fortsætter, så den ikke bliver lavet to gange.')`. For arter med flere trin (`uploadMedia`, `erstatMediaFil`, `udrensMedia`, `narrativRecord`, `fortrydNarrativPublicering`) slås der ikke op; de giver `UafklaretFejl`.
  - Ikke fundet, eller opslaget fejler: `UafklaretFejl('Vi fik intet svar, så vi ved ikke, om ændringen er gemt. Hent siden igen, og se efter, før du prøver igen.')`.
  - `sletPersonHelt` og `kvitterPersonPurgeFil` er uændrede: den rå fejl sendes videre til `purgeFejl`.
- **PT409 efter et uafklaret forsøg:** modulet husker nøglen for `art:subjektId`, når udfaldet er uafklaret. Kommer der bagefter `*_AENDRET_IMENS` for samme mål, slås den gamle nøgle op; findes sættet, er fejlen »Din forrige ændring blev gemt, selv om svaret gik tabt. Hent igen, og ret derfra.«
- **Brugerskift:** `erAktuel` spørges før hvert netværkstrin, også efter upload til lager og før hver RPC og hver `removeObjects`. Falsk → `Error('Du er logget ud. Ændringen er ikke gemt.')`. Arbejdsbordet giver `erAktuelRef.current` med; `executeUdrens` og `executePurgeOprydning` får samme valgfri `erAktuel`. Kendt rest: login skifter i en anden fane et øjeblik, før denne fane får besked, så vinduet bliver meget lille, men ikke nul.
- Slettende arter med ugyldigt id må ikke blive til et forslag: `sletOplysning`, `sletRelation`, `sletMediaRelationUdenEvidens`, `sletPerson`, `sletFamilieLink`, `sletStory`, `fjernMedia`, `fjernSammeSom`, `fjernIkkeSammeSom`, `fjernFeedPin`, `tilbagetraekFakta`, `fortryd` føjes til `KRAEVER_GYLDIGT_KALD`. `buildRpcCall` skal samtidig give `null` for et ugyldigt id ved `sletPerson` og `sletOplysning` (i dag sendes `NaN`; `redaktionWrite.ts:487-490` og `510-512`). e2e'ens `RELATION_SLETTET` afhænger af det gamle: ret e2e-data til positive, opdigtede id'er for de rækker, der slettes (900001-), i Task 10.

- [ ] **Step 1: `rpcSvar(svar)`** i testhjælperen: et løfte med `setHeader: vi.fn().mockReturnThis()` og `headere: Record<string,string>`. Produktionskoden er ikke tolerant: mangler `setHeader`, kaster den. Skift mocks af skrivekald til den overalt, hvor en test når den rigtige `submitChange` (omkring 45 filer mocker `supabase.rpc`; de berørte fejler højlydt på `setHeader`). Typetjek og hele web-suiten finder dem.
- [ ] **Step 2: Tests** (fejler først): `noegle_sendes_paa_alle_trin` (upload med to varianter: 4 RPC-kald, samme nøgle); `given_noegle_genbruges`; `intet_svar_men_gemt` (fake timers 30 s, opslag antal 1 → `svarTabt: true`); `netvaerksfejl_med_tom_kode` (præcis `{ message: 'TypeError: Failed to fetch', code: '' }`, status 0); `gateway_504_uden_kode`; `tabt_svar_paa_andet_kald_er_uafklaret` (kald 1 bekræftet, opslag antal 1 → `UafklaretFejl`); `opret_med_tabt_svar` → `GemtUdenSvarFejl`; `opslag_haenger` (10 s → `UafklaretFejl`); `intet_svar_og_intet_fundet` → `UafklaretFejl`; `opslag_fejler` → `UafklaretFejl`; `databasefejl_slaas_ikke_op` (fejl med `code` → uændret fejl, 0 opslag); `pt409_efter_uafklaret`; `brugerskift_midt_i_upload` (`erAktuel` bliver falsk under `performUpload` → 0 RPC-kald); `slet_uden_gyldigt_id_kaster` for alle tolv arter; `oevetilstand_sender_intet`.
- [ ] **Step 3: Implementér**, og tilføj `red_min_handling: web('mobilen følger i #781')` i `paritet.test.ts`. **Step 4: Kør → grøn. Step 5: Commit** `feat(web): hver gem-handling har en nøgle, og et tabt svar slås op (#552)`

### Task 4: Fælles fortrydelse og nyt historikpanel

**Files:**
- Create: `web/src/components/useFortryd.tsx`
- Omskriv: `web/src/data/historik.ts` (de gamle `fetchHistorik`, `HistPost` og `mapHistRow` bliver stående til Task 8, fordi kortredaktørens kvittering bruger dem), `web/src/components/HistorikPanel.tsx`
- Modify: `web/src/Redaktion.tsx` (`fortrydChangeSet` 1628-1677; panelerne 2407, 3880; nye steder nedenfor), `FamilieArkVisning.tsx`, `VaabenEjere.tsx`, `MediaDetaljeOverlay.tsx`, `SammenlignUdgaver.tsx` (Historik-afsnittet ~766), `kortredaktoer/StedPlacering.tsx` (panelet 479 og `fortryd`-proppen), `redaktionWrite.ts` (`fortrydFejlTekst`)
- Test: `useFortryd.test.tsx`, `HistorikPanel.test.tsx`, `historik.test.ts`, `Redaktion.historik.test.tsx` (ny)

**Interfaces:**
- Consumes: Task 1-3.
- Produces:

```ts
// historik.ts
export type HistorikType = 'person' | 'estate' | 'family' | 'organisation' | 'place' | 'source' | 'coat_of_arms' | 'media' | 'lineage' | 'slaegt';
export async function hentHistorik(type: HistorikType, id: string, foerId?: number | null): Promise<{ saet: HistorikSaet[]; naeste_foer_id: number | null }>;  // p_limit 50
// useFortryd.tsx
export type FortrydUdfald = 'ok' | 'konflikt' | 'fejl' | 'afbrudt';
export function useFortryd(udfoer: (s: HistorikSaet, force: boolean) => Promise<FortrydUdfald>): {
  fortryd: (s: HistorikSaet, valgt: { type: string; id: number } | null, force?: boolean) => Promise<FortrydUdfald>;  // spørger først, når skalVisePoster
  dialog: React.ReactNode;
};
// HistorikPanel: props { type: HistorikType; id: string; revision: number; travl?: boolean; dryRun?: boolean; fortryd: ReturnType<typeof useFortryd>['fortryd'] }
```

Regler:
- **Dialogen** (`useBekraeft`): titel »Fortryd ændringen?«; de første 10 poster direkte, resten under »Vis alle N«; knap »Fortryd«; ved mere end én post »Fortryd for N poster«. Tillæg efter `handling`: `red_samme_som`/`red_fjern_samme_som` »Synligheden af de andre poster i gruppen kan ændre sig.«; `red_publicer_personer`/`red_publicer_udgave` »N personer sættes tilbage til ikke-publiceret.« (N = person-poster i sættet); `red_flyt_barn` »Barnet flyttes tilbage til den familie, det kom fra.« (familien står ikke i `poster`).
- **Konflikt** i panelet: som i dag, med »Fortryd alligevel«.
- **Fejltekster:** ny `fortrydFejlTekst(e: { message: string; code?: string }): string` i `redaktionWrite.ts`, brugt af alle fortrydelser. Rækkefølge: »allerede fortrudt« → »Ændringen er allerede fortrudt.«; kendte koder via `oversaetFejl` (`PLACE_I_BRUG`, som også er 23503, `FORTRYD_AF_FORTRYDELSE` m.fl.); `23503` → »Ændringen kan ikke fortrydes herfra, fordi andet bygger på den.«; `P0001` uden kendt kode → »Ændringen kan ikke fortrydes herfra.« med den rå besked i fejlvinduets linjer.
- **Efter en fortrydelse** tæller arbejdsbordet en fælles `aendringsRevision` op, som gives som prop til `SammenlignUdgaver`, kvalitetsarket og `StedPlacering`; de henter deres egne data igen, når den ændres, og `rydSammenlignCache` kaldes. Desuden hentes den viste post: `genhentEfterFortryd(s: HistorikSaet)` i `Redaktion.tsx` kalder person-, gods-, familie-, medie-, linje- og stedindlæsningen for den **viste** post og `fetchRedaktionPersoner`, når sættet har person-poster. Findes den viste post ikke mere (fortrudt oprettelse), vælges listen med beskeden »Posten findes ikke længere: oprettelsen er fortrudt.« Åbne formularer med ugemt tekst følger de eksisterende regler (`forladSikkert`).
- **Tekstpublicering:** den nuværende vej (`fortrydNarrativPublicering`) beholdes med `event_id`, `source_record_ref` og `legacy_publication_ref` fra sættet. Er /redaktion forladt, mens kildeposten hentes, udføres fortrydelsen alligevel, i stedet for at bortfalde i det stille.
- **Panelet står på:** person, gods og majorat (`estate`), sted (`place`; `hist_for_subjekter` for godserne på stedet bortfalder, fordi `red_historik` selv dækker dem), familie (`family`), slægt/linje (`lineage`; »Generelt« → `slaegt`), våben (`coat_of_arms`), billede (`media`), og kildens publiceringer (`source`) under »Sammenlign udgaver«. Kun for `redaktion`. Hver række viser `historikTekst`, »aktør · tidspunkt«, og knap eller tekst fra `fortrydValg`; »Vis ældre« henter med `naeste_foer_id` og lægger til uden dubletter.
- `revision` tæller op efter hver direkte skrivning og genhenter uden at lukke panelet (i dag vises en ny ændring først efter genindlæsning). `red_person_narrative_publication_history` kaldes ikke mere fra web og fjernes fra `paritet.test.ts`, hvor `red_historik: web('mobilen følger i #781')` tilføjes.

- [ ] **Step 1: Tests** (fejler først): panelet viser linjer, »+ 4 ændringer mere«, »Fortrudt«, »Samlet ændring af 12 poster. …«, ingen id'er; `vis_aeldre` (2 sider, ingen dublet); `en_post_uden_dialog`; `flere_poster_dialog` (12 poster: 10 synlige, »Vis alle 12«, Annullér → 0 kald); `publicering_dialog_taeller`; `samme_person_dialog`; `konflikt_kraever_valg`; `fk_fejl_paa_dansk`; `fortrudt_oprettelse`; `sent_svar_for_forrige_post`; `panel_genhentes_efter_gem`; `publicering_fortrudt_opdaterer_sammenlign`; `allerede_fortrudt_paa_dansk`; panelet findes på hver af de otte steder og ikke for et medlem; `forladt_side_udfoerer_tekstfortrydelsen`.
- [ ] **Step 2: Implementér. Step 3: Kør hele web-suiten → grøn. Step 4: Commit** `feat(web): historik i almindeligt dansk på alle poster, med »Fortryd« (#552)`

### Task 5: »Fortryd« og »Se historik« i kvitteringen

**Files:** Modify `web/src/components/SkriveKvittering.tsx`, `web/src/Redaktion.tsx` (`visSvar`, `run`, `begyndSkrivning`, de øvrige `submitChange`-kald: 1182, 1682, 2736-2770, 3546), `web/src/data/storySave.ts`, `SammenlignUdgaver.tsx:369`, `KildepersonaKo.tsx`; Test `SkriveKvittering.test.tsx`, `Redaktion.kvitteringFortryd.test.tsx` (ny), `storySave.test.ts`

**Interfaces:**
- Consumes: `hentMinHandling`, `fortrydValg`, `useFortryd`.
- Produces: `Kvittering` udvides med `linjer?: string[]`, `post?: { entity: string; id: string }`, `saet?: HistorikSaet`, `fortrudt?: boolean`; `SkriveKvittering` får `onFortryd(saet)` og `onSeHistorik(post)`; `visSvar(change, res, opts?: { samlet?: boolean; linjer?: string[] })`; `run` og `StoryRun` får `noegle?: string` og `samlet?: boolean` i deres `options`.

Regler:
- Kvitteringen vises straks uden »Fortryd«. Opslaget kører bagefter; knappen kommer, når `antal === 1` og `fortrydValg(saet[0]).slags === 'fortryd'`. Ellers, og mens der ventes, »Se historik« (når posten har et panel).
- `samlet: true` slår opslaget fra. Det sættes af enhver handling med mere end ét skrivekald: historie med kilder (`saveStoryWithSources` giver det til første `run`), billedoplysninger med flere felter, dublet-fletning, upload. Kaldene deler nøgle.
- Hver kvittering har et løbenummer; `begyndSkrivning`, »Luk« og en fejl gør ældre opslag forældede.
- `post` fanges, når skrivningen begynder. »Se historik« går gennem `openRecord(post.entity, post.id)` (altså også vagten for ugemt tekst), ruller til panelet og sætter fokus på dets overskrift (`id="historik"`, `tabIndex={-1}`).
- OCR-rettelser (`Redaktion.tsx:816-832`) viser kvitteringen med samme opslag på deres nøgle.
- Efter fortrydelse: »Fortrudt: <tekst>«, ingen knap. Det gælder også, når panelet fortryder netop det sæt, kvitteringen viser. Konflikt: »Noget nyere rører det samme. Se historik.« uden tvang. Billedfil: »Erstat filen igen« står som tekst.
- `svarTabt`: teksten får »Svaret gik tabt undervejs, men ændringen er gemt.«

- [ ] **Step 1: Tests** (fejler først): `fortryd_kommer_efter_opslag`; `opslag_fejler_viser_se_historik` (og ingen fejl); `to_saet_ingen_fortryd`; `ingen_aendring_ingen_fortryd` (`antal_linjer: 0`, `handling: null`); `kvittering_foelger_posten`; `sent_opslag_kasseres`; `historie_i_to_kald`; `konflikt_henviser_til_historik` (0 kald med `p_force: true`); `oevetilstand_uden_opslag`; `medlem_uden_opslag`; `flere_poster_spoerger_ogsaa_her`; `panelet_fortryder_kvitteringens_saet`; knapperne kan nås med tastatur, og ændringen læses op (`role="status"`).
- [ ] **Step 2: Implementér. Step 3: Kør → grøn. Step 4: Commit** `feat(web): fortryd det, du lige har gemt, direkte i kvitteringen (#552)`

### Task 6: Redaktionens egne ejerforhold og ærlige løfter

**Files:** Modify `web/src/data/redaktionRead.ts:1073-1118`, `web/src/Redaktion.tsx` (`beskyttelse`, `spoergFjernRelation`, `linkRow`, alle `KAN_IKKE_FORTRYDES`), `FamilieArkVisning.tsx:101`, `SammenlignUdgaver.tsx:80,434,490,516`; Test `redaktionRead.test.ts`, `Redaktion.relationer.test.tsx`, `Redaktion.spoergFoerst.test.tsx`

**Interfaces — Produces:** `PersonRelation` får `oprindelse: 'bog' | 'redaktion' | 'ingen' | 'ukendt'` og `kildeTekst: string | null`; `fraBogen` og `kildeUkendt` fjernes.

- Oprindelsen hentes med `red_relation_oprindelse` i bidder på højst 500. Fejler en bid, eller mangler et id i svaret, er rækken `'ukendt'` (som i dag: »Kilden kunne ikke kontrolleres«, intet kryds). `KandidatSammenligning` og andre læsere af `fraBogen` følger med (typetjekket finder dem).
- `kildeTekst` hentes kun for `'redaktion'`: `assertion` (`target_type='relation'`) → `citation` med `source(titel,udgave)` og `side_trykt`, formateret med den funktion, oplysningskortene bruger til kilder. Mangler den, udelades »· kilde«.
- `'redaktion'`: chip »Tilføjet af redaktionen · <kilde, side>« og knappen »Træk tilbage«. Dialog: »Træk ejerforholdet tilbage?« med gods, rolle, periode og kilde; løfte fra `kanFortrydesTekst('red_slet_relation')`.
- `'bog'` og gods: linket »Se historik på godset« (`openRecord('estate', objektId)` + panelet). Under forklaringen for et gods tilføjes: »Er det en fejlagtig kopi, kan oprettelsen fortrydes i godsets historik.«
- `'ingen'`: som i dag. Ingen anden relation får en sletteknap; `henviser_til`, `fejlpost_af` og `gren_af` vises ikke her og må ikke.
- Alle »Kan endnu ikke fortrydes herfra.« erstattes af `kanFortrydesTekst(<handling>)`; konstanterne slettes. For `tilbagetraekFakta` er handlingen `red_tilbagetraek_fakta`, for billede `red_slet_relation` eller `red_slet_medierelation_uden_evidens`. Sletning af en historie giver `historieMedKilder`, når den har kilder.

> **Afløst 2026-12-22:** #784 er rettet, og parameteren `historieMedKilder` er fjernet. En slettet historie med kilder kan
> fortrydes.

- `red_relation_oprindelse: web('mobilen følger i #781')` tilføjes i `paritet.test.ts`.

- [ ] **Step 1: Tests:** de fire oprindelser; 501 relationer → 2 kald; fejl i bid 2 → kun dens rækker `'ukendt'`; `traek_tilbage_spoerger` (Annullér → 0 kald; bekræft → `red_slet_relation` med id'et); databasens `RELATION_BOGENS_UDSAGN` vises på dansk, og rækken bliver; `rg "endnu ikke fortrydes" web/src` giver intet.
- [ ] **Step 2: Implementér. Step 3: Kør → grøn. Step 4: Commit** `feat(web): redaktionens egne ejerforhold kan trækkes tilbage (#552)`

### Task 7: Besked, når en anden har ændret det samme

**Files:** Modify `web/src/data/redaktionWrite.ts` (`placerSted`, `saetEstate`), `kortredaktoer/StedDetalje.tsx`, `StedPlacering.tsx`, `kortRaekke.ts`, `GodsRedigering.tsx` (`NavnOgArt`); Test `redaktionWrite.steder.test.ts`, `redaktionWrite.gods.test.ts`, `StedPlacering.test.tsx`, `GodsRedigering.test.tsx`

**Interfaces — Produces:** `Change.forventet?: { lat: number | null; lon: number | null; sikkerhed: string | null; qid: string | null }` (placerSted) og `payload.forventet?: { navn: string; slags: string | null }` (saetEstate).

- Sted: alle fire null → kun `p_forventet_tom: true`; ellers `p_forventet_lat/lon/sikkerhed/qid` og ingen `p_forventet_tom`. Værdierne er stedets **egne** rå felter fra listen (`KortSted.lat/lon/koord_sikkerhed/wikidata_qid`), aldrig et lånt punkt.
- Gods: `p_forventet_navn` og `p_forventet_slags` sendes altid begge. Når navnet er givet, betyder tom eller null art »forventet uden art«; udelades arten for et gods, der har en, afvises gemmet fejlagtigt.
- Forventningen er de data, formularen sidst flettede med: for gods `useFletning`'s `start`, for sted den `KortSted`-række, `start` blev dannet af (`start` selv mangler QID og rå sikkerhed). Er et felt i konflikt, kan der ikke gemmes, før redaktøren har valgt; det gælder allerede. `placerGods` har ingen vagt i databasen og ændres ikke.
- `*_AENDRET_IMENS`: formularen bliver åben med det indtastede, fejlen står ved den (»Stedet er ændret af en anden, siden du åbnede det.«), og fletningen viser begge værdier. På et sted hentes listen allerede automatisk efter en placeringsfejl (`StedPlacering.tsx:247`); det bevares, og »Hent igen« vises kun, hvis den hentning fejler. På et gods henter »Hent igen« godset. Kommentaren øverst i `fletning.ts` om manglende versionsvagt rettes.

- [ ] **Step 1: Tests:** argumenterne for tomt, delvist og fuldt sted; gods med og uden slags; et lånt punkt giver `p_forventet_tom`; `anden_har_flyttet` (PT409 → felterne består, de nye data hentes, begge værdier vises, og nyt gem sender den nye forventning; for gods efter »Hent igen«); »Fjern punkt« og »Fjern Wikidata-ID« sender også forventningen.
- [ ] **Step 2: Implementér. Step 3: Kør → grøn; paritetstestens argumenttjek er grøn. Step 4: Commit** `feat(web): advar, når stedet eller godset er ændret af en anden (#552)`

### Task 8: Kortredaktøren bruger den fælles kvittering

**Files:** Modify `kortredaktoer/StedPlacering.tsx`, `FlytDialog.tsx`, `SammenlaegDialog.tsx`, `stedRedaktion.ts`; Delete `kortredaktoer/Kvittering.tsx`, `vaelgFortrydPost` og de gamle `fetchHistorik`, `HistPost`, `mapHistRow`; Test `StedPlacering.test.tsx`, `FlytDialog.test.tsx`, `SammenlaegDialog.test.tsx`, `stedRedaktion.test.ts`

- `StedPlacering` får `onSvar(change, res, { linjer })` i stedet for egen kvittering og kalder ikke længere historikken før og efter. Linjerne fra `efterLaes` vises i den fælles kvittering; »Vis ›X‹« bliver en valgfri handling dér (`Kvittering.vis?: { tekst: string; post: { entity: 'steder'; id: string } }`). Et almindeligt »Gemt.« afløses af kvitteringen.
- `post.entity = 'steder'`: »Se historik« vælger stedet i listen gennem `vaelgSted` og ruller til panelet.
- Fortrydelse fra kvitteringen: arbejdsbordet venter på og sætter den delte ref `stedSpaerre`, udfører fortrydelsen og tæller `aendringsRevision` op. `StedPlacering` henter listen igen ved ny revision og er låst, mens ref'en er sat (`skriver` bliver sand via en ny prop `laast`).
- `hist_for_subjekt` kaldes ikke mere fra web og bliver `mobil('mobilen skifter til red_historik i #781')` i `paritet.test.ts`.

- [ ] **Step 1: Tests:** flyt, sammenlæg og placér giver én kvittering med linjer og »Fortryd«; to faner gemmer samtidig (opslaget giver kun eget sæt) → rigtig knap; 0 kald til `hist_for_subjekt`; en fortrudt sammenlægning genviser det slettede sted. **Step 2: Implementér. Step 3: Kør → grøn. Step 4: Commit** `refactor(web): kortredaktøren bruger den fælles kvittering (#552)`

### Task 9: Øvetilstand er slået fra som standard

**Files:** Modify `web/src/Redaktion.tsx:397` (`useState(() => session.role !== 'redaktion')`; arbejdsbordet genskabes pr. bruger, `Redaktion.tsx:340`) og kontakten 1909-1911 (»Øvetilstand«, `aria-pressed`); Test: alle filer i `web/src/__tests__/Redaktion*.test.tsx`

- [ ] **Step 1: Find de tests, der stiltiende regner med øvetilstand:** skift standarden, kør suiten, og gå hvert fald igennem. En test om øvelse slår den til med ny hjælper `slaaOevetilstandTil()` i `web/src/test/`; en test, der klikker »Slå fra«, mister klikket. Ingen test må blive grøn ved at slette en påstand; rapporten har en liste over ændrede tests og hvorfor.
- [ ] **Step 2: Nye tests:** redaktør starter uden bånd, og første gem sendes; valget huskes ikke efter genindlæsning; et medlem starter som i dag; rolleskift ved nyt login giver den rigtige start.
- [ ] **Step 3: Kør → grøn. Step 4: Commit** `feat(web): redaktionen gemmer med det samme; øvetilstand vælges til (#552)`

### Task 10: Browsertest, paritet, dokumentation og PR

**Files:** Modify `web/e2e/fixtures.ts`, `web/e2e/redaktion-tillid.spec.ts`, `packages/core/src/__tests__/paritet.test.ts`, `docs/changelog.md`, `docs/decisions.md`, `docs/database-current-state.md` (§101: »Afgøres før PR 3« → afgjort), `docs/runbooks/2026-12-21-redaktion-etape1-ddl.md` (rækkefølgen ved tilbagerulning gælder nu)

- [ ] **Step 1: Paritet:** kontrollér, at listen er rigtig efter Task 3, 4, 6 og 8 (`hist_for_subjekter` bliver, `redaktionRead.ts:1829`).
- [ ] **Step 2: e2e:** mocken får svar for de tre læsefunktioner, registrerer `x-daa-handling` pr. skrivekald og kan svare på udvalgte skrivninger. Forløb: ret dødsår → kvittering → »Fortryd« → `red_fortryd_change_set` med netop sættets id; slet egen oplysning → spørg → Annullér (0 skrivekald); forlad med ugemt; »Træk tilbage« på eget ejerforhold; »Se historik« fra kvittering efter skift af person; PT409 på et sted. De gamle »Slå fra«-klik fjernes; øvetilstand får ét eget forløb.
- [ ] **Step 3: Dokumentation:** decisions får »Afgørelser i denne plan« 1-4; changelog i almindeligt dansk; #781 får en liste over, hvad mobilen mangler; #777 får noten fra afgørelse 5. `rg -n "PR 3" docs` gennemgås for det, der nu er sket.
- [ ] **Step 4: Hele porten:** `npm run build -w web`, testtypetjek, `npm run lint -w web -- --max-warnings 10`, `npm run test -w web`, `-w @daa/core`, `npm test` i `mobile`, og `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` i `web/`. Tallene skrives i PR'en.
- [ ] **Step 5: Commit** `docs(redaktion): PR 3 i etape 1, paritet og browsertest (#552)`

## Efter opgaverne (controlleren)

- Slutreview af hele grenen (fable, stående ja), derefter push og draft-PR `[MÅ MERGES] feat(web): fortryd, historik og gem med det samme i redaktionen (#552)` med »mobil: følger i issue #781«.
- **Prøve på PR'ens testudgave mod den rigtige database, af projektejeren, før merge:** ret én oplysning, find den i historikken, og fortryd den; det beviser, at `x-daa-handling` når frem gennem prods gateway. PT409 gennem gatewayen kan kun ses ved, at to faner retter samme gods; det er en rigtig skrivning og gøres kun af projektejeren.
- Tilbagerulning: forrige webudgave gendannes i Vercel. Databasen røres ikke. Fra merge må `fortryd-ddl` kun køres, når web er rullet tilbage.

## Ikke med

- De gamle navne i `change_event` (#783) og den manglende fortrydelse af historier med kilder (#784, databasefejl; her kun en forståelig besked).
- Mobil (#781), `red_slet_sted` (#777), formular til embeder og ejerliste (etape 3-4), deadlock ved to redaktører (#397 R37B-6).
- Fri rolle skrevet på mobil vises som »tekst ændret«; det er databasens GDPR-regel og ændres ikke.
