# GitHub Publish Safe Skill

`github-publish-safe-skill` packages a reusable Codex skill for publishing local repositories to GitHub on Windows with a safer fallback path than the normal browser-based `gh auth login` flow.

It is designed for cases where:

- `gh auth login --web` fails
- `github.com:443` is flaky but `api.github.com:443` and `ssh.github.com:443` still work
- you want a repeatable PAT + SSH flow instead of a one-off manual rescue

## What The Skill Provides

The installable skill is in [`github-publish-safe/`](./github-publish-safe).

It includes:

- a Codex skill file
- a connectivity diagnostic script
- a publish script that:
  - uses a temporary GitHub token through `GH_TOKEN`
  - generates or reuses an SSH key
  - uploads the SSH public key via GitHub API
  - creates the GitHub repository if needed
  - configures the local repo to push through `ssh.github.com:443`
  - pushes the current branch

## Install The Skill Globally

From this repo root:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-GitHubPublishSafe.ps1
```

By default this copies the skill to:

```text
%USERPROFILE%\.codex\skills\github-publish-safe
```

If `CODEX_HOME` is set, it installs to:

```text
%CODEX_HOME%\skills\github-publish-safe
```

## Recommended Token Scopes

For publishing a public repository from a personal account:

- `public_repo`
- `admin:public_key`

For private repositories, use:

- `repo`
- `admin:public_key`

Use a short-lived token and revoke it after publishing.

## Main Files

- [`github-publish-safe/SKILL.md`](./github-publish-safe/SKILL.md)
- [`github-publish-safe/scripts/Test-GitHubConnectivity.ps1`](./github-publish-safe/scripts/Test-GitHubConnectivity.ps1)
- [`github-publish-safe/scripts/Publish-GitHubRepo.ps1`](./github-publish-safe/scripts/Publish-GitHubRepo.ps1)
- [`github-publish-safe/references/workflow.md`](./github-publish-safe/references/workflow.md)
- [`github-publish-safe/references/troubleshooting.md`](./github-publish-safe/references/troubleshooting.md)

## Primary References

- [GitHub CLI `gh auth login`](https://cli.github.com/manual/gh_auth_login)
- [GitHub personal access tokens](https://docs.github.com/articles/creating-an-access-token-for-command-line-use)
- [GitHub SSH keys](https://docs.github.com/en/authentication/connecting-to-github-with-ssh)

