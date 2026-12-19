;;; emanix-terminal.el --- The buffer terminal this Emacs can run -*- lexical-binding: t; -*-

;;; Commentary:
;; `C-c t' opens a terminal in a buffer.  Which one depends on the build:
;; ghostel needs a native module, and emacs/packages.nix drops it from an
;; Emacs that cannot build one, where it ships eat (pure elisp) instead.
;; `ansi-term' is built in, so the key opens something on every build.
;;
;; The choice is made by looking for the library, never by naming a build, so
;; this file and the welcome buffer cannot disagree with the package list.

;;; Code:

(declare-function ansi-term "term")

(defun emanix/terminal-backend ()
  "Return the command `emanix/terminal' runs: `ghostel', `eat' or `ansi-term'.
The first whose library is on `load-path' wins, in that order."
  (cond ((locate-library "ghostel") 'ghostel)
        ((locate-library "eat") 'eat)
        (t 'ansi-term)))

(defun emanix/terminal ()
  "Open the buffer terminal this Emacs can run.
The prefix argument goes to ghostel or eat unchanged: with either, `C-u'
opens a new terminal and a numeric prefix switches to that numbered one.
`ansi-term' takes no prefix and runs the user's shell."
  (interactive)
  (let ((backend (emanix/terminal-backend)))
    (if (eq backend 'ansi-term)
        ;; `explicit-shell-file-name' is void until shell.el or term.el loads.
        (ansi-term (or (bound-and-true-p explicit-shell-file-name)
                       (getenv "SHELL") shell-file-name))
      (call-interactively backend))))

(provide 'emanix-terminal)
;;; emanix-terminal.el ends here
