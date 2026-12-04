;;; emanix-agent-shell.el --- Claude Code and pi as Emacs buffers -*- lexical-binding: t; -*-
;;
;; agent-shell speaks ACP to a real Claude Code process, so the conversation is
;; an Emacs buffer and the agent is the CLI you already configured: CLAUDE.md,
;; ~/.claude/skills, plugins, hooks, subagents and settings permissions all
;; load, because the adapter passes settingSources ["user" "project" "local"].
;; Replaces claude-code-ide.el and emanix-pi.el.
;;
;; The patch below makes the agent read and write THIS Emacs's buffers -- unsaved
;; state included -- instead of writing to disk behind a stale buffer. The CLI
;; adapter advertises that it can and never does; the measurement, why a local
;; patch is worth writing, and the fail-soft contract are in
;; docs/decisions/agent-shell-buffer-sync.md.
;;
;; agent-shell is deliberately NOT `require'd at top level: that keeps this file
;; loadable, and unit-testable, under a bare batch Emacs -- which is what
;; checks/agent-shell-sync.nix relies on.

(require 'map)
(require 'seq)

(defgroup emanix-agent-shell nil
  "Claude Code and pi as Emacs buffers, over ACP."
  :group 'tools)

;;; --- buffer coherence: shared logic ---

(defun emanix/agent-shell--tool-call-paths (tool-call)
  "Return the file paths named anywhere in TOOL-CALL, de-duplicated.

TOOL-CALL mixes two key styles and both must be read.  Its own fields use
KEYWORD keys (`:locations', `:raw-input', `:diffs'), while the JSON payloads
nested inside arrive as VECTORS of SYMBOL-keyed alists -- `:locations' is a
vector of ((path . \"...\") (line . 3)).  Reading only one style finds
nothing and reports nothing, which is precisely how this failed the first
time it was written."
  (let (paths)
    (dolist (d (map-elt tool-call :diffs))
      (when-let* ((p (map-elt d :file))) (push p paths)))
    (seq-doseq (loc (map-elt tool-call :locations))
      (when-let* ((p (map-elt loc 'path))) (push p paths)))
    (seq-doseq (c (map-elt tool-call :content))
      (when-let* ((p (map-elt c 'path))) (push p paths)))
    (when-let* ((p (map-nested-elt tool-call '(:raw-input file_path))))
      (push p paths))
    ;; Several fields routinely name the same file, and syncing twice per turn
    ;; is visible as a double flicker.
    (delete-dups (nreverse paths))))

(defun emanix/agent-shell--sync-from-disk (path)
  "Update the buffer visiting PATH from disk.

Return one of:
  nil              no buffer visits PATH
  `unchanged'      the buffer is already in sync with the file
  `skipped-dirty'  the file changed on disk but the buffer has unsaved edits
  `failed'         the replacement signalled and the buffer was left alone
  `synced'         the buffer now matches the file

Four choices here are load-bearing:

The `unchanged' branch comes FIRST.  Every completed tool call reaches this,
including Read and Grep, so most calls arrive on a buffer nothing touched.
Leaving early skips the temp buffer and the diff, and -- for a DIRTY buffer
the agent merely read -- avoids a \"changed on disk\" warning that would
simply be false.

`set-visited-file-modtime' MUST run before the buffer is touched.  The file
changed on disk underneath us, so any modification otherwise raises Emacs's
file-supersession threat -- which errors outright in batch and, worse, prompts
interactively and WEDGES A DAEMON on a question nobody can answer.

Because that stamp comes first, the replacement is wrapped and the OLD
modtime is put back if it signals.  A stamped buffer holding content it never
received is strictly worse than no patch at all: it also suppresses the
supersession warning that would otherwise have told you.  `inhibit-read-only'
is bound for the same reason -- `view-mode', \\[read-only-mode] and an
unwritable file would each signal here, and the agent has ALREADY changed the
file on disk, so refusing to show that is not protecting anything.

`replace-region-contents', never `revert-buffer'.  A revert would work and
would discard undo history, point and markers.  The minimal diff is the whole
reason an agent's edit is still undoable with \\[undo].  Note the 1.0-second
cap: on a large or heavily rewritten file `replace-region-contents' gives up
on diffing and falls back to a wholesale delete-and-insert, which does move
point and does invalidate markers.  Point preservation is the common case,
not a guarantee."
  (let ((buf (find-buffer-visiting path)))
    (cond
     ((null buf) nil)
     ((with-current-buffer buf (verify-visited-file-modtime)) 'unchanged)
     ;; Refusing is the right default: silently overwriting unsaved work is
     ;; worse than saying so and letting the human reconcile.
     ((buffer-modified-p buf)
      (message "agent-shell: %s changed on disk but the buffer has unsaved edits"
               (buffer-name buf))
      'skipped-dirty)
     (t
      (let ((tmp (generate-new-buffer " *emanix-agent-shell-sync*"))
            (result 'synced))
        (unwind-protect
            (progn
              (with-current-buffer tmp (insert-file-contents path))
              (with-current-buffer buf
                (let ((previous (visited-file-modtime)))
                  (set-visited-file-modtime)
                  (condition-case err
                      (let ((inhibit-read-only t))
                        (save-restriction
                          (widen)
                          ;; replace-buffer-contents was obsoleted in 31.1;
                          ;; replace-region-contents is its replacement.  The
                          ;; widened region is the whole buffer, so
                          ;; point-min/point-max reproduce the old call's
                          ;; whole-buffer resync from tmp exactly, and 1.0 is
                          ;; still MAX-SECS.
                          (replace-region-contents (point-min) (point-max) tmp 1.0))
                        (set-buffer-modified-p nil))
                    (error
                     (set-visited-file-modtime previous)
                     (message "agent-shell: could not sync %s (%s)"
                              (buffer-name) (error-message-string err))
                     (setq result 'failed))))))
          (kill-buffer tmp))
        result)))))

(defun emanix/agent-shell--save-root-too-broad-p (root)
  "Return non-nil when ROOT is too broad a scope to force-save.

ROOT is an expanded directory name ending in a slash.  The caller's root
comes from the shell buffer's `default-directory', which upstream's
`agent-shell-cwd' falls back to when `project-current' returns nil -- reachable
by starting a shell from *scratch*, and by the s-S-<return> binding that is
advertised as working from any slot.  Saving under $HOME would then commit the
org-roam vault and every other unsaved buffer in the session, which is not a
cost anyone opted into by pressing RET in a chat buffer."
  (let ((home (file-name-as-directory (expand-file-name "~"))))
    (or (not (file-directory-p root))
        ;; ROOT is $HOME itself, or an ancestor of it -- so "/", "/home/" and
        ;; "~/" are all refused, while "~/projects/emanix/" is not.
        (string-prefix-p root home))))

(defun emanix/agent-shell--save-project-buffers (root)
  "Save modified file-visiting buffers under ROOT.  Return the paths saved.

This is the read half of the patch.  The agent reads from disk, so unsaved
buffers are invisible to it; saving first is the only way to be asked about
the text actually on screen.  The cost is real and is why the caller puts it
behind a defcustom: it commits your unsaved work on every prompt.

Two refusals, both of which would otherwise fire a modal prompt or an error
INSIDE a `:before' advice on `agent-shell-submit' -- where answering no or
signalling silently kills the submit the human just pressed RET for:

ROOT too broad (see `emanix/agent-shell--save-root-too-broad-p') saves
nothing at all and says so.

A buffer that fails `verify-visited-file-modtime' is skipped and named.  That
is exactly the buffer a previous `skipped-dirty' refusal left behind -- dirty,
with the file changed underneath it -- and `basic-save-buffer' greets it with
its own `yes-or-no-p' (\"has changed since visited or saved.  Save anyway?\"),
where yes clobbers the agent's edit and no aborts the prompt.

Every remaining save is individually demoted to a message, so one unwritable
file cannot take the whole submit down with it."
  (let ((root (file-name-as-directory (expand-file-name root))))
    (if (emanix/agent-shell--save-root-too-broad-p root)
        (progn
          (message "agent-shell: not force-saving -- %s is your home or the filesystem root, not a project" root)
          nil)
      (let (saved stale)
        (dolist (buf (buffer-list))
          (with-current-buffer buf
            (when (and buffer-file-name
                       (buffer-modified-p)
                       (string-prefix-p root (expand-file-name buffer-file-name)))
              (if (not (verify-visited-file-modtime))
                  (push buffer-file-name stale)
                (when (with-demoted-errors "agent-shell: could not save buffer: %S"
                        (save-buffer)
                        t)
                  (push buffer-file-name saved))))))
        (when stale
          (message "agent-shell: not saving %d buffer(s) whose file changed on disk: %s"
                   (length stale)
                   (mapconcat #'file-name-nondirectory (nreverse stale) ", ")))
        (nreverse saved)))))

;;; --- buffer coherence: wiring ---

(defcustom emanix/agent-shell-save-before-prompt t
  "When non-nil, save modified project buffers before each agent prompt.

The agent reads files from disk, so without this it cannot see edits you
have not saved.  With it, every prompt commits your unsaved work -- which
entangles your edits with the agent's in file history and takes away \"type
freely, save when I mean it\".  That trade is real, so it is a setting
rather than a silent behaviour.

Note that `apheleia-global-mode' is on in this configuration, so a forced
save does not merely write the buffer, it REFORMATS it.  Pressing RET in an
agent shell can therefore reformat a file you were midway through editing in
another window.

Unnecessary if `claude-agent-acp' ever honours ACP's client filesystem
capability, see this file's header."
  :type 'boolean
  :group 'emanix-agent-shell)

(defun emanix/agent-shell--on-tool-call-update (event)
  "Sync buffers named by a completed tool call in EVENT."
  (let ((tool-call (map-nested-elt event '(:data :tool-call))))
    (when (equal (map-elt tool-call :status) "completed")
      (dolist (path (emanix/agent-shell--tool-call-paths tool-call))
        (when (file-exists-p path)
          (emanix/agent-shell--sync-from-disk path))))))

(defun emanix/agent-shell--submit-advice (&rest _)
  "Save modified project buffers before submitting, per `emanix/agent-shell-save-before-prompt'.
Also on `arc-chat-before-send-hook', for ARC's chat buffers."
  (when emanix/agent-shell-save-before-prompt
    (when-let* ((saved (emanix/agent-shell--save-project-buffers default-directory)))
      ;; The forced save is a cost the spec asks the user to accept, so it is
      ;; not allowed to be invisible.
      (message "agent-shell: saved %d modified buffer(s) before prompting"
               (length saved)))))

(defun emanix/agent-shell--bottom-bar-status ()
  "Return the session name and cumulative cost for the mode line.

The ACP adapter reports cumulative cost through agent-shell's existing
`:usage' state, and through ARC's `arc-session-usage-summary' in an ARC
chat buffer.  Keep this renderer read-only and tolerant of adapters that do
not report either value: Claude and older pi-acp sessions should retain their
normal mode line rather than signal during redisplay."
  (pcase-let
      ((`(,title ,amount ,currency ,title-face ,cost-face)
        (cond
         ((derived-mode-p 'agent-shell-mode)
          (let* ((state (agent-shell--state))
                 (usage (or (map-elt state :usage) '())))
            (list (map-nested-elt state '(:session :title))
                  (map-elt usage :cost-amount) (map-elt usage :cost-currency)
                  'agent-shell-session-title 'agent-shell-secondary)))
         ((derived-mode-p 'arc-chat-mode)
          (when-let* ((session (emanix/arc-chat--session)))
            (let ((usage (arc-session-usage-summary session)))
              (list (arc-session-title session)
                    (plist-get usage :cost) (plist-get usage :currency)
                    'arc-chat-session-title 'arc-secondary))))))
       (parts nil))
    (when (and (stringp title)
               (not (string-empty-p title))
               (not (string= title "Untitled")))
      (push (propertize (format "Session: %s" title) 'face title-face)
            parts))
    (when (numberp amount)
      (push (propertize (format "Cost: %s%.3f" (or currency "$") amount)
                        'face cost-face)
            parts))
    (when parts
      (concat "  " (mapconcat #'identity (nreverse parts) "  ")))))

(declare-function arc-session-all "arc-session")
(declare-function arc-session-title "arc-session")
(declare-function arc-session-usage-summary "arc-session")
(declare-function arc-chat-buffer "arc-chat")

(defun emanix/arc-chat--session ()
  "Return the ARC session the current chat buffer shows, or nil.
ARC has no public buffer-to-session accessor, so this asks each session
for its chat buffer.  There are a handful of sessions, so the search is
cheap enough for redisplay."
  (let ((buffer (current-buffer)))
    (seq-find (lambda (session) (eq (arc-chat-buffer session) buffer))
              (arc-session-all))))

(defvar-local emanix/agent-shell--subscription nil
  "Token for this shell buffer's tool-call-update subscription, if any.")

(defvar-local emanix/agent-shell--bottom-bar-installed nil
  "Non-nil after the agent-shell status segment was added to this buffer.")

(defun emanix/agent-shell--install-bottom-bar-status ()
  "Add session name and cumulative cost to this shell's bottom mode line.
Also on `arc-chat-mode-hook', for ARC's chat buffers."
  (unless emanix/agent-shell--bottom-bar-installed
    (setq-local mode-line-misc-info
                (append mode-line-misc-info
                        '((:eval (emanix/agent-shell--bottom-bar-status)))))
    (setq emanix/agent-shell--bottom-bar-installed t)
    (force-mode-line-update)))

(defun emanix/agent-shell--install ()
  "Subscribe the current agent shell to tool-call updates.

Runs from `agent-shell-mode-hook', where upstream guarantees session state is
already available.  The `condition-case' here guards only this subscription
call, so a failure at install time costs the sync feature and not a working
shell.  It does not (and need not) guard the handler itself: that runs later,
asynchronously, outside this call's dynamic extent, and agent-shell's own
`agent-shell--emit-event' already wraps every subscriber invocation in its
own `condition-case' and messages the error, so a throwing handler cannot
wedge the shell either.

The previous subscription is dropped first.  `agent-shell-mode' can be run
again in a buffer that already has one -- upstream restarts, or a plain
\\[agent-shell-mode] -- and a second subscription would sync every path
twice, which is the exact double-flicker the path dedupe exists to avoid."
  (when (fboundp 'agent-shell-subscribe-to)
    (condition-case err
        (progn
          (emanix/agent-shell--install-bottom-bar-status)
          (when (and emanix/agent-shell--subscription
                     (fboundp 'agent-shell-unsubscribe))
            (agent-shell-unsubscribe :subscription emanix/agent-shell--subscription))
          (setq emanix/agent-shell--subscription
                (agent-shell-subscribe-to
                 :shell-buffer (current-buffer)
                 :event 'tool-call-update
                 :on-event #'emanix/agent-shell--on-tool-call-update)))
      (error
       (message "emanix-agent-shell: buffer sync unavailable (%s)"
                (error-message-string err))))))

;;; --- agent-shell configuration ---

;; Explicit autoloads for the same reason config.el gives for ghostel: the
;; nix-installed package's own autoloads do not reliably reach the daemon
;; session. Upstream autoloads none of these three anyway.
(autoload 'agent-shell-anthropic-start-claude-code "agent-shell-anthropic"
  "Start an interactive Claude Code shell." t)
(autoload 'agent-shell-pi-start-agent "agent-shell-pi"
  "Start an interactive pi shell." t)
(autoload 'agent-shell-send-region "agent-shell"
  "Send the region to an agent shell." t)

(defun emanix/agent-shell-claude (&optional elsewhere)
  "Start a Claude agent shell, in this tree or one you name.

Without a prefix argument this is `agent-shell-anthropic-start-claude-code'
unchanged: the shell starts wherever the current buffer already is.

With \\[universal-argument] (ELSEWHERE non-nil), prompt for a directory and
start there instead -- an agent on a tree you are not currently visiting,
without first having to `find-file' or `dired' into it.

WHY THIS IS A WRAPPER AND NOT AN UPSTREAM ARGUMENT.  agent-shell resolves a
shell's working directory from the CURRENT BUFFER -- `agent-shell-cwd'
returns the project root when `project-current' finds one and
`default-directory' otherwise -- and reads it ONCE, at start.  Nothing
re-reads it afterwards: `M-x cd' in the shell buffer never reaches the
agent, and `agent-shell-restart', which does re-read it, forces a fresh
session.  Choosing a directory therefore has to happen before the command
runs, and that is the whole of what happens here.

Binding `default-directory' is deliberately the entire mechanism.
`agent-shell--new-shell' does take a :location, but it is private AND pins
`session-strategy' to `new'.  Going through the public command instead
leaves the directory as the only thing that differs -- which matters
because ACP sessions are per-cwd: with `agent-shell-session-strategy' at
its default of `prompt', the new shell offers the resumable sessions
belonging to the directory just picked.  Continuing a conversation started
elsewhere is the usual reason for wanting this at all, so a variant that
could only start fresh ones would miss the point.

The prompt names a directory but the shell may start at that directory's
PROJECT ROOT, because `agent-shell-cwd' prefers it.  Naming a repo
subdirectory thus behaves exactly as visiting a file inside it would --
consistent with the unprefixed key, rather than a second set of rules."
  (interactive "P")
  (let ((default-directory
         (if elsewhere
             ;; MUSTMATCH: a non-existent directory would leave the ACP
             ;; process with an unusable cwd, which surfaces as a failure to
             ;; start rather than as a bad path.
             (file-name-as-directory
              (expand-file-name
               (read-directory-name "Start Claude in: " nil nil t)))
           default-directory)))
    (agent-shell-anthropic-start-claude-code)))

(defun emanix/agent-shell--pi-adapter ()
  "Return the pi ACP adapter's executable, or nil when none is installed.

Located exactly like the Claude adapter: `executable-find' on the first
element of the command upstream would run.  `agent-shell-pi-acp-command' is
only bound once agent-shell-pi has loaded, so its upstream default is
restated here for the pre-load case."
  (let ((cmd (car (if (boundp 'agent-shell-pi-acp-command)
                      (symbol-value 'agent-shell-pi-acp-command)
                    '("pi-acp")))))
    (and (stringp cmd) (executable-find cmd))))

(defun emanix/agent-shell-pi ()
  "Start a pi agent shell, or explain what is missing.

NO PI ACP ADAPTER IS VENDORED BY THIS DISTRIBUTION, DELIBERATELY.  Upstream
defaults `agent-shell-pi-acp-command' to (\"pi-acp\"), and nixpkgs'
pi-coding-agent ships `pi' and nothing else, so the binding upstream implies
would simply fail.  Choosing among the competing community adapters is a
supply-chain decision for the operator, not something a distro should make on
their behalf -- so this reports the gap and names the variable instead.

Checked at press time rather than at load time, so installing an adapter
later needs no restart."
  (interactive)
  (if (emanix/agent-shell--pi-adapter)
      (call-interactively #'agent-shell-pi-start-agent)
    (user-error
     "No pi ACP adapter on PATH.  Install one and point `agent-shell-pi-acp-command' at it")))

;; C-c p lives HERE, not beside its two siblings in config.el, because the
;; agent-shell and ARC glue for pi both live here. config.el carries a pointer
;; at the C-c C-' / C-c r site.
;;
;; Since 2026-12-03 it runs the same command as C-c C-', `arc-session-new':
;; ARC has one way to start a session, and the agent (Claude or pi) is a
;; choice in its C-u picker, which lists only agents on PATH. The key stays
;; for muscle memory. `emanix/agent-shell-pi' stays defined and reachable by
;; M-x until agent-shell is removed.
(autoload 'arc-session-new "arc-sessions"
  "Start an ARC session; with a prefix argument, pick agent, model and place." t)
(global-set-key (kbd "C-c p") #'arc-session-new)

(defun emanix/agent-shell--sleep-block-latch (block-sleep &rest args)
  "Call BLOCK-SLEEP with ARGS, latching the sleep inhibit off if it fails.

WHAT THIS SILENCES.  agent-shell keeps the system awake for the duration of
a turn, via Emacs 31.1's `system-sleep' library, which asks logind to
Inhibit over D-Bus.  Where logind refuses, that request fails EVERY TIME --
and upstream retries it on every ACP event for as long as the agent is busy,
reporting each failure to the echo area, because a failed attempt stores no
token and so leaves nothing to remember it by.  Measured on a WSL host: 38
identical \"Sleep inhibit unavailable\" messages inside a single turn.

Its own advice is to set `agent-shell-inhibit-system-sleep' to nil, which
does stop it completely (upstream's `when-let*' short-circuits on that
variable).  This does exactly that, but only after the host has actually
proven it cannot inhibit -- so the echo area gets ONE message rather than
dozens, and no host is opted out of a feature that works for it.  The distro
cannot decide this statically: the same config runs where logind allows this
and where it does not.

WHY logind REFUSES, on the host this was written for: an idle inhibitor
needs polkit authorisation, and `security.polkit.enable' is off there, so
every request is denied -- reproducible outside Emacs entirely, with
`systemd-inhibit --what=idle --who=probe --why=test true'.  Nothing is lost
by giving up on it: that host is a WSL guest, where Windows owns power
management and a guest-side inhibitor could not keep the machine awake even
if logind granted it.

Advising `system-sleep-block-sleep' -- an Emacs built-in whose API is stable
-- rather than the agent-shell internals around it, which upstream describes
as unstable.  The error is re-signalled unchanged, so upstream's own
`condition-case' still emits the first message and any other caller of the
built-in sees identical behaviour.

`setq-default' because upstream reads the variable globally and never makes
it buffer-local: the claim being recorded is about the HOST, not about one
shell buffer.  Latched for the session -- if polkit is enabled later, restart
Emacs (or set the variable back to t) to pick the feature up again."
  (condition-case err
      (apply block-sleep args)
    (error
     (setq-default agent-shell-inhibit-system-sleep nil)
     (signal (car err) (cdr err)))))

(with-eval-after-load 'agent-shell
  (add-hook 'agent-shell-mode-hook #'emanix/agent-shell--install)
  (advice-add 'agent-shell-submit :before #'emanix/agent-shell--submit-advice)
  ;; `system-sleep' is a built-in that agent-shell loads lazily, on its first
  ;; inhibit attempt. Requiring it HERE defines the function before it is
  ;; advised, so the advice wraps the real `system-sleep-block-sleep'.
  ;;
  ;; Guarded because loading it can SIGNAL: system-sleep.el runs
  ;; `system-sleep-enable' at top level, which takes a logind delay lock over
  ;; D-Bus, and where logind refuses (whistle: polkit off; reproduce with
  ;; `systemd-inhibit --what=sleep --mode=delay true') that is an uncaught
  ;; AccessDenied out of `require'. Unguarded it aborted this whole form on
  ;; the first agent-shell load -- so the latch below, written for exactly
  ;; that host, was never installed. The functions are already defined when
  ;; the signal escapes, hence advising on `fboundp' rather than on success.
  (condition-case err
      (require 'system-sleep)
    (error (message "emanix: system-sleep unavailable (%s)" (error-message-string err))))
  (when (fboundp 'system-sleep-block-sleep)
    (advice-add 'system-sleep-block-sleep :around
                #'emanix/agent-shell--sleep-block-latch)))

(with-eval-after-load 'arc-chat
  (add-hook 'arc-chat-mode-hook #'emanix/agent-shell--install-bottom-bar-status)
  ;; The chat buffer runs in its session's project, as an agent shell does,
  ;; so the agent-shell advice serves ARC unchanged.
  (add-hook 'arc-chat-before-send-hook #'emanix/agent-shell--submit-advice))

(with-eval-after-load 'agent-shell-anthropic
  ;; `executable-find', not a store path: this file is out-of-store live elisp
  ;; and cannot interpolate nix. The wrapper arrives through home.packages, so
  ;; it lands on the profile PATH the daemon does have -- unlike ~/.local/bin,
  ;; which the daemon's minimal PATH lacks (where the claude CLI itself lives).
  ;; Absent adapter = the command errors when pressed, not a broken config.
  (when-let* ((adapter (executable-find "claude-agent-acp")))
    (setq agent-shell-anthropic-claude-acp-command (list adapter))))

(provide 'emanix-agent-shell)
;;; emanix-agent-shell.el ends here
