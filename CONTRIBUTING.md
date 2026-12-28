# Contributing

This project uses:

* Conventional Commits
* Semantic Versioning
* semantic-release
* Automated GitHub Releases
* Automated Docker Publishing

Please read this document before opening a Pull Request.

---

# Branching Strategy

The primary development branch is:

master

Unless instructed otherwise, all Pull Requests should target the `master` branch.

---

# Release Automation

Releases are fully automated using `semantic-release`.

Versions are calculated automatically based on Pull Request titles.

Do NOT manually:

* Create Git tags
* Create GitHub releases
* Modify release versions

The CI/CD pipeline handles this automatically after merge.

---

# Pull Request Titles

This repository uses Conventional Commits through Pull Request titles.

The final squash merge commit is generated from the PR title and used by `semantic-release`.

PR titles must follow this format:

`<type>`(optional-scope): description

Examples:

feat(api): add OAuth2 support
fix(auth): resolve JWT refresh issue
perf(cache): improve Redis lookup performance
docs(readme): update installation instructions

---

# Release Types

The following PR title types create releases:

| Type   | Release |
| ------ | ------- |
| feat   | Minor   |
| fix    | Patch   |
| perf   | Patch   |
| revert | Patch   |

Examples:

feat(api): add OAuth support

Produces:

1.4.0 -> 1.5.0

---

fix(auth): resolve token refresh bug

Produces:

1.5.0 -> 1.5.1

---

# Breaking Changes

Breaking changes create a major release.

You can indicate a breaking change in two ways.

## Method 1 — Use !

feat!: remove legacy SOAP endpoints

## Method 2 — BREAKING CHANGE footer

feat(api): redesign authentication system

BREAKING CHANGE: legacy authentication endpoints were removed

Produces:

1.x.x -> 2.0.0

---

# Non-Release Types

The following PR title types do NOT create releases:

* docs
* test
* ci
* chore

Examples:

docs(readme): fix typo
ci(github): update workflow permissions
test(api): improve integration coverage

These changes will not publish a new Docker image or GitHub release.

---

# Commit Messages

Commit messages inside a Pull Request are not important for versionin, however please make sure to make your commits descriptive and targeted.

The squash merge commit generated from the PR title is what drives releases.

---

# Squash Merging

This repository uses squash merging exclusively.

Before merging, ensure the Pull Request title follows the Conventional Commits format.

Good examples:

feat(api): add OAuth2 support
fix(cache): resolve Redis connection leak

Bad examples:

Update stuff
Fix things
Changes

---

# Pull Request Guidelines

Please:

* Keep Pull Requests focused
* Prefer one logical change per PR
* Add tests where appropriate
* Update documentation when needed
* Ensure CI passes before requesting review

Good example:

fix(auth): resolve JWT expiration handling

Bad example:

feat: add auth, update docs, fix CI, and refactor cache

---

# Development Tooling

The Lua code in this repository is formatted with **StyLua**, linted with **Selene**, and developed with the **Lua Language Server** for autocompletion and diagnostics.

## StyLua (formatter)

All Lua code is formatted with [StyLua](https://github.com/JohnnyMorganz/StyLua) using its default settings.

Install it in one of the following ways:
* **Recommended** Via the [StyLua VS Code extension](https://marketplace.visualstudio.com/items?itemName=JohnnyMorganz.stylua) (`JohnnyMorganz.stylua`), which can format on save
* Via Cargo: `cargo install stylua`*


To format the codebase from the command line:

```sh
stylua src tests patches
```

## Selene (linter)

[Selene](https://kampfkarren.github.io/selene/) lints the plugin code. The configuration lives in `selene.toml`, with custom standard library definitions for the `ngx` and `busted` globals in `seleneDefinitions/`. CI runs Selene through MegaLinter (see `.mega-linter.yml`).

The easiest way to run it locally is with Docker, which matches the CI setup:

```sh
docker compose -f docker-compose-linter.yaml up --build
```

## Lua Language Server

For IDE support (autocompletion, type checking, go-to-definition), install the [Lua Language Server](https://luals.github.io/):

* In VS Code: install the [Lua extension](https://marketplace.visualstudio.com/items?itemName=sumneko.lua) (`sumneko.lua`)
* For other editors: see the [LuaLS installation instructions](https://luals.github.io/#install)

The language server picks up its settings from `.luarc.json` in the repository root, which declares the Busted test globals (`describe`, `it`, `before_each`, ...) and the required workspace libraries.

### Busted addon for the Lua Language Server

`.luarc.json` references the Busted addon (`${addons}/busted/module/library`) so the language server understands the Busted API in the `tests/` files. Install it via the LuaLS addon manager:

1. In VS Code, open the command palette (`Ctrl+Shift+P`)
2. Run **Lua: Open Addon Manager**
3. Search for **busted** and click **Enable**

After enabling the addon, diagnostics and autocompletion for `describe`, `it`, `assert.are.same`, etc. will work in the test files.

---

## Testing
For a more detailed explaination about the testing requirements for developping plugins, make sure to check out the readme under src/plugins

### Unit testing plugins

Plugin logic is tested with [Busted](https://lunarmodules.github.io/busted/). Each plugin should have a `tests/<plugin>/unit/*_spec.lua`
Run a plugin's unit tests, or all unit suites, from the repository root:

```sh
docker compose -f tests/cert-auth/docker-compose.yaml --profile test run --build --rm lua-unit-test
docker compose -f tests/unit/docker-compose.yaml run --build --rm unit
```

With Lua/Busted installed locally, `busted tests` runs the same suites. `.busted` defines the source/patch module search paths. Each per-module Compose `lua-unit-test` service runs only that module's unit tests.

### Bruno tests
For manual API validation you can use the collection in `tests/bruno/bruno.json` (with suite requests under `tests/bruno/*`). Start a module's manual stack with `docker compose -f tests/cert-auth/docker-compose.yaml --profile bruno up -d`, and stop it with the same command ending in `down`.

### Test::Nginx integration tests

Run a module's Docker-based [Test::Nginx](https://github.com/openresty/test-nginx) suite from the repository root (requires Docker Compose):

```sh
docker compose -p fg-integration-fsc -f tests/fsc/docker-compose.yaml --profile test up --build --abort-on-container-exit --exit-code-from integration-test integration-test
docker compose -p fg-integration-fsc -f tests/fsc/docker-compose.yaml --profile test down --volumes --remove-orphans
```

Replace `fsc` in the Compose paths and project name with the module to test. The `test` profile contains both automated test services; target `lua-unit-test` or `integration-test` explicitly to run them separately. The `integration-test` service starts the module's dependencies, waits for its readiness checks, and runs its `.t` files. Run the `down` command afterward to remove the module's containers and volumes. Add tests under `tests/<module>/integration` and routes to that module's APISIX YAML; `Gateway.pm` provides the proxy setup and `GatewayLogs.pm` checks actual gateway stdout in a read-only shared volume.


CI runs the unit and Test::Nginx suites as blocking jobs. The release workflow reuses CI, so these checks also gate image publication. Existing Bruno integration suites remain separate and non-blocking.
The CI runner scripts are in `tests/ci`.
The integration and Bruno jobs build all shared and fixture images in separate preparation steps using `tests/ci/build-integration.sh` and `tests/ci/build-bruno.sh`. Their test runners only start the prepared images with `--no-build`; they do not build images between plugin suites.




# CI/CD Flow

After merging into `master`:

1. CI runs automatically
2. semantic-release analyzes the squash commit
3. A new version is calculated
4. The changelog is updated
5. A GitHub Release is created
6. Docker images are published automatically

---

# Thank You

Thank you for contributing 🚀
