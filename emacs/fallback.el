;;; fallback.el --- minimum viable desktop -*- lexical-binding: t; -*-

;; Loaded by init.el only when config.el failed. Nothing here may fail: no
;; package requires, and every form is guarded so one fault leaves the rest.

(defmacro emanix/fallback--try (&rest body)
  "Run BODY and log an error instead of signalling it, even under `debug-on-error'."
  `(condition-case err (progn ,@body)
     (error (message "fallback: %S" err))))

;; lisp/ sits beside init.el's true location, as this file does.
(add-to-list 'load-path
             (expand-file-name "lisp" (or (bound-and-true-p emanix/init-dir)
                                          user-emacs-directory)))

;; config.el loads custom.el last, so a config.el that failed never read it. A
;; Customize save from this session would then write the file without the
;; values it held. `custom-file' is unset when config.el failed before line 16.
(emanix/fallback--try
  (setq custom-file (locate-user-emacs-file "custom.el"))
  (load custom-file :no-error))

;; catppuccin's autoloads file puts the theme on `custom-theme-load-path'.
(emanix/fallback--try
  (when (require 'emanix-autoloads nil :no-error) (emanix-autoloads-load)))

(dolist (feature '(emanix-ewm-slots emanix-modeline emanix-launcher emanix-theme))
  (emanix/fallback--try
    (require feature nil :no-error)))

(emanix/fallback--try
  (when (fboundp 'emanix/theme-init) (emanix/theme-init)))

(emanix/fallback--try
  (when (fboundp 'emanix/modeline-mode) (emanix/modeline-mode 1)))

(emanix/fallback--try
  (when (fboundp 'emanix/launch-app)
    (global-set-key (kbd "C-c o") #'emanix/launch-app)))

(defun emanix/fallback-tab-bar-item ()
  "Tab-bar item announcing that `config.el' failed to load."
  `((fallback menu-item
              ,(propertize " ⚠ CONFIG FAILED — see emanix/init-error "
                           'face 'error)
              ignore)))

(emanix/fallback--try
  (setq tab-bar-format
        (append '(emanix/fallback-tab-bar-item)
                (and (fboundp 'emanix/ewm-tab-bar-slots)
                     '(emanix/ewm-tab-bar-slots))
                '(tab-bar-format-align-right)
                (and (fboundp 'emanix/tab-bar-status)
                     '(emanix/tab-bar-status))))
  (tab-bar-mode 1))

;; EWM's own keymap already provides s-d and s-<arrows>.
(emanix/fallback--try
  (with-eval-after-load 'ewm
    (when (and (boundp 'ewm-mode-map)
               (fboundp 'emanix/ewm-bind-slot-keys))
      (emanix/ewm-bind-slot-keys ewm-mode-map))))

;; tests/init-guard.sh asserts (featurep 'fallback).
(provide 'fallback)
;;; fallback.el ends here
