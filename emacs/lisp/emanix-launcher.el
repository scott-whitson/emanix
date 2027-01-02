;;; emanix-launcher.el --- XDG app launcher, EWM-s-d-style -*- lexical-binding: t; -*-

;; `completing-read' over XDG desktop entries: EWM's s-d on every machine.

(require 'xdg)

(defun emanix/launcher--entries ()
  "Alist of (NAME . EXEC) from the desktop files on the XDG data path.
An entry that is hidden, or that needs a terminal, is left out: the launcher
starts a program with no terminal to run in."
  (let (entries)
    (dolist (data-dir (cons (xdg-data-home) (xdg-data-dirs)))
      (let ((dir (expand-file-name "applications" data-dir)))
        (when (file-directory-p dir)
          (dolist (f (directory-files dir t "\\.desktop\\'"))
            (when-let* ((entry (ignore-errors (xdg-desktop-read-file f)))
                        (name (gethash "Name" entry))
                        (exec (gethash "Exec" entry)))
              (unless (or (seq-some (lambda (key) (equal "true" (gethash key entry)))
                                    '("NoDisplay" "Hidden" "Terminal"))
                          (assoc name entries))
                (push (cons name exec) entries)))))))
    (nreverse entries)))

(defun emanix/launch-app (name &optional entries)
  "Launch the desktop application NAME.
ENTRIES is the `emanix/launcher--entries' alist, scanned when nil."
  (interactive
   (let ((entries (emanix/launcher--entries)))
     (list (completing-read "Launch: " (mapcar #'car entries) nil t)
           entries)))
  (let* ((exec (cdr (assoc name (or entries (emanix/launcher--entries)))))
         ;; Drop desktop-spec field codes (%u, %F, ...), because no files are passed.
         (cmd (string-trim (replace-regexp-in-string "%[a-zA-Z]" "" exec))))
    (start-process-shell-command name nil cmd)))

(provide 'emanix-launcher)
;;; emanix-launcher.el ends here
