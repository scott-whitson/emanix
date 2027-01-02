;;; config.el --- the emanix Emacs configuration (deployed by home/emacs.nix) -*- lexical-binding: t; -*-
;; Packages are installed by Nix (emacs/packages.nix); this file configures them.

;; lisp/ sits beside init.el's true location, as config.el does.
(add-to-list 'load-path
             (expand-file-name "lisp" (or (bound-and-true-p emanix/init-dir)
                                          user-emacs-directory)))
;; package.el is off, so nothing else loads a Nix package's autoloads file.
(when (require 'emanix-autoloads nil :no-error)
  (emanix-autoloads-load))
;; File-local `eval: (emanix-prose-mode -1)' blocks run on every org-roam sync,
;; which can precede the require below; a void function there drops the note
;; from the database.
(autoload 'emanix-prose-mode "emanix-prose" "Render the current buffer as prose." t)
;; Loaded near the end of this file, so a saved Customize value wins.
(setq custom-file (locate-user-emacs-file "custom.el"))

;; --- Basics ---
(set-face-attribute 'default nil :family "IBM Plex Mono" :height 110)

;; Nerd Font icons sit in Private Use Areas that fontconfig fallback does not
;; reach. Applied per frame, because a daemon's fontset is realized at frame
;; creation. See docs/decisions/symbol-coverage.md.
(defun emanix/apply-symbol-fontset (&optional _frame)
  "Wire the Private Use Areas to Symbols Nerd Font Mono."
  (dolist (range '((#xE000 . #xF8FF)      ; PUA: Powerline, Devicons, Octicons
                   (#xF0000 . #xFFFFD)))  ; Supplementary PUA-A: Material Design
    (set-fontset-font t range "Symbols Nerd Font Mono" nil 'prepend)))

(emanix/apply-symbol-fontset)
;; The two hooks do not both fire on every build.
(add-hook 'after-make-frame-functions #'emanix/apply-symbol-fontset)
(add-hook 'server-after-make-frame-hook #'emanix/apply-symbol-fontset)
(setq make-backup-files nil
      auto-save-default nil
      create-lockfiles nil
      use-short-answers t
      ring-bell-function #'ignore)
(savehist-mode 1)
(recentf-mode 1)
;; inotify is flaky on NixOS, so poll.
(setopt auto-revert-use-notify nil
        auto-revert-interval 1
        auto-revert-verbose nil)
(global-auto-revert-mode 1)
(column-number-mode 1)

;;;; Window management
;; Resizing (Shift+arrows).
(keymap-global-set "S-<left>" #'shrink-window-horizontally)
(keymap-global-set "S-<right>" #'enlarge-window-horizontally)
(keymap-global-set "S-<down>" #'shrink-window)
(keymap-global-set "S-<up>"    #'enlarge-window)

;; org-mode shadows winner's own C-c <left>/<right>, so undo and redo live on
;; the C-c w map. Set before the mode is enabled.
(setq winner-dont-bind-my-keys t)
(winner-mode 1)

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
(keymap-global-set "C-c w" emanix/window-map)

;; ace-window overlays a letter on each window when there are three or more.
(setq aw-keys '(?a ?s ?d ?f ?g ?h ?j ?k ?l)
      aw-scope 'frame)
(keymap-global-set "C-x o" #'ace-window)
(keymap-set emanix/window-map "m" #'ace-swap-window)

;; On `emulation-mode-map-alists' because org-mode, diff-mode and gnus claim
;; M-h or M-k in their major-mode maps. Appended, so ghostel's char mode, which
;; forwards every key to the terminal, stays ahead of it.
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

(add-to-list 'emulation-mode-map-alists
             `((emanix/windmove-active . ,emanix/windmove-map))
             :append)

(add-hook 'prog-mode-hook #'display-line-numbers-mode)

;; --- Scratch buffer ---
;; Every banner line stays commented, because *scratch* is lisp-interaction-mode,
;; and every backslash is doubled. Regenerate with `nix run nixpkgs#figlet -- -f slant Emanix`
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
;; Every kill goes through `kill-buffer', so a modified file still offers to save.


(defvar emanix/buffer-protect-names '("*scratch*" "*Messages*")
  "Buffer names `emanix/kill-buffer-group' will never kill.")

(defun emanix/buffer-protected-p (buf)
  "Non-nil if BUF must survive a group kill.
Buffers whose name begins with a space are internal: killing ` *server*'
takes emacsclient down."
  (or (eq buf (current-buffer))
      (minibufferp buf)
      (string-prefix-p " " (buffer-name buf))
      (member (buffer-name buf) emanix/buffer-protect-names)))

(defun emanix/buffer-under-p (buf dir)
  "Non-nil if BUF visits a file under DIR.
For the predicates a consumer adds to `emanix/buffer-group-alist'."
  (when-let* ((f (buffer-file-name buf)))
    (string-prefix-p (expand-file-name dir) (file-truename f))))

(defvar emanix/buffer-group-alist
  (list
   (cons "agenda" (lambda (buf) (memq buf org-agenda-new-buffers)))
   (cons "org"    (lambda (buf) (with-current-buffer buf (derived-mode-p 'org-mode))))
   (cons "dired"  (lambda (buf) (with-current-buffer buf (derived-mode-p 'dired-mode))))
   (cons "files"  (lambda (buf) (buffer-file-name buf)))
   (cons "*"      (lambda (_buf) t)))
  "Alist of (NAME . PREDICATE) for `emanix/kill-buffer-group'.
PREDICATE is called with an unprotected buffer and returns non-nil to kill it.")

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
    ;; Drop dead references.
    (setq org-agenda-new-buffers (seq-filter #'buffer-live-p org-agenda-new-buffers))
    (message "Killed %d buffer%s in group %S" killed (if (= killed 1) "" "s") name)))

;; `C-c k' is meow-dispatch; `C-c K' is the super-kill.
(keymap-global-set "C-c K" #'emanix/kill-buffer-group)

;; --- Minibuffer completion: vertico + orderless + consult + marginalia + embark ---
(require 'vertico)
(require 'orderless)
(require 'marginalia)
(require 'corfu)
(vertico-mode 1)
(marginalia-mode 1)
(setq completion-styles '(orderless basic)
      completion-category-defaults nil
      completion-category-overrides '((file (styles partial-completion))))
(keymap-global-set "C-s" #'consult-line)
(keymap-global-set "C-x b" #'consult-buffer)
(keymap-global-set "M-g g" #'consult-goto-line)
(keymap-global-set "M-g i" #'consult-imenu)
(keymap-global-set "M-y" #'consult-yank-pop)
(keymap-global-set "C-c f" #'consult-ripgrep)
(keymap-global-set "C-c b" #'consult-bookmark)
(keymap-global-set "C-." #'embark-act)
(keymap-global-set "C-h B" #'embark-bindings)

;; --- In-buffer completion ---
;; `corfu-mode' reads `corfu-auto' when it turns on in a buffer.
(setopt corfu-auto t
        corfu-auto-delay 0.15)
(global-corfu-mode 1)

;; --- Meow: modal editing (qwerty layout, per meow README) ---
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

;; Terminal buffers start in INSERT: meow would otherwise map them to NORMAL
;; and capture the keys meant for the shell. In ghostel, `C-c C-q ESC' sends a
;; literal ESC past meow.
(dolist (mode '(ghostel-mode eat-mode term-mode))
  (add-to-list 'meow-mode-state-list (cons mode 'insert)))

;; eat has no such key, so ESC goes to the terminal program while eat is
;; forwarding keys.
(defun emanix/eat-send-escape ()
  "Send ESC to the program in this eat terminal."
  (interactive)
  (eat-self-input 1 ?\e))

(defun emanix/eat-pass-escape ()
  "Let ESC reach the terminal program in this eat buffer."
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map meow-insert-state-keymap)
    (keymap-set map "<escape>"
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
(setq dirvish-attributes '(file-time file-size)
      dirvish-time-format-string "%Y-%m-%d %H:%M")
(keymap-global-set "C-c d" #'dirvish)

;; --- Git ---
(keymap-global-set "C-x g" #'magit-status)

;; EDITOR is emacsclient, so a shell `git commit' can be the first use of
;; magit. magit adds its setup to `find-file-hook' during the hook's own run,
;; too late for this buffer, hence the explicit call.
(defun emanix/magit-load-for-commit ()
  "Load magit for a commit message file visited before magit has loaded."
  (when (and buffer-file-name
             (not (featurep 'magit))
             (string-match-p "/[A-Z_]*\\(?:MSG\\|_DESCRIPTION\\)\\'"
                             buffer-file-name)
             (require 'magit nil :no-error))
    (git-commit-setup-check-buffer)))
(add-hook 'find-file-hook #'emanix/magit-load-for-commit)

;; --- Code: navigation, LSP, formatting ---

;; Nix installs grammars in <emacs-packages-deps>/lib, which Emacs does not search.
(require 'treesit)
(dolist (dir load-path)
  (when (string-match "\\`\\(.*\\)/share/emacs/site-lisp\\(?:/\\|\\'\\)" dir)
    (let ((lib (expand-file-name "lib" (match-string 1 dir))))
      (when (file-directory-p lib)
        (add-to-list 'treesit-extra-load-path (file-name-as-directory lib))))))

;; Claim a file type only when its grammar loaded.
(when (treesit-language-available-p 'nix)
  (add-to-list 'auto-mode-alist '("\\.nix\\'" . nix-ts-mode)))
(when (treesit-language-available-p 'python)
  (add-to-list 'major-mode-remap-alist '(python-mode . python-ts-mode)))

;; The distribution installs no language server. A consumer adds one in
;; personal.el, with `eglot-ensure' on the hooks of the modes it serves.

;; Defaults sized for a daemon that runs for days.
(setq eglot-events-buffer-config '(:size 0 :format short)
      eglot-sync-connect 0
      eglot-autoshutdown t
      eglot-extend-to-xref t
      eglot-code-action-indications '(eldoc-hint))

;; nixpkgs-fmt is this repo's `nix fmt' formatter.
(require 'apheleia)
(setf (alist-get 'nixpkgs-fmt apheleia-formatters) '("nixpkgs-fmt"))
(setf (alist-get 'nix-ts-mode apheleia-mode-alist) 'nixpkgs-fmt)
(setf (alist-get 'python-ts-mode apheleia-mode-alist) '(ruff-isort ruff))
(apheleia-global-mode 1)

;; Diagnostics and refactoring, on C-c e.
(keymap-global-set "C-c e n" #'flymake-goto-next-error)
(keymap-global-set "C-c e p" #'flymake-goto-prev-error)
(keymap-global-set "C-c e l" #'consult-flymake)
(keymap-global-set "C-c e r" #'eglot-rename)
(keymap-global-set "C-c e a" #'eglot-code-actions)
(keymap-global-set "C-c e =" #'apheleia-format-buffer)

;; Show the project name in the mode line.
(setq project-mode-line t)

;; --- Org + org-roam ---
(require 'org)
(setq org-return-follows-link t)
(require 'org-id)
;; A consumer that moves the vault sets `org-directory' and
;; `org-roam-directory' in personal.el. The directory is made after that load.
(setq org-directory (expand-file-name "~/docs/org"))
(when (require 'org-roam nil :no-error)
  (setq org-roam-directory org-directory)
  ;; Syncthing's .stversions/ copies carry real :ID: properties. Added, because
  ;; the default entry is still wanted.
  (add-to-list 'org-roam-file-exclude-regexp "\\.stversions/")
  ;; agents/ holds a large machine-written org tree that is not notes; parsing
  ;; it in the startup sync outlasted systemd's start timeout.
  (add-to-list 'org-roam-file-exclude-regexp "\\(?:\\`\\|/\\)agents/")
  ;; Enabling the mode runs a full sync; hold it back and run it from an idle
  ;; timer or before the first node command.
  (cl-letf (((symbol-function 'org-roam-db-sync) #'ignore))
    (org-roam-db-autosync-mode 1))
  (keymap-global-set "C-c n f" #'org-roam-node-find)
  (keymap-global-set "C-c n i" #'org-roam-node-insert)
  (keymap-global-set "C-c n c" #'org-roam-capture)

  ;; org-roam has no file watcher, so a file made outside Emacs stays out of
  ;; the db. See docs/decisions/org-roam-db-freshness.md.
  (defvar emanix/org-roam-miss-cooldown 60
    "Seconds between miss-triggered `org-roam-db-sync' runs.")
  (defvar emanix/org-roam--last-miss-sync 0
    "`float-time' of the last miss-triggered sync.")
  (defvar emanix/org-roam-idle-sync-timer nil
    "The repeating idle sweep.")
  (defvar emanix/org-roam-deferred-sync-timer nil
    "The pending start-of-session sync.")
  (defvar emanix/org-roam-startup-sync-pending nil
    "Non-nil until the start-of-session `org-roam-db-sync' has run.")

  (defun emanix/org-roam-sync-on-miss-a (id &optional markerp)
    "Resolve ID via the org-roam db, syncing once if the first try misses.
A failed sync is reported, and the caller falls through to org-id's slow path."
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
    "Sweep the org-roam db for changes made outside Emacs."
    (when (bound-and-true-p org-roam-db-autosync-mode)
      (setq emanix/org-roam-startup-sync-pending nil)
      (org-roam-db-sync)))

  (defun emanix/org-roam-startup-sync (&rest _)
    "Run the start-of-session `org-roam-db-sync' now if it is still pending.
Advice before the node commands, which read the db."
    (when emanix/org-roam-startup-sync-pending
      (setq emanix/org-roam-startup-sync-pending nil)
      (when (timerp emanix/org-roam-deferred-sync-timer)
        (cancel-timer emanix/org-roam-deferred-sync-timer))
      (condition-case err
          (org-roam-db-sync)
        (error (message "org-roam: start-of-session sync failed: %s"
                        (error-message-string err))))))

  (advice-add 'org-id-find :before-until #'emanix/org-roam-sync-on-miss-a)
  ;; Cancel-then-set, so re-evaluating this file does not stack timers.
  (when (timerp emanix/org-roam-idle-sync-timer)
    (cancel-timer emanix/org-roam-idle-sync-timer))
  (when (timerp emanix/org-roam-deferred-sync-timer)
    (cancel-timer emanix/org-roam-deferred-sync-timer))
  (setq emanix/org-roam-idle-sync-timer
        (run-with-idle-timer 1800 t #'emanix/org-roam-idle-sync))
  (setq emanix/org-roam-startup-sync-pending t)
  (dolist (command '(org-roam-node-find org-roam-node-insert org-roam-capture))
    (advice-add command :before #'emanix/org-roam-startup-sync))
  (setq emanix/org-roam-deferred-sync-timer
        (run-with-idle-timer 5 nil #'emanix/org-roam-idle-sync)))
(keymap-global-set "C-c a" #'org-agenda)

;; `q' and `Q' also release the org buffers the agenda opened, as `x' does.
(with-eval-after-load 'org-agenda
  (keymap-set org-agenda-mode-map "q" #'org-agenda-exit)
  (keymap-set org-agenda-mode-map "Q" #'org-agenda-exit))

;; Shell and Python blocks in notes. Execution still asks per block.
(org-babel-do-load-languages
 'org-babel-load-languages
 '((emacs-lisp . t)
   (shell . t)
   (python . t)))

;; --- Org agenda ---
;; org expands a directory in `org-agenda-files' non-recursively, so the list is
;; rebuilt recursively before each agenda build.
(defun emanix/org-agenda-file-list ()
  "Every .org file under `org-directory', recursively, skipping dot-directories."
  (directory-files-recursively
   (expand-file-name org-directory)
   "\\.org\\'" nil
   (lambda (dir)
     (not (string-prefix-p "." (file-name-nondirectory dir))))))

(defun emanix/org-refresh-agenda-files (&rest _)
  "Recompute `org-agenda-files' from the current state of the vault."
  (setq org-agenda-files (emanix/org-agenda-file-list)))

;; Other readers of `org-agenda-files' take the list as it stands, so a one-shot
;; fills it after load.
(defvar emanix/org-agenda-files-timer nil
  "The one-shot that first fills `org-agenda-files', tracked for re-loads.")
(advice-add 'org-agenda    :before #'emanix/org-refresh-agenda-files)
(advice-add 'org-todo-list :before #'emanix/org-refresh-agenda-files)
(when (timerp emanix/org-agenda-files-timer)
  (cancel-timer emanix/org-agenda-files-timer))
(setq emanix/org-agenda-files-timer
      (run-with-idle-timer 2 nil #'emanix/org-refresh-agenda-files))
(setq org-agenda-skip-deadline-if-done t)
(setq org-agenda-skip-scheduled-if-done t)     ; don't show done recurring items
;; Show SCHEDULED items as reminders on the day-of (not a deadline)
(setq org-agenda-scheduled-leaders '("" "(S%2d earlier)"))

;; --- Theme + custom surfaces ---
(dolist (feature '(emanix-theme emanix-modeline emanix-launcher emanix-prose emanix-terminal))
  (require feature nil :no-error))
;; Prose rendering for org. C-c z toggles it; C-c + / - / 0 scale the text.
(when (fboundp 'emanix-prose-mode)
  (add-hook 'org-mode-hook #'emanix-prose-mode)
  (keymap-global-set "C-c z" #'emanix-prose-mode)
  (keymap-global-set "C-c +" #'text-scale-adjust)
  (keymap-global-set "C-c -" #'text-scale-adjust)
  (keymap-global-set "C-c 0" #'text-scale-adjust))

;; trivialBuild generates no autoloads file for markdown-modern.
(autoload 'markdown-modern-mode "markdown-modern"
  "Major mode for Markdown, via tree-sitter." t)
(add-to-list 'auto-mode-alist '("\\.md\\'" . markdown-modern-mode))
;; App launcher: EWM's s-d on every machine.
(when (fboundp 'emanix/launch-app)
  (keymap-global-set "C-c o" #'emanix/launch-app))

;; Buffer terminal: ghostel where its library is found, else eat, else
;; `ansi-term'. C-u C-c t opens a new one. The search keeps the key on a
;; terminal if lisp/emanix-terminal.el failed to load.
(keymap-global-set "C-c t" (seq-find #'fboundp '(emanix/terminal ghostel ansi-term)))

;; eat's default leaves a dead buffer behind on exit.
(setopt eat-kill-buffer-on-exit t)

;; Several TUI symbols render wider than the character cell and shift the
;; line. A display table paints a cell-width glyph instead; buffer text is
;; unchanged.

(defvar emanix/terminal-glyph-substitutions
  '((?⏴ . ?◀) (?⏵ . ?▶) (?⏸ . ?‖) (?⏹ . ?■) (?⏺ . ?●)
    (?⎿ . ?└) (?✔ . ?✓) (?✘ . ?✗) (?◻ . ?□) (?◼ . ?■)
    ;; Strays outside the spinner ranges below.
    (?✢ . ?*) (?※ . ?*))
  "Alist of (WIDE-CHAR . CELL-WIDTH-CHAR) substitutions for terminal buffers.")

(defun emanix/terminal-fix-glyph-widths ()
  "Remap off-grid TUI symbols to cell-width glyphs in the current buffer."
  (let ((dt (make-display-table)))
    (pcase-dolist (`(,from . ,to) emanix/terminal-glyph-substitutions)
      (aset dt from (vector (make-glyph-code to))))
    ;; Spinner frames (dingbats, braille) differ in width, so each set collapses
    ;; to one mark.
    (dotimes (i (1+ (- #x273F #x2733)))
      (aset dt (+ #x2733 i) (vector (make-glyph-code ?*))))
    (dotimes (i (1+ (- #x28FF #x2800)))
      (aset dt (+ #x2800 i) (vector (make-glyph-code ?·))))
    (setq buffer-display-table dt)))

(add-hook 'ghostel-mode-hook #'emanix/terminal-fix-glyph-widths)
(add-hook 'eat-mode-hook #'emanix/terminal-fix-glyph-widths)

;; Neomacs's cursor colour cycle redraws the frame 24 times a second. Effects
;; take `setopt'; GNU Emacs lacks the variable.
(when (boundp 'neomacs-effect-cursor-color-cycle)
  (setopt neomacs-effect-cursor-color-cycle
          (plist-put (copy-sequence neomacs-effect-cursor-color-cycle)
                     :enabled nil)))

;; Only the selected window shows a cursor.
(setq-default cursor-in-non-selected-windows nil)

;; C-c v flips dark/light. Lowercase: checks/welcome-keys.nix does not extract
;; an uppercase key.
(when (fboundp 'emanix/theme-toggle)
  (keymap-global-set "C-c v" #'emanix/theme-toggle))
(when (fboundp 'emanix/theme-init)
  (emanix/theme-init))
(when (fboundp 'emanix/modeline-mode)
  (emanix/modeline-mode 1))

;; fallback.el requires the slot commands too.
(require 'emanix-ewm-slots nil :no-error)

;; The frame-global panel: EWM slots on the left, system status on the right.
(when (fboundp 'emanix/tab-bar-status)
  (setq tab-bar-format '(emanix/ewm-tab-bar-slots
                         tab-bar-format-align-right
                         emanix/tab-bar-status))
  (tab-bar-mode 1))

;; Orientation buffer, shown once per machine.
(require 'emanix-welcome nil :no-error)
(when (fboundp 'emanix-welcome-maybe-show)
  (add-hook 'emacs-startup-hook #'emanix-welcome-maybe-show))
(when (fboundp 'emanix-welcome)
  (keymap-global-set "C-c ?" #'emanix-welcome))

;; EWM loads from --eval after init, so its session glue waits for the feature.
(with-eval-after-load 'ewm
  (require 'emanix-ewm nil :no-error)
  ;; A C-c chord, so a stray super key cannot end the session.
  (keymap-global-set "C-c R" #'emanix/ewm-restart)
  (when (boundp 'ewm-mode-map)
    (when (fboundp 'emanix/ewm-bind-slot-keys)
      (emanix/ewm-bind-slot-keys ewm-mode-map))
    (when (fboundp 'ewm--send-intercept-keys)
      (ewm--send-intercept-keys))))

;; --- Consumer extension point ---
(load custom-file :no-error)
;; personal.el loads last and can override anything above. Its errors are
;; logged, so they do not trip init.el's fallback.
(condition-case err
    (load (locate-user-emacs-file "personal.el") :no-error :nomessage)
  (error (message "emanix: personal.el failed (%S)" err)))
(with-demoted-errors "emanix: org-directory: %S"
  (make-directory org-directory t))
