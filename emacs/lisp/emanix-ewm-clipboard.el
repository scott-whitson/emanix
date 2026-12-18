;;; emanix-ewm-clipboard.el --- Host clipboard bridge for nested EWM -*- lexical-binding: t; -*-

;; When EWM runs on its nested backend, it is one window inside a host
;; compositor and serves its own Wayland socket to its clients.  EWM keeps the
;; clipboard on that socket only: a kill reaches EWM's selection, and EWM
;; installs `ignore' as the paste function.  The host compositor's clipboard
;; and everything bridged to it are never read or written, so copy and paste
;; between the EWM session and the host's other windows does nothing in
;; either direction.
;;
;; This bridge mirrors Emacs kills to the host with wl-copy and reads the host
;; with wl-paste on yank.  The host is the WAYLAND_DISPLAY Emacs was started
;; with, from `initial-environment'.  EWM's DRM backend starts from a tty with
;; no WAYLAND_DISPLAY, so there the bridge resolves no host and does nothing.
;;
;; ponytail: only Emacs is bridged.  A client of EWM's own socket that copies
;; reaches the kill ring through EWM's selection-changed event, and that event
;; does not reach the host.  The upgrade path is a selection bridge inside the
;; nested backend itself, which would cover every client.

(defconst emanix/ewm-clipboard--paste-timeout "1"
  "Seconds wl-paste may run before a yank gives up on the host.
Emacs is the compositor, so a paste that blocks on a wedged host freezes
every window in the session.  The timeout turns that into an empty paste.")

(defvar emanix/ewm-clipboard--last nil
  "The text most recently exchanged with the host clipboard.
A paste that returns it again is not new, so the paste function returns nil
and the kill ring does not grow a duplicate on every yank.")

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
Advice after `ewm--interprogram-cut-function', so EWM's own selection is
still set first.  wl-copy stays running to serve the selection, which is
why it is started asynchronously."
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
