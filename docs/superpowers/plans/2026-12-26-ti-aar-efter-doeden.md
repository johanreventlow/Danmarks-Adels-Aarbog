# Ti år efter dødsfaldet: byggeplan (#909)

> **For agentic workers:** REQUIRED SUB-SKILL: `superpowers:subagent-driven-development` eller `superpowers:executing-plans`. Trin har afkrydsningsfelter.

Status: godkendt af projektejeren 2026-12-26, med anbefalingen om »Slet helt« nedenfor. Uafhængigt review er gjort, og fundene er skrevet ind. Bygget i PR #991 og i prod 2026-12-31 (§135).

**Mål:** En person, der er død inden for de seneste ti år, ses ikke af gæster og medlemmer. Det samme gælder en person uden kendt dødsår, der er født for under 110 år siden. Redaktøren ser alt som i dag.
**Design:** [synlighed-vielse-og-ti-aar](../specs/2026-12-25-synlighed-vielse-og-ti-aar-design.md), regel B (afsnit 3), godkendt 2026-12-26. Regel A er i prod (§121).
**Roadmap:** selvstændigt GDPR-spor (invariant 8). Erstatter intet workflow.
**Omfang:** tre nye funktioner, som klienterne ikke kan kalde, og ændringer i eksisterende funktioner. Ingen nye tabeller, kolonner, indeks, læseregler eller rettigheder til klienterne. Eneste dataændring er `visning_floruit` for ægtefæller i de berørte familier.

## Afgjort: »Slet helt«

»Slet helt« af en skjult person sletter i dag også alt indhold på personens familier, også forældrenes vielse, og kan ikke fortrydes (`private.person_purge_ikke_offentlig`). Med ti-års-reglen ville det også ramme en nyligt død.
**Valgt:** funktionen bruger grundreglen, så »Slet helt« af en nyligt død virker som i dag. Ulempen: en note på familien, der nævner personen, kan blive synlig efter sletningen.

## Hvornår

| Del | Opgaver | Må begynde |
|---|---|---|
| Bygning og prøver, i skyen | 1-6 | Når planen er godkendt |
| Prod, fra Mac'en | 7 | Projektejerens særskilte ja, og ingen import er i gang |

#940, #943 og #950 lægger også hver en blok sidst i `db-migrations.sql`. Prod-scriptet og opgraderingstesten (opgave 5-6) laves først, når deres rækkefølge er afgjort. Ingen af de tre ændrer de samme funktioner som denne plan.

## Fælles krav

- Kun opdigtede personer i tests. Prod-scripts udskriver kun antal og fejlkoder.
- Steder i koden findes ved funktions- og bloknavn, ikke linjenummer.
- Reglen må kun skjule. Den må aldrig vise en, der er skjult i dag.

## Ændringen

```sql
-- schema.sql, efter person_gruppe_skjult
CREATE OR REPLACE FUNCTION private.person_nyligt_doed(p_pid bigint)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = '' SET plan_cache_mode = force_generic_plan AS $$
DECLARE v_idag date := (now() AT TIME ZONE 'Europe/Copenhagen')::date;
        v_doed date; v_doed_senest date; v_foedt date; v_gruppe bigint[];
BEGIN
  v_gruppe := ARRAY(
    WITH RECURSIVE grp(pid) AS (
      SELECT p_pid
      UNION
      SELECT n.pid FROM grp g CROSS JOIN LATERAL (
        SELECT r.objekt_id FROM public.relation r
         WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.subjekt_id=g.pid
        UNION ALL
        SELECT r.subjekt_id FROM public.relation r
         WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.objekt_id=g.pid) n(pid))
    SELECT grp.pid FROM grp);
  SELECT max(a.date_max) FILTER (WHERE f.faktatype IN ('død','begravelse') AND c.status IN ('afklaret','omstridt')),
         max(greatest(a.date_min, a.date_max)) FILTER (WHERE f.faktatype IN ('død','begravelse')),
         max(greatest(a.date_min, a.date_max)) FILTER (WHERE f.faktatype IN ('fødsel','dåb'))
    INTO v_doed, v_doed_senest, v_foedt
    FROM public.fact f
    JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id AND c.status IS DISTINCT FROM 'tilbagetrukket'
    JOIN public.assertion a ON a.id=c.valgt_assertion_id
   WHERE f.subjekt_type='person' AND f.subjekt_id=ANY(v_gruppe)
     AND f.faktatype IN ('død','begravelse','fødsel','dåb');
  RETURN coalesce(v_doed_senest >= v_idag - interval '10 years', false)
      OR (v_doed IS NULL AND coalesce(v_foedt >= v_idag - interval '110 years', false));
END $$;

-- db-rls.sql
-- private.person_grundregel(pid): dagens krop af person_offentlig, ordret
-- public.person_offentlig(pid):  IF NOT private.person_grundregel(pid) THEN RETURN false; END IF; RETURN NOT private.person_nyligt_doed(pid);
```

De nye funktioner lukkes for `PUBLIC`, `anon`, `authenticated` og `service_role`. `person_offentlig` beholder sine rettigheder.

- **Dansk dato, ikke `current_date`:** en gæst kan selv vælge tidszone i kaldet (`Prefer: timezone=`), og databasens egen er UTC. Med fast dansk tid kan det ikke flytte dagen.
- **Gruppen hentes for sig, og planen er fast:** slået sammen i én forespørgsel var opslaget ca. 100 gange langsommere, og uden `force_generic_plan` blev der planlagt forfra ved hvert kald.

- **Status:** gæster ser også et faktum, hvis konklusion er forældet eller uden status. Derfor kan en sådan dato skjule personen, men kun en afklaret eller omstridt død gør dødsåret kendt.

**Rettet efter slutreviewet 2026-12-28 (koden i `schema.sql` gælder, ikke udsnittet ovenfor):**

- Et gammelt dødsår fra en anden post om samme person tæller kun, når koblingen er afklaret. En uafklaret eller tilbagetrukket kobling kan stadig skjule.
- En dato på et faktum uden valgt påstand tæller ikke i reglen. Før-kontrollen stopper udrulningen (`TA_FOER_UVALGT`), hvis en synlig person har en nyere livsdato af den slags.

### Prøvet 2026-12-26 på en engangsdatabase med opdigtede data

Prøverne er kørt, før reviewet ændrede `c.status` og rækkefølgen i `person_offentlig`. De to ændringer er ikke kørt endnu; opgave 1 og 2 prøver dem.

- 22 sager som gæst giver det ventede: dagen før, på og efter tiårsdagen, kun årstal, »efter« og »før«, grænsen på 110 år, begravelse og dåb, omstridt og tilbagetrukket, og flere poster om samme person.
- Ægtefællens `visning_floruit` følger med, når en dødsdato indsættes, rettes og slettes.
- 382 nyligt skjulte personer gav gæsten 0 rækker i tabellerne og i biografi-kaldene. `public_person_facts` var tom også før og er derfor **ikke** prøvet.
- Hele `db-verify.sql` er grøn, når én kontrol (#415's tekst i `person_offentlig`) peger på `person_grundregel`.

Fart for en gæst, 2.000 personer, i ms:

| Kald | Før | Efter |
|---|---|---|
| Hele personlisten | 35-58 | 109-140 |
| Alle fakta (8.000) | 221-304 | 617-801 |
| `public_slaegt_personer` | 48-79 | 127-148 |
| `public_slaegt_familier` | 70-75 | 178-239 |

## Opgave 1: Testen

**Filer:** ny `tests/sql/test-ti-aar-efter-doeden.sql`, efter mønstret i `test-vielse-synlighed.sql` og med de fire kaldere fra `fixtures/kalder-matrix.sql`.

- [x] Hver linje i designets tabel i afsnit 3 og de 22 sager ovenfor, som gæst og medlem. Redaktøren ser alle.
- [x] Levende, privat og kladde med en gammel dødsdato er stadig skjult. Et kald med anden tidszone giver samme svar. En død med forældet eller tom status inden for ti år skjuler. Datoer regnes ud fra i dag, så testen ikke skifter svar med årene; på en skuddag er personen skjult én dag længere.
- [x] En skjult person kan ikke hentes gennem `person`, `fact`, `assertion`, `relation`, `family_member`, `narrative`, `haendelse`, `story`, `external_id`, `media`, `text_mention` eller de `public_*`-kald, der tager personer. **Hver kontrol skal give mindst én række, før personen skjules.** Det gælder også `public_person_facts`.
- [x] Et nyligt dødt barn skjuler ikke forældrenes vielse (regel A), men barnet, kilden og noten er skjult.
- [x] `red_slet_person` afviser en nyligt død med `nyligt_doed`, og `red_slet_person_preview` giver samme årsag. »Slet helt« følger afgørelsen ovenfor.
- [x] Kør testen på uændret main, og se den fejle. Commit: `test(db): en nyligt død er skjult i ti år (#909)`

## Opgave 2: Reglen

**Filer:** `schema.sql`, `db-rls.sql`, `db-migrations.sql`, `db-verify.sql`, `.github/workflows/ci.yml`

- [x] De to funktioner og den nye `person_offentlig`, som ovenfor.
- [x] `regen_person_floruit`: dens kopi af familiereglen får `OR private.person_nyligt_doed(q.id)`.
- [x] `trg_regen_from_conclusion` og `trg_regen_from_assertion`: ændres død, begravelse, fødsel eller dåb, regnes `visning_floruit` om i familierne til alle poster om personen. Løkken findes i `trg_regen_from_person_offentlighed`; flyt den til den tredje nye funktion, `regen_gruppens_familier(pid)`, og brug den begge steder.
- [x] `private.person_slet_aarsag`: ny årsag `nyligt_doed` lige før `ukendt`.
- [x] Blokken `ti-aar-efter-doeden` sidst i `db-migrations.sql`, der kan køres igen. Den regner til sidst `visning_floruit` om for ægtefæller i familier med en nyligt skjult person.
- [x] `db-verify.sql`: ny enhed `ti-aar-efter-doeden` (egenskaber, rettigheder, fast plan, dansk dato, og at `person_offentlig` er de to regler tilsammen). #415's tekstkontrol peger på `person_grundregel`. P11 får den nye årsag, og floruit-låsen den nye betingelse.
- [x] `private.person_purge_ikke_offentlig` følger afgørelsen ovenfor.
- [x] Kør hele SQL- og R-suiten. Ret de opdigtede personer, der nu skjules, fx født 1950 uden dødsår, og de tests, der låser den gamle regel (`adgangsregel-622-facit.sql`, `test-person-purge.sql`, `test-person-offentlig-gruppe.sql`).
- [x] Commit: `feat(db): en nyligt død er skjult for gæster i ti år (#909)`

## Opgave 3: Importen bruger grundreglen

Importen må fortsat knytte en post til en afdød, som gæster ikke ser endnu.

- [x] `person_offentlig` → `private.person_grundregel` i `import_godkendelse_tillaeg`, `red_apply_reimport_import_godkendelse`, `udskyd_partner`, `udskudte_skriv`, `check_import_regel`, `red_apply_reimport_family_create` og `red_apply_reimport_family_marriage`.
- [x] Samme ændring i de scripts, der forudsiger serverens svar: `maalperson_kontrol.sql`, `kort_ark_visning.sql` og `udvaelg_familie.sql`, samt teksten i `run_import_chain.py` og de tests, der låser navnet.
- [x] `kort_ark.py` lover, at en godkendt død »bliver synlig for læserne«. Ret teksten og `test_kort_ark.py`: først ti år efter dødsfaldet.
- [x] Uændret: `export_narratives.R` og måle- og ceremoniscripts. De skal følge det, gæster ser.
- [x] Test: en import binder til en person, der døde for tre år siden, og personen er stadig skjult for gæsten. Levende, privat og kladde afvises som før.
- [x] Commit: `fix(import): en nyligt død kan stadig knyttes til en post (#909)`

De steder, der fryser en fortællings udgivelsestilstand (`narrative_publication_state` m.fl.), har egne kopier af »afdød, ikke privat«. De ændres ikke: læsningen går gennem `person_daa_narrative_publication_allowed`, som først spørger `entitet_offentlig`. Det er læst i koden; opgave 1 skal bevise det.

## Opgave 4: Hjemmeside og app

Redaktionen spørger databasen (`rpc('person_offentlig', { pid })`, som redaktøren allerede må kalde) i stedet for at gentage reglen.

- [x] `fetchPersonEvidence` på web og mobil: `kanSes` kommer fra kaldet. `laesereKanSe` slettes, når ingen bruger den.
- [x] `hentPersonStatus` og `synligeRaekker` i den samlede personside: hver post får svaret fra databasen. Er alle poster skjult, uden at en er levende, privat eller kladde, står der: »Skjult for gæster, fordi personen er død inden for ti år eller kan være det«.
- [x] `web/src/data/public.ts`: kladdebiografier hentes og mærkes `kunRedaktion` også for en nyligt død.
- [x] `packages/core/src/sletVej.ts`: årsagen `nyligt_doed` med tekst. En nyligt død kan kun slettes med »Slet helt«.
- [x] Fejler kaldet, vises det som ukendt, aldrig som synligt.
- [x] Test i core, web og mobil, og hele e2e lokalt. Commit: `feat(redaktion): vis, at en nyligt død er skjult for gæster (#909)`

## Opgave 5: Opgraderingen

- [x] `tests/sql/test-ti-aar-efter-doeden-upgrade.sh` efter mønstret i `test-vielse-synlighed-upgrade.sh`: blokken to gange på prods SQL giver samme katalog som en frisk base, og tilbagerulningen giver prods katalog igen.
- [x] Id'er pr. tabel før og efter for gæst og medlem: de eneste forskelle er de skjulte personer og det, der hører til dem.
- [x] Commit: `test(db): opgradering og tilbagerulning af ti-års-reglen (#909)`

## Opgave 6: Prod-script og runbook

- [x] Kopiér formen fra `tools/vielse-synlighed-ddl/`. `--foer` viser kun antal fra designets afsnit 7 og stopper, hvis en import er i gang. Ventet i dag: 4 personer skjules, og 2 familiers vielse.
- [x] `--generalproeve` måler farten på en kopi. Personlisten må højst tage et halvt sekund længere end før.
- [x] Tilbagerulningen lægger de gamle funktioner ind og regner `visning_floruit` om. Commit: `feat(db): prod-script til ti-års-reglen (#909)`

Derefter uafhængigt review af SQL, rettigheder og persondata, grøn CI og kladde-PR.

## Opgave 7: Prod (projektejeren, fra Mac'en)

- [ ] `kopi`, `--backup`, `--generalproeve` og `--foer`. Projektejerens ja til tallene.
- [ ] `--jeg-mener-det` og straks `--efter`.
- [ ] Se som gæst på hjemmesiden, at en af de skjulte personer er væk. Forsidens gemte data kan være op til en time gamle.
- [ ] `docs/database-historik.md`, `docs/database-current-state.md` og `docs/changelog.md`. Derefter kan PR'en merges.

## Risici

| Risiko | Værn |
|---|---|
| En nyligt død kan ses ad en vej, ingen har tænkt på | Opgave 1 kræver, at hver vej viser personen før og ikke efter |
| Import standser ved en nyligt død | Opgave 3, og indførelsen venter, hvis en import er i gang |
| Langsommere opslag, når basen vokser | Målt i generalprøven; valget genbesøges ved 20.000 personer (designet) |
| Telefonens gemte kopi viser personen i op til 30 dage | Accepteret i designet |

## Færdig, når

- Gæst og medlem ikke kan hente de skjulte personer i prod, og alt andet er uændret.
- Test, opgradering, verify-enhed og e2e er grønne, og #909 er lukket.
