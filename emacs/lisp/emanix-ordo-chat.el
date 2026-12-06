;;; emanix-ordo-chat.el --- emanix glue for ordo's agent chat buffers -*- lexical-binding: t; -*-
;;
;; ordo (ordo-chat, ordo-acp, ordo-sessions) is the agent chat UI. This file adds
;; two things to its chat buffers: saving the project's modified buffers before
;; each prompt, and a mode-line segment with the session name and cost.
;;
;; ordo is deliberately NOT `require'd at top level: that keeps this file
;; loadable, and unit-testable, under a bare batch Emacs -- which is what
;; checks/ordo-chat-glue.nix relies on.

(require 'seq)

(defgroup emanix-ordo-chat nil
  "emanix glue for ordo's agent chat buffers."
  :group 'tools)

;;; --- save project buffers before each prompt ---

(defun emanix/ordo-chat--save-root-too-broad-p (root)
  "Return non-nil when ROOT is too broad a scope to force-save.

ROOT is an expanded directory name ending in a slash.  The caller's root
comes from the chat buffer's `default-directory', which is whatever
directory the session started in -- possibly $HOME.  Saving under $HOME
would then commit the org-roam vault and every other unsaved buffer in the
session, which is not a cost anyone opted into by sending a prompt."
  (let ((home (file-name-as-directory (expand-file-name "~"))))
    (or (not (file-directory-p root))
        ;; ROOT is $HOME itself, or an ancestor of it -- so "/", "/home/" and
        ;; "~/" are all refused, while "~/projects/emanix/" is not.
        (string-prefix-p root home))))

(defun emanix/ordo-chat--save-project-buffers (root)
  "Save modified file-visiting buffers under ROOT.  Return the paths saved.

The agent reads from disk, so unsaved buffers are invisible to it; saving
first is the only way to be asked about the text actually on screen.  The
cost is real and is why the caller puts it behind a defcustom: it commits
your unsaved work on every prompt.

Two refusals, both of which would otherwise fire a modal prompt or an error
INSIDE `ordo-chat-before-send-hook' -- where answering no or signalling
silently kills the prompt the human just sent:

ROOT too broad (see `emanix/ordo-chat--save-root-too-broad-p') saves
nothing at all and says so.

A buffer that fails `verify-visited-file-modtime' is skipped and named.
That buffer is dirty with the file changed underneath it, and
`basic-save-buffer' greets it with its own `yes-or-no-p' (\"has changed
since visited or saved.  Save anyway?\"), where yes clobbers the agent's
edit and no aborts the prompt.

Every remaining save is individually demoted to a message, so one unwritable
file cannot take the whole send down with it."
  (let ((root (file-name-as-directory (expand-file-name root))))
    (if (emanix/ordo-chat--save-root-too-broad-p root)
        (progn
          (message "ordo-chat: not force-saving -- %s is your home or the filesystem root, not a project" root)
          nil)
      (let (saved stale)
        (dolist (buf (buffer-list))
          (with-current-buffer buf
            (when (and buffer-file-name
                       (buffer-modified-p)
                       (string-prefix-p root (expand-file-name buffer-file-name)))
              (if (not (verify-visited-file-modtime))
                  (push buffer-file-name stale)
                (when (with-demoted-errors "ordo-chat: could not save buffer: %S"
                        (save-buffer)
                        t)
                  (push buffer-file-name saved))))))
        (when stale
          (message "ordo-chat: not saving %d buffer(s) whose file changed on disk: %s"
                   (length stale)
                   (mapconcat #'file-name-nondirectory (nreverse stale) ", ")))
        (nreverse saved)))))

(defcustom emanix/ordo-chat-save-before-prompt t
  "When non-nil, save modified project buffers before each agent prompt.

The agent reads files from disk, so without this it cannot see edits you
have not saved.  With it, every prompt commits your unsaved work -- which
entangles your edits with the agent's in file history and takes away \"type
freely, save when I mean it\".  That trade is real, so it is a setting
rather than a silent behaviour.

Note that `apheleia-global-mode' is on in this configuration, so a forced
save does not merely write the buffer, it REFORMATS it.  Sending a prompt
can therefore reformat a file you were midway through editing in another
window."
  :type 'boolean
  :group 'emanix-ordo-chat)

(defun emanix/ordo-chat--save-before-send (&rest _)
  "Save modified project buffers before a prompt is sent.
Does nothing when `emanix/ordo-chat-save-before-prompt' is nil.  Runs on
`ordo-chat-before-send-hook'."
  (when emanix/ordo-chat-save-before-prompt
    (when-let* ((saved (emanix/ordo-chat--save-project-buffers default-directory)))
      ;; The forced save is a cost the user is asked to accept, so it is not
      ;; allowed to be invisible.
      (message "ordo-chat: saved %d modified buffer(s) before prompting"
               (length saved)))))

;;; --- mode-line session and cost ---

(declare-function ordo-session-all "ordo-session")
(declare-function ordo-session-title "ordo-session")
(declare-function ordo-session-usage-summary "ordo-session")
(declare-function ordo-chat-buffer "ordo-chat")

(defun emanix/ordo-chat--session ()
  "Return the ordo session the current chat buffer shows, or nil.
ordo has no public buffer-to-session accessor, so this asks each session
for its chat buffer.  There are a handful of sessions, so the search is
cheap enough for redisplay."
  (let ((buffer (current-buffer)))
    (seq-find (lambda (session) (eq (ordo-chat-buffer session) buffer))
              (ordo-session-all))))

(defun emanix/ordo-chat--bottom-bar-status ()
  "Return the session name and cumulative cost for the mode line.

ordo reports cumulative cost through `ordo-session-usage-summary'.  Keep this
renderer read-only and tolerant of adapters that report neither value: such
a session keeps its normal mode line rather than signal during redisplay."
  (when-let* (((derived-mode-p 'ordo-chat-mode))
              (session (emanix/ordo-chat--session)))
    (let* ((usage (ordo-session-usage-summary session))
           (title (ordo-session-title session))
           (amount (plist-get usage :cost))
           (currency (plist-get usage :currency))
           (parts nil))
      (when (and (stringp title)
                 (not (string-empty-p title))
                 (not (string= title "Untitled")))
        (push (propertize (format "Session: %s" title) 'face 'ordo-chat-session-title)
              parts))
      (when (numberp amount)
        (push (propertize (format "Cost: %s%.3f" (or currency "$") amount)
                          'face 'ordo-secondary)
              parts))
      (when parts
        (concat "  " (mapconcat #'identity (nreverse parts) "  "))))))

(defvar-local emanix/ordo-chat--bottom-bar-installed nil
  "Non-nil after the session status segment was added to this buffer.")

(defun emanix/ordo-chat--install-bottom-bar-status ()
  "Add session name and cumulative cost to this chat buffer's mode line.
Runs on `ordo-chat-mode-hook'."
  (unless emanix/ordo-chat--bottom-bar-installed
    (setq-local mode-line-misc-info
                (append mode-line-misc-info
                        '((:eval (emanix/ordo-chat--bottom-bar-status)))))
    (setq emanix/ordo-chat--bottom-bar-installed t)
    (force-mode-line-update)))

(with-eval-after-load 'ordo-chat
  (add-hook 'ordo-chat-mode-hook #'emanix/ordo-chat--install-bottom-bar-status)
  ;; The chat buffer runs in its session's project, so `default-directory'
  ;; there is the root to save under.
  (add-hook 'ordo-chat-before-send-hook #'emanix/ordo-chat--save-before-send))

(provide 'emanix-ordo-chat)
;;; emanix-ordo-chat.el ends here
