# Add the packages built in the PR that GITHUB_SHA was merged from to the pacman repo on gh-pages.
# Runs in an archlinux container, in a checkout that can push.

def download-pr-packages [repo: string, sha: string, dest: path]: nothing -> list<string> {
    let head = gh api $"repos/($repo)/commits/($sha)/pulls" --jq '.[0].head.sha // empty' | str trim
    if ($head | is-empty) {
        print $"::notice::($sha) is not from a PR, nothing to add to the repo"
        return []
    }
    let run_id = (
        gh run list -R $repo -w upgpkg.yml -c $head -s success -L 1
            --json databaseId --jq '.[0].databaseId // empty'
        | str trim
    )
    if ($run_id | is-empty) {
        print $"::error::no successful package build for PR head ($head)"
        exit 1
    }
    gh run download -R $repo $run_id -n package -D $dest
    glob ($dest | path join '*.pkg.tar.*')
}

def switch-to-gh-pages [] {
    git config --global --add safe.directory $env.GITHUB_WORKSPACE
    git config user.name 'github-actions[bot]'
    git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
    git clean -ffdx # build output must not end up on gh-pages
    try { git fetch --depth=1 origin gh-pages } catch {
        # first run
        git switch --orphan gh-pages
        touch .nojekyll
        return
    }
    git switch -C gh-pages FETCH_HEAD
}

# Package file names the repo db references
def db-filenames [db: path]: nothing -> list<string> {
    if not ($db | path exists) { return [] } # first run
    tar -xOf $db --wildcards '*/desc' | parse --regex '%FILENAME%\n(?<file>.+)' | get file
}

# Without `package`, use the packages built in the PR, else the ones built locally in `pkgs/<package>/`.
def main [package: string = ""] {
    let owner = $env.GITHUB_REPOSITORY_OWNER
    let dest = $env.RUNNER_TEMP | path join pkgs
    let pkgs = if ($package | is-empty) {
        download-pr-packages $env.GITHUB_REPOSITORY $env.GITHUB_SHA $dest
    } else {
        mkdir $dest
        cp ...(glob $"pkgs/($package)/*.pkg.tar.*") $dest # out of the way of `git clean`
        glob ($dest | path join '*.pkg.tar.*')
    }
    if ($pkgs | is-empty) { return }

    switch-to-gh-pages
    let db = $"($owner).db.tar.gz"
    # a rebuild of a published version differs from it, so pacman would reject cached copies as corrupt
    let published = db-filenames $db
    for pkg in ($pkgs | path basename | where $it in $published) {
        print $"::notice::($pkg) is already published, bump pkgrel to republish"
    }
    let pkgs = $pkgs | where ($it | path basename) not-in $published
    if ($pkgs | is-empty) { return }

    cp ...$pkgs .
    repo-add $db ...($pkgs | path basename)
    for old in (glob *.old) { rm $old } # repo-add’s backups of the previous db

    # delete package files the db no longer references (replaced versions)
    let current = db-filenames $db
    for f in (glob *.pkg.tar.* | path basename | where $it not-in $current) { rm --verbose $f }

    # GitHub Pages doesn’t serve symlinks
    for link in [$"($owner).db" $"($owner).files"] {
        let target = ls --long $link | get 0.target
        rm $link
        cp $target $link
    }

    git add -A
    git commit -m $"Update packages from ($env.GITHUB_SHA)"
    git push origin HEAD:gh-pages
}
