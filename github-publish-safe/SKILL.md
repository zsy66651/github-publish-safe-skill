---
name: github-publish-safe
description: Publish a local repository to GitHub on Windows using a safer PAT plus SSH path when browser auth or HTTPS pushes are unreliable. Use when a user wants to create a GitHub repo, push an existing local repo, diagnose GitHub connectivity, or avoid common `gh auth login --web` and `github.com:443` pitfalls.
---

# GitHub Publish Safe

## Overview

Use this skill when you need to publish a local repository to GitHub and want a path that survives common Windows network and GitHub CLI auth problems.

Prefer this skill when:

- `gh auth login --web` fails
- `github.com:443` is flaky
- `api.github.com:443` and `ssh.github.com:443` still work
- the user can provide a temporary GitHub PAT

Read [references/workflow.md](references/workflow.md) first. Read [references/troubleshooting.md](references/troubleshooting.md) when the normal path fails.

## Default Workflow

1. Confirm the local repository is ready to publish.
2. Run [scripts/Test-GitHubConnectivity.ps1](scripts/Test-GitHubConnectivity.ps1).
3. Prefer the PAT + SSH path when browser auth or HTTPS is unreliable.
4. Publish with [scripts/Publish-GitHubRepo.ps1](scripts/Publish-GitHubRepo.ps1).
5. Verify:
   - remote URL
   - clean worktree
   - GitHub repo URL
6. Tell the user to revoke the temporary token after success.

## Safe Defaults

- Do not persist the PAT in files.
- Prefer `GH_TOKEN` or a one-shot script parameter over editing config files.
- Prefer `ssh://git@ssh.github.com:443/<owner>/<repo>.git` when HTTPS pushes are unreliable.
- Use a dedicated SSH key for automated publishing.
- Configure `core.sshCommand` in the target repo instead of changing global SSH behavior when possible.

## Scripts

### Connectivity check

Run:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\Test-GitHubConnectivity.ps1
```

### Publish

Run:

```powershell
$env:GH_TOKEN = "<temporary token>"
powershell -ExecutionPolicy Bypass -File scripts\Publish-GitHubRepo.ps1 `
  -RepoPath "C:\path\to\repo" `
  -Owner "your-github-user" `
  -RepoName "repo-name"
```

The publish script:

- validates the local git repo
- creates or reuses a dedicated SSH key
- uploads the public key through GitHub API
- creates the repo if needed
- configures the remote to `ssh.github.com:443`
- pushes the current branch

## Scope Guardrails

- This skill does not decide what changes belong in a repo; stage and commit intentionally first.
- If the worktree is mixed or dirty in a risky way, stop and confirm the intended scope.
- If the token is missing required scopes, explain which scope is missing and why.
- Never commit or echo secrets into repo files.

