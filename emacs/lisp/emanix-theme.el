;;; emanix-theme.el --- theme control -*- lexical-binding: t; -*-

;; The active theme is named in ~/.config/emanix/active-theme, and each
;; $EMANIX_THEMES_DIR/<name>/ directory describes one theme as data files.
;; `emanix/theme-set' switches Emacs and every themed application.

(defvar catppuccin-flavor)

;; Emacs puts its etc/themes on `custom-theme-load-path' but not on
;; `load-path', and modus-themes.el must be requireable for the overrides.
(add-to-list 'load-path (expand-file-name "themes/" data-directory))

(defgroup emanix nil
  "The emanix distribution."
  :group 'environment)

(defvar emanix/theme-state-dir "~/.config/emanix"
  "Directory holding `active-theme' and one `last-<variant>' marker each.")

(defcustom emanix/theme-apply-functions nil
  "Functions run after a theme switch, each called with the plan plist.
The plist carries :name, :dir, :variant, :emacs-theme, :links and :gtk.
A consumer registers side effects here.  A function that signals is
reported and skipped."
  :type '(repeat function)
  :group 'emanix)

(defconst emanix-theme--legacy-state-dir "~/.config/dotfiles"
  "The state directory before the rename; read once to migrate a machine.")

(defconst emanix-theme--themes-dir (getenv "EMANIX_THEMES_DIR"))
(defconst emanix-theme--default "catppuccin-mocha")

(defmacro emanix-theme--reporting (what &rest body)
  "Run BODY; report an error in step WHAT as a message and return nil."
  (declare (indent 1))
  `(condition-case err
       (progn ,@body)
     (error (message "emanix-theme: %s failed: %S" ,what err) nil)))

(defun emanix-theme--state-file ()
  "Path of the active-theme marker."
  (expand-file-name "active-theme" emanix/theme-state-dir))

(defun emanix-theme--last-file (variant)
  "Path of the last-VARIANT marker."
  (expand-file-name (concat "last-" variant) emanix/theme-state-dir))

(defun emanix-theme--read (path)
  "Return the trimmed contents of PATH, or nil if unreadable."
  ;; `file-readable-p' is also t for a directory, which then signals.
  (when (file-readable-p path)
    (ignore-errors
      (string-trim (with-temp-buffer (insert-file-contents path) (buffer-string))))))

(defun emanix-theme--read-state ()
  "Return the active theme name, migrating a legacy marker once."
  (or (emanix-theme--read (emanix-theme--state-file))
      (when-let* ((legacy (emanix-theme--read
                           (expand-file-name "active-theme"
                                             emanix-theme--legacy-state-dir))))
        (ignore-errors
          (make-directory emanix/theme-state-dir t)
          (write-region (concat legacy "\n") nil (emanix-theme--state-file)))
        legacy)))

(defun emanix-theme--modus-overrides (name)
  "Return the Modus palette override alist for theme NAME, or nil.
The file is read as data and never evaluated."
  (let ((path (expand-file-name (format "%s/emacs-overrides.el" name)
                                emanix-theme--themes-dir)))
    (when (file-readable-p path)
      (ignore-errors
        (with-temp-buffer
          (insert-file-contents path)
          (let ((form (read (current-buffer))))
            (and (consp form) form)))))))

(defun emanix-theme--catppuccin-flavor (name)
  "Return the catppuccin flavor for theme NAME, from its variant file."
  (let ((variant (emanix-theme--read
                  (expand-file-name (format "%s/variant" name)
                                    emanix-theme--themes-dir))))
    (cond
     ((equal variant "light") 'latte)
     ((equal variant "dark") 'mocha)
     (t (if (string-match-p "latte" name) 'latte 'mocha)))))

(defun emanix-theme--active-name ()
  "Name of the active theme."
  (or (emanix-theme--read-state) emanix-theme--default))

(defun emanix-theme--emacs-theme (name)
  "Emacs theme symbol for theme NAME."
  (intern (or (emanix-theme--read
               (expand-file-name (format "%s/emacs-theme" name)
                                 emanix-theme--themes-dir))
              "catppuccin")))

(defun emanix-theme--parse-gtk-conf (path)
  "Parse PATH, a KEY=VALUE file, into an alist of strings."
  (when (file-readable-p path)
    (with-temp-buffer
      (insert-file-contents path)
      (let (out)
        (goto-char (point-min))
        (while (re-search-forward "^\\([A-Z_]+\\)=\\(.*\\)$" nil t)
          (push (cons (match-string 1) (string-trim (match-string 2))) out))
        (nreverse out)))))

(defun emanix-theme--link-plan (name dir)
  "Return the (SOURCE . TARGET) symlinks for theme NAME in DIR.
Sources that do not exist are dropped."
  (seq-filter
   (lambda (pair) (file-exists-p (car pair)))
   (list
    (cons (expand-file-name (format "~/.config/ghostty/themes/%s.conf" name))
          (expand-file-name "~/.config/ghostty/theme.conf"))
    (cons (expand-file-name "btop.theme" dir)
          (expand-file-name "~/.config/btop/themes/active.theme"))
    (cons (expand-file-name "swaylock.conf" dir)
          (expand-file-name "~/.config/swaylock/config")))))

(defun emanix-theme--plan (name)
  "Describe the switch to theme NAME as a plist, or nil if NAME is unusable.
Writes nothing and never signals."
  (emanix-theme--reporting (format "plan for %S" name)
    (let* ((dir (expand-file-name name emanix-theme--themes-dir))
           (variant (emanix-theme--read (expand-file-name "variant" dir))))
      (when (and (file-directory-p dir) (member variant '("dark" "light")))
        (list :name name
              :dir dir
              :variant variant
              :emacs-theme (emanix-theme--emacs-theme name)
              :links (emanix-theme--link-plan name dir)
              :gtk (emanix-theme--parse-gtk-conf
                    (expand-file-name "gtk.conf" dir)))))))

(defun emanix-theme--apply-emacs (plan)
  "Load PLAN's Emacs theme, or modus-vivendi when that one is unavailable.
Return the theme symbol enabled, or nil.  Never signals."
  (emanix-theme--reporting "apply-emacs"
    (let* ((name (plist-get plan :name))
           (wanted (plist-get plan :emacs-theme))
           (theme (if (memq wanted (custom-available-themes))
                      wanted
                    'modus-vivendi)))
      (setq modus-themes-common-palette-overrides
            (emanix-theme--modus-overrides name))
      (when (eq theme 'catppuccin)
        (setq catppuccin-flavor (emanix-theme--catppuccin-flavor name)))
      (mapc #'disable-theme custom-enabled-themes)
      (load-theme theme :no-confirm)
      theme)))

(defun emanix-theme--write-state (plan)
  "Record PLAN as the active theme and as the last of its variant."
  (emanix-theme--reporting "write-state"
    (make-directory emanix/theme-state-dir t)
    (let ((name (plist-get plan :name)))
      (write-region (concat name "\n") nil (emanix-theme--state-file))
      (write-region (concat name "\n") nil
                    (emanix-theme--last-file (plist-get plan :variant))))))

(defun emanix-theme--apply-links (plan)
  "Create every symlink in PLAN."
  (pcase-dolist (`(,source . ,target) (plist-get plan :links))
    (emanix-theme--reporting (format "link %s" target)
      (make-directory (file-name-directory target) t)
      (make-symbolic-link source target :ok-if-already-exists))))

(defun emanix-theme--apply-gtk (plan)
  "Apply PLAN's gtk.conf values through gsettings."
  (pcase-dolist (`(,var . ,key) '(("COLOR_SCHEME" . "color-scheme")
                                  ("GTK_THEME"    . "gtk-theme")))
    (when-let* ((value (alist-get var (plist-get plan :gtk) nil nil #'equal)))
      (emanix-theme--reporting "gsettings"
        (call-process "gsettings" nil nil nil
                      "set" "org.gnome.desktop.interface" key value)))))

(defun emanix/theme-set (name)
  "Switch the running session to theme NAME, everywhere.
Return the Emacs theme symbol enabled, or nil if NAME is unknown or nothing
could be loaded.  Never signals; a failed side effect is reported."
  (interactive
   (list (completing-read
          "Theme: "
          (and emanix-theme--themes-dir
               (file-directory-p emanix-theme--themes-dir)
               (directory-files emanix-theme--themes-dir nil "\\`[^.]"))
          nil t)))
  (if-let* ((plan (emanix-theme--plan name)))
      (let ((theme (emanix-theme--apply-emacs plan)))
        (emanix-theme--write-state plan)
        (emanix-theme--apply-links plan)
        (emanix-theme--apply-gtk plan)
        (dolist (f emanix/theme-apply-functions)
          (emanix-theme--reporting f (funcall f plan)))
        ;; ghostty re-reads its config on SIGUSR2; the others on next start.
        (emanix-theme--reporting "reload"
          (call-process "pkill" nil nil nil "-SIGUSR2" "ghostty"))
        theme)
    (message "emanix-theme: no such theme %S in %s"
             name emanix-theme--themes-dir)
    nil))

(defun emanix-theme--seed-name ()
  "The host's configured theme ($EMANIX_THEME), else the default."
  (let ((configured (getenv "EMANIX_THEME")))
    (if (and configured (not (equal configured ""))) configured
      emanix-theme--default)))

(defun emanix/theme-init ()
  "Apply the active theme at startup.  Never signals.
A valid marker loads only the Emacs theme.  A missing or dead marker
switches the whole machine to `emanix-theme--seed-name'."
  (let* ((recorded (emanix-theme--read-state))
         (plan (and recorded (emanix-theme--plan recorded))))
    (or (if plan
            (emanix-theme--apply-emacs plan)
          (emanix/theme-set (emanix-theme--seed-name)))
        ;; No usable theme tree: still end with colours.
        (ignore-errors (load-theme 'modus-vivendi :no-confirm)))))

(defun emanix-theme--themes-of-variant (variant)
  "Names of every theme in the tree whose variant is VARIANT."
  (when (and emanix-theme--themes-dir
             (file-directory-p emanix-theme--themes-dir))
    (seq-filter
     (lambda (name)
       (equal variant (emanix-theme--read
                       (expand-file-name (format "%s/variant" name)
                                         emanix-theme--themes-dir))))
     (directory-files emanix-theme--themes-dir nil "\\`[^.]"))))

;;;###autoload
(defun emanix/theme-toggle ()
  "Flip between the last-used dark theme and the last-used light one.
A marker naming a deleted theme is ignored for any theme of that variant."
  (interactive)
  (let* ((active (emanix-theme--active-name))
         (plan (emanix-theme--plan active))
         (variant (or (plist-get plan :variant) "dark"))
         (other (if (equal variant "dark") "light" "dark"))
         (marked (emanix-theme--read (emanix-theme--last-file other)))
         (target (if (and marked (emanix-theme--plan marked))
                     marked
                   (car (emanix-theme--themes-of-variant other)))))
    (if target
        (emanix/theme-set target)
      (message "emanix-theme: no %s theme in %s"
               other emanix-theme--themes-dir)
      nil)))

(provide 'emanix-theme)
;;; emanix-theme.el ends here
