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

    # install deps with yay so AUR ones work too (own repo ones come from pacman)
    git clone https://aur.archlinux.org/yay-bin.git /tmp/yay
    chown -R builder /tmp/yay
    do { cd /tmp/yay; sudo -H -u builder makepkg --syncdeps --install --noconfirm }
    let deps = $srcinfo | parse --regex '(?m)^\s*(?:make|check)?depends(?:_x86_64)? = (?<dep>\S+)$' | get dep
    if ($deps | is-not-empty) { sudo -H -u builder yay --sync --needed --noconfirm ...$deps }

    sudo -H -u builder makepkg --syncdeps --noconfirm
}
