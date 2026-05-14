# Benchmark Docker vs Apple Container

Experimento de desempenho comparando **Docker Desktop** e **Apple Container** (runtime nativo do macOS) em hardware Apple Silicon (M2 Pro), como parte de dissertação de mestrado.

A metodologia segue o framework de Raj Jain (*The Art of Computer Systems Performance Analysis*, caps. 3 e 13): 30 iterações + 5 warmup por benchmark, nível de confiança de 95%, margem de erro de ±5%, com randomização da ordem de execução para eliminar viés sistemático.

## Hardware e ambiente

| Item | Especificação |
|------|--------------|
| Máquina | MacBook Pro M2 Pro |
| Núcleos | 12 (8 performance + 4 efficiency) |
| RAM | 16 GB |
| OS | macOS (ARM64 nativo) |
| Runtimes | Docker Desktop · Apple Container |

## Pré-requisitos

- Docker Desktop e Apple Container instalados e em execução
- Python 3 (para análise estatística)
- Ferramentas via Homebrew: `sysbench`, `wrk`, `fio`, `jq`, `bc`

## Setup

```bash
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
```

Verifique se o ambiente está pronto antes de executar:

```bash
bash src/utils/verify_experiment_requirements.sh
```

## Executando os benchmarks

### Experimento completo (recomendado)

```bash
bash src/benchmarks/run_experiment.sh
```

O script exibe um menu interativo, valida o ambiente, executa os benchmarks sequencialmente e consolida os resultados. A saída do terminal é gravada automaticamente em `logs/`.

### Scripts individuais

Cada script gera seus próprios resultados e análise automática:

```bash
bash src/benchmarks/run_startup_performance.sh
bash src/benchmarks/run_cpu_performance.sh
bash src/benchmarks/run_memory_performance.sh
bash src/benchmarks/run_http_performance.sh
bash src/benchmarks/run_disk_performance.sh
bash src/benchmarks/run_stream_performance.sh
bash src/benchmarks/run_math_performance.sh
```

**Benchmark HTTP:** usa `nginx:stable` em ambos os runtimes (sem fallback). Iterações inválidas são registradas em `http_server_failures.csv`. A estratégia de porta é `auto` por padrão (evita conflitos por "porta em uso"); configure via `HTTP_PORT`, `HTTP_PORT_STRATEGY` e `HTTP_PORT_MAX_TRIES`.

**Benchmark Disk I/O:** prepara o dataset e inicializa o container fora do loop de medição. Cada iteração mede apenas o `fio` via `exec`, eliminando ruído de setup. Usa imagem local `mestrado-fio:alpine-3.19`, construída automaticamente a partir de `src/benchmarks/images/fio/Dockerfile`.

## Análise dos resultados

Os resultados ficam em `bench_results/<benchmark>_<timestamp>/`. Para gerar análise estatística completa:

```bash
python src/analysis/analyze_results_enhanced.py \
  bench_results/<dir_do_benchmark> \
  --output bench_results/<dir_do_benchmark>/enhanced_analysis
```

Para incluir a análise de tamanho de amostra (Jain, cap. 13):

```bash
python src/analysis/analyze_results_enhanced.py \
  bench_results/<dir_do_benchmark> \
  --output bench_results/<dir_do_benchmark>/enhanced_analysis \
  --sample-size
```

A análise produz: tabelas CSV e LaTeX, gráficos de comparação, dashboard estatístico, testes de normalidade, Mann-Whitney U, ANOVA e correções para comparações múltiplas.

## Benchmarks

| # | Benchmark | Ferramenta | Métrica |
|---|-----------|-----------|---------|
| 1 | Startup | timing nativo | ms (tempo de inicialização) |
| 2 | CPU | sysbench | ops/s (1 e 2 threads) |
| 3 | Memória | sysbench | MB/s (1 e 2 threads) |
| 4 | HTTP | nginx + wrk | req/s (4 threads, 100 conexões) |
| 5 | Disk I/O | fio | KB/s (leitura/escrita sequencial e aleatória) |
| 6 | STREAM | STREAM benchmark | MB/s (Copy, Scale, Add, Triad — 1 e 2 threads) |
| 7 | Math (π) | bc | dígitos/s (10.000 dígitos — 1 e 2 processos) |

Todos os benchmarks aplicam limites idênticos de recursos: 12 CPUs e 8 GB de memória em ambos os runtimes.

## Estrutura do projeto

```
docker-apple-container-benchmark/
├── src/
│   ├── benchmarks/          # Scripts de benchmark (1 por tipo) + orquestrador
│   │   └── images/          # Dockerfiles das imagens customizadas (fio, STREAM)
│   ├── analysis/            # analyze_results_enhanced.py · sample_size_analysis.py
│   └── utils/               # Funções compartilhadas, verificação, coleta de info do sistema
├── config/
│   └── experiment_config.yaml   # Parâmetros do protocolo (audit trail; não lido em runtime)
├── docs/
│   └── system_info/                      # Snapshots de hardware, software e configurações
├── tests/                   # Scripts de validação e testes unitários Python
├── bench_results/           # Saída gerada pelos benchmarks (CSV, análise, gráficos)
├── requirements.txt         # Dependências Python
└── pyproject.toml           # Metadados do projeto
```

## Testes

```bash
# Valida sintaxe e presença de ENABLE_RANDOMIZATION (~1 s)
bash tests/test_randomization_syntax.sh

# Teste funcional sem randomização, 2 iterações (~2–5 min)
bash tests/test_no_randomization.sh

# Teste funcional completo, todos os 7 benchmarks (~5–15 min)
bash tests/test_all_randomization.sh

# Testes unitários Python
source venv/bin/activate
pytest tests/test_benchmark.py
```

## Resultados do experimento oficial (2026-03-25)

Execução com n = 30 iterações válidas por benchmark. Sumário dos achados:

| Benchmark | Vencedor | Diferença |
|-----------|----------|-----------|
| Startup | Docker | ~5,4× mais rápido (~181 ms vs ~978 ms) |
| CPU | Apple Container | marginal (+0,4–0,7%) |
| Memória | Apple Container | +2,2% (2 threads) |
| HTTP | Apple Container | +24,9% req/s (56.650 vs 45.334) |
| Disk I/O | Docker | 38–188% mais rápido (alta variância no Apple Container) |
| STREAM | Docker | +1–5% na maioria das operações |
| Math (π) | Docker | ~3,7–4,3% mais rápido |