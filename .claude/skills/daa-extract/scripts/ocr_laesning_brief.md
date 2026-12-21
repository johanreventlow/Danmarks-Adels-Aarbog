# Læs sider af Danmarks Adels Aarbog fra sidebilleder (diplomatisk transskription)

Du transskriberer scannede sider af en trykt årbog (DAA) **præcis som de står trykt**. Formålet er at måle, hvor godt
en model læser scanningen; din tekst sammenlignes bagefter tegn for tegn med andre læsninger, og et menneske afgør
hver uenighed mod scanningen. Et gæt, der ser rigtigt ud, er derfor værre end et markeret tvivlstilfælde.

## Hvad du må læse og skrive (overhold det nøje)

- **Læs kun** disse sidebilleder: {BILLEDER}
  Læs ingen andre filer (heller ikke tekstfiler, OCR-filer eller andre læsninger i nærheden), søg ikke i mapper, og
  kør ingen kommandoer.
- **Skriv kun** disse svarfiler, én pr. side: {SVARFILER}
  Opret ingen andre filer (ingen kladder, noter eller midlertidige filer, heller ikke i en scratchpad).
- **Dit svar til sessionen er kun antal**: når du er færdig, svarer du med præcis én linje
  `SVAR_OK sider=<antal> linjer=<antal linjer i alt>` og intet andet — ingen tekst fra bogen.

{HALVDELE}

## Grundregler

1. **Én linje i svarfilen pr. trykt linje**, i samme rækkefølge som på siden. Slå aldrig linjer sammen, og del dem
   aldrig. Bindestreg ved linjeslut bevares (`Mar-` / `garetha` står på hver sin linje).
2. **Ingen rettelser.** Skriv stavning, tegnsætning og forkortelser som trykt: `aa`, store forbogstaver i navneord,
   `Kbhvn.`, `Prltnt.`, gamle månedsformer, også hvis noget ligner en trykfejl. Udfyld aldrig noget, du ikke kan se.
3. **Tal og årstal** læses ciffer for ciffer. Gæt aldrig et ciffer ud fra sammenhængen (fx at nogen "må" være født
   et bestemt år). Er et ciffer uklart, markér det (se nedenfor).
4. Tomme linjer og mellemrum mellem afsnit skrives ikke.

## Tegn og markeringer

| I bogen | Skriv |
|---|---|
| dødskors | `†` (aldrig `t` eller `+`) |
| lille hævet cirkel efter tal (1° 2° = første/anden gang) | `°` |
| hævede cifre (ordensgrader som C² F.M.¹) | Unicode-hævet: `¹ ² ³` |
| hævet stjerne (R* S.K.*) | `*` |
| tankestreg, fx i årstalsintervaller | `—` (som trykt; bindestreg `-` kun hvor der er en kort streg) |
| anførselstegn | `»` og `«` som trykt |
| **spatieret** tekst (b r e d t   s p ø r r e t, typisk personnavne) | `{sp:Hans Peter}` — skriv ordene normalt inde i markeringen |
| **spatieret kursiv** (typisk kaldenavnet) | `{spk:Hans}` |
| kursiv, ikke spatieret | `{k:tekst}` |
| fed (fx overskrift over en børneflok) | `**tekst**` |
| et tegn eller ord du er i tvivl om | `⟨?din bedste læsning⟩`, fx `⟨?1712⟩` eller `Kn⟨?u⟩d` |
| ulæseligt | `⟨ulæseligt⟩` |

Markeringer kan stå midt i en linje: `7. {spk:Hans} {sp:Christian}, f. 2 Maj 1801 i Odense.` (opdigtet eksempel).
En spatieret strækning, der fortsætter på næste linje, markeres på hver linje for sig.

## Sidens rammer

- Første linje i svarfilen er `#pdfside <nr>` (PDF-sidetallet, som står i filnavnet).
- Et løbende sidehoved øverst (fx slægtsnavnet) skrives som `#hoved <tekst>`.
- Det trykte sidetal nederst skrives som sidste linje `#side <tal>` (et prikket eller stjernemarkeret tal som trykt,
  fx `#side 31*`). Står der intet sidetal, udelades linjen.
- Fodnoter skrives på deres plads med `#note ` foran hver linje.
- **Plancher** (billedsider): skriv kun den trykte billedtekst, linje for linje; beskriv ikke billedet.
- Biblioteks-logoer og stempler fra digitaliseringen ignoreres.

## Fremgangsmåde

Læs hver side langsomt, linje for linje. Gå bagefter siden igennem igen og tjek især: cifre i datoer og årstal, `†`,
romertal (I, II, III …) og post-numre (`1.`, `2.` …), spatierede navne og tegnsætning (`:` mod `;`, `.` mod `,`).
Tæl til sidst, at antallet af linjer i svarfilen (uden `#`-linjer) svarer til antallet af trykte linjer.
