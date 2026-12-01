# renovate-config

[![Validate](https://github.com/h13/renovate-config/actions/workflows/validate.yml/badge.svg)](https://github.com/h13/renovate-config/actions/workflows/validate.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Shared [Renovate](https://docs.renovatebot.com/) configuration preset for h13 repositories.

## Usage

Add to your `renovate.json`:

```json
{
  "extends": ["github>h13/renovate-config"]
}
```

A single preset covers every stack. Rules are scoped by manager and
dependency type, so rules for stacks a repository doesn't use never match.

## Rules

### Base

- Extends [`config:best-practices`](https://docs.renovatebot.com/presets-config/#configbest-practices)
- `minimumReleaseAge`: 7 days
- `schedule`: Sunday 21:00 - Monday 06:00 JST (reduce PR noise)
- Automerge: minor, patch, pin, and digest updates.
  0.x minors (breaking per semver) are automerged only for dev-scoped
  dependencies (`devDependencies` / `require-dev`), where a broken update
  fails CI instead of production
- Major updates: labeled `breaking`, no automerge
- Security alerts: bypass schedule and waiting period; automerge follows the
  same rules (major and production 0.x minor require review)
- PR limits: 10 concurrent, 4/hour

### Node.js

- Dev dependencies: grouped into single PR
- oxc toolchain (oxlint, oxfmt): grouped into single PR
- Stylelint/PostCSS: grouped into single PR
- Testing (jest, vitest, mocha, chai, sinon, c8, nyc): grouped into single PR
- `@types/*`: grouped into single PR
- Bundler (webpack, vite, esbuild, rollup, tsup, turbopack): grouped into single PR
- swc: grouped into single PR
- pnpm: own group

### Go

- `go mod tidy` after dependency updates
- Automatic import path updates for major version bumps (v2+)

### PHP

- `rangeStrategy`: update-lockfile (respect composer.json ranges)
- PHPStan: grouped into single PR
- PHPUnit: grouped into single PR
- Code style tools (php-cs-fixer, etc.): grouped into single PR
- Psalm: grouped into single PR
- Rector: grouped into single PR

### GitHub Actions

- Minor/patch updates: grouped into single PR
- Digest updates: grouped into single PR
- Major updates: individual PRs (not automerged)

### OpenTofu

- Providers: automerge disabled (infrastructure changes require review)

## Development

`tests/run.sh` resolves the preset (presets expanded, offline) and checks it
against a snapshot plus policy invariants; refresh the snapshot with
`tests/run.sh --update` after reviewing an intended change.

Automation around the snapshot:

- [Canary](.github/workflows/canary.yml) runs the tests daily against
  `renovate@latest`, flagging upstream preset changes before the pinned
  version catches up
- [Snapshot Sync](.github/workflows/snapshot-sync.yml) refreshes the
  snapshot through an auto-merge PR after a merge moves the resolved config;
  on renovate's own version-bump PRs the snapshot check is a warning
  (invariants still fail hard)

## Ecosystem

| Repo                                                          | Role                                                    |
| ------------------------------------------------------------- | ------------------------------------------------------- |
| [h13/dotfiles](https://github.com/h13/dotfiles)               | Dev environment + `repo-init` (generates renovate.json) |
| [h13/.github](https://github.com/h13/.github)                 | Reusable CI workflows                                   |
| [h13/renovate-config](https://github.com/h13/renovate-config) | Shared Renovate presets (this repo)                     |
