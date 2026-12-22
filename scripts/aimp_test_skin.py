#!/usr/bin/env python3
"""Unpack an AIMP 4 skin (.acs4) to a folder you can edit, and pack such a folder back into one: the
way to make a test skin for AIMP 5.40 under Wine (skills/aimp-skin-guide/reference/harness.md
§ The oracle), a corpus skin with the one thing under test swapped in.

  scripts/aimp_test_skin.py unpack <skin.acs4> <dir>
  scripts/aimp_test_skin.py pack <dir> <out.acs4>

unpack writes every entry under <dir>/entries/ (names percent-encode `/`, `\\` and `%`), each BXML
form as indented text XML, every other entry as stored, and <dir>/meta.json (name, author,
description, engine version, the entry order). pack reads the same back: a `.xml` entry that is text
is written as BXML; `<entry>.png` beside an `.img` entry with no `.img` of its own, or replacing one,
is written as an ACLIMG32 picture laid out by `<entry>.png.json` (frames, stacked, margins
[l,t,r,b], content [l,t,r,b], fill 0/1/2 (`layt_fill` sets `layt`'s apart from `draw`'s, as GPbasic's
`MainClient.Texture` has them: 0 and 1), columns [x,w,x,w], draw flags; all optional). The archive
is written unscrambled (a zero key) with no preview. Format: reference/format.md.

Built from format.md alone. Checked (2026-12-13): all 3,327 BXML documents of the corpus's 193 .acs4
come back byte for byte through the BXML reader and writer (pack writes only .xml entries back as
BXML: an unpacked .imgset is packed as text XML), and Unminable Dark 1.2 unpacked and packed renders identically in the probe
and in AIMP 5.40 (both windows, every pixel).
"""
import json, os, struct, sys, zlib
import xml.etree.ElementTree as ET

def _quote(name):
    if name in ('', '.', '..'):
        raise ValueError(f'an entry named {name!r} cannot be a file')
    return name.replace('%', '%25').replace('/', '%2F').replace('\\', '%5C')

def _unquote(name):
    return name.replace('%2F', '/').replace('%5C', '\\').replace('%25', '%')

class Reader:
    def __init__(self, data, at=0):
        self.data, self.at = data, at
    def take(self, n):
        if self.at + n > len(self.data):
            raise ValueError(f'read past the end at {self.at}')
        b = self.data[self.at:self.at + n]; self.at += n; return b
    def u8(self): return self.take(1)[0]
    def u16(self): return struct.unpack('<H', self.take(2))[0]
    def u32(self): return struct.unpack('<I', self.take(4))[0]
    def name(self): return self.take(self.u16() * 2).decode('utf-16-le')

def _xor(data, key, offset):
    return bytes(b ^ key[(offset + i) % 4] for i, b in enumerate(data))

def read_acs4(data):
    if data[:4] != b'ACS4':
        raise ValueError('not an .acs4')
    version = struct.unpack('<I', data[5:9])[0]
    key = [0] * 4
    for i, c in enumerate(b'3SCA'):
        key[(9 + i) % 4] = data[9 + i] ^ c
    meta_len = struct.unpack('<I', data[13:17])[0]
    meta = Reader(_xor(data[17:17 + meta_len], key, 17))
    name, author, about = meta.name(), meta.name(), meta.name()
    body = 17 + meta_len + 4
    raw = _xor(data[body:], key, body)
    # Held to the engine's own limit (AIMPSkinPolicy.inflatedBytes, 1 GiB): a crafted body is not a bomb here either.
    limit = 1 << 30
    inflater = zlib.decompressobj(-15)
    inflated = inflater.decompress(raw[2:], limit)
    if inflater.unconsumed_tail:
        raise ValueError(f'the body inflates past {limit} bytes')
    if not inflater.eof:
        raise ValueError('the body is a truncated zlib stream')
    toc = Reader(inflated)
    table = [(toc.name(), toc.u32(), toc.u32()) for _ in range(toc.u32())]
    blob = toc.at
    for n, o, s in table:
        if blob + o + s > len(inflated):
            raise ValueError(f'{n} lies past the end of the body')
    entries = [(n, inflated[blob + o: blob + o + s]) for n, o, s in table]
    return {'name': name, 'author': author, 'description': about, 'version': version}, entries

def _w_name(s):
    b = s.encode('utf-16-le'); return struct.pack('<H', len(b) // 2) + b

def write_acs4(meta, entries):
    blob, table, at = b'', b'', 0
    for name, data in entries:
        table += _w_name(name) + struct.pack('<II', at, len(data)); blob += data; at += len(data)
    inflated = struct.pack('<I', len(entries)) + table + blob
    block = _w_name(meta['name']) + _w_name(meta['author']) + _w_name(meta['description']) + b'\x00'
    return (b'ACS4\x00' + struct.pack('<I', meta.get('version', 450)) + b'3SCA' + struct.pack('<I', len(block)) + block
            + struct.pack('<I', len(inflated)) + zlib.compress(inflated, 9))

# BXML: "BXML", u32 version, root node. A node: u16 ASCII tag, u8 flags (1 attributes, 2 children,
# 4 text), then text (u32 UTF-16LE), attributes (u32 count, {u16 ASCII name, u16 UTF-16LE value}),
# children (u32 count): an .imgset's <image dpi="96">name</image>.
def bxml_to_element(data):
    r = Reader(data, 8)
    def node():
        tag = r.take(r.u16()).decode('ascii'); flags = r.u8()
        el = ET.Element(tag)
        if flags & 4:
            el.text = r.take(r.u32() * 2).decode('utf-16-le')
        if flags & 1:
            for _ in range(r.u32()):
                k = r.take(r.u16()).decode('ascii'); el.set(k, r.take(r.u16() * 2).decode('utf-16-le'))
        if flags & 2:
            for _ in range(r.u32()): el.append(node())
        return el
    version = struct.unpack('<I', data[4:8])[0]
    return version, node()

def element_to_bxml(el, version):
    def node(e):
        out = struct.pack('<H', len(e.tag)) + e.tag.encode('ascii')
        kids = list(e)
        text = e.text if e.text is not None and (not kids and e.text.strip() != '' or e.get('__text') == '1') else None
        attrs = [(k, v) for k, v in e.attrib.items() if k != '__text']
        flags = (1 if attrs else 0) | (2 if kids else 0) | (4 if text is not None else 0)
        out += bytes([flags])
        if text is not None:
            tb = text.encode('utf-16-le'); out += struct.pack('<I', len(tb) // 2) + tb
        if attrs:
            out += struct.pack('<I', len(attrs))
            for k, v in attrs:
                vb = v.encode('utf-16-le')
                out += struct.pack('<H', len(k)) + k.encode('ascii') + struct.pack('<H', len(vb) // 2) + vb
        if kids:
            out += struct.pack('<I', len(kids)) + b''.join(node(k) for k in kids)
        return out
    return b'BXML' + struct.pack('<I', version) + node(el)

def aclimg32(png, spec):
    from PIL import Image
    im = Image.open(png).convert('RGBA')
    w, h = im.size
    px = bytearray()
    for r, g, b, a in im.getdata():  # premultiplied BGRA, top row first
        px += bytes([b * a // 255, g * a // 255, r * a // 255, a])
    def chunk(tag, data): return tag.encode('ascii') + struct.pack('<I', len(data)) + data
    m, c, cols = spec.get('margins', [0] * 4), spec.get('content', [0] * 4), spec.get('columns', [0] * 4)
    layt = (bytes([1 if spec.get('stacked') else 0]) + struct.pack('<I', spec.get('frames', 1))
            + struct.pack('<4i', *m) + struct.pack('<4i', *c) + bytes([spec.get('layt_fill', spec.get('fill', 0))]) + struct.pack('<4I', *cols))
    draw = struct.pack('<I', spec.get('draw', 0)) + bytes([spec.get('fill', 0)])
    chunks = [chunk('bits', struct.pack('<III', 3, w, h) + bytes(px)), chunk('layt', layt), chunk('draw', draw)]
    return b'ACLIMG32' + struct.pack('<II', 1, len(chunks)) + b''.join(chunks)

def unpack(skin, out):
    with open(skin, 'rb') as f: meta, entries = read_acs4(f.read())
    os.makedirs(os.path.join(out, 'entries'), exist_ok=True)
    meta['order'], meta['bxml'] = [n for n, _ in entries], {}
    for name, data in entries:
        path = os.path.join(out, 'entries', _quote(name))
        if data[:4] == b'BXML':
            version, el = bxml_to_element(data)
            meta['bxml'][name] = version
            ET.indent(el)
            data = ET.tostring(el, encoding='utf-8')
        with open(path, 'wb') as f: f.write(data)
    with open(os.path.join(out, 'meta.json'), 'w') as f: json.dump(meta, f, ensure_ascii=False, indent=1)
    print(f'UNPACKED {len(entries)} entries {out}')

def pack(src, out):
    with open(os.path.join(src, 'meta.json')) as f: meta = json.load(f)
    folder = os.path.join(src, 'entries')
    present = {_unquote(n) for n in os.listdir(folder) if not n.endswith(('.png', '.png.json'))}
    pngs = {_unquote(n[:-4]) for n in os.listdir(folder) if n.endswith('.png')}
    names = [n for n in meta['order'] if n in present or n in pngs]
    names += sorted((present | pngs) - set(names))
    entries = []
    for name in names:
        path = os.path.join(folder, _quote(name))
        if name in pngs:
            spec_path = path + '.png.json'
            spec = json.load(open(spec_path)) if os.path.exists(spec_path) else {}
            data = aclimg32(path + '.png', spec)
        else:
            data = open(path, 'rb').read()
            if name.lower().endswith('.xml') and data.lstrip()[:1] == b'<':
                el = ET.fromstring(data)
                for e in el.iter():  # indentation is not text
                    if e.text is not None and not e.text.strip() and len(e): e.text = None
                data = element_to_bxml(el, meta['bxml'].get(name, 1))
        entries.append((name, data))
    with open(out, 'wb') as f: f.write(write_acs4(meta, entries))
    print(f'PACKED {len(entries)} entries {out}')

if __name__ == '__main__':
    if len(sys.argv) != 4 or sys.argv[1] not in ('unpack', 'pack'):
        sys.exit(__doc__)
    (unpack if sys.argv[1] == 'unpack' else pack)(sys.argv[2], sys.argv[3])
