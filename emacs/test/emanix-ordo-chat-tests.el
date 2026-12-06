;;; emanix-ordo-chat-tests.el --- Tests for the ordo chat glue -*- lexical-binding: t; -*-
;;
;; ordo is not on `load-path' here, so everything ordo provides is stubbed.
;; Run by checks/ordo-chat-glue.nix on every `nix flake check'.

(require 'ert)
;; `cl-letf' (the stubbing below) is cl-lib's, not a subr. ert happens to pull
;; cl-lib in today; requiring it explicitly keeps these tests from depending
;; on that.
(require 'cl-lib)
(require 'emanix-ordo-chat)

(defmacro emanix/ordo-chat-test--with-file (var contents &rest body)
  "Bind VAR to a temp file containing CONTENTS and run BODY."
  (declare (indent 2))
  `(let ((,var (make-temp-file "emanix-ordo-chat-test-" nil ".txt" ,contents)))
     (unwind-protect (progn ,@body)
       (dolist (b (buffer-list))
         (when (equal (buffer-file-name b) ,var)
           (with-current-buffer b (set-buffer-modified-p nil))
           (kill-buffer b)))
       (delete-file ,var))))

;; The hook hands over the chat buffer's `default-directory', which is
;; wherever the session started. A session started from $HOME would therefore
;; force-save every modified buffer under $HOME on every prompt.
(ert-deftest emanix/ordo-chat-save-project-buffers-refuses-broad-roots ()
  (emanix/ordo-chat-test--with-file f "a\n"
    (with-current-buffer (find-file-noselect f)
      (goto-char (point-max))
      (insert "edited\n"))
    (should-not (emanix/ordo-chat--save-project-buffers "/"))
    (should (emanix/ordo-chat--save-root-too-broad-p
             (file-name-as-directory (expand-file-name "~"))))
    (with-current-buffer (find-buffer-visiting f)
      (should (buffer-modified-p)))))

;; Scoping matters: a chat buffer's `default-directory' is one project, and
;; saving every modified buffer in the session would commit unrelated work.
;; The two files must therefore live in genuinely different directories --
;; sharing $TMPDIR would let a broken implementation pass.
(ert-deftest emanix/ordo-chat-save-project-buffers-saves-only-under-root ()
  (let* ((root (make-temp-file "emanix-ordo-chat-root-" t))
         (inside (expand-file-name "inside.txt" root))
         (outside (make-temp-file "emanix-ordo-chat-outside-" nil ".txt" "b\n")))
    (unwind-protect
        (progn
          (write-region "a\n" nil inside)
          (dolist (f (list inside outside))
            (with-current-buffer (find-file-noselect f)
              (goto-char (point-max))
              (insert "edited\n")))
          (let ((saved (emanix/ordo-chat--save-project-buffers root)))
            (should (member inside saved))
            (should-not (member outside saved)))
          (with-current-buffer (find-file-noselect inside)
            (should-not (buffer-modified-p)))
          ;; The buffer outside the root must still be dirty and unwritten.
          (with-current-buffer (find-file-noselect outside)
            (should (buffer-modified-p))))
      (dolist (f (list inside outside))
        (when-let* ((b (find-buffer-visiting f)))
          (with-current-buffer b (set-buffer-modified-p nil))
          (kill-buffer b)))
      (delete-directory root t)
      (delete-file outside))))

;; The glue reads sessions through ordo's public functions only, so they are
;; stubbed. A session is stood in for by a symbol.
(ert-deftest emanix/ordo-chat-bottom-bar-shows-title-and-cost ()
  (let ((chat (generate-new-buffer " *emanix-ordo-chat-test*")))
    (unwind-protect
        (cl-letf (((symbol-function 'derived-mode-p)
                   (lambda (&rest modes) (memq 'ordo-chat-mode (flatten-tree modes))))
                  ((symbol-function 'ordo-session-all) (lambda () '(mine)))
                  ((symbol-function 'ordo-chat-buffer) (lambda (_) chat))
                  ((symbol-function 'ordo-session-title) (lambda (_) "fix it"))
                  ((symbol-function 'ordo-session-usage-summary)
                   (lambda (_) '(:used 1 :size 2 :cost 0.5 :currency "USD"))))
          (with-current-buffer chat
            (should (equal (substring-no-properties
                            (emanix/ordo-chat--bottom-bar-status))
                           "  Session: fix it  Cost: USD0.500"))))
      (kill-buffer chat))))

(provide 'emanix-ordo-chat-tests)
;;; emanix-ordo-chat-tests.el ends here
