# Bardenfleth (DAA 1948): forundersøgelse før næste import

Målt 2026-12-22 mod `origin/main` a71f5b4a. Ingen databaseændring. Beslutning: `docs/decisions.md` 2026-12-22.
Bogtekst, navne og personlisten ligger kun lokalt i `work_1948_bardenfleth/`.

## Kort fortalt

- Hele stamrækken er delt op: **88 poster** i to linjer (A 20, B 68), 0 ulæste linjer. Alle 22 børneflokke har præcis én
  forælder efter bogens egen henvisning.
- **88 poster er 87 personer.** Stamfaderen i linje B (`B.1.-.U`) er efter bogens indledning samme mand som `A.2.-.4`.
  Det er det eneste led mellem de to linjer; oprettes han to gange, finder slægtskabssøgningen ikke forbindelsen.
- **66 poster har et dødskors i bogen.** To mere (`A.2.-.3`, `A.3.I.7`) har døden beskrevet med ord. Af de sidste 20 er 10
  født senest 1906, 4 har intet årstal om personen selv, og **6 er født senere og kan leve i dag**.
- **I alt skal 94 slægtsmedlemmer med:** de 87 og de 7 led i indledningens ældre slægtsfølge. Bogen knytter den ældre
  følge til linje A's stamfader, så hele slægten hænger sammen. Ægtefæller kommer oveni.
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
| Linjer, der ligner en ny post, men er løbende tekst (læst igennem af Claude og låst i facit) | 7 |

Indledningen (s. 6) har desuden en ældre slægtsfølge på 7 led uden numre. Den er delt op i `poster-indledning.json` (lokalt) og
skal med som personer. Andre middelalderlige navne i indledningen (s. 4) står uden slægtskab og bliver i teksten.

## Mangelliste til importvejen

»Spærrer« betyder, at importen ikke kan gennemføres for alle poster uden en ændring.

| # | Mangel | Følge for Bardenfleth | Bevis | Art |
|---|---|---|---|---|
| 1 | Kæden opretter ikke selv en kilde; writerne kræver, at `source` og profil findes. Redaktionens `red_opret_kilde` kan oprette rækken, men uden `import_key` og uden for importens skriveliste, så fortrydelsen af importen fjerner den ikke | Intet kan begynde, før DAA 1948 findes som kilde | `write_structure_create`, `ensure_reimport_source_evidence`, `red_opret_kilde` | Afgørelse: kilden oprettes før importen som en varig række, eller som et trin i kæden |
| 2 | Personer oprettes altid som døde. Kortet har kun valget »afdød« | Spærrer de 6, der kan leve; alle er besvaret »ved ikke«, så de skal oprettes som levende | `red_apply_reimport_person_from_persona` (`levende=false`), `build_import_manifest.py:547` | Udvidelse af writer, kort og publicering |
| 3 | Samme regel for ægtefæller | Ægtefæller, der kan leve, kan ikke oprettes. Bogens boligangivelse viser, at flere levede ca. 1948 | `schema.sql:34376` | Som 2 |
| 4 | Dødsreglen afviser ethvert årstal efter 1906, også når bogen har dødsdatoen, og kræver mindst ét eget årstal eller et dødsfaktum | Op til 37 af 88 poster skal have kort eller en ny regel (32 har et årstal efter 1906, 5 har intet eget; målt på hele posten, og serveren ser kun personens egne fakta) | `private.person_from_persona_grundlag` (`regel_opfyldt`), `private.persona_aar_og_faktum` | Regel: kendt dødsdato er nok, og eget fødselsår er nok |
| 5 | Der findes ingen politik for modeludtræk af 1948-udgaven. Politikkerne gælder kun 2018-20 og 1939, og eksporten godtager kun 2018-20's kildetekst | Ingen af de 88 poster kan sendes til udtræk. Med 2018-20's årstalsregel ville op til 32 poster stadig falde fra | `POLICY_EDITION`, `LEDGER_POLICY_EDITION_MISMATCH`, `import_rendition_key_v2` | Ny politik i Python og R, uanset hvem der udtrækker |
| 6 | Udtrækket kører kun gennem Codex (OpenAI). Beslutningen tillader kun Claude | Spærrer faktaudtræk af alle poster | `evidence_runner.py` (`build_argv`) | Projektejerens valg, evt. ny runner |
| 7 | Børnehenvisningen læses kun på formen »N børn: … slægtled, nr. a-b«. Navnesporet antager desuden, at et barn har et højere nummer end forælderen | Bogens egne henvisninger bruges ikke, og navnesporet kan give et **forkert** forældreled med konfidens »sikker«, når numrene starter forfra | `private.relation_child_ref`, `foraeldre_par.py` (`_kandidater`) | Ny form som regel; navnesporet slås fra eller bindes til flokken. `segment_flok.py` har de rigtige led |
| 8 | Stamtavlens segmenter kræver entydige numre pr. linje | Numre gentages i hver flok | `segmenter_stamtavle_generel` | Løst tørt; skal kobles til S1 |
| 9 | To placeringer med samme trykte nummer i samme flok slår bogens koordinater fra for **hele** kilden | Den ene dublet rammer alle 88 poster | »Kildegate«, `schema.sql:3317-3324` | Afgjort: 4a/4b. Det trykte »4« skal bevares som kildens ordlyd |
| 10 | Den verificerede tekst har markeringer og sidemærker, som kæden ikke kender. Teksttypen `ocr_text` findes allerede (1939) | Markeringerne skal fjernes, og hver tegnposition skal kunne føres tilbage til den verificerede tekst | `verificeret-samlet.txt`, `rendition_kind` | Lille omformer med positionstabel |
| 11 | Én person kan stå som to poster i samme udgave (`B.1.-.U` og `A.2.-.4`), og `B.1.-.U` nævner et par, ikke én person | To personer og ingen forbindelse mellem linje A og B | Indledningen s. 5; `krydshenvisninger` i segmenteringens rapport | Begge poster skal bindes til samme person, eller to personer forbindes med `samme_som`; kvinden er en ægtefælle/partner, og vielsen er sandsynlig (afgjort). Bogen slutter sig til identiteten (»maa være«), så leddets konfidens afgøres i specen, sammen med kandidatkort og persona-binding |
| 12 | Personer uden plads i stamrækken (`uden_koordinat`) får hverken linje eller narrativ, og forældreled kræver en placering | De 7 i den ældre følge kan oprettes, men uden bogens tekst, indbyrdes led og led til linje A | `red_apply_reimport_person_from_persona`, `foraeldre_par.py` (`foraelder_uden_placering`) | Egen linje for den ældre følge, eller udvidelse af vejen |

Databasen kan allerede rumme adressen (linje, slægtled, flok, nr.): placeringens nøgle har `kuld_label`, og et eneste barn
uden nummer er tilladt. Der kræves altså ikke nye tabeller til stamrækken.

To afdøde personer med slægtsnavnet findes i prod i forvejen (optalt på visningsnavn). De skal gennem kandidatkortene og
må ikke oprettes igen.

## Hvad der skal afgøres

1. ~~Personlisten~~: besvaret 2026-12-22 og ført ind i `docs/decisions.md`. De 16 uden dødskors står uden indvending; 7b's
   regel godtager dem ikke endnu (mangel 4). Ægtefæller er ikke med (mangel 3).
2. **Åbent:** hvem der må udtrække fakta (mangel 6). Uden et valg kan kun Claude bruges.
3. **Åbent:** ægtefæller, der kan leve (mangel 3). De er ikke gennemgået enkeltvis.

## Rækkefølge

Mangel 1-5, 7, 11 og 12 rører database og kæde og venter, til 7b's første import er kørt. De bør samles i én spec: ny udgave
og personer uden kendt død. Mangel 8 og 10 kan forberedes uden database.
