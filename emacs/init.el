;;; init.el --- loader -*- lexical-binding: t; -*-

;; Every line here is unguarded, so keep this file to what a loader needs.
;; A read-time or load-time error in config.el is caught here, because a signal
;; in a loaded file propagates to its caller.

(defvar emanix/init-error nil
  "The error that aborted `config.el', or nil on a healthy boot.")

;; init.el can be a live symlink into the checkout while its siblings are not
;; deployed yet, so resolve them beside its true location.
(defvar emanix/init-dir
  (or (and load-file-name
           (ignore-errors
             (file-name-directory (file-truename load-file-name))))
      user-emacs-directory)
  "Directory to load `config.el' and `fallback.el' from.")

(condition-case err
    (load (expand-file-name "config.el" emanix/init-dir) nil :nomessage)
  (error
   (setq emanix/init-error err)
   (message "emanix/init: config.el FAILED (%S) — loading fallback.el" err)
   (load (expand-file-name "fallback.el" emanix/init-dir)
         :noerror :nomessage)))

;;; init.el ends here
