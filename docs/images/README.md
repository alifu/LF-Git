# Screenshots

All pictures use a demo project and a throwaway home folder, so they show test data only.

## Everyday work

### Changes
Staged and unstaged files in folders, and a diff with selected lines ready to stage.
![Changes](changes.png)

### Branches
Local and remote groups, `feature/…` folders and search.
![Branches](branches.png)

### Branch menu
Switch, search, create and delete from the toolbar.
![Branch menu](branch-menu.png)

### History
Graph, the files of a commit, and the diff with blame beside it.
![History](history.png)

### Side menu and log panel
Sections down the left, and every git command in the log panel.
![Side menu and log panel](side-menu.png)

## Conflicts

### Conflict editor
Accept Current, Incoming or Both, or edit, for each conflict.
![Conflict editor](conflict.png)

### Merge preview
A dry run says whether a merge would conflict before you start it.
![Merge preview](merge-preview.png)

### Recorded resolutions
Switch `rerere` on so git reuses how you resolved a conflict.
![Recorded resolutions](resolutions.png)

## Search and servers

### Search what commits changed
Find the commits that added or removed some text, not only those that mention it.
![Content search](history-search.png)

### Pull and merge requests
Needs an access token for the remote's server. The demo project has none, so this is the starting state.
![Pull requests](pull-requests.png)

### Git LFS
Needs `git-lfs`. This picture shows what you see without it.
![Git LFS](lfs.png)

## Settings

### Commit signing and SSH keys
![Account settings](settings-account.png)

### Language
System default, English or Bahasa Indonesia.
![Language setting](settings-language.png)

### Bahasa Indonesia
![The app in Indonesian](indonesian.png)

### Accent color
![Accent color](settings-accent.png)

## Retaking the pictures

```sh
xcodebuild test -scheme LF-Git -destination 'platform=macOS' -only-testing:LF-GitUITests/ScreenshotTourUITests
Scripts/docs/export-screenshots.sh
```
