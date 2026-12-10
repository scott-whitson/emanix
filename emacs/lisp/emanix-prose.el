;;; emanix-prose.el --- render org as prose -*- lexical-binding: t; -*-

;; Opening a documentation file should look like reading a document, not like
;; editing source.  This mode gives org-mode buffers a proportional body font,
;; scaled headings, a centered reading column, org-modern boxes, org-appear
;; reveal and curly quotes as you type.
;;
;; Markdown rendering is handled by markdown-modern (a separate major mode),
;; not by this file.
;;
;; Everything is applied with `face-remap-add-relative' and `setq-local', so it
;; is confined to the buffer and removed exactly on disable.  Nothing here may
;; use `set-face-attribute': that is global, would leak into every other
;; buffer, and would fight emanix-theme.el.
;;
;; Every optional dependency is soft-required.  On an EWM host this Emacs is the
;; compositor; a missing package must cost the prose look and nothing else.

(require 'face-remap)
(require 'emanix-theme nil :no-error)
(require 'org nil :no-error)

(declare-function emanix/theme-palette-color "emanix-theme" (key))
(declare-function visual-fill-column-mode "visual-fill-column" (&optional arg))
(declare-function org-modern-mode "org-modern" (&optional arg))
(declare-function org-appear-mode "org-appear" (&optional arg))
(defvar electric-quote-inhibit-functions)

(defgroup emanix-prose nil
  "Render org buffers as prose."
  :group 'text)

(defcustom emanix-prose-body-font "IBM Plex Serif"
  "Proportional family used for body text."
  :type 'string :group 'emanix-prose)

(defcustom emanix-prose-heading-font "IBM Plex Sans"
  "Family used for headings."
  :type 'string :group 'emanix-prose)

(defcustom emanix-prose-mono-font "JetBrains Mono"
  "Monospace family for code, tables and blocks."
  :type 'string :group 'emanix-prose)

(defcustom emanix-prose-width 90
  "Width in characters of the centered reading column."
  :type 'integer :group 'emanix-prose)

(defcustom emanix-prose-left-margin 4
  "Left margin width in characters.
Creates whitespace on the left side of the buffer for better readability."
  :type 'integer :group 'emanix-prose)

(defcustom emanix-prose-heading-scales '(1.6 1.4 1.25 1.15 1.05 1.0)
  "Height multipliers for heading levels 1-6."
  :type '(repeat number) :group 'emanix-prose)

(defvar-local emanix-prose--cookies nil
  "Face-remap cookies added by `emanix-prose-mode' in this buffer.")

(defvar-local emanix-prose--line-numbers-prior nil
  "Whether `display-line-numbers-mode' was on before this mode turned it off.
`on', `off', or nil when nothing has been recorded yet.  Recorded only on
the first enable: the body of a minor mode re-runs on every
\(emanix-prose-mode 1) call, and by the second call line numbers are already
off — re-recording there would forget they had ever been on.")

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

(defun emanix-prose--code-background ()
  "Plist adding the theme's code-block background, or nil if unavailable."
  (when-let* ((bg (and (fboundp 'emanix/theme-palette-color)
                       (emanix/theme-palette-color "surface0"))))
    (list :background bg :extend t)))

(defun emanix-prose--face-remaps ()
  "Return the alist of (FACE . PLIST) remaps for the current buffer."
  (let ((bg (emanix-prose--code-background)))
    (append
     (emanix-prose--heading-remaps)
     (emanix-prose--mono '(org-code org-verbatim org-table org-meta-line
                          org-formula org-checkbox org-block-begin-line
                          org-block-end-line))
     (list (cons 'org-block
                 (append (list :family emanix-prose-mono-font) bg))))))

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

;; --- Reading column, left margin ------------------------------------------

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

;; --- Curly quotes ----------------------------------------------------------
;;
;; Prose typed in this buffer gets curly quotes; code does not.  The mechanism
;; is Emacs's own `electric-quote-mode', enabled buffer-locally, plus one
;; inhibit function that keeps straight the quotes typed in code.
;;
;; The element list, the inhibit function and the shape of the set-up come from
;; org-prose (https://github.com/thndrbrrr/org-prose, GPL-3.0-or-later,
;; Copyright (C) 2026 thndrbrrr), rewritten for this file: the values a caller
;; had already set buffer-locally are restored rather than killed, and the
;; teardown leaves a global `electric-quote-mode' alone.
;;
;; ponytail: nothing here can be switched off for one prose buffer.  The
;; escape hatches are `electric-quote-local-mode' itself and turning the mode
;; off.  Add an option if a document ever needs one a file-local block cannot
;; express.

(defconst emanix-prose--straight-quote-types
  '(src-block example-block export-block fixed-width keyword babel-call
    property-drawer node-property latex-environment
    inline-src-block inline-babel-call code verbatim latex-fragment)
  "Org elements and objects in which typed quotes stay straight.")

(defconst emanix-prose--quote-options
  '(electric-quote-context-sensitive electric-quote-replace-double)
  "Options `emanix-prose-mode' sets in a buffer it curls quotes in.")

(defvar-local emanix-prose--quotes-set-up nil
  "Non-nil once `emanix-prose-mode' has set up curly quotes in this buffer.")

(defvar-local emanix-prose--quote-options-prior nil
  "Alist of (OPTION . VALUE) for quote options that were already buffer-local.
Recorded only on the first enable: the body of a minor mode re-runs on every
\(emanix-prose-mode 1) call, and by the second call the options hold our own
values — re-recording there would forget the caller's.")

(defvar-local emanix-prose--electric-quote-enabled nil
  "Non-nil if `emanix-prose-mode' turned on `electric-quote-local-mode'.")

(defun emanix-prose--inhibit-electric-quote ()
  "Return non-nil if the quote just typed is in code, not prose.
For `electric-quote-inhibit-functions'; see
`emanix-prose--straight-quote-types'."
  (save-excursion
    (backward-char)
    (let ((context (ignore-errors (org-element-context))))
      (and context
           (org-element-lineage context emanix-prose--straight-quote-types t)
           t))))

(defun emanix-prose--set-up-quotes ()
  "Curl quotes typed in this buffer, and only in this buffer.
A `\=' at the start of a word opens a quote, and a double quote is curled
too.  Quotes typed in code, keywords and drawers stay straight.  The
closing marker of an inline code or verbatim object does not exist yet
while it is typed, so a quote typed inside one curls until it is closed."
  (unless emanix-prose--quotes-set-up
    (setq emanix-prose--quote-options-prior
          (delq nil (mapcar (lambda (option)
                              (when (local-variable-p option)
                                (cons option (symbol-value option))))
                            emanix-prose--quote-options)))
    (setq emanix-prose--quotes-set-up t))
  (setq-local electric-quote-context-sensitive t
              electric-quote-replace-double t)
  (add-hook 'electric-quote-inhibit-functions
            #'emanix-prose--inhibit-electric-quote nil t)
  ;; The global mode, when it is on, already curls every buffer: it is not
  ;; ours to turn off again.
  (unless electric-quote-mode
    (electric-quote-local-mode 1)
    (setq emanix-prose--electric-quote-enabled t)))

(defun emanix-prose--tear-down-quotes ()
  "Undo `emanix-prose--set-up-quotes'."
  (when emanix-prose--quotes-set-up
    (dolist (option emanix-prose--quote-options)
      (if-let* ((prior (assq option emanix-prose--quote-options-prior)))
          (set (make-local-variable option) (cdr prior))
        (kill-local-variable option)))
    (remove-hook 'electric-quote-inhibit-functions
                 #'emanix-prose--inhibit-electric-quote t)
    (when emanix-prose--electric-quote-enabled
      ;; If the global mode came on while this buffer was set up, it is the
      ;; caller's mode now: turning the local one off would write a
      ;; buffer-local nil and opt this buffer out of it.
      (if (default-value 'electric-quote-mode)
          (kill-local-variable 'electric-quote-mode)
        (electric-quote-local-mode -1))
      (setq emanix-prose--electric-quote-enabled nil))
    (setq emanix-prose--quotes-set-up nil
          emanix-prose--quote-options-prior nil)))

;;;###autoload
(define-minor-mode emanix-prose-mode
  "Render the current org buffer as prose.
Curly quotes are typed in prose text and straight ones in code.  The
buffer-local electric quote mode is not toggled when the global
`electric-quote-mode' is already on."
  :lighter " Prose"
  :group 'emanix-prose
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

;;;###autoload
(defun emanix-prose-toggle ()
  "Toggle `emanix-prose-mode' in the current buffer."
  (interactive)
  (emanix-prose-mode (if emanix-prose-mode -1 1)))

;; --- Magnification ---------------------------------------------------------
;;
;; The reading column is fixed and the heading scales are fixed, so a reader
;; who needs larger type had no way to enlarge the document.  These wrap
;; Emacs's own text scaling, which remaps the default face in the buffer:
;; every face built on it (body, headings, code, drawn tables) grows together,
;; and the setting is per buffer, so no other document changes.

;;;###autoload
(defun emanix-prose-increase-magnification (&optional n)
  "Enlarge the current document N steps (default 1, or the prefix argument)."
  (interactive "p")
  (text-scale-increase (or n 1)))

;;;###autoload
(defun emanix-prose-decrease-magnification (&optional n)
  "Shrink the current document N steps (default 1, or the prefix argument)."
  (interactive "p")
  (text-scale-decrease (or n 1)))

;;;###autoload
(defun emanix-prose-reset-magnification ()
  "Return the current document to its default size."
  (interactive)
  (text-scale-set 0))

(provide 'emanix-prose)
;;; emanix-prose.el ends here