# Importstart til nye bøger: design

> **Status:** udkast 26/12, ikke bygget. Bygges først, når 7b's import er udgivet, og den gentagne prøveimport af DAA 1948 er grøn.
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
| **B. Tredje klasse mellem 7b's `Importstart` og `Proeve` (valgt)** | prøven og den rigtige import kører samme trin; kun værnene er forskellige | 7b's fil skal gøres uafhængig af sin egen nøgle |
| C. Lad `Proeve` køre mod prod med et flag | mindst kode | prøveprogrammets vigtigste værn, »kan ikke køre mod prod«, forsvinder |

## Opbygning

```
ims.Importstart            7b: forbindelse, ja, autorisation, udgiv, skjul, fortryd
  └─ Bogimport             trinnene for en bog i flokform (flyttes fra Proeve uden ændring)
       ├─ Proeve           kun lokal kopi: lægger udkastet i, spørger ikke, måler facit
       └─ Bogstart         prod eller lokal kopi: alle værn, sammenligner med facit
```

- `Proeve` beholder sit krav om, at målet er en lokal kopi. `Bogstart` må aldrig arve fra `Proeve`.
- `Bogstart` lægger **aldrig** databaseudkastet i. Det kontrollerer, at hver funktion i pinlisten er den, der står i kolonnen »Efter«, og stopper ellers. Databaseændringen er sin egen PR og sit eget ja.
- 7b's modulkonstant `NOEGLE` bliver til `self.noegle`, også i `overgangsmanifest`, `roerte_biografier`, `tilstand` og teksterne. Det sker først, når 7b er udgivet. `skjul` og `fortryd`
  af 7b kræver ikke kodens sum og virker derfor stadig i de 14 dage; en prøve skal vise det, før ændringen merges.
- Navnene følger formen, ikke bogen. Intet i koden nævner en slægt, en udgave eller et id.

## Trin

| Trin | Skriver | Kræver ud over et ja |
|---|---|---|
| `--foer` | nej | se næste afsnit |
| `opret` | kilden, relationsprofilen, profilerne, importen | at ingen kilde har samme nøgle |
| `kilder`, `forslag`, `placering` | bogens tekst, svar og placeringer (privat) | 0 modelkald; håndarkets svar; ingen uafklaret afvigelse |
| `kandidater`, `personer`, `aegtefaeller`, `familier` | personer og familier, alle skjulte | gyldige svar på alle kort |
| `kontrol` | nej | importen er `skrevet` |
| `udgiv` | gør synlig | `kontrol` er grøn på netop denne tilstand; dødslisten er godkendt |
| `skjul`, `fortryd` | tager tilbage | kun rigtig base, rigtig import og et ja (som 7b) |

`kontrol` er de opslag, prøveimporten viste, at kædens egen dækning ikke beviser: hvert barn har bogens forælder, ægteskabsoverskrifterne passer, antallet af ægtefæller svarer til
vielserne, dækningen har 0 huller, og ingen af importens personer er synlige. Den bruger `forbindelser()` fra prøveprogrammet.

## Facit

Prøveimporten skriver en facitfil med `kode_sha256`, summer af opsætning, kilder, svar og positivliste, antal pr. trin, `pinliste_sha256` og summen af den godkendte dødsliste. Den rummer kun
antal og summer og ligger i repoet ved bogens udgavefil, så den bliver reviewet. Et facit fra en kopi, hvor en post er sprunget over, eller hvor kontrollen ikke var grøn, kan ikke laves.

Før hvert skrivetrin sammenlignes importens egen skriveliste med facit, som i 7b. En afvigelse stopper; den kan ikke godkendes ved terminalen.

## Før-kontrol

1. Koden er facits, og arbejdsmappen er ren.
2. Kilder, svar, positivliste og opsætning er facits.
3. Databaseændringen er i prod (pinlistens »Efter«).
4. Sikkerhedskopien er frisk (`kraev-frisk`, `docs/runbooks/sikkerhedskopi.md`).
5. Ingen anden import er åben, der er netop én redaktør, og rollen har sine rettigheder.
6. Runnerens forbindelse må skrive og har 15 minutters tidsgrænse.

## Tid

- **Alle** trin, også `udgiv`, kører med 15 minutters tidsgrænse. I 7b har kun `skjul` og `fortryd` den.
- `private.import_daekning` må kun kaldes med `SET LOCAL enable_nestloop=off`: 0,27 s mod 58-219 s uden, målt på DAA 1948.

## Kort, der ændrer sig

Svarene er bundet til spørgsmålets indhold. Har nogen rettet en kandidat i prod siden kopien, stilles spørgsmålet igen. Programmet gætter ikke: det skriver et nyt ark og stopper. Nye svar
ændrer antallene, så prøveimporten gentages på en frisk kopi, før der fortsættes.

## Persondata

- Skærmen viser kun antal, koder og postnøgler. Alt andet ligger i bogens private mappe med adgang kun for ejeren.
- De poster, der kan leve i dag, sendes aldrig til en model; programmet har slet ingen vej til et modelkald (`intet_kald`).
- Dødslisten: projektejeren ser hver person, der regnes for død uden en sikker dødsdato. Godkendelsen er bundet til listens sha256. Listen dannes af importens egne afgørelser
  (`private.doedsgrundlag_for_persona`) og skal være den samme i prod som i prøven; ellers stopper `udgiv`.

## Færdigbevis

1. Den opdigtede bog går gennem `Bogstart` på en lokal kopi fra `opret` til `udgiv`, `skjul` og `fortryd`, med facit fra `Proeve` på samme bog.
2. Hvert værn har en prøve, der viser, at det stopper: forkert kode, ændret kilde, ændret svar, manglende databaseændring, gammel sikkerhedskopi, forkert antal, rød kontrol og ændret dødsliste.
3. Uden en terminal kan intet skrives i prod.
4. 7b's egne prøver er grønne, og en publiceret 7b-import kan stadig skjules og fortrydes.
5. DAA 1948 og DAA 1929 er kørt igennem på hver sin friske kopi.

## Hvad der rammer prod

Intet, når koden merges. Hver kørsel mod prod kræver projektejerens særskilte ja til databaseændringen, til importen og til udgivelsen, og en ny post i `docs/decisions.md`.
