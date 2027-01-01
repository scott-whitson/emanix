;;; emanix-autoloads.el --- load the elpa autoloads nothing else loads -*- lexical-binding: t; -*-

;; package.el is off (early-init.el), so nothing loads a Nix package's
;; <pkg>-autoloads.el: the library is requireable while its commands are void.

(defun emanix-autoloads-load (&optional paths)
  "Load every <pkg>-autoloads.el in the elpa directories of PATHS.
PATHS defaults to `load-path'.  Return the number of files loaded.  A consumer
calls this again after it adds directories; a repeat load changes nothing."
  (let ((loaded 0))
    (dolist (dir (delete-dups (copy-sequence (or paths load-path))))
      (when (and (stringp dir) (string-search "/site-lisp/elpa/" dir))
        (dolist (file (file-expand-wildcards
                       (expand-file-name "*-autoloads.el" dir)))
          (load file t t)
          (setq loaded (1+ loaded)))))
    loaded))

(provide 'emanix-autoloads)
;;; emanix-autoloads.el ends here
