# Workflow

## Goal

Publish a prepared local repository to GitHub with the lowest-friction path that avoids the most common Windows and network pitfalls.

## Recommended Order

1. Check connectivity.
2. Decide which publish path is still viable.
3. Prefer normal browser auth plus a regular push when:
   - `github.com:443` is healthy
   - GitHub CLI browser auth is not failing
4. Prefer PAT + SSH when:
   - browser auth fails
   - `github.com:443` is unstable
   - `api.github.com:443` and `ssh.github.com:443` are still reachable
5. If repo creation works but `git push` still fails, use the API snapshot fallback only after explaining the tradeoff:
   - current committed content will be published
   - GitHub will not receive the local commit history
6. Create or reuse a dedicated SSH key when using the SSH path.
7. Upload the SSH key through GitHub API when using the SSH path.
8. Create the GitHub repository through GitHub API if it does not exist yet.
9. Set the remote to `ssh://git@ssh.github.com:443/<owner>/<repo>.git` for the SSH path.
10. Push with repo-local SSH configuration, or publish a snapshot through the GitHub API fallback.
11. Verify the repo URL and branch.
12. Revoke the temporary PAT after success.

## Token Guidance

For a public repo on a personal account, the practical minimum is:

- `public_repo`

For private repos, use:

- `repo`

Add this only when using the SSH path:

- `admin:public_key`

## Why This Path Works

- GitHub API operations use `api.github.com`
- Git pushes can use `ssh.github.com:443`
- The API snapshot fallback can publish content even when a git transport path is still blocked
- This avoids depending on the same `github.com:443` browser path used by `gh auth login --web`
