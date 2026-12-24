# Personsiden lige så hurtig for et medlem som for en gæst (#622)

> Status: til review. Bygger på [personsiden henter kun sine egne data](2026-12-22-egne-data-622-design.md).

## Problemet

Hele hjemmesiden skal bag betaling, så næsten alle læsere bliver logget ind. I dag er de langsommere end gæster. Målt lokalt med 2.000 opdigtede
personer på en simuleret telefon med langsomt net:

| | Navn | Biografi |
|---|---|---|
| Gæst | 1,9 s | 2,4 s |
| Medlem | 2,5 s | 3,3 s |

Gæstens person hentes af startfilen, mens appen er på vej. For et medlem springes det over, og siden venter på tre ting efter hinanden, når appen er landet:
login (`getSession`), rolle (`profiles`) og person (`public_person_kreds`).

Et login gælder i en time. Er det udløbet, skal Supabase-klienten først forny det. Der er altså to slags medlemsbesøg: med gyldigt login (videre fra
et link eller en ny fane) og med udløbet login (tilbage næste dag). Begge skal måles.

## Løsningen i to dele

### Del 1: appen spørger om rolle og person samtidig (begge slags besøg)

Så snart loginet er kendt, hentes personen, mens rollen slås op. Svaret **vises først, når rollen er kendt**, og kun hvis den ikke er redaktør; en
redaktør får den fulde model som i dag. Det sparer én ventetid, også efter en fornyelse.

- `currentSession()` deles, så brugerens id er kendt før rollen. `useKreds` får `bruger` (id, `null` for gæst, `undefined` for ukendt) i stedet for `gaest`.
- Tilstandene i `useKreds` er uændrede: siden er i `venter`, til rollen er kendt. Kun hentningen starter før.
- Et svar hører til den bruger, det er hentet for. `glem()` kasserer det ved ethvert sessionsskift, som i dag.

### Del 2: startfilen bruger et gyldigt, gemt login

Startfilen henter personen **med medlemmets eget login** og slår samtidig rollen op.

1. **Hvornår:** kun når lageret har præcis den nøgle, Supabase-klienten selv bruger (`sb-<projekt>-auth-token`), og den kan læses, har `access_token` og
   `user.id` og er gyldig i mindst 90 sekunder endnu (klientens egen grænse for fornyelse). Alt andet er »ved ikke«, og der hentes intet: delte nøgler,
   login midt i et forløb, loginsvar i adressen, ulæseligt indhold. Startfilen fornyer **aldrig** et login; det kan kun klienten uden at ødelægge det.
2. **Overlevering:** svaret gemmes sammen med brugerens id. `tag(id, bruger)` giver det kun, når appens eget login er **samme bruger**, og kun én gang.
   Ellers kasseres det. Det gælder alle retninger: gæst til medlem, medlem til gæst, medlem A til medlem B.
3. **Rollen:** bruges kun, når svaret er præcis én række med en rolle, og brugeren er den samme. Enhver fejl eller et tomt svar betyder, at appen spørger
   selv. Et udfald må aldrig gøre en redaktør til medlem (review 37 W6).
4. **Redaktør:** får den fulde model som i dag. Personens svar kasseres.

## Det må ikke ske

| Fare | Værn |
|---|---|
| En læser ser en andens svar | svaret bærer brugerens id; `tag` sammenligner; test for alle tre retninger |
| Logget ud i en anden fane, mens siden henter | appens login er da »gæst«, og svaret passer ikke; `glem()` som i dag |
| Loginet sendes et forkert sted hen | kun til `VITE_SUPABASE_URL`, samme adresse som klienten; aldrig i adressen, loggen eller en fejlbesked |
| Databasen afviser loginet (401) | intet tidligt svar; appen spørger selv og fornyer |
| Startfilen vokser | loftet på 5 kB i `byg.test.mjs` står |

Adgangen ændres ikke: databasens regler afgør hver række for den bruger, der spørger, og ingen ser andet, end de ville have set lidt senere.

## Fravalgt

- **Personen vises, før rollen er kendt.** Hurtigere endnu, men en redaktør ville se siden skifte grundlag under sig.
- **Rollen i selve loginet** (custom claim). Kræver en ændring i Supabase Auth og forsinker en rolleændring med op til en time.
- **Gemt svar fra sidste besøg.** En person, der siden er blevet skjult, kunne blive stående.

## Færdig, når

- Del 1 og del 2 er målt hver for sig: gæst, medlem med gyldigt login, medlem med udløbet login; navn, biografi, CLS og antal kald; fem gange, median.
- Et medlem med gyldigt login er højst 0,2 s efter gæsten. Et medlem med udløbet login er mindst én ventetid hurtigere end i dag.
- **Giver en del under 0,2 s, bygges den ikke.** Del 1 er den enkleste og måles først.
- Gæsten er ikke langsommere, og alle tests af sessionsskift er grønne.
