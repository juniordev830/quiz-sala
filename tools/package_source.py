"""Create a deterministic source-only ZIP for private local validation."""
from argparse import ArgumentParser
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
FILES = (
    "ARQUITETURA.md", "CHANGELOG.md", "README.md", "VERSION",
    "docs/ENGENHARIA_REVERSA.md", "docs/GUIA_DE_VALIDACAO.md",
    "docs/SPEC-FECHAMENTO-CONDICIONAL.md", "docs/SPEC-ORDEM-DA-APURACAO.md",
    "docs/SPEC-PROGRESSO-DA-RODADA.md", "main.exs", "tournament.exs",
    "tournament_test.exs", "tools/benchmark.exs", "tools/package_source.py",
    "tools/verify_source.py",
)


def build(output: Path) -> None:
    assets = []
    for name in sorted(FILES):
        path = ROOT / name
        if not path.is_file() or path.resolve() != path:
            raise ValueError(f"expected regular file: {name}")
        assets.append((name, path.read_bytes()))
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "x", compression=ZIP_STORED) as archive:
        for name, data in assets:
            info = ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path,
                        default=ROOT / "dist/quiz-sala-0.1.0-source.zip")
    build(parser.parse_args().output)
