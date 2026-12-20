# Redaktørfunktion: forældrefamilie med én kendt forælder

**Status:** godkendt af projektejeren 20/12-2026 (kort design).

## Hvorfor
Redaktionen kan i dag kun oprette en familie med `red_opret_union`, og den kræver altid to forskellige personer.
Når kilden kun kender den ene forælder, fx et barn af en ugift mor, kan barnet ikke kobles til den forælder.
Databasen kan godt rumme det: prod har 31 familier med kun én partner fra importerne (26 af typen `union`, 5 `vielse`),
og appen viser dem allerede. Det er kun skrivefunktionen, der mangler.
`red_tilfoej_foraeldre_paastand` accepterer allerede en familie med mindst én partner, så koblingen af barnet
med kilde, påstand og konklusion findes.

## Mål
- Redaktionen kan oprette en forældrefamilie med netop én kendt forælder, i et ændringssæt, der kan fortrydes.

## Ikke-mål
- Redaktørens brugerflade på web og mobil (»tilføj mor, far ukendt«). Det kan komme senere.
- At ændre `red_opret_union` eller reglen om, at en union har højst to parter.

## Anti-mål
- En opdigtet stedfortræder-forælder, som også midlertidigt havner i historikken.

## Fremgangsmåder
1. **Ny funktion `red_opret_foraeldrefamilie`** (valgt). Navnet siger, hvad den gør. Unionsreglen og klienternes kald er uændrede.
   Den koster tre adgangslister og en post i låseinventaret.
2. Tillad `p_partner_b IS NULL` i `red_opret_union`. Det giver færre lister, men en »union« med én part blander to begreber,
   og en klientfejl (manglende partner) ville så stille og roligt oprette en halv union.
3. En stedfortræder, der fjernes igen. Det er fravalgt (anti-mål).

## Design
`red_opret_foraeldrefamilie(p_foraelder bigint) RETURNS bigint`, `SECURITY DEFINER`, `search_path=public`, samme mønster som `red_opret_union`:
- `current_rolle() <> 'redaktion'` → `'Kun redaktion'`.
- `begin_change_set('red_opret_foraeldrefamilie', format('Oprettede forældrefamilie med %s som eneste kendte forælder', p_foraelder), 'person', p_foraelder)`.
- Personen skal findes, ellers `'Person % findes ikke'`.
- `INSERT INTO family(type) VALUES ('union')`. `union` er importens neutrale type for en familie af ukendt slags; redaktørens egne typer (vielse, partnerskab, ugift union) siger noget om forholdet, som kilden ikke kender.
- `INSERT INTO family_member(family_id, person_id, rolle, ordinal, konfidens) VALUES (v_fam, p_foraelder, 'partner', NULL, NULL)`.
- `RETURN v_fam`.
- EXECUTE kun til `authenticated` (red_*-vagten), ikke anon.

En anden kendt forælder kan senere tilføjes med `red_tilfoej_partner`. Et barn kobles med `red_tilfoej_foraeldre_paastand` + `red_vaelg_foraeldre`.

## Leverance
Én PR: funktionen i `schema.sql` og som navngiven blok i `db-migrations.sql`. De tre adgangslister: `db-rls.sql`
red_allow_list, `db-verify.sql` authenticated-listen, `db-migrations.sql` `$public_red_revoke$`. Den skal også i
`tests/sql/person-purge-lock-inventory.tsv`, plus en verify-enhed i `db-verify.sql` med opdigtede personer:
- én partner,
- typen `union`,
- et barn kan kobles, og der vælges forældre,
- fortryd fjerner familien,
- en ikke-redaktør afvises.

Prod-DDL kører først efter grøn CI og PE's ja. Mobil: ikke relevant, da ingen klient kalder funktionen endnu.

## Overladt til den, der bygger
Den præcise placering i filerne og verify-enhedens navn. Det samme gælder, om låseinventaret genereres eller håndskrives (følg repoets værktøj).
