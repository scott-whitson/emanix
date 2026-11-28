;;; emanix-theme-test.el --- ERT tests for the theme switch -*- lexical-binding: t; -*-
(require 'ert)
(require 'cl-lib)
(require 'emanix-theme)

;;; Fixtures.
;;
;; A theme tree exactly as lib/theme-tree.nix produces one. Built in a temp
;; directory: these tests must never read the real $EMANIX_THEMES_DIR nor write
;; the real ~/.config/emanix.

(defvar emanix-theme-test--dirs nil
  "Temp directories made by the current `emanix-theme-test--with-tree'.
Rebound per use, and deleted when it exits.")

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
  "Return a temp HOME holding the ghostty sources a plan links.
They live outside the theme tree -- ghostty renders per-palette files
into its own config dir -- so a fixture that omits them makes every link
assertion depend on whether the REAL home happens to have them."
  (let ((home (make-temp-file "emanix-theme-test-home" t)))
    (push home emanix-theme-test--dirs)
    (dolist (rel '(".config/ghostty/themes/duskthorn.conf"
                   ".config/ghostty/themes/dawnthorn.conf"))
      (let ((path (expand-file-name rel home)))
        (make-directory (file-name-directory path) t)
        (write-region "fixture\n" nil path)))
    home))

(defmacro emanix-theme-test--with-tree (&rest body)
  "Run BODY with a fixture theme tree, temp HOME, and throwaway state dir.
HOME is bound through `process-environment' because the link plan uses
`~'-relative paths, and `expand-file-name' resolves those through
`getenv' -- so without this the tests would read and assert against the
real home directory."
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

;;; The state directory.

(ert-deftest emanix-theme-state-dir-defaults-to-the-emanix-path ()
  "The state dir names the distribution, not the reference consumer."
  (should (equal (default-value 'emanix/theme-state-dir) "~/.config/emanix")))

(ert-deftest emanix-theme-state-file-resolves-under-the-state-dir ()
  (let ((emanix/theme-state-dir "/tmp/whatever"))
    (should (equal (emanix-theme--state-file)
                   (expand-file-name "active-theme" "/tmp/whatever")))
    (should (equal (emanix-theme--last-file "dark")
                   (expand-file-name "last-dark" "/tmp/whatever")))))

(ert-deftest emanix-theme-read-state-migrates-the-legacy-marker ()
  "A machine upgrading from ~/.config/dotfiles keeps its theme.
The new marker is absent and the legacy one present, so the read
returns the legacy value AND copies it to the new path; a second read
finds the new marker and leaves the legacy file where it was."
  (emanix-theme-test--with-tree
    (let* ((legacy (make-temp-file "emanix-theme-test-legacy" t))
           (emanix-theme--legacy-state-dir legacy))
      (push legacy emanix-theme-test--dirs)
      (write-region "duskthorn\n" nil (expand-file-name "active-theme" legacy))
      (should (equal (emanix-theme--read-state) "duskthorn"))
      (should (equal (emanix-theme--read (emanix-theme--state-file)) "duskthorn"))
      ;; Idempotent, and one-time: the new marker now wins. Rewriting it here
      ;; stands in for a later switch, and the legacy file must not follow.
      (write-region "dawnthorn\n" nil (emanix-theme--state-file))
      (should (equal (emanix-theme--read-state) "dawnthorn"))
      (should (equal (emanix-theme--read (expand-file-name "active-theme" legacy))
                     "duskthorn")))))

(ert-deftest emanix-theme-read-state-prefers-the-new-marker ()
  "With both files present the new one wins and nothing is rewritten."
  (emanix-theme-test--with-tree
    (let* ((legacy (make-temp-file "emanix-theme-test-legacy" t))
           (emanix-theme--legacy-state-dir legacy))
      (push legacy emanix-theme-test--dirs)
      (write-region "duskthorn\n" nil (expand-file-name "active-theme" legacy))
      (write-region "dawnthorn\n" nil (emanix-theme--state-file))
      (should (equal (emanix-theme--read-state) "dawnthorn"))
      (should (equal (emanix-theme--read (expand-file-name "active-theme" legacy))
                     "duskthorn")))))

;;; The planner.

(ert-deftest emanix-theme-plan-reads-variant-and-emacs-theme ()
  (emanix-theme-test--with-tree
    (let ((plan (emanix-theme--plan "duskthorn")))
      (should (equal (plist-get plan :name) "duskthorn"))
      (should (equal (plist-get plan :variant) "dark"))
      (should (eq (plist-get plan :emacs-theme) 'catppuccin)))))

(ert-deftest emanix-theme-plan-rejects-an-unknown-theme ()
  "No directory, no plan -- and nothing written."
  (emanix-theme-test--with-tree
    (should-not (emanix-theme--plan "nosuchtheme"))))

(ert-deftest emanix-theme-plan-rejects-a-theme-with-no-variant ()
  "A half-written theme directory must not produce a plan."
  (emanix-theme-test--with-tree
    (make-directory (expand-file-name "halfbaked" emanix-theme--themes-dir))
    (should-not (emanix-theme--plan "halfbaked"))))

(ert-deftest emanix-theme-plan-rejects-a-theme-whose-variant-is-a-directory ()
  "`file-readable-p' is t for a DIRECTORY, so the read that follows it signals.
Both `emanix/theme-set' and `emanix/theme-init' call the planner outside
any `condition-case' of their own -- it is what BUILDS the plan the
wrappers consume -- so this must fail into nil rather than out into
init, on the host where init is the desktop."
  (emanix-theme-test--with-tree
    (let ((variant (expand-file-name "duskthorn/variant" emanix-theme--themes-dir)))
      (delete-file variant)
      (make-directory variant))
    (should-not (emanix-theme--plan "duskthorn"))))

(ert-deftest emanix-theme-plan-rejects-a-theme-whose-gtk-conf-is-a-directory ()
  "The same fault one file further in, past the point the variant read guards."
  (emanix-theme-test--with-tree
    (let ((gtk (expand-file-name "duskthorn/gtk.conf" emanix-theme--themes-dir)))
      (delete-file gtk)
      (make-directory gtk))
    (should-not (emanix-theme--plan "duskthorn"))))

(ert-deftest emanix-theme-plan-links-btop-and-swaylock-from-the-theme-dir ()
  (emanix-theme-test--with-tree
    (let* ((plan (emanix-theme--plan "duskthorn"))
           (links (plist-get plan :links))
           (targets (mapcar #'cdr links)))
      (should (member (expand-file-name "~/.config/btop/themes/active.theme") targets))
      (should (member (expand-file-name "~/.config/swaylock/config") targets))
      ;; Sources come from the theme tree, not from a second copy somewhere.
      (should (equal (car (rassoc (expand-file-name "~/.config/btop/themes/active.theme") links))
                     (expand-file-name "btop.theme" (plist-get plan :dir)))))))

(ert-deftest emanix-theme-plan-links-nothing-of-zellij ()
  "zellij was retired 2026-09-29; no plan may name its theme tree.
A leftover generated file from before the retirement must not bring
the link back, so the fixture creates one."
  (emanix-theme-test--with-tree
    (let ((stale (expand-file-name
                  "~/.local/share/emanix/zellij-themes/available/emanix-dark.kdl")))
      (make-directory (file-name-directory stale) t)
      (write-region "leftover\n" nil stale))
    (let ((links (plist-get (emanix-theme--plan "duskthorn") :links)))
      (should-not (seq-find (lambda (l) (string-match-p "zellij" (concat (car l) (cdr l)))) links)))))

(ert-deftest emanix-theme-plan-omits-links-whose-source-is-absent ()
  "link_if_present, in plan form.
ghostty renders per-palette files only where `emanix.ghostty.enable' is
set, so a plan must not name a source that is not there."
  (emanix-theme-test--with-tree
    (let ((before (length (plist-get (emanix-theme--plan "duskthorn") :links))))
      (delete-file (expand-file-name "~/.config/ghostty/themes/duskthorn.conf"))
      (let* ((plan (emanix-theme--plan "duskthorn"))
             (links (plist-get plan :links)))
        (should (= (1- before) (length links)))
        (should (cl-every (lambda (l) (file-exists-p (car l))) links))))))

(ert-deftest emanix-theme-plan-parses-gtk-conf ()
  (emanix-theme-test--with-tree
    (let ((gtk (plist-get (emanix-theme--plan "duskthorn") :gtk)))
      (should (equal (alist-get "COLOR_SCHEME" gtk nil nil #'equal) "prefer-dark"))
      (should (equal (alist-get "GTK_THEME" gtk nil nil #'equal) "Adwaita:dark")))))

(ert-deftest emanix-theme-plan-writes-nothing ()
  "The planner is the half that must be safe to call on a bad name."
  (emanix-theme-test--with-tree
    (emanix-theme--plan "duskthorn")
    (emanix-theme--plan "nosuchtheme")
    (should-not (file-exists-p (emanix-theme--state-file)))))

;;; Apply steps.

(defvar emanix-theme-test--calls nil
  "Calls recorded by `emanix-theme-test--recording'.")

(defmacro emanix-theme-test--recording (&rest body)
  "Run BODY with `call-process' and `make-symbolic-link' stubbed.
Returns the calls made, in order: (:process PROGRAM ARGS...) and
(:link SOURCE TARGET). The value is RETURNED rather than bound into a
caller-named variable, so assertions live outside the stubs -- a
`should' that runs while `call-process' is stubbed reports failures
through a crippled environment."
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

(ert-deftest emanix-theme-apply-links-symlinks-every-planned-pair ()
  (emanix-theme-test--with-tree
    (let* ((plan (emanix-theme--plan "duskthorn"))
           (failures nil)
           (calls (emanix-theme-test--recording
                    (setq failures (emanix-theme--apply-links plan))))
           (links (seq-filter (lambda (c) (eq (car c) :link)) calls)))
      (should-not failures)
      (should (= (length links) (length (plist-get plan :links)))))))

(ert-deftest emanix-theme-apply-links-reports-a-failure-without-signalling ()
  "One unwritable target must not cost the other links, or the Emacs theme."
  (emanix-theme-test--with-tree
    (let ((plan (emanix-theme--plan "duskthorn"))
          (n 0))
      (cl-letf (((symbol-function 'make-symbolic-link)
                 (lambda (_s _t &optional _ok)
                   (setq n (1+ n))
                   (when (= n 1) (error "read-only file system")))))
        (let ((failures (emanix-theme--apply-links plan)))
          (should (= 1 (length failures)))
          ;; The remaining links were still attempted.
          (should (= n (length (plist-get plan :links)))))))))

(ert-deftest emanix-theme-apply-gtk-sets-each-key-through-gsettings ()
  (emanix-theme-test--with-tree
    (let* ((plan (emanix-theme--plan "duskthorn"))
           (calls (emanix-theme-test--recording (emanix-theme--apply-gtk plan)))
           (cmds (mapcar #'cdr (seq-filter (lambda (c) (eq (car c) :process)) calls))))
      (should (= 2 (length cmds)))
      (should (cl-every (lambda (c) (equal (car c) "gsettings")) cmds))
      (should (seq-find (lambda (c) (member "color-scheme" c)) cmds))
      (should (seq-find (lambda (c) (member "prefer-dark" c)) cmds)))))

(ert-deftest emanix-theme-apply-gtk-tolerates-a-missing-gsettings ()
  "Headless hosts have no GTK to theme; the switch must continue anyway.
Emacs cannot see `emanix.gui' -- see the 2026-09-11 spec -- so the step
runs everywhere and its failure is reported, not raised."
  (emanix-theme-test--with-tree
    (let ((plan (emanix-theme--plan "duskthorn")))
      (cl-letf (((symbol-function 'call-process)
                 (lambda (&rest _) (error "No such file or directory, gsettings"))))
        (let ((failures (emanix-theme--apply-gtk plan)))
          (should (= 2 (length failures)))
          (should (cl-every #'stringp failures)))))))

(ert-deftest emanix-theme-write-state-writes-both-markers ()
  (emanix-theme-test--with-tree
    (let ((plan (emanix-theme--plan "duskthorn")))
      (should-not (emanix-theme--write-state plan))
      (should (equal "duskthorn" (emanix-theme--read (emanix-theme--state-file))))
      (should (equal "duskthorn" (emanix-theme--read (emanix-theme--last-file "dark"))))
      (should-not (file-exists-p (emanix-theme--last-file "light"))))))

(ert-deftest emanix-theme-reload-apps-signals-ghostty ()
  (let ((calls (emanix-theme-test--recording (emanix-theme--reload-apps))))
    (should (seq-find (lambda (c) (and (eq (car c) :process)
                                       (equal (cadr c) "pkill")))
                      calls))))

;;; Orchestration.

(ert-deftest emanix-theme-set-rejects-an-unknown-name-without-touching-anything ()
  "A bad name from a shell argument must not disable the working theme."
  (emanix-theme-test--with-tree
    (let* (result
           (calls (emanix-theme-test--recording
                    (setq result (emanix/theme-set "nosuchtheme")))))
      (should-not result)
      (should-not calls)
      (should-not (file-exists-p (emanix-theme--state-file))))))

(ert-deftest emanix-theme-set-runs-state-links-gtk-and-reload ()
  (emanix-theme-test--with-tree
    (let ((calls (cl-letf (((symbol-function 'emanix-theme--apply-emacs)
                            (lambda (_) 'catppuccin)))
                   (emanix-theme-test--recording
                     (emanix/theme-set "duskthorn")))))
      (should (equal "duskthorn" (emanix-theme--read (emanix-theme--state-file))))
      (should (seq-find (lambda (c) (eq (car c) :link)) calls))
      (should (seq-find (lambda (c) (and (eq (car c) :process)
                                         (equal (cadr c) "gsettings")))
                        calls))
      (should (seq-find (lambda (c) (and (eq (car c) :process)
                                         (equal (cadr c) "pkill")))
                        calls)))))

(ert-deftest emanix-theme-set-calls-the-consumer-hook-with-the-plan ()
  (emanix-theme-test--with-tree
    (let* ((seen nil)
           (emanix/theme-apply-functions (list (lambda (plan) (setq seen plan)))))
      (cl-letf (((symbol-function 'emanix-theme--apply-emacs) (lambda (_) 'catppuccin)))
        (emanix-theme-test--recording
          (emanix/theme-set "duskthorn")))
      (should (equal (plist-get seen :name) "duskthorn"))
      (should (equal (plist-get seen :variant) "dark")))))

(ert-deftest emanix-theme-set-survives-a-signalling-hook-function ()
  "A consumer's broken registration must not stop the ones after it."
  (emanix-theme-test--with-tree
    (let* ((ran nil)
           (emanix/theme-apply-functions
            (list (lambda (_plan) (error "boom"))
                  (lambda (_plan) (setq ran t)))))
      (let (result)
        (cl-letf (((symbol-function 'emanix-theme--apply-emacs)
                   (lambda (_) 'catppuccin)))
          (emanix-theme-test--recording
            (setq result (emanix/theme-set "duskthorn"))))
        (should (eq 'catppuccin result)))
      (should ran))))

(ert-deftest emanix-theme-set-returns-the-theme-even-when-side-effects-fail ()
  "The colours are the part the user sees; a failed symlink must not mask them."
  (emanix-theme-test--with-tree
    (let (result)
      (cl-letf (((symbol-function 'emanix-theme--apply-emacs) (lambda (_) 'catppuccin))
                ((symbol-function 'make-symbolic-link)
                 (lambda (&rest _) (error "read-only file system")))
                ((symbol-function 'call-process)
                 (lambda (&rest _) (error "not found"))))
        (setq result (emanix/theme-set "duskthorn")))
      (should (eq 'catppuccin result)))))

(ert-deftest emanix-theme-set-returns-nil-when-the-emacs-theme-fails-while-side-effects-still-run ()
  "A failed load must not be masked as success, and must not skip the rest."
  (emanix-theme-test--with-tree
    (let (result)
      (let ((calls (cl-letf (((symbol-function 'emanix-theme--apply-emacs) (lambda (_) nil)))
                     (emanix-theme-test--recording
                       (setq result (emanix/theme-set "duskthorn"))))))
        (should-not result)
        (should (equal "duskthorn" (emanix-theme--read (emanix-theme--state-file))))
        (should (seq-find (lambda (c) (eq (car c) :link)) calls))))))

(ert-deftest emanix-theme-apply-functions-defaults-empty ()
  "The distribution registers none of its own; this seam is the consumer's."
  (should (null (default-value 'emanix/theme-apply-functions))))

;;; The toggle.

(ert-deftest emanix-theme-toggle-uses-the-counterpart-marker ()
  (emanix-theme-test--with-tree
    (make-directory emanix/theme-state-dir t)
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (write-region "dawnthorn\n" nil (emanix-theme--last-file "light"))
    (let (switched)
      (cl-letf (((symbol-function 'emanix/theme-set)
                 (lambda (name) (setq switched name) 'stub)))
        (should (eq 'stub (emanix/theme-toggle))))
      (should (equal "dawnthorn" switched)))))

(ert-deftest emanix-theme-toggle-falls-back-to-any-opposite-variant ()
  "First toggle on a fresh machine has no counterpart marker yet."
  (emanix-theme-test--with-tree
    (make-directory emanix/theme-state-dir t)
    (write-region "dawnthorn\n" nil (emanix-theme--state-file))
    (let (switched)
      (cl-letf (((symbol-function 'emanix/theme-set)
                 (lambda (name) (setq switched name) 'stub)))
        (emanix/theme-toggle))
      (should (equal "duskthorn" switched)))))

(ert-deftest emanix-theme-toggle-ignores-a-stale-counterpart-marker ()
  "A marker naming a theme that has since been deleted must not be used."
  (emanix-theme-test--with-tree
    (make-directory emanix/theme-state-dir t)
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (write-region "deletedtheme\n" nil (emanix-theme--last-file "light"))
    (let (switched)
      (cl-letf (((symbol-function 'emanix/theme-set)
                 (lambda (name) (setq switched name) 'stub)))
        (emanix/theme-toggle))
      (should (equal "dawnthorn" switched)))))

(ert-deftest emanix-theme-toggle-returns-nil-when-there-is-no-counterpart ()
  (emanix-theme-test--with-tree
    (delete-directory (expand-file-name "dawnthorn" emanix-theme--themes-dir) t)
    (make-directory emanix/theme-state-dir t)
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (should-not (emanix/theme-toggle))))

;;; Startup convergence.

(ert-deftest emanix-theme-init-converges-when-state-is-missing ()
  "A fresh machine has no marker; the first Emacs start themes everything."
  (emanix-theme-test--with-tree
    (let ((emanix-theme--default "duskthorn")
          (switched nil))
      (cl-letf (((symbol-function 'emanix/theme-set)
                 (lambda (name) (setq switched name) 'stub)))
        (emanix/theme-init))
      (should (equal "duskthorn" switched)))))

(ert-deftest emanix-theme-init-converges-when-state-names-a-dead-theme ()
  (emanix-theme-test--with-tree
    (make-directory emanix/theme-state-dir t)
    (write-region "deletedtheme\n" nil (emanix-theme--state-file))
    (let ((emanix-theme--default "duskthorn")
          (switched nil))
      (cl-letf (((symbol-function 'emanix/theme-set)
                 (lambda (name) (setq switched name) 'stub)))
        (emanix/theme-init))
      (should (equal "duskthorn" switched)))))

(ert-deftest emanix-theme-init-only-loads-colours-when-state-is-valid ()
  "Every subsequent start: no gsettings, no relinking, no JSON rewrites."
  (emanix-theme-test--with-tree
    (make-directory emanix/theme-state-dir t)
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (let ((full nil) (loaded nil))
      (cl-letf (((symbol-function 'emanix/theme-set)
                 (lambda (name) (setq full name) 'stub))
                ((symbol-function 'emanix-theme--apply-emacs)
                 (lambda (plan) (setq loaded (plist-get plan :name)) 'stub)))
        (emanix/theme-init))
      (should-not full)
      (should (equal "duskthorn" loaded)))))

;;; The seed: the host's configured theme, not the distro default.

(ert-deftest emanix-theme-seed-name-prefers-the-hosts-configured-theme ()
  "$EMANIX_THEME carries the build-time `emanix.theme' -- ewm.nix exports it
through `environment.sessionVariables', zsh.nix through both the shell and
`systemd.user.sessionVariables'. A host whose flake sets a non-default theme
must converge on THAT, not on the distro default."
  (let ((process-environment (cons "EMANIX_THEME=duskthorn" process-environment)))
    (should (equal (emanix-theme--seed-name) "duskthorn"))))

(ert-deftest emanix-theme-seed-name-falls-back-to-the-default-when-unset ()
  "A host that has not rebuilt since the export landed behaves exactly as before.
An EMPTY value counts as unset: that is what a variable declared but never
given a value looks like from `getenv'."
  (let ((emanix-theme--default "catppuccin-mocha"))
    (let ((process-environment (cons "EMANIX_THEME=" process-environment)))
      (should (equal (emanix-theme--seed-name) "catppuccin-mocha")))
    (let ((process-environment
           (seq-remove (lambda (v) (string-prefix-p "EMANIX_THEME=" v))
                       process-environment)))
      (should (equal (emanix-theme--seed-name) "catppuccin-mocha")))))

(ert-deftest emanix-theme-init-seeds-from-the-configured-theme ()
  (emanix-theme-test--with-tree
    (let ((process-environment (cons "EMANIX_THEME=dawnthorn" process-environment))
          (emanix-theme--default "duskthorn")
          (switched nil))
      (cl-letf (((symbol-function 'emanix/theme-set)
                 (lambda (name) (setq switched name) 'stub)))
        (emanix/theme-init))
      (should (equal "dawnthorn" switched)))))

;;; The floor: startup can never leave the session unthemed.

(ert-deftest emanix-theme-init-still-enables-a-theme-with-no-theme-tree ()
  "The 2026-09-11 EWM fault: $EMANIX_THEMES_DIR never reached the login shell,
so `emanix-theme--themes-dir' pointed at a directory that does not exist. Every
plan is then nil, and an init that stopped there would hand the desktop NO
theme at all -- strictly worse than the wrong colours. It must still come out
the other side with something enabled."
  (emanix-theme-test--with-tree
    (let ((emanix-theme--themes-dir
           (expand-file-name "no-such-theme-tree" emanix-theme--themes-dir))
          (enabled-before custom-enabled-themes))
      (unwind-protect
          (progn
            (mapc #'disable-theme custom-enabled-themes)
            (emanix/theme-init)
            (should custom-enabled-themes))
        (mapc #'disable-theme custom-enabled-themes)
        (dolist (theme (reverse enabled-before))
          (ignore-errors (enable-theme theme)))))))
;;; Palette, flavour and loadable-theme logic, against fixture colors.toml files.
;;
;; `emanix-theme--apply-emacs' is stubbed everywhere above, so these are the
;; only tests that exercise what it calls.

(defconst emanix-theme-test--colors-toml
  "# GENERATED -- fixture\n[meta]\nbase = \"#ffffff\"\nmeta-only = \"nope\"\n\n[palette]\nbase = \"#101010\"\nbase2 = \"#111111\"\ntext = \"#eeeeee\"\nsurface0 = \"#202020\"\nsurface1 = \"#303030\"\nsubtext0 = \"#aaaaaa\"\n\n[tail]\ntail-only = \"nope\"\n"
  "A colors.toml in the shape lib/themes.nix's colorsToml emits.
The same key sits in [meta] with a different value, and other keys sit outside
[palette], so a reader that ignores section boundaries returns the wrong hex.")

(defun emanix-theme-test--write-colors (name content)
  "Write CONTENT as NAME's colors.toml in the fixture themes dir."
  (let ((dir (expand-file-name name emanix-theme--themes-dir)))
    (make-directory dir t)
    (write-region content nil (expand-file-name "colors.toml" dir))))

(ert-deftest emanix-theme-read-palette-value-reads-the-palette-section ()
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors "duskthorn" emanix-theme-test--colors-toml)
    (should (equal "#101010" (emanix-theme--read-palette-value "duskthorn" "base")))
    (should (equal "#202020" (emanix-theme--read-palette-value "duskthorn" "surface0")))
    ;; `base2' must not be read for `base', nor the reverse.
    (should (equal "#111111" (emanix-theme--read-palette-value "duskthorn" "base2")))))

(ert-deftest emanix-theme-read-palette-value-is-nil-outside-the-palette-section ()
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors "duskthorn" emanix-theme-test--colors-toml)
    (should-not (emanix-theme--read-palette-value "duskthorn" "meta-only"))
    (should-not (emanix-theme--read-palette-value "duskthorn" "tail-only"))
    (should-not (emanix-theme--read-palette-value "duskthorn" "no-such-key"))))

(ert-deftest emanix-theme-read-palette-value-is-nil-for-a-missing-theme-or-section ()
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors "nopalette" "[meta]\nbase = \"#ffffff\"\n")
    (should-not (emanix-theme--read-palette-value "nosuchtheme" "base"))
    (should-not (emanix-theme--read-palette-value "nopalette" "base"))))

(ert-deftest emanix-theme-palette-color-reads-the-active-theme ()
  "`emanix/theme-palette-color' returns the exact hex of the ACTIVE theme."
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors "duskthorn" emanix-theme-test--colors-toml)
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (should (equal "#202020" (emanix/theme-palette-color "surface0")))
    (should (equal "#eeeeee" (emanix/theme-palette-color "text")))))

(ert-deftest emanix-theme-palette-color-unknown-key-is-nil ()
  "An absent key returns nil rather than signalling."
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors "duskthorn" emanix-theme-test--colors-toml)
    (write-region "duskthorn\n" nil (emanix-theme--state-file))
    (should (null (emanix/theme-palette-color "no-such-palette-key")))))

(ert-deftest emanix-theme-modus-overrides-take-every-colour-from-the-palette ()
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors "duskthorn" emanix-theme-test--colors-toml)
    (should (equal (emanix-theme--modus-overrides "duskthorn")
                   '((bg-main "#101010")
                     (fg-main "#eeeeee")
                     (bg-tab-bar "#202020")
                     (bg-tab-current "#303030")
                     (bg-tab-other "#202020")
                     (bg-mode-line-active "#202020")
                     (fg-mode-line-active "#eeeeee")
                     (border-mode-line-active "#eeeeee")
                     (bg-mode-line-inactive "#202020")
                     (fg-mode-line-inactive "#aaaaaa")
                     (border-mode-line-inactive "#202020"))))))

(ert-deftest emanix-theme-modus-overrides-without-bar-colours-sets-only-main ()
  "A palette with base and text but no bar colours must not half-style the bars."
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors
     "partial" "[palette]\nbase = \"#101010\"\ntext = \"#eeeeee\"\n")
    (should (equal (emanix-theme--modus-overrides "partial")
                   '((bg-main "#101010") (fg-main "#eeeeee"))))))

(ert-deftest emanix-theme-modus-overrides-fall-back-when-colors-toml-is-unreadable ()
  (emanix-theme-test--with-tree
    (should (equal (emanix-theme--modus-overrides "high-contrast-dark")
                   '((bg-main "#0a0a0a") (fg-main "#e8e8e8"))))
    (should (equal (emanix-theme--modus-overrides "high-contrast-light")
                   '((bg-main "#f2f2f2") (fg-main "#111111"))))
    (should-not (emanix-theme--modus-overrides "no-such-theme"))))

;;; The generated Modus palette (lib/themes.nix's `modus' generator).

(defun emanix-theme-test--write-overrides (name contents)
  "Write CONTENTS as themes/NAME/emacs-overrides.el in the fixture tree."
  (write-region contents nil
                (expand-file-name (format "%s/emacs-overrides.el" name)
                                  emanix-theme--themes-dir)))

(ert-deftest emanix-theme-emacs-overrides-file-wins-over-colors-toml ()
  "The generated file is the whole palette, so it must not be merged with
or shadowed by the eleven colors.toml overrides."
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors "duskthorn" emanix-theme-test--colors-toml)
    (emanix-theme-test--write-overrides
     "duskthorn" "((bg-main \"#000001\") (keyword \"#000002\"))\n")
    (should (equal (emanix-theme--read-emacs-overrides "duskthorn")
                   '((bg-main "#000001") (keyword "#000002"))))
    (should (equal (emanix-theme--modus-overrides "duskthorn")
                   '((bg-main "#000001") (keyword "#000002"))))))

(ert-deftest emanix-theme-emacs-overrides-absent-file-falls-through ()
  "A theme directory built before the file existed still gets a palette."
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors "duskthorn" emanix-theme-test--colors-toml)
    (should-not (emanix-theme--read-emacs-overrides "duskthorn"))
    (should (equal (assq 'bg-main (emanix-theme--modus-overrides "duskthorn"))
                   '(bg-main "#101010")))))

(ert-deftest emanix-theme-emacs-overrides-malformed-file-does-not-signal ()
  "A truncated file returns nil and the fallback still renders a theme.
Nothing here may reach `emanix/theme-set', which must not error at its
caller."
  (emanix-theme-test--with-tree
    (emanix-theme-test--write-colors "duskthorn" emanix-theme-test--colors-toml)
    (emanix-theme-test--write-overrides "duskthorn" "((bg-main \"#000001\"")
    (should-not (emanix-theme--read-emacs-overrides "duskthorn"))
    (should (equal (assq 'bg-main (emanix-theme--modus-overrides "duskthorn"))
                   '(bg-main "#101010")))))

(ert-deftest emanix-theme-emacs-overrides-are-read-as-data-not-evaluated ()
  "Reading a theme tree must not run code in this Emacs.
The tree is generated, but on an EWM host this Emacs is the compositor,
so a form evaluated here would run in the process drawing the desktop.
The file below would create CANARY if it were `load'ed or `eval-buffer'ed."
  (emanix-theme-test--with-tree
    (let ((canary (make-temp-name "/tmp/emanix-override-canary-")))
      (emanix-theme-test--write-overrides
       "duskthorn"
       (format "((bg-main (write-region \"x\" nil %S)))" canary))
      (emanix-theme--read-emacs-overrides "duskthorn")
      (unwind-protect
          (should-not (file-exists-p canary))
        (ignore-errors (delete-file canary))))))

(ert-deftest emanix-theme-catppuccin-flavor-follows-the-variant-file ()
  (emanix-theme-test--with-tree
    (should (eq 'mocha (emanix-theme--catppuccin-flavor "duskthorn")))
    (should (eq 'latte (emanix-theme--catppuccin-flavor "dawnthorn")))))

(ert-deftest emanix-theme-catppuccin-flavor-ignores-the-name-when-variant-is-readable ()
  "A dark theme whose NAME contains \"latte\" is still mocha."
  (emanix-theme-test--with-tree
    (let ((dir (expand-file-name "lattecino" emanix-theme--themes-dir)))
      (make-directory dir)
      (write-region "dark\n" nil (expand-file-name "variant" dir)))
    (should (eq 'mocha (emanix-theme--catppuccin-flavor "lattecino")))))

(ert-deftest emanix-theme-catppuccin-flavor-falls-back-to-the-name-without-a-variant ()
  (emanix-theme-test--with-tree
    (should (eq 'latte (emanix-theme--catppuccin-flavor "catppuccin-latte")))
    (should (eq 'mocha (emanix-theme--catppuccin-flavor "no-such-theme")))))

(ert-deftest emanix-theme-pick-loadable-keeps-an-available-theme ()
  (cl-letf (((symbol-function 'emanix-theme--available-p) (lambda (_) t)))
    (should (eq 'wanted (emanix-theme--pick-loadable 'wanted "x")))))

(ert-deftest emanix-theme-pick-loadable-falls-back-ladder ()
  "Unavailable -> catppuccin -> the built-in Modus fallback -> nil."
  (let ((available nil))
    (cl-letf (((symbol-function 'emanix-theme--available-p)
               (lambda (theme) (memq theme available))))
      (setq available '(catppuccin modus-vivendi))
      (should (eq 'catppuccin (emanix-theme--pick-loadable 'typo "x")))
      (setq available '(modus-vivendi))
      (should (eq 'modus-vivendi (emanix-theme--pick-loadable 'typo "x")))
      (setq available nil)
      (should-not (emanix-theme--pick-loadable 'typo "x")))))
