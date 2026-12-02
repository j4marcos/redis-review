# redis-review — Exercício "seu data engine por dentro" (Redis)

**Aluno:** JOAO MARCOS CUNHA SANTOS · **Matrícula:** 20230013339

Demonstrações D1–D6 da aula *Anatomia de Data Engines* executadas no **Redis 8.4.8**
(imagem oficial, com Time Series, Query Engine, JSON e Bloom no core).

| Entregável | Onde |
|---|---|
| Repositório reproduzível | [`docker-compose.yml`](docker-compose.yml) + [`scripts/`](scripts) |
| Saídas reais | [`outputs/`](outputs) (geradas por `scripts/run_all.sh`) |
| Relatório | [`RELATORIO.docx`](RELATORIO.docx) |

## Como reproduzir

Requisitos: Docker com Compose v2, `bash`, `awk` e `python3` (só biblioteca padrão).
A porta `127.0.0.1:6380` precisa estar livre (usada pelo cliente Python do D3).

```bash
./scripts/run_all.sh
```

O script derruba os volumes, sobe os contêineres do zero e grava cada demonstração em `outputs/`.
Cada demo também roda isolada (com os contêineres de pé), por exemplo:

```bash
docker compose up -d && ./scripts/d3_concorrencia.sh
```

Para limpar tudo:

```bash
docker compose down -v
```

## Estrutura

| Arquivo | O que faz |
|---|---|
| `docker-compose.yml` | `redis` (AOF `everysec`, sem RDB automático) e `redis-rdb` (só snapshot, contraprova do D2) |
| `scripts/lib.sh` | funções comuns (`show`, carga em massa via `redis-cli --pipe`, leitura de `INFO`) |
| `scripts/d1_estrutura.sh` | listpack, bytes do `DUMP`, troca de codificação, AOF vs. base RDB |
| `scripts/d2_durabilidade.sh` | AOF crescendo, `kill -9`, recuperação, cauda truncada, contraprova só-RDB |
| `scripts/d3_concorrencia.sh` + `d3_sessoes.py` | sessões A/B com MULTI/EXEC e WATCH, lost update, atendente único |
| `scripts/d4_limpeza.sh` | rewrite do AOF, expiração ativa, eviction LRU |
| `scripts/d5_rum.sh` | amplificação de espaço, escrita (`/proc/1/io`) e leitura |
| `scripts/d6_extensao.sh` | Time Series (labels, regras) e Query Engine (grava → busca) |
| `scripts/resp.py`, `scripts/aof_cmds.py` | cliente RESP mínimo e leitor de AOF (stdlib) |

Os números variam um pouco entre execuções (latências, tempos); os tamanhos em bytes são determinísticos.
