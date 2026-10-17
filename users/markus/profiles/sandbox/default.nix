{ config, lib, pkgs, ... }:
# agent-sandbox: run an AI coding agent (Claude Code, Mistral Vibe, ...) inside
# a bubblewrap sandbox that sees an allowlist of my files and nothing else.
#
# The list below is a contract, not a security boundary: whatever is mounted
# may be read and sent to the model, whatever is not mounted cannot be read
# by accident. /nix/store is mounted read-only, so the sandbox has every
# program of this system; only state (home, /etc, /run) is filtered. Paths
# keep their names inside, so the agents' per-project state stays valid.
#
#   agent-sandbox claude                       # agent found on PATH
#   agent-sandbox nix run nixpkgs#claude-code  # or run through nix
#   agent-sandbox --ro ~/tmp/org-sanitised -- claude
#   agent-sandbox -- bash                      # look around
let
  cfg = config.profiles.agentSandbox;
  listArg = xs: lib.concatMapStringsSep " " lib.escapeShellArg xs;
  script = pkgs.writeShellApplication {
    name = "agent-sandbox";
    runtimeInputs = [ pkgs.bubblewrap pkgs.coreutils ];
    text = ''
      rw=(${listArg cfg.readWrite})
      ro=(${listArg cfg.readOnly})
      etc=(${listArg cfg.etcEntries})
      passenv=(${listArg cfg.passEnv})
      net=1 ssh=1 verbose=0

      usage() {
        cat <<USAGE
      usage: agent-sandbox [OPTIONS] [--] COMMAND [ARGS...]

      Runs COMMAND in a bubblewrap sandbox that only sees the configured
      allowlist of files (see the Nix module profiles.agentSandbox).

        --rw PATH    additionally mount PATH read-write (repeatable)
        --ro PATH    additionally mount PATH read-only (repeatable)
        --no-net     no network
        --no-ssh     do not pass the SSH agent socket
        -v           print the mount list before starting

      Default mounts, read-write: ''${rw[*]}
      Default mounts, read-only:  ''${ro[*]}
      USAGE
      }

      while [ $# -gt 0 ]; do
        case $1 in
          --rw) rw+=("$2"); shift 2 ;;
          --ro) ro+=("$2"); shift 2 ;;
          --no-net) net=0; shift ;;
          --no-ssh) ssh=0; shift ;;
          -v) verbose=1; shift ;;
          -h|--help) usage; exit 0 ;;
          --) shift; break ;;
          -*) echo "agent-sandbox: unknown option $1" >&2; usage >&2; exit 2 ;;
          *) break ;;
        esac
      done
      [ $# -gt 0 ] || { usage >&2; exit 2; }

      # Resolve the command outside, where PATH is complete; the store is
      # visible inside, so an absolute store path always works there.
      cmd=$1; shift
      if resolved=$(command -v "$cmd" 2>/dev/null); then cmd=$resolved; fi

      abs() { case $1 in /*) printf '%s\n' "$1" ;; *) printf '%s/%s\n' "$HOME" "$1" ;; esac; }

      args=(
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

      # /etc is an allowlist: NixOS keeps secrets next to harmless files
      # there (wpa_supplicant, ipsec.secrets, NetworkManager, host keys).
      # Entries are bound through their symlinks so /etc/static stays hidden.
      # A symlink (file or directory) is bound as a whole through its target;
      # only real directories are walked, so a symlinked tree costs one mount.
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
      for e in "''${etc[@]}"; do bind_etc "/etc/$e"; done

      mounted=()
      for p in "''${ro[@]}"; do
        p=$(abs "$p"); [ -e "$p" ] || continue
        args+=(--ro-bind "$(readlink -f "$p")" "$p"); mounted+=("ro $p")
      done
      for p in "''${rw[@]}"; do
        p=$(abs "$p"); [ -e "$p" ] || continue
        args+=(--bind "$(readlink -f "$p")" "$p"); mounted+=("rw $p")
      done
      if [ "$ssh" = 1 ] && [ -n "''${SSH_AUTH_SOCK:-}" ] && [ -S "$SSH_AUTH_SOCK" ]; then
        args+=(--ro-bind "$SSH_AUTH_SOCK" "$SSH_AUTH_SOCK"); mounted+=("ssh-agent $SSH_AUTH_SOCK")
      fi

      # Stay in the current directory if it is visible inside, else go home.
      cwd=$HOME
      for m in "''${mounted[@]}"; do
        p=''${m#* }
        case "$PWD/" in "$p"/*) cwd=$PWD ;; esac
      done
      args+=(--chdir "$cwd")

      # Environment: nothing leaks in but what is listed.
      args+=(--clearenv
        --setenv HOME "$HOME" --setenv USER "$USER" --setenv LOGNAME "$USER"
        --setenv SHELL /run/current-system/sw/bin/bash
        --setenv XDG_RUNTIME_DIR "$XDG_RUNTIME_DIR"
        --setenv PATH "$HOME/.nix-profile/bin:/etc/profiles/per-user/$USER/bin:/nix/var/nix/profiles/default/bin:/run/current-system/sw/bin"
        --setenv NIX_SSL_CERT_FILE /etc/ssl/certs/ca-bundle.crt
        --setenv SSL_CERT_FILE /etc/ssl/certs/ca-bundle.crt
        --setenv AGENT_SANDBOX 1)
      for v in "''${passenv[@]}"; do
        if [ -n "''${!v:-}" ]; then args+=(--setenv "$v" "''${!v}"); fi
      done
      if [ "$ssh" = 1 ] && [ -n "''${SSH_AUTH_SOCK:-}" ]; then args+=(--setenv SSH_AUTH_SOCK "$SSH_AUTH_SOCK"); fi

      # The contract, readable from inside: everything listed here may be read.
      exec 3< <(printf 'agent-sandbox: the files visible in this sandbox may be read and shared with the model.\n%s\n' "$(printf '%s\n' "''${mounted[@]}")")
      args+=(--ro-bind-data 3 /run/agent-sandbox)

      if [ "$verbose" = 1 ]; then
        printf 'agent-sandbox: %s\n' "''${mounted[@]}" >&2
        printf 'agent-sandbox: cwd %s, command %s\n' "$cwd" "$cmd" >&2
      fi
      exec bwrap "''${args[@]}" -- "$cmd" "$@"
    '';
  };
in
{
  options.profiles.agentSandbox = {
    enable = lib.mkEnableOption "bubblewrap sandbox for AI coding agents";
    readWrite = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Paths (absolute or relative to home) mounted read-write. Missing ones are skipped.";
      default = [
        "devel" "roam"
        ".claude" ".claude.json"   # Claude Code: settings, login, memory, sessions
        ".vibe"                    # Mistral Vibe
        ".cache/nix"               # flake evaluation cache, nothing secret
      ];
    };
    readOnly = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Paths mounted read-only. Missing ones are skipped.";
      default = [
        ".nix-profile" ".local/state/nix" ".config/nix" ".config/nixpkgs"   # nix + allowUnfree
        ".config/git" ".bashrc" ".profile"
        ".ssh/config" ".ssh/known_hosts"
      ];
    };
    etcEntries = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Entries of /etc made visible (files, or directories bound file by file).";
      default = [
        "passwd" "group" "hosts" "hostname" "resolv.conf" "nsswitch.conf" "host.conf" "gai.conf"
        "protocols" "services" "localtime" "zoneinfo" "locale.conf" "os-release" "lsb-release"
        "ssl" "pki" "nix" "profiles" "bashrc" "profile" "inputrc" "terminfo" "fonts" "shells"
        "xdg" "man_db.conf" "ssh/ssh_config" "ssh/ssh_known_hosts"
      ];
    };
    passEnv = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Environment variables passed through unchanged.";
      default = [
        "TERM" "COLORTERM" "TERMINFO" "LANG" "LC_ALL" "LC_MESSAGES" "LC_TIME" "EDITOR"
        "NIX_PATH" "NIX_PROFILES" "NIX_USER_PROFILE_DIR" "NIXPKGS_ALLOW_UNFREE"
      ];
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = script;
      description = "The agent-sandbox wrapper.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];
  };
}
