# Den

Den is a Nix flake framework for declarative multi-entity system configuration. It sits on top of NixOS, nix-darwin, and home-manager, providing a pipeline-driven layer for organizing configuration into reusable, composable units called **aspects**.

## Repository layout

```
flake.nix / default.nix    — entry points (both delegate to nix/)
nix/                       — all library and flake-module code
  default.nix              — true root: exports flakeModule, lib, templates, etc.
  flakeModule.nix           — flake-parts module, imports all of ../modules/
  denTest.nix              — test harness (denTest helper, fixtures: igloo, tuxHm, etc.)
  lib/
    aspects/               — aspect engine: types, resolve, fx pipeline
      fx/                  — effect handlers, key classification, content utils
        handlers/          — compile-static, compile-parametric, emit-classes, bind, gate, etc.
        aspect/            — children, normalize, provide
        policy/            — policy dispatch and effects
    entities/              — host.nix, home.nix entity kind definitions
    diag/capture.nix       — trace capture (graph/rendering moved to denful/den-diagram)
  nixModule/               — den.aspects, den.policies, den.lib option declarations
modules/                   — NixOS-module-style option declarations and batteries
  options.nix              — den.hosts, den.homes, den.schema, den.classes, den.attributes
  aspects/batteries/       — built-in batteries (define-user, home-manager, hostname, etc.)
  policies/                — core and flake-level policy declarations
templates/                 — example flakes (one per directory) + the CI test suite
  ci/modules/              — tests: public/c1-*..c5-* (by Gen coverage level), internal/,
                             deadbugs/ (regressions), deprecated/; see its README.md
```

## Core concepts

- **Entities** — structural units: `host`, `user`, `home`. Declared via `den.hosts`, `den.homes`. Each has an `.aspect` entry point resolved through the pipeline.
- **Aspects** — the main content unit, declared under `den.aspects.<name>`. Attrsets whose keys are classified as class keys, nested keys, or pipe keys.
- **Classes** — output buckets (`nixos`, `darwin`, `homeManager`). Aspect keys matching registered classes emit modules into that class. Registered via `den.classes`.
- **Provides / `_`** — sub-aspect namespace on every aspect. Used for selectable includes, self-provide, and cross-entity delivery. `_` is an alias for `provides`.
- **Policies** — context-driven functions that emit typed effects (routes, includes, provides). Fire when their argument signature is satisfied by scope context.
- **Pipes / Den attributes** — registered via `den.attributes` (former name `den.quirks`, kept as an alias). Pipe keys in aspects register pipe effects assembled post-pipeline.
- **Scope** — context-derived identity (`"host=igloo,user=tux"`) isolating emissions per entity level. Scope tree emerges from policy-driven context expansion.

## FX pipeline

The pipeline is an algebraic effects trampoline. Every state change is an effect; pure data transforms stay as functions.

Key stages: `resolve` → `compile` (shape router) → `gate` (dedup + constraints) → `compile-static` / `compile-parametric` / `compile-forward` / `compile-conditional` → `classify` → `emit-classes` → `emitNestedAspect` → `resolve-children` → policy iteration → drain deferred.

Four aspect shapes, detected by the compiler router:

- **Static** — no special fields → `compile-static`
- **Parametric** — has `__args` → `compile-parametric` (binds scope args, re-resolves)
- **Forward** — has `meta.__forward` → `compile-forward`
- **Conditional** — has `meta.guard` → `compile-conditional`

## Development commands

```bash
# formatting (required before commits, CI rejects unformatted code)
nix develop -c just fmt

# run full CI suite
nix develop -c just ci

# run full CI suite with full nix-unit output (slow)
nix develop -c just ci-deep

# run a specific test suite
nix develop -c just ci nested-aspects

# run a specific test with traces
nix develop -c just ci nested-aspects.test-direct-nesting-basic

# run tests directly via nix-unit (more control)
# the attr is the SUITE. Appending a cell (…#.tests.<suite>.<cell>) reports
# `🎉 0/0 successful` and exits 0 — a false green. Use `just ci <suite>.<cell>`.
nix-unit --override-input den . --flake ./templates/ci#.tests.<suite>

# check a template
nix flake check --override-input den . ./templates/<template>

# interactive repl with den loaded
just repl
```

`just ci` writes `✅` to stdout and `❌`, the failure list and the summary to **stderr**. A stdout-only pipeline therefore reads a red run as a short green one — always `2>&1`, and read the exit code unpiped.

## Testing

Tests live in `templates/ci/modules/`: `public/c1-*` to `public/c5-*` (public-surface tests by Gen coverage level, see `templates/ci/modules/README.md`), `internal/`, `deprecated/`, and `deadbugs/` for regressions.

Test files export `flake.tests.<suite>.<test-name>` using the `denTest` helper. `<suite>` is the file's subject, never its directory — `flake.tests.projected-hasaspect`, not `flake.tests.deadbugs.projected-hasaspect`, because `just ci` splits its argument on the first dot and a nested suite makes a passing cell report `❌ … 😢 0/1`.

`just ci` judges an `expectedError` cell with `tryEval`, which cannot catch an `EvalError` such as a missing function argument. Put such a cell in a suite named `<suite>-nix-unit`: `just ci` lists it without running it, and `just ci-deep` runs it.

```nix
{ denTest, ... }:
{
  flake.tests.my-suite = {
    test-something = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.nixos.networking.hostName = "test";

        expr = igloo.networking.hostName;
        expected = "test";
      }
    );
  };
}
```

Key `denTest` args: `den`, `igloo` (nixosConfigurations.igloo.config), `tuxHm` (igloo.home-manager.users.tux), `ns` (when a namespace is imported).

New test files must be `git add`'d before nix can evaluate them. Use `--override-input den .` to test against the local checkout.

## Git conventions

- Format before committing: `nix develop -c just fmt`
- Stage files explicitly by name, never `git add -A` or `git add .`
- Stage new `.nix` files before running nix eval/test (nix needs them tracked)

## Pull requests and issues

Write for a person reading on GitHub, not for another agent.

- **PR body:** lead with a short plain summary: what was wrong for users, what
  changes, and anything they need to do. Put validation detail (test counts,
  mutants, derivation comparisons) in a collapsed `<details>` block, and say
  what was and wasn't checked.
- **Disclosure:** if an AI model drafted the PR or issue, open it with a note
  callout that says what it drafted and which model:

  ```markdown
  > [!NOTE]
  > AI disclosure: <what was drafted, e.g. "this PR, its analysis and its tests"> <was/were> drafted with an AI model (<model name and version>) and reviewed by me before posting. The test results below are from actual runs.
  ```

  Fill in the parts that were drafted and the model you actually used, and
  drop the last sentence when there are no test results. Disclose in the PR or
  issue, not in commit trailers.

  "Reviewed by me" has to be true. As an agent, show the person you work for
  the full text you're about to post and wait for their approval before
  opening or editing a PR, issue or comment. If they haven't reviewed it, don't
  post it with this note; ask them, or leave it as a local draft.
- **Behaviour changes:** call each one out in the PR under its own heading and
  add it to `docs/src/content/docs/whats-changed.mdx`.
- **Issues:** repro, expected, actual, cause. Keep it short and leave out
  internal tracker IDs and private paths.
- **Design links:** when work rests on a Matrix thread or a gist, link it from
  the issue with a short human-written summary on top: the problem, the options,
  the choice and why.
- **Deviations:** an issue is the starting plan, not a contract. When a PR
  changes course from its issue, post a note on the issue before merging that
  says what changed and why.

## Code style

- Idiomatic Nix: use `inherit` for hyphenated identifiers in scope, not quoted assignment
- Idiomatic Nix: use `lib.optional` `lib.optionals` `lib.optionalAttrs` for basic conditionals
- Idiomatic Nix: avoid `with` — prefer `inherit` to bring names into scope. `with` obscures where bindings come from and breaks tooling.
- Error messages: prefix with `den:` for traceability (e.g., `throw "den: multiple __functor definitions at ..."`)
- Internal markers: double-underscore prefixed attrs (`__contentValues`, `__aspectChain`, `__fn`) are pipeline internals. Don't add new ones without understanding the classification and structural key filtering in `key-classification.nix`.
- Commenting: comments should describe why not what, code should be self documenting as to what
- Minimal changes: fix the bug, don't refactor surroundings
- Diagnose before reverting: the fix is usually one targeted change
- After 3+ workarounds in the same area, redesign the component instead of patching further

## Agent tooling

Harness-neutral agent material lives in `.agents/`. Each harness reaches it through a bridge in its own hardcoded location, so the content has one home and no copies.

- `.agents/skills/den-debugging/SKILL.md` — the bug workflow: read the report, trace the code path, write a failing test, fix, validate. Read it when starting on a bug. Claude Code discovers it through `.claude/skills/den-debugging`, a tracked symlink, and loads it from its own frontmatter description.

## Diagrams (den-diagram)

Diagram rendering lives in a separate repo: [denful/den-diagram](https://github.com/denful/den-diagram). Den keeps only the capture layer (`nix/lib/diag/capture.nix`) which runs the fx pipeline with tracing handlers.

**Capture** stays in den — `den.lib.capture.*`:

- `capture`, `captureAll`, `captureWithPaths`, `captureWithPathsWith`, `captureFleet`

**Rendering** lives in den-diagram — added as `inputs.den-diagram` in templates that need it:

```nix
diagram = inputs.den-diagram.lib;

# Two-step: capture in den, render in den-diagram
captured = den.lib.capture.captureWithPathsWith {
  classes = [ "nixos" "homeManager" ];
  root = den.lib.resolveEntity "host" { inherit host; };
  ctx = { inherit host; };
};
g = diagram.context {
  entries = captured.entries;
  ctxTrace = captured.ctxTrace;
  name = host.name;
};
rendered = diagram.toMermaid g;
```

Templates using den-diagram: `diagram-demo`, `fleet-demo`. Den's own flake has no den-diagram dependency; CI's fleet-demo template check fetches it through that template's lock.

## Debugging and tracing

For pipeline debugging, use `builtins.trace` temporarily to inspect values flowing through handlers:

```nix
innerValue = builtins.trace "keys: ${builtins.toJSON (builtins.attrNames innerValue)}" innerValue;
```

Remove all `builtins.trace` calls before committing — the pipeline code intentionally has none.

For structured pipeline tracing in tests, use the `trace` helper from `denTest`:

```nix
test-trace-example = denTest (
  { den, trace, ... }:
  let t = trace "myAspect" den.aspects.myAspect;
  in { expr = t.imports; expected = ...; }
);
```

Use `--show-trace` with `nix-unit` for full Nix evaluation stack traces on errors.

**Useful tracing points in the pipeline:**

- **Gate dedup** (`handlers/gate.nix`) — trace `dedupKey` and `isDuplicate` to see why an aspect is being skipped. The dedup key is `"${scopeId}/${identityKey}"`.
- **Emit-class collector** (`handlers/class-collector.nix`) — trace `loc` (`"${param.class}@${baseIdentity}"`) and `alreadyEmitted` to see what class modules are collected and whether dedup is suppressing entries.
- **Classification** (`handlers/classify.nix`) — trace the `classified` result to see how keys are partitioned into `classKeys`, `nestedKeys`, and `pipeKeys`.
- **Emit-classes** (`handlers/emit-classes.nix`) — trace `modules` from `unwrapContentValuesList aspect.${k}` to see what's actually being emitted for a class key.
- **Compile-static nested walk** (`handlers/compile-static.nix`) — trace `nestedToWalk` to see which nested keys are auto-walked vs suppressed.
