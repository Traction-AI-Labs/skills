#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER="$SCRIPT_DIR/gauntlet.sh"
# Create TMP under /tmp (traversable on both Linux and macOS, even when TMPDIR sits under a 0700 parent).
TMP="$(mktemp -d /tmp/gauntlet-export-test.XXXXXX)"
chmod 0750 "$TMP"
trap 'rm -rf "$TMP"' EXIT
unset GROK_HOME
export HOME="$TMP/home"
mkdir -m 0750 -p "$HOME"
mkdir -p "$HOME/.grok"
printf '{}\n' > "$HOME/.grok/auth.json"
export GAUNTLET_ROUND_RECORD="$TMP/rounds.jsonl"
export GAUNTLET_ARCHIVE="$TMP/archive"

mode_of() {
  python3 -c 'import os, stat, sys; print(f"{stat.S_IMODE(os.lstat(sys.argv[1]).st_mode):04o}")' "$1"
}

refute() {
  if "$@"; then
    echo "expected to fail: $*" >&2
    exit 1
  fi
}

# Build a clean fixture git repo with one committed diff across two folders.
mkdir -m 0755 "$TMP/repo"
git init -q -b main "$TMP/repo"
git -C "$TMP/repo" config user.name test
git -C "$TMP/repo" config user.email test@example.invalid
mkdir -m 0755 -p "$TMP/repo/api" "$TMP/repo/ui"
printf 'base-api\n' > "$TMP/repo/api/handler.txt"
printf 'base-ui\n' > "$TMP/repo/ui/view.txt"
printf 'ignored-exports/\n' > "$TMP/repo/.gitignore"
git -C "$TMP/repo" add .
git -C "$TMP/repo" commit -qm base
git -C "$TMP/repo" checkout -qb feature
printf 'changed-api\n' > "$TMP/repo/api/handler.txt"
printf 'changed-ui\n' > "$TMP/repo/ui/view.txt"
git -C "$TMP/repo" commit -qam change

ingest_leg() {
  local run="$1" engine="$2" verdict="${3:-BLOCK}" group="${4:-}" extra_kv="${5:-}"
  local leg="$engine"
  [[ -z "$group" ]] || leg="$engine@$group"
  local prompt="$run/prompts/$leg-native.md"
  local sha digest model findings group_kv=""
  sha="$(sed -n 's/^Scope SHA: //p' "$prompt")"
  digest="$(sed -n 's/^Scope digest: //p' "$prompt")"
  model="$(sed -n 's/^Requested model: //p' "$prompt")"
  [[ -z "$group" ]] || group_kv="\"group\":\"$group\","
  if [[ "$verdict" == BLOCK ]]; then
    findings='[{"severity":"P1","location":"api/handler.txt:1","failure_mode":"missing check","evidence":"line 1","causal_relation":"introduced","verification":"add test"},{"severity":"P1","location":"ui/view.txt:1","failure_mode":"second issue","evidence":"line 1","causal_relation":"introduced","verification":"add test 2"}]'
  else
    findings='[]'
  fi
  local txt="$TMP/native-$leg.txt"
  printf '{"engine":"%s",%s%s"model":"%s","transport":"%s-native","scope_sha":"%s","scope_digest":"%s","verdict":"%s","findings":%s}\n' \
    "$engine" "$group_kv" "$extra_kv" "$model" "$engine" "$sha" "$digest" "$verdict" "$findings" > "$txt"
  local -a args=(--engine "$engine" --text "$txt")
  [[ -z "$group" ]] || args+=(--group "$group")
  GAUNTLET_DIR="$run" bash "$RUNNER" ingest "${args[@]}"
}

# 1. Scratch run: exports ONLY sanitized results/<leg>.json (strips extra fields like synthetic transcript,
# ignores stray files & unrelated symlinks in results/, never copies raw/, scope/, failures/, prompts/, rows.json).
run="$TMP/run-scratch"
GAUNTLET_REPO="$TMP/repo" GAUNTLET_DIR="$run" bash "$RUNNER" prepare --authorize-provider --base main --profile fast --identity export-scratch > /dev/null
ingest_leg "$run" claude BLOCK "" '"transcript":"SECRET_LEAK_MUST_NOT_EXPORT",'
ingest_leg "$run" codex APPROVE

# Confirm synthetic transcript was preserved in raw results/claude.json by ingest (proving strip actually runs).
grep -Fq 'SECRET_LEAK_MUST_NOT_EXPORT' "$run/results/claude.json"

# Plant extra private files in run dir, stray non-leg files and an unrelated symlink in results/.
printf 'secret-transcript-line\n' > "$run/raw/claude-cli.transcript.jsonl"
printf 'private-failure-stderr\n' > "$run/failures/note.txt"
printf 'stray-notes\n' > "$run/results/notes.txt"
printf '{"event":"transcript"}\n' > "$run/results/stream.jsonl"
printf '{"outcome":"all-legs-failed","legs":[]}\n' > "$run/results/gauntlet-failed.json"
printf '{"unrelated":true}\n' > "$run/results/other.json"
ln -s "$run/rows.json" "$run/results/unrelated-link.json"
chmod 600 "$run/raw/claude-cli.transcript.jsonl" "$run/failures/note.txt" "$run/results/notes.txt" "$run/results/stream.jsonl" "$run/results/gauntlet-failed.json" "$run/results/other.json"

lane_root="$TMP/shared-exports"
mkdir -m 0750 "$lane_root"
dest="$lane_root/inputs/fix-lane/r1"
GAUNTLET_DIR="$run" bash "$RUNNER" export-results --dest "$dest" > "$TMP/export1.out"

grep -Fxq "EXPORTED_DIR: $dest" "$TMP/export1.out"
grep -Fxq "EXPORTED: $dest/claude.json" "$TMP/export1.out"
grep -Fxq "EXPORTED: $dest/codex.json" "$TMP/export1.out"
test "$(find "$dest" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" = 2
refute grep -Fq 'SECRET_LEAK_MUST_NOT_EXPORT' "$dest/claude.json"
grep -Fq '"failure_mode": "missing check"' "$dest/claude.json"
grep -Fq '"verdict": "APPROVE"' "$dest/codex.json"
test ! -e "$dest/raw"
test ! -e "$dest/scope"
test ! -e "$dest/failures"
test ! -e "$dest/prompts"
test ! -e "$dest/rows.json"
test ! -e "$dest/notes.txt"
test ! -e "$dest/stream.jsonl"
test ! -e "$dest/gauntlet-failed.json"
test ! -e "$dest/other.json"
test ! -e "$dest/unrelated-link.json"
test -z "$(find "$lane_root/inputs/fix-lane" -name '.export-staging-*' -print -quit)"

# Source run and source results/ remain strictly mode 0700; created dirs are 0750; exported files are 0640.
test "$(mode_of "$run")" = 0700
test "$(mode_of "$run/results")" = 0700
test "$(mode_of "$lane_root/inputs")" = 0750
test "$(mode_of "$lane_root/inputs/fix-lane")" = 0750
test "$(mode_of "$dest")" = 0750
test "$(mode_of "$dest/claude.json")" = 0640
test "$(mode_of "$dest/codex.json")" = 0640

# 2. Dispositions overlay: accepted drop/downgrade is recorded in exported JSON without shifting finding indices.
GAUNTLET_DIR="$run" bash "$RUNNER" dispose --engine claude --finding 1 --action drop --reason 'false positive' --test 'true' > /dev/null
GAUNTLET_DIR="$run" bash "$RUNNER" dispose --engine claude --finding 2 --action downgrade --to P2 --reason 'minor' --test 'true' > /dev/null
dest_disp="$lane_root/inputs/fix-lane/r1-disp"
GAUNTLET_DIR="$run" bash "$RUNNER" export-results --dest "$dest_disp" > /dev/null
python3 - "$dest_disp/claude.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
assert len(data["findings"]) == 2
assert data["findings"][0]["disposition"] == {"action": "drop", "reason": "false positive"}
assert data["findings"][1]["severity"] == "P2"
assert data["findings"][1]["disposition"] == {"action": "downgrade", "to": "P2", "reason": "minor"}
PY

# 3. Setgid inheritance on a shared parent directory (mode 2750).
setgid_root="$TMP/shared-setgid"
mkdir -m 0750 "$setgid_root"
chmod 2750 "$setgid_root"
test "$(mode_of "$setgid_root")" = 2750
setgid_dest="$setgid_root/inputs/lane-a/r1"
GAUNTLET_DIR="$run" bash "$RUNNER" export-results --dest "$setgid_dest" > /dev/null
test "$(mode_of "$setgid_root/inputs")" = 2750
test "$(mode_of "$setgid_dest")" = 2750
test "$(mode_of "$setgid_dest/claude.json")" = 0640

# 4. --reader-group validation (valid current group succeeds; unknown group and non-member group refused).
cur_group="$(id -gn)"
GAUNTLET_DIR="$run" bash "$RUNNER" export-results --dest "$lane_root/inputs/with-group/r1" --reader-group "$cur_group" > /dev/null
test -f "$lane_root/inputs/with-group/r1/claude.json"
refute env GAUNTLET_DIR="$run" bash "$RUNNER" export-results --dest "$lane_root/inputs/bad-group/r1" --reader-group no-such-group-xyz 2> "$TMP/e-badgrp"
grep -Fq 'unknown --reader-group' "$TMP/e-badgrp"
test ! -e "$lane_root/inputs/bad-group"
if [[ "$(id -u)" -ne 0 ]] && getent group root >/dev/null 2>&1 && ! id -Gn | tr ' ' '\n' | grep -Fxq root; then
  refute env GAUNTLET_DIR="$run" bash "$RUNNER" export-results --dest "$lane_root/inputs/root-group/r1" --reader-group root 2> "$TMP/e-nonmem"
  grep -Fq 'not a member of --reader-group' "$TMP/e-nonmem"
  test ! -e "$lane_root/inputs/root-group"
fi

# 5. Idempotent same-round retry succeeds; re-exporting a DIFFERENT round to the same folder is refused (no stale files!).
GAUNTLET_DIR="$run" bash "$RUNNER" export-results --dest "$dest_disp" > "$TMP/retry.out"
grep -Fxq "EXPORTED_DIR: $dest_disp" "$TMP/retry.out"

# 6. Archived run: collect -> clean scratch -> export from archive works read-only without creating locks/.
rm -f "$run/results/notes.txt" "$run/results/stream.jsonl" "$run/results/gauntlet-failed.json" "$run/results/other.json" "$run/results/unrelated-link.json"
GAUNTLET_DIR="$run" bash "$RUNNER" collect > "$TMP/collect.out"
archive="$(sed -n 's/^ARCHIVE: //p' "$TMP/collect.out")"
GAUNTLET_DIR="$run" bash "$RUNNER" clean
test ! -e "$run"
test -f "$archive/.complete"

dest_arch="$lane_root/inputs/from-archive/r1"
GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$dest_arch" > "$TMP/export-arch.out"
grep -Fxq "EXPORTED_DIR: $dest_arch" "$TMP/export-arch.out"
test "$(find "$dest_arch" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" = 2
test "$(mode_of "$archive")" = 0700
test "$(mode_of "$archive/results")" = 0700
test ! -e "$archive/locks"

# 7. Group-split round exports all 4 <engine>@<group>.json files; exporting a 2-leg archive into that 4-leg folder is REFUSED.
run_grp="$TMP/run-groups"
GAUNTLET_REPO="$TMP/repo" GAUNTLET_DIR="$run_grp" bash "$RUNNER" prepare \
  --authorize-provider --base main --profile fast --identity export-groups --group api=api > /dev/null
ingest_leg "$run_grp" claude BLOCK api
ingest_leg "$run_grp" codex APPROVE api
ingest_leg "$run_grp" claude APPROVE rest
ingest_leg "$run_grp" codex BLOCK rest
dest_grp="$lane_root/inputs/group-lane/r1"
GAUNTLET_DIR="$run_grp" bash "$RUNNER" export-results --dest "$dest_grp" > /dev/null
test "$(find "$dest_grp" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" = 4
for f in claude@api.json claude@rest.json codex@api.json codex@rest.json; do
  test -f "$dest_grp/$f"
  test "$(mode_of "$dest_grp/$f")" = 0640
done
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$dest_grp" 2> "$TMP/e-stale"
grep -Fq 'already exists with different contents' "$TMP/e-stale"
test "$(find "$dest_grp" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" = 4

# Group-field mismatch inside a group envelope is refused.
run_badgrp="$TMP/run-badgrp"
cp -R "$run_grp" "$run_badgrp"
chmod 700 "$run_badgrp" "$run_badgrp/results"
python3 - "$run_badgrp/results/claude@api.json" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
d = json.loads(p.read_text()); d["group"] = "rest"
p.write_text(json.dumps(d) + "\n")
PY
refute env GAUNTLET_DIR="$run_badgrp" bash "$RUNNER" export-results --dest "$lane_root/inputs/badgrp-env" 2> "$TMP/e-badgrp-env"
grep -Fq 'not a valid reviewer result envelope' "$TMP/e-badgrp-env"
test ! -e "$lane_root/inputs/badgrp-env"

# 8. CLI argument, missing-env, and root-dest refusals.
refute env -u GAUNTLET_DIR bash "$RUNNER" export-results --dest "$lane_root/no-env" 2> "$TMP/e-noenv"
grep -Fq 'GAUNTLET_DIR is required' "$TMP/e-noenv"

refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results 2> "$TMP/e-nodest"
grep -Fq 'export-results requires --dest' "$TMP/e-nodest"

refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest 2> "$TMP/e-destval"
grep -Fq 'export-results requires --dest' "$TMP/e-destval"

refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --reader-group 2> "$TMP/e-grpval"
grep -Fq -- '--reader-group requires a group name' "$TMP/e-grpval"

refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --bogus x --dest "$lane_root/x" 2> "$TMP/e-bogus"
grep -Fq 'unknown export-results argument' "$TMP/e-bogus"

refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest / 2> "$TMP/e-root"
grep -Fq 'refusing / as export destination' "$TMP/e-root"

# 9. Path traversal refusals (both GAUNTLET_DIR and --dest).
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$lane_root/inputs/../escape" 2> "$TMP/e-trav-dest"
grep -Fq 'refusing path traversal' "$TMP/e-trav-dest"
test ! -e "$lane_root/escape"

refute env GAUNTLET_DIR="$TMP/archive/../archive/$(basename "$archive")" bash "$RUNNER" export-results --dest "$lane_root/inputs/trav-src" 2> "$TMP/e-trav-src"
grep -Fq 'refusing path traversal' "$TMP/e-trav-src"
test ! -e "$lane_root/inputs/trav-src"

# 10. Symlink refusals (source dir, prepared leg in results/, dest dir, dest parent, dest existing symlink entry).
ln -s "$archive" "$TMP/archive-link"
refute env GAUNTLET_DIR="$TMP/archive-link" bash "$RUNNER" export-results --dest "$lane_root/inputs/sym-src" 2> "$TMP/e-sym-src"
grep -Fq 'refusing symlink' "$TMP/e-sym-src"
test ! -e "$lane_root/inputs/sym-src"

mkdir -m 0750 "$TMP/outside"
ln -s "$TMP/outside" "$lane_root/sym-dest"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$lane_root/sym-dest" 2> "$TMP/e-sym-dest"
grep -Fq 'refusing symlink' "$TMP/e-sym-dest"
test -z "$(ls -A "$TMP/outside")"

refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$lane_root/sym-dest/child" 2> "$TMP/e-sym-parent"
grep -Fq 'refusing symlink' "$TMP/e-sym-parent"
test ! -e "$TMP/outside/child"

dest_symtarget="$lane_root/inputs/sym-target"
mkdir -m 0750 "$dest_symtarget"
printf 'keep\n' > "$TMP/victim.json"
ln -s "$TMP/victim.json" "$dest_symtarget/claude.json"
cp "$dest_arch/codex.json" "$dest_symtarget/codex.json"
chmod 0640 "$dest_symtarget/codex.json"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$dest_symtarget" 2> "$TMP/e-sym-target"
grep -Fq 'refusing symlink' "$TMP/e-sym-target"
test "$(cat "$TMP/victim.json")" = 'keep'

# Prepared leg symlink in results/ fails closed and writes nothing to dest.
run_sym="$TMP/run-res-symlink"
GAUNTLET_REPO="$TMP/repo" GAUNTLET_DIR="$run_sym" bash "$RUNNER" prepare --authorize-provider --base main --profile fast --identity export-sym > /dev/null
ingest_leg "$run_sym" claude APPROVE
printf 'exit_code=0\n' > "$run_sym/completion/codex.done"; chmod 600 "$run_sym/completion/codex.done"
ln -s "$run_sym/rows.json" "$run_sym/results/codex.json"
refute env GAUNTLET_DIR="$run_sym" bash "$RUNNER" export-results --dest "$lane_root/inputs/from-sym-res" 2> "$TMP/e-res-sym"
grep -Fq 'refusing symlink' "$TMP/e-res-sym"
test ! -e "$lane_root/inputs/from-sym-res"

# 11. FIFO at a prepared result filename is refused immediately without blocking, and releases lifecycle lock.
run_fifo="$TMP/run-fifo"
GAUNTLET_REPO="$TMP/repo" GAUNTLET_DIR="$run_fifo" bash "$RUNNER" prepare --authorize-provider --base main --profile fast --identity export-fifo > /dev/null
ingest_leg "$run_fifo" claude APPROVE
printf 'exit_code=0\n' > "$run_fifo/completion/codex.done"; chmod 600 "$run_fifo/completion/codex.done"
mkfifo -m 600 "$run_fifo/results/codex.json"
refute timeout 10 env GAUNTLET_DIR="$run_fifo" bash "$RUNNER" export-results --dest "$lane_root/inputs/from-fifo" 2> "$TMP/e-fifo"
grep -Fq 'must be a regular file' "$TMP/e-fifo"
test ! -e "$lane_root/inputs/from-fifo"
test ! -e "$run_fifo/locks/lifecycle.lock"

# 12. Source permissions, markers, rows.json, scope pin, and malformed finding refusals.
run_bad="$TMP/run-bad"
cp -R "$archive" "$run_bad"
chmod 750 "$run_bad"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/loose" 2> "$TMP/e-loose"
grep -Fq 'mode 700' "$TMP/e-loose"
chmod 700 "$run_bad"

chmod 750 "$run_bad/results"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/loose-res" 2> "$TMP/e-loose-res"
grep -Fq 'source results directory' "$TMP/e-loose-res"
chmod 700 "$run_bad/results"

chmod 640 "$run_bad/.complete"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/loose-comp" 2> "$TMP/e-loose-comp"
grep -Fq 'archive completion marker' "$TMP/e-loose-comp"
chmod 600 "$run_bad/.complete"

chmod 644 "$run_bad/rows.json"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/loose-rows" 2> "$TMP/e-loose-rows"
grep -Fq 'rows.json must have no group or other permissions' "$TMP/e-loose-rows"
chmod 600 "$run_bad/rows.json"

cp "$run_bad/rows.json" "$TMP/rows.bak"
printf '{bad\n' > "$run_bad/rows.json"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/bad-rows-json" 2> "$TMP/e-badrows"
grep -Fq 'rows.json is not valid JSON' "$TMP/e-badrows"
printf '{"legs":["bad-engine"]}\n' > "$run_bad/rows.json"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/bad-rows-legs" 2> "$TMP/e-badlegs"
grep -Fq 'rows.json does not list valid gauntlet legs' "$TMP/e-badlegs"
cp "$TMP/rows.bak" "$run_bad/rows.json"; chmod 600 "$run_bad/rows.json"

# Missing both .gauntlet-run and .complete (partial archive).
rm -f "$run_bad/.complete"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/no-marker" 2> "$TMP/e-nomarker"
grep -Fq '.gauntlet-run' "$TMP/e-nomarker"

# Wrong .gauntlet-run mode and wrong content.
printf 'gauntlet\n' > "$run_bad/.gauntlet-run"
chmod 640 "$run_bad/.gauntlet-run"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/bad-m-mode" 2> "$TMP/e-mmode"
grep -Fq 'run marker must be owned by the current user and mode 600' "$TMP/e-mmode"
chmod 600 "$run_bad/.gauntlet-run"
printf 'wrong\n' > "$run_bad/.gauntlet-run"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/bad-m-content" 2> "$TMP/e-mcontent"
grep -Fq 'source directory is not a gauntlet run' "$TMP/e-mcontent"
rm -f "$run_bad/.gauntlet-run"
: > "$run_bad/.complete"; chmod 600 "$run_bad/.complete"

# Scope SHA, scope digest, engine, model, transport, verdict/findings pairing, and malformed finding checks.
cp "$run_bad/results/claude.json" "$TMP/claude.bak"
for bad_case in scope_sha scope_digest engine model transport approve_with_findings block_empty_findings; do
  cp "$TMP/claude.bak" "$run_bad/results/claude.json"
  python3 - "$run_bad/results/claude.json" "$bad_case" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1]); case = sys.argv[2]; d = json.loads(p.read_text())
if case == "scope_sha": d["scope_sha"] = "0" * 40
elif case == "scope_digest": d["scope_digest"] = "0" * 64
elif case == "engine": d["engine"] = "codex"
elif case == "model": d["model"] = "wrong-model"
elif case == "transport": d["transport"] = "wrong-transport"
elif case == "approve_with_findings": d["verdict"] = "APPROVE"
elif case == "block_empty_findings": d["verdict"] = "BLOCK"; d["findings"] = []
p.write_text(json.dumps(d) + "\n")
PY
  refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/bad-$bad_case" 2> "$TMP/e-bad-$bad_case"
  grep -Fq 'not a valid reviewer result envelope' "$TMP/e-bad-$bad_case"
  test ! -e "$lane_root/inputs/bad-$bad_case"
done

cp "$TMP/claude.bak" "$run_bad/results/claude.json"
python3 - "$run_bad/results/claude.json" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1]); d = json.loads(p.read_text()); d["findings"] = [None]
p.write_text(json.dumps(d) + "\n")
PY
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/null-finding" 2> "$TMP/e-nullf"
grep -Fq 'malformed finding' "$TMP/e-nullf"

printf '{not-json\n' > "$run_bad/results/claude.json"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/bad-json" 2> "$TMP/e-badjson"
grep -Fq 'is not valid JSON' "$TMP/e-badjson"
cp "$TMP/claude.bak" "$run_bad/results/claude.json"; chmod 600 "$run_bad/results/claude.json"

# Duplicate option and option-in-value-position are refused.
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest --reader-group 2> "$TMP/e-optval"
grep -Fq 'export-results requires --dest' "$TMP/e-optval"
refute env GAUNTLET_DIR="$run_bad" bash "$RUNNER" export-results --dest "$lane_root/inputs/dup1" --dest "$lane_root/inputs/dup2" 2> "$TMP/e-dupdest"
grep -Fq 'duplicate --dest' "$TMP/e-dupdest"
test ! -e "$lane_root/inputs/dup1" && test ! -e "$lane_root/inputs/dup2"

# Retry with altered file permissions (0600 instead of 0640) is refused.
chmod 0600 "$dest_disp/claude.json"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$dest_disp" 2> "$TMP/e-permretry"
grep -Fq 'different permissions' "$TMP/e-permretry"
chmod 0640 "$dest_disp/claude.json"

# 13. Scratch-run lifecycle: incomplete leg refused, live leg lock refused, lifecycle.lock contention
# (including literal home-relative ~/... path!), abandoned dead-PID lock + done sentinel allowed, unrelated lock allowed.
run_live="$HOME/run-live"
GAUNTLET_REPO="$TMP/repo" GAUNTLET_DIR="$run_live" bash "$RUNNER" prepare --authorize-provider --base main --profile fast --identity export-live > /dev/null
ingest_leg "$run_live" codex APPROVE

# Second prepared leg (claude) has no completion sentinel yet -> REFUSED (prevents half-round export).
refute env GAUNTLET_DIR="$run_live" bash "$RUNNER" export-results --dest "$lane_root/inputs/half-round" 2> "$TMP/e-half"
grep -Fq 'incomplete scratch run; unfinished legs: claude' "$TMP/e-half"
test ! -e "$lane_root/inputs/half-round"

# Active live PID lock -> REFUSED.
mkdir -m 0700 "$run_live/locks/claude.lock"
sleep 60 & live_pid=$!
printf '%s\n' "$live_pid" > "$run_live/locks/claude.lock/pid"; chmod 600 "$run_live/locks/claude.lock/pid"
refute env GAUNTLET_DIR="$run_live" bash "$RUNNER" export-results --dest "$lane_root/inputs/while-live" 2> "$TMP/e-live"
grep -Fq 'refusing to export while legs are running: claude' "$TMP/e-live"
kill "$live_pid" 2>/dev/null || true; wait "$live_pid" 2>/dev/null || true

# Finish claude, then plant a dead-PID abandoned claude.lock and an unrelated stray lock -> succeeds!
rm -rf "$run_live/locks/claude.lock"
ingest_leg "$run_live" claude APPROVE
mkdir -m 0700 "$run_live/locks/claude.lock" "$run_live/locks/stray.lock"
printf '%s\n' "$live_pid" > "$run_live/locks/claude.lock/pid"; chmod 600 "$run_live/locks/claude.lock/pid"
GAUNTLET_DIR="$run_live" bash "$RUNNER" export-results --dest "$lane_root/inputs/abandoned-lock-ok" > /dev/null
test -f "$lane_root/inputs/abandoned-lock-ok/claude.json"
test -f "$lane_root/inputs/abandoned-lock-ok/codex.json"

# Held lifecycle.lock blocks both absolute and literal ~/... scratch paths.
mkdir -m 0700 "$run_live/locks/lifecycle.lock"
refute env GAUNTLET_DIR="$run_live" bash "$RUNNER" export-results --dest "$lane_root/inputs/lc-abs" 2> "$TMP/e-lcabs"
grep -Fq 'being collected or updated' "$TMP/e-lcabs"
refute env GAUNTLET_DIR='~/run-live' bash "$RUNNER" export-results --dest "$lane_root/inputs/lc-tilde" 2> "$TMP/e-lctilde"
grep -Fq 'being collected or updated' "$TMP/e-lctilde"
rmdir "$run_live/locks/lifecycle.lock"

# Partial-leg failure (1 valid leg + 1 failed leg with done sentinel and no result JSON) fails closed on BOTH scratch and archive.
run_partial="$TMP/run-partial"
GAUNTLET_REPO="$TMP/repo" GAUNTLET_DIR="$run_partial" bash "$RUNNER" prepare --authorize-provider --base main --profile fast --identity export-partial > /dev/null
ingest_leg "$run_partial" claude APPROVE
printf 'exit_code=1\n' > "$run_partial/completion/codex.done"; chmod 600 "$run_partial/completion/codex.done"
refute env GAUNTLET_DIR="$run_partial" bash "$RUNNER" export-results --dest "$lane_root/inputs/partial-scratch" 2> "$TMP/e-part-scratch"
grep -Fq 'incomplete round; missing valid results for: codex' "$TMP/e-part-scratch"
test ! -e "$lane_root/inputs/partial-scratch"
GAUNTLET_DIR="$run_partial" bash "$RUNNER" collect > "$TMP/partial-collect.out" 2>&1 || true
partial_arch="$(sed -n 's/^ARCHIVE: //p' "$TMP/partial-collect.out")"
test -n "$partial_arch" && test -f "$partial_arch/.complete"
refute env GAUNTLET_DIR="$partial_arch" bash "$RUNNER" export-results --dest "$lane_root/inputs/partial-arch" 2> "$TMP/e-part-arch"
grep -Fq 'incomplete round; missing valid results for: codex' "$TMP/e-part-arch"
test ! -e "$lane_root/inputs/partial-arch"

# collect --started-only marks unstarted leg in not-run -> export succeeds for the started leg only.
run_started="$TMP/run-started"
GAUNTLET_REPO="$TMP/repo" GAUNTLET_DIR="$run_started" bash "$RUNNER" prepare --authorize-provider --base main --profile fast --identity export-started > /dev/null
ingest_leg "$run_started" claude APPROVE
GAUNTLET_DIR="$run_started" bash "$RUNNER" collect --started-only > "$TMP/started-collect.out"
GAUNTLET_DIR="$run_started" bash "$RUNNER" export-results --dest "$lane_root/inputs/started-ok" > /dev/null
test -f "$lane_root/inputs/started-ok/claude.json" && test ! -e "$lane_root/inputs/started-ok/codex.json"

# Empty results/ and gauntlet-failed.json-only fail closed (even if sentinels exist).
run_empty="$TMP/run-empty"
GAUNTLET_REPO="$TMP/repo" GAUNTLET_DIR="$run_empty" bash "$RUNNER" prepare --authorize-provider --base main --profile fast --identity export-empty > /dev/null
printf 'exit_code=1\n' > "$run_empty/completion/claude.done"; chmod 600 "$run_empty/completion/claude.done"
printf 'exit_code=1\n' > "$run_empty/completion/codex.done"; chmod 600 "$run_empty/completion/codex.done"
refute env GAUNTLET_DIR="$run_empty" bash "$RUNNER" export-results --dest "$lane_root/inputs/empty" 2> "$TMP/e-empty"
grep -Fq 'incomplete round; missing valid results for: claude codex' "$TMP/e-empty"
printf '{"outcome":"all-legs-failed","legs":[]}\n' > "$run_empty/results/gauntlet-failed.json"; chmod 600 "$run_empty/results/gauntlet-failed.json"
refute env GAUNTLET_DIR="$run_empty" bash "$RUNNER" export-results --dest "$lane_root/inputs/failed-only" 2> "$TMP/e-failedonly"
grep -Fq 'incomplete round; missing valid results for: claude codex' "$TMP/e-failedonly"

# 14. Destination safety refusals: inside source run, inside archive root, unignored git worktree,
# GIT_DIR env poisoning, force-tracked file under ignored dir, private ancestor, group/world-writable ancestor & dest,
# unwritable ancestor, existing 0700 dest, file as dest.
refute env GAUNTLET_DIR="$run_grp" bash "$RUNNER" export-results --dest "$run_grp/exported" 2> "$TMP/e-in-run"
grep -Fq 'cannot be inside the source gauntlet run' "$TMP/e-in-run"
test ! -e "$run_grp/exported"

refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$GAUNTLET_ARCHIVE/exported" 2> "$TMP/e-in-arch"
grep -Fq 'cannot be inside the private gauntlet archive root' "$TMP/e-in-arch"
test ! -e "$GAUNTLET_ARCHIVE/exported"

refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$TMP/repo/gauntlet-out" 2> "$TMP/e-git"
grep -Fq 'lies inside a git worktree and is not ignored there' "$TMP/e-git"
test ! -e "$TMP/repo/gauntlet-out"

# Destination inside .git metadata is refused.
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$TMP/repo/.git/exported" 2> "$TMP/e-gitdir"
grep -Fq 'lies inside git repository metadata' "$TMP/e-gitdir"
test ! -e "$TMP/repo/.git/exported"

# Ignored directory whose name starts with '..' (not parent traversal) is allowed.
printf '..lane-results/\n' >> "$TMP/repo/.gitignore"
git -C "$TMP/repo" add .gitignore && git -C "$TMP/repo" commit -qm 'ignore ..lane-results'
GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$TMP/repo/..lane-results/r1" > /dev/null
test -f "$TMP/repo/..lane-results/r1/claude.json"

# Inherited GIT_DIR / GIT_WORK_TREE does not confuse worktree detection for outside paths.
GIT_DIR="$TMP/repo/.git" GIT_WORK_TREE="$TMP/repo" GAUNTLET_DIR="$archive" \
  bash "$RUNNER" export-results --dest "$lane_root/inputs/git-env-ok/r1" > /dev/null
test -f "$lane_root/inputs/git-env-ok/r1/claude.json"

# Ignored path inside git worktree is allowed when untracked, refused when force-tracked.
GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$TMP/repo/ignored-exports/r1" > /dev/null
test -f "$TMP/repo/ignored-exports/r1/claude.json"
mkdir -m 0750 -p "$TMP/repo/ignored-exports/tracked"
printf 'tracked\n' > "$TMP/repo/ignored-exports/tracked/claude.json"
git -C "$TMP/repo" add -f ignored-exports/tracked/claude.json
git -C "$TMP/repo" commit -qm 'force-track'
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$TMP/repo/ignored-exports/tracked" 2> "$TMP/e-tracked"
grep -Fq 'contains tracked git files' "$TMP/e-tracked"
test "$(cat "$TMP/repo/ignored-exports/tracked/claude.json")" = 'tracked'

# Non-traversable 0700 intermediate ancestor is refused.
priv_parent="$TMP/priv-parent"
mkdir -m 0700 "$priv_parent"
mkdir -m 0750 "$priv_parent/inputs"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$priv_parent/inputs/r1" 2> "$TMP/e-privanc"
grep -Fq 'is not traversable by target group' "$TMP/e-privanc"
test ! -e "$priv_parent/inputs/r1"

# Existing 0700 destination is refused and stays 0700.
private_dest="$TMP/private-existing"
mkdir -m 0700 "$private_dest"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$private_dest" 2> "$TMP/e-700"
grep -Fq 'is not group-readable' "$TMP/e-700"
test "$(mode_of "$private_dest")" = 0700
test -z "$(ls -A "$private_dest")"

# Group-writable existing dest and group-writable ancestor are refused.
gw_dest="$TMP/gw-existing"
mkdir -m 0770 "$gw_dest"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$gw_dest" 2> "$TMP/e-gwdest"
grep -Fq 'group-writable or world-writable' "$TMP/e-gwdest"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$gw_dest/child" 2> "$TMP/e-gwanc"
grep -Fq 'group-writable destination ancestor' "$TMP/e-gwanc"
test ! -e "$gw_dest/child"

# Non-sticky world-writable ancestor and world-writable existing dest are refused.
ww_dest="$TMP/world-writable"
mkdir -m 0777 "$ww_dest"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$ww_dest" 2> "$TMP/e-777"
grep -Fq 'world-writable export destination' "$TMP/e-777"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$ww_dest/child" 2> "$TMP/e-777anc"
grep -Fq 'non-sticky world-writable destination ancestor' "$TMP/e-777anc"
test ! -e "$ww_dest/child"

# Unwritable ancestor is refused cleanly (skipped only if root).
if [[ "$(id -u)" -ne 0 ]]; then
  ro_anc="$TMP/ro-anc"
  mkdir -m 0550 "$ro_anc"
  refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$ro_anc/child" 2> "$TMP/e-roanc"
  grep -Fq 'permission denied' "$TMP/e-roanc"
  chmod 0750 "$ro_anc"
fi

# Regular file as destination is refused.
printf 'not-a-dir\n' > "$TMP/plain-file"
refute env GAUNTLET_DIR="$archive" bash "$RUNNER" export-results --dest "$TMP/plain-file" 2> "$TMP/e-filedest"
grep -Fq 'is not a real directory' "$TMP/e-filedest"

echo 'export-results.test.sh: OK'
