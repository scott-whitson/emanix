;;; emanix-modeline-test.el --- ERT tests -*- lexical-binding: t; -*-
(require 'ert)
(require 'cl-lib)
(require 'emanix-modeline)

(defmacro emanix-modeline-test--rendering (&rest body)
  "Run BODY with every system-reading segment stubbed to a fixed value.
The nix build sandbox has no /proc or /sys."
  (declare (indent 0))
  `(let ((emanix/modeline--wifi-status nil)
         (emanix/modeline-extra-segments nil))
     (cl-letf (((symbol-function 'emanix/modeline--volume-segment) (lambda () "vol"))
               ((symbol-function 'emanix/modeline--cpu)            (lambda () 0))
               ((symbol-function 'emanix/modeline--ram)            (lambda () 0))
               ((symbol-function 'emanix/modeline--gpu)            (lambda () nil))
               ((symbol-function 'emanix/modeline--clock)          (lambda () "CLOCK"))
               ((symbol-function 'emanix/modeline--battery)        (lambda () nil)))
       ,@body)))

(ert-deftest emanix-modeline-renders-extra-segments-and-drops-nil-ones ()
  "An extra segment contributes its string; a nil one leaves no separator."
  (emanix-modeline-test--rendering
    (let ((emanix/modeline-extra-segments
           (list (lambda () nil) (lambda () "shown"))))
      (emanix/modeline--render)
      (should (equal emanix/modeline-status "shown   vol   CLOCK")))))

(ert-deftest emanix-modeline-orders-wifi-extras-volume-battery-clock ()
  "Extras follow the system group; volume, battery and clock stay right."
  (emanix-modeline-test--rendering
    (let ((emanix/modeline-extra-segments (list (lambda () "MARKER")))
          (emanix/modeline--wifi-status "wifi✗"))
      (cl-letf (((symbol-function 'emanix/modeline--battery) (lambda () "BATT")))
        (emanix/modeline--render)
        (should (equal emanix/modeline-status
                       "wifi✗   MARKER   vol   BATT   CLOCK"))))))

(ert-deftest emanix-modeline-survives-a-signalling-extra-segment ()
  "A consumer segment that signals is dropped, not propagated."
  (emanix-modeline-test--rendering
    (let ((emanix/modeline-extra-segments
           (list (lambda () (error "boom")) (lambda () "survivor"))))
      (emanix/modeline--render)
      (should (equal emanix/modeline-status "survivor   vol   CLOCK")))))

(ert-deftest emanix-modeline-cpu-ram-and-gpu-appear-only-under-load ()
  "A segment shows only above `emanix/modeline-threshold', not at it."
  (emanix-modeline-test--rendering
    (let ((emanix/modeline-threshold 75))
      (cl-letf (((symbol-function 'emanix/modeline--cpu) (lambda () 75))
                ((symbol-function 'emanix/modeline--ram) (lambda () 75))
                ((symbol-function 'emanix/modeline--gpu) (lambda () 75)))
        (emanix/modeline--render)
        (should (equal emanix/modeline-status "vol   CLOCK")))
      (cl-letf (((symbol-function 'emanix/modeline--cpu) (lambda () 76))
                ((symbol-function 'emanix/modeline--ram) (lambda () 76))
                ((symbol-function 'emanix/modeline--gpu) (lambda () 76)))
        (emanix/modeline--render)
        (should (equal emanix/modeline-status
                       "cpu 76%   ram 76%   gpu 76%   vol   CLOCK"))))))

(ert-deftest emanix-modeline-wifi-segment-maps-operstate ()
  "Associated renders nothing; anything else, a truncated read included, renders the marker."
  (should (null (emanix/modeline--wifi-segment "up\n")))
  (should (equal "wifi✗" (emanix/modeline--wifi-segment "down\n")))
  (should (equal "wifi✗" (emanix/modeline--wifi-segment "")))
  (should (equal "wifi✗" (emanix/modeline--wifi-segment "u"))))

(ert-deftest emanix-modeline-volume-segment-shows-percent-or-mute ()
  "The volume segment carries the polled percent, and no number when muted."
  (let ((emanix/modeline--volume 40))
    (should (string-suffix-p " 40%" (emanix/modeline--volume-segment))))
  (let ((emanix/modeline--volume "mute"))
    (should-not (string-match-p "[0-9]" (emanix/modeline--volume-segment))))
  (let ((emanix/modeline--volume nil))
    (should-not (emanix/modeline--volume-segment))))
;;; emanix-modeline-test.el ends here
