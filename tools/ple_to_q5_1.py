"""ple_to_q5_1.py - copy a Qwen4 GGUF's PLE table (per_layer_token_embd.weight) into its own GGUF as Q5_1, losslessly.

Strata's engine reads the PLE table as IQ4_NL, Q4_0, Q5_0, Q5_1, Q8_0, BF16, FP8 or NVFP4, but not Q4_1 (AtomicChat's AD-IQ4_XS
stores it as Q4_1). A Q4_1 block (fp16 d, fp16 m, 16 bytes of 4-bit codes) is a Q5_1 block whose fifth bits are all zero
(fp16 d, fp16 m, uint32 qh = 0, the same 16 bytes), so the conversion only inserts four zero bytes per block: every value
stays exactly the same.  The output keeps the source's metadata and holds the one tensor; hand it to the engine with --ple-gguf.

    python ple_to_q5_1.py --gguf model.gguf --out model-ple-q5_1.gguf
"""
import argparse
import struct
import sys

import numpy as np

TYPE_Q4_1, TYPE_Q5_1 = 3, 7
NAME = b"per_layer_token_embd.weight"


def rd(f, fmt):
    return struct.unpack("<" + fmt, f.read(struct.calcsize("<" + fmt)))


def skip_value(f, vtype):
    sizes = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8}
    if vtype in sizes:
        f.seek(sizes[vtype], 1)
    elif vtype == 8:                                   # string
        (n,) = rd(f, "Q"); f.seek(n, 1)
    elif vtype == 9:                                   # array
        (et, n) = rd(f, "IQ")
        if et in sizes:
            f.seek(sizes[et] * n, 1)
        else:
            for _ in range(n):
                skip_value(f, et)
    else:
        raise ValueError(f"unknown GGUF value type {vtype}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--gguf", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    with open(a.gguf, "rb") as f:
        magic, version, n_tensors, n_kv = rd(f, "4sIQQ")
        if magic != b"GGUF":
            sys.exit("not a GGUF file")
        kv_start = f.tell()
        alignment = 32
        for _ in range(n_kv):
            (klen,) = rd(f, "Q"); key = f.read(klen); (vtype,) = rd(f, "I")
            if key == b"general.alignment" and vtype == 4:
                (alignment,) = rd(f, "I")
            else:
                skip_value(f, vtype)
        kv_bytes_end = f.tell()
        found = None
        for _ in range(n_tensors):
            (nlen,) = rd(f, "Q"); name = f.read(nlen); (nd,) = rd(f, "I"); dims = rd(f, "Q" * nd); (ttype, off) = rd(f, "IQ")
            if name == NAME:
                found = (dims, ttype, off)
        data_start = (f.tell() + alignment - 1) // alignment * alignment
        if not found:
            sys.exit("no per_layer_token_embd.weight in this file (a split model keeps it in shard 1)")
        dims, ttype, off = found
        if ttype != TYPE_Q4_1:
            sys.exit(f"the PLE table is type {ttype}, not Q4_1: Strata reads it as it is, nothing to convert")
        n_values = int(np.prod(dims))
        n_blocks = n_values // 32
        f.seek(kv_start)
        kv_blob = f.read(kv_bytes_end - kv_start)

        with open(a.out, "wb") as o:
            o.write(struct.pack("<4sIQQ", b"GGUF", version, 1, n_kv))
            o.write(kv_blob)
            o.write(struct.pack("<Q", len(NAME)) + NAME + struct.pack("<I", len(dims)) + struct.pack("<" + "Q" * len(dims), *dims))
            o.write(struct.pack("<IQ", TYPE_Q5_1, 0))
            pad = (-o.tell()) % alignment
            o.write(b"\0" * pad)
            f.seek(data_start + off)
            chunk = 1 << 20                                  # blocks per step (20 MB in, 24 MB out)
            done = 0
            while done < n_blocks:
                k = min(chunk, n_blocks - done)
                src = np.frombuffer(f.read(k * 20), dtype=np.uint8).reshape(k, 20)
                dst = np.zeros((k, 24), dtype=np.uint8)
                dst[:, 0:4] = src[:, 0:4]                    # d, m
                dst[:, 8:24] = src[:, 4:20]                  # the 4-bit codes; qh (bytes 4..7) stays 0
                o.write(dst.tobytes())
                done += k
                print(f"\r  PLE Q4_1 -> Q5_1: {done * 100 // n_blocks}%", end="", flush=True)
    print(f"\nwrote {a.out}: per_layer_token_embd.weight {list(dims)} as Q5_1 ({n_blocks * 24 / 2**30:.2f} GiB)")


if __name__ == "__main__":
    main()
