# Funções comuns aos scripts D1–D6.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

DC="docker compose"
KEY="inmet:A320:2026-11-12T10"            # a leitura (A320, 10h, temp = 27.9)
TS_10H=1794488400000                      # 2026-11-12T10:00-03:00 em ms
# caminho (dentro do contêiner) do AOF incremental atual, lido do manifesto
INCR='/data/appendonlydir/$(sed -n "s/^file \(.*incr.aof\).*/\1/p" /data/appendonlydir/appendonly.aof.manifest)'

rc()   { $DC exec -T redis redis-cli "$@"; }            # redis-cli no servidor com AOF
rcb()  { $DC exec -T redis-rdb redis-cli "$@"; }        # redis-cli no servidor só-RDB
inr()  { $DC exec -T redis bash -c "$1"; }              # shell dentro do contêiner

title() { printf '\n==================================================================\n%s\n==================================================================\n' "$*"; }
step()  { printf '\n--- %s\n' "$*"; }
note()  { printf '# %s\n' "$*"; }
# mostra o comando e a saída real
show()  { printf "redis> %s\n" "$*"; rc --no-raw "$@"; }
sh_()   { printf '$ %s\n' "$1"; inr "$1"; }

info_field() { rc INFO "$1" | tr -d '\r' | awk -F: -v k="$2" '$1==k{print $2}'; }

wait_ready() {  # espera o serviço $1 responder PING e terminar de carregar
  local svc=${1:-redis}
  for _ in $(seq 1 100); do
    if [ "$($DC exec -T "$svc" redis-cli PING 2>/dev/null | tr -d '\r')" = "PONG" ]; then return 0; fi
    sleep 0.2
  done
  echo "serviço $svc não respondeu" >&2; return 1
}

# Carga em massa: gera comandos RESP no host e envia com redis-cli --pipe.
# uso: gen_resp <<< "SET a b" ; cada linha vira um comando (palavras separadas por espaço)
gen_resp() { awk '{printf "*%d\r\n", NF; for(i=1;i<=NF;i++) printf "$%d\r\n%s\r\n", length($i), $i}'; }
pipe_in()  { $DC exec -T "${1:-redis}" redis-cli --pipe; }
