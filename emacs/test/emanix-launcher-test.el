;;; emanix-launcher-test.el --- ERT tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'emanix-launcher)

(defun emanix-launcher-test--write (data-dir file &rest lines)
  "Write the desktop entry FILE, holding LINES, under DATA-DIR/applications."
  (let ((dir (expand-file-name "applications" data-dir)))
    (make-directory dir t)
    (write-region (concat "[Desktop Entry]\nType=Application\n"
                          (string-join lines "\n") "\n")
                  nil (expand-file-name file dir) nil 'quiet)))

(ert-deftest emanix-launcher-entries-follow-the-xdg-data-path ()
  "Entries come from XDG_DATA_HOME, then XDG_DATA_DIRS in order.
A hidden entry, and one that needs a terminal, are left out."
  (let* ((home (make-temp-file "emanix-launcher-home" t))
         (sys (make-temp-file "emanix-launcher-sys" t))
         (process-environment
          (append (list (concat "XDG_DATA_HOME=" home)
                        (concat "XDG_DATA_DIRS=" sys ":/nonexistent-emanix-path"))
                  process-environment)))
    (unwind-protect
        (progn
          (emanix-launcher-test--write home "editor.desktop"
                                       "Name=Editor" "Exec=mine %F")
          (emanix-launcher-test--write sys "editor.desktop"
                                       "Name=Editor" "Exec=theirs")
          (emanix-launcher-test--write sys "browser.desktop"
                                       "Name=Browser" "Exec=browser %u")
          (emanix-launcher-test--write sys "gone.desktop"
                                       "Name=Gone" "Exec=gone" "Hidden=true")
          (emanix-launcher-test--write sys "helper.desktop"
                                       "Name=Helper" "Exec=helper" "NoDisplay=true")
          (emanix-launcher-test--write sys "top.desktop"
                                       "Name=Top" "Exec=top" "Terminal=true")
          (should (equal (emanix/launcher--entries)
                         '(("Editor" . "mine %F") ("Browser" . "browser %u")))))
      (delete-directory home t)
      (delete-directory sys t))))

;;; emanix-launcher-test.el ends here
