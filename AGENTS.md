# Caronte

Begin owner-facing explanations with a brief summary and an ASCII diagram. Include a visual mockup for interface work.

## Application boundaries

Keep Caronte usable without Virgy or an installed AI provider. The app owns its library, preferences and session identities. Reuse the sibling packages `../nh-ui`, `../terminal-kit` and `../agent-providers`. Read the affected sibling's `AGENTS.md` before editing it.

Preserve direct OpenSSH support. Keep `CARONTE_DIRECT_SSH_ONLY` and `embed.sh --local-only` together. Closing a window must preserve running shells. Use isolated test data for migration and session checks.

## Build and test

Use the checked-in `CaronteApp.xcodeproj`. Run `xcodegen generate` from this directory after changing `project.yml` or the included `../terminal-kit/helpers.yml`. Review the generated diff and preserve the project's third-party `Package.resolved` pins.

From `../nh-deployment`, run `./nh build caronte` and `./nh test caronte` for application changes. See [the developer guide](docs/developer/README.md) for standalone builds and isolated SSH and workspace fixtures. Use scripted providers by default. Report any skipped desktop checks.

## Commits and pushes

Read `../nh-deployment/AGENTS.md` and `../nh-deployment/.agents/skills/nh-project-git/SKILL.md` for coordinated development. Check Git status before and after work. A branch push does not authorize a release. Read `../nh-deployment/.agents/skills/nh-release/SKILL.md` before tagging. Pushing `vX.Y.Z` or `vX.Y.Z-beta.N` starts the release workflow. On public Caronte, pushing the tag authorizes the full signing and publication sequence.

## Pinned builds

Keep local sibling paths for development. Use `Dependencies.lock` for full sibling SHAs and the Xcode project’s `Package.resolved` for third-party packages. From `../nh-deployment` run `./nh verify caronte --staged` to test the exact index before a coordinated push. Read `../nh-deployment/.agents/skills/nh-release/SKILL.md` for signed Apple silicon distribution. Keep Sparkle disabled in Debug.

## Required development workflow

1. Check status, branch, remotes and open PRs first. For every new task automatically create a short-lived branch from current `origin/main` before editing. Use `feature/`, `fix/`, `release/`, `refactor/`, `docs/`, `chore/` or `hotfix/` followed by a lowercase slug. Continue an existing branch only for the same task. Preserve unrelated changes and use a separate worktree when needed.
2. Never work, commit or push directly on `main`, including emergency fixes. Never bypass hooks, disable protection or force-push. Keep changes focused and use Conventional Commits. Run the repository checks and review changes for sensitive or unintended content.
3. Keep commits local until the owner requests a push. That request includes publishing the topic branch and opening or updating its PR into `main`. Describe the change, affected repositories, verification evidence, dependency changes and deployment impact. Watch the GitHub Actions checks and report failures or skipped tests.
4. Require the current PR build and tests to pass against up-to-date main, resolve conversations and clear conflicts. Missing, skipped, cancelled, stale or unavailable checks block merging. A push never approves a merge, deployment or release. Only squash merge through GitHub after the owner explicitly approves that PR and revision. Recheck after every change. Preserve branches with outstanding work.
5. Merge dependency PRs first, then update consumers with the actual merged commit IDs. Never pin an unmerged topic in an application PR. Use the hub's `./nh console` Development view or `./nh pr` commands when available. Read affected repositories' instructions before cross-repository work.

Required GitHub check: `NH caronte build and test`.
