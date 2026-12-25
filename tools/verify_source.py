"""Validate source package and the real entry points independently."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
from subprocess import check_output, run
from tempfile import TemporaryDirectory
from zipfile import ZipFile
from package_source import FILES, build

parser = ArgumentParser(description=__doc__)
parser.add_argument("--docker-image", help="CI only: use the same pinned Elixir image")
args = parser.parse_args()
with TemporaryDirectory() as directory:
    root = Path(directory)
    a, b = root / "a.zip", root / "b.zip"
    build(a)
    build(b)
    data = a.read_bytes()
    assert data == b.read_bytes()
    source = root / "source"
    with ZipFile(a) as archive:
        assert archive.testzip() is None
        assert archive.namelist() == sorted(FILES)
        archive.extractall(source)
    prefix = ["elixir"]
    if args.docker_image:
        prefix = ["docker", "run", "--rm", "--network", "none", "-v",
                  f"{source}:/work:ro", "-w", "/work", args.docker_image, "elixir"]
    for command in (["main.exs", "--self-test"], ["tournament_test.exs"]):
        run(prefix + command, cwd=source, check=True)
    demo = check_output(prefix + ["main.exs", "--demo"], cwd=source, text=True)
    assert '"Equipe Azul" => 10' in demo and '"Equipe Verde" => 0' in demo
    print(f"Source ZIP: {len(data)} bytes SHA-256 {sha256(data).hexdigest()}")
