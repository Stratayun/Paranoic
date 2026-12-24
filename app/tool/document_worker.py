#!/usr/bin/env python3
"""Builds the isolated document worker and fetches PDFium for a platform.

PDF, images, archives and Office files are decoded only in this separate worker process, never in the
app process. PDFium is a pinned bblanchon/pdfium-binaries release (chromium/8125, no V8, no XFA),
checked against the SHA-256 recorded below; a mismatch fails the build.

  linux    -> build/native/linux/{paranoic-pdf-worker, libpdfium.so}   (installed into bundle/lib)
  windows  -> build/native/windows/{paranoic-pdf-worker.exe, pdfium.dll} (installed next to the exe)
  android  -> android/app/src/main/jniLibs/<abi>/{libparanoic_pdf_worker.so, libparanoic_nographics.so, libpdfium.so}

`--pdfium none` builds the worker without fetching PDFium (images, archives and Office still work).
"""
import argparse
import hashlib
import os
import pathlib
import shutil
import subprocess
import tarfile
import urllib.request

APP = pathlib.Path(__file__).resolve().parents[1]
CORE = APP.parent / "core"
OUT = APP / "build/native"
TARGET = pathlib.Path(os.environ.get("CARGO_TARGET_DIR", str(CORE / "target")))
WORKER = "paranoic-pdf-worker"

PDFIUM_RELEASE = "https://github.com/bblanchon/pdfium-binaries/releases/download/chromium%2F8125/"
# Archive -> SHA-256, recorded 2026-11-14/29 from the chromium/8125 release (args.gn: pdf_enable_v8 = false,
# pdf_enable_xfa = false). Changing the version means re-checking these.
PDFIUM = {
    "pdfium-win-x64.tgz": "9a964261760cff52570aabf038ab346d3a5034dd8b30d0d5fe8861235d356b8b",
    "pdfium-linux-x64.tgz": "e1c3ce6e270cb5e0c20816b379ad9f2c1309972697c505f508de92bf5e7d6659",
    "pdfium-android-arm64.tgz": "0495e57163429937caaee1bdd9b07924a7098dbd51d1b97645d124e349f097b4",
    "pdfium-android-arm.tgz": "ac4ac5319ded88ba5d885747a6b2641e7f712c9797de0770465104abe4dbf7da",
    "pdfium-android-x64.tgz": "bd68707f29f2316c20f9d5c793b8731796a4a65408ac4d3c30bc606390354e41",
}
ANDROID = {"arm64-v8a": ("aarch64-linux-android", "pdfium-android-arm64.tgz"),
           "armeabi-v7a": ("armv7-linux-androideabi", "pdfium-android-arm.tgz"),
           "x86_64": ("x86_64-linux-android", "pdfium-android-x64.tgz")}
LIMIT = 64 << 20


def run(*args):
    subprocess.run(list(map(str, args)), cwd=CORE, check=True)


def archive(name):
    """Cached, hash-checked archive. A mismatch is deleted and fails the build."""
    cache = OUT / "pdfium-cache"
    cache.mkdir(parents=True, exist_ok=True)
    path = cache / name
    if not path.is_file():
        partial = cache / (name + ".part")
        with urllib.request.urlopen(PDFIUM_RELEASE + name, timeout=120) as response, open(partial, "wb") as out:
            total = 0
            while chunk := response.read(1 << 20):
                total += len(chunk)
                if total > LIMIT:
                    raise SystemExit(f"{name}: download larger than expected")
                out.write(chunk)
        partial.replace(path)
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if digest != PDFIUM[name]:
        path.unlink()
        raise SystemExit(f"{name}: SHA-256 {digest} does not match the pinned {PDFIUM[name]}")
    return path


def extract(name, member, destination, licenses):
    """One regular file and the license notices out of a verified archive."""
    with tarfile.open(archive(name), "r:gz") as tar:
        def regular(entry):
            info = tar.getmember(entry)
            if not info.isfile() or info.size > LIMIT:
                raise SystemExit(f"{name}: {entry} is not a regular file")
            return tar.extractfile(info).read()
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(regular(member))
        licenses.mkdir(parents=True, exist_ok=True)
        for info in tar.getmembers():
            path = pathlib.PurePosixPath(info.name)
            notice = info.name == "LICENSE" or (len(path.parts) == 2 and path.parts[0] == "licenses")
            if notice and info.isfile() and ".." not in path.parts:
                (licenses / ("pdfium.txt" if info.name == "LICENSE" else path.name)).write_bytes(regular(info.name))


def desktop(system, pdfium):
    run("cargo", "build", "--locked", "-p", "paranoic-documents", "--release", "--features", "pdf", "--bin", WORKER)
    output = OUT / system
    output.mkdir(parents=True, exist_ok=True)
    worker = WORKER + (".exe" if system == "windows" else "")
    shutil.copy2(TARGET / "release" / worker, output / worker)
    if pdfium == "fetch":
        name, member, library = {"linux": ("pdfium-linux-x64.tgz", "lib/libpdfium.so", "libpdfium.so"),
                                 "windows": ("pdfium-win-x64.tgz", "bin/pdfium.dll", "pdfium.dll")}[system]
        extract(name, member, output / library, output / "licenses/pdfium")


TESSDATA_COMMIT = "87416418657359cb625c412a48b6e1d6d41c29bd"
TESSDATA_BASE = f"https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/{TESSDATA_COMMIT}/"
# Pinned fast LSTM OCR models (Apache-2.0, offline RU+EN), checked by SHA-256 at build time.
TESSDATA = {
    "rus.traineddata": "e16e5e036cce1d9ec2b00063cf8b54472625b9e14d893a169e2b0dedeb4df225",
    "eng.traineddata": "7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2",
}


def fetch_tessdata(destination):
    """Fetch and SHA-256 verify offline Tesseract LSTM models into Android assets."""
    cache = OUT / "tessdata-cache"
    cache.mkdir(parents=True, exist_ok=True)
    destination.mkdir(parents=True, exist_ok=True)
    for name, expected in TESSDATA.items():
        path = cache / name
        if not path.is_file():
            partial = cache / (name + ".part")
            with urllib.request.urlopen(TESSDATA_BASE + name, timeout=120) as response, open(partial, "wb") as out:
                total = 0
                while chunk := response.read(1 << 20):
                    total += len(chunk)
                    if total > 32 << 20:
                        raise SystemExit(f"{name}: download larger than expected")
                    out.write(chunk)
            partial.replace(path)
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if digest != expected:
            path.unlink()
            raise SystemExit(f"{name}: SHA-256 {digest} does not match the pinned {expected}")
        shutil.copy2(path, destination / name)


def nographics(triple, output):
    """The stand-in for libjnigraphics.so in the worker that recognises text (see nographics.c)."""
    ndk = os.environ.get("ANDROID_NDK_HOME") or os.environ.get("ANDROID_NDK_ROOT")
    if not ndk:
        raise SystemExit("ANDROID_NDK_HOME is not set")
    clang = next(pathlib.Path(ndk).glob("toolchains/llvm/prebuilt/*/bin/clang*"), None)
    clang = clang and clang.with_name("clang.exe" if os.name == "nt" else "clang")
    if not clang or not clang.is_file():
        raise SystemExit(f"No clang in the NDK at {ndk}")
    run(clang, f"--target={triple}26", "-shared", "-nostdlib", "-O2", "-Wall", "-Werror", "-Wl,-soname,libjnigraphics.so",
        "-Wl,-z,max-page-size=16384", APP / "tool/nographics.c", "-o", output)


def android(abis, pdfium, tessdata):
    for abi in abis:
        if abi not in ANDROID:
            raise SystemExit(f"Unsupported Android ABI: {abi}")
        triple, name = ANDROID[abi]
        run("cargo", "ndk", "--target", abi, "--platform", "26", "build", "--locked", "-p", "paranoic-documents",
            "--release", "--features", "pdf", "--bin", WORKER)
        destination = APP / "android/app/src/main/jniLibs" / abi
        destination.mkdir(parents=True, exist_ok=True)
        # Packaged as lib*.so so Android installs it into nativeLibraryDir with exec permission.
        shutil.copy2(TARGET / triple / "release" / WORKER, destination / "libparanoic_pdf_worker.so")
        nographics(triple, destination / "libparanoic_nographics.so")
        if pdfium == "fetch":
            extract(name, "lib/libpdfium.so", destination / "libpdfium.so", OUT / "android/licenses/pdfium")
    if tessdata == "fetch":
        fetch_tessdata(APP / "android/app/src/main/assets/tessdata")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("platform", choices=("linux", "windows", "android"))
    parser.add_argument("--abis", default="arm64-v8a")
    parser.add_argument("--pdfium", choices=("fetch", "none"), default="fetch")
    parser.add_argument("--tessdata", choices=("fetch", "none"), default="fetch")
    args = parser.parse_args()
    if args.platform == "android":
        android(args.abis.split(","), args.pdfium, args.tessdata)
    else:
        desktop(args.platform, args.pdfium)
