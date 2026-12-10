# Configuration for Git

## Overview

This folder contains configuration for git and also the shell integration of the git-bash (using the `reg` files)

These files are configured with the assumption that you are using [SCOOP](https://scoop.sh).

## Git Config

Update your global `.gitconfig` with the content of the `gitconfig.txt`

The git config file can be used at any configuration level: system, global or local.

For more info, you can read the official documentation of about [git config](https://git-scm.com/docs/git-config)

## Unit Testing Git aliases

Simply run `test-aliases.sh` to execute tests. Script returns a nonzero exit code when an assertion fails.

The pre-commit hook also runs these tests when `git/gitconfig.txt` is staged. Install it with `pre-commit install`.

The Git alias tests workflow runs on pull requests. Require its `Git alias tests` check in branch protection to prevent merging when tests fail.

## Git-Bash Shell Integration

If you want to install or uninstall the Git-Bash context menu integration (when git is installed from "scoop"), you can use the regedit files
