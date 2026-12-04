#!/usr/bin/env python3
"""Make a KayKit character GLB loadable by the dancer (skills/dancer).

SURI's loader (figure_model.cpp) reads one skinned mesh, so every mesh's primitives are merged into
the first mesh and the other mesh nodes are dropped; every clip but those named with --keep is
dropped, and the binary buffer is rewritten with only the views still referenced.

    scripts/dancer_slim_glb.py IN.glb OUT.glb --keep Idle --rename Idle=Idle_02
"""
import argparse
import json
import struct


def read_glb(path):
    with open(path, "rb") as f:
        data = f.read()
    if data[:4] != b"glTF":
        raise SystemExit(f"{path}: not a GLB")
    off, doc, bin_ = 12, None, b""
    while off < len(data):
        length, kind = struct.unpack_from("<II", data, off)
        chunk = data[off + 8: off + 8 + length]
        if kind == 0x4E4F534A:
            doc = json.loads(chunk)
        elif kind == 0x004E4942:
            bin_ = chunk
        off += 8 + length
    return doc, bin_


def write_glb(path, doc, bin_):
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    bin_ += b"\0" * (-len(bin_) % 4)
    total = 12 + 8 + len(js) + 8 + len(bin_)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(bin_), 0x004E4942) + bin_)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--keep", action="append", default=[], help="a clip to keep")
    ap.add_argument("--rename", action="append", default=[], help="OLD=NEW clip name")
    a = ap.parse_args()
    doc, bin_ = read_glb(a.src)

    # One mesh: every primitive of every mesh, on the first mesh node.
    meshes = doc["meshes"]
    merged = {"name": "Merged", "primitives": [p for m in meshes for p in m["primitives"]]}
    doc["meshes"] = [merged]
    first = next(i for i, n in enumerate(doc["nodes"]) if "mesh" in n)
    drop = {i for i, n in enumerate(doc["nodes"]) if "mesh" in n and i != first}
    doc["nodes"][first]["mesh"] = 0
    remap, nodes = {}, []
    for i, n in enumerate(doc["nodes"]):
        if i not in drop:
            remap[i] = len(nodes)
            nodes.append(n)
    for n in nodes:
        if "children" in n:
            n["children"] = [remap[c] for c in n["children"] if c in remap]
    doc["nodes"] = nodes
    for s in doc.get("scenes", []):
        s["nodes"] = [remap[c] for c in s["nodes"] if c in remap]
    for s in doc.get("skins", []):
        s["joints"] = [remap[j] for j in s["joints"]]
        if "skeleton" in s:
            s["skeleton"] = remap[s["skeleton"]]

    renames = dict(r.split("=", 1) for r in a.rename)
    anims = [x for x in doc.get("animations", []) if x.get("name") in a.keep]
    for x in anims:
        x["name"] = renames.get(x["name"], x["name"])
        for ch in x["channels"]:
            ch["target"]["node"] = remap[ch["target"]["node"]]
    doc["animations"] = anims

    # Keep only the accessors and buffer views still referenced; rebuild the buffer.
    used_acc = set()
    for p in merged["primitives"]:
        used_acc.update(p["attributes"].values())
        if "indices" in p:
            used_acc.add(p["indices"])
    for s in doc.get("skins", []):
        if "inverseBindMatrices" in s:
            used_acc.add(s["inverseBindMatrices"])
    for x in anims:
        for smp in x["samplers"]:
            used_acc.update((smp["input"], smp["output"]))
    acc_map = {old: new for new, old in enumerate(sorted(used_acc))}
    accessors = [doc["accessors"][i] for i in sorted(used_acc)]
    used_bv = {acc["bufferView"] for acc in accessors if "bufferView" in acc}
    used_bv.update(img["bufferView"] for img in doc.get("images", []) if "bufferView" in img)
    bv_map, views, out = {}, [], bytearray()
    for old in sorted(used_bv):
        bv = dict(doc["bufferViews"][old])
        start = bv.get("byteOffset", 0)
        out += b"\0" * (-len(out) % 4)
        bv["byteOffset"] = len(out)
        out += bin_[start: start + bv["byteLength"]]
        bv_map[old] = len(views)
        views.append(bv)
    for acc in accessors:
        if "bufferView" in acc:
            acc["bufferView"] = bv_map[acc["bufferView"]]
    for img in doc.get("images", []):
        if "bufferView" in img:
            img["bufferView"] = bv_map[img["bufferView"]]
    for p in merged["primitives"]:
        p["attributes"] = {k: acc_map[v] for k, v in p["attributes"].items()}
        if "indices" in p:
            p["indices"] = acc_map[p["indices"]]
    for s in doc.get("skins", []):
        if "inverseBindMatrices" in s:
            s["inverseBindMatrices"] = acc_map[s["inverseBindMatrices"]]
    for x in anims:
        for smp in x["samplers"]:
            smp["input"], smp["output"] = acc_map[smp["input"]], acc_map[smp["output"]]
    doc["accessors"], doc["bufferViews"] = accessors, views
    doc["buffers"] = [{"byteLength": len(out)}]
    write_glb(a.dst, doc, bytes(out))


if __name__ == "__main__":
    main()
