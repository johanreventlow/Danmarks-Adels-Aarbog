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

## Fase 3 — Codex adversarial review (gpt-6.1-sol, 2026-12-03)

Gennemgangen er statisk og skrivebeskyttet. Ingen database, netværk eller filer er ændret. SQL-forløbene nedenfor er udledt af funktionernes faktiske kode; de er ikke kørt mod PostgreSQL. Prod-tal, private målescripts og 7b-spec’en findes ikke i pakken og er derfor ikke efterprøvet.

**Spec** nedenfor er [Wikidata-delspec’en](docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md). **Udkast** er [reviewet med H1–H12 og C1](docs/reviews/2026-12-03-kort-spor2-spec-review.md). De fem centrale funktioner — logning, upsert, delete, fortryd og godssammenlægning — har identiske funktionskroppe i `schema.sql` og migrationernes seneste definitioner.

### H1 — bekræftet

**HØJ.** Spec:139–142 kræver »Alt i samme ændringssæt som koordinaterne«, mens Spec:219 kræver »ét ændringssæt pr. sted og pr. gods«. Ved delt godssted er disse grænser uforenelige.

`schema.sql:11533` afspiller events i »`ORDER BY seq DESC`«; `schema.sql:11550–11553` afviser divergens, og `schema.sql:11582–11585` sletter indsatte rækker. Fremmednøglerne fra `estate.sted_id` og `fact.sted_id` står i `schema.sql:64` og `schema.sql:3773`. Derfor kan en særskilt koordinatændring udløse divergens, og et andet gods’ reference kan blokere sletningen også med force.

**Rettelsen holder kun delvist:** ét sæt pr. godssted-klynge løser importens indbyrdes overlap, forudsat at alle godser og stedets ændringer indgår. Det løser ikke H2’s ældre historik eller senere referencer. Prøven med tilfældig fortrydelsesrækkefølge skal afgrænses til importens uafhængige klynger.

### H2 — bekræftet

**HØJ.** `place` og `estate` har tomme `skip_cols` i `schema.sql:11041–11043`. `log_change` gemmer »`to_jsonb(OLD)`« og »`to_jsonb(NEW)`« (`schema.sql:11258`). En omdøbning via `red_saet_estate` journaliserer derfor også rækkens daværende `sted_id`, selv om selve UPDATE’en kun ændrer navn og slags (`schema.sql:6995`).

Flyttes `sted_id` senere, divergerer det gamle sæt. Force genskaber snapshot-kolonnerne gennem `_version_upsert_row` (`schema.sql:11332–11353`) og kan dermed flytte godset tilbage til sognet.

Runbookens anvisning om at fortryde én forkert handling findes faktisk i `docs/runbooks/2026-11-29-godser-fase1-fortryd.md:6–8`. Antallet af konkret berørte aktive godser kan ikke fastslås uden data.

**Rettelse:** afgræns anti-målet og fastlæg afhængighedsrækkefølgen. H1’s klynger ophæver ikke dette problem. At springe divergerende sæt over giver en **delvis** fortrydelse; runbooken må ikke rapportere fuld genskabelse.

### H3 — omkalibreret

**MIDDEL for betydningen af usikkerhed; den påståede procesmodsigelse er ikke bevist.** Spec:34–40 beskriver fejl før de nye matcherregler i Spec:168–175. At stopreglen afviser sådanne resultater, er dens tilsigtede funktion.

Binomialberegningerne er efterregnet: sandsynligheden for højst to fejl blandt 30 er **41,14 %** ved 10 % fejlrate og **15,14 %** ved 15 %. Men spec’en fastlægger ingen tolereret populationsfejlrate, som stikprøven kan bedømmes imod. »Flere dusin forkerte punkter« er derfor en fremskrivning.

Det reelle problem er Spec:167: »Niveau 2 → `omtrentlig`«, selv om niveauet også omfatter usikker identitet. Forkert navnefælle og upræcis placering kræver forskellige afgørelser.

**Rettelse:** skeln mellem identitetsfejl og geografisk upræcision. Udkastets automatiske flytning af alle søgefund uden for kernen til niveau 3 følger ikke af kodebeviset.

### H4 — omkalibreret

**MIDDEL.** Konflikten mellem forskellige sogne er reel. Spec:139–140 lover at bevare det gamle sogn, men udfylder kun en tom forælder. `schema.sql:50` har én »`parent_id BIGINT`« og udtrykkeligt »ingen hård FK«. To forskellige eksisterende sognerelationer kan ikke begge bevares ved at dele ét godssted med én forælder.

Derimod er varianten **kun ét gods har et sogn** ikke i sig selv tabsgivende: sognet kan udfylde den fælles tomme forælder og bevares.

**Rettelsen skal justeres:** afvis modstridende, ikke-NULL sogne eller få en eksplicit afgørelse. Et gods uden hidtidigt sogn behøver ikke afvises, fordi det genbrugte sted allerede har en forælder. Tilføj også selvreferencekontrollen i NY3; udkastets foreslåede lighedsvagt tillader den.

### H5 — omkalibreret

**MIDDEL.** Korttabet er bekræftet. `schema.sql:7160–7165` overtager kun kildens sted, når målets `sted_id` er NULL; ellers bliver forskellige steder »`konflikt`«. Den sammenlagte række filtreres bort i `packages/core/src/estates.ts:55`. Et tomt godssted på den overlevende række kan således skjule kildens præcise placering.

Men formuleringen »hver senere sammenlægning« er for bred: samme sted giver ingen konflikt, og to brugbare steder medfører ikke nødvendigvis korttab.

**Den foreslåede rettelse skaber nye fortrydelsesafhængigheder.** Lad A og B have hver sit importsæt og godssted. Efter rettelsen overtager A B’s sted under sammenlægningen:

- A’s importsæt divergerer nu på `estate.sted_id`.
- B’s importsæt kan ikke slette B’s godssted, fordi A peger på det — FK’en i `schema.sql:64` blokerer også med force.

Sammenlægningen skal derfor fortrydes først. Rettelsen kræver denne kontrakt og regressionstilfældet; »samme ændringssæt« alene løser det ikke. At droppe B.4 løser heller ikke varianten med sogn på målet.

### H6 — bekræftet

**MIDDEL.** Begge klienter henter allerede alle steder med koordinat:

- `web/src/data/model.ts:191`: »`.not('lat', 'is', null)`«.
- `mobile/src/data/load.ts:496`: samme filter.

De mangler de koordinatløse godssteder og `parent_id`. Desuden udfører `packages/core/src/buildGeo.ts:45` »`if (p.lat == null || p.lon == null) return`«, så disse rækker forsvinder før godsopslaget.

Spec:207–208’s instruks om at få **forældrene** med identificerer derfor den forkerte manglende population.

**Rettelsen holder:** hent også de koordinatløse godssteder, bevar et opslag over alle relevante steder, og slå derefter den effektive koordinat op. Begge klienter skal følge samme kontrakt. Fallback skal fortsat markeres omtrentligt og må ikke tilsidesætte den tilsigtede udelukkelse i NY5.

### H7 — omkalibreret

**MIDDEL, betinget integrationsrisiko.** Hashpåstanden er bekræftet. `schema.sql:27733–27737` hasher hele rækken og trækker kun cachefelter fra:

> `RETURN private.reimport_canonical_json_sha256(v_row - v_cache);`

Finalisering gemmer denne hash (`schema.sql:27921–27924`). Nye NULL-kolonner ændrer derfor efterbilledet. `place` og `estate` er begge klassen `slettes` (`schema.sql:27326–27327`).

Derimod kan pakkens kode ikke bevise den beskrevne komplette 7b-fortrydelsesadfærd; den refererede 7b-spec og konkrete importtilstand mangler. Udkastet erkender også selv denne grænse.

**Rettelse:** indfør en integrationsforudsætning om finaliserede importer med bevaret fortrydelsesmulighed. At udelade kun *åbne batcher* er utilstrækkeligt: efterbillederne gemmes netop ved finalisering. DDL før relevante finaliseringer er en brugbar løsning, men den faktiske prod-rækkefølge er ubekræftet.

### H8 — omkalibreret

**MIDDEL for manglende tilstandsforudsætninger.** Påstanden om `log_change` er korrekt:

> `IF v_cs IS NULL OR v_cs = '' THEN RETURN NULL; END IF;`

Det står i `schema.sql:11252`. Der findes ingen generel runtime-vagt på `place`, som ophæver denne bulksti. Den eksisterende verify-vagt kontrollerer registry-dækning og logtriggernes eksistens (`db-verify.sql:12171–12212`), ikke et aktivt ændringssæt.

Men Spec:150 kræver allerede et aktivt sæt, og Spec:248 overlader bindingens implementering til byggeren. Det er derfor for stærkt at beskrive selve kravet som manglende.

Der findes også et relevant mønster i #409: afvis aktivt fremmed sæt, åbn emnets sæt, kontrollér retur-id og nulstil konteksten (`docs/runbooks/2026-12-01-dato-409.sql:1149–1161`). Spor 3 er derimod en bulksti.

**Rettelse:** behold den lokale vagt i kernen, og kræv godkendt førtilstand kontrolleret **under lås før skrivning**. En filhash opdager ikke senere omdøbning eller sammenlægning. `begin_change_set` genbruger desuden et aktivt sæt (`schema.sql:11219–11221`); batchløkken skal bevise de aftalte sætgrænser.

### H9 — afvist

Udkastet overser Spec:154’s eksplicitte eftertilstand:

> »Et gods’ sted har `type = 'gods'`« … »tilstanden efter importen«.

Kravet gælder dermed også genbrugte steder. At B.1 gentager typen ved oprettelse og ikke ved genbrug, ophæver ikke denne eftertilstand.

Begge nuværende læsere bruger tom tekst, når stednavnet mangler (`web/src/data/public.ts:184`, `mobile/src/data/besiddelser.ts:44–45`). Spec:198–199 kræver forælderens navn for et godssted, og anti-målet i Spec:75 forbyder godsets eget navn som beliggenhed. Der er ikke dokumenteret et selvstændigt alvorligt hul her.

Udkastets universelle »altid gods« skal dog afstemmes med områdemajoraterne; se NY5.

### H10 — omkalibreret

**MIDDEL for CHECK-kompatibilitet og den konkrete testfikstur.** `tests/sql/test-creation-import.sql:1116` indsætter faktisk:

> `INSERT INTO public.place(navn,type,lat,lon)`

uden de nye proveniensfelter. Den beskrevne strenge CHECK vil derfor afvise fiksturen; testen er ikke kørt her.

Force omgår heller ikke en CHECK: `_version_upsert_row` udfører almindelig UPDATE/INSERT (`schema.sql:11351–11358`). En CHECK kan ikke ud fra rækken afgøre, om koordinaten stammer fra et gammelt snapshot.

Derimod angiver Spec:107–113 allerede felternes domæner, og Spec:111 kræver typerne i `vocab`. Den præcise tabelhåndhævelse er en implementeringsdetalje, som bør testes mod mønstret i `schema.sql:6798–6800`.

**Rettelse:** kræv gyldige domæner på alle skriveveje og opdatér fiksturen. Skriv ikke, at snapshotmålingen »forventes at give 0«: koden uden synlige place-writers beviser ikke fravær af historiske events. Den citerede R-fil findes heller ikke i pakken.

### H11 — afvist

Spec:178–180 kræver udtrykkeligt en privat inputfil. Det modsiges ikke af Spec:218–219’s krav om hashkontrol i datablokken. En runner kan indlæse filen i en midlertidig tabel eller generere en privat SQL-fil; databaseprocessen behøver ikke selv læse brugerens hjemmemappe.

At #409 bruger en committet, genereret runbook (`docs/runbooks/2026-12-01-dato-409.sql:1–6`) gør ikke commit af spor 2’s data obligatorisk. D.6’s eksplicitte privatkrav har forrang.

`place` er ganske rigtigt offentligt læsbar gennem `db-rls.sql:355–369`, men det tillader ikke automatisk offentliggørelse af arkets personkontekst. Udkastets alternative forslag om at tillade runbooken i repoet bør derfor ikke accepteres uden særskilt indholdsvurdering.

### H12 — afvist

Fremadrettet rækkefølge er korrekt og eksplicit: **DDL → merge → data** (`Spec:215–220`, `Spec:234`).

Manglende fuld DDL-fortryd er ikke i sig selv en fejl: datablokken kan fortrydes, mens kompatible kolonner og funktioner bliver liggende. Det er også et eksisterende mønster; godsrunbooken siger »DDL’en … bliver liggende« (`docs/runbooks/2026-11-29-godser-fase1-fortryd.md:10`).

Udkastets tekniske observation er korrekt: fjernes kolonner, som klienterne læser, kan kortet blive tomt via fejlfallbacken (`web/src/data/model.ts:191`, `mobile/src/data/load.ts:496–497`). Men spec’en instruerer ikke i denne usikre handling. Hvis fuld DDL-tilbagerulning tilføjes, skal **begge** klienter håndteres før kolonnerne fjernes; det begrunder ikke i sig selv et blokerende fund.

### C1 — omkalibreret

**MIDDEL; klassifikationsproblemet er understøttet, målingen er ubekræftet.** `sample_t1.py`, kandidaterne og stikprøvens 40 svar findes ikke i pakken. Derfor kan hverken 39/40 eller de konkrete Wikidata-koblinger efterprøves.

Designproblemet kan derimod konstateres: niveau 1 beskrives med en bred typeoverensstemmelse (`Spec:29`), og hele niveauet oversættes til `sikker` (`Spec:167`). Der mangler en regel om, at den matchede geografiske enhed også skal svare til det efterspurgte sted — eksempelvis kirken frem for kirkebyen.

**Rettelsen holder:** markér dokumenteret fallback til by/kommune som omtrentlig, og dæk sted/gods samt relevante fallbacktyper i kontrollen. Nye regler må ikke godkendes alene på den utilgængelige stikprøves tal.

### NY1 [HØJ] — Fortryd kan lykkes og efterlade senere stedreferencer uden mål

H1 omtaler FK-afvisning, men flere eksisterende stedreferencer har **ingen FK**.

`schema.sql:3784–3787` lagrer relationers ender polymorft. `db-verify.sql:10235–10238` viser understøttede relationer fra media til `place`. `place.parent_id` har heller ingen FK (`schema.sql:50`).

**Konkret forløb:** spor 2 opretter godssted P og flytter et gods til P. Et senere sæt knytter et billede til P. Billedrelationen ændrer ikke selve P. Fortryd af importsættet kan derfor bestå rækkesammenligningen, flytte godset tilbage og udføre:

> `DELETE FROM %I WHERE %s`

via `schema.sql:11367`. Billedrelationen bliver stående med et ikke-eksisterende mål. Senere børn med `parent_id=P` har samme problem.

Fortrydelsens afsluttende linkvagt omfatter kun `person`, `family` og `media` (`schema.sql:11610`), ikke `place`. `red_doede_links` kan efterfølgende rapportere stedlinks (`schema.sql:14394`), men forhindrer ikke sletningen.

**Rettelse:** stedets fortrydelseskontrakt skal omfatte alle indgående referencer under en låseprotokol, der forhindrer nye referencer under kontrollen. Afvis sletning ved senere afhængigheder; afprøv både polymorfe referencer og `parent_id`.

### NY2 [HØJ] — Arkets personkontekst er ikke afgrænset af stedernes inputfilter

Spec D.0 filtrerer **steder** efter mindst én synlig anvendelse. Spec:188–189 tillader derefter kontekst med »antal; nogle afdøde personer med begivenhed og år« uden at kræve samme synlighed for hver kontekstrække.

Et sted, som både bruges af en offentlig og en privat person, består stedfilteret. En efterfølgende optælling eller udvælgelse af alle afdøde brugere kan derfor medtage privat personkontekst.

Den eksisterende synlighedskontrakt er desuden stærkere end afdød/ikke-privat: `db-rls.sql:105–110` kræver også ikke-staged og:

> `not public.person_gruppe_skjult(pid)`

Sidstnævnte skjuler også et tilsyneladende afdødt alias, når et andet medlem af identitetsgruppen er levende eller privat (`schema.sql:7824–7840`).

**Rettelse:** kræv `person_offentlig`-ækvivalent synlighed for **alle** personnavne, eksempler og optællinger i eksport, stikprøve og ark. At `place` selv er anon-læsbar beskytter ikke personkonteksten. Dette er et hul i eksportkontrakten; der er ikke påvist en eksisterende lækket fil.

### NY3 [MIDDEL] — Et allerede korrekt sted kan blive sin egen forælder

Spec:139–140 behandler godsets aktuelle `sted_id` som et sogn. Koden garanterer ikke den betydning: `red_opret_estate` accepterer ethvert eksisterende sted og skriver id’et direkte (`schema.sql:10519–10526`); mobilwriteren videresender det (`mobile/src/data/redaktionWrite.ts:343–349`).

**Tilladt tilstand:** et gods peger allerede på sit eget sted P, og P har ingen forælder. B.1 genbruger P; B.3 bruger det gamle `sted_id=P` som forælder. Resultatet bliver `P.parent_id=P`.

Ingen constraint på `place` forhindrer dette (`schema.sql:46–52`). H4’s foreslåede vagt tillader også tilfældet, fordi den eksisterende forælder er NULL.

**Konsekvens:** godssiden kan igen vise godsets eget navn som beliggenhed, og koordinatløs fallback kan ikke finde et overordnet sogn.

**Rettelse:** skeln mellem et hidtidigt godssted og en hidtidig administrativ placering. Genbrug af den aktuelle stedreference skal være en no-op for hierarkiet; afvis selvreference og cykler. Tilfældet er schema-tilladt, men ikke påvist i prod.

### NY4 [MIDDEL] — Vielsessteder på familiefakta mangler en inputvej

Spec:164–166 tillader steder gennem fakta om en synlig person, godser og deres overordnede steder. Den angiver ingen selvstændig adgang gennem offentlige **familiefakta**.

Kortet har allerede denne datakilde:

> `f.subjekt_type === 'family' && ft === 'vielse'`

i `packages/core/src/buildGeo.ts:107`. Et sted, der kun bruges til en offentlig families vielse, falder dermed uden for den beskrevne inputpopulation og bliver ikke beriget.

**Rettelse:** medtag steder fra offentlige familiefakta med `family_offentlig` som gate. Den eksisterende gate kræver mindst ét medlem og ingen ikke-offentlige medlemmer (`db-rls.sql:127–134`). Brug samme afgrænsning i arkets kontekst og optællinger.

### NY5 [MIDDEL] — Områdemajorater bliver omfattet af sogn-fallback

Spec:125–127 kræver, at et majorat, hvis match er et område, får:

> »ingen koordinat — samme regel som lande og regioner«.

Men Spec:205–208 placerer generelt godser uden egen koordinat på forælderens punkt. Et områdemajorat med et koordinatsat sogn får derfor alligevel en nål.

Samtidig kræver Spec:154 `type='gods'` efter importen. Det fjerner muligheden for at bruge områdets `type='region'` som entydig udelukkelsesgrund. `godserPaaKortet` filtrerer kun ikke-godser og sammenlagte rækker (`packages/core/src/estates.ts:49–55`).

**Rettelse:** skeln mellem manglende præcis koordinat og en enhed, der bevidst skal holdes ude af punktkortet. Fastlæg denne forskel i data-/læserkontrakten, og lad fallback respektere den. Ellers kan byggeren ikke samtidig opfylde B, C og F.

**Samlet dom: NO-GO.** Blokerende er H1–H2’s uafklarede fortrydelseskontrakt, NY1’s mulighed for succesfuld fortryd med efterladte referencer og NY2’s utilstrækkelige synlighedskontrakt for arket. H5’s rettelse kræver en eksplicit afhængighedsrækkefølge, og NY5 kræver en entydig afgørelse før implementering. H9, H11 og H12 bør ikke videreføres som selvstændige blokeringer.

## Fase 4 — afstemning (2026-12-03)

Verdict: **NO-GO for spec'en i nuværende form** (Codex: NO-GO; Claude enig). Kernen er fortrydelseskontrakten.

**Bekræftet (efterprøvet af Claude i denne afstemning):**
- **H1:** `red_fortryd_change_set` afspiller i `seq DESC`, afviser divergens (`schema.sql:11533`, `:11550-11553`) og sletter
  indsatte rækker (`:11582-11585`). B.5 og G.3 kan ikke begge gælde.
- **H2:** `log_change` gemmer hele rækken (`:11258`), og sammenligningen bruger de kolonner, der står på begge sider
  (`:11539-11549`). `estate.sted_id` står i alle ældre gods-sæt. At flytte det gør dem divergerende, og force genskaber
  sognet (`_version_upsert_row`, `:11351-11353`).
- **H8:** `log_change` logger intet uden aktivt sæt (`:11252`).
- **NY1:** relationers ender er polymorfe uden FK (`schema.sql:3784-3787`). Vagten efter fortryd tjekker kun
  person/family/media (`:11610`). `place.parent_id` har ingen FK (`:50`).
- **NY2:** `person_offentlig` kræver også ikke-staged og `not person_gruppe_skjult` (`db-rls.sql:105-110`). D.0's
  »ikke levende, ikke privat« er svagere.
- **NY3:** `red_opret_estate` skriver ethvert `p_sted_id` direkte (`schema.sql:10519-10526`).
- **NY4:** målingens `pull.R` talte kun `subjekt_type='person'`. Vielser ligger på `family` (`buildGeo.ts:107`).
- **NY5:** spec B (områdemajorat uden koordinat) modsiger F (sogn-fallback for godser uden koordinat).
- **C1:** Claudes måling (`sample_t1.py`, 40 af 179 niveau 1-steder). Codex kunne ikke se data; designproblemet
  (kirke → by markeres `sikker`) står alene på spec-teksten.

**Omkalibreret (Codex' omkalibrering accepteret):**
- H3: skeln **identitetsfejl** (navnefælle, andet land) fra **geografisk upræcision**. `omtrentlig` = samme sted,
  upræcist punkt. Identitetsusikker → niveau 3. Søgefund uden for kernen flyttes ikke automatisk til niveau 3; de
  stikprøves som eget lag.
- H4, H5, H7, H10: reelle, men smallere end Opus skrev (se Codex-sektionen).

**Afvist:** H9 (spec:154 dækker genbrug), H11 (D.6 står; runneren læser den private fil ind i en midlertidig tabel),
H12 (DDL bliver liggende, som i godser-fase 1; klienter rulles tilbage før en eventuel kolonnefjernelse).

**Afgørende fund i afstemningen — fortryd-roden kan fjernes:** `_version_upsert_row` skriver kun snapshottets
kolonner (`schema.sql:11330-11353`, »Kun kolonner i snapshot'et«), og sammenligningen udelader kolonner, der mangler på
én side (Review 37 D2, `:11539-11549`). En **ny kolonne** på `estate` kan derfor hverken give divergens i ældre sæt
eller rulles tilbage af dem, heller ikke med force. Forslag (kræver PE's bekræftelse, da det ændrer B's mekanisme):

> Valg A gennemføres med **`estate.godssted_id → place(id)` (ny kolonne med FK)** i stedet for at flytte
> `estate.sted_id`. `sted_id` forbliver sognet.

Det opløser H2 helt (ingen ældre gods-sæt rammes), H4 (sognet går aldrig tabt), NY3 (ingen selvreference via
`sted_id`), H9/F's godsside-ændring (siden viser stadig `sted_id` = sognet), og det meste af H5 (sammenlægning
kopierer `sted_id` som i dag; en overlevende uden `godssted_id` falder tilbage til sognets punkt, mærket omtrentligt).
Tilbage står: H1 (ét sæt pr. godssted-klynge: stedets INSERT/UPDATE + alle godsers `godssted_id`), NY1 (spor 2's
fortryd-runbook tjekker indgående referencer til et indsat sted: `fact.sted_id`, `estate.sted_id/godssted_id`,
relationers ender, `place.parent_id`, medier, og afviser), H7 (DDL før 7b-finalisering), H8, NY2, NY4, NY5, C1, H3, H10.

**Impact-buckets (bekræftede + omkalibrerede):**
- Hård runtime-fejl: 1 (H10: `tests/sql/test-creation-import.sql:1116` bliver rød).
- Lydløs korruption / semantisk drift: 7 (H2, H4, H5, NY1, NY3, NY5, H6).
- Falsk tryghed / proces: 7 (H1, H3, H7, H8, C1, NY2, NY4).
- Oprydning: 0. Afvist: 3 (H9, H11, H12).

**Læring:** et nyt felt slår et genbrugt redaktionelt felt, når ældre ændringssæt ellers skal kunne fortrydes. D2-reglen
gør nye kolonner immune over for gamle snapshots (samme princip som spor 3's egne kolonner, men uden `skip_cols`).

## Fase 3b — Codex runde 2 på udgave 2 (gpt-6.1-sol, 2026-12-03)

Statisk, read-only gennemgang. Ingen DB eller tests kørt; konkrete historiske prod-snapshots er ikke verificeret. `Spec` nedenfor er udgave 2 af det angivne design.

### K1 Ny `estate.godssted_id` som løsning på H2 — delvist

**Gamle UPDATE-sæt, herunder omdøbningerne, er beskyttet som beskrevet.** `schema.sql:11301–11303` læser hele den aktuelle række, inklusive nye kolonner. Sammenligningen fjerner derefter kolonner, der ikke findes på begge sider (`schema.sql:11539–11549`):

> »sammenlign kun på kolonner, der står i BÅDE den nuværende række og snapshottet«.

Både den direkte UPDATE (`schema.sql:11351–11353`) og INSERT-grenens `ON CONFLICT … DO UPDATE SET` (`schema.sql:11332–11338`, `11357–11358`) skriver kun snapshotkolonner. Force udvider ikke kolonnelisten.

**Men Spec:167–168 er for kategorisk:**

> »De kan fortrydes som før, og hverken de eller force rører det nye felt.«

Der er tre forskellige tilfælde:

- **Fortryd gammel INSERT af estate:** hele estate-rækken slettes via `schema.sql:11582–11583` og `11367`. Dermed forsvinder også `godssted_id`, uden at netop den nye værdi giver divergens. Koden beskriver udtrykkeligt denne begrænsning i `schema.sql:11541–11543`.
- **Fortryd gammel DELETE af estate:** hvis rækken stadig mangler, genindsættes den med `godssted_id=NULL`, fordi kolonnen mangler i snapshottet. Hvis force finder en eksisterende række, bruges UPDATE-grenen, og dens nuværende `godssted_id` bevares. Den nye nullable udgående FK blokerer ikke i sig selv sletning eller genindsættelse af estate.
- **Fortryd et ældre sæt, der sletter place:** den nye FK kan blokere. Hvis importen har sat `E.godssted_id=P`, kan et ældre sæts INSERT-invers ikke længere slette P. Force omgår kun divergenstjekket (`schema.sql:11550–11554`), ikke FK’en. Det kan også ramme et sæt, som senere i den inverse rækkefølge ville fjerne E.

**Rettelse:** afgræns immunitetspåstanden til UPDATE af eksisterende estate-rækker. Definér særskilt håndtering af ældre sæts rækkeoprettelser/-sletninger og nye FK-afhængigheder. H2 er løst for omdøbninger, ikke for alle ældre sæt.

### K2 Klynger og henvisningstjek — delvist

**Klyngedefinitionen holder**, når grupperingen sker efter det endeligt valgte `place.id`. Spec:332–333 kræver:

> »et godssted med alle godser … Ingen række står i to klynger.«

Et genbrugt godssted skal derfor indgå i godsklyngen og ikke også behandles som et »øvrigt sted«. Flere godser med samme sted giver én klynge. Det løser den oprindelige opsplitning i H1.

**Henvisningslisten holder ikke som komplet liste.** Spec:345–346 nævner:

> »`fact.sted_id`, `estate.sted_id`/`godssted_id`, `place.parent_id` og relationer«.

Den mangler mindst:

| Indgående reference | Skema |
|---|---|
| `fact(subjekt_type='place', subjekt_id)` | `schema.sql:3768–3773` |
| `assertion(objekt_type='place', objekt_id)` | `schema.sql:3827–3828` |
| `note(target_type='place', target_id)` | `schema.sql:3876–3880` |
| `narrative(subjekt_type='place', subjekt_id)` | `schema.sql:3884–3890` |
| `story`, `haendelse`, `suggestion` med place som subjekt | `schema.sql:6541–6542`, `6492–6493`, `3722` |
| `text_mention(maal_type='place', maal_id)` | `schema.sql:11651`, `11656–11661` |

Desuden skal klikbare stedtokens i `story.titel/tekst` og `entity_description.tekst` medtages; `text_mention` regenereres kun fra narrative og note (`schema.sql:11670–11675`). Parseren accepterer `place` (`schema.sql:26992–26999`).

`assertion.target_type` og `conclusion.target_type` er tiltænkt fact/relation, men skemaets måltrigger afviser ikke andre typer (`schema.sql:9084–9104`). Disse skema-tilladte par skal enten dækkes eller eksplicit forbydes. Omvendt afviser `entity_description` place som **subjekt** (`schema.sql:14434–14440`). Media har ingen særskilt stedkolonne; media→place-relationerne er allerede dækket. Historiske `change_set`-referencer skal behandles som historik, ikke som almindelige levende afhængigheder.

**Konkret fejl:** et senere faktum med `subjekt_type='place'`, eller en note med `[[place:P|…]]`, består G.4’s liste. Klyngen kan derefter slette P og efterlade referencen.

Der mangler også en bindende låse-/eksistensprotokol: stedreferencer tager ikke mållås gennem den polymorfe vagt, som kun behandler person/family samt fact/media på relationer (`schema.sql:26582–26595`). Fortryd/slet-låsen alene lukker derfor ikke hullet mellem henvisningstjek og sletning.

**Rettelse:** komplet referenceinventar samt kontrol og inverse i samme transaktion under en protokol, der også omfatter de relevante writere. NY1 er fortsat blokerende.

### K3 Effektiv koordinat og region/land — holder ikke

**F er internt forenelig**, hvis region/land er en ubetinget udelukkelse før sogn-fallback. Spec:292 og 297 siger henholdsvis:

> »land og region giver aldrig et punkt«  
> »er godsstedets type `region`/`land`, intet punkt«.

Men **B modsiger stadig denne mekanisme**:

- Spec:178 kræver `type='region'` for områdemajorater.
- Spec:191 kræver `type='gods'` ved oprettelse.
- Spec:196 kræver ved genbrug: »`type` sættes til `gods`; godshandlingen vinder over P31.«

Følger byggeren oprettelses-/genbrugsreglerne, forsvinder udelukkelsesmarkøren, og F kan igen give områdemajoratet sognets punkt. Den nuværende læser har ingen anden områdeudelukkelse (`packages/core/src/buildGeo.ts:80–87`).

**Rettelse:** gør områdemajoratets `region` til en eksplicit undtagelse i både oprettelse og genbrug, og udfør F’s udelukkelse før begge koordinatforsøg. NY5 er ikke entydigt lukket.

### K4 Domænetrigger og CHECK-kompatibilitet — delvist

Vocab-triggeren med tilladt NULL følger et eksisterende mønster (`schema.sql:6798–6800`). Den identificerede koordinatfikstur er også korrekt adresseret: `tests/sql/test-creation-import.sql:1116` mangler proveniensfelterne. Den fundne verify-fikstur bruger allerede den tilladte type `sogn` (`db-verify.sql:10234`).

**Snapshotafklaringen er derimod utilstrækkelig.** Spec:155–157 siger:

> »snapshots … med `lat` sat«  
> »de nye kolonner beholder deres nuværende værdi«.

Det sidste gælder kun eksisterende rækker. Ved genindsættelse efter en gammel DELETE får manglende nye kolonner deres defaults (`schema.sql:11315–11316`, `11357–11358`). Et gammelt place-snapshot med koordinat genindsættes derfor uden kilde/sikkerhed og afvises af den nye CHECK. Backfill af de tre levende rækker løser ikke dette.

Lat-målingen dækker heller ikke hele kompatibiliteten: gamle snapshots kan have en historisk type uden for det nye vokabular, kun lon eller et parent-forløb, som den nye cykelvagt afviser. Det gamle skema tillader disse tilstande (`schema.sql:46–51`).

**Rettelse:** mål begge snapshotbilleder mod samtlige nye regler og fastlæg kompatibel replay-adfærd, hvis konflikter findes. Kravet om en verify-test er relevant, men kan ikke alene gøre en inkompatibel genindsættelse mulig. Konkrete prodforekomster er uverificerede.

### K5 Nye alvorlige problemer — holder ikke

Der er yderligere ét selvstændigt problem i kombinationen af gamle koordinatsnapshots og nye proveniensfelter, beskrevet som NY6.

### NY6 [HØJ] Gamle koordinater kan få ny, forkert Wikidata-proveniens

Spec:156–157 kræver, at nye felter bevares ved replay, og `schema.sql:11351–11353` gør netop dette for eksisterende rækker:

> »de nye kolonner beholder deres nuværende værdi«.

**Skema-tilladt forløb:** et gammelt sæt ændrede koordinaten fra A til B. Importen bekræfter B og tilføjer `koord_kilde='wikidata'`, QID og `sikker`. Fortryd af det gamle sæt genskaber A, men beholder B’s nye proveniens og sikkerhed. Hvis øvrige fælles kolonner matcher, sker det uden force; ellers kan force udløse samme resultat.

Alle nye domæne- og koordinat-CHECK’er kan være opfyldt, mens kortet fejlagtigt viser den gamle koordinat som sikkert Wikidata-understøttet.

**Rettelse:** definér samlet replay-adfærd for koordinat og proveniens, når et ældre snapshot mangler proveniensfelterne. Bevarelse af nye felter er ikke tilstrækkelig. Forløbet er statisk påvist som muligt, ikke reproduceret i prod.

**NO-GO — blokerende: K1’s universelle fortrydelsesgaranti, K2’s ufuldstændige referencebeskyttelse, K3’s typekonflikt, K4’s uafklarede snapshotkompatibilitet og NY6.**

## Fase 4b — afstemning af runde 2 (2026-12-03)

Verdict efter rettelser: **klar til PE's godkendelse**; ingen runde 3 (memory »Codex-runder: stop med regel«: runde 2
fandt smallere kanttilfælde af samme to temaer, så de lukkes med generelle regler).

- **K1 — formulering, ikke fejl.** De tre forløb (fortryd af gammel INSERT/DELETE af estate; FK afviser sletning af et
  brugt godssted) er ønsket adfærd. Spec A præciseret: immuniteten gælder ældre UPDATE-sæt (#471's omdøbninger), og de
  tre forløb er beskrevet.
- **K2 — bekræftet; generel regel.** Henvisningslisten var ufuldstændig (fact som subjekt, assertion/conclusion/note,
  narrative, story, haendelse, suggestion, text_mention, klikbare mærker). Spec G.4: `private.place_henvisninger` + en
  verify-test, der via kataloget finder alle `X_type`/`X_id`-par og går rød ved et udækket par (som `c1`-listen).
  Låsehullet lukkes operationelt (fortryd kun uden aktive redaktører; POC har én); fuld protokol med #397 R37B-6.
- **K3 — bekræftet; tekstrettelse.** Områdemajorater får/beholder `region` ved oprettelse og genbrug (B.1, B.4).
- **K4 + NY6 — bekræftet som mulige; generel regel.** Begge kræver ældre `place`-events, der rører koordinat eller
  kolonner, som de nye regler dækker. Ingen writer skriver `place` i et ændringssæt, og de 3 eksisterende koordinater
  har ingen journal. Spec A: (1) kernen skriver koordinat og proveniens i samme UPDATE, så alle fremtidige snapshots
  bærer proveniensen; (2) forudsætning før DDL: alle place-events (foer/efter) måles mod alle nye regler + antal
  koordinatændringer; > 0 stopper byggeren (memory »latent er ikke harmløst«: målt port, ikke afvisning).

**Impact-buckets runde 2:** lydløs korruption 2 (K2, NY6) · falsk tryghed/proces 2 (K1-formulering, K4) · semantisk
modsigelse 1 (K3).
