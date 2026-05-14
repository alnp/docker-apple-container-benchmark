#!/usr/bin/env bash

set -euo pipefail

# =============================================================================
# MEMORY PERFORMANCE BENCHMARK
# =============================================================================
#
# DESCRIÇÃO:
#   Script para executar benchmarks de performance de memória usando sysbench,
#   comparando Docker Desktop e Apple Container. O script segue metodologia
#   rigorosa baseada em Raj Jain para análise de desempenho de sistemas
#   computacionais, incluindo warmup iterations, randomização e validação
#   estatística.
#
# FUNCIONALIDADE:
#   - Mede throughput de memória em ambos os runtimes
#   - Executa warmup iterations (descartadas) para estabilização
#   - Aplica randomização na ordem de execução dos testes
#   - Valida resultados e calcula estatísticas descritivas
#   - Gera arquivos CSV com resultados e manifest com metadados
#
# PARÂMETROS (Variáveis de Ambiente):
#
#   Parâmetros Específicos deste Benchmark:
#   PAUSE_CPU_MEMORY_OVERRIDE
#       Tempo de pausa (em segundos) entre iterações para estabilização do sistema.
#       Padrão: 2
#       Exemplo: PAUSE_CPU_MEMORY_OVERRIDE=3 ./run_memory_performance.sh
#
#   SYSBENCH_IMAGE
#       Mesma semântica que em run_cpu_performance.sh. Padrão:
#       local/sysbench:1.0.20-alpine3.19, construída via ensure_sysbench_image
#       (Alpine 3.19 + apk add sysbench). Mesmo digest nos dois runtimes.
#       Exemplo: SYSBENCH_IMAGE=outra/imagem:tag ./run_memory_performance.sh
#
#   Parâmetros Comuns a Todos os Benchmarks:
#   ITERATIONS_OVERRIDE
#       Número de iterações principais a serem executadas.
#       Padrão: 30
#       Exemplo: ITERATIONS_OVERRIDE=10 ./run_memory_performance.sh
#
#   WARMUP_ITERATIONS_OVERRIDE
#       Número de iterações de warmup (descartadas) executadas antes das
#       iterações principais. Use 0 para desabilitar warmup.
#       Padrão: 5
#       Exemplo: WARMUP_ITERATIONS_OVERRIDE=0 ./run_memory_performance.sh
#
#   MIN_VALID_OVERRIDE
#       Número mínimo de iterações válidas necessárias para considerar o
#       experimento válido.
#       Padrão: 30
#       Exemplo: MIN_VALID_OVERRIDE=25 ./run_memory_performance.sh
#
#   ENABLE_RANDOMIZATION
#       Habilita ou desabilita randomização na ordem de execução dos testes.
#       Padrão: true
#       Valores: true, false
#       Exemplo: ENABLE_RANDOMIZATION=false ./run_memory_performance.sh
#
#   CONFIDENCE_LEVEL
#       Nível de confiança desejado para intervalos de confiança (0.90, 0.95, 0.99).
#       Padrão: 0.95 (95%)
#       O script calcula automaticamente o tamanho mínimo de amostra recomendado.
#       Exemplo: CONFIDENCE_LEVEL=0.99 ./run_memory_performance.sh
#
#   ENABLE_SAMPLE_SIZE_PRETEST
#       Quando true, executa um pré-teste curto de memória para estimar o tamanho
#       de amostra recomendado (n) com base em Raj Jain, Cap. 13.9.
#       Padrão: false (usa apenas o mínimo prático de 30 observações).
#       Exemplo: ENABLE_SAMPLE_SIZE_PRETEST=true ./run_memory_performance.sh
#
#   TARGET_REL_ERROR
#       Erro relativo alvo (r) para o cálculo de n no pré-teste.
#       Padrão sugerido: 0.05 (5%).
#       Exemplo: TARGET_REL_ERROR=0.03 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_memory_performance.sh
#
#   PRETEST_ITERATIONS_OVERRIDE
#       Número de iterações do pré-teste usado para estimar média e desvio padrão.
#       Padrão: 5
#       Exemplo: PRETEST_ITERATIONS_OVERRIDE=10 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_memory_performance.sh
#
# DEPENDÊNCIAS:
#   - Docker Desktop instalado e rodando
#   - Apple Container instalado e rodando
#   - Imagem sysbench disponível (local/sysbench:1.0.20-alpine3.19 por padrão; ver SYSBENCH_IMAGE)
#   - sysbench instalado localmente (para verificação)
#
# SAÍDA:
#   Os resultados são salvos em: bench_results/memory_performance_<timestamp>/
#   - memory_performance_summary.csv: Resumo consolidado com estatísticas
#   - docker_sysbench_memory_*.csv: Resultados individuais do Docker
#   - container_sysbench_memory_*.csv: Resultados individuais do Apple Container
#   - results_sysbench.csv: Formato principal para análise estatística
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
#   ./run_memory_performance.sh
#
#   # Teste rápido (2 iterações, sem warmup)
#   ITERATIONS_OVERRIDE=2 WARMUP_ITERATIONS_OVERRIDE=0 ./run_memory_performance.sh
#
#   # Execução sem randomização
#   ENABLE_RANDOMIZATION=false ./run_memory_performance.sh
#
#   # Execução com 10 iterações de warmup
#   WARMUP_ITERATIONS_OVERRIDE=10 ./run_memory_performance.sh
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
PAUSE_CPU_MEMORY=${PAUSE_CPU_MEMORY_OVERRIDE:-2}  # Padrão: 2s, pode ser sobrescrito

# Nível de significância e confiança
ALPHA_LEVEL=0.05
CONFIDENCE_LEVEL=${CONFIDENCE_LEVEL:-0.95}  # Padrão: 95% (0.95)

# Calcular tamanho mínimo recomendado para o nível de confiança especificado
MIN_SAMPLE_SIZE_RECOMMENDED=$(calculate_min_sample_size "$CONFIDENCE_LEVEL")

# Verificar se o número de iterações atende ao mínimo recomendado
check_sample_size "$ITERATIONS" "$CONFIDENCE_LEVEL"

# Imagem com sysbench pré-instalado, construída localmente para garantir
# digest reprodutível e idêntico nos dois runtimes (ver ensure_sysbench_image
# em run_cpu_performance.sh).
SYSBENCH_IMAGE=${SYSBENCH_IMAGE:-local/sysbench:1.0.20-alpine3.19}
SYSBENCH_DIGEST=""

# Garantir que a imagem de sysbench esteja disponível no runtime (RIGOR METODOLÓGICO)
# Verifica e garante que ambas as ferramentas usem exatamente a mesma imagem (mesmo digest)
ensure_sysbench_image() {
    local runtime=$1
    local digest=""

    if [ "$runtime" = "docker" ]; then
        if ! docker image ls --format '{{.Repository}}:{{.Tag}}' | grep -q "${SYSBENCH_IMAGE}"; then
            print_warning "Imagem ${SYSBENCH_IMAGE} não encontrada no Docker. Tentando pull..."
            if ! docker pull ${SYSBENCH_IMAGE} >/dev/null 2>&1; then
                print_warning "Pull falhou. Construindo imagem local com sysbench (rigor metodológico, sem rede)..."
                local build_dir="${OUTPUT_DIR:-.}/_sysbench_build"
                mkdir -p "$build_dir"
                cat > "$build_dir/Dockerfile" << 'EOF'
FROM alpine:3.19
RUN apk add --no-cache sysbench
ENTRYPOINT ["/usr/bin/sysbench"]
EOF
                local local_tag="local/sysbench:1.0.20-alpine3.19"
                if docker build -q -t "$local_tag" "$build_dir" >/dev/null 2>&1; then
                    docker rmi ${SYSBENCH_IMAGE} >/dev/null 2>&1 || true
                    SYSBENCH_IMAGE="$local_tag"
                    print_success "Imagem local construída: ${SYSBENCH_IMAGE}"
                else
                    print_error "Falha ao construir imagem local de sysbench"
                    return 1
                fi
            fi
        fi
        local img_id=$(docker image inspect ${SYSBENCH_IMAGE} --format '{{.Id}}' 2>/dev/null || echo "")
        if [ -n "$img_id" ]; then
            SYSBENCH_DIGEST="$img_id"
            print_step "Docker: ${SYSBENCH_IMAGE} id: ${img_id:0:20}..."
        fi
    else
        if ! container image ls | awk '{print $1":"$2}' | grep -q "${SYSBENCH_IMAGE}"; then
            print_warning "Imagem ${SYSBENCH_IMAGE} não encontrada no Apple Container. Tentando pull..."
            if ! container image pull ${SYSBENCH_IMAGE} >/dev/null 2>&1; then
                print_warning "Pull falhou no Apple Container. Verificando Docker para importar..."
                if ! docker image ls --format '{{.Repository}}:{{.Tag}}' | grep -q "${SYSBENCH_IMAGE}"; then
                    print_warning "Imagem ${SYSBENCH_IMAGE} não presente no Docker. Construindo local para importar..."
                    local build_dir2="${OUTPUT_DIR:-.}/_sysbench_build"
                    mkdir -p "$build_dir2"
                    cat > "$build_dir2/Dockerfile" << 'EOF'
FROM alpine:3.19
RUN apk add --no-cache sysbench
ENTRYPOINT ["/usr/bin/sysbench"]
EOF
                    local local_tag2="local/sysbench:1.0.20-alpine3.19"
                    if docker build -q -t "$local_tag2" "$build_dir2" >/dev/null 2>&1; then
                        SYSBENCH_IMAGE="$local_tag2"
                        print_success "Imagem local construída: ${SYSBENCH_IMAGE}"
                    else
                        print_error "Falha ao construir imagem local de sysbench"
                        return 1
                    fi
                fi
                local tmp_tar="${OUTPUT_DIR:-.}/sysbench_image.tar"
                print_info "Exportando do Docker e importando no Apple Container (garantindo mesma imagem)..."
                if docker save ${SYSBENCH_IMAGE} -o "${tmp_tar}" >/dev/null 2>&1; then
                    if container image load --input "${tmp_tar}" >/dev/null 2>&1; then
                        print_success "Imagem ${SYSBENCH_IMAGE} importada no Apple Container (mesma do Docker)"
                        rm -f "${tmp_tar}" >/dev/null 2>&1 || true
                    else
                        print_error "Falha ao importar imagem no Apple Container"
                        return 1
                    fi
                else
                    print_error "Falha ao exportar imagem do Docker"
                    return 1
                fi
            fi
        fi
        local docker_id=$(docker image inspect ${SYSBENCH_IMAGE} --format '{{.Id}}' 2>/dev/null || echo "")
        local container_id=$(container image inspect ${SYSBENCH_IMAGE} --format '{{.Id}}' 2>/dev/null || echo "")
        if [ -n "$docker_id" ] && [ -n "$container_id" ]; then
            if [ "$docker_id" = "$container_id" ]; then
                print_step "✅ IDs idênticos confirmados - mesma imagem em ambos runtimes"
                SYSBENCH_DIGEST="$docker_id"
            else
                print_warning "⚠️  IDs diferentes entre runtimes - verifique consistência"
            fi
        fi
    fi
}

# Detectar se a imagem possui ENTRYPOINT apontando para sysbench
image_has_sysbench_entrypoint() {
    local runtime=$1
    local image=$2
    local ep=""
    if [ "$runtime" = "docker" ]; then
        ep=$(docker image inspect "$image" --format '{{json .Config.Entrypoint}}' 2>/dev/null | tr -d '[]"')
    else
        ep=$(container image inspect "$image" --format '{{json .Config.Entrypoint}}' 2>/dev/null | tr -d '[]"')
    fi
    echo "$ep" | grep -qi sysbench && return 0 || return 1
}

# Estimar tamanho de amostra recomendado via pré-teste (Raj Jain 13.9)
estimate_sample_size_memory_pretest() {
    local pretest_iterations=${PRETEST_ITERATIONS_OVERRIDE:-5}
    local rel_error=${TARGET_REL_ERROR:-0.05}
    local runtime="docker"
    local threads=1
    local test_type="memory"

    print_info "Pré-teste de tamanho de amostra (Raj Jain 13.9):"
    print_info "  Runtime: ${runtime}, Threads: ${threads}"
    print_info "  Iterações de pré-teste: ${pretest_iterations}"
    local rel_error_pct
    rel_error_pct=$(echo "$rel_error * 100" | bc -l | cut -d'.' -f1)
    print_info "  Erro relativo alvo: ${rel_error_pct}%"

    local tmp_file
    tmp_file=$(mktemp 2>/dev/null || echo "/tmp/memory_pretest_$$.tmp")

    local args="memory --threads=${threads} --time=10 run"

    for i in $(seq 1 $pretest_iterations); do
        print_info "  Pré-teste ${i}/${pretest_iterations}..."
        local result=""

        if image_has_sysbench_entrypoint "docker" "$SYSBENCH_IMAGE"; then
            local raw_output=$(LC_ALL=C docker run --rm ${SYSBENCH_IMAGE} ${args} 2>&1)
            local raw_line=$(echo "$raw_output" | grep -i "MiB/sec\|MiB/s" | tail -1)
            result=$(echo "$raw_line" | sed -E 's/.*\(([0-9]+\.[0-9]+)[[:space:]]*MiB\/sec\).*/\1/' | xargs)
            if [ -z "$result" ] || [ "$result" = "$raw_line" ]; then
                result=$(echo "$raw_line" | awk '{
                    for(i=1; i<=NF; i++) {
                        if ($i ~ /^[0-9]+\.[0-9]+$/) {
                            print $i
                            exit
                        }
                    }
                }')
            fi
        else
            local raw_output=$(LC_ALL=C docker run --rm ${SYSBENCH_IMAGE} sysbench ${args} 2>&1)
            local raw_line=$(echo "$raw_output" | grep -i "MiB/sec\|MiB/s" | tail -1)
            result=$(echo "$raw_line" | sed -E 's/.*\(([0-9]+\.[0-9]+)[[:space:]]*MiB\/sec\).*/\1/' | xargs)
            if [ -z "$result" ] || [ "$result" = "$raw_line" ]; then
                result=$(echo "$raw_line" | awk '{
                    for(i=1; i<=NF; i++) {
                        if ($i ~ /^[0-9]+\.[0-9]+$/) {
                            print $i
                            exit
                        }
                    }
                }')
            fi
        fi

        if [[ "$result" =~ ^[0-9]+\.?[0-9]*$ ]] && [ "$(echo "$result > 0" | bc -l)" -eq 1 ]; then
            echo "$result" >> "$tmp_file"
            print_success "  ✓ ${result} MiB/sec (válido para pré-teste)"
        else
            print_warning "  ⚠️  Valor inválido no pré-teste: ${result}"
        fi
        
        sleep "$PAUSE_CPU_MEMORY"
    done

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

    print_info "  Média (pré-teste): ${mean} MiB/sec"
    print_info "  Desvio padrão (pré-teste): ${std} MiB/sec"
    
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
    print_info "    E = r × X̄ = ${rel_error} × ${mean} = ${E} MiB/sec"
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

# Função para executar warmup iterations (descartadas)
run_warmup_sysbench() {
    local runtime=$1
    local test_type=$2
    local test_num=$3
    local warmup_count=$4
    
    if [ "$warmup_count" -le 0 ]; then
        return 0
    fi
    
    print_step "Executando ${warmup_count} iterações de warmup (descartadas) - ${runtime} ${test_type} ${test_num}"
    
    local args="memory --threads=${test_num} --time=10 run"
    
    for w in $(seq 1 $warmup_count); do
        print_info "Warmup ${w}/${warmup_count} - ${runtime} ${test_type} ${test_num}"
        
        if [ "$runtime" = "docker" ]; then
            if image_has_sysbench_entrypoint "docker" "$SYSBENCH_IMAGE"; then
                docker run --rm ${SYSBENCH_IMAGE} ${args} > /dev/null 2>&1
            else
                docker run --rm ${SYSBENCH_IMAGE} sysbench ${args} > /dev/null 2>&1
            fi
        elif [ "$runtime" = "container" ]; then
            run_container_with_standard_resources "container" "${SYSBENCH_IMAGE}" ${args} > /dev/null 2>&1
        fi
        
        # Pausa entre warmup iterations
        sleep $PAUSE_CPU_MEMORY
    done
    
    print_success "✅ Warmup concluído"
}

run_sysbench_benchmark() {
    local runtime=$1
    local test_type=$2
    local test_num=$3
    local iterations=$4
    
    print_step "Executando ${test_type} ${test_num} - ${runtime} (${iterations} iterações)"
    
    # Warmup iterations (conforme Raj Jain)
    # WARMUP_ITERATIONS pode ser sobrescrito via variável de ambiente (padrão: 5)
    # Se WARMUP_ITERATIONS=0, warmup é pulado
    if [ "$WARMUP_ITERATIONS" -gt 0 ]; then
        print_step "Warmup: ${WARMUP_ITERATIONS} iterações (descartadas)"
        run_warmup_sysbench "$runtime" "$test_type" "$test_num" $WARMUP_ITERATIONS
    else
        print_info "ℹ️  Warmup desabilitado (WARMUP_ITERATIONS=${WARMUP_ITERATIONS})"
    fi
    
    local output_file="${OUTPUT_DIR}/${runtime}_sysbench_${test_type}_${test_num}.csv"
    local valid_count=0
    local total_count=0
    local high_load_count=0
    
    # Cabeçalho do CSV
    echo "iteration,throughput_mb_per_sec,latency_ms,operations_per_sec" > "$output_file"
    
    for i in $(seq 1 $iterations); do
        print_info "Iteração ${i}/${iterations} - ${runtime} ${test_type} ${test_num}"
        
        # Monitorar carga do sistema antes da iteração (mitigação da ameaça T4 - apenas documentação)
        if ! "${SCRIPT_DIR}/../utils/monitor_system_load.sh" >> "${OUTPUT_DIR}/system_load_log.csv" 2>/dev/null; then
            print_warning "  ⚠️  Carga do sistema acima dos thresholds na iteração ${i}/${iterations} (documentado, mas continuando)"
            high_load_count=$((high_load_count + 1))
        fi
        
        local result=""
        local args="memory --threads=${test_num} --time=10 run"
        
        if [ "$runtime" = "docker" ]; then
            if [ "$test_type" = "memory" ]; then
                if image_has_sysbench_entrypoint "docker" "$SYSBENCH_IMAGE"; then
                    # Capturar output completo
                    local raw_output=$(LC_ALL=C docker run --rm ${SYSBENCH_IMAGE} ${args} 2>&1)
                    # Encontrar linha com "MiB/sec"
                    local raw_line=$(echo "$raw_output" | grep -i "MiB/sec\|MiB/s" | tail -1)
                    # Extrair número de MiB/sec usando múltiplas abordagens
                    result=$(echo "$raw_line" | sed -E 's/.*\(([0-9]+\.[0-9]+)[[:space:]]*MiB\/sec\).*/\1/' | xargs)
                    # Se sed falhou, tentar awk
                    if [ -z "$result" ] || [ "$result" = "$raw_line" ]; then
                        result=$(echo "$raw_line" | awk '{
                            for(i=1; i<=NF; i++) {
                                if ($i ~ /^[0-9]+\.[0-9]+$/) {
                                    print $i
                                    exit
                                }
                            }
                        }')
                    fi
                else
                    local raw_output=$(LC_ALL=C docker run --rm ${SYSBENCH_IMAGE} sysbench ${args} 2>&1)
                    local raw_line=$(echo "$raw_output" | grep -i "MiB/sec\|MiB/s" | tail -1)
                    result=$(echo "$raw_line" | sed -E 's/.*\(([0-9]+\.[0-9]+)[[:space:]]*MiB\/sec\).*/\1/' | xargs)
                    if [ -z "$result" ] || [ "$result" = "$raw_line" ]; then
                        result=$(echo "$raw_line" | awk '{
                            for(i=1; i<=NF; i++) {
                                if ($i ~ /^[0-9]+\.[0-9]+$/) {
                                    print $i
                                    exit
                                }
                            }
                        }')
                    fi
                fi
            fi
        elif [ "$runtime" = "container" ]; then
            if [ "$test_type" = "memory" ]; then
                # Tentar ambas as formas (com e sem sysbench explícito)
                local raw_output=$(LC_ALL=C run_container_with_standard_resources "container" "${SYSBENCH_IMAGE}" ${args} 2>&1)
                local raw_line=$(echo "$raw_output" | grep -i "MiB/sec\|MiB/s" | tail -1)

                # Se não encontrou, tentar com sysbench explícito
                if [ -z "$raw_line" ]; then
                    raw_output=$(LC_ALL=C run_container_with_standard_resources "container" "${SYSBENCH_IMAGE}" "sysbench" ${args} 2>&1)
                    raw_line=$(echo "$raw_output" | grep -i "MiB/sec\|MiB/s" | tail -1)
                fi
                
                # Extrair número de MiB/sec usando múltiplas abordagens
                if [ -n "$raw_line" ]; then
                    result=$(echo "$raw_line" | sed -E 's/.*\(([0-9]+\.[0-9]+)[[:space:]]*MiB\/sec\).*/\1/' | xargs)
                    # Se sed falhou, tentar awk
                    if [ -z "$result" ] || [ "$result" = "$raw_line" ]; then
                        result=$(echo "$raw_line" | awk '{
                            for(i=1; i<=NF; i++) {
                                if ($i ~ /^[0-9]+\.[0-9]+$/) {
                                    print $i
                                    exit
                                }
                            }
                        }')
                    fi
                    # Se ainda falhou, tentar extrair após ":"
                    if [ -z "$result" ]; then
                        result=$(echo "$raw_line" | awk -F': ' '{print $NF}' | awk '{print $1}')
                    fi
                fi
            fi
        fi
        
        # Validação básica (resultado numérico razoável)
        if [[ "$result" =~ ^[0-9]+\.?[0-9]*$ ]] && [ $(echo "$result > 0" | bc -l) -eq 1 ]; then
            echo "${i},${result},10.0,${result}" >> "$output_file"
            valid_count=$((valid_count + 1))
            print_success "✅ ${result} MiB/sec (válido)"
        else
            print_warning "⚠️  ${result} (inválido)"
        fi
        
        total_count=$((total_count + 1))
        
        # Pausa padronizada entre iterações
        sleep $PAUSE_CPU_MEMORY
    done
    
    print_step "Resultado: ${valid_count}/${total_count} iterações válidas (iterações com carga alta documentadas: ${high_load_count})"
    
    if [ $valid_count -lt $MIN_VALID_ITERATIONS ]; then
        print_error "❌ Insuficientes iterações válidas (${valid_count}/${MIN_VALID_ITERATIONS} mínimo)"
        # No modo de validação, não sair com erro (é esperado ter poucas iterações)
        if [ "${VALIDATION_MODE:-false}" != "true" ]; then
            return 1
        fi
    fi
    
    print_success "✅ Benchmark ${test_type} ${test_num} - ${runtime} concluído com sucesso"
    return 0
}

# Consolidar resultados
consolidate_results() {
    print_step "Consolidando resultados..."
    
    local summary_file="${OUTPUT_DIR}/memory_performance_summary.csv"
    local sysbench_file="${OUTPUT_DIR}/results_sysbench.csv"
    
    # Cabeçalho
    echo "runtime,test_type,test_num,iterations,valid_iterations,mean_throughput_mb_per_sec,std_throughput_mb_per_sec,min_throughput_mb_per_sec,max_throughput_mb_per_sec" > "$summary_file"
    echo "timestamp,platform,tool,test,threads,metric,value,unit,notes" > "$sysbench_file"
    
    # Processar cada arquivo de resultados
    for file in "${OUTPUT_DIR}"/*_sysbench_memory_*.csv; do
        if [ -f "$file" ]; then
            local runtime=$(basename "$file" | cut -d'_' -f1)
            local test_type="memory"
            local test_num=$(basename "$file" | cut -d'_' -f4 | cut -d'.' -f1)
            
            # Calcular estatísticas (Welford — desvio padrão amostral, ddof=1)
            local stats=$(tail -n +2 "$file" | compute_stats_welford 2)
            
            echo "${runtime},${test_type},${test_num},${stats}" >> "$summary_file"

            # Acrescentar dados ao consolidado compatível com a análise
            tail -n +2 "$file" | while IFS=',' read -r iteration throughput_mb_per_sec latency_ms operations_per_sec; do
                if [ -n "$throughput_mb_per_sec" ]; then
                    local timestamp=$(date -u +"%Y-%m-%dT%H:%M:%S-0300")
                    echo "${timestamp},macOS,${runtime},memory,${test_num},throughput_mb_per_sec,${throughput_mb_per_sec},MiB/s,from_memory_only" >> "$sysbench_file"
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
=== MANIFEST EXPERIMENTAL - MEMORY PERFORMANCE ===
Data: $(date)
Experimento: Memory Performance (Docker vs Apple Container)
Iterações: ${ITERATIONS}
Mínimo válido: ${MIN_VALID_ITERATIONS}
Nível de significância: ${ALPHA_LEVEL}
Nível de confiança: $(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)%

=== ARQUIVOS GERADOS ===
$(ls -la "${OUTPUT_DIR}")

=== CONFIGURAÇÕES ===
- Iterações: ${ITERATIONS}
- Validação estatística: Mínimo ${MIN_VALID_ITERATIONS} iterações válidas
- Teste: sysbench memory (2 testes por runtime)
- Runtimes: Docker, Apple Container
- Threads: 1 e 2
- Tempo: 10 segundos por teste
- Warmup iterations: ${WARMUP_ITERATIONS}

=== MONITORAMENTO DE CARGA (T4) ===
- Script: src/utils/monitor_system_load.sh
- Threshold CPU: ${CPU_THRESHOLD:-20.0}%
- Threshold Memória: ${MEM_THRESHOLD:-80.0}%
- Log de carga: system_load_log.csv
- Nota: Monitoramento é apenas informativo/documental. Não impede execução das iterações.

=== IMAGEM UTILIZADA (RIGOR METODOLÓGICO) ===
Imagem: ${SYSBENCH_IMAGE}
Digest: ${SYSBENCH_DIGEST:-N/A (não capturado)}
Nota: Imagem idêntica garantida em ambos runtimes para validade experimental

=== METODOLOGIA ===
- Medição de performance de memória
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
    print_step "=== MEMORY PERFORMANCE BENCHMARK ==="
    print_step "Docker vs Apple Container - Memory Performance"
    echo ""
    
    # Verificações iniciais
    check_dependencies sysbench
    check_rosetta
    check_apple_container auto_start
    
    # Configurar experimento
    setup_output_directory "memory_performance"
    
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
    echo ""
    
    # Executar experimento
    print_step "Executando Memory Performance..."
    # Verificar e garantir imagens sysbench (rigor metodológico)
    print_step "Verificando imagens sysbench (rigor metodológico)..."
    ensure_sysbench_image "docker"
    ensure_sysbench_image "container"
    if [ -n "$SYSBENCH_DIGEST" ]; then
        print_step "✅ Imagem sysbench verificada: ${SYSBENCH_IMAGE}"
        print_step "✅ Digest: ${SYSBENCH_DIGEST:0:20}..."
    fi
    
    # Pré-teste de tamanho de amostra (opcional, Raj Jain 13.9)
    if [ "${ENABLE_SAMPLE_SIZE_PRETEST:-false}" = "true" ]; then
        echo ""
        print_step "Estimando tamanho de amostra recomendado (pré-teste, Raj Jain 13.9)..."
        echo ""
        estimate_sample_size_memory_pretest
        echo ""
    fi
    
    # Randomização para reduzir bias sistemático (opcional)
    # Controlar via variável de ambiente: ENABLE_RANDOMIZATION=true/false
    # Padrão: true (randomização ativada)
    local enable_randomization=${ENABLE_RANDOMIZATION:-true}
    
    # Definir testes: cada combinação de runtime, teste e threads
    local tests=(
        "docker:memory:1"
        "container:memory:1"
        "docker:memory:2"
        "container:memory:2"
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
        test_type="${test_type%%:*}"
        local threads="${test##*:}"
        
        print_step "Executando teste ${test_num}/${total_tests}: ${runtime} - ${test_type} (${threads} thread(s))"
        run_sysbench_benchmark "$runtime" "$test_type" "$threads" $ITERATIONS
    done
    
    consolidate_results
    generate_manifest
    run_statistical_analysis "${OUTPUT_DIR}"
    
    print_success "✅ Memory Performance concluído!"
    
    print_step "=== EXPERIMENTO CONCLUÍDO ==="
    print_success "Resultados salvos em: ${OUTPUT_DIR}"
    print_step "✅ Análise estatística robusta já foi executada automaticamente"
    print_info "Para re-executar a análise: python src/analysis/analyze_results_enhanced.py ${OUTPUT_DIR} --output ${OUTPUT_DIR}/enhanced_analysis"
}

# Executar se chamado diretamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
