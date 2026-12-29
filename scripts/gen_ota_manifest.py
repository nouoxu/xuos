#!/usr/bin/env python3
"""Generate XUOS OTA_MANIFEST-<arch>.xun from SHA256SUMS and optional Ed25519 signing."""
from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HEX64_RE = re.compile(r"^[0-9a-fA-F]{64}$")
HEX128_RE = re.compile(r"^[0-9a-fA-F]{128}$")


def parse_sums(sums_path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for raw in sums_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line:
            continue
        parts = line.split(None, 1)
        if len(parts) != 2:
            continue
        digest, name = parts[0].lower(), parts[1].strip().lstrip("*").removeprefix("./")
        if HEX64_RE.match(digest):
            out[Path(name).name] = digest
    return out


def canonical_msg(
    key_id: str, version: str, arch: str, image_name: str, image_sha256: str, image_size: int
) -> str:
    return f"XUOS-OTA-V1:key={key_id}:{version}:{arch}:{image_name}:{image_sha256}:{image_size}"


def sign_canonical_with_xuos_sign(key_id: str, msg: str) -> str:
    kid_num = "2" if key_id == "root-v2" else "3"
    with tempfile.NamedTemporaryFile("wb", delete=False) as tf:
        tf.write(msg.encode("ascii"))
        tmp_path = tf.name
    try:
        out = subprocess.check_output(
            ["python3", str(ROOT / "scripts" / "xuos_sign.py"), "sign-raw-msg", "--key-id", kid_num, tmp_path],
            text=True,
        ).strip().lower()
        if not HEX128_RE.match(out):
            raise SystemExit(f"Invalid Ed25519 signature output: {out!r}")
        return out
    finally:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)


def build_manifest(
    version: str,
    arch: str,
    image_path: Path,
    sums_path: Path | None,
    min_prev_version: str,
    key_id: str,
    sig_ed25519: str,
    sign: bool,
) -> str:
    ver = version.lstrip("vV")
    image_name = image_path.name
    if "/" in image_name or "\\" in image_name or ".." in image_name:
        raise SystemExit(f"Unsafe image name: {image_name}")
    image_size = image_path.stat().st_size
    if image_size <= 0:
        raise SystemExit(f"Empty image file: {image_path}")

    digest = ""
    if sums_path is not None and sums_path.is_file():
        digest = parse_sums(sums_path).get(image_name, "")
    if not digest:
        h = hashlib.sha256()
        with image_path.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
        digest = h.hexdigest()

    sig = sig_ed25519.strip().lower()
    if sign:
        msg = canonical_msg(key_id, ver, arch, image_name, digest, image_size)
        sig = sign_canonical_with_xuos_sign(key_id, msg)
    if sig and not HEX128_RE.match(sig):
        raise SystemExit("sig_ed25519 must be 128 hex characters")

    lines = [
        f"version={ver}",
        f"arch={arch}",
        f"image_name={image_name}",
        f"image_sha256={digest}",
        f"image_size={image_size}",
    ]
    if min_prev_version:
        lines.append(f"min_prev_version={min_prev_version.lstrip('vV')}")
    lines.append(f"key_id={key_id}")
    if sig:
        lines.append(f"sig_ed25519={sig}")
    return "\n".join(lines) + "\n"


def self_test() -> int:
    with tempfile.TemporaryDirectory(prefix="xuos-ota-test-") as td:
        d = Path(td)
        img = d / "xuos-v0.82.0-x86_64.iso"
        img.write_bytes(b"XUOS-OTA-FIXTURE" * 64)
        exp_sha = hashlib.sha256(img.read_bytes()).hexdigest()
        sums = d / "SHA256SUMS"
        sums.write_text(f"{exp_sha}  {img.name}\n", encoding="utf-8")
        doc = build_manifest(
            version="v0.82.0",
            arch="x86_64",
            image_path=img,
            sums_path=sums,
            min_prev_version="v0.81.0",
            key_id="root-v3",
            sig_ed25519="ab" * 64,
            sign=False,
        )
        assert "version=0.82.0\n" in doc
        assert f"image_sha256={exp_sha}\n" in doc
        assert "min_prev_version=0.81.0\n" in doc
        assert f"image_size={img.stat().st_size}\n" in doc
        assert f"sig_ed25519={'ab' * 64}\n" in doc
        # Reject bad sig
        try:
            build_manifest("v0.82.0", "x86_64", img, sums, "", "root-v3", "zz", False)
            raise AssertionError("expected invalid sig rejection")
        except SystemExit:
            pass
    print("[GEN_OTA_MANIFEST SELF-TEST] PASS")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate XUOS OTA_MANIFEST-<arch>.xun")
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--version", default="")
    ap.add_argument("--arch", default="")
    ap.add_argument("--image", type=Path)
    ap.add_argument("--sums", type=Path)
    ap.add_argument("--min-prev-version", default="")
    ap.add_argument("--key-id", default="root-v3", choices=["root-v2", "root-v3"])
    ap.add_argument("--sig-ed25519", default="")
    ap.add_argument("--sign", action="store_true")
    ap.add_argument("--out", type=Path)
    args = ap.parse_args()

    if args.self_test:
        return self_test()
    if not args.version or not args.arch or args.image is None:
        raise SystemExit("--version, --arch, and --image are required")

    doc = build_manifest(
        version=args.version,
        arch=args.arch,
        image_path=args.image,
        sums_path=args.sums,
        min_prev_version=args.min_prev_version,
        key_id=args.key_id,
        sig_ed25519=args.sig_ed25519,
        sign=args.sign,
    )
    if args.out is not None:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(doc, encoding="utf-8")
        print(f"Wrote {args.out}")
    else:
        print(doc, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
