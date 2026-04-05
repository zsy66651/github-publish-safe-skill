# Workflow

## Goal

Publish a prepared local repository to GitHub with the lowest-friction path that avoids the most common Windows and network pitfalls.

## Recommended Order

1. Check connectivity.
2. Decide whether normal browser auth is safe enough.
3. Prefer PAT + SSH when:
   - browser auth fails
   - `github.com:443` is unstable
   - `api.github.com:443` and `ssh.github.com:443` are still reachable
4. Create or reuse a dedicated SSH key.
5. Upload the SSH key through GitHub API.
6. Create the GitHub repository through GitHub API if it does not exist yet.
7. Set the remote to `ssh://git@ssh.github.com:443/<owner>/<repo>.git`.
8. Push with repo-local SSH configuration.
9. Verify the repo URL and branch.
10. Revoke the temporary PAT after success.

## Token Guidance

For a public repo on a personal account, the practical minimum is:

- `public_repo`
- `admin:public_key`

For private repos, use:

- `repo`
- `admin:public_key`

## Why This Path Works

- GitHub API operations use `api.github.com`
- Git pushes can use `ssh.github.com:443`
- This avoids depending on the same `github.com:443` browser path used by `gh auth login --web`

