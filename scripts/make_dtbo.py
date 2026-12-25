#!/usr/bin/env python3
"""Build an Android dtbo.img from one or more dtbo overlay blobs.

The generated image uses the same header layout as AOSP mkdtimg:
magic, total_size, header_size, dt_entry_size, dt_entry_count,
dt_entries_offset, page_size, version, followed by entries and overlay data.
The image is padded to a 4096-byte boundary so avbtool can append the AVB
footer without changing the original image size semantics.
"""

import argparse
import pathlib
import struct

DTBO_MAGIC = 0xD7B7AB1E
FDT_MAGIC = b"\xd0\x0d\xfe\xed"
HEADER_SIZE = 32
ENTRY_SIZE = 32


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True, help="Output dtbo image path")
    parser.add_argument("--page-size", type=int, default=4096)
    parser.add_argument("dtbos", nargs="+", help="Overlay dtbo files")
    args = parser.parse_args()

    overlays = []
    for name in args.dtbos:
        path = pathlib.Path(name)
        blob = path.read_bytes()
        if blob[:4] != FDT_MAGIC:
            raise SystemExit(f"{path} is not a valid FDT overlay blob")
        overlays.append((path.name, blob))

    data_offset = HEADER_SIZE + ENTRY_SIZE * len(overlays)
    total_size = data_offset + sum(len(blob) for _, blob in overlays)

    image = bytearray(total_size)
    image[:HEADER_SIZE] = struct.pack(
        ">8I",
        DTBO_MAGIC,
        total_size,
        HEADER_SIZE,
        ENTRY_SIZE,
        len(overlays),
        HEADER_SIZE,
        args.page_size,
        0,
    )

    cursor = data_offset
    for index, (name, blob) in enumerate(overlays):
        entry = struct.pack(
            ">8I",
            len(blob),
            cursor,
            0,  # id
            0,  # revision
            0,  # custom[0]
            0,  # custom[1]
            0,  # custom[2]
            0,  # custom[3]
        )
        image[HEADER_SIZE + index * ENTRY_SIZE : HEADER_SIZE + (index + 1) * ENTRY_SIZE] = entry
        image[cursor : cursor + len(blob)] = blob
        cursor += len(blob)
        print(f"overlay[{index}] {name}: {len(blob)} bytes")

    aligned_size = (len(image) + args.page_size - 1) // args.page_size * args.page_size
    image.extend(b"\0" * (aligned_size - len(image)))

    out = pathlib.Path(args.out)
    out.write_bytes(image)
    print(
        f"Wrote {out}: {len(image)} bytes "
        f"(dtbo table total_size={total_size}, overlays={len(overlays)})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
