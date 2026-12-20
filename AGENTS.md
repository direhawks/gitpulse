# GitPulse

- Angiv versionsnummeret i PR-titlen ved versionsændringer.
- Hold README kort og ajour. Ved visuelle ændringer køres PREVIEW=1 bash build.sh på macOS, og docs/overview.png opdateres med eksempeldata.
- Tilføj kun relevante regressionstests for den ændrede adfærd. Hold testdata og skærmbilleder ude af appen.
- Vent på ejerens GO før udgivelse. Udgiv ZIP til opdateringsfunktionen, kontrollér den downloadede fil, og ryd op efter bygget.
- Brug build/gitpulse-X.Y og åbn PR før test. Vent på alle tre grønne jobs i pr.yml på sidste commit, også efter dokumentationsændringer. Kontrollér uændret main og flet med forventet head-SHA som merge-commit med titlen `Release GitPulse X.Y [publish] (#N)` efter GO. Ingen squash.
- Ved versionsskift opdateres også mac.yml. Release skal hente PR'ens testede pakke og stoppe ved manglende checks, ændret kildetræ eller forkert checksum.
