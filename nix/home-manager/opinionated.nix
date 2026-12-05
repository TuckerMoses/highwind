# The opinionated set: a second Home Manager module, beside the unopinionated one and not part
# of it. Nothing in homeManagerModules.default or lib.mkHome imports this file; a closure opts in:
#
#   mkHome "alice" "x86_64-linux" {
#     imports = [ highwind.homeManagerModules.opinionated ];
#     highwind.opinionated.enable = true;
#     highwind.skills.vault.enable = false;                 # any one skill can be switched off
#     highwind.opinionated.packages.hardware.enable = true;  # a tool group (general is on)
#     highwind.opinionated.packages.exclude = [ "yazi" ];    # one tool of a group it took
#   }
#
# Two halves, each behind highwind.opinionated.enable:
#
# - Skills (highwind.opinionated.skills.enable, on): sets highwind.skills entries
#   (nix/home-manager/skills.nix), which link folders. A linked plugin loads whole, hooks and MCP
#   servers included; none of these five ships any. The sources are flake inputs of highwind,
#   none of them a flake (see flake.nix). A closure that wants a source to move without a
#   highwind bump pins it itself and makes highwind follow:
#     inputs.claude-materia = { url = "github:TuckerMoses/claude-materia"; flake = false; };
#     inputs.highwind.inputs.claude-materia.follows = "claude-materia";
#
# - Tools (highwind.opinionated.packages): the lists in ./opinionated/, one file per group, read
#   by the same reader as highwind.packageLists (nix/lib/package-lists.nix). Exclusion lives here
#   and not in highwind.packageLists, because these are the only lists a closure cannot edit:
#   for its own lists, deleting the line is the exclusion.
#
# This is the one file where the public-tree rule is relaxed: it may name these public skill
# repositories and the owner's choice of tools (docs/machine-closures.md, "Skill sets").
self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.highwind.opinionated;
  src = self.inputs;
  # The lists' unstable. lines (unstable.uv) resolve on any pkgs: lib.mkHome's carries unstable,
  # and elsewhere (plain nixpkgs, the NixOS option highwind.users) highwind's own
  # nixpkgs-unstable stands in.
  read =
    args:
    import ../lib/package-lists.nix { inherit lib; } (
      {
        inherit pkgs;
        unstable = src.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
      }
      // args
    );

  # ── Tool groups ────────────────────────────────────────────────────────────
  # Name, list file, and whether the group is on when the set is.
  groups = {
    general = {
      file = ./opinionated/general.txt;
      default = true;
      what = "command-line tools for every machine";
    };
    hardware = {
      file = ./opinionated/hardware.txt;
      default = false;
      what = "embedded and hardware work (arm-none-eabi, OpenOCD, ST-Link, ...)";
    };
  };
  on = lib.filterAttrs (g: _: cfg.packages.${g}.enable) groups;
  results = lib.mapAttrs (
    _: g:
    read {
      files = [ g.file ];
      inherit (cfg.packages) exclude;
    }
  ) on;
  all = lib.attrValues results;
  excludedSomewhere = lib.concatMap (r: r.excluded) all;
  unknownExcludes = lib.filter (a: !lib.elem a excludedSomewhere) cfg.packages.exclude;

  # The closure's own lists naming what the set already provides: the line can go.
  own = read {
    files = config.highwind.packageLists;
  };
  doubled = lib.filter (a: cfg.packages.provided ? ${a}) own.attrs;
in
{
  options.highwind.opinionated = {
    enable = lib.mkEnableOption ''
      the opinionated set: its skills (the owner's claude-materia and vault, Anthropic's
      skill-creator and frontend-design, and Matt Pocock's skills, each pinned in highwind's
      flake.lock and each switchable with highwind.skills.<name>.enable = false) and its tool
      groups (highwind.opinionated.packages)
    '';
    git.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Configure git in ~/.config/git/config: delta as its pager, histogram diffs, and the aliases
        lg, recent and undo. It names no one (the identity stays in ~/.gitconfig, which git reads
        after this file, so it wins on any key both set) and installs no git of its own.
      '';
    };
    claude.statusLine.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Place a Claude Code status line script at ~/.claude/statusline-command.sh (herdr agent
        name, folder, git state, context use, model). Claude Code runs it only once
        ~/.claude/settings.json, which highwind does not manage, has the statusLine entry shown in
        the script's header. Off on a machine where something else places that file.
      '';
    };
    skills.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Link the opinionated skill set. Off, the set gives tools only (for a machine whose skills
        are still installed some other way).
      '';
    };
    packages =
      lib.mapAttrs (name: g: {
        enable = lib.mkOption {
          type = lib.types.bool;
          inherit (g) default;
          description = "Install the opinionated tool group `${name}`: ${g.what}.";
        };
      }) groups
      // {
        exclude = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [ "yazi" ];
          description = ''
            Attributes, as their lines in the groups' lists name them (`yazi`, `unstable.uv`), to
            leave out although a group this machine takes lists them. One that no enabled group
            lists is an error, so a typo does not go unnoticed.
          '';
        };
        provided = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          readOnly = true;
          description = ''
            What the tool groups install here, attribute to group, after exclusions (read by
            highwind-pkg).
          '';
        };
      };
  };

  config = lib.mkMerge [
    {
      highwind.opinionated.packages.provided =
        if cfg.enable then
          lib.foldl' (acc: g: acc // lib.genAttrs results.${g}.attrs (_: g)) { } (lib.attrNames results)
        else
          { };
    }

    # ── git ────────────────────────────────────────────────────────────────────
    # ~/.config/git/config, read before ~/.gitconfig: a machine's own identity and settings there
    # keep winning. package = null: the machine's git stays the one on PATH (on macOS, Apple's).
    # ── Claude Code status line ────────────────────────────────────────────────
    # Only the script: the statusLine entry belongs to ~/.claude/settings.json, which Claude Code
    # rewrites itself, so it stays out of Nix. jq and git come from the base's tools (on a Mac,
    # git is the machine's own).
    (lib.mkIf (cfg.enable && cfg.claude.statusLine.enable) {
      home.file.".claude/statusline-command.sh" = {
        source = ./opinionated/claude-statusline.sh;
        executable = true;
      };
    })

    (lib.mkIf (cfg.enable && cfg.git.enable) {
      programs.git = {
        enable = true;
        package = null;
        settings = {
          diff.algorithm = "histogram";
          diff.colorMoved = "default";
          merge.conflictStyle = "zdiff3";
          rerere.enabled = true;
          fetch.prune = true;
          push.autoSetupRemote = true;
          branch.sort = "-committerdate";
          alias = {
            lg = "log --graph --oneline --decorate";
            recent = "branch --sort=-committerdate --format=%(committerdate:relative)%09%(refname:short)";
            undo = "reset --soft HEAD~1";
          };
        };
      };
      programs.delta = {
        enable = true;
        enableGitIntegration = true;
        options = {
          navigate = true;
          line-numbers = true;
        };
      };
    })

    (lib.mkIf (cfg.enable && cfg.skills.enable) {
      highwind.skills = {
        # Plugin folders (they hold .claude-plugin/plugin.json), loaded as <name>@skills-dir.
        claude-materia.source = lib.mkDefault src.claude-materia;
        vault.source = lib.mkDefault (src.claude-materia + "/plugins/vault");
        skill-creator.source = lib.mkDefault (src.claude-plugins-official + "/plugins/skill-creator");
        frontend-design.source = lib.mkDefault (src.claude-plugins-official + "/plugins/frontend-design");
        # The repo root is the plugin; its plugin.json lists the skills it exposes, so the repo's
        # in-progress, deprecated and misc folders do not load.
        mattpocock-skills.source = lib.mkDefault src.mattpocock-skills;
      };
    })

    (lib.mkIf cfg.enable {
      # Low priority: where a tool of the set and the base's own tools ship the same file (on
      # Linux, gcc-arm-embedded and the base's gcc both have man7/fsf-funding.7.gz), the base's
      # copy wins instead of the build failing. Only meta changes; no store path moves.
      home.packages = map lib.lowPrio (lib.concatMap (r: r.packages) all);
      assertions =
        map (message: {
          assertion = false;
          message = "highwind.opinionated.packages: ${message}";
        }) (lib.concatMap (r: r.errors) all)
        ++ map (a: {
          assertion = false;
          message = "highwind.opinionated.packages.exclude: ${a} is not in any enabled group (${lib.concatStringsSep ", " (lib.attrNames on)}); nothing to exclude.";
        }) unknownExcludes;
      warnings =
        map (w: "highwind.opinionated.packages: ${w}") (lib.concatMap (r: r.warnings) all)
        ++ map (
          a:
          "highwind.packageLists: ${a} is also in the opinionated group ${cfg.packages.provided.${a}}; its line in the closure's list can go."
        ) doubled;
    })
  ];
}
