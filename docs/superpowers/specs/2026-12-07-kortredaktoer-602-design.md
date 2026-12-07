# Kortredaktør: placér steder og godser på kortet (#602, del A) — design

Dato: 2026-12-07. Projektejeren valgte del A nu (placering), del B (sammenlægning af steder, fx »Kbhvn.« → København) som
næste PR, og indretning 1 (arbejdsliste + kort på én side). Bygger på kort spor 2 (`docs/database-current-state.md` §87–88,
`docs/decisions.md` »Kortvisning spor 2«).

## Hvorfor

Kort spor 2 placerede 387 steder fra Wikidata. Tilbage står (prod 7/12):

- **687 steder uden koordinat**, heraf **507 brugt** af fakta eller godser;
- **670 fakta** på steder uden punkt (mod 1.259 med punkt) — ca. hver tredje begivenhed mangler på kortet;
- **196 godser uden godssted**;
- konkrete rester fra spor 2 (#659): Ruhleben (sted 154) og 10 oversprungne valgkort.

Redaktøren har i dag ingen vej til at sætte eller rette en koordinat: stedet (`place`) har ingen `red_*`-skrivevej og
ingen side i redaktionen. Projektejeren har selv fundet koordinater i fx Google Maps (Wittenberg) og skal kunne lægge dem
ind uden en udvikler.

## Mål

1. En ny side **Redaktion → Steder** med en arbejdsliste over steder og godser, der mangler et punkt, mest brugte øverst.
2. Redaktøren kan **sætte, flytte og fjerne** et punkt ved at klikke/trække en nål på kortet eller indsætte en koordinat.
3. Redaktøren angiver, om punktet er **præcist** (`sikker`) eller **omtrentligt** (`omtrentlig`).
4. Et **gods** uden godssted kan placeres; det får så sit eget godssted.
5. Hver gemning er ét ændringssæt og kan fortrydes som andre redaktørændringer.

## Ikke-mål (denne PR)

- **Sammenlægning af steder** (»Kbhvn.« → København, »s.st.«) — del B, næste PR.
- **Stedvælger på begivenheder** (#583).
- **Wikidata-kandidater på kortet**: de ligger kun i projektejerens private kørselsfiler, ikke i databasen. Ingen opslag
  fra browseren til Wikidata (ingen ny CSP-kilde).
- **Omdøbning af steder, nye steder (ud over godssted), ændring af stedtype eller forælder.**
- **Mobilens redaktør** — følger i eget issue (»mobil:«-linjen).
- Søgning efter stednavne på kortet (geokodning) — ingen ekstern tjeneste.

## Anti-mål

- Koordinaten må aldrig miste sin proveniens: en redaktørplacering skal kunne skelnes fra en Wikidata-placering
  (`koord_kilde = 'redaktoer'`).
- En redaktørs flytning må ikke slette stedets identitet: `wikidata_qid` bevares (decisions, kort spor 2, valg A: »#602
  skal sende det eksisterende QID med«).
- Ingen skrivning uden ændringssæt (så kunne den ikke fortrydes).
- Ingen nye anon-grants og ingen nye læse-RPC'er til anon.

## Tilgange (projektejeren valgte 1)

1. **Arbejdsliste + kort på én side** — overblik over hvad der mangler; ny menupost. **Valgt.**
2. Placering på den enkelte post (gods-/stedside med lille kort) — naturligt ved rettelse af ét gods, men intet overblik.
3. Kun koordinatfelt med kortet som kontrol — billigst, men ubekvemt for steder man skal finde på kortet. Feltet indgår i 1.

## Det besluttede

### Database (ny navngiven blok `kortredaktoer-602`)

To nye `red_*`-funktioner, `SECURITY DEFINER`, EXECUTE kun til `authenticated`, kræver redaktørrolle (`current_rolle()
= 'redaktion'`, som de øvrige `red_*`). Begge åbner ét ændringssæt (`begin_change_set`, operation `kortredaktoer`) og
skriver udelukkende gennem spor 2's kerne (`private.saet_stedkoordinat`, `private.opret_godssted`).

**`red_placer_sted(p_place_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text)`**

- Sæt/flyt: `p_lat`/`p_lon` begge givet → `saet_stedkoordinat(id, lat, lon, 'redaktoer', <stedets nuværende QID>,
  p_sikkerhed, NULL)`. QID bevares uændret; typen røres ikke.
- Fjern: `p_lat` og `p_lon` begge NULL → koordinat, `koord_kilde` og `koord_sikkerhed` sættes til NULL; QID bevares
  (et sted kan have identitet uden punkt, jf. de 3 områder).
- Afvis med 22023: kun én af lat/lon givet; lat uden for [-90, 90] eller lon uden for [-180, 180]; `p_sikkerhed` ikke
  `sikker`/`omtrentlig` ved sæt; stedet er `land` eller `region` (kan aldrig have koordinat). Ukendt sted: P0002.
- Ingen ændring (samme lat, lon, kilde, sikkerhed): intet ændringssæt (som de øvrige writere, der springer no-ops over).
- `p_sikkerhed` skal være NULL ved fjern (ellers 22023).

**`red_placer_gods(p_estate_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text)`**

- Har godset et godssted → som `red_placer_sted` på godsstedet (sæt/flyt/fjern), i samme ændringssæt.
- Har godset intet godssted og der sættes et punkt → `opret_godssted(ARRAY[id], <godsets navn>, NULL, 'gods',
  <godsets sted_id>)` og derefter koordinaten på det nye sted, i samme ændringssæt. Fortryd sletter så det nye sted
  igen (kernens rækkefølge sørger for det).
- Gods uden godssted + fjern → no-op.
- Deler flere godser samme godssted (genbrugspar), flytter punktet dem alle; funktionen returnerer antallet af berørte
  godser, så UI'et kan advare.

**Krav fra projektet (CLAUDE.md og hukommelse):** de tre lister for en ny `red_*` (db-rls, db-verify, db-migrations'
ACL-blok); `schema.sql` er source of truth og blokken idempotent; verify-enhed `kortredaktoer-602`; opgraderingstest
fra prods commit; fortrydelsestest (sæt → fortryd → førtilstand, inkl. nyoprettet godssted); ingen ny tabel eller
kolonne, så 7b L0-klassifikationen berøres ikke. Prod: DDL-blokken skal i prod **før** merge (Vercel deployer main).

### Web (`web/src/`)

- **Menu:** ny post `{ key: 'steder', label: 'Steder', gruppe: 'Indhold' }` lige efter Godser i `Redaktion.tsx`.
- **Side `StedPlacering`** (ny komponent):
  - **Venstre — arbejdsliste:** steder og godser i én liste, hver med navn, art (sted/gods), type, overordnet sted og
    brug (antal fakta for steder; antal ejerforhold for godser). Filtre: *Uden punkt* (standard), *Omtrentlige*,
    *Alle*; navnesøgning. Sortering efter brug, faldende. Steder af type `land`/`region` vises ikke. Godser, der
    allerede har et godssted, vises via godsstedet (ikke dobbelt).
  - **Højre — kort:** vælges en række, zoomer kortet ind på punktet, ellers på det overordnede steds punkt
    (`parent_id`, for godser `sted_id`), ellers Danmark. Et klik sætter en nål; nålen kan trækkes. Andre placerede
    punkter i nærheden vises svagt som orientering.
  - **Koordinatfelt** under kortet: viser nålens koordinat (6 decimaler) og tager imod indsat tekst som
    `54.265224, 10.391033` eller `54,265224 10,391033` (punktum eller komma som decimaltegn); et gyldigt input flytter
    nålen.
  - **Præcis/omtrentlig** (radioknapper; standard *præcis*) og knapperne **Gem** og **Fjern punkt** (kun når stedet har
    et punkt). Efter gem opdateres listen; stedet forsvinder fra *Uden punkt*.
  - Har stedet et Wikidata-ID, står det ved siden af navnet med teksten »ID'et bevares«.
- **Skrivning:** to nye `Change`-arter i `web/src/data/redaktionWrite.ts` (`placerSted`, `placerGods`), mønstret efter
  `saetEstate` (kan aldrig blive forslag). Fortryd sker i den eksisterende historik-/fortrydflade (`red_fortryd_change_set`).
- **Kortet:** maplibre med samme grundkort, nøgle og stil som `GeoMap` (genbrug stil/kilde-opsætningen), men en egen
  lille komponent til redigering (`GeoMap` er bygget til visning med klynger og kan ikke tage en trækbar nål).

### Afklaringer efter bygmester-tjek (designerens beslutninger, 7/12)

1. **Et godssted, der også bruges af fakta eller andre godser** (genbrugspar fra spor 2): at flytte godsets punkt er at
   flytte *stedets* punkt — det er ét sted, og det er rigtigt, at alle, der bruger det, følger med. Det tillades.
   `red_placer_gods` (og `red_placer_sted`) returnerer derfor brugen af stedet: `{ fakta: n, godser: m }`, og UI'et
   viser *før* gem: »Punktet tilhører stedet X, som også bruges af n fakta og m godser«, når n + m > 1.
2. **Nyt godssted:** navn = godsets navn, type `gods`, forælder = godsets `sted_id` (stedet godset ligger i, typisk
   sognet; NULL hvis ukendt). Der oprettes altid et nyt sted — sammenfald med et eksisterende sted af samme navn
   ryddes op i del B (sammenlægning). Ingen genbrug af eksisterende steder i denne PR.
3. **Stedtype:** et nyt godssted oprettes med `p_place_id = NULL`, så intet eksisterende steds type overskrives. Alle
   249 godssteder i prod har i dag type `gods` (målt 7/12), så en `region`-blokering kan ikke opstå med aktuelle data;
   sker det alligevel, afviser funktionen med 22023 (»området kan ikke have et punkt«), og UI'et viser teksten.
4. **Proveniens ved gem:** `koord_kilde` bliver `redaktoer`, kun når **punktet flyttes** (lat eller lon ændret). Ændres
   kun præcis/omtrentlig, beholdes kilden (fx `wikidata`), fordi punktet stadig kommer derfra. Radioknapperne
   forudfyldes med stedets nuværende `koord_sikkerhed` (standard *præcis* for et sted uden punkt). »Ingen ændring« =
   samme lat, lon og sikkerhed → intet ændringssæt.
5. **Listen:** alle steder undtagen `land`/`region`, også ubrugte (sorteres nederst). Brug = antal fakta med stedet +
   antal godser, der har det som `sted_id` eller `godssted_id`. Brug som forælder for andre steder tæller ikke.
6. **Fortryd og historik:** `hist_for_subjekt(p_type, p_id)` tager enhver subjekttype. `red_placer_sted` åbner sit
   ændringssæt på (`place`, id), `red_placer_gods` på (`estate`, id); godsets eksisterende historikpanel viser det
   derfor allerede. Siden får et lille historikpanel for det valgte sted/gods med den eksisterende fortryd-knap
   (`fetchHistorik` udvides med subjekttypen `place`); etiket »Kortplacering«.
7. **Rolle og lås:** rollen tjekkes som i `red_saet_estate` (`current_rolle() = 'redaktion'`, ellers fejl) før
   `begin_change_set`; fortryd/slet-låsen tages delt inde i kernen (`saet_stedkoordinat`/`opret_godssted`), som
   spor 2 gør — ingen ekstra lås i indpakningen.

## Overladt til bygmesteren

- Hvordan arbejdslistens tal hentes (klientsideoptælling via eksisterende `select`'er under RLS eller en læsefunktion
  `red_*` til redaktører) — begge er i orden, så længe intet åbnes for anon, og listen henter alle rækker (`getAll`,
  PostgREST giver højst 1.000 pr. kald).
- Præcis opdeling af komponenter, tests og navne på hjælpefunktioner.
- Om »andre punkter i nærheden« tegnes som et eget lag eller genbruger `buildGeo`.

## Prod-spørgsmålet

Rammer prod: ja — én DDL-blok (to funktioner + grants), ingen data. Kørsel via `supabase-write` efter projektejerens ja,
med forhåndstjek mod origin/main og generalprøve på en lokal kopi. Ingen dataskrivning i selve leverancen; redaktørens
placeringer sker bagefter i appen.
