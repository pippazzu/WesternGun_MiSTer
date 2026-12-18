"""Linear networks of one block, discretised exactly.

A block's network is written as nodal equations

    C v' + G v = B u

over its node voltages v, with u the block's inputs (named; held constant over a step).
Every source is a Norton (a conductance and a current), so there are no voltage-source
branches: C is the capacitors' matrix, G holds the conductances and the linearised
transconductances.

C is singular when some nodes have no capacitor (algebraic nodes) or a group of nodes is
joined only by capacitors (a floating common mode). Its eigenvectors split v into a
dynamic part z (the range of C, which is the capacitor charges up to a fixed matrix) and
an algebraic part w, which the remaining equations fix from z and u. That needs every
algebraic direction to have a resistive path, as in the real circuit.

The dynamic part is a linear ODE z' = A z + Bz u, stepped exactly with the matrix
exponential (u held over the step). So between switchings a block is an exact digital
filter of its circuit; the step size only matters at the switchings.

A block's modes (an amplifier at a limit, a switch closed) change G and B but never C,
so z is the same quantity in every mode, and a switch from one mode to another keeps
the capacitors' charges, as the circuit does.

A port is one nonlinear current: i = f(e . v) into the nodes along the vector d (a
junction between two nodes, or several couples currents such as a transistor's base and
collector). Over a step the current is held at its value at the end of the step, so the
port voltage there is

    e . v[n+1] = a . z[n] + b . u + k i

and i = f(a . z[n] + b . u + k i) is one equation in one unknown, solved by a table of
its solution against p = a . z[n] + b . u (tables.py).
"""
import numpy as np
from scipy.linalg import expm


class Net:
    """Nodal equations of a block. Nodes are names; '0' is ground."""

    def __init__(self, nodes, inputs):
        self.nodes = list(nodes)
        self.idx = {n: i for i, n in enumerate(self.nodes)}
        self.inputs = list(inputs)
        self.uidx = {n: i for i, n in enumerate(self.inputs)}
        n, m = len(self.nodes), len(self.inputs)
        self.C = np.zeros((n, n))
        self.G = np.zeros((n, n))
        self.B = np.zeros((n, m))

    def _i(self, node):
        return None if node == "0" else self.idx[node]

    def _stamp(self, M, a, b, x):
        ia, ib = self._i(a), self._i(b)
        if ia is not None:
            M[ia, ia] += x
        if ib is not None:
            M[ib, ib] += x
        if ia is not None and ib is not None:
            M[ia, ib] -= x
            M[ib, ia] -= x

    def r(self, a, b, ohms):
        self._stamp(self.G, a, b, 1.0 / ohms)

    def g(self, a, b, siemens):
        self._stamp(self.G, a, b, siemens)

    def c(self, a, b, farads):
        self._stamp(self.C, a, b, farads)

    def vccs(self, p, n, cp, cn, gm):
        """Current gm (v(cp) - v(cn)) flowing out of node p into node n (through the
        element, so out of the network at p)."""
        for node, sgn in ((p, 1.0), (n, -1.0)):
            i = self._i(node)
            if i is None:
                continue
            for cnode, csgn in ((cp, 1.0), (cn, -1.0)):
                j = self._i(cnode)
                if j is not None:
                    self.G[i, j] += sgn * csgn * gm

    def current(self, node, inp, k=1.0):
        """Current k * u[inp] into node."""
        i = self._i(node)
        if i is not None:
            self.B[i, self.uidx[inp]] += k

    def source(self, node, inp, ohms, scale=1.0):
        """A voltage scale * u[inp] behind a resistor into node (a Norton)."""
        self.r(node, "0", ohms)
        self.current(node, inp, scale / ohms)

    def vec(self, spec):
        """Node vector from {node: coefficient}."""
        v = np.zeros(len(self.nodes))
        for node, k in spec.items():
            i = self._i(node)
            if i is not None:
                v[i] += k
        return v

    def copy(self):
        other = Net(self.nodes, self.inputs)
        other.C, other.G, other.B = self.C.copy(), self.G.copy(), self.B.copy()
        return other


def split(C, tol=1e-17):
    """Orthonormal bases of the range (dynamic) and null space (algebraic) of C."""
    w, V = np.linalg.eigh(C)
    keep = w > tol
    return V[:, keep], w[keep], V[:, ~keep]


class Step:
    """One mode of a network, discretised for step dt.

    z[n+1] = Ad z[n] + Bd u + Di i;  v = Hz z + Hu u + Hi i.
    The state z is the projection of v onto the range of C (the same in every mode).
    ports: list of (d, e) node vectors (see the module's docstring); i holds their
    currents, held over the step."""

    def __init__(self, net: Net, dt, ports=()):
        V1, s1, V2 = split(net.C)
        self.V1 = V1
        G, B = net.G, net.B
        nu = B.shape[1]
        if ports:
            B = np.column_stack([B] + [d for d, _ in ports])
        m = B.shape[1]
        if V2.shape[1]:
            Gaa = V2.T @ G @ V2
            Kz = -np.linalg.solve(Gaa, V2.T @ G @ V1)      # w = Kz z + Ku u
            Ku = np.linalg.solve(Gaa, V2.T @ B)
        else:
            Kz = np.zeros((0, V1.shape[1]))
            Ku = np.zeros((0, m))
        A = -(V1.T @ G @ V1 + V1.T @ G @ V2 @ Kz) / s1[:, None]
        Bz = (V1.T @ B - V1.T @ G @ V2 @ Ku) / s1[:, None]
        nz = V1.shape[1]
        M = np.zeros((nz + m, nz + m))
        M[:nz, :nz] = A * dt
        M[:nz, nz:] = Bz * dt
        E = expm(M)
        Ad, Bd = E[:nz, :nz], E[:nz, nz:]
        Hz = V1 + V2 @ Kz
        Hu = V2 @ Ku
        self.Di, self.Bd = Bd[:, nu:], Bd[:, :nu]
        self.Hi, self.Hu = Hu[:, nu:], Hu[:, :nu]
        self.Ad, self.Hz = Ad, Hz
        self.A, self.Bz = A, Bz[:, :nu]
        if ports:
            Ep = np.array([e for _, e in ports])
            self.E = Ep
            # port voltages at the end of the step: pa z[n] + pb u + pk i
            self.pa = Ep @ Hz @ Ad
            self.pb = Ep @ (Hz @ self.Bd + self.Hu)
            self.pk = Ep @ (Hz @ self.Di + self.Hi)

    def z_of(self, v):
        return self.V1.T @ v

    def step(self, z, u, i=None):
        zn = self.Ad @ z + self.Bd @ u
        if i is not None:
            zn = zn + self.Di @ i
        return zn

    def v(self, z, u, i=None):
        v = self.Hz @ z + self.Hu @ u
        if i is not None:
            v = v + self.Hi @ i
        return v

    def port_p(self, z, u):
        """Port voltages at the end of the step with no port currents."""
        return self.pa @ z + self.pb @ u

    def rest(self, u):
        """The state the mode settles to with constant inputs u (and no port currents)."""
        return np.linalg.solve(np.eye(len(self.Ad)) - self.Ad, self.Bd @ u)


def solve_ports(K, p, funcs, i0=None, iters=2000, tol=1e-16):
    """Port currents i with i_j = f_j(v_j), v = p + K i (Newton on all ports at once,
    from i0). funcs: per port, f(v) -> (current, slope)."""
    m = len(funcs)
    i = np.zeros(m) if i0 is None else np.array(i0, dtype=float)
    for _ in range(iters):
        v = p + K @ i
        fv = np.array([f(x) for f, x in zip(funcs, v)])
        r = i - fv[:, 0]
        if np.max(np.abs(r)) < tol:
            break
        J = np.eye(m) - fv[:, 1][:, None] * K
        di = np.linalg.solve(J, -r)
        # junctions: keep each Newton step's voltage change within a few VT
        dv = K @ di
        lim = np.max(np.abs(dv)) / 0.1
        i = i + (di / lim if lim > 1 else di)
    return i


def rest_with_ports(st: Step, u, funcs):
    """Rest state of a mode with ports (constant inputs u): the step's fixed point with
    the port currents solved at it."""
    n = len(st.Ad)
    inv = np.linalg.inv(np.eye(n) - st.Ad)
    E = st.E
    P0 = E @ (st.Hz @ inv @ st.Bd @ u + st.Hu @ u)
    K = E @ (st.Hz @ inv @ st.Di + st.Hi)
    i = solve_ports(K, P0, funcs)
    return inv @ (st.Bd @ u + st.Di @ i), i
