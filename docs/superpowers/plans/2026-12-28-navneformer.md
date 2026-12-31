# Navneformer, PR 1: databasen — plan

Design: `docs/superpowers/specs/2026-12-28-navneformer-design.md`, afsnit 3A-3D. Godkendt af projektejeren 2026-12-28 (»Ja, byg det«).
Eksemplerne er opdigtede. Klienterne (3E) er PR 2 og er ikke med her.

## Ændret efter reviewet (Fable, 2026-12-28: godkendt med rettelser)

- `navn_i_log_navne` sammenligner bogstaveligt som i dag, ikke efter reglen i 3C; ellers mistede de 16 søgeord. Kontrollen måler `fulde` og `korte` samlet.
- `foer.sql` kræver, at alle gemte navne følger den gamle regel, så antallet kun måler denne ændring.
- Færre funktioner: `person_slaegtsnavn` giver selv alle former, så `slaegtsnavn_former` og `person_har_slaegtsnavn` udgik. Skriveren har ikke `p_bogens_ord` og
  `p_kilde_fritekst`: en skrivemåde er altid bogens ord.
- Også registreret i `vocab`, `tests/sql/test-tillid-historik.sql` og den gamle liste over `red_*`-funktioner i `db-migrations.sql`.
- Beholdt trods reviewet: `regen_navneform` rammer kun dem, hvor navnet skifter. Uden det tog en ny skrivemåde 2 sekunder i stedet for 0,2.

## Rækkefølge

1. `schema.sql`: funktionerne nedenfor. 2. Blokken `navneformer`, sidst i `db-migrations.sql`, ordret de samme kroppe; ingen `DROP`, ingen skrivning i `person`.
3. Funktionslisterne i `db-rls.sql` og `db-verify.sql`, `packages/core` (`fortrydelse.ts`, `historikTekst.ts`). 4. Verify-enhed og test. 5. Kørsel til Mac'en.
6. Beslutning, changelog, runbook. Hvert trin er ét commit.

## Nye funktioner

Alle i `private` får `REVOKE ALL … FROM PUBLIC, anon, authenticated, service_role`.

```sql
-- Slægtsnavnet for en person og de linjer, der bærer det. antal: forskellige navne; over 1 er navn og linjer NULL.
private.person_slaegtsnavn(p_person_id bigint, OUT antal int, OUT navn text, OUT linjer bigint[])
-- De gældende skrivemåder på de linjer.
private.slaegtsnavn_former(p_linjer bigint[]) RETURNS text[]
-- Reglen (3C). IMMUTABLE.
private.slaegtsnavn_i_navn(p_navn text, p_former text[]) RETURNS boolean
-- Reglen for én person: står slægtsnavnet allerede i navnet? Former slås kun op, når linjens eget navn ikke er nok.
private.person_har_slaegtsnavn(p_navn text, p_slaegtsnavn text, p_linjer bigint[]) RETURNS boolean
-- Genberegn de medlemmer af linjen og dens undergrene, hvor det gemte navn ikke passer med reglen; i id-orden.
private.regen_navneform(p_lineage_id bigint) RETURNS void
-- Skriveren. SECURITY DEFINER, kun authenticated, og rollen skal være redaktion.
public.red_tilfoej_navneform(p_lineage_id bigint, p_form text, p_source_id bigint, p_side_trykt text,
                             p_bogens_ord boolean DEFAULT NULL, p_kilde_fritekst text DEFAULT NULL) RETURNS jsonb
```

- Navnet findes ved at gå op ad `lineage_ancestors` til den første linje med navn, som `lineage_effective_slaegtsnavn` gør. Skrivemåderne tages fra den
  linje, ikke fra dem over den.
- Skriveren kræver en kilde (`p_source_id` må ikke være NULL). Den låser linjens række (`FOR NO KEY UPDATE`), så to samtidige kald ikke laver to
  fakta for samme form. »Samme form« afgøres af `slaegtsnavn_normaliser`. Mellemrum trimmes, og formen gemmes ellers, som den er skrevet.
- Småord, en form ikke må begynde med: von, van, af, de, den, der, du, la, le, zu, zum, zur, til. Formen skal rumme et bogstav og ingen af `[ ] ( )`, for
  reglen fjerner dem i navnet, før den sammenligner.
- Findes formen, lægges påstand og citation på det samme faktum, og en udtaget konklusion bliver `afklaret` igen; den valgte påstand skiftes ikke.

## Ændrede funktioner

| Funktion | Ændring |
|---|---|
| `regen_person_visning` | Linjeopslaget erstattes af `person_slaegtsnavn`; de to `slaegtsnavn_suffiks_match` af ét kald af `person_har_slaegtsnavn`. Karantæne og floruit er uændret |
| `trg_regen_from_conclusion`, `trg_regen_from_assertion` | `navneform` på `lineage` kalder `regen_navneform`; person og familie er uændret |
| `red_opret_fakta`, `red_upsert_fakta`, `red_tilfoej_oplysning`, `red_edit_oplysning` | Afviser `navneform`, samme sted som `forældrefamilie` |
| `private.navn_i_log_navne` | `delt` får en gren mere: navnet + slægtsnavn og hver skrivemåde, når navnet ikke ender på den. `linje` er uændret |
| `private.bogtekst_soegenavne` | Ordene i slægtsnavn og skrivemåder lægges til `slaegtsnavne` i svaret. `slaegt`, `egne` og `fornavne` er uændrede |
| `private.historik_handling_regel` og listen `tekst_ok` | Skriveren og `navneform` |

## Genberegning og kørsel

`tools/navneformer-ddl/` med `koer-blok.zsh` (kopi af `slaegtsmedlem-uden-linje-ddl`, samme tilstande), `foer.sql`, `genberegn.sql`, `fortryd.sql`.

- **`foer.sql`** læser kun: blokken findes ikke, kroppene er de ventede (md5), ingen import er åben, ingen stikprøve i identitetsafstemningen er åben.
- **`genberegn.sql`** køres efter blokken i samme transaktion. Kandidater er dem, hvor det gemte navn ikke passer med reglen. Den kræver bagefter, at hver ændret
  person har fået `visning_efternavn` NULL og `visning_fuldt_navn = visning_navn`, at alle andre kolonner og personer er uændrede, at ændringsloggen er
  uændret, og at antallet er det ventede. Listen skrives kun til filen i `~/.private`; terminalen viser antallet.
- **Antallet** kendes ikke, for skjulte personer er ikke talt. Generalprøven måler det på kopien, og projektejeren giver det med:
  `--jeg-mener-det <antal>`. Afviger det i prod, rulles alt tilbage.
- **Generalprøven** kræver også: søgeordene for alle personer før ⊆ efter; en opdigtet skrivemåde på linjen med flest medlemmer tager under 2 sekunder; en
  genberegning af alle personer ændrer intet mere; tilbagerulningen giver de gamle funktioner og de gamle navne.
- **Tilbagerulningen** gendanner funktionerne, genberegner de personer, der nu får navnet på igen, og fjerner til sidst de nye. Skrivemåder bliver stående.

## Prøver

- Verify-enheden `navneformer` læser kun: funktionernes form og rettigheder, reglens eksempler, og at det gemte navn passer med reglen for alle personer.
- `tests/sql/test-navneformer.sql` på opdigtede data: spec §7.2 og §7.3, samt fortrydelse gennem `red_fortryd_change_set`.
- `tests/sql/test-navneformer-upgrade.sh` efter husets mønster, på prods SQL. `test-tillaeg-binding-upgrade.sh` pensioneres (blokken er i prod, §129).
- De eksempler, TypeScript skal dele i PR 2, ligger i `tests/fixtures/navneformer-eksempler.json`, og testen læser dem derfra.

## Åbent

- PR #976 (tillæg) har også en blok sidst. Den, der kommer i prod som nummer to, skal flytte sin blok og skifte `PROD_SQL`.
