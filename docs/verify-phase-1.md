# Verified behaviour: signing, Git LFS, .gitattributes

Checked on 2026-12-19 with Apple git 2.50.1 in throwaway repositories. git-lfs and gpg were not installed.

## Commit signing

- Works: commits follow `commit.gpgsign` (checked with `gpg.format ssh`), and **Reword** keeps them signed.
- Fixed: with `log.showSignature=true`, git added signature text to the log the app parses, so commit hashes came out
  wrong. The app now runs git with `log.showSignature=false`.
- Missing: no signing setting and no "verified" badge in History (Phase 2).
- Not checked: GPG (OpenPGP) signing, and a passphrase prompt. The app gives git no terminal, so a key that needs one
  has to be unlocked in an agent or through a graphical pinentry.

## Git LFS

- The app has no LFS features: no file list, download state, tracking or locking.
- Without `git-lfs` installed, staging an LFS-tracked file fails with git's "clean filter 'lfs' failed" error.
- Not checked: behaviour with `git-lfs` installed. Check this before Phase 2 LFS work starts.

## .gitattributes

- `conflict-marker-size` is honoured when conflicts are counted, including in the merge preview.
- `lfgit install --attributes <pattern>` adds `merge=lfgit` lines (covered by the CLI tests).
- The app has no screen for viewing or editing attributes.
