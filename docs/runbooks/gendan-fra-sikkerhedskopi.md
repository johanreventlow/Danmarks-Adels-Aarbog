# Gendan siden fra en sikkerhedskopi

Brug den, når noget er slettet ved en fejl, eller når hele Supabase-projektet er væk. Kommandoerne til selve kopierne står i
[sikkerhedskopi.md](sikkerhedskopi.md); designet er [her](../superpowers/specs/2026-12-23-fast-sikkerhedskopi-design.md#gendannelse).

**Det vigtigste:** en kopi er et billede af, hvordan alt så ud den dag. Er nogen slettet, skjult eller spærret **efter** kopien, kommer de
tilbage. Derfor holdes et nyt projekt **lukket**, til alt på listen her er gjort. Er du i tvivl om et trin, så lad det stå lukket. En side,
der er nede en dag mere, kan rettes; oplysninger om nulevende, der har været åbne, kan ikke.

**Hvad er prøvet?** Trin med mærket **[prøvet lokalt]** er kørt på opdigtede data i en lokal database, der ligner et tomt
Supabase-projekt. Mærket **[prøves først i øvelsen]** betyder, at ingen har set det virke endnu. Listen står samlet til sidst.

Går noget galt undervejs: stop, giv Claude `STOP`-linjen, og [ryd op](#hver-gang-du-stopper), hvis du ikke går videre med det samme. Læs linjen, før du sender den: nævner den en person, så lad
være. Linjer, der begynder med `DETAIL`, `CONTEXT` eller `COPY`, sendes aldrig.

## Hvilket forløb?

| Hvad er sket | Gør dette |
|---|---|
| Projektet lever, men noget er slettet eller ødelagt | »Én ting er gået galt« |
| Projektet er væk eller kan ikke bruges | »Alt er tabt« |

## Én ting er gået galt

Hjemmesiden bliver, som den er. Databasen erstattes **ikke**.

1. Stop redigeringen, og tag ikke stilling i hast. Kopier fra de seneste 30 dage findes stadig.
2. Vælg den nyeste kopi fra **før** fejlen, og gendan den lokalt: [Gendan i en lokal database](sikkerhedskopi.md#gendan-i-en-lokal-database), trin 1-5.
3. Find det tabte i den lokale database, og sammenlign det med hjemmesiden.
4. Er det få oplysninger, så skriv dem ind igen i Redaktion. Er det mange, så bed Claude lave et script til netop det, med prøve på en kopi
   først. Det kræver dit ja, før det rører hjemmesidens database.
5. **Er en person væk, så find først ud af hvorfor.** Er personen slettet med »Slet helt«, skal den ikke tilbage.
6. Mangler der et billede, står det i samme vejledning, hvordan du finder filen. Læg det op igen i Redaktion.
7. **Ryd op, hver gang du holder op**, også hvis du fortsætter senere samme dag: mappen rummer oplysninger om nulevende. Se [Hver gang du stopper](#hver-gang-du-stopper).

## Alt er tabt

Tiden kendes først efter øvelsen; sæt en hel dag af. Brug **ét** Terminal-vindue hele vejen, og stå i repoets mappe på `main`, hentet frisk
(`git pull`). Er det en ny Mac, så følg først [På en ny Mac](sikkerhedskopi.md#på-en-ny-mac), trin 1-4.

### Før du går i gang: vælg kopi

**Brug altid den nyeste kopi, der kan pakkes ud og læses.** Læg aldrig en ældre kopi i et nyt projekt, når en nyere kan læses: så kommer
mere af det tilbage, som er slettet eller skjult. Det gælder også, når tallene i den nyeste ser forkerte ud, og når den aldrig er godkendt (`"rimelig": false`). Her går denne vejledning forud for trin 4 i »På en ny Mac«.

**1. Pak den nyeste ud.** Navnene står i `~/.private/sikkerhedskopi/kopier/`; på en ny Mac finder du dem på serveren
([trin 4](sikkerhedskopi.md#på-en-ny-mac)). Erstat `<tid>`:

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh udpak "daa-kopi-<tid>.tar.age" "$HOME/daa-udpak"
```

Notér dato og klokkeslæt i navnet (det er i UTC). Du skal bruge det i trin 5.

**2. Se, om den er hel.** Kommandoen læser hele databasekopien og tæller. **[prøvet lokalt]**

```bash
U="$HOME/daa-udpak"
B=/opt/homebrew/opt/postgresql@17/bin
ventet() { python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["antal"][sys.argv[2]])' "$U/indhold.json" "$1"; }
tal() { local n v; n=$(set -o pipefail; "$B/pg_restore" -a -n "$2" -t "$3" -f - "$U/db.dump" | awk '/^COPY /{i=1; next} /^\\\.$/{i=0} i{n++} END{print n+0}') && v=$(ventet "$1") || { echo "STOP $1"; return 1; }; echo "$1: $n, da kopien blev taget: $v"; }
"$B/pg_restore" -f /dev/null "$U/db.dump" && tal person public person && tal fact public fact && tal media public media && tal konti auth users && tal change_set public change_set && tal change_event public change_event && echo "filer: $(find "$U/filer" -type f | wc -l), da kopien blev taget: $(ventet filer)"
```

Der skal komme syv linjer. **Kopien er god**, når de to tal i hver linje er ens, ingen af dem er `0`, og de ligner tallene fra kopien før
(`"antal"` i dens kvittering, `.json`-filen ved siden af kopien).

| Det, du ser | Hvad du gør |
|---|---|
| Syv linjer, og alt passer | Gå til trin 1. |
| Syv linjer, men et tal er `0` eller alt for lavt | **Brug stadig denne kopi.** Følg også [Når noget i kopien er ødelagt eller tomt](#når-noget-i-kopien-er-ødelagt-eller-tomt). |
| `udpak` siger `STOP` om net, server eller nøgle (`SFTP`, `NOEGLE`, `OPLAASNING`) | Det er som regel ikke kopien, der er noget galt med. Ret årsagen, og prøv igen, før du vælger en anden. |
| `udpak` siger `STOP KOPI_AENDRET`, `PAKKE` eller `KVITTERING_…`, eller kommandoen ovenfor viser `STOP`, `error` eller to tal, der ikke er ens | Kopien kan ikke bruges. Fjern den udpakkede mappe ([ryd op](#hver-gang-du-stopper)), og begynd forfra med **den næstnyeste**. Listen i trin 5 dækker så et længere tidsrum: alt siden den kopi, du ender med. |

Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Når noget i kopien er ødelagt eller tomt

Hele projektet gendannes stadig fra den nyeste kopi. Kun det, der mangler, hentes fra en ældre, mens siden er lukket.

1. Gå trin 1-3 igennem med den nyeste kopi.
2. Åbn et **andet** Terminal-vindue. Pak en ældre kopi, hvor det manglende er helt, ud i `"$HOME/daa-udpak-gammel"`, og gendan den på din Mac:
   [Gendan i en lokal database](sikkerhedskopi.md#gendan-i-en-lokal-database), trin 2-4. Skriv `U="$HOME/daa-udpak-gammel"`, hvor der står `U="$HOME/daa-udpak"`.
3. Bed Claude lave et script, der henter netop det manglende fra den lokale database, og prøv det på en kopi først. Det kræver dit ja, før det rører
   det nye projekt. Claude må se tabelnavne og antal, ikke indholdet.
4. Det, du henter, er ældre end resten. Gennemgå det i trin 5 **fra den ældre kopis dato**: noget af det kan være slettet med vilje.
5. Mangler der billedfiler, så læg dem op i Redaktion, når siden er åben. Lægger du dem op før, stopper trin 6, fordi filerne ikke er med i den nyeste kopi.

Stopper du undervejs, så [ryd op](#hver-gang-du-stopper); det gælder begge mapper og begge vinduer.

### Trin 1: et nyt, lukket projekt

1. Opret et projekt på supabase.com. **Region: EU.** Lad Supabase lave en stærk adgangskode til databasen, og gem den i
   adgangskodemanageren.
2. Slå **Data API** fra med det samme (Project Settings, Data API). **[prøves først i øvelsen]** Hjemmesiden og appen må ikke pege på projektet endnu.
3. Slå tilmelding fra (Authentication, Sign In / Providers: »Allow new users to sign up«). Den var slået fra i det gamle projekt.
4. Find under »Connect« linjen **Session pooler**. Du skal bruge værtsnavnet og projektets id (de 20 bogstaver efter `postgres.`).

Skriv dem ind her, og tryk Enter efter hver. Adgangskoden vises ikke:

```bash
for v in $(env | grep -o '^PG[A-Z0-9_]*'); do unset $v; done
read "NY_HOST?Værtsnavn: "
read "NY_ID?Projektets id: "
read -s "PGPASSWORD?Adgangskode: "; export PGPASSWORD; echo
export PGSSLMODE=verify-full PGSSLROOTCERT="$PWD/tools/sikkerhedskopi/supabase-ca.crt"
B=/opt/homebrew/opt/postgresql@17/bin
U="$HOME/daa-udpak"
NY=(-w -h "$NY_HOST" -p 5432 -U "postgres.$NY_ID" -d postgres)
trin() { local navn=$1; shift; "$@" > "$U/svar.txt" 2>&1; local kode=$?; if (( kode )); then echo "STOP $navn, kode $kode: $(grep -oE '(STOP|ERROR|error:).*' "$U/svar.txt" | head -1 | cut -c1-160)"; return $kode; fi; echo "OK $navn"; }
VORES='^[0-9]+; [0-9]+ [0-9]+ (([A-Z]+ )+(public|private) |SCHEMA - private |(ACL|COMMENT) - SCHEMA (public|private) |DEFAULT ACL - |POLICY storage objects )'
```

Den næstsidste linje laver kommandoen `trin`. Den kører ét program, lægger alt, hvad det skriver, i `svar.txt` og siger kun `OK`, når programmet selv melder, at det gik godt.
Står der `STOP`, kører resten af blokken ikke. Fejllinjen kan nævne en person; læs den, før du sender den til Claude.

**Mærk projektet med kopien.** Kommandoen ser efter, at det er det rigtige, og at det er tomt, og skriver så i det, hvilken kopi det får. Filerne i trin 6 kan kun lægges op i det mærkede projekt. **[prøvet lokalt]**

```bash
[[ "$NY_ID" == xjnvdhajfyrcytatnzos ]] && echo "STOP: det er det gamle projekt" || { KOPI=$(shasum -a 256 "$U/db.dump" | cut -c1-64) && trin "mærket" "$B/psql" -X "${NY[@]}" -v projekt="$NY_ID" -v kopi="$KOPI" -f tools/sikkerhedskopi/maerke.sql && echo "$NY_ID" > "$U/projekt.txt"; }
```

Der skal stå `OK mærket`. Ved `STOP` er intet ændret. Er projektet ikke tomt, eller er det mærket med en anden kopi, så gå ikke videre: opret et nyt.

**Luk for det, et nyt projekt giver væk af sig selv.** Supabase lader som standard gæster læse og skrive i alle nye tabeller. Kopien rummer ikke
de rettigheder, vi har *fjernet*, så uden dette trin ville gæster få adgang til tabeller, der er lukkede i dag. I den lokale prøve gav det
flere hundrede forkerte rettigheder. **Spring det ikke over.** **[prøvet lokalt]**

```bash
trin "standardrettigheder" "$B/psql" -X "${NY[@]}" -v ON_ERROR_STOP=1 -c "ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM anon, authenticated, service_role" -c "ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon, authenticated, service_role" -c "ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON FUNCTIONS FROM anon, authenticated, service_role"
```

Der skal stå `OK standardrettigheder`. Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 2: udvidelser, login-konti og data

Se, hvilke udvidelser kopien bruger:

```bash
"$B/pg_restore" -l "$U/db.dump" | grep ' EXTENSION - '
"$B/psql" -X "${NY[@]}" -Atc "SELECT extname FROM pg_extension ORDER BY 1"
```

`pgcrypto` skal findes begge steder. Mangler der andre i den nederste liste, så slå dem til under Database, Extensions. Rollerne
(`anon`, `authenticated`, `service_role`) laver Supabase selv. **[prøves først i øvelsen]**

Lav så listen over vores egne dele, og læg data ind: først login-konti, så deres identiteter, så alt vores eget. Loginsessioner tages ikke med, så
alle skal logge ind igen. **[prøvet lokalt; mod Supabases egne login-tabeller først i øvelsen]**

```bash
"$B/pg_restore" -l "$U/db.dump" > "$U/alt.liste" && grep -E "$VORES" "$U/alt.liste" | grep -vE 'DEFAULT ACL .* supabase_admin$' > "$U/vores.liste" &&
trin "konti" "$B/pg_restore" "${NY[@]}" --no-owner -1 -a -n auth -t users "$U/db.dump" &&
trin "identiteter" "$B/pg_restore" "${NY[@]}" --no-owner -1 -a -n auth -t identities "$U/db.dump" &&
trin "vores" "$B/pg_restore" "${NY[@]}" --no-owner -1 -L "$U/vores.liste" "$U/db.dump" &&
trin "optælling" "$B/psql" -X "${NY[@]}" -v ON_ERROR_STOP=1 -c "ANALYZE"
```

Der skal stå `OK` fire gange. Hver af de tre indlæsninger er alt eller intet: gik den galt, er der ikke lagt noget ind fra den, og blokken stopper dér.
**Kør ikke hele blokken igen**, når noget af den er gået godt; kontiene ligger der allerede. Kør kun linjen med `STOP` og dem efter, uden den første linje.

Fejler den første, fordi Supabases login-tabeller har fået andre kolonner siden kopien, så gå ikke videre, og tag Claude med.

Sammenlign antallene med dem, du så, da du valgte kopi. Filerne kommer først i trin 6:

```bash
"$B/psql" -X "${NY[@]}" -At -F ' ' -c "SELECT 'person', count(*) FROM public.person UNION ALL SELECT 'fact', count(*) FROM public.fact UNION ALL SELECT 'media', count(*) FROM public.media UNION ALL SELECT 'konti', count(*) FROM auth.users UNION ALL SELECT 'change_set', count(*) FROM public.change_set UNION ALL SELECT 'change_event', count(*) FROM public.change_event"
"$B/psql" -X "${NY[@]}" -Atc "SELECT count(*) FROM auth.identities"
"$B/pg_restore" -a -n auth -t identities -f "$U/identiteter.sql" "$U/db.dump" && awk '/^COPY /{i=1; next} /^\\\.$/{i=0} i' "$U/identiteter.sql" | wc -l
```

De to sidste tal skal være ens; det er kontienes login. Stopper du her, så [ryd op](#hver-gang-du-stopper). **Hemmeligheder:** Supabases boks `vault.secrets` tages ikke med. Den var tom 24/12 2026. Bruges den senere, skal
udvidelsen `supabase_vault` slås til, og indholdet lægges ind i hånden fra din adgangskodemanager.

### Trin 3: regler og rettigheder

Læg reglerne fra `main` på; de er de nyeste. Fejler det, er intet ændret: gå ikke videre, og tag Claude med. **[prøvet lokalt]**

```bash
trin "regler" "$B/psql" -X -q "${NY[@]}" -v ON_ERROR_STOP=1 -1 -f db-rls.sql
```

Der skal stå `OK regler`. Kommandoen må gerne køres igen.

Sammenlign så rettigheder, regler og tabeller med kopiens. Der læses kun opbygning, ingen data:

```bash
opbygning() { "$B/pg_restore" -l "$1" > "$1.toc" && grep -E "$VORES" "$1.toc" | grep -vE 'DEFAULT ACL .* supabase_admin$' > "$1.liste" && "$B/pg_restore" -s --no-owner -L "$1.liste" -f "$1.raa" "$1" && grep -vE '^(--|\\(un)?restrict|$)' "$1.raa" > "$2" && wc -l "$2" || { echo "STOP opbygning"; return 1; }; }
trin "læst" "$B/pg_dump" "${NY[@]}" -Fc -s -f "$U/ny.dump" && opbygning "$U/db.dump" "$U/kopi.sql" && opbygning "$U/ny.dump" "$U/projekt.sql" && { diff "$U/kopi.sql" "$U/projekt.sql" > "$U/forskelle.txt"; cut -c1-200 "$U/forskelle.txt"; echo "Linjer, der er forskellige: $(grep -c '^[<>]' "$U/forskelle.txt")"; }
```

Der skal stå `OK læst` først, og de to filer skal have mange tusind linjer hver. Så kommer forskellene og til sidst, hvor mange linjer det er. I den lokale prøve var det `4`, to forskelle med to linjer hver: `koordinat_maerk_ret` og `trg_person_offentlighed_regen`, hvor kun
parenteserne er skrevet anderledes. De er uden betydning. **Alt andet, især linjer med `GRANT`, `POLICY` eller `ROW LEVEL SECURITY`, skal forklares, før du
går videre.** Linjerne rummer ingen personer, så du må give dem til Claude. Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 4: indstillinger for login

De er ikke med i en databasekopi. **Listen er et udkast og skal sammenlignes med Supabases side**; menuerne kan hedde noget andet.
Udfyld den **nu, mens det gamle projekt lever**, og gem værdierne i din adgangskodemanager, ikke her (repoet er offentligt):

| Indstilling | Hvad vi ved i dag |
|---|---|
| Tilmelding (»Allow new users to sign up«) | Slået fra siden 24/11 2026. Skal være slået fra. |
| Site URL og Redirect URLs | Notér dem. Adressen på hjemmesiden. |
| E-mail: egen afsender (SMTP), skabeloner, bekræftelse af adresse | Notér dem, også adgangskoden til afsenderen. |
| Login-metoder | Hjemmesiden og appen bruger kun e-mail og adgangskode. Alt andet slås fra. |
| Captcha (Turnstile) | Skal være sat, før tilmelding åbnes for offentligheden. Notér nøglen, hvis den er i brug. |
| Krav til adgangskoder, og kontrol af lækkede adgangskoder | Notér dem. Kontrollen kræver et betalt abonnement. |
| Grænser for antal loginforsøg, levetid for login, to-faktor | Notér dem. |
| Data API: »Exposed schemas« og »Max rows« | Notér dem. `private` må **aldrig** stå på listen over skemaer. |
| Tidsgrænser på roller | Gæster: 3 sekunder. Hele listen fås med kommandoen herunder. |
| Netværksregler, betalingsplan, brugere med adgang til projektet | Notér dem. |

Roller og deres grænser i det nye projekt. Kør den også i det gamle projekts SQL Editor nu, og gem svaret:

```bash
"$B/psql" -X "${NY[@]}" -Atc "SELECT rolname, rolconfig FROM pg_roles WHERE rolconfig IS NOT NULL ORDER BY 1"
```

Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 5: det, der er sket siden kopien

**Siden må ikke åbnes, før du har gennemgået tiden fra kopien blev taget til i dag.** Databasen husker det med vilje ikke, og intet værktøj kan finde det
for dig. Brug dine egne noter, kalender og mails. Gå hele listen igennem, og skriv ned, at hvert punkt er gjort:

- [ ] **»Slet helt«:** alle, der er slettet siden kopien, er tilbage. Skjul dem nu; slet dem igen, når siden er åben.
- [ ] **Private og nulevende:** alle, du har gjort private eller markeret som nulevende siden. Skjul dem.
- [ ] **Rettet eller fjernet, fordi nogen bad om det:** en tekst, en note, en dato, en forbindelse mellem to personer. Skjul personen, til det er rettet igen. Står det i en andens tekst, så skjul også den person. Hører det til et gods, et sted eller en kilde, så tag Claude med, før du åbner.
- [ ] **Billeder:** alle, der er slettet, skjult eller skiftet ud siden. Skjul dem.
- [ ] **Login-konti:** alle, der er slettet eller spærret, eller som har fået ny mailadresse eller adgangskode siden (nedenfor).
- [ ] **Redaktører:** hver eneste er set efter (nedenfor). En redaktør ser alle nulevende.

Er du i tvivl om en person, så skjul personen. Kan du slet ikke svare for tidsrummet, så lad siden være lukket.

**Skjul en person.** Find først nummeret. Navnene vises på din skærm; send dem ikke til Claude. **[prøvet lokalt]**

```bash
read "NAVN?En del af navnet: "
echo "SELECT id, visning_navn, levende, privat FROM public.person WHERE visning_navn ILIKE '%' || :'navn' || '%' ORDER BY id" | "$B/psql" -X "${NY[@]}" -v navn="$NAVN"
```

```bash
skjul() { echo "WITH x AS (UPDATE public.$1 SET $2 WHERE id = :'id' RETURNING 1) SELECT 1 / count(*) FROM x" | trin "skjult" "$B/psql" -X "${NY[@]}" -v ON_ERROR_STOP=1 -v id="$3"; }
read "NR?Personens nummer: "
skjul person "privat = true" "$NR"
```

Der skal stå `OK skjult`. Står der `STOP`, findes nummeret ikke, og intet er ændret. Personens tekster, fakta og billeder bliver skjult med, og det gør de poster, der er koblet som samme person.

**Skjul et billede.** Find nummeret på en del af titlen, og skjul det. Kør kommandoerne for personer først, så `skjul` findes. **[prøvet lokalt]**

```bash
read "TITEL?En del af titlen: "
echo "SELECT id, titel, storage_path FROM public.media WHERE titel ILIKE '%' || :'titel' || '%' ORDER BY id" | "$B/psql" -X "${NY[@]}" -v titel="$TITEL"
```

```bash
read "NR?Billedets nummer: "
skjul media "maa_publiceres = false" "$NR"
```

**Login-konti og redaktører.** Alle konti er, som de var den dag, kopien blev taget: adresse, adgangskode og rolle. Se, hvor mange der er af hver:

```bash
"$B/psql" -X "${NY[@]}" -At -F ' ' -c "SELECT rolle, count(*) FROM public.profiles GROUP BY 1 ORDER BY 1"
```

1. Find hver redaktør i projektet (Table Editor, `profiles`, og Authentication, Users). Skal personen ikke være redaktør i dag, så skriv `medlem` i `rolle`.
2. Slet de konti, der er slettet siden, og spær dem, der er spærret siden. Afviser Supabase at slette, har kontoen indsendt et forslag; spær den i stedet.
3. Ret mailadressen for dem, der har skiftet.
4. Er en adgangskode skiftet siden, virker den gamle igen, også hvis den blev skiftet, fordi andre kendte den. Giv kontoen en ny. **Begynd med redaktørerne.**

**[prøves først i øvelsen]**

Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 6: billederne og gæstekontrollen

Filerne lægges først op nu, hvor det, der er sket siden kopien, er skjult.

1. Opret bøtten under Storage. Navn: `media`. **»Public bucket« skal være slået fra.** Stopper scriptet med `STOP BOETTER`, er der flere bøtter i kopien;
   opret også dem, som private.
2. Find projektets hemmelige nøgle under Project Settings, API Keys (`service_role` eller »secret key«). Den må aldrig stå i hjemmesiden, appen eller en mail.

Læg filerne op. Scriptet spørger om nøglen; den vises ikke og gemmes ikke. **[prøvet mod en efterligning; mod Supabase først i øvelsen]**

```bash
python3 -I tools/sikkerhedskopi/laeg_op.py "$U" "$NY_ID"
```

Der skal stå `OK laeg_op`, og tallet skal være det samme som `filer`, da du valgte kopi. Bliver det afbrudt, så kør det igen: de filer, der allerede er der, hentes og sammenlignes.

| `STOP` | Betyder | Hvad du gør |
|---|---|---|
| `FORKERT_PROJEKT` | Id'et er ikke det projekt, du mærkede i trin 1. | Tjek, at du er i det samme vindue. Ellers se [Fortsæt senere](#fortsæt-senere). |
| `BOETTER` | En bøtte mangler eller er offentlig. | Ret det i Supabase, og kør igen. |
| `FREMMEDE_FILER` | Der ligger filer, som kopien ikke har. De kan være slettet med vilje. Intet er lagt op. | Er projektet nyt, så tøm bøtten i Supabase, og kør igen. **Se to gange på projektets navn først.** |
| `ANDEN_FIL` | En fil har samme navn, men andet indhold. | Som ovenfor. |

**Gæstekontrollen, til sidst.** Den prøver at læse som gæst og som almindeligt medlem og stopper, hvis de kan se noget, databasen selv kalder skjult. Den ændrer intet
og må køres igen. Skjuler du flere bagefter (kommandoerne i trin 5), så kør den igen. **[prøvet lokalt, også med huller, vi selv lavede]**

```bash
trin "gæstekontrol" "$B/psql" -X -q "${NY[@]}" -f tools/sikkerhedskopi/gaestetjek.sql && grep -oE 'OK (anon|authenticated): .*' "$U/svar.txt"
```

Der skal stå tre linjer: `OK gæstekontrol`, `OK anon: …` og `OK authenticated: …`, de to sidste med `0 nulevende`. Alt andet betyder: **åbn ikke.**

**Det prøver den ikke:** om nogen *burde* være skjult, men ikke er markeret (det er din gennemgang i trin 5); personer, der kun er skjult, fordi de er koblet til en
anden; påstande, konklusioner og kilder; visninger og de fleste funktioner; selve billedfilerne; hvad en redaktør eller et medlem ser af sit eget; og hjemmesiden.

`db-verify.sql` lægger prøverækker ind. Kør den aldrig her, kun på en lokal kopi. Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 7: åbn

Åbn kun, når alle svar er ja:

- De syv tal passede, og det, der eventuelt manglede i kopien, er hentet.
- Trin 3 viste ingen uforklarede forskelle.
- Hele listen i trin 5 er gjort, også redaktørerne.
- Gæstekontrollen gav `OK` for både gæst og medlem, **efter** at du skjulte den sidste.

Så, i denne rækkefølge **[prøves først i øvelsen]**:

1. Slå Data API til. `public` er det eneste af vores skemaer, der må stå på listen.
2. Hent den offentlige nøgle (`anon` eller »publishable«) under API Keys, og prøv over nettet som gæst. Skærmen viser kun antal. Første svar skal være `0`, det andet `1`:

```bash
read "OFFENTLIG?Den offentlige nøgle: "
antal() { curl -fsS -o "$U/svar.json" "https://$NY_ID.supabase.co/rest/v1/person?select=id&limit=1$1" -H "apikey: $OFFENTLIG" && python3 -I -c 'import json, sys; print("antal:", len(json.load(open(sys.argv[1]))))' "$U/svar.json" 2> /dev/null || { echo "STOP: intet brugbart svar"; return 1; }; }
antal "&or=(levende.is.null,levende.is.true)" && antal ""
```

3. Viser den første andet end `antal: 0`, eller står der `STOP`, så slå Data API fra igen **med det samme**.
4. Hjemmesiden: ret `VITE_SUPABASE_URL` og `VITE_SUPABASE_ANON_KEY` i Vercel, og byg den igen. Appen: ret `EXPO_PUBLIC_SUPABASE_URL` og
   `EXPO_PUBLIC_SUPABASE_ANON_KEY` i `mobile/.env`, og byg den igen til telefonerne. Gamle udgaver af appen virker ikke mod det nye projekt.
5. Se på hjemmesiden uden at være logget ind: søg på en nulevende og på en, du skjulte i trin 5. Log så ind som redaktør.

Stopper du, før siden er åben: slå Data API fra, og [ryd op](#hver-gang-du-stopper).

### Bagefter, samme dag

1. Slet dem, du skjulte, fordi de var slettet med »Slet helt«, igen i Redaktion, og ret det, der skal rettes. Slet også billederne, og se efter, at »Filer der venter på sletning« er tom.
2. [Ryd op](#hver-gang-du-stopper) på Mac'en.
3. Ret `SUPABASE_`-linjerne i `~/.Renviron` og i adgangskodemanageren.
4. **Få sikkerhedskopien til at virke igen.** Den nægter at arbejde med andet end det gamle projekt (`STOP FORKERT_PROJEKT`). Bed Claude
   rette `PROD_ID` i `tools/sikkerhedskopi/miljoe.py` og samme id i de andre scripts under `tools/`. Tag derefter straks en ny kopi. Indtil da har du ingen kopi af det nye projekt.
5. De gamle kopier rummer stadig det, du lige har slettet. De forsvinder efter højst 90 dage, når der igen tages kopier hver uge.
6. Mærket fra trin 1 ligger i et lukket skema, `gendannelse`, som gæster og medlemmer ikke kan læse. Det kan blive liggende.

### Hver gang du stopper

Gælder **hvert** sted, også ved et `STOP`, og **også når du fortsætter senere samme dag**. Ellers ligger oplysninger om nulevende ukrypteret på Mac'en, og
adgangskoden til databasen står i vinduet. Den krypterede kopi bliver liggende, så intet går tabt.

1. Er siden ikke åben for alle endnu, så se efter, at Data API er slået fra.
2. Kør dette. Det stopper en eventuel lokal database, glemmer adgangskoden og sletter de udpakkede mapper:

```bash
unset PGPASSWORD OFFENTLIG KOPI NAVN TITEL NR
for m in "$HOME/daa-udpak" "$HOME/daa-udpak-gammel"; do [[ -d "$m/klynge" ]] && /opt/homebrew/opt/postgresql@17/bin/pg_ctl -D "$m/klynge" -m fast -w stop; done
rm -rf "$HOME/daa-udpak" "$HOME/daa-udpak-gammel"
rm -f "$HOME/kvittering.json"
ls -d "$HOME"/daa-udpak*
```

3. Der skal stå `no matches found`. Står der et mappenavn, ligger der stadig noget: slet det.
4. Luk alle Terminal-vinduer, du har brugt.
5. Er der lagt data i det nye projekt, og fortsætter du ikke i dag eller i morgen, så slet det på supabase.com. **Se to gange på navnet**: det gamle projekt må ikke slettes.

### Fortsæt senere

Det nye projekt husker, hvilken kopi det har fået, så du kan gå videre, hvor du slap. **[prøvet lokalt]**

1. Pak **den samme** kopi ud igen i `"$HOME/daa-udpak"`.
2. Kør de tre blokke i trin 1 igen: skriv oplysningerne ind, mærk projektet, og luk standardrettighederne. Der skal stå `OK mærket` og `OK standardrettigheder`. Står der `STOP mærket`, er det en anden kopi eller et andet projekt.
3. Gå til det første trin, der ikke var færdigt. **Stoppede du midt i trin 2, så opret hellere et nyt projekt**, og begynd forfra.

## Skift af age-nøglen

Kopierne låses op med age-nøglen, og seglet på hver kvittering passer kun til den nøgle, kopien blev taget med. Skifter du nøgle, kan den nye ikke åbne de gamle kopier.

- **Gem den gamle nøgle** i adgangskodemanageren med dato, til den sidste kopi, der er taget med den, er væk (højst 90 dage med ugentlige kopier).
- Skal en gammel kopi bruges, så læg midlertidigt den gamle nøgle i `~/.private/age/daa-dump.key`, og kør `udpak`.
- Et skift kræver også en ændring i koden: `kopi.py` tager kun mod den aftalte nøgle. Tag Claude med, og tag en ny kopi straks bagefter.
- Efter skiftet regnes de gamle kvitteringer som ugyldige af `kopi` og `status`. De gamle kopier ryddes derfor ikke væk af sig selv: slet dem i hånden begge steder, når de er 90 dage gamle.

## Øvelsen

Øvelsen lægger oplysninger om nulevende i et nyt projekt. Den kræver derfor projektejerens særskilte ja på dagen. Brug nøglen fra
adgangskodemanageren, ikke den på Mac'en, og en rigtig kopi. Gå gennem trin 1-6 og i trin 7 kun punkt 1-3. Ret aldrig Vercel eller appen. Slet projektet samme dag, og [ryd op](#hver-gang-du-stopper).

**Prøves først dér:**

- at Data API kan slås fra, før der kommer data, og hvad menuerne hedder
- at brugeren `postgres` hos Supabase må lægge rækker i `auth.users` og `auth.identities`, og at kolonnerne passer
- at alt vores eget kan lægges ind som den bruger, og hvor lang tid det tager
- at `db-rls.sql` må sætte regler på `storage.objects`
- om standardrettighederne er de samme som i den lokale efterligning
- at filerne kan lægges op, og at de bliver vist på siden
- at en konto kan logge ind med sin gamle adgangskode, og at en konto kan slettes
- at en person kan skjules af brugeren `postgres`, og at Table Editor virker, mens Data API er slået fra
- om billedfiler kan hentes, mens Data API er slået fra; de har deres egen adresse hos Supabase
- at brugernavnet hos Session pooler er `postgres.<projektets id>`, som mærket kræver
- om listen over login-indstillinger er hel
- om kopien fylder mere end den plads og båndbredde, projektets betalingsplan giver

| Felt | Værdi |
|---|---|
| Dato og kopi | |
| Tid pr. trin (1-7) | |
| Forskelle i trin 3 | |
| Rettelser til vejledningen | |
| Projektet slettet, mapper slettet | |
