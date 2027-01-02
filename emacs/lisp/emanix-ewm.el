;;; emanix-ewm.el --- EWM session glue -*- lexical-binding: t; -*-

;; Loaded from config.el's `with-eval-after-load 'ewm', so only where Emacs is
;; the compositor.

(require 'emanix-ewm-screenshot)

;; EWM installs its clipboard functions in `ewm--setup', after this file loads.
(require 'emanix-ewm-clipboard)
(advice-add 'ewm--setup :after #'emanix/ewm-clipboard--enable)
(advice-add 'ewm--teardown :after #'emanix/ewm-clipboard--disable)

(defvar emanix/ewm--swayidle nil
  "The swayidle process, if running.")

(defun emanix/ewm-start-swayidle ()
  "Start swayidle, which locks on suspend and on loginctl lock-session."
  (when (and (executable-find "swayidle")
             (not (process-live-p emanix/ewm--swayidle)))
    (with-demoted-errors "emanix swayidle: %S"
      (setq emanix/ewm--swayidle
            (make-process :name "swayidle"
                          :command '("swayidle" "-w"
                                     "before-sleep" "swaylock -f"
                                     "lock" "swaylock -f")
                          :noquery t)))))

(defun emanix/ewm-apply-touchpad ()
  "Enable tap-to-click and natural scroll; ignore a not-yet-ready touchpad."
  ;; `setopt' runs the compositor's input refresh, and a fresh list keeps the
  ;; setter from skipping an unchanged value.
  (with-demoted-errors "emanix touchpad: %S"
    (setopt ewm-input-config (list (list 'touchpad :tap t :natural-scroll t)))))

;; The compositor and its devices are not up when this loads: swayidle exits
;; when it cannot connect and the touchpad setter signals on an absent device.
;; So both run now and again on a retry ladder.
(dolist (fn '(emanix/ewm-start-swayidle emanix/ewm-apply-touchpad))
  (funcall fn)
  (dolist (secs '("2 sec" "4 sec" "6 sec" "10 sec" "15 sec"))
    (run-at-time secs nil fn)))

;; EWM advises process creation to inject XDG_ACTIVATION_TOKEN and logs a line
;; per token. A CLI poll has no window to focus, so it skips both.
(defvar emanix/ewm--no-token-process-prefixes
  '("emanix-modeline-" "emanix-clipboard-")
  "Process-name prefixes that must not get an XDG activation token.
A consumer adds its own pollers from personal.el with `add-to-list'.")

(defun emanix/ewm--spawn-name (spawn-args)
  "Process name for a `start-process'/`make-process' SPAWN-ARGS list, or nil."
  ;; `make-process' takes a plist and `start-process' takes the name first.
  (if (keywordp (car spawn-args))
      (plist-get spawn-args :name)
    (car spawn-args)))

(defun emanix/ewm--spawn-without-token-for-polls (orig &rest args)
  "Run ORIG, or spawn directly when ARGS name a process we poll ourselves."
  (let* ((spawn-fn (car args))
         (spawn-args (cdr args))
         (name (emanix/ewm--spawn-name spawn-args)))
    (if (and (stringp name)
             (seq-some (lambda (prefix) (string-prefix-p prefix name))
                       emanix/ewm--no-token-process-prefixes))
        (apply spawn-fn spawn-args)
      (apply orig args))))

;; Wrap the injector: EWM re-adds its own advice from `ewm-start-module'.
(advice-add 'ewm--inject-activation-token :around
            #'emanix/ewm--spawn-without-token-for-polls)

(defun emanix/ewm-restart ()
  "Save every file buffer, then exit with status 15 so the session relaunches.
Live processes end without a prompt, and unsaved non-file buffers are lost.
See docs/decisions/ewm-session-unit.md."
  (interactive)
  (when (yes-or-no-p "Restart EWM — save file buffers and end the session? ")
    (save-some-buffers t)
    ;; Neomacs loses the exit status, so the session script also takes this
    ;; marker as a restart request.
    (write-region "" nil (expand-file-name
                          "ewm-restart"
                          (or (getenv "XDG_RUNTIME_DIR")
                              (format "/run/user/%d" (user-uid))))
                  nil 'silent)
    ;; A hook error would abort the exit after the display is gone.
    (condition-case nil
        (kill-emacs 15)
      (error (let ((kill-emacs-hook nil))
               (kill-emacs 15))))))

(provide 'emanix-ewm)

;;; emanix-ewm.el ends here
