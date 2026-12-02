"""Cliente RESP mínimo (só stdlib) para manter sessões A e B abertas ao mesmo tempo."""
import os, socket

HOST, PORT = os.environ.get("REDIS_HOST", "127.0.0.1"), int(os.environ.get("REDIS_PORT", "6380"))

class Conn:
    def __init__(self, name):
        self.name = name
        self.sock = socket.create_connection((HOST, PORT))
        self.f = self.sock.makefile("rb")

    def send(self, *args):
        out = b"*%d\r\n" % len(args)
        for a in args:
            a = a if isinstance(a, bytes) else str(a).encode()
            out += b"$%d\r\n%s\r\n" % (len(a), a)
        self.sock.sendall(out)

    def read(self):
        line = self.f.readline()[:-2]
        t, rest = line[:1], line[1:]
        if t == b"+": return rest.decode()
        if t == b"-": return Error(rest.decode())
        if t == b":": return int(rest)
        if t == b"$":
            n = int(rest)
            if n < 0: return None
            data = self.f.read(n + 2)[:-2]
            return data.decode(errors="replace")
        if t == b"*":
            n = int(rest)
            return None if n < 0 else [self.read() for _ in range(n)]
        raise RuntimeError(f"resposta inesperada: {line!r}")

    def q(self, *args):            # executa sem imprimir
        self.send(*args); return self.read()

    def __call__(self, *args, comment=""):   # executa e imprime como redis-cli
        r = self.q(*args)
        cmd = " ".join(str(a) for a in args)
        print(f"{self.name}> {cmd}")
        for i, ln in enumerate(fmt(r).splitlines()):
            print((f"   {ln:<38}" + (f" # {comment}" if comment and i == 0 else "")).rstrip())
        return r

class Error(str): pass

def fmt(r, ind=""):
    if r is None: return "(nil)"
    if isinstance(r, Error): return f"(error) {r}"
    if isinstance(r, int): return f"(integer) {r}"
    if isinstance(r, list):
        if not r: return "(empty array)"
        return "\n".join(f"{ind}{i}) " + fmt(x, ind + "   ").lstrip() for i, x in enumerate(r, 1))
    return f'"{r}"'
