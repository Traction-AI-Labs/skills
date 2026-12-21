#!/usr/bin/env bash
# Export a completed gauntlet round's validated results/<leg>.json into a lane-readable folder.
# Source run directories and archives stay strictly mode 700; raw/, scope/, failures/,
# prompts/, rows.json, gauntlet-failed.json and transcripts are never copied.

export_results() {
  local dest='' reader_group=''
  while (($#)); do
    case "$1" in
      --dest)
        [[ -z "$dest" ]] || die 'duplicate --dest option'
        [[ $# -ge 2 && -n "$2" && "$2" != -* ]] || die 'export-results requires --dest <dir>'
        dest="$2"; shift 2
        ;;
      --reader-group)
        [[ -z "$reader_group" ]] || die 'duplicate --reader-group option'
        [[ $# -ge 2 && -n "$2" && "$2" != -* ]] || die '--reader-group requires a group name'
        reader_group="$2"; shift 2
        ;;
      *) die "unknown export-results argument: $1" ;;
    esac
  done
  [[ -n "$RUN" ]] || die 'GAUNTLET_DIR is required'
  [[ -n "$dest" ]] || die 'export-results requires --dest <dir>'

  python3 - "$RUN" "$dest" "$reader_group" <<'PY'
import errno
import grp
import json
import os
import pathlib
import re
import signal
import stat
import subprocess
import sys

run_raw, dest_raw, reader_group_raw = sys.argv[1:4]
uid = os.getuid()
my_groups = set(os.getgroups()) | {os.getegid()}
leg_re = re.compile(r"^(claude|codex|grok)(@[a-z0-9][a-z0-9-]{0,30})?$")
causal_enum = {"introduced", "worsened", "exposed", "load-bearing", "unrelated"}
finding_keys = ("severity", "location", "failure_mode", "evidence", "causal_relation", "verification")
git_env_strip = {
    "GIT_DIR",
    "GIT_WORK_TREE",
    "GIT_INDEX_FILE",
    "GIT_COMMON_DIR",
    "GIT_OBJECT_DIRECTORY",
    "GIT_ALTERNATE_OBJECT_DIRECTORIES",
    "GIT_SUPER_PREFIX",
    "GIT_CEILING_DIRECTORIES",
}


def _on_term_signal(signum, _frame):
    raise SystemExit(128 + signum)


for _sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
    try:
        signal.signal(_sig, _on_term_signal)
    except (OSError, ValueError):
        pass


def fail(msg):
    raise SystemExit(msg)


def check_raw_path(raw, label):
    if not raw or "\x00" in raw:
        fail(f"invalid {label} path")
    if any(part == ".." for part in pathlib.PurePosixPath(raw).parts):
        fail(f"refusing path traversal in {label} path: {raw}")


def open_dir_nofollow(name, label, dir_fd=None):
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    try:
        return os.open(name, flags, dir_fd=dir_fd)
    except OSError as exc:
        if exc.errno == errno.ELOOP:
            fail(f"refusing symlink in {label}: {name}")
        if exc.errno == errno.ENOTDIR:
            try:
                if stat.S_ISLNK(os.lstat(name, dir_fd=dir_fd).st_mode):
                    fail(f"refusing symlink in {label}: {name}")
            except OSError:
                pass
        fail(f"{label} is not a real directory: {exc.strerror or exc}")


def open_file_nofollow(name, label, dir_fd=None):
    # O_NONBLOCK prevents hanging if an attacker placed a FIFO at a regular-file path.
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    try:
        fd = os.open(name, flags, dir_fd=dir_fd)
    except OSError as exc:
        if exc.errno == errno.ELOOP:
            fail(f"refusing symlink at {label}: {name}")
        fail(f"{label} is unavailable: {exc.strerror or exc}")
    st = os.fstat(fd)
    if not stat.S_ISREG(st.st_mode):
        os.close(fd)
        fail(f"{label} must be a regular file")
    return fd, st


def read_all(fd):
    chunks = []
    while True:
        chunk = os.read(fd, 65536)
        if not chunk:
            break
        chunks.append(chunk)
    return b"".join(chunks)


def write_all(fd, data):
    view = memoryview(data)
    written = 0
    while written < len(view):
        n = os.write(fd, view[written:])
        if n <= 0:
            raise OSError("short write")
        written += n


def walk_open_existing(abs_path, label, allow_missing=False):
    """Walk from / using dir_fd + O_NOFOLLOW; return (fd, existing_path, missing_parts, ancestor_stats)."""
    parts = [p for p in pathlib.PurePosixPath(abs_path).parts if p != "/"]
    cur_fd = os.open("/", os.O_RDONLY | os.O_DIRECTORY)
    cur_path = "/"
    anc_stats = [("/", os.fstat(cur_fd))]
    try:
        for idx, seg in enumerate(parts):
            next_path = f"/{seg}" if cur_path == "/" else f"{cur_path}/{seg}"
            allow_darwin_root_link = (
                sys.platform == "darwin" and cur_path == "/" and seg in ("tmp", "var", "etc")
            )
            flags = os.O_RDONLY | os.O_DIRECTORY
            if not allow_darwin_root_link:
                flags |= os.O_NOFOLLOW
            try:
                next_fd = os.open(seg, flags, dir_fd=cur_fd)
            except FileNotFoundError:
                if allow_missing:
                    return cur_fd, cur_path, parts[idx:], anc_stats
                fail(f"{label} does not exist: {next_path}")
            except OSError as exc:
                if exc.errno == errno.ELOOP:
                    fail(f"refusing symlink in {label} path: {next_path}")
                if exc.errno == errno.ENOTDIR:
                    try:
                        if stat.S_ISLNK(os.lstat(seg, dir_fd=cur_fd).st_mode):
                            fail(f"refusing symlink in {label} path: {next_path}")
                    except OSError:
                        pass
                fail(f"{label} is not a real directory at {next_path}: {exc.strerror or exc}")
            os.close(cur_fd)
            cur_fd = next_fd
            cur_path = next_path
            anc_stats.append((cur_path, os.fstat(cur_fd)))
        return cur_fd, cur_path, [], anc_stats
    except BaseException:
        os.close(cur_fd)
        raise


def can_group_traverse(st, gid):
    mode = stat.S_IMODE(st.st_mode)
    if mode & 0o001:
        return True
    if st.st_gid == gid and (mode & 0o010):
        return True
    return False


def pid_alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


def read_regular_text(parent_fd, name, label, require_private=True):
    fd, st = open_file_nofollow(name, label, dir_fd=parent_fd)
    try:
        if st.st_uid != uid:
            fail(f"{label} must be owned by the current user")
        if require_private and (stat.S_IMODE(st.st_mode) & 0o077) != 0:
            fail(f"{label} must have no group or other permissions")
        try:
            return read_all(fd).decode("utf-8")
        except UnicodeDecodeError:
            fail(f"{label} is not valid UTF-8")
    finally:
        os.close(fd)


def load_dispositions(run_fd):
    disp = {}
    try:
        fd, st = open_file_nofollow("dispositions.jsonl", "dispositions.jsonl", dir_fd=run_fd)
    except SystemExit:
        try:
            os.lstat("dispositions.jsonl", dir_fd=run_fd)
        except FileNotFoundError:
            return disp
        raise
    try:
        if st.st_uid != uid or (stat.S_IMODE(st.st_mode) & 0o077) != 0:
            fail("dispositions.jsonl must be owned by the current user with no group or other permissions")
        text = read_all(fd).decode("utf-8", errors="replace")
    finally:
        os.close(fd)
    for raw in text.splitlines():
        if not raw.strip():
            continue
        try:
            entry = json.loads(raw)
        except ValueError:
            continue
        if isinstance(entry, dict) and entry.get("accepted"):
            eng = entry.get("engine")
            idx = entry.get("finding")
            action = entry.get("action")
            if isinstance(eng, str) and isinstance(idx, int) and action in ("drop", "downgrade"):
                disp[(eng, idx)] = {
                    "action": action,
                    "to": entry.get("to") if isinstance(entry.get("to"), str) else None,
                    "reason": entry.get("reason") if isinstance(entry.get("reason"), str) else "",
                }
    return disp


def sanitize_envelope(parsed, leg_name, rows, head, digest, disp):
    exp_engine, _, exp_group = leg_name.partition("@")
    engine_cfg = rows.get(exp_engine)
    if not isinstance(engine_cfg, dict):
        fail(f"rows.json is missing configuration for engine {exp_engine}")
    expected_model = engine_cfg.get("model")
    if not isinstance(expected_model, str) or not expected_model:
        fail(f"rows.json has invalid model configuration for engine {exp_engine}")
    allowed_transports = {
        t for t in (engine_cfg.get("cli_transport"), engine_cfg.get("native_transport"))
        if isinstance(t, str) and t
    }
    if not allowed_transports:
        fail(f"rows.json has invalid transport configuration for engine {exp_engine}")
    transport = parsed.get("transport") if isinstance(parsed, dict) else None
    if (
        not isinstance(parsed, dict)
        or parsed.get("engine") != exp_engine
        or parsed.get("model") != expected_model
        or not isinstance(transport, str)
        or transport not in allowed_transports
        or parsed.get("scope_sha") != head
        or parsed.get("scope_digest") != digest
        or parsed.get("verdict") not in ("APPROVE", "BLOCK")
        or (exp_group and parsed.get("group") != exp_group)
    ):
        fail(f"results/{leg_name}.json is not a valid reviewer result envelope")
    findings = parsed.get("findings")
    if not isinstance(findings, list):
        fail(f"results/{leg_name}.json is not a valid reviewer result envelope")
    if parsed["verdict"] == "APPROVE" and findings:
        fail(f"results/{leg_name}.json is not a valid reviewer result envelope")
    if parsed["verdict"] == "BLOCK" and not findings:
        fail(f"results/{leg_name}.json is not a valid reviewer result envelope")

    clean_findings = []
    for idx, finding in enumerate(findings, 1):
        if not isinstance(finding, dict):
            fail(f"results/{leg_name}.json has malformed finding #{idx}")
        if not all(isinstance(finding.get(k), str) and finding.get(k) for k in finding_keys):
            fail(f"results/{leg_name}.json has malformed finding #{idx}")
        if finding["causal_relation"] not in causal_enum:
            fail(f"results/{leg_name}.json has malformed finding #{idx}")
        clean = {k: finding[k] for k in finding_keys}
        d = disp.get((leg_name, idx))
        if d:
            if d["action"] == "downgrade" and d["to"]:
                clean["severity"] = d["to"]
            clean["disposition"] = {
                "action": d["action"],
                **({"to": d["to"]} if d["to"] else {}),
                "reason": d["reason"],
            }
        clean_findings.append(clean)

    out = {"engine": exp_engine}
    if exp_group:
        out["group"] = exp_group
    out.update(
        {
            "model": parsed["model"],
            "transport": parsed["transport"],
            "scope_sha": head,
            "scope_digest": digest,
            "verdict": parsed["verdict"],
            "findings": clean_findings,
        }
    )
    return (json.dumps(out, indent=2) + "\n").encode("utf-8")


def read_snapshot(run_fd, run_abs):
    """Validate and snapshot results/<leg>.json into memory; hold scratch lifecycle lock only here."""
    run_st = os.fstat(run_fd)
    if run_st.st_uid != uid or stat.S_IMODE(run_st.st_mode) != 0o700:
        fail("source run directory must be owned by the current user and mode 700")

    is_scratch = False
    try:
        os.lstat(".gauntlet-run", dir_fd=run_fd)
        has_marker = True
    except FileNotFoundError:
        has_marker = False

    if has_marker:
        mfd, mst = open_file_nofollow(".gauntlet-run", "run marker", dir_fd=run_fd)
        try:
            if mst.st_uid != uid or stat.S_IMODE(mst.st_mode) != 0o600:
                fail("run marker must be owned by the current user and mode 600")
            if read_all(mfd) != b"gauntlet\n":
                fail("source directory is not a gauntlet run")
        finally:
            os.close(mfd)
        is_scratch = True
    else:
        try:
            os.lstat(".complete", dir_fd=run_fd)
        except FileNotFoundError:
            fail("GAUNTLET_DIR must be a gauntlet run (.gauntlet-run) or completed archive (.complete)")
        cfd, cst = open_file_nofollow(".complete", "archive completion marker", dir_fd=run_fd)
        try:
            if cst.st_uid != uid or (stat.S_IMODE(cst.st_mode) & 0o077) != 0:
                fail("archive completion marker must be owned by the current user with no group or other permissions")
        finally:
            os.close(cfd)

    locks_fd = None
    lock_acquired = False
    try:
        if is_scratch:
            locks_fd = open_dir_nofollow("locks", "run locks directory", dir_fd=run_fd)
            try:
                os.mkdir("lifecycle.lock", 0o700, dir_fd=locks_fd)
                lock_acquired = True
            except FileExistsError:
                fail("run state is being collected or updated; wait for that command to finish, then retry")

        rows_text = read_regular_text(run_fd, "rows.json", "rows.json")
        try:
            rows = json.loads(rows_text)
        except json.JSONDecodeError:
            fail("rows.json is not valid JSON")
        if not isinstance(rows, dict):
            fail("rows.json must contain a JSON object")
        legs = rows.get("legs") or rows.get("engines")
        if not isinstance(legs, list) or not legs or not all(isinstance(leg, str) and leg_re.fullmatch(leg) for leg in legs):
            fail("rows.json does not list valid gauntlet legs")
        if len(set(legs)) != len(legs):
            fail("rows.json lists duplicate gauntlet legs")

        scope_fd = open_dir_nofollow("scope", "scope directory", dir_fd=run_fd)
        try:
            head = read_regular_text(scope_fd, "head", "scope/head").strip()
            digest = read_regular_text(scope_fd, "digest", "scope/digest").strip()
            if not head or not digest:
                fail("scope/head and scope/digest must be non-empty")
        finally:
            os.close(scope_fd)

        not_run = set()
        try:
            os.lstat("not-run", dir_fd=run_fd)
            not_run = set(read_regular_text(run_fd, "not-run", "not-run").split())
        except FileNotFoundError:
            pass
        required_legs = [leg for leg in legs if leg not in not_run]

        if is_scratch:
            comp_fd = open_dir_nofollow("completion", "completion directory", dir_fd=run_fd)
            try:
                running = []
                incomplete = []
                for leg in required_legs:
                    done_exists = False
                    try:
                        dst = os.lstat(f"{leg}.done", dir_fd=comp_fd)
                        done_exists = stat.S_ISREG(dst.st_mode) and dst.st_uid == uid
                    except FileNotFoundError:
                        done_exists = False
                    if done_exists:
                        continue

                    lock_name = f"{leg}.lock"
                    try:
                        lst = os.lstat(lock_name, dir_fd=locks_fd)
                    except FileNotFoundError:
                        lst = None
                    if lst is not None and stat.S_ISDIR(lst.st_mode) and lst.st_uid == uid:
                        try:
                            lfd = open_dir_nofollow(lock_name, f"locks/{lock_name}", dir_fd=locks_fd)
                        except SystemExit:
                            lfd = None
                        if lfd is not None:
                            try:
                                try:
                                    ptext = read_regular_text(lfd, "pid", f"locks/{lock_name}/pid").strip()
                                    if ptext.isdigit() and pid_alive(int(ptext)):
                                        running.append(leg)
                                        continue
                                except SystemExit:
                                    running.append(leg)
                                    continue
                            finally:
                                os.close(lfd)
                    incomplete.append(leg)
                if running:
                    fail("refusing to export while legs are running: " + " ".join(running))
                if incomplete:
                    fail(
                        "refusing to export incomplete scratch run; unfinished legs: "
                        + " ".join(incomplete)
                        + " (finish legs and run collect first, or export from the archive)"
                    )
            finally:
                os.close(comp_fd)

        disp = load_dispositions(run_fd)
        allowed_names = {f"{leg}.json" for leg in required_legs}
        res_fd = open_dir_nofollow("results", "results directory", dir_fd=run_fd)
        try:
            res_st = os.fstat(res_fd)
            if res_st.st_uid != uid or stat.S_IMODE(res_st.st_mode) != 0o700:
                fail("source results directory must be owned by the current user and mode 700")

            payloads = []
            found_legs = set()
            for name in sorted(os.listdir(res_fd)):
                if name not in allowed_names:
                    continue
                item_fd, item_st = open_file_nofollow(name, f"results/{name}", dir_fd=res_fd)
                try:
                    if item_st.st_uid != uid:
                        fail(f"results/{name} must be owned by the current user")
                    raw_bytes = read_all(item_fd)
                finally:
                    os.close(item_fd)
                try:
                    parsed = json.loads(raw_bytes.decode("utf-8"))
                except (UnicodeDecodeError, json.JSONDecodeError):
                    fail(f"results/{name} is not valid JSON")
                clean_bytes = sanitize_envelope(parsed, name[:-5], rows, head, digest, disp)
                payloads.append((name, clean_bytes))
                found_legs.add(name[:-5])
        finally:
            os.close(res_fd)
    finally:
        if lock_acquired and locks_fd is not None:
            try:
                os.rmdir("lifecycle.lock", dir_fd=locks_fd)
            except OSError:
                pass
        if locks_fd is not None:
            os.close(locks_fd)

    missing_legs = [leg for leg in required_legs if leg not in found_legs]
    if missing_legs:
        fail("refusing to export incomplete round; missing valid results for: " + " ".join(missing_legs))
    if not payloads:
        fail(f"no valid reviewer result JSON files found in {run_abs}/results")
    return payloads


def git_check_destination(real_anc, real_dest, payload_names):
    clean_env = {k: v for k, v in os.environ.items() if k not in git_env_strip}
    clean_env["LC_ALL"] = "C"
    probe = subprocess.run(
        ["git", "-C", real_anc, "rev-parse", "--is-inside-work-tree", "--is-inside-git-dir"],
        capture_output=True,
        text=True,
        env=clean_env,
    )
    if probe.returncode != 0:
        if "not a git repository" in (probe.stderr or "").lower():
            return
        fail(f"git worktree check failed for {real_anc}: {(probe.stderr or '').strip()}")
    probe_lines = [line.strip() for line in (probe.stdout or "").splitlines() if line.strip()]
    inside_wt = probe_lines[0] == "true" if len(probe_lines) >= 1 else False
    inside_gd = probe_lines[1] == "true" if len(probe_lines) >= 2 else False
    if inside_gd:
        fail(f"export destination {real_dest} lies inside git repository metadata; choose a folder outside .git")
    if not inside_wt:
        return
    top_proc = subprocess.run(
        ["git", "-C", real_anc, "rev-parse", "--show-toplevel"],
        capture_output=True,
        text=True,
        env=clean_env,
    )
    if top_proc.returncode != 0 or not top_proc.stdout.strip():
        fail(f"git worktree root check failed for {real_anc}")
    top = os.path.realpath(top_proc.stdout.strip())
    rel_dest = os.path.relpath(real_dest, top)
    rel_parts = pathlib.PurePosixPath(rel_dest).parts
    if rel_dest == "." or (rel_parts and rel_parts[0] == ".."):
        fail(
            f"export destination {real_dest} lies inside a git worktree and is not ignored there; "
            "choose a lane folder outside the repository"
        )
    if ".git" in rel_parts:
        fail(f"export destination {real_dest} lies inside git repository metadata; choose a folder outside .git")
    # Refuse if any destination file path is force-tracked beneath an ignored directory.
    targets = [os.path.join(rel_dest, name) for name in payload_names]
    tracked = subprocess.run(
        ["git", "-C", top, "ls-files", "--", *targets],
        capture_output=True,
        text=True,
        env=clean_env,
    )
    if tracked.returncode != 0:
        fail(f"git tracked-file check failed for {real_dest}: {(tracked.stderr or '').strip()}")
    if tracked.stdout.strip():
        fail(f"export destination {real_dest} contains tracked git files: {tracked.stdout.strip()}")
    ignored = subprocess.run(
        ["git", "-C", top, "check-ignore", "-q", "--", rel_dest],
        capture_output=True,
        text=True,
        env=clean_env,
    )
    if ignored.returncode != 0:
        fail(
            f"export destination {real_dest} lies inside a git worktree and is not ignored there; "
            "choose a lane folder outside the repository"
        )


# 1. Validate inputs and resolve optional reader group.
check_raw_path(run_raw, "GAUNTLET_DIR")
check_raw_path(dest_raw, "--dest")
run_abs = os.path.abspath(os.path.expanduser(run_raw))
dest_abs = os.path.abspath(os.path.expanduser(dest_raw))
if dest_abs == "/":
    fail("refusing / as export destination")

expected_gid = None
if reader_group_raw:
    try:
        expected_gid = grp.getgrnam(reader_group_raw).gr_gid
    except KeyError:
        fail(f"unknown --reader-group: {reader_group_raw}")
    if expected_gid not in my_groups:
        fail(f"current process is not a member of --reader-group {reader_group_raw}")

# 2. Walk source from / with dir_fd + O_NOFOLLOW and snapshot into memory under brief scratch lock.
run_fd, run_walked, _, _ = walk_open_existing(run_abs, "GAUNTLET_DIR", allow_missing=False)
try:
    payloads = read_snapshot(run_fd, run_walked)
finally:
    os.close(run_fd)

# 3. Walk destination from / with dir_fd + O_NOFOLLOW (never reopen by pathname).
anc_fd, anc_path, missing_parts, anc_stats = walk_open_existing(dest_abs, "--dest", allow_missing=True)
try:
    anc_st = os.fstat(anc_fd)
    real_run = os.path.realpath(run_walked)
    real_anc = os.path.realpath(anc_path)
    real_dest = os.path.normpath(os.path.join(real_anc, *missing_parts)) if missing_parts else real_anc

    if real_dest == real_run or real_dest.startswith(real_run + "/"):
        fail("export destination cannot be inside the source gauntlet run")

    archive_root_raw = os.environ.get("GAUNTLET_ARCHIVE") or os.path.join(
        os.path.expanduser("~"), ".gauntlet", "runs"
    )
    real_archive_root = os.path.realpath(os.path.abspath(os.path.expanduser(archive_root_raw)))
    if real_dest == real_archive_root or real_dest.startswith(real_archive_root + "/"):
        fail("export destination cannot be inside the private gauntlet archive root")

    git_check_destination(real_anc, real_dest, [name for name, _ in payloads])

    if not missing_parts and anc_st.st_uid != uid:
        fail(
            f"export destination {dest_abs} must be owned by the current user "
            "(use an orchestrator-owned lane inputs folder)"
        )

    # Determine target group and verify every existing ancestor is traversable by that group.
    if expected_gid is not None:
        target_gid = expected_gid
    elif anc_st.st_uid == uid:
        target_gid = anc_st.st_gid
        if target_gid not in my_groups:
            fail(
                f"current process is not a member of destination ancestor group {target_gid}; "
                "restart the orchestrator session or pass --reader-group"
            )
    else:
        target_gid = os.getegid()

    for path_label, st in anc_stats[:-1] if not missing_parts else anc_stats:
        if not can_group_traverse(st, target_gid):
            fail(
                f"destination ancestor {path_label} (mode {stat.S_IMODE(st.st_mode):04o}) "
                f"is not traversable by target group {target_gid}"
            )

    if not missing_parts:
        # Existing destination: allow ONLY an exact idempotent match of the same round's snapshot.
        dst_st = anc_st
        dst_mode = stat.S_IMODE(dst_st.st_mode)
        if dst_mode & 0o022:
            fail(f"refusing group-writable or world-writable export destination: {dest_abs}")
        if (dst_mode & 0o050) != 0o050:
            fail(
                f"existing export destination {dest_abs} is not group-readable (mode {dst_mode:04o}); "
                "pass a new subdirectory or chmod g+rx it first"
            )
        if expected_gid is not None and dst_st.st_gid != expected_gid:
            fail(
                f"existing export destination {dest_abs} group ({dst_st.st_gid}) "
                f"does not match --reader-group {reader_group_raw} ({expected_gid})"
            )

        existing_entries = sorted(os.listdir(anc_fd))
        expected_map = dict(payloads)
        if existing_entries != sorted(expected_map):
            fail(
                f"export destination {dest_abs} already exists with different contents; "
                "use a fresh per-round subdirectory"
            )
        for name, expected_bytes in payloads:
            ef, est = open_file_nofollow(name, f"{dest_abs}/{name}", dir_fd=anc_fd)
            try:
                if est.st_uid != uid or est.st_gid != dst_st.st_gid or stat.S_IMODE(est.st_mode) != 0o640:
                    fail(
                        f"export destination {dest_abs} already exists with different permissions; "
                        "use a fresh per-round subdirectory"
                    )
                if read_all(ef) != expected_bytes:
                    fail(
                        f"export destination {dest_abs} already exists with different contents; "
                        "use a fresh per-round subdirectory"
                    )
            finally:
                os.close(ef)

        print(f"EXPORTED_DIR: {dest_abs}")
        for name, _ in payloads:
            print(f"EXPORTED: {os.path.join(dest_abs, name)}")
        sys.exit(0)

    # New destination: validate ancestor safety, create missing intermediate parents,
    # stage the entire snapshot in a private sibling directory, then atomically rename into place.
    anc_mode = stat.S_IMODE(anc_st.st_mode)
    if (anc_mode & 0o002) and not (anc_st.st_mode & stat.S_ISVTX):
        fail(f"refusing non-sticky world-writable destination ancestor: {anc_path}")
    if anc_st.st_uid == uid and (anc_mode & 0o020):
        fail(f"refusing group-writable destination ancestor: {anc_path}")
    if not os.access(anc_path, os.W_OK | os.X_OK):
        fail(
            f"cannot create export destination under {anc_path}: permission denied "
            "(use an orchestrator-owned lane inputs folder)"
        )

    inherit_setgid = bool(anc_st.st_mode & stat.S_ISGID) and (anc_st.st_gid == target_gid)
    dir_mode = 0o2750 if inherit_setgid else 0o750

    parent_fd = anc_fd
    anc_fd = None
    try:
        for seg in missing_parts[:-1]:
            created = False
            try:
                os.mkdir(seg, 0o700, dir_fd=parent_fd)
                created = True
            except FileExistsError:
                pass
            except OSError as exc:
                fail(f"cannot create directory {seg} under {anc_path}: {exc.strerror or exc}")
            next_fd = open_dir_nofollow(seg, f"destination segment {seg}", dir_fd=parent_fd)
            try:
                nst = os.fstat(next_fd)
                if nst.st_uid != uid:
                    fail(f"destination directory segment {seg} is not owned by the current user")
                if created:
                    os.fchown(next_fd, -1, target_gid)
                    os.fchmod(next_fd, dir_mode)
                else:
                    nmode = stat.S_IMODE(nst.st_mode)
                    if nmode & 0o022:
                        fail(f"refusing group-writable or world-writable destination directory segment: {seg}")
                    if not can_group_traverse(nst, target_gid):
                        fail(f"destination directory segment {seg} is not traversable by target group {target_gid}")
            except BaseException:
                os.close(next_fd)
                raise
            os.close(parent_fd)
            parent_fd = next_fd

        leaf_name = missing_parts[-1]
        # Verify anc_path still resolves to the exact ancestor directory validated by git_check_destination.
        if len(missing_parts) == 1:
            pst = os.fstat(parent_fd)
            if (pst.st_dev, pst.st_ino) != (anc_st.st_dev, anc_st.st_ino):
                fail(f"destination ancestor changed during validation: {anc_path}")
        # Atomic no-replace creation at mode 0700: refuses any competing directory (even empty) and keeps
        # in-progress files unreachable to the reader group until final chmod.
        try:
            os.mkdir(leaf_name, 0o700, dir_fd=parent_fd)
        except FileExistsError:
            fail(f"export destination {dest_abs} already exists; use a fresh per-round subdirectory")
        except OSError as exc:
            fail(f"cannot create export destination {dest_abs}: {exc.strerror or exc}")
        leaf_fd = None
        published = False
        try:
            leaf_fd = open_dir_nofollow(leaf_name, "export destination", dir_fd=parent_fd)
            for name, content_bytes in payloads:
                ffd = os.open(
                    name,
                    os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                    0o600,
                    dir_fd=leaf_fd,
                )
                try:
                    write_all(ffd, content_bytes)
                    os.fsync(ffd)
                    os.fchown(ffd, -1, target_gid)
                    os.fchmod(ffd, 0o640)
                finally:
                    os.close(ffd)
            os.fchown(leaf_fd, -1, target_gid)
            os.fchmod(leaf_fd, dir_mode)
            try:
                os.fsync(leaf_fd)
                os.fsync(parent_fd)
            except OSError:
                pass
            os.close(leaf_fd)
            leaf_fd = None
            published = True
        finally:
            if leaf_fd is not None:
                os.close(leaf_fd)
            if not published:
                try:
                    cleanup_fd = open_dir_nofollow(leaf_name, "destination cleanup", dir_fd=parent_fd)
                    try:
                        for leftover in os.listdir(cleanup_fd):
                            try:
                                os.unlink(leftover, dir_fd=cleanup_fd)
                            except OSError:
                                pass
                    finally:
                        os.close(cleanup_fd)
                    os.rmdir(leaf_name, dir_fd=parent_fd)
                except (OSError, SystemExit):
                    pass
    finally:
        os.close(parent_fd)
finally:
    if anc_fd is not None:
        os.close(anc_fd)

print(f"EXPORTED_DIR: {dest_abs}")
for name, _ in payloads:
    print(f"EXPORTED: {os.path.join(dest_abs, name)}")
PY
}
