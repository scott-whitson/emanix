# Fleet Burn-down Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove everything in the fleet that serves none of emanix, ordo and unidex (or Pearl through them), and move each tool's code into its own repository.

**Architecture:** Six passes in order. Pass 0 archives transcripts. Passes 1 and 2 change the receiving repositories (ordo, unidex). Passes 3 and 4 delete from dotfiles and emanix only after the receivers are deployed. Pass 5 clears datacore-stacks, the ecomms TUI and leftovers. Each pass lands on pushed `main` and deploys by its named step before the next starts.

**Tech Stack:** Emacs Lisp (ERT), Python (pytest, uv), Nix flakes / NixOS / Home Manager, Docker Compose, bash.

**Spec:** `~/projects/emanix/docs/superpowers/specs/2026-12-16-fleet-burn-down-design.md`. Requirement IDs (P0.1, O4, U5, F2, E2, S1) and decisions (D1–D18) refer to it.

## Global constraints

- **Where code lives:** ordo and unidex are edited on rafik (`~/projects/ordo`, `~/projects/unidex`). dotfiles, emanix and ecomms are edited on whistle. datacore-stacks is edited on rafik and deployed to datacore. The emanix website is edited on rafik and never deployed.
- **Pushes:**
  - ordo and unidex from rafik;
  - dotfiles direct from whistle;
  - emanix from whistle through a throwaway bare relay on rafik (`reference_emanix_push_relay`);
  - datacore-stacks from rafik.
- **Commits:** no `Co-Authored-By` trailer. One commit per task unless a task says otherwise. Messages say why.
- **Fleet deploys:** `dot-update-fleet` runs detached on rafik: `systemd-run --user --unit=fleet-update zsh -lc "cd ~/dotfiles && ~/dotfiles/bin/dot-update-fleet"`. Watch its journal, and never rebuild whistle while a crew runs.
- **Whistle's Emacs:** this Claude session runs inside whistle's EWM Emacs, so restarting `ewm-session` ends it. Scott does those restarts.
- **Rafik's Emacs:** rafik's interactive Emacs is its desktop, so restarting it is Scott's step.
- **Live elisp:** emanix elisp loads from checkouts on every host, and ordo from its checkout on rafik and from the dotfiles pin elsewhere. No deletion is pushed before the replacement it depends on has been deployed.
- **Checks:** each pass's check is written failing first, seen to fail, then made to pass.

## Review focus

1. **Auto-distill firing on ordo's own buffer kills.** Expected: no distill on resume, delete or archive. Pinned by the O4 ERT cases in Task 5.
2. **A pinned host (whistle, datacore) losing ordo's corpus configuration or the Claude Code ACP backend between pass 3 and pass 4.** Expected: both present after pass 3's deploy. Pinned by the `claude-agent-acp` assertion in Task 17, and by Task 18's acceptance on whistle.
3. **The unidex migration touching claims.** Expected: claims, evidence, entities and tombstones byte-identical across the migration. Pinned in Task 12.
4. **`~/.pi/agent` deleted while still shared.** Expected: the folder leaves every host's Syncthing configuration first. Task 16 orders it.
5. **The org-roam `agents/` exclusion.** Expected: still in emanix `config.el` after pass 4 (E1a). Task 20 must not delete it.

---

## Pass 0 — archive the transcripts

### Task 1: Move transcripts into `~/conversation_archive` (P0.1–P0.3)

- [x] On rafik and on whistle, run the move. `mv` within one filesystem keeps timestamps:

```bash
host=$(hostname -s); dest=~/conversation_archive/$host; mkdir -p "$dest"
[ -d ~/.agent-shell ] && mv ~/.agent-shell "$dest/agent-shell"
find ~/projects -maxdepth 4 -type d -name .agent-shell -prune | while read d; do
  rel=${d#$HOME/}; mkdir -p "$dest/$(dirname "$rel")"; mv "$d" "$dest/$rel"
done
# pi sessions: rafik only (~/.pi/agent is Syncthing-shared; one copy is complete)
[ "$host" = rafik ] && [ -d ~/.pi/agent/sessions ] && mv ~/.pi/agent/sessions "$dest/pi-sessions"
```

- [x] P0.3 check on each host. It must print nothing:

```bash
[ -e ~/.agent-shell ] && echo "~/.agent-shell still exists"
find ~/projects -maxdepth 4 -type d -name .agent-shell
[ "$(hostname -s)" = rafik ] && [ -e ~/.pi/agent/sessions ] && echo "pi sessions still in place"
```

- [x] `~/projects` syncs between rafik and datacore, so a moved `.agent-shell/` directory disappears on datacore too. Check datacore with the same `find`.
- [x] Add `conversation_archive` to `dot-drift-check`'s known exceptions, with a comment that it ends when Scott deletes it (P0.2). Commit in dotfiles: `drift: allow ~/conversation_archive until its final distill`.

---

## Pass 1 — ordo (rafik), plus one dotfiles edit

### Task 2: ordo receives its glue (O1)

**Files:** in ordo, `ordo-chat-usage.el`, new `ordo-corpus.el`, new `nix/agent-acp.nix`, their tests. Sources: emanix `emacs/lisp/emanix-ordo-chat.el` and `emacs/test/emanix-ordo-chat-tests.el`; emanix `agent-acp/wrappers.nix` and `home/agent-acp.nix`; dotfiles `home/scott/emacs/personal-lisp/emanix-ordo.el` and its test.

- [x] Port the emanix-ordo-chat tests into ordo's test suite first, renamed for `ordo-chat-usage`. Run `test/run.sh`; they fail.
- [x] Merge save-before-prompt and the mode-line cost into `ordo-chat-usage.el`, so there is one cost display. Delete whatever in `ordo-chat-usage.el` duplicates it.
- [x] Copy `emanix-ordo.el` into ordo as `ordo-corpus.el`, with feature `ordo-corpus`. Drop the dead capture fallbacks: `emanix/ordo-capture`, `ordo-ask-vault` and `ordo-ask-options`. ordo loads it when `ordo-corpus` is on `load-path`; dotfiles switches to it in Task 15. Port its test.
- [x] Copy the ACP adapter into ordo as `nix/agent-acp.nix`: a Home Manager module with the same options and wrappers as emanix `home/agent-acp.nix`, importing its wrappers from `nix/agent-acp-wrappers.nix`. Port `checks/agent-acp-wrapper.nix` as `nix/agent-acp-check.nix`.
- [x] `test/run.sh` passes.

### Task 3: Burn the loop, self and eval (O2)

- [x] Add `test/test-ordo-no-loop.el`. It fails while `ordo-loop`, `ordo-self` or `ordo-eval` can be required. Run it and see it fail.
- [x] Delete `ordo-loop.el`, `ordo-self.el`, `ordo-eval.el` and their tests and fixtures.
- [x] Remove every hook into them. For each, grep for `ordo-loop`, `ordo-self` and `ordo-eval`, and leave nothing that names them:
  - `ordo-native-tools.el`: the forbidden lists;
  - `ordo-native-delegate.el`: the scratch directory;
  - `ordo-chat.el`;
  - `ordo-sessions.el`;
  - `ordo-serve.el`: the `(require 'ordo-loop)`.
- [x] `test/run.sh` passes.

### Task 4: Take pi out of ordo; drop dead collections (O3, D18)

- [x] Extend `test/test-ordo-no-pi.el` to fail when `ordo-config` maps any provider to `pi-bolt`. Run it and see it fail.
- [x] Remove the `"pi"` provider and its `pi-bolt --acp` mapping from `ordo-config.el`, and the `(require 'llm-ollama)` and its default.
- [x] Remove `pi`, `pi-lens`, `pi-subagents`, `pi-intercom` and `agent-shell` from the index plan in `ordo-index.el`.
- [x] Add `ordo-drop-collection (name)` to `ordo-db.el`. It deletes a collection's chunks, vectors, FTS rows and provenance in one transaction. Add an ERT test against a temporary database.
- [x] Read the live `~/.config/ordo/config.eld` and remove a `pi` provider entry if present. Report the diff. (Found at implementation: no pi entry. At deploy, `:enabled-collections` lists the dead `"agent-shell"` and omits `"sessions"`; Task 9 fixes both so the daemon's search covers `sessions`, per D13.)
- [x] After Task 9 deploys the code, run `ordo-drop-collection` for the five names in the ordo-serve daemon (`emacsclient -s ordo -e ...`). Record the chunk count per collection before and after.

### Task 5: Auto-distill on a user close (O4)

**Files:** `ordo-session.el`, `ordo-sessions.el`, `ordo-crew.el`, tests.

- [x] Write the five O4 cases as ERT tests first, with the distill call stubbed so it records instead of starting a turn:
  1. a session with 2 user turns, buffer killed by `kill-buffer` as a command: distill starts once;
  2. a session marked `:crew`, killed: no distill;
  3. a session with 1 user turn, killed: no distill;
  4. a session with a `:distilled` timestamp, killed: no distill;
  5. `ordo-sessions--wake` on a finished session, which kills its old buffer: no distill.

  Run them and see 1 fail.
- [x] `ordo-crew.el`: every session it starts gets `:crew t` on its record.
- [x] `ordo-session.el`: completing a distill sets `:distilled` to the current time and saves the record. This happens whatever started the distill and whatever the archive answer. A failed or cancelled distill sets nothing.
- [x] `ordo-sessions--wake` and `ordo-sessions--remove` bind `ordo-session--internal-kill` to t around their `kill-buffer`.
- [x] Add a buffer-local `kill-buffer-hook` in chat buffers. When all O4 conditions hold and `ordo-session--internal-kill` is nil, it runs the same distill entry `m` uses, with the prompt answered yes and the transcript moved to `ordo-session-archive-directory` at the end.
- [x] All five tests pass, and `test/run.sh` passes.

### Task 6: Markdown feasibility, then swap or record (O6)

- [x] Feasibility, reported before any code change. Open a chat buffer in a scratch Emacs (`emacs -Q` with ordo and `markdown-modern` on `load-path`; never a second daemon on rafik), insert a fixture reply, and render it once with `ordo-markdown` and once with `markdown-modern` on the same region. The fixture has headings, a fenced code block with a language, nested lists, links and a table. Report per element: same, different but acceptable, or missing.
- [x] If every element is the same or acceptable:
  - replace the 42 call sites with `markdown-modern`;
  - delete `ordo-markdown.el` and its tests;
  - add `markdown-modern` to ordo's `Package-Requires`;
  - note that Task 15 must add it to the dotfiles pin's `packageRequires`.
- [x] Otherwise: change no code, and add a "Decision log" entry to the spec saying which elements were missing.

### Task 7: One crew view (O6a, D18)

- [x] Add an ERT test that `ordo-crew-list` can group by work item and that `ordo-crew-board` is not a feature. See it fail.
- [x] Move the board's per-work-item view into `ordo-crew-list.el` as a grouping. Delete `ordo-crew-board.el` and its test, and rebind any key that pointed at the board to the list's grouping.
- [x] `test/run.sh` passes.

### Task 8: Burn ordo's dead docs and CI (O7)

- [x] Delete the executed plans and dated records under `docs/` and `docs/design/`, keeping:
  - every design file a code header cites (`grep -rn "docs/design/" *.el`);
  - `docs/2026-11-29-next-steps.md`;
  - `docs/crew-design.md` and `docs/mcp.md`, which describe current code.
- [x] Delete `.github/workflows/melpa.yml` and `.elpaignore`.
- [x] `test/run.sh` passes. Grep the README for links to deleted files and fix them.

### Task 9: Rafik's crew on the native backend; deploy pass 1 (O5, O8)

- [x] dotfiles `personal.el`: the non-`wsl` crew backend becomes ordo's native backend with model `deepseek/deepseek-v4.1-flash`. Commit in dotfiles: `emacs: rafik's crew runs on ordo's native loop, not pi`.
- [x] Push ordo from rafik (Tasks 2–8). Pull the checkout on rafik.
- [x] Push dotfiles, then run the fleet update (constraints).
- [x] Restart ordo-serve on rafik: `systemctl --user restart ordo-serve`.
- [x] **(Scott)** Restart rafik's desktop Emacs (log out and back in on tty1), because Task 3 deletes features it has loaded.
- [x] Run Task 4's collection drops.
- [x] Edit the live `~/.config/ordo/config.eld`: remove `"agent-shell"` from `:enabled-collections`, add `"sessions"`, and drop the header comment about the loop's gate. Back the file up first; restart ordo-serve after.
- [x] Pass 1 acceptance on rafik:
  - close an interactive session with 2 user turns, and see at least one new unidex claim and the transcript in `ordo-session-archive-directory`;
  - close a crew lane's session, and see no new claim;
  - check a crew turn runs on the native backend;
  - check `ordo-search` returns `sessions` results.

---

## Pass 2 — unidex (rafik)

### Task 10: unidex receives its panel (U1)

- [x] Copy dotfiles `personal-lisp/scott-unidex.el`, `test/scott-unidex-test.el` and `checks/unidex-elisp.nix` into unidex as `elisp/unidex.el`, `elisp/test/unidex-test.el` and an ERT runner script `elisp/test/run.sh`.
- [x] Drop the panel's nightly block (U3).
- [x] Rename the `scott/` prefixes to `unidex-`. Keep the old command names as obsolete aliases until Task 15 switches dotfiles.
- [x] `elisp/test/run.sh` passes.

### Task 11: Drop procedural memory and the harvest pipeline (U2, U3)

- [x] Write the migration test first. Open a fixture store that has the procedural tables, the inbox, claims and tombstones, and assert after opening:
  - the procedural tables and the inbox are gone;
  - every claim, evidence, entity and tombstone row is unchanged;
  - opening again is a no-op.

  See it fail.
- [x] Add the migration to the store-open path in `sqlite_store.py`.
- [x] Remove sessions, steps and guidance from `model.py`, `gateway.py`, `sqlite_store.py`, `engine.py`, `store.py`, `mcp.py` and `cli.py`, with `tests/test_procedures.py`.
- [x] Delete `harvest.py`, `distill.py` and `nightly.py`, the inbox code, `HOST_ENDPOINTS` and `HOST_MODELS`, and their tests and CLI verbs.
- [x] Run `uv run pytest` and `uv run pyright` (if configured); both pass. `test_no_bypass` still passes.

### Task 12: Five MCP tools and one instructions text (U4)

- [x] Change `tests/test_mcp.py` to assert the tool list is exactly `unidex_recall`, `unidex_remember`, `unidex_reject`, `unidex_claims` and `unidex_health`, and that the server's `instructions` contain the memory guidance. See it fail.
- [x] Remove the other 14 tools from `mcp.py`. Write the guidance into the server's `instructions`, adapted from the dotfiles pi skill text, which is the most complete copy.
- [x] Tests pass.

### Task 13: unidex burns, orphan rows, stale stores (U5, D18)

- [x] Delete `bench/`, `skills/` and `docs/agent-shell-crew-findings.md`. Remove their mentions from `README.md` and `docs/DESIGN.md`.
- [x] On rafik, count the `bge-small-en-v1.5` rows, delete them, and report before and after. Back up `~/.unidex/rafik.sqlite` first with sqlite's `.backup`.
- [x] For each stale store file (`rafik.sqlite.sqlite`, `scott-*.sqlite`, `user.sqlite`, `legacy/`):
  1. List claims whose ids or values are absent from the live store. Report the count per file.
  2. If any exist, `unidex merge` that file into the live store, then re-check that none are missing.
  3. Delete the file.

### Task 14: Deploy pass 2 (U6)

- [x] Push unidex from rafik.
- [x] On rafik and whistle, pull the unidex checkout and reinstall with the same command the activation uses: `uv tool install --python 3.13.14 ~/projects/unidex --with mcp --force`.
- [x] Pass 2 acceptance:
  - a fresh Claude Code session on whistle lists exactly the five unidex tools;
  - `unidex health` is clean on both hosts;
  - the panel opens from `~/projects/unidex/elisp` when loaded by hand.

---

## Pass 3 — dotfiles

### Task 15: dotfiles takes ordo and unidex from their repositories (F4, F5)

- [x] Bump the ordo pin in `home/scott/default.nix` to the pass 1 head: rev and hash, the hash proven by building it. Add `markdown-modern` to its `packageRequires` if Task 6 swapped.
- [x] Import ordo's `nix/agent-acp.nix` from the pinned source in the Home Manager configuration, so `claude-agent-acp` is installed on every host.
- [x] Add `llm`, `async`, `plz` and `transient` to `emanix.emacs.extraPackages`.
- [x] `personal.el`:
  - `(require 'ordo-corpus nil :no-error)` replaces `emanix-ordo`;
  - `s-i` binds `ordo-corpus-search`, which replaces `emanix/ordo-search` (the old `fboundp` guard would hide the loss), and `EMACS-KEYS.org` follows;
  - the unidex panel loads from `~/projects/unidex/elisp` when present and is skipped otherwise, with the same soft require the other checkouts use;
  - key bindings use the `unidex-` names.
- [x] Delete `personal-lisp/emanix-ordo.el`, `personal-lisp/scott-unidex.el`, their tests and `checks/ordo-elisp.nix` and `checks/unidex-elisp.nix`, and their `flake.nix` check entries.

### Task 16: Burn pi and keep its dependents working (F1, F2)

- [x] F2 first:
  - re-gate `system.activationScripts.openrouterAuthSeed` in `modules/secrets.nix` on the host running ordo, not on `scott.pi.enable`;
  - change `scott-openrouter.el` to read `~/.config/ordo/auth.json`;
  - update their tests.
- [x] Remove the `pi-agent` folder from `modules/syncthing-fleet.nix`, and the `.pi/agent/.stignore` expectation from `checks/fleet-ignores.nix`.
- [x] Delete `pkgsUnstable.pi-coding-agent`, `home/scott/pi.nix`, `home/scott/pi/`, `bin/dot-theme-apply-pi` and `bin/pi-session-archive`. Delete the pi lines in `bin/dot-ai-update`, `bin/dot-evacuate`, `bin/dot-context`, `home/scott/agent-rules.md`, RUNBOOK, README and the ordo-serve PATH comment.
- [x] `grep -rni '\bpi\b\|pi-bolt\|\.pi/' --include='*.nix' --include='*.el' --include='*.md' .` shows nothing live, only history.

### Task 17: The rest of dotfiles' burns; the pass 3 check (F3, F6, F7)

- [x] Extend `checks/fleet-cohesion.nix` first, to fail when:
  - any host's packages include `pi-coding-agent`;
  - any host defines `unidex-nightly` or a `pi-agent` Syncthing folder;
  - `personal-lisp/` contains `scott-unidex.el` or `emanix-ordo.el`;
  - any host's Home Manager packages lack `claude-agent-acp`.

  Drop its header's citation of the superseded spec. Run it at the pre-Task-15 state if practical, and see it fail.
- [x] Delete `home/scott/unidex.nix` and rafik's commented enable line.
- [x] Delete `pkgs.bubblewrap`, the loop wording in ordo-serve's description, and the loop reasons in `default.nix` and `personal.el`.
- [x] Delete `bin/news`, `tools/news/`, `doctl`, the `dotfiles-offsite` unit in `modules/fleet-status.nix`, and the pi `AGENTS.md` stub.
- [x] Update `bin/README.md`; `docs-drift` must pass.
- [x] `nix flake check` passes.

### Task 18: Deploy pass 3 (F8)

- [x] Commit, push, and run the fleet update.
- [x] After all three hosts have switched, delete `~/.pi/agent` on each host, and `pi-bolt` from each host where it was installed by hand (`command -v pi-bolt`).
- [x] Pass 3 acceptance:
  - `command -v pi` fails on every host;
  - whistle's Emacs, after **(Scott)** an `ewm-session` restart, loads ordo from the pin with `ordo-corpus` set, and `claude-agent-acp` is on PATH;
  - the unidex panel opens on rafik and whistle.

---

## Pass 4 — emanix

### Task 19: The `platform-neutral` check and package assertion (E2, tests)

- [x] Add `checks/platform-neutral.nix`. With ripgrep over the source, case-insensitive, it fails on `wsl`, `glazewm`, `/mnt/c/` or `onedrive` outside `docs/superpowers/`, `docs/decisions/`, `patches/` and its own file. Add a second assertion that evaluates `emacs/packages.nix`'s package list and fails when any `pname` is `llm`, `async` or `plz`, or when `agent-acp/` exists. Wire it into `flake.nix` and the check index.
- [x] Build it, and keep its full hit list: that list is Task 20's work list.

### Task 20: Remove ordo's glue and WSL knowledge from emanix (E1, E1a, E2)

- [x] E1:
  - delete `emacs/lisp/emanix-ordo-chat.el`, its test and `checks/ordo-chat-glue.nix`;
  - delete `agent-acp/`, `home/agent-acp.nix` and `checks/agent-acp-wrapper.nix`;
  - remove `llm`, `async` and `plz` from `emacs/packages.nix`;
  - remove the feature-list entry in `config.el`.
- [x] E1a: keep the org-roam `agents/` exclusion. Rewrite its comment to the generic reason: a large machine-written org tree under the roam directory.
- [x] E2:
  - `emanix.role` becomes `lib.types.str`, default `"workstation"`;
  - delete `role-wsl` from `flake.nix` and from `checks/check-index.nix`;
  - delete the launcher's `WAYLAND_DISPLAY` probe and the `frame-title-format` form;
  - edit every remaining Task 19 hit to its generic reason, or delete it.
- [x] `nix flake check` passes, including `platform-neutral`. Then `nix flake check --override-input emanix path:...` in dotfiles passes.

### Task 21: emanix burns and the website (E3, E4, D18)

- [x] Delete `docs/superpowers/plans/*` and `docs/superpowers/specs/*`, except this spec and this plan. Delete `docs/README.md`, the zellij absence test in `emanix-theme-test.el`, and the Google Docs tombstone comment in `config.el`.
- [x] On rafik, in `~/docs/org/websites/emanix`:
  - delete `output/` and `posts/`;
  - rewrite every page section on `emanix-agent-shell.el`, pi or `C-c C-'` as a distro binding, describing ordo and unidex as they ship after pass 3;
  - commit on rafik;
  - do not deploy.

### Task 22: Deploy pass 4 (E5)

- [x] Commit emanix (Tasks 19–21), relay it to GitHub through rafik, bump the dotfiles emanix lock, push dotfiles, and run the fleet update.
- [x] Pull the emanix checkouts on whistle and rafik (datacore follows through Syncthing).
- [x] Pass 4 acceptance:
  - after **(Scott)** an Emacs restart on each laptop, ordo chat shows its one cost display and saves before a prompt;
  - `C-c C-'` opens ordo sessions;
  - `ec` works on whistle.

---

## Pass 5 — datacore-stacks, ecomms, leftovers

### Task 23: datacore-stacks (S1, D18)

- [x] Write `scripts/check-stacks.sh` first. It fails when any `stacks/*/compose*.y*ml` defines a `bootstrap-portal`, `homepage` or `beszel` service. Run it and see it fail.
- [x] Delete:
  - `stacks/bootstrap-portal/`;
  - the Homepage, Beszel and beszel-agent services from `stacks/control-center`;
  - `stacks/control-center/scripts/README.md`;
  - the Debian cutover documents and `docs/cutover-snapshots/`.
- [x] Update `docs/architecture.md` and `README.md`, and fix `docs/monitoring.md`'s stale bootstrap reference.
- [x] Commit and push from rafik.
- [x] Deploy:
  - on datacore, `docker compose` down for the removed services, from the updated files;
  - delete their state directories and orgcapture's under `/home/srv-data/stacks-state/`;
  - confirm every other container is up.

### Task 24: ecomms TUI (S2, D18)

- [x] On whistle, in `~/projects/work/ecomms`, delete:
  - `ecomms/app.py`, `ecomms/__main__.py` and `ecomms/widgets/`;
  - the `textual` dependency and the `ecomms` script entry in `pyproject.toml`;
  - the TUI-era plans and specs;
  - the Maildir-sync spec and plan;
  - `scripts/install-presence-hook.sh`.
- [x] Run `uv lock` and the test suite; both pass. `ecomms-cli` still runs its help.
- [x] Commit and push.

### Task 25: Leftovers (S3, D16, D18)

- [x] whistle: delete `~/projects/agent-shell-crew`.
- [x] rafik: delete `~/.config/emacs/agent-shell-crew/`, `~/.config/emacs/agent-shell/` and `~/.local/share/minne-crew/`. If `~/.local/share/minne-crew/` holds git worktrees, prune them from their main repository first.
- [x] Delete the `.claude/mind.mv2` caches in the six work repositories. List them before deleting.
- [ ] **(Scott)** Archive `github.com/scott-whitson/agent-shell-crew`.
- [ ] **(Scott, later)** Distill `~/conversation_archive`, then delete it, and remove its `dot-drift-check` exception.

## Pass 6 — consolidation (decided 2026-12-17)

An audit after pass 5 found residue, dangling references, stale memory and
avoidable whistle/rafik differences. Scott approved every recommendation.

### Task 26: dotfiles cohesion

- [x] Personal off the work host: the mail secrets (`authinfo`, `gmail-authinfo`,
  `mbsync-pass`, `migadu-mail-authinfo`), mbsync/isync/mu/mu4e and `.mbsyncrc`,
  `scott-calendar` and `scott-music` are installed only where the role is not
  `work`. `fleet-cohesion` asserts whistle has none of them.
- [x] whistle's role becomes `"work"`. Work-versus-personal choices test the
  role; what is truly WSL (dictation's headless handy and pulseaudio, the
  Syncthing user service, the ewm-session unit) tests `osConfig.wsl.enable`.
  Role tests and comments are updated.
- [x] `emanix.emacs.neomacs.enable` is set once in `home/scott/default.nix`,
  not per host. `ewm-output-config` loses its workstation gate. whistle's
  `tailscale.authKeyFile` goes.
- [x] `dot-update-fleet` fast-forwards the `~/projects/ordo` and
  `~/projects/unidex` checkouts on each host that has a `.git` there, and
  reinstalls unidex's uv tool when its HEAD moved. whistle fetches from rafik.
- [x] Residue and stale text from the audit: the `.pi-lens` ignore, the Beszel
  and Homepage DNS comment, the pi bullet in `secrets.nix`, Ollama in README,
  `NEXT.md`'s ollama line, "C-c i is the distro's ordo map", "every tool has a
  README", "both agent harnesses", the stale "No EWM layer" comment in the
  whistle host file.
- Deferred, needs new agenix secrets: Syncthing as a system service on whistle,
  whistle's `user-ssh-key`. Deferred by decision: `ordo-serve` on whistle.

### Task 27: emanix and the forks

- [x] The three `patches/ewm-*.patch` are committed onto the EWM fork branch
  `nested-backend` (Codeberg), and emanix drops them. The Neomacs input points
  at the fork branch `emanix-late-gui`, and emanix drops
  `patches/neomacs-late-gui-connection.patch`. Never push `late-gui-connection`
  (it backs upstream PR #991); never touch the Codeberg PR branches
  `fix/placeholder-output-built-once` and `fix/vendor-keysym-above-unicode`.
- [x] `palette-freshness` joins `check-index.nix`'s inline list and
  WALKTHROUGH's table. WALKTHROUGH's module count is 13. The gdocs history
  comments go.

### Task 28: tool repositories

- [x] ordo: pi wording in docstrings, the elicit path's "pi's select" wording,
  `ordo-crew.el`'s pi reset note, `docs/2026-11-29-next-steps.md` reclassified
  as a dated record with its dead links removed, and `nix/agent-acp-check.nix`
  either wired into dotfiles' checks or deleted.
- [x] unidex: README's consumers, DESIGN §13/§15, the `test_mcp.py` docstring.
- [x] ecomms: the TUI mentions, the dead `allow_interactive=True` path, the
  "Run 'ecomms'" error, the package description.
- [x] datacore-stacks: `.gitignore`'s pi lines, `ownership-contract.md`
  (rewrite or delete), architecture's pi clause, RECOVERY's `seed-monitors.py`
  section, the control-center README's dead spec link, the stray `__pycache__`.

### Task 29: hosts, memory and acceptance

- [x] Host residue: `~/.pi-lens`, `~/.pi-bolt`, `~/.local/bin/hypa`,
  `claude-agent-acp.hm-bak`, `~/.config/pi`, `~/.local/share/pi-acp`,
  `~/.meta-agent-shell`, whistle's `~/.config/emacs/{agent-shell-crew,agent,arc,arc-chat}`
  and the claude-code-ide checkout, the pre-burndown unidex backups, the
  sync-conflict files in emanix `.git/logs`, stale `.syncthing.*.tmp`, `/tmp/fc-scripts`,
  the two remaining `mind.mv2` caches.
- [x] rafik's `sessions` index drops the source with no file. whistle runs
  `claude-acp-update`. The `ecomms` unidex scope is declared.
- [x] Memory: the 15 stale notes from the audit; the remote-builder note now
  records `BUILDER=rafik` as the decided standard.
- [x] Push the four emanix.net commits to the websites remote (no deploy).
- [x] Deploy once, then the outstanding acceptance: whistle restart (`ec`,
  `C-c C-'`, `s-i`, `M-x unidex`), a real distill on close, a crew close that
  writes nothing.
- [ ] **(Scott)** Rotate the Gmail and Migadu credentials.

## Documentation to update

- dotfiles `README.md`, `RUNBOOK.md` and `WALKTHROUGH.md`: no pi, unidex's panel and ordo's adapter come from their tools, and the conversation archive exception.
- ordo `README.org`: auto-distill on close, the crew list grouping, and the adapter module.
- unidex `README.md`: five tools, the panel in `elisp/`, and no nightly.
- Memory:
  - `project_agent_shell_acp.md` and `project_ai_fast_lane.md` describe pi as current; tombstone them.
  - Update `project_unidex.md` for five tools and the panel.
