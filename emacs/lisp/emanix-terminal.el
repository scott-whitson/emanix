;;; emanix-terminal.el --- The buffer terminal this Emacs can run -*- lexical-binding: t; -*-

;; A build without native modules ships eat instead of ghostel, so the
;; backend is chosen by looking for the library.

(declare-function ansi-term "term")

(defun emanix/terminal-backend ()
  "Return the command `emanix/terminal' runs: `ghostel', `eat' or `ansi-term'."
  (cond ((locate-library "ghostel") 'ghostel)
        ((locate-library "eat") 'eat)
        (t 'ansi-term)))

(defun emanix/terminal ()
  "Open the buffer terminal this Emacs can run.
The prefix argument goes to ghostel or eat unchanged."
  (interactive)
  (let ((backend (emanix/terminal-backend)))
    (if (eq backend 'ansi-term)
        ;; `explicit-shell-file-name' is void until shell.el or term.el loads.
        (ansi-term (or (bound-and-true-p explicit-shell-file-name)
                       (getenv "SHELL") shell-file-name))
      (call-interactively backend))))

(provide 'emanix-terminal)
;;; emanix-terminal.el ends here
