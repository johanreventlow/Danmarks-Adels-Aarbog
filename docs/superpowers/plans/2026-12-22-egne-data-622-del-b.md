# Plan: trin 4, del B – personsiden henter kun personens kreds (#622)

> Design: [personsiden henter kun sine egne data](../specs/2026-12-22-egne-data-622-design.md), afsnittet »Del B«. Del A er bygget i grenen.
> Bygger på trin 3 ([gemte slægtled](../specs/2026-12-22-slaegtled-gemt-622-design.md), #839), som skal være i prod før denne plans database-del.

**Mål:** en personside viser navn og familie efter ét databasekald i stedet for hele slægten. LCP højst 2,5 s på telefon med langsomt net, og antallet
af kald er det samme ved 2.000 og 20.000 personer. Gæster ser præcis det samme som i dag. Redaktøren beholder den fulde model.

**To PR'er.** Rækkefølgen er sikker begge veje: databasen alene ændrer intet for læseren, og klienten falder tilbage til den fulde model, hvis
funktionen mangler.

1. **PR 1, databasen** (opgave 1-5): familiebygger i core og to nye funktioner. `[MERGE IKKE – prod-DDL først]`, DDL først efter grøn CI.
2. **PR 2, klienten** (opgave 6-12, heraf 11a): kun `web/` og typer i core. Kan merges, når PR 1 er i prod.

**Regler:** én commit pr. opgave, dansk Conventional Commit, `git add <filer>`. Test først. Kun opdigtede data. Intet kald til prod undervejs.

## Aftalen mellem database og klient

Opgaverne henviser hertil. Begge funktioner er `plpgsql STABLE SET search_path=pg_catalog`, og alle navne skrives med skema.

**`public.public_person_kreds(p_person_id bigint) returns jsonb`, `SECURITY INVOKER`.** Alle rækker læses som den, der spørger, så de nuværende
politikker afgør hver række. Funktionen har ingen egen synlighedsregel, og ingen af dens opslag går uden om RLS.

**`public.public_person_koordinater_for(p_person_ids bigint[])`, `SECURITY DEFINER`.** Samme ti kolonner som `public_person_source_coordinates()`.
Tabellen ligger i `private`, som klienterne ikke kan læse, og derfor kræves DEFINER. Den returnerer, sorteret efter person og kilde:

- rækkerne for id'erne på listen
- for hver kilde og linje den første synlige post i `compareLineHead`-orden (linjens stifter): `generation_local NULLS LAST`,
  `(printed_number IS NOT NULL)`, `printed_number`, `coalesce(printed_number_label, printed_number::text, '') COLLATE "C"`, `person_id`

Hver række prøves med samme adgangskontrol som i dag, `(v_red OR public.entitet_offentlig('person',k.person_id))`. Stiftere prøves én ad gangen i en
løkke, til den første synlige er fundet; en skjult stifters nummer sendes aldrig. »Tvivl betyder regn forfra« kopieres fra den nuværende funktion,
og beregningen køres da højst én gang pr. kald: rækkerne lægges i et array (en midlertidig tabel er ikke tilladt i en `STABLE`-funktion).
**Hver række kommer højst én gang,** også når en stifter selv er på id-listen; klientens byggere fjerner ikke dubletter.

| Emne | Regel |
|---|---|
| Kalderet | `REVOKE ALL … FROM PUBLIC,anon,authenticated,service_role`, derefter `GRANT EXECUTE … TO anon,authenticated` |
| Hvor | lige efter funktionen i `schema.sql` og i blokken. `db-rls.sql` ændres ikke; `$review37_c1_execute$` fjerner kun navngivne funktioner |
| Usynlig, ukendt eller tomt id | `null`. Svaret siger ikke hvorfor |
| Mere end 10 led `samme_som` | fejl `22023`, `PERSON_KREDS_LED` |
| Mere end 600 personrækker, eller mere end 600 id'er på listen | fejl `22023`, `PERSON_KREDS_STOR`. Aldrig et afkortet svar |
| Funktionen findes ikke | `PGRST202`/`42883`; kendes med `erUkendtFunktion` i core |

**Hvem er med.** »Poster« = alle led af afklarede `samme_som`.

1. personen og hendes poster
2. alle i familier, hvor en af dem i 1 er partner, og forældrene i de familier, hvor en af dem i 1 er barn; med deres poster
3. forældrene i fødselsfamilierne for alle i 2; med deres poster
4. den anden part i en henvisning eller fejlpost, som en i 1-3 er del af; med dens poster

**Svaret** er ét objekt. Rækkerne har samme kolonner som i `loadModel`, og alle lister er i samme orden som dér.

| Felt | Indhold |
|---|---|
| `version` | `1`. Kender klienten den ikke, bruges den fulde model |
| `person_id` | det id, der blev spurgt om |
| `personer` | `id, visning_navn, visning_fuldt_navn, visning_foedt, visning_doed, visning_floruit, visning_titel, koen, privat, levende` og `er_barn` |
| `familiemedlemmer` | `family_id, person_id, rolle, ordinal, konfidens` for familierne i 1-3, se nedenfor |
| `samme_som` | `alias, canonical`, kun afklarede, sorteret efter relationens id |
| `koordinater` | rækkerne fra hjælpefunktionen |
| `postmarkeringer` | `subjekt_id, objekt_id, rolle` for `henviser_til` og `fejlpost_af` |
| `skilsmisser`, `foedenavne`, `adelsnavne` | hver `{fakta, konklusioner, paastande}` med de kolonner, `skilsmisser.ts` m.fl. læser i dag |
| `linjer`, `skemaer`, `skemaindgange`, `skemalinjer`, `kilder` | tabellerne `lineage*` og `source` i deres helhed |

- **Hvilke familierækker:** alle medlemmer, når en i 1 er partner. I fødselsfamilierne kun forældrene og de børn, der i forvejen er i kredsen. En
  ægtefælles andre ægteskaber er ikke med, medmindre de er en fødselsfamilie.
- **`er_barn`** er nødvendig: »Unavngivet barn« afgøres af `boernIder`, som tæller alle fire `BARN_ROLLER`, og en person i yderste ring har ikke sit
  barn-medlemskab med. Forældrekanterne bruger fortsat kun rollen `barn`. De to regler er forskellige i dag og skal blive ved med at være det.
- **Stifternes personrækker sendes ikke.** `buildLineage` bruger kun deres id og nummer, aldrig navn.
- **En familie uden synlige medlemmer** har ingen række i `familiemedlemmer` og nævnes heller ikke i `skilsmisser`. Intet antal skjulte.
- **Ingen brede opslag:** hvert opslag i `fact`, `conclusion`, `assertion` og `relation` har en id-liste. `citation` læses slet ikke.

## Hvornår bruger klienten kredsen?

Kun på `/person/<id>`, og kun når ingen fuld model er hentet.

| Situation | Hvad sker der |
|---|---|
| Gæst eller medlem | kredsen. Er der en gemt session, ventes der først på rollen |
| Redaktør | fuld model, så snart rollen er kendt |
| `null`, eller et id, der ikke er et tal | »Personen kan ikke vises«, som i dag. Ingen fuld model |
| Ukendt funktion, ukendt `version`, `22023`, anden fejl | fuld model med dens egne genforsøg og fejlbeskeder |
| Kontrollen afviser en gruppe i kredsen (karantæne) | fuld model. Kredsen vises ikke i mellemtiden |
| Kredsen er længe om at komme | `LangsomBesked` efter `LANGSOMT_MS` som i dag; »Prøv igen« spørger om kredsen igen, og første svar vinder |
| Klik til en anden person | navn og årstal straks fra den viste kreds, familien når den nye kreds er landet |
| Klik til en person uden for den viste kreds | »Henter …«. »Kan ikke vises« afgøres kun af et svar for netop adressens id |
| Den fulde model er landet først | kredsen kasseres; en færdig side skifter ikke grundlag |
| Tilbage til en person | den gemte kreds vises straks (højst 30 kredse i 5 minutter, som `personDetaljeCache`) |
| Klik til stamtræ, søgning m.m. | den fulde model hentes dér, med sidens nuværende »Henter …« |
| »Det er mig« er valgt | fuld model i baggrunden, når siden er vist. Den går kun til slægtskabslinjen og sidehovedets mærke |
| Login, logout, anden fane, udløb | kreds, gemte kredse, detaljer og tidligt svar glemmes, før noget nyt hentes |

**Kredsen er alt eller intet.** Den er aldrig `ufuldstaendig`, og en halv familie når aldrig skærmen. Lander den fulde model, mens en kreds vises,
bliver kredsen stående, til læseren går videre; ellers kunne siden hoppe.

---

# PR 1: databasen

## Opgave 1: fælles familiebygger i core

**Filer:** ny `packages/core/src/familier.ts` og `__tests__/familier.test.ts`, `packages/core/src/index.ts`, `web/src/data/model.ts`,
`web/src/data/types.ts`, `mobile/src/data/load.ts`.

- Flyt `compareParentOrder`, `normalizeKonfidens` og byggeren fra familierækker til `unions` og `parentChild` til `byggFamilier(members, koenById)`.
  Begge apps kalder den; de gamle navne re-eksporteres, så tests og imports er uændrede. Persondelen flyttes ikke (forskellig på mobilen).
- **Behold `Object.keys` på familie-id.** Den giver stigende talorden, og statuslinjens »1°, 2°« afhænger af den. En `Map` ville tavst ændre den.
- `buildFamilyGraph` bliver: den bruges kun til kontrol før en sammenlægning og ser bort fra forældrenes orden. Skriv det i begge filers hoved.

**Tests først:** familier i omvendt id-orden giver stigende `unions`; far før mor; to af samme køn efter `ordinal`; roller med store bogstaver; barn uden
forældre; ukendt konfidens → `null`. Kør testen mod den gamle kode, før den flyttes.
**Færdig:** `npm run test -w @daa/core && npm run test -w web && npm test -w mobile && python3 tools/ci-lokalt/ci_lokalt.py --typecheck`

## Opgave 2: de to funktioner

**Filer:** `schema.sql` (efter blokken `slaegtled-gemt-622`), `db-migrations.sql` (ny blok sidst, `-- BEGIN person-kreds-622` / `-- END person-kreds-622`),
`db-verify.sql`, `docs/decisions.md`.

- Funktionerne som i aftalen. `samme_som` følges ét led ad gangen med en liste over allerede fundne id'er, så en ring ikke giver en endeløs løkke.
- Blokken er kun de to funktioner, deres rettigheder, ét indeks og `NOTIFY pgrst, 'reload schema'`. Den rører ingen politik eller eksisterende
  funktion og ingen data.
- **Indekset `private.ix_person_kilde_koordinat_stifter`** på `private.person_kilde_koordinat` har posterne i stifterens orden (de samme udtryk
  som i `ORDER BY`, kun poster med linje). Stifteropslaget går fra linje til linje: ét opslag i indekset finder den næste synlige post efter den
  linje, der sidst fik sin stifter. Tabellen genopbygges uden at blive slettet, så indekset består. Mens der regnes forfra, er der intet indeks at
  bruge; da findes stifterne i ét gennemløb af det beregnede. De to grene har samme orden, og verify-enheden og testen kræver det.
- `db-verify.sql`:
  - begge funktioner på listen `begge(fn)` i enheden `c1`
  - hjælpefunktionen på listen i `$verify_redaktoer_ser_levende$`; samme gate-tekst, så den eksisterende kontrol passer uændret
  - ny enhed `person-kreds-622` sidst: INVOKER/DEFINER, `search_path`, STABLE, kalderet, lofter, `null` for et ukendt id, og at en gæst får præcis de
    koordinater for en id-liste, som `public_person_source_coordinates()` giver for de samme id'er
  - stifterne er præcis de første poster i hver kildes linjer i gæstens fulde svar, og hele svaret er en delmængde af
    `public_person_source_coordinates()`, talt med dubletter (`EXCEPT ALL`), også ved tom liste
    og under ombygning. Gate-tekstens forekomst alene beviser ikke, at stiftergrenen er spærret; kræv den i begge grene
- `docs/decisions.md`: hvorfor gæster må kalde de to (de erstatter læsning, gæster allerede har), og at de lukkes sammen med tabellerne bag betaling.

**Test først:** verify-enheden, rød uden funktionerne.
**Færdig:** på en ny lokal base `daa_622_kreds_*`, startet som `build_start` i trin 3's upgrade-test: `schema.sql`, `db-rls.sql`,
`db-migrations.sql`, `db-rls.sql` og `db-verify.sql` uden fejl.

## Opgave 3: bevis i databasen

**Filer:** nye `tests/sql/fixtures/person-kreds-622-data.sql`, `tests/sql/test-person-kreds-622.sh`, `tests/fixtures/person-kreds-622.json`,
`tests/sql/test-person-kreds-622-upgrade.sh`; `tests/ikke-i-ci.txt`, `.github/workflows/ci.yml`.

- **Data:** ca. 60 opdigtede personer med hvert tilfælde fra specens færdigkriterier: poster i flere led, halvsøskende, uenige udgaver, skilsmisse, flere
  ægteskaber, levende/private/staged, to slægter med samme linjenummer, fejlpost uden for familien, skjult stifter. Desuden: et barn uden navn i yderste
  ring og en gruppe, kontrollen afviser. En kæde på 11 led og en familie på over 600 laves i selve testen, så facitfilen forbliver lille.
- **Data skal også ramme filtrene:** konklusioner, der ikke er afklarede, for `samme_som`, skilsmisse, fødenavn og adelsnavn; to forskellige adelsnavne på
  én linje; rollerne `Partner` og `Barn` med stort. Klienten sammenligner med små bogstaver, og det skal databasen også gøre, både når familierne
  vælges, og i `er_barn`. Databasen tillader i dag kun små bogstaver (`family_member_rolle_chk`), så testbasen fjerner den kontrol for at kunne prøve det.
- **Facitfilen binder database og klient sammen,** fordi de testes i hver sit CI-job. For gæst og medlem rummer den `fuld` (de rækker, `loadModel` henter
  i dag, læst med samme `SELECT` som den rolle) og `kredse` (svaret for hver testperson). De to roller får præcis det samme, og testen kræver det, så
  filen har ét sæt: `fuld`, `kredse` og `faelles` (navnene på de felter, der er ens for alle og derfor kun står i `fuld`: `linjer`, `skemaer`,
  `skemaindgange`, `skemalinjer`, `kilder`, `adelsnavne`). Webtesten sætter dem på hver kreds, før den bygger modellen. SQL-testen kræver, at databasen stadig svarer præcis sådan;
  webtesten i opgave 7 bygger begge modeller af samme fil. `--skriv` skriver den på ny.
- **Aldrig mere end i dag:** for gæst, medlem og redaktør skal hver række i hver kreds findes i det, rollen selv kan læse, også når trin 3's tabel
  venter på ombygning (`private.koordinat_foraeldet`). Kør alle personer i `adgangsregel-622-data.sql` igennem, ikke kun de 60.
- **Upgrade-testen** følger `test-slaegtled-gemt-622-upgrade.sh`: prods SQL (`ba76542d22228f34937307524064fe74b906392e`, main efter #853, §110)
  + blokken giver samme kroppe og rettigheder som et frisk skema, kataloget ændres kun med de to funktioner og indekset, blokken to gange ændrer intet.
- Trin 3's upgrade-test flyttes til `tests/ikke-i-ci.txt` med »afløst af …«, når #839 er i prod, og kommentarlisten i `ci.yml` følger med.

**Færdig:** `bash tests/sql/test-person-kreds-622.sh daa_622_kreds_t` og `bash tests/sql/test-person-kreds-622-upgrade.sh daa_622_kreds_u ba76542d22228f34937307524064fe74b906392e`

## Opgave 4: prod-script og runbook

**Filer:** nye `tools/person-kreds-622-ddl/{koer-blok.zsh,foer.sql,gaest.sql,fortryd.sql}`, `docs/runbooks/2026-12-22-person-kreds-622-ddl.md`.

- Kopi af `tools/slaegtled-622-ddl/` med samme former (`--backup`, `--generalproeve`, `--foer`, `--jeg-mener-det`, `--efter`, `fortryd-ddl`), SHA-256
  på fem filer og kun antal i udskriften.
- `foer.sql` stopper, hvis trin 3's tabel mangler, hvis `public_person_source_coordinates()` har en ukendt krop, eller hvis blokken allerede er lagt på.
- `gaest.sql`: koordinatsvaret er ens før og efter, og i et udsnit af kredse findes hver person og hvert nummer i det, en gæst selv kan læse.
- `fortryd.sql` fjerner de to funktioner og indekset. Kør den aldrig, uden at læseren har en klient med tilbagefald; det har PR 2 fra første dag.
- Runbooken: rækkefølge (#839 i prod → PR 1's CI grøn → backup → generalprøve → blok → efterkontrol → Supabases `get_advisors` → merge →
  `database-current-state.md`). `get_advisors` vil nævne hjælpefunktionen som DEFINER, gæster kan kalde; det er ventet.

**Færdig:** `--generalproeve` mod en lokal base med opdigtede data og `SLG_DDL_TEST`-formen (omdøbt); tørløb uden argumenter; forkert SHA afvises.

## Opgave 5: mål databasen, review og PR 1

- Tal i PR'en, som gæst, ved 2.000 og 20.000 personer: kreds (typisk, største, skjult), hjælpefunktionen, stifterne alene, og alt igen mens tabellen
  venter på ombygning. **Krav:** 95 % af kredse under 50 ms i databasen ved 2.000 personer og under 75 ms ved 20.000.
- **Målt 23/12** på en lokal base med opdigtede data, uden og med indekset skiftevis (typisk / 95 %, ms;
  medianen af fem runder). Kredsen kaldt som gæst for 200 personer. Uden indeks blev hele tabellen sorteret i hvert kald, og kravet ved 20.000 var ikke opfyldt:

  | Personer, kildelinjer | Stifterne før | Stifterne nu | Kredsen før | Kredsen nu |
  |---|---|---|---|---|
  | 2.000, 100 | 7 / 7 | 3 / 3 | 19 / 24 | 16 / 22 |
  | 20.000, 100 | 73 / 81 | 3 / 3 | 86 / 100 | 16 / 26 |
  | 20.000, 2.000 | 78 / 103 | 58 / 61 | 104 / 127 | 85 / 99 |

  Tiden følger nu antallet af linjer, ikke antallet af personer: hver linje koster ét opslag og én adgangskontrol. Indekset alene hjalp ikke;
  uden det nye opslag valgte databasen stadig at sortere. Ved omkring 2.000 linjer er kravet ikke opfyldt, og alle stiftere fylder i svaret. Næste
  skridt er da kun at sende stifterne for kredsens egne linjer.
- **Afgør den tidlige biografi før DDL.** Målt på hjemmesiden 23/12 (telefon, langsomt net): navnet er største element på tre af fire sider, men på
  en person med lang biografi uden billeder er det **biografien**. Prøv kredsvejen i et prøvebyg mod den lokale base: gæst, lang biografi uden billeder,
  og en ægtefælle uden bognummer, begge med opgave 11a. Browserens forhåndsspørgsmål (CORS) før hvert nyt kald er med i tallet. Er biografien over 2,5 s,
  hentes den også i den tidlige fil, og den ene linje på listen over biografilæsere føjes til **denne** blok, så der ikke skal en ændring mere i prod.
- Hele CI lokalt (`python3 tools/ci-lokalt/ci_lokalt.py`) og browsertesten, fordi opgave 1 rører `web/`; uafhængigt review af databasedelen.
  **mobil:** familiebyggeren følger med her; kredsen kræver mobilens eget issue (personskærmen er en del af den lokale kopi).

---

# PR 2: klienten

## Opgave 6: del `loadModel` i »hent« og »byg«

**Filer:** `web/src/data/model.ts`, ny `web/src/data/bygModel.ts`, `packages/core/src/types.ts` og de funktioner i core/web, personsiden kalder.

- `bygModel(raekker, {collapse})` er ren: rækker ind, model og `karantaene` ud. `loadModel` henter som i dag og kalder den. `loadGeo` og linjen
  `aeldreFamilier: collapsed.aeldreFamilier` bliver i `model.ts` (paritetstesten læser dem dér).
- `FamilieModel = Omit<Model,'persons'>` i core. Funktionerne bag personsiden tager den i stedet for `Model`: `parentsOf`, `childrenOf`,
  `byggFokusRaekker`, `familieIderForPerson`, `byggStatuslinje`, `kunIAeldreTekst`, `udgaveUenighed`, `parSkilsmisse`, `skilsmisseNoterPrAegtefaelle`,
  `foedtISlaegten`, `nokFlereUdgaver`, `usePersonVisning`. `Model` passer stadig, så ingen andre kald ændres.

**Test først:** en test, der låser hele modellen for et lille rækkesæt, skrevet mod den nuværende `loadModel`.
**Færdig:** `npm run test -w web`, typetjek for alle workspaces; `model*.test.ts` er uændrede og grønne.

## Opgave 7: `KredsModel`

**Filer:** nye `web/src/data/kreds.ts`, `web/src/data/__tests__/kreds.test.ts`, `web/src/components/__tests__/PersonSide.kreds.test.tsx`,
`packages/core/src/__tests__/paritet.test.ts`.

- `KredsModel = FamilieModel & { fokusId; loadGeo }`. **Ingen `persons`,** så søgning, præsens, Kolonner og strømmen ikke kan få den; typetjekket
  fanger det. Siden viser kun `fokusId`, og derfor kan »ingen børn« aldrig stå ved en person i kanten. Et særskilt kant-mærke er ikke nødvendigt.
- `hentKreds(sb, id)` giver `{kreds}`, `{findesIkke}` eller `{brugFuld, grund}`; kaster aldrig. `bygKreds(svar)` bruger `bygModel`.
- `RPCER` i paritetstesten: `public_person_kreds: web('mobilen henter hele modellen til sin lokale kopi (#622)')`.

**Tests:** for hver testperson i facitfilen, som gæst og medlem:
- `PersonSide` tegnet med kredsen og med den fulde model giver **samme HTML** (samme opdigtede detalje, uden »mig«). Detaljens biografi nævner en person
  uden for kredsen, en kopi og en skjult person. Det er, hvad læseren ser. Interne
  tællere som `lineage.list[].count` er forskellige med vilje og sammenlignes ikke.
- samme kanoniske id, samme `personMemberIds` og samme kildekontekst til detaljehentningen
- samme stifter pr. linje. Dermed er rækkefølgen i SQL prøvet mod `compareLineHead`
- den afviste gruppe giver `brugFuld`

**Færdig:** `npm run test -w web -- kreds PersonSide` og `npm run test -w @daa/core -- paritet`

## Opgave 8: personsiden bruger kredsen

**Filer:** ny `web/src/data/useKreds.ts` med test, `web/src/Folgesvend.tsx`, `web/src/components/PersonSide.tsx`, ny `web/src/test/kredsSvar.ts`,
`web/e2e/fixtures.ts`.

- `useKreds` ejer tabellen »Hvornår bruger klienten kredsen?«: tilstand, generationstæller, gemte kredse og `glem()`. `Folgesvend` får
  `sideModel = kreds ?? model` på personsiden og `model` alle andre steder.
- **En kreds hører til den person, den er hentet for,** og gemmes under alle personens poster. Et delt link til en kopi retter adressen uden at hente
  igen. Sti-effekten må ikke tømme fokus, fordi personen mangler i en *anden* persons kreds.
- `loadData` starter ikke længere af sig selv på `/person/<id>`; den kaldes ved `brugFuld`, redaktør, skift til en anden side eller valgt »mig«.
- Disse steder i `Folgesvend.tsx` skifter til `sideModel`: `canon`, detaljehentningen (`fokusPerson`, `fokusKilder`, `udgaveKontekst`), adressens
  kanonisering (kopi → `replace`), `titelPerson`, `sidenVist`, `modelKlar` og kortets effekt, der i dag stopper uden
  `model` og kun skriver til den. Svaret på `loadGeo` skrives til den kreds eller model, det blev hentet for, også den gemte kreds.
- **`meCanon` og sidehovedets mærke bruger altid den fulde model.** »Mig« er sjældent i kredsen, og et gemt id kan være en kopi. Forhåndshentningen med `hentSammeSomNaboer` udgår på kredsvejen.
- **Baggrundsmodellen må ikke kunne ses på siden:** de kendte bogmærker bliver stående, til den nye liste er landet (ellers skifter »Gemt« kort til
  »Gem«); beskeden om ufuldstændige data skjules, mens kredsen vises; efter en skjult fejl henter næste side, der kræver modellen, igen (`bestiltRef`).
- **Bogmærker:** `useBookmarks` får fortsat kun den fulde models id-kort. Fik den kredsens, ville den hente listen igen ved hvert klik. Personsiden
  slår op på alle personens poster, og knappen fjerner det id, der er gemt.
- **Login:** `glem()` og `detaljeCache.ryd()` kaldes direkte i `nulstil`, `sessionFejlet`, `doLogin`, `logUdEfterFejl` og bruger-effekten. I dag ryddes
  detaljen, fordi `model.persons` skifter; på kredsvejen er der ingen fuld model, så det ville ikke ske. `proevSessionIgen` skal med på samme liste.
- **`sessionKlar`** sættes falsk, mens en ny brugers rolle slås op. Kun nyeste generation sætter den sand; logout, `sessionFejlet` og
  `logUdEfterFejl` afslutter også ventetiden, så siden aldrig venter for evigt. `doLogin` spærrer kredsen, fra før `signIn` til rollen er kendt.
- `kredsSvar.ts` laver et gyldigt svar af en tests rækker. De eksisterende personside-tests skal bruge den, så de prøver den nye vej og ikke kun
  tilbagefaldet. Én test pr. tilbagefald bruger den gamle vej. Browserprøvernes attrap kender kaldet fra denne opgave; ellers afviser den det.

**Tests først:** hver linje i tabellen; anden fane logger ind og ud, før rollen er kendt; et gammelt rolleopslag slutter efter et nyere; eget login som
redaktør; kortet på kredsen med og uden »mig«; delt link til en kopi giver ét kredskald; bogmærkeknappen, når baggrundsmodellen lander; stamtræet efter
en skjult fejl; et sent svar fra før login kasseres; login i anden fane; redaktør kalder aldrig kredsen; besøg som gæst kalder
aldrig `person`-tabellen.
**Færdig:** `npm run test -w web`

## Opgave 9: klik videre og »Slægtskab med dig«

**Filer:** `web/src/components/PersonSide.tsx`, `web/src/components/SlaegtskabsLinje.tsx`, `web/src/Folgesvend.tsx`, deres tests.

- Mens den nye kreds er på vej, vises samme ramme med navn og årstal i samme overskrift, og familieafsnittet siger »Henter …«. Aldrig »ingen børn«
  eller en halv liste. Er personen ikke i den viste kreds, vises »Henter …« som i dag.
- Bogmærker, kort og adresse er bundet til kredsens egen person (opgave 8), så et hurtigt klik ikke blander to personer.
- Med valgt »mig« holdes slægtskabslinjens plads, fra siden tegnes. Fejler baggrundshentningen, forsvinder kun linjen: ingen fejlside, ingen
  `LangsomBesked`.

**Tests:** far → søn viser aldrig en ufuldstændig familie; hurtigt klik A → B → A; fokus og rulning som i `router-historik.spec.ts`; fejl i baggrunden.
**Færdig:** `npm run test -w web -- PersonSide SlaegtskabsLinje Folgesvend`

## Opgave 10: livsrejsens kort af personens egne steder

**Filer:** `web/src/data/kreds.ts` (`loadGeo`), ny `web/src/data/kredsGeo.ts` med test.

- Samme svarform som `AppModel.loadGeo`, så effekten i `Folgesvend.tsx` kun skifter til `sideModel` (opgave 8). Den henter stedfakta for personens poster, vielser i hendes familier,
  de steder og deres direkte overordnede steder (ét opslag; et punkt lånes kun ét led op), datoer og detaljer med `hentGeoDatoer` og `hentGeoDetaljer`, og kalder `buildGeo` uden godser.
  Godsernes punkter indgår ikke i `lifeJourney`.
- Samme kolonner fra `place` som `model.ts`.

**Tests:** samme `lifeJourney` som den fulde model for alle i facitfilen (steder føjes til data); fejl → `fejl: true`; antal kald afhænger ikke af n.
**Færdig:** `npm run test -w web -- kredsGeo`

## Opgave 11: hent kredsen, før appen er klar

**Filer:** ny `web/src/data/tidligKreds.ts` med test, `web/src/start.ts`, `web/src/data/useKreds.ts`, `web/src/data/public.ts`,
`web/scripts/byg.test.mjs`, `web/src/__tests__/start.test.ts`.

- **`start.ts` er allerede den lille første fil;** der laves ikke en til. Den kalder `begynd()` før `import('./app')`. Kaldene er `public_person_kreds`
  og `narrative_record_contract_version`, med `fetch` og den offentlige nøgle, skrevet som `.rpc('…')` på en lille hjælper, så paritetstesten ser dem.
- Kun på `/person/<tal>`, og kun uden gemt login: ingen `sb-…-auth-token` i `localStorage` og intet loginsvar i adressen (`#access_token`, `?code=`).
  Kan `localStorage` ikke læses, startes der ikke.
- **Overlevering:** appen importerer samme modul. Bygget lægger det i startfilen, som `parseFolgesvendPath` i dag, så der er ét eksemplar.
  `tag(id)` giver svaret én gang. `hentKontraktVersion` i `public.ts` bruger det tidlige versionsnummer, hvis det er der, og spørger ellers selv.
- **Appen afgør det selv igen:** svaret bruges kun, når `sessionKlar` er sand og der ingen bruger er. Ellers kasseres det. En fejl giver »intet svar«, og
  appen spørger selv.
- **Biografien hentes af appen, ikke herfra** (se »Afvigelser«, punkt 4, og målingen i opgave 5). Personens poster kendes ved appens start, så hentningen begynder da.
- `byg.test.mjs`: loftet på startfilen går fra 3 til 5 kB, som specen siger. »Ingen almindelige imports« og »ét `import()`« står uændret.

**Tests:** gemt login, login-link og `localStorage`-fejl → intet kald; gæstesvar kasseres ved bruger; fejl når aldrig læseren; svaret bruges kun én gang.
**Færdig:** `npm run build -w web && node --test web/scripts/byg.test.mjs && npm run test -w web`

## Opgave 11a: vis biografien, før resten er slået op

**Filer:** `web/src/data/public.ts`, `web/src/data/personDetaljeCache.ts`, `web/src/components/PersonSide.tsx` og deres tests.

- I dag venter biografien på embedernes og godsernes navne og for personer uden bognummer også på `fetchProveniens` (flere kald efter hinanden). Teksten
  vises nu, så snart den er hentet; embeder, besiddelser og kilder kommer bagefter, som billederne gør i dag (`mediaSenere`).
- Pladsen til det senere holdes med »Henter …«, og siden siger aldrig »ingen embeder«, før svaret er der. En fejl i det senere vises for sig og sletter
  ikke teksten. CLS under 0,1.

**Tests:** teksten vises, mens navneopslaget venter; fejl i navneopslag og proveniens; klik videre, før det senere er landet; cachen gemmer hele svaret.
**Færdig:** `npm run test -w web`

## Opgave 12: browserprøver, måling, review og PR 2

**Filer:** ny `web/e2e/person-kreds.spec.ts`, de specs, der åbner en personside, `web/scripts/designtour/mockdb.mjs`.

- Browserprøver: gæst direkte på en person; funktionen mangler (`PGRST202`) → samme side via fuld model; login undervejs; login i anden fane; klik videre
  og tilbage; kortet; en prøve mod den byggede udgave (`playwright.byg.config.ts`), hvor det tidlige svar bruges, og CSP ikke blokerer det.
- Måleplanen nedenfor, uafhængigt review, `CI=1 PLAYWRIGHT_PORT=5293 npx playwright test` fra `web/`. **mobil:** ikke relevant, ingen nye kald i appen.
- Efter PR 1's DDL kan siden ses med rigtige data på en `preview/`-gren.

---

## Måleplan

Lokal database med opdigtede personer, bygget udgave med komprimering, samme net og processor som del A's måling, maskinen i ro, median af 5, før og efter
skiftevis i samme kørsel.

| Måles | Ved | Krav |
|---|---|---|
| LCP, første gang navnet ses, CLS | én post; flere poster; uden portræt, så biografien kan være største element | ≤ 2,5 s; CLS < 0,1 |
| Kald og hentet mængde, også efter rulning til kortet | 2.000 og 20.000 personer | samme antal kald; mængde ± 5 % |
| Et indlogget medlem direkte på en person (ingen tidlig start) | 2.000 | tallet oplyses; langsommere end i dag er en fejl |
| Klik til næste person | 2.000 og 20.000 | navn straks, familie ≤ 0,5 s |
| Forside, slægt, »Er vi i familie?« | 2.000 | ikke langsommere end før |

Biografiens tid afgøres allerede i opgave 5. Holder kravet ikke i den endelige måling, findes årsagen, og tallet står i PR'en.

## Vagter, der følger med

Hver liste udvides med den nye post. Ingen kontrol fjernes eller gøres løsere, for de er de eneste, der opdager et kald eller en rettighed for meget.

| Vagt | Bliver rød, fordi | Følger med ved |
|---|---|---|
| `c1` i `db-verify.sql` | to nye funktioner, gæster kan kalde | to linjer på listen + `decisions.md` |
| `$verify_redaktoer_ser_levende$` | bliver ikke rød af sig selv | hjælpefunktionen føjes til, så dens gate også er låst |
| `test_ci_sql_r_coverage.py` | nye SQL-tests uden plads | trin i `ci.yml`; den afløste på `ikke-i-ci.txt` |
| `paritet.test.ts` | nyt databasekald kun i web | en `web(…)`-post med grund |
| `byg.test.mjs` | startfilen vokser | 5 kB fra specen; de øvrige krav står |
| `Folgesvend.*.test.tsx`, `PersonSide*.test.tsx`, personsidens browserprøver | kender ikke kaldet | `kredsSvar.ts`; påstandene om siden ændres ikke |
| Listen over biografilæsere (`classified_direct_readers`) | **skal forblive grøn** | ingen ny fil må læse biografier |
| Enheden `slaegtled-gemt-622` | **skal forblive grøn** | den nuværende koordinatfunktion røres ikke |

## Afvigelser fra specen

1. **»Søskende er ikke med« og regel 2 siger hver sit.** Personens fødselsfamilie er en af hendes familier. Her sendes kun forældrene og de børn, der
   allerede er i kredsen. Kontrollen af sammenfoldning ser på forældre og ægtefæller, ikke på søskende.
2. **»Forældre ukendt« udelades.** Kun stamtræet bruger den.
3. **Stifterens personrække udelades.** Kun id og nummer bruges.
4. **Biografien hentes ikke i den tidlige fil.** Listen over filer, der må læse biografier, er en del af en funktion i databasen og kontrolleres mod
   koden; en ny fil på den kræver en ændring i prod. Opgave 5 måler, om det alligevel er nødvendigt; i så fald kommer linjen med i
   samme blok. Opgave 11a fjerner først den ventetid, der kan fjernes uden.
5. **Ingen opslag af navne til billedtekster.** Billedteksterne bruger ikke personnavne fra modellen, og kortets personer er i kredsen. Personlinks i
   biografien bærer selv deres tekst og id; peger linket på en kopi, finder den næste side det rigtige id, som ved et delt link.
6. **Den kendte rest er bredere, end specen skriver.** Afvises en gruppe i yderste ring kun med hele slægten i hånden, foldes den i kredsen. Fordi en
   gruppes forældre sammenlignes efter forældrenes egen foldning, kan det også afgøre, om en vist forælder eller ægtefælle foldes. Personsiden kan så
   samle to poster, som stamtræet viser hver for sig. Der vises ingen flere oplysninger. I dag afvises ingen gruppe for gæster.
7. **`loadGeo` findes på kredsen,** men er dens egen og henter kun personens steder.

## Kræver projektejerens ja

Punkt 2 er afgjort. Punkt 1 afgøres før prod-DDL. 3-5 er til orientering.

1. **To nye funktioner, gæster kan kalde.** Samme oplysninger som i dag, men en ny indgang.
2. **Første klik fra en personside til stamtræ eller søgning venter** på den fulde model (ca. 2 s på telefon). I dag er den hentet i forvejen, og
   klikket er straks. **Accepteret af projektejeren 2026-12-23;** del C fjerner det for søgning.
3. **Har læseren valgt »Det er mig«,** kommer slægtskabslinjen og mærket i sidehovedet lidt efter resten. Pladsen holdes.
4. **Redaktørens personside venter på rollen,** før den fulde model hentes. I dag begynder hentningen straks. Det koster ét kort opslag ved en direkte
   åbning. Alternativet er at hente hele modellen for alle indloggede og kassere den for medlemmer.
5. **Den kendte rest** i punkt 6 ovenfor.

## Risici

| Risiko | Kontrol |
|---|---|
| En gæst får en person eller et nummer for meget | INVOKER; samme gate; sammenligning række for række for alle roller, også under ombygning |
| Kredsen viser noget andet end den fulde model | samme HTML for hver testperson; samme byggetrin i koden |
| En redaktørs eller tidligere brugers kreds bliver stående | `glem()` i alle fem veje; test for login, logout og anden fane |
| Klienten kommer i prod før funktionen | fuld model som i dag; browserprøve med `PGRST202` |
| Trin 3 ændres, efter denne gren er skrevet | `foer.sql` kræver den kendte krop; upgrade-testens base skiftes |
| Alias, karantæne eller store familier rammer loftet | fuld model; største familiekreds i ét led er i dag 30, loftet er 600 |
| Den tidlige hentning trækker fælles kode ind i startfilen | `byg.test.mjs`: størrelse, ingen imports, ét `import()` |
