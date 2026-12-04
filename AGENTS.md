# Project notes for agents

Deliberate decisions in this repo - do NOT silently revert them:

- `homebrew.onActivation.cleanup = "none"` in `configuration.nix` is intentional: a rebuild rerun must never remove Homebrew packages that aren't listed. Do not tighten it to `uninstall` or `zap`.
- Never commit `.no-mistakes/` validation evidence to this public repo. `.no-mistakes/` is gitignored; if a validation pipeline stages evidence into a branch, drop it before merging.
- Keep this repo usable on any Unix. Only the Automic Vault parts (signing, `av`, hardened Homebrew, `av harden sudo`, `/Applications/Automic Vault.app` paths) are macOS-only; keep them behind a Darwin guard such as `pkgs.stdenv.isDarwin`.

## Maintaining this file

Keep this file for knowledge useful to almost every future agent session in this project.
Do not repeat what the codebase already shows; point to the authoritative file or command instead.
Prefer rewriting or pruning existing entries over appending new ones.
When updating this file, preserve this bar for all agents and keep entries concise.
