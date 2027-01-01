;;; emanix-autoloads-test.el --- ERT tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'emanix-autoloads)

(defvar emanix-autoloads-test--library-loaded nil
  "Set by the fixture library when it is loaded.")

(defun emanix-autoloads-test--write (path contents)
  "Write CONTENTS to PATH, creating parents."
  (make-directory (file-name-directory path) t)
  (with-temp-file path (insert contents)))

(defmacro emanix-autoloads-test--with-tree (&rest body)
  "Run BODY with `root' bound to a fixture tree and `pkg' to its elpa package."
  (declare (indent 0))
  `(let* ((root (make-temp-file "emanix-autoloads-test" t))
          (pkg (expand-file-name "share/emacs/site-lisp/elpa/fix-1.0" root)))
     (unwind-protect
         (progn
           (emanix-autoloads-test--write
            (expand-file-name "fix-autoloads.el" pkg)
            "(autoload 'emanix-autoloads-test-fix \"fix\" nil t)\n")
           (emanix-autoloads-test--write
            (expand-file-name "fix.el" pkg)
            (concat "(setq emanix-autoloads-test--library-loaded t)\n"
                    "(defun emanix-autoloads-test-fix () (interactive) 'ran)\n"))
           (emanix-autoloads-test--write
            (expand-file-name "not-elpa/decoy-autoloads.el" root)
            "(autoload 'emanix-autoloads-test-decoy \"decoy\" nil t)\n")
           ,@body)
       (delete-directory root t))))

(ert-deftest emanix-autoloads-test-declares-commands-without-loading-libraries ()
  "The command exists after the pass, and its library loads only when called."
  (emanix-autoloads-test--with-tree
    (setq emanix-autoloads-test--library-loaded nil)
    (let ((load-path (list nil pkg pkg (expand-file-name "lisp" pkg))))
      (should (= 1 (emanix-autoloads-load)))
      (should (commandp 'emanix-autoloads-test-fix))
      (should-not emanix-autoloads-test--library-loaded)
      (should (eq 'ran (emanix-autoloads-test-fix)))
      (should emanix-autoloads-test--library-loaded))))

(ert-deftest emanix-autoloads-test-ignores-dirs-outside-elpa ()
  "An autoloads file outside `/site-lisp/elpa/' is not loaded."
  (emanix-autoloads-test--with-tree
    (should (= 0 (emanix-autoloads-load
                  (list (expand-file-name "not-elpa" root)))))
    (should-not (commandp 'emanix-autoloads-test-decoy))))

(ert-deftest emanix-autoloads-test-does-not-clobber-a-real-definition ()
  "A second pass leaves a loaded definition in place."
  (emanix-autoloads-test--with-tree
    (defun emanix-autoloads-test-fix () 'real)
    (emanix-autoloads-load (list pkg))
    (should (eq 'real (emanix-autoloads-test-fix)))))
;;; emanix-autoloads-test.el ends here
