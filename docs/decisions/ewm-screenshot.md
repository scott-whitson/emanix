# PrintScreen: capture a region, then save it or copy it

**Applies to** `emacs/lisp/emanix-ewm-screenshot.el`.

## Decision

`<Print>` runs `emanix/ewm-screenshot`: slurp draws a region, grim writes a
temporary PNG, and a prompt offers **Save**, **Copy**, **Both** or **Cancel**.
`S-<Print>` captures the whole output. The save directory is
`emanix/screenshot-directory`, which a consumer sets in `personal.el`.

Upstream's `ewm-mode-map` already intercepts `<Print>` and binds no command to
it, so the key was free.

## Why a prompt

- No menu program (`wofi`, `bemenu`, `rofi`) is installed, and one is too much
  for a three-item question.
- `satty` is an annotator and a new GUI dependency. Use it if annotation is
  wanted.
- Two bindings with no prompt are faster, but the request was to choose after
  the selection.

## Not tested on hardware

The prompt reads a key directly after EWM intercepted PrintScreen. If the
prompt does not receive input, change `emanix/ewm--choose-action` from
`read-multiple-choice` to `completing-read`.

## Exit condition

Upstream EWM binds a command to `<Print>`.
