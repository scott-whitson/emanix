;;; emanix-welcome.el --- First-run orientation buffer -*- lexical-binding: t; -*-

;; Shown once after an install; the manual is at emanix.net. It runs at
;; startup, so it requires no package.

(require 'xdg)

(defcustom emanix-welcome-repo-candidates
  (list (getenv "EMANIX_DOTFILES")
        (expand-file-name "flake" (or (getenv "HOME") "~"))
        "/etc/nixos")
  "Directories to search, in order, for this machine's config repo.
Nil entries are ignored."
  :type '(repeat (choice string (const nil)))
  :group 'emanix)

(defun emanix-welcome--dismissed-file ()
  "Return the path of the dismissal marker."
  (expand-file-name "emanix/welcome-dismissed" (xdg-state-home)))

(defun emanix-welcome--config-repo (&optional candidates)
  "Return the first directory in CANDIDATES that is a config repo, or nil.
A config repo holds both a `flake.nix' and a `.git': an installer writes
/etc/nixos/flake.nix before the user owns a repo.  CANDIDATES defaults to
`emanix-welcome-repo-candidates'."
  (seq-find (lambda (dir)
              (and dir
                   (file-directory-p dir)
                   (file-exists-p (expand-file-name "flake.nix" dir))
                   (file-directory-p (expand-file-name ".git" dir))))
            (delq nil (or candidates emanix-welcome-repo-candidates))))

(defvar-keymap emanix-welcome-mode-map
  :doc "Keymap for `emanix-welcome-mode'."
  "q" #'quit-window
  "n" #'emanix-welcome-never-again
  "i" #'emanix-welcome-init
  "g" #'emanix-guides)

(define-derived-mode emanix-welcome-mode special-mode "Emanix-Welcome"
  "Major mode for the emanix orientation buffer.")

(defun emanix-welcome-never-again ()
  "Dismiss the welcome buffer permanently."
  (interactive)
  (let ((f (emanix-welcome--dismissed-file)))
    (make-directory (file-name-directory f) t)
    (write-region "" nil f nil 'quiet))
  (message "emanix: welcome dismissed. Reopen it any time with M-x emanix-welcome")
  (quit-window))

(defun emanix-welcome-init ()
  "Run `emanix-init' in a terminal-ish buffer to create a config repo."
  (interactive)
  (if (emanix-welcome--config-repo)
      (message "emanix: this machine already has a config repo")
    (if (executable-find "emanix-init")
        (async-shell-command "emanix-init" "*emanix-init*")
      (message "emanix: emanix-init is not on PATH"))))

(declare-function emanix/terminal-backend "emanix-terminal")

(defun emanix-welcome--terminal-name ()
  "Name what `C-c t' opens on this build: ghostel, eat or ansi-term."
  (if (fboundp 'emanix/terminal-backend)
      (symbol-name (emanix/terminal-backend))
    "terminal"))

(defun emanix-welcome ()
  "Show the emanix orientation buffer."
  (interactive)
  (let ((repo (emanix-welcome--config-repo))
        (buf (get-buffer-create "*emanix-welcome*")))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        ;; The super keys exist only where Emacs is the compositor.
        (if (featurep 'ewm)
            (progn
              (insert "Emanix — Emacs is the desktop.\n\n")
              (insert "  s-<return>   terminal\n")
              (insert (format "  s-1 … s-9    frame slots       C-c t   %s\n"
                              (emanix-welcome--terminal-name)))
              (insert "  s-d          app launcher      C-x g   magit\n")
              (insert "  s-arrows     move focus        C-c z   prose mode\n")
              (insert "                                 C-c v   toggle dark / light\n\n"))
          (insert "Emanix\n\n")
          (insert (format "  C-c o   app launcher      C-c t   %s\n"
                          (emanix-welcome--terminal-name)))
          (insert "  C-x g   magit             C-c z   prose mode\n")
          (insert "  C-c v   toggle dark / light\n\n"))
        (if repo
            (insert (format "  Your config    %s\n" repo))
          (insert "  ⚠ This machine has no config repo yet.\n")
          (insert "    Press [i] to create one you can edit and keep.\n"))
        (insert "  Manual         https://emanix.net\n\n")
        (insert "  [g] where to learn — Emacs, Elisp, EWM, NixOS\n\n")
        (insert "  [q] close   [n] never show again")
        (insert (if repo "" "   [i] create a config repo"))
        (insert "\n"))
      (emanix-welcome-mode)
      (goto-char (point-min)))
    (pop-to-buffer buf)))

(defun emanix-welcome-maybe-show ()
  "Show the welcome buffer unless it has been dismissed."
  (unless (file-exists-p (emanix-welcome--dismissed-file))
    (emanix-welcome)))


;;;; Guides

;; List only info manuals this Emacs build installs; magit's is not.

(defconst emanix-guides--entries
  '(("Emacs manual"         info "(emacs)"
     "The editor itself, exhaustively")
    ("Emacs Lisp Intro"     info "(eintr)"
     "Start here to write your first Elisp")
    ("Elisp Reference"      info "(elisp)"
     "The language, for when the intro runs out")
    ("Org manual"           info "(org)"
     "Outlines, agenda, literate config")
    ("Emacs FAQ"            info "(efaq)"
     "Short answers to the common confusions")
    ("All info manuals"     info "(dir)"
     "The whole directory — the same as C-h i")
    ("Emanix"               url  "https://emanix.net"
     "This distribution: philosophy, options, keybindings, theming")
    ("EWM"                  url  "https://codeberg.org/ezemtsov/ewm"
     "The Wayland compositor Emacs runs as, upstream")
    ("NixOS manual"         url  "https://nixos.org/manual/nixos/stable/"
     "Configuring the system")
    ("Nixpkgs manual"       url  "https://nixos.org/manual/nixpkgs/stable/"
     "Packages, overlays, and how derivations are written")
    ("nix.dev"              url  "https://nix.dev/"
     "Learning Nix the language, from the beginning")
    ("Home Manager options" url  "https://nix-community.github.io/home-manager/options.xhtml"
     "Every option the per-user layer accepts"))
  "Learning resources: (LABEL KIND TARGET BLURB).
KIND is `info' for a manual in this Emacs, or `url' for the browser.")

(defun emanix-guides--open (entry)
  "Open ENTRY, an element of `emanix-guides--entries'."
  (pcase-let ((`(,_label ,kind ,target ,_blurb) entry))
    (pcase kind
      ('info (info target))
      ('url  (browse-url target)))))

(defun emanix-guides ()
  "Show every guide worth knowing about, each openable with RET."
  (interactive)
  (let ((buf (get-buffer-create "*emanix-guides*")))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "Where to learn\n\n")
        (insert "  RET or click opens.  TAB moves between entries.  q closes.\n\n")
        (dolist (e emanix-guides--entries)
          (pcase-let ((`(,label ,kind ,_target ,blurb) e))
            (insert "  ")
            (insert-text-button
             (format "%-22s" label)
             'action (lambda (_b) (emanix-guides--open e))
             'follow-link t
             'help-echo (format "Open %s" label))
            (insert (format " %s%s\n" (if (eq kind 'url) "↗ " "  ") blurb))))
        (insert "\n  C-h i reaches the info directory from anywhere.\n"))
      (special-mode)
      ;; `special-mode' has no TAB binding; the button map has.
      (use-local-map (make-composed-keymap button-buffer-map special-mode-map))
      (goto-char (point-min)))
    (pop-to-buffer buf)))

(provide 'emanix-welcome)
;;; emanix-welcome.el ends here
