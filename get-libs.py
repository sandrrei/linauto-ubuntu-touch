#!/usr/bin/env python3
"""Gets the Ubuntu 24.04 arm64 libraries that Ubuntu Touch does not have.

  python3 get-libs.py        on the PC; fills libs/, qt/ and gl/ (about 250 MB)

Downloads the packages from the Ubuntu archive. Checks the signature of the
archive with gpgv (needs the keyring that every Ubuntu has) and the SHA-256 of
every package. Needs dpkg-deb. Nothing is installed on the PC.
"""
import fnmatch, hashlib, lzma, os, shutil, subprocess, sys, tempfile, urllib.request

URL = "http://ports.ubuntu.com/ubuntu-ports/"
KEYS = "/usr/share/keyrings/ubuntu-archive-keyring.gpg"
HERE = os.path.dirname(os.path.abspath(__file__))
# folder: {package: files}; the files are looked up by name in the package
WANT = {
    "libs": {"libdrm2": "libdrm.so.2", "libexpat1": "libexpat.so.1", "libgbm1": "libgbm.so.1", "libpixman-1-0": "libpixman-1.so.0",
             "libwayland-client0": "libwayland-client.so.0", "libwayland-cursor0": "libwayland-cursor.so.0", "libxkbcommon0": "libxkbcommon.so.0"},
    "qt/lib": {"libqt5waylandclient5": "libQt5WaylandClient.so.5"},
    "qt/plugins/platforms": {"qtwayland5": "libqwayland-generic.so"},
    "qt/plugins/wayland-graphics-integration-client": {"qtwayland5": "libqt-plugin-wayland-egl.so"},
    "qt/plugins/wayland-shell-integration": {"qtwayland5": "libxdg-shell.so"},
    "gl/lib": {"libegl1": "libEGL.so.1", "libegl-mesa0": "libEGL_mesa.so.0", "libgl1": "libGL.so.1", "libgles2": "libGLESv2.so.2", "libglx0": "libGLX.so.0",
               "libglvnd0": "libGLdispatch.so.0", "libllvm20": "libLLVM.so.20.1", "libdrm2": "libdrm.so.2", "mesa-libgallium": "libgallium-*.so",
               "libgbm1": "libgbm.so.1", "libwayland-egl1": "libwayland-egl.so.1"},
    "gl/dri": {"libgl1-mesa-dri": "swrast_dri.so kms_swrast_dri.so"},
    "gl/fallback": {"libopengl0": "libOpenGL.so.0", "libx11-xcb1": "libX11-xcb.so.1", "libx11-6": "libX11.so.6", "libxau6": "libXau.so.6",
                    "libxdmcp6": "libXdmcp.so.6", "libbsd0": "libbsd.so.0", "libdrm-amdgpu1": "libdrm_amdgpu.so.1", "libedit2": "libedit.so.2",
                    "libelf1t64": "libelf.so.1", "libexpat1": "libexpat.so.1", "libffi8": "libffi.so.8", "libicu74": "libicudata.so.74 libicuuc.so.74",
                    "liblzma5": "liblzma.so.5", "libmd0": "libmd.so.0", "libsensors5": "libsensors.so.5", "libtinfo6": "libtinfo.so.6",
                    "libwayland-client0": "libwayland-client.so.0", "libwayland-server0": "libwayland-server.so.0",
                    "libxcb-dri3-0": "libxcb-dri3.so.0", "libxcb-present0": "libxcb-present.so.0", "libxcb-randr0": "libxcb-randr.so.0",
                    "libxcb-shm0": "libxcb-shm.so.0", "libxcb-sync1": "libxcb-sync.so.1", "libxcb-xfixes0": "libxcb-xfixes.so.0", "libxcb1": "libxcb.so.1",
                    "libxml2": "libxml2.so.2", "libxshmfence1": "libxshmfence.so.1", "libzstd1": "libzstd.so.1"},
}


def get(path):
    with urllib.request.urlopen(URL + path, timeout=60) as r:
        return r.read()


def checked(path, sha):
    data = get(path)
    if hashlib.sha256(data).hexdigest() != sha:
        sys.exit("wrong SHA-256: " + path)
    return data


def release(suite, tmp):
    """SHA-256 of the files of a suite, from its signed InRelease."""
    signed, plain = os.path.join(tmp, suite), os.path.join(tmp, suite + ".txt")
    with open(signed, "wb") as f:
        f.write(get("dists/%s/InRelease" % suite))
    r = subprocess.run(["gpgv", "--keyring", KEYS, "--output", plain, signed], capture_output=True, text=True)
    if r.returncode:
        sys.exit("signature of %s not valid:\n%s" % (suite, r.stderr))
    sums, inside = {}, False
    for line in open(plain, encoding="utf-8"):
        if not line.startswith(" "):
            inside = line.startswith("SHA256:")
        elif inside:
            sha, _, name = line.split()
            sums[name] = sha
    return sums


def newer(a, b):
    return subprocess.run(["dpkg", "--compare-versions", a, "gt", b]).returncode == 0


def main():
    os.chdir(HERE)
    names = {p for files in WANT.values() for p in files}
    found = {}
    with tempfile.TemporaryDirectory() as tmp:
        for suite in ("noble", "noble-updates", "noble-security"):
            sums = release(suite, tmp)
            for part in ("main", "universe"):
                index = part + "/binary-arm64/Packages.xz"
                text = lzma.decompress(checked("dists/%s/%s" % (suite, index), sums[index])).decode()
                for block in text.split("\n\n"):
                    f = dict(l.split(": ", 1) for l in block.splitlines() if not l.startswith(" ") and ": " in l)
                    p = f.get("Package")
                    if p in names and (p not in found or newer(f["Version"], found[p]["Version"])):
                        found[p] = f
        missing = names - set(found)
        if missing:
            sys.exit("not in the archive: " + " ".join(sorted(missing)))
        for d in WANT:
            shutil.rmtree(d, ignore_errors=True)
            os.makedirs(d)
        os.makedirs("licenses", exist_ok=True)
        for p in sorted(names):
            print(p, found[p]["Version"], flush=True)
            deb, out = os.path.join(tmp, "p.deb"), os.path.join(tmp, "x")
            with open(deb, "wb") as f:
                f.write(checked(found[p]["Filename"], found[p]["SHA256"]))
            subprocess.run(["dpkg-deb", "-x", deb, out], check=True)
            paths = [os.path.join(r, n) for r, _, ns in os.walk(out) for n in ns]
            for d, files in WANT.items():
                for pattern in files.get(p, "").split():
                    hit = [x for x in paths if fnmatch.fnmatch(os.path.basename(x), pattern) and os.path.exists(x)]
                    if not hit:
                        sys.exit("%s is not in %s" % (pattern, p))
                    shutil.copyfile(os.path.realpath(hit[0]), os.path.join(d, os.path.basename(hit[0])))
            c = os.path.join(out, "usr/share/doc", p, "copyright")
            if os.path.isfile(c):
                shutil.copyfile(c, os.path.join("licenses", p + ".txt"))
            shutil.rmtree(out)
    os.makedirs("gl/egl", exist_ok=True)
    with open("gl/egl/mesa.json", "w") as f:
        f.write('{"file_format_version":"1.0.0","ICD":{"library_path":"libEGL_mesa.so.0"}}\n')
    print("ready")


if __name__ == "__main__":
    main()
