#!/usr/bin/env bash
# D4 — Limpeza: o Redis não tem versões mortas (nada de VACUUM). O que existe:
#      (a) compactação do LOG (BGREWRITEAOF), (b) expiração ativa de TTL, (c) eviction por maxmemory.
source "$(dirname "$0")/lib.sh"
title "D4 — Limpeza: quem remove o que ficou velho"
mem()  { info_field memory used_memory; }
aofsz(){ info_field persistence aof_current_size; }

step "0. Não há versão velha na memória para limpar (contraste com VACUUM)"
show FLUSHALL
rc BGREWRITEAOF >/dev/null; sleep 1.2          # log limpo: base vazia
show HSET "$KEY" estacao A320 ts 2026-11-12T10:00 temp 27.9
M0=$(rc MEMORY USAGE "$KEY" | tr -d '\r')
for i in $(seq 1 10000); do echo "HSET $KEY temp 2$((i%10)).$((i%7))"; done | gen_resp | pipe_in | tail -1
M1=$(rc MEMORY USAGE "$KEY" | tr -d '\r')
echo "MEMORY USAGE da leitura: antes=$M0 B, depois de 10.000 updates=$M1 B  (nenhuma tupla morta)"

step "(a) O que envelhece é o LOG: compactação com BGREWRITEAOF"
sleep 1.2
A0=$(aofsz); echo "aof_current_size antes : $A0 bytes  (10.001 comandos para 1 chave)"
sh_ 'ls -l /data/appendonlydir'
show BGREWRITEAOF
sleep 1.5
A1=$(aofsz); echo "aof_current_size depois: $A1 bytes  -> redução de $(awk -v a=$A0 -v b=$A1 'BEGIN{printf "%.1fx", a/b}')"
sh_ 'ls -l /data/appendonlydir; cat /data/appendonlydir/appendonly.aof.manifest'
info_field persistence aof_rewrites | sed 's/^/aof_rewrites:/'
note "o rewrite roda num processo filho (fork + copy-on-write); a thread principal não para."

step "(b) Expiração ativa: 100.000 chaves com TTL de 2 s, sem ninguém lê-las"
rc CONFIG RESETSTAT >/dev/null
show CONFIG GET hz
for i in $(seq 1 100000); do echo "SET cache:$i x PX 2000"; done | gen_resp | pipe_in | tail -1
E0=$(rc DBSIZE | tr -d '\r'); X0=$(info_field stats expired_keys); U0=$(mem)
echo "t=0.0s  DBSIZE=$E0  expired_keys=$X0  used_memory=$U0"
T0=$(date +%s.%N)
for _ in $(seq 1 8); do
  sleep 0.5
  echo "t=$(awk -v a=$T0 -v b=$(date +%s.%N) 'BEGIN{printf "%.1f", b-a}')s  DBSIZE=$(rc DBSIZE | tr -d '\r')  expired_keys=$(info_field stats expired_keys)  used_memory=$(mem)"
done
info_field stats expired_stale_perc | sed 's/^/expired_stale_perc:/'
info_field stats expire_cycle_cpu_milliseconds | sed 's/^/expire_cycle_cpu_milliseconds:/'
note "o serverCron amostra chaves com TTL e remove as vencidas aos poucos (expiração ativa)."

step "(c) Eviction: maxmemory 30 MB + allkeys-lru e 100.000 chaves de 1 KB (~100 MB)"
show FLUSHALL
rc CONFIG RESETSTAT >/dev/null
show CONFIG SET maxmemory 30mb
show CONFIG SET maxmemory-policy allkeys-lru
V=$(printf 'v%.0s' $(seq 1 1024))
for i in $(seq 1 100000); do echo "SET ev:$i $V"; done | gen_resp | pipe_in | tail -1
echo "chaves escritas=100000  DBSIZE=$(rc DBSIZE | tr -d '\r')  evicted_keys=$(info_field stats evicted_keys)"
echo "used_memory_human=$(info_field memory used_memory_human)  maxmemory_human=$(info_field memory maxmemory_human)"
show EXISTS ev:1          # a mais antiga (menos usada) foi expulsa
show EXISTS ev:100000     # a mais recente ficou
note "LRU aproximado: amostra maxmemory-samples chaves e expulsa a mais ociosa (campo lru de 24 bits do redisObject)."
show CONFIG SET maxmemory 0
show FLUSHALL
