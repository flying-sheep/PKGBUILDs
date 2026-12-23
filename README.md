# nvcheck

1. (wait for the automation to create the PRs or) `env GH_TOKEN=(gh auth token) hatch run python -m nvcheck`
2. merge PR, the “Push to AUR” workflow then runs `git subtree push --rejoin` for each changed package
   and adds the package built in the PR to the pacman repo on the `gh-pages` branch.
   PR builds use that repo for dependencies.

Manual fallback: `git pull && hatch run pkg-push $changed_package`

To use the repo, add this to `/etc/pacman.conf` (packages are unsigned).
It also contains the AUR packages they depend on, rebuilt whenever one of ours is.

```ini
[flying-sheep]
SigLevel = Optional TrustAll
Server = https://flying-sheep.github.io/PKGBUILDs
```
