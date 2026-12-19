;;; emanix-terminal-test.el --- ERT tests -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)
(require 'emanix-terminal)

;; Special, so the `let' below binds it dynamically; shell.el is not loaded.
(defvar explicit-shell-file-name)

(defmacro emanix-terminal-test--with-libraries (libraries &rest body)
  "Run BODY with `locate-library' finding only LIBRARIES."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'locate-library)
              (lambda (library &rest _)
                (and (member library ,libraries) (concat "/lib/" library ".el")))))
     ,@body))

(ert-deftest emanix-terminal-backend-prefers-ghostel ()
  "With the native module's package present, ghostel wins over eat."
  (emanix-terminal-test--with-libraries '("ghostel" "eat")
    (should (eq 'ghostel (emanix/terminal-backend)))))

(ert-deftest emanix-terminal-backend-falls-back-to-eat ()
  "A build without ghostel opens eat."
  (emanix-terminal-test--with-libraries '("eat")
    (should (eq 'eat (emanix/terminal-backend)))))

(ert-deftest emanix-terminal-backend-ends-at-ansi-term ()
  "With neither package the built-in terminal is the answer."
  (emanix-terminal-test--with-libraries '()
    (should (eq 'ansi-term (emanix/terminal-backend)))))

(ert-deftest emanix-terminal-runs-the-chosen-backend ()
  "The command calls the backend it reports, and only that one."
  (let (called)
    (cl-letf (((symbol-function 'ghostel)
               (lambda () (interactive) (push 'ghostel called)))
              ((symbol-function 'eat)
               (lambda () (interactive) (push 'eat called)))
              ((symbol-function 'ansi-term)
               (lambda (program &rest _) (push (list 'ansi-term program) called))))
      (emanix-terminal-test--with-libraries '("eat")
        (emanix/terminal))
      (should (equal '(eat) called))
      (setq called nil)
      (emanix-terminal-test--with-libraries '("ghostel" "eat")
        (emanix/terminal))
      (should (equal '(ghostel) called))
      (setq called nil)
      (let ((explicit-shell-file-name "/bin/test-shell"))
        (emanix-terminal-test--with-libraries '()
          (emanix/terminal)))
      (should (equal '((ansi-term "/bin/test-shell")) called)))))

(provide 'emanix-terminal-test)
;;; emanix-terminal-test.el ends here
