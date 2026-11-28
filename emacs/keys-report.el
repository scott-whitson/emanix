;;; keys-report.el --- Dump the running keymaps to an org cheat sheet  -*- lexical-binding: t; -*-

;; Developer tooling. `init.el' does not load this file and home/emacs.nix does
;; not install it; it is run by hand against the live daemon.
;;
;; Regenerate, with the daemon running:
;;
;;   emacsclient -e '(progn (load "~/projects/emanix/emacs/keys-report.el") (ek-generate))'
;;
;; `ek-generate' walks the live global map and meow's state maps, diffs the
;; global map against a vanilla `emacs -Q' subprocess, and writes an org file.
;; Major-mode and minor-mode maps are deliberately absent: they belong to the
;; buffer, and `C-h b' answers for them.

;;; Code:

(defvar ek-default-output (expand-file-name "~/dotfiles/EMACS-KEYS.org")
  "Where `ek-generate' writes when given no FILE.
This checkout keeps the artifact in the consuming flake, beside the
per-host docs it belongs with.")

(defvar ek-self (or load-file-name buffer-file-name)
  "Path to this file, so the stock subprocess can load the same code.")

(defvar ek-doc-width 96)

(defvar ek-ignored-events
  '(menu-bar tool-bar tab-bar mode-line header-line vertical-scroll-bar
    horizontal-scroll-bar left-fringe right-fringe left-margin right-margin
    mode-line-end-spaces)
  "Keymap prefixes that are chrome, never shortcuts.")

(defvar ek-ignored-commands '(undefined nil ignore)
  "Commands that say nothing about what a key does.")

(defun ek-noise-key-p (key)
  "Non-nil when KEY is a mouse, fringe or chrome sequence."
  (string-match-p
   "mouse\\|wheel\\|touchscreen\\|drag-\\|menu-bar\\|tool-bar\\|tab-bar\\|mode-line\\|fringe\\|margin\\|scroll-bar"
   key))

(defun ek-keymap-value (cmd)
  "The keymap CMD names, or nil."
  (cond ((keymapp cmd) cmd)
        ((not (symbolp cmd)) nil)
        ((get cmd 'keymap) (symbol-value cmd))
        ;; A plain `defvar' holding a keymap, e.g. meow's state maps.
        ((and (boundp cmd) (keymapp (symbol-value cmd))) (symbol-value cmd))
        ((and (fboundp cmd) (keymapp (symbol-function cmd)))
         (symbol-function cmd))))

(defun ek-keymap-p (cmd)
  (not (null (ek-keymap-value cmd))))

(defun ek-one-line (cmd)
  "First line of CMD's docstring, trimmed to the table's width."
  (let ((doc (and (symbolp cmd) (fboundp cmd)
                  (ignore-errors (documentation cmd)))))
    (when doc
      (setq doc (string-trim (car (split-string doc "\n" t))))
      (when (> (length doc) ek-doc-width)
        (setq doc (concat (substring doc 0 (1- ek-doc-width)) "…")))
      (replace-regexp-in-string "[|]" " " doc))))

(defun ek-collect (map &optional prefix seen)
  "Walk MAP, returning (KEY CMD DOC) rows.  PREFIX is the sequence so far."
  (let ((value (ek-keymap-value map))
        rows)
    (when (and value (not (memq value seen)))
      (setq seen (cons value seen))
      (map-keymap
       (lambda (event cmd)
         (let ((seq (vconcat (or prefix [])
                             (if (vectorp event) event (vector event)))))
           (unless (memq (if prefix (aref prefix 0) event) ek-ignored-events)
             (cond
              ((memq cmd ek-ignored-commands) nil)
              ((eq (car-safe cmd) 'menu-item) nil)
              ((ek-keymap-p cmd)
               (setq rows (nconc rows (ek-collect cmd seq seen))))
              (t
               (let ((key (key-description seq)))
                 (unless (ek-noise-key-p key)
                   (push (list key cmd (ek-one-line cmd)) rows))))))))
       value))
    (nreverse rows)))

(defun ek-stock-pass-to (file)
  "Write the current global map to FILE.  Run under `emacs -Q'."
  (with-temp-file file
    (prin1 (ek-collect (current-global-map)) (current-buffer))))

(defun ek-stock-rows ()
  "Vanilla Emacs's global map, from a `-Q' subprocess."
  (let* ((file (make-temp-file "emacs-keys-stock-" nil ".eld"))
         (status (call-process
                  (expand-file-name invocation-name invocation-directory)
                  ;; INFILE /dev/null: without it the subprocess inherits the
                  ;; daemon's stdin and its keystrokes arrive here as input.
                  "/dev/null" "*ek-stock*" nil
                  "-Q" "--batch" "-l" ek-self
                  "--eval" (format "(ek-stock-pass-to %S)" file))))
    (unless (eq status 0)
      (error "stock keymap dump failed: %s"
             (with-current-buffer "*ek-stock*" (buffer-string))))
    (prog1 (with-temp-buffer
             (insert-file-contents file)
             (goto-char (point-min))
             (read (current-buffer)))
      (delete-file file))))

(defun ek-changed-p (row stock)
  "Non-nil when ROW (KEY CMD DOC) is the user's rather than vanilla Emacs's."
  (let* ((key (nth 0 row))
         (cmd (nth 1 row))
         (old (assoc key stock)))
    (or (string-prefix-p "C-c" key)
        (string-match-p "remap" key)
        (null old)
        (not (eq (nth 1 old) cmd)))))

(defun ek-table (title rows)
  (if (null rows)
      (concat "** " title "\n\nNothing bound.\n\n")
    (concat "** " title "\n\n"
            "| Key | Command | Does |\n|-----+---------+------|\n"
            (mapconcat (lambda (r)
                         (format "| =%s= | =%s= | %s |"
                                 (nth 0 r) (nth 1 r) (or (nth 2 r) "")))
                       rows "\n")
            "\n\n")))

(defun ek-sorted (rows)
  (sort rows (lambda (a b) (string< (nth 0 a) (nth 0 b)))))

(defconst ek-preamble
  (concat
   "#+title: Emacs keybindings\n"
   "#+description: Generated from the running config. Do not edit.\n"
   "#+startup: overview\n\n"))

(defun ek-header ()
  (concat
   (format "Generated %s from the running Emacs %s, config loaded from\n=~/.config/emacs= (source: =~/projects/emanix/emacs=).\n\n"
           (format-time-string "%Y-%m-%d %H:%M") emacs-version)
   "* How to regenerate and how to look things up live\n\n"
   "Regenerate after changing a keybinding (the daemon must be running):\n\n"
   "#+begin_src sh\n"
   "emacsclient -e '(progn (load \"~/projects/emanix/emacs/keys-report.el\") (ek-generate))'\n"
   "#+end_src\n\n"
   "The tables below are a snapshot. The live answers, in order of blast radius:\n\n"
   "- =C-h B= (embark-bindings) - every binding active in the current buffer, filterable.\n"
   "- =<prefix> C-h= - one map only: =C-c C-h=, =C-c e C-h=, =C-x C-h=.\n"
   "- =C-h b= (describe-bindings) - everything, major mode included, into a Help buffer.\n"
   "- =C-h w= (where-is) - the inverse: command to key.\n"
   "- =M-x describe-personal-keybindings= is empty here: it tracks `bind-key', and this\n"
   "  config binds with `global-set-key' and `keymap-set' instead.\n\n"
   "* Global keymap\n\n"
   (format "Every =C-c= sequence, plus any other key whose command differs from\nvanilla Emacs %s. Stock keys that still do the stock thing are omitted.\n\n"
           emacs-version)))

(defun ek-meow-section ()
  (if (not (boundp 'meow-normal-state-keymap))
      ""
    (concat
     "* Meow (modal editing)\n\n"
     "Normal and motion states, plus everything the prefixes they hold expand to."
     " =SPC ?= (meow-cheatsheet) in motion state renders meow's own table.\n\n"
     (ek-table "Normal state" (ek-sorted (ek-collect 'meow-normal-state-keymap)))
     (ek-table "Motion state" (ek-sorted (ek-collect 'meow-motion-state-keymap)))
     (ek-table "Insert state" (ek-sorted (ek-collect 'meow-insert-state-keymap))))))

(defun ek-generate (&optional file)
  "Write the keybinding sheet to FILE, default `ek-default-output'."
  (interactive)
  (let* ((file (or file ek-default-output))
         (stock (ek-stock-rows))
         (global (ek-sorted
                  (seq-filter (lambda (r) (ek-changed-p r stock))
                              (ek-collect (current-global-map))))))
    (with-temp-file file
      (insert ek-preamble
              (ek-header)
              (ek-table "Your keys" global)
              (ek-meow-section)
              "* Not covered\n\n"
              "Major-mode and minor-mode maps: =C-h b= in the buffer you care about."
              " Remaps appear as =<remap> <command>=.\n"))
    (message "wrote %s" file)
    file))

(provide 'keys-report)
;;; keys-report.el ends here
