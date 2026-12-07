# Kortredaktør: placér steder og godser på kortet (#602, del A) — design

Dato: 2026-12-07; rettet samme dag efter en uafhængig Opus-gennemgang (GO med rettelser). Projektejeren valgte del A nu (placering), del B (sammenlægning af steder, fx »Kbhvn.« → København) som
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

To nye `red_*`-funktioner, `SECURITY DEFINER`, EXECUTE kun til `authenticated`, kræver redaktørrolle. Begge åbner højst
ét ændringssæt (`begin_change_set`, operation `kortredaktoer`) og skriver udelukkende gennem spor 2's kerne
(`private.saet_stedkoordinat`, `private.opret_godssted`).

**Låserækkefølge (design-review, R37B-6), som `red_saet_estate`:** rolletjek → `pg_advisory_xact_lock_shared(
hashtextextended('daa-fortryd-slet',0))` i indpakningen → rækken låses med `FOR NO KEY UPDATE` og læses (lat, lon,
`koord_kilde`, `koord_sikkerhed`, `wikidata_qid`, type; for godset `godssted_id`, `navn`, `sted_id`) → validering og
no-op-tjek på de låste værdier → `begin_change_set` → kernen (som tager den samme delte lås igen; den er re-entrant).

**`red_placer_sted(p_place_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text,
p_fjern_qid boolean DEFAULT false) RETURNS void`**

- **Sæt/flyt:** `p_lat`/`p_lon` begge givet. *Flyttes punktet* (|Δlat| eller |Δlon| > 1e-6°, eller stedet havde intet
  punkt), skrives `koord_kilde = 'redaktoer'`. *Ellers* (kun sikkerheden ændres) beholdes den gamle kilde **og den
  gamle lat/lon** uændret — tolerancen forhindrer, at UI'ets afrunding til 6 decimaler tavst gør et Wikidata-punkt til
  et redaktørpunkt. QID bevares, medmindre `p_fjern_qid` er sand; typen røres ikke.
- **Fjern:** `p_lat` og `p_lon` begge NULL og `p_sikkerhed` NULL → lat, lon og `koord_sikkerhed` NULL og
  `koord_kilde = 'redaktoer'` (sporet af, at en redaktør bevidst fjernede punktet; CHECK'en tillader kilde uden
  koordinat). QID bevares, medmindre `p_fjern_qid`.
- **`p_fjern_qid`** (design-review fund 6): redaktøren markerer »Wikidata-ID'et er forkert«; QID sættes NULL i samme
  ændringssæt. Det er eneste vej til at fjerne en forkert identitet (valg A: QID = identitet).
- **Afvis med 22023:** kun én af lat/lon givet; lat uden for [-90, 90] eller lon uden for [-180, 180]; NaN/uendelig;
  `p_sikkerhed` ikke `sikker`/`omtrentlig` ved sæt eller ikke NULL ved fjern; stedet er `land` eller `region`.
  Ukendt sted: P0002.
- **No-op** (samme punkt inden for tolerancen, samme sikkerhed, samme kilde-udfald, `p_fjern_qid` falsk eller QID
  allerede NULL): intet ændringssæt.

**`red_placer_gods(p_estate_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text)
RETURNS bigint`** (id på det nye godssted)

- Kun for et gods **uden godssted** (et gods med godssted placeres via sit sted med `red_placer_sted`; listen viser det
  som stedet). Har godset et godssted, når rækken er låst → afvis `KORTRED_HAR_GODSSTED` (55000), så et dobbeltklik
  ikke opretter to godssteder.
- Afvis et sammenlagt gods (`ESTATE_ER_SAMMENLAGT`, 23514, som `red_saet_estate`) og et gods med `slags = 'ikke_gods'`.
- `opret_godssted(ARRAY[id], <godsets navn>, NULL, 'gods', <godsets sted_id>)` og derefter
  `saet_stedkoordinat(<nyt id>, lat, lon, 'redaktoer', NULL, p_sikkerhed, NULL)` i samme ændringssæt (subjekt
  `estate`, id). Fortryd sletter det nye sted igen (kernens rækkefølge).
- Kræver et punkt (lat/lon/sikkerhed som i `red_placer_sted`); »fjern« giver ikke mening her.

**Vagt mod at slette et sted i brug (design-review fund 3):** fortryd af `red_placer_gods`' sæt sletter det nye sted. En
`BEFORE DELETE`-trigger på `place` afviser med `PLACE_I_BRUG` (23503, læsbar besked), når
`private.place_henvisninger(id)` finder henvisninger, der ikke selv slettes i samme transaktion (FK-henvisninger giver
allerede 23503; vagten skal fange de polymorfe par og `[[place:N]]`-mærker, som FK ikke ser). Bygmesteren afgør, hvordan
»slettes i samme transaktion« genkendes (fx ved at triggeren er `DEFERRABLE INITIALLY DEFERRED` / en constraint trigger).

**7b (design-review fund 7):** begge funktioner afviser (`KORTRED_7B_AABEN`, 55000) et sted eller gods, som en 7b-import
har skrevet, og hvis import stadig kan fortrydes — ellers ville en placering blokere importens fortrydelse. Prod har 0
sådanne rækker i dag (målt 7/12); bygmesteren genbruger 7b's eget prædikat for »fortrydelsesvinduet er åbent«.

**Krav fra projektet (CLAUDE.md og hukommelse):** de tre lister for en ny `red_*` (db-rls, db-verify, db-migrations'
ACL-blok); `schema.sql` er source of truth og blokken idempotent; verify-enhed `kortredaktoer-602`; opgraderingstest
fra prods commit; fortrydelsestest (sæt → fortryd → førtilstand, inkl. nyoprettet godssted); ingen ny tabel eller
kolonne, så 7b L0-klassifikationen berøres ikke. Prod: DDL-blokken skal i prod **før** merge (Vercel deployer main).
Paritetstesten (`packages/core/src/__tests__/paritet.test.ts`) skal have en `web(...)`-grund for de nye RPC'er.

**Flyttet til del B (design-review fund 9):** `red_sammenlaeg_estate` tager ikke `godssted_id` med (kendt rest i
`docs/decisions.md`, »#602«). Det hører til sammenlægning og løses i del B.

### Web (`web/src/`)

- **Menu:** ny post `{ key: 'steder', label: 'Steder', gruppe: 'Indhold' }` lige efter Godser i `Redaktion.tsx`.
- **Side `StedPlacering`** (ny komponent):
  - **Venstre — arbejdsliste:** steder og godser i én liste, hver med navn, art (sted/gods), type, overordnet sted og
    brug (antal fakta for steder; antal ejerforhold for godser). Filtre: *Mangler på kortet* (standard), *Lånt punkt*,
    *Omtrentlige*, *Alle*; navnesøgning. Sortering efter brug, faldende. Steder af type `land`/`region` vises ikke.
    Godser, der allerede har et godssted, vises via godsstedet (ikke dobbelt); sammenlagte og `ikke_gods` vises ikke.
  - **»Mangler på kortet« ≠ »uden punkt« (design-review fund 8):** kortet låner forælderens punkt ét led
    (`packages/core/src/effektivKoordinat.ts`) og sognets punkt for godser (`buildGeo.ts`). Listen bruger samme
    funktion: *Mangler på kortet* = intet effektivt punkt; *Lånt punkt* = vises i dag ved forælderen/sognet (»vises
    ved Andst Sogn«). Ved flyt/fjern af et punkt advarer siden også om børn, der låner det (»3 steder vises ved dette
    punkt«).
  - **Den valgte række bliver stående** efter gem (også selv om den ikke længere passer filteret), med sit historikpanel
    og fortryd-knap, indtil redaktøren vælger en anden.
  - **Koordinat-grammatik:** to tal adskilt af `, ` (komma+mellemrum), `;` eller blanktegn; decimaltegn `.` eller `,`;
    tvetydigt input (fx `54,2,10,3`) afvises med en forklaring. Lat først. Ligger punktet uden for Europa
    (lat 30–72, lon −30–60), vises »Byttet om på bredde og længde?« før gem.
  - **Højre — kort:** vælges en række, zoomer kortet ind på punktet, ellers på det overordnede steds punkt
    (`parent_id`, for godser `sted_id`), ellers Danmark. Et klik sætter en nål; nålen kan trækkes. Andre placerede
    punkter i nærheden vises svagt som orientering.
  - **Koordinatfelt** under kortet: viser nålens koordinat (6 decimaler) og tager imod indsat tekst som
    `54.265224, 10.391033` eller `54,265224 10,391033` (punktum eller komma som decimaltegn); et gyldigt input flytter
    nålen.
  - **Præcis/omtrentlig** (radioknapper; standard *præcis*) og knapperne **Gem** og **Fjern punkt** (kun når stedet har
    et punkt). Efter gem opdateres listen; stedet forsvinder fra *Uden punkt*.
  - Har stedet et Wikidata-ID, står det som link ved navnet med teksten »ID'et bevares« og et afkrydsningsfelt
    »Wikidata-ID'et er forkert — fjern det« (sender `p_fjern_qid`).
- **Skrivning:** to nye `Change`-arter i `web/src/data/redaktionWrite.ts` (`placerSted`, `placerGods`), mønstret efter
  `saetEstate` og opført i både `KRAEVER_GYLDIGT_KALD` og `IKKE_DEGRADERBAR`. »Fjern« sender eksplicit `null`; brug
  aldrig `|| null` på tal (0 er en gyldig koordinat). Fortryd sker i den eksisterende historik-/fortrydflade
  (`red_fortryd_change_set`).
- **Kortet:** maplibre med samme grundkort, nøgle og stil som `GeoMap` (genbrug stil/kilde-opsætningen), men en egen
  lille komponent til redigering (`GeoMap` er bygget til visning med klynger og kan ikke tage en trækbar nål).

### Afklaringer efter bygmester-tjek (designerens beslutninger, 7/12)

1. **Et godssted, der også bruges af fakta eller andre godser** (genbrugspar fra spor 2): at flytte godsets punkt er at
   flytte *stedets* punkt — det er ét sted, og det er rigtigt, at alle, der bruger det, følger med. Det tillades.
   UI'et beregner advarslen *før* gem ud fra listens egne tal (ikke fra funktionens returværdi, som først kommer
   bagefter): »Punktet tilhører stedet X, som også bruges af n fakta og m godser«, når n + m > 1, plus lånende børn
   (se »Mangler på kortet«).
2. **Nyt godssted:** navn = godsets navn, type `gods`, forælder = godsets `sted_id` (stedet godset ligger i, typisk
   sognet; NULL hvis ukendt). Der oprettes altid et nyt sted — sammenfald med et eksisterende sted af samme navn
   ryddes op i del B (sammenlægning). Ingen genbrug af eksisterende steder i denne PR.
3. **Stedtype:** et nyt godssted oprettes med `p_place_id = NULL`, så intet eksisterende steds type overskrives. Alle
   249 godssteder i prod har i dag type `gods` (målt 7/12), så en `region`-blokering kan ikke opstå med aktuelle data;
   sker det alligevel, afviser funktionen med 22023 (»området kan ikke have et punkt«), og UI'et viser teksten.
4. **Proveniens ved gem:** `koord_kilde` bliver `redaktoer`, kun når **punktet flyttes** (mere end 1e-6° i lat eller
   lon). Ændres kun præcis/omtrentlig, beholdes kilden og punktet (fx `wikidata`), fordi punktet stadig kommer derfra.
   Radioknapperne forudfyldes med stedets nuværende `koord_sikkerhed` (standard *præcis* for et sted uden punkt).
   Regler og no-op står i database-afsnittet ovenfor, som går forud.
5. **Listen:** alle steder undtagen `land`/`region`, også ubrugte (sorteres nederst). Brug = antal fakta med stedet +
   antal godser, der har det som `sted_id` eller `godssted_id`. Brug som forælder for andre steder tæller ikke.
6. **Fortryd og historik:** `hist_for_subjekt(p_type, p_id)` tager enhver subjekttype. `red_placer_sted` åbner sit
   ændringssæt på (`place`, id), `red_placer_gods` på (`estate`, id); godsets eksisterende historikpanel viser det
   derfor allerede. Siden får et lille historikpanel for det valgte sted/gods med den eksisterende fortryd-knap
   (`fetchHistorik` udvides med subjekttypen `place`); etiket »Kortplacering«. Panelet for et sted viser også
   historikken for de godser, der har stedet som godssted (`hist_for_subjekter('estate', …)`), så oprettelsessættet
   fra `red_placer_gods` kan ses og fortrydes derfra.
7. **Rolle og lås:** se »Låserækkefølge« i database-afsnittet (rettet efter design-review: låsen tages i indpakningen
   *før* rækkelåsen, som i `red_saet_estate`).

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
