;;; emanix-ewm-clipboard.el --- Host clipboard bridge for nested EWM -*- lexical-binding: t; -*-

;; Nested EWM keeps the clipboard on its own Wayland socket. This mirrors Emacs
;; kills to the host compositor with wl-copy and reads it with wl-paste.
;;
;; ponytail: only Emacs is bridged, not EWM's other clients. The upgrade path
;; is a selection bridge inside the nested backend.

(defconst emanix/ewm-clipboard--paste-timeout "1"
  "Seconds wl-paste may run; a wedged host would freeze the compositor.")

(defvar emanix/ewm-clipboard--last nil
  "The text most recently exchanged with the host clipboard.")

(defun emanix/ewm-clipboard--host ()
  "The host compositor's WAYLAND_DISPLAY, or nil when EWM is not nested."
  (let ((host (let ((process-environment initial-environment))
                (getenv "WAYLAND_DISPLAY"))))
    (and host
         (not (string-empty-p host))
         (not (equal host (getenv "WAYLAND_DISPLAY")))
         host)))

(defun emanix/ewm-clipboard--env (host)
  "`process-environment' with WAYLAND_DISPLAY pointing at HOST."
  (cons (concat "WAYLAND_DISPLAY=" host) process-environment))

(defun emanix/ewm-clipboard-cut (text)
  "Copy TEXT to the host clipboard, when EWM is nested.
wl-copy stays running to serve the selection, so it is asynchronous."
  (when-let* ((host (emanix/ewm-clipboard--host)))
    (setq emanix/ewm-clipboard--last text)
    (with-demoted-errors "emanix host clipboard: %S"
      (let* ((process-environment (emanix/ewm-clipboard--env host))
             (proc (make-process :name "emanix-clipboard-copy"
                                 :command '("wl-copy")
                                 :connection-type 'pipe
                                 :noquery t)))
        (process-send-string proc text)
        (process-send-eof proc)))))

(defun emanix/ewm-clipboard-paste ()
  "Return the host clipboard's text if it is new since the last exchange."
  (when-let* ((host (emanix/ewm-clipboard--host)))
    (with-temp-buffer
      (let ((process-environment (emanix/ewm-clipboard--env host)))
        (when (eq 0 (call-process "timeout" nil t nil
                                  emanix/ewm-clipboard--paste-timeout
                                  "wl-paste" "--no-newline" "--type" "text"))
          (let ((text (buffer-string)))
            (unless (or (string-empty-p text)
                        (equal text emanix/ewm-clipboard--last)
                        (equal text (car kill-ring)))
              (setq emanix/ewm-clipboard--last text))))))))

(defun emanix/ewm-clipboard--enable (&rest _)
  "Install the bridge over EWM's clipboard functions."
  (advice-add 'ewm--interprogram-cut-function :after #'emanix/ewm-clipboard-cut)
  (add-function :override interprogram-paste-function
                #'emanix/ewm-clipboard-paste))

(defun emanix/ewm-clipboard--disable (&rest _)
  "Remove the bridge."
  (advice-remove 'ewm--interprogram-cut-function #'emanix/ewm-clipboard-cut)
  (remove-function interprogram-paste-function #'emanix/ewm-clipboard-paste))

(provide 'emanix-ewm-clipboard)

;;; emanix-ewm-clipboard.el ends here
