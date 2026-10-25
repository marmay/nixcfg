{ config, lib, pkgs, ... }:
# agent-project: projected working copies for AI coding agents, run in a
# bubblewrap sandbox.
#
# The agent never sees my repositories. ~/agent/NAME/manifest lists which
# parts of them are copied into ~/agent/NAME/work, a throwaway git repository
# whose branch `snapshot` holds the projections and whose branch `main` is
# the agent's. Patches flow back through ~/agent/NAME/outbox and are applied
# on a review branch of my repositories. See agent-project.sh and README.org.
#
# `agent-project run NAME` starts the agent in a sandbox that sees the work
# tree, the outbox, the agent's own state (per agent, below), /nix and an
# allowlist of /etc; nothing else of my home. The allowlist is a contract,
# not a security boundary: what is mounted may be read and sent to the
# model, what is not mounted cannot be read by accident.
let
  cfg = config.profiles.agentSandbox;
  listArg = xs: lib.concatMapStringsSep " " lib.escapeShellArg xs;
  agentArgs = lib.concatStringsSep "\n" (lib.mapAttrsToList (name: a: ''
    SB_AGENT_CMD[${lib.escapeShellArg name}]=${lib.escapeShellArg a.command}
    SB_AGENT_STATE[${lib.escapeShellArg name}]=${lib.escapeShellArg (lib.concatStringsSep " " a.state)}
  '') cfg.agents);
  project = pkgs.writeShellApplication {
    name = "agent-project";
    runtimeInputs = [
      pkgs.bubblewrap pkgs.git pkgs.rsync pkgs.inotify-tools pkgs.libnotify
      pkgs.coreutils pkgs.findutils pkgs.gnused pkgs.gnugrep
    ];
    text = ''
      # Sandbox configuration from the Nix module profiles.agentSandbox.
      SB_CONFIGURED=1
      SB_RW=(${listArg cfg.readWrite})
      SB_RO=(${listArg cfg.readOnly})
      SB_ETC=(${listArg cfg.etcEntries})
      SB_PASSENV=(${listArg cfg.passEnv})
      SB_DEFAULT_AGENT=${lib.escapeShellArg cfg.defaultAgent}
      declare -A SB_AGENT_CMD=() SB_AGENT_STATE=()
      ${agentArgs}
    '' + builtins.readFile ./agent-project.sh;
  };
in
{
  options.profiles.agentSandbox = {
    enable = lib.mkEnableOption "agent-project: sandboxed projected working copies for AI coding agents";
    agents = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          command = lib.mkOption {
            type = lib.types.str;
            description = "Command started by `agent-project run` for this agent.";
          };
          state = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "This agent's state (absolute or relative to home), mounted read-write. Missing paths are skipped.";
          };
        };
      });
      description = "Agents that can be run; `agent-project run NAME --agent AGENT`.";
      default = {
        claude = { command = "claude"; state = [ ".claude" ".claude.json" ]; };  # settings, login, memory, sessions
        vibe = { command = "vibe"; state = [ ".vibe" ]; };
        bash = { command = "bash"; };                                            # look around
      };
    };
    defaultAgent = lib.mkOption {
      type = lib.types.str;
      default = "claude";
      description = "Agent used when `agent-project run` is given none.";
    };
    readWrite = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Shared state mounted read-write for every agent. Missing paths are skipped.";
      default = [ ".cache/nix" ];   # flake evaluation cache, nothing secret
    };
    readOnly = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Paths mounted read-only. Missing ones are skipped.";
      default = [
        ".nix-profile" ".local/state/nix" ".config/nix" ".config/nixpkgs"   # nix + allowUnfree
        ".config/git" ".bashrc" ".profile"
      ];
    };
    etcEntries = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Entries of /etc made visible (files, or directories bound file by file).";
      default = [
        "passwd" "group" "hosts" "hostname" "resolv.conf" "nsswitch.conf" "host.conf" "gai.conf"
        "protocols" "services" "localtime" "zoneinfo" "locale.conf" "os-release" "lsb-release"
        "ssl" "pki" "nix" "profiles" "bashrc" "profile" "inputrc" "terminfo" "fonts" "shells"
        "xdg" "man_db.conf"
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
      default = project;
      description = "The agent-project tool.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];
  };
}
