;;; config.el --- the emanix Emacs configuration (deployed by home/emacs.nix) -*- lexical-binding: t; -*-
;; Packages are installed by Nix (emacs/packages.nix, built by modules/ewm.nix
;; or home/emacs-daemon.nix).
;; This file only configures them.

(eval-and-compile
  (defvar display-line-numbers-type)
  (defvar corfu-auto)
  (defvar corfu-auto-delay)
  (defvar dired-listing-switches)
  (defvar dired-dwim-target)
  (defvar org-directory)
  (defvar org-roam-directory)
  ;; Defined in org.el. Declared here because the buffer-hygiene section sits
  ;; above the point where org is required.
  (defvar org-agenda-new-buffers)
  (defvar tab-bar-format)
  (defvar tab-bar-show)
  (defvar meow-cheatsheet-layout)
  (defvar winner-dont-bind-my-keys)
  (defvar aw-keys)
  (defvar aw-scope)
  (declare-function ewm--send-intercept-keys "ewm-input")
  (declare-function git-commit-setup-check-buffer "git-commit")
  (declare-function org-roam-capture "org-roam")
  (declare-function org-roam-node-find "org-roam")
  (declare-function org-roam-node-insert "org-roam")
  (declare-function org-roam-db-autosync-mode "org-roam")
  (declare-function org-roam-db-sync "org-roam-db")
  (declare-function org-roam-id-find "org-roam-id")
  (declare-function winner-undo "winner")
  (declare-function winner-redo "winner")
  (declare-function ace-window "ace-window")
  (declare-function ace-swap-window "ace-window")
  (declare-function embark-act "embark")
  (declare-function embark-bindings "embark"))

(add-to-list 'load-path (locate-user-emacs-file "lisp"))
;; Nothing loads a Nix package's autoloads file, because this Emacs does not use
;; package.el. The build's package directories are on load-path before
;; early-init.el runs, so this pass sits at the first point where lisp/ is
;; reachable, ahead of every key or mode below that names a packaged command.
;; See lisp/emanix-autoloads.el.
(when (require 'emanix-autoloads nil :no-error)
  (emanix-autoloads-load))
;; emanix-prose-mode is named by file-local variable blocks out in the org tree
;; (`eval: (emanix-prose-mode -1)' opts a vendor document out of prose
;; rendering). Those evals run whenever a file is *visited*, which includes
;; every org-roam sync, and a sync can run before the `require' near the bottom
;; of this file has. Without this autoload the eval signals void-function, org-roam
;; catches it and skips the file wholesale, so the note silently vanishes from
;; the database (observed 2026-09-13: two work notes gone, their stale
;; .stversions copies indexed in their place). The ;;;###autoload cookie in
;; emanix-prose.el cannot cover this -- lisp/ is only on load-path and nothing
;; generates an autoloads file for it, so `emanix-autoloads-load' above has
;; nothing to load -- so it is explicit here.
(autoload 'emanix-prose-mode "emanix-prose" "Render the current buffer as prose." t)
(setq custom-file (locate-user-emacs-file "custom.el"))
(load custom-file :no-error)

;; --- Basics ---
(set-face-attribute 'default nil :family "IBM Plex Mono" :height 110)

;; Symbol coverage, in two halves, because the two halves fail differently: TUI
;; symbols are ordinary Unicode and fontconfig fallback finds them, while the top
;; bar's Nerd Font ICON glyphs sit in Private Use Areas that fallback does not
;; reach, so those ranges are wired explicitly (mono variant: the proportional
;; face breaks the character grid). Applied from the frame hooks, because this is
;; a daemon and a fontset realized at frame creation drops a rule applied at
;; load. Measurement, the advance-width finding and the corrected "inert" claim:
;; docs/decisions/symbol-coverage.md.
(defun emanix/apply-symbol-fontset (&optional _frame)
  "Wire the Private Use Areas to Symbols Nerd Font Mono.
Accepts and ignores FRAME so this can sit on `after-make-frame-functions'."
  (dolist (range '((#xE000 . #xF8FF)      ; PUA — Powerline, Devicons, Octicons
                   (#xF0000 . #xFFFFD)))  ; Supplementary PUA-A — Material Design
    (set-fontset-font t range "Symbols Nerd Font Mono" nil 'prepend)))

(emanix/apply-symbol-fontset)
;; Both hooks on purpose: `after-make-frame-functions' covers a frame the
;; compositor makes, `server-after-make-frame-hook' covers an emacsclient
;; frame, and they do not both fire on every build.
(add-hook 'after-make-frame-functions #'emanix/apply-symbol-fontset)
(add-hook 'server-after-make-frame-hook #'emanix/apply-symbol-fontset)
(setq make-backup-files nil
      auto-save-default nil
      create-lockfiles nil
      use-short-answers t
      ring-bell-function #'ignore)
(savehist-mode 1)
(recentf-mode 1)
(global-auto-revert-mode 1)
(setq auto-revert-use-file-system-watcher nil  ; force polling — inotify is flaky on NixOS
      auto-revert-interval 1                    ; poll every 1s
      auto-revert-verbose nil)
(column-number-mode 1)

;; --- Window management -------------------------------------------------
;; Resizing (Shift+arrows).
(global-set-key (kbd "S-<left>") #'shrink-window-horizontally)
(global-set-key (kbd "S-<right>") #'enlarge-window-horizontally)
(global-set-key (kbd "S-<down>") #'shrink-window)
(global-set-key (kbd "S-<up>")    #'enlarge-window)

;; Layout undo/redo. Winner binds C-c <left>/<right> itself, but org-mode
;; shadows both with org-shift{left,right} -- so winner would silently do
;; nothing in the buffers that matter most here. Suppress its own keys (must
;; be set BEFORE the mode is enabled) and route undo/redo through C-c w, so
;; the map below is the single place window commands live.
(setq winner-dont-bind-my-keys t)
(winner-mode 1)

;; One prefix for layout work, rather than a dozen scattered C-x chords.
;; `C-c w C-h' lists it -- no which-key needed.
(defvar-keymap emanix/window-map
  :doc "Window layout commands. Bound to the `C-c w' prefix."
  "u" #'winner-undo
  "r" #'winner-redo
  "s" #'split-window-below
  "v" #'split-window-right
  "d" #'delete-window
  "o" #'delete-other-windows
  "=" #'balance-windows
  "w" #'window-configuration-to-register
  "j" #'jump-to-register)
(global-set-key (kbd "C-c w") emanix/window-map)

;; ace-window replaces other-window: identical with two windows, but overlays
;; a home-row letter on each when there are three or more.
(require 'ace-window)
(setq aw-keys '(?a ?s ?d ?f ?g ?h ?j ?k ?l)
      aw-scope 'frame)
(global-set-key (kbd "C-x o") #'ace-window)
(keymap-set emanix/window-map "m" #'ace-swap-window)

;; Directional window motion. `C-x o' is fine with two windows and ace-window
;; carries it to three or four, but both are "jump to a label" -- neither
;; answers "focus the window to the LEFT of this one", which is the motion a
;; four-window layout actually wants. M-hjkl is the vi direction set, so one
;; direction habit carries over from a tiling window manager. Shifted moves
;; the window rather than the point of view.
;;
;; NOT `global-set-key'. A global binding loses to any major mode that claims
;; the key, and org-mode claims M-h for `org-mark-element' -- so these would
;; work everywhere EXCEPT the buffers an org-roam operator lives in, silently.
;; diff-mode (M-k/M-K) and gnus (M-k) shadow them too. One
;; `emulation-mode-map-alists' entry outranks every major mode map at once, and
;; keeps doing so for the modes that are not loaded yet.
;;
;; APPENDED, not prepended, and the order is load-bearing: ghostel and meow are
;; already in this list, so appending leaves both ahead of us. meow binds no
;; Meta key in any state today, so that half is only insurance. ghostel is the
;; deliberate part -- its char mode forwards every key to the terminal (even
;; M-x), and that is the behaviour to keep, because inside a ghostel the same
;; M-hjkl belongs to whatever runs in the terminal. Leave a ghostel with `C-x o' or the
;; `C-c w' map, both of which ghostel exempts.
;;
;; The four displaced global defaults are cheap. M-j costs nothing at all:
;; `C-M-j' is bound to the same `default-indent-new-line'. meow's own selection
;; and kill replace M-h (mark-paragraph) and M-k (kill-sentence). Only M-l
;; (downcase-word) has no equivalent left; `C-x C-l' downcases a region.
;;
;; windmove is built in and every command here is autoloaded, so no `require'.
(defvar-keymap emanix/windmove-map
  :doc "Directional window focus, and window swapping, on `M-hjkl'."
  "M-h" #'windmove-left
  "M-j" #'windmove-down
  "M-k" #'windmove-up
  "M-l" #'windmove-right
  "M-H" #'windmove-swap-states-left
  "M-J" #'windmove-swap-states-down
  "M-K" #'windmove-swap-states-up
  "M-L" #'windmove-swap-states-right)

(defvar emanix/windmove-active t
  "Non-nil when `emanix/windmove-map' is live in the current buffer.
Set buffer-locally to nil to hand `M-hjkl' back to a major mode.")

;; `add-to-list' dedupes with `equal', and `defvar-keymap' will not rebuild the
;; keymap on a re-load, so re-evaluating this file does not stack entries.
(add-to-list 'emulation-mode-map-alists
             `((emanix/windmove-active . ,emanix/windmove-map))
             :append)

;; The clock and the battery render in the tab bar, from sysfs, through
;; `emanix/tab-bar-status'. `display-time-mode' and `display-battery-mode' are
;; left off: each ran a timer to fill a mode-line string that nothing showed.
(setq-default display-line-numbers-type t)
(add-hook 'prog-mode-hook #'display-line-numbers-mode)

;; --- Scratch buffer ---
;; Banner is figlet's `slant' font, generated once and pasted (NOT shelled out
;; at startup). Two constraints on editing it: every line must stay commented,
;; because *scratch* is lisp-interaction-mode and a bare banner breaks
;; `eval-buffer'; and every backslash must be doubled, because this is a string
;; literal. Regenerate with: nix run nixpkgs#figlet -- -f slant Emanix
;; The command list below is a scratchpad, not a menu — churn it freely.
(setq initial-scratch-message "\
;;     ______                      _
;;    / ____/___ ___  ____ _____  (_)  __
;;   / __/ / __ `__ \\/ __ `/ __ \\/ / |/_/
;;  / /___/ / / / / / /_/ / / / / />  <
;; /_____/_/ /_/ /_/\\__,_/_/ /_/_/_/|_|
;;
;;  C-j = eval + print inline     C-x C-e = eval, echo area
;;  M-: = eval from minibuffer    C-x * q = quick calc
;;                                C-h i = Info manuals
;;  M-x emanix-guides = every guide worth knowing about
")

;; --- Buffer hygiene: kill buffers by named group ---
;;
;; Long-lived daemons accumulate buffers faster than you close them, and the
;; worst offender is any command that opens files to scan them — the org
;; agenda opens one buffer per agenda file. `emanix/org-agenda-release-buffers'
;; handles the case where you quit the agenda properly, but nothing cleans up
;; if you follow a TODO with RET and never go back.
;;
;; Emacs already ships `kill-matching-buffers-no-ask' (by regexp),
;; `clean-buffer-list' (by age) and ibuffer's filter groups. What it lacks is
;; a NAMED group behind a single prompt, including a "*" that wipes back to
;; roughly a fresh daemon without dropping the daemon.
;;
;; Every kill goes through `kill-buffer', so a modified file still offers to
;; save and a buffer with a live process still asks. No group, "*" included,
;; can silently lose work.

(defvar emanix/buffer-protect-names '("*scratch*" "*Messages*")
  "Buffer names `emanix/kill-buffer-group' will never kill.")

(defun emanix/buffer-protected-p (buf)
  "Non-nil if BUF must survive a group kill.
Buffers whose name begins with a space are protected wholesale. By Emacs
convention those are internal — the minibuffers, ` *server*', encoding
scratch space — and killing ` *server*' in a daemon takes emacsclient down
with it, which means every frame, including tty frames opened remotely.
Nothing a user means by \"close my buffers\" lives in that namespace.

NOT VERIFIED: whether EWM represents client windows as buffers on the
graphical hosts. It appears to work in frames (`ewm-frame-new',
`ewm--focused-frame'), which the \"*\" group does not touch, but if a wipe
ever disturbs the window manager, add its buffers here."
  (or (eq buf (current-buffer))
      (minibufferp buf)
      (string-prefix-p " " (buffer-name buf))
      (member (buffer-name buf) emanix/buffer-protect-names)))

(defun emanix/buffer-under-p (buf dir)
  "Non-nil if BUF visits a file under DIR.
Helper for path-specific groups in `emanix/buffer-group-alist'; the personal
layer uses it."
  (when-let* ((f (buffer-file-name buf)))
    (string-prefix-p (expand-file-name dir) (file-truename f))))

(defvar emanix/buffer-group-alist
  (list
   ;; The precise one: only what the last agenda run had to open.
   (cons "agenda" (lambda (buf) (memq buf org-agenda-new-buffers)))
   (cons "org"    (lambda (buf) (with-current-buffer buf (derived-mode-p 'org-mode))))
   (cons "dired"  (lambda (buf) (with-current-buffer buf (derived-mode-p 'dired-mode))))
   (cons "files"  (lambda (buf) (buffer-file-name buf)))
   ;; The wildcard: everything not protected.
   (cons "*"      (lambda (_buf) t)))
  "Alist of (NAME . PREDICATE) for `emanix/kill-buffer-group'.
PREDICATE is called with a buffer and returns non-nil to kill it.
Protected buffers (see `emanix/buffer-protected-p') are filtered out before
any predicate runs, so no group can reach them.  Consumers add their own
path-specific groups from the personal layer.")

(defun emanix/kill-buffer-group (name)
  "Kill every buffer matching the group NAME in `emanix/buffer-group-alist'."
  (interactive
   (list (completing-read "Kill buffer group: "
                          (mapcar #'car emanix/buffer-group-alist)
                          nil t)))
  (let ((pred (cdr (assoc name emanix/buffer-group-alist)))
        (killed 0))
    (unless pred (user-error "No such buffer group: %s" name))
    (dolist (buf (buffer-list))
      (when (and (not (emanix/buffer-protected-p buf))
                 (funcall pred buf)
                 (kill-buffer buf))
        (setq killed (1+ killed))))
    ;; Drop dead references, or `org-agenda-new-buffers' stops being a usable
    ;; count of what is actually open.
    (setq org-agenda-new-buffers (seq-filter #'buffer-live-p org-agenda-new-buffers))
    (message "Killed %d buffer%s in group %S" killed (if (= killed 1) "" "s") name)))

;; `C-c k' is meow-dispatch; `C-c K' is the super-kill.
(global-set-key (kbd "C-c K") #'emanix/kill-buffer-group)

;; --- Minibuffer completion: vertico + orderless + consult + marginalia + embark ---
(require 'vertico)
(require 'orderless)
(require 'marginalia)
(require 'consult)
(require 'corfu)
(vertico-mode 1)
(marginalia-mode 1)
(setq completion-styles '(orderless basic)
      completion-category-defaults nil
      completion-category-overrides '((file (styles partial-completion))))
(global-set-key (kbd "C-s") #'consult-line)
(global-set-key (kbd "C-x b") #'consult-buffer)
(global-set-key (kbd "M-g g") #'consult-goto-line)
;; Heading navigation — the "table of contents" for markdown and org buffers,
;; and imenu everywhere else. M-g already hosts goto-line, so this extends an
;; existing prefix rather than claiming a new one.
(global-set-key (kbd "M-g i") #'consult-imenu)
(global-set-key (kbd "M-y") #'consult-yank-pop)
(global-set-key (kbd "C-c f") #'consult-ripgrep)
;; Bookmarks: the built-in binding is C-x r b (register/rectangle family), which
;; nobody remembers. Bookmarked dirs jump into dirvish. See ~/.config/emacs/bookmarks.
(global-set-key (kbd "C-c b") #'consult-bookmark)
(global-set-key (kbd "C-.") #'embark-act)
(global-set-key (kbd "C-h B") #'embark-bindings)

;; --- In-buffer completion ---
(global-corfu-mode 1)
(setq corfu-auto t)
(setq-default corfu-auto-delay 0.15)

;; --- Meow: modal editing (qwerty layout, per meow README) ---
(require 'avy)
(require 'meow)
(defun meow-setup ()
  (setq meow-cheatsheet-layout meow-cheatsheet-layout-qwerty)
  (meow-motion-define-key
   '("j" . meow-next)
   '("k" . meow-prev)
   '("<escape>" . ignore))
  (meow-leader-define-key
   '("j" . "H-j") '("k" . "H-k")
   '("1" . meow-digit-argument) '("2" . meow-digit-argument)
   '("3" . meow-digit-argument) '("4" . meow-digit-argument)
   '("5" . meow-digit-argument) '("6" . meow-digit-argument)
   '("7" . meow-digit-argument) '("8" . meow-digit-argument)
   '("9" . meow-digit-argument) '("0" . meow-digit-argument)
   '("/" . meow-keypad-describe-key)
   '("?" . meow-cheatsheet))
  (meow-normal-define-key
   '("0" . meow-expand-0) '("9" . meow-expand-9) '("8" . meow-expand-8)
   '("7" . meow-expand-7) '("6" . meow-expand-6) '("5" . meow-expand-5)
   '("4" . meow-expand-4) '("3" . meow-expand-3) '("2" . meow-expand-2)
   '("1" . meow-expand-1)
   '("-" . negative-argument)
   '(";" . meow-reverse)
   '("," . meow-inner-of-thing)
   '("." . meow-bounds-of-thing)
   '("[" . meow-beginning-of-thing)
   '("]" . meow-end-of-thing)
   '("a" . meow-append)
   '("A" . meow-open-below)
   '("b" . meow-back-word)
   '("B" . meow-back-symbol)
   '("c" . meow-change)
   '("d" . meow-delete)
   '("D" . meow-backward-delete)
   '("e" . meow-next-word)
   '("E" . meow-next-symbol)
   '("f" . meow-find)
   '("F" . avy-goto-char-2)
   '("g" . meow-cancel-selection)
   '("G" . meow-grab)
   '("h" . meow-left)
   '("H" . meow-left-expand)
   '("i" . meow-insert)
   '("I" . meow-open-above)
   '("j" . meow-next)
   '("J" . meow-next-expand)
   '("k" . meow-prev)
   '("K" . meow-prev-expand)
   '("l" . meow-right)
   '("L" . meow-right-expand)
   '("m" . meow-join)
   '("n" . meow-search)
   '("o" . meow-block)
   '("O" . meow-to-block)
   '("p" . meow-yank)
   '("q" . meow-quit)
   '("Q" . meow-goto-line)
   '("r" . meow-replace)
   '("R" . meow-swap-grab)
   '("s" . meow-kill)
   '("t" . meow-till)
   '("u" . meow-undo)
   '("U" . meow-undo-in-selection)
   '("v" . meow-visit)
   '("w" . meow-mark-word)
   '("W" . meow-mark-symbol)
   '("x" . meow-line)
   '("X" . meow-goto-line)
   '("y" . meow-save)
   '("Y" . meow-sync-grab)
   '("z" . meow-pop-selection)
   '("'" . repeat)
   '("<escape>" . ignore)))
(meow-setup)

;; Terminal buffers start in INSERT (2026-09-11). `ghostel-mode' does not name
;; itself here, so meow walks `derived-mode-parent' until it lands on
;; `fundamental-mode' — which the default `meow-mode-state-list' maps to
;; NORMAL. The buffer therefore opened with its input keys captured: `j' ran
;; `meow-next' instead of reaching the shell. A terminal is a buffer you open
;; in order to type into; there is no case where the first thing wanted is a
;; motion. MOTION state would not fix it — the keys are still meow's. A
;; consumer registers its own type-first modes the same way from personal.el.
;; `eat-mode' and `term-mode' are the terminals `C-c t' opens on a build
;; without ghostel (lisp/emanix-terminal.el), and get the same state.
;;
;; The cost is ESC in ghostel: `meow-insert-state-keymap' binds it to
;; `meow-insert-exit', and a minor-mode map shadows the major-mode one, so it
;; no longer reaches the TUI (vim's normal state, less's quit). Accepted
;; rather than worked around, because ghostel already ships the escape hatch:
;; `C-c C-q' (`ghostel-send-next-key') takes the next event with `read-event',
;; below the keymaps entirely, so `C-c C-q ESC' delivers a literal ESC
;; whatever meow has bound.
(dolist (mode '(ghostel-mode eat-mode term-mode))
  (add-to-list 'meow-mode-state-list (cons mode 'insert)))

;; eat has no such escape hatch on one key, so there ESC goes to the terminal
;; program (powertop's quit, vim's normal state) while eat is forwarding keys.
;; In `eat-emacs-mode' (`C-c C-e'), where the buffer is ordinary text, ESC
;; stays `meow-insert-exit'.
(defun emanix/eat-send-escape ()
  "Send ESC to the program in this eat terminal."
  (interactive)
  (eat-self-input 1 ?\e))

(defun emanix/eat-pass-escape ()
  "Let ESC reach the terminal program in this eat buffer."
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map meow-insert-state-keymap)
    (define-key map (kbd "<escape>")
                '(menu-item "" emanix/eat-send-escape
                            :filter (lambda (cmd)
                                      (if (or (bound-and-true-p eat--semi-char-mode)
                                              (bound-and-true-p eat--char-mode))
                                          cmd
                                        #'meow-insert-exit))))
    (setq-local minor-mode-overriding-map-alist
                (cons (cons 'meow-insert-mode map)
                      minor-mode-overriding-map-alist))))
(add-hook 'eat-mode-hook #'emanix/eat-pass-escape)

(meow-global-mode 1)

;; --- Files: dired + dirvish ---
(require 'dirvish)
(dirvish-override-dired-mode 1)
(setq dired-listing-switches "-alh --group-directories-first"
      dired-dwim-target t)
;; Dirvish hides the `ls' detail columns (dirvish-hide-details defaults to t)
;; and draws its own attributes at the right fringe instead.  Its default is
;; just `(file-size)', which is why only the size shows.  Render the
;; modification time before the size; drop `file-size' below to show only time.
(setq dirvish-attributes '(file-time file-size)
      dirvish-time-format-string "%Y-%m-%d %H:%M")
;; The preview pane is on by default and `dirvish-preview-dispatchers' is left
;; at its defaults here: one external binary per file type, installed by
;; home/packages.nix. Dirvish does not screen them out when a binary is absent
;; (its `:require' plist reads nil in this build), so a missing thumbnailer
;; shows as a pane that renders nothing for that type.
(global-set-key (kbd "C-c d") #'dirvish)

;; --- Git ---
;; magit loads on first use, to keep it out of startup. `magit-status' is an
;; autoload that `emanix-autoloads-load' registered at the top of this file.
(global-set-key (kbd "C-x g") #'magit-status)

;; EDITOR is emacsclient, so a `git commit' typed in a shell can be the first
;; use of magit. Loading magit is what turns on `global-git-commit-mode' and
;; puts `magit-commit-diff' on `server-switch-hook', so the hook below loads
;; all of it, not git-commit alone. The regexp is a superset of
;; `git-commit-filename-regexp' and only decides whether to load. The explicit
;; setup call is for this buffer: a function magit adds to `find-file-hook'
;; during the hook's own run is not called for the file being visited.
(defun emanix/magit-load-for-commit ()
  "Load magit for a commit message file visited before magit has loaded."
  (when (and buffer-file-name
             (not (featurep 'magit))
             (string-match-p "/[A-Z_]*\\(?:MSG\\|_DESCRIPTION\\)\\'"
                             buffer-file-name)
             (require 'magit nil :no-error))
    (git-commit-setup-check-buffer)))
(add-hook 'find-file-hook #'emanix/magit-load-for-commit)

;; --- Code: navigation, LSP, formatting (added 2026-08-07) ---
;; Emacs 31 ships nearly all of this: project.el (C-x p), xref (M-. / M-,),
;; eglot (LSP client), flymake (diagnostics) and python-ts-mode are built in.
;; Only nix-ts-mode, apheleia and the tree-sitter grammars come from Nix —
;; see ../emacs/packages.nix.

;; Tree-sitter grammar discovery. Nix installs grammars as bare .so files in
;; <emacs-packages-deps>/lib/, a directory Emacs never searches, so without
;; this every *-ts-mode silently falls back with no error (verified 2026-08-07).
;; Derive the dir from load-path rather than hardcoding a store path: init.el
;; is a live out-of-store symlink and must survive a rebuild changing hashes.
(require 'treesit)
(dolist (dir load-path)
  (when (string-match "\\`\\(.*\\)/share/emacs/site-lisp\\(?:/\\|\\'\\)" dir)
    (let ((lib (expand-file-name "lib" (match-string 1 dir))))
      (when (file-directory-p lib)
        (add-to-list 'treesit-extra-load-path (file-name-as-directory lib))))))

;; Major modes. Only claim a file extension when its grammar actually loaded,
;; so a grammar dropped from packages.nix degrades to fundamental/python-mode
;; instead of erroring on every visit.
(when (treesit-language-available-p 'nix)
  (add-to-list 'auto-mode-alist '("\\.nix\\'" . nix-ts-mode)))
(when (treesit-language-available-p 'python)
  (add-to-list 'major-mode-remap-alist '(python-mode . python-ts-mode)))

;; LSP. eglot attaches per-buffer and routes everything through native Emacs
;; machinery — completions reach corfu, errors reach flymake, jumps reach xref.
;;
;; The distribution deliberately names NO language servers. Which server you
;; run is a per-user editor preference, the same argument that moved nixd
;; and basedpyright out of packages.nix — and a distro that
;; wires eglot to a binary it does not install leaves any consumer without
;; that binary staring at a failed connection. eglot's own server-program
;; defaults still apply, and the consumer extension point
;; (~/.config/emacs/personal.el, loaded last) is where to state a contract:
;;
;;   (with-eval-after-load 'eglot
;;     (add-to-list 'eglot-server-programs '(nix-ts-mode . ("nixd"))))
;;
;; eglot-ensure stays: attaching a server WHEN one exists is editor behaviour
;; the distro does own. With no server installed it is simply inert.
(dolist (hook '(nix-ts-mode-hook python-ts-mode-hook))
  (add-hook hook #'eglot-ensure))

;; eglot's defaults assume a session measured in hours: a 2 MB events buffer in
;; full JSON, and a connect that blocks for 3 s. This daemon is measured in
;; days. Eldoc already carries the at-point action, so the left-fringe bitmap
;; eglot would otherwise draw is dropped.
(with-eval-after-load 'eglot
  (setq eglot-events-buffer-config '(:size 0 :format short)
        eglot-sync-connect 0
        eglot-autoshutdown t
        eglot-extend-to-xref t
        eglot-code-action-indications '(eldoc-hint)))

;; Format on save. nixpkgs-fmt is this repo's own formatter (flake.nix exposes
;; it as `formatter`), so `nix fmt` and a save from Emacs produce identical
;; bytes. apheleia formats asynchronously and splices the result, leaving point
;; and undo history intact — unlike a naive before-save-hook.
(require 'apheleia)
(with-eval-after-load 'apheleia
  (setf (alist-get 'nixpkgs-fmt apheleia-formatters) '("nixpkgs-fmt"))
  (setf (alist-get 'nix-ts-mode apheleia-mode-alist) 'nixpkgs-fmt)
  (setf (alist-get 'python-ts-mode apheleia-mode-alist) '(ruff-isort ruff)))
(apheleia-global-mode 1)

;; Diagnostics + refactoring, under one prefix (C-c e, chosen 2026-08-07 —
;; flymake ships no bindings of its own and C-c a/c/d/f/n/o/q/t were taken).
;; Navigation keys are deliberately absent: C-x p (project), M-. / M-, (xref)
;; and C-s / C-c f (consult) already cover it with stock bindings.
(global-set-key (kbd "C-c e n") #'flymake-goto-next-error)
(global-set-key (kbd "C-c e p") #'flymake-goto-prev-error)
(global-set-key (kbd "C-c e l") #'consult-flymake)
(global-set-key (kbd "C-c e r") #'eglot-rename)
(global-set-key (kbd "C-c e a") #'eglot-code-actions)
(global-set-key (kbd "C-c e =") #'apheleia-format-buffer)

;; Show the project name in the mode line's buffer id and let C-x p f start
;; from the current file's project without prompting.
(setq project-mode-line t)

;; --- Org + org-roam ---
(require 'org)
(setq org-return-follows-link t)
(require 'org-id)
;; Org-roam root. The default is the conventional ~/docs/org; consumers can
;; override org-directory/org-roam-directory in their personal layer.
(setq org-directory (expand-file-name "~/docs/org"))
(make-directory org-directory t)
(when (require 'org-roam nil :no-error)
  (setq org-roam-directory org-directory)
  ;; Syncthing parks conflict and version backups in .stversions/ inside the
  ;; org tree. They are real .org files carrying the real :ID: property, so
  ;; org-roam indexes them: 110 of 544 file rows on 2026-09-13. That makes
  ;; `org-roam-node-find' ambiguous and lets a months-old copy stand in for a
  ;; note the live sync skipped. Matched against the path relative to
  ;; org-roam-directory, and added rather than set, because the default value
  ;; (list org-attach-id-dir) is still wanted. Must precede the first sync.
  (add-to-list 'org-roam-file-exclude-regexp "\\.stversions/")
  ;; An agents/ directory under the roam root holds a large machine-written
  ;; org tree: files that sync and show in the agenda, but are not notes (0
  ;; nodes and 0 links on 2026-11-19). One such file reached 10 MB / 8k
  ;; headings, and its re-parse in the startup sync outlasted systemd's 90s
  ;; start timeout, so emacs.service looped timeout->restart. Here, not in a
  ;; consumer file, so the exclusion does not depend on a consumer's load order.
  (add-to-list 'org-roam-file-exclude-regexp "\\(?:\\`\\|/\\)agents/")
  ;; Enabling the mode installs its hooks and advice and then runs a full
  ;; `org-roam-db-sync'. The sync is held back here so that it stays out of
  ;; startup: `emanix/org-roam-idle-sync' runs it from an idle timer, or
  ;; `emanix/org-roam-startup-sync' before the first node command, whichever
  ;; comes first.
  (cl-letf (((symbol-function 'org-roam-db-sync) #'ignore))
    (org-roam-db-autosync-mode 1))
  (global-set-key (kbd "C-c n f") #'org-roam-node-find)
  (global-set-key (kbd "C-c n i") #'org-roam-node-insert)
  (global-set-key (kbd "C-c n c") #'org-roam-capture)

  ;; --- db freshness: this org-roam has NO file watcher ---
  ;;
  ;; `org-roam-db-autosync-mode' indexes only what Emacs itself visits or saves,
  ;; so a file Syncthing, a script or an agent creates stays invisible to the db
  ;; -- and an unindexed file makes an [[id:...]] link hang, because
  ;; `org-id-find' falls through to a vault-wide uuid hunt. A miss therefore
  ;; syncs once and retries, cooldown-gated; a 30-minute idle sweep catches
  ;; external edits and deletes. The measurement, the two failure modes and the
  ;; rejected mtime pre-check: docs/decisions/org-roam-db-freshness.md.
  (defvar emanix/org-roam-miss-cooldown 60
    "Seconds between miss-triggered `org-roam-db-sync' runs.")
  (defvar emanix/org-roam--last-miss-sync 0
    "`float-time' of the last miss-triggered sync.")
  (defvar emanix/org-roam-idle-sync-timer nil
    "The repeating idle sweep, so a re-eval replaces it rather than doubles it.")
  (defvar emanix/org-roam-deferred-sync-timer nil
    "A pending one-shot sync, tracked so re-eval cancels it.
It is the start-of-session sync, or a sweep that input pushed back.")
  (defvar emanix/org-roam-startup-sync-pending nil
    "Non-nil until the start-of-session `org-roam-db-sync' has run.")

  (defun emanix/org-roam-sync-on-miss-a (id &optional markerp)
    "Resolve ID via the org-roam db, syncing once if the first try misses.
The sync is fail-safe. `org-roam-db-sync' hashes every file in the tree
outside any per-file error handler, so a file Syncthing or an agent deletes
between the listing and the hash signals `file-missing'; unguarded that
aborts whichever command called us -- `org-open-at-point' on the very
[[id:...]] link this exists to repair. Fall through to the pre-existing slow
path instead, and say why it is slow."
    (or (org-roam-id-find id markerp)
        (when (< (+ emanix/org-roam--last-miss-sync
                    emanix/org-roam-miss-cooldown)
                 (float-time))
          (setq emanix/org-roam--last-miss-sync (float-time))
          (condition-case err
              (org-roam-db-sync)
            (error (message "org-roam: sync after a missed id lookup failed: %s"
                            (error-message-string err))))
          (org-roam-id-find id markerp))))

  (defun emanix/org-roam-idle-sync ()
    "Sweep the org-roam db for changes made outside Emacs.
Run by the repeating idle timer, and once by the start-of-session one-shot.
Defers a short one-shot when input is pending, so a keystroke landing in the
same idle pass as the sweep is not swallowed by a sub-second freeze."
    (when (bound-and-true-p org-roam-db-autosync-mode)
      (if (input-pending-p)
          (progn
            (when (timerp emanix/org-roam-deferred-sync-timer)
              (cancel-timer emanix/org-roam-deferred-sync-timer))
            (setq emanix/org-roam-deferred-sync-timer
                  (run-with-idle-timer 120 nil #'emanix/org-roam-idle-sync)))
        (setq emanix/org-roam-startup-sync-pending nil)
        (org-roam-db-sync))))

  (defun emanix/org-roam-startup-sync (&rest _)
    "Run the start-of-session `org-roam-db-sync' now if it is still pending.
Advice before the node commands, which read the db: without it they would
offer the previous session's nodes until the idle timer got its turn. The
flag is cleared first and an error only reported, so a failing sync neither
repeats on every command nor aborts the command that triggered it."
    (when emanix/org-roam-startup-sync-pending
      (setq emanix/org-roam-startup-sync-pending nil)
      (when (timerp emanix/org-roam-deferred-sync-timer)
        (cancel-timer emanix/org-roam-deferred-sync-timer))
      (condition-case err
          (org-roam-db-sync)
        (error (message "org-roam: start-of-session sync failed: %s"
                        (error-message-string err))))))

  ;; Re-evaluating this buffer is normal on a live desktop, so the timers are
  ;; cancel-then-set. The deferred one-shot needs its OWN variable: folding
  ;; both timers into one would orphan the repeating timer the first time a
  ;; deferral overwrote it, and the cancel below would then kill only the
  ;; one-shot while the orphan fired on -- a second sweep every 30 minutes,
  ;; invisible. (`advice-add' needs no such guard: nadvice refuses an identical
  ;; pair, so re-running the add leaves exactly one advice -- checked on
  ;; Emacs 31.1, not assumed.)
  (advice-add 'org-id-find :before-until #'emanix/org-roam-sync-on-miss-a)
  (when (timerp emanix/org-roam-idle-sync-timer)
    (cancel-timer emanix/org-roam-idle-sync-timer))
  (when (timerp emanix/org-roam-deferred-sync-timer)
    (cancel-timer emanix/org-roam-deferred-sync-timer))
  (setq emanix/org-roam-idle-sync-timer
        (run-with-idle-timer 1800 t #'emanix/org-roam-idle-sync))
  ;; The start-of-session sync: five idle seconds in, or before the first node
  ;; command if that comes sooner.
  (setq emanix/org-roam-startup-sync-pending t)
  (dolist (command '(org-roam-node-find org-roam-node-insert org-roam-capture))
    (advice-add command :before #'emanix/org-roam-startup-sync))
  (setq emanix/org-roam-deferred-sync-timer
        (run-with-idle-timer 5 nil #'emanix/org-roam-idle-sync)))
(global-set-key (kbd "C-c a") #'org-agenda)

;; Release the org buffers the agenda opened for scanning.
;;
;; This replaces an earlier version that hung a kill-every-org-buffer function
;; on `org-agenda-quit-hook'. THAT HOOK DOES NOT EXIST — grep the org tree and
;; you get zero hits; org has never defined or run it. `add-hook' interns any
;; symbol handed to it without complaint, so the cleanup looked installed and
;; never fired once. Agenda scans leaked a buffer per agenda file, forever.
;;
;; The mechanism that does work is org's own. `org-get-agenda-file-buffer'
;; pushes onto `org-agenda-new-buffers' ONLY buffers it had to create; a file
;; already being visited is returned as-is and never recorded, so buffers the
;; user opened by hand are safe by construction. `org-release-buffers' kills
;; that list, offering to save anything modified first.
;;
;; `x' (org-agenda-exit) already does this. `q' (org-agenda-quit) and `Q'
;; (org-agenda-Quit) do not — hence the advice. Their shared chokepoint
;; `org-agenda--quit' is private, so we attach to the two public commands
;; instead and stay off org's internals. On the `x' path org has already
;; released and nulled the list, making the advice a harmless no-op.
(defun emanix/org-agenda-release-buffers (&rest _)
  "Release only the org buffers the agenda itself opened.
Buffers visited by hand are untouched."
  (org-release-buffers org-agenda-new-buffers)
  (setq org-agenda-new-buffers nil))
(advice-add 'org-agenda-quit :after #'emanix/org-agenda-release-buffers)
(advice-add 'org-agenda-Quit :after #'emanix/org-agenda-release-buffers)

;; org-babel: executable src blocks in notes (the "living ops journal"
;; workflow, adopted 2026-08-05). Shell blocks are off by default — enable.
;; Execution still asks y/n per block (org-confirm-babel-evaluate stays t):
;; notes sync across machines, so a stale block shouldn't run silently.
(org-babel-do-load-languages
 'org-babel-load-languages
 '((emacs-lisp . t)
   (shell . t)
   (python . t)))

;; --- Org agenda ---
;; Agenda file discovery is RECURSIVE. A bare directory in `org-agenda-files'
;; is expanded non-recursively by org, so the previous `(list org-directory)'
;; found only .org files sitting directly in the org root — none at all in a
;; vault that files its notes under subdirectories. Symptom: an empty
;; `C-c a t' with no error to explain it.
;;
;; Recomputed before every agenda build rather than once at startup: this
;; daemon runs for weeks and the list would go stale the first time org-roam
;; captured a new note.
(defun emanix/org-agenda-file-list ()
  "Every .org file under `org-directory', recursively.
Dot-directories are skipped — .stfolder (Syncthing) and .claude (tooling
state) hold no tasks.  The PREDICATE argument of
`directory-files-recursively' receives a full directory path rather than a
base name, hence the `file-name-nondirectory' before the prefix test."
  (directory-files-recursively
   (expand-file-name org-directory)
   "\\.org\\'" nil
   (lambda (dir)
     (not (string-prefix-p "." (file-name-nondirectory dir))))))

(defun emanix/org-refresh-agenda-files (&rest _)
  "Recompute `org-agenda-files' from the current state of the vault."
  (setq org-agenda-files (emanix/org-agenda-file-list)))

;; Two triggers. The agenda dispatcher and the todo list rescan on every call,
;; which is what keeps the list current over a long session. Every other reader
;; of `org-agenda-files' (a timestamp link, `org-agenda-list' called directly,
;; org-id's fallback search) takes the list as it stands, so a one-shot fills
;; it two idle seconds after load; the walk is kept out of startup itself.
;; Cancel-then-set, so a re-load of this file does not stack a second timer.
(defvar emanix/org-agenda-files-timer nil
  "The one-shot that first fills `org-agenda-files', tracked for re-loads.")
(advice-add 'org-agenda    :before #'emanix/org-refresh-agenda-files)
(advice-add 'org-todo-list :before #'emanix/org-refresh-agenda-files)
(when (timerp emanix/org-agenda-files-timer)
  (cancel-timer emanix/org-agenda-files-timer))
(setq emanix/org-agenda-files-timer
      (run-with-idle-timer 2 nil #'emanix/org-refresh-agenda-files))
(setq org-agenda-include-diary nil)           ; we use org files, not diary
(setq org-deadline-warning-days 14)            ; default lead time
(setq org-agenda-skip-deadline-if-done t)
(setq org-agenda-skip-scheduled-if-done t)     ; don't show done recurring items
;; Show SCHEDULED items as reminders on the day-of (not a deadline)
(setq org-agenda-scheduled-leaders '("" "(S%2d earlier)"))
(setq org-agenda-prefix-format
      '((agenda . " %i %-12:c%?-12t% s")
        (todo   . " %i %-12:c")
        (tags   . " %i %-12:c")
        (search . " %i %-12:c")))

;; --- Theme + custom surfaces (files appear as they are implemented) ---
;; This list is the DISTRIBUTION's surfaces. Personal ones (weather,
;; openrouter cost, the quarterly tracker) moved to the consumer on 2026-09-20;
;; they ship in the consumer's personal-lisp layer and load from
;; personal.el, which config.el loads LAST at the bottom of this file.
(dolist (feature '(emanix-theme emanix-modeline emanix-launcher emanix-prose emanix-terminal))
  (require feature nil :no-error))
;; Prose rendering — markdown and org files read as documents, not source.
;; C-c z toggles back to raw monospace for heavy editing. Chosen 2026-08-17;
;; C-c a/b/c/d/e/f/i/m/n/o/q/t were already taken.
;; C-c + / C-c - / C-c 0 magnify the document: Emacs's text scaling, which is
;; per buffer, so a second document keeps its own size.
(when (fboundp 'emanix-prose-mode)
  ;; Org only: markdown rendering is handled by markdown-modern.
  (add-hook 'org-mode-hook #'emanix-prose-mode)
  (global-set-key (kbd "C-c z") #'emanix-prose-toggle)
  (global-set-key (kbd "C-c +") #'emanix-prose-increase-magnification)
  (global-set-key (kbd "C-c -") #'emanix-prose-decrease-magnification)
  (global-set-key (kbd "C-c 0") #'emanix-prose-reset-magnification))

;; markdown-modern — modern markdown editing with inline rendering.
;; emacs/packages.nix builds markdown-modern with trivialBuild, which installs
;; its files flat in site-lisp and generates no markdown-modern-autoloads.el.
;; `emanix-autoloads-load' therefore has no file to load for it, and the
;; command is declared here so auto-mode-alist works without a prior require.
(autoload 'markdown-modern-mode "markdown-modern"
  "Major mode for Markdown, via tree-sitter." t)
(add-to-list 'auto-mode-alist '("\\.md\\'" . markdown-modern-mode))
;; App launcher — the EWM s-d experience on every machine (C-c o works
;; under EWM too, where s-d stays bound).
(when (fboundp 'emanix/launch-app)
  (global-set-key (kbd "C-c o") #'emanix/launch-app))

;; Terminal in a buffer. The 2026-08-04 decision stands — a real terminal app
;; can never be a buffer outside EWM's own compositor — but the buffer terminal
;; is ghostel as of 2026-08-25, not vterm. libghostty-vt (the VT engine behind
;; Ghostty) through a native Zig module: ~4x vterm's throughput, ~30fps vs ~10,
;; DEC 2026 synchronized output, real mouse passthrough to TUIs, and password
;; prompts intercepted via `read-passwd' instead of every character of a sudo
;; password landing in `view-lossage' and the recent-keys ring.
;;
;; This did NOT retire ghostty, which is installed on every GUI host and
;; remains the answer for shell and build work: it is an independent window
;; that survives an Emacs wedge, whereas a ghostel buffer rides Emacs's main
;; thread. Buffer terminal and window terminal are different jobs.
;;
;; C-u C-c t = new terminal; a numeric prefix
;; (C-1 C-c t) switches to that numbered one. `ghostel' and `eat' are
;; autoloads from the package's own autoloads file, which
;; `emanix-autoloads-load' loads for whichever of the two this build ships.
;;
;; vterm was kept beside it as a fallback for exactly this long, on the
;; reasoning that ghostel puts a native module in the critical path and a
;; broken one should cost a terminal rather than a working Emacs. That hedge
;; was time-boxed to "once ghostel has weeks on it" and was retired
;; 2026-09-10, sixteen days in, with no fallback taken in between. The
;; remaining hedge is the better one and is the paragraph above: ghostty is a
;; separate process in a separate window, so it survives the Emacs wedge that
;; would take any in-Emacs terminal down with it.

;; ghostel is absent from an Emacs that cannot build a native module (see
;; `nativeModules' in emacs/packages.nix), which ships eat in its place. So the
;; key runs `emanix/terminal', which opens ghostel where its library is found,
;; else eat, else the built-in `ansi-term'. The guard keeps the key on ghostel
;; if lisp/emanix-terminal.el failed to load.
(global-set-key (kbd "C-c t") (if (fboundp 'emanix/terminal) #'emanix/terminal #'ghostel))

;; Typing `exit' in an eat terminal kills its buffer too. eat's default leaves
;; a dead buffer behind, saying the process has exited.
(setopt eat-kill-buffer-on-exit t)

;; Keep TUI symbols on the character grid (Claude Code, 2026-08-04).
;; Measured against the 9px cell of JetBrainsMono Nerd Font, Claude Code emits
;; several symbols that render 11-14px wide, shoving the rest of the line right:
;; the media-control block (⏵ ⏸ ⏺ — mode indicators), ⎿ (tool-result corner),
;; ✔ ✘, ◻ ◼, and the dingbat + braille spinner frames. No available font fixes
;; this: nothing in nixpkgs draws that block at cell width, set-fontset-font fixes
;; coverage rather than advance width (see the fontset section above), and a
;; proportional fallback cannot be
;; rescaled to a fixed advance (one factor that fits ⏺ shrinks ⏵ to 5px).
;; A display table sidesteps fonts entirely — redisplay substitutes a glyph
;; JetBrains already draws at exactly 9px. Buffer text is untouched (copy/paste
;; and search still see the original char); this is purely what gets painted.
(require 'disp-table)

(defvar emanix/terminal-glyph-substitutions
  '((?⏴ . ?◀) (?⏵ . ?▶) (?⏸ . ?‖) (?⏹ . ?■) (?⏺ . ?●)
    (?⎿ . ?└) (?✔ . ?✓) (?✘ . ?✗) (?◻ . ?□) (?◼ . ?■)
    ;; Two strays found by measurement 2026-09-01, both outside the ranges
    ;; below. ✢ is spinner frame 2 in BOTH of Claude Code's frame sets (it
    ;; picks a different set when TERM=xterm-ghostty, which ghostel sets) and
    ;; sits at U+2722 — just under the #x2733 range start, so it was the one
    ;; frame still drawn from DejaVu Sans at a 13px advance against the 9px
    ;; cell. Cycling through it shoved the line 4px sideways every tick.
    ;; ※ is the only glyph measured that exceeds the 21px default LINE
    ;; HEIGHT (22px, Noto Serif) — a vertical grow/shrink, not a width
    ;; problem, and the one thing reduced-motion cannot fix.
    ;; Not fixed by widening the range: U+2700-#x273F also contains ✓ and ✗,
    ;; which carry meaning and must not collapse to an asterisk.
    (?✢ . ?*) (?※ . ?*))
  "Alist of (WIDE-CHAR . CELL-WIDTH-CHAR) substitutions for terminal buffers.
Each cdr is verified to render at the default face's cell width.")

(defun emanix/terminal-fix-glyph-widths ()
  "Remap off-grid TUI symbols to cell-width glyphs in the current buffer."
  (let ((dt (make-display-table)))
    (pcase-dolist (`(,from . ,to) emanix/terminal-glyph-substitutions)
      (aset dt from (vector (make-glyph-code to))))
    ;; Spinner frames: the dingbat (✳..✿) and braille (⠀..⣿) animations cycle
    ;; through glyphs of differing widths, so the whole line jitters each tick.
    ;; Collapse each set to one static cell-width mark.
    (dotimes (i (1+ (- #x273F #x2733)))
      (aset dt (+ #x2733 i) (vector (make-glyph-code ?*))))
    (dotimes (i (1+ (- #x28FF #x2800)))
      (aset dt (+ #x2800 i) (vector (make-glyph-code ?·))))
    (setq buffer-display-table dt)))

;; The name stays backend-neutral. Those symbols are off-grid because of
;; glyph advance vs the 9px cell — a FONT problem, not a backend one — so this
;; belonged to no single terminal even while there were two (vterm had the
;; same hook until 2026-09-10), and will not need renaming if ghostel is ever
;; itself replaced.
(add-hook 'ghostel-mode-hook #'emanix/terminal-fix-glyph-widths)
(add-hook 'eat-mode-hook #'emanix/terminal-fix-glyph-widths)

;; Neomacs ships the cursor color cycle on, at 24 fps. It redraws the frame
;; 24 times a second for as long as Emacs runs: measured 2026-12-16, it was
;; 300 of 344 frames, and turning it off took the idle
;; process from 12.5% to 2.7% CPU. Effects take `setopt'; `setq' stores the
;; value without telling the renderer. The bound check keeps a GNU Emacs
;; fallback loading this file.
(when (boundp 'neomacs-effect-cursor-color-cycle)
  (setopt neomacs-effect-cursor-color-cycle
          (plist-put (copy-sequence neomacs-effect-cursor-color-cycle)
                     :enabled nil)))

;; Only the selected window shows a cursor.
(setq-default cursor-in-non-selected-windows nil)

;; C-c v — flip dark/light. "v" for variant, which is what it flips.
;; Lowercase deliberately: checks/welcome-keys.nix extracts `C-[a-z] [a-z?]'
;; and its own comment states an uppercase row will not be extracted at all,
;; so `C-c T' would have advertised an unguarded key.
(when (fboundp 'emanix/theme-toggle)
  (global-set-key (kbd "C-c v") #'emanix/theme-toggle))
(when (fboundp 'emanix/theme-init)
  (emanix/theme-init))
(when (fboundp 'emanix/modeline-mode)
  (emanix/modeline-mode 1))

;; Slots are generic: no app or name is tied to a number. Apps launch into
;; whatever slot you're on (e.g. `s-w' → Firefox), and you name slots yourself
;; with `s-r'.

;; Window-management commands, extracted 2026-08-10 to lisp/emanix-ewm-slots.el
;; so fallback.el can require them too. See that file's header for why it must
;; not require `ewm'.
(require 'emanix-ewm-slots nil :no-error)

;; Frame-global panel: system stats + clock + battery, rendered ONCE at the top
;; of the (full-screen, under EWM) frame — the actual bar.
(when (fboundp 'emanix/tab-bar-status)
  ;; Left: EWM slot list (emanix/ewm-tab-bar-slots, no-op off EWM).
  ;; Right: system stats + clock + battery.
  (setq tab-bar-format '(emanix/ewm-tab-bar-slots
                         tab-bar-format-align-right
                         emanix/tab-bar-status))
  (setq tab-bar-show t)   ; always show the panel, even with a single/zero tab
  (tab-bar-mode 1))

;; Orientation buffer, shown once per machine. `nil :no-error' like its
;; neighbours: a fault here must not cost the desktop.
(require 'emanix-welcome nil :no-error)
(when (fboundp 'emanix-welcome-maybe-show)
  (add-hook 'emacs-startup-hook #'emanix-welcome-maybe-show))
(when (fboundp 'emanix-welcome)
  (global-set-key (kbd "C-c ?") #'emanix-welcome))

;; EWM-only session glue (swayidle/swaylock + touchpad) — no-op elsewhere.
;; EWM is loaded via `emacs --eval (require 'ewm)' which runs AFTER this init
;; file, so `(featurep 'ewm)' is still nil here: a plain `when' guard skips
;; the require and input/session glue never loads (symptom: tap-to-click and
;; swayidle silently absent, (fboundp 'emanix/ewm-start-swayidle) => nil).
;; Defer to the moment the ewm feature actually arrives; on non-EWM hosts it
;; never loads, so this stays a no-op there.
(with-eval-after-load 'ewm
  (require 'emanix-ewm nil :no-error)
  ;; Restart the compositor session. Global rather than in `ewm-mode-map': it
  ;; only needs to fire while emacs has focus, and it is deliberately a C-c
  ;; chord so a stray super key cannot end the session. Bound inside this
  ;; block so non-EWM hosts never get a key that would kill an
  ;; emacs which is not a compositor.
  (global-set-key (kbd "C-c R") #'emanix/ewm-restart)
  (when (boundp 'ewm-mode-map)
    ;; Slot keys (s-1..s-0 select a slot, creating it on demand; s-r, s-q, s-w
    ;; and s-<return> manage it), shared with fallback.el. See
    ;; `emanix/ewm-bind-slot-keys'.
    (when (fboundp 'emanix/ewm-bind-slot-keys)
      (emanix/ewm-bind-slot-keys ewm-mode-map))
    (when (fboundp 'ewm--send-intercept-keys)
      (ewm--send-intercept-keys))))

;; --- Consumer extension point ---
;; Personal elisp ships at ~/.config/emacs/personal.el (written by the
;; consuming flake's Home Manager config) and loads LAST, so it can override
;; anything above. Missing file = no-op; an error is logged, never fatal — a
;; signal here must not trip init.el's fallback (total desktop loss).
(condition-case err
    (load (locate-user-emacs-file "personal.el") :no-error :nomessage)
  (error (message "emanix: personal.el failed (%S)" err)))
