# Byejendom og ejerforhold med kilde — design

Dato: 2026-12-20. Projektejerens ønske (PE 19.–20/12). Revideret efter Opus-spec-review samme dag.

## Hvorfor

- **Det Reventlowske hus i Amaliegade** er et hus, ikke en herregård. PE markerede det derfor »Ikke et gods« (cs 8965,
  8/12). Men den art *skjuler* ejendommen for læserne (decisions 2026-11-28: forleninger og skænkninger uden gods), så
  huset forsvandt fra liste, søgning, kort og personside. Et palæ eller byhus er en rigtig besiddelse og skal være
  synligt — med sin egen art.
- **Det Reventlowske Palæ** (Købmagergade) indgik ifølge PE i Grevskabet Reventlow fra oprettelsen 1685, sammen med
  Sandbjerg og andre gårde; ejerne af palæet og Sandbjerg var grevskabets ejere, indtil palæet blev solgt med kongens
  tilladelse 1776 (DAA 2018-20, Conrad Georg: »fik 1776 tilladelse til at sælge palæet mod at købe jordegods tæt ved
  grevskabet Reventlow«). Det kan i dag ikke lægges ind: `hører_under` kræver en *gård* under et majorat
  (`ESTATE_HOERER_UNDER_ART`).
- **Fire ejere af palæet mangler** (1708, 1738, 1759, 1775–1776). Bogen nævner dem i løbende tekst (»besidder af det
  Reventlowske palæ«), som importen ikke udtrak. Redaktionen kan ikke tilføje dem korrekt: `red_tilfoej_relation` opretter
  et forhold uden påstand og kilde, mens alle 781 ejerforhold i prod i dag har en kildebunden påstand (invariant 1).

## Mål

1. Ny ejendomsart **`byejendom`** (mærkat »Byejendom«): palæer, byhuse, frihuse. Synlig for læserne som en gård, ikke et
   majorat.
2. En byejendom kan **høre under** et grevskab, baroni eller stamhus i en periode, ligesom en gård.
3. Ny redaktørfunktion **`red_tilfoej_ejerforhold`**, der opretter ejerforhold + påstand + kildecitation + konklusion i ét
   ændringssæt, og en formular »Tilføj ejer« i web-redaktionen på godsets side.

## Ikke-mål

- Ingen ændring af »Ikke et gods« og dets skjul-regel.
- Ingen automatisk udtræk af »besidder af …« fra prosa (genimportens område).
- Bopæle (Amaliegade 71) og en bisættelsestype: senere, egne beslutninger.
- Dubletten Grevskabet Sandberg / Grevskabet Reventlow: separat afgørelse (sammenlægning findes allerede i redaktionen).
- Ingen 7b-vindues-vagt i den nye writer: ingen gods-relations-writer har den i dag (`schema.sql:8320-8333`, `:30565`
  er placering/sammenlægning). Åbent punkt mod 7b L1b (#732) noteres i decisions.

## Design

### Database (én navngiven prod-blok `byejendom-ejerforhold`, egen verify-enhed `BEGIN/END-VERIFY byejendom-ejerforhold`)

**Arten.**
- `vocab`: ny række `('estate_slags','byejendom','Byejendom')`.
- `private.validate_estate_slags()` (`schema.sql:7664-7693`): underliggende side i en eksisterende `hører_under` skal være
  `gård` **eller `byejendom`** (i dag kun `gård`, `:7678`). Overgange for en ejendom, der hører under et majorat:
  gård ↔ byejendom tilladt; byejendom → NULL, majorat eller `ikke_gods` afvist (`ESTATE_HOERER_UNDER_ART`, tekst ændret fra
  »skal forblive en gård« til »skal forblive en gård eller byejendom«). Majorat-siden uændret.
- `private.validate_estate_relation()` (`ESTATE_HOERER_UNDER_ART` i relationens vagt, `:8098`): samme udvidelse.
- Kommentarer opdateres: `schema.sql:7631` (»Fem koder«), `:7661`, `:8003`.

**`public.red_tilfoej_ejerforhold(p_person_id bigint, p_estate_id bigint, p_rolle text, p_periode_raw text,
p_source_id bigint, p_side_trykt text, p_citat text) RETURNS bigint`** (relationens id).
- Rækkefølge (som `red_kopier_ejerforhold`/`red_hoerer_under`): kun redaktion → tomt citat afvises
  (`EJERFORHOLD_CITAT_TOMT`, 22023) → kildecitation bygges med `private.red_kildecitation(p_source_id, p_side_trykt, true,
  p_citat)` (trykt side → PDF-side via sidekortet; kvalitet 'primær' for en DAA-udgave; ukendt kilde afvises af hjælperen)
  → fortryd/slet-låsen delt → `pg_advisory_xact_lock(hashtextextended(format('daa-gods-kopi:%s:%s', p_person_id,
  p_estate_id),0))` (samme nøgle som `red_kopier_ejerforhold`, så de to dedupliker mod hinanden) → `estate FOR SHARE`.
- Kontrol på den låste række: person og gods findes (P0002), rolle ∈ ejer, medejer, panthaver, forpagter, lejer
  (`EJERFORHOLD_ROLLE`, 23514), ikke `ikke_gods` (`ESTATE_IKKE_GODS`), periode valgfri; er den sat, afvises omvendt
  periode og periode uden årstal (`EJERFORHOLD_PERIODE`, samme læser `private.laes_periode` som `red_ret_ejerforhold`).
  Sammenlagte godser afvises allerede af `trg_estate_relation_vagt` (`:8085-8094`).
- Idempotent: samme person, gods, rolle, periode og kilde (via citation) → returnerer eksisterende id, intet ændringssæt.
- `begin_change_set('red_tilfoej_ejerforhold', format('Tilføjede ejerforhold %s: person %s → gods %s', rolle, person,
  gods), 'estate', p_estate_id)` — kun id'er i teksten (person-purge matcher navne, `:27543-27548`).
- Skriver relation(person → estate, rolle, periode_raw) → assertion(target relation, vaerdi_tekst = rolle, date_raw =
  periode, **`uforanderlig = true`**, så påstanden ikke kan slettes alene og efterlade et ejerforhold uden kilde; fortryd
  fjerner den stadig, og `red_ret_ejerforhold` kan rette den) → citation (fra hjælperen) → conclusion afklaret,
  `blaastemplet_af = 'Redaktør (ejerforhold)'`. `ejerperiode_*` udfyldes af `trg_relation_periode` (invariant 4).
- De tre lister: `db-rls.sql` (~`:748-759`, grant authenticated), `db-verify.sql` (~`:3128-3139`), db-migrations' ACL-blok
  (~`:18877-18886`) som `to_regprocedure(...)` med »defineres sidst«-kommentaren. Ingen anon-grant.
- Verify-enheden tjekker også, at kombinationslåsen tages (som `db-verify.sql:14073-14076` for `red_hoerer_under`).

**db-verify.**
- Den faste liste over arter (`:13836-13839`) får seks koder; NOTICE `:13887` (»fem koder«) rettes.
- Datatjekket `:13934-13939` (hører_under kun fra `gård`) ændres til `s.slags NOT IN ('gård','byejendom')`; NOTICE ~`:13990`
  rettes; positiv adfærdssag: byejendom → stamhus accepteres.

**Prod-blokken** ender som de andre (`SET LOCAL statement_timeout TO DEFAULT; NOTIFY pgrst, 'reload schema';`). Deploy kun
blokken, ikke hele db-rls.

**CI.**
- `tests/sql/test-steder-navneform-detalje-upgrade.sh` kræver, at dens blok er den sidste i db-migrations (`:20-23`);
  den pensioneres (til `tests/ikke-i-ci.txt` med begrundelse, trinnet fjernes fra `ci.yml:819`, som ved `:807`).
- Ny `tests/sql/test-byejendom-ejerforhold-upgrade.sh` fra prods commit: blokken alene, to gange, katalog = frisk,
  verify rød → grøn. Nye testfiler kobles i `ci.yml` (ellers fejler `test_ci_sql_r_coverage.py`).

### Kerne og apps

- `packages/core/src/estates.ts`: `byejendom` i `ESTATE_SLAGS` og `ETIKETTER` (»Byejendom«); ikke i `MAJORAT_SLAGS`;
  kommentaren `:3` (»fem koder«).
- Læserne viser byejendom uden ændring (alle filtre udelukker kun `ikke_gods`: `public.ts:141`, `model.ts:228`,
  `estates.ts:50`, feed `pool.ts:170`, mobil `buildAux.ts:160-166`); mærkatet kommer fra `ETIKETTER`. Mobilens
  `OpretSheet.tsx:23` får arten automatisk.
- Web-redaktionen har egne lister, der rettes eksplicit: `GodsRedigering.tsx:11-18` (`GODS_ARTER`) og
  `redaktionRead.ts:771` (`MAJORAT_SLAGS`). »Hører under«-filtrene (`:91`, `:106`) filtrerer på slags ∈ {gård, byejendom}
  (i dag slipper også NULL-art igennem, som databasen afviser); tekster `:75-76`, `:110`, `:114` (»Gård«/»Tilføj gård …«)
  omformuleres til »gård eller byejendom«.
- Formularen »Tilføj ejer« på godsets side: person (søg), rolle, periode (valgfri), kilde (udgave), trykt side, bogens ord
  → `red_tilfoej_ejerforhold`. Ny `Change`-art i `redaktionWrite.ts:109-127`, med i `KRAEVER_GYLDIGT_KALD` og
  `IKKE_DEGRADERBAR`, fejloversættelser (`ESTATE_IKKE_GODS`, `EJERFORHOLD_PERIODE`, `EJERFORHOLD_CITAT_TOMT`, kildefejl).
  Paritetstesten (`paritet.test.ts:311,368`) tjekker argumentnøglerne mod schema.sql.
- Mobil: arten følger med via kernen. Formularen til ejere følger i et issue (mobil-redaktionen har ingen ejerforhold).

### Tests, der skal rettes (låser i dag fem arter)

`tests/sql/test-godser-fase1.sql:12`, `packages/core/src/__tests__/estates.test.ts:5-6`, `GodsRedigering.test.tsx:72`
(+ byejendom-sag), overgangstests som `test-godser-fase1.sql:383-391` i begge retninger.

### Nye tests

- SQL: `red_tilfoej_ejerforhold` skriver relation + påstand (uforanderlig) + citation (PDF-side fra trykt side) +
  konklusion; idempotens; to samtidige ens kald giver én relation (låsen); alle afvisninger; fortryd; og
  »`red_ret_ejerforhold` på den nye relation, derefter fortryd begge i rækkefølge« (ingen præcedens i godser-tests;
  `guard_relation_evidence_delete` `:10323-10344`).
- hører_under: byejendom accepteres som underliggende; NULL og `ikke_gods` afvises; overgangene ovenfor.
- Kerne: `estateArtEtiket('byejendom') === 'Byejendom'`, ikke majorat.
- Web: art-vælger, »hører under«-vælger viser byejendom (ikke NULL-art), formularen kalder RPC'en med de rigtige argumenter.

### decisions.md

Ny post: sjette art `byejendom` og udvidelsen af `hører_under` (i dag »to niveauer — majorat og gård«, `:~1289`);
`red_tilfoej_ejerforhold` som kildebunden vej; 7b-vindue-punktet.

## Efter deploy (data, i redaktionen, PE's ja pr. trin)

1. Art → byejendom: Det Reventlowske hus i Amaliegade (212, fra `ikke_gods` → synligt igen; det har ingen kortnål, før PE
   placerer det, fordi det har været ude af kortredaktørens arbejdsliste), Det Reventlowske Palæ (164), det Blomeske
   Frihus (121, Kiel).
2. Palæet hører under Grevskabet Reventlow (163), periode »1685-1776«, kilde DAA 2018-20, citat fra Conrad (1644–1708):
   »til grevskabet Reventlow (3. okt. 1685‑†, oprettet af Sandbjerg (købt 1673) med Sottrup (købt 1674) og Snogbæk (købt
   1674) (alle i Sottrup S., Nybøl H.)) og det Reventlowske palæ (1682-†)«. **Læsning (PE 20/12):** bogen siger, at grevskabet
   blev oprettet af Sandbjerg (med Sottrup og Snogbæk) og det Reventlowske palæ — »oprettet af« gælder også palæet, og de
   to står i samme »til …«-led, mens alle andre besiddelser har eget »til«. Palæet var en del af grevskabet fra
   oprettelsen 1685. Slutåret 1776 står hos Conrad Georg (1749–1815): »fik 1776 tilladelse til at sælge palæet mod at købe
   jordegods tæt ved grevskabet Reventlow«. Begge kilder nævnes i ændringsnoten og i decisions-posten.
3. Fire ejerforhold på palæet, kilde DAA 2018-20 med bogens ord, på 2018-20-udgavens personrækker: Christian Detlef
   (1671–1738) »1708-†«; Conrad Detlef (1704–1750) »1738-†«; Christian Detlef (1710–1775) »1759-†«; Conrad Georg
   (1749–1815) »1775-1776«.

## Prod

Én DDL-blok. Først efter grøn CI, så DDL i prod, så merge (merge før DDL lægger siden ned). Ingen ny tabel (7b L0
uberørt), ingen anon-flade.
