;;; early-init.el --- pre-init settings -*- lexical-binding: t; -*-
;; Packages come from Nix (emacs-overlay), not package.el.
(setq package-enable-at-startup nil)
;; 256 MB, not the 64 MB this was until 2026-11-21. A full GC of a ~300 MB
;; heap measures 0.55 s here (gc-elapsed/gcs-done over a 635-hour daemon, and
;; 5 direct timings at 476-685 ms), and at 64 MB one lands every ~110 s --
;; 33 GCs/hour, 18 s of GC per hour of uptime. Per-GC cost grows slowly with
;; the heap because the mark phase follows the live set, so a higher ceiling
;; buys proportionally fewer pauses for a few hundred MB more peak RSS.
(setq gc-cons-threshold (* 256 1024 1024))
(setq inhibit-startup-screen t)
(menu-bar-mode -1)
(tool-bar-mode -1)
(scroll-bar-mode -1)

;; Dialogs and tooltips are the two UI paths a theme cannot reach, and each one
;; opens a frame the compositor then has to place. `tooltip' is preloaded, so
;; `tooltip-mode' is callable this early.
(setq use-dialog-box nil
      use-file-dialog nil)
(tooltip-mode -1)

;; One read() per process chunk, 64 KiB by default. eglot (LSP JSON) and ghostel
;; (terminal output) both exceed that per round trip.
(setq read-process-output-max (* 1024 1024))

;; pgtk only, and the pwayl/EWM build has no pgtk feature at all -- hence the
;; guard. pgtk makes `make-frame-invisible' wait this timeout out in full
;; (bug#81014), and corfu hides its popup with that call, from
;; `corfu--hide-frame-deferred'.
(when (boundp 'pgtk-wait-for-event-timeout)
  (setq pgtk-wait-for-event-timeout 0.001))
