# Personsiden lige så hurtig for et medlem som for en gæst (#622)

> Status: rettet efter review (GO med rettelser). Bygger på [personsiden henter kun sine egne data](2026-12-22-egne-data-622-design.md).

## Problemet

Hele hjemmesiden skal bag betaling, så næsten alle læsere bliver logget ind. I dag er de langsommere end gæster. Målt lokalt med 2.000 opdigtede
personer på en simuleret telefon med langsomt net:

| | Navn | Biografi |
|---|---|---|
| Gæst | 1,9 s | 2,4 s |
| Medlem | 2,5 s | 3,3 s |

Startfilen henter gæstens person og biografiens kontraktversion, mens appen er på vej. For et medlem springes begge over. Når appen er landet, venter siden på
fire ting efter hinanden: login (`getSession`), rolle (`profiles`), person (`public_person_kreds`) og, før biografien, kontraktversionen.

Et login gælder i en time. Er det udløbet, skal Supabase-klienten først forny det. Der er altså to slags medlemsbesøg: med gyldigt login og med udløbet login
(tilbage næste dag). Ved udløbet login slår siden desuden rollen op **to gange**: hændelsen `TOKEN_REFRESHED` kommer før svaret på `getSession()`, og lytteren
tror, at brugeren er skiftet.

## Løsningen: tre trin, målt ét ad gangen

### Trin A: kontraktversionen hentes altid tidligt

`narrative_record_contract_version` er ens for alle læsere og åben for gæster. Startfilen henter den på alle personsider med den offentlige nøgle, uanset login.
Hjælper begge slags medlemsbesøg.

### Trin B: rolle og person hentes samtidig, og kun én gang

- **Én plads til det tidlige svar:** `tidligKreds.ts` gemmer `{ id, bruger, svar }`. Startfilen fylder den (gæst, trin C). Appen fylder den, så snart `getSession()`
  har svaret, og opslaget stadig er det nyeste.
- **`useKreds`' tilstande røres ikke.** Den tager først svaret i `henter`, altså når rollen er kendt, og intet login eller logout er i gang, med
  `tag(id, bruger)`. Et svar, der lander før rollen, bliver liggende. Redaktøren tager det aldrig. `tidligRef` husker også brugeren.
- **Id og login er et par:** rolle- og personkaldet sender `access_token` fra samme `getSession()`-svar som brugerens id. Ellers kunne et skift i en anden fane
  give en anden brugers svar under det første id.
- **Lytteren:** en hændelse om samme bruger, som opslaget allerede gælder, eller en, der kommer, før det nyeste opslag har læst loginet, starter ikke et nyt.
  `SIGNED_OUT` og en anden bruger virker som i dag.
- **Fejl er ikke »gæst«:** svarer `getSession()` med en fejl (fornyelsen mislykkedes på nettet), vises den kendte fejl med »Prøv igen«. I dag ligner det en gæst.

### Trin C: startfilen bruger et gyldigt, gemt login

- **Hvornår:** kun når lageret har præcis klientens egen nøgle (samme formel, låst med en test mod klientens `storageKey`), og indholdet har `access_token`,
  `refresh_token`, `user.id` og et `expires_at`, der er mindst 90 sekunder ude i fremtiden (klientens egen grænse). Alt andet er »ved ikke«, og person og rolle
  hentes ikke. Startfilen fornyer aldrig et login.
- **Rollen** hentes samtidig og bruges højst én gang, kun for samme bruger. `200` med én række er rollen; `200` med ingen rækker er »medlem«, som i dag, for id og
  login er læst fra samme objekt. Enhver fejl betyder, at appen spørger selv. »Prøv igen« genbruger den aldrig.
- **Overlevering:** `tag(id, bruger)` giver kun svaret til samme bruger, og kun én gang.

## Det må ikke ske

| Fare | Værn |
|---|---|
| En læser ser en andens svar | svaret bærer brugerens id, id og login er læst sammen, `tag` sammenligner, og `glem()` rydder; test for gæst til medlem, medlem til gæst og A til B |
| En redaktør bliver til medlem ved et udfald (review 37 W6) | kun et rigtigt svar tæller; fejl og 401 giver rollefejlen |
| Siden vises, før rollen er kendt | tilstandene er uændrede; test, hvor personen lander først, også som »brug den fulde model« |
| Loginet sendes et forkert sted hen | kun til `VITE_SUPABASE_URL`; aldrig i adressen, loggen eller en fejlbesked |
| Telefonens ur går forkert | bagud: loginet afvises (401) og giver rollefejlen, som i dag. Foran: startfilen gør intet |
| Startfilen vokser | loftet på 5 kB i byggeprøven står |

Adgangen ændres ikke: databasens regler afgør hver række for den bruger, der spørger.

Kendt fra før og ikke rørt her: en side, der vågner fra browserens lager efter et logout i en anden fane, får måske ikke besked om det.

## Fravalgt

- **Personen vises, før rollen er kendt.** En redaktør ville se siden skifte grundlag under sig.
- **Rollen i selve loginet** (custom claim). Kræver en ændring i Supabase Auth og forsinker en rolleændring med op til en time.
- **Gemt svar fra sidste besøg.** En person, der siden er blevet skjult, kunne blive stående.

## Færdig, når

- Målt efter hvert trin, fem gange, median: gæst, medlem med gyldigt login, medlem med udløbet login, medlem uden række i `profiles` og redaktør; navn, biografi, CLS,
  antal kald og antal kald efter hinanden før navn og før biografi.
- Medlem med gyldigt login: navn og biografi højst 0,2 s efter gæsten. Medlem med udløbet login: ét rollekald og ét personkald, og rolle og person samtidig.
- Gæst og redaktør er ikke langsommere.
- Sparer trin B eller C under 0,2 s på både navn og biografi for den slags besøg, det er til for, bygges det ikke. Rettelsen af det dobbelte opslag beholdes.
- Test af `TOKEN_REFRESHED` og `SIGNED_IN` under opslaget, eget login og logout, rollefejl med hentet person, 90-sekunders-grænsen og manglende felter.

## Resultat (24/12)

Målt på den lokale stand (2.000 opdigtede personer, telefon med langsomt net), median af seks: navn / biografi i sekunder.

| | før | A | B | C (slut) |
|---|---|---|---|---|
| gæst | 1,8 / 2,3 | 1,8 / 2,4 | 1,8 / 2,3 | 1,8 / 2,4 |
| medlem, gyldigt login | 2,4 / 3,3 | 2,5 / 3,0 | 2,2 / 2,7 | 1,8 / 2,4 |
| medlem, udløbet login | 2,8 / 3,7 | 2,9 / 3,4 | 2,4 / 2,9 | 2,4 / 2,9 |
| redaktør | 3,2 / 3,3 | | | 3,1 / 3,1 |

Et medlem uden række i `profiles` følger samme vej med samme antal kald og er dækket af test, ikke målt for sig. LCP ved udløbet login er 2,9 s, over målet
på 2,5 s: et nyt login skal hentes først, og startfilen må ikke forny det (to steder, der fornyer, kan ødelægge hinandens login).

Reviewet tilføjede: data fra et tidligere login glemmes, når det nye er læst; et login, der ikke kan fornys, har sin egen besked; »Log ud« sletter det også.
