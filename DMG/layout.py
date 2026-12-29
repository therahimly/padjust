"""How the disk image looks when it is opened: writes the Finder's own .DS_Store, without asking the Finder. layout.py /Volumes/Padjust"""
import ctypes, plistlib, struct, sys
vol = sys.argv[1]

def alias(path):
    cs = ctypes.CDLL('/System/Library/Frameworks/CoreServices.framework/CoreServices')
    h = ctypes.c_void_p(); d = ctypes.c_ubyte()
    cs.FSNewAliasFromPath.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint32, ctypes.c_void_p, ctypes.c_void_p]
    cs.GetAliasSize.argtypes = [ctypes.c_void_p]; cs.GetAliasSize.restype = ctypes.c_long
    e = cs.FSNewAliasFromPath(None, path.encode(), 0, ctypes.byref(h), ctypes.byref(d))
    if e or not h.value: raise SystemExit(f'no alias: {e}')
    return ctypes.string_at(ctypes.cast(h, ctypes.POINTER(ctypes.c_void_p))[0], cs.GetAliasSize(h))

def blob(b): return b'blob' + struct.pack('>I', len(b)) + b
def plist(d): return blob(plistlib.dumps(d, fmt=plistlib.FMT_BINARY))
def place(x, y): return blob(struct.pack('>II', x, y) + b'\xff' * 6 + b'\0\0')
def record(name, code, data): return struct.pack('>I', len(name)) + name.encode('utf-16-be') + code + data

window = {'ShowStatusBar': False, 'ShowToolbar': False, 'ShowPathbar': False, 'ShowSidebar': False, 'ShowTabView': False,
          'ContainerShowSidebar': False, 'PreviewPaneVisibility': False, 'SidebarWidth': 180, 'WindowBounds': '{{360, 240}, {640, 448}}'}
icons = {'viewOptionsVersion': 1, 'backgroundType': 2, 'backgroundColorRed': 1.0, 'backgroundColorGreen': 1.0, 'backgroundColorBlue': 1.0,
         'gridOffsetX': 0.0, 'gridOffsetY': 0.0, 'gridSpacing': 100.0, 'arrangeBy': 'none', 'showIconPreview': False, 'showItemInfo': False,
         'labelOnBottom': True, 'textSize': 13.0, 'iconSize': 112.0, 'scrollPositionX': 0.0, 'scrollPositionY': 0.0,
         'backgroundImageAlias': alias(vol + '/.background/background.tiff')}
records = [record('.', b'bwsp', plist(window)), record('.', b'icvl', b'type' + b'icnv'), record('.', b'icvp', plist(icons)),
           record('.', b'vSrn', b'long' + struct.pack('>I', 1)),
           record('Applications', b'Iloc', place(470, 232)), record('Padjust.app', b'Iloc', place(170, 232))]

leaf = struct.pack('>II', 0, len(records)) + b''.join(records)
assert len(leaf) <= 4096
tree = struct.pack('>5I', 2, 0, len(records), 1, 4096)
# Blocks are 2^k long and lie at multiples of their length: 0 root, 1 tree, 2 leaf.
root = struct.pack('>II', 3, 0) + struct.pack('>3I', 2048 | 11, 32 | 5, 4096 | 12) + b'\0' * 4 * 253
root += struct.pack('>I', 1) + b'\x04DSDB' + struct.pack('>I', 1)
used = {5, 11, 12}
for k in range(32): root += struct.pack('>II', 1, 1 << k) if 6 <= k <= 30 and k not in used else struct.pack('>I', 0)
out = bytearray(4 + 8192)
def put(at, b): out[at:at + len(b)] = b
put(0, struct.pack('>I', 1)); put(4, b'Bud1' + struct.pack('>3I', 2048, 2048, 2048)); put(4 + 32, tree); put(4 + 2048, root); put(4 + 4096, leaf)
open(vol + '/.DS_Store', 'wb').write(out)
print('laid out', len(leaf), len(root))
