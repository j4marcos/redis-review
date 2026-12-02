#!/usr/bin/env bash
# Executa D1–D6 do zero e grava as saídas reais em outputs/.
set -euo pipefail
cd "$(dirname "$0")/.."
docker compose down -v --remove-orphans >/dev/null 2>&1 || true
docker compose up -d
source scripts/lib.sh
wait_ready redis; wait_ready redis-rdb
mkdir -p outputs
{
  echo "data: $(date -Iseconds)"
  echo "host: $(uname -srm)"
  docker compose exec -T redis redis-server --version
  docker compose exec -T redis redis-cli MODULE LIST | tr -d '\r' | paste -sd' ' | sed 's/^/módulos: /'
} | tee outputs/00_ambiente.txt
for s in d1_estrutura d2_durabilidade d3_concorrencia d4_limpeza d5_rum d6_extensao; do
  echo ">>> $s"
  bash "scripts/$s.sh" 2>&1 | tee "outputs/$s.txt"
done
echo; echo "saídas em outputs/"
