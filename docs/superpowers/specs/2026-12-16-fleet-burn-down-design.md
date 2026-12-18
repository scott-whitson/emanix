# Fleet burn-down — emanix, ordo and unidex, and nothing else

**Date:** 2026-12-16
**Status:** design, decisions settled; not yet planned
**Scope:** cross-repo — `~/projects/emanix` (with the emanix website at
`~/docs/org/websites/emanix`), `~/dotfiles`, `rafik:~/projects/ordo`,
`rafik:~/projects/unidex`, `rafik:~/projects/datacore-stacks`,
`~/projects/work/ecomms` (the TUI only), and the agent-shell-crew leftovers
**Trigger:** Scott, 2026-12-15: *"we need to absolutely burn everything to the
ground if we are going to have a cohesive EMANIX, ORDO, and UNIDEX. The best
part is no part — let's optimize for those three tools so we can pay attention
to PEARL with them."*
**Supersedes:** `2026-12-07-fleet-cohesion-design.md` and its plan. That spec's
passes A and B shipped, and its C6 (whistle on EWM) shipped on 2026-12-16; its
remaining C1–C2 work is carried here as pass 4.

## Why this exists

Three read-only inventories on 2026-12-15 covered dotfiles, emanix and its
website, ordo, unidex, ecomms, datacore-stacks and the agent-shell-crew
leftovers. They found code and data that serve none of the three tools, and
tools that reach into each other's repositories:

- **Dead or superseded.** ordo's self-improvement loop has never run a session.
  unidex's procedural memory has never held a row. unidex's harvest pipeline
  reads `~/.agent-shell/transcripts`, which nothing has written since
  2026-12-05. pi stopped being ordo's backend but is still installed on every
  host.
- **Duplicated.** There are two retrieval-eval harnesses, two markdown renderers
  and four copies of unidex's memory instructions.
- **In the wrong repository.** unidex's Emacs panel lives in dotfiles. ordo's chat
  glue, its ACP adapter and its Emacs dependencies live in emanix, a
  distribution that does not ship ordo. `emanix-ordo.el` lives in dotfiles.
- **Executed plans and frozen records**, about 20,000 lines across emanix, ordo,
  ecomms and datacore-stacks, which git history already keeps.

## The keep rule

A thing stays when it serves emanix, ordo or unidex, Pearl work through them,
the infrastructure they rely on (backups, sync, tailnet, secrets), or Scott's
personal life. Personal tools stay whatever their use: trading, photography,
games, mail, dictation and the plotter. Everything else goes.

## Decisions taken

- **D1. The no-conditions burns go as one set.** They are listed per pass below.
- **D2. pi goes entirely.** ordo keeps its native loop (OpenRouter) and its ACP
  backend (Claude Code). pi's package, its imperative `pi-bolt`, its extensions,
  themes, skills and agents, and every script that serves only pi are removed.
- **D3. ordo owns turning a conversation into memory.** `ordo-session-distill`
  has the session's own agent write durable memories with `unidex_remember`,
  with evidence. unidex's harvest, distill, nightly and inbox code and the
  dotfiles `unidex.nix` timer module are removed.
- **D4. ordo distills a session when it is closed** (Scott: "yes on close"),
  with the criteria in requirement O4.
- **D5. One retrieval-eval harness.** `ordo-eval` goes with the loop, its only
  caller. unidex's `evaluate` stays.
- **D6. ordo renders markdown with emanix's `markdown-modern`** and drops its
  vendored renderer, if a feasibility check passes (O6).
- **D7. Each tool owns its code.**
  - unidex's Emacs panel moves into the unidex repository.
  - ordo's glue that lives in emanix moves into ordo: `emanix-ordo-chat.el` and
    its check, the ACP adapter and its check, the `llm`, `async` and `plz`
    packages, and the org-roam `agents/` exclusion.
  - dotfiles' `emanix-ordo.el` moves into ordo.
  - unidex's memory instructions become the MCP server's own, and its MCP
    surface shrinks to five tools.
- **D8. Keep Hyperbole.** `bin/news` with `tools/news`, Beszel and `doctl` go.
- **D9. ecomms' MCP server and handoff board are on hold** and out of scope. Only
  the ecomms TUI and its plans go.
- **D10. emanix carries no WSL or Windows knowledge.** This is carried over from
  the fleet-cohesion spec's C1–C2.
- **D11. Transcripts go to an archive first.** `~/.agent-shell`, the per-project
  `.agent-shell/` directories and pi's sessions move to `~/conversation_archive`.
  Scott distills that archive separately as a final capture, then deletes it.
- **D12. unidex's pending inbox is discarded**, not distilled.
- **D13. ordo's search keeps its `sessions` and `claude` collections.** Only the
  dead collections go: the four pi collections and `agent-shell`.
- **D14. Crew sessions are never auto-distilled.**
- **D15. rafik's crew runs on ordo's own native backend**, not pi.
- **D16. The agent-shell-crew repository on GitHub is archived** by Scott.
- **D17. unidex's MCP tools are recall, remember, reject, claims and health.**
- **D18. The smaller removals go too** (Scott, 2026-12-16): ordo's crew board
  merges into its crew list and its dead `llm-ollama` require goes; emanix's
  zellij absence test and Google Docs tombstone comment go, and the website
  pages that describe agent-shell and pi are rewritten; datacore-stacks' orphan
  `scripts/README.md` and orgcapture's leftover state go; ecomms' never-built
  Maildir-sync spec and plan and `install-presence-hook.sh` go; rafik's
  `~/.local/share/minne-crew/` worktrees go; unidex's stale store files go after
  their contents are checked (U5).
- **D19. Procedural annotations become claims** (Scott, 2026-12-16). Live claims
  that carry procedural text in their `condition`, `advice` or `pitfall` columns
  (on rafik: 8, 27 and 13) keep it as ordinary claims (U2a).

**Already shipped:** datacore dropped EWM on 2026-12-16 (dotfiles `e97ba2c`).

## The shape of the change

Five passes. The receiving repositories change before anything is deleted
elsewhere. emanix elisp is loaded live from checkouts on every host, and ordo
from its checkout on rafik and from a pinned build elsewhere, so a deletion can
reach a running Emacs before its replacement does. Each pass lands on pushed
`main` and then deploys by the steps it names; most use `dot-update-fleet` from
rafik, which moves emanix and ordo only when the dotfiles lock or ordo pin is
bumped in the same pass.

| Pass | Repo | Receives | Removes |
|---|---|---|---|
| 1 | ordo, with one dotfiles edit | emanix's ordo glue, dotfiles' `emanix-ordo.el`, auto-distill | loop, self, eval, MELPA CI, executed docs, pi wiring, dead collections, maybe its markdown renderer |
| 2 | unidex | the panel from dotfiles, one instructions text | procedures, harvest/distill/nightly/inbox, bench, skills, findings doc, 14 MCP tools |
| 3 | dotfiles | the ordo pin bump, ordo's ACP adapter, ordo's Emacs packages | pi and everything that served only pi, `unidex.nix`, the panel, `emanix-ordo.el`, news, `doctl`, the offsite unit, stubs, the loop's leftovers |
| 4 | emanix | `platform-neutral` check | ordo glue and its deps, WSL references, executed docs, stale site content |
| 5 | datacore-stacks, ecomms, leftovers | — | portal, Homepage, Beszel, Debian docs, ecomms TUI, agent-shell-crew clone, `mind.mv2` caches |

Before pass 1: the transcripts move to `~/conversation_archive` (D11).

## Pass 0 — archive the transcripts

- **P0.1.** Before any pass deletes a reader, these move into
  `~/conversation_archive/<host>/` on the host that holds them, keeping their
  relative paths:
  - `~/.agent-shell` on rafik and whistle;
  - every `.agent-shell/` directory under `~/projects` on rafik and whistle;
  - `~/.pi/agent/sessions`, from rafik only. `~/.pi/agent` is Syncthing-synced,
    so one host's copy is complete and a deletion propagates.
- **P0.2.** `~/conversation_archive` is a deliberate, temporary exception to the
  clean-home rule (only Downloads, dotfiles, projects, docs and clients at the
  top of `$HOME`). It ends when Scott has distilled it and deletes it.
  `dot-drift-check` reports it as a known exception, not as drift.
- **P0.3.** Check: a script run on each host lists every source directory of
  P0.1 and fails while any of them still exists or the archive lacks it.

## Pass 1 — ordo

- **O1. ordo receives its glue from emanix and dotfiles.**
  - `emanix-ordo-chat.el` (save before a prompt, the mode-line cost) merges into
    ordo's `ordo-chat-usage.el`, so ordo has one cost display.
  - The ACP adapter (`agent-acp/wrappers.nix`, `home/agent-acp.nix`) and its
    check move to ordo's repository as a Nix expression ordo's consumers import.
  - dotfiles' `emanix-ordo.el` moves into ordo as ordo's corpus configuration,
    without its dead capture fallbacks (D1).
  - The ACP adapter lives in ordo as `nix/agent-acp.nix`. ordo has no flake,
    so dotfiles imports it from the pinned ordo source (F5).
- **O2. The loop and its harness are gone.** `ordo-loop.el`, `ordo-self.el`,
  `ordo-eval.el` and their tests are deleted, with every hook into them:
  `ordo-native-tools.el`, `ordo-native-delegate.el`, `ordo-chat.el`,
  `ordo-sessions.el`, `ordo-serve.el`, and emanix-ordo's key.
- **O3. pi is gone from ordo.**
  - The `"pi"` provider and its `pi-bolt --acp` mapping are removed from
    `ordo-config.el`.
  - The pi collections (`pi`, `pi-lens`, `pi-subagents`, `pi-intercom`) and the
    empty `agent-shell` collection are removed from the index plan, and their
    rows are deleted from `ordo.sqlite`.
  - `ordo-config.el` no longer requires `llm-ollama`, a backend for a service no
    host runs (D18).
- **O4. A session the user closes is distilled.** A session is closed by the
  user when its chat buffer is killed by a user command (`kill-buffer`,
  `kill-current-buffer`, or ordo's own end-session command). ordo's internal
  kills, made when `ordo-sessions--wake` resumes a finished session and when
  `ordo-sessions--remove` deletes or archives one, bind
  `ordo-session--internal-kill` to t, and the close hook ignores them. On a
  user close, ordo runs the same distill as `m` in the sessions pane, without
  asking, and moves the transcript to `ordo-session-archive-directory` when it
  ends. It does so only when all of these hold:
  - the session is not a crew session (D14). ordo-crew marks every session it
    starts with a `:crew` property on the session record;
  - the session has at least 2 user turns;
  - the session record has no `:distilled` timestamp. Every distill that
    completes sets it, whether `m` or a close started it and whatever the answer
    at `m`'s archive prompt, and the record is saved with the session, so the
    mark survives a restart.

  Cases:
  - A session with 2 or more user turns is closed by the user: it is distilled
    and archived.
  - A crew lane's session is closed: it is not distilled.
  - A session with 1 user turn is closed: it is not distilled.
  - A session distilled with `m`, where the user answered no at the archive
    prompt, is later closed: it is not distilled again.
  - `m` resumes a finished session, which kills its old buffer: that kill starts
    no distill.

  A distill that fails or is cancelled archives nothing and sets no mark, as `m`
  does today.
- **O5. rafik's crew backend is ordo's native loop** (D15). The `"pi"` crew
  backend and model in dotfiles `personal.el` become the native backend with the
  same model, `deepseek/deepseek-v4.1-flash`. This dotfiles edit lands and
  deploys together with O3, because O3 removes the `"pi"` provider that rafik's
  crew uses today.
- **O6. Markdown, decided by a feasibility check.** The plan first proves whether
  `markdown-modern` can render a region of an ordo chat buffer as
  `ordo-markdown.el` does today: headings, code blocks with language faces,
  lists, links, and tables. If it can, `ordo-markdown.el` (6,206 lines) is
  deleted, its 42 call sites use `markdown-modern`, and ordo's
  Package-Requires and the dotfiles pin's `packageRequires` gain
  `markdown-modern`. If it cannot, ordo keeps its renderer and the spec's
  decision log records what was missing.
- **O6a. One crew view** (D18). `ordo-crew-board.el` merges into
  `ordo-crew-list.el`: the board's per-work-item view becomes a grouping of the
  list over the same queue, and the board's file and test go.
- **O7. Burned with no condition** (D1): the executed plans and dated records
  in `docs/`, `.github/workflows/melpa.yml` and `.elpaignore`. Two deliberate
  exceptions stay, because live code and status depend on them: the designs that
  code headers cite (for example `ordo-sessions.el` cites
  `docs/design/2026-12-10-distill-a-conversation.md`), and
  `docs/2026-11-29-next-steps.md`, the live status table.
- **O8. Deploy:** ordo's checkout on rafik is pulled; ordo-serve and the
  interactive Emacs restart, because O2 deletes features they load. Pinned hosts
  receive the change through F5.

## Pass 2 — unidex

- **U1. unidex receives its panel.** `scott-unidex.el`, its test and its check
  move from dotfiles into the unidex repository under `elisp/`. dotfiles loads it
  from there. The panel's nightly block goes with nightly (U3).
- **U2. Procedural memory is gone.** Sessions, steps and guidance are removed
  from the model, gateway, store, engine, MCP, CLI and tests. A migration in
  unidex's store code drops the procedural tables when a store opens; they have
  never held a row on any host.
- **U2a. Procedural annotations are converted** (D19). On open, for every claim
  with non-empty `condition`, `advice` or `pitfall`, the migration writes one
  ordinary claim per field through the gateway: same subject and scope,
  predicate `condition`, `advice` or `pitfall`, the text as the object, and
  evidence citing the original claim. A second open converts nothing new. The
  original rows are left unchanged.
- **U3. The harvest pipeline is gone.** `harvest.py`, `distill.py`, `nightly.py`,
  the inbox, and the `HOST_ENDPOINTS` and `HOST_MODELS` tables are removed with
  their tests. The inbox table is dropped by the same migration as U2, so its
  pending rows are discarded (D12).
- **U4. The MCP surface is five tools** (D17): `unidex_recall`, `unidex_remember`,
  `unidex_reject`, `unidex_claims`, `unidex_health`. The server's `instructions`
  carry the one memory guidance text; the pi skill, unidex's `skills/` and the
  dotfiles pi skill text are its other copies and go.
- **U5. Burned with no condition** (D1): `bench/`, `skills/` and
  `docs/agent-shell-crew-findings.md`. With D18:
  - the 227 orphan `bge-small-en-v1.5` embedding rows are deleted; no live
    recall arm reads them;
  - each stale store file beside the live store (`rafik.sqlite.sqlite`,
    `scott-*.sqlite`, `user.sqlite`, `legacy/`) is deleted only after a check
    shows every claim in it is also in the live store. A file with claims the
    live store lacks is merged first with `unidex merge`, then deleted.
- **U6. Deploy:** the `uv tool` snapshot of `unidex-mcp` is reinstalled on every
  host that runs it, after U2–U4 are on `main`. `dot-update-fleet` does not do
  this; the pass does it on each host.

## Pass 3 — dotfiles

- **F1. pi is gone, with everything that served only pi** (D2):
  - `pkgsUnstable.pi-coding-agent`, `home/scott/pi.nix` and the
    `home/scott/pi/` tree, `bin/dot-theme-apply-pi`, `bin/pi-session-archive`,
    and `pi-bolt` on each host where it was installed by hand.
  - The `pi-agent` folder leaves the Syncthing fleet in
    `modules/syncthing-fleet.nix`, and `checks/fleet-ignores.nix` stops
    expecting `.pi/agent/.stignore`. Only after the folder is gone from every
    host's configuration is `~/.pi/agent` deleted on each host.
  - pi mentions in `bin/dot-ai-update`, `bin/dot-evacuate`, `bin/dot-context`,
    `home/scott/agent-rules.md`, RUNBOOK and README, and the pi-bolt note in
    ordo-serve's PATH comment, are removed or rewritten.
- **F2. What pi carried for ordo and for Scott keeps working.**
  - The `openrouterAuthSeed` activation in `modules/secrets.nix`, which seeds
    ordo's `~/.config/ordo/auth.json`, is gated on the host running ordo
    instead of on `scott.pi.enable`.
  - `scott-openrouter.el`, a personal tool, reads `~/.config/ordo/auth.json`
    instead of `~/.pi/agent/auth.json`.
- **F3. unidex's nightly is gone:** `home/scott/unidex.nix` and its commented
  enable line on rafik.
- **F4. The moved code is gone from dotfiles:** `scott-unidex.el` with its test
  and check (now in unidex), and `emanix-ordo.el` with its test and check (now
  in ordo). `personal.el` loads both from their tools.
- **F5. dotfiles carries what ordo now owns.**
  - The ordo pin is bumped to the pass 1 commit, so hosts without an ordo
    checkout load ordo's corpus configuration and chat glue from the pin.
  - dotfiles imports ordo's `nix/agent-acp.nix` from the pinned source, so the
    Claude Code ACP backend that D2 keeps is installed on every host before
    emanix drops its copy.
  - `llm`, `async`, `plz` and `transient` are added to
    `emanix.emacs.extraPackages`, so an Emacs loading ordo from a checkout still
    has them once emanix drops them (E1).
- **F6. The loop's leftovers are gone:** `pkgs.bubblewrap`, declared only for the
  loop's sandbox; the self-improvement loop in ordo-serve's description; and the
  loop as the reason given for loading ordo from its checkout.
- **F7. Burned with no condition** (D1, D8): `bin/news` with `tools/news`,
  `doctl`, the `dotfiles-offsite` unit in `modules/fleet-status.nix`, and the pi
  `AGENTS.md` stub.
- **F8. Deploy:** `dot-update-fleet` from rafik, then the `pi-agent` folder
  deletion of F1 on each host.

## Pass 4 — emanix

- **E1. ordo's glue and its dependencies are gone** (D7): `emanix-ordo-chat.el`
  and `checks/ordo-chat-glue.nix`, `agent-acp/`, `home/agent-acp.nix` and its
  check, and `llm`, `async` and `plz` from `emacs/packages.nix`. They are removed
  only after passes 1 and 3 are deployed.
- **E1a. The org-roam `agents/` exclusion stays in emanix**, a recorded
  exception to D7. It must apply before org-roam's startup sync, which runs in
  emanix `config.el` before any consumer file loads, so neither ordo nor
  dotfiles can set it in time. Its comment states the generic reason: a large
  machine-written org tree under the roam directory.
- **E2. emanix carries no WSL or Windows knowledge** (D10).
  - `emanix.role` becomes `types.str`, default `"workstation"`; emanix only
    exports it.
  - `checks.role-wsl` and its check-index entry go.
  - The launcher's `WAYLAND_DISPLAY` probe and the `frame-title-format` form
    go. whistle's copies already live in dotfiles: `ec_precheck` and the
    session environment.
  - Every tracked file the `platform-neutral` check matches is edited, code and
    prose alike: comments, `README.md`, `WALKTHROUGH.md` and `CONTRIBUTING.md`
    each state the generic reason or drop the reference. The check's output is
    the complete work list. Dated decision records (`docs/decisions/`) and
    third-party patch bodies (`patches/`) are history and keep their text.
- **E3. Burned with no condition** (D1): the executed plans and specs under
  `docs/superpowers/`, including the fleet-cohesion pair this spec supersedes,
  and `docs/README.md`, which indexes only that archive. The directory stays for
  live specs. With D18: the zellij absence test in `emanix-theme-test.el`, and
  the Google Docs tombstone comment in `config.el`.
- **E4. The website describes what exists.** `output/` and the empty `posts/`
  go. Every page that describes `emanix-agent-shell.el`, pi, or `C-c C-'` as a
  distro binding is rewritten for ordo and unidex as they ship (D18). The site
  is edited on rafik and never deployed by this work.
- **E5. Deploy:** emanix lands through the rafik relay, the dotfiles lock is
  bumped to it and pushed, and `dot-update-fleet` runs from rafik. The emanix
  checkouts are pulled after the switch.

## Pass 5 — datacore-stacks, ecomms, leftovers

- **S1. datacore-stacks:** the `bootstrap-portal` stack, the Homepage and Beszel
  services with their runtime state on datacore, and the Debian cutover
  documents and snapshots are deleted. With D18, so are the orphan
  `scripts/README.md` and orgcapture's leftover state directory on datacore.
  `docs/architecture.md` and `README.md` stop describing what was removed. Deploy: on datacore, the removed services
  are stopped with `docker compose` from the updated files; `dot-update-fleet`
  does not deploy compose stacks.
- **S2. ecomms** (D9 limits this to the TUI): `ecomms/app.py`, `__main__.py`,
  `widgets/`, the `textual` dependency, the `ecomms` script entry, and the
  TUI-era plans and specs. With D18: the never-built Maildir-sync spec and plan,
  and `scripts/install-presence-hook.sh`, which the hooks in dotfiles'
  `settings.json` replace. The CLI, the Emacs front end, the MCP server and the
  handoff board are unchanged.
- **S3. Leftovers:** the agent-shell-crew clone on whistle and its configuration
  directories (`~/.config/emacs/agent-shell-crew/`, `~/.config/emacs/agent-shell/`)
  are deleted; Scott archives its GitHub repository (D16). The orphan `mind.mv2`
  caches in the six work repositories, and rafik's `~/.local/share/minne-crew/`
  worktrees (D18), are deleted.

## What happens to existing records

| Kind | Effect |
|---|---|
| unidex claims, evidence, entities, tombstones, scopes, contradictions | Unaffected; the migration touches only the procedural tables and the inbox |
| unidex procedural tables (sessions, steps), `settles`, guidance | Dropped by the store migration; empty on every host (guidance was computed, `settles` never written) |
| unidex procedural annotations on claims (`condition`, `advice`, `pitfall`) | Converted into ordinary claims citing the original (U2a); the columns stay in older stores, unread |
| unidex inbox rows, including the pending ones | Dropped by the same migration, unprocessed (D12) |
| unidex orphan `bge-small-en-v1.5` embedding rows | Deleted (U5) |
| unidex stale store files | Deleted after a check; any claim the live store lacks is merged in first (U5) |
| ordo index rows of the pi and `agent-shell` collections | Deleted from `ordo.sqlite`; `sessions`, `claude` and every document collection are unaffected |
| ordo transcripts in `~/.local/share/ordo/sessions` | Unaffected; auto-distill moves a closed session's transcript to `ordo-session-archive-directory`, as `m` does |
| ordo session records | Gain `:distilled` (set on each completed distill) and, for crew sessions, `:crew`; existing records have neither and read as not distilled and not crew |
| ordo `config.eld` | The pi provider entry is removed; the plan reads the live file first |
| ordo crew profiles and queues | rafik's profiles change backend from pi to native (D15); queues are unaffected |
| `~/.agent-shell`, per-project `.agent-shell/`, pi sessions | Moved to `~/conversation_archive` (P0.1); Scott distills, then deletes |
| `~/.pi/agent` (everything else) | Deleted on each host after the `pi-agent` folder leaves the Syncthing configuration (F1) |
| `~/.config/ordo/auth.json` | Unaffected; still seeded from the OpenRouter secret (F2) |
| `mind.mv2` caches, agent-shell-crew clone and config, minne-crew worktrees | Deleted |
| datacore portal, Homepage, Beszel and orgcapture state | Deleted |
| Secrets, backups, Syncthing folders, personal data | Unaffected |

## Tests

One runnable check per pass, each failing if its pass is undone.

- **Pass 0 — the archive script of P0.3.**
- **Pass 1 — ordo ERT.**
  - Auto-distill cases (the five in O4): only the first starts a distill.
  - The crew list groups by work item, and `ordo-crew-board` is no longer a
    feature.
  - An absence test fails when `ordo-loop`, `ordo-self` or `ordo-eval` can be
    required, or when `ordo-config` maps any provider to `pi-bolt`.
- **Pass 2 — unidex pytest.**
  - The MCP server lists exactly the five tools of D17.
  - A store opened from a fixture with procedural and inbox tables has neither
    after opening, and its claims are unchanged.
- **Pass 3 — the dotfiles `fleet-cohesion` check**, extended to fail when any
  host's packages include `pi-coding-agent`, when any host defines a
  `unidex-nightly` unit or a `pi-agent` Syncthing folder, when
  `personal-lisp/` contains `scott-unidex.el` or `emanix-ordo.el`, or when a
  host lacks `claude-agent-acp`. Its header stops citing the superseded spec.
- **Pass 4 — emanix `platform-neutral`.** It fails when a tracked file outside
  `docs/superpowers/`, `docs/decisions/` and `patches/` matches `wsl`,
  `glazewm`, `/mnt/c/` or `onedrive`, case-insensitively; the check excludes its
  own file. A second assertion evaluates the package list of
  `emacs/packages.nix` and fails when any package's `pname` is `llm`, `async`
  or `plz`, or when `agent-acp/` exists.
- **Pass 5 — a datacore-stacks check script** that fails when any compose file
  defines a `bootstrap-portal`, `homepage` or `beszel` service.

## Acceptance

- After pass 1 on rafik:
  - An interactive session with 2 user turns, when closed, writes at least one
    unidex claim and moves its transcript to `ordo-session-archive-directory`.
  - A crew lane's session, when closed, writes nothing.
  - A crew turn on rafik runs on the native backend.
  - `ordo-search` finds results from `sessions`.
- After pass 2:
  - The Claude Code MCP list on whistle shows exactly the five unidex tools.
  - The unidex panel opens on rafik and whistle.
- After pass 3:
  - `command -v pi` fails on every host.
  - `dot-update-fleet` switches all three hosts.
- After pass 4: `nix flake check` passes in emanix and dotfiles, and ordo works
  on rafik and whistle with emanix no longer carrying its glue.
- After pass 5: `docker ps` on datacore lists no portal, Homepage or Beszel
  container, and the other stacks are up.

## Risks

- **Live elisp.** emanix and ordo elisp is loaded from checkouts. If pass 4's
  emanix deletions reach a checkout before passes 1 and 3 are deployed, ordo
  loses its chat glue and its cost display until they land. The pass order
  prevents this; the plan pulls checkouts only after each pass deploys.
- **The org-roam exclusion moves.** If ordo applies it after org-roam's autosync
  starts, Emacs can loop on startup sync over the crew archive. The plan proves
  the order on rafik before emanix drops its copy.
- **Auto-distill cost.** Each qualifying close spends one agent turn. The
  2-user-turn floor and the crew exclusion bound it; the plan reports a week's
  count after deployment.
- **The markdown swap may not fit.** O6 makes it conditional, so ordo keeps
  working either way.
- **Syncthing and `~/.pi/agent`.** Deleting a synced folder's contents on one
  host while the folder is still shared would delete them on every peer. F1
  removes the folder from the fleet configuration first, and P0.1 archives pi's
  sessions from rafik before anything is removed.

## Decision log

- **2026-12-16, O6: ordo keeps `ordo-markdown.el`.** The feasibility check
  rendered one fixture both ways in batch Emacs with `markdown-modern` 2.0.0.
  Headings, bold, links and ordered lists matched; fenced code and tables were
  acceptable. Nested list items were not rendered: the list-item renderer
  anchors its match at `^`, and a nested node starts after its indentation.
  ordo's chat also depends on renderer behaviour `markdown-modern` does not
  have: protection of a streaming reply and an open code fence, frozen ranges,
  `path:line` file links, image scaling, motion between links, images, source
  blocks and quotes, and a table-cell API. `markdown-modern` draws a whole
  buffer through overlays, while `ordo-markdown` rewrites text in place, so the
  swap is a port, not a rename. Revisit if `markdown-modern` gains region
  rendering for nested lists and a streaming mode.
- **2026-12-16, O4: what counts as a close.** No ordo command ends a session and
  kills its buffer (`k` in the sessions pane ends it and keeps the buffer), so a
  close is `kill-buffer` or `kill-current-buffer` on a chat buffer. A third
  internal kill, `ordo-chat--make-buffer` discarding a buffer that failed to
  draw, is marked internal like the other two. A session closed while its turn
  is still running is not distilled, as `m` refuses it today.
- **2026-12-16, O4: closing many sessions at once.** Scott decided that a
  batch close above `ordo-session-distill-ask-above` (default 3) sessions asks
  once before distilling them all. A single close still distills without
  asking.

## Out of scope

ecomms' MCP server and its ConnectWise handoff board (D9); Hyperbole (D8);
everything personal (the keep rule); the backup, sync, tailnet and secrets
infrastructure; Neomacs' terminal redisplay bugs; the EWM fork's further work.
