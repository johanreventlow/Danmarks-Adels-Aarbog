# Læsefladen: kort, felter, knapper og finder (#820)

Dækker R38-19 og lav 3, 5-7, 10-16 og 18 fra `docs/reviews/38-helhedsreview-web-mobil-2026-12-22.md`. To PR'er: hjemmesiden og appen.

## Hjemmesiden
- **Slægtens kort åbner på Danmark, Holsten og Skåne** (`stederIHjemomraadet` i `packages/core/src/udsnit.ts`). 357 af 410 steder
  med koordinat ligger dér; de øvrige strakte kortet fra Portugal til Rusland. Teksten over kortet siger, hvor mange der ligger
  udenfor, og »Vis alle steder« tager dem med. Fravalgt: at udelade fjerne steder, for så ville læseren ikke vide, at de findes.
  Besiddelsernes kort og livsrejsen er uændrede.
- **Hele kortet er på skærmen.** Mindstehøjden gælder selve kortet og følger skærmens højde, så man kan rulle forbi det på en
  telefon på tværs. Luften om stederne er en andel af et lavt kort; ellers zoomer kortet helt ud.
- Kortets knapper er på dansk. Besiddelser står i Aarbogens orden (`compareDanish`; Aa under A). Felternes kant og brødkrummens
  links kan ses. Bogmærkets trykflade er 32 × 32 px. Slægtsbjælken fylder højst to linjer på en telefon.
- Lav 3: »0 steder« under hentning er løst i #825. Skriftfiler for ikke-latinske tegn mangler bevidst og rettes ikke.

## Appen
- Finderen viser trinene for den vej, læseren vælger under »Også beslægtet«, og hvert trin åbner personen.
- Personsiden venter på data ved et direkte link og kan folde alle hverv ud. En ukendt adresse forklares på dansk.
- »På denne dag« skifter dato, når appen kommer frem på en ny dag.
- Søgningens bogstaver er mindst 32 × 36 px. Android: Tilbage rydder også en søgning, der er skrevet i et allerede åbnet felt.
