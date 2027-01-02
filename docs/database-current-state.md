# Databasen i prod — nutid

> **Målt i prod 2026-12-24**, kun læsning og kun antal. Tal med en anden måledato siger det selv; dem fra 2026-12-26 er målt efter §116 eller §118, dem fra 2026-12-28 efter §130, dem fra 2026-12-30 efter §133, og dem fra 2027-01-01 efter §138, §139 eller §142, og dem fra 2027-01-02 efter §146. Seneste ændring: [§146](database-historik.md).
>
> - **Siden overskrives.** Ret tal og dato efter hver ændring i prod, og skriv selve ændringen i [`database-historik.md`](database-historik.md).
>   Læg aldrig et tillæg her.
> - **Henviser et dokument til et paragrafnummer på denne side** (fx »§76«), står paragraffen med samme nummer i historikken.
> - Tallene driver, når redaktøren arbejder. Afhænger en beslutning af et tal, så mål det igen.
> - Git, hjemmesiden, telefonen og databasen er hver sin tilstand. En merge eller en grøn test er ikke en ændring i databasen.

## Tal

| Område | I prod |
|---|---|
| Personer | 4.645, heraf 137 fra importen af Walstorp, Muggele og Revenfeld (7b), 150 fra Bardenfleth og 2.132 fra Ahlefeldt (målt 2026-12-30) |
| En gæst ser | 4.076 personer, ingen levende (målt 2027-01-01, §140). Resten er skjult for gæster |
| Slægter og linjer | 6 slægter: Reventlow (`active`) og Walstorp, Muggele, Revenfeld, Bardenfleth og Ahlefeldt (`historical`). Linjer med kode: Reventlow 6, Walstorp 2, Muggele 1, Revenfeld 1, Bardenfleth 3, Ahlefeldt 15; hver slægt har desuden 1 rodrække (målt 2026-12-30) |
| Kilder | 13: DAA 2018-20 (`source` 1), DAA 1939 (`source` 3), DAA 1948 (`source` 7), DAA 1929 (`source` 8), Reventlows seks præsenslister 1997-99 til 2012-14 (`source` 10-15) og tre uden bogposter (4-6). 3.255 bogposter i alt (målt 2027-01-01) |
| Evidens | 13.645 fakta, 18.438 påstande, 16.158 konklusioner, 17.410 kildehenvisninger (målt 2027-01-02) |
| Relationer | 3.000 (målt 2027-01-02), heraf 834 `samme_som` (målt 2026-12-30) og 798 fra person til gods (målt 2026-12-24) |
| Familier | 1.722 familier, 6.100 medlemskaber (målt 2026-12-30) |
| Tekster | 2.858 narrativer (målt 2026-12-30), 1.152 bindinger til bogens poster, 3.932 hændelser, 0 historier (bindinger, hændelser og historier målt 2026-12-24) |
| Steder og godser | 924 steder, 469 godser, heraf 19 nye fra §146, og 357 organisationer, heraf 34 nye (godser og organisationer målt 2027-01-02) |
| Medier | 252, heraf 31 portrætter fra DAA 1929 og DAA 1948 (§144; regnet som 221 i kopien 2027-01-02 plus 31); bucketen `media` er privat |
| Ændringslog | 10.295 ændringssæt, 35.005 ændringshændelser (målt 2027-01-02) |
| Import af nye slægter | 3 importer: 7b, udgivet 2026-12-26 (§116), kan skjules, men ikke fortrydes. Bardenfleth, udgivet 2026-12-28 (§130), og Ahlefeldt, udgivet 2026-12-30 (§133), kan skjules og i 14 dage fortrydes, hvis ingen har rettet i personerne |
| Tillæg | 8: Reventlows seks præsenslister, udgivet 2026-12-31 og 2027-01-01 (§138), og 87 øvrige oplysninger om Walstorp, Muggele og Revenfeld, udgivet 2027-01-01 (§142), og 105 oplysninger om de samme slægters godser og embeder, udgivet 2027-01-02 (§146), alle på personer, basen havde i forvejen |
| Narrativkontrakt | version 2 |
| Base | PostgreSQL 17.6, **400 MB** (målt 2027-01-02, mod 462 MB dagen før; den gratis plans grænse er 500 MB), Supabase, EU |

## Adgang

- **Alle 45 tabeller i `public` har RLS**, med 89 politikker. De 76 tabeller i `private` (73 målt 2026-12-24, to fra §124 og en fra §136) er til databasens egne funktioner.
- **Gæster (`anon`) kan kun læse.** Den eneste tabel, en indlogget kan skrive direkte i, er `bookmark`.
- **Redaktionen skriver gennem `red_*`-funktioner,** som selv tjekker rollen `redaktion`. 221 af de 237 kunne kaldes af indloggede 2026-12-24; siden er flere kommet til (§119, §123, §124, §127, §128, §134, §136, §143). Undtagelsen er
  `red_suggest`: den kræver kun login og lægger et forslag til redaktionen. Redaktionen kan desuden skrive filer direkte i bucketen `media`.
- **En indlogget uden rollen `redaktion` ser det samme som en gæst,** plus sine egne bogmærker, forslag og profil. Medlemsadgang med samtykke er ikke bygget; der findes ingen
  samtykkekolonne.
- **Fakta, der er trukket tilbage, læses kun af redaktionen** (17 fakta, §115).
- **En person, som en trykt årbogs spor peger på, kan ikke slettes med fortrydelse,** kun med »Slet helt« (`private.person_slet_spaerring`, §122).
- **En familie med `type = 'ugift union'` vises som »uden for ægteskab«,** ikke som ægtefæller. Redaktøren sætter den med `red_set_familie_type` (§123).
- **Bogens tekst om en person, der slettes helt, kan dækkes** i kilder, der står i `private.bogtekst_sletbar`. Der står de seks præsenslister (§124, §138).
- **En import kan være et tillæg,** der føjer oplysninger til personer, basen har i forvejen (§136). De seks præsenslister er de første (§138). Et tillæg kan også skrive »nævnt«, dåb, begravelse og dekoration (§141) og godser og embeder (§145).
- **Et tillæg kan også oprette nye børn og ægtefæller** (§139). De bliver oprettet som levende og private. Ingen er oprettet endnu.
- **En død person er skjult for gæster og medlemmer i ti år efter dødsfaldet.** Er dødsåret ukendt, er personen skjult, når fødslen ligger inden for 110 år (§135).
- **Vielse og skilsmisse ses, når begge ægtefæller må ses,** også når et barn er skjult (§121). Kilde, note og al tekst, der ikke er
  en ren dato eller stedet, ses kun, når hele familien må ses (§126).
- **Medlemmer af en slægt uden linje kan læses af gæster** gennem `public_slaegtsmedlemmer_uden_linje`, når personen selv må ses (§125).
- **25 funktioner kan kaldes af gæster.** Listen vogtes af verify-enheden `c1` i `db-verify.sql`.
- **Tidsgrænser pr. kald:** gæst 3 sekunder, indlogget 8 sekunder.
- **Supabases sikkerhedsråd:** ingen fejl. Tre slags advarsler: `SECURITY DEFINER`-funktioner, som gæster kan kalde, det samme for
  indloggede, og at kontrollen mod lækkede adgangskoder er slået fra.

## Hvilke filer gælder

| Fil | Rolle | Mod prod |
|---|---|---|
| `schema.sql` | Sandheden om, hvordan databasen skal se ud | Aldrig direkte; bruges til en frisk base |
| `db-migrations.sql` | Ændringerne oven på en eksisterende base; de nye står som navngivne blokke | Kun den ene godkendte blok, aldrig hele filen |
| `db-rls.sql` | Politikker og rettigheder samlet | Kun en navngiven blok. Hele filen låser læserne ude imens og ville fjerne rettigheder, prod har fået siden; undtagelsen er en nødgenopretning efter runbook |
| `db-verify.sql` | Kontroller, der også skriver prøvedata | Kun ændringens egen verify-enhed |
| `db-verify-media.sql` | Kontrol af medier og Storage | Kun mod en kopi |
| `db-rollback-fase2.sql`, `db-rollback-fase3.sql`, `db-migrations-c3-identity.sql` | Historiske | Kør dem ikke |

At noget står i `schema.sql`, beviser ikke, at det er i prod. Slå op i historikken, eller mål det.

**Indlæsning af data:** `load_daa.R`, `post_load_fixup.R` og `backfill_slaegtled.R` er lukkede, og `supabase_load.R` er historisk. Nye udgaver
og slægter går gennem evidenskæden; se [status](evidensbaseret-genimport/status.md).

## Sådan ændres prod

Enhver ændring kræver projektejerens ja til netop den ændring.

**Datarettelser** går gennem `red_*`-funktioner i et ændringssæt, der kan fortrydes, aldrig som en direkte `UPDATE`. De får ingen blok i
`db-migrations.sql`, men sikkerhedskopi, prøve, ja og efterkontrol gælder også dem. Eksempler: §94, §96 og §98 i historikken.

**Ændringer af selve databasen (DDL)** følger trinnene her. Nyeste mønster:
[`tools/slaegt-samlet-622-ddl/`](../tools/slaegt-samlet-622-ddl/koer-blok.zsh) med
[runbook](runbooks/2026-12-23-slaegt-samlet-622-ddl.md).

1. **Skriv ændringen** både i `schema.sql` og som en navngiven blok i `db-migrations.sql`, med en verify-enhed og en tilbagerulning. Rettigheder og
   politikker skal med i samme kørsel: i blokken selv eller som en navngiven blok fra `db-rls.sql` (som §107). En ny funktion til klienterne skal
   på listen i `db-rls.sql` (`red_*`) eller i verify-enheden `c1` (alle andre). Slut med `NOTIFY pgrst, 'reload schema'`. Bevis i en
   opgraderingstest, at blokken alene bringer prods nuværende SQL på plads.
2. **Vent på grøn CI på PR'en.** Lokale tests er ikke nok.
3. **Varsl alle sessioner, der arbejder med databasen, og vent på svar.** Kun én ændrer prod ad gangen.
4. **Tag en sikkerhedskopi:** projektejeren kører `zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi`. Den ligger krypteret på Mac'en og på serveren og
   bliver liggende i mindst 30 dage ([vejledning](runbooks/sikkerhedskopi.md)). Den rummer nulevende: aldrig i git, aldrig til en model.
   **Nye prod-scripts kræver den selv** og stopper, hvis den mangler, er over 12 timer gammel, eller der er gemt noget i databasen siden:

   ```zsh
   if ! zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk; then
     print -u2 "STOP: tag en frisk kopi først; intet er ændret i prod."
     exit 1
   fi
   ```

   De bruger også `sslmode=verify-full` med certifikatet `tools/sikkerhedskopi/supabase-ca.crt`, ikke `require`, som ikke kontrollerer, hvem der svarer.
   Ældre scripts, der allerede har kørt, ændres ikke.
5. **Hold generalprøve på en lokal kopi,** gendannet fra `udpak` af netop den kopi: blokken på, tilbage og på igen. Fjern alle `PG*`-variabler først, så
   kopien ikke havner på Supabase-serveren. Slet den udpakkede mappe og den lokale base bagefter.
   Prod kan låse hårdere og være langsommere end kopien: `DROP TRIGGER IF EXISTS` på en eksisterende tabel låste læserne ude i §124, men ikke i generalprøven,
   og blokken i §128 holdt sine låse i 6,9 sekunder mod 60-70 ms i generalprøven. Regn derfor ikke låsetiden i prod ud fra kopien; se på, hvem låsen rammer.
6. **Tjek igen lige før kørslen,** at databasens SQL på `main` er uændret. At intet er gemt i prod siden kopien, tjekker `kraev-frisk`.
7. **Få projektejerens ja,** og kør før-kontrol, blok og verify i én transaktion. Fejler et led, rulles alt tilbage. **Ryger forbindelsen, er
   udfaldet ukendt:** kør den læsende kontrol, og find ud af, om ændringen er gemt, før noget gentages.
8. **Kontrollér bagefter:** verify-enheden, hvad en gæst ser (0 levende), og Supabases sikkerhedsråd.
9. **Skriv det ned:** en paragraf i historikken med SHA-256, tal og tilbagerulning, nye tal her og en linje i `changelog.md`.

**Rækkefølgen med hjemmesiden:** `main` lægges ud få minutter efter en merge. Bruger koden noget nyt i databasen, skal databasen ændres først.
Fjerner ændringen noget, hjemmesiden bruger, skal den nye kode ud først.

## Bevidst ikke bygget

| Emne | Status |
|---|---|
| Adgang for medlemmer og forskere, samtykke pr. nulevende | Venter på medlemsadgangen; nulevende ses kun af redaktionen |
| Fast kontrol af alle ordlister | `private.vocab` håndhæves af triggere; ingen fremmednøgle peger på `public.vocab` |
| Import af flere nye slægter | Kræver projektejerens særskilte ja; se [status](evidensbaseret-genimport/status.md) |
| Transskription af dokumenter, automatisk hjælp til feedet | Udskudt; se [beslutninger](decisions.md) |

## Se også

[`database-historik.md`](database-historik.md) · [`changelog.md`](changelog.md) · [`decisions.md`](decisions.md) ·
[`../datamodel-oversigt.md`](../datamodel-oversigt.md) · [`README.md`](README.md)
