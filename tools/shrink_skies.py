"""Drop mip zero from the eight original BC7 skies, keeping all remaining blocks intact."""
from pathlib import Path
from struct import pack_into, unpack_from

ROOT = Path(__file__).resolve().parents[1] / "mod/system/cfg/ppfilters/purelcs_scripts/noctis"


def shrink(path):
    data = path.read_bytes()
    header = bytearray(data[:148])
    height, width, size, depth, levels = unpack_from("<5I", header, 12)
    if width == 4096:
        raise ValueError(f"{path.name} is already 4096 wide")
    if (header[:4] != b"DDS " or header[84:88] != b"DX10"
            or unpack_from("<4I", header, 128) != (98, 3, 0, 1)
            or (width, height, size, levels) != (8192, 2048, 16777216, 14)):
        raise ValueError(f"Unexpected BC7 header in {path.name}")
    payload = data[148 + size:]
    if len(payload) != sum(max(4, width >> i) * max(4, height >> i) for i in range(1, levels)):
        raise ValueError(f"Incomplete mip chain in {path.name}")
    pack_into("<5I", header, 12, height // 2, width // 2, size // 4, depth, levels - 1)
    return header + payload


if __name__ == "__main__":
    # Validate the complete set before changing any file.
    files = {p: shrink(p) for pattern in ("dusk_*.dds", "night_*.dds") for p in ROOT.glob(pattern)}
    if len(files) != 8:
        raise SystemExit("Expected eight skies")
    for path, result in files.items():
        tmp = path.with_suffix(".dds.tmp")
        with tmp.open("xb") as out:
            out.write(result)
        if tmp.read_bytes() != result:
            raise OSError(f"Verification failed for {path.name}")
        tmp.replace(path)
        print(path.name, path.stat().st_size)
