# Dual review: kort spor 2 (Wikidata) — delspec 2026-12-03

Review af `docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md` (gren `docs/kort-spor2-wikidata`,
commit 1c491040). Fase 1: Opus-designreview (H1-H12) + Claudes egen præcisionsmåling (C1). Fase 3: Codex adversarial
review (gpt-6.1-sol). Fase 4: afstemning — se sidste afsnit.

## Fase 1 — Opus (H1-H12)

Gennemgået mod worktree `kort-spor2-wikidata` (HEAD 1c491040). Kun læsning, ingen DB-forbindelse. Tal fra prod (143/307
godser osv.) er ikke efterprøvet; kodepåstande er.

## H1 [HØJ] — Ændringssættenes grænser modsiger sig selv, og delte rækker giver fortrydelser, der kræver force eller ikke kan lade sig gøre

**Lokation:** spec B.2, B.3, B.5 (»Alt i samme ændringssæt som koordinaterne«) mod G.3 (»ét ændringssæt pr. sted og pr.
gods … ingen fortrydelse kræver force«); `schema.sql:64`, `schema.sql:3773`, `schema.sql:11553`, `schema.sql:11583`.

**Symptom:** B.5 lægger godsstedets oprettelse, koordinat og godsets flytning i ét sæt. G.3 deler i et sæt pr. sted og et
pr. gods. Med G.3 rører flere sæt samme række:
- et nyt godssted oprettes i gods-sættet (INSERT place), og koordinaten sættes i steds-sættet (UPDATE samme place);
- B.2: to godser med samme QID deler ét sted. Gods A's sæt opretter stedet, gods B's sæt peger `estate.sted_id` på det;
- B.3: et genbrugt sted (»Clausholm«) får `parent_id`/`type` i gods-sættet og koordinat i steds-sættet.

**Verifikation:**
```
-- schema.sql:64 og :3773
  sted_id BIGINT REFERENCES place(id)
-- schema.sql:11550-11553 (red_fortryd_change_set)
    IF v_cur_cmp IS DISTINCT FROM v_forv_cmp THEN
      v_div := v_div + 1;
      IF NOT p_force THEN
        RAISE EXCEPTION 'FEJL: nyere ændring rører %/% — afvist (brug force)', ev.tabel, ev.row_pk;
-- schema.sql:11582-11583
    IF ev.op='INSERT' THEN
      PERFORM _version_delete_row(ev.tabel, ev.row_pk);
```

**Konsekvens:** Fortryder man gods A's sæt alene, afvises det, fordi stedet har fået koordinat siden (divergens). Med
force forsøger fortrydelsen at slette stedet, mens gods B (eller et faktum) stadig peger på det. Det giver en
FK-fejl (23503), som force ikke kommer uden om. Spec'ens løfte om, at »en senere rettelse af ét sted ikke blokerer
fortrydelse af resten«, holder kun for steder, der ikke er godssteder. #409-analogien holder ikke: #409's emner var
disjunkte rækker. Byggeren må vælge mellem B.5 og G.3 uden vejledning.

**Foreslået rettelse i spec'en:** Definér ejerskab pr. række. Brug **ét sæt pr. godssted-klynge**: stedets oprettelse
eller genbrug (parent/type), koordinat og *alle* godser, der flyttes til det. Brug ét sæt pr. øvrigt sted. Intet sted
må stå i to sæt. Fortryd-runbooken fortryder nyeste først, som godser-fase-1. Prøven på stand-in skal fortryde hvert
sæt alene i tilfældig rækkefølge uden force. Skriv i A/G, at en fortrydelse, der sletter et sted, afvises med en
FK-fejl, hvis et senere faktum eller gods peger på stedet (kendt rest).

## H2 [HØJ] — At flytte `estate.sted_id` gør ældre #471-ændringssæt ufortrydelige uden force, og force flytter godset tilbage til sognet

**Lokation:** spec Anti-mål (»En fortrydelse, der efter denne ændring kræver force, hvor den ikke gjorde før«), A sidste
punkt (behandler kun CHECK mod snapshots), B.3/B.4; `schema.sql:11258`, `schema.sql:11317-11360`, `schema.sql:6995`,
`schema.sql:7165`; `docs/runbooks/2026-11-29-godser-fase1-fortryd.md`.

**Symptom:** `log_change` gemmer hele rækken som foer/efter. Alle #471-sæt med et event på en estate-række har derfor
`sted_id` = sognet (eller NULL) i `efter`. Det gælder fase 1's 246 `red_saet_estate` og 20 `red_opret_estate` og
sammenlægningerne med »overtaget«. Fase 2/2b skrev kun relationer (`red_ret_ejerforhold`/`red_nulstil_erhvervelsesmaade`,
fase 2-fortryd-runbooken l. 63) og rammes ikke. Spor 2 ændrer `sted_id` på alle ikke-sammenlagte godser, der ikke er
»ikke et gods«: B.1–3 for de matchede, også de 307 uden sted, og B.4 for de 138 uden match. Bagefter divergerer hvert
af de ældre estate-sæt. (Spec'ens 450 ser ud til at tælle fase 1's 179 sammenlagte skaller med, så niveau-tallene for
godser i Måling og Mål 1 bør regnes om på de aktive rækker.)

**Verifikation:**
```
-- schema.sql:11258 (log_change): hele rækken
  v_old := to_jsonb(OLD); v_new := to_jsonb(NEW);
-- schema.sql:6995 (red_saet_estate) og :7165 (red_sammenlaeg_estate)
  UPDATE estate SET navn = v_navn, slags = v_slags WHERE id = p_estate_id;
    UPDATE estate SET sted_id = v_fra_sted WHERE id = p_til;
-- schema.sql:11351-11352 (_version_upsert_row): alle snapshot-kolonner skrives tilbage
    EXECUTE format(
      'UPDATE %1$I SET (%2$s) = (SELECT %2$s FROM jsonb_populate_record(null::%1$I, $1)) WHERE %3$s',
```

**Konsekvens:**
- Rettelsen af én forkert omdøbning eller sammenlægning fra #471 (runbooken anviser »fortryd netop det ændringssæt …
  fra redaktionens historik«) afvises med »nyere ændring rører estate/… brug force«.
- Med force genskabes hele foer-rækken, også det gamle `sted_id`. Godset flyttes lydløst tilbage til sognet, og
  godsstedet bliver forældreløst.
- Det omvendte gælder også. En senere omdøbning af et gods gør spor 2's gods-sæt divergerende. En runbook efter
  #409-mønstret (»% af % sæt gav divergenser — intet fortrudt«) afviser så hele fortrydelsen.

Anti-målet kan ikke opfyldes for `estate`. Spor 3 undgik problemet med `skip_cols` (spor 3-spec l. 99-104: »Ældre
ændringssæt … kan fortsat fortrydes«). Den udvej findes ikke her, for `sted_id` er redaktionelt og ikke afledt.

**Foreslået rettelse i spec'en:** Omformulér anti-målet ærligt: »ældre estate-sæt fortrydes efter spor 2's sæt for
samme gods«. Tilføj en forudsætning og en henvisning i de tre #471-fortryd-runbooks. Kræv, at spor 2's fortryd-runbook
springer divergerende sæt over og lister dem i stedet for at afvise alt. Droppes B.4 (se H5), røres de ~138 godser uden
match ikke. Notér i decisions, at en tvunget fortrydelse af et ældre gods-sæt nulstiller godsstedet.

## H3 [MIDDEL] — Stikprøvens stopregel passer ikke til den målte præcision og har svag styrke

**Lokation:** spec Måling (»niveau 2 ~3 af 4; søgefund uden for kernen ~7 af 10«), Mål 1, E (»Afvises mere end ~2 af
stikprøvens 30, stopper importen«).

**Symptom:** Mål 1 skriver niveau 2 automatisk som `omtrentlig` (88 godser + 118 steder). Målt præcision er ~75 %, og
søgefund ~70 %. Fordeles de ~30 kort jævnt på niveau 1 og 2, giver niveau 2 alene ~3,75 forventede afvisninger, så
importen stopper efter sin egen regel. Omvendt slipper en reel fejlrate på 10 % igennem med ~41 % sandsynlighed
(P(X≤2 | n=30, p=0,1)), og 15 % med ~15 %. Præcisionstallene er målt før de nye regler D.2–D.4. De kan løfte
niveau 2, men spec'en siger ikke, at stikprøven først tages, når en ny måling har vist hvor meget.

**Verifikation:** (spec)
```
| 2 Omtrentlig: kun navnet passer (typisk landsbyen af samme navn) eller fundet uden for kernen | 88 | 118 | 11 % |
**Præcision i stikprøver:** niveau 1 godser 20/20 rigtige …; niveau 2 ~3 af 4; søgefund uden for kernen ~7 af 10.
- **Afvises mere end ~2 af stikprøvens 30**, stopper importen
```

**Konsekvens:** Enten går processen i stå, eller flere dusin forkerte punkter kommer ud på et offentligt kort. »Omtrentlig
placering« lover læseren, at punktet ligger i nærheden. Det dækker ikke et sted i et andet land (Bayern, Stockholm), og
dermed brydes invariant 7.

**Foreslået rettelse i spec'en:** Lav stopreglen pr. niveau og efter fejltype: en navnefælle i et andet land er en
blokerende fejl, en forskydning på få km er det ikke. Sæt en stikprøvestørrelse, der passer til den tolererede rate. Læg
søgefund uden for kernen på niveau 3 (arket), indtil navnefælle- og kontekstreglerne har vist deres effekt på en ny
måling. Definér i A/F, hvad `omtrentlig` betyder: »samme sted, upræcis placering«, ikke »måske et andet sted«.

## H4 [MIDDEL] — Godsets sogn kan gå tabt, når et sted genbruges eller deles

**Lokation:** spec B.2, B.3 (»Det gamle `sted_id` (sognet) bevares som godsstedets `parent_id`. Genbruges et eksisterende
sted uden `parent_id`, får det godsets sogn«); `schema.sql:46-52`.

**Symptom:** Sognet er i dag kun registreret i `estate.sted_id`. B.3 flytter `sted_id` til godsstedet og bevarer sognet
som `parent_id`, men kun hvis stedet ikke allerede har en forælder. To tilfælde er udefinerede:
- Et genbrugt sted har allerede et andet `parent_id`.
- B.2: to godser med samme QID har hver sit sogn, eller kun det ene har et sogn.

Så overskrives eller kasseres det andet gods' sogn. `parent_id` har heller ingen FK.

**Verifikation:**
```
-- schema.sql:46-52
CREATE TABLE place (
  id        BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  navn      TEXT,
  type      TEXT,                 -- 'sogn','herred','amt','kreds','land'
  parent_id BIGINT,               -- hierarki (self-ref, ingen hård FK)
```

**Konsekvens:** Godssiden viser et forkert sogn eller intet, og kortets sogn-fallback placerer godset forkert. Det oprindelige
gods→sogn-forhold findes så kun i `change_event`, ikke i den levende model.

**Foreslået rettelse i spec'en:** Gør det til en forudsætning i `private.opret_godssted`, at stedets `parent_id` er NULL
eller lig godsets nuværende `sted_id`. Ellers afvises rækken og går i arket (niveau 3). Ved B.2 med forskellige sogne:
del ikke stedet, eller send til arket. Tilføj et testtilfælde for hver af de tre varianter.

## H5 [MIDDEL] — Med B.4 bliver hver senere sammenlægning en »konflikt«, og godset kan forsvinde fra kortet

**Lokation:** spec B.4 (»Godser uden match får også et godssted«), Til byggeren (»det overlevende gods beholder sit«);
`schema.sql:7160-7166`; `packages/core/src/estates.ts:46-56`.

**Symptom:** Efter B.4 har hvert ikke-sammenlagt gods sit eget godssted. `red_sammenlaeg_estate` beholder så altid det
overlevende gods' sted (»konflikt«). Er det overlevende gods' sted et tomt niveau 4-sted, og har det sammenlagte gods
stedet med koordinat, mister godset sin nål: den sammenlagte række filtreres fra kortet. Sammenlægning er et aktivt
workflow: #471 fase 3 og 7b S9's dubletkø.

**Verifikation:**
```
-- schema.sql:7160-7166
  v_sted := CASE WHEN v_fra_sted IS NULL THEN CASE WHEN v_til_sted IS NULL THEN 'ingen' ELSE 'beholdt' END
                 WHEN v_til_sted IS NULL THEN 'overtaget'
                 WHEN v_til_sted = v_fra_sted THEN 'beholdt'
                 ELSE 'konflikt' END;
  IF v_sted = 'overtaget' THEN
-- estates.ts:55: sammenlagte rækker får ingen nål
  return estates.filter((e) => !erIkkeGods(e.slags) && !estateErSammenlagt(String(e.id), sammenlagt));
```

**Konsekvens:** Sammenlægning af dubletter, som er netop den oprydning, der kommer nu, kan fjerne godser fra kortet og
efterlader forældreløse godssteder. Uden B.4 sker det samme, når den overlevende peger på et sogn: også det giver
»konflikt«, og godset står så kun i sognets omtrentlige punkt. B.4 skaber desuden op til ~138 koordinatløse godssteder
(niveau 4, før sammenlagte og genbrug trækkes fra) uden værdi i dag og udvider H2. Lille præcisering: `sammenlagt_i` er
en relation (`relation.rolle`), ikke en kolonne. Spec'en skriver »(`sammenlagt_i` sat)«.

**Foreslået rettelse i spec'en:** Primært: ret `red_sammenlaeg_estate` i dette spor. Den overlevende overtager det
sammenlagte gods' sted, når dens eget er et sogn eller et koordinatløst godssted, og det andet er et godssted med
koordinat. Overtagelsen står i samme ændringssæt. Sekundært: drop B.4, så #602 opretter godssteder efter behov. Skriv
»har en `sammenlagt_i`-relation som subjekt«.

## H6 [MIDDEL] — F beder om de forkerte steder til kortets fallback

**Lokation:** spec F (»Kortets hentning af `place` (i dag kun rækker med `lat`) må derfor også få godsstedernes overordnede
steder med; `buildGeo` falder tilbage ét led op«); `web/src/data/model.ts:191`, `mobile/src/data/load.ts:496`,
`packages/core/src/buildGeo.ts:42-46`.

**Symptom:** Sogne med koordinat hentes allerede, fordi filteret er `lat IS NOT NULL`. Det, der mangler til
fallback'en, er de *koordinatløse godssteder* og kolonnen `parent_id`. `buildGeo` smider desuden steder uden
koordinat væk, før gods-løkken ser dem.

**Verifikation:**
```
// web/src/data/model.ts:191
getAll<RawPlace>(() => supabase.from('place').select('id,navn,lat,lon').not('lat', 'is', null).order('id'))
// packages/core/src/buildGeo.ts:42-46
  const placeById: Record<string, { navn: string; lat: number; lon: number }> = {};
  (places || []).forEach((p) => {
    if (p.lat == null || p.lon == null) return;
```

**Konsekvens:** En bygger, der følger teksten, tilføjer »forældre«, som allerede er med, og fallback'en udløses aldrig.
Godser uden egen koordinat forbliver usynlige, så mål 2/3's dækning og PE's afgørelse (sogn-fallback) mangler. Uden FK
på `parent_id` kan PostgREST heller ikke indlejre forælderen.

**Foreslået rettelse i spec'en:** Skriv: hent `id,navn,lat,lon,parent_id,type,koord_sikkerhed` for `lat IS NOT NULL OR
type = 'gods'`, eller blot alle steder (~1.200 rækker). `buildGeo` holder et opslag over alle steder og bruger forælderens
koordinat for godspunkter, når godsstedet mangler koordinat. Samme ændring i web og mobil, og en kerne-test af fallback'en.

## H7 [MIDDEL] — Spor 2 kan spærre 7b-importens fortrydelse (rækkefølge ikke fastlagt)

**Lokation:** spec C (nævner kun 7b som writer), G (ingen rækkefølge mod 7b); `schema.sql:27326-27328`,
`schema.sql:27720-27738`; 7b-spec `2026-12-01-7b-samlet-importvej-design.md:307, 337-340`.

**Symptom:** 7b's fortrydelse kræver, at hver række på skrivelisten (klassen `slettes` omfatter nye steder og godser)
svarer til efterbilledet. Ingen `change_event` fra et fremmed sæt må ramme rækkerne. Efterbilledet er en sha over
`to_jsonb(række)` minus cache-kolonner. Det giver to forløb:
- 7b's data finaliseres før spor 2's DDL. Så ændrer de nye place-kolonner (null-nøgler, ikke cache) sha'en for alle 7b's
  steder.
- Spor 2's datablok kører efter 7b. Så rører den 7b's godser og steder (`sted_id`, koordinat, godssted) i fremmede sæt.

**Verifikation:**
```
-- schema.sql:27326-27327 (creation_import_tabelklasse)
    ('place', 'slettes', 'nye steder, importen opretter'),
    ('estate', 'slettes', 'nye godser, importen opretter'),
-- schema.sql:27735-27737 (creation_import_after_sha)
  SELECT coalesce(array_agg(p.kolonne),'{}') INTO v_cache
    FROM private.creation_import_projektion() p WHERE p.tabel=p_tabel AND p.art='cache';
  RETURN private.reimport_canonical_json_sha256(v_row - v_cache);
```

**Konsekvens:** 7b-importen (Walstorp/Muggele) kan ikke fortrydes inden for sit vindue og ender i manuel disposition.
Det er betinget: sammenligningen er specificeret i 7b (§6.2 pkt. 2), men endnu ikke i `schema.sql`. L0 er i prod, og
PR 2 er på vej, så de to spor kører parallelt.

**Foreslået rettelse i spec'en:** Fastlæg, at spor 2's DDL går i prod før nogen 7b-finalize. Kun `art='cache'` trækkes
fra sha'en, og de nye kolonner er redaktionelle, så de kan ikke klassificeres som cache. Datablokken udelader rækker på
en åben 7b-skriveliste: mål det i G som forudsætning. Skriv en linje om rækkefølgen i begge specs og i decisions.

## H8 [MIDDEL] — Mønstret for »private-funktion i et ændringssæt« findes ikke, og der mangler forudsætninger pr. række

**Lokation:** spec C (»kræver at være kaldt inde i et ændringssæt, efter samme mønster som de eksisterende prod-blokke
(#409/spor 3)«), G.3, Til byggeren; `schema.sql:11250-11252`; spor 3-spec l. 127-129; `docs/runbooks/2026-12-01-dato-409.sql`.

**Symptom:**
- Spor 3 skrev uden ændringssæt (bulk-sti, `skip_cols`). #409 åbnede sættet som ejer og kaldte en *offentlig* `red_*`
  under `SET LOCAL ROLE authenticated`. Ingen af dem er en `private`-funktion, der selv kræver et aktivt sæt.
- `log_change` logger intet, når intet sæt er aktivt. En glemt `begin_change_set` giver derfor en lydløs,
  ujournaliseret overskrivning.
- #409 tjekkede desuden hver række mod planen (»står ikke som planen — intet skrevet«), før den skrev. G.3 nævner kun
  filens hash. Data er målt 2/12, og godser sammenlægges, omdøbes og oprettes løbende.

**Verifikation:**
```
-- schema.sql:11250-11252 (log_change)
  v_cs := current_setting('app.change_set_id', true);
  IF v_cs IS NULL OR v_cs = '' THEN RETURN NULL; END IF;  -- bulk-load-sti: ingen logning
-- spor 3-spec l. 128-129
  uden ændringssæt (bulk-sti; de nye kolonner er skip_cols og logges ikke). Triggeren beregner. Ingen ny `red_*`-funktion,
```

**Konsekvens:** Byggeren skal opfinde mønstret. Uden en hård vagt kan invariant 1 brydes lydløst. Uden forudsætninger
kan koordinater og godssteder havne på godser, der siden er sammenlagt, omdøbt eller flyttet, eller på steder, hvis navn
er rettet.

**Foreslået rettelse i spec'en:** Kræv i kernen: `RAISE` hvis `app.change_set_id` er tom, og tag fortryd/slet-låsen delt
(R37B-6-mønstret). Kræv i datablokken pr. række de forventede værdier fra den frosne fil: `place.navn/lat/lon/parent_id`,
og `estate.navn/slags/sted_id` uden `sammenlagt_i`. Afvigelse afviser rækken med navngivet fejl, som i #409.

## H9 [LAV] — Godssidens regel bygger på `type = 'gods'`, som B.1 ikke sætter ved genbrug, og tom forælder er udefineret

**Lokation:** spec F (»har godsets sted `type = 'gods'`, vises stedets overordnede sted … ellers som i dag«), B.1, D.5;
`web/src/data/public.ts:180-184`, `mobile/src/data/besiddelser.ts:39`.

**Symptom:** Ved genbrug af et eksisterende sted siger B.1 ikke, at `type` sættes til `'gods'`. D.5 kan give det
P31-typen `by` eller NULL (genbrug uden QID). Så rammer »ellers som i dag« → stedets eget navn (»Clausholm«) vises som
beliggenhed, hvilket er anti-målet. Hertil kommer godssteder uden forælder. Det gælder de aktive af de 307 godser uden
sted, matchede eller ej (B.1 »eller NULL«). Reglen siger ikke, at der så vises intet.

**Verifikation:**
```
// web/src/data/public.ts:180-184
    const stedId = (orThrow(est, 'fetchEstateInfo/estate') as { sted_id: number | null } | null)?.sted_id;
    if (stedId) {
      const plRes = await supabase.from('place').select('navn').eq('id', stedId).maybeSingle();
      const pl = orThrow(plRes, 'fetchEstateInfo/place');
      sted = (pl as { navn: string | null } | null)?.navn ?? '';
```

**Konsekvens:** Godssiden viser godsets eget navn som beliggenhed for genbrugte steder og eventuelt for de 307.

**Foreslået rettelse i spec'en:** `opret_godssted` sætter altid `type = 'gods'`, også ved genbrug; gods-handlingen vinder
over P31. Godssiden: `type = 'gods'` → forælderens navn, eller tomt hvis der ingen forælder er, aldrig stedets eget navn.
To kald i begge apps, fordi `parent_id` ikke har en FK.

## H10 [LAV] — Værdidomænerne håndhæves ikke på tabelniveau; CHECK-fælden er indrammet forkert

**Lokation:** spec A (»Regler (CHECK)«; `type`-værdier »skal i vocab; byggeren finder den rigtige scheme«), C
(»kilde/sikkerhed i vokabularet« valideres i `saet_stedkoordinat`); `schema.sql:6798-6800`, `schema.sql:6827`,
`R/geo-enrich/run-geo-enrich.R:62`.

**Symptom:**
- A's CHECK'er dækker kun, om felterne er sat, ikke værdierne af `koord_kilde`, `koord_sikkerhed` og `type`.
  Værdierne valideres kun inde i kernen. #602's `red_*`, fortryd (`_version_upsert_row`) og rå writere kommer uden om.
  Repoets mønster er en trigger mod `vocab` (`trg_estate_slags`).
- Om ældre snapshots: intet i `schema.sql`/`db-migrations.sql` skriver `place` i et ændringssæt (grep: ingen
  `INSERT INTO place`/`UPDATE place`). Antallet er sandsynligvis 0, og målingen er hurtig.
- En CHECK-overtrædelse under fortryd er en hård fejl, som force ikke omgår. Anti-målet burde sige »umulig«, ikke »kræver
  force«. Spec'ens idé om en CHECK, der »tillader manglende kilde, hvis `lat` kommer fra et ældre snapshot«, kan ikke
  udtrykkes som CHECK.
- `R/geo-enrich --apply` (`UPDATE place SET lat=$1, lon=$2 …`) fejler efter CHECK'en. Det er ønskeligt, men bør stå
  i spec'en.
- Konkret CI-fælde: `tests/sql/test-creation-import.sql:1116` indsætter et sted med `lat`/`lon`, men uden kilde og
  sikkerhed (7b's sha-test). Den bliver rød af CHECK'en og skal rettes i samme PR. Fiksturen
  `db-verify.sql:10234` (`INSERT INTO place(id,navn,type) … 'sogn'`) kræver, at `sogn` er i vokabularet.

**Verifikation:**
```
-- schema.sql:6798-6800 (mønstret: validate_estate_slags)
  IF NEW.slags IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.vocab v WHERE v.scheme = 'estate_slags' AND v.code = NEW.slags) THEN
    RAISE EXCEPTION 'ESTATE_SLAGS_UKENDT: »%« er ikke en art af gods', NEW.slags USING ERRCODE = '23514';
# R/geo-enrich/run-geo-enrich.R:62
        "UPDATE place SET lat=$1, lon=$2 WHERE id=$3 AND navn=$4 AND (lat IS NULL OR lon IS NULL)",
-- tests/sql/test-creation-import.sql:1116
  INSERT INTO public.place(navn,type,lat,lon) VALUES('testsogn-f','sogn',0.1::float8+0.2::float8,12.345678901234567::float8)
```

**Konsekvens:** Ugyldige koder kan komme ind via andre veje end kernen (invariant 9). Ellers kun uklarhed for byggeren.

**Foreslået rettelse i spec'en:** Brug en trigger (BEFORE INSERT OR UPDATE OF type, koord_kilde, koord_sikkerhed) mod
`vocab`, med NULL tilladt, eller CHECK-lister for kilde og sikkerhed. Navngiv schemes, fx `place_type`,
`koord_kilde`, `koord_sikkerhed`, og verify-lås dem. Skriv i A, at målingen forventes at give 0, og at CHECK'en så
lægges uden undtagelse. Notér geo-enrich som spærret.

## H11 [LAV] — D.6 (»ikke i repoet«) passer ikke med datablokkens form

**Lokation:** spec D.6, G.3 (»kalder kernen … fra den frosne fil (hash tjekkes i blokken)«);
`docs/runbooks/2026-12-01-dato-409.sql:1-4`; `db-rls.sql:355-361`.

**Symptom:** En SQL-blok kan ikke læse eller hashe en fil i `~/.private`. #409-mønstret er en *genereret* runbook med
alle data indlejret, committet i `docs/runbooks/` (29.489 linjer). En bygger, der følger det mønster, committer netop
det, D.6 forbyder. Begrundelsen er desuden svag: `place` er i forvejen fuldt læsbar for anon. D.0 har allerede fjernet
steder, der kun bruges af levende.

**Verifikation:**
```
-- docs/runbooks/2026-12-01-dato-409.sql:1-3
-- #409: 1939's datoer får deres læste grænser.
-- Genereret af tools/dato-409/maal.py --runbook; ret ikke i hånden (generér igen fra planen).
-- Plan sha256 d10e5ea8… · kilde_db d409_prodkopi_20261201115412 · kilde_hash b4e40ba5…
-- db-rls.sql:355-361: 'place' i listen med grant select … to anon + anon_read using (true)
```

**Konsekvens:** Enten bryder byggeren spec'en, eller blokken bliver uklar. Det er ikke et reelt læk.

**Foreslået rettelse i spec'en:** Skriv eksplicit: runbooken genereres til `~/.private/kort-spor2-wikidata/`, og repoet
får generator, test og runbookens sha. Eller tillad runbooken i repoet med begrundelsen ovenfor. Vælg én af dem.

## H12 [LAV] — G mangler en DDL-fortryd og rækkefølgen ved tilbagerulning

**Lokation:** spec G.1/G.2 (ingen fortryd af DDL-blokken nævnt); spor 3's
`docs/runbooks/2026-12-02-kort-spor3-perioder-fortryd.sql` som mønster; `web/src/data/model.ts:191`.

**Symptom:** Spor 3 havde en fuld DDL-fortryd med vagter, katalogparitet og opgraderingstest. Spor 2's G nævner kun
fortryd af datablokken. Efter merge vælger webben de nye kolonner. Ruller man DDL'en tilbage før appen, fejler
`select(…,type,koord_sikkerhed…)`. `.catch` gør det til et tomt kort uden fejl.

**Verifikation:**
```
// web/src/data/model.ts:191
… .select('id,navn,lat,lon').not('lat', 'is', null).order('id')).catch((e) => { console.warn('[loadModel] place utilgængelig — intet geo:', e); return [] as RawPlace[]; }),
```

**Konsekvens:** En tilbagerulning i forkert rækkefølge giver et lydløst tomt kort i prod.

**Foreslået rettelse i spec'en:** Tilføj G.1b med en DDL-fortryd-runbook efter spor 3-mønstret, inklusive opgraderingstest.
Den kan kun køres, når datablokken er fortrudt og web er rullet tilbage. Nævn `NOTIFY pgrst, 'reload schema'`.

## Fase 1 — Claude (C1)

## C1 [MIDDEL] — »sikker« er kun målt for godser; for steder dækker niveau 1 også omtrentlige match
**Lokation:** spec Måling (»Præcision i stikprøver: niveau 1 godser 20/20«), D.1, E.
**Symptom:** stikprøven 20/20 var kun godser med herregårds-/slottype. Niveau 1 for steder tæller også by og kirke.
**Verifikation (målt 3/12, `sample_t1.py`, seed 2026, 40 af 179 niveau 1-steder brugt af synlige fakta, 705 fakta):**
39/40 rigtig koordinat (mindst landsbyniveau); 1 fejl: »Skovridergården ved Støvring« → Skovridergården i Dyrehaven
(55.79,12.58) — kontekst ignoreret. Men flere er reelt omtrentlige: kirke uden eget emne falder tilbage til byen
(»Selent Kirke« → Selent, »Glückstadt Slotskirke« → Glückstadt, »Tønder Kirke« → Tønder); godsnavn → kommune (Damp,
Pronstorf, Dobersdorf). Typefejl med rigtig koordinat: »Kiel« (57 fakta) → forbundsdagsvalgkredsen »Kiel«.
**Konsekvens:** omtrentlige punkter vises uden usikkerhedsmærke (invariant 7); `place.type` bliver forkert for Kiel.
**Foreslået rettelse:** (a) match via kirke→by-fallback (`art = 'by'`) og gods-navn → kommune/landsby er højst
`omtrentlig`; (b) stikprøven (E) får en fast kvote pr. niveau × slags (sikre steder, sikre godser, omtrentlige);
(c) P31-typetabellen frasorterer administrative konstruktioner (valgkreds, kommune som forvaltningsenhed) eller
foretrækker et by-emne med samme navn og koordinat i nærheden.
