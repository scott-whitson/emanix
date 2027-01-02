;;; emanix-theme-test.el --- ERT tests for the theme switch -*- lexical-binding: t; -*-
(require 'ert)
(require 'cl-lib)
(defvar catppuccin-flavor)
(require 'emanix-theme)

;; The fixtures are a temp theme tree, HOME and state dir, so no test reads or
;; writes the real ones.

(defvar emanix-theme-test--dirs nil
  "Temp directories made by the current `emanix-theme-test--with-tree'.")

(defun emanix-theme-test--make-tree ()
  "Return a temp themes dir holding `duskthorn' (dark) and `dawnthorn' (light)."
  (let ((root (make-temp-file "emanix-theme-test-themes" t)))
    (push root emanix-theme-test--dirs)
    (dolist (spec '(("duskthorn" "dark"  "catppuccin")
                    ("dawnthorn" "light" "modus-operandi")))
      (cl-destructuring-bind (name variant emacs-theme) spec
        (let ((dir (expand-file-name name root)))
          (make-directory dir)
          (write-region (concat variant "\n") nil (expand-file-name "variant" dir))
          (write-region (concat emacs-theme "\n") nil
                        (expand-file-name "emacs-theme" dir))
          (write-region "btop\n" nil (expand-file-name "btop.theme" dir))
          (write-region "swaylock\n" nil (expand-file-name "swaylock.conf" dir))
          (write-region (format "COLOR_SCHEME=prefer-%s\nGTK_THEME=Adwaita%s\n"
                                variant (if (equal variant "dark") ":dark" ""))
                        nil (expand-file-name "gtk.conf" dir)))))
    root))

(defun emanix-theme-test--make-home ()
  "Return a temp HOME holding the ghostty sources a plan links."
  (let ((home (make-temp-file "emanix-theme-test-home" t)))
    (push home emanix-theme-test--dirs)
    (dolist (rel '(".config/ghostty/themes/duskthorn.conf"
                   ".config/ghostty/themes/dawnthorn.conf"))
      (let ((path (expand-file-name rel home)))
        (make-directory (file-name-directory path) t)
        (write-region "fixture\n" nil path)))
    home))

(defmacro emanix-theme-test--with-tree (&rest body)
  "Run BODY with a fixture theme tree, temp HOME, and throwaway state dir."
  (declare (indent 0))
  `(let ((emanix-theme-test--dirs nil))
     (unwind-protect
         (let* ((emanix-theme--themes-dir (emanix-theme-test--make-tree))
                (emanix/theme-state-dir (make-temp-file "emanix-theme-test-state" t))
                (process-environment
                 (cons (concat "HOME=" (emanix-theme-test--make-home))
                       process-environment)))
           (push emanix/theme-state-dir emanix-theme-test--dirs)
           ,@body)
       (dolist (dir emanix-theme-test--dirs)
         (ignore-errors (delete-directory dir t))))))

;;; State.

(ert-deftest emanix-theme-read-state-migrates-the-legacy-marker-once ()
  "A legacy marker is copied to the new path, which then wins."
  (emanix-theme-test--with-tree
    (let* ((legacy (make-temp-file "emanix-theme-test-legacy" t))
           (emanix-theme--legacy-state-dir legacy))
      (push legacy emanix-theme-test--dirs)
      (write-region "duskthorn\n" nil (expand-file-name "active-theme" legacy))
      (should (equal (emanix-theme--read-state) "duskthorn"))
      (write-region "dawnthorn\n" nil (emanix-theme--state-file))
      (should (equal (emanix-theme--read-state) "dawnthorn"))
      (should (equal (emanix-theme--read (expand-file-name "active-theme" legacy))
                     "duskthorn")))))

;;; The planner.

(ert-deftest emanix-theme-plan-describes-a-theme ()
  (emanix-theme-test--with-tree
    (let* ((plan (emanix-theme--plan "duskthorn"))
           (links (plist-get plan :links))
           (gtk (plist-get plan :gtk)))
      (should (equal (plist-get plan :name) "duskthorn"))
      (should (equal (plist-get plan :variant) "dark"))
      (should (eq (plist-get plan :emacs-theme) 'catppuccin))
      (should (equal (alist-get "COLOR_SCHEME" gtk nil nil #'equal) "prefer-dark"))
      (should (equal (alist-get "GTK_THEME" gtk nil nil #'equal) "Adwaita:dark"))
      (should (member (expand-file-name "~/.config/swaylock/config")
                      (mapcar #'cdr links)))
      (should (equal (car (rassoc (expand-file-name "~/.config/btop/themes/active.theme") links))
                     (expand-file-name "btop.theme" (plist-get plan :dir)))))))

(ert-deftest emanix-theme-plan-rejects-an-unusable-theme-without-signalling ()
  "Unknown, half-written and malformed theme directories all plan to nil."
  (emanix-theme-test--with-tree
    (should-not (emanix-theme--plan "nosuchtheme"))
    (make-directory (expand-file-name "halfbaked" emanix-theme--themes-dir))
    (should-not (emanix-theme--plan "halfbaked"))
    ;; `file-readable-p' is t for a directory, so the read after it signals.
    (let ((gtk (expand-file-name "dawnthorn/gtk.conf" emanix-theme--themes-dir))
          (variant (expand-file-name "duskthorn/variant" emanix-theme--themes-dir)))
      (delete-file gtk)
      (make-directory gtk)
      (should-not (emanix-theme--plan "dawnthorn"))
      (delete-file variant)
      (make-directory variant)
      (should-not (emanix-theme--plan "duskthorn")))
    (should-not (file-exists-p (emanix-theme--state-file)))))

(ert-deftest emanix-theme-plan-omits-links-whose-source-is-absent ()
  (emanix-theme-test--with-tree
    (let ((before (length (plist-get (emanix-theme--plan "duskthorn") :links))))
      (delete-file (expand-file-name "~/.config/ghostty/themes/duskthorn.conf"))
      (let ((links (plist-get (emanix-theme--plan "duskthorn") :links)))
        (should (= (1- before) (length links)))
        (should (cl-every (lambda (l) (file-exists-p (car l))) links))))))

;;; Apply steps.

(defvar emanix-theme-test--calls nil
  "Calls recorded by `emanix-theme-test--recording'.")

(defmacro emanix-theme-test--recording (&rest body)
  "Run BODY with `call-process' and `make-symbolic-link' stubbed.
Return the calls made, in order: (:process PROGRAM ARGS...) and
\(:link SOURCE TARGET)."
  (declare (indent 0))
  `(let ((emanix-theme-test--calls nil))
     (cl-letf (((symbol-function 'call-process)
                (lambda (program &optional _in _buf _disp &rest args)
                  (push (cons :process (cons program args))
                        emanix-theme-test--calls)
                  0))
               ((symbol-function 'make-symbolic-link)
                (lambda (source target &optional _ok)
                  (push (list :link source target) emanix-theme-test--calls)
                  nil)))
       ,@body)
     (nreverse emanix-theme-test--calls)))

(defun emanix-theme-test--ran-p (calls program)
  "Non-nil if CALLS holds a process call of PROGRAM."
  (seq-find (lambda (c) (and (eq (car c) :process) (equal (cadr c) program)))
            calls))

(ert-deftest emanix-theme-apply-links-continues-after-a-failure ()
  "One unwritable target does not cost the other links."
  (emanix-theme-test--with-tree
    (let ((plan (emanix-theme--plan "duskthorn"))
          (n 0))
      (cl-letf (((symbol-function 'make-symbolic-link)
                 (lambda (_s _t &optional _ok)
                   (setq n (1+ n))
                   (when (= n 1) (error "read-only file system")))))
        (emanix-theme--apply-links plan)
        (should (= n (length (plist-get plan :links))))))))

(ert-deftest emanix-theme-apply-gtk-sets-each-key-through-gsettings ()
  (emanix-theme-test--with-tree
    (let* ((plan (emanix-theme--plan "duskthorn"))
           (cmds (mapcar #'cdr (emanix-theme-test--recording
                                 (emanix-theme--apply-gtk plan)))))
      (should (= 2 (length cmds)))
      (should (cl-every (lambda (c) (equal (car c) "gsettings")) cmds))
      (should (seq-find (lambda (c) (member "color-scheme" c)) cmds))
      (should (seq-find (lambda (c) (member "prefer-dark" c)) cmds)))))

;;; Orchestration.

(ert-deftest emanix-theme-set-rejects-an-unknown-name-without-touching-anything ()
  (emanix-theme-test--with-tree
    (let* (result
           (calls (emanix-theme-test--recording
                    (setq result (emanix/theme-set "nosuchtheme")))))
      (should-not result)
      (should-not calls)
      (should-not (file-exists-p (emanix-theme--state-file))))))

(ert-deftest emanix-theme-set-runs-state-links-gtk-hook-and-reload ()
  (emanix-theme-test--with-tree
    (let* ((seen nil)
           (emanix/theme-apply-functions (list (lambda (plan) (setq seen plan))))
           (calls (cl-letf (((symbol-function 'emanix-theme--apply-emacs)
                             (lambda (_) 'catppuccin)))
                    (emanix-theme-test--recording
                      (emanix/theme-set "duskthorn")))))
      (should (equal "duskthorn" (emanix-theme--read (emanix-theme--state-file))))
      (should (equal "duskthorn" (emanix-theme--read (emanix-theme--last-file "dark"))))
      (should-not (file-exists-p (emanix-theme--last-file "light")))
      (should (seq-find (lambda (c) (eq (car c) :link)) calls))
      (should (emanix-theme-test--ran-p calls "gsettings"))
      (should (emanix-theme-test--ran-p calls "pkill"))
      (should (equal (plist-get seen :variant) "dark")))))

(ert-deftest emanix-theme-set-returns-the-theme-when-side-effects-fail ()
  "A signalling hook, symlink or subprocess is reported, and the rest still run."
  (emanix-theme-test--with-tree
    (let* ((ran nil)
           (emanix/theme-apply-functions
            (list (lambda (_plan) (error "boom"))
                  (lambda (_plan) (setq ran t))))
           result)
      (cl-letf (((symbol-function 'emanix-theme--apply-emacs) (lambda (_) 'catppuccin))
                ((symbol-function 'make-symbolic-link)
                 (lambda (&rest _) (error "read-only file system")))
                ((symbol-function 'call-process)
                 (lambda (&rest _) (error "not found"))))
        (setq result (emanix/theme-set "duskthorn")))
      (should (eq 'catppuccin result))
      (should ran))))

(ert-deftest emanix-theme-set-returns-nil-when-the-emacs-theme-fails ()
  "A failed load is not masked as success, and the side effects still run."
  (emanix-theme-test--with-tree
    (let* (result
           (calls (cl-letf (((symbol-function 'emanix-theme--apply-emacs) (lambda (_) nil)))
                    (emanix-theme-test--recording
                      (setq result (emanix/theme-set "duskthorn"))))))
      (should-not result)
      (should (equal "duskthorn" (emanix-theme--read (emanix-theme--state-file))))
      (should (seq-find (lambda (c) (eq (car c) :link)) calls)))))

;;; The toggle.

(defmacro emanix-theme-test--switched (&rest body)
  "Run BODY with `emanix/theme-set' stubbed; return the name it was given."
  (declare (indent 0))
  `(let (switched)
     (cl-letf (((symbol-function 'emanix/theme-set)
                (lambda (name) (setq switched name) 'stub)))
       ,@body)
     switched))

(ert-deftest emanix-theme-toggle-uses-the-counterpart-marker ()
  (emanix-theme-test--with-tree
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (write-region "dawnthorn\n" nil (emanix-theme--last-file "light"))
    (should (equal "dawnthorn" (emanix-theme-test--switched (emanix/theme-toggle))))))

(ert-deftest emanix-theme-toggle-falls-back-to-any-opposite-variant ()
  "With no marker, or one naming a deleted theme, any opposite theme is used."
  (emanix-theme-test--with-tree
    (write-region "dawnthorn\n" nil (emanix-theme--state-file))
    (should (equal "duskthorn" (emanix-theme-test--switched (emanix/theme-toggle))))
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (write-region "deletedtheme\n" nil (emanix-theme--last-file "light"))
    (should (equal "dawnthorn" (emanix-theme-test--switched (emanix/theme-toggle))))))

(ert-deftest emanix-theme-toggle-returns-nil-when-there-is-no-counterpart ()
  (emanix-theme-test--with-tree
    (delete-directory (expand-file-name "dawnthorn" emanix-theme--themes-dir) t)
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (should-not (emanix/theme-toggle))))

;;; Startup.

(ert-deftest emanix-theme-init-converges-on-the-seed-without-a-live-marker ()
  "A missing marker, or one naming a deleted theme, switches to the seed."
  (emanix-theme-test--with-tree
    (let ((emanix-theme--default "duskthorn")
          (process-environment (cons "EMANIX_THEME=" process-environment)))
      (should (equal "duskthorn" (emanix-theme-test--switched (emanix/theme-init))))
      (write-region "deletedtheme\n" nil (emanix-theme--state-file))
      (should (equal "duskthorn" (emanix-theme-test--switched (emanix/theme-init))))
      ;; The host's configured theme wins over the distribution default.
      (let ((process-environment (cons "EMANIX_THEME=dawnthorn" process-environment)))
        (should (equal "dawnthorn"
                       (emanix-theme-test--switched (emanix/theme-init))))))))

(ert-deftest emanix-theme-init-only-loads-colours-when-state-is-valid ()
  (emanix-theme-test--with-tree
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (let (loaded)
      (cl-letf (((symbol-function 'emanix-theme--apply-emacs)
                 (lambda (plan) (setq loaded (plist-get plan :name)) 'stub)))
        (should-not (emanix-theme-test--switched (emanix/theme-init))))
      (should (equal "duskthorn" loaded)))))

(defmacro emanix-theme-test--preserving-themes (&rest body)
  "Run BODY, then restore the themes that were enabled before it."
  (declare (indent 0))
  `(let ((enabled-before custom-enabled-themes))
     (unwind-protect (progn ,@body)
       (mapc #'disable-theme custom-enabled-themes)
       (dolist (theme (reverse enabled-before))
         (ignore-errors (enable-theme theme))))))

(ert-deftest emanix-theme-init-still-enables-a-theme-with-no-theme-tree ()
  "An unreachable theme tree still leaves the session with a theme."
  (emanix-theme-test--with-tree
    (let ((emanix-theme--themes-dir
           (expand-file-name "no-such-theme-tree" emanix-theme--themes-dir)))
      (emanix-theme-test--preserving-themes
        (mapc #'disable-theme custom-enabled-themes)
        (emanix/theme-init)
        (should custom-enabled-themes)))))

(ert-deftest emanix-theme-apply-emacs-falls-back-to-modus-vivendi ()
  "A theme Emacs cannot load is replaced, not left to unset the session."
  (emanix-theme-test--with-tree
    (emanix-theme-test--preserving-themes
      (should (eq 'modus-vivendi
                  (emanix-theme--apply-emacs
                   (list :name "duskthorn" :emacs-theme 'no-such-theme))))
      (should (equal custom-enabled-themes '(modus-vivendi))))))

(ert-deftest emanix-theme-apply-emacs-picks-the-catppuccin-flavour-from-the-variant ()
  "A light plan gets latte and any other plan mocha."
  (emanix-theme-test--with-tree
    (emanix-theme-test--preserving-themes
      (cl-letf (((symbol-function 'custom-available-themes) (lambda () '(catppuccin)))
                ((symbol-function 'load-theme) #'ignore))
        (let ((catppuccin-flavor nil))
          (emanix-theme--apply-emacs
           (list :name "dawn" :variant "light" :emacs-theme 'catppuccin))
          (should (eq catppuccin-flavor 'latte))
          (emanix-theme--apply-emacs
           (list :name "dusk" :variant "dark" :emacs-theme 'catppuccin))
          (should (eq catppuccin-flavor 'mocha)))))))

;;; The generated Modus palette.

(defun emanix-theme-test--write-overrides (name contents)
  "Write CONTENTS as themes/NAME/emacs-overrides.el in the fixture tree."
  (write-region contents nil
                (expand-file-name (format "%s/emacs-overrides.el" name)
                                  emanix-theme--themes-dir)))

(ert-deftest emanix-theme-modus-overrides-reads-the-generated-file ()
  "A present file is returned; an absent or truncated one is nil."
  (emanix-theme-test--with-tree
    (should-not (emanix-theme--modus-overrides "duskthorn"))
    (emanix-theme-test--write-overrides
     "duskthorn" "((bg-main \"#000001\") (keyword \"#000002\"))\n")
    (should (equal (emanix-theme--modus-overrides "duskthorn")
                   '((bg-main "#000001") (keyword "#000002"))))
    (emanix-theme-test--write-overrides "duskthorn" "((bg-main \"#000001\"")
    (should-not (emanix-theme--modus-overrides "duskthorn"))))

(ert-deftest emanix-theme-modus-overrides-are-read-as-data-not-evaluated ()
  "Reading a theme tree must not run code in this Emacs."
  (emanix-theme-test--with-tree
    (let ((canary (make-temp-name "/tmp/emanix-override-canary-")))
      (emanix-theme-test--write-overrides
       "duskthorn"
       (format "((bg-main (write-region \"x\" nil %S)))" canary))
      (emanix-theme--modus-overrides "duskthorn")
      (unwind-protect
          (should-not (file-exists-p canary))
        (ignore-errors (delete-file canary))))))

;;; emanix-theme-test.el ends here
