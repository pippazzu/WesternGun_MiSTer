"""Minimal ctypes driver for the ngspice shared library (ngspice.dll / libngspice).

Found automatically in a KiCad install, or set NGSPICE_LIB to the library path.
Only what the sound reference needs: load a netlist, run it, read vectors.
"""
import ctypes as C
import os
import sys
from pathlib import Path

import numpy as np

_CANDIDATES = [
    os.environ.get("NGSPICE_LIB", ""),
    r"C:\Program Files\KiCad\10.0\bin\ngspice.dll",
    r"C:\Program Files\KiCad\9.0\bin\ngspice.dll",
    r"C:\Program Files\KiCad\8.0\bin\ngspice.dll",
    "/usr/lib/x86_64-linux-gnu/libngspice.so.0",
    "/usr/lib/libngspice.so",
    "/opt/homebrew/lib/libngspice.dylib",
]


class _VecInfo(C.Structure):
    _fields_ = [("name", C.c_char_p), ("type", C.c_int), ("flags", C.c_short),
                ("realdata", C.POINTER(C.c_double)), ("compdata", C.c_void_p),
                ("length", C.c_int)]


_OUT = C.CFUNCTYPE(C.c_int, C.c_char_p, C.c_int, C.c_void_p)
_STAT = C.CFUNCTYPE(C.c_int, C.c_char_p, C.c_int, C.c_void_p)
_EXIT = C.CFUNCTYPE(C.c_int, C.c_int, C.c_bool, C.c_bool, C.c_int, C.c_void_p)


class NgSpice:
    def __init__(self, verbose=False):
        path = next((p for p in _CANDIDATES if p and Path(p).exists()), None)
        if path is None:
            sys.exit("ngspice shared library not found; set NGSPICE_LIB")
        if os.name == "nt":
            os.add_dll_directory(str(Path(path).parent))
        self.path = path
        self.lib = C.CDLL(path)
        self.log: list[str] = []
        self.verbose = verbose

        def out(s, _id, _u):
            line = s.decode(errors="replace")
            self.log.append(line)
            if verbose:
                print(line)
            return 0

        self._cb = (_OUT(out), _STAT(lambda s, i, u: 0), _EXIT(lambda *a: 0))
        self.lib.ngSpice_Init(self._cb[0], self._cb[1], self._cb[2], None, None, None, None)
        self.lib.ngGet_Vec_Info.restype = C.POINTER(_VecInfo)
        self.lib.ngSpice_CurPlot.restype = C.c_char_p
        self.lib.ngSpice_AllVecs.restype = C.POINTER(C.c_char_p)

    def codemodels(self, *names: str):
        """Load XSPICE code model libraries (e.g. 'digital', 'analog') shipped next to the DLL."""
        base = Path(self.path).parent.parent / "lib" / "ngspice"
        for n in names:
            p = base / f"{n}.cm"
            if not p.exists():
                sys.exit(f"code model {p} not found")
            s = str(p)
            if os.name == "nt" and " " in s:  # ngspice's command parser splits on spaces
                buf = C.create_unicode_buffer(1024)
                C.windll.kernel32.GetShortPathNameW(s, buf, 1024)
                s = buf.value
            self.cmd("codemodel " + s.replace("\\", "/"))

    def cmd(self, c: str):
        self.lib.ngSpice_Command(c.encode())

    def load(self, netlist: str):
        lines = [l for l in netlist.splitlines()]
        arr = (C.c_char_p * (len(lines) + 1))(*[l.encode() for l in lines], None)
        self.cmd("destroy all")
        self.cmd("reset")
        rc = self.lib.ngSpice_Circ(arr)
        if rc != 0:
            raise RuntimeError("ngSpice_Circ failed:\n" + "\n".join(self.log[-30:]))

    def run(self):
        self.log.clear()
        self.cmd("run")
        bad = [l for l in self.log if "rror" in l or "singular" in l or "too small" in l]
        if bad:
            raise RuntimeError("ngspice run failed:\n" + "\n".join(self.log[-40:]))

    def vec(self, name: str) -> np.ndarray:
        p = self.lib.ngGet_Vec_Info(name.encode())
        if not p:
            raise KeyError(name)
        v = p.contents
        if v.realdata:
            return np.ctypeslib.as_array(v.realdata, shape=(v.length,)).copy()
        a = np.ctypeslib.as_array(C.cast(v.compdata, C.POINTER(C.c_double)), shape=(2 * v.length,))
        return a[0::2] + 1j * a[1::2]
