# Mobil stamtræ: Dit stamtræ med Familie og Slægt, Aarbogen på slægtens side (trin A, #714)

Dato: 2026-12-16 · Status: godkendt af projektejeren 16/12 · Kun mobil (`mobile/`) · Opfølger på #714, #715 og #718

## Hvorfor

#714 (parkeret 13/12) beskrev et overlap mellem de tre stamtræsvisninger Familier, Generationer og Slægtled. Siden er
moderens slægt blevet ligeværdig: i Generationer skifter et stryg mellem Far og Mor (#715), og i Familier står far og
mor som et par med bedsteforældrene over hver sin side (#718). Det eneste, Slægtled havde alene, var at gå op gennem
begge forældre. Tilbage i Slægtled er kun bogens egen akse: slægtledstal, linjebånd, »muligt slægtled« og
»Uforbundne«.

Projektejerens beslutning (16/12):
- **Dit stamtræ** viser dit eget træ på tværs af slægter i to afstande af samme træ: **Familie** (nær) og **Slægt**
  (fjern, dagens Generationer). Slægtled forsvinder herfra.
- **Slægtens stamtræ** (fra slægtens side) viser kun **Aarbogen**: dagens Slægtled-visning. Den viser slægten
  isoleret, som bogen gør, og inviterer ikke videre op gennem en indgiftet mors familie (stoppet er trin B).

## Mål, ikke-mål, anti-mål

- **Mål:** ét ærinde pr. sted. Dit stamtræ: to afstande af samme træ, valgt med en skifter. Slægtens side: én visning.
- **Ikke-mål (trin A):** stop ved indgiftede (trin B, efter reglen i `2026-12-11-mobil-stamtrae-ux-design.md` »To
  udgaver af samme træ«); ændringer inde i visningerne ud over navnet; web.
- **Anti-mål:** ingen funktion må forsvinde uden et sted at bo. Generationer-visningens funktioner bliver uændret under
  navnet Slægt; Slægtled-visningens funktioner bliver uændret under navnet Aarbogen. Ingen funktion må kun kunne nås
  med gestus.

## Tilgange

1. **Omdøb og flyt, svævende skifter (valgt).** Visningerne bevares; navne, ikoner og betjening ændres. Bundlinjen
   afløses i Dit stamtræ af en svævende skifter Familie | Slægt og en svævende knap »I familie?«. Prøvet på telefonen
   16/12.
2. Bundlinjen beholdes med to visningsknapper. Fravalgt 16/12: en skifter med to sider viser bedre, at det er to
   afstande af samme træ, og frigør højde.
3. Aarbogen som ny skærm (bogens stamtavle som liste) eller som slægtstavle-kort (#714 koncept C). Fravalgt 16/12:
   projektejeren vil ikke ændre visningen, kun dens plads og navn.

## Det, der bygges

### Dit stamtræ: svævende skifter og »I familie?«

Den faste bundlinje forsvinder i Dit stamtræ. Nederst over træet, over fanebjælken, svæver én række:

```
│      … træet ruller under …        │
│  ╭──────────────────────╮ ╭──────────────╮ │
│  │█ Familie █│  Slægt   │ │ (?) I familie? │ │
│  ╰──────────────────────╯ ╰──────────────╯ │
├────────────────────────────────────┤
│ Hjem  Slægter  Dit stamtræ  Kort  Søg │
```

- **Skifteren:** en lys pille (`surfaceRaised`, hårfin kant, skygge som et valgt kort) med to sider, hver med ikon og
  navn, begge altid synlige: **Familie** (`visning: 'familie'`) og **Slægt** (`visning: 'generationer'`).
  - Den valgte side har en bordeaux knop; ikon og navn i `onBordeaux`. Den ikke-valgte side har ikon og navn i
    `inkMuted`.
  - Knoppen **glider** til den anden side ved tryk (prøven skiftede brat; glidningen er en del af leverancen).
    Reduceret bevægelse giver et brat skift.
  - VoiceOver: skifteren er `tablist`, siderne er `tab` med `selected`; etiketter »Familie – familien omkring
    personen« og »Slægt – op og ned gennem slægten«, og positionen »1 af 2« / »2 af 2«.
  - Hver side er mindst 44 pt høj.
- **»I familie?«:** en lys pille i samme højde, baggrund og skygge som skifteren, med ikon og teksten »I familie?« i
  **bordeaux** (en handling, ikke en visning; gråbrun blev prøvet og fravalgt 16/12). Den åbner Slægtskab-arket som i
  dag, og VoiceOver læser »Find familieforbindelse« med `expanded`.
  - Kan navnet ikke være der ved siden af skifteren (stor tekst), vises kun ikonet; etiketten er uændret.
- **Pladsen under træet:** træets bundmargin følger den svævende rækkes målte højde, som i dag med bundlinjen; i
  Familie kan det nederste barn rulles fri. Pladsen bag skifteren har træets egen farve (`surfaceGround`), så der ikke
  står en lysere stribe bag den.
- **Båndet i Slægt flytter op** (prøvet på telefonen 16/12): hjælpeteksten (»↕ generationer · ↔ søskende · ↔ over dig:
  far / mor«) og under den vejbeskrivelsen (»▲ 1 op · …«, »★ Du er her«, »Vælg dig selv i en profil«) står lige under
  søgefeltet, over gitteret, uden egen baggrund. Teksterne og båndets højde er uændrede (#715's rev. 6 lagde vejen i
  båndet under træet; den rækkefølge og placering afløses). Gitterets højde er derfor den samme som før, og rulning og
  fokusplacering er uændrede.
- **Overskriften** »Familier« øverst i Familie fjernes (projektejeren 16/12): skifteren viser allerede, hvilken
  visning man står i, og Slægt og Aarbogen har heller ingen overskrift. `Visningsoverskrift` fjernes, når intet bruger
  den.
- **Børnerækkens overskrift** i Familie hedder »Børn« (i dag »Børn og grene«; projektejeren 16/12). »Gren« er bogens
  ord for en del af slægten, som Aarbogens linjechips bruger; rækken viser blot børnene, grupperet efter ægteskab.
- Et tryk på den aktive Dit stamtræ-fane nulstiller som i dag til Familie.

### Slægtens stamtræ: kun Aarbogen

- Viser kun Aarbogen (`VariantB`, `visning: 'slaegtled'`), uden skifter, bundlinje eller »I familie?«. Åbner altid i
  Aarbogen, også fra et link med `?fokus=`.
- Linjechipsene øverst bliver; et tryk på en linje sætter linjens stamfader i midten.
- Familier, Generationer og vejen til dig forsvinder herfra.
- **Navnet »Aarbogen«** står i topbjælken (i dag »Slægtens stamtræ«) og på kortet på slægtens side (i dag »Stamtræ –
  Følg slægtens linjer«).

### Ikonerne

Alle tre er tegnet i samme stil (valgt på telefonen 16/12): figurer udfyldt, ingen gennemsigtighed; rækker bagved har
en fast farve, blandet mod baggrunden; en smal luftkant i baggrundsfarven om figurerne foran. Ikonerne får derfor
baggrundsfarven med som egenskab (bordeaux på den valgte side, ellers `surfaceRaised`).

Figur(x, y, s): hoved = cirkel (x, y) r 2s; krop = `M{x−2.6s} {y+9.1s} V{y+5.2s} a{2.6s} {2.08s} 0 0 1 {5.2s} 0
V{y+9.1s} z`; luftkant = samme former i baggrundsfarve med streg 1,8 under figuren. Farveandel t = blanding af ikonets
farve mod baggrunden (0 = ikonets farve). ViewBox 24 × 24.

| Ikon | Tegning |
|---|---|
| Familie (G) | forældre: Figur(5.6, 3.6, s 1.3) og Figur(18.4, 3.6, s 1.3), t 0.32; barnet foran: Figur(12, 11.8, s 1.1), t 0 |
| Slægt (F) | bagerst 6: Figur(1.6 + i·4.16, 2, s 0.62), t 0.7; så 4: x 4.2 · 9.4 · 14.6 · 19.8, y 4.6, s 0.78, t 0.5; så 2: x 8.6 · 15.4, y 8, s 0.9, t 0.28; forrest Figur(12, 12.4), t 0 |
| I familie? (2b) | Figur(4.6, 11.9, s 1.2) og Figur(19.4, 11.9, s 1.2), t 0; spørgsmålstegn `M10 9.6a2 2 0 1 1 2.8 1.9c-.5.2-.8.6-.8 1.1v.6` (streg 1.6, runde ender) + prik (12, 15.6) r 0.95, flyttet med `translate(12 2.6) scale(1.05) translate(-12 -7.6)` |

Prøvekoden (ikke committet) i `mobile/src/components/stamtrae/ikoner.tsx` (`FamilieIkonProeve` G,
`SlaegtIkonProeve` F, `IFamilieIkonProeve` 2 + skaleringen fra 2b) kan bruges som udgangspunkt.

## Claudes valg (kan rettes)

- De interne navne i koden (`familie`, `generationer`, `slaegtled`) bevares; kun det synlige ændres.
- Ordet »generationer« i Slægt-visningens hjælpelinje (»↕ GENERATIONER · ⇔ SØSKENDE …«) bliver; det beskriver
  retningen, ikke visningens navn.
- De gamle ikoner (`FamilieIkon`, `GenerationerIkon`, `SlaegtledIkon`, `SlaegtskabIkon`) fjernes, når intet bruger dem.
- Trin A bygges oven på PR #719 (samme filer); basen flyttes til main, når #719 er merget.
- Spec `2026-12-11-mobil-stamtrae-ux-design.md` får revision 8 (Bundlinjen → skifteren, tabellen »To udgaver af samme
  træ«, ikonerne).

## Færdig

- Jest: Dit stamtræ har skifteren med Familie og Slægt (ingen Slægtled-knap) og »I familie?«; skifteren skifter
  visning og læses som faner; Slægtens stamtræ viser Aarbogen uden skifter og knap, også med `?fokus=`; linjetryk
  sætter linjens stamfader i midten; Familie har ingen visningsoverskrift, og børnerækken hedder »Børn«;
  ikonerne tegnes med begge baggrunde.
- `tsc` for mobil og mobilens tests rene; hele mobil-suiten grøn.
- Telefontest af begge steder, med standardtekst og største tekst.
