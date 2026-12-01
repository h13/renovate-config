# renovate-config

[![Validate](https://github.com/h13/renovate-config/actions/workflows/validate.yml/badge.svg)](https://github.com/h13/renovate-config/actions/workflows/validate.yml)
[![Canary](https://github.com/h13/renovate-config/actions/workflows/canary.yml/badge.svg)](https://github.com/h13/renovate-config/actions/workflows/canary.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Toolchain: mise](https://img.shields.io/badge/toolchain-mise-green.svg)](https://mise.jdx.dev/)
[![Node.js](https://img.shields.io/badge/dynamic/toml?url=https%3A%2F%2Fraw.githubusercontent.com%2Fh13%2Frenovate-config%2Fmain%2F.mise.toml&query=%24.tools.node&label=node&logo=nodedotjs&color=green)](https://nodejs.org/)
[![pnpm](https://img.shields.io/badge/dynamic/toml?url=https%3A%2F%2Fraw.githubusercontent.com%2Fh13%2Frenovate-config%2Fmain%2F.mise.toml&query=%24.tools.pnpm&label=pnpm&logo=pnpm&color=green)](https://pnpm.io/)
[![jq](https://img.shields.io/badge/dynamic/toml?url=https%3A%2F%2Fraw.githubusercontent.com%2Fh13%2Frenovate-config%2Fmain%2F.mise.toml&query=%24.tools.jq&label=jq&color=green)](https://jqlang.org/)
[![Renovate](https://img.shields.io/badge/renovate-enabled-brightgreen.svg?logo=renovatebot)](https://docs.renovatebot.com/)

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
- Security alerts: bypass the schedule and waiting period
- PR limits: 10 concurrent, 4/hour

### Node.js

One PR per group:

- dev dependencies (catch-all)
- oxc toolchain (oxlint, oxfmt)
- Stylelint/PostCSS
- testing (jest, vitest, mocha, chai, sinon, c8, nyc)
- `@types/*`
- bundler (webpack, vite, esbuild, rollup, tsup, turbopack)
- swc
- pnpm

### Go

- `go mod tidy` after dependency updates
- Automatic import path updates for major version bumps (v2+)

### PHP

- `rangeStrategy`: update-lockfile (respect composer.json ranges)

One PR per group:

- PHPStan
- PHPUnit
- code style (php-cs-fixer, etc.)
- Psalm
- Rector

### GitHub Actions

One PR per group:

- minor/patch updates
- digest updates

### OpenTofu

- Providers: automerge disabled (infrastructure changes require review)

## Development

Setup — requires [mise](https://mise.jdx.dev/) and jq:

```sh
mise trust && mise install
pnpm install --frozen-lockfile --ignore-scripts
```

`tests/run.sh` resolves the preset (presets expanded, offline) and checks it
against a snapshot plus policy invariants; refresh the snapshot with
`tests/run.sh --update` after reviewing an intended change. CI runs the same
script plus the lint jobs in
[validate.yml](.github/workflows/validate.yml).

Automation around the snapshot:

- [Canary](.github/workflows/canary.yml) runs the tests daily against
  `renovate@latest`: red means an upcoming renovate release breaks a policy
  invariant; benign snapshot churn only warns in its log
- [Snapshot Sync](.github/workflows/snapshot-sync.yml) refreshes the
  snapshot through an auto-merge PR after a merge moves the resolved config;
  on renovate's own version-bump PRs the snapshot check is a warning
  (invariants still fail hard)

## Ecosystem

| Repo                                                          | Role                                                    |
| ------------------------------------------------------------- | ------------------------------------------------------- |
| [h13/dotfiles](https://github.com/h13/dotfiles)               | Dev environment + `repo-init` (generates renovate.json) |
| [h13/.github](https://github.com/h13/.github)                 | Reusable CI workflows                                   |
| [h13/renovate-config](https://github.com/h13/renovate-config) | Shared Renovate preset (this repo)                      |
