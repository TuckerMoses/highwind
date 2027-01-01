# Places highwind's configs and tools for one user (docs/design/nix-dotfiles.md, section 5).
#
# Takes the flake's self: packages come from self.packages, never from an overlay set here,
# which errors under home-manager.useGlobalPkgs.
self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.highwind;
  skills = import ./skills.nix { inherit self lib config; };
  d = self.packages.${pkgs.stdenv.hostPlatform.system};
  checkoutMode = cfg.linkMode == "checkout";
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  # On macOS the user's own compilers, git, python3 and BSD commands stay first on PATH.
  tools = if isDarwin then d.tools.override { standalone = false; } else d.tools;

  # herdr-plugins reads its pins from the checkout, or from bootstrap.sh alone in store mode
  # (where `update` refuses, as it does in a worktree).
  scripts = if checkoutMode then d.scripts.override { highwindDir = cfg.checkout; } else d.scripts;
  scriptNames = [
    "herdr-summarize"
    "herdr-recent"
    "herdr-login-warning"
    "herdr-plugins"
    "herdr-move"
  ];

  # lazy.nvim and LazyVim rewrite these, so they are copied in by the activation step below.
  nvimCopied = [
    ".config/nvim/lazy-lock.json"
    ".config/nvim/lazyvim.json"
  ];
  configFiles = lib.filter (f: !(lib.elem f.rel nvimCopied)) d.home-tree.files;

  # ── Interactive shell ──────────────────────────────────────────────────────
  # herdr starts new panes with [terminal] default_shell, else $SHELL; Ghostty starts
  # `command`, else the login shell. Store mode places copies of their configs with one setting
  # appended, so the login shell (and so SSH) can stay another shell. The repo files, which Stow
  # links on machines whose login shell is zsh already, are unchanged.
  herdrConfig = ".config/herdr/config.toml";
  ghosttyConfig = ".config/ghostty/config";
  shellPath = lib.getExe cfg.interactiveShell;
  withShell =
    rel:
    pkgs.runCommand "highwind-${baseNameOf rel}-shell" { } (
      if rel == herdrConfig then
        ''
          # A second [terminal] table would make the file invalid TOML.
          if grep -q '^[[:space:]]*\[terminal\]' ${d.home-tree}/${rel}; then
            echo "${rel} has a [terminal] table; set default_shell there instead" >&2; exit 1
          fi
          { cat ${d.home-tree}/${rel}; printf '\n# highwind.interactiveShell\n[terminal]\ndefault_shell = "%s"\n' ${shellPath}; } > $out
        ''
      else
        ''
          if grep -q '^[[:space:]]*command[[:space:]]*=' ${d.home-tree}/${rel}; then
            echo "${rel} sets command already" >&2; exit 1
          fi
          { cat ${d.home-tree}/${rel}; printf '\n# highwind.interactiveShell\ncommand = %s\n' ${shellPath}; } > $out
        ''
    );
  configSource =
    f:
    if checkoutMode then
      config.lib.file.mkOutOfStoreSymlink "${cfg.checkout}/${f.pkg}/${f.rel}"
    else if cfg.interactiveShell != null && lib.elem f.rel [ herdrConfig ghosttyConfig ] then
      "${withShell f.rel}"
    else
      "${d.home-tree}/${f.rel}";

  # ── Reloads ────────────────────────────────────────────────────────────────
  # Runs after the new files are linked, when herdr's config.toml changed. herdr reads the
  # other files under its config (herdr-plus's) fresh each time, so they need nothing. A
  # failure warns and never fails the activation.
  herdr = "${tools}/bin/herdr";
  herdrReload = ''
    highwindHerdr=$(${herdr} status server 2>/dev/null || true)
    if grep -qx 'status: running' <<<"$highwindHerdr"; then
      if highwindHerdr=$(${pkgs.coreutils}/bin/timeout 20 ${herdr} server reload-config 2>&1) \
        && [[ $highwindHerdr == *'"status":"applied"'* ]]; then
        echo "highwind: herdr reloaded its config"
      else
        echo "highwind: herdr server reload-config did not apply; reload by hand (prefix+shift+r): $highwindHerdr" >&2
      fi
    else
      echo "highwind: no herdr server running; nothing to reload"
    fi
  '';

  # ── herdr plugins ──────────────────────────────────────────────────────────
  # Each plugin's build sits at a path that stays the same across rebuilds; herdr records the
  # store path it resolves to (it canonicalises a link), so a rebuild that changes a plugin needs
  # a re-link, and one that does not needs nothing. `herdr plugin link` works with or without a
  # server and replaces a link of the same id. A plugin herdr installed itself is left alone.
  # Never fails the activation.
  pluginDir = ".local/share/highwind/herdr-plugins";
  herdrPlugins = d.herdr-plugins.plugins;
  summarizerDir = ".local/share/highwind/herdr-summarizer-plugin";
  # Each plugin id the activation links, with the stable path its build sits at.
  linkedPlugins =
    lib.optionalAttrs cfg.herdrPlugins.enable (
      lib.mapAttrs (id: _: "${config.home.homeDirectory}/${pluginDir}/${id}") herdrPlugins
    )
    // lib.optionalAttrs cfg.herdrSummarizer.enable {
      herdr-summarizer = "${config.home.homeDirectory}/${summarizerDir}";
    };

  # ── Package lists ──────────────────────────────────────────────────────────
  lists = import ../lib/package-lists.nix { inherit lib; } {
    inherit pkgs;
    files = cfg.packageLists;
    # For unstable. lines where pkgs has no unstable (any route but lib.mkHome).
    unstable = self.inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  };
  # The names highwind.unfreeLists allows (lib.getName of a package: obsidian, not
  # obsidian-1.13.7), one per line, `#` comments allowed.
  unfreeNames = lib.unique (
    lib.concatMap (
      f:
      lib.filter (n: n != "") (
        map (line: lib.trim (lib.head (lib.splitString "#" line))) (
          lib.splitString "\n" (builtins.readFile f)
        )
      )
    ) cfg.unfreeLists
  );
  herdrPluginLinks = ''
    highwindHerdrPlugins() {
      local list id want kind got
      if [[ ! -x ${herdr} ]]; then
        echo "highwind: no herdr; herdr plugins not linked"; return 0
      fi
      if ! list=$(${herdr} plugin list --json 2>/dev/null); then
        echo "highwind: herdr plugin list failed; herdr plugins not linked (run highwind-switch again)" >&2; return 0
      fi
      local -A at=(${
        lib.concatStrings (lib.mapAttrsToList (id: path: "[${lib.escapeShellArg id}]=${lib.escapeShellArg path} ") linkedPlugins)
      })
      for id in "''${!at[@]}"; do
        want=$(readlink -f "''${at[$id]}") || want=""
        kind="" got=""
        read -r kind got < <(${pkgs.jq}/bin/jq -r --arg id "$id" \
          '.result.plugins[]? | select(.plugin_id == $id) | "\(.source.kind) \(.plugin_root)"' <<<"$list") || true
        if [[ -z $want ]]; then
          echo "highwind: herdr plugin $id: its build is not in place; not linked" >&2
        elif [[ $kind == local && $got == "$want" ]]; then
          : # linked at this build already
        elif [[ -n $kind && $kind != local ]]; then
          echo "highwind: herdr plugin $id is installed by herdr itself ($kind); left as it is. For the Nix build: herdr plugin uninstall $id, then highwind-switch" >&2
        elif run ${herdr} plugin link "$want" >/dev/null; then
          echo "highwind: linked herdr plugin $id"
        else
          echo "highwind: herdr plugin link $want failed; run highwind-switch again" >&2
        fi
      done
    }
    highwindHerdrPlugins || true
  '';
in
{
  options.highwind = {
    enable = lib.mkEnableOption "highwind's configs and tools";
    linkMode = lib.mkOption {
      type = lib.types.enum [
        "store"
        "checkout"
      ];
      default = "store";
      description = ''
        "store": configs are linked from the build, so editing one means rebuilding.
        "checkout": configs are linked into highwind.checkout, so edits there are live at once,
        as with Stow.
      '';
    };
    checkout = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = lib.literalExpression ''"''${config.home.homeDirectory}/highwind"'';
      description = "Absolute path of a git checkout of this repo. Required in checkout mode.";
    };
    flake = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = lib.literalExpression ''"''${config.home.homeDirectory}/machinery"'';
      description = ''
        Absolute path of the checkout of the flake that defines this user's configuration
        (usually the machine's own flake, which takes highwind as an input). highwind-switch
        builds from it when neither --flake nor $HIGHWIND_FLAKE is given. Written to
        $XDG_CONFIG_HOME/highwind/flake; null writes nothing, and highwind-switch falls back to
        ~/highwind.
      '';
    };
    interactiveShell = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      example = lib.literalExpression "pkgs.zsh";
      description = ''
        The shell herdr panes and Ghostty windows start, when it is not the login shell. null
        leaves both to their defaults (the login shell). Store mode only.
      '';
    };
    herdrPlugins.enable = lib.mkOption {
      type = lib.types.bool;
      default = cfg.linkMode == "store";
      defaultText = lib.literalExpression ''config.highwind.linkMode == "store"'';
      description = ''
        Place herdr's third-party plugins (vim-herdr-navigation, herdr-plus, herdr-fingers), built
        by Nix at the pins in bootstrap.sh, under ~/${pluginDir}, and `herdr plugin link` each.
        Off, none is placed or linked; turning it off later does not unlink the ones herdr has.
      '';
    };
    herdrSummarizer.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        `herdr plugin link` the herdr-summarizer plugin (herdr-summarizer/), whose hook runs
        herdr-summarize on herdr's events: pane descriptions and the sidebar's $summary, $heat
        and $stale tokens, and the descriptions in the prefix+a picker. Off by default because it
        calls a model through `claude -p` (Haiku on each finished agent turn, Opus once per stale
        session), so it needs Claude Code logged in. Turning it off later does not unlink it:
        `herdr plugin unlink herdr-summarizer`.
      '';
    };
    packageLists = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ];
      example = lib.literalExpression "[ ../packages/common.txt ../packages/hardware.txt ]";
      description = ''
        Plain-text files, one nixpkgs attribute path per line (ripgrep, python312Packages.grip),
        `#` comments allowed; every package they name is added to home.packages. An attribute
        nixpkgs lacks fails the evaluation, naming the file and line; a package not available on
        this system is skipped with a warning. highwind-pkg edits these files.
      '';
    };
    unfreeLists = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ];
      example = lib.literalExpression "[ ../packages/unfree.txt ]";
      description = ''
        Plain-text files, one package name per line (obsidian; the name without its version, as
        lib.getName gives it), `#` comments allowed. nixpkgs builds an unfree package these name
        and still refuses every other one. Set, it is the configuration's
        nixpkgs.config.allowUnfreePredicate, so do not set that too: one would replace the other.
        `highwind-pkg add --unfree` edits packages/unfree.txt.
      '';
    };
    direnv.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        direnv with nix-direnv, for per-project dev shells (`use flake` in a project's .envrc).
        The repo's .zshrc runs its hook; a bash user adds the hook line to ~/.bashrc
        (docs/machine-closures.md).
      '';
    };
    skills = skills.option;
    nixFlakes.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Enable Nix's nix-command and flakes features for this user, in ~/.config/nix/nix.conf.
        Turn it off where that file is kept by hand: Home Manager stops at an existing one.
      '';
    };
    nixpkgsRegistry.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Point `nixpkgs` in this user's flake registry (~/.config/nix/registry.json) at the
        nixpkgs highwind is locked to, so `nix shell nixpkgs#foo` uses the release the
        configuration was built from and not the latest nixpkgs-unstable. Turn it off where that
        file is kept by hand: Home Manager stops at an existing one.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    highwind.skills = skills.defaults;

    assertions = [
      {
        assertion = !checkoutMode || (cfg.checkout != null && lib.hasPrefix "/" cfg.checkout);
        message = ''highwind.linkMode = "checkout" needs highwind.checkout set to an absolute path.'';
      }
      {
        assertion = cfg.flake == null || lib.hasPrefix "/" cfg.flake;
        message = "highwind.flake must be an absolute path.";
      }
      {
        assertion = !checkoutMode || cfg.interactiveShell == null;
        message = ''highwind.interactiveShell needs highwind.linkMode = "store": it places edited copies of herdr's and Ghostty's configs.'';
      }
    ]
    ++ skills.assertions
    ++ map (message: {
      assertion = false;
      message = "highwind.packageLists: ${message}";
    }) lists.errors;
    warnings = map (w: "highwind.packageLists: ${w}") lists.warnings;

    home.packages = [
      tools
      scripts
      d.highwind-switch
      d.highwind-pkg
      pkgs.nerd-fonts.jetbrains-mono
    ]
    ++ lists.packages;

    nixpkgs.config = lib.mkIf (unfreeNames != [ ]) {
      allowUnfreePredicate = pkg: lib.elem (lib.getName pkg) unfreeNames;
    };

    programs.direnv = lib.mkIf cfg.direnv.enable {
      enable = true;
      nix-direnv.enable = true;
    };

    # Home Manager writes nix.conf only for a named Nix, which it uses to validate the file and
    # puts on the activation script's own PATH, never in home.packages: the machine's nix stays
    # the one on the user's PATH. Under the NixOS module the host's nix.package wins.
    nix = lib.mkMerge [
      (lib.mkIf cfg.nixFlakes.enable {
        package = lib.mkDefault pkgs.nix;
        settings.experimental-features = [
          "nix-command"
          "flakes"
        ];
      })
      # What NixOS does for a system built from a flake, for the user on any machine. It keeps the
      # nixpkgs source in the home's closure. A machine's own nix.registry.nixpkgs.flake wins.
      (lib.mkIf cfg.nixpkgsRegistry.enable {
        registry.nixpkgs.flake = lib.mkDefault self.inputs.nixpkgs;
      })
    ];
    # Linux finds the font through fontconfig. macOS apps (Ghostty among them) use Core Text,
    # which reads ~/Library/Fonts, where Home Manager copies the font of every package in
    # home.packages on Darwin by itself; fontconfig there would only add unused files.
    fonts.fontconfig.enable = !isDarwin;

    # One link per file, so ~/.config/herdr and ~/.config/nvim stay real,
    # writable directories; only the store bundles are linked as directories.
    home.file =
      lib.listToAttrs (
        map (
          f:
          lib.nameValuePair f.rel (
            { source = configSource f; } // lib.optionalAttrs (f.rel == herdrConfig) { onChange = herdrReload; }
          )
        ) configFiles
      )
      # herdr/config.toml calls the scripts by this path.
      // lib.listToAttrs (
        map (s: lib.nameValuePair ".local/bin/${s}" { source = "${scripts}/bin/${s}"; }) scriptNames
      )
      // {
        ".oh-my-zsh".source = d.oh-my-zsh-bundle;
        # A path that stays the same across rebuilds; highwind.herdrSummarizer.enable links it.
        "${summarizerDir}".source = d.summarizer-plugin;
      }
      // skills.files
      // lib.optionalAttrs cfg.herdrPlugins.enable (
        lib.mapAttrs' (id: p: lib.nameValuePair "${pluginDir}/${id}" { source = p; }) herdrPlugins
      );

    # highwind-switch reads it from $XDG_CONFIG_HOME, which is where xdg.configFile places it.
    xdg.configFile."highwind/flake" = lib.mkIf (cfg.flake != null) { text = cfg.flake + "\n"; };

    home.activation.highwindHerdrPlugins = lib.mkIf (linkedPlugins != { }) (
      lib.hm.dag.entryAfter [ "linkGeneration" ] herdrPluginLinks
    );

    # The repo's pins win on each activation, and the files stay writable.
    home.activation.highwindNvimFiles = lib.hm.dag.entryAfter [ "linkGeneration" ] (
      lib.concatMapStrings (rel: ''
        run rm -f $VERBOSE_ARG ${lib.escapeShellArg "${config.home.homeDirectory}/${rel}"}
        run install -D -m 644 $VERBOSE_ARG ${lib.escapeShellArg "${d.home-tree}/${rel}"} \
          ${lib.escapeShellArg "${config.home.homeDirectory}/${rel}"}
      '') nvimCopied
    );
  };
}
