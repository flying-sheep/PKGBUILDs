# Build the package in the given directory, with our own pacman repo and the AUR for dependencies.
# Runs as root in an archlinux container.

def add-own-repo [] {
    let name = $env.GITHUB_REPOSITORY_OWNER
    let url = $"https://($name).github.io/($env.GITHUB_REPOSITORY | split row / | last)"
    # pacman fails on a repo without db, so skip it until the first package is published
    try { http head $"($url)/($name).db" } catch {
        print $"::notice::($url) has no ($name).db yet, not using it"
        return
    }
    $"[($name)]\nSigLevel = Optional TrustAll\nServer = ($url)\n" | save --append /etc/pacman.conf
}

def main [pkgdir: path] {
    add-own-repo
    pacman -Syu --noconfirm --needed base-devel
    useradd -m builder # makepkg refuses to run as root
    "builder ALL=(ALL) NOPASSWD: ALL\n" | save --append /etc/sudoers
    chown -R builder $env.GITHUB_WORKSPACE

    cd $pkgdir
    let srcinfo = sudo -u builder makepkg --printsrcinfo
    if ($srcinfo | str trim) != (open --raw .SRCINFO | str trim) {
        print "::error::Mismatched .SRCINFO. Update with: makepkg --printsrcinfo > .SRCINFO"
        exit 1
    }

    # install deps with yay so AUR ones work too
    git clone https://aur.archlinux.org/yay-bin.git /tmp/yay
    chown -R builder /tmp/yay
    do { cd /tmp/yay; sudo -H -u builder makepkg --syncdeps --install --noconfirm }
    let deps = $srcinfo | parse --regex '(?m)^\s*(?:make|check)?depends(?:_x86_64)? = (?<dep>\S+)$' | get dep
    let aur_deps = $deps | each { aur-deps $in } | flatten | uniq
    # first, so pacman can resolve our repo’s packages that depend on them
    if ($aur_deps | is-not-empty) { yay-install ...$aur_deps }
    if ($deps | is-not-empty) { yay-install ...$deps }

    sudo -H -u builder makepkg --syncdeps --noconfirm
    # publish the AUR deps yay built along with the package, so pacman can install it from our repo
    let built_deps = glob /home/builder/.cache/yay/*/*.pkg.tar.*
    if ($built_deps | is-not-empty) { cp ...$built_deps . }
}

def yay-install [...targets: string] {
    sudo -H -u builder yay --sync --needed --noconfirm ...$targets
}

# yay targets to build from the AUR for `dep`: `dep` itself if pacman can’t resolve it
# (yay then finds it, also by `provides`), else the AUR packages in its dependency tree
# that our repo has an older version of, prefixed with `aur/` so they get rebuilt.
def aur-deps [dep: string]: nothing -> list<string> {
    let own = glob ($env.GITHUB_WORKSPACE | path join 'pkgs/*/.SRCINFO')
        | each { open --raw $in | parse --regex '(?m)^pkgname = (?<name>\S+)$' | get name }
        | flatten
    let tree = try { pacman -Sp --print-format '%r %n %v' $dep | lines | parse '{repo} {name} {version}' } catch {
        return [$dep]
    }
    $tree
    | where repo == $env.GITHUB_REPOSITORY_OWNER and name not-in $own
    | outdated
    | each { $"aur/($in)" }
}

# Names of the packages whose AUR version is newer than `version`
def outdated []: table<name: string, version: string> -> list<string> {
    let pkgs = $in
    if ($pkgs | is-empty) { return [] }
    let query = $pkgs | each { $"arg[]=($in.name | url encode)" } | str join '&'
    let aur = http get $"https://aur.archlinux.org/rpc/v5/info?($query)" | get results | select Name Version
    $pkgs
    | join $aur name Name
    | where { (vercmp $in.Version $in.version | into int) > 0 }
    | get name
}
