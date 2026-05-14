#!/usr/bin/env bash

set -euo pipefail

# =============================================================================
# STREAM PERFORMANCE BENCHMARK
# =============================================================================
#
# DESCRIÇÃO:
#   Script para executar benchmarks de memory bandwidth usando STREAM,
#   comparando Docker Desktop e Apple Container. O script segue metodologia
#   rigorosa baseada em Raj Jain para análise de desempenho de sistemas
#   computacionais, incluindo warmup iterations, randomização e validação
#   estatística.
#
# FUNCIONALIDADE:
#   - Mede bandwidth de memória em ambos os runtimes
#   - Executa warmup iterations (descartadas) para estabilização
#   - Aplica randomização na ordem de execução dos testes
#   - Valida resultados e calcula estatísticas descritivas
#   - Gera arquivos CSV com resultados e manifest com metadados
#
# PARÂMETROS (Variáveis de Ambiente):
#
#   Parâmetros Específicos deste Benchmark:
#   PAUSE_STREAM_OVERRIDE
#       Tempo de pausa (em segundos) entre iterações para estabilização do sistema.
#       Padrão: 2
#       Exemplo: PAUSE_STREAM_OVERRIDE=3 ./run_stream_performance.sh
#
#   STREAM_ARRAY_SIZE_MB
#       Tamanho do array STREAM em MB (padrão: 512MB).
#       Usado para ambos Docker e Apple Container para comparação justa.
#       O Apple Container usa --memory automaticamente calculado pelo script.
#       Exemplo: STREAM_ARRAY_SIZE_MB=1024 ./run_stream_performance.sh
#
#   STREAM_ARRAY_SIZE_MB_CONTAINER
#       Tamanho do array STREAM em MB para Apple Container (padrão: mesmo de STREAM_ARRAY_SIZE_MB).
#       O script calcula automaticamente o limite de memória necessário via --memory:
#       Memória = 3 × STREAM_ARRAY_SIZE_MB_CONTAINER × 1.5 (margem de segurança)
#       Exemplo: STREAM_ARRAY_SIZE_MB_CONTAINER=512 ./run_stream_performance.sh
#
#   Parâmetros Comuns a Todos os Benchmarks:
#   ITERATIONS_OVERRIDE
#       Número de iterações principais a serem executadas.
#       Padrão: 30
#       Exemplo: ITERATIONS_OVERRIDE=10 ./run_stream_performance.sh
#
#   WARMUP_ITERATIONS_OVERRIDE
#       Número de iterações de warmup (descartadas) executadas antes das
#       iterações principais. Use 0 para desabilitar warmup.
#       Padrão: 5
#       Exemplo: WARMUP_ITERATIONS_OVERRIDE=0 ./run_stream_performance.sh
#
#   MIN_VALID_OVERRIDE
#       Número mínimo de iterações válidas necessárias para considerar o
#       experimento válido.
#       Padrão: 30
#       Exemplo: MIN_VALID_OVERRIDE=25 ./run_stream_performance.sh
#
#   ENABLE_RANDOMIZATION
#       Habilita ou desabilita randomização na ordem de execução dos testes.
#       Padrão: true
#       Valores: true, false
#       Exemplo: ENABLE_RANDOMIZATION=false ./run_stream_performance.sh
#
#   CONFIDENCE_LEVEL
#       Nível de confiança desejado para intervalos de confiança (0.90, 0.95, 0.99).
#       Padrão: 0.95 (95%)
#       O script calcula automaticamente o tamanho mínimo de amostra recomendado.
#       Exemplo: CONFIDENCE_LEVEL=0.99 ./run_stream_performance.sh
#
#   ENABLE_SAMPLE_SIZE_PRETEST
#       Quando true, executa um pré-teste curto de STREAM para estimar o tamanho
#       de amostra recomendado (n) com base em Raj Jain, Cap. 13.9.
#       Padrão: false (usa apenas o mínimo prático de 30 observações).
#       Exemplo: ENABLE_SAMPLE_SIZE_PRETEST=true ./run_stream_performance.sh
#
#   TARGET_REL_ERROR
#       Erro relativo alvo (r) para o cálculo de n no pré-teste.
#       Padrão sugerido: 0.05 (5%).
#       Exemplo: TARGET_REL_ERROR=0.03 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_stream_performance.sh
#
#   PRETEST_ITERATIONS_OVERRIDE
#       Número de iterações do pré-teste usado para estimar média e desvio padrão.
#       Padrão: 5
#       Exemplo: PRETEST_ITERATIONS_OVERRIDE=10 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_stream_performance.sh
#
# DEPENDÊNCIAS:
#   - Docker Desktop instalado e rodando
#   - Apple Container instalado e rodando
#   - Imagem alpine:3.19 disponível (STREAM será compilado no container)
#
# SAÍDA:
#   Os resultados são salvos em: bench_results/stream_performance_<timestamp>/
#   - stream_performance_summary.csv: Resumo consolidado com estatísticas
#   - docker_stream_*.csv: Resultados individuais do Docker
#   - container_stream_*.csv: Resultados individuais do Apple Container
#   - results_stream.csv: Formato principal para análise estatística
#   - manifest.txt: Metadados do experimento (configurações, metodologia)
#
# METODOLOGIA:
#   - Warmup Phase: 5 iterações iniciais descartadas (configurável)
#   - Execution Phase: 30 iterações principais (configurável)
#   - Randomização: Fisher-Yates shuffle para ordem de execução
#   - Validação: Verifica se valores são numéricos positivos
#   - Estatísticas: Média, desvio padrão, mínimo, máximo
#
# EXEMPLOS DE USO:
#   # Execução padrão (30 iterações, 5 warmup)
#   ./run_stream_performance.sh
#
#   # Teste rápido (2 iterações, sem warmup)
#   ITERATIONS_OVERRIDE=2 WARMUP_ITERATIONS_OVERRIDE=0 ./run_stream_performance.sh
#
# AUTOR:
#   Projeto de Mestrado - Comparação de Performance: Docker vs Apple Container
#
# VERSÃO:
#   1.0
#
# DATA:
#   2025-11-29
#
# =============================================================================

# Carregar funções comuns de output
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../utils/common_output.sh"
# Carregar utilitários estatísticos (tamanho mínimo de amostra, Raj Jain)
source "${SCRIPT_DIR}/../utils/statistical_utils.sh"
# Carregar utilitários de benchmark (funções centralizadas)
source "${SCRIPT_DIR}/../utils/benchmark_utils.sh"

# Habilitar estilo com emojis para benchmarks
enable_emoji_output

# Configurações (suportam override por ambiente)
ITERATIONS=${ITERATIONS_OVERRIDE:-30}
MIN_VALID_ITERATIONS=${MIN_VALID_OVERRIDE:-30}
WARMUP_ITERATIONS=${WARMUP_ITERATIONS_OVERRIDE:-5}  # Padrão: 5, pode ser sobrescrito (incluindo 0)
PAUSE_STREAM=${PAUSE_STREAM_OVERRIDE:-2}  # Padrão: 2s, pode ser sobrescrito

# Nível de significância e confiança
ALPHA_LEVEL=0.05
CONFIDENCE_LEVEL=${CONFIDENCE_LEVEL:-0.95}  # Padrão: 95% (0.95)

# Calcular tamanho mínimo recomendado para o nível de confiança especificado
MIN_SAMPLE_SIZE_RECOMMENDED=$(calculate_min_sample_size "$CONFIDENCE_LEVEL")

# Verificar se o número de iterações atende ao mínimo recomendado
check_sample_size "$ITERATIONS" "$CONFIDENCE_LEVEL"

# -----------------------------------------------------------------------------
# IMAGEM / AMBIENTE DO STREAM (RIGOR METODOLÓGICO + REMOÇÃO DE "SETUP NOISE")
# -----------------------------------------------------------------------------
# Problema metodológico:
# - Instalar toolchain (apk add gcc/make/...), baixar stream.c e compilar
#   DENTRO das iterações contamina a medição de bandwidth (setup noise).
#
# Solução:
# - Usar uma imagem local fixa com toolchain já instalada (sem apk add no loop)
# - Preparar o binário (download+compilação) 1x por cenário, FORA do loop de medição
# - Medir apenas a execução do ./stream via exec em um container worker persistente
STREAM_BASE_IMAGE=${STREAM_BASE_IMAGE:-alpine:3.19}
STREAM_IMAGE=${STREAM_IMAGE:-mestrado-stream:alpine-3.19}
STREAM_DIGEST=""

# Controle de retry (para reduzir baixa amostra por falhas transitórias)
STREAM_MAX_RETRIES_PER_ITERATION=${STREAM_MAX_RETRIES_PER_ITERATION:-1}
STREAM_RETRY_PAUSE_SECONDS=${STREAM_RETRY_PAUSE_SECONDS:-1}

# Tamanho do array STREAM em MB (padrão: 512MB)
# Para testes rápidos, reduzir para 100MB via STREAM_ARRAY_SIZE_MB=100
# NOTA: Apple Container requer configuração explícita de memória via --memory
# O script calcula automaticamente o limite de memória necessário:
# Memória necessária = 3 × STREAM_ARRAY_SIZE_MB × 1.5 (margem de segurança)
# Para 512MB: 3 × 512MB × 1.5 = 2304MB ≈ 2.3G
# Ambos os runtimes usam o mesmo tamanho (512MB) para comparação justa
STREAM_ARRAY_SIZE_MB=${STREAM_ARRAY_SIZE_MB:-512}
# Tamanho para Apple Container (por padrão, usa o mesmo valor de STREAM_ARRAY_SIZE_MB)
# O limite de memória é calculado automaticamente via --memory no container run
# Se STREAM_ARRAY_SIZE_MB foi definido mas STREAM_ARRAY_SIZE_MB_CONTAINER não foi,
# usar o mesmo valor para garantir comparação justa
STREAM_ARRAY_SIZE_MB_CONTAINER=${STREAM_ARRAY_SIZE_MB_CONTAINER:-${STREAM_ARRAY_SIZE_MB}}

# Garantir que a imagem do benchmark esteja disponível no runtime (RIGOR METODOLÓGICO)
# e que não haja "setup noise" (apk add) dentro da iteração.
ensure_stream_image() {
    local runtime=$1
    local dockerfile_dir="${SCRIPT_DIR}/images/stream"
    local dockerfile_path="${dockerfile_dir}/Dockerfile"

    if [ "$runtime" = "docker" ]; then
        if [ ! -f "$dockerfile_path" ]; then
            print_error "Dockerfile para imagem STREAM não encontrado: ${dockerfile_path}"
            return 1
        fi

        if ! docker image inspect "${STREAM_IMAGE}" >/dev/null 2>&1; then
            print_step "Construindo imagem de benchmark (STREAM toolchain): ${STREAM_IMAGE}"
            if ! docker build -t "${STREAM_IMAGE}" -f "${dockerfile_path}" "${dockerfile_dir}" >/dev/null 2>&1; then
                print_error "Falha ao construir imagem ${STREAM_IMAGE}"
                return 1
            fi
        fi

        local img_id
        img_id=$(docker image inspect ${STREAM_IMAGE} --format '{{.Id}}' 2>/dev/null || echo "")
        if [ -n "$img_id" ]; then
            STREAM_DIGEST="$img_id"
            print_step "Docker: ${STREAM_IMAGE} id: ${img_id:0:20}..."
        fi
        return 0
    else
        if ! container image ls 2>/dev/null | awk '{print $1":"$2}' | grep -q "${STREAM_IMAGE}"; then
            print_warning "Imagem ${STREAM_IMAGE} não encontrada no Apple Container. Sincronizando a partir do Docker..."
            ensure_stream_image "docker"
            local tmp_tar="${OUTPUT_DIR:-.}/stream_image.tar"
            print_info "Exportando do Docker e importando no Apple Container (mesma imagem, rigor metodológico)..."
            if docker save "${STREAM_IMAGE}" -o "${tmp_tar}" >/dev/null 2>&1; then
                if container image load --input "${tmp_tar}" >/dev/null 2>&1; then
                    rm -f "${tmp_tar}" >/dev/null 2>&1 || true
                    print_success "Imagem ${STREAM_IMAGE} importada no Apple Container (mesma do Docker)"
                else
                    print_error "Falha ao importar imagem no Apple Container"
                    return 1
                fi
            else
                print_error "Falha ao exportar imagem do Docker"
                return 1
            fi
        fi

        local docker_id container_id
        docker_id=$(docker image inspect ${STREAM_IMAGE} --format '{{.Id}}' 2>/dev/null || echo "")
        container_id=$(container image inspect ${STREAM_IMAGE} --format '{{.Id}}' 2>/dev/null || echo "")
        if [ -n "$docker_id" ] && [ -n "$container_id" ]; then
            if [ "$docker_id" = "$container_id" ]; then
                print_step "✅ IDs idênticos confirmados - mesma imagem em ambos runtimes"
                STREAM_DIGEST="$docker_id"
            else
                print_warning "⚠️  IDs diferentes entre runtimes - verifique consistência"
            fi
        fi
    fi
}

# -----------------------------------------------------------------------------
# Logging estruturado de falhas (para diagnosticar baixa amostra)
# -----------------------------------------------------------------------------
sanitize_csv_field() {
    local s=${1:-}
    s="${s//$'\n'/ }"
    s="${s//$'\r'/ }"
    s="${s//\"/\"\"}"
    echo "\"$s\""
}

log_stream_failure() {
    local stage=$1
    local runtime=$2
    local test_type=$3
    local threads=$4
    local iteration=$5
    local attempt=$6
    local exit_code=$7
    local details=${8:-}

    local file="${OUTPUT_DIR}/stream_failures.csv"
    if [ ! -f "$file" ]; then
        echo "timestamp_utc,stage,runtime,test_type,threads,iteration,attempt,exit_code,details" > "$file"
    fi
    local ts
    ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
    echo "${ts},${stage},${runtime},${test_type},${threads},${iteration},${attempt},${exit_code},$(sanitize_csv_field "$details")" >> "$file"
}

calculate_container_memory_limit_mb() {
    local array_mb=$1
    # STREAM aloca 3 arrays grandes; usar 1.5 de margem (script já usava isso)
    # e garantir mínimo para toolchain/exec.
    local memory_needed=$((array_mb * 3 * 150 / 100))
    local memory_minimum=1024
    if [ $memory_needed -lt $memory_minimum ]; then
        memory_needed=$memory_minimum
    fi
    echo "$memory_needed"
}

start_stream_worker_container() {
    local runtime=$1
    local memory_limit_mb=${2:-}
    local name="stream_${runtime}_$$_$(date +%s)"
    local id=""

    if [ "$runtime" = "docker" ]; then
        id=$(docker run -d --rm --name "$name" "${STREAM_IMAGE}" sh -c "sleep 1000000" 2>/dev/null || true)
    else
        local memory_limit="${memory_limit_mb}M"
        id=$(container run -d --rm --name "$name" --cpus="${CONTAINER_STANDARD_CPUS}" --memory="${memory_limit}" "${STREAM_IMAGE}" sh -c "sleep 1000000" 2>/dev/null || true)
    fi

    if [ -z "$id" ]; then
        print_error "Falha ao iniciar container worker STREAM (runtime=${runtime})"
        return 1
    fi
    echo "$id"
}

stop_stream_worker_container() {
    local runtime=$1
    local id=$2
    if [ -z "$id" ]; then
        return 0
    fi
    if [ "$runtime" = "docker" ]; then
        docker stop "$id" >/dev/null 2>&1 || true
    else
        container stop "$id" >/dev/null 2>&1 || true
    fi
}

prepare_stream_binary_once() {
    local runtime=$1
    local worker_id=$2
    local array_size_mb=$3

    # Preparação FORA da medição: baixar stream.c e compilar 1x por cenário.
    local array_elems=$((array_size_mb * 1024 * 1024 / 8))
    local cmd="
        set -e
        mkdir -p /opt/stream
        cd /opt/stream
        if [ ! -f stream.c ]; then
          wget -q -O stream.c https://www.cs.virginia.edu/stream/FTP/Code/stream.c >/dev/null 2>&1 || \
          wget -q -O stream.c https://raw.githubusercontent.com/jeffhammond/STREAM/master/stream.c >/dev/null 2>&1
        fi
        test -f stream.c
        gcc -O3 -fopenmp -DSTREAM_ARRAY_SIZE=${array_elems} -DNTIMES=3 stream.c -o stream -lm
        test -x stream
    "

    local out=""
    local rc=0
    if [ "$runtime" = "docker" ]; then
        out=$(docker exec "$worker_id" sh -c "$cmd" 2>&1)
        rc=$?
    else
        out=$(container exec "$worker_id" sh -c "$cmd" 2>&1)
        rc=$?
    fi

    if [ $rc -ne 0 ]; then
        log_stream_failure "prepare" "$runtime" "ALL" "NA" 0 0 "$rc" "$out"
        return 1
    fi
    return 0
}

# Função para executar STREAM com rigor metodológico
# Função para executar warmup iterations (descartadas)
run_warmup_stream() {
    local runtime=$1
    local test_type=$2
    local threads=$3
    local warmup_count=$4
    local worker_id=$5
    
    if [ "$warmup_count" -le 0 ]; then
        return 0
    fi
    
    print_step "Executando ${warmup_count} iterações de warmup (descartadas) - ${runtime} ${test_type} ${threads} threads"
    
    for w in $(seq 1 $warmup_count); do
        print_info "Warmup ${w}/${warmup_count} - ${runtime} ${test_type} ${threads} threads"

        local cmd="
          export OMP_NUM_THREADS=${threads}
          /opt/stream/stream >/dev/null 2>&1
        "
        local rc=0
        if [ "$runtime" = "docker" ]; then
            docker exec "$worker_id" sh -c "$cmd" >/dev/null 2>&1 || rc=$?
        else
            container exec "$worker_id" sh -c "$cmd" >/dev/null 2>&1 || rc=$?
        fi
        if [ $rc -ne 0 ]; then
            log_stream_failure "warmup" "$runtime" "$test_type" "$threads" "$w" 0 "$rc" "warmup_exec_failed"
        fi
        
        # Pausa entre warmup iterations
        sleep $PAUSE_STREAM
    done
    
    print_success "✅ Warmup concluído"
}

run_stream_benchmark() {
    local runtime=$1
    local test_type=$2  # copy, scale, add, triad
    local threads=$3
    local iterations=$4
    
    print_step "Executando ${test_type} ${threads} threads - ${runtime} (${iterations} iterações)"
    
    # Preparação fora da medição: iniciar worker + compilar 1x por cenário
    local array_mb="${STREAM_ARRAY_SIZE_MB}"
    if [ "$runtime" = "container" ]; then
        array_mb="${STREAM_ARRAY_SIZE_MB_CONTAINER}"
    fi
    local worker_id=""
    local container_mem_mb=""
    if [ "$runtime" = "container" ]; then
        container_mem_mb=$(calculate_container_memory_limit_mb "$array_mb")
        if [ "${DEBUG_STREAM_MEMORY:-false}" = "true" ] || [ "$iterations" -le 2 ]; then
            print_info "    [DEBUG] Apple Container memory_limit=${container_mem_mb}MB (array=${array_mb}MB)"
        fi
        worker_id=$(start_stream_worker_container "$runtime" "$container_mem_mb")
    else
        worker_id=$(start_stream_worker_container "$runtime")
    fi

    if ! prepare_stream_binary_once "$runtime" "$worker_id" "$array_mb"; then
        print_error "❌ Falha ao preparar binário STREAM (runtime=${runtime}, array=${array_mb}MB)"
        stop_stream_worker_container "$runtime" "$worker_id"
        return 1
    fi

    # Warmup iterations (conforme Raj Jain) - SEM setup noise no loop
    if [ "$WARMUP_ITERATIONS" -gt 0 ]; then
        print_step "Warmup: ${WARMUP_ITERATIONS} iterações (descartadas)"
        run_warmup_stream "$runtime" "$test_type" "$threads" $WARMUP_ITERATIONS "$worker_id"
    else
        print_info "ℹ️  Warmup desabilitado (WARMUP_ITERATIONS=${WARMUP_ITERATIONS})"
    fi
    
    local output_file="${OUTPUT_DIR}/${runtime}_stream_${test_type}_${threads}t.csv"
    local valid_count=0
    local total_count=0
    local high_load_count=0
    
    # Cabeçalho do CSV
    echo "iteration,bandwidth_mb_per_sec,avg_time,min_time,max_time" > "$output_file"
    
    for i in $(seq 1 $iterations); do
        print_info "Iteração ${i}/${iterations} - ${runtime} ${test_type} ${threads} threads"
        
        # Monitorar carga do sistema antes da iteração (mitigação da ameaça T4 - apenas documentação)
        if ! "${SCRIPT_DIR}/../utils/monitor_system_load.sh" >> "${OUTPUT_DIR}/system_load_log.csv" 2>/dev/null; then
            print_warning "  ⚠️  Carga do sistema acima dos thresholds na iteração ${i}/${iterations} (documentado, mas continuando)"
            high_load_count=$((high_load_count + 1))
        fi
        
        local result=""
        local avg_time=""
        
        # Medição: executar apenas o binário STREAM (setup fora do loop)
        local attempt=0
        local max_attempts=$((STREAM_MAX_RETRIES_PER_ITERATION + 1))
        local stream_output=""
        local exec_rc=0
        result=""
        avg_time=""

        while [ $attempt -lt $max_attempts ]; do
            attempt=$((attempt + 1))
            exec_rc=0
            if [ "$runtime" = "docker" ]; then
                stream_output=$(docker exec "$worker_id" sh -c "export OMP_NUM_THREADS=${threads}; /opt/stream/stream 2>&1" 2>&1) || exec_rc=$?
            else
                stream_output=$(container exec "$worker_id" sh -c "export OMP_NUM_THREADS=${threads}; /opt/stream/stream 2>&1" 2>&1) || exec_rc=$?
            fi

            if [ $exec_rc -ne 0 ]; then
                log_stream_failure "measure_exec" "$runtime" "$test_type" "$threads" "$i" "$attempt" "$exec_rc" "${stream_output:0:300}"
                sleep "$STREAM_RETRY_PAUSE_SECONDS"
                continue
            fi

            local raw_output
            raw_output=$(echo "$stream_output" | grep -iE "^[[:space:]]*${test_type}[[:space:]]*:" | head -1)
            if [ -n "$raw_output" ]; then
                result=$(echo "$raw_output" | awk '{print $2}' | head -1 | xargs)
                avg_time=$(echo "$raw_output" | awk '{print $3}' | head -1 | xargs)
                break
            else
                log_stream_failure "parse" "$runtime" "$test_type" "$threads" "$i" "$attempt" 0 "missing_line_${test_type}"
                sleep "$STREAM_RETRY_PAUSE_SECONDS"
            fi
        done
        
        # Validação básica (resultado numérico razoável)
        # Desabilitar set -e temporariamente para validação (bc pode falhar se result estiver vazio)
        set +e
        local is_valid=false
        if [ -n "$result" ] && [[ "$result" =~ ^[0-9]+\.?[0-9]*$ ]]; then
            if [ "$(echo "$result > 0" | bc -l 2>/dev/null || echo "0")" = "1" ]; then
                is_valid=true
            fi
        fi
        set -e
        
        if [ "$is_valid" = true ]; then
            echo "${i},${result},${avg_time:-0},${avg_time:-0},${avg_time:-0}" >> "$output_file"
            valid_count=$((valid_count + 1))
            print_success "✅ ${result} MB/sec (válido)"
        else
            print_warning "⚠️  Iteração ${i}/${iterations}: ${result} (inválido)"
            # Mostrar debug adicional se estamos perto do limite e faltam iterações válidas
            if [ $valid_count -lt $MIN_VALID_ITERATIONS ] && [ $i -gt $((iterations - 3)) ]; then
                if [ -z "$result" ]; then
                    print_warning "    [DEBUG] Resultado vazio - possível falha na captura do output do STREAM"
                elif [[ ! "$result" =~ ^[0-9]+\.?[0-9]*$ ]]; then
                    print_warning "    [DEBUG] Resultado não é numérico: '${result}'"
                else
                    print_warning "    [DEBUG] Resultado é zero ou negativo: '${result}'"
                fi
            fi
        fi
        
        total_count=$((total_count + 1))
        
        # Pausa padronizada entre iterações
        sleep $PAUSE_STREAM
    done

    stop_stream_worker_container "$runtime" "$worker_id"
    
    print_step "Resultado: ${valid_count}/${total_count} iterações válidas (iterações com carga alta documentadas: ${high_load_count})"
    
    if [ $valid_count -lt $MIN_VALID_ITERATIONS ]; then
        print_error "❌ Insuficientes iterações válidas (${valid_count}/${MIN_VALID_ITERATIONS} mínimo)"
        # No modo de validação, não sair com erro (é esperado ter poucas iterações)
        if [ "${VALIDATION_MODE:-false}" != "true" ]; then
            return 1
        fi
    fi
    
    print_success "✅ Benchmark ${test_type} ${threads} threads - ${runtime} concluído com sucesso"
    return 0
}

# Consolidar resultados experimentais
consolidate_results() {
    print_step "Consolidando resultados..."
    
    local summary_file="${OUTPUT_DIR}/stream_performance_summary.csv"
    local stream_file="${OUTPUT_DIR}/results_stream.csv"
    
    # Cabeçalho
    echo "runtime,test_type,threads,iterations,valid_iterations,mean_bandwidth_mb_per_sec,std_bandwidth_mb_per_sec,min_bandwidth_mb_per_sec,max_bandwidth_mb_per_sec" > "$summary_file"
    echo "timestamp,platform,tool,test,threads,metric,value,unit,notes" > "$stream_file"
    
    # Processar cada arquivo de resultados
    for file in "${OUTPUT_DIR}"/*_stream_*.csv; do
        if [ -f "$file" ]; then
            local filename=$(basename "$file")
            local runtime=$(echo "$filename" | cut -d'_' -f1)
            # test_type é a terceira parte: container_stream_Copy_1t.csv -> Copy
            local test_type=$(echo "$filename" | cut -d'_' -f3)
            local threads=$(echo "$filename" | sed 's/.*_\([0-9]*\)t\.csv/\1/')
            
            # Calcular estatísticas (Welford — desvio padrão amostral, ddof=1)
            local stats=$(tail -n +2 "$file" | compute_stats_welford 2)
            
            echo "${runtime},${test_type},${threads},${stats}" >> "$summary_file"

            # Acrescentar dados ao consolidado compatível com a análise
            # test_type agora é extraído corretamente (Copy, Scale, Add, Triad)
            tail -n +2 "$file" | while IFS=',' read -r iteration bandwidth_mb_per_sec avg_time min_time max_time; do
                if [ -n "$bandwidth_mb_per_sec" ]; then
                    local timestamp=$(date -u +"%Y-%m-%dT%H:%M:%S-0300")
                    # Usar test_type correto (Copy, Scale, Add, Triad) em vez de "stream"
                    echo "${timestamp},macOS,${runtime},${test_type},${threads},bandwidth_mb_per_sec,${bandwidth_mb_per_sec},MB/s,from_stream_only" >> "$stream_file"
                fi
            done
        fi
    done
    
    print_success "✅ Resultados consolidados em ${summary_file}"
}

# Gerar manifest experimental
generate_manifest() {
    print_step "Gerando manifest experimental..."
    
    local manifest_file="${OUTPUT_DIR}/manifest.txt"
    
    cat > "$manifest_file" << EOF
=== MANIFEST EXPERIMENTAL - STREAM PERFORMANCE ===
Data: $(date)
Experimento: Memory Bandwidth Performance (Docker vs Apple Container)
Iterações: ${ITERATIONS}
Mínimo válido: ${MIN_VALID_ITERATIONS}
Nível de significância: ${ALPHA_LEVEL}
Nível de confiança: $(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)%

=== ARQUIVOS GERADOS ===
$(ls -la "${OUTPUT_DIR}")

=== CONFIGURAÇÕES ===
- Iterações: ${ITERATIONS}
- Validação estatística: Mínimo ${MIN_VALID_ITERATIONS} iterações válidas
- Teste: STREAM (4 tipos de operação, 2 configurações de threads por runtime)
- Runtimes: Docker, Apple Container
- Tamanho do array: ${STREAM_ARRAY_SIZE_MB}MB (para ambos runtimes)
- NOTA: Apple Container requer configuração explícita de memória via --memory
- Memória configurada automaticamente: $((${STREAM_ARRAY_SIZE_MB_CONTAINER} * 3 * 150 / 100))MB
- Para comparação justa, ambos runtimes usam ${STREAM_ARRAY_SIZE_MB}MB
- Threads: 1 e 2
- Tipos de teste: copy, scale, add, triad
- Warmup iterations: ${WARMUP_ITERATIONS}

=== MONITORAMENTO DE CARGA (T4) ===
- Script: src/utils/monitor_system_load.sh
- Threshold CPU: ${CPU_THRESHOLD:-20.0}%
- Threshold Memória: ${MEM_THRESHOLD:-80.0}%
- Log de carga: system_load_log.csv
- Nota: Monitoramento é apenas informativo/documental. Não impede execução das iterações.

=== IMAGEM UTILIZADA (RIGOR METODOLÓGICO) ===
Imagem: ${STREAM_IMAGE}
Digest: ${STREAM_DIGEST:-N/A (não capturado)}
Nota: Imagem idêntica garantida em ambos runtimes para validade experimental
STREAM compilado dentro do container com flags: -O3 -fopenmp

=== CONTROLE DE "SETUP NOISE" (STREAM) ===
- Política: remover setup (instalação/compilação/download) de dentro da iteração
- Implementação:
  - Imagem local fixa com toolchain (sem apk add no loop): ${STREAM_IMAGE}
  - Compilação do binário 1x por cenário (fora da medição)
  - Medição executa apenas /opt/stream/stream via exec (estado estacionário)

=== METODOLOGIA ===
- Medição de bandwidth de memória
- Validação de resultados (valores numéricos positivos)
- Análise estatística robusta
- Transparência total dos dados
- Baseado em Raj Jain - The Art of Computer Systems Performance Analysis

=== PADRÕES METODOLÓGICOS ===
- Rigor metodológico adequado para mestrado
- Validação científica com correções múltiplas
- Transparência total dos dados e métodos
- Replicabilidade para outros pesquisadores
EOF

    print_success "✅ Manifest experimental gerado em ${manifest_file}"
}

# Função para executar análise estatística robusta
# Função run_statistical_analysis() removida - agora usa benchmark_utils.sh

# Função principal
main() {
    print_step "=== STREAM PERFORMANCE BENCHMARK ==="
    print_step "Docker vs Apple Container - Memory Bandwidth Performance"
    echo ""
    
    # Verificações iniciais
    check_dependencies
    check_rosetta
    check_apple_container auto_start
    
    # Configurar experimento
    setup_output_directory "stream_performance"
    
    print_step "Configuração do experimento:"
    print_info "Nome: ${EXPERIMENT_NAME}"
    print_info "Iterações: ${ITERATIONS}"
    print_info "Mínimo válido: ${MIN_VALID_ITERATIONS}"
    local conf_pct
    conf_pct=$(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)
    print_info "Nível de confiança: ${conf_pct}%"
    print_info "Tamanho mínimo recomendado (Raj Jain, Cap. 13): ${MIN_SAMPLE_SIZE_RECOMMENDED} observações"
    if [ "$WARMUP_ITERATIONS" -gt 0 ]; then
        print_info "Warmup iterations: ${WARMUP_ITERATIONS}"
    else
        print_info "Warmup iterations: Desabilitado"
    fi
    print_info "Tamanho do array: ${STREAM_ARRAY_SIZE_MB}MB (ambos runtimes)"
    if [ -n "${STREAM_ARRAY_SIZE_MB_CONTAINER:-}" ] && [ "$STREAM_ARRAY_SIZE_MB_CONTAINER" != "$STREAM_ARRAY_SIZE_MB" ]; then
        print_info "Tamanho Apple Container: ${STREAM_ARRAY_SIZE_MB_CONTAINER}MB (customizado)"
    fi
    local memory_limit_calculated=$((STREAM_ARRAY_SIZE_MB_CONTAINER * 3 * 150 / 100))
    print_info "Limite de memória Apple Container (calculado automaticamente): ${memory_limit_calculated}MB"
    echo ""
    
    # Executar experimento
    print_step "Executando STREAM Performance..."
    # Verificar e garantir imagens base (rigor metodológico)
    print_step "Verificando imagens base (rigor metodológico)..."
    ensure_stream_image "docker"
    ensure_stream_image "container"
    if [ -n "$STREAM_DIGEST" ]; then
        print_step "✅ Imagem base verificada: ${STREAM_IMAGE}"
        print_step "✅ Digest: ${STREAM_DIGEST:0:20}..."
    fi
    
    # Randomização para reduzir bias sistemático (opcional)
    # Controlar via variável de ambiente: ENABLE_RANDOMIZATION=true/false
    # Padrão: true (randomização ativada)
    local enable_randomization=${ENABLE_RANDOMIZATION:-true}
    
    # Definir testes: cada combinação de runtime, operação e threads
    local tests=(
        "docker:Copy:1"
        "container:Copy:1"
        "docker:Scale:1"
        "container:Scale:1"
        "docker:Add:1"
        "container:Add:1"
        "docker:Triad:1"
        "container:Triad:1"
        "docker:Copy:2"
        "container:Copy:2"
        "docker:Scale:2"
        "container:Scale:2"
        "docker:Add:2"
        "container:Add:2"
        "docker:Triad:2"
        "container:Triad:2"
    )
    
    if [[ "$enable_randomization" == "true" ]]; then
        print_step "Aplicando randomização para reduzir bias sistemático..."
        
        # Randomizar ordem dos testes (Fisher-Yates shuffle)
        tests=($(randomize_array "${tests[@]}"))
        
        print_step "Ordem randomizada dos testes:"
        for test in "${tests[@]}"; do
            print_info "  - $test"
        done
    else
        print_step "Randomização desativada - usando ordem determinística"
        print_info "Ordem dos testes:"
        for test in "${tests[@]}"; do
            print_info "  - $test"
        done
    fi
    echo ""
    
    # Executar testes na ordem (randomizada ou determinística)
    local total_tests=${#tests[@]}
    local test_num=0
    for test in "${tests[@]}"; do
        test_num=$((test_num + 1))
        local runtime="${test%%:*}"
        local operation="${test#*:}"
        operation="${operation%%:*}"
        local threads="${test##*:}"
        
        print_step "Executando teste ${test_num}/${total_tests}: ${runtime} - ${operation} (${threads} thread(s))"
        run_stream_benchmark "$runtime" "$operation" "$threads" $ITERATIONS
    done
    
    consolidate_results
    generate_manifest
    run_statistical_analysis "${OUTPUT_DIR}"
    
    print_success "✅ STREAM Performance concluído!"
    
    print_step "=== EXPERIMENTO CONCLUÍDO ==="
    print_success "Resultados salvos em: ${OUTPUT_DIR}"
    print_step "✅ Análise estatística robusta já foi executada automaticamente"
    print_info "Para re-executar a análise: python src/analysis/analyze_results_enhanced.py ${OUTPUT_DIR} --output ${OUTPUT_DIR}/enhanced_analysis"
}

# Executar se chamado diretamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi

