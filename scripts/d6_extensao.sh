#!/usr/bin/env bash
# D6 — Extensão: séries temporais (tipo TS no core) + Query Engine (índice secundário).
#      Onde o índice mora? É atualizado junto com o dado? Grava e busca imediatamente.
source "$(dirname "$0")/lib.sh"
title "D6 — Extensões: Time Series e Query Engine"
H=3600000
show FLUSHALL
rc BGREWRITEAOF >/dev/null; sleep 1.2      # AOF limpo para inspecionar

step "1. Série temporal da A320 com retenção, labels e regra de downsampling"
show TS.CREATE inmet:A320:temp RETENTION 604800000 DUPLICATE_POLICY LAST LABELS estacao A320 grandeza temp uf PB
show TS.CREATE inmet:A320:temp:1h LABELS estacao A320 grandeza temp agg max
show TS.CREATERULE inmet:A320:temp inmet:A320:temp:1h AGGREGATION max $H

step "2. Grava e busca IMEDIATAMENTE (mesma conexão, comando seguinte)"
show TS.ADD inmet:A320:temp $TS_10H 27.9
show TS.MRANGE - + FILTER estacao=A320 grandeza=temp          # índice de labels já enxerga a série
show TS.ADD inmet:A320:temp $TS_10H 28.4                      # mesmo instante: DUPLICATE_POLICY LAST
show TS.GET inmet:A320:temp
note "a série agregada só recebe o balde quando ele FECHA (chega amostra da hora seguinte):"
show TS.RANGE inmet:A320:temp:1h - +
show TS.ADD inmet:A320:temp $((TS_10H + 30*60000)) 29.1
show TS.ADD inmet:A320:temp $((TS_10H + H)) 27.0
show TS.RANGE inmet:A320:temp:1h - +
show TS.QUERYINDEX uf=PB

step "3. Onde a série mora: chunks comprimidos na RAM, na própria chave"
for i in $(seq 2 10000); do echo "TS.ADD inmet:A320:temp $((TS_10H + H + i*60000)) 2$((i%10)).$((i%7))"; done | gen_resp | pipe_in | tail -1
rc TS.INFO inmet:A320:temp | tr -d '\r' | paste - - | grep -E '^(totalSamples|memoryUsage|chunkCount|chunkSize|chunkType|retentionTime|duplicatePolicy)'
show MEMORY USAGE inmet:A320:temp
show TS.RANGE inmet:A320:temp - + AGGREGATION avg $H COUNT 3      # agregação na hora da consulta
show TS.MRANGE - + COUNT 2 FILTER uf=PB grandeza=temp GROUPBY estacao REDUCE max

step "4. Query Engine: índice secundário sobre HASH, atualizado na mesma operação"
show FT.CREATE idx:inmet ON HASH PREFIX 1 "inmet:" LANGUAGE portuguese SCHEMA estacao TAG temp NUMERIC SORTABLE obs TEXT
show HSET "$KEY" estacao A320 ts 2026-11-12T10:00 temp 27.9 obs "ceu nublado com chuva fraca"
show FT.SEARCH idx:inmet "@estacao:{A320} @temp:[27.9 27.9]" RETURN 1 temp        # grava -> busca já acha
show HSET "$KEY" temp 28.4
show FT.SEARCH idx:inmet "@temp:[27.9 27.9]" NOCONTENT                           # valor antigo sumiu do índice
show FT.SEARCH idx:inmet "@temp:[28 29] chuvas" RETURN 1 temp                     # stemming pt: chuvas ~ chuva
show DEL "$KEY"
show FT.SEARCH idx:inmet "*" NOCONTENT                                            # removido do índice no DEL
ftinfo() { rc FT.INFO idx:inmet | tr -d '\r' | paste - - | grep -E '^(num_docs|max_doc_id|num_terms|percent_indexed|total_index_memory_sz_mb)\s' | tr '\t' '=' | tr '\n' ' '; echo; }
echo "FT.INFO -> $(ftinfo)"

step "5. O índice mora só na RAM: o AOF guarda FT.CREATE + os HSET, nunca o índice"
for i in $(seq 1 20000); do echo "HSET inmet:A320:m$i estacao A320 temp 2$((i%10)).$((i%7)) obs chuva"; done | gen_resp | pipe_in | tail -1
sleep 1.2
echo "comandos FT.* registrados no AOF:"; inr "cat $INCR" | python3 scripts/aof_cmds.py FT.
echo "FT.INFO antes do restart -> $(ftinfo)"
echo '$ docker compose restart redis'; $DC restart redis >/dev/null 2>&1; wait_ready redis
$DC logs redis 2>&1 | tail -30 | grep -iE 'index|loaded|Ready' | sed 's/^rr-redis *| //' | tail -5
echo "FT.INFO logo após o restart -> $(ftinfo)"
show FT.SEARCH idx:inmet "@temp:[29.6 29.6]" LIMIT 0 0
note "não existe arquivo de índice: no restart a definição é recriada e cada HSET reexecutado do AOF"
note "reindexa o documento (max_doc_id dobra); uma varredura em background confere o keyspace."
