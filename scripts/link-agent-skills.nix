{ writeShellApplication, coreutils, diffutils, findutils }:

writeShellApplication {
  name = "link-agent-skills";
  runtimeInputs = [ coreutils diffutils findutils ];
  text = builtins.readFile ./link-agent-skills.sh;
}
