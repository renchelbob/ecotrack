import subprocess
import sys


def main(image: str) -> None:
    usage = subprocess.check_output(
        ["docker", "run", "--rm", image, "du", "-sk", "/usr/local", "/app"], text=True
    )
    size_kib = sum(int(line.split()[0]) for line in usage.splitlines())
    uid = subprocess.check_output(["docker", "run", "--rm", image, "id", "-u"], text=True).strip()
    subprocess.run(
        [
            "docker", "run", "--rm", image, "python", "-c",
            "from importlib.util import find_spec; "
            "assert all(find_spec(x) is None for x in "
            "('osgeo', 'shapely', 'fiona', 'geopandas', 'pyproj'))",
        ],
        check=True,
    )
    print(f"{image}: Python and app use {size_kib:,} KiB on disk, runtime UID {uid}")
    if size_kib > 100 * 1024 or uid != "10001":
        raise SystemExit("Python runtime footprint or runtime UID violates the required limit")


if __name__ == "__main__":
    main(sys.argv[1])
