# Gendan siden fra en sikkerhedskopi

Brug den, når noget er slettet ved en fejl, eller når hele Supabase-projektet er væk. Kommandoerne til selve kopierne står i
[sikkerhedskopi.md](sikkerhedskopi.md); designet er [her](../superpowers/specs/2026-12-23-fast-sikkerhedskopi-design.md#gendannelse).

**Det vigtigste:** en kopi er et billede af, hvordan alt så ud den dag. Er nogen slettet, skjult eller spærret **efter** kopien, kommer de
tilbage. Derfor holdes et nyt projekt **lukket**, til alt på listen her er gjort. Er du i tvivl om et trin, så lad det stå lukket. En side,
der er nede en dag mere, kan rettes; oplysninger om nulevende, der har været åbne, kan ikke.

**Hvad er prøvet?** Trin med mærket **[prøvet lokalt]** er kørt på opdigtede data i en lokal database, der ligner et tomt
Supabase-projekt. Mærket **[prøves først i øvelsen]** betyder, at ingen har set det virke endnu. Listen står samlet til sidst.

Går noget galt undervejs: stop, giv Claude `STOP`-linjen, og [ryd op](#hver-gang-du-stopper), hvis du ikke går videre med det samme. Linjen
rummer kun en kode og et antal. Listerne fra `gendan find` og `gendan konti` viser navne og adresser: dem sender du aldrig til Claude.

## Hvilket forløb?

| Hvad er sket | Gør dette |
|---|---|
| Projektet lever, men noget er slettet eller ødelagt | »Én ting er gået galt« |
| Projektet er væk eller kan ikke bruges | »Alt er tabt« |

## Én ting er gået galt

Hjemmesiden bliver, som den er. Databasen erstattes **ikke**.

1. Stop redigeringen, og tag ikke stilling i hast. Kopier fra de seneste 30 dage findes stadig.
2. Gør vinduet klar, og pak den nyeste kopi fra **før** fejlen ud med `gendan udpak` ([vælg kopi](#før-du-går-i-gang-vælg-kopi), punkt 1-3).
   Gendan den så lokalt i samme vindue: [Gendan i en lokal database](sikkerhedskopi.md#gendan-i-en-lokal-database), trin 2-5. Skriv `$GENDAN_U` alle steder, hvor der står `$HOME/daa-udpak`,
   altså `U="$GENDAN_U"`. Mappen hedder nu `daa-gendan-…`, også hvor trin 2 og 6 dér skriver `daa-udpak`, og du rydder op med `gendan ryd`, ikke med blokken i trin 6.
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
mere af det tilbage, som er slettet eller skjult. Det gælder også, når tallene i den nyeste ser forkerte ud, og når den aldrig er godkendt
(`"rimelig": false`). Her går denne vejledning forud for trin 4 i »På en ny Mac«.

**1. Gør vinduet klar.** Første linje åbner et rent vindue i vinduet, den anden henter kommandoen `gendan`. Kør dem hver for sig:

```bash
zsh -f
```

```bash
source tools/sikkerhedskopi/gendan.zsh
```

**2. Find den nyeste kopi.** Den nederste linje er den nyeste. På en ny Mac spørger du serveren ([trin 4](sikkerhedskopi.md#på-en-ny-mac)):

```bash
ls ~/.private/sikkerhedskopi/kopier | grep 'age$' | tail -5
```

**3. Pak den ud.** Kommandoen spørger om kopiens navn, hele linjen `daa-kopi-….tar.age`. Notér dato og klokkeslæt i navnet (det er i UTC); du skal bruge det i trin 5.

```bash
gendan udpak
```

**4. Se, om den er hel.** Kommandoen læser hele databasekopien og tæller. **[prøvet lokalt]**

```bash
gendan tael
```

| Det, du ser | Hvad du gør |
|---|---|
| Syv antal og `OK tael` | Kopien er god. Gå til trin 1. |
| `BEMÆRK TOM`, eller et tal er alt for lavt | **Brug stadig denne kopi.** Følg også [Når noget i kopien er ødelagt eller tomt](#når-noget-i-kopien-er-ødelagt-eller-tomt). |
| `BEMÆRK MANGLER_I_STORAGE: <antal>` | De billedfiler manglede allerede den dag. Brug kopien, og notér antallet; de lægges op til sidst ([Bagefter, samme dag](#bagefter-samme-dag)). |
| `STOP AFVIGER` | Kopien kan læses, men et antal er ikke det, der blev skrevet ned. **Vælg ikke en ældre kopi.** Tag Claude med. |
| `STOP PROGRAM` eller `TAELLING` | Det er optællingen, der fejler, ikke kopien. Ret årsagen med Claude, og prøv igen med **samme** kopi. |
| `STOP UDPAK` | Se koden på linjen over i [STOP-tabellen](sikkerhedskopi.md#stop-koder-kopien-eller-kommandoen-blev-ikke-gennemført). Gælder den net, server eller nøgle, så ret det, og prøv **samme** kopi igen. |
| `STOP KOPI`, eller `udpak` siger `KOPI_AENDRET`, `PAKKE` eller `KVITTERING_…` | Filen er skadet. Prøv først serverens udgave af **samme** kopi (nedenfor). |

**Serverens udgave.** Flyt Mac'ens fil til side (blokken spørger om navnet), og pak det samme navn ud igen; så hentes den fra serveren. Er den også skadet, begynder du forfra med
**den næstnyeste**, og listen i trin 5 dækker så tiden siden den.

```bash
read "NAVN?Kopiens navn: "; if [[ $NAVN == daa-kopi-*.tar.age && -f ~/.private/sikkerhedskopi/kopier/"$NAVN" ]]; then mkdir -p ~/.private/sikkerhedskopi/skadet && mv ~/.private/sikkerhedskopi/kopier/"$NAVN" ~/.private/sikkerhedskopi/skadet/ && echo "OK flyttet" || echo "STOP: filen er ikke flyttet"; else echo "STOP: filen findes ikke på Mac'en; intet er flyttet"; fi
```

Findes filen ikke på Mac'en, og er navnet rigtigt, var det allerede serverens udgave, du pakkede ud.

### Når noget i kopien er ødelagt eller tomt

Hele projektet gendannes stadig fra den nyeste kopi. Kun det, der mangler, hentes fra en ældre, mens siden er lukket.

1. Gå trin 1-3 igennem med den nyeste kopi.
2. Åbn et **andet** Terminal-vindue. Gør det klar, og pak en ældre kopi ud, hvor det manglende er helt, som ovenfor. Gendan den på din Mac:
   [Gendan i en lokal database](sikkerhedskopi.md#gendan-i-en-lokal-database), trin 2-4. Skriv `U="$GENDAN_U"`, hvor der står `U="$HOME/daa-udpak"`.
3. Bed Claude lave et script, der henter netop det manglende fra den lokale database, og prøv det på en kopi først. Det kræver dit ja, før det rører
   det nye projekt. Claude må se tabelnavne og antal, ikke indholdet.
4. Det, du henter, er ældre end resten. Gennemgå det i trin 5 **fra den ældre kopis dato**: noget af det kan være slettet med vilje.
5. Billedfiler venter, til siden er åben ([Bagefter, samme dag](#bagefter-samme-dag)). Lægges de op før, stopper trin 6 med `FREMMEDE_FILER`.

Stopper du undervejs, så [ryd op](#hver-gang-du-stopper) i begge vinduer.

### Trin 1: et nyt, lukket projekt

1. Opret et projekt på supabase.com. **Region: EU.** Lad Supabase lave en stærk adgangskode til databasen, og gem den i
   adgangskodemanageren.
2. Slå **Data API** fra med det samme (Project Settings, Data API). **[prøves først i øvelsen]** Hjemmesiden og appen må ikke pege på projektet endnu.
3. Slå tilmelding fra (Authentication, Sign In / Providers: »Allow new users to sign up«). Den var slået fra i det gamle projekt.
4. Find under »Connect« linjen **Session pooler**. Du skal bruge værtsnavnet og projektets id (de 20 bogstaver efter `postgres.`).

Skriv dem ind her, og tryk Enter efter hver. Adgangskoden vises ikke, og det gamle projekts id afvises:

```bash
gendan forbind
```

**Mærk projektet med kopien, og luk det.** Første del ser efter, at projektet er tomt, og skriver i det, hvilken kopi det får. Alle senere kommandoer
ser efter det mærke og stopper, hvis det ikke passer. Anden del fjerner den adgang, Supabase selv giver gæster til alle nye tabeller; kopien rummer
ikke de rettigheder, vi har *fjernet*. **[prøvet lokalt]**

```bash
gendan maerk && gendan luk
```

Der skal stå `OK mærket` og `OK standardrettigheder`. Ved `IKKE_TOMT` eller `ANDEN_KOPI`: gå ikke videre, men opret et nyt projekt. Er det helt nyt og alligevel `IKKE_TOMT`,
så tag Claude med; hvad Supabase selv lægger i det, **[prøves først i øvelsen]**. `STOP mærket, kode 2` er som regel en forkert adgangskode eller et forkert værtsnavn: kør `gendan forbind` igen.
Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 2: udvidelser, login-konti og data

```bash
gendan udvidelser
```

Står der `BEMÆRK mangler: …`, så slå den til under Database, Extensions, og kør igen. **[prøves først i øvelsen]**

Læg så login-konti, identiteter og alt vores eget ind. **Alle konti spærres i samme ombæring**, så ingen kan logge ind med kopiens adgangskoder; du
åbner selv dem, der skal ind, i trin 7. **[prøvet lokalt; mod Supabases egne login-tabeller først i øvelsen]**

```bash
gendan data
```

Der skal stå `OK data`, `OK optælling`, syv antal og `OK antal`. Ved `STOP AABENT` mangler `gendan luk`; kør den, og prøv igen. Det er alt eller intet: ved `STOP data` er intet lagt ind, heller ikke hvis kontiene ikke
kunne spærres. Tag Claude med, og **begynd forfra i et nyt projekt, og slet det her**: databasens egen log kan have gemt den række, det gik galt med. Kommandoen må køres igen; er data der allerede, tæller den kun.

**Hemmeligheder:** Supabases boks `vault.secrets` tages ikke med. Den var tom 24/12 2026. Bruges den senere, skal udvidelsen `supabase_vault` slås til,
og indholdet lægges ind i hånden fra din adgangskodemanager. Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 3: regler og rettigheder

Læg reglerne fra `main` på; de er de nyeste. **[prøvet lokalt]**

```bash
gendan regler
```

- `OK regler`: gå videre.
- `STOP AENDRINGER`: databasen er ændret samme dag som kopien eller senere, og kopien kan mangle det. Bed Claude finde hver af de viste paragraffer i
  `docs/database-historik.md`, også dem, der kun retter data, og lave en fil med dem, kopien mangler, uden navne eller andre oplysninger om personer i teksten. Når du har sagt ja, kører du dem og så reglerne. Kommandoen spørger om filens navn:

```bash
gendan koer-fil && gendan regler lagt-paa
```

- `STOP AELDRE_DATABASE`: reglerne kunne ikke lægges på, som regel fordi kopien mangler noget, de bruger. Intet er ændret. Tag Claude med.

Sammenlign så rettigheder, regler og tabeller med kopiens. Der læses kun opbygning, ingen data:

```bash
gendan sammenlign
```

I den lokale prøve var der `4` forskellige linjer: `koordinat_maerk_ret` og `trg_person_offentlighed_regen`, hver på to måder, hvor kun parenteserne er
sat anderledes. De er uden betydning. **Alt andet, især linjer med `GRANT`, `POLICY` eller `ROW LEVEL SECURITY`, skal forklares, før du går videre.**
Linjerne rummer ingen personer, så du må give dem til Claude. Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 4: indstillinger for login

De er ikke med i en databasekopi. **Listen er et udkast og skal sammenlignes med Supabases side**; menuerne kan hedde noget andet.
**Notér værdierne nu, mens det gamle projekt lever**, i din adgangskodemanager, ikke her (repoet er offentligt). Sæt dem i det nye projekt under dette trin.
Stederne er **[prøves først i øvelsen]**.

| Notér nu, og sæt i det nye | Hvad vi ved i dag, og hvor det sættes |
|---|---|
| Tilmelding (»Allow new users to sign up«) | Slået fra siden 24/11 2026. Skal være slået fra. Authentication, Sign In / Providers. |
| Site URL og Redirect URLs | Adressen på hjemmesiden. Authentication, URL Configuration. |
| E-mail: egen afsender (SMTP), skabeloner, bekræftelse af adresse | Også adgangskoden til afsenderen. Authentication, Emails. |
| Login-metoder | Hjemmesiden og appen bruger kun e-mail og adgangskode. Alt andet slås fra. Authentication, Sign In / Providers. |
| Captcha (Turnstile) | Skal være sat, før tilmelding åbnes for offentligheden. Nøglen, hvis den er i brug. Authentication, Attack Protection. |
| Krav til adgangskoder, og kontrol af lækkede adgangskoder | Kontrollen kræver et betalt abonnement. Authentication, Sign In / Providers, Email. |
| Grænser for antal loginforsøg, levetid for login, to-faktor | Authentication, Rate Limits, Sessions og Multi-Factor. |
| Data API: »Exposed schemas« og »Max rows« | Project Settings, Data API. `private` må **aldrig** stå på listen over skemaer. |
| Tidsgrænser på roller | Gæster: 3 sekunder. Hele listen fås med kommandoen herunder; sættes i SQL Editor sammen med Claude. |
| Netværksregler, betalingsplan, brugere med adgang til projektet | Project Settings, Database og organisationens side. |

Roller og deres grænser i det nye projekt. I det gamle projekts SQL Editor kører du nu `SELECT rolname, rolconfig FROM pg_roles WHERE rolconfig IS NOT NULL ORDER BY 1` og gemmer svaret:

```bash
gendan roller
```

Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 5: det, der er sket siden kopien

**Siden må ikke åbnes, før du har gennemgået tiden fra kopien blev taget til i dag.** Databasen husker det med vilje ikke, og intet værktøj kan finde det
for dig. Brug dine egne noter, kalender og mails. Gå hele listen igennem, og skriv ned, at hvert punkt er gjort:

- [ ] **»Slet helt«:** alle, der er slettet siden kopien, er tilbage. Skjul dem nu; slet dem igen som det første, når siden er åben.
- [ ] **Private og nulevende:** alle, du har gjort private eller markeret som nulevende siden. Skjul dem.
- [ ] **Rettet eller fjernet, fordi nogen bad om det:** en tekst, en note, en dato, en forbindelse mellem to personer. Skjul personen, til det er rettet igen. Står det i en andens tekst, så skjul også den person. Hører det til et gods, et sted eller en kilde, så tag Claude med, før du åbner.
- [ ] **Koblinger lavet siden kopien** er væk: to poster gjort til **samme person**, en person sat på et **billede**, en person sat ind i en **familie**. Var den ene nulevende eller skjult, kan den anden nu ses: skjul posten eller billedet, til koblingen er lavet igen.
- [ ] **Billeder:** alle, der er slettet, skjult eller skiftet ud siden. Skjul dem.
- [ ] **Login:** skriv op, hvem der er slettet, spærret eller ikke længere redaktør, og hvem der har fået ny mailadresse. Alle er spærret nu; det bruges i trin 7.

Er du i tvivl om en person, så skjul personen. Kan du slet ikke svare for tidsrummet, så lad siden være lukket.

**Skjul en person.** Find først nummeret, og skjul så. Kør dem hver for sig. **[prøvet lokalt]**

```bash
gendan find person
```

```bash
gendan skjul person
```

Der skal stå `OK skjult`. Står der `STOP`, findes nummeret ikke, og intet er ændret. Personens tekster, fakta og billeder bliver skjult med, og det gør de
poster, der er koblet som samme person.

**Skjul et billede** på samme måde, med en del af titlen:

```bash
gendan find billede
```

```bash
gendan skjul billede
```

Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 6: billederne og gæstekontrollen

Filerne lægges først op nu, hvor det, der er sket siden kopien, er skjult.

1. Opret bøtten under Storage. Navn: `media`. **»Public bucket« skal være slået fra.** Stopper scriptet med `STOP BOETTER`, er der flere bøtter i kopien;
   opret også dem, som private.
2. Find projektets hemmelige nøgle under Project Settings, API Keys (`service_role` eller »secret key«). Den må aldrig stå i hjemmesiden, appen eller en mail.

Læg filerne op. Scriptet spørger om nøglen; den vises ikke og gemmes ikke. **[prøvet mod en efterligning; mod Supabase først i øvelsen]**

```bash
gendan billeder
```

Der skal stå `OK laeg_op`, og tallet skal være det samme som `filer`, da du valgte kopi. Bliver det afbrudt, så kør det igen: de filer, der allerede er der, hentes og sammenlignes.

| `STOP` | Betyder | Hvad du gør |
|---|---|---|
| `MAERKE`, `FORKERT_PROJEKT` | Vinduet er ikke forbundet med det projekt, du mærkede. | Se [Fortsæt senere](#fortsæt-senere). |
| `BOETTER` | En bøtte mangler eller er offentlig. | Ret det i Supabase, og kør igen. |
| `FREMMEDE_FILER` | Der ligger filer, som kopien ikke har. De kan være slettet med vilje. Intet er lagt op. | Er projektet nyt, så tøm bøtten i Supabase, og kør igen. **Se først efter, at id'et i adressen er det nye projekts.** |
| `ANDEN_FIL` | En fil har samme navn, men andet indhold. | Som ovenfor. |
| `LAEG_OP`, `AFSTEMNING`, `FORBINDELSE` | Serveren svarede ikke, eller listen passer ikke bagefter. | Kør igen. |
| `NOEGLE` | Nøglen kan ikke tastes skjult her. | Brug et almindeligt Terminal-vindue. |
| `STORAGE_LISTE` | Listen over filer i projektet kunne ikke hentes. | Kør igen. Bliver det ved, så tjek nøglen. |
| `UVENTET` | En fejl, scriptet ikke har forudset. | Kør ikke videre; giv Claude linjen. |
| `INDHOLD`, `KOPI_AENDRET` | En fil i den udpakkede mappe mangler eller er ændret. | [Ryd op](#hver-gang-du-stopper), pak **samme** kopi ud igen, og se [Fortsæt senere](#fortsæt-senere). |

**Gæstekontrollen, til sidst.** Den læser som gæst, som login uden profil og som almindeligt medlem og stopper, hvis de kan se noget, databasen selv
kalder skjult. Den ændrer intet. Skjuler du flere bagefter, så kør den igen. **[prøvet lokalt, også med huller, vi selv lavede]**

```bash
gendan gaest
```

Der skal stå `OK gæstekontrol` og så `OK anon`, `OK authenticated` og `OK medlem`, alle med `0 nulevende`. `BEMÆRK medlem` betyder, at kopien ikke har et medlem
at prøve med. Alt andet betyder: **åbn ikke.** `STOP GAEST` siger hvem, hvor mange og hvad; giv Claude linjen.

**Det prøver den ikke:** om nogen *burde* være skjult, men ikke er markeret (det er din gennemgang i trin 5); personer, der kun er skjult, fordi de er koblet til en
anden; påstande, konklusioner og kilder; visninger og de fleste funktioner; selve billedfilerne; hvad en redaktør eller et medlem ser af sit eget; og hjemmesiden.

`db-verify.sql` lægger prøverækker ind. Kør den aldrig her, kun på en lokal kopi. Stopper du her, så [ryd op](#hver-gang-du-stopper).

### Trin 7: åbn

Åbn kun, når alle svar er ja:

- `gendan tael` og `gendan data` gav `OK`, og de data, der eventuelt manglede i kopien, er hentet. Manglende billedfiler venter til bagefter.
- Trin 3 viste ingen uforklarede forskelle.
- Hele listen i trin 5 er gjort.
- Gæstekontrollen gav `OK`, **efter** at du skjulte den sidste.

Så, i denne rækkefølge **[prøves først i øvelsen]**:

1. **Luk kun dig selv ind.** Se alle konti. En, der har `redaktion` og ikke er redaktør i dag, retter du til `medlem` (Table Editor, `profiles`, `rolle`).

```bash
gendan konti
```

2. Åbn din egen konto. Adressen, du skriver, vises ikke. Alle andre bliver ved med at være spærret, og kopiens adgangskode virker ikke mere:

```bash
gendan aabn
```

   **Giv den så en ny adgangskode.** Kommandoen spørger om adressen, den nye kode to gange og projektets hemmelige nøgle fra trin 6. Intet af det vises, heller ikke adressen.
   Sæt aldrig en adgangskode i SQL Editor, for databasen kan gemme den i sin log. **[prøves først i øvelsen]**

```bash
gendan kode
```

   Der skal stå `OK kode`. `STOP NOEGLE` er en forkert nøgle, og `STOP KODE` en kode, der er for kort, ikke er ens eller ikke godtages. Virker det ikke, så åbn ikke siden; tag Claude med.

3. Slå Data API til. `public` er det eneste af vores skemaer, der må stå på listen.
4. Hent den offentlige nøgle (`anon` eller »publishable«) under API Keys, og prøv straks over nettet som gæst. Nøglen vises ikke, når du sætter den ind:

```bash
gendan net
```

Der skal stå `OK net: 0 skjulte` og et antal afdøde. Ved **ethvert** `STOP`: **slå Data API fra igen med det samme**, og find årsagen, mens siden er lukket.

5. Hjemmesiden: ret `VITE_SUPABASE_URL` og `VITE_SUPABASE_ANON_KEY` i Vercel, og byg den igen. Appen: ret `EXPO_PUBLIC_SUPABASE_URL` og
   `EXPO_PUBLIC_SUPABASE_ANON_KEY` i `mobile/.env`, og byg den igen til telefonerne. Gamle udgaver af appen virker ikke mod det nye projekt.
6. Se på hjemmesiden uden at være logget ind: søg på en nulevende og på en, du skjulte i trin 5. Log så ind.

Stopper du, før siden er åben: slå Data API fra, og [ryd op](#hver-gang-du-stopper).

### Bagefter, samme dag

1. Slet dem, der var slettet med »Slet helt«, igen i Redaktion, også deres billeder, og se efter, at »Filer der venter på sletning« er tom. Ret så det andet, du skjulte.
2. **Først derefter** lukker du andre ind: `gendan konti`, og så `gendan aabn` og `gendan kode` for hver, der stadig skal have adgang,
   redaktører først. Giv dem koden personligt. Er en mailadresse skiftet, så ret den først i Supabase (Authentication, Users). Slet dér de konti, der er slettet siden kopien;
   kan de ikke slettes, så lad dem være spærret.
3. Læg de billedfiler op i Redaktion, der manglede i kopien. Listen viser dem, også de små udgaver (`thumb` og `medium`), som laves igen, når billedet lægges op:

```bash
gendan find manglende
```

4. [Ryd op](#hver-gang-du-stopper) på Mac'en.
5. Ret `SUPABASE_`-linjerne i `~/.Renviron` og i adgangskodemanageren.
6. **Få sikkerhedskopien til at virke igen.** Den nægter at arbejde med andet end det gamle projekt (`STOP FORKERT_PROJEKT`). Bed Claude rette id'et i
   `tools/sikkerhedskopi/miljoe.py`, `.claude/skills/daa-extract/scripts/lokal_kopi.py` og de andre scripts, der nævner det. Kør så `installer` og
   `kopi` ([sikkerhedskopi.md](sikkerhedskopi.md#sæt-den-op)). Indtil da har du ingen kopi af det nye projekt.
7. De gamle kopier rummer stadig det, du lige har slettet. De forsvinder efter højst 90 dage, når der igen tages kopier hver uge. Lagde du en skadet fil til side, så slet den.

### Hver gang du stopper

Gælder **hvert** sted, også ved et `STOP`, og **også når du fortsætter senere samme dag**. Ellers ligger oplysninger om nulevende ukrypteret på Mac'en, og
adgangskoden til databasen står i vinduet. Den krypterede kopi bliver liggende, så intet går tabt.

1. Er siden ikke åben for alle endnu, så se efter, at Data API er slået fra.
2. Kør dette. Det glemmer adgangskoden, stopper en lokal database i vinduets egen mappe og sletter mappen:

```bash
gendan ryd
```

3. Der skal stå `OK ryd`. Ved `STOP` ligger der stadig oplysninger. `STOP ANDRE` nævner en mappe fra et andet vindue eller en tidligere dag og den kommando, der sletter den; brug
   den kun, når mappen ikke er i brug. Kører der en database i den, skal du skrive `STOP`, før den stoppes og slettes. Ellers tag Claude med. Hentede du `kvittering.json` på en ny Mac, så slet også den.
4. Luk alle Terminal-vinduer, du har brugt.
5. Er der lagt data i det nye projekt, og fortsætter du ikke i dag eller i morgen, så slet det på supabase.com. **Se efter, at id'et i adressen er det nye
   projekts, ikke kun navnet.**

### Fortsæt senere

Det nye projekt husker, hvilken kopi det har fået, så du kan gå videre, hvor du slap. **[prøvet lokalt]**

1. Gør vinduet klar, og pak **den samme** kopi ud igen (»vælg kopi«, punkt 1 og 3).
2. Kør de to kommandoer i trin 1 igen. Der skal stå `OK mærket` og `OK standardrettigheder`. Står der `STOP mærket`, er det en anden kopi eller et andet projekt.
3. Gå til det første trin, der ikke var færdigt.

## Skift af age-nøglen

Kopierne låses op med age-nøglen, og seglet på hver kvittering passer kun til den nøgle, kopien blev taget med. Skifter du nøgle, kan den nye ikke åbne de gamle kopier.

- **Gem den gamle nøgle** i adgangskodemanageren med dato, til den sidste kopi, der er taget med den, er væk (højst 90 dage med ugentlige kopier).
- Skal en gammel kopi bruges, så læg midlertidigt den gamle nøgle i `~/.private/age/daa-dump.key`, og kør `udpak`.
- Et skift kræver også en ændring i koden: `kopi.py` tager kun mod den aftalte nøgle. Tag Claude med, og tag en ny kopi straks bagefter.
- Efter skiftet regnes de gamle kvitteringer som ugyldige af `kopi` og `status`. De gamle kopier ryddes derfor ikke væk af sig selv: slet dem i hånden begge steder, når de er 90 dage gamle.

## Øvelsen

Øvelsen lægger oplysninger om nulevende i et nyt projekt. Den kræver derfor projektejerens særskilte ja på dagen. Brug nøglen fra
adgangskodemanageren, ikke den på Mac'en, og en rigtig kopi. Gå gennem trin 1-6 og i trin 7 kun punkt 1-4. Ret aldrig Vercel eller appen. Slet projektet samme dag, og [ryd op](#hver-gang-du-stopper).

**Prøves først dér:**

- at Data API kan slås fra, før der kommer data, og hvad menuerne hedder
- at brugeren `postgres` hos Supabase må lægge rækker i `auth.users` og `auth.identities`, og at kolonnerne passer
- hvad der ligger i `public` i et helt nyt projekt, og at `gendan maerk` godtager det
- at alt vores eget kan lægges ind som den bruger, og hvor lang tid det tager
- at `db-rls.sql` må sætte regler på `storage.objects`
- om standardrettighederne er de samme som i den lokale efterligning
- at filerne kan lægges op, og at de bliver vist på siden
- at en spærret konto ikke kan logge ind; at den gamle adgangskode ikke virker efter `gendan aabn`; at en ny kan sættes med `gendan kode`; og at en konto kan slettes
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
