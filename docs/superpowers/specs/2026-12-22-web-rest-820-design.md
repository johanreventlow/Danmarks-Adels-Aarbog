# Web: tilbage-knappen, stedliste, overskrifter og ærlige beskeder (#820, sidste del)

Fund: R38-12 og R38-14 (web), R38-16, R38-18, R38-28, R38-29. Filerne var optaget af #622, indtil #825 blev merget.

## Hvad læseren får

- **Tilbage (R38-16):** Tilbage og Frem lander dér, hvor man var, også i en foldet ud søgeliste. En ny side begynder øverst, og
  fokus flytter til indholdet. Page Down virker uden et klik først. Første Tab-stop er »Spring til indhold«.
- **Steder i udsnittet (R38-28):** under slægtens kort står kortets steder som liste, de største først, 20 ad gangen. Hvert sted
  foldes ud til links. Listen følger udsnittet og filtrene og virker også uden kort.
- **Overskrifter (R38-29, R38-18):** sidetitlen er en rigtig overskrift, hver side har ét hovedområde, og titlen på Besiddelser
  holder sammen på små skærme.
- **Kunne ikke hentes (R38-12):** »Om slægten« og våbensiden siger det og har »Prøv igen«. Antallet af besiddelser udelades, når
  de ikke kunne hentes, i stedet for »0«.
- **Langsomt net (R38-14):** efter 10 sekunder »Det tager længere end normalt.« med »Prøv igen«.

## Valg

- Placeringen huskes pr. historikindgang i hukommelsen (`useRulleplads`), ikke i routeren, som også bærer redaktionens vagt mod
  tab af ugemt tekst. En genindlæsning begynder øverst.
- Indholdet kan lande efter skiftet. Placeringen prøves derfor i op til 3 sekunder og slippes, så snart læseren selv ruller,
  trykker eller skriver.
- Fokus går til hovedområdet, ikke til overskriften: den kan mangle, mens siden henter.
- »Prøv igen« ved langsomt net starter et forsøg ved siden af det første; det første svar vinder. Svar fra før et loginskift
  kasseres som før.
- Besiddelsens historik og billeder udelades fortsat stille ved fejl: siden påstår ikke, at der ingen er.

## mobil:

Mobilen har allerede stedlisten; dens udsnitsfunktion er flyttet til `@daa/core` uden ændret adfærd. Resten er web's egne fund.
