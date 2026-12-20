# Byejendom og ejerforhold med kilde — design

Dato: 2026-12-20. Projektejerens ønske (PE 19.–20/12).

## Hvorfor

- **Det Reventlowske hus i Amaliegade** er et hus, ikke en herregård. PE markerede det derfor »Ikke et gods« (cs 8965,
  8/12). Men den art *skjuler* ejendommen for læserne (decisions 2026-11-28: forleninger og skænkninger uden gods), så
  huset forsvandt fra liste, søgning, kort og personside. Et palæ eller byhus er en rigtig besiddelse og skal være
  synligt — med sin egen art.
- **Det Reventlowske Palæ** (Købmagergade) indgik i Grevskabet Reventlow fra oprettelsen 1685, sammen med Sandbjerg og
  andre gårde; ejerne af palæet og Sandbjerg var grevskabets ejere, indtil palæet blev solgt med kongens tilladelse 1776
  (DAA 2018-20, Conrad Georg: »fik 1776 tilladelse til at sælge palæet mod at købe jordegods tæt ved grevskabet
  Reventlow«). Det kan i dag ikke lægges ind: `hører_under` kræver en *gård* under et majorat (`ESTATE_HOERER_UNDER_ART`).
- **Fire ejere af palæet mangler** (1708, 1738, 1759, 1775–1776). Bogen nævner dem i løbende tekst (»besidder af det
  Reventlowske palæ«), som importen ikke udtrak. Redaktionen kan ikke tilføje dem korrekt: `red_tilfoej_relation` opretter
  et forhold uden påstand og kilde, mens alle 781 ejerforhold i prod i dag har en kildebunden påstand (invariant 1).

## Mål

1. Ny ejendomsart **`byejendom`** (mærkat »Byejendom«): palæer, byhuse, frihuse. Synlig for læserne som en gård, ikke et
   majorat.
2. En byejendom kan **høre under** et grevskab, baroni eller stamhus i en periode, ligesom en gård.
3. Ny redaktørfunktion **`red_tilfoej_ejerforhold`**, der opretter ejerforhold + påstand + kildecitation + konklusion i ét
   ændringssæt, og en formular i web-redaktionen på godsets side.

## Ikke-mål

- Ingen ændring af »Ikke et gods« og dets skjul-regel.
- Ingen automatisk udtræk af »besidder af …« fra prosa (genimportens område).
- Bopæle (Amaliegade 71) og en bisættelsestype: senere, egne beslutninger.
- Dubletten Grevskabet Sandberg / Grevskabet Reventlow: separat afgørelse (sammenlægning findes allerede i redaktionen).

## Design

### Database (én navngiven prod-blok, `byejendom-ejerforhold`)

- `vocab`: ny række `('estate_slags','byejendom','Byejendom')`. db-verify's faste liste over arter (godser-fase1) får
  seks koder.
- `private.validate_estate_relation()` og `private.validate_estate_slags()`: hvor reglen i dag siger »gård«, gælder nu
  »gård eller byejendom« for den underliggende ejendom i `hører_under` (relationens vagt og artens vagt, så de to lister
  stadig er ens). Majorat-siden er uændret.
- `public.red_tilfoej_ejerforhold(p_person_id bigint, p_estate_id bigint, p_rolle text, p_periode_raw text,
  p_source_id bigint, p_side text, p_citat text) RETURNS bigint` (relationens id):
  - Kun redaktion; tager fortryd/slet-låsen delt (som `red_ret_ejerforhold`).
  - Rolle ∈ ejer, medejer, panthaver, forpagter, lejer (samme liste som `red_ret_ejerforhold`).
  - Afviser `ikke_gods` (`ESTATE_IKKE_GODS`), sammenlagte godser (`ESTATE_ER_SAMMENLAGT`), ukendt person/gods/kilde,
    tomt citat (bogens ord kræves), en periode der slutter før den starter eller ingen årstal har (samme læser og fejl
    som `red_ret_ejerforhold`: `private.laes_periode`).
  - Idempotent: samme person, gods, rolle, periode og kilde → returnerer eksisterende id, intet ændringssæt.
  - Skriver relation(person → estate, rolle, periode_raw), assertion(target relation, vaerdi_tekst = rolle, date_raw =
    periode, `uforanderlig = false`), citation(source, side, citat_tekst = bogens ord), conclusion afklaret
    (`blaastemplet_af` 'Redaktør'). `ejerperiode_*` udfyldes af den eksisterende trigger (invariant 4).
  - Ændringssæt: `begin_change_set('red_tilfoej_ejerforhold', 'Tilføjede ejerforhold … ', 'estate', p_estate_id)` →
    fortrydes med den almindelige fortryd.
  - De tre lister for en ny `red_*`: `db-rls.sql` (grant authenticated), `db-verify.sql`, `db-migrations.sql`'s ACL-blok.
  - Ingen anon-grant.

### Kerne og apps

- `packages/core/src/estates.ts`: `byejendom` i `ESTATE_SLAGS` og mærkatet »Byejendom«; ikke i `MAJORAT_SLAGS`.
  Web og mobil får arten derfra.
- Web-redaktionen (`GodsRedigering`): »Byejendom« i art-vælgeren; byejendom må vælges som underliggende i »hører under«
  (som en gård). Ny formular »Tilføj ejer« på godsets side: person (søg), rolle, periode, kilde (udgave + side) og bogens
  ord → `red_tilfoej_ejerforhold`.
- Mobil: arten følger med via kernen (mærkat). Formularen til ejere følger i et issue (mobil-redaktionen har ingen
  ejerforhold i dag). PR'ens »mobil:«-linje siger det.

## Efter deploy (data, i redaktionen, PE's ja pr. trin)

1. Art → byejendom: Det Reventlowske hus i Amaliegade (212, fra `ikke_gods` → synligt igen), Det Reventlowske Palæ
   (164), det Blomeske Frihus (121, Kiel).
2. Palæet hører under Grevskabet Reventlow (163), »1685-1776«, kilde DAA 2018-20, citat fra Conrad Georg (se ovenfor).
   Startåret 1685 er PE's oplysning (palæet indgik ved oprettelsen); bogens citat dokumenterer salget 1776.
3. Fire ejerforhold på palæet, kilde DAA 2018-20 med bogens ord: Christian Detlef (1671–1738) »1708-†«; Conrad Detlef
   (1704–1750) »1738-†«; Christian Detlef (1710–1775) »1759-†«; Conrad Georg (1749–1815) »1775-1776«.

## Prod

Én DDL-blok (vocab-række, to triggerfunktioner, ny funktion + grants). Først efter grøn CI og merge-rækkefølgen
DDL → merge (memory: merge før DDL lægger siden ned). `red_*`-vagten dækker den nye funktion. Ingen ny tabel (7b L0
uberørt), ingen anon-flade.

## Test

- R/SQL: vocab-liste (6), hører_under accepterer byejendom og afviser fx `ikke_gods`/NULL som underliggende;
  `red_tilfoej_ejerforhold` skriver relation+påstand+citation+konklusion, idempotens, alle afvisninger, fortryd.
- Kerne: `estateArtEtiket('byejendom') === 'Byejendom'`, ikke majorat.
- Web: art-vælger, »hører under«-vælger viser byejendom, formularen kalder RPC'en med de rigtige argumenter.
