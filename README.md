# nvcheck

1. (wait for the automation to create the PRs or) `env GH_TOKEN=(gh auth token) hatch run python -m nvcheck`
2. merge PR
3. `git pull`
4. `hatch run pkg-push $changed_package`
