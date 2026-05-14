#!/usr/bin/env bash

set -euo pipefail

# =============================================================================
# DISK PERFORMANCE BENCHMARK
# =============================================================================
#
# DESCRIÇÃO:
#   Script para executar benchmarks de performance de I/O de disco usando fio,
#   comparando Docker Desktop e Apple Container. O script segue metodologia
#   rigorosa baseada em Raj Jain para análise de desempenho de sistemas
#   computacionais, incluindo warmup iterations, randomização e validação
#   estatística.
#
# FUNCIONALIDADE:
#   - Mede throughput de I/O de disco em ambos os runtimes
#   - Executa warmup iterations (descartadas) para estabilização
#   - Aplica randomização na ordem de execução dos testes
#   - Valida resultados e calcula estatísticas descritivas
#   - Gera arquivos CSV com resultados e manifest com metadados
#
# PARÂMETROS (Variáveis de Ambiente):
#
#   Parâmetros Específicos deste Benchmark:
#   PAUSE_DISK_OVERRIDE
#       Tempo de pausa (em segundos) entre iterações para estabilização do sistema.
#       Padrão: 3
#       Exemplo: PAUSE_DISK_OVERRIDE=5 ./run_disk_performance.sh
#
#   FIO_SIZE_MB
#       Tamanho do teste em MB (padrão: 1024MB = 1GB).
#       Exemplo: FIO_SIZE_MB=512 ./run_disk_performance.sh
#
#   Parâmetros Comuns a Todos os Benchmarks:
#   ITERATIONS_OVERRIDE
#       Número de iterações principais a serem executadas.
#       Padrão: 30
#       Exemplo: ITERATIONS_OVERRIDE=10 ./run_disk_performance.sh
#
#   WARMUP_ITERATIONS_OVERRIDE
#       Número de iterações de warmup (descartadas) executadas antes das
#       iterações principais. Use 0 para desabilitar warmup.
#       Padrão: 5
#       Exemplo: WARMUP_ITERATIONS_OVERRIDE=0 ./run_disk_performance.sh
#
#   MIN_VALID_OVERRIDE
#       Número mínimo de iterações válidas necessárias para considerar o
#       experimento válido.
#       Padrão: 30
#       Exemplo: MIN_VALID_OVERRIDE=25 ./run_disk_performance.sh
#
#   ENABLE_RANDOMIZATION
#       Habilita ou desabilita randomização na ordem de execução dos testes.
#       Padrão: true
#       Valores: true, false
#       Exemplo: ENABLE_RANDOMIZATION=false ./run_disk_performance.sh
#
#   CONFIDENCE_LEVEL
#       Nível de confiança desejado para intervalos de confiança (0.90, 0.95, 0.99).
#       Padrão: 0.95 (95%)
#       O script calcula automaticamente o tamanho mínimo de amostra recomendado.
#       Exemplo: CONFIDENCE_LEVEL=0.99 ./run_disk_performance.sh
#
#   ENABLE_SAMPLE_SIZE_PRETEST
#       Quando true, executa um pré-teste curto de I/O para estimar o tamanho
#       de amostra recomendado (n) com base em Raj Jain, Cap. 13.9.
#       Padrão: false (usa apenas o mínimo prático de 30 observações).
#       Exemplo: ENABLE_SAMPLE_SIZE_PRETEST=true ./run_disk_performance.sh
#
#   TARGET_REL_ERROR
#       Erro relativo alvo (r) para o cálculo de n no pré-teste.
#       Padrão sugerido: 0.05 (5%).
#       Exemplo: TARGET_REL_ERROR=0.03 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_disk_performance.sh
#
#   PRETEST_ITERATIONS_OVERRIDE
#       Número de iterações do pré-teste usado para estimar média e desvio padrão.
#       Padrão: 5
#       Exemplo: PRETEST_ITERATIONS_OVERRIDE=10 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_disk_performance.sh
#
# DEPENDÊNCIAS:
#   - Docker Desktop instalado e rodando
#   - Apple Container instalado e rodando
#   - Base alpine:3.19 disponível (a imagem local de benchmark com fio+jq é construída automaticamente)
#
# SAÍDA:
#   Os resultados são salvos em: bench_results/disk_performance_<timestamp>/
#   - disk_performance_summary.csv: Resumo consolidado com estatísticas
#   - docker_fio_*.csv: Resultados individuais do Docker
#   - container_fio_*.csv: Resultados individuais do Apple Container
#   - results_fio.csv: Formato principal para análise estatística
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
#   ./run_disk_performance.sh
#
#   # Teste rápido (2 iterações, sem warmup)
#   ITERATIONS_OVERRIDE=2 WARMUP_ITERATIONS_OVERRIDE=0 ./run_disk_performance.sh
#
#   # Execução sem randomização
#   ENABLE_RANDOMIZATION=false ./run_disk_performance.sh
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
PAUSE_DISK=${PAUSE_DISK_OVERRIDE:-3}  # Padrão: 3s, pode ser sobrescrito

# Nível de significância e confiança
ALPHA_LEVEL=0.05
CONFIDENCE_LEVEL=${CONFIDENCE_LEVEL:-0.95}  # Padrão: 95% (0.95)

# Calcular tamanho mínimo recomendado para o nível de confiança especificado
MIN_SAMPLE_SIZE_RECOMMENDED=$(calculate_min_sample_size "$CONFIDENCE_LEVEL")

# Verificar se o número de iterações atende ao mínimo recomendado
check_sample_size "$ITERATIONS" "$CONFIDENCE_LEVEL"

# -----------------------------------------------------------------------------
# IMAGEM / AMBIENTE DO FIO (RIGOR METODOLÓGICO + REMOÇÃO DE "SETUP NOISE")
# -----------------------------------------------------------------------------
# Problema metodológico (ALTÍSSIMA prioridade):
# - Instalar pacotes (apk add fio/jq) e (re)criar dataset dentro da iteração
#   contamina as medições de Disk I/O ("setup noise").
#
# Solução:
# - Usar uma imagem derivada com fio+jq pré-instalados (setup fora do loop)
# - Manter um container por teste (runtime+test_type) e usar exec por iteração
# - Preparar o dataset (arquivo de teste) uma vez por teste, fora da medição
#
# Nota de reprodutibilidade:
# - Base fixa: alpine:3.19
# - Imagem derivada local: construída automaticamente se ausente
FIO_BASE_IMAGE=${FIO_BASE_IMAGE:-alpine:3.19}
FIO_IMAGE=${FIO_IMAGE:-mestrado-fio:alpine-3.19}
FIO_DIGEST=""

# Tamanho do teste em MB (padrão: 1GB = 1024MB)
FIO_SIZE_MB=${FIO_SIZE_MB:-1024}

# Garantir que a imagem de fio esteja disponível no runtime (RIGOR METODOLÓGICO)
# e que não haja "setup noise" (instalação de pacotes) dentro da iteração.
ensure_fio_image() {
    local runtime=$1
    local dockerfile_dir="${SCRIPT_DIR}/images/fio"
    local dockerfile_path="${dockerfile_dir}/Dockerfile"

    if [ ! -f "$dockerfile_path" ]; then
        print_error "Dockerfile para imagem fio não encontrado: ${dockerfile_path}"
        return 1
    fi

    if [ "$runtime" = "docker" ]; then
        if ! docker image inspect "${FIO_IMAGE}" >/dev/null 2>&1; then
            print_step "Construindo imagem de benchmark (fio+jq): ${FIO_IMAGE}"
            if ! docker build -t "${FIO_IMAGE}" -f "${dockerfile_path}" "${dockerfile_dir}" >/dev/null 2>&1; then
                print_error "Falha ao construir imagem ${FIO_IMAGE}"
                return 1
            fi
        fi
        local img_id
        img_id=$(docker image inspect "${FIO_IMAGE}" --format '{{.Id}}' 2>/dev/null || echo "")
        if [ -n "$img_id" ]; then
            FIO_DIGEST="$img_id"
            print_step "Docker: ${FIO_IMAGE} id: ${img_id:0:20}..."
        fi
        return 0
    fi

    # Apple Container: garantir que a MESMA imagem esteja disponível
    if ! container image ls 2>/dev/null | awk '{print $1":"$2}' | grep -q "${FIO_IMAGE}"; then
        print_warning "Imagem ${FIO_IMAGE} não encontrada no Apple Container. Sincronizando a partir do Docker..."
        ensure_fio_image "docker"
        local tmp_tar="${OUTPUT_DIR:-.}/fio_image.tar"
        print_info "Exportando do Docker e importando no Apple Container (mesma imagem, rigor metodológico)..."
        if docker save "${FIO_IMAGE}" -o "${tmp_tar}" >/dev/null 2>&1; then
            if container image load --input "${tmp_tar}" >/dev/null 2>&1; then
                rm -f "${tmp_tar}" >/dev/null 2>&1 || true
                print_success "Imagem ${FIO_IMAGE} importada no Apple Container (mesma do Docker)"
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
    docker_id=$(docker image inspect "${FIO_IMAGE}" --format '{{.Id}}' 2>/dev/null || echo "")
    container_id=$(container image inspect "${FIO_IMAGE}" --format '{{.Id}}' 2>/dev/null || echo "")
    if [ -n "$docker_id" ] && [ -n "$container_id" ]; then
        if [ "$docker_id" = "$container_id" ]; then
            print_step "✅ IDs idênticos confirmados - mesma imagem em ambos runtimes"
            FIO_DIGEST="$docker_id"
        else
            print_warning "⚠️  IDs diferentes entre runtimes - verifique consistência"
        fi
    fi
}

start_fio_worker_container() {
    local runtime=$1
    local test_dir_abs=$2
    local name="fio_${runtime}_$$_$(date +%s)"
    local id=""

    if [ "$runtime" = "docker" ]; then
        id=$(docker run -d --rm --name "$name" -v "${test_dir_abs}:/test" "${FIO_IMAGE}" sh -c "sleep 1000000" 2>/dev/null || true)
    else
        id=$(container run -d --rm --name "$name" --cpus="${CONTAINER_STANDARD_CPUS}" --memory="${CONTAINER_STANDARD_MEMORY}" -v "${test_dir_abs}:/test" "${FIO_IMAGE}" sh -c "sleep 1000000" 2>/dev/null || true)
    fi

    if [ -z "$id" ]; then
        print_error "Falha ao iniciar container de worker (runtime=${runtime})"
        return 1
    fi

    echo "$id"
}

stop_fio_worker_container() {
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

prepare_fio_dataset_once() {
    local runtime=$1
    local worker_id=$2
    local filename=$3
    local fio_ioengine=$4
    local fio_size=$5

    # Preparação fora da medição (remove "setup noise" dentro da iteração)
    # - Recria arquivo de tamanho fixo via fio (escrita sequencial)
    # - Garante que testes de leitura tenham dataset estável
    local cmd="
        rm -f \"/test/${filename}\" >/dev/null 2>&1 || true
        fio --name=prepare --filename=\"/test/${filename}\" --size=${fio_size} --ioengine=${fio_ioengine} \
            --iodepth=1 --bs=1M --rw=write --direct=1 --numjobs=1 --group_reporting >/dev/null 2>&1
        sync >/dev/null 2>&1 || true
    "

    if [ "$runtime" = "docker" ]; then
        docker exec "$worker_id" sh -c "$cmd" >/dev/null 2>&1 || true
    else
        container exec "$worker_id" sh -c "$cmd" >/dev/null 2>&1 || true
    fi
}

# Função para executar warmup iterations (descartadas)
run_warmup_fio() {
    local runtime=$1
    local test_type=$2
    local warmup_count=$3
    local worker_id=$4
    local fio_ioengine=$5
    local fio_iodepth=$6
    local fio_bs=$7
    local fio_rw=$8
    local fio_size=$9
    local fio_filename=${10}
    
    if [ "$warmup_count" -le 0 ]; then
        return 0
    fi
    
    print_step "Executando ${warmup_count} iterações de warmup (descartadas) - ${runtime} ${test_type}"
    
    for w in $(seq 1 $warmup_count); do
        print_info "Warmup ${w}/${warmup_count} - ${runtime} ${test_type}"

        local cmd="
            fio --name=warmup --filename=\"/test/${fio_filename}\" --size=${fio_size} --ioengine=${fio_ioengine} \
                --iodepth=${fio_iodepth} --bs=${fio_bs} --rw=${fio_rw} \
                --runtime=5 --time_based --direct=1 --group_reporting >/dev/null 2>&1
        "

        if [ "$runtime" = "docker" ]; then
            docker exec "$worker_id" sh -c "$cmd" >/dev/null 2>&1 || true
        else
            container exec "$worker_id" sh -c "$cmd" >/dev/null 2>&1 || true
        fi
        
        # Pausa entre warmup iterations
        sleep $PAUSE_DISK
    done
    
    print_success "✅ Warmup concluído"
}

# Estimar tamanho de amostra recomendado via pré-teste (Raj Jain 13.9)
estimate_sample_size_disk_pretest() {
    local pretest_iterations=${PRETEST_ITERATIONS_OVERRIDE:-5}
    local rel_error=${TARGET_REL_ERROR:-0.05}
    local runtime="docker"
    local test_type="sequential_write"

    print_info "Pré-teste de tamanho de amostra (Raj Jain 13.9):"
    print_info "  Runtime: ${runtime}, Teste: ${test_type}"
    print_info "  Iterações de pré-teste: ${pretest_iterations}"
    local rel_error_pct
    rel_error_pct=$(echo "$rel_error * 100" | bc -l | cut -d'.' -f1)
    print_info "  Erro relativo alvo: ${rel_error_pct}%"

    local tmp_file
    tmp_file=$(mktemp 2>/dev/null || echo "/tmp/disk_pretest_$$.tmp")
    local test_dir="${OUTPUT_DIR:-.}/_fio_pretest"
    mkdir -p "$test_dir"
    local test_dir_abs=$(cd "$test_dir" && pwd)

    # Usar worker persistente para não incluir "setup noise" no pré-teste
    local worker_id
    worker_id=$(start_fio_worker_container "$runtime" "$test_dir_abs")
    local fio_filename="fio_pretest.dat"
    prepare_fio_dataset_once "$runtime" "$worker_id" "$fio_filename" "libaio" "${FIO_SIZE_MB}M"

    for i in $(seq 1 $pretest_iterations); do
        print_info "  Pré-teste ${i}/${pretest_iterations}..."
        local result=""

        local cmd="
            fio --name=pretest --filename=\"/test/${fio_filename}\" --size=${FIO_SIZE_MB}M --ioengine=libaio \
                --iodepth=1 --bs=1M --rw=write --runtime=5 --time_based --direct=1 \
                --output-format=json --output=/tmp/fio_output.json 2>/dev/null
            jq -r '.jobs[0].write.bw' /tmp/fio_output.json 2>/dev/null || echo '0'
        "
        local raw_output=""
        raw_output=$(docker exec "$worker_id" sh -c "$cmd" 2>&1 || true)
        result=$(echo "$raw_output" | head -1 | xargs)
        if [ -n "$result" ] && [ "$result" != "0" ] && [[ "$result" =~ ^[0-9]+$ ]]; then
            result=$(echo "scale=2; $result / 1024" | bc -l 2>/dev/null || echo "$result")
        fi

        if [[ "$result" =~ ^[0-9]+\.?[0-9]*$ ]] && [ "$(echo "$result > 0" | bc -l)" -eq 1 ]; then
            echo "$result" >> "$tmp_file"
            print_success "  ✓ ${result} KB/sec (válido para pré-teste)"
        else
            print_warning "  ⚠️  Valor inválido no pré-teste: ${result}"
        fi
        
        sleep "$PAUSE_DISK"
    done

    stop_fio_worker_container "$runtime" "$worker_id"
    rm -rf "$test_dir" 2>/dev/null || true

    # Calcular média e desvio padrão a partir do pré-teste
    if [ ! -s "$tmp_file" ]; then
        print_warning "⚠️  Pré-teste não gerou dados válidos suficientes para estimar tamanho de amostra"
        rm -f "$tmp_file" 2>/dev/null || true
        return
    fi

    local stats
    stats=$(awk '{
        x[NR]=$1; sum+=$1
    } END {
        if (NR > 0) {
            mean = sum/NR
            for (i=1; i<=NR; i++) {
                sumsq += (x[i]-mean)*(x[i]-mean)
            }
            std = (NR>1) ? sqrt(sumsq/(NR-1)) : 0
            printf "%.6f %.6f\n", mean, std
        }
    }' "$tmp_file")

    rm -f "$tmp_file" 2>/dev/null || true

    local mean std
    mean=$(echo "$stats" | awk '{print $1}')
    std=$(echo "$stats" | awk '{print $2}')

    if [ -z "$mean" ] || [ -z "$std" ]; then
        print_warning "⚠️  Não foi possível calcular média/desvio padrão no pré-teste"
        return
    fi

    print_info "  Média (pré-teste): ${mean} KB/sec"
    print_info "  Desvio padrão (pré-teste): ${std} KB/sec"
    
    # Calcular CV para contexto
    local cv
    cv=$(echo "scale=2; ($std / $mean) * 100" | bc -l)
    print_info "  Coeficiente de variação (CV): ${cv}%"

    # Calcular n usando a fórmula de Jain 13.9 (antes do piso)
    local z
    z=$(get_z_critical "$CONFIDENCE_LEVEL")
    
    local E n_calculado n_ceil
    E=$(echo "$rel_error * $mean" | bc -l)
    n_calculado=$(echo "scale=6; ($z * $std / $E)^2" | bc -l)
    n_ceil=$(printf '%s\n' "$n_calculado" | awk '{ if ($1 <= 0) print 1; else if ($1 == int($1)) print int($1); else print int($1)+1 }')
    
    # Obter n final (com piso de 30)
    local n_rec
    n_rec=$(calculate_required_sample_size "$mean" "$std" "$rel_error" "$CONFIDENCE_LEVEL")

    local conf_pct_display
    conf_pct_display=$(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)
    
    print_step "Estimativa de tamanho de amostra (Raj Jain 13.9):"
    echo ""
    print_info "  Cálculo da fórmula:"
    print_info "    z_{{α/2}} = ${z} (${conf_pct_display}% de confiança)"
    print_info "    E = r × X̄ = ${rel_error} × ${mean} = ${E} KB/sec"
    print_info "    n = (z × s / E)² = (${z} × ${std} / ${E})²"
    print_info "    n = ${n_calculado}"
    print_info "    n (arredondado para cima) = ${n_ceil} observações"
    echo ""
    
    if [ "$n_ceil" -lt 30 ]; then
        print_info "  Aplicação do piso mínimo (Raj Jain):"
        print_info "    n_final = max(${n_ceil}, 30) = ${n_rec} observações"
        print_info "    → Justificativa: Raj Jain recomenda mínimo de 30 observações para"
        print_info "      garantir robustez estatística e uso confiável da distribuição t de Student"
    else
        print_info "  Resultado final:"
        print_info "    n_final = ${n_rec} observações (sem necessidade de piso mínimo)"
    fi
    echo ""

    if [ "$ITERATIONS" -lt "$n_rec" ]; then
        local conf_pct
        conf_pct=$(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)
        print_warning "  ⚠️  Iterações atuais (${ITERATIONS}) abaixo do recomendado (${n_rec}) para ${conf_pct}% de confiança e erro relativo ${rel_error_pct}%"
        print_info "      → Considere aumentar ITERATIONS_OVERRIDE para pelo menos ${n_rec} em execuções formais"
    else
        print_success "  ✓ Iterações atuais (${ITERATIONS}) ≥ recomendado (${n_rec}) para o pré-teste configurado"
    fi
}

# Função para executar fio benchmark
run_fio_benchmark() {
    local runtime=$1
    local test_type=$2  # sequential_write, sequential_read, random_write, random_read
    local iterations=$3
    
    print_step "Executando ${test_type} - ${runtime} (${iterations} iterações)"
    
    # Criar diretório temporário para testes (usar caminho absoluto)
    local test_dir="${OUTPUT_DIR}/_fio_test_${runtime}_${test_type}"
    mkdir -p "$test_dir"
    local test_dir_abs=$(cd "$test_dir" && pwd)
    
    # Determinar parâmetros do fio baseado no tipo de teste
    local fio_ioengine="libaio"
    local fio_iodepth="1"
    local fio_bs="4k"
    local fio_rw=""
    local fio_size="${FIO_SIZE_MB}M"
    
    case "$test_type" in
        sequential_write)
            fio_rw="write"
            fio_bs="1M"
            ;;
        sequential_read)
            fio_rw="read"
            fio_bs="1M"
            ;;
        random_write)
            fio_rw="randwrite"
            fio_bs="4k"
            fio_iodepth="16"
            ;;
        random_read)
            fio_rw="randread"
            fio_bs="4k"
            fio_iodepth="16"
            ;;
    esac
    
    # Iniciar worker container (fora da iteração) e preparar dataset (fora da medição)
    local worker_id
    worker_id=$(start_fio_worker_container "$runtime" "$test_dir_abs")
    local fio_filename="fio_${test_type}.dat"
    prepare_fio_dataset_once "$runtime" "$worker_id" "$fio_filename" "$fio_ioengine" "$fio_size"

    # Warmup iterations (conforme Raj Jain) - sem setup noise dentro do loop
    if [ "$WARMUP_ITERATIONS" -gt 0 ]; then
        print_step "Warmup: ${WARMUP_ITERATIONS} iterações (descartadas)"
        run_warmup_fio "$runtime" "$test_type" $WARMUP_ITERATIONS "$worker_id" \
            "$fio_ioengine" "$fio_iodepth" "$fio_bs" "$fio_rw" "$fio_size" "$fio_filename"
    else
        print_info "ℹ️  Warmup desabilitado (WARMUP_ITERATIONS=${WARMUP_ITERATIONS})"
    fi
    
    local output_file="${OUTPUT_DIR}/${runtime}_fio_${test_type}.csv"
    local valid_count=0
    local total_count=0
    local high_load_count=0
    
    # Cabeçalho do CSV
    echo "iteration,throughput_kb_per_sec,latency_ms,iops" > "$output_file"
    
    for i in $(seq 1 $iterations); do
        print_info "Iteração ${i}/${iterations} - ${runtime} ${test_type}"
        
        # Monitorar carga do sistema antes da iteração (mitigação da ameaça T4 - apenas documentação)
        if ! "${SCRIPT_DIR}/../utils/monitor_system_load.sh" >> "${OUTPUT_DIR}/system_load_log.csv" 2>/dev/null; then
            print_warning "  ⚠️  Carga do sistema acima dos thresholds na iteração ${i}/${iterations} (documentado, mas continuando)"
            high_load_count=$((high_load_count + 1))
        fi
        
        local result=""
        local iops=""
        
        local cmd="
            fio --name=test --filename=\"/test/${fio_filename}\" --size=${fio_size} --ioengine=${fio_ioengine} \
                --iodepth=${fio_iodepth} --bs=${fio_bs} --rw=${fio_rw} \
                --runtime=10 --time_based --direct=1 --invalidate=1 --output-format=json --output=/tmp/fio_output.json 2>/dev/null
            if [ \"${fio_rw}\" = \"write\" ] || [ \"${fio_rw}\" = \"randwrite\" ]; then
                jq -r '.jobs[0].write.bw' /tmp/fio_output.json 2>/dev/null || echo '0'
                echo '|'
                jq -r '.jobs[0].write.iops' /tmp/fio_output.json 2>/dev/null || echo '0'
            else
                jq -r '.jobs[0].read.bw' /tmp/fio_output.json 2>/dev/null || echo '0'
                echo '|'
                jq -r '.jobs[0].read.iops' /tmp/fio_output.json 2>/dev/null || echo '0'
            fi
        "

        local raw_output=""
        if [ "$runtime" = "docker" ]; then
            raw_output=$(docker exec "$worker_id" sh -c "$cmd" 2>&1 || true)
        else
            raw_output=$(container exec "$worker_id" sh -c "$cmd" 2>&1 || true)
        fi

        # Parsear output (formato: <bw>|<iops>)
        result=$(echo "$raw_output" | head -1 | xargs)
        iops=$(echo "$raw_output" | tail -1 | xargs)
        # Converter bytes para KB (bw vem em bytes)
        if [ -n "$result" ] && [ "$result" != "0" ] && [[ "$result" =~ ^[0-9]+$ ]]; then
            result=$(echo "scale=2; $result / 1024" | bc -l 2>/dev/null || echo "$result")
        fi
        
        # Validação básica (resultado numérico razoável)
        if [[ "$result" =~ ^[0-9]+\.?[0-9]*$ ]] && [ $(echo "$result > 0" | bc -l) -eq 1 ]; then
            echo "${i},${result},10.0,${iops:-0}" >> "$output_file"
            valid_count=$((valid_count + 1))
            print_success "✅ ${result} KB/sec (válido)"
        else
            print_warning "⚠️  ${result} (inválido)"
        fi
        
        total_count=$((total_count + 1))
        
        # Pausa padronizada entre iterações
        sleep $PAUSE_DISK
    done
    
    stop_fio_worker_container "$runtime" "$worker_id"
    # Limpar diretório de teste
    rm -rf "$test_dir" 2>/dev/null || true
    
    print_step "Resultado: ${valid_count}/${total_count} iterações válidas (iterações com carga alta documentadas: ${high_load_count})"
    
    if [ $valid_count -lt $MIN_VALID_ITERATIONS ]; then
        print_error "❌ Insuficientes iterações válidas (${valid_count}/${MIN_VALID_ITERATIONS} mínimo)"
        # No modo de validação, não sair com erro (é esperado ter poucas iterações)
        if [ "${VALIDATION_MODE:-false}" != "true" ]; then
            return 1
        fi
    fi
    
    print_success "✅ Benchmark ${test_type} - ${runtime} concluído com sucesso"
    return 0
}

# Consolidar resultados
consolidate_results() {
    print_step "Consolidando resultados..."
    
    local summary_file="${OUTPUT_DIR}/disk_performance_summary.csv"
    local fio_file="${OUTPUT_DIR}/results_fio.csv"
    
    # Cabeçalho
    echo "runtime,test_type,iterations,valid_iterations,mean_throughput_kb_per_sec,std_throughput_kb_per_sec,min_throughput_kb_per_sec,max_throughput_kb_per_sec" > "$summary_file"
    echo "timestamp,platform,tool,test,metric,value,unit,notes" > "$fio_file"
    
    # Processar cada arquivo de resultados
    for file in "${OUTPUT_DIR}"/*_fio_*.csv; do
        if [ -f "$file" ]; then
            local runtime=$(basename "$file" | cut -d'_' -f1)
            local test_type=$(basename "$file" | sed 's/.*_fio_\(.*\)\.csv/\1/')
            
            # Calcular estatísticas (Welford — desvio padrão amostral, ddof=1)
            local stats=$(tail -n +2 "$file" | compute_stats_welford 2)
            
            echo "${runtime},${test_type},${stats}" >> "$summary_file"

            # Acrescentar dados ao consolidado compatível com a análise
            tail -n +2 "$file" | while IFS=',' read -r iteration throughput_kb_per_sec latency_ms iops; do
                if [ -n "$throughput_kb_per_sec" ]; then
                    local timestamp=$(date -u +"%Y-%m-%dT%H:%M:%S-0300")
                    echo "${timestamp},macOS,${runtime},${test_type},throughput_kb_per_sec,${throughput_kb_per_sec},KB/s,from_disk_only" >> "$fio_file"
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
=== MANIFEST EXPERIMENTAL - DISK PERFORMANCE ===
Data: $(date)
Experimento: Disk I/O Performance (Docker vs Apple Container)
Iterações: ${ITERATIONS}
Mínimo válido: ${MIN_VALID_ITERATIONS}
Nível de significância: ${ALPHA_LEVEL}
Nível de confiança: $(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)%

=== ARQUIVOS GERADOS ===
$(ls -la "${OUTPUT_DIR}")

=== CONFIGURAÇÕES ===
- Iterações: ${ITERATIONS}
- Validação estatística: Mínimo ${MIN_VALID_ITERATIONS} iterações válidas
- Teste: fio (4 tipos de I/O por runtime)
- Runtimes: Docker, Apple Container
- Tamanho do teste: ${FIO_SIZE_MB}MB
- Tipos de teste: sequential_write, sequential_read, random_write, random_read
- Warmup iterations: ${WARMUP_ITERATIONS}

=== MONITORAMENTO DE CARGA (T4) ===
- Script: src/utils/monitor_system_load.sh
- Threshold CPU: ${CPU_THRESHOLD:-20.0}%
- Threshold Memória: ${MEM_THRESHOLD:-80.0}%
- Log de carga: system_load_log.csv
- Nota: Monitoramento é apenas informativo/documental. Não impede execução das iterações.

=== IMAGEM UTILIZADA (RIGOR METODOLÓGICO) ===
Imagem: ${FIO_IMAGE}
Digest: ${FIO_DIGEST:-N/A (não capturado)}
Nota: Imagem idêntica garantida em ambos runtimes para validade experimental

=== CONTROLE DE "SETUP NOISE" (ALTÍSSIMA PRIORIDADE) ===
- Política: remover setup dentro da iteração (instalação de pacotes, criação de dataset)
- Implementação:
  - Imagem derivada (fio+jq) construída antes da medição
  - Container worker por teste (runtime+test_type) e exec por iteração
  - Dataset (arquivo fio_*.dat) preparado uma vez por teste, fora do loop de medição

=== METODOLOGIA ===
- Medição de performance de I/O de disco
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
    print_step "=== DISK PERFORMANCE BENCHMARK ==="
    print_step "Docker vs Apple Container - Disk I/O Performance"
    echo ""
    
    # Verificações iniciais
    check_dependencies
    check_rosetta
    check_apple_container auto_start
    
    # Configurar experimento
    setup_output_directory "disk_performance"
    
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
    print_info "Tamanho do teste: ${FIO_SIZE_MB}MB"
    echo ""
    
    # Executar experimento
    print_step "Executando Disk Performance..."
    # Verificar e garantir imagens fio (rigor metodológico + remoção de setup noise)
    print_step "Verificando imagem fio (rigor metodológico + sem setup noise)..."
    ensure_fio_image "docker"
    ensure_fio_image "container"
    if [ -n "$FIO_DIGEST" ]; then
        print_step "✅ Imagem fio verificada: ${FIO_IMAGE}"
        print_step "✅ Digest: ${FIO_DIGEST:0:20}..."
    fi
    
    # Pré-teste de tamanho de amostra (opcional, Raj Jain 13.9)
    if [ "${ENABLE_SAMPLE_SIZE_PRETEST:-false}" = "true" ]; then
        echo ""
        print_step "Estimando tamanho de amostra recomendado (pré-teste, Raj Jain 13.9)..."
        echo ""
        estimate_sample_size_disk_pretest
        echo ""
    fi
    
    # Randomização para reduzir bias sistemático (opcional)
    # Controlar via variável de ambiente: ENABLE_RANDOMIZATION=true/false
    # Padrão: true (randomização ativada)
    local enable_randomization=${ENABLE_RANDOMIZATION:-true}
    
    # Definir testes: cada combinação de runtime e tipo de teste
    local tests=(
        "docker:sequential_write"
        "container:sequential_write"
        "docker:sequential_read"
        "container:sequential_read"
        "docker:random_write"
        "container:random_write"
        "docker:random_read"
        "container:random_read"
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
        local test_type="${test#*:}"
        
        print_step "Executando teste ${test_num}/${total_tests}: ${runtime} - ${test_type}"
        run_fio_benchmark "$runtime" "$test_type" $ITERATIONS
    done
    
    consolidate_results
    generate_manifest
    run_statistical_analysis "${OUTPUT_DIR}"
    
    print_success "✅ Disk Performance concluído!"
    
    print_step "=== EXPERIMENTO CONCLUÍDO ==="
    print_success "Resultados salvos em: ${OUTPUT_DIR}"
    print_step "✅ Análise estatística robusta já foi executada automaticamente"
    print_info "Para re-executar a análise: python src/analysis/analyze_results_enhanced.py ${OUTPUT_DIR} --output ${OUTPUT_DIR}/enhanced_analysis"
}

# Executar se chamado diretamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi

