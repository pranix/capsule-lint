# capsule-lint

A mini registry-entry validator written in Crush, using three capsule
libraries from the `nixpt/capsules` index:

- **toml** (`nixpt/toml-crush`) — `toml_parse` / `toml_get` / `map_has`
- **semver** (`nixpt/semver-crush`) — `semver_parse` / `semver_cmp` / `semver_format`
- **template** (`nixpt/template-crush`) — `template_render` for the PASS line

It is a small subset of what `capsules-hub` (`nixpt/capsules-hub`,
`src/registry.crush`) does — same check ideas, same idioms
(`sys.args()`, `fs.read`, `sys.exit(1)`, char checks via `conv.ord`),
no schema library, no evidence gate, no site output. Its distinct value
is as a lightweight pre-submit check for entry authors: one file, run it
against your entry before opening a registry PR.

## What it checks per entry

Name matches `^[a-z][a-z0-9_-]{2,47}$` and equals the filename stem;
`repo` is a canonical `https://github.com/<owner>/<repo>` (no `.git`);
`description`, `license`, `submitted_by`, `category` present with
`category` in the registry allowlist; `[[versions]]` non-empty, each
`version` valid semver, `tag` is `v<version>` or `<version>`, `rev` a
40-char lowercase hex SHA, `min_crush` valid semver when present, and
versions strictly increasing.

## Capabilities

Needs the `fs` capability (`fs.exists`, `fs.read`) — this is not a
zero-capability capsule. `io.print` is ambient and needs no grant.

## Run

Needs a Crush 0.13.0 toolchain (`nixpt/setup-crush@v1`, version
`0.13.0`) and checkouts of the three libraries next to this repo (or
set `TOML_SRC` / `SEMVER_SRC` / `TEMPLATE_SRC`):

```sh
git clone https://github.com/nixpt/toml-crush
git clone https://github.com/nixpt/semver-crush
git clone https://github.com/nixpt/template-crush

crush-run run \
  -L toml-crush/src \
  -L semver-crush/src \
  -L template-crush/src \
  --fs --fs-root <registry-root> \
  --max-steps 50000000 \
  src/capsule-lint.crush packages/*.toml
```

Entry paths must be relative to `--fs-root` (the fs sandbox rejects
absolute paths).

Exit 0 if every entry passes, 1 otherwise. Read-only: no writes, no network.

## Tests

```sh
./run-tests.sh
```

Runs four stages: a capability audit (`crush-run caps` must report
exactly `--fs: fs.exists, fs.read`), fixture tests against
`tests/fixtures/` (a valid entry passes; the deliberately broken
`bad.toml` fails with all 8 errors; a missing file mid-list is reported
and the rest still get checked; no args prints usage), an upstream
registry run when a `capsules` checkout sits next to this repo, and
`crush-pkg check`.

## Verified 2026-12-05 (crush 0.13.0)

- All 34 entries in `nixpt/capsules/packages/` (upstream main):
  **34 passed, 0 failed**.
- `tests/fixtures/bad.toml` (deliberately broken: bad name, `.git` repo,
  bad category, `1.0` version, mismatched tag, short rev, `banana`
  min_crush): **FAIL with all 8 errors listed, exit 1**.
- Missing file mid-list (`capsule-lint.toml NOPE.toml bad.toml`):
  **capsule-lint PASS, `FAIL NOPE: cannot read NOPE.toml: file does not
  exist`, bad FAIL — `1 passed, 2 failed`, exit 1**. Before the
  `fs.exists` fix this aborted the whole run at the missing file
  (verified by running the old try/catch version: `[runtime] fs.read:
  ... No such file or directory`, no summary line, the remaining
  entries never checked).
- One bug found while testing: indexing a missing map key throws in
  Crush (`expected present map key`), so optional fields go through
  `toml.map_has` first (`opt_str` helper).

## License

MIT OR Apache-2.0.
