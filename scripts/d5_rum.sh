#!/usr/bin/env bash
# D5 — Posição RUM: amplificação de espaço, de escrita e de leitura medidas.
source "$(dirname "$0")/lib.sh"
title "D5 — Posição RUM (Read / Update / Memory)"
N=100000
mem()   { info_field memory used_memory; }
aofsz() { info_field persistence aof_current_size; }
# /proc/<pid>/io do redis-server (PID 1 no contêiner); lido como usuário redis (mesmo uid)
iof()   { $DC exec -T -u redis redis awk -v k="$1:" '$1==k{print $2}' /proc/1/io; }

rc FLUSHALL >/dev/null; rc BGREWRITEAOF >/dev/null; sleep 1.5
# CSV lógico de uma leitura: "A320,2026-11-12T10:00,27.9" (26 B)
LOGICAL=$(printf 'A320,2026-11-12T10:00,27.9' | wc -c)
echo "tamanho lógico de uma leitura (CSV 'A320,2026-11-12T10:00,27.9'): $LOGICAL B"

step "M — Amplificação de espaço: $N leituras como HASH (1 chave por leitura)"
U0=$(mem)
for i in $(seq 0 $((N-1))); do printf 'HSET inmet:A320:%012d estacao A320 ts 2026-11-12T10:00 temp 27.9\n' $i; done | gen_resp | pipe_in | tail -1
U1=$(mem)
show MEMORY USAGE inmet:A320:000000000042
show OBJECT ENCODING inmet:A320:000000000042
awk -v a=$U0 -v b=$U1 -v n=$N -v l=$LOGICAL 'BEGIN{d=b-a; printf "used_memory: +%d B -> %.1f B por leitura  | amplificação de espaço (RAM/lógico) = %.1fx\n", d, d/n, d/n/l}'
rc BGREWRITEAOF >/dev/null; sleep 2
D=$(aofsz); awk -v d=$D -v n=$N -v l=$LOGICAL 'BEGIN{printf "disco (AOF base RDB após rewrite): %d B -> %.1f B por leitura = %.2fx o lógico\n", d, d/n, d/n/l}'
info_field memory mem_fragmentation_ratio | sed 's/^/mem_fragmentation_ratio:/'

step "M — mesma carga como UMA série temporal (chunks comprimidos estilo Gorilla)"
rc DEL ts:A320 >/dev/null
rc TS.CREATE ts:A320 DUPLICATE_POLICY LAST >/dev/null
for i in $(seq 0 $((N-1))); do echo "TS.ADD ts:A320 $((TS_10H + i*60000)) 2$((i%10)).$((i%7))"; done | gen_resp | pipe_in | tail -1
rc TS.INFO ts:A320 | tr -d '\r' | paste - - | grep -E '^(totalSamples|memoryUsage|chunkCount|chunkSize|chunkType)'
MU=$(rc TS.INFO ts:A320 | tr -d '\r' | paste - - | awk '$1=="memoryUsage"{print $2}')
awk -v m=$MU -v n=$N -v l=$LOGICAL 'BEGIN{printf "%.2f B por amostra (timestamp 8 B + double 8 B = 16 B brutos) = %.2fx o CSV lógico\n", m/n, m/n/l}'

step "U — Amplificação de escrita: $N updates de temp (4 B lógicos cada)"
sleep 1.5
I0w=$(iof wchar); I0b=$(iof write_bytes); A0=$(aofsz)
for i in $(seq 0 $((N-1))); do printf 'HSET inmet:A320:%012d temp 28.4\n' $i; done | gen_resp | pipe_in | tail -1
sleep 2   # deixa o fsync everysec e o writeback acontecerem
I1w=$(iof wchar); I1b=$(iof write_bytes); A1=$(aofsz)
awk -v a0=$A0 -v a1=$A1 -v n=$N 'BEGIN{printf "AOF: +%d B -> %.1f B por update  (amplificação %.1fx sobre 4 B de valor)\n", a1-a0, (a1-a0)/n, (a1-a0)/n/4}'
awk -v a=$I0b -v b=$I1b -v n=$N 'BEGIN{printf "/proc/1/io write_bytes: +%d B -> %.1f B por update (bytes que chegaram ao dispositivo)\n", b-a, (b-a)/n}'
awk -v a=$I0w -v b=$I1w -v n=$N 'BEGIN{printf "/proc/1/io wchar     : +%d B -> %.1f B por update (inclui respostas no socket)\n", b-a, (b-a)/n}'
info_field persistence aof_delayed_fsync | sed 's/^/aof_delayed_fsync:/'
note "na memória o update é in-place (mesmos bytes do listpack); o custo extra é só o append no log."

step "R — Amplificação de leitura: $N HGET aleatórios"
rc CONFIG RESETSTAT >/dev/null
R0=$(iof read_bytes)
echo "\$ redis-benchmark -n $N -r $N -q HGET inmet:A320:__rand_int__ temp"
inr "redis-benchmark -n $N -r $N -q HGET inmet:A320:__rand_int__ temp" | tr '\r' '\n' | grep -v '^\s*$' | tail -1
R1=$(iof read_bytes)
echo "/proc/1/io read_bytes durante as leituras: +$((R1-R0)) B  (0 = nenhuma página lida do disco)"
rc INFO commandstats | tr -d '\r' | grep -E '^cmdstat_hget:'
rc INFO stats | tr -d '\r' | grep -E '^keyspace_(hits|misses):'
note "cada leitura = 1 lookup no dict (O(1)) + varredura de 3 pares no listpack; nenhuma página, nenhum índice."

rc FLUSHALL >/dev/null; rc BGREWRITEAOF >/dev/null
