;;; emanix-ewm-test.el --- ERT tests -*- lexical-binding: t; -*-

;; The three subprocesses are stubbed and the choice is injected.

(require 'ert)
(require 'cl-lib)
(require 'emanix-ewm-screenshot)

(defvar emanix-ewm-test--calls nil
  "Recorded subprocess calls, newest first, as (PROGRAM INFILE . ARGS).")
(defvar emanix-ewm-test--geometry "10,20 300x400"
  "What the slurp stub writes to stdout; nil means the user cancelled.")
(defvar emanix-ewm-test--slurp-status 0
  "Exit status the slurp stub returns. Non-zero is how slurp reports a cancel.")
(defvar emanix-ewm-test--grim-status 0
  "Exit status the grim stub returns.")
(defvar emanix-ewm-test--action ?s
  "What the choice stub returns.")

(defun emanix-ewm-test--call-process (program &optional infile _dest _display &rest args)
  "A `call-process' that obeys the three stubs and records every call."
  (push (cons program (cons infile args)) emanix-ewm-test--calls)
  (pcase program
    ("slurp" (when (eq _dest t) (insert (or emanix-ewm-test--geometry "")))
     emanix-ewm-test--slurp-status)
    ;; grim writes its last argument's file; a PNG payload is not needed.
    ("grim" (with-temp-file (car (last args)) (insert "PNG")) emanix-ewm-test--grim-status)
    (_ 0)))

(defmacro emanix-ewm-test--stub (&rest body)
  "Run BODY with subprocesses and the capture choice stubbed."
  (declare (indent 0))
  `(let ((emanix-ewm-test--calls nil)
         (emanix-ewm-test--geometry "10,20 300x400")
         (emanix-ewm-test--slurp-status 0)
         (emanix-ewm-test--grim-status 0)
         (emanix-ewm-test--action ?s))
     (cl-letf (((symbol-function 'call-process) #'emanix-ewm-test--call-process)
               ((symbol-function 'emanix/ewm--choose-action)
                (lambda () emanix-ewm-test--action)))
       ,@body)))

(defun emanix-ewm-test--call (program)
  "The most recent recorded call of PROGRAM, or nil."
  (assoc program emanix-ewm-test--calls))

(defun emanix-ewm-test--infile (program)
  "The INFILE of PROGRAM's most recent call."
  (nth 1 (emanix-ewm-test--call program)))

(defun emanix-ewm-test--args (program)
  "The ARGS of PROGRAM's most recent call."
  (nthcdr 2 (emanix-ewm-test--call program)))

(defun emanix-ewm-test--pngs (dir)
  "The PNG names sitting in DIR."
  (directory-files dir nil "\\.png\\'"))

(defmacro emanix-ewm-test--with-shots-dir (dir &rest body)
  "Run BODY with DIR bound to a fresh screenshot directory, then delete it."
  (declare (indent 1))
  `(let* ((,dir (make-temp-file "emanix-shots-" t))
          (emanix/screenshot-directory ,dir))
     (unwind-protect (progn ,@body)
       (delete-directory ,dir t))))

(ert-deftest emanix-ewm-screenshot-region-is-slurped-and-saved ()
  "A region capture runs slurp then grim -g, and save lands it in the directory."
  (emanix-ewm-test--stub
    (emanix-ewm-test--with-shots-dir dir
      (emanix/ewm-screenshot)
      (should (emanix-ewm-test--call "slurp"))
      (should (equal (seq-take (emanix-ewm-test--args "grim") 2)
                     '("-g" "10,20 300x400")))
      (should (= 1 (length (emanix-ewm-test--pngs dir))))
      (should (string-prefix-p (file-name-as-directory dir) (car kill-ring))))))

(ert-deftest emanix-ewm-screenshot-copy-leaves-no-file-and-clears-the-temp ()
  "Copy hands the temp file to wl-copy as PNG, then deletes the temp."
  (emanix-ewm-test--stub
    (emanix-ewm-test--with-shots-dir dir
      (let ((emanix-ewm-test--action ?c))
        (emanix/ewm-screenshot)
        (let ((temp (emanix-ewm-test--infile "wl-copy")))
          (should temp)
          (should (equal (emanix-ewm-test--args "wl-copy") '("--type" "image/png")))
          (should (string-suffix-p ".png" temp))
          (should-not (file-exists-p temp)))
        (should-not (emanix-ewm-test--pngs dir))))))

(ert-deftest emanix-ewm-screenshot-both-saves-the-copied-file ()
  "Both saves first; the clipboard holds the saved path, not the temp."
  (emanix-ewm-test--stub
    (emanix-ewm-test--with-shots-dir dir
      (let ((emanix-ewm-test--action ?b))
        (emanix/ewm-screenshot)
        (should (= 1 (length (emanix-ewm-test--pngs dir))))
        (should (string-prefix-p (file-name-as-directory dir)
                                 (emanix-ewm-test--infile "wl-copy")))
        (should (equal (car kill-ring) (emanix-ewm-test--infile "wl-copy")))))))

(ert-deftest emanix-ewm-screenshot-full-skips-slurp-and-region ()
  "Whole-output capture never calls slurp and passes grim no geometry."
  (emanix-ewm-test--stub
    (emanix-ewm-test--with-shots-dir dir
      (emanix/ewm-screenshot t)
      (should-not (emanix-ewm-test--call "slurp"))
      (should (= 1 (length (emanix-ewm-test--args "grim")))))))

(ert-deftest emanix-ewm-screenshot-cancelled-selection-does-nothing ()
  "A cancelled slurp (non-zero exit, or empty output) never runs grim."
  (emanix-ewm-test--stub
    (let ((emanix-ewm-test--slurp-status 1))
      (emanix/ewm-screenshot)
      (should (emanix-ewm-test--call "slurp"))
      (should-not (emanix-ewm-test--call "grim"))))
  (emanix-ewm-test--stub
    (let ((emanix-ewm-test--geometry nil))
      (emanix/ewm-screenshot)
      (should (emanix-ewm-test--call "slurp"))
      (should-not (emanix-ewm-test--call "grim")))))

(ert-deftest emanix-ewm-screenshot-quit-at-the-prompt-clears-the-temp ()
  "C-g at the prompt still deletes the temp PNG.
`should-error' does not catch `quit', hence the `condition-case'."
  (emanix-ewm-test--stub
    (let ((temp (make-temp-file "emanix-ewm-test-" nil ".png")))
      (cl-letf (((symbol-function 'make-temp-file) (lambda (&rest _) temp))
                ((symbol-function 'emanix/ewm--choose-action)
                 (lambda () (signal 'quit nil))))
        (should (eq 'quit (condition-case nil
                              (progn (emanix/ewm-screenshot) 'no-quit)
                            (quit 'quit)))))
      (should-not (file-exists-p temp)))))

(ert-deftest emanix-ewm-screenshot-grim-failure-signals-and-clears-the-temp ()
  "A failed grim raises a user-error and does not leave the temp behind."
  (emanix-ewm-test--stub
    (emanix-ewm-test--with-shots-dir dir
      (let ((emanix-ewm-test--grim-status 1))
        (let ((temp (make-temp-file "emanix-ewm-test-" nil ".png")))
          (cl-letf (((symbol-function 'make-temp-file) (lambda (&rest _) temp)))
            (should-error (emanix/ewm-screenshot) :type 'user-error))
          (should-not (file-exists-p temp)))))))

(ert-deftest emanix-ewm-screenshot-cancel-at-the-prompt-saves-nothing ()
  "The prompt's cancel key discards the capture."
  (emanix-ewm-test--stub
    (emanix-ewm-test--with-shots-dir dir
      (let ((emanix-ewm-test--action ?q))
        (emanix/ewm-screenshot)
        (should-not (emanix-ewm-test--call "wl-copy"))
        (should-not (emanix-ewm-test--pngs dir))))))

;;; Process names and slot numbers

(require 'emanix-ewm-slots)
;; Loading the session glue starts swayidle and a retry ladder of timers.
(cl-letf (((symbol-function 'executable-find) #'ignore)
          ((symbol-function 'run-at-time) #'ignore))
  (require 'emanix-ewm))
(declare-function emanix/ewm--spawn-name "emanix-ewm")

(ert-deftest emanix-ewm-spawn-name-reads-both-call-shapes ()
  "`make-process' names the process in a plist, `start-process' names it first.
A `start-process' call of even length is not taken for a plist."
  (should (equal "emanix-modeline-wpctl"
                 (emanix/ewm--spawn-name
                  '(:name "emanix-modeline-wpctl" :command ("wpctl")))))
  (should (equal "ghostty" (emanix/ewm--spawn-name '("ghostty" nil "ghostty"))))
  (should (equal "firefox"
                 (emanix/ewm--spawn-name '("firefox" nil "firefox" "--new-window"))))
  (should-not (emanix/ewm--spawn-name nil)))

(ert-deftest emanix-ewm-fill-slots-gives-each-frame-its-own-number ()
  "An untagged frame takes the lowest number that no frame on the output holds."
  (should (equal '(1 2 3) (emanix/ewm--fill-slots '(nil nil nil))))
  (should (equal '(1 3 2) (emanix/ewm--fill-slots '(1 3 nil))))
  (should (equal '(2 1 3 4) (emanix/ewm--fill-slots '(2 nil nil 4))))
  (should (equal '(5 1) (emanix/ewm--fill-slots '(5 nil))))
  (should-not (emanix/ewm--fill-slots nil)))

(ert-deftest emanix-ewm-adopt-slots-tags-what-the-tab-bar-shows ()
  "An untagged frame is adopted under the number its tab-bar item carries."
  (let ((frame (selected-frame)))
    (cl-letf (((symbol-function 'ewm--strip-frames) (lambda (_output) (list frame)))
              ((symbol-function 'ewm--focused-frame) (lambda () frame)))
      (unwind-protect
          (progn
            (set-frame-parameter frame 'ewm-output "test-output")
            (should (eq 'ewm-slot-1 (car (car (emanix/ewm-tab-bar-slots)))))
            (emanix/ewm--adopt-slots "test-output")
            (should (eql 1 (frame-parameter frame 'emanix/ewm-slot)))
            (set-frame-parameter frame 'emanix/ewm-slot 4)
            (should (eq 'ewm-slot-4 (car (car (emanix/ewm-tab-bar-slots))))))
        (set-frame-parameter frame 'ewm-output nil)
        (set-frame-parameter frame 'emanix/ewm-slot nil)))))

;;; Host clipboard bridge

(require 'emanix-ewm-clipboard)

(defmacro emanix-ewm-test--host-clipboard (host-text &rest body)
  "Run BODY nested under host wayland-0 whose clipboard holds HOST-TEXT."
  (declare (indent 1))
  `(let ((initial-environment '("WAYLAND_DISPLAY=wayland-0"))
         (process-environment '("WAYLAND_DISPLAY=wayland-1"))
         (emanix/ewm-clipboard--last nil)
         (kill-ring nil))
     (cl-letf (((symbol-function 'call-process)
                (lambda (&rest _) (insert ,host-text) 0)))
       ,@body)))

(ert-deftest emanix-ewm-clipboard-host-only-when-nested ()
  "The host is the start-up display, and only when EWM serves another one."
  (let ((initial-environment '("WAYLAND_DISPLAY=wayland-0"))
        (process-environment '("WAYLAND_DISPLAY=wayland-1")))
    (should (equal (emanix/ewm-clipboard--host) "wayland-0")))
  (let ((initial-environment '("TERM=linux"))
        (process-environment '("WAYLAND_DISPLAY=wayland-1")))
    (should-not (emanix/ewm-clipboard--host))))

(ert-deftest emanix-ewm-clipboard-paste-returns-new-text-once ()
  "New host text is returned once; a repeat of it is not."
  (emanix-ewm-test--host-clipboard "from-host"
    (should (equal (emanix/ewm-clipboard-paste) "from-host"))
    (should-not (emanix/ewm-clipboard-paste))))

(ert-deftest emanix-ewm-clipboard-paste-skips-own-kill ()
  "Text Emacs itself put on the host is not pasted back as new."
  (emanix-ewm-test--host-clipboard "killed-here"
    (setq kill-ring '("killed-here"))
    (should-not (emanix/ewm-clipboard-paste))))

(provide 'emanix-ewm-test)
;;; emanix-ewm-test.el ends here
