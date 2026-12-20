# GitPulse 1.10.3

Dansk menulinjeapp til macOS 13+ på Intel og Apple Silicon.

![GitPulse med runnerstatus og fremdrift for åbne PR’er](docs/overview.png)

*Mac-visning med eksempeldata. Vinduet er 490 × 545 pt på alle faner.*

- **Oversigt** viser åbne PR’er med antal afsluttede checks ud af det samlede antal. Klik på et kort for at se aktive tests og fejl. Afsluttede tests og køen kan foldes ud. Vælg flere repos i Oversigt eller under tandhjulet. Vælg **Følg valgt repo** for at vende tilbage til ét. Menulinjens farve følger de viste PR’er.
- **Runners** viser navne for hvert valgt repo med egne runners. Hvert repo har sit eget kort med ét lys pr. runner og antal online. To kort kan stå ved siden af hinanden. Hold musen over lyset for at se navnet, eller klik for at åbne hele listen.
- **Pulls** og **Actions** viser de seneste ti fletninger og kørsler for repoet øverst. GitPulse husker valgene pr. konto. Kørsler med status `skipped` tæller ikke med.
- **Indstillinger** har fanerne Oversigt, Konto og Opdateringer. Her vælger du skrivebeskyttelse og opdatering hver 1, 5, 10, 30, 60 eller 120 sekunder. Ved flere samtidige forespørgsler kan intervallet blive længere. Anslået resttid bygger på mindst tre vellykkede kørsler af samme test i repoets ti senest flettede PR’er. Ellers vises forløbet tid, hvis starttiden kendes.

![Actions med jobstatus](docs/actions.png)

![GitPulse-indstillinger](docs/settings.png)

## Installation

Fra 1.10.2 kan du vælge **Opdater** til 1.10.3. Ved ny installation hentes [installationspakken](https://github.com/direhawks/gitpulse/releases/latest). Pak den ud i Programmer. Appen er ikke notariseret af Apple.

Derefter læser GitPulse `VERSION` fra `main`. Ved **Opdater** hentes kun programfiler fra det udgivne tag. GitPulse kontrollerer udgivelsens GitHub Actions-job og SHA-256, bygger på din Mac, tester og genstarter. Installér om nødvendigt Apples Command Line Tools én gang med `xcode-select --install`. Ved fejl i byg eller kontrol beholdes den nuværende app. Hvis udgivelsesjobbet er udløbet, kan du bygge manuelt fra tagget. macOS kan bede om adgang til Nøglering efter et skift.

Fra 1.10.1 bruger GitPulse samme post direkte i Nøglering. Ved fejl -25308 beder GitPulse selv om adgang. Hvis Nøglering er låst, kan du låse den op og prøve igen. Ved næste login beder GitPulse om `offline_access` til automatisk fornyelse. Se status under **Indstillinger → Konto**. Ved en kortvarig afvisning uden fornyelsesnøgle kontrolleres login igen efter mindst 30 sekunder. Ved tilbagekaldt adgang kan du vælge **Forbind igen**. De to seneste opdateringspakker bevares sammen med hele versionshistorikken.

Opret en [OAuth-app](https://github.com/settings/applications/new) med repoets URL som hjemmeside og callback. Aktivér **Enable Device Flow**. Indsæt kun Client ID i GitPulse. OAuth-tilladelsen `repo` giver læse- og skriveadgang, også til private repos. Tokenet gemmes i Nøglering. Skrivebeskyttelse gælder lokalt i appen.

## Udvikling

Kør `bash build.sh` på en Mac med Apples udviklerværktøjer. Appen bygges i `out/GitPulse.app`. Tilføj `PREVIEW=1` for lokale skærmbilleder.

PR’er testes på Linux. 1.10.3 er sidste overgangsudgivelse med ét macOS-job og en ZIP. Senere udgivelser kontrollerer det testede kildetræ på Linux og opretter et tag og versionsnoter uden nye apppakker.
