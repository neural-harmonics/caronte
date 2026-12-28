# Caronte

Begin owner-facing explanations with a brief summary and an ASCII diagram. Include a visual mockup for interface work.

## Application boundaries

Keep Caronte usable without Virgy or an installed AI provider. The app owns its library, preferences and session identities. Reuse the sibling packages `../nh-ui`, `../terminal-kit` and `../agent-providers`. Read the affected sibling's `AGENTS.md` before editing it.

Preserve direct OpenSSH support. Keep `CARONTE_DIRECT_SSH_ONLY` and `embed.sh --local-only` together. Closing a window must preserve running shells. Use isolated test data for migration and session checks.

## Build and test

Use the checked-in `CaronteApp.xcodeproj`. Run `xcodegen generate` from this directory after changing `project.yml` or the included `../terminal-kit/helpers.yml`. Review the generated diff and preserve the project's third-party `Package.resolved` pins.

From `../nh-deployment`, run `./nh build caronte` and `./nh test caronte` for application changes. See [the developer guide](docs/developer/README.md) for standalone builds and isolated SSH and workspace fixtures. Use scripted providers by default. Report any skipped desktop checks.

## Commits and pushes

Check Git status before and after work. Preserve the current branch and unrelated edits. Use Conventional Commits and keep commits local unless a push is explicitly authorized. For coordinated commits and pushes, read `../nh-deployment/AGENTS.md` and `../nh-deployment/.agents/skills/nh-project-git/SKILL.md`. Push required library changes and verify their full remote SHAs before committing and pushing Caronte. Keep Virgy independent. A branch push does not authorize a release. Read `../nh-deployment/.agents/skills/nh-release/SKILL.md` before tagging. Pushing `vX.Y.Z` or `vX.Y.Z-beta.N` starts the release workflow. On public Caronte, pushing the tag authorizes the full signing and publication sequence.

## Pinned builds

Keep local sibling paths for development. Use `Dependencies.lock` for full sibling SHAs and the Xcode project’s `Package.resolved` for third-party packages. From `../nh-deployment` run `./nh verify caronte --staged` to test the exact index before a coordinated push. Read `../nh-deployment/.agents/skills/nh-release/SKILL.md` for signed Apple silicon distribution. Keep Sparkle disabled in Debug.
