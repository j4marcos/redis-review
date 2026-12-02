#!/usr/bin/env bash
# D1 — Estrutura física: onde e como (A320, 10h, temp = 27.9) fica guardada.
source "$(dirname "$0")/lib.sh"
title "D1 — Estrutura física da leitura (A320, 10h, temp = 27.9)"

step "1. A leitura modelada como HASH (uma chave por estação+hora)"
show FLUSHALL
show HSET "$KEY" estacao A320 ts 2026-11-12T10:00 temp 27.9
show TYPE "$KEY"
show OBJECT ENCODING "$KEY"
show MEMORY USAGE "$KEY"
show DEBUG OBJECT "$KEY"

step "2. Os bytes do listpack (DUMP = payload RDB: tipo + listpack + versão RDB + CRC64)"
note "listpack = [total_bytes:4][num_elems:2] { [enc+len][dados][backlen] }... [0xFF]"
printf '$ redis-cli --raw DUMP %s | od -A d -t x1z\n' "$KEY"
rc --raw DUMP "$KEY" | head -c -1 | od -A d -t x1z -v

step "3. Codificação física muda com o tamanho (o tipo lógico não muda)"
note "limiares atuais:"
show CONFIG GET hash-max-listpack-*
LIM=$(rc CONFIG GET hash-max-listpack-entries | tail -1 | tr -d '\r')
note "a) hash com $((LIM+1)) campos (> hash-max-listpack-entries=$LIM) vira hashtable"
rc DEL h:muitos >/dev/null
for i in $(seq 1 $LIM); do echo "HSET h:muitos c$i $i"; done | gen_resp | pipe_in >/dev/null
show HLEN h:muitos
show OBJECT ENCODING h:muitos
show MEMORY USAGE h:muitos
for i in $((LIM+1)); do echo "HSET h:muitos c$i $i"; done | gen_resp | pipe_in >/dev/null
show HLEN h:muitos
show OBJECT ENCODING h:muitos
show MEMORY USAGE h:muitos
note "b) um valor com 65 B (> 64) também converte o hash inteiro"
show HSET h:longo estacao A320 obs "$(printf 'x%.0s' $(seq 1 65))"
show OBJECT ENCODING h:longo
note "c) o mesmo valor 27.9 guardado como STRING"
show SET s:int 27
show OBJECT ENCODING s:int
show SET s:float 27.9
show OBJECT ENCODING s:float
show MEMORY USAGE s:float
show SET s:longo "$(printf 'y%.0s' $(seq 1 45))"
show OBJECT ENCODING s:longo

step "4. No disco: o AOF guarda o COMANDO (RESP), não a estrutura"
sh_ 'ls -l /data/appendonlydir && cat /data/appendonlydir/appendonly.aof.manifest'
sh_ "grep -a -B4 -A13 'inmet:A320' /data/appendonlydir/appendonly.aof.*.incr.aof | head -18 | cat -A | cut -c1-60"

step "5. Após BGREWRITEAOF o arquivo base é um RDB: agora sim, o listpack serializado"
show BGREWRITEAOF
sleep 1.5
sh_ 'ls -l /data/appendonlydir && cat /data/appendonlydir/appendonly.aof.manifest'
sh_ 'f=$(ls /data/appendonlydir/*.base.rdb); head -c 9 $f; echo "   <- cabeçalho RDB"; od -A d -t x1z -v $f | grep -B1 -A3 "A320"| head -12'
