# Henvisnings- og fejlposter (#541, rest) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bogens henvisningsposter og redaktionens fejlposter markeres som data (to relationsroller med kilde), og personsiden, stamtræet og mobilen viser hvert faktum én gang, uden at nogen af bogens oplysninger forsvinder.

**Architecture:** En navngiven DB-blok (`henvisningsposter`) giver to roller, en invariant-trigger og writeren `red_marker_post` (relation + påstand + citation + konklusion). Web og mobil henter rollerne i ét filtreret `relation`-opslag og giver dem til `@daa/core`, hvor `editionFacts.ts` folder markerede og oversigts-rækker ind under hovedopslaget, og `kunIAeldre.ts` giver træmærket og personsidelinjerne for ukoblede fejlposter.

**Tech Stack:** PostgreSQL/Supabase (plpgsql, RLS), TypeScript (`packages/core` vitest), React/Vite (`web`, vitest + Playwright), React Native/Expo (`mobile`, jest).

**Spec:** `docs/superpowers/specs/2026-12-01-henvisningsposter-design.md` (godkendt 2026-12-01). Forgænger: `docs/superpowers/specs/2026-11-30-samme-person-to-gange-design.md` (#545).

## Global Constraints

- Roller (præcis disse strenge): `henviser_til`, `fejlpost_af`. Subjekt og objekt er `person` med **rå** række-id'er.
- Writer: `public.red_marker_post(p_fra bigint, p_til bigint, p_rolle text, p_source_id bigint, p_citat text) RETURNS bigint`, SECURITY DEFINER, `search_path=public`, rolle-gate `redaktion`, fortryd/slet-låsen delt (`pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0))`), GRANT EXECUTE kun til `authenticated`.
- Kilde: `henviser_til` kræver `p_source_id` = udgaven, hvor begge rækker har koordinat, og ikke-tomt `p_citat` (postens ordlyd), citation-kvalitet `primær`. `fejlpost_af` kræver `p_source_id IS NULL` og ikke-tomt `p_citat` (begrundelse), kvalitet `sekundær`. Konklusion `afklaret`, `blaastemplet_af = 'Redaktør (henvisningsposter)'`, `blaastemplet_naar = current_date`. Påstand `vaerdi_tekst` = rollen, `uforanderlig = true`.
- Træmærke: `Formentlig fejl i ${label}` (label = `Udgave.label`, fx »DAA 1939«), rød konfidens-stil, **erstatter** »Kun i …« overalt, hvor `kunIAeldreTekst` bruges.
- **Postens sted** (projektejeren 2026-12-01; i 1939 er linje-nr ikke entydigt): har koordinaten en trykt side → `s. ${side}` og frasen `på s. ${side}`; ellers postnummeret `${linje}-${nr_label ?? nr}` og frasen `som ${linje}-${nr}`. Fx 1939 `på s. 76`, 2018-20 `som III-104`.
- Tooltip/personsidelinje for fejlposten X: `${label} nævner ${pron} to gange: født ${årX} (${stedX}) og født ${årY} (${stedY}). Redaktionen vurderer, at den første er en fejl.` Mangler et fødselsår, udelades `født ${år} ` for den post: `(${sted})`. Eksempel: `DAA 1939 nævner hende to gange: født 1743 (s. 57) og født 1745 (s. 58). Redaktionen vurderer, at den første er en fejl.`
- Spejllinje på Y: `${label} nævner også ${pron} ${frase(X)}${årX ? ` (født ${årX})` : ''}; redaktionen vurderer, at den post er en fejl.` (link til X). Eksempel: `DAA 1939 nævner også hende på s. 57 (født 1743); redaktionen vurderer, at den post er en fejl.`
- Dæmpet note (udækket faktum fra markeret række): `${label} nævner ${pron} også ${frase}: ${vaerdi}` og ved `fejlpost_af` tilføjet ` (formentlig fejl i bogen)`. Eksempler: `DAA 2018-20 nævner ham også som III-104: Detlef lensgreve de Reventlou`, `DAA 1939 nævner hende også på s. 76: 1750 (formentlig fejl i bogen)`.
- `${pron}`: `ham` når `koen === 'mand'`, `hende` når `koen === 'kvinde'`, ellers `personen`.
- Fødselsår: første 3-4-cifrede år i personens viste fødsel i modellen (`visning_foedt`); intet år → udeladt.
- `valgt == null`, H1, leveår, statuslinje og `relativeDatoer` er uændrede.
- Eksempler i tests og kommentarer er opdigtede (ingen virkelige datoer eller navne fra prod).
- Commits: Conventional Commits med dansk beskrivelse, ingen Claude-attribution. Push/merge/prod er gated.

## Review Focus

1. **Samme_som fjernes efter en `henviser_til`** (X og Y i forskellige komponenter): læseren skal ignorere en `henviser_til` på tværs af komponenter (intet mærke, ingen foldning) og vise alt som i dag. Test i Task 3 og Task 4.
2. **Personsletning af X eller Y** med en markering: purge skal fjerne relationen og dens evidens uden FK-fejl. Test i Task 1.
3. **Fortryd af markeringens change_set** fjerner relation, påstand, citation og konklusion. Test i Task 1.
4. **En markeret række, hvis faktum er omstridt eller redaktørfaktum** (`art !== 'egen'`): må aldrig forsvinde; vises som i dag (normal linje). Test i Task 3.
5. **Levende person i en markering** (findes ikke i prod nu): læseren må ikke vise en skjult X's koordinat/navn i Y's spejllinje; markeringer hvor den ene ende ikke er i modellen ignoreres. Test i Task 4.

---

### Task 1: DB-blok `henvisningsposter` (roller, trigger, writer)

**Files:**
- Modify: `schema.sql` (vocab-rækker ved de øvrige `('rolle', …)`, ~linje 6608; trigger + writer efter `red_hoerer_under`, ~linje 7160)
- Modify: `db-migrations.sql` (ny blok sidst: `-- BEGIN henvisningsposter` … `-- END henvisningsposter`; `to_regprocedure('public.red_marker_post(bigint,bigint,text,bigint,text)')` i `$public_red_revoke$`-blokken, ~linje 18864)
- Modify: `db-rls.sql` (allow-listen, ~linje 745)
- Modify: `db-verify.sql` (forventet authenticated-liste ~linje 3118 + ny enhed `henvisningsposter` sidst)
- Create: `tests/sql/test-henvisningsposter.sql` (slutter med `\echo 'OK test-henvisningsposter'`)
- Create: `tests/sql/test-henvisningsposter-upgrade.sh` (efter mønstret i `tests/sql/test-godser-fase2-upgrade.sh`; base = prods commit `f94047bf`)
- Modify: `.github/workflows/ci.yml` (to trin ved siden af »Godsernes oprydning fase 2« og upgrade-trinnene; trinnet for `test-publiceringsgate-opslag-upgrade.sh` fjernes, fordi den kræver sin blok sidst i filen, linje 28)
- Modify: `tests/ikke-i-ci.txt` (pensionér `tests/sql/test-publiceringsgate-opslag-upgrade.sh` med grund, som fase 2 blev pensioneret)

**Interfaces:**
- Produces: rollerne `henviser_til`/`fejlpost_af` i `relation` med evidens; `red_marker_post(...)`; triggerfunktion `private.relation_postmarkering_guard()` på `public.relation` (BEFORE INSERT OR UPDATE, kun når `NEW.rolle IN ('henviser_til','fejlpost_af')`).

- [ ] **Step 1: Skriv den fejlende SQL-test** `tests/sql/test-henvisningsposter.sql` med opdigtet fixtur (to udgaver, fire personer: A og B i samme samme_som-komponent med placement i udgave 1; C og D ukoblede med koordinat i udgave 3; E med koordinat i udgave 1 i anden komponent). Som redaktør (fixtures/kalder-matrix-mønstret, jf. `jwt.claim.sub`):
  - `red_marker_post(A, B, 'henviser_til', 1, 'X, se IV.')` → relation + 1 påstand (`vaerdi_tekst='henviser_til'`) + 1 citation (`source_id=1`, `kvalitet='primær'`) + 1 konklusion (`afklaret`), ét change_set.
  - `red_marker_post(C, D, 'fejlpost_af', NULL, 'Kun én post i nyere udgave')` → citation med `source_id IS NULL`, `kvalitet='sekundær'`.
  - Afvisninger (forventet SQLSTATE og kode i beskeden): `henviser_til` uden kilde → `POSTMARKERING_KILDE`; `fejlpost_af` med kilde → `POSTMARKERING_KILDE`; tom citat → `POSTMARKERING_KILDE`; forkert udgave → `POSTMARKERING_KOORDINAT`; A → E med `henviser_til` (anden komponent) → `POSTMARKERING_KOMPONENT`; anden udgående fra A → `POSTMARKERING_DUBLET`; B → (noget) når A → B findes (kæde) og X → A når A har udgående → `POSTMARKERING_KAEDE`; ikke-person / X = Y → `POSTMARKERING_ROLLE`; anon/ikke-redaktør → `Kun redaktion`.
  - Direkte `INSERT INTO relation(... 'fejlpost_af' ...)` uden for writeren rammer samme trigger-regler.
  - `red_fortryd_change_set(<A→B-sættet>)` → relation, påstand, citation og konklusion er væk (Review Focus 3).
  - Personsletning af C (samme vej som `tests/sql/test-person-purge.sh` bruger) → relationen C→D og dens evidens er væk, ingen FK-fejl (Review Focus 2).
  - **Læsning som gæst** (`fixtures/kalder-matrix.sql`, ikke `SET ROLE anon` alene — memory: redaktør-uid arves): `SELECT count(*) FROM relation WHERE rolle IN ('henviser_til','fejlpost_af')` = 2 som gæst; sæt D `levende=true` → C→D er usynlig for gæsten (alle tests i web/mobil mocker Supabase, så dette er det eneste bevis for, at klienten kan se rækkerne).
- [ ] **Step 2: Kør og se den fejle** — `createdb hp_t && psql -d hp_t -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql && psql -X -v ON_ERROR_STOP=1 -d hp_t -f tests/sql/test-henvisningsposter.sql` → FAIL (`red_marker_post` findes ikke).
- [ ] **Step 3: Implementér** i `schema.sql` og som identisk endelig krop i blokken i `db-migrations.sql`: vocab-rækker (`('rolle','henviser_til','henviser til')`, `('rolle','fejlpost_af','fejlpost af')`, `ON CONFLICT DO NOTHING`), triggerfunktionen (koordinatkravet via `public.public_person_source_coordinates()` filtreret på de to rækker; komponentkravet via samme_som-rekursion med afklaret konklusion som `private.overview_mention_narratives`), triggeren og `red_marker_post` efter `red_hoerer_under`'s mønster (begin_change_set → relation → assertion → conclusion → citation). REVOKE ALL fra PUBLIC/anon/authenticated/service_role, GRANT EXECUTE TO authenticated. De tre lister + verify-enheden (`OK: henvisningsposter — …`; RØD hvis writer, trigger eller vocab mangler).
- [ ] **Step 4: Kør testen grøn** — samme kommando → sidste linje `OK test-henvisningsposter`.
- [ ] **Step 5: Upgrade-test** `tests/sql/test-henvisningsposter-upgrade.sh <db> f94047bf`: frisk reference vs. prod-formet base (`git show f94047bf:…`) + blokken alene i én `psql -1`; kataloget efter = frisk; præcis én ny funktionsret (`red_marker_post(...):authenticated`), én ny trigger, +2 vocab; blokken to gange ændrer intet; hele `db-rls.sql` oveni ændrer intet; verify-enheden rød før, grøn efter. Kør: `PGUSER=postgres bash tests/sql/test-henvisningsposter-upgrade.sh hp_up f94047bf` → exit 0.
- [ ] **Step 6: Hele CI-PG-stien lokalt** (memory: tre lister) — bootstrap→schema→rls→migrations×2→rls→`tests/sql/run-db-verify-disposable.sql`, og schema→migrations×2→rls → begge exit 0, ingen `EVIDENCE_PUBLIC_RED_ACL_UNCLASSIFIED`, ingen `review37 c1 S9`.
- [ ] **Step 7: Commit**
```bash
git add schema.sql db-migrations.sql db-rls.sql db-verify.sql tests/sql/test-henvisningsposter.sql tests/sql/test-henvisningsposter-upgrade.sh .github/workflows/ci.yml tests/ikke-i-ci.txt
git commit -m "feat(db): henvisnings- og fejlposter som relationsroller med kilde (#541)"
```

### Task 2: Core — markeringer og koordinat-etiketter i modellen

**Files:**
- Modify: `packages/core/src/types.ts` (Model-felter)
- Modify: `packages/core/src/udgaver.ts` (`byggUdgaveModel`)
- Create: `packages/core/src/postMarkeringer.ts`
- Modify: `packages/core/src/index.ts` (eksport)
- Test: `packages/core/src/__tests__/postMarkeringer.test.ts`, `packages/core/src/__tests__/udgaver.test.ts`

**Interfaces:**
- Produces:
  - `export type PostMarkering = { fra: string; til: string; rolle: 'henviser_til' | 'fejlpost_af' }`
  - `export type RawPostMarkering = { subjekt_id: number | string; objekt_id: number | string; rolle: string | null }`
  - `export function byggPostMarkeringer(rows: RawPostMarkering[]): PostMarkering[]` — kun de to roller, id'er som strenge (aldrig via `Number`), dubletter fjernet.
  - `export type Koordinat = { sourceId: string; nr: string | null; side: string | null; provenance: 'placement' | 'legacy_external_id' | null }` (`nr` = `${linje}-${nr_label ?? nr}` eller null; `side` = `trykt_side` eller null)
  - `export function postSted(k: Koordinat): string | null` → `s. ${side}` ellers `nr`; `export function postFrase(k: Koordinat): string | null` → `på s. ${side}` ellers `som ${nr}`.
  - `byggUdgaveModel(...)` returnerer desuden `koordinatForPersonRaekke: Record<string, Koordinat>` (samme første-række-regel som `udgaveForPersonRaekke`).
  - `Model.postMarkeringer?: PostMarkering[]`, `Model.koordinatForPersonRaekke?: Record<string, Koordinat>`.

- [ ] **Step 1: Fejlende tests** — `byggPostMarkeringer([{subjekt_id: 1, objekt_id: 2, rolle: 'henviser_til'}, {subjekt_id: 3, objekt_id: 4, rolle: 'samme_som'}, {subjekt_id: '9007199254740993', objekt_id: 5, rolle: 'fejlpost_af'}])` → `[{fra:'1',til:'2',rolle:'henviser_til'},{fra:'9007199254740993',til:'5',rolle:'fejlpost_af'}]`; `byggUdgaveModel` med extIds `{person_id: 7, source_id: 3, linje: 'IV', nr: 1, nr_label: '1', provenance: 'placement'}` og `{person_id: 8, source_id: 3, linje: '1939', nr: 94, nr_label: null, provenance: 'legacy_external_id', trykt_side: '15'}` og `{person_id: 9, source_id: 1, linje: 'III', nr: 104, nr_label: '104', provenance: 'placement', trykt_side: null}` → `koordinatForPersonRaekke['7'] = {sourceId:'3', nr:'IV-1', side:null, provenance:'placement'}`; `postFrase(['8']) === 'på s. 15'`, `postSted(['8']) === 's. 15'`; `postFrase(['9']) === 'som III-104'`.
- [ ] **Step 2: Kør** `npm run test -w @daa/core -- postMarkeringer udgaver` → FAIL.
- [ ] **Step 3: Implementér** som Interfaces.
- [ ] **Step 4: Kør** samme + `npm run typecheck -w @daa/core` → PASS.
- [ ] **Step 5: Commit** `feat(core): postmarkeringer og koordinat-etiketter i modellen (#541)`.

### Task 3: Core — fold markerede og oversigts-rækker i udgavevisningen

**Files:**
- Modify: `packages/core/src/editionFacts.ts` (`UdgaveFaktaInput`, `UdgaveFaktaLinje`, `FaktumVisning`, `udenDaekkedeOmtaler`, `linjerFor`, `puljer`, `byggUdgaveFakta`)
- Modify: `docs/decisions.md` (ny BESLUTTET-post øverst, efter #541-posten fra 2026-11-30: undtagelsen fra trin 6e §5.2/§5.3, de to roller som kontrolleret vokabular, og rodårsags-noten: næste import skriver `henviser_til`/`samme_som` ved »se IV«/»se nr. N«/»(se S. N)«; henvis til #424)
- Test: `packages/core/src/__tests__/editionFacts.test.ts` (ny `describe('byggUdgaveFakta: henvisnings- og fejlposter (#541 rest)')`)

**Interfaces:**
- Consumes: `PostMarkering`, `Koordinat` (Task 2).
- Produces:
  - `UdgaveFaktaInput.postMarkeringer?: PostMarkering[]`, `UdgaveFaktaInput.koordinatForPersonRaekke?: Record<string, Koordinat>`, `UdgaveFaktaInput.koen?: string | null`.
  - `export type OgsaaSom = { udgave: Udgave; frase: string; vaerdi: string; fejl: boolean }` (`frase` = `postFrase` for X; mangler koordinaten → `'et andet sted'`)
  - `UdgaveFaktaLinje.ogsaaSom?: OgsaaSom[]` (dæmpede noter under en linje) og `UdgaveFaktaLinje.daempet?: OgsaaSom` (hele linjen er en dæmpet note, når hovedopslaget mangler typen; `vaerdi` = notens værdi).
  - `export function ogsaaSomTekst(o: OgsaaSom, koen: string | null | undefined): string` (copy fra Global Constraints).

Regler (spec »Visning«):
- Markeret række X i udgave U: `postMarkeringer` har `{fra: X, til: Y}`, og både X og Y er blandt `input.rows`' person-id'er med `udgaveForPersonRaekke = U`. En `henviser_til`/`fejlpost_af`, hvor Y ikke er blandt rækkerne, ignoreres (Review Focus 1).
- Oversigt-række X i U: `koordinatForPersonRaekke[X].provenance === 'legacy_external_id'`, og præcis én af personens rækker i U har `provenance === 'placement'`. Oversigt- og markerede rækker tælles ikke som »egen post« i `udenDaekkedeOmtaler`; oversigt-rækker behandles derefter som #545's omtaler (uændret dækningsregel).
- Markerede rækkers fakta: dækket af et faktum på Y (`daekker`, eller for datotyper med manglende `dato.min` på en af siderne: `faktaVaerdierEns` på viste tekst, begge `klar`) → fjernes. Udækket og `art === 'egen'` → `markeret`, indgår ikke i `puljer` og ikke som almindelig linje; hægtes i `linjerFor` på første linje af samme type (`ogsaaSom`), ellers som `daempet` linje. `art !== 'egen'` → almindelig linje som i dag (Review Focus 4).
- Kun når `valgt != null`.

- [ ] **Step 1: Fejlende tests** (opdigtede id'er 600-605, udgave '1' og '3'):
  - `henvisningspost med navn i anden form → én navnelinje + ogsaaSom` : rækker Y=600 navn »Anna af Lund«, X=601 navn »Anna komtesse af Lund«; `postMarkeringer: [{fra:'601',til:'600',rolle:'henviser_til'}]`, begge koordinat i '1' (X: `nr 'III-9'`, ingen side) → `linje(v,'navn').map(l=>l.vaerdi)` = `['Anna af Lund']`, og dens `ogsaaSom` = `[{udgave: D18, frase: 'som III-9', vaerdi: 'Anna komtesse af Lund', fejl: false}]`.
  - `fejlpost med anden fødsel og samme død` : Y fødsel `1. dec. 1760` (min 1760-12-01), død `4 april 1837`; X fødsel `1750` (min null), død `4 April 1837` (min null); `fejlpost_af` → én fødselslinje (`1. dec. 1760`) med `ogsaaSom[0].vaerdi === '1750'` og `fejl === true`; én dødslinje uden `ogsaaSom`.
  - `markeret værdi indgår ikke i anden udgaves note` : samme fejlpost i '3' og en 2018-20-række med fødsel `1. dec. 1760`; `byggUdgaveFakta(..., '1')` → fødselslinjens noter `[{art:'enig', udgave: D39}]`, `kunI` tom.
  - `hovedopslaget mangler typen → daempet linje` : X har `titel` »kammerjunker«, Y ingen titel → en linje med `daempet.vaerdi === 'kammerjunker'`.
  - `omstridt faktum på markeret række vises som i dag` → almindelig linje.
  - `oversigt (legacy) + én placement → som #545` og `to placements uden markering → uændret (to linjer)`.
  - `henviser_til til række uden for personens rækker → ignoreres`.
  - `valgt == null → uændret`.
  - `ogsaaSomTekst` : `({udgave: D39, frase: 'på s. 76', vaerdi: '1750', fejl: true}, 'kvinde')` → `'DAA 1939 nævner hende også på s. 76: 1750 (formentlig fejl i bogen)'`; `({udgave: D18, frase: 'som III-9', vaerdi: 'X', fejl: false}, 'mand')` → `'DAA 2018-20 nævner ham også som III-9: X'`.
  - V1-invarianten fra #545 udvides: hvert faktum fra en markeret række er enten dækket (oraklet bygges af input-rækkerne) eller står i en `ogsaaSom`/`daempet`.
- [ ] **Step 2: Kør** `npm run test -w @daa/core -- editionFacts` → nye tests FAIL, gamle PASS.
- [ ] **Step 3: Implementér** reglerne ovenfor; `offentlig()` bevarer `ogsaaSom`/`daempet`.
- [ ] **Step 4: Kør** `npm run test -w @daa/core && npm run typecheck -w @daa/core` → alle PASS (også #537/#541-describe'erne og Conrad-fixturen).
- [ ] **Step 5: Kør reglen på de rigtige rækker (kun læsning, før prod-skrivning).** Et lille node-script i `tools/maal-541b/` (mønster: `tools/maal-6e1`) henter som anon `public_person_facts` og koordinaterne for klyngerne om 178, 255, 342, 1035 (»Efterslægt«-henvisningen) og de 12 oversigtsrækker, lægger de seks markeringer ind i hukommelsen og kører `byggUdgaveFakta` med og uden dem for hver udgave. Output: en før/efter-tabel (person, udgave, faktatype, linjer før → linjer efter, `ogsaaSom`/`daempet`), som vises til projektejeren. Tjek især #521-navne med flere påstande, `fødenavn`/`forældrefamilie` på henvisningsposten, datoer uden struktur, og at en `daempet` linje aldrig genopliver en type, der er skjult andetsteds (`FAKTA_UDELADT`). Reglen rettes, hvis tabellen viser noget, testene ikke fangede.
- [ ] **Step 6: Skriv decisions-posten** (se Files) og commit:
```bash
git add packages/core/src/editionFacts.ts packages/core/src/__tests__/editionFacts.test.ts docs/decisions.md
git commit -m "feat(core): henvisnings- og fejlposter foldes under hovedopslaget (#541)"
```

### Task 4: Core — træmærke og personsidelinjer for ukoblede fejlposter

**Files:**
- Modify: `packages/core/src/kunIAeldre.ts`
- Test: `packages/core/src/__tests__/kunIAeldre.test.ts`

**Interfaces:**
- Consumes: `Model.postMarkeringer`, `Model.koordinatForPersonRaekke`, `Model.canonicalIdById`, `Model.udgaver`, `Model.byId` (Task 2).
- Produces:
  - `KunIAeldreTekst` får `fejl?: boolean` og `rigtigId?: string` (kanonisk Y). Ved `fejl: true`: `maerke = 'Formentlig fejl i ${label}'`, `forklaring` = tooltip-teksten, `linje` = samme tekst, `kunISourceIds = [udgavens sourceId]`.
  - `kunIAeldreTekst(model, personId)` returnerer fejl-varianten **før** »Kun i …«, når der findes en `fejlpost_af` med `canonical(fra) === personId` og `canonical(til) !== personId`.
  - `export function fejlpostSpejl(model: Model, personId: string): { tekst: string; fejlId: string }[]` — for hver `fejlpost_af` med `canonical(til) === personId` og `canonical(fra) !== personId`.

- [ ] **Step 1: Fejlende tests** (opdigtet model med to søskende 700 og 701, udgave '3' label `DAA 1939`, koordinater med side `'57'`/`'58'`, `koen: 'kvinde'`, viste fødsler `'3. maj 1743'`/`'9. juni 1745'`):
  - `kunIAeldreTekst(model,'700')` → `{maerke: 'Formentlig fejl i DAA 1939', fejl: true, rigtigId: '701', forklaring: 'DAA 1939 nævner hende to gange: født 1743 (s. 57) og født 1745 (s. 58). Redaktionen vurderer, at den første er en fejl.'}`.
  - Uden fødsel på 700 → `forklaring` starter `'DAA 1939 nævner hende to gange: (s. 57) og født 1745 (s. 58).'`.
  - `fejlpostSpejl(model,'701')` → `[{tekst: 'DAA 1939 nævner også hende på s. 57 (født 1743); redaktionen vurderer, at den post er en fejl.', fejlId: '700'}]`.
  - Samme markering, men 700 og 701 samme kanoniske id → begge `null`/`[]`.
  - `henviser_til` → aldrig fejl-variant.
  - Markering hvor 700 ikke findes i `model.byId` (skjult/levende) → `fejlpostSpejl(model,'701')` = `[]` (Review Focus 5).
- [ ] **Step 2: Kør** `npm run test -w @daa/core -- kunIAeldre` → FAIL.
- [ ] **Step 3: Implementér.**
- [ ] **Step 4: Kør** `npm run test -w @daa/core && npm run typecheck -w @daa/core` → PASS.
- [ ] **Step 5: Commit** `feat(core): træmærke »Formentlig fejl i …« og spejllinje for fejlposter (#541)`.

### Task 5: Web — hent markeringer, vis noter, mærke og linjer

**Files:**
- Modify: `web/src/data/model.ts` (ét ekstra opslag i `Promise.all` ved `sameAsEdges`: `getAll(() => supabase.from('relation').select('subjekt_id,objekt_id,rolle').eq('subjekt_type','person').eq('objekt_type','person').in('rolle',['henviser_til','fejlpost_af']).order('id'))`, `.catch` → `[]` med `console.warn`; `postMarkeringer: byggPostMarkeringer(...)` i modellen)
- Modify: `web/src/data/public.ts:456` (faktaInput får `postMarkeringer`, `koordinatForPersonRaekke`, `koen`) og udvid `udgaveKontekst`-typen tilsvarende
- Modify: `web/src/components/personVisning.tsx` og den komponent, der renderer faktalinjer (find via `bogensNavn`-renderingen): `ogsaaSom` som dæmpede linjer under linjen, `daempet` som dæmpet linje, tekst via `ogsaaSomTekst`
- Modify: `web/src/components/PersonSide.tsx` (under statuslinjen: fejl-variantens `linje` med link til `rigtigId`; `fejlpostSpejl` med link til `fejlId`)
- Modify: `web/src/components/FokusTrae.tsx:83-90` (`kunI.fejl` → `etiketStil` i `T.danger` som `rel.konf`, ellers `T.goldInk`)
- Test: `web/src/components/__tests__/FokusTrae.test.tsx`, `web/src/components/__tests__/PersonSide.test.tsx`, `web/src/data/__tests__/model.test.ts` (eller nærmeste eksisterende modeltest)

**Interfaces:**
- Consumes: Task 2-4's eksporter.

- [ ] **Step 1: Fejlende tests:** FokusTrae viser `Formentlig fejl i DAA 1939` med danger-farve for et fejlpost-barn og ikke »Kun i …«; PersonSide viser fejl-linjen med link til `/person/<rigtigId>` og spejllinjen; faktalisten viser `DAA 1939 nævner hende også på s. 76: 1750 (formentlig fejl i bogen)` dæmpet; modelindlæsning tåler fejl i markeringsopslaget (tom liste, warn).
- [ ] **Step 2: Kør** `npm run test -w web -- FokusTrae PersonSide` → FAIL.
- [ ] **Step 3: Implementér.**
- [ ] **Step 4: Kør** `npm run test -w web && npm run build -w web && npm run lint -w web -- --max-warnings 10 && npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` → PASS (kør enkeltfiler alene, hvis hele suiten giver timeouts under høj load).
- [ ] **Step 5: e2e lokalt** `cd web && PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` → samme resultat som på main (skriv det i PR'en).
- [ ] **Step 6: Commit** `feat(web): henvisnings- og fejlposter på personside og i stamtræ (#541)`.

### Task 6: Mobil — samme visning

**Files:**
- Modify: `mobile/src/data/load.ts` (samme filtrerede opslag som web; `postMarkeringer` i modellen)
- Modify: `mobile/src/data/udgaveLag.ts` (`UdgaveLag` får `koordinatForPersonRaekke`)
- Modify: `mobile/src/data/personFakta.ts:61-81` (input-felterne som web)
- Modify: `mobile/src/app/person/[id].tsx` (fejl-linje/spejllinje under statuslinjen; `ogsaaSom`/`daempet`; børnelistens `barnKunI` rød ved `fejl`)
- Modify: `mobile/src/app/(tabs)/tree.tsx:157` (`SiblingCard` får `kunIFejl` og viser mærket i danger-farve)
- Test: `mobile/src/**/__tests__/` ved siden af de eksisterende person-/træ-tests

- [ ] **Step 1: Fejlende jest-tests** svarende til Task 5 Step 1.
- [ ] **Step 2: Kør** `npm test -w mobile -- person tree` → FAIL.
- [ ] **Step 3: Implementér.**
- [ ] **Step 4: Kør** `npm test -w mobile && npm --workspace mobile exec -- tsc --noEmit && npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` → PASS; `npm run test -w @daa/core -- paritet` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): henvisnings- og fejlposter som på web (#541)`.

### Task 7: Prod-runbook (måling, prøve, skrivning)

**Files:**
- Create: `docs/runbooks/2026-12-01-henvisningsposter.sql` (tre markerede afsnit: MÅL, PRØVE, SKRIV; kører som redaktør via `set_config('request.jwt.claim.sub', …)` som #542)
- Create: `docs/runbooks/2026-12-01-henvisningsposter.md` (rækkefølge, fortryd, prod-tjek)

**Interfaces:**
- Consumes: `red_marker_post`, `red_samme_som` i prod (Task 1's blok deployet).

Indhold:
- **MÅL** (kun antal/id'er, ingen tekst): (a) de seks par og 58→137 findes, alle afdøde, koordinater som i specens tabel; (b) oversigt-accept: rækker med `legacy_external_id`-koordinat og præcis én placement-række i samme komponent+udgave = mængden fra `private.overview_mention_narratives` **begrænset til rækker med koordinat** (12 id'er, sammenlignet som mængde); afvigelse → STOP.
- **PRØVE**: `red_samme_som(58, 137)` + seks `red_marker_post` (henvisninger med `p_source_id` = udgaven og `p_citat` = postens ordlyd hentet fra `narrative.tekst`; fejlposter med `p_source_id NULL` og begrundelsen »DAA 2018-20 kender kun den rigtige post; projektejeren 2026-12-01«), tæl change_sets/hændelser, slut med `RAISE EXCEPTION 'PRØVE OK …'`.
- **SKRIV**: som PRØVE med COMMIT; rapport = én jsonb med change_set-id'er (fortryd: `red_fortryd_change_set(<id>)` pr. sæt).

- [ ] **Step 1:** Skriv runbooken; MÅL og PRØVE køres mod en lokal frisk base med opdigtet fixtur → syntaks og fejlveje ok (`psql -X -v ON_ERROR_STOP=1`).
- [ ] **Step 2: Commit** `docs(runbook): henvisnings- og fejlposter i prod (#541)`.
- [ ] **Step 3 (gated, hvert skridt efter ja):** tjek `origin/main` for parallelle DB-ændringer → prod-DDL (blokken alene, `psql -1`) → `get_advisors` → MÅL → PRØVE → projektejerens ja → SKRIV → anon-tælling (`count(*)` af de to roller som anon = 6) → projektejeren tjekker Vercel-preview (/person/178, /person/255, /person/137, /person/342 og de to Christiane-sider, begge udgaver, træet) → »ja merge« → merge → prod-tjek → note i `docs/database-current-state.md` + `docs/changelog.md`. Den kode, der kører i prod mellem SKRIV og merge, tåler rækkerne: alle eksisterende `relation`-læsere i web og mobil filtrerer på rolle (gennemgået 2026-12-01: `redaktionRead.ts` 729/911/983/1124/1136/1556/1564, `model.ts`, `public.ts`, `presensLinjer.ts`, `sammeSomKanter.ts`, mobilens `load.ts:283` og `redaktionRead.ts`).
