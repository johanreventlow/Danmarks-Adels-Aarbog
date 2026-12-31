# Navneformer: samme navn, flere skrivemåder — design

Dato: 2026-12-28. Godkendt af projektejeren samme dag. Databasedelen (A-D) er bygget i PR #990; klienterne (E) følger.
Bogens navne står ikke her. Eksemplerne er opdigtede, og personerne nævnes ved nummer.
Reviews: afsnit 9.

## 1. Problemet

En slægt har ét navn i databasen, men bøgerne skriver det på flere måder. `regen_person_visning` sætter slægtsnavnet efter et
medlems navn, medmindre navnet allerede ender på præcis den ene skrivemåde (`slaegtsnavn_suffiks_match`). Derfor bliver
»Ole von Prøveflet« i slægten Prøvefleth til »Ole von Prøveflet Prøvefleth«.

Målt 2026-12-28 på de 2.008 personer, en gæst kan se: 1.217 får slægtsnavnet sat på, og 16 af dem har det allerede.

| Antal | Årsag | Personer |
|---|---|---|
| 2 | en anden skrivemåde | 178, 3616 |
| 14 | navnet er skrevet rigtigt, men står i klammer eller før en parentes eller »til (gods)« | 924-926, 929, 931, 932, 934-938, 952, 954, 955 |

Skjulte personer er ikke talt med.

## 2. Kobling til roadmappen

| Spørgsmål | Svar |
|---|---|
| Roadmapmål | Visning af flere slægter (#622). Det aktive mål (7b) er uændret |
| Led i værdikæden | Publicering: fra godkendt navn til det, læseren ser |
| Leverancetype | Generel. Ingen udgaveprofil og ingen regel for en bestemt slægt |
| Værdi | Læseren ser bogens navn uden gentagelse; en ny slægts skrivemåder er data, ikke kode |
| Færdigbevis | Afsnit 7 |
| Erstatter | Håndrettelse af de enkelte navne |

## 3. Løsningen

### A. En skrivemåde er en oplysning med kilde

Hver skrivemåde er ét faktum af den nye type `navneform` på **den linje, der bærer navnet** (`lineage.slaegtsnavn`): slægtens rod for slægtens
navn, grenen for et navn, kun grenen har. Navn og skrivemåder findes dermed samme sted, og en gren arver begge dele eller ingen af dem.
Linjer har allerede oplysninger på samme måde (`adelsnavn`), og tabellens kommentar har reserveret pladsen til »alternative navne m. evidens«.

- Ingen ny tabel eller kolonne (invariant 2 og 3), kun faktatypen i `vocab`.
- Hver skrivemåde har bog og side. Skriver en bog mere den samme form, lægges en påstand mere på det samme faktum.
- Kun en afklaret konklusion tæller. Oplysninger på linjer er allerede offentlige, så der skal ingen ny adgang til.

**Én skriver, `red_tilfoej_navneform(linje, form, kilde, side)`**, kun for redaktionen. Den kræver, at linjen findes og selv bærer et navn, og afviser en
tom form, en form, der begynder med »von«, »af«, »de« eller et andet småord, og en form, der er linjens eget navn. Findes formen, lægger den
kilden til; er formen taget ud, bliver den gældende igen. De fire almindelige skrivere (`red_opret_fakta`, `red_upsert_fakta`, `red_tilfoej_oplysning`
og `red_edit_oplysning`) afviser `navneform`, som `forældrefamilie` afvises i dag. En trykfejl rettes ved at tage formen ud og oprette den rigtige. Den tages ud med
`red_tilbagetraek_fakta`; begge dele kan fortrydes. Ændringsloggens liste over typer, hvis tekst vises, får `navneform` med.

### B. Ét opslag: hvad hedder personens slægt?

Ny `private.person_slaegtsnavn(person)` giver navnet og skrivemåderne fra den linje, der bærer det (bærer flere linjer samme navn, så alles),
eller intet, når personen har flere forskellige slægtsnavne.
Tre steder bruger det i stedet for at regne selv eller læse det viste navn:

1. `regen_person_visning`, som sætter navnet på.
2. `private.navn_i_log_navne`, som finder og fjerner et navn i ændringsloggen.
3. `private.bogtekst_soegenavne`, som finder en persons navn i bogens tekst.

2 og 3 læser i dag `visning_efternavn`. Den bliver tom for de 16, og så ville en sletning overse tekster, hvor de står med slægtens almindelige navn.
**I de to bliver dagens søgeord stående, og opslaget lægger kun flere til.** Skrivemåderne må ikke sættes ind som slægtens navn i den nuværende
udregning: så ville et almindeligt medlem miste sit eget navn som søgeord.

### C. Én regel: står navnet der allerede?

Ny `private.slaegtsnavn_i_navn(navn, former[])` svarer ja, når navnet ender på en af formerne, enten som det står eller efter disse trin, i rækkefølge:

1. `[` og `]` fjernes; ordet i dem bliver.
2. Parenteser til sidst fjernes: `(\s*\([^()]*\))+\s*$`.
3. »til« med lille og alt efter fjernes, når der ikke står en parentes efter det: `\s+til\s[^()]*$`.
4. Trin 2 igen.

»Ole [Prøvefleth] (Olaus)« og »Ole Prøvefleth til Prøvegaard« har navnet. »Anne Prøvefleth Hansen« og »Karen (gift m. Jens Prøvefleth til
Prøvegaard) til Prøveby« har det ikke og får det sat på som i dag.

Sammenligningen er den nuværende `slaegtsnavn_suffiks_match`, og navnet prøves også ubeskåret. **Det viste navn kan derfor kun miste en gentagelse,
aldrig få noget nyt på.** `visning_navn` og bogens ord, også klammerne, er uændrede.

De nye funktioner i `private` får `REVOKE ALL … FROM PUBLIC, anon, authenticated, service_role`.

### D. Når en skrivemåde ændres

`trg_regen_from_conclusion` og `trg_regen_from_assertion` udvides med `navneform` på en linje. De finder linjens og dens undergrenes medlemmer og
genberegner kun dem, hvor reglens svar ikke passer med det gemte navn, samlet og i id-orden. Det kræver ikke den gamle form, så det virker også
efter en sletning eller en fortrydelse. Målt med 1.300 opdigtede medlemmer:
en ny skrivemåde tager 0,2 sekunder. Kommentaren ved
`lineage.slaegtsnavn`, som fravalgte opslag af hensyn til farten, rettes med målingen.

### E. Søgningen skal følge med

Person 178 og 3616 findes i dag på slægtens almindelige navn, fordi det står dobbelt. Når gentagelsen forsvinder, gør det træf også. Derfor
henter begge klienter skrivemåderne sammen med linjerne, og søgningen regner en slægts navn og skrivemåder for samme ord **for slægtens egne
medlemmer**. En søgning på den ene skrivemåde finder dem, der er skrevet med den anden.

De fælles navneregler i `packages/core` (`formelNavneform`, `navnRummerSlaegtsnavn` og slægtsordene i `editionFacts.ts`) får de samme former gennem én
hjælper, der spejler reglen i C. Den samme liste af eksempler prøver SQL- og TypeScript-udgaven, så de ikke glider fra hinanden.

## 4. Fravalgt

| Mulighed | Hvorfor ikke |
|---|---|
| Ret de 16 navne | Bogens påstande overskrives aldrig (invariant 1), og næste bog giver problemet igen |
| Lad databasen gætte på navne, der ligner | To slægter kan hedde næsten det samme. Søgningen må gerne foreslå; visningen må ikke gætte |
| Skrivemåden på `slaegt` i stedet for linjen | En gren med eget navn ville miste det, når en skrivemåde for hele slægten passede. Fundet i begge reviews |
| En liste i en kolonne | Ingen kilde pr. skrivemåde |
| Egen tabel som stedernes `place_navneform` | Den bærer en detalje pr. sted og en kobling pr. faktum. Det behøver en slægt ikke |
| Linjens `adelsnavn` som skrivemåde | Det er navnet efter en titel. De to skal kunne ændres hver for sig |

## 5. Hvor det kan bruges

**Reglen, der foreslås til `docs/decisions.md`:** en anden skrivemåde af et navn, som en bog bruger, gemmes som faktummet `navneform` på det, navnet hører til.
Steder undtages; de har `place_navneform`. Tilnærmet lighed (`navnevarianter.ts`) bruges kun til søgning og match, aldrig til at vise eller gemme et navn.

| Hvor | Status |
|---|---|
| Navnet på person, i lister og i Redaktionen; sletning; søgning; »Skrives også …« på slægtens side | denne leverance |
| Importen genkender slægtens navn i en ny bog og viser en ukendt skrivemåde til redaktøren | egen opgave, når en bog har brug for det |
| Godser og institutioner med flere navne | muligt med samme faktatype; ikke designet |

**Dækkes ikke:** ægtefællers slægter, der ikke er oprettet i registret; de har ingen linje at hænge skrivemåden på.

**Åbent, før Ahlefeldt importeres:** i en gren med et dobbeltnavn får et medlem, bogen skriver med slægtens korte navn, stadig dobbeltnavnet sat på. Det er
den nuværende regel (specen fra 2026-07-03, afsnit 4.6). Om det korte navn skal være nok, afgøres af projektejeren med bogens egne tilfælde. Svaret
ændrer kun, hvilke former opslaget i B giver tilbage.

## 6. Levering

| Trin | Indhold | Virkning |
|---|---|---|
| PR 1 | Blokken `navneformer` i databasen: A-D | De 14 er rettet, så snart blokken er kørt |
| PR 2 | Klienterne: E, »Skrives også …« og et felt til skrivemåder i Redaktionen (web) | Ingen synlig ændring, før der er skrivemåder |
| Data | Projektejeren opretter de to skrivemåder i Redaktionen med bog og side | De 2 sidste er rettet og kan stadig findes |

PR 1 følger den faste rækkefølge: grøn CI, sikkerhedskopi, generalprøve og DDL fra Mac'en, derefter merge. Blokken står sidst i `db-migrations.sql`. Den
skriver ikke selv i personer. Genberegningen er et eget script efter mønsteret `tests/sql/review37-b2-backfill.sql` og køres i samme transaktion som
blokken: det viser listen, kræver det ventede antal og ruller alt tilbage, hvis det afviger. Den nye skriver får også sin regel i ændringsloggen og sin
plads på klienternes lister over det, der kan fortrydes, i PR 1; ellers bliver CI rød.

**Bardenfleths import kan fortrydes i 14 dage fra 2026-12-28.** Skrivemåden til person 3616 oprettes først, når fristen er gået, eller når projektejeren har
sagt, at importen ikke skal fortrydes; ellers ville en fortrydelse møde en oplysning, importen ikke selv har skrevet.

**Rulles tilbage** ved at gendanne de ændrede funktioner, genberegne og til sidst fjerne de nye. Skrivemåderne kan blive stående.

mobil: databasen følger med af sig selv (`visning_fuldt_navn`). Søgning og slægtsside følger med i PR 2; feltet i Redaktionen kun på web.

## 7. Færdigbevis

1. **Reglen på rigtige navne.** Udført 2026-12-28 på de 1.217 med en tidligere rækkefølge (»til« før parenteser): uden skrivemåder rammes de 14, med de to skrivemåder de 16 og ingen
   andre. Rækkefølgen er siden rettet efter reviewet. Det kan kun give et andet svar for navne med både parentes og »til«, og sådanne var der ingen af på
   listen. Genberegningens prøvekørsel måler den endelige regel på alle, også de skjulte.
2. **`db-verify`, enheden `navneformer`,** med opdigtede navne: hvert trin i C alene og sammen; mellemnavn; gren med eget navn og en skrivemåde på roden;
   person med to slægter; ny, ekstra kilde, valgt om, rettet, tilbagetrukket, slettet og fortrudt skrivemåde; skriverens afvisninger.
3. **Søgeordene i loggen og bogens tekst** er mindst de samme som før for **alle** personer, både uden og med skrivemåder.
4. **Fart:** en ny skrivemåde på den største linje holder sig langt under redaktørens grænse på 8 sekunder (prototype med 1.300 personer: 0,07 sekunder).
5. **Søgning:** person 178 og 3616 findes på begge skrivemåder på web og telefon.
6. **I prod:** en forespørgsel viser, at det gemte navn passer med reglen for alle personer.

## 8. Risici

- **En forkert skrivemåde** skjuler slægtsnavnet hos dem, hvis navn ender på den. Den kan tages ud igen, og navnene kommer tilbage.
- **To redaktører eller en import på samme tid** kan få en fejl (40P01) eller efterlade ét navn, der først rettes ved næste ændring. Med én redaktør kan det
  kun ske under en import; opret derfor ikke skrivemåder imens. Forespørgslen i 7.6 finder et navn, der hænger.
- **Stikprøvekontrollen i identitetsafstemningen** sammenligner fulde navne. Kontrollér, at ingen stikprøve er åben, før navnene genberegnes.

## 9. Reviews

To uafhængige reviews 2026-12-28 (Fable: designet; Opus: databasen, med en prototype på 1.300 opdigtede personer). Begge: godt grundlag, ret til først. Opus har derefter
læst rettelserne: de fleste fund er lukket, og resten, også dem fra den runde, er skrevet ind her. De sidste rettelser er ikke reviewet igen.

| Fund | Hvad der er ændret |
|---|---|
| HØJ: skrivemåden hørte til slægten, men navnet til linjen | Flyttet til linjen (3A) |
| HØJ: sletning af navne i loggen ville overse de 16 | Fælles opslag (3B) og færdigbevis 7.3 |
| Forkert rækkefølge i beskæringen gav falske træf | Ny rækkefølge med præcise udtryk (3C) |
| Ingen kontrol af det, redaktøren skriver, og ingen vej til at skrive det | Egen skriver (3A) og felt (6) |
| To personer kunne ikke længere findes på slægtens navn | Søgningen er med i leverancen (3E, 6) |
| Klienternes navneregler kendte kun ét navn | Fælles hjælper og fælles eksempler (3E) |
| Ændringsloggen viste ikke skrivemåden | Med på listen (3A) |
| Grener med dobbeltnavn | Skrevet som åbent spørgsmål før Ahlefeldt (5) |
| Fortrydelse af Bardenfleths import | Rækkefølge for data (6) |
| Lukkende runde (Opus): skrivemåder som slægtens navn i logsøgningen ville fjerne almindelige medlemmers søgeord | Dagens søgeord bliver; der lægges kun til (3B, 7.3) |
| Lukkende runde: »til« inde i en parentes, udtaget skrivemåde, lister i CI, rettigheder | 3A, 3B, 3C, 6 |
| Samtidige ændringer | Kendt risiko med kontrol (8) |
