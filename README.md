# nvcheck

1. (wait for the automation to create the PRs or) `env GH_TOKEN=(gh auth token) hatch run python -m nvcheck`
2. merge PR, the “Push to AUR” workflow then runs `git subtree push --rejoin` for each changed package

Manual fallback: `git pull && hatch run pkg-push $changed_package`
