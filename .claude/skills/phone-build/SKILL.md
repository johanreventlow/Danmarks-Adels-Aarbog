---
name: phone-build
description: Bygger og installerer mobilappen (Release) på projektejerens tilsluttede iPhone med tjek før og efter. Brug når brugeren skriver »/phone-build«, »byg til telefonen«, »installér på iPhonen«, »telefonbyg« eller beder om et Release-byg på telefonen.
---

# phone-build

Fører et Release-byg af `mobile/` sikkert hen på projektejerens (PE's) iPhone. Claude laver alle tjek før og efter;
**selve bygget kører PE**, fordi projektets byggescript ligger i `~/.private`.

Mobilappen er kun installeret på PE's egen telefon og er ikke i prod. Et mislykket byg rammer kun PE's
udviklingsløkke, men appen læser prod-Supabase.

## Grundregler

| Handling | Regel |
|---|---|
| `~/.private` | Aldrig: hverken `ls`, læsning eller kørsel. Claude skriver kun bygge-linjen, som PE selv kører. |
| `mobile/.env` | Aldrig åbne, vise, grep'e, kopiere eller nævne den i en Bash-kommando. Kun `ls -lA` på *mappen*. |
| `kill`/`killall` | Kun PE (giv linjen med `!` foran). |
| Git | Ingen commits, push, merge eller nye grene. Eneste undtagelse er en frisk arbejdsmappe i trin 1. |

Kommandoform (worktree-vagten): én enkel kommando pr. Bash-kald, ingen `cd`, `$VAR`, `$(…)` eller heredocs. Skriv
stier ud i fuld længde.

## Trin 1 · Hvilken version

1. `git fetch origin`.
2. Kør hver for sig: `git branch --show-current`, `git rev-parse --short HEAD`,
   `git rev-list --count HEAD..origin/main` og `git status --porcelain`.
3. Rapportér gren, HEAD, hvor mange commits den er bagud origin/main, og om der er ikke-committede ændringer. Scriptet
   bygger mappen, som den står, så ændringerne kommer med.
4. Er HEAD bagud, så spørg med AskUserQuestion: »Byg HEAD, som den er« eller »Byg frisk origin/main«.
   - Ved »frisk origin/main«: opret en arbejdsmappe med EnterWorktree (navn `telefon-<ÅÅÅÅMMDD>`). Bekræft, at
     `git rev-parse HEAD` er lig `git rev-parse origin/main`, og kør `npm ci` fra roden.
   - Nægter EnterWorktree (sessionen står allerede i en worktree), så giv PE linjen
     `! tools/worktree/worktree-up chore/telefon-<ÅÅÅÅMMDD>` og fortsæt i den mappe, scriptet skriver.
   - Hovedmappen står ofte på en gammel gren. Byg ikke derfra uden at sige det.

## Trin 2 · `mobile/.env`

1. Find hovedmappen: den mappe, der indeholder stien fra `git rev-parse --path-format=absolute --git-common-dir`.
2. `ls -lA <arbejdsmappe>/mobile`. Den skal have en linje, der slutter på ` .env` (ikke `.env.example`), og
   størrelsen må ikke være 0.
3. `ls -lA <hovedmappe>/mobile`. Har de to `.env`-filer forskellig størrelse, så sig det. Det er ikke en fejl, men
   PE bør vide det.
4. Mangler filen, så stop og giv PE én linje:
   `! cp <hovedmappe>/mobile/.env <arbejdsmappe>/mobile/.env`. Vent, og tjek igen med `ls -lA`.

Uden `.env` viser appen kun beskeden »Aarbogen kunne ikke hentes« og intet kort.

## Trin 3 · Telefon, Xcode og signering

Kør hver for sig, og stop ved første fejl med årsag og rettelse:

| Tjek | Kommando | Godt svar |
|---|---|---|
| iPhone tilsluttet | `xcrun devicectl list devices` | En række med model `iPhone…` og tilstand `connected`. Notér `Identifier`. |
| Låst op | `xcrun devicectl device info lockState --device <id>` | `passcodeRequired: false` |
| Udviklerdiskbillede | `xcrun devicectl device info ddiServices --device <id>` | `isUsable: true` |
| Signeringscertifikat | `security find-identity -v -p codesigning` | Mindst én `Apple Development:`-identitet |
| Xcode | `xcodebuild -version` | En version (ingen fejl) |
| Intet andet byg kører | `pgrep -fl xcodebuild` | Intet output. Byggemappen er fælles for alle sessioner. |

Om Xcode er logget ind på Apple-ID'et, kan kun selve bygget afsløre (se *Kendte fejl*).

## Trin 4 · Byg og installér

1. Notér den fulde `git rev-parse HEAD` og tidspunktet, inden PE starter.
2. Styrer PE sessionen fjernt (remote control), kan PE ikke køre `!`-linjer. Stop i så fald og sig, at bygget må
   vente, til PE sidder ved Mac'en.
3. Giv PE præcis én linje, og vent:

   ```
   ! zsh ~/.private/daa/telefon-build.sh <absolut sti til arbejdsmappen>
   ```

4. Læs scriptets output i samtalen. Ved fejl: se *Kendte fejl*. Byg kun om, hvis tabellen siger det.
5. Bekræft resultatet:
   - `stat -f '%Sm' /private/tmp/claude-<uid>/daa-telefon/dd/Build/Products/Release-iphoneos/mobile.app` skal
     være efter tidspunktet i punkt 1 (`id -u` giver uid).
   - `xcrun devicectl device info apps --device <id> --bundle-id dk.reventlow.folgesvend` skal vise appen.
   - `git rev-parse HEAD` skal være uændret siden punkt 1.
6. Skriv `<fuld sha> <ÅÅÅÅ-MM-DD>` i `/private/tmp/claude-<uid>/telefon-sidst-installeret.txt` med Write, så næste
   kørsel kan lave testlisten.

## Trin 5 · Rapport

- **Installeret:** commit (kort sha og emnelinje), gren, og om ikke-committede ændringer kom med. devicectl viser
  kun version 1.0.0 og build 1. Commit'en er den, der blev noteret i trin 4.
- **Godkendelser på telefonen**, men kun hvis telefonen beder om dem:
  - Udviklertilstand (Indstillinger → Anonymitet og sikkerhed).
  - Stol på udvikleren (Indstillinger → Generelt → VPN og enhedsadministration).
  - Placering første gang, kortet bruges.
- **Hvad skal testes:** 3–6 konkrete punkter ud fra `git log --oneline <forrige>..<ny> -- mobile packages`.
  - `<forrige>` står i `telefon-sidst-installeret.txt`. Mangler filen, så sig, at udgangspunktet er ukendt, og brug
    `git log --oneline -10 -- mobile packages`.
  - Tag altid disse to med: appen viser rigtige data (ikke »Aarbogen kunne ikke hentes« eller hængende »Henter slægtsdata…«),
    og kortet viser fliser (ikke beige med prikker).

## Kendte fejl

| Fejl | Rettelse |
|---|---|
| »developer disk image could not be mounted« (0xE8003FFE, CoreDeviceError 12040/12010) | PE kører `! killall CoreDeviceService`, låser telefonen op og genstarter den evt. Giver første forsøg derefter »Connection reset by peer«, så vent ca. 15 s og prøv igen. |
| »The device disconnected immediately after connecting« (CoreDeviceError 4000) ved installation | Byg ikke om. Kør `xcrun devicectl device install app --device <id> /private/tmp/claude-<uid>/daa-telefon/dd/Build/Products/Release-iphoneos/mobile.app` igen. Andet forsøg plejer at lykkes. |
| »No Accounts: Add a new account in Accounts settings« / »No profiles for dk.reventlow.folgesvend« | Xcode er logget ud af Apple-ID'et. PE: Xcode → Settings → Accounts → + Apple ID. Ellers Signing & Capabilities → Automatically manage signing i `mobile/ios/mobile.xcworkspace`. Byg derefter igen. |
| Appen viser kun få personer eller hænger på »Henter slægtsdata…« | `mobile/.env` manglede eller var forkert, da der blev bygget. Gå til trin 2, og byg igen. |
| Kortet er beige med prikker | `EXPO_PUBLIC_PROTOMAPS_KEY` mangler i `mobile/.env`. PE retter filen, og der bygges igen. |
