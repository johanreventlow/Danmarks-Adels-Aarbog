# Mandslinje og kvindelinje i Dit stamtræ → Slægt

Dato: 2026-12-22 · Flade: `mobile/` · Bygger på »Far/Mor over fokus« i `2026-12-11-mobil-stamtrae-ux-design.md` (#715)

## Mål

Læseren kan følge slægten gennem mødrene i stedet for fædrene og se slægten fra en anden vinkel. I dag er far
standard i hvert led, og mor kræver et swipe i hvert led.

**Mål**
- Et valg mellem Mandslinje og Kvindelinje i Slægt.
- I Kvindelinje står mor først og er standard i hvert led. Man kan stadig swipe til far.
- Sporet, swipe, vejviseren og den røde streg følger samme regel.

**Ikke-mål**
- Familie, profiler, Aarbogen (Slægtens stamtræ), slægtskabsberegningen og web ændres ikke.
- Ingen ændringer i database, `packages/core` eller datamodel.

**Må ikke ske**
- Kvindelinjen må ikke skifte til fars slægt uden at læseren har valgt det, når mor er kendt.
- Mandslinje må ikke ændre adfærd.

## Dataforhold (prod, 22/12, kun antal)

Aarbogen følger mandslinjen. Af personer med kendt far har 80 % mindst to led op i fars linje (længste 15). Af
personer med kendt mor har 12 % mindst to led op i mors linje (længste 7). 21 børn har far, men ingen mor. Kvindelinjen
er derfor ofte kort. Det skal siges i visningen, ikke skjules.

## Overvejede løsninger

1. **Linjevalg som regel i sporet (valgt af projektejeren).** Valget indgår i navigationens tilstand, og alle regler
   læser det derfra. Flere filer berøres, men der er én regel.
2. **Forudfyldte mor-valg i `foraeldreValg`.** Mindre kode, men sideordenen og »ned« følger ikke med, og læserens egne
   swipes kan ikke skelnes fra appens.
3. **Mor først i modellen (`parentId`).** Ændrer også Familie, profiler og andre steder, hvor far skal stå først.

## Adfærd

| Regel | Mandslinje (som i dag) | Kvindelinje |
|---|---|---|
| Standardforælder | `parentId` | første gyldige mor i sideordenen; findes ingen mor, `parentId` |
| Sideorden | far, mor, forælder | mor, far, forælder |
| »Ned« | sønner før døtre blandt børn med egne børn | døtre før sønner blandt børn med egne børn |

De øvrige led i sideordenen og »ned«-reglen (gyldighed, første fødselsfamilie, udgave, længste kæde, bogens orden) er
uændrede i begge linjer.

- **Linjen slutter.** Er mor kendt, men ikke hendes forældre, stopper sporet ved hende med den eksisterende note
  »Hendes forældre er ikke registreret«. Far nås med et swipe.
- **Efter et swipe til far** følger opstigningen over ham igen kvindelinjen (farmor).
- **Skift af linje:** fokuspersonen beholdes, `foraeldreValg` tømmes, og sporet bygges om. Tryk på den valgte linje gør
  intet, så egne swipes ikke går tabt.
- **Fokusrækken** viser stadig den viste forælders børn. Halvsøskende kan derfor skifte, når linjen skifter.
- **Vejviser og rød streg** finder stadig vej gennem begge forældre. Pil og side følger den nye sideorden.
- **Husk valget** lokalt på enheden, uafhængigt af login. Manglende eller ukendt værdi giver Mandslinje.

## Visning

Øverst i Slægt, under søgefeltet og over hjælpeteksten:

```text
  ( Mandslinje | Kvindelinje )
  ↕ generationer · ↔ søskende · ↔ over dig: mor / far
```

- Hjælpeteksten siger »far / mor« i Mandslinje og »mor / far« i Kvindelinje.
- Vælgeren er mindre fremtrædende end Familie | Slægt, men har fuld trykflade (`NavigationSize.pressTarget`).
- Den vises kun i Slægt i Dit stamtræ.
- VoiceOver/TalkBack: to faner med valgt tilstand, »Mandslinje – far først« og »Kvindelinje – mor først«. Fokus bliver på
  vælgeren efter et skift.
- Ved stor tekst må etiketterne ikke klippes væk, og gitteret bruger den højde, der er tilbage.

## Teknisk ramme

- Linjevalget er et felt i `NavTilstand` (`navigation.ts`) og i `TraeTilstand` (`useStore.ts`). `slaegt`-træet står altid i
  Mandslinje.
- `opstigning`, `buildSnapPath`, `nedBarn`, `sporHale` og `foraeldreSider` får linjen som parameter. Alle kald i
  `navigation.ts`, `vejviser.ts`, `ForaelderRaekke.tsx`, `TraeSkaerm.tsx` og storen skal sende den. Parameteren er
  obligatorisk, så TypeScript finder et glemt kald.
- Halecachen (`soegeCache.hale`) skelner mellem linjerne. Børnerækkefølge og efterkommerdybde er fælles.
- `sammeTilstand` og `noegle` i vejviseren medtager linjen, så en restvej fra den anden linje aldrig genbruges.
- Alle steder, der bygger eller kopierer et træ (`startTraeer`, `overgangsTraeer`, `aktiverTrae`, `setFocus`,
  `setVisning`, kopi → frisk), bevarer linjen. `setFocus` med `nulstilValg` tømmer swipes, ikke linjen.
- Det gemte valg læses, før det første spor bygges, eller sporet bygges om, når det er læst. Et valg, læseren når at
  træffe først, vinder over det gemte.

## Test

- Rene regler: standardforælder, sideorden og »ned« i begge linjer; ingen mor; mor uden forældre; to mødre; ukendt køn.
- Mandslinje: de eksisterende forventninger består uændret.
- Vejviser: hver fundet vej kan udføres i begge linjer; cachen giver ikke den anden linjes hale; restvej på tværs afvises.
- Store: skift beholder fokus og tømmer swipes; valget overlever træskift, kopi → frisk og genstart.
- Skærm: vælgeren findes kun i Slægt i Dit stamtræ, med korrekt valgt tilstand og hjælpetekst.
- `npm test` og `tsc --noEmit` i `mobile/`. Derefter prøve på telefon af swipe i begge linjer.

Alle navne og datoer i tests er opdigtede.

## Overladt til byggeren

Nøglens navn i AsyncStorage, intern navngivning og vælgerens præcise mål inden for designsystemets værdier.

**mobil:** ændringen er kun mobil; web har ikke Slægt-visningen.
