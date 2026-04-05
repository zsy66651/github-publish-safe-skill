# Troubleshooting

## `gh auth login --web` fails

Symptom:

- browser flow times out
- device-code login starts but token exchange fails

Safer fallback:

- skip browser auth
- use a temporary PAT through `GH_TOKEN`
- use `gh api` for repo and key operations

## `github.com:443` fails but `api.github.com:443` works

This often means:

- browser auth and HTTPS clone/push may be unreliable
- API calls can still work

Safer fallback:

- PAT for API calls
- SSH push through `ssh.github.com:443`

## `fatal: ssh variant 'simple' does not support setting port`

Cause:

- Git for Windows can reject certain SSH port combinations when the variant is inferred too narrowly

Safer fallback:

- set the remote to `ssh://git@ssh.github.com:443/<owner>/<repo>.git`
- push with `git -c ssh.variant=ssh`

## `gh ssh-key list` asks for signing-key scopes

Some `gh` subcommands may hit signing-key APIs instead of the plain SSH user-key path.

Safer fallback:

- use `gh api user/keys`

## PAT should not stay around after publish

Use a short-lived token and revoke it after the repository is published.

