;;; emanix-ewm-slots.el --- EWM slot navigation and the tab-bar slot list -*- lexical-binding: t; -*-

;; Required by both config.el and fallback.el. No (require 'ewm): EWM loads
;; from --eval after init, so its functions are resolved at call time.

(declare-function ewm--focused-frame "ewm")
(declare-function ewm--strip-frames "ewm")
(declare-function ewm-frame-new "ewm")
(declare-function ewm-workspace-rename "ewm")
(defvar ewm--module-mode)

(defun emanix/ewm-launch-firefox ()
  "Launch Firefox in the current EWM session."
  (interactive)
  (let ((firefox (or (executable-find "firefox")
                     (executable-find "firefox-esr"))))
    (unless firefox
      (user-error "firefox not found on PATH (tried firefox, then firefox-esr)"))
    (start-process-shell-command "firefox" nil firefox)))

;; Each frame carries its slot number in the `emanix/ewm-slot' frame
;; parameter, so selecting slot 3 never creates 1 and 2.

(defun emanix/ewm--adopt-slots (output)
  "Tag each untagged frame on OUTPUT with its strip position.
That is the number the tab bar shows for it."
  (let ((pos 0))
    (dolist (frame (ewm--strip-frames output))
      (setq pos (1+ pos))
      (unless (frame-parameter frame 'emanix/ewm-slot)
        (set-frame-parameter frame 'emanix/ewm-slot pos)))))

(defun emanix/ewm--slot-frame (slot output)
  "Return the frame keyed to SLOT on OUTPUT, or nil.
Searches `frame-list': a frame made this instant is not in the strip yet."
  (seq-find (lambda (f)
              (and (eql slot (frame-parameter f 'emanix/ewm-slot))
                   (equal output (frame-parameter f 'ewm-output))))
            (frame-list)))

(defun emanix/ewm--goto (target)
  "Focus TARGET and refresh the bar."
  (select-frame-set-input-focus target)
  (force-mode-line-update t))

(defun emanix/ewm-close-slot ()
  "Close the current EWM slot/frame."
  (interactive)
  (unless (bound-and-true-p ewm--module-mode)
    (user-error "EWM is not active"))
  (delete-frame (ewm--focused-frame))
  (force-mode-line-update t))

(defun emanix/ewm-select-slot (slot)
  "Focus the frame keyed to SLOT on the current output, creating it once."
  (interactive "nSlot: ")
  (unless (and (integerp slot) (>= slot 1))
    (user-error "Slot must be a positive integer"))
  (unless (bound-and-true-p ewm--module-mode)
    (user-error "EWM is not active"))
  (let* ((frame (ewm--focused-frame))
         (output (frame-parameter frame 'ewm-output)))
    (unless output
      (user-error "Current frame has no EWM output"))
    (emanix/ewm--adopt-slots output)
    (if-let* ((existing (emanix/ewm--slot-frame slot output)))
        (emanix/ewm--goto existing)
      (let ((new (ewm-frame-new)))
        (unless new
          (user-error "Slot %d creation failed" slot))
        (set-frame-parameter new 'emanix/ewm-slot slot)
        (force-mode-line-update t)))))

(defun emanix/ewm-rename-workspace (name)
  "Rename the current EWM slot to NAME; an empty NAME clears the label."
  (interactive "sWorkspace name: ")
  (unless (bound-and-true-p ewm--module-mode)
    (user-error "EWM is not active"))
  (let ((frame (ewm--focused-frame)))
    (ewm-workspace-rename name frame)
    (set-frame-parameter frame 'ewm-workspace-name
                         (unless (string-empty-p name) name))
    (force-mode-line-update t)))

(defun emanix/ewm-bind-slot-keys (map)
  "Bind the EWM slot keys on MAP (normally `ewm-mode-map').
s-1 .. s-9 and s-0 (slot 10) select a slot; s-r renames it; s-q closes it;
s-w launches Firefox; s-<return> opens Ghostty."
  (dotimes (i 10)
    (let ((slot (1+ i)))
      (define-key map (kbd (format "s-%d" (% slot 10)))
        (lambda ()
          (interactive)
          (emanix/ewm-select-slot slot)))))
  (define-key map (kbd "s-r") #'emanix/ewm-rename-workspace)
  (define-key map (kbd "s-q") #'emanix/ewm-close-slot)
  (define-key map (kbd "s-w") #'emanix/ewm-launch-firefox)
  (define-key map (kbd "s-<return>")
    (lambda ()
      (interactive)
      (start-process "ghostty" nil "ghostty"))))

(defun emanix/ewm--slot-label (frame)
  "Short display label for FRAME's slot: its workspace name, else frame name."
  (let ((n (or (frame-parameter frame 'ewm-workspace-name)
               (frame-parameter frame 'name)
               "")))
    (setq n (replace-regexp-in-string "\\`\\*ewm:[ \t]*" "" n))
    (setq n (replace-regexp-in-string "\\*\\'" "" n))
    (setq n (string-trim n))
    (if (string-empty-p n) "?"
      (truncate-string-to-width n 10 nil nil "…"))))

(defun emanix/ewm-tab-bar-slots ()
  "Tab-bar segment listing the focused output's EWM slots; nil off EWM."
  (when (fboundp 'ewm--focused-frame)
    (let* ((focused (ewm--focused-frame))
           (output (frame-parameter focused 'ewm-output))
           (frames (and output (ewm--strip-frames output)))
           (pos 0)
           pairs)
      ;; An untagged frame is numbered by its strip position.
      (dolist (f frames)
        (setq pos (1+ pos))
        (push (cons (or (frame-parameter f 'emanix/ewm-slot) pos) f) pairs))
      (setq pairs (sort (nreverse pairs) :key #'car))
      (mapcar
       (lambda (pair)
         (let* ((num (car pair))
                (f (cdr pair))
                (cur (eq f focused))
                (label (format " %d:%s " num (emanix/ewm--slot-label f)))
                (face (if cur 'tab-bar-tab 'tab-bar-tab-inactive)))
           (list (intern (format "ewm-slot-%d" num))
                 'menu-item
                 (propertize label 'face face)
                 (lambda () (interactive) (emanix/ewm--goto f)))))
       pairs))))

(provide 'emanix-ewm-slots)
;;; emanix-ewm-slots.el ends here
