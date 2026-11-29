# The opinionated skill set: a second Home Manager module, beside the unopinionated one and not
# part of it. Nothing in homeManagerModules.default or lib.mkHome imports this file; a closure
# opts in:
#
#   mkHome "alice" "x86_64-linux" {
#     imports = [ highwind.homeManagerModules.opinionated ];
#     highwind.opinionated.enable = true;
#     highwind.skills.vault.enable = false;   # any one entry can be switched off
#   }
#
# It only sets highwind.skills entries (nix/home-manager/skills.nix): it links folders. A linked
# plugin loads whole, hooks and MCP servers included; none of these five ships any. The sources are flake inputs of highwind, none of them a
# flake (see flake.nix). A closure that wants a source to move without a highwind bump pins it
# itself and makes highwind follow:
#   inputs.claude-materia = { url = "github:TuckerMoses/claude-materia"; flake = false; };
#   inputs.highwind.inputs.claude-materia.follows = "claude-materia";
#
# This is the one file where the public-tree rule is relaxed: it may name these public skill
# repositories (docs/machine-closures.md, "Skill sets").
self:
{ config, lib, ... }:
let
  cfg = config.highwind.opinionated;
  src = self.inputs;
in
{
  options.highwind.opinionated.enable = lib.mkEnableOption ''
    the opinionated skill set: the owner's claude-materia and vault, Anthropic's skill-creator
    and frontend-design, and Matt Pocock's skills, each pinned in highwind's flake.lock and each
    switchable with highwind.skills.<name>.enable = false
  '';

  config = lib.mkIf cfg.enable {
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
  };
}
