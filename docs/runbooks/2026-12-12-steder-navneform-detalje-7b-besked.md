# Til 7b-sessionen »DAA - import Walstorp og Muggele«

Redaktøren kan rette eller fjerne en navneforms detalje. Begge valg sætter `place_navneform.detalje_redaktion` til
`true`, også når detaljen bliver `NULL`. Det valg skal holde ved senere import.

S9-acceptkravet fra designet lyder ordret:

> Importen (7b's S9, genimport) må aldrig skrive `detalje` eller `detalje_redaktion` på en markeret række, aldrig
> indsætte en række med markøren sat, aldrig slette en markeret række og aldrig udføre en `false → true`-overgang
> (heller ikke samtidig med en rettelse eller fjernelse af detaljen). Det er et acceptkrav for S9 og genimporten;
> besked sendes til 7b-sessionen (S9 er ikke bygget endnu).

S9 skal håndhæve kravet i sin egen skrivevej og teste både en markeret tekst og en markeret fjernelse. Triggeren
kontrollerer detaljens indhold. Tabelklassen er fortsat `slettes`, og markøren indgår i efterhashen som rækkedata.

[Design for redaktørens navneformsdetalje](../superpowers/specs/2026-12-12-steder-navneform-detalje-design.md)
