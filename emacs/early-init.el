;;; early-init.el --- pre-init settings -*- lexical-binding: t; -*-
;; Packages come from Nix, not package.el.
(setq package-enable-at-startup nil)
;; A full GC of this daemon's heap takes about 0.5 s, so collect rarely.
(setq gc-cons-threshold (* 256 1024 1024))
(setq inhibit-startup-screen t)
(menu-bar-mode -1)
(tool-bar-mode -1)
(scroll-bar-mode -1)

;; Dialogs and tooltips each open a frame the compositor has to place.
(setq use-dialog-box nil
      use-file-dialog nil)
(tooltip-mode -1)

;; eglot and ghostel both exceed the 64 KiB default per read.
(setq read-process-output-max (* 1024 1024))

;; pgtk waits this timeout out on every `make-frame-invisible' (bug#81014),
;; which corfu calls to hide its popup. Other builds lack the variable.
(when (boundp 'pgtk-wait-for-event-timeout)
  (setq pgtk-wait-for-event-timeout 0.001))
