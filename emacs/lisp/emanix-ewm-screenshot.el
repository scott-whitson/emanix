;;; emanix-ewm-screenshot.el --- PrintScreen: region, then save or copy -*- lexical-binding: t; -*-

;; Capture is slurp (region) + grim (pixels) + wl-copy (clipboard).
;; See docs/decisions/ewm-screenshot.md.

;;; Code:

(require 'xdg)

(defcustom emanix/screenshot-directory
  (file-name-concat (or (xdg-user-dir "PICTURES") "~/Pictures") "screenshots")
  "Directory the PrintScreen command saves captures to."
  :type 'directory
  :group 'emanix)

(defun emanix/ewm--slurp-geometry ()
  "Run slurp; return the selected geometry string, or nil when cancelled."
  (with-temp-buffer
    (when (eq 0 (call-process "slurp" nil t nil))
      (let ((geometry (string-trim (buffer-string))))
        (unless (string-empty-p geometry) geometry)))))

(defun emanix/ewm--copy (file)
  "Put FILE on the Wayland clipboard as PNG, or signal when wl-copy fails."
  (unless (eq 0 (call-process "wl-copy" file nil nil "--type" "image/png"))
    (user-error "wl-copy failed")))

(defun emanix/ewm--save (file)
  "Move FILE into `emanix/screenshot-directory' and return the new path."
  (make-directory emanix/screenshot-directory t)
  (let ((final (expand-file-name (format-time-string "screenshot-%Y%m%d-%H%M%S.png")
                                 emanix/screenshot-directory)))
    (rename-file file final)
    (kill-new final)
    final))

(defun emanix/ewm--choose-action ()
  "Ask what to do with the capture; return the key chosen: ?s, ?c, ?b or ?q."
  (car (read-multiple-choice
        "Screenshot"
        '((?s "save" "Save it to disk")
          (?c "copy" "Copy it to the clipboard")
          (?b "both" "Save it and copy it")
          (?q "cancel" "Discard it")))))

;;;###autoload
(defun emanix/ewm-screenshot (&optional full)
  "Capture a region, then save it, copy it, or both.
With prefix argument FULL, capture the whole output instead of a region."
  (interactive "P")
  (let ((geometry (unless full (emanix/ewm--slurp-geometry))))
    (if (and (not full) (null geometry))
        (message "Screenshot cancelled")
      (let ((tmp (make-temp-file "emanix-screenshot-" nil ".png")))
        ;; `eq 0': call-process returns a string when the child dies from a
        ;; signal. The unwind form also covers C-g at the prompt.
        (unwind-protect
            (if (not (eq 0 (apply #'call-process "grim" nil nil nil
                                  (append (and geometry (list "-g" geometry))
                                          (list tmp)))))
                (user-error "grim failed")
              (let* ((action (emanix/ewm--choose-action))
                     (file (if (memq action '(?s ?b)) (emanix/ewm--save tmp) tmp)))
                (when (memq action '(?c ?b)) (emanix/ewm--copy file))
                (message (pcase action
                           (?s "Screenshot saved: %s")
                           (?c "Screenshot copied to the clipboard")
                           (?b "Screenshot saved and copied: %s")
                           (_ "Screenshot discarded"))
                         file)))
          (when (file-exists-p tmp) (delete-file tmp)))))))

(defun emanix/ewm-screenshot-full ()
  "Capture the whole output, then save it, copy it, or both."
  (interactive)
  (emanix/ewm-screenshot t))

(declare-function ewm-key "ewm-input")
(defvar ewm-mode-map)

;; :fullscreen makes EWM intercept the key over a fullscreen client too.
(with-eval-after-load 'ewm-input
  (when (boundp 'ewm-mode-map)
    (keymap-set ewm-mode-map "<print>" (ewm-key #'emanix/ewm-screenshot :fullscreen))
    (keymap-set ewm-mode-map "S-<print>"
                (ewm-key #'emanix/ewm-screenshot-full :fullscreen))))

(provide 'emanix-ewm-screenshot)
;;; emanix-ewm-screenshot.el ends here
