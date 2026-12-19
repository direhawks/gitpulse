# GitPulse 1.2

Dansk menulinjeapp til macOS 13 eller nyere på Apple Silicon og Intel.

## Installation og login

1. Afslut den gamle version. Åbn GitPulse-1.2.dmg, træk GitPulse til Programmer, og start appen derfra. Find pulssymbolet i menulinjen. Testversionen er ad hoc-signeret og har ingen Apple-notarisering. Kontrollér filens oprindelse og SHA-256 før installation. Se [Apples vejledning](https://support.apple.com/da-dk/102445).
2. Opret én [GitHub OAuth-app](https://github.com/settings/applications/new) med navnet GitPulse. Brug https://github.com/direhawks/gitpulse som hjemmeside og callback. Aktivér **Enable Device Flow**. Du skal kun bruge det offentlige **Client ID**.
3. Indsæt Client ID i GitPulse og vælg **Log ind med GitHub**. Indtast kun den viste kode på https://github.com/login/device og godkend den rigtige konto. Åbn menulinjeikonet igen for at se koden, hvis vinduet lukker.
4. Vælg et repository øverst. Appen husker sidste valg for hver konto og henter data hvert 5.–10. sekund for PR’er. Opdateringsknappen genindlæser også listen over repos.

OAuth-tilladelsen `repo` omfatter læse- og skriveadgang til tilgængelige repos, inklusive private. Repositoryvælgeren bestemmer visningen og begrænser ikke tokenets adgang. Visning af egne runners kræver administratoradgang. Det offentlige Client ID, skrivebeskyttelse og seneste repo gemmes i brugerindstillinger. Tokenet opbevares i macOS Nøglering. Log ud under tandhjulet for at fjerne det fra denne Mac. [Tilbagekald adgang på GitHub](https://github.com/settings/applications) ved behov.

## Brug

- Oversigt viser åbne pull requests. Klik på en PR for at se checks, konflikter og kodehenvisninger. Merge kræver en klar PR og en bekræftelse knyttet til den viste commit. Den kompakte runnerbjælke kan foldes ud og skjules ved en tom liste. Fejl ved adgang til runners vises under tandhjulet.
- Menulinjens symbol følger kun åbne PR’er. Rød angiver fejl eller konflikt, gul betyder igangværende checks, og grøn betyder klar til merge. Symbolet er neutralt uden disse tilstande.
- Pulls viser de seneste ti fletninger efter fletningstid. Op til 50 checks vises for hver PR.
- Actions viser de ti seneste kørsler uanset status. Fold en kørsel ud for at se jobs og artefakter. Klik på et job for at se trin og loglink. Genkørsel, annullering og manuel start kræver bekræftelse. Start ny bruger den viste gren og kræver et workflow med workflow_dispatch uden obligatoriske input.
- Skrivebeskyttelse skjuler ændringsknapper og blokerer handlingerne lokalt. Det ændrer ikke OAuth-tilladelsen.

## Opdatering

Version 1.1 kræver manuel udskiftning. Fra 1.2 søger GitPulse efter nye stabile udgivelser i direhawks/gitpulse ved login og hvert kvarter. Ved en ny ZIP vises en rød knap nederst. Brug tandhjulet til at søge manuelt. Kontoen skal have adgang til det private repo.

GitPulse kontrollerer ZIP-filens størrelse og GitHubs SHA-256, appens id, version og lokale kodesignatur. Dette forudsætter tillid til repoet og udgivelsesprocessen. Appen er ad hoc-signeret uden Apple-notarisering. Sørg for at have skriveadgang til installationsmappen. En ny version kan få Nøglering til at bede om adgang igen.

## Byg og test

Kør `bash build.sh` på en Mac med Xcode. Bygget tester datamodeller, login, PR-status, versionsvalg og kontrolsum. Det bygger en universel Mac-app og prøver at erstatte en midlertidig app med ZIP-filen samt starte den i testtilstand. Ingen handlinger udføres på brugerens PR’er eller workflows.
