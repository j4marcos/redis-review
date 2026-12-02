"""D3 — Concorrência e versões: sessões A e B (27.9 -> 28.4) no Redis."""
import threading, time
from resp import Conn

K = "inmet:A320:2026-11-12T10"
def step(t): print(f"\n--- {t}")

A, B = Conn("A"), Conn("B")
A.q("DEL", K, "contador", "inmet:A320:temp")

step("1. Cenário A/B com MULTI/EXEC (o envelope)")
A("HSET", K, "estacao", "A320", "ts", "2026-11-12T10:00", "temp", "27.9")
A("OBJECT", "ENCODING", K)
mem0 = A("MEMORY", "USAGE", K, comment="bytes antes")
A("MULTI")
A("HSET", K, "temp", "28.4", comment="só enfileirado no buffer da conexão A")
B("HGET", K, "temp", comment="nada aplicado ainda")
A("EXEC", comment="0 = campo existente sobrescrito")
B("HGET", K, "temp", comment="B vê o novo valor; 27.9 deixou de existir")
mem1 = A("MEMORY", "USAGE", K, comment="bytes depois: mesma chave, nenhuma versão extra")
A("OBJECT", "ENCODING", K, comment="mutado no lugar dentro do listpack")

step("2. Dois escritores com lacre otimista (WATCH)")
A.q("HSET", K, "temp", "27.9")
B("WATCH", K, comment='"me avise se alguém mexer nesta chave"')
B("HGET", K, "temp")
A("HSET", K, "temp", "28.4", comment="A escreve no meio")
B("MULTI")
B("HSET", K, "temp", "30.0")
B("EXEC", comment="transação de B descartada: a chave mudou")
B("HGET", K, "temp")

step("3. Dois escritores SEM lacre: vale o último a ser atendido")
A("HSET", K, "temp", "28.4")
B("HSET", K, "temp", "30.0")
A("HGET", K, "temp", comment="a escrita de A foi sobrescrita sem aviso")

step("4. Lost update: 2 clientes x 5000 incrementos 'ler -> somar -> gravar'")
def worker(mode, n, stats):
    c = Conn("w")
    for _ in range(n):
        if mode == "get+set":
            v = int(c.q("GET", "contador")); c.q("SET", "contador", v + 1)
        elif mode == "watch":
            while True:
                c.q("WATCH", "contador"); v = int(c.q("GET", "contador"))
                c.q("MULTI"); c.q("SET", "contador", v + 1)
                if c.q("EXEC") is not None: break
                stats["retries"] += 1
        elif mode == "incr":
            c.q("INCR", "contador")
for mode in ("get+set", "watch", "incr"):
    A.q("SET", "contador", 0); stats = {"retries": 0}
    ts = [threading.Thread(target=worker, args=(mode, 5000, stats)) for _ in range(2)]
    t0 = time.time(); [t.start() for t in ts]; [t.join() for t in ts]
    final = int(A.q("GET", "contador"))
    print(f"   {mode:<8} esperado=10000 final={final:<5} perdidos={10000-final:<5} "
          f"retries_watch={stats['retries']:<5} tempo={time.time()-t0:.2f}s")

step("5. Atendente único: um comando lento bloqueia TODOS os clientes")
def slow(): Conn("A").q("DEBUG", "SLEEP", "1.5")
t = threading.Thread(target=slow); t.start(); time.sleep(0.1)
t0 = time.time(); B.q("PING"); dt = time.time() - t0; t.join()
print("A> DEBUG SLEEP 1.5      (em outra conexão)")
print(f"B> PING                 -> PONG depois de {dt*1000:.0f} ms (normalmente < 1 ms)")
t0 = time.time(); B.q("PING"); print(f"B> PING                 -> PONG depois de {(time.time()-t0)*1000:.2f} ms (sem ninguém na fila)")

step("6. Mesmo timestamp no tipo time series: regra de conflito, não versões")
TS = 1794488400000
A("TS.CREATE", "inmet:A320:temp", "DUPLICATE_POLICY", "BLOCK")
A("TS.ADD", "inmet:A320:temp", TS, "27.9")
B("TS.ADD", "inmet:A320:temp", TS, "28.4", comment="BLOCK rejeita o segundo escritor")
A("TS.ALTER", "inmet:A320:temp", "DUPLICATE_POLICY", "LAST")
B("TS.ADD", "inmet:A320:temp", TS, "28.4", comment="LAST sobrescreve a amostra no chunk")
A("TS.RANGE", "inmet:A320:temp", "-", "+")
