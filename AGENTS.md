# GitPulse

- Vent på ejerens GO før udgivelse. Brug build/gitpulse-X.Y, angiv versionsnummer i PR-titlen, og åbn PR før test.
- Opdatér VERSION (én linje med afsluttende linjeskift), README og versionsreferencer. Hold README kort. Ved visuelle ændringer køres PREVIEW=1 bash build.sh lokalt på Mac. Opdatér docs/overview.png med eksempeldata. Hold testdata og skærmbilleder ude af appen.
- Kun nødvendige regressionstests. Kør pr.yml på Linux uden ZIP og uden byggefiler på GitHub. Vent på grønt job på sidste commit, også efter dokumentationsændringer. Hold main uændret og identisk træ mellem PR og merge. Flet med forventet head-SHA som merge-commit med titlen `Release GitPulse X.Y [publish] (#N)` efter GO. Ingen squash.
- Kun 1.10.3 må bruge ét macOS-job ved udgivelse og én sidste ZIP til ældre klienter. Bevar de to seneste installationspakker og historikken. Ved senere versioner bruges kun Linux, kildefiler og versionsnoter. Opret ingen nye ZIP-filer. 1.10.3 forbliver seneste installationsrelease.
- Bevar mac.yml, letvægtstag til merge-commit, kildekontrol og jobnavnet GitPulse vX.Y sha256:<digest>. GitPulse kontrollerer disse ved lokal opdatering. Hold .github/source-digest.py og Updates.swift ens. Undgå adgangsnøgler i kommandoer og underprocesser.
