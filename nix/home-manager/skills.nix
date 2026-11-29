# highwind.skills: agent skills linked into the places a harness reads them. The option, the
# base's own entries and the harness locations are all here; default.nix only wires it in.
#
# A closure (or an opt-in set such as another repository's Home Manager module) adds entries and
# switches inherited ones off:
#   highwind.skills.mine = { source = ./skills/mine; };
#   highwind.skills.herdr.enable = false;
{
  self,
  lib,
  config,
}:
let
  cfg = config.highwind;
  checkoutMode = cfg.linkMode == "checkout";

  # Where each harness reads skills, relative to $HOME. This is the only place that knows: a new
  # harness is one line here, and no closure changes. (Per their documentation, Codex and pi also
  # read ~/.agents/skills; not tested here.)
  harnessDirs = [ ".claude/skills" ];

  # What the entry is: a skill folder (SKILL.md) or a plugin folder (.claude-plugin/plugin.json,
  # which Claude Code loads as <name>@skills-dir). Anything else is a mistake.
  isSkillDir =
    p: builtins.pathExists (p + "/SKILL.md") || builtins.pathExists (p + "/.claude-plugin/plugin.json");

  enabled = lib.filterAttrs (_: e: e.enable) cfg.skills;

  # In checkout mode an entry from this repo links into the checkout, so an edit is live at once
  # (as with the configs); an entry from anywhere else stays a store link.
  linkSource =
    e:
    if checkoutMode && e.checkoutPath != null then
      config.lib.file.mkOutOfStoreSymlink "${cfg.checkout}/${e.checkoutPath}"
    else
      e.source;
in
{
  option = lib.mkOption {
    default = { };
    example = lib.literalExpression ''
      {
        mine.source = ./skills/mine;     # a closure's own skill
        herdr.enable = false;             # one the base would link
      }
    '';
    description = ''
      Agent skills to link under each harness's skills directory (today `~/.claude/skills`), by
      name. A source is a folder holding `SKILL.md` (one skill) or `.claude-plugin/plugin.json` (a
      plugin; Claude Code loads it as `<name>@skills-dir`). A linked plugin loads whole: its skills,
      commands, agents, hooks (a SessionStart hook ran) and MCP servers (a stdio server connected)
      all took effect on Claude Code 2.1.332, so a plugin brings its hooks and servers with it.

      The base fills in skills for the tools it installs (herdr, tuicr) and for its own project
      skills (add-machine-closure, install-nixos), all enabled; set `enable = false` on one to
      drop it. In store mode every link points into the Nix store; in checkout mode the base's own
      skills link into `highwind.checkout`. Nothing else under the harness's directory is managed.
      A path that already exists and is not a Home Manager link stops the switch (move it away).
    '';
    type = lib.types.attrsOf (
      lib.types.submodule (
        { name, ... }:
        {
          options = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Link this skill.";
            };
            source = lib.mkOption {
              type = lib.types.nullOr lib.types.path;
              default = null;
              description = "The folder to link at `<harness skills dir>/${name}`.";
            };
            checkoutPath = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              internal = true;
              description = "In checkout mode, link `highwind.checkout`/this instead of `source`.";
            };
          };
        }
      )
    );
  };

  # ── The base's own entries ─────────────────────────────────────────────────
  # Tools the base installs, and its own project skills. All on; each has its own switch.
  defaults =
    let
      own = name: {
        source = lib.mkDefault (self + "/.claude/skills/${name}");
        checkoutPath = lib.mkDefault ".claude/skills/${name}";
      };
    in
    {
      herdr.source = lib.mkDefault (self.inputs.herdr-skills + "/skills/herdr");
      tuicr.source = lib.mkDefault (self.inputs.tuicr-skills + "/skills/tuicr");
      add-machine-closure = own "add-machine-closure";
      install-nixos = own "install-nixos";
    };

  assertions = lib.mapAttrsToList (name: e: {
    assertion = e.source != null && isSkillDir e.source;
    message =
      "highwind.skills.${name}: "
      + (
        if e.source == null then
          "source is not set"
        else
          "${toString e.source} holds neither SKILL.md nor .claude-plugin/plugin.json"
      )
      + ". Set source to a skill folder, or enable = false.";
  }) enabled;

  files = lib.listToAttrs (
    lib.concatMap (
      dir: lib.mapAttrsToList (name: e: lib.nameValuePair "${dir}/${name}" { source = linkSource e; }) enabled
    ) harnessDirs
  );
}
