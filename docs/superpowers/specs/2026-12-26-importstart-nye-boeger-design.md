# Importstart til nye bøger: design

> **Status:** andet udkast 26/12, efter en uafhængig gennemgang; ikke bygget. Prøveimporten af DAA 1948 er grøn, og 7b er udgivet. Databaseændringens egen PR kommer først, se »Før byggeriet«.
> **Hører til:** plan C, opgave 11 (`docs/superpowers/plans/2026-12-24-bardenfleth-c-importvaerktoejer.md`). Første brug: Bardenfleth (DAA 1948), derefter Ahlefeldt (DAA 1929).
> **Roadmapmål:** næste udgave gennem den fælles importvej. **Erstatter:** et nyt, håndskrevet importprogram for hver bog.

## Mål

Projektejeren kan føre en ny bog i prod med ét program og de samme værn som 7b: et ja ved hvert skrivetrin, ingen overraskelser i forhold til
prøveimporten, skjult til udgivelsen og en vej tilbage. En ny bog kræver en opsætningsfil og en facitfil, ikke ny kode.

**Ikke et mål:** at køre uden et menneske, at ændre 7b's importforløb eller at oprette de ægtefæller, bogen ikke navngiver brugbart.

## Tre veje

| Vej | Fordel | Ulempe |
|---|---|---|
| A. Kopiér 7b's program og ret til | hurtigt | to sæt værn, der glider fra hinanden; et tredje til næste bog |
| **B. En ny klasse, der arver fra 7b's `Importstart` (valgt)** | prøven og den rigtige import deler trin, og 7b's ja, autorisation og låse genbruges | alt i 7b's klasse, der er bundet til 7b, skal erstattes, og det skal bevises |
| C. Lad `Proeve` køre mod prod med et flag | mindst kode | prøveprogrammets vigtigste værn, »kan ikke køre mod prod«, forsvinder |

## Opbygning

```
ims.Importstart            7b's program; konstanterne bliver til felter, når 7b's frist er udløbet
  └─ Bogimport             det, prøven og den rigtige import er fælles om
       ├─ Proeve           kun lokal kopi: må lægge udkastet i, spørger ikke, laver facit
       └─ Bogstart         prod eller lokal kopi: alle værn, sammenligner med facit
```

- **7b's fil ændres først, når 7b's fortrydelsesfrist er udløbet.** Konstanterne bliver da til felter på klassen, uden at 7b opfører sig anderledes. Uden den ændring måtte netop `skjul` og `fortryd`
  kopieres, og så var vi tilbage ved vej A. Skal 7b udgives igen efter et skjul, køres det fra 7b's eget commit, fordi det kræver 7b's kodesum.
- **Bundet til 7b** er mere end `NOEGLE`: `GRUPPER`, `ARTER`, `SIDER`, `UDEN_PERSON`, `PROFIL_ARG`, `RUNBOOK`, kilde-id 1, reglen om nul levende, `tilstand.sql` (rygradsprofilens id og tællingen af alle
  kandidatkørsler), `backup()` og `kode_sha()`. De bruges af `overgangsmanifest`, `overgang`, `fortryd`, `roerte_biografier`, `udfoer`, `tjek_raekkefoelge`, `rygrad`, `tjek_antal`, `status` og `main`.
  En prøve læser klassens kildekode og fejler, hvis `Bogstart` kan nå en metode, der bruger 7b's værdi.
- **`Bogimport`** har kun det, der er ens: argumenter, `l1a`-løkken, `placering`, `relationspersona`, `erklaeringer` og `forbindelser`. `skriv_trin`, `udsted`, `opret` og `indlaes` er forskellige.
  En prøve kræver, at `Bogstart.skriv_trin` er 7b's metode og ikke `Proeve`s.
- `Bogstart` har sin egen `tilstand.sql` med importens egen rygradsprofil og kun importens egne kandidatkørsler.
- Navnet på basen i S3-manifesterne er `lokal-<base>` på en kopi og `prod` i prod, aldrig `lokal-None`.

## Trin

| Trin | Skriver | Kræver ud over et ja |
|---|---|---|
| `klargoer` | nej | kopierer opsætning, kilder, modellens svar, håndsvar og kortsvar til den private mappe; summerne er facits |
| `--foer` | nej | se næste afsnit |
| `opret` | kilden, relationsprofilen, profilerne, importen | ingen import med samme nøgle, eller én, der er `forberedt` og tom |
| `kilder`, `laesning`, `placering` | bogens tekst, svar og placeringer (privat) | 0 modelkald; netop facits afvigelser og svar i krydstjekket |
| `kandidater` | kandidatkørslen | advarslen om, at databaseændringen ikke kan rulles tilbage bagefter (som 7b) |
| `personer`, `aegtefaeller`, `familier` | personer og familier, alle skjulte | gyldige svar på alle kort; dødslisten er den godkendte |
| `kontrol` | nej | importen er `skrevet` eller `skjult igen` |
| `udgiv` | gør synlig | frisk sikkerhedskopi; `kontrol` køres af `udgiv` selv og skal være grøn |
| `skjul`, `fortryd` | tager tilbage | kun rigtig base, rigtig import og et ja (som 7b) |

`udgiv` kører `kontrol` i samme kald, så der ikke findes et gammelt grønt svar at stole på. Mellem kontrollen og skrivningen gælder 7b's binding til importens status og overgangsnummer.

### Afbrydelse og fortrydelse

- `opret` er flere transaktioner. Hver af dem kan køres igen: findes rækken med samme indhold, går programmet videre; er indholdet et andet, stopper det.
- Andre trin genoptages som i 7b: det, der er skrevet, skrives ikke igen.
- Afviger antallene midt i forløbet, køres intet mere. Vejen tilbage er `fortryd`, som også virker på en delvist skrevet import.
- En fortrudt import kan ikke begyndes igen med samme nøgle. Det er en ny aftale med projektejeren og ligger uden for dette design.

## Nulevende

7b's regel er, at ingen af importens personer må være levende. Det gælder ikke her: DAA 1948 har seks poster, der kan leve i dag. De oprettes som levende og private, og deres biografier
udgives ikke. Reglen erstattes derfor af en strengere, ikke af ingen:

1. Facit bestemmer **hvilke** poster der må være levende. Før `personer` er der ingen; efter `personer` og resten af vejen skal mængden være præcis den samme. En levende person uden egen post stopper.
2. Før `udgiv` køres `udelukkede-navne.sql`: nævner en tekst, der udgives, en af dem? I dag stopper scriptet ved det første træf. Er der træf, forelægges antallet for projektejeren før importen, og et
   godkendt træf bindes til tekstens og postnøglens sum, ikke til et antal. Et andet eller nyt træf stopper `udgiv`.
3. Efter `udgiv` køres `udelukkede-synlighed.sql` som gæst og som medlem. Medlemmet er en testkonto uden særlige rettigheder, som projektejeren peger på; dens id står i den private
   mappe. Kan bare én række om dem ses, siger programmet »kør skjul«. Kopiprøven skal have kørt det samme, før facit kan laves.
4. Det ventede antal biografier er dem, importen har oprettet, minus de levendes. 7b's regnestykke ville melde fejl efter en rigtig udgivelse.

## Dødslisten

Projektejeren ser hver person, der regnes for død uden en sikker dødsdato. Listen dannes af `private.doedsgrundlag_for_persona` og skrives som sorterede linjer med `persona_key` og grundlagets sum.
Ingen af dem rummer id'er fra basen, så kopi og prod kan sammenlignes. Listen sammenlignes **før** `personer` og, når ægtefællernes personaer findes, igen **før** `aegtefaeller`. Ved
`udgiv` ville det være for sent: da er de allerede skrevet som døde.

## Facit

Den gentagne prøveimport skriver en facitfil med:

- summen af koden, bogfilen, opsætningen, kilderne, alle svar og positivlisten
- summen af alle funktioner i `public` og `private`, som kopien har efter alle bogens databaseændringer
- antal pr. trin som summer med salt (forskellen mellem to trin røber ellers, hvor mange der kan leve; tallene står i prøvens private måling), og hvor længe hvert skrivetrin tog
- summen med salt af listen over dem, der kan leve (ikke antallet), dødslistens sum og summen af hvert godkendt navnetræf
- antallet af samme-person-forbindelser og af børn med én og ingen forælder
- barn, forælder og sum for hver afvigelse, `ikke_par` har svaret på, og postnøgle og grund for hver erklæret vielse uden navn; selve vielsens nøgle er bundet til importens id og dannes igen i prod
- ægtefæller, der svares som en kendt person eller ikke oprettes: antal og grund. De forklarer forskellen mellem vielser og oprettede ægtefæller, som ellers gør kontrollen rød

Filen rummer ingen navne og ligger i repoet ved bogfilen, så den bliver reviewet. Repoet er offentligt, og en sum over få af bogens postnøgler kan gættes. Listen over dem, der kan leve, ligger derfor kun i
den private mappe; saltet til summen ligger også kun dér.

Er en post sprunget over, eller er en kontrol rød, laves der intet facit. En afvigelse i prod kan ikke godkendes ved terminalen.

**Koden** er alt, programmet kan nå, begyndt i dets egen fil: skillens scripts, `tools/7b-importstart`, `tools/ny-udgave` og `tools/afgoerelsespakke`, plus bogfilen, dens profiler og databaseudkastet. 7b's
`kodefiler()` ser ikke `tools/ny-udgave` og kan ikke genbruges.

## Databaseændringen

- `Bogstart` lægger den **aldrig** i. Den er sin egen PR og sit eget ja.
- Pinlisten dækker de bestående funktioner, udkastet ændrer. De nye, bl.a. `private.doedsgrundlag_for_persona`, regnes ud af udkastets egen tekst, så ingen liste kan blive forældet. Bygget i `Proeve.udkast`.
- `Proeve` kan køre på en kopi, der allerede har ændringen fra prod: er alle ændrede og nye funktioner udkastets, lægges intet i. Det, der ikke er funktioner, dækkes ikke af den kontrol. Bygget.
- Er en funktion i prod ændret siden kopien, stopper `Bogstart`, og prøveimporten gentages.

## Før-kontrol

Punkt 1-3 kontrolleres igen før **hvert** skrivetrin, så en ændring fra en anden session mellem to trin bliver set.

1. Koden er facits, og arbejdsmappen er ren.
2. Kilder, svar, positivliste og opsætning er facits.
3. Alle databasens funktioner er facits.
4. Sikkerhedskopien er frisk (`kraev-frisk`, `docs/runbooks/sikkerhedskopi.md`). Også før `udgiv`.
5. Ingen anden import er åben, der er netop én redaktør, og rollen har sine rettigheder.
6. Runnerens forbindelse må skrive og har 15 minutters tidsgrænse.
7. Forbindelsen til prod kontrollerer serverens certifikat: altid `verify-full` med `tools/sikkerhedskopi/supabase-ca.crt`, uanset `SUPABASE_SSLMODE`. 7b's `importstart.py` nøjes med `require`; det arves ikke.

## Tid

- **Alle** trin, også `udgiv`, kører med 15 minutters tidsgrænse. I 7b har kun `skjul` og `fortryd` den.
- `private.import_daekning` må kun kaldes med `SET LOCAL enable_nestloop=off`: 0,27 s mod 58-219 s uden, målt på DAA 1948.
- Grænsen gælder pr. sætning, ikke pr. trin. Skrivningen af navne og datoer (`s7a`) tog 54 minutter i én transaktion på DAA 1929. To årsager er fundet: et opslag, der læste alle fortolkninger, og som
  også ville ramme prod (rettet i databaseudkastet), og forkert statistik efter prøven, som kun ses, når basen er tom i forvejen. Med rettelsen og uden årsag to tog trinnet 323 sekunder.
- `s7a` tidsmåles på en kopi af prod før hver import. Tager et trin på kopien mere end 5 minutter, stopper `Bogstart` før det, medmindre facit har en aftalt tid for netop det trin.

## Kort, der ændrer sig

- Svarene fra kopien lægges i prod som i 7b: arket bygges igen mod prod, og et svar bruges kun, når spørgsmålet er det samme. Pakken skal bestå `tjek_svarpakke` uden undtagelsen for lokale kopier.
- Har nogen rettet en kandidat siden kopien, stilles spørgsmålet igen. Programmet gætter ikke: det skriver et nyt ark og stopper. Nye svar ændrer antallene, så prøveimporten gentages på en frisk kopi.
- Et svar må ikke pege på en person fra en anden import, der stadig kan fortrydes. Ellers ville den ene import spærre for den andens fortrydelse.

## Øvrige persondata

- Skærmen viser kun antal, koder og postnøgler. Alt andet ligger i bogens private mappe med adgang kun for ejeren.
- Programmet har ingen vej til et modelkald (`intet_kald`).

## Færdigbevis

1. Den opdigtede bog går gennem `Bogstart` på en lokal kopi fra `klargoer` til `udgiv`, `skjul` og `fortryd`, med facit fra `Proeve` på samme bog. Bogen har mindst én post, der kan leve, én, der er en
   kendt person, én vielse uden brugbart navn, ét `par` og ét `ikke_par`.
2. Hvert værn har en prøve, der viser, at det stopper: forkert kode, ændret kilde, ændret svar, ændret databasefunktion, gammel sikkerhedskopi (også ved `udgiv`), forkert antal, en levende for meget og en for lidt,
   flere navnetræf, rød kontrol, ændret dødsliste, sprunget post og et kortsvar, der peger på en fortrydelig import.
3. Hvert skrivetrin har en prøve, der viser, at det uden en terminal ikke kan skrive i prod.
4. Hvert trin er afbrudt midtvejs og genoptaget, også mellem transaktionerne i `opret`.
5. 7b's egne prøver er grønne, og en publiceret 7b-import kan skjules og fortrydes på en base, hvor databaseændringen er lagt i; den ændrer funktioner, fortrydelsen bygger på.
6. DAA 1948 og DAA 1929 er kørt igennem på hver sin friske kopi.

## Hvad der rammer prod

Intet, når koden merges. Hver kørsel mod prod kræver projektejerens særskilte ja til databaseændringen, til importen og til udgivelsen, og en ny post i `docs/decisions.md`.

## Før byggeriet (tilføjet 26/12 efter den grønne prøveimport)

- **7b kan fortrydes til og med 9/1-2027.** Indtil da ændres 7b's fil ikke. Vejen tilbage (`skjul`, `fortryd`) skal være bevist for bogens egen nøgle, før noget skrivetrin tilbydes i prod.
- **Den grønne kopi kan ikke give facit.** Prøveprogrammet målte hverken antal eller tid pr. trin, og kodesummen ændres, når `Bogstart` kommer til. Facit kræver en ny, frisk kopi og en testkonto.
- **Dødslisten** sammenlignes lige før kædetrinnene `s5` og `s6`, ikke ved gruppernes grænse: ægtefællernes personaer oprettes inde i gruppen `aegtefaeller`. Godkendelsen er bundet til de sorterede
  linjer, ikke til den viste side, for siden kan ikke dannes, før personerne findes. Ægtefællens nøgle består af postens og tekststykkets plads i bogen og er derfor ens på alle kopier.
- **Dødslisten skal også vise** dem, der kun er døde på et bekræftet dødsår og ikke har et eget, sikkert fødselsår. En andens dødsår, som reglerne ikke genkender, kan kun ses dér.
- **Kildens id** var 7 på kopien, men kan blive et andet i prod. Ingen sum i facit må afhænge af det.
- **7b-bundne værdier** findes også uden for navnene: kilde-id 1 i `opret.sql`, `relationspersona` og `laesning`, og profilens id i `tilstand.sql`. Prøven af, hvad `Bogstart` kan nå, skal dække dem.
- **R's forbindelse** sætter ikke selv `sslmode`. `verify-full` og certifikatet skal derfor stå i miljøet (`PGSSLMODE`, `PGSSLROOTCERT`), og en prøve skal vise, at de når frem til R.
- Programmet prøves aldrig med målet `prod` under byggeriet, heller ikke med `--foer` eller `--status`; prod-grenen prøves med attrapper.

## Kan først afgøres på en kopi

- Om summen for en `ikke_par`-afvigelse er den samme på to kopier. Er den ikke, bindes den i stedet til barn, forælder og forskel.
- Om funktionernes sum er ens i prod og på en kopi lavet af sikkerhedskopien.
