;;; emanix-welcome-test.el --- ERT tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'cl-lib)
(require 'emanix-welcome)

(ert-deftest emanix-welcome-dismissed-file-honours-xdg ()
  "The dismissal marker follows XDG_STATE_HOME when it is set."
  (let ((process-environment (cons "XDG_STATE_HOME=/tmp/xdgstate" process-environment)))
    (should (equal "/tmp/xdgstate/emanix/welcome-dismissed"
                   (emanix-welcome--dismissed-file)))))

(ert-deftest emanix-welcome-dismissed-file-falls-back-under-home ()
  "Without XDG_STATE_HOME it falls back to ~/.local/state, never an absolute
/home/<user> literal."
  (let ((process-environment
         (cons "XDG_STATE_HOME=" (cons "HOME=/tmp/fakehome" process-environment))))
    (should (equal "/tmp/fakehome/.local/state/emanix/welcome-dismissed"
                   (emanix-welcome--dismissed-file)))))

(ert-deftest emanix-welcome-config-repo-detects-a-flake ()
  "A directory needs BOTH flake.nix and .git to count as a config repo:
flake.nix alone (e.g. an un-git-inited /etc/nixos, C4) does not."
  (let* ((dir (make-temp-file "emanix-welcome-test" t)))
    (unwind-protect
        (progn
          (should-not (emanix-welcome--config-repo (list dir)))
          (write-region "" nil (expand-file-name "flake.nix" dir))
          (should-not (emanix-welcome--config-repo (list dir)))
          (make-directory (expand-file-name ".git" dir))
          (should (equal dir (emanix-welcome--config-repo (list dir)))))
      (delete-directory dir t))))

(ert-deftest emanix-welcome-config-repo-returns-the-first-hit ()
  "Candidates are tried in order, so a consumer's path wins over the generated one."
  (let* ((a (make-temp-file "emanix-welcome-a" t))
         (b (make-temp-file "emanix-welcome-b" t)))
    (unwind-protect
        (progn
          (write-region "" nil (expand-file-name "flake.nix" a))
          (make-directory (expand-file-name ".git" a))
          (write-region "" nil (expand-file-name "flake.nix" b))
          (make-directory (expand-file-name ".git" b))
          (should (equal a (emanix-welcome--config-repo (list a b)))))
      (delete-directory a t)
      (delete-directory b t))))

(ert-deftest emanix-welcome-default-candidates-reject-a-bare-flake ()
  "The DEFAULT candidate list -- not an override -- must not treat a
directory holding flake.nix but no .git as a config repo.

Every other test in this file either passes CANDIDATES explicitly or
let-binds `emanix-welcome-repo-candidates', so the real default (computed
from $HOME and $EMANIX_DOTFILES when the library loads) is never exercised
elsewhere. That is exactly how C4 hid: an un-git-inited /etc/nixos -- which
an interactive install always populates with a flake.nix -- is
unconditionally in the default list, and no test ever looked at the default
list to notice it read as a config repo before `emanix-init' ever ran.

This reloads the library under a controlled $HOME so the default candidate
list is recomputed against a directory this test controls, then calls
`emanix-welcome--config-repo' with NO argument -- exercising
`emanix-welcome-repo-candidates' itself, not a stand-in for it."
  (let* ((home (make-temp-file "emanix-welcome-home" t))
         (flakedir (expand-file-name "flake" home)))
    (unwind-protect
        (progn
          (make-directory flakedir t)
          (write-region "" nil (expand-file-name "flake.nix" flakedir))
          (let ((process-environment
                 (append (list (concat "HOME=" home) "EMANIX_DOTFILES=")
                         process-environment)))
            (unload-feature 'emanix-welcome t)
            (require 'emanix-welcome)
            (should-not (emanix-welcome--config-repo))))
      (unload-feature 'emanix-welcome t)
      (require 'emanix-welcome)
      (delete-directory home t))))

(ert-deftest emanix-welcome-renders-without-a-repo ()
  "With no config repo the buffer offers to create one."
  (let ((emanix-welcome-repo-candidates (list "/nonexistent-emanix-path")))
    (emanix-welcome)
    (with-current-buffer "*emanix-welcome*"
      (should (string-match-p "no config repo" (buffer-string)))
      (should (string-match-p "emanix.net" (buffer-string)))
      ;; Pins the fix for a brief bug where this hint was built as a bare
      ;; (if repo "" "...") statement whose string result was discarded
      ;; instead of being passed to `insert', so it never appeared.
      (should (string-match-p "\\[i\\] create a config repo" (buffer-string))))
    (kill-buffer "*emanix-welcome*")))

(ert-deftest emanix-welcome-renders-with-a-repo ()
  "With a config repo present, the [i] hint is not offered."
  (let* ((dir (make-temp-file "emanix-welcome-repo-test" t)))
    (unwind-protect
        (progn
          (write-region "" nil (expand-file-name "flake.nix" dir))
          (make-directory (expand-file-name ".git" dir))
          (let ((emanix-welcome-repo-candidates (list dir)))
            (emanix-welcome)
            (with-current-buffer "*emanix-welcome*"
              (should (string-match-p (regexp-quote dir) (buffer-string)))
              (should-not (string-match-p "\\[i\\] create a config repo" (buffer-string))))
            (kill-buffer "*emanix-welcome*")))
      (delete-directory dir t))))

(defun emanix-welcome-test--render (ewm)
  "Return the welcome text as rendered with the `ewm' feature set to EWM."
  (let ((emanix-welcome-repo-candidates (list "/nonexistent-emanix-path"))
        (saved features))
    (unwind-protect
        (progn
          (setq features (if ewm (cons 'ewm saved) (remq 'ewm saved)))
          (emanix-welcome)
          (prog1 (with-current-buffer "*emanix-welcome*" (buffer-string))
            (kill-buffer "*emanix-welcome*")))
      (setq features saved))))

(ert-deftest emanix-welcome-without-ewm-shows-no-super-key ()
  "A host without EWM has no super keys, so the buffer must not teach them.
The keys that are bound on every host are still shown."
  (let ((text (emanix-welcome-test--render nil)))
    (should-not (string-match-p "s-<return>" text))
    (should-not (string-match-p "\\_<s-" text))
    (dolist (key '("C-c t" "C-x g" "C-c z"))
      (should (string-match-p (regexp-quote key) text)))))

(ert-deftest emanix-welcome-with-ewm-shows-the-super-keys ()
  "Under EWM the buffer shows the compositor's keys beside the common ones."
  (let ((text (emanix-welcome-test--render t)))
    (should (string-match-p "s-<return>" text))
    (should (string-match-p "C-c t" text))))

(ert-deftest emanix-welcome-names-the-terminal-the-key-opens ()
  "The C-c t row names the backend the key runs, on both layouts.
A build without ghostel must not advertise ghostel."
  (require 'emanix-terminal)
  (dolist (ewm '(nil t))
    (dolist (backend '(ghostel eat ansi-term))
      (cl-letf (((symbol-function 'emanix/terminal-backend) (lambda () backend)))
        (let ((text (emanix-welcome-test--render ewm)))
          (should (string-match-p
                   (format "C-c t   %s$" (regexp-quote (symbol-name backend)))
                   text))
          (unless (eq backend 'ghostel)
            (should-not (string-match-p "ghostel" text))))))))

(ert-deftest emanix-welcome-terminal-name-without-the-chooser ()
  "Without emanix-terminal loaded the row still renders, generically."
  (cl-letf (((symbol-function 'emanix/terminal-backend) nil))
    (should (equal "terminal" (emanix-welcome--terminal-name)))))

;;; emanix-welcome-test.el ends here
