# Nix fills these in (SB_CONFIGURED=1); the defaults keep the script usable on its own.
if [ -z "${SB_CONFIGURED:-}" ]; then
  SB_RW=(); SB_RO=()
  SB_ETC=()
  SB_PASSENV=()
  SB_DEFAULT_AGENT=claude
  declare -A SB_AGENT_CMD=()
  declare -A SB_AGENT_STATE=()
fi
# agent-project: projected working copies for sandboxed AI agents.
#
# The agent never sees my repositories. It works in ~/agent/NAME/work, a
# throwaway git repository whose branch `snapshot` holds successive
# projections of the paths listed in ~/agent/NAME/manifest, and whose branch
# `main` is the agent's own. Finished work is posted to ~/agent/NAME/outbox
# as patches; I review them on a branch agent/NAME of my repositories and
# re-project. The snapshot history contains projected content only, so the
# repository leaks nothing of my history, and the sandbox mounts just work/
# and outbox/.
#
# Wrapped by pkgs.writeShellApplication (set -euo pipefail, shellcheck).

AGENT_PROJECTS_DIR=${AGENT_PROJECTS_DIR:-$HOME/agent}
DEFAULT_IGNORES='*~
.#*
dist-newstyle/
.stack-work/
result
result-*
node_modules/
__pycache__/
.direnv/'

usage() {
  cat <<EOF
usage: agent-project COMMAND [ARGS]

Host side:
  new NAME                     create $AGENT_PROJECTS_DIR/NAME with a template manifest
  project NAME                 (re)build the projection: new commit on branch snapshot
  run NAME [--agent A] [-- COMMAND...]  start the agent in a sandbox on the work tree
  watch NAME [-e COMMAND]      wait for submissions; notify, run COMMAND DIR for each
  show NAME [ID]               print a submission (default: the newest)
  apply NAME [ID] [--continue] apply submission ID to branch agent/NAME of each host repo
  status NAME                  snapshot, submissions, review branches
  list                         projects

Agent side (inside the work tree):
  submit -m MESSAGE            post the commits since the last submission to the outbox
  sync                         rebase unsubmitted commits onto the newest snapshot
  status                       snapshot state, pending commits

Layout of $AGENT_PROJECTS_DIR/NAME:
  manifest   what is projected and how (template: agent-project new)
  work/      the agent's tree; git branches snapshot (projections) and main (agent)
  outbox/    submissions ID/ (patches, message, meta) and ID.ready markers
  stage/     host side: the projected files before they are committed
  review/    host side: worktrees of the host repos on branch agent/NAME
  state/     host side: bookkeeping (applied commits)
EOF
}

die() { echo "agent-project: $*" >&2; exit 1; }
note() { echo "agent-project: $*" >&2; }

abs() {
  case $1 in
    /*) printf '%s\n' "$1" ;;
    '~'/*) printf '%s/%s\n' "$HOME" "${1#'~'/}" ;;
    *) printf '%s/%s\n' "$HOME" "$1" ;;
  esac
}

proj_dir() {
  [ -n "${1:-}" ] || die "project name missing"
  local d=$AGENT_PROJECTS_DIR/$1
  [ -f "$d/manifest" ] || die "no manifest in $d (agent-project new $1 creates one)"
  printf '%s\n' "$d"
}

# ---------------------------------------------------------------- manifest

MAP_HOST=(); MAP_DEST=(); FILE_HOST=(); FILE_DEST=(); FILE_FILTER=()
EXCLUDES=(); IGNORES=(); WARM=()

read_manifest() {
  local file=$1 line kind a b rest n=0 i j
  MAP_HOST=(); MAP_DEST=(); FILE_HOST=(); FILE_DEST=(); FILE_FILTER=()
  EXCLUDES=(); IGNORES=(); WARM=()
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line=${line%%#*}
    [ -n "${line// /}" ] || continue
    kind=''; a=''; b=''; rest=''
    read -r kind a b rest <<<"$line"
    case $kind in
      map)
        [ -n "$b" ] || die "manifest line $n: map HOST DEST"
        MAP_HOST+=("$(abs "$a")"); MAP_DEST+=("${b%/}") ;;
      file)
        [ -n "$b" ] || die "manifest line $n: file HOST DEST [FILTER]"
        FILE_HOST+=("$(abs "$a")"); FILE_DEST+=("$b"); FILE_FILTER+=("$rest") ;;
      exclude) [ -n "$a" ] || die "manifest line $n: exclude PATH"; EXCLUDES+=("${a%/}") ;;
      ignore) [ -n "$a" ] || die "manifest line $n: ignore PATTERN"; IGNORES+=("$a") ;;
      warm) [ -n "$a" ] || die "manifest line $n: warm DEST"; WARM+=("${a%/}") ;;
      *) die "manifest line $n: unknown directive '$kind'" ;;
    esac
  done <"$file"
  [ ${#MAP_DEST[@]} -gt 0 ] || die "manifest has no map line"
  for d in "${MAP_DEST[@]}" "${FILE_DEST[@]}"; do
    case $d in
      ''|.|/*|.agent|.agent/*|..|../*|*/..|*/../*) die "manifest: bad destination '$d'" ;;
    esac
  done
  for i in "${!MAP_DEST[@]}"; do
    for j in "${!MAP_DEST[@]}"; do
      [ "$i" = "$j" ] && continue
      case ${MAP_DEST[$j]}/ in "${MAP_DEST[$i]}"/*) die "manifest: map ${MAP_DEST[$i]} contains map ${MAP_DEST[$j]}" ;; esac
    done
    for d in "${FILE_DEST[@]}"; do
      case $d in "${MAP_DEST[$i]}"/*) die "manifest: file $d lies inside map ${MAP_DEST[$i]}" ;; esac
    done
  done
}

# Host repository of a mapped directory: prints "TOPLEVEL PREFIX" or nothing.
host_repo() {
  local top prefix
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 0
  prefix=$(git -C "$1" rev-parse --show-prefix)
  printf '%s %s\n' "$top" "${prefix%/}"
}

# Is work-tree path $1 excluded by the manifest?
excluded() {
  local p=$1 e
  for e in "${EXCLUDES[@]}"; do
    # shellcheck disable=SC2254
    case $p in $e|$e/*) return 0 ;; esac
  done
  return 1
}

# NUL-separated paths on stdin, relative to map $1: pass those not excluded.
filter_excluded() {
  local dest=$1 p
  while IFS= read -r -d '' p; do
    excluded "$dest/$p" || printf '%s\0' "$p"
  done
}

# ------------------------------------------------------------------- new

cmd_new() {
  local name=${1:-}; [ -n "$name" ] || die "usage: agent-project new NAME"
  case $name in *[!A-Za-z0-9._-]*) die "project names: letters, digits, . _ -" ;; esac
  local dir=$AGENT_PROJECTS_DIR/$name
  mkdir -p "$dir"
  [ -e "$dir/manifest" ] && die "$dir/manifest exists"
  cat >"$dir/manifest" <<EOF
# agent-project manifest for $name.  DIRECTIVE ARGS per line, '#' starts a comment.
#
#   map HOST DEST            Copy directory HOST (absolute or relative to ~) to work/DEST.
#                            Inside a git repo only tracked and untracked-unignored files are
#                            copied; nested repos are not followed. The agent's changes under
#                            DEST are applied back to HOST (branch agent/$name of its repo).
#   file HOST DEST [FILTER]  Copy one file, optionally through the shell command FILTER
#                            (stdin -> stdout, run in this directory). Read-only for the agent.
#   exclude PATH             Leave out PATH (a work-tree path, file or directory, glob allowed).
#   ignore PATTERN           Extra git ignore pattern for the agent's work tree (build output).
#   warm DEST                Run 'nix develop' on the projected flake at work/DEST, so the
#                            sandbox finds the dev shell in the store without network.
#
map roam roam
map devel/hs/competences-lite competences-lite
exclude roam/klassen
exclude roam/daily
exclude roam/besprechungen
warm competences-lite
# file roam/klassen/2627_4a/eval/2026-10-23-M.org fixtures/eval.org sed -E 's/Mustermann/Name/'
EOF
  echo "$dir/manifest"
}

cmd_list() {
  local d
  for d in "$AGENT_PROJECTS_DIR"/*/; do
    [ -f "$d/manifest" ] || continue
    printf '%s\n' "$(basename "$d")"
  done
}

# --------------------------------------------------------------- project

# git on the work repository with a detached index and the stage as work tree
sgit() { GIT_DIR=$WORK/.git GIT_WORK_TREE=$STAGE GIT_INDEX_FILE=$STATE/index git "$@"; }

cmd_project() {
  local name=${1:-} dir; dir=$(proj_dir "$name"); shift
  read_manifest "$dir/manifest"
  WORK=$dir/work; STAGE=$dir/stage; STATE=$dir/state
  mkdir -p "$STATE" "$dir/outbox"
  if [ ! -d "$WORK/.git" ]; then
    git init -q -b main "$WORK"
    git -C "$WORK" config user.name "${AGENT_GIT_NAME:-agent}"
    git -C "$WORK" config user.email "${AGENT_GIT_EMAIL:-agent@sandbox}"
  fi
  { printf '%s\n' "$DEFAULT_IGNORES"; printf '%s\n' "${IGNORES[@]}"; } >"$WORK/.git/info/exclude"

  rm -rf "$STAGE"; mkdir -p "$STAGE/.agent"
  local i host dest repo top prefix heads='' ex t

  for i in "${!MAP_HOST[@]}"; do
    host=${MAP_HOST[$i]}; dest=${MAP_DEST[$i]}
    [ -d "$host" ] || die "map: $host is not a directory"
    mkdir -p "$STAGE/$dest"
    repo=$(host_repo "$host")
    if [ -n "$repo" ]; then
      top=${repo%% *}
      # rsync ignores filter rules for --files-from, so excludes are applied here.
      git -C "$host" ls-files -z --cached --others --exclude-standard | filter_excluded "$dest" \
        | rsync -a --from0 --files-from=- --ignore-missing-args "$host/" "$STAGE/$dest/"
      heads+="$dest <- $host @ $(git -C "$top" rev-parse --short HEAD)"
      [ -z "$(git -C "$top" status --porcelain -- "$host")" ] || heads+=" (dirty)"
      heads+=$'\n'
    else
      ex=(--exclude=.git)
      for t in "${EXCLUDES[@]}"; do
        case $t in "$dest"/*) ex+=(--exclude="/${t#"$dest"/}") ;; esac
      done
      rsync -a "${ex[@]}" "$host/" "$STAGE/$dest/"
      heads+="$dest <- $host (not a git repo)"$'\n'
    fi
  done
  for i in "${!FILE_HOST[@]}"; do
    host=${FILE_HOST[$i]}; dest=${FILE_DEST[$i]}
    [ -f "$host" ] || die "file: $host is not a file"
    mkdir -p "$STAGE/$(dirname "$dest")"
    if [ -n "${FILE_FILTER[$i]}" ]; then
      (cd "$dir" && bash -c "${FILE_FILTER[$i]}") <"$host" >"$STAGE/$dest"
    else
      cp "$host" "$STAGE/$dest"
    fi
    heads+="$dest <- $host (file, read-only)"$'\n'
  done

  local n; n=$(($(git -C "$WORK" tag -l 'snapshot/*' | wc -l) + 1))
  printf '%s\n' "$name" >"$STAGE/.agent/project"
  printf '%s\n' "${MAP_DEST[@]}" >"$STAGE/.agent/maps"
  : >"$STAGE/.agent/readonly"
  [ ${#FILE_DEST[@]} -eq 0 ] || printf '%s\n' "${FILE_DEST[@]}" >"$STAGE/.agent/readonly"
  write_agent_readme "$name" >"$STAGE/.agent/README"

  # Compare against the previous snapshot with its own .agent/snapshot in place,
  # so that an unchanged projection is detected.
  local tree parent='' commit
  if parent=$(git -C "$WORK" rev-parse -q --verify refs/heads/snapshot); then
    git -C "$WORK" show "$parent:.agent/snapshot" >"$STAGE/.agent/snapshot" 2>/dev/null || true
  fi
  rm -f "$STATE/index"
  sgit add -A -- .
  tree=$(sgit write-tree)
  if [ -n "$parent" ]; then
    if [ "$tree" = "$(git -C "$WORK" rev-parse "$parent^{tree}")" ]; then
      note "projection unchanged (snapshot $((n - 1)))"
      return 0
    fi
  fi
  # The snapshot number goes into the tree, so write it before the final tree.
  printf 'snapshot %s\n%s\n%s' "$n" "$(date -Iseconds)" "$heads" >"$STAGE/.agent/snapshot"
  sgit add -A -- .agent
  tree=$(sgit write-tree)
  commit=$(printf 'snapshot %s\n\n%s' "$n" "$heads" | sgit commit-tree "$tree" ${parent:+-p "$parent"})
  git -C "$WORK" update-ref refs/heads/snapshot "$commit"
  git -C "$WORK" tag "snapshot/$n" "$commit"
  rm -f "$STATE/index"

  if ! git -C "$WORK" rev-parse -q --verify refs/heads/main >/dev/null; then
    git -C "$WORK" checkout -q -b main snapshot
    note "snapshot $n: work tree created"
  elif [ -z "$(git -C "$WORK" status --porcelain)" ] \
       && [ "$(git -C "$WORK" rev-parse main)" = "$parent" ]; then
    git -C "$WORK" merge -q --ff-only snapshot
    note "snapshot $n: work tree fast-forwarded (agent had nothing pending)"
  else
    note "snapshot $n: the agent has pending work, it rebases with: agent-project sync"
  fi

  for t in "${WARM[@]}"; do
    note "warming dev shell of $t"
    nix develop "path:$STAGE/$t" --command true || note "warming $t failed, the sandbox may need network for its dev shell"
  done
}

write_agent_readme() {
  cat <<EOF
This tree is a projection of parts of Markus's repositories, built by agent-project
(project "$1"). It is a plain git repository: branch 'snapshot' holds the projected
states, branch 'main' is yours. There is no remote and nothing to push to.

- Everything in this tree may be read and sent to the model.
- Commit your work on 'main' in small commits with real messages.
- 'agent-project submit -m "..."' posts the commits since the last submission (or
  since the snapshot) as patches to the outbox. Markus reviews and applies them to
  his repositories, then refreshes the projection.
- 'agent-project status' shows whether a newer snapshot exists; 'agent-project sync'
  rebases your unsubmitted commits onto it. Commits he applied vanish from 'main'
  (they are part of the snapshot now); if he changed them, resolve the conflicts here.
- Only paths listed in .agent/maps flow back. Changes elsewhere are dropped at
  submission time, with a warning.
- Files listed in .agent/readonly are sanitised copies: read them, never change them.
- Build output is ignored through .git/info/exclude.
EOF
}

# ------------------------------------------------------------------- run
#
# The sandbox: bubblewrap with fresh namespaces, an empty home, /nix and
# /run/current-system read-only, an allowlist of /etc, the agent's state,
# the work tree and the outbox. The network stays shared (the agent needs
# its API) unless --no-net. No SSH agent: there are no remotes to reach.


usage_run() {
  cat <<EOF
usage: agent-project run NAME [--agent AGENT] [--no-net] [-v] [-- COMMAND...]

Starts AGENT (default $SB_DEFAULT_AGENT; configured: ${!SB_AGENT_CMD[*]}) in a
sandbox on the work tree of project NAME. COMMAND replaces the agent's command
but keeps its state mounts.
EOF
}

cmd_run() {
  local name=${1:-} dir; dir=$(proj_dir "$name"); shift
  local agent=$SB_DEFAULT_AGENT net=1 verbose=0
  while [ $# -gt 0 ]; do
    case $1 in
      --agent) agent=${2:-}; shift 2 ;;
      --no-net) net=0; shift ;;
      -v) verbose=1; shift ;;
      -h|--help) usage_run; return 0 ;;
      --) shift; break ;;
      -*) die "run: unknown option $1" ;;
      *) break ;;
    esac
  done
  [ -n "${SB_AGENT_CMD[$agent]+x}" ] || die "unknown agent $agent (configured: ${!SB_AGENT_CMD[*]})"
  [ $# -gt 0 ] || set -- "${SB_AGENT_CMD[$agent]}"
  [ -d "$dir/work/.git" ] || die "no work tree yet: agent-project project $name"
  mkdir -p "$dir/outbox"

  # Resolve the command outside, where PATH is complete; the store is
  # visible inside, so an absolute store path always works there.
  local cmd=$1; shift
  if resolved=$(command -v "$cmd" 2>/dev/null); then cmd=$resolved; fi

  local args=(
    --die-with-parent
    --unshare-pid --unshare-ipc --unshare-uts --unshare-cgroup-try
    --hostname sandbox
    --proc /proc --dev /dev
    --tmpfs /tmp --tmpfs /run --tmpfs "$HOME"
    --dir "$XDG_RUNTIME_DIR"
    --ro-bind /nix /nix
    --ro-bind /run/current-system /run/current-system
  )
  [ "$net" = 1 ] || args+=(--unshare-net)
  if [ -e /run/opengl-driver ]; then args+=(--ro-bind /run/opengl-driver /run/opengl-driver); fi

  # /etc is an allowlist: NixOS keeps secrets next to harmless files there.
  # Entries are bound through their symlinks so /etc/static stays hidden.
  bind_etc() {
    local p=$1 c
    [ -e "$p" ] || return 0
    if [ -L "$p" ] || [ ! -d "$p" ]; then
      args+=(--ro-bind "$(readlink -f "$p")" "$p")
    else
      for c in "$p"/* "$p"/.[!.]*; do
        if [ -e "$c" ]; then bind_etc "$c"; fi
      done
    fi
  }
  local e; for e in "${SB_ETC[@]}"; do bind_etc "/etc/$e"; done

  local mounted=() p
  for p in "${SB_RO[@]}"; do
    p=$(abs "$p"); [ -e "$p" ] || continue
    args+=(--ro-bind "$(readlink -f "$p")" "$p"); mounted+=("ro $p")
  done
  # shellcheck disable=SC2206
  local state=(${SB_AGENT_STATE[$agent]:-})
  for p in "${SB_RW[@]}" "${state[@]}" "$dir/work" "$dir/outbox"; do
    p=$(abs "$p"); [ -e "$p" ] || continue
    args+=(--bind "$(readlink -f "$p")" "$p"); mounted+=("rw $p")
  done
  args+=(--chdir "$dir/work")

  # Environment: nothing leaks in but what is listed.
  args+=(--clearenv
    --setenv HOME "$HOME" --setenv USER "$USER" --setenv LOGNAME "$USER"
    --setenv SHELL /run/current-system/sw/bin/bash
    --setenv XDG_RUNTIME_DIR "$XDG_RUNTIME_DIR"
    --setenv PATH "$HOME/.nix-profile/bin:/etc/profiles/per-user/$USER/bin:/nix/var/nix/profiles/default/bin:/run/current-system/sw/bin"
    --setenv NIX_SSL_CERT_FILE /etc/ssl/certs/ca-bundle.crt
    --setenv SSL_CERT_FILE /etc/ssl/certs/ca-bundle.crt
    --setenv AGENT_SANDBOX 1 --setenv AGENT_PROJECT "$name")
  local v
  for v in "${SB_PASSENV[@]}"; do
    if [ -n "${!v:-}" ]; then args+=(--setenv "$v" "${!v}"); fi
  done

  # The contract, readable from inside: everything listed here may be read.
  exec 3< <(printf 'agent-project %s: the files visible in this sandbox may be read and shared with the model.\n%s\n' "$name" "$(printf '%s\n' "${mounted[@]}")")
  args+=(--ro-bind-data 3 /run/agent-sandbox)

  if [ "$verbose" = 1 ]; then
    printf 'agent-project: %s\n' "${mounted[@]}" >&2
    printf 'agent-project: agent %s, command %s\n' "$agent" "$cmd" >&2
  fi
  exec bwrap "${args[@]}" -- "$cmd" "$@"
}

# ----------------------------------------------------------------- outbox

newest_submission() {
  local f
  f=$(find "$1" -maxdepth 1 -name '*.ready' -printf '%f\n' | sort | tail -n 1)
  [ -n "$f" ] || return 1
  printf '%s\n' "${f%.ready}"
}

meta() { sed -n "s/^$2: //p" "$1/meta"; }

cmd_show() {
  local name=${1:-} dir; dir=$(proj_dir "$name")
  local id=${2:-}
  [ -n "$id" ] || id=$(newest_submission "$dir/outbox") || die "no submissions"
  [ -f "$dir/outbox/$id/message" ] || die "no submission $id"
  cat "$dir/outbox/$id/message"
  echo
  echo "patches: $dir/outbox/$id/"
}

cmd_watch() {
  local name=${1:-} dir; dir=$(proj_dir "$name"); shift
  local hook=''
  while [ $# -gt 0 ]; do
    case $1 in
      -e) hook=$2; shift 2 ;;
      *) die "watch: unknown argument $1" ;;
    esac
  done
  local outbox=$dir/outbox id first
  mkdir -p "$outbox"
  for f in "$outbox"/*.ready; do
    [ -e "$f" ] || continue
    id=$(basename "${f%.ready}")
    [ -f "$dir/state/applied/$id.done" ] && continue
    echo "pending: submission $id: $(sed -n '1p' "$outbox/$id/message")"
  done
  echo "watching $outbox"
  inotifywait -m -q -e moved_to -e close_write --format '%f' "$outbox" | while IFS= read -r f; do
    case $f in *.ready) ;; *) continue ;; esac
    id=${f%.ready}
    first=$(sed -n '1p' "$outbox/$id/message" 2>/dev/null || true)
    printf '%s  submission %s: %s\n' "$(date +%H:%M)" "$id" "$first"
    notify-send "agent-project $name" "submission $id: $first" || true
    if [ -n "$hook" ]; then "$hook" "$outbox/$id" || note "hook failed for $id"; fi
  done
}

# ------------------------------------------------------------------ apply

cmd_apply() {
  local name=${1:-} dir; dir=$(proj_dir "$name"); shift
  local id='' cont=0
  while [ $# -gt 0 ]; do
    case $1 in
      --continue) cont=1; shift ;;
      -*) die "apply: unknown option $1" ;;
      *) id=$1; shift ;;
    esac
  done
  read_manifest "$dir/manifest"
  local work=$dir/work outbox=$dir/outbox
  [ -n "$id" ] || id=$(newest_submission "$outbox") || die "no submissions"
  [ -f "$outbox/$id/meta" ] || die "no submission $id"
  local from to; from=$(meta "$outbox/$id" from); to=$(meta "$outbox/$id" to)
  mkdir -p "$dir/state/applied"
  local done_file=$dir/state/applied/$id
  touch "$done_file"

  # maps grouped by host repository
  local i repo top prefix
  local -a tops=() prefixes=()
  for i in "${!MAP_HOST[@]}"; do
    repo=$(host_repo "${MAP_HOST[$i]}")
    [ -n "$repo" ] || die "map ${MAP_DEST[$i]}: ${MAP_HOST[$i]} is not in a git repository, apply its patches by hand"
    tops+=("${repo%% *}"); prefixes+=("${repo#* }")
  done
  local -A wt_of=()
  for top in "${tops[@]}"; do
    [ -n "${wt_of[$top]:-}" ] && continue
    local wt; wt=$dir/review/$(basename "$top")
    if [ ! -d "$wt/.git" ] && [ ! -f "$wt/.git" ]; then
      mkdir -p "$dir/review"
      if git -C "$top" rev-parse -q --verify "refs/heads/agent/$name" >/dev/null; then
        git -C "$top" worktree add -q "$wt" "agent/$name"
      else
        git -C "$top" worktree add -q -b "agent/$name" "$wt" HEAD
      fi
      note "review worktree $wt on branch agent/$name"
    fi
    [ -z "$(git -C "$wt" status --porcelain)" ] || die "review worktree $wt is not clean"
    wt_of[$top]=$wt
  done

  local -a commits
  mapfile -t commits < <(git -C "$work" rev-list --reverse "$from..$to")
  [ ${#commits[@]} -gt 0 ] || die "submission $id has no commits"
  local c f patch=$dir/state/patch.tmp touched readonly_hit unmapped
  mapfile -t readonly_list < <(git -C "$work" show "$to:.agent/readonly" 2>/dev/null || true)
  for c in "${commits[@]}"; do
    if grep -qx "$c" "$done_file"; then continue; fi
    if [ "$cont" = 1 ]; then
      echo "$c" >>"$done_file"; cont=0
      note "$(git -C "$work" log -1 --format='%h %s' "$c"): marked as applied by hand"
      continue
    fi
    note "applying $(git -C "$work" log -1 --format='%h %s' "$c")"
    mapfile -t touched < <(git -C "$work" diff-tree --no-commit-id --name-only -r "$c")
    readonly_hit=''; unmapped=''
    for f in "${touched[@]}"; do
      for r in "${readonly_list[@]}"; do [ "$f" = "$r" ] && readonly_hit+=" $f"; done
      local hit=0
      for d in "${MAP_DEST[@]}"; do case $f in "$d"/*) hit=1 ;; esac; done
      [ $hit = 1 ] || unmapped+=" $f"
    done
    [ -z "$readonly_hit" ] || die "commit $c changes read-only files:$readonly_hit"
    [ -z "$unmapped" ] || note "  dropping changes outside the maps:$unmapped"

    local -A applied_in=()
    for i in "${!MAP_DEST[@]}"; do
      top=${tops[$i]}; prefix=${prefixes[$i]}; wt=${wt_of[$top]}
      git -C "$work" diff --binary --relative="${MAP_DEST[$i]}/" "$c^" "$c" -- "${MAP_DEST[$i]}" >"$patch"
      [ -s "$patch" ] || continue
      if ! git -C "$wt" apply --3way --index ${prefix:+--directory="$prefix"} "$patch"; then
        cat >&2 <<EOF
agent-project: conflict in $wt
  Resolve it there, commit (message in $dir/state/message.tmp), then
    agent-project apply $name $id --continue
EOF
        git -C "$work" log -1 --format=%B "$c" >"$dir/state/message.tmp"
        exit 1
      fi
      applied_in[$top]=1
    done
    for top in "${!applied_in[@]}"; do
      wt=${wt_of[$top]}
      if git -C "$wt" diff --cached --quiet; then
        note "  nothing to commit in $top (already applied there)"
        continue
      fi
      git -C "$work" log -1 --format=%B "$c" >"$dir/state/message.tmp"
      GIT_AUTHOR_NAME=$(git -C "$work" log -1 --format=%an "$c") \
      GIT_AUTHOR_EMAIL=$(git -C "$work" log -1 --format=%ae "$c") \
      GIT_AUTHOR_DATE=$(git -C "$work" log -1 --format=%aI "$c") \
        git -C "$wt" commit -q -F "$dir/state/message.tmp"
    done
    echo "$c" >>"$done_file"
  done
  rm -f "$patch" "$dir/state/message.tmp"
  touch "$done_file.done"
  echo "submission $id applied. Review and merge branch agent/$name:"
  for top in "${!wt_of[@]}"; do
    echo "  $top  (worktree ${wt_of[$top]})"
  done
  echo "then refresh the projection: agent-project project $name"
}

# ----------------------------------------------------------------- status

cmd_status_host() {
  local name=$1 dir; dir=$(proj_dir "$name")
  local work=$dir/work
  if [ ! -d "$work/.git" ]; then echo "not projected yet"; return 0; fi
  echo "work: $work"
  git -C "$work" log -1 --format='snapshot: %s (%ci)' snapshot
  local pend; pend=$(git -C "$work" rev-list --count "$(git -C "$work" merge-base main snapshot)..main")
  echo "agent: $pend unsubmitted commit(s) on main"
  local f id
  for f in "$dir/outbox"/*.ready; do
    [ -e "$f" ] || continue
    id=$(basename "${f%.ready}")
    if [ -f "$dir/state/applied/$id.done" ]; then printf 'submission %s: applied  ' "$id"
    elif [ -s "$dir/state/applied/$id" ]; then printf 'submission %s: partly applied  ' "$id"
    else printf 'submission %s: PENDING  ' "$id"; fi
    sed -n '1p' "$dir/outbox/$id/message"
  done
  local wt
  for wt in "$dir"/review/*/; do
    [ -e "$wt" ] || continue
    echo "review: $wt $(git -C "$wt" log -1 --format='%h %s')"
  done
}

# ------------------------------------------------------------- agent side

work_root() {
  local top
  top=$(git rev-parse --show-toplevel 2>/dev/null) || die "not inside a git work tree"
  [ -f "$top/.agent/project" ] || die "$top is not an agent-project work tree"
  printf '%s\n' "$top"
}

cmd_status_agent() {
  local top; top=$(work_root)
  local base tip
  base=$(git -C "$top" merge-base HEAD snapshot); tip=$(git -C "$top" rev-parse snapshot)
  echo "project: $(cat "$top/.agent/project")"
  echo "on: $(git -C "$top" log -1 --format='%s' "$base")"
  if [ "$base" != "$tip" ]; then
    echo "NEWER SNAPSHOT: $(git -C "$top" log -1 --format='%s' "$tip"), run: agent-project sync"
  fi
  local last; last=$(git -C "$top" tag -l 'submit/*' | sort | tail -n 1)
  local from=$base
  if [ -n "$last" ] && git -C "$top" merge-base --is-ancestor "$last" HEAD && git -C "$top" merge-base --is-ancestor "$base" "$last"; then
    from=$last; echo "last submission: $last"
  fi
  echo "unsubmitted commits: $(git -C "$top" rev-list --count "$from..HEAD")"
  [ -z "$(git -C "$top" status --porcelain)" ] || echo "uncommitted changes present"
}

cmd_sync() {
  local top; top=$(work_root)
  local base tip
  base=$(git -C "$top" merge-base HEAD snapshot); tip=$(git -C "$top" rev-parse snapshot)
  if [ "$base" = "$tip" ]; then echo "already on the newest snapshot"; return 0; fi
  git -C "$top" rebase --autostash --empty=drop --onto snapshot "$base"
  echo "now on: $(git -C "$top" log -1 --format='%s' snapshot)"
}

cmd_submit() {
  local msg=''
  while [ $# -gt 0 ]; do
    case $1 in
      -m) msg=${2:-}; shift 2 ;;
      *) die "submit: unknown argument $1" ;;
    esac
  done
  [ -n "$msg" ] || die "submit: -m MESSAGE is required"
  local top; top=$(work_root)
  local outbox; outbox=$(dirname "$top")/outbox
  [ -d "$outbox" ] || die "outbox $outbox is missing"
  local base tip last from
  base=$(git -C "$top" merge-base HEAD snapshot); tip=$(git -C "$top" rev-parse snapshot)
  [ "$base" = "$tip" ] || die "a newer snapshot exists, run: agent-project sync"
  from=$base
  for last in $(git -C "$top" tag -l 'submit/*' | sort -r); do
    if git -C "$top" merge-base --is-ancestor "$last" HEAD && git -C "$top" merge-base --is-ancestor "$base" "$last"; then
      from=$last; break
    fi
  done
  local head; head=$(git -C "$top" rev-parse HEAD)
  [ "$(git -C "$top" rev-list --count "$from..$head")" -gt 0 ] || die "nothing to submit (no commits since $from)"
  [ -z "$(git -C "$top" status --porcelain)" ] || note "warning: uncommitted changes are not submitted"

  local f hit d bad='' unmapped=''
  local -a ro_list maps_list
  mapfile -t ro_list <"$top/.agent/readonly"
  mapfile -t maps_list <"$top/.agent/maps"
  while IFS= read -r f; do
    for d in "${ro_list[@]}"; do [ "$f" = "$d" ] && bad+=" $f"; done
    hit=0
    for d in "${maps_list[@]}"; do case $f in "$d"/*) hit=1 ;; esac; done
    [ $hit = 1 ] || unmapped+=" $f"
  done < <(git -C "$top" diff --name-only "$from" "$head")
  [ -z "$bad" ] || die "read-only files changed, undo that first:$bad"
  [ -z "$unmapped" ] || note "warning: changes outside the maps will be dropped:$unmapped"

  local n id
  n=$(($(find "$outbox" -maxdepth 1 -name '*.ready' | wc -l) + 1))
  id=$(printf '%03d' "$n")
  while [ -e "$outbox/$id" ] || [ -e "$outbox/$id.ready" ]; do n=$((n + 1)); id=$(printf '%03d' "$n"); done
  mkdir -p "$outbox/$id"
  git -C "$top" format-patch -q --binary -o "$outbox/$id" "$from..$head"
  git -C "$top" tag "submit/$id" "$head"
  {
    echo "from: $from"
    echo "to: $head"
    echo "base: $(git -C "$top" describe --tags --exact-match "$base" 2>/dev/null || echo "$base")"
  } >"$outbox/$id/meta"
  {
    printf '%s\n\n' "$msg"
    echo "submission $id of $(cat "$top/.agent/project"), on $(git -C "$top" log -1 --format=%s "$base")"
    [ -z "$unmapped" ] || echo "dropped (outside the maps):$unmapped"
    echo
    git -C "$top" log --format='  %h %s' "$from..$head"
    echo
    git -C "$top" diff --stat "$from" "$head"
  } >"$outbox/$id/message"
  printf '%s\n' "$id" >"$outbox/.$id.tmp"
  mv "$outbox/.$id.tmp" "$outbox/$id.ready"
  echo "submission $id posted ($(git -C "$top" rev-list --count "$from..$head") commits)"
}

# ------------------------------------------------------------------- main

[ $# -gt 0 ] || { usage >&2; exit 2; }
cmd=$1; shift
case $cmd in
  new) cmd_new "$@" ;;
  list) cmd_list "$@" ;;
  project) cmd_project "$@" ;;
  run) cmd_run "$@" ;;
  watch) cmd_watch "$@" ;;
  show) cmd_show "$@" ;;
  apply) cmd_apply "$@" ;;
  status) if [ $# -gt 0 ]; then cmd_status_host "$@"; else cmd_status_agent; fi ;;
  submit) cmd_submit "$@" ;;
  sync) cmd_sync "$@" ;;
  -h|--help|help) usage ;;
  *) die "unknown command $cmd (try --help)" ;;
esac
