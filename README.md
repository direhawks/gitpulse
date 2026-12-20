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

Brug den røde **Opdater**-knap fra version 1.2. Ved ny installation kan du [hente ZIP-filen](https://github.com/direhawks/gitpulse/releases/latest), pakke den ud og flytte GitPulse til Programmer. Fra 1.9 skal du først installere [1.10](https://github.com/direhawks/gitpulse/releases/tag/v1.10). 1.10 er sidste version med det gamle certifikat. Herefter kontrollerer GitPulse ZIP-filen mod udgivelsens tag, en godkendt kørsel af mac.yml på main og GitHubs SHA-256. Hvis kørslen er udløbet, kræves manuel installation. Appen er ikke notariseret af Apple. Du kan blive bedt om at godkende Nøglering igen ved overgangen.

Fra 1.10.1 bruger GitPulse samme post direkte i Nøglering. Ved fejl -25308 beder GitPulse selv om adgang. Hvis Nøglering er låst, kan du låse den op og prøve igen. Ved næste login beder GitPulse om `offline_access` til automatisk fornyelse. Se status under **Indstillinger → Konto**. Ved en kortvarig afvisning uden fornyelsesnøgle kontrolleres login igen efter mindst 30 sekunder. Ved tilbagekaldt adgang kan du vælge **Forbind igen**. De to seneste opdateringspakker bevares sammen med hele versionshistorikken.

Opret en [OAuth-app](https://github.com/settings/applications/new) med repoets URL som hjemmeside og callback. Aktivér **Enable Device Flow**. Indsæt kun Client ID i GitPulse. OAuth-tilladelsen `repo` giver læse- og skriveadgang, også til private repos. Tokenet gemmes i Nøglering. Skrivebeskyttelse gælder lokalt i appen.

## Udvikling

Kør `bash build.sh` på en Mac med Xcode for at teste og bygge en universel ZIP. Brug `PREVIEW=1 bash build.sh` for også at opdatere skærmbilledet i `docs/overview.png`.

Hver PR til main tester regression og GitHub API, universel ZIP-opdatering og testsignering. Efter merge udgives den testede pakke kun, hvis alle tre checks er grønne og kildefilerne er uændrede.
