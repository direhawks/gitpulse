"""Verify repository policy without installing or running project dependencies."""
from pathlib import Path
import re, subprocess, yaml
for name in ('SECURITY.md', '.github/dependabot.yml', '.github/workflows/codeql.yml'):
    if not Path(name).read_text().strip():
        raise SystemExit('Missing security file: ' + name)
for path in Path('.github/workflows').glob('*.y*ml'):
    workflow = yaml.safe_load(path.read_text())
    if workflow.get('permissions') in (None, 'write-all') or 'pull_request_target' in (workflow.get(True) or {}):
        raise SystemExit(f'Check permissions and triggers in {path}')
    for job in workflow['jobs'].values():
        if job.get('permissions', workflow['permissions']) == 'write-all':
            raise SystemExit(f'Excessive permissions in {path}')
        if 'self-hosted' in str(job.get('runs-on', '')).lower():
            raise SystemExit(f'Use a hosted runner in {path}')
        for step in [job, *job.get('steps', [])]:
            action = step.get('uses', './')
            if not action.startswith('./') and not re.fullmatch(r'[^@]+@[a-f0-9]{40}', action):
                raise SystemExit(f'Unpinned action in {path}')
files = subprocess.check_output(['git', 'ls-files', '-z']).decode().split('\0')
for name in files:
    if re.search(r'(?i)(^|/)(node_modules/|__pycache__/|[.]DS_Store$|[.]env(?![.]example$)([.]|$)|secrets[.]ya?ml$)|[.](pem|pfx|p12|key|dmg|pyc)$', name):
        raise SystemExit('Remove private or temporary files')
