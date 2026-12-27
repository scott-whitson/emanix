;;; emanix-autoloads.el --- load the elpa autoloads nothing else loads -*- lexical-binding: t; -*-
;;
;; config.el requires this and calls `emanix-autoloads-load' once, before any
;; other package configuration. The reasoning stays with the code it
;; constrains: which trees of packages an emanix Emacs has, why load-path
;; alone is not enough, and why loading a file twice costs nothing.
;;
;;; Code:

(require 'seq)

;; --- The package trees, and the step none of them gets --------------------
;; package.el normally loads each <pkg>-autoloads.el, and this Emacs does not
;; use package.el (early-init.el turns it off). Packaged elisp arrives from two
;; places, and nothing else loads the autoloads of either:
;;
;;   - the Emacs build's own set (emacs/packages.nix, emacsWithPackages ->
;;     emacs-packages-deps). Its subdirs.el puts every
;;     share/emacs/site-lisp/elpa/* directory on load-path before early-init
;;     runs. nixpkgs' site-start.el for it adds exec-path and
;;     treesit-extra-load-path and stops.
;;   - whatever elpa directories a consumer appends to load-path later, for
;;     example the ones under a Nix profile (home.packages).
;;
;; Both give the same pair of symptoms: the library is REQUIREABLE while its
;; autoloaded commands do not exist. `(require 'dirvish)' succeeds and
;; `M-x dirvish-dispatch' is void (2026-10-15).
;;
;; One pass over load-path covers the build's set, and config.el makes that
;; pass. A consumer that adds directories afterwards calls
;; `emanix-autoloads-load' again once they are on load-path.

(defconst emanix-autoloads--elpa-regexp "/site-lisp/elpa/"
  "Substring identifying an unpacked elpa package directory on `load-path'.
It matches a path component and no Nix store hash: a rebuild changes the
hash, and a hardcoded one would rot at the next bump.")

(defun emanix-autoloads--elpa-dirs (&optional paths)
  "Return the elpa package directories among PATHS (default `load-path').
Order is preserved and duplicates are dropped.

A package that puts a subdirectory of its own on `load-path'
(`.../elpa/org-9.8.10/lisp') is matched too and returned. That is deliberate
and costs one stat: the glob for its autoloads file finds nothing."
  (delete-dups
   (seq-filter (lambda (dir)
                 (and (stringp dir)
                      (string-match-p emanix-autoloads--elpa-regexp dir)))
               (copy-sequence (or paths load-path)))))

(defun emanix-autoloads-load (&optional paths)
  "Load every <pkg>-autoloads.el under the elpa directories in PATHS.
PATHS defaults to `load-path'. Return the number of files loaded.

A directory with no autoloads file is not an error, and an Emacs with no elpa
directories at all loads nothing.

Loading a file twice is a no-op: neither `autoload' nor `defvar' overwrites a
real definition. So a second call, from a consumer that added directories to
`load-path' or from a config file reloaded by hand into a running daemon,
costs time and changes nothing. No library is pulled in early either, because
an autoloads file declares commands and leaves the libraries that implement
them unloaded. Measured 2026-12-27 on the GNU build's own set: 33 files in 35 ms
on the first pass and 13 ms on a repeat, with no errors."
  (let ((loaded 0))
    (dolist (dir (emanix-autoloads--elpa-dirs (or paths load-path)))
      (dolist (file (file-expand-wildcards (expand-file-name "*-autoloads.el" dir)))
        (load file t t)
        (setq loaded (1+ loaded))))
    loaded))

(provide 'emanix-autoloads)
;;; emanix-autoloads.el ends here
