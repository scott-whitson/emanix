;;; emanix-autoloads-test.el --- ERT tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'cl-lib)
(require 'seq)
(require 'emanix-autoloads)

(defvar emanix-autoloads-test--library-loaded nil
  "Set by the fixture library when it is actually loaded.
The whole point of an autoloads file is that this stays nil until a command
from that library is called.")

(defvar emanix-autoloads-test--command-ran nil
  "Set by the fixture command, to prove the autoload resolved to a real file.")

;; --- A package tree shaped like the two the module is written against -----
;; Built in a temp dir, because what matters is the path SHAPE
;; (`.../share/emacs/site-lisp/elpa/<pkg>-<version>/'), and a checked-in
;; fixture cannot carry the store-ish prefixes that shape depends on.
(defun emanix-autoloads-test--write (path contents)
  "Write CONTENTS to PATH, creating parents."
  (make-directory (file-name-directory path) t)
  (with-temp-file path (insert contents)))

(defun emanix-autoloads-test--tree ()
  "Build the fixture tree. Return a plist of the paths the tests assert on."
  (let* ((root (make-temp-file "emanix-autoloads-test" t))
         (elpa (expand-file-name "share/emacs/site-lisp/elpa" root))
         (dirvish (expand-file-name "dirvish-20260725.1520" elpa))
         (ement (expand-file-name "ement-0.17" elpa)))
    ;; Two normal packages, each declaring a command in its autoloads file.
    (emanix-autoloads-test--write
     (expand-file-name "dirvish-autoloads.el" dirvish)
     "(autoload 'emanix-autoloads-test-dirvish-dispatch \"dirvish\" \"Stand-in for dirvish-dispatch.\" t)\n")
    (emanix-autoloads-test--write
     (expand-file-name "dirvish.el" dirvish)
     (concat "(setq emanix-autoloads-test--library-loaded 'dirvish)\n"
             "(defun emanix-autoloads-test-dirvish-dispatch ()\n"
             "  (interactive)\n"
             "  (setq emanix-autoloads-test--command-ran t))\n"))
    (emanix-autoloads-test--write
     (expand-file-name "ement-autoloads.el" ement)
     "(autoload 'emanix-autoloads-test-ement-connect \"ement\" \"Stand-in for ement-connect.\" t)\n")
    ;; Shapes that must cost nothing: a package subdirectory of its own on
    ;; load-path (which matches the regexp and has no autoloads file), and a
    ;; package directory with no autoloads file at all.
    (make-directory (expand-file-name "org-9.8.10/lisp" elpa) t)
    (make-directory (expand-file-name "nothing-1.0" elpa) t)
    ;; Outside `/site-lisp/elpa/', so it must not be read even though the file
    ;; name matches. Its command is the assertion.
    (emanix-autoloads-test--write
     (expand-file-name "not-elpa/decoy-autoloads.el" root)
     "(autoload 'emanix-autoloads-test-decoy \"decoy-pkg\" \"Not an elpa package.\" t)\n")
    ;; Names a symbol that the non-clobber test defines for real first.
    (emanix-autoloads-test--write
     (expand-file-name "clobber-1.0/clobber-autoloads.el" elpa)
     "(autoload 'emanix-autoloads-test-real \"clobber-pkg\" \"Would replace a real definition.\" t)\n")
    (list :root root :elpa elpa :dirvish dirvish :ement ement
          :decoy (expand-file-name "not-elpa" root)
          :subdir (expand-file-name "org-9.8.10/lisp" elpa)
          :empty (expand-file-name "nothing-1.0" elpa)
          :clobber (expand-file-name "clobber-1.0" elpa))))

(defmacro emanix-autoloads-test--with-tree (&rest body)
  "Run BODY with the fixture tree bound to `tree', then delete it."
  (declare (indent 0))
  `(let ((tree (emanix-autoloads-test--tree)))
     (unwind-protect (progn ,@body)
       (delete-directory (plist-get tree :root) t))))

;; --- Which directories are chosen ----------------------------------------

(ert-deftest emanix-autoloads-test-elpa-dirs-selects-and-dedupes ()
  "Only package directories under `/site-lisp/elpa/', once each, in order.
Three entries in the input are there to be REJECTED, each for its own reason:
the Emacs lisp directory and the tree root, which are outside elpa, and the
elpa root itself, which does not end in a slash and so is not a package
directory. Its autoloads files live one level down."
  (emanix-autoloads-test--with-tree
    (let ((dirs (emanix-autoloads--elpa-dirs
                 (list "/usr/share/emacs/30.2/lisp"
                       (plist-get tree :dirvish)
                       (plist-get tree :dirvish)
                       (plist-get tree :elpa)
                       (plist-get tree :root)
                       (plist-get tree :subdir)))))
      (should (equal dirs (list (plist-get tree :dirvish)
                                (plist-get tree :subdir)))))))

(ert-deftest emanix-autoloads-test-elpa-dirs-survives-a-nil-entry ()
  "A nil in `load-path' must not take init down.
Not hypothetical: pushing nil is a known way for third-party elisp to
corrupt `load-path', and this function runs over the whole list."
  (should (equal (emanix-autoloads--elpa-dirs (list nil "/usr/share/emacs/lisp"))
                 nil))
  (should (equal (emanix-autoloads--elpa-dirs (list nil "/x/site-lisp/elpa/foo-1"))
                 '("/x/site-lisp/elpa/foo-1"))))

;; --- What loading them does ----------------------------------------------

(ert-deftest emanix-autoloads-test-loads-commands-without-the-libraries ()
  "The command exists; the library implementing it does not, yet.
That is the entire point: `dirvish-dispatch' must be reachable without
pulling dirvish's whole dependency tree into every Emacs start."
  (emanix-autoloads-test--with-tree
    (setq emanix-autoloads-test--library-loaded nil
          emanix-autoloads-test--command-ran nil)
    (should (= (emanix-autoloads-load (list (plist-get tree :dirvish)
                                           (plist-get tree :ement)))
               2))
    (should (commandp 'emanix-autoloads-test-dirvish-dispatch))
    (should (commandp 'emanix-autoloads-test-ement-connect))
    (should-not emanix-autoloads-test--library-loaded)))

(ert-deftest emanix-autoloads-test-autoload-resolves-to-a-real-file ()
  "Declaring the command is not enough, so follow it through.
`autoload' will happily name a library that does not exist; this proves the
fixture's shape is loadable and that the module leaves a working autoload.
A symbol that only answers `commandp' would pass the test above and fail
the user."
  (emanix-autoloads-test--with-tree
    (setq emanix-autoloads-test--library-loaded nil
          emanix-autoloads-test--command-ran nil)
    (emanix-autoloads-load (list (plist-get tree :dirvish)))
    (let ((load-path (cons (plist-get tree :dirvish) load-path)))
      (emanix-autoloads-test-dirvish-dispatch)
      (should (eq emanix-autoloads-test--library-loaded 'dirvish))
      (should emanix-autoloads-test--command-ran))))

(ert-deftest emanix-autoloads-test-tolerates-dirs-with-no-autoloads-file ()
  "A subdirectory and an autoloads-less package cost nothing and do not error."
  (emanix-autoloads-test--with-tree
    (should (= (emanix-autoloads-load (list (plist-get tree :subdir)
                                           (plist-get tree :empty)))
               0))))

(ert-deftest emanix-autoloads-test-ignores-dirs-outside-elpa ()
  "The regexp is the only thing standing between this and loading any
`*-autoloads.el' that happens to be on `load-path'."
  (emanix-autoloads-test--with-tree
    (should (= (emanix-autoloads-load (list (plist-get tree :decoy))) 0))
    (should-not (commandp 'emanix-autoloads-test-decoy))))

(ert-deftest emanix-autoloads-test-defaults-to-load-path ()
  "The no-argument call is the one config.el makes."
  (emanix-autoloads-test--with-tree
    (let ((load-path (list (plist-get tree :dirvish))))
      (should (= (emanix-autoloads-load) 1)))))

;; --- The two properties that make a second run safe ----------------------

(ert-deftest emanix-autoloads-test-loading-twice-is-a-no-op ()
  "A consumer calls this again once its own directories are on `load-path'.
A second pass must not signal, and must not double-count into anything the
caller acts on."
  (emanix-autoloads-test--with-tree
    (should (= (emanix-autoloads-load (list (plist-get tree :dirvish)
                                           (plist-get tree :ement)))
               2))
    (should (= (emanix-autoloads-load (list (plist-get tree :dirvish)
                                           (plist-get tree :ement)))
               2))))

(ert-deftest emanix-autoloads-test-does-not-clobber-a-real-definition ()
  "`autoload' overwrites an existing autoload, never a loaded definition.
This is what lets a consumer's tree and the Emacs build's tree both be on
`load-path' without the later pass silently un-defining anything."
  (emanix-autoloads-test--with-tree
    (defun emanix-autoloads-test-real () 'real)
    (emanix-autoloads-load (list (plist-get tree :clobber)))
    (should-not (autoloadp (symbol-function 'emanix-autoloads-test-real)))
    (should (eq (emanix-autoloads-test-real) 'real))))
