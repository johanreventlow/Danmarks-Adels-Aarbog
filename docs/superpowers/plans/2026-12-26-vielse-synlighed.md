# Vielsen skjules ikke af et barn: byggeplan (B0)

> **For agentic workers:** REQUIRED SUB-SKILL: `superpowers:subagent-driven-development` eller `superpowers:executing-plans`. Trin har afkrydsningsfelter.

Status: godkendt af projektejeren 2026-12-26. Opgave 1-5 er bygget; opgave 6 (prod) kræver projektejerens særskilte ja.

**Mål:** Må begge ægtefæller ses, ser gæster og medlemmer vielse og skilsmisse, også når et barn er skjult. Barnet, kilden og noterne forbliver skjult.
**Design:** [synlighed-vielse-og-ti-aar](../specs/2026-12-25-synlighed-vielse-og-ti-aar-design.md), regel A. Ti-årsreglen (regel B) er ikke med her.
**Sag:** #883, opgave B0 i [tillægsplanen](2026-12-25-praesenslister-tillaeg.md); den skal være i prod før B9.
**Omfang:** én ny privat funktion og seks læseregler. Ingen data, tabeller eller indeks ændres.

## Hvornår

| Del | Opgaver | Må begynde |
|---|---|---|
| Bygning og prøver, i skyen | 1-5 | Når planen er godkendt. #915 er i prod (§115), og 7b's første import er udgivet ifølge projektejeren 26/12 |
| Prod, fra Mac'en | 6 | Projektejerens særskilte ja |

PR'en hedder **[MERGE IKKE – prod-DDL først]** og er kladde. Er #931 (redaktionens etape 3) i prod først, bygges der oven på den; de to blokke må ikke rulles ud samtidig.

## Fælles krav

- Kun opdigtede personer i tests. Prod-scripts udskriver kun antal og fejlkoder.
- `family_offentlig`, `person_offentlig` og `entitet_offentlig` ændres ikke.
- Steder i koden findes ved funktions- og bloknavn, ikke linjenummer.
- Reglen for tilbagetrukne fakta (#915) gælder også vielser: et tilbagetrukket faktum ses kun af redaktøren.

## Ændringen

Prøvet 2026-12-26 på en engangsdatabase med `schema.sql` og `db-rls.sql` fra main (§115): sagerne i opgave 1 giver det forventede for gæst og medlem, og `test-fakta-laeseregel.sql` er stadig grøn.

**`schema.sql`**, efter `private.fakta_tilbagetrukne()`:

```sql
-- Må vielse og skilsmisse ses, selv om et barn er skjult? Ja, når mindst to partnere er registreret, og alle partnere må ses.
-- I private uden USAGE til klienterne, som fakta_tilbagetrukne(): politikken kræver kun EXECUTE. plpgsql: person_offentlig oprettes i db-rls.sql.
CREATE OR REPLACE FUNCTION private.family_par_offentligt(p_family_id bigint)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN (SELECT count(*) >= 2 AND bool_and(public.person_offentlig(m.person_id))
            FROM public.family_member m WHERE m.family_id = p_family_id AND m.rolle = 'partner') IS TRUE;
END $$;
REVOKE ALL ON FUNCTION private.family_par_offentligt(bigint) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.family_par_offentligt(bigint) TO anon, authenticated;
```

**`db-rls.sql`**: `anon_read` og `auth_read` får samme udtryk på hver af de tre tabeller. Sweepet øverst i filen lukker private-funktioner, så `GRANT EXECUTE` gentages lige før politikkerne på `fact`, som for `fakta_tilbagetrukne()`.

```sql
-- fact
using ((public.entitet_offentlig(subjekt_type, subjekt_id)
    or (subjekt_type = 'family' and faktatype in ('vielse','skilsmisse') and private.family_par_offentligt(subjekt_id)))
  and not (id = any ((select private.fakta_tilbagetrukne())::bigint[])));
-- citation: en kilde til et familiefaktum kræver, at hele familien må ses
using (exists (select 1 from public.assertion a where a.id = assertion_id
  and (a.target_type <> 'fact' or exists (select 1 from public.fact f where f.id = a.target_id
    and (f.subjekt_type <> 'family' or public.entitet_offentlig('family', f.subjekt_id))))));
-- note: kun grenen for 'fact' ændres
when target_type = 'fact' then exists (select 1 from public.fact f where f.id = target_id
  and (f.subjekt_type <> 'family' or public.entitet_offentlig('family', f.subjekt_id)))
```

`assertion`, `conclusion`, `fact_stedform` og `place_navneform` ændres ikke. De arver faktummets synlighed, og det er meningen: dato og sted skal ses. Konklusionens `blaastemplet_af` kan nævne udgaven; det røber intet om barnet.

**Fart**, 5.000 opdigtede personer, tre kørsler, før og efter: alle fakta 468-476 og 454-474 ms; 200 påstande ens; kilder til 200 påstande 7 og 12 ms; alle noter ens.

## Opgave 1: Testen

**Filer:** ny `tests/sql/test-vielse-synlighed.sql` med fire kaldere fra `fixtures/kalder-matrix.sql`, som `test-fakta-laeseregel.sql`.

| Familie | Vielse, skilsmisse, dato og sted | Kilde og note |
|---|---|---|
| Alle må ses | Ses | Ses |
| Begge ægtefæller må ses; barnet er levende, privat eller kladde (tre sager) | **Ses** | Skjult |
| Barnet er skjult gennem en anden post om samme person (`samme_som`) | **Ses** | Skjult |
| En ægtefælle er levende | Skjult | Skjult |
| Én ægtefælle, skjult barn | Skjult | Skjult |
| Én ægtefælle, ingen børn | Ses, som i dag | Ses |
| Ingen medlemmer | Skjult | Skjult |

- [x] Redaktøren ser alt i hver sag.
- [x] Et andet faktum på en familie med skjult barn er skjult, og en tilbagetrukket vielse er skjult.
- [x] Barnet findes ikke i `person`, `family_member`, `public_person_kreds` eller `public_slaegt_familier` for gæsten; de to kald viser skilsmissen. En omtale (`text_mention`) i den skjulte note er skjult.
- [x] `family_par_offentligt` kan ikke kaldes med navn af `anon` eller `authenticated`.
- [x] Kør testen på uændret main, og se den fejle på de fire **fremhævede** sager. Commit: `test(db): vielsen ses, selv om et barn er skjult (#883)`

## Opgave 2: Reglen

**Filer:** `schema.sql`, `db-rls.sql`, `db-migrations.sql`, `db-verify.sql`, `.github/workflows/ci.yml`

- [x] Læg funktion og politikker ind som ovenfor.
- [x] Blokken `vielse-synlighed` sidst i `db-migrations.sql`: funktionen ordret fra `schema.sql`, de seks politikker ordret fra `db-rls.sql` i en DO-blok, der springer over, når `entitet_offentlig` mangler (som blokken `fakta-laeseregel`). Kan køres igen.
- [x] Verify-enheden `vielse-synlighed`: funktionens egenskaber og rettigheder, ingen USAGE på `private`, de seks politikkers udtryk, og som gæst: ingen kilde eller note ved et familiefaktum, hvor `family_offentlig` er falsk.
- [x] Kommentaren i blokken `fakta-laeseregel` siger, at politikkerne er ordret `db-rls.sql`'s. Skriv, at de er afløst af `vielse-synlighed`. Mærk `docs/runbooks/2026-12-25-fakta-laeseregel-ddl-fortryd.sql` forældet: den ville fjerne regel A.
- [x] Verify-enheden `fakta-laeseregel` låser det gamle udtryk på `fact`. Ret den til det nye udtryk; dens øvrige kontroller er uændrede.
- [x] Begge sql-tests er grønne lokalt. Push først sammen med opgave 3: til da er den gamle opgraderingstest rød. Commit: `feat(db): gæster ser vielsen, selv om et barn er skjult (#883)`

## Opgave 3: Opgraderingen

**Filer:** ny `tests/sql/test-vielse-synlighed-upgrade.sh`, `tests/ikke-i-ci.txt`, `.github/workflows/ci.yml`

- [x] Efter mønstret i `test-fakta-laeseregel-upgrade.sh`, med `PROD_SQL` = det commit, hvis SQL er i prod, når bygningen begynder.
- [x] Blokken to gange på prods SQL giver samme katalog som en frisk base. Tilbagerulningen giver prods katalog igen.
- [x] Sammenlign id'er pr. tabel før og efter for gæst og medlem, også i `fact_stedform`, `place_navneform` og `text_mention`. `fixtures/adgangsregel-622-facit.sql` giver kun antal og kontrolsummer og er ikke nok. Sørg for, at data
  rummer par med skjult barn, sted og kilde. De eneste nye rækker er vielser og skilsmisser med påstande, konklusioner og stednavn i familier, hvor parret må ses. Ingen række forsvinder.
- [x] Den forrige opgraderingstest kræver, at dens blok står sidst. Flyt den til `tests/ikke-i-ci.txt` med begrundelse og tabt dækning, hvis #931 ikke allerede har gjort det.
- [x] `test-fakta-laeseregel.sql` kører i CI på en base, den gamle opgraderingstest bygger. Peg den og `test-vielse-synlighed.sql` på den nye opgraderingstests friske base.
- [x] Commit: `test(db): opgradering og tilbagerulning af vielse-synlighed (#883)`

## Opgave 4: Hjemmeside og app

Ingen ændring er ventet. `packages/core/src/vielse.ts` regner en manglende kilde som »udgaven ukendt« og viser datoen uden note.

- [x] Test i `packages/core/src/__tests__/vielse.test.ts`: dato og sted uden kilde vises, og der står ingen note om en udgave.
- [x] **Parret står i to familier** (én pr. udgave), og den ene bliver synlig uden kilde. Så kan det viste skifte, uden at en note siger det: en mere præcis dato uden kilde vinder, ved lige præcise datoer vinder den første, og er
  stederne uenige, vises intet sted. Lås adfærden i testen. `--foer` i opgave 5 tæller, hvor mange par det rammer i prod. Er tallet 0, ændres intet. Ellers rettes `vielse.ts` først, så en dato eller et sted uden kendt udgave
  ikke fortrænger et med kendt udgave.
- [x] Kortet viser også de nye vielsessteder (`buildGeo.ts`, `geoDatoer.ts`). Punktet ved begge ægtefæller er allerede testet i `buildGeo.test.ts`, og det bærer kun partnerne.
- [x] e2e: personsiden for en gæst med vielse uden kilde og uden det skjulte barn. Kør hele `web/`-suiten lokalt, og skriv resultatet i PR'en.
- [x] Commit: `test(person): en vielse uden kilde vises med dato og sted (#883)`

## Opgave 5: Prod-script og runbook

**Filer:** `tools/vielse-synlighed-ddl/{koer-blok.zsh,foer.sql,gaest.sql,fritekst.sql}`, `docs/runbooks/2026-12-26-vielse-synlighed-ddl.md` og `-fortryd.sql`

- [x] Kopiér formen fra `tools/fakta-laeseregel-ddl/`: tørløb, `--backup`, `--generalproeve`, `--foer`, `--jeg-mener-det` med `kraev-frisk`, `--efter` og `fortryd-ddl`.
- [x] Transaktionen låser `fact`, `citation` og `note`. En gæst, der læser imens, kan låse sig fast med udrulningen, uanset rækkefølgen (efterprøvet i reviewet: gæsten fik fejlen). Sæt derfor `lock_timeout` til 300 ms, så de tre låse tilsammen er under databasens
  1 sekund for fastlåsning (`deadlock_timeout`; `--foer` kontrollerer værdien), så udrulningen giver op først, og prøv igen højst 10 gange. Højst 1 sekund fra politikskift til COMMIT i generalprøven, og dens liste over ventede låse er nu de tre tabeller.
- [x] Prøv det lokalt: en gæst læser `citation` og `public_slaegt_familier` i ring, mens blokken lægges på. Gæsten må ikke få en fejl.
- [x] `--foer` udskriver kun antal: familier, hvis vielse bliver synlig (9 den 26/12); hvor mange af dem der har fri tekst i `vaerdi_tekst`, `date_raw` eller stedets `detalje` ud over dato og sted; og hvor mange par der også står i en anden synlig familie med en uenig dato eller et uenigt sted. Skilsmisser tælles med overalt.
- [x] `--fritekst` skriver de berørte vielsers og skilsmissers fri tekst til en fil i `~/.private/vielse-synlighed/`, som projektejeren selv læser. Teksten vises ikke i terminalen og sendes ikke videre.
- [x] `gaest.sql`: gæst og medlem ser præcis de ventede ekstra vielser, og ingen kilde eller note ved dem.
- [x] Commit: `feat(db): prod-script til vielse-synlighed (#883)`

Derefter uafhængigt review af SQL, rettigheder og persondata (`fable`), alle CI-jobs grønne og kladde-PR.

## Opgave 6: Prod (projektejeren, fra Mac'en)

- [ ] `kopi`, `--backup`, `--generalproeve`, `--foer` og `--fritekst`. Nævner en fri tekst et barn, stopper udrulningen, til teksten er afgjort.
- [ ] Projektejerens ja. Ingen gemmer i redaktionen, mens blokken køres.
- [ ] `--jeg-mener-det` og straks `--efter`. Er den rød: `fortryd-ddl`.
- [ ] Se en af de berørte familier efter som gæst på hjemmesiden.
- [ ] Nyt afsnit i `docs/database-historik.md`, `docs/database-current-state.md` og `docs/changelog.md`, ny kopi, og slet generalprøvens kopi og dump. Derefter kan PR'en merges.

Intet gemt skal ryddes, fordi reglen kun viser mere.

## Risici

| Risiko | Værn |
|---|---|
| Fri tekst ved dato eller sted nævner barnet | `--fritekst`, før reglen lægges ind |
| Læsning er låst for længe, eller en gæst får en fejl under udrulningen | Kort ventetid på låsen med nye forsøg; generalprøven måler højst 1 sekund |
| Vist dato eller sted skifter, når parret står i to familier | Talt i `--foer`, håndteret i opgave 4 |

## Fund uden for planen: »Slet helt« af et skjult barn

Slettes et levende eller privat barn helt, slettes også alt indhold på forældrenes familie, altså deres vielse (beslutning 2026-11-20, `private.person_purge_familieindhold`). Reglen blev lavet, fordi vielsen dengang ville blive
synlig ved sletningen. Med regel A er den synlig i forvejen, så gæster mister en vielse, der ikke røber noget om barnet. Planen ændrer det ikke. Forslag til en senere sag: behold dato og sted, når begge forældre må ses, og slet fortsat
noter og kilder. Indtil da gælder reglen fra 20/11.

**Afgjort 2026-12-31:** vielsen bliver, og kun de kilder, der nævner barnet, slettes (`docs/decisions.md`). Bygget i blokken `tillaeg-nye-personer`.

## Færdig, når

- Gæst og medlem ser de ventede vielser i prod, og ingen kilde, note eller oplysning om barnet.
- Testen, opgraderingen, verify-enheden og e2e er grønne.
- B0 er krydset af i tillægsplanen.
