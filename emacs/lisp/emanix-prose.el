;;; emanix-prose.el --- render org as prose -*- lexical-binding: t; -*-

;; Org buffers read as a document: proportional body font, scaled headings, a
;; centered column, org-modern, org-appear and curly quotes.
;;
;; Everything is buffer-local (`face-remap-add-relative', `setq-local'), and
;; every optional package is soft-required.

(require 'face-remap)
(require 'org nil :no-error)

(declare-function visual-fill-column-mode "visual-fill-column" (&optional arg))
(declare-function org-modern-mode "org-modern" (&optional arg))
(declare-function org-appear-mode "org-appear" (&optional arg))
(defvar electric-quote-inhibit-functions)

(defvar emanix-prose-body-font "IBM Plex Serif"
  "Proportional family used for body text.")

(defvar emanix-prose-heading-font "IBM Plex Sans"
  "Family used for headings.")

(defvar emanix-prose-mono-font "IBM Plex Mono"
  "Monospace family for code, tables and blocks.")

(defvar emanix-prose-width 90
  "Width in characters of the centered reading column.")

(defvar emanix-prose-left-margin 4
  "Left margin width in characters.")

(defvar emanix-prose-heading-scales '(1.6 1.4 1.25 1.15 1.05 1.0)
  "Height multipliers for heading levels 1-6.")

(defvar-local emanix-prose--cookies nil
  "Face-remap cookies added by `emanix-prose-mode' in this buffer.")

(defvar-local emanix-prose--line-numbers-prior nil
  "Whether line numbers were on before this mode: `on', `off', or nil if unset.
Recorded on the first enable only, because a repeat enable sees them off.")

(defun emanix-prose--heading-remaps ()
  "Return heading remaps for org-level-{1..6}."
  (let ((n 0))
    (mapcar (lambda (scale)
              (setq n (1+ n))
              (cons (intern (format "org-level-%d" n))
                    (list :family emanix-prose-heading-font
                          :weight 'semibold
                          :height scale)))
            emanix-prose-heading-scales)))

(defun emanix-prose--mono (faces)
  "Return remaps forcing FACES to `emanix-prose-mono-font'."
  (mapcar (lambda (f) (cons f (list :family emanix-prose-mono-font))) faces))

(defun emanix-prose--face-remaps ()
  "Return the alist of (FACE . PLIST) remaps for the current buffer."
  (append
   (emanix-prose--heading-remaps)
   (emanix-prose--mono '(org-code org-verbatim org-table org-meta-line
                        org-formula org-checkbox org-block
                        org-block-begin-line org-block-end-line))))

(defun emanix-prose--apply-faces ()
  "Apply the remap table for this buffer, recording the cookies."
  (setq emanix-prose--cookies
        (append
         (list (face-remap-add-relative 'variable-pitch
                                        :family emanix-prose-body-font))
         (mapcar (lambda (entry)
                   (apply #'face-remap-add-relative (car entry) (cdr entry)))
                 (emanix-prose--face-remaps))))
  (variable-pitch-mode 1))

(defun emanix-prose--unapply-faces ()
  "Remove every face remap this mode added."
  (variable-pitch-mode -1)
  (mapc #'face-remap-remove-relative emanix-prose--cookies)
  (setq emanix-prose--cookies nil))

;;;; Reading column, left margin

(defun emanix-prose--setup-column ()
  "Turn on visual wrapping in a centered reading column with a left margin."
  (let ((indent-str (propertize (make-string emanix-prose-left-margin ?\s)
                                'face 'default)))
    (setq-local line-prefix indent-str)
    (setq-local wrap-prefix indent-str))
  (visual-line-mode 1)
  (when (require 'visual-fill-column nil :no-error)
    (setq-local visual-fill-column-width emanix-prose-width)
    (setq-local visual-fill-column-center-text t)
    (visual-fill-column-mode 1)))

(defun emanix-prose--teardown-column ()
  "Undo `emanix-prose--setup-column'."
  (kill-local-variable 'line-prefix)
  (kill-local-variable 'wrap-prefix)
  (when (fboundp 'visual-fill-column-mode)
    (visual-fill-column-mode -1))
  (kill-local-variable 'visual-fill-column-width)
  (kill-local-variable 'visual-fill-column-center-text)
  (visual-line-mode -1))

;;;; Curly quotes
;;
;; The element list and the inhibit function come from org-prose
;; (https://github.com/thndrbrrr/org-prose, GPL-3.0-or-later, Copyright (C)
;; 2026 thndrbrrr).
;;
;; ponytail: quotes cannot be switched off for one prose buffer, and a global
;; `electric-quote-mode' is not preserved. Add an option if a document needs it.

(defconst emanix-prose--straight-quote-types
  '(src-block example-block export-block fixed-width keyword babel-call
    property-drawer node-property latex-environment
    inline-src-block inline-babel-call code verbatim latex-fragment)
  "Org elements and objects in which typed quotes stay straight.")

(defun emanix-prose--inhibit-electric-quote ()
  "Return non-nil if the quote just typed is in code, not prose."
  (save-excursion
    (backward-char)
    (let ((context (ignore-errors (org-element-context))))
      (and context
           (org-element-lineage context emanix-prose--straight-quote-types t)
           t))))

(defun emanix-prose--set-up-quotes ()
  "Curl quotes typed in this buffer, except in code."
  (setq-local electric-quote-context-sensitive t
              electric-quote-replace-double t)
  (add-hook 'electric-quote-inhibit-functions
            #'emanix-prose--inhibit-electric-quote nil t)
  (electric-quote-local-mode 1))

(defun emanix-prose--tear-down-quotes ()
  "Undo `emanix-prose--set-up-quotes'."
  (kill-local-variable 'electric-quote-context-sensitive)
  (kill-local-variable 'electric-quote-replace-double)
  (remove-hook 'electric-quote-inhibit-functions
               #'emanix-prose--inhibit-electric-quote t)
  (electric-quote-local-mode -1))

;;;###autoload
(define-minor-mode emanix-prose-mode
  "Render the current org buffer as prose."
  :lighter " Prose"
  (if emanix-prose-mode
      (progn
        (emanix-prose--unapply-faces)   ; idempotent: re-enabling must not stack
        (emanix-prose--apply-faces)
        (setq-local line-spacing 0.25)
        (unless emanix-prose--line-numbers-prior
          (setq emanix-prose--line-numbers-prior
                (if (bound-and-true-p display-line-numbers-mode) 'on 'off)))
        (when (eq emanix-prose--line-numbers-prior 'on)
          (display-line-numbers-mode -1))
        (when (derived-mode-p 'org-mode)
          (setq-local org-hide-emphasis-markers t)
          (when (require 'org-modern nil :no-error) (org-modern-mode 1))
          (when (require 'org-appear nil :no-error) (org-appear-mode 1)))
        (emanix-prose--setup-column)
        (emanix-prose--set-up-quotes)
        (font-lock-flush)
        (font-lock-ensure))
    (emanix-prose--unapply-faces)
    (kill-local-variable 'line-spacing)
    (when (eq emanix-prose--line-numbers-prior 'on)
      (display-line-numbers-mode 1))
    (setq emanix-prose--line-numbers-prior nil)
    (when (derived-mode-p 'org-mode)
      (kill-local-variable 'org-hide-emphasis-markers)
      (when (fboundp 'org-modern-mode) (org-modern-mode -1))
      (when (fboundp 'org-appear-mode) (org-appear-mode -1)))
    (emanix-prose--teardown-column)
    (emanix-prose--tear-down-quotes)
    (font-lock-flush)
    (font-lock-ensure)))

(provide 'emanix-prose)
;;; emanix-prose.el ends here