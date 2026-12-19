# GitPulse 1.1

Dansk menulinjeapp til macOS 13 eller nyere på Apple Silicon og Intel.

## Installation og login

1. Åbn GitPulse-1.1.dmg, træk GitPulse til Programmer, og start appen derfra. Find pulssymbolet i menulinjen. Testversionen er ad hoc-signeret og har ingen Apple-notarisering. Kontrollér filens oprindelse og SHA-256 før installation. Se [Apples vejledning](https://support.apple.com/da-dk/102445).
2. Opret én [GitHub OAuth-app](https://github.com/settings/applications/new) med navnet GitPulse. Brug https://github.com/direhawks/gitpulse som hjemmeside og callback. Aktivér **Enable Device Flow**. Du skal kun bruge det offentlige **Client ID**.
3. Indsæt Client ID i GitPulse og vælg **Log ind med GitHub**. Indtast kun den viste kode på https://github.com/login/device og godkend den rigtige konto. Åbn menulinjeikonet igen for at se koden, hvis vinduet lukker.
4. Vælg et repository øverst. Appen husker sidste valg for hver konto og henter data hvert 20. sekund. Opdateringsknappen genindlæser også listen over repos.

OAuth-tilladelsen `repo` omfatter læse- og skriveadgang til tilgængelige repos, inklusive private. Repositoryvælgeren bestemmer visningen og begrænser ikke tokenets adgang. Visning af egne runners kræver administratoradgang. Kun det offentlige Client ID og seneste repo gemmes i brugerindstillinger. Tokenet opbevares i macOS Nøglering. Log ud under tandhjulet for at fjerne det fra denne Mac. [Tilbagekald adgang på GitHub](https://github.com/settings/applications) ved behov.

## Brug

- Oversigt skjuler runnerfeltet ved en tom liste. Problemer med adgang vises særskilt.
- Pulls viser op til 50 åbne PR’er. Fletning kræver bekræftelse og matcher den viste commit. GitHubs brancheregler og dine rettigheder gælder.
- Actions viser op til 20 kørsler. Genkørsel kræver bekræftelse. Klik på en række for at se detaljer på GitHub.
- Performance viser jobtider for op til 100 jobs pr. kørsel fra de seneste seks kørsler. Historik viser fletninger blandt de seneste 20 lukkede PR’er og afsluttede workflows.

## Byg og test

Kør `bash build.sh` på en Mac med Xcode. Bygget tester datamodeller, bygger en universel app, kontrollerer signaturen og starter programmet i testtilstand før og efter montering af diskbilledet. Testene bruger ingen GitHub-konto. Kør en manuel test af login, genstart, repositories med og uden runners samt logout på en Mac. Brug et særskilt testrepo til handlinger, der ændrer data.
