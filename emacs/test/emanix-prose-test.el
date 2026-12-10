;;; emanix-prose-test.el --- ERT tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'org)
(require 'emanix-prose)

;; `emanix/theme-palette-color' is tested against fixture colors.toml files in
;; emanix-theme-test.el: this check sets no EMANIX_THEMES_DIR, so a call here
;; could only ever see a missing theme tree.

(ert-deftest emanix-prose-remaps-cover-org-faces ()
  "Every org face the design names is in the remap table."
  (with-temp-buffer
    (org-mode)
    (let ((faces (mapcar #'car (emanix-prose--face-remaps))))
      (dolist (f '(org-level-1 org-level-2 org-level-3 org-level-4
                   org-level-5 org-level-6 org-block org-block-begin-line
                   org-block-end-line org-code org-verbatim org-table
                   org-meta-line org-formula org-checkbox))
        (should (memq f faces))))))

(ert-deftest emanix-prose-org-tables-stay-monospace ()
  "org-table is remapped to the mono family."
  (with-temp-buffer
    (org-mode)
    (should (equal (plist-get (alist-get 'org-table (emanix-prose--face-remaps))
                              :family)
                   emanix-prose-mono-font))))

(ert-deftest emanix-prose-body-text-uses-the-body-font ()
  "Body text, which inherits `variable-pitch', is remapped to the body font.
The distro's design is a serif body with sans headings; these two
assertions are what fail if the pair is swapped or made one typeface."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (should (equal (plist-get (car (alist-get 'variable-pitch face-remapping-alist))
                              :family)
                   emanix-prose-body-font))
    (should (equal emanix-prose-body-font "IBM Plex Serif"))
    (should (equal emanix-prose-heading-font "IBM Plex Sans"))))

(ert-deftest emanix-prose-headings-use-the-heading-font-and-descend ()
  "Headings use the heading font at strictly decreasing scale."
  (with-temp-buffer
    (org-mode)
    (let* ((remaps (emanix-prose--face-remaps))
           (scales (mapcar (lambda (n)
                             (plist-get
                              (alist-get (intern (format "org-level-%d" n))
                                         remaps)
                              :height))
                           '(1 2 3 4 5 6))))
      (should (equal (plist-get (alist-get 'org-level-1 remaps) :family)
                     emanix-prose-heading-font))
      (should (equal scales (sort (copy-sequence scales) #'>)))
      (should (> (car scales) 1.0)))))

(ert-deftest emanix-prose-enabling-adds-cookies-disabling-removes-them ()
  "The mode leaves no face-remap state behind when switched off."
  (with-temp-buffer
    (org-mode)
    (should (null emanix-prose--cookies))
    (emanix-prose-mode 1)
    (should (> (length emanix-prose--cookies) 0))
    (emanix-prose-mode -1)
    (should (null emanix-prose--cookies))))

(ert-deftest emanix-prose-toggling-is-idempotent ()
  "Enabling twice then disabling twice ends in a clean buffer."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (let ((n (length emanix-prose--cookies)))
      (emanix-prose-mode 1)
      (should (= n (length emanix-prose--cookies))))
    (emanix-prose-mode -1)
    (emanix-prose-mode -1)
    (should (null emanix-prose--cookies))))

(ert-deftest emanix-prose-restores-line-numbers-on-disable ()
  "Line numbers on before the mode are restored after it."
  (with-temp-buffer
    (org-mode)
    (display-line-numbers-mode 1)
    (emanix-prose-mode 1)
    (should (not (bound-and-true-p display-line-numbers-mode)))
    (emanix-prose-mode -1)
    (should (bound-and-true-p display-line-numbers-mode))))

(ert-deftest emanix-prose-leaves-line-numbers-off-if-they-were-off ()
  "A buffer without line numbers does not gain them from a round trip."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (emanix-prose-mode -1)
    (should (not (bound-and-true-p display-line-numbers-mode)))))

(ert-deftest emanix-prose-double-enable-does-not-forget-line-numbers ()
  "Enabling twice still restores line numbers on disable."
  (with-temp-buffer
    (org-mode)
    (display-line-numbers-mode 1)
    (emanix-prose-mode 1)
    (emanix-prose-mode 1)
    (emanix-prose-mode -1)
    (should (bound-and-true-p display-line-numbers-mode))))

(ert-deftest emanix-prose-sets-up-the-reading-column ()
  "Enabling the mode establishes the left margin, centered column and visual wrapping."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (should (bound-and-true-p visual-line-mode))
    (should (= visual-fill-column-width emanix-prose-width))
    (should visual-fill-column-center-text)
    (should (stringp line-prefix))
    (should (= (length line-prefix) emanix-prose-left-margin))))

(ert-deftest emanix-prose-org-hides-emphasis-markers ()
  "Enabling the mode in org hides emphasis markers and disabling restores."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (should org-hide-emphasis-markers)
    (emanix-prose-mode -1)
    (should (null (local-variable-p 'org-hide-emphasis-markers)))))

(ert-deftest emanix-prose-org-enables-org-modern-and-org-appear ()
  "The org branch actually turns on org-modern and org-appear.
Guarded by `skip-unless': both are soft-required by design, so on a host
without them the mode must still work and this test must not fail."
  (skip-unless (and (require 'org-modern nil :no-error)
                    (require 'org-appear nil :no-error)))
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (should (bound-and-true-p org-modern-mode))
    (should (bound-and-true-p org-appear-mode))))

(ert-deftest emanix-prose-org-disables-org-modern-and-org-appear ()
  "Disabling the mode turns both back off."
  (skip-unless (and (require 'org-modern nil :no-error)
                    (require 'org-appear nil :no-error)))
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (emanix-prose-mode -1)
    (should (not (bound-and-true-p org-modern-mode)))
    (should (not (bound-and-true-p org-appear-mode)))))

;; --- Curly quotes -----------------------------------------------------------

(ert-deftest emanix-prose-curls-quotes-buffer-locally ()
  "Enabling the mode turns on electric quotes here, and curls double quotes."
  (should-not (default-value 'electric-quote-mode))
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    ;; `electric-quote-local-mode' toggles `electric-quote-mode' in the
    ;; buffer, so that is the variable that records the state.
    (should electric-quote-mode)
    (should (local-variable-p 'electric-quote-mode))
    (should electric-quote-context-sensitive)
    (should electric-quote-replace-double)
    (should (memq #'emanix-prose--inhibit-electric-quote
                  electric-quote-inhibit-functions))))

(ert-deftest emanix-prose-leaves-a-global-electric-quote-mode-alone ()
  "A global `electric-quote-mode' is the caller's, not this mode's.
The buffer gets no local mode of its own, and disabling the prose mode
does not turn the global one off in it."
  (unwind-protect
      (progn
        (electric-quote-mode 1)
        (with-temp-buffer
          (org-mode)
          (emanix-prose-mode 1)
          (should-not (local-variable-p 'electric-quote-mode))
          ;; The buffer-local options and the inhibit hook are still ours.
          (should electric-quote-context-sensitive)
          (emanix-prose-mode -1)
          (should-not (local-variable-p 'electric-quote-mode))
          (should electric-quote-mode)))
    (electric-quote-mode -1)))

(ert-deftest emanix-prose-teardown-respects-a-global-mode-turned-on-later ()
  "Turning the global mode on mid-session must not leave a local opt-out.
The teardown cannot use `electric-quote-local-mode': its kill-local branch
needs the local value to equal the default, so it would write a
buffer-local nil and leave this buffer out of the global mode."
  (unwind-protect
      (with-temp-buffer
        (org-mode)
        (emanix-prose-mode 1)
        (should (local-variable-p 'electric-quote-mode))
        (electric-quote-mode 1)
        (emanix-prose-mode -1)
        (should-not (local-variable-p 'electric-quote-mode))
        (should electric-quote-mode))
    (electric-quote-mode -1)))

(ert-deftest emanix-prose-disabling-leaves-no-quote-state ()
  "A round trip takes every quote setting back out of the buffer."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (emanix-prose-mode -1)
    (should-not (local-variable-p 'electric-quote-mode))
    (should-not (local-variable-p 'electric-quote-context-sensitive))
    (should-not (local-variable-p 'electric-quote-replace-double))
    (should-not (local-variable-p 'electric-quote-inhibit-functions))))

(ert-deftest emanix-prose-quotes-stay-straight-in-code ()
  "Code keeps straight quotes; prose gets curly ones.
The inhibit function is called with point after the quote just typed."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (insert "#+begin_src elisp\n(message \"x\")\n#+end_src\n\nIt's prose, ~and code's~ here.\n")
    (let ((straight
           (lambda (marker)
             (goto-char (point-min))
             (search-forward marker)
             (emanix-prose--inhibit-electric-quote))))
      (should (funcall straight "(message \""))  ; in a source block
      (should (funcall straight "~and code'"))    ; in inline verbatim
      (should-not (funcall straight "It'")))))    ; in prose

(ert-deftest emanix-prose-quotes-restore-a-buffer-local-value ()
  "An option already buffer-local keeps its value across a round trip.
This is why the values are recorded on the first enable only."
  (with-temp-buffer
    (org-mode)
    (setq-local electric-quote-replace-double nil)
    (emanix-prose-mode 1)
    (should electric-quote-replace-double)
    (emanix-prose-mode -1)
    (should (local-variable-p 'electric-quote-replace-double))
    (should-not electric-quote-replace-double)))

(ert-deftest emanix-prose-quotes-double-enable-still-tidies-up ()
  "Enabling twice then disabling leaves no quote state behind.
The second enable re-runs the mode body, so it is what would record the
mode's own values as the caller's if the recording were unguarded."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (emanix-prose-mode 1)
    (emanix-prose-mode -1)
    (should-not (local-variable-p 'electric-quote-mode))
    (should-not (local-variable-p 'electric-quote-inhibit-functions))
    (should-not (local-variable-p 'electric-quote-context-sensitive))
    (should-not (local-variable-p 'electric-quote-replace-double))))

;; --- Magnification ----------------------------------------------------------

(ert-deftest emanix-prose-magnification-round-trip ()
  "Increase, decrease and reset move the buffer's text scale."
  (with-temp-buffer
    (text-mode)
    (emanix-prose-mode 1)
    (emanix-prose-increase-magnification)
    (should (> text-scale-mode-amount 0))
    (emanix-prose-increase-magnification 2)
    (should (= text-scale-mode-amount 3))
    (emanix-prose-decrease-magnification)
    (should (= text-scale-mode-amount 2))
    (emanix-prose-reset-magnification)
    (should (= text-scale-mode-amount 0))))

(ert-deftest emanix-prose-magnification-commands-show-a-document ()
  "The magnification commands are interactive, so the keys can call them."
  (should (commandp #'emanix-prose-increase-magnification))
  (should (commandp #'emanix-prose-decrease-magnification))
  (should (commandp #'emanix-prose-reset-magnification)))

(provide 'emanix-prose-test)
;;; emanix-prose-test.el ends here