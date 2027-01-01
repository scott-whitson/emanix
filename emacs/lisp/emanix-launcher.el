;;; emanix-launcher.el --- XDG app launcher, EWM-s-d-style -*- lexical-binding: t; -*-

;; `completing-read' over XDG desktop entries: EWM's s-d on every machine.

(require 'xdg)

(defun emanix/launcher--entries ()
  "Alist of (NAME . EXEC) from XDG desktop files visible to this profile."
  (let (entries)
    (dolist (dir (list (expand-file-name "~/.local/share/applications")
                       (concat "/etc/profiles/per-user/" (user-login-name)
                               "/share/applications")
                       (expand-file-name "~/.nix-profile/share/applications")
                       "/run/current-system/sw/share/applications"))
      (when (file-directory-p dir)
        (dolist (f (directory-files dir t "\\.desktop\\'"))
          (when-let* ((entry (ignore-errors (xdg-desktop-read-file f)))
                      (name (gethash "Name" entry))
                      (exec (gethash "Exec" entry)))
            (unless (or (equal "true" (gethash "NoDisplay" entry))
                        (assoc name entries))
              (push (cons name exec) entries))))))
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
