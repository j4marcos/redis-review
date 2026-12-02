#!/usr/bin/env bash
# D3 — Concorrência e versões (sessões A e B) + onde fica a "versão antiga".
source "$(dirname "$0")/lib.sh"
title "D3 — Concorrência e versões (A e B: 27.9 -> 28.4)"
show BGREWRITEAOF >/dev/null; sleep 1.2      # AOF limpo para inspecionar só este cenário
python3 scripts/d3_sessoes.py
sleep 1.2

step "7. Onde fica a versão antiga? Em lugar nenhum da memória; no AOF só há COMANDOS"
note "comandos do AOF incremental que tocam a leitura (o EXEC abortado de B não aparece):"
inr "cat $INCR" | python3 scripts/aof_cmds.py | grep -E "^(MULTI|EXEC|HSET inmet:A320:2026)"
note "(a transação de A tinha uma única escrita: o Redis a propaga sem MULTI/EXEC)"
note "27.9 existe no log só como argumento de comandos antigos; o próximo BGREWRITEAOF (D4) o descarta."
