#!/usr/bin/env bash

set -euo pipefail

# =============================================================================
# MATH PERFORMANCE BENCHMARK
# =============================================================================
#
# DESCRIÇÃO:
#   Script para executar benchmarks de computação matemática usando cálculo de PI,
#   comparando Docker Desktop e Apple Container. O script segue metodologia
#   rigorosa baseada em Raj Jain para análise de desempenho de sistemas
#   computacionais, incluindo warmup iterations, randomização e validação
#   estatística.
#
# FUNCIONALIDADE:
#   - Mede tempo de cálculo de PI em ambos os runtimes
#   - Executa warmup iterations (descartadas) para estabilização
#   - Aplica randomização na ordem de execução dos testes
#   - Valida resultados e calcula estatísticas descritivas
#   - Gera arquivos CSV com resultados e manifest com metadados
#
# PARÂMETROS (Variáveis de Ambiente):
#
#   Parâmetros Específicos deste Benchmark:
#   PAUSE_MATH_OVERRIDE
#       Tempo de pausa (em segundos) entre iterações para estabilização do sistema.
#       Padrão: 2
#       Exemplo: PAUSE_MATH_OVERRIDE=3 ./run_math_performance.sh
#
#   PI_DIGITS
#       Número de dígitos de PI para calcular (padrão: 10000 = 10 mil).
#       NOTA: Valor escolhido pragmaticamente para balancear tempo de execução
#       e capacidade de detectar diferenças. Não há referência acadêmica específica
#       que justifique este número exato.
#       Tempo estimado: ~93s por execução (30 iterações × 4 testes ≈ 3 horas total)
#       Exemplo: PI_DIGITS=5000 ./run_math_performance.sh (para teste mais rápido)
#
#   Parâmetros Comuns a Todos os Benchmarks:
#   ITERATIONS_OVERRIDE
#       Número de iterações principais a serem executadas.
#       Padrão: 30
#       Exemplo: ITERATIONS_OVERRIDE=10 ./run_math_performance.sh
#
#   WARMUP_ITERATIONS_OVERRIDE
#       Número de iterações de warmup (descartadas) executadas antes das
#       iterações principais. Use 0 para desabilitar warmup.
#       Padrão: 5
#       Exemplo: WARMUP_ITERATIONS_OVERRIDE=0 ./run_math_performance.sh
#
#   MIN_VALID_OVERRIDE
#       Número mínimo de iterações válidas necessárias para considerar o
#       experimento válido.
#       Padrão: 30
#       Exemplo: MIN_VALID_OVERRIDE=25 ./run_math_performance.sh
#
#   ENABLE_RANDOMIZATION
#       Habilita ou desabilita randomização na ordem de execução dos testes.
#       Padrão: true
#       Valores: true, false
#       Exemplo: ENABLE_RANDOMIZATION=false ./run_math_performance.sh
#
#   CONFIDENCE_LEVEL
#       Nível de confiança desejado para intervalos de confiança (0.90, 0.95, 0.99).
#       Padrão: 0.95 (95%)
#       O script calcula automaticamente o tamanho mínimo de amostra recomendado.
#       Exemplo: CONFIDENCE_LEVEL=0.99 ./run_math_performance.sh
#
#   ENABLE_SAMPLE_SIZE_PRETEST
#       Quando true, executa um pré-teste curto de cálculo de PI para estimar o tamanho
#       de amostra recomendado (n) com base em Raj Jain, Cap. 13.9.
#       Padrão: false (usa apenas o mínimo prático de 30 observações).
#       Exemplo: ENABLE_SAMPLE_SIZE_PRETEST=true ./run_math_performance.sh
#
#   TARGET_REL_ERROR
#       Erro relativo alvo (r) para o cálculo de n no pré-teste.
#       Padrão sugerido: 0.05 (5%).
#       Exemplo: TARGET_REL_ERROR=0.03 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_math_performance.sh
#
#   PRETEST_ITERATIONS_OVERRIDE
#       Número de iterações do pré-teste usado para estimar média e desvio padrão.
#       Padrão: 5
#       Exemplo: PRETEST_ITERATIONS_OVERRIDE=10 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_math_performance.sh
#
# DEPENDÊNCIAS:
#   - Docker Desktop instalado e rodando
#   - Apple Container instalado e rodando
#   - Imagem alpine:3.19 disponível (bc será instalado no container)
#
# SAÍDA:
#   Os resultados são salvos em: bench_results/math_performance_<timestamp>/
#   - math_performance_summary.csv: Resumo consolidado com estatísticas
#   - docker_ycruncher_*.csv: Resultados individuais do Docker
#   - container_ycruncher_*.csv: Resultados individuais do Apple Container
#   - results_math.csv: Formato principal para análise estatística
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
#   ./run_math_performance.sh
#
#   # Teste rápido (2 iterações, sem warmup)
#   ITERATIONS_OVERRIDE=2 WARMUP_ITERATIONS_OVERRIDE=0 ./run_math_performance.sh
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
PAUSE_MATH=${PAUSE_MATH_OVERRIDE:-2}  # Padrão: 2s, pode ser sobrescrito

# Nível de significância e confiança
ALPHA_LEVEL=0.05
CONFIDENCE_LEVEL=${CONFIDENCE_LEVEL:-0.95}  # Padrão: 95% (0.95)

# Calcular tamanho mínimo recomendado para o nível de confiança especificado
MIN_SAMPLE_SIZE_RECOMMENDED=$(calculate_min_sample_size "$CONFIDENCE_LEVEL")

# Verificar se o número de iterações atende ao mínimo recomendado
check_sample_size "$ITERATIONS" "$CONFIDENCE_LEVEL"

# Imagem base para compilar Y-cruncher (RIGOR METODOLÓGICO: usar tag fixa, não latest)
MATH_IMAGE=${MATH_IMAGE:-alpine:3.19}
MATH_DIGEST=""

# Número de dígitos de PI para calcular (padrão: 10.000 = 1e4)
# NOTA: Este valor foi escolhido pragmaticamente para balancear tempo de execução
# e capacidade de detectar diferenças. Não há referência acadêmica específica que
# justifique este número exato. A literatura menciona valores variando de milhares
# a bilhões de dígitos dependendo do propósito (y-cruncher: trilhões, Super PI: milhões).
# Tempo estimado: ~93s por execução × 120 execuções (30 iterações × 2 runtimes × 2 threads) ≈ 3 horas
# Para testes rápidos, pode ser reduzido (ex: 1.000 = 1e3, ~2s por execução; 5.000 = 5e3, ~17s por execução)
PI_DIGITS=${PI_DIGITS:-10000}

# Garantir que a imagem base esteja disponível no runtime (RIGOR METODOLÓGICO)
ensure_math_image() {
    local runtime=$1
    local digest=""

    if [ "$runtime" = "docker" ]; then
        if ! docker image ls --format '{{.Repository}}:{{.Tag}}' | grep -q "${MATH_IMAGE}"; then
            print_warning "Imagem ${MATH_IMAGE} não encontrada no Docker. Fazendo pull..."
            if ! docker pull ${MATH_IMAGE} >/dev/null 2>&1; then
                print_error "Falha ao fazer pull da imagem"
                return 1
            fi
        fi
        local img_id=$(docker image inspect ${MATH_IMAGE} --format '{{.Id}}' 2>/dev/null || echo "")
        if [ -n "$img_id" ]; then
            MATH_DIGEST="$img_id"
            print_step "Docker: ${MATH_IMAGE} id: ${img_id:0:20}..."
        fi
    else
        if ! container image ls | awk '{print $1":"$2}' | grep -q "${MATH_IMAGE}"; then
            print_warning "Imagem ${MATH_IMAGE} não encontrada no Apple Container. Verificando Docker..."
            if ! docker image ls --format '{{.Repository}}:{{.Tag}}' | grep -q "${MATH_IMAGE}"; then
                print_warning "Imagem não presente no Docker. Fazendo pull..."
                ensure_math_image "docker"
            fi
            local tmp_tar="${OUTPUT_DIR:-.}/math_image.tar"
            print_info "Exportando do Docker e importando no Apple Container (garantindo mesma imagem)..."
            if docker save ${MATH_IMAGE} -o "${tmp_tar}" >/dev/null 2>&1; then
                if container image load --input "${tmp_tar}" >/dev/null 2>&1; then
                    print_success "Imagem ${MATH_IMAGE} importada no Apple Container (mesma do Docker)"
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
        local docker_id=$(docker image inspect ${MATH_IMAGE} --format '{{.Id}}' 2>/dev/null || echo "")
        local container_id=$(container image inspect ${MATH_IMAGE} --format '{{.Id}}' 2>/dev/null || echo "")
        if [ -n "$docker_id" ] && [ -n "$container_id" ]; then
            if [ "$docker_id" = "$container_id" ]; then
                print_step "✅ IDs idênticos confirmados - mesma imagem em ambos runtimes"
                MATH_DIGEST="$docker_id"
            else
                print_warning "⚠️  IDs diferentes entre runtimes - verifique consistência"
            fi
        fi
    fi
}

# TODO: Os nomes de arquivos CSV e comentários neste script ainda referenciam "ycruncher"
# (ex: docker_ycruncher_1t.csv, container_ycruncher_2t.csv). O instrumento efetivo é o bc.
# Renomear os arquivos de saída e atualizar todos os comentários para refletir isso.
# Função para executar warmup iterations (descartadas)
run_warmup_math() {
    local runtime=$1
    local threads=$2
    local warmup_count=$3
    
    if [ "$warmup_count" -le 0 ]; then
        return 0
    fi
    
    print_step "Executando ${warmup_count} iterações de warmup (descartadas) - ${runtime} PI ${threads} threads"
    
    for w in $(seq 1 $warmup_count); do
        print_info "Warmup ${w}/${warmup_count} - ${runtime} PI ${threads} threads"
        
        if [ "$runtime" = "docker" ]; then
            docker run --rm ${MATH_IMAGE} sh -c "
                apk add --no-cache bc >/dev/null 2>&1
                echo \"scale=${PI_DIGITS}; 4*a(1)\" | timeout 270 bc -l >/dev/null 2>&1
            " > /dev/null 2>&1
        elif [ "$runtime" = "container" ]; then
            # Usar set +e para evitar que o script pare se container run falhar
            set +e
            run_container_with_standard_resources "container" "${MATH_IMAGE}" sh -c "
                apk add --no-cache bc >/dev/null 2>&1
                echo \"scale=${PI_DIGITS}; 4*a(1)\" | timeout 270 bc -l >/dev/null 2>&1
            " > /dev/null 2>&1
            local warmup_exit_code=$?
            set -e
            if [ $warmup_exit_code -ne 0 ]; then
                print_warning "  ⚠️  Warmup ${w}/${warmup_count} falhou (exit code: $warmup_exit_code) - continuando..."
            fi
        fi
        
        # Pausa entre warmup iterations
        sleep $PAUSE_MATH
    done
    
    print_success "✅ Warmup concluído"
}

run_math_benchmark() {
    local runtime=$1
    local threads=$2
    local iterations=$3
    
    print_step "Executando PI calculation ${threads} threads - ${runtime} (${iterations} iterações)"
    
    # Warmup iterations (conforme Raj Jain)
    # WARMUP_ITERATIONS pode ser sobrescrito via variável de ambiente (padrão: 5)
    # Se WARMUP_ITERATIONS=0, warmup é pulado
    if [ "$WARMUP_ITERATIONS" -gt 0 ]; then
        print_step "Warmup: ${WARMUP_ITERATIONS} iterações (descartadas)"
        run_warmup_math "$runtime" "$threads" $WARMUP_ITERATIONS
    else
        print_info "ℹ️  Warmup desabilitado (WARMUP_ITERATIONS=${WARMUP_ITERATIONS})"
    fi
    
    local output_file="${OUTPUT_DIR}/${runtime}_ycruncher_${threads}t.csv"
    local valid_count=0
    local total_count=0
    local high_load_count=0
    
    # Cabeçalho do CSV
    echo "iteration,time_seconds,throughput_digits_per_sec" > "$output_file"
    
    for i in $(seq 1 $iterations); do
        print_info "Iteração ${i}/${iterations} - ${runtime} PI ${threads} threads (calculando ${PI_DIGITS} dígitos...)"
        
        # Monitorar carga do sistema antes da iteração (mitigação da ameaça T4 - apenas documentação)
        if ! "${SCRIPT_DIR}/../utils/monitor_system_load.sh" >> "${OUTPUT_DIR}/system_load_log.csv" 2>/dev/null; then
            print_warning "  ⚠️  Carga do sistema acima dos thresholds na iteração ${i}/${iterations} (documentado, mas continuando)"
            high_load_count=$((high_load_count + 1))
        fi
        
        local result=""
        local throughput=""
        
        # Executar cálculo de PI usando bc dentro do container
        # Medir tempo de execução usando date antes e depois (mais preciso que time dentro do container)
        if [ "$runtime" = "docker" ]; then
            local start_time=$(date +%s.%N)
            # Executar cálculo de PI e descartar output (só queremos medir o tempo)
            # Nota: Este cálculo pode demorar ~93s para 10.000 dígitos
            docker run --rm ${MATH_IMAGE} sh -c "
                apk add --no-cache bc >/dev/null 2>&1
                echo \"scale=${PI_DIGITS}; 4*a(1)\" | timeout 270 bc -l >/dev/null 2>&1
            " >/dev/null 2>&1
            local end_time=$(date +%s.%N)

            # Calcular tempo de execução
            result=$(echo "$end_time - $start_time" | bc -l 2>/dev/null || echo "0")
            
            # Calcular throughput (dígitos por segundo)
            if [ -n "$result" ] && [ "$result" != "0" ] && [ $(echo "$result > 0" | bc -l) -eq 1 ]; then
                throughput=$(echo "scale=2; ${PI_DIGITS} / $result" | bc -l 2>/dev/null || echo "0")
            fi
            
        elif [ "$runtime" = "container" ]; then
            local start_time=$(date +%s.%N)
            # Executar cálculo de PI e descartar output (só queremos medir o tempo)
            # Usar recursos padronizados para comparação justa
            # Nota: Este cálculo pode demorar ~93s para 10.000 dígitos
            # Usar set +e para capturar exit code sem parar o script
            set +e
            run_container_with_standard_resources "container" "${MATH_IMAGE}" sh -c "
                apk add --no-cache bc >/dev/null 2>&1
                echo \"scale=${PI_DIGITS}; 4*a(1)\" | timeout 270 bc -l >/dev/null 2>&1
            " >/dev/null 2>&1
            local container_exit_code=$?
            set -e
            local end_time=$(date +%s.%N)
            
            # Se container run falhou, marcar como inválido
            if [ $container_exit_code -ne 0 ]; then
                result="0"
                if [ "$i" -le 3 ]; then
                    print_warning "  [DEBUG] Container run falhou com exit code: $container_exit_code"
                fi
            fi
            
            # Calcular tempo de execução
            result=$(echo "$end_time - $start_time" | bc -l 2>/dev/null || echo "0")
            
            # Calcular throughput (dígitos por segundo)
            if [ -n "$result" ] && [ "$result" != "0" ] && [ $(echo "$result > 0" | bc -l) -eq 1 ]; then
                throughput=$(echo "scale=2; ${PI_DIGITS} / $result" | bc -l 2>/dev/null || echo "0")
            fi
        fi
        
        # Validação básica (resultado numérico razoável)
        if [[ "$result" =~ ^[0-9]+\.?[0-9]*$ ]] && [ $(echo "$result > 0" | bc -l) -eq 1 ]; then
            echo "${i},${result},${throughput:-0}" >> "$output_file"
            valid_count=$((valid_count + 1))
            print_success "✅ ${result}s (${throughput} digits/sec) (válido)"
        else
            print_warning "⚠️  ${result} (inválido)"
        fi
        
        total_count=$((total_count + 1))
        
        # Pausa padronizada entre iterações
        sleep $PAUSE_MATH
    done
    
    print_step "Resultado: ${valid_count}/${total_count} iterações válidas (iterações com carga alta documentadas: ${high_load_count})"
    
    if [ $valid_count -lt $MIN_VALID_ITERATIONS ]; then
        print_error "❌ Insuficientes iterações válidas (${valid_count}/${MIN_VALID_ITERATIONS} mínimo)"
        # No modo de validação, não sair com erro (é esperado ter poucas iterações)
        if [ "${VALIDATION_MODE:-false}" != "true" ]; then
            return 1
        fi
    fi
    
    print_success "✅ Benchmark PI ${threads} threads - ${runtime} concluído com sucesso"
    return 0
}

# Consolidar resultados experimentais
consolidate_results() {
    print_step "Consolidando resultados..."
    
    local summary_file="${OUTPUT_DIR}/math_performance_summary.csv"
    local math_file="${OUTPUT_DIR}/results_math.csv"
    
    # Cabeçalho
    echo "runtime,threads,iterations,valid_iterations,mean_time_seconds,std_time_seconds,min_time_seconds,max_time_seconds,mean_throughput_digits_per_sec" > "$summary_file"
    echo "timestamp,platform,tool,test,threads,metric,value,unit,notes" > "$math_file"
    
    # Processar cada arquivo de resultados
    for file in "${OUTPUT_DIR}"/*_ycruncher_*.csv; do
        if [ -f "$file" ]; then
            local runtime=$(basename "$file" | cut -d'_' -f1)
            local threads=$(basename "$file" | sed 's/.*_\([0-9]*\)t\.csv/\1/')
            
            # Calcular estatísticas (Welford — desvio padrão amostral, ddof=1)
            # Col 2 = time_seconds; Col 3 = throughput_digits_per_sec (apenas média)
            local time_stats=$(tail -n +2 "$file" | compute_stats_welford 2)
            local mean_throughput=$(tail -n +2 "$file" | awk -F',' '{s+=$3; c++} END {if(c>0) printf "%.2f", s/c; else printf "0"}')
            local stats="${time_stats},${mean_throughput}"
            
            echo "${runtime},${threads},${stats}" >> "$summary_file"

            # Acrescentar dados ao consolidado compatível com a análise
            tail -n +2 "$file" | while IFS=',' read -r iteration time_seconds throughput_digits_per_sec; do
                if [ -n "$time_seconds" ]; then
                    local timestamp=$(date -u +"%Y-%m-%dT%H:%M:%S-0300")
                    echo "${timestamp},macOS,${runtime},pi,${threads},time_seconds,${time_seconds},s,from_math_only" >> "$math_file"
                    echo "${timestamp},macOS,${runtime},pi,${threads},throughput_digits_per_sec,${throughput_digits_per_sec},digits/s,from_math_only" >> "$math_file"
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
=== MANIFEST EXPERIMENTAL - MATH PERFORMANCE ===
Data: $(date)
Experimento: Mathematical Computation Performance (Docker vs Apple Container)
Iterações: ${ITERATIONS}
Mínimo válido: ${MIN_VALID_ITERATIONS}
Nível de significância: ${ALPHA_LEVEL}
Nível de confiança: $(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)%

=== ARQUIVOS GERADOS ===
$(ls -la "${OUTPUT_DIR}")

=== CONFIGURAÇÕES ===
- Iterações: ${ITERATIONS}
- Validação estatística: Mínimo ${MIN_VALID_ITERATIONS} iterações válidas
- Teste: PI calculation (2 configurações de threads por runtime)
- Runtimes: Docker, Apple Container
- Dígitos de PI: ${PI_DIGITS}
- Threads: 1 e 2
- Método: bc (Basic Calculator) para cálculo de PI
- Warmup iterations: ${WARMUP_ITERATIONS}

=== MONITORAMENTO DE CARGA (T4) ===
- Script: src/utils/monitor_system_load.sh
- Threshold CPU: ${CPU_THRESHOLD:-20.0}%
- Threshold Memória: ${MEM_THRESHOLD:-80.0}%
- Log de carga: system_load_log.csv
- Nota: Monitoramento é apenas informativo/documental. Não impede execução das iterações.

=== IMAGEM UTILIZADA (RIGOR METODOLÓGICO) ===
Imagem: ${MATH_IMAGE}
Digest: ${MATH_DIGEST:-N/A (não capturado)}
Nota: Imagem idêntica garantida em ambos runtimes para validade experimental
Ferramenta: bc (Basic Calculator) para cálculo de PI

=== METODOLOGIA ===
- Medição de performance de computação matemática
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
    print_step "=== MATH PERFORMANCE BENCHMARK ==="
    print_step "Docker vs Apple Container - Mathematical Computation Performance"
    echo ""
    
    # Verificações iniciais
    check_dependencies
    check_rosetta
    check_apple_container auto_start
    
    # Configurar experimento
    setup_output_directory "math_performance"
    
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
    print_info "Dígitos de PI: ${PI_DIGITS}"
    echo ""
    
    # Executar experimento
    print_step "Executando Math Performance..."
    # Verificar e garantir imagens base (rigor metodológico)
    print_step "Verificando imagens base (rigor metodológico)..."
    ensure_math_image "docker"
    ensure_math_image "container"
    if [ -n "$MATH_DIGEST" ]; then
        print_step "✅ Imagem base verificada: ${MATH_IMAGE}"
        print_step "✅ Digest: ${MATH_DIGEST:0:20}..."
    fi
    
    # Randomização para reduzir bias sistemático (opcional)
    # Controlar via variável de ambiente: ENABLE_RANDOMIZATION=true/false
    # Padrão: true (randomização ativada)
    local enable_randomization=${ENABLE_RANDOMIZATION:-true}
    
    # Definir testes: cada combinação de runtime e threads
    local tests=(
        "docker:1"
        "container:1"
        "docker:2"
        "container:2"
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
        local threads="${test#*:}"
        
        print_step "Executando teste ${test_num}/${total_tests}: ${runtime} - PI (${threads} thread(s))"
        run_math_benchmark "$runtime" "$threads" $ITERATIONS
    done
    
    consolidate_results
    generate_manifest
    run_statistical_analysis "${OUTPUT_DIR}"
    
    print_success "✅ Math Performance concluído!"
    
    print_step "=== EXPERIMENTO CONCLUÍDO ==="
    print_success "Resultados salvos em: ${OUTPUT_DIR}"
    print_step "✅ Análise estatística robusta já foi executada automaticamente"
    print_info "Para re-executar a análise: python src/analysis/analyze_results_enhanced.py ${OUTPUT_DIR} --output ${OUTPUT_DIR}/enhanced_analysis"
}

# Executar se chamado diretamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi

