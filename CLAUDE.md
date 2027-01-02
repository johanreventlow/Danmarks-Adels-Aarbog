# Danmarks Adels Aarbog — digital følgesvend (PoC: Reventlow)

Et levende, multimedie- og slægtskabssøgende **supplement** til det trykte DAA — ikke en
konkurrent. Kernefunktion: **"er vi i familie?"** (slægtskabssøgning på tværs af slægter).
Gratis for foreningens medlemmer, abonnement for forskere/genealoger. PoC afgrænset til
**familien Reventlow** (live i prod — aktuelle tal: `docs/database-current-state.md`); lykkes den, er
målet foreningens samlede data.

## Stack (rør ikke uden god grund)

- **Backend:** Supabase (Postgres + Auth + Storage + RLS + auto-API), **EU-region** (persondata om levende). Skema deployet.
- **Frontend:** TypeScript + React — `web/` (Vite, PWA-først) og `mobile/` (RN/Expo). Begge har læser- **og** redaktør-flade bundet af RLS.
- **Data / ETL:** Python til udtræk/segmentering/validering (`.claude/skills/daa-*/scripts/`); **R** (DBI/RPostgres/dbplyr) til DB-load-laget.
- **Interop:** GEDCOM 7 til import/eksport (intern model er rigere, fladgøres ved eksport).

## Kommandoer

| Spor | Kommandoer |
|---|---|
| Monorepo | npm workspaces, ÉN rod-lockfile → `npm ci` fra roden, kør pr. workspace: `npm run test -w @daa/core`. Delt DOM/RN-fri kerne: `packages/core` + `packages/feed`; fælles designværdier (farver, skrifter, afstande) i `packages/theme` (kopi af designsystemets `tokens.json`; kopiér igen ved ændringer). |
| `web/` | `npm run dev` · `npm run build` · `npm run test` (vitest) · `npm run e2e` (Playwright; mocker alle Supabase-kald). **e2e kører ikke i CI** (projektejerens valg 24/11, #397 W9): kør den lokalt før merge af en web-PR, fx `CI=1 PLAYWRIGHT_PORT=5293 npx playwright test` fra `web/` (attrap-variabler til Supabase er sat i opsætningen, også for vitest; uden `CI=1` genbruges en server, der allerede kører på porten), og skriv resultatet i PR'en |
| `mobile/` | `npm start` · `npm run ios` / `npm run android` (expo) · `npm test` (jest) |
| Data | Indgange: `/daa-extract` (stamtavle) · `/daa-presens` (præsensliste) · `/daa-haendelser`. Genimport og nye udgaver går gennem evidenskæden (`docs/evidensbaseret-genimport/`). **`load_daa.R`, `post_load_fixup.R` og `backfill_slaegtled.R` er frosset** (lukket ved kontrakt v2; `docs/decisions.md` 2026-10-27, B5), og **`supabase_load.R` i roden er historisk, brug den aldrig mod prod.** `Rscript run-tests.R` = R-suiten. |
| DB | Før enhver prod-ændring: projektejeren kører `kopi`, og nye prod-scripts kalder `kraev-frisk` (`docs/runbooks/sikkerhedskopi.md`). `schema.sql` = **source of truth** · `db-migrations.sql` (idempotent → prod) · `db-verify.sql` (asserts) · `db-rls.sql` (politikker) |
| CI | `.github/workflows/ci.yml` — kører på PR'er og på main efter hver merge (ikke docs/`.md`-rene) + manuelt (`workflow_dispatch`). Kører alt på main; er main rød, så ret den før næste merge. Minutter er gratis, så længe repoet er offentligt; genbesøg, før det gøres privat. 12 jobs: node (core · feed · theme · web · mobil m. `tsc --noEmit`) · r · python · 9 PostgreSQL-jobs. node, R og python kører ved enhver ikke-docs-PR; jobbet `changes` springer de ni PostgreSQL-jobs over, når PR'en kun rører `web/`/`mobile/`/`packages/`/`package*.json` (~11 min mod ~30); manuel start kører alt. Jobbet `CI samlet` kører på alle PR'er, også rene docs-PR'er, og er det ene tjek, GitHub kan kræve før merge; nye jobs skal på dets `needs`-liste. Saml rettelser i få PR'er, og push først, når en PR er færdig. Brug ikke `[skip ci]`: mærket følger med ind på main og kan springe kørslen dér over. Lokalt: `python3 tools/ci-lokalt/ci_lokalt.py` (alle jobs, én kørsel ad gangen), i en cloudsession `tools/ci-lokalt/i-skyen.sh`, eller `--typecheck`; `/ship-issue <N>` bruger det |

**Bygger en ændring i web eller app på en prøve eller et design, projektejeren har godkendt** (2027-01-02): hold det byggede op mod prøven
side om side, på stor skærm og telefon, før du spørger om merge. Vis billederne, og nævn alle afvigelser, også dem med vilje. Skriv også, hvad du
ikke selv har kunnet se, fx rigtige data, kortets baggrund eller en rigtig telefon. Se også siden med mange data: [`tools/proevebase/`](tools/proevebase/README.md).

**PR'er** følger `docs/pull_request_template.md` — også når beskrivelsen skrives med `gh pr create --body` (som springer skabelonen over). Rører PR'en `web/`, `packages/` eller databasen, skal den have en **»mobil:«-linje**: følger med her / følger i issue #… / ikke relevant, fordi …. Paritetstesten (`packages/core/src/__tests__/paritet.test.ts`, fra #493) fanger kun nye databasekald i én app, ikke ny visningslogik.

Hemmeligheder ligger i `~/.Renviron` / env-variabler — aldrig i kode eller git.

## Datamodellens invarianter (SKAL respekteres)

1. **Evidensbaseret.** Et forhold = uforanderlige **påstande** (én kildes udsagn, kildebundne) + én foranderlig **konklusion** ovenpå. Gælder fakta *og* relationer. Påstande overskrives aldrig — rettelse = ny påstand + ny konklusion. *Undtagelser:* OCR-rettelse (`red_ret_ocr_felt`) retter transskriptionen i stedet for at skabe en ny påstand; originalen bevares i `import_korrektion` og `change_event` (`docs/decisions.md` 2026-10-27, B12). Tilsvarende retter `red_ret_ocr_paastand` en importeret kildepåstand uden importanker; originalen står i `paastand_korrektion` (grund `ocr`) og `change_event` (decisions 2026-11-20). `red_ret_datolaesning` sætter de læste datogrænser på en importeret påstand ud fra dens uændrede `date_raw` (grund `datolaesning-v1`, decisions 2026-12-01, #409). `red_slet_oplysning` kan slette en påstand; importerede (`uforanderlig`) påstande spærres i reviewets trin B (1d.1-02). `red_slet_relation` kan slette et ejerforhold, hvis uforanderlige påstande alle er redaktionens egne (`private.relation_oprindelse`, decisions 2026-12-20); påstanden overskrives ikke, hele udsagnet slettes i ét fortrydeligt sæt. `red_edit_oplysning` med `p_erstat_egen` sletter redaktørens egen valgte påstand, når den ikke bærer bogens ord, i samme fortrydelige sæt; `red_ret_embede` lægger en ny påstand og lader bogens stå (decisions 2026-12-24). Bogens påstande røres aldrig ad de to veje.
2. **Lille fast entitetssæt + én generisk, polymorf relation** (rolle + periode + kilde + konfidens; enhver entitet → enhver entitet). Nye behov bliver nye *rolle-/faktatyper* (data), ikke nye tabeller.
3. **Alt er et faktum.** Events/attributter = `fact` på enhver entitet (også sted, ejendom, våben har egne tidslinjer).
4. **Cache er en envejs-projektion.** `person.visning_*` afledes af konklusioner — **redigér aldrig direkte**; regenereres når en konklusion ændres. Ligeså er `relation.ejerperiode_*` (start_min/start_max/end_min/end_max/type) en afledt projektion af `periode_raw` på ejerforhold og NULL på andre relationer (trigger `trg_relation_periode`, skip_cols) — skriv aldrig kolonnerne direkte; `relation.start_*/end_*/period_type` forbliver redaktionelle og versionerede (#530). (`person.koen` er en arbejdsværdi direkte på personen, jf. `datamodel-oversigt.md`, og skrives af `red_set_koen` — review 1b-12.)
5. **Fuzzy datoer** = `(date_min, date_max)` + kvalifikator + rå tekst (gem altid originalen). Floruit (dokumenteret-aktiv span) ≠ levetid.
6. **Narrativ vs. struktureret.** Lang biografisk prosa bevares ordret i `narrative` (fuldtekstsøgbar); strukturerede fakta udtrækkes *selektivt* — kun hvor de bærer rygrad, forbindelse eller funktion.
7. **Konfidens på links.** `family_member.konfidens` (sikker/sandsynlig/formodet/omstridt) flager usikre slægtskaber; finderen skal *vise* usikkerhed, ikke skjule den.
8. **GDPR indbygget.** `person.levende` styrer synlighed (afdøde relativt åbne, levende kræver samtykke) — er også forretningsmodellen, kortlagt på RLS.
9. **Kontrolleret vokabular.** `slags`/`type`/`rolle`/`dekoration`/`koen` trækker på `vocab`-tabellen, så "samme slags"-forespørgsler er pålidelige.

## Evidensbaseret genimport — bindende styringsgrundlag

Ved arbejde med DAA-import/genimport, source records/personas, fortolkning,
identitetsafstemning, promotion eller importpublicering: læs først, i rækkefølge,
`docs/evidensbaseret-genimport/vision.md`, `roadmap.md`,
`teknisk-maalarkitektur.md` og `status.md`.

Før en plan eller implementering skal opgaven kobles til roadmapmål,
værdikædeled, leverancetype, redaktionel/læserrettet værdi, færdigbevis og det
workflow den erstatter. Omprioritér ikke roadmapet, og opret ikke nye permanente
editionsnavngivne overflader uden en beslutning i `docs/decisions.md`.

Historiske specs, planer, reviews og changelog er
historik, ikke aktuel programstatus. Levende kode og schema er source of truth for tekniske detaljer,
der kan være ændret siden statussnapshotet.

## Faldgruber

- **Supabase:** brug *Session pooler* (IPv4), `sslmode=require`, EU-region. Free-tier pauser efter 7 dages inaktivitet (hold varm før live-demo) og har ingen backup — hold et dump **uden for** repo'et (`~/.private`, chmod 600; dumps rummer levende-persondata og er gitignoreret).
- **Hver trykt DAA-udgave er en selvstændig `source`** — så modstridende udgaver håndteres indfødt.
- **Ændret `schema.sql`:** lav typerne igen med `python3 tools/databasetyper/lav_typer.py` mod en tom, lokal database med `schema.sql` og `db-rls.sql` (opskrift i `/verify`, `PG*`-miljøet), og commit `packages/core/src/databaseTyper.ts`; ellers bliver CI rød med `DATABASETYPER_FORAELDET` (#860 R39-22).
- **Ny tabel eller afledt kolonne efter 7b L0** (i prod 2/12, `docs/database-historik.md` §76): en ny tabel i public/private skal klassificeres i `private.creation_import_tabelklasse()` og have importtriggeren `trg_creation_import` + TRUNCATE-vagten (samme loop som blokken `creation-import-l0`); en ny afledt kolonne skal stå som `cache` i `private.creation_import_projektion()`. Ellers bliver katalogvagten og verify-enheden `creation-import-l0` røde, og importen fanger ikke skrivninger i tabellen.
- **Arbejdsmapper (gitignoreret) — commit dem aldrig:** `work/` (2018-20), `work_2018_saerudgave/` og `work_1939_stamtavle/` er udtræk af trykte, publicerede udgaver og **må læses af en model** (projektejerens beslutning 2026-11-21/22). **Trykte præsenslister** (nulevende) må læses og udtrækkes af **Claude og ingen anden leverandør** (projektejeren 2026-12-24, #883), for alle slægter, mens projektet er privat (2026-12-25, #630), men kun sider på allowlisten i `ocr_forbered.py`; synligheden i appen er uændret (invariant 8). Udtræk ligger i `work_praesensliste_*/`; skyen bruger det private repo `danmarks-adels-aarbog-kilder` (se `/daa-presens`), aldrig dette repo. De gamle mapper `work_presens*/` er fortsat spærret i `.claude/settings.json`.

## Robotter og misbrug (anon-fladen)

Web og mobil taler **direkte** med Supabase med den offentlige anon-nøgle, så den reelle angrebsflade er `…supabase.co/rest/v1` og `/rpc` — ikke Vercel-sitet. Robotter kan springe appen helt over (erfaring fra TNG-siden reventlow.dk: titusindvis af kald/døgn, SQL-injektionsscannere, crawlere fanget i uendelige URL-rum).

- **Nye anon-grants** (tabel, view, funktion) kræver en begrundet linje i `docs/decisions.md`; udgangspunktet er `authenticated`.
- **Klientkaldbare public-funktioner står på en fast liste** (verify-enheden `c1` i `db-verify.sql`, review 37 ceremoni 1). Giver en PR en public-funktion uden for `red_*` EXECUTE til anon/authenticated, går CI rød (`FEJL: review37 c1 S9 — uventet:…`, med vejledning i HINT), indtil funktionen føjes til listen (for anon også en linje i `docs/decisions.md`). En ny funktion er lukket for klienterne, til den får en eksplicit GRANT — også i prod, siden ceremoni 1 fjernede `postgres`' standard-EXECUTE i public. Nye `red_*` dækkes af den eksisterende red_*-vagt.
- **Nye og ændrede anon-RPC'er afgrænser input og output server-side:** loft på array-parametre (`cardinality`) og afvisning af for store `limit`/sidestørrelser. Mønster: `public_haendelse_feed` (afviser uden for 1–200/1–2000 med `22023`). PostgREST's `max_rows` begrænser kun svaret, ikke arbejdet bag det.
- **RLS-ændringer verificeres som anon** før deploy (som i `db-rls.sql`: 0 levende lækket).
- **`service_role` og hemmeligheder aldrig i `web/` eller `mobile/`** — alt i klient-bundtet er offentligt, også i mobil-appen.
- **Web håndhæver en CSP** (`web/vercel.json`, review 37 C3): en ny ekstern kilde (kortfliser, billeder, scripts, API) skal på den relevante liste (`img-src`, `connect-src` …), ellers blokerer browseren den lydløst i prod — dev-serveren bruger ikke `vercel.json`, så lokale tests og e2e fanger det ikke. Gælder fx C12's egen kortkilde. Links (`<a href>`) er ikke berørt.
- **Vercel bygger kun `main` og `preview/**`** (`web/vercel.json`, decisions 2026-12-22): en PR får ingen automatisk prøveudgave. Skal den ses med rigtige data, så `git push origin HEAD:preview/<navn>`; hvert push er ét byg, og grænsen pr. døgn gælder også hjemmesiden. Saml merges til main.
- **Kortets grundkort er Protomaps' hostede tjeneste i POC'en** (`docs/decisions.md` 2026-12-02): nøglen (`VITE_PROTOMAPS_KEY` i Vercel, `EXPO_PUBLIC_PROTOMAPS_KEY` i `mobile/.env`; `.env`-eksempelfilerne er ikke opdateret) er offentlig og beskyttes kun af domænelisten (aldrig `*.vercel.app`); gratis kun ikke-kommercielt, så fliserne skal selvhostes før lancering (#397 C12). Skrifter: ny glyphbygning = ny mappe `glyphs-vN`.
- **Ingen crawlbare uendelige URL-rum** i web (filtre/søgning som query-parametre); `web/public/robots.txt` forbliver `Disallow: /`, indtil review 37 C10 er genbesøgt.
- **Før offentlig tilmelding åbnes:** Supabase Auth's captcha (Turnstile) på oprettelse, login og nulstilling af adgangskode.
- **Før en redaktør nummer to får adgang:** ret #397 R37B-6 (projektejeren 27/11). Fortryd og almindelige writere (fx `red_set_konklusion`) kan deadlocke (40P01, reproduceret lokalt); rettelsesvejen er, at writerne tager fortryd/slet-låsen delt som slette-RPC'erne (D9). Med én redaktør kan det ikke ske.

## Levende dokumentation (status/backlog bor IKKE her)

- `docs/cloud-sessioner.md` — **læses først i en cloudsession** (`CLAUDE_CODE_REMOTE=true`): regler og fordeling mellem skyen og Mac'en
- `docs/README.md` — dokumentationsindeks (start her)
- `docs/database-current-state.md` — hvad der er i prod nu + deploy-procedure (kort, overskrives)
- `docs/database-historik.md` — hver ændring i prod med paragrafnummer; ny ændring skrives her
- `docs/changelog.md` — dateret ændringshistorik; ikke statusorakel
- `docs/decisions.md` — arkitektur-/datamodel-beslutninger + åben backlog
- `datamodel-oversigt.md` — autoritativ bred konceptmodel (*hvorfor*);
  `docs/evidensbaseret-genimport/teknisk-maalarkitektur.md` styrer
  source-record-, narrativ- og genimportproveniens

---

## Subagent-modeller (projektundtagelse for Fable)

Stående ja fra projektejeren (2026-10-20): `fable` som subagentmodel uden at spørge først — en undtagelse fra den globale spørg-først-regel. Gælder spec-, plan- og slutreview af en hel gren samt vigtige opgaver, hvor en fejl er dyr (fx risikokortlægning, der bestemmer et design). Review af enkelte opgaver undervejs tager `opus` (effort high). Stadig aldrig `fable` inde i en Workflow. Almindelig kodning `sonnet`, mekanisk arbejde `haiku`.

## Codex til udvikling og review

`codex:codex-rescue` kan bruges til afgrænsede udviklingsopgaver — ikke kun fejlretning — samt til review og adversarial review (Codex er stærk til at finde problemer i eget eller andres arbejde). Brug **`gpt-6.2-sol`** (projektejeren 2026-12-04) og vælg effort efter opgaven:

- `low` — lille, præcis ændring i én fil
- `medium` — almindelig kodning (standard til daglig)
- `high` — svær fejl med uklar årsag, ændring på tværs af flere dele af koden, eller opgaver der kræver mere analyse (fx review af DB-migrationer og GDPR-vagter)
- `xhigh`/`max` — kun hvis en særlig svær opgave stadig sidder fast efter et forsøg med `high`

**Brug aldrig `gpt-6.2-astra` uden aftale med projektejeren** (2026-12-04). OpenAI's guide
(<https://developers.openai.com/api/docs/guides/model-selection>) beskriver Sol · Medium som udgangspunkt til fejlrettelse og
features i en eksisterende kodebase, Luna til små, gentagelige redigeringer, Terra til fokuserede rettelser, der kan verificeres,
og til visuel input (screenshots), og Astra til komplekse, åbne opgaver. Guiden råder til at beholde den letteste indstilling, der
opfylder kvalitetskravet, målt på tid til brugbart resultat inklusive kontrol. Projektejerens tabel ovenfor går forud for guiden.
Tilgængelige modeller står i `~/.codex/models_cache.json`; 5.6-familien (`gpt-5.6-sol/-terra/-luna`) er forældet som førstevalg.
