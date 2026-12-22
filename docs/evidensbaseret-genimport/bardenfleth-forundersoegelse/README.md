# Bardenfleth (DAA 1948): forundersøgelse før næste import

Målt 2026-12-22 mod `origin/main` a71f5b4a. Ingen databaseændring. Beslutning: `docs/decisions.md` 2026-12-22.
Bogtekst, navne og personlisten ligger kun lokalt i `work_1948_bardenfleth/`.

## Kort fortalt

- Hele stamrækken er delt op: **88 poster** i to linjer (A 20, B 68), 0 ulæste linjer. Alle 22 børneflokke har præcis én
  forælder efter bogens egen henvisning.
- **66 poster har en død i bogen, 22 har ikke.** Af de 22 er 11 født senest 1906, 6 er født senere og kan leve i dag, og 5
  har intet årstal om personen selv.
- 7b's vej kan ikke tage slægten, som den er. De største huller er personer uden kendt død, hvem der må
  udtrække fakta, og at bogen skriver børnehenvisninger på en anden måde.

## Prøveopdelingen

`segment_flok.py` læser den verificerede OCR-tekst; tallene er låst i
`references/segment-profiles/facit-daa-1948-bardenfleth.json` sammen med tekstens sha256:

    python3 .claude/skills/daa-extract/scripts/segment_flok.py <work>/verificeret-samlet.txt --facit <facit>

Teksten findes ikke i CI, så CI prøver kun reglerne på en opdigtet stamtavle. Facit skal køres lokalt.

| | Antal |
|---|---|
| Poster (nummererede + eneste barn uden nummer) | 88 (83 + 5) |
| Børneflokke inkl. de to stamfædre | 24 |
| Dubleret trykt nummer | 1 (B, sjette slægtled, flok I, nr. 4) |
| Plancher uden stamtavletekst | 7 |
| Vielser, ca. | 53 |

Indledningen (s. 5) nævner desuden en ældre slægtsfølge uden numre. Den er ikke poster. Projektejeren afgør, om den skal med.

## Mangelliste til importvejen

»Spærrer« betyder, at importen ikke kan gennemføres for alle poster uden en ændring.

| # | Mangel | Følge for Bardenfleth | Bevis | Art |
|---|---|---|---|---|
| 1 | Kæden opretter ikke selv en kilde; writerne kræver, at `source` og profil findes. Redaktionens `red_opret_kilde` kan oprette rækken, men uden `import_key` og uden for importens skriveliste, så fortrydelsen af importen fjerner den ikke | Intet kan begynde, før DAA 1948 findes som kilde | `write_structure_create`, `ensure_reimport_source_evidence`, `red_opret_kilde` | Afgørelse: kilden oprettes før importen som en varig række, eller som et trin i kæden |
| 2 | Personer oprettes altid som døde. Kortet har kun valget »afdød« | Spærrer de 6, der kan leve, og enhver, projektejeren svarer »lever« eller »ved ikke« til | `red_apply_reimport_person_from_persona` (`levende=false`), `build_import_manifest.py:547` | Udvidelse af writer, kort og publicering |
| 3 | Samme regel for ægtefæller | Ægtefæller, der kan leve, kan ikke oprettes. Bogens boligangivelse viser, at flere levede ca. 1948 | `schema.sql:34376` | Som 2 |
| 4 | Dødsreglen afviser ethvert årstal efter 1906, også når bogen har dødsdatoen | Op til 35 af 88 poster skal have kort eller en ny regel (målt på hele posten; serveren ser kun personens egne fakta, så tallet er et loft) | `private.person_from_persona_grundlag` (`regel_opfyldt`) | Regel: kendt dødsdato er nok, og eget fødselsår er nok |
| 5 | Modeludtræk udelukker poster med årstal efter 1906 | Op til 32 poster får intet faktaudtræk | `eligibility_reasons_v2` | Profilvalg med begrundelse |
| 6 | Udtrækket kører kun gennem Codex (OpenAI). Beslutningen tillader kun Claude | Spærrer faktaudtræk af alle poster | `evidence_runner.py` (`build_argv`, `POLICY_EDITION`) | Projektejerens valg, evt. ny runner |
| 7 | Børnehenvisningen læses kun på formen »N børn: … slægtled, nr. a-b« | Ingen forældreled findes ad 7b's vej, selv om bogen angiver dem alle | `private.relation_child_ref`, `foraeldre_par.py` | Ny form som regel; `segment_flok.py` har den |
| 8 | Stamtavlens segmenter kræver entydige numre pr. linje | Numre gentages i hver flok | `segmenter_stamtavle_generel` | Løst tørt; skal kobles til S1 |
| 9 | To placeringer med samme trykte nummer i samme flok slår bogens koordinater fra for **hele** kilden | Den ene dublet rammer alle 88 poster | »Kildegate«, `schema.sql:3317-3324` | Redaktionelt nummer (fx 4a/4b) før placering |
| 10 | Kildeteksten er sammensat af tre læsninger og et menneskes afgørelser, ikke et tekstudtræk af PDF'en | Ny slags kildetekst; markeringer skal fjernes uden at flytte tegnpositionerne | `verificeret-samlet.txt`, writer-profilens `rendition_kind` | Profil + lille omformer |

Databasen kan allerede rumme adressen (linje, slægtled, flok, nr.): placeringens nøgle har `kuld_label`, og et eneste barn
uden nummer er tilladt. Der kræves altså ikke nye tabeller til stamrækken.

To afdøde personer med slægtsnavnet findes i prod i forvejen (optalt på visningsnavn). De skal gennem kandidatkortene og
må ikke oprettes igen.

## Hvad der skal afgøres

1. De 22 poster, det dublerede nummer og indledningens ældre slægtsfølge: `work_1948_bardenfleth/personliste.html`.
2. Hvem der må udtrække fakta (mangel 6). Uden et valg kan kun Claude bruges.
3. Hvordan mulige nulevende håndteres i importen (mangel 2-3), før importen specificeres.

## Rækkefølge

Mangel 1-5 og 7 rører database og kæde og venter, til 7b's første import er kørt. De bør samles i én spec: ny udgave
og personer uden kendt død. Mangel 8 og 10 kan forberedes uden database.
