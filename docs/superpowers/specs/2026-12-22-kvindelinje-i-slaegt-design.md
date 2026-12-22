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
  »Hendes forældre er ikke registreret«. Står barnet i fokus, nås far med et swipe på rækken over. Står mor selv i
  fokus øverst, går man først et led ned, som i dag.
- **Efter et swipe til far** følger opstigningen over ham igen kvindelinjen (farmor).
- **Skift af linje:** fokuspersonen beholdes, `foraeldreValg` tømmes, og sporet bygges om. Tryk på den valgte linje gør
  intet, så egne swipes ikke går tabt.
- **Fokusrækken** viser stadig den viste forælders børn. Halvsøskende kan derfor skifte, når linjen skifter.
- **Vejviser og rød streg** finder stadig vej gennem begge forældre. Pil og side følger den nye sideorden.
- **Skift under et stryg:** et linjeskift afbryder et åbent træk og ventende fokus i forælderrækken, som et nyt barn gør.
  Et sent slut-event fra den gamle sideorden må ikke vælge en forælder.
- **Husk valget** lokalt på enheden, uafhængigt af login. Det gemmes straks ved trykket, uanset om der vises friske data,
  lokal kopi eller eksempeldata. Manglende eller ukendt værdi giver Mandslinje.

## Visning

Øverst i Slægt, under søgefeltet:

```text
      ( Mandslinje | Kvindelinje )
            ▲ 2 op til dig

        MOR · Hendes forældre er ikke registreret
        [ Moderen      ● ○ ]
                 │
   [søster]  [ fokus ]  [bror]
```

- **Vælgeren afløser hjælpeteksten** »↕ generationer · ↔ søskende · ↔ over dig: far / mor«. Begge dele kan ikke være der
  på en lille telefon: »MOR« står kun i billedet, når gitteret er mindst 394 pt højt, og på iPhone SE er det i dag ca.
  414 pt (skøn). Vælgeren må derfor højst koste gitteret 20 pt.
- Vælgeren er et selvstændigt element over vejbeskrivelsens bånd, som ikke tager imod tryk. Den tegnes lavere og roligere
  end Familie | Slægt, men trykfladen er mindst 44 pt høj.
- **Noten om manglende forældre** står på samme linje som »MOR«/»FAR«, når barnet er i fokus, så den ses uden at rulle.
  Er den øverste person selv i fokus, står noten over kortet som i dag.
- Ved normal tekststørrelse er »MOR« og noten synlige på iPhone SE, når barnet er i fokus.
- Den vises kun i Slægt i Dit stamtræ.
- VoiceOver/TalkBack: to faner med valgt tilstand, »Mandslinje – far først« og »Kvindelinje – mor først«. Fokus bliver på
  vælgeren efter et skift.
- Ved stor tekst må vælgerens etiketter ikke klippes væk. Gitteret må da blive lavere end grænsen ovenfor.

## Teknisk ramme

- Feltet må ikke hedde bare `linje`; `activeLinje` betyder allerede slægtsgren.
- Linjevalget er et felt i `NavTilstand` (`navigation.ts`) og i `TraeTilstand` (`useStore.ts`). `slaegt`-træet står altid i
  Mandslinje.
- `opstigning`, `buildSnapPath`, `nedBarn`, `sporHale` og `foraeldreSider` får linjen som parameter. Alle kald i
  `navigation.ts`, `vejviser.ts`, `ForaelderRaekke.tsx`, `TraeSkaerm.tsx` og storen skal sende den. Parameteren er
  obligatorisk, så TypeScript finder et glemt kald.
- Halecachen (`soegeCache.hale`) skelner mellem linjerne. Børnerækkefølge og efterkommerdybde er fælles.
- `sammeTilstand` og `noegle` i vejviseren medtager linjen, så en restvej fra den anden linje aldrig genbruges.
- Alle steder, der bygger eller kopierer et træ (`startTraeer`, `overgangsTraeer`, `aktiverTrae`, `setFocus`,
  `setVisning`, kopi → frisk), bevarer linjen. `setFocus` med `nulstilValg` tømmer swipes, ikke linjen.
- Det gemte valg anvendes højst én gang pr. appstart: før det første spor bygges, eller ved en ombygning, når det er
  læst. Et valg, læseren når at træffe først, vinder. Derefter gælder storens linje ved enhver ombygning, også »Prøv
  igen« og login/logout.
- Mandslinjens forbrug af vejviserens budget (4000) må ikke stige; ellers kan en vej, der findes i dag, forsvinde.

## Test

- Rene regler: standardforælder, sideorden og »ned« i begge linjer; ingen mor; mor uden forældre; to mødre; ukendt køn.
- Mandslinje: de eksisterende forventninger består uændret.
- Vejviser: hver fundet vej kan udføres i begge linjer; cachen giver ikke den anden linjes hale; restvej på tværs afvises.
- Forælderrækken: et sent slut-event efter linjeskift ændrer intet.
- Geometri: »MOR« og noten er inden for gitteret ved 394 pt.
- Store: skift beholder fokus og tømmer swipes; valget overlever træskift, kopi → frisk (også når
  fokus mangler i den friske model) og genstart. Et valg truffet i kopifasen gemmes.
- Skærm: vælgeren findes kun i Slægt i Dit stamtræ, med korrekt valgt tilstand.
- `npm test`, `tsc --noEmit` og `tsc --noEmit -p tsconfig.test.json` i `mobile/`. Derefter prøve på telefon af swipe i begge linjer.

Alle navne og datoer i tests er opdigtede.

## Overladt til byggeren

Nøglens navn i AsyncStorage, intern navngivning og vælgerens præcise mål inden for designsystemets værdier.

**mobil:** ændringen er kun mobil; web har ikke Slægt-visningen.
