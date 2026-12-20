from runpy import run_path

plan = run_path(".github/retain-zips.py")["plan"]
def sample(n, **options):
    release = dict(id=n, tag_name=f"v1.{n}", published_at=f"2026-01-{n:02d}", draft=False,
                   prerelease=False, assets=[dict(id=n, name=f"GitPulse-1.{n}.zip", state="uploaded", size=5)])
    return dict(release, **options)


items = [sample(9), sample(11, draft=True), sample(12, prerelease=True), sample(10), sample(7), sample(6, assets=[])]
items[2]["assets"].append(dict(id=80, name="other.zip", state="uploaded", size=5))
items[4]["assets"].append(dict(id=81, name="GitPulse.dmg", state="uploaded", size=5))
assert [p[3] for p in plan(items, "v1.10")[2:]] == [7]
assert not plan([sample(1)], "v1.1")[2:]
try:
    plan(items, "v1.9")
except RuntimeError:
    pass
else:
    raise AssertionError("Refuse to prune on stale publication")
