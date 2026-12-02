"""Lê um arquivo AOF (RESP) da entrada padrão e imprime um comando por linha."""
import sys
data = sys.stdin.buffer.read(); i = 0; out = []
while i < len(data):
    if data[i:i+1] != b"*": break                     # cauda truncada/inesperada
    j = data.index(b"\r\n", i); n = int(data[i+1:j]); i = j + 2; args = []
    for _ in range(n):
        j = data.index(b"\r\n", i); ln = int(data[i+1:j]); i = j + 2
        args.append(data[i:i+ln].decode(errors="replace")); i += ln + 2
    out.append(" ".join(args))
pat = sys.argv[1] if len(sys.argv) > 1 else ""
for c in out:
    if pat in c: print(c)
