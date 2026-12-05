{ writeShellApplication, coreutils, diffutils }:

writeShellApplication {
  name = "link-agent-skills";
  runtimeInputs = [ coreutils diffutils ];
  text = builtins.readFile ./link-agent-skills.sh;
}
