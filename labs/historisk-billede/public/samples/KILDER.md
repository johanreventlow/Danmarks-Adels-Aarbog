# Testbilleder — kilder og licenser

Originalerne i denne mappe ændres aldrig af laboratoriet. Al behandling sker i browseren på kopier
i hukommelsen.

## Medfølgende (i git)

| Fil | Kategori | Motiv | Ophav | Licens | Kilde |
|---|---|---|---|---|---|
| `reventlow.png` | Moderne digitalt våben | Slægtens grundvåben (256 × 256) | Tegnet til projektet 2026 | Projektets eget (samme fil som `web/public/vaaben/reventlow.png`) | Projektets repo |
| `reventlow-sepia.png` | AI-reference | AI-genereret gravering af grundvåbnet (256 × 256) | AI-billedbehandling, 2026 | Projektets eget (samme fil som `web/public/vaaben/reventlow-sepia.png`) | Projektets repo |
| `commons/sivert-reventlow-coa.jpg` | Historisk malet våben | Siwert von Reventlows våben, 1557 | Ukendt (Sivert Reventlow?) | Public domain | [Commons](https://commons.wikimedia.org/wiki/File:Sivert_Reventlow_COA.jpg) |
| `commons/reventlow-christian-ditlev-av-christian-albrecht-jensen.jpg` | Malet portræt | C. D. Reventlow, tidligt 1800-tal | Christian Albrecht Jensen | Public domain | [Commons](https://commons.wikimedia.org/wiki/File:Reventlow,_Christian_Ditlev_(av_Christian_Albrecht_Jensen).jpg) |
| `commons/count-e-von-reventlow-lccn2014704604.jpg` | Historisk fotoportræt | »Count E. von Reventlow«, 1917 | Bain News Service | Public domain (Library of Congress, ingen kendte restriktioner) | [Commons](https://commons.wikimedia.org/wiki/File:Count_E._Von_Reventlow_LCCN2014704604.tif) |
| `commons/pederstrup-reventlow-museet.jpg` | Fotografi af herregård | Pederstrup (Reventlow-Museet), 2011 | Hubertus | **CC BY-SA 3.0** — kreditering påkrævet; afledte værker (fx eksporterede PNG'er) under samme licens | [Commons](https://commons.wikimedia.org/wiki/File:Pederstrup_-_Reventlow_Museet.jpg) |
| `commons/gerhard-ludvig-lahde-johan-ludvig-reventlow-kks12245-statens.jpg` | Original kobberstiksgravering | Johan Ludvig Reventlow, kobberstik | Gerhard Ludvig Lahde (SMK KKS12245) | Public domain | [Commons](https://commons.wikimedia.org/wiki/File:Gerhard_Ludvig_Lahde,_Johan_Ludvig_Reventlow,_,_KKS12245,_Statens_Museum_for_Kunst.jpg) |
| `syntetisk-tinkturer.svg` | Syntetisk | De syv tinkturer + usikre farver, til metode F | Lavet til laboratoriet | Ingen ophavsret | — |

Commons-filerne er hentet som 1024/1280 px brede udgaver gennem Commons' API (licens aflæst i filens
metadata 6/12-2026).

## Web-appens egne billeder (IKKE i git)

`scripts/hent-webapp-billeder.mjs` henter et kurateret udvalg af web-appens billeder til
`public/samples/webapp/` (gitignoreret): to moderne våben (lensgrevelig og grevelig linje), fem
historiske våben (bl.a. stolegavl 1581 og glasmosaik 1699), malede portrætter, Lahdes kobberstik i
fuld opløsning, fotoportrætter, tre godser, en medalje og et segl. Scriptet bruger den **offentlige**
anon-nøgle, så kun billeder, som en anonym besøgende kan se, kan hentes; alle afbildede personer er
døde. Rettighederne er for de fleste `ukendt` (bogens billeder), og derfor ligger de ikke i repoet.
Laboratoriet viser dem automatisk, når mappen findes.

## Lokale testbilleder (IKKE i git)

`public/samples/lokal/` (gitignoreret) rummer projektejerens egne tegninger, som de er kopieret ind
manuelt, med et håndskrevet `manifest.json` i samme format som web-app-mappen: tre skjolde i
1126 × 1397 px (rødt felt med trinsnit, skråt murforbandt, rødt diamantgitter). Andre billeder kan
lægges samme sted, eller uploades direkte i laboratoriet (uploads bliver i browseren).
