# Events

## Git workflow

- Before editing, check the current branch and local changes with `git status --short --branch`. Preserve existing work, including staged changes.
- Make a local Git commit whenever a coherent change is ready to review or revert. For larger tasks, commit each independently working step. Include related tests and documentation with the change.
- Run checks appropriate to the change before committing. Use `bash build.sh test` for Swift changes and `bash Tools/check-popover.sh` for popover interactions when a graphical session is available.
- Stage only the files or hunks for that change. Review the staged diff, run `git diff --cached --check`, and use a concise commit message that describes the change.
- After committing, check the working tree and report the short commit ID, verification results, and any remaining changes.
- Keep routine commits local. Follow the workspace's publication consent rules before pushing or publishing a release. Reserve version tags for releases.
