# Every C-* key that the welcome buffer shows is bound by a live form in
# config.el or fallback.el. The pattern sees one lowercase prefix and one
# lowercase or `?` key. It does not see a chord such as `C-c C-i`.
{ lib, assertAll }:
let
  welcome = builtins.readFile ../emacs/lisp/emanix-welcome.el;

  # A commented-out binding is not live.
  code = lib.concatMap
    (file: lib.filter (l: !(lib.hasPrefix ";" (lib.trim l)))
      (lib.splitString "\n" (builtins.readFile file)))
    [ ../emacs/config.el ../emacs/fallback.el ];

  keys = lib.unique (lib.concatLists
    (lib.filter builtins.isList (builtins.split "(C-[a-z] [a-z?])" welcome)));

  # Stock Emacs binds these.
  builtinKeys = [ "C-h i" "C-h b" "C-h k" "C-h f" "C-h v" "C-h m" ];

  bound = key: lib.any
    (l: builtins.match ''.*(global-set-key|keymap-global-set|keymap-set|define-key|bind-key)[^"]*"${lib.escapeRegex key}".*'' l != null)
    code;
in
assertAll "welcome-keys" (
  # An empty extraction means the pattern no longer matches the buffer text.
  [{ name = "the welcome buffer shows a C-* key"; ok = keys != [ ]; }]
  ++ map (key: { name = "${key} is bound"; ok = bound key; }) (lib.subtractLists builtinKeys keys)
)
