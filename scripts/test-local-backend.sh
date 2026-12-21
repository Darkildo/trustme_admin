#!/usr/bin/env bash
# Run against the local node and agent, keeping the release lockfile intact.
set -euo pipefail
cd "$(dirname "$0")/.."
backend=$(cd "${1:?Pass the trustme_backend checkout directory}" && pwd -P)
test -s web/dist/index.html || { echo "Build web/dist first" >&2; exit 1; }
work=$(mktemp -d "${TMPDIR:-/tmp}/trustme-admin.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$PWD/target}"
git ls-files -z --cached --others --exclude-standard -- Cargo.toml Cargo.lock migrations src tests |
  tar --null -T - -cf - | tar -xf - -C "$work"
mkdir "$work/web"
cp -R web/dist "$work/web/"
cd "$work"
python3 - "$backend" <<'PY'
import json, pathlib, re, sys
root = pathlib.Path(sys.argv[1])
manifest = pathlib.Path("Cargo.toml")
source = manifest.read_text()
for name, path in [('trust_message_tcp', root), ('tmnode', root/'tmnode')]:
    local = name + " = { path = " + json.dumps(str(path), ensure_ascii=False) + " }"
    source, count = re.subn(r"^" + name + r" = .*?$", lambda _: local, source, flags=re.M)
    if count != 1:
        raise SystemExit(f"Expected one dependency for {name}")
manifest.write_text(source)
PY
cargo metadata --filter-platform "$(rustc -vV | sed -n 's/^host: //p')" --offline --format-version 1 >metadata.json
python3 - "$backend" <<'PY'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
packages = json.loads(pathlib.Path("metadata.json").read_text())["packages"]
for name, path in [('trust_message_tcp', root), ('tmnode', root/'tmnode')]:
    actual = [p['manifest_path'] for p in packages if p['name'] == name]
    if actual != [str(path/'Cargo.toml')]:
        raise SystemExit(f'Expected local {name}, resolved {actual}')
PY
cargo test --offline --locked --all-targets
