"""Minimal FDT (device tree blob) reader - pure python, no dependencies."""
import struct

FDT_MAGIC = 0xd00dfeed
BEGIN_NODE, END_NODE, PROP, NOP, END = 1, 2, 3, 4, 9


class Node:
    __slots__ = ('name', 'props', 'children')

    def __init__(self, name):
        self.name = name
        self.props = []
        self.children = []

    def get(self, name):
        for n, v in self.props:
            if n == name:
                return v
        return None

    def child(self, name):
        for c in self.children:
            if c.name == name:
                return c
        return None

    def walk(self, parent=''):
        p = (parent + '/' + self.name) if parent else ('/' + self.name)
        yield p, self
        for c in self.children:
            yield from c.walk(p)


def parse(blob):
    if struct.unpack_from('>I', blob, 0)[0] != FDT_MAGIC:
        raise ValueError('not an FDT')
    totalsize, off_struct, off_strings, off_rsvmap = struct.unpack_from('>4I', blob, 4)
    size_strings, size_struct = struct.unpack_from('>2I', blob, 32)
    strings = blob[off_strings:off_strings + size_strings]
    o = off_struct
    end = off_struct + size_struct
    stack = []
    root = None

    def read_str(off):
        i = strings.index(b'\x00', off)
        return strings[off:i].decode()

    while o < end:
        tok = struct.unpack_from('>I', blob, o)[0]
        o += 4
        if tok == BEGIN_NODE:
            i = blob.index(b'\x00', o)
            name = blob[o:i].decode()
            o = (i + 1 + 3) & ~3
            node = Node(name)
            if stack:
                stack[-1].children.append(node)
            else:
                root = node
            stack.append(node)
        elif tok == END_NODE:
            stack.pop()
        elif tok == PROP:
            plen, nameoff = struct.unpack_from('>II', blob, o)
            o += 8
            stack[-1].props.append((read_str(nameoff), blob[o:o + plen]))
            o = (o + plen + 3) & ~3
        elif tok == NOP:
            pass
        elif tok == END:
            break
        else:
            raise ValueError(f'bad token {tok} at {o - 4}')
    return root


def u32s(data):
    return list(struct.unpack(f'>{len(data) // 4}I', data))


def str_of(data):
    return data.rstrip(b'\x00').decode(errors='replace')
