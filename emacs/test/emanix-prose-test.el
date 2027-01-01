;;; emanix-prose-test.el --- ERT tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'org)
(require 'emanix-prose)

(ert-deftest emanix-prose-uses-serif-body-sans-headings-and-mono-tables ()
  "Body text gets the body font, headings the heading font at descending scale."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (let* ((remaps (emanix-prose--face-remaps))
           (scales (mapcar (lambda (n)
                             (plist-get
                              (alist-get (intern (format "org-level-%d" n))
                                         remaps)
                              :height))
                           '(1 2 3 4 5 6))))
      (should (equal (plist-get (car (alist-get 'variable-pitch face-remapping-alist))
                                :family)
                     emanix-prose-body-font))
      (should (equal (plist-get (alist-get 'org-level-1 remaps) :family)
                     emanix-prose-heading-font))
      (should (equal (plist-get (alist-get 'org-table remaps) :family)
                     emanix-prose-mono-font))
      (should (equal scales (sort (copy-sequence scales) #'>)))
      (should (> (car scales) 1.0)))))

(ert-deftest emanix-prose-round-trip-leaves-a-clean-buffer ()
  "Enabling twice then disabling leaves no remap, column or quote state."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (let ((n (length emanix-prose--cookies)))
      (should (> n 0))
      (emanix-prose-mode 1)
      (should (= n (length emanix-prose--cookies))))
    (emanix-prose-mode -1)
    (should (null emanix-prose--cookies))
    (dolist (var '(org-hide-emphasis-markers line-prefix
                   electric-quote-mode electric-quote-context-sensitive
                   electric-quote-replace-double
                   electric-quote-inhibit-functions))
      (should-not (local-variable-p var)))))

(ert-deftest emanix-prose-restores-line-numbers-on-disable ()
  "Line numbers on before the mode come back after it, even after a repeat enable."
  (with-temp-buffer
    (org-mode)
    (display-line-numbers-mode 1)
    (emanix-prose-mode 1)
    (should (not (bound-and-true-p display-line-numbers-mode)))
    (emanix-prose-mode 1)
    (emanix-prose-mode -1)
    (should (bound-and-true-p display-line-numbers-mode))))

(ert-deftest emanix-prose-leaves-line-numbers-off-if-they-were-off ()
  "A buffer without line numbers does not gain them from a round trip."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (emanix-prose-mode -1)
    (should (not (bound-and-true-p display-line-numbers-mode)))))

(ert-deftest emanix-prose-sets-up-the-reading-column ()
  "Enabling the mode sets the left margin, centered column and visual wrapping."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (should (bound-and-true-p visual-line-mode))
    (should (= visual-fill-column-width emanix-prose-width))
    (should visual-fill-column-center-text)
    (should (= (length line-prefix) emanix-prose-left-margin))))

(ert-deftest emanix-prose-org-toggles-org-modern-and-org-appear ()
  "The mode turns org-modern and org-appear on, and off again."
  (skip-unless (and (require 'org-modern nil :no-error)
                    (require 'org-appear nil :no-error)))
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (should org-hide-emphasis-markers)
    (should (bound-and-true-p org-modern-mode))
    (should (bound-and-true-p org-appear-mode))
    (emanix-prose-mode -1)
    (should (not (bound-and-true-p org-modern-mode)))
    (should (not (bound-and-true-p org-appear-mode)))))

(ert-deftest emanix-prose-curls-quotes-in-prose-and-not-in-code ()
  "Electric quotes are on buffer-locally, and inhibited inside code."
  (with-temp-buffer
    (org-mode)
    (emanix-prose-mode 1)
    (should electric-quote-mode)
    (should-not (default-value 'electric-quote-mode))
    (should electric-quote-replace-double)
    (insert "#+begin_src elisp\n(message \"x\")\n#+end_src\n\nIt's prose, ~and code's~ here.\n")
    (let ((straight
           (lambda (marker)
             (goto-char (point-min))
             (search-forward marker)
             (emanix-prose--inhibit-electric-quote))))
      (should (funcall straight "(message \""))  ; in a source block
      (should (funcall straight "~and code'"))    ; in inline verbatim
      (should-not (funcall straight "It'")))))    ; in prose

(provide 'emanix-prose-test)
;;; emanix-prose-test.el ends here
