"""Pack a completed npm run build for the Russian installer (Python 3.9+)."""
import gzip
import hashlib
import io
from pathlib import Path
import tarfile


def web_path(path):
    # Next.js on Windows sometimes writes route segments as nested directories.
    # Linux serves those paths as one dot-separated __next.*.txt file.
    for i, part in enumerate(path.parts[:-1]):
        if part.startswith("__next.") and path.suffix == ".txt":
            return "/".join((*path.parts[:i], ".".join(path.parts[i:])))
    return path.as_posix()


def pack(root):
    source = root / "out"
    archive = root / "installer" / "dashboard-ru.tar.gz"
    if b'<html lang="ru"' not in (source / "index.html").read_bytes():
        raise ValueError("Expected the Russian dashboard in out/")
    if not (source / "OidcTrustedDomains.js.tmpl").is_file() or not (source / "peers.html").is_file():
        raise ValueError("Incomplete static export")
    entries = {}
    for path in source.rglob("*"):
        rel = path.relative_to(source)
        if path.is_symlink() or any(p.startswith(".") for p in rel.parts):
            raise ValueError(f"Unexpected path: {rel}")
        # IronRDP is supplied by the pinned official image.
        if path.is_file() and rel.parts[0] != "ironrdp-pkg":
            name = web_path(rel)
            if name in entries:
                raise ValueError(f"Duplicate path: {name}")
            entries[name] = path

    archive.parent.mkdir(exist_ok=True)
    data = io.BytesIO()
    with gzip.GzipFile(fileobj=data, mode="wb", mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w") as tar:
            for name, path in sorted(entries.items()):
                entry = tarfile.TarInfo(name)
                entry.size = path.stat().st_size
                entry.mode = 0o644
                with path.open("rb") as f:
                    tar.addfile(entry, f)

    archive.write_bytes(data.getvalue())
    print(f"{len(entries)} files, {archive.stat().st_size} bytes")
    print("RU_SHA256=" + hashlib.sha256(data.getvalue()).hexdigest())


if __name__ == "__main__":
    pack(Path.cwd())
