# GitPulse

- Vent på ejerens GO før udgivelse. Brug build/gitpulse-X.Y, angiv versionsnummer i PR-titlen, og åbn PR før test.
- Opdatér VERSION (én linje med afsluttende linjeskift), README og versionsreferencer. Hold README kort. Ved visuelle ændringer køres PREVIEW=1 bash build.sh lokalt på Mac. Opdatér docs/overview.png med eksempeldata. Hold testdata og skærmbilleder ude af appen.
- Kun nødvendige regressionstests. Kør pr.yml på Linux og desuden på GitHub-hostet macOS, når repoet er offentligt. Brug kun fiktive testdata og ingen private runners. Vent på grønt job på sidste commit, også efter dokumentationsændringer. Hold main uændret og identisk træ mellem PR og merge. Flet med forventet head-SHA som merge-commit med titlen `Release GitPulse X.Y [publish] (#N)` efter GO. Ingen squash.
- Bevar de to seneste installationspakker og historikken. Fra 1.10.7 bygges universelle ZIP-filer på GitHub-hostet macOS. Verificér ZIP før oprydning.
- Bevar mac.yml, letvægtstag til merge-commit, kildekontrol og jobnavnet GitPulse vX.Y sha256:<digest>. GitPulse kontrollerer disse ved lokal opdatering. Hold .github/source-digest.py og Updates.swift ens. Undgå adgangsnøgler i kommandoer og underprocesser.

- Medtag altid et aktuelt skærmbillede fra macOS i README. Ved hver udgivelse skal docs/overview.png regenereres med PREVIEW=1 bash build.sh og fiktive data inden fletning. Dokumentationsændringer alene kræver ingen ny appversion.
