# org-roam has no watcher: a miss and an idle sweep refresh the db

**Applies to** the `org-roam` block in `emacs/config.el`.

## Decision

Two triggers keep the db fresh: a lookup that misses syncs once and retries,
and a 30-minute idle sweep catches changes that no lookup reaches.

## Why a trigger is needed

`org-roam-db-autosync-mode` indexes through four paths: a `find-file-hook`, an
`after-save-hook`, advice on `rename-file` and `delete-file`, and one full
`org-roam-db-sync` when the mode is enabled. The package has no file watcher.
A `.org` file that Syncthing, a script or an agent creates stays out of the db
until something visits it, and the daemon runs for weeks.

The symptom is a frozen Emacs. `org-roam-id-find` is `:before-until` advice on
`org-id-find`, so a miss falls through to plain org-id, which walks the vault
for the uuid. Every `[[id:...]]` link to an unindexed file hangs.

## The two triggers

1. **A lookup that misses** syncs once and retries. A cooldown
   (`emanix/org-roam-miss-cooldown`, 60 s) stops a bogus id from causing a full
   sync on every click. The timestamp is set before the sync, so a nested
   lookup inside `org-roam-db-sync` cannot recurse.
2. **An idle sweep** every 30 idle minutes catches external edits to indexed
   files and external deletes. It runs at idle because it hashes every file in
   the tree.

## The start-of-session sync

The full sync at mode enable cost 570 ms of every start. The mode is now
enabled with `org-roam-db-sync` bound to `ignore`, and the sync runs at the
first of these:

- a one-shot timer at five idle seconds;
- `:before` advice on `org-roam-node-find`, `org-roam-node-insert` and
  `org-roam-capture`, so these commands never read the previous session's db.

## Rejected: an mtime check before the sweep

A wrong comparison fails by never syncing, which is the fault this block
fixes. The sweep parses only the files whose hash changed.
