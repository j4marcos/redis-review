#!/usr/bin/env bash
# D2 — Escrita e durabilidade: o AOF cresce, kill -9, recuperação.
source "$(dirname "$0")/lib.sh"
title "D2 — Escrita e durabilidade (AOF multi-part + kill -9)"
aof_size() { inr "stat -c %s $INCR"; }

step "1. Configuração de durabilidade"
show CONFIG GET appendonly
show CONFIG GET appendfsync
show FLUSHALL
show BGREWRITEAOF      # começa de um AOF limpo
sleep 1.5
sh_ 'cat /data/appendonlydir/appendonly.aof.manifest; ls -l /data/appendonlydir'

step "2. O log crescendo: 10.000 leituras (A320, uma por minuto)"
B0=$(aof_size); echo "tamanho do incr.aof antes : $B0 bytes"
show HSET "$KEY" estacao A320 ts 2026-11-12T10:00 temp 27.9
for i in $(seq 1 10000); do echo "HSET inmet:A320:m$i estacao A320 temp 2$((i%10)).$((i%7))"; done | gen_resp | pipe_in
sleep 1.2
B1=$(aof_size); echo "tamanho do incr.aof depois: $B1 bytes  (+$((B1-B0)) B, ~$(((B1-B0)/10001)) B por HSET)"
inr 'redis-cli INFO persistence' | tr -d '\r' | grep -E '^(aof_enabled|aof_current_size|aof_base_size|aof_last_write_status|aof_delayed_fsync)'
note "últimos comandos no log (formato RESP):"
inr "tail -c 120 $INCR | cat -A"; echo

step "3. Última escrita confirmada e kill -9 imediatamente depois"
show SET ultima_escrita "$(date +%H:%M:%S.%N)"
show DBSIZE
echo '$ docker kill --signal=SIGKILL rr-redis      # SIGKILL no PID 1 = redis-server'
docker kill --signal=SIGKILL rr-redis >/dev/null
docker inspect -f 'estado={{.State.Status}} exit_code={{.State.ExitCode}}' rr-redis

step "4. Recuperação: reinicia e reaplica base + incrementais do manifesto"
echo '$ docker compose start redis'; $DC start redis >/dev/null 2>&1; wait_ready redis
$DC logs redis 2>&1 | tail -8 | grep -E 'Reading|loaded|Ready|AOF|DB ' | sed 's/^rr-redis *| //'
show DBSIZE
show HGET "$KEY" temp
show GET ultima_escrita
note "kill -9 mata o processo, mas o write() já entregou os bytes ao kernel: nada perdido."
note "appendfsync everysec só perde até ~1 s se a MÁQUINA (kernel) cair antes do fsync."

step "5. redis-check-aof e um AOF com cauda truncada (simula escrita parcial)"
sh_ 'redis-check-aof /data/appendonlydir/appendonly.aof.manifest 2>&1 | tail -3'
show SET depois_do_restart 1
sleep 1.2
docker kill --signal=SIGKILL rr-redis >/dev/null
echo '$ truncate -s -5 <incr.aof>     # corta 5 bytes do último comando (container parado)'
docker run --rm -v rr-aofdata:/data redis:8.4.8 bash -c "f=$INCR; truncate -s -5 \$f; redis-check-aof /data/appendonlydir/appendonly.aof.manifest 2>&1 | tail -3"
$DC start redis >/dev/null 2>&1; wait_ready redis
$DC logs redis 2>&1 | tail -12 | grep -iE 'trunc|loaded|Ready' | sed 's/^rr-redis *| //'
show DBSIZE
show EXISTS depois_do_restart
note "aof-load-truncated=yes: o comando incompleto é descartado e o servidor sobe com o prefixo válido."

step "6. Contraprova: mesmo engine só com RDB (snapshot), sem AOF"
printf 'redis-rdb> FLUSHALL\n'; rcb FLUSHALL
for i in $(seq 1 1000); do echo "SET snap:$i x"; done | gen_resp | $DC exec -T redis-rdb redis-cli --pipe | tail -1
printf 'redis-rdb> SAVE   # foto do quadro com 1000 chaves\n'; rcb SAVE
for i in $(seq 1 500); do echo "SET depois:$i x"; done | gen_resp | $DC exec -T redis-rdb redis-cli --pipe | tail -1
printf 'redis-rdb> DBSIZE\n'; rcb DBSIZE
docker kill --signal=SIGKILL rr-redis-rdb >/dev/null; echo '$ docker kill --signal=SIGKILL rr-redis-rdb'
$DC start redis-rdb >/dev/null 2>&1; wait_ready redis-rdb
printf 'redis-rdb> DBSIZE   # após restart\n'; rcb DBSIZE
note "as 500 escritas posteriores ao último snapshot foram perdidas: sem log, não há redo."
