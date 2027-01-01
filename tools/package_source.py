"""Create a deterministic source-only ZIP for private local validation."""
from argparse import ArgumentParser
from pathlib import Path
import os
import stat
from tempfile import NamedTemporaryFile
from zipfile import ZIP_STORED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
FILES = (
    "ARQUITETURA.md", "CHANGELOG.md", "README.md", "VERSION",
    "docs/ENGENHARIA_REVERSA.md", "docs/GUIA_DE_VALIDACAO.md",
    "docs/SPEC-FECHAMENTO-CONDICIONAL.md", "docs/SPEC-ORDEM-DA-APURACAO.md",
    "docs/SPEC-PROGRESSO-DA-RODADA.md", "main.exs", "tournament.exs",
    "tournament_test.exs", "tools/benchmark.exs", "tools/package_source.py",
    "tools/verify_source.py", "tools/test_package_source.py",
)


MAX_SOURCE_BYTES = 2_000_000


def identity(st):
    return st.st_dev, st.st_ino, st.st_mode, st.st_size, st.st_mtime_ns, st.st_ctime_ns


def source_identity(path):
    st = path.lstat()
    if (not stat.S_ISREG(st.st_mode) or path.resolve() != path
            or st.st_size > MAX_SOURCE_BYTES):
        raise ValueError(f"invalid source: {path.name}")
    return identity(st)


def build(output: Path) -> None:
    if os.path.lexists(output):
        raise FileExistsError(output)
    assets = []
    observed = {}
    for name in sorted(FILES):
        path = ROOT / name
        expected = source_identity(path)
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd, "rb") as stream:
            if identity(os.fstat(stream.fileno())) != expected:
                raise ValueError(f"source changed: {name}")
            data = stream.read(MAX_SOURCE_BYTES + 1)
            if (len(data) > MAX_SOURCE_BYTES or len(data) != expected[3]
                    or identity(os.fstat(stream.fileno())) != expected):
                raise ValueError(f"source changed or oversized: {name}")
        observed[name] = expected
        assets.append((name, data))

    def check_sources():
        for name, expected in observed.items():
            if source_identity(ROOT / name) != expected:
                raise ValueError(f"source changed: {name}")

    check_sources()
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = None
    try:
        with NamedTemporaryFile(dir=output.parent, prefix=".quiz-source-", delete=False) as file:
            temporary = Path(file.name)
            with ZipFile(file, "w", compression=ZIP_STORED) as archive:
                for name, data in assets:
                    info = ZipInfo(name, (1980, 1, 1, 0, 0, 0))
                    info.create_system = 3
                    info.external_attr = 0o100644 << 16
                    archive.writestr(info, data)
            file.flush()
            os.fsync(file.fileno())
        with ZipFile(temporary) as archive:
            if archive.namelist() != sorted(FILES) or archive.testzip() is not None:
                raise ValueError("invalid staged archive")
        check_sources()
        os.link(temporary, output)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path,
                        default=ROOT / "dist/quiz-sala-0.1.0-source.zip")
    build(parser.parse_args().output)
