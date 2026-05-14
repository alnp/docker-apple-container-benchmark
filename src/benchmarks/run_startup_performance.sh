#!/usr/bin/env bash

set -euo pipefail

# =============================================================================
# STARTUP PERFORMANCE BENCHMARK
# =============================================================================
#
# DESCRIÇÃO:
#   Script para executar benchmarks de tempo de inicialização (startup) de
#   containers, comparando Docker Desktop e Apple Container. O script segue
#   metodologia rigorosa baseada em Raj Jain para análise de desempenho de
#   sistemas computacionais, incluindo warmup iterations, randomização e
#   validação estatística.
#
# FUNCIONALIDADE:
#   - Mede o tempo de inicialização de containers em ambos os runtimes
#   - Executa warmup iterations (descartadas) para estabilização
#   - Aplica randomização na ordem de execução dos testes
#   - Valida resultados e calcula estatísticas descritivas
#   - Gera arquivos CSV com resultados e manifest com metadados
#
# PARÂMETROS (Variáveis de Ambiente):
#
#   Parâmetros Específicos deste Benchmark:
#   PAUSE_STARTUP_OVERRIDE
#       Tempo de pausa (em segundos) entre iterações para estabilização do sistema.
#       Padrão: 2
#       Exemplo: PAUSE_STARTUP_OVERRIDE=3 ./run_startup_performance.sh
#
#   Parâmetros Comuns a Todos os Benchmarks:
#   ITERATIONS_OVERRIDE
#       Número de iterações principais a serem executadas.
#       Padrão: 30
#       Exemplo: ITERATIONS_OVERRIDE=10 ./run_startup_performance.sh
#
#   WARMUP_ITERATIONS_OVERRIDE
#       Número de iterações de warmup (descartadas) executadas antes das
#       iterações principais. Use 0 para desabilitar warmup.
#       Padrão: 5
#       Exemplo: WARMUP_ITERATIONS_OVERRIDE=0 ./run_startup_performance.sh
#
#   MIN_VALID_OVERRIDE
#       Número mínimo de iterações válidas necessárias para considerar o
#       experimento válido.
#       Padrão: 30
#       Exemplo: MIN_VALID_OVERRIDE=25 ./run_startup_performance.sh
#
#   ENABLE_RANDOMIZATION
#       Habilita ou desabilita randomização na ordem de execução dos testes.
#       Padrão: true
#       Valores: true, false
#       Exemplo: ENABLE_RANDOMIZATION=false ./run_startup_performance.sh
#
#   CONFIDENCE_LEVEL
#       Nível de confiança desejado para intervalos de confiança (0.90, 0.95, 0.99).
#       Padrão: 0.95 (95%)
#       O script calcula automaticamente o tamanho mínimo de amostra recomendado.
#       Exemplo: CONFIDENCE_LEVEL=0.99 ./run_startup_performance.sh
#
#   ENABLE_SAMPLE_SIZE_PRETEST
#       Quando true, executa um pré-teste curto de startup para estimar o tamanho
#       de amostra recomendado (n) com base em Raj Jain, Cap. 13.9.
#       Padrão: false (usa apenas o mínimo prático de 30 observações).
#       Exemplo: ENABLE_SAMPLE_SIZE_PRETEST=true ./run_startup_performance.sh
#
#   TARGET_REL_ERROR
#       Erro relativo alvo (r) para o cálculo de n no pré-teste.
#       Padrão sugerido: 0.05 (5%).
#       Exemplo: TARGET_REL_ERROR=0.03 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_startup_performance.sh
#
#   PRETEST_ITERATIONS_OVERRIDE
#       Número de iterações do pré-teste usado para estimar média e desvio padrão.
#       Padrão: 5
#       Exemplo: PRETEST_ITERATIONS_OVERRIDE=10 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_startup_performance.sh
#
# DEPENDÊNCIAS:
#   - Docker Desktop instalado e rodando
#   - Apple Container instalado e rodando
#   - Imagem alpine:3.19 disponível em ambos os runtimes
#
# SAÍDA:
#   Os resultados são salvos em: bench_results/startup_performance_<timestamp>/
#   - startup_performance_summary.csv: Resumo consolidado com estatísticas
#   - docker_startup_warm_results.csv: Resultados individuais do Docker
#   - container_startup_warm_results.csv: Resultados individuais do Apple Container
#   - results_main.csv: Formato principal para análise estatística
#   - manifest.txt: Metadados do experimento (configurações, metodologia)
#
# METODOLOGIA:
#   - Warmup Phase: 5 iterações iniciais descartadas (configurável)
#   - Execution Phase: 30 iterações principais (configurável)
#   - Randomização: Fisher-Yates shuffle para ordem de execução
#   - Validação: Verifica se valores estão em faixa esperada (100ms - 30s)
#   - Estatísticas: Média, desvio padrão, mínimo, máximo
#
# EXEMPLOS DE USO:
#   # Execução padrão (30 iterações, 5 warmup)
#   ./run_startup_performance.sh
#
#   # Teste rápido (2 iterações, sem warmup)
#   ITERATIONS_OVERRIDE=2 WARMUP_ITERATIONS_OVERRIDE=0 ./run_startup_performance.sh
#
#   # Execução sem randomização
#   ENABLE_RANDOMIZATION=false ./run_startup_performance.sh
#
#   # Execução com 10 iterações de warmup
#   WARMUP_ITERATIONS_OVERRIDE=10 ./run_startup_performance.sh
#
#   # Execução com pausa customizada (3 segundos entre iterações)
#   PAUSE_STARTUP_OVERRIDE=3 ./run_startup_performance.sh
#
# AUTOR:
#   Projeto de Mestrado - Comparação de Performance: Docker vs Apple Container
#
# VERSÃO:
#   1.0
#
# DATA:
#   2025-11-28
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
# Validação de parâmetros usando funções de validação (Fase 3)
ITERATIONS=$(validate_positive_integer "${ITERATIONS_OVERRIDE:-}" 30 "ITERATIONS_OVERRIDE")
MIN_VALID_ITERATIONS=$(validate_positive_integer "${MIN_VALID_OVERRIDE:-}" 30 "MIN_VALID_OVERRIDE")
# WARMUP_ITERATIONS pode ser 0 (para desabilitar), então validar manualmente
if [ -n "${WARMUP_ITERATIONS_OVERRIDE:-}" ]; then
    if [[ "${WARMUP_ITERATIONS_OVERRIDE}" =~ ^[0-9]+$ ]] && [ "${WARMUP_ITERATIONS_OVERRIDE}" -ge 0 ]; then
        WARMUP_ITERATIONS="${WARMUP_ITERATIONS_OVERRIDE}"
    else
        print_warning "⚠️  Valor inválido para WARMUP_ITERATIONS_OVERRIDE: '${WARMUP_ITERATIONS_OVERRIDE}'. Usando padrão: 5"
        WARMUP_ITERATIONS=5
    fi
else
    WARMUP_ITERATIONS=5
fi
PAUSE_STARTUP=$(validate_positive_integer "${PAUSE_STARTUP_OVERRIDE:-}" 2 "PAUSE_STARTUP_OVERRIDE")

# Nível de significância e confiança
ALPHA_LEVEL=0.05
CONFIDENCE_LEVEL=$(validate_float_in_range "${CONFIDENCE_LEVEL:-}" 0.95 0.01 0.99 "CONFIDENCE_LEVEL")

# Calcular tamanho mínimo recomendado para o nível de confiança especificado
MIN_SAMPLE_SIZE_RECOMMENDED=$(calculate_min_sample_size "$CONFIDENCE_LEVEL")

# Verificar se o número de iterações atende ao mínimo recomendado
check_sample_size "$ITERATIONS" "$CONFIDENCE_LEVEL"

# Estimar tamanho de amostra recomendado via pré-teste (Raj Jain 13.9)
estimate_sample_size_startup_pretest() {
    local pretest_iterations=${PRETEST_ITERATIONS_OVERRIDE:-5}
    local rel_error=${TARGET_REL_ERROR:-0.05}
    local runtime="docker"
    local scenario="startup_warm"

    print_info "Pré-teste de tamanho de amostra (Raj Jain 13.9):"
    print_info "  Runtime: ${runtime}, Cenário: ${scenario}"
    print_info "  Iterações de pré-teste: ${pretest_iterations}"
    local rel_error_pct
    rel_error_pct=$(echo "$rel_error * 100" | bc -l | cut -d'.' -f1)
    print_info "  Erro relativo alvo: ${rel_error_pct}%"

    local tmp_file
    tmp_file=$(mktemp 2>/dev/null || echo "/tmp/startup_pretest_$$.tmp")

    for i in $(seq 1 $pretest_iterations); do
        print_info "  Pré-teste ${i}/${pretest_iterations}..."

        local start_time end_time duration_seconds duration_ms
        start_time=$(date +%s.%N)

        # Executar um container simples (mesma operação do cenário startup_warm)
        docker run --rm alpine:3.19 echo "test" > /dev/null 2>&1

        end_time=$(date +%s.%N)
        duration_seconds=$(echo "$end_time - $start_time" | bc -l)
        duration_ms=$(echo "$duration_seconds * 1000" | bc -l | cut -d'.' -f1)

        # Validação básica (tempo razoável entre 100ms e 30s)
        if [ "$duration_ms" -ge 100 ] && [ "$duration_ms" -le 30000 ] 2>/dev/null; then
            echo "$duration_ms" >> "$tmp_file"
            print_success "  ✓ ${duration_ms}ms (válido para pré-teste)"
        else
            print_warning "  ⚠️  ${duration_ms}ms (inválido para pré-teste - fora do range esperado)"
        fi

        sleep "$PAUSE_STARTUP"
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

    print_info "  Média (pré-teste): ${mean}ms"
    print_info "  Desvio padrão (pré-teste): ${std}ms"
    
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
    print_info "    E = r × X̄ = ${rel_error} × ${mean} = ${E} ms"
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

# -----------------------------------------------------------------------------
# run_warmup_iterations
# -----------------------------------------------------------------------------
# Executa iterações de warmup (descartadas) para estabilização do sistema.
#
# Parâmetros:
#   $1 - Runtime a usar ("docker" ou "container")
#   $2 - Tipo de teste (ex: "startup_warm")
#   $3 - Número de iterações de warmup
#
# Retorna:
#   0 se executado com sucesso
#   1 se houver erro
#
# Nota: As iterações de warmup são descartadas e não contam para os resultados.
#       Isso ajuda a estabilizar o sistema antes das medições reais.
# -----------------------------------------------------------------------------
run_warmup_iterations() {
    local runtime=$1
    local test_type=$2
    local warmup_count=$3
    
    if [ "$warmup_count" -le 0 ]; then
        return 0
    fi
    
    print_info "  Executando ${warmup_count} iterações de warmup (descartadas)..."
    
    for w in $(seq 1 $warmup_count); do
        if [ "$runtime" = "docker" ]; then
            if [ "$test_type" = "startup_warm" ]; then
                docker run --rm alpine:3.19 echo "test" > /dev/null 2>&1
            fi
        elif [ "$runtime" = "container" ]; then
            if [ "$test_type" = "startup_warm" ]; then
                run_container_with_standard_resources "container" "alpine:3.19" "echo" "test" > /dev/null 2>&1
            fi
        fi
        
        # Pausa entre warmup iterations
        sleep $PAUSE_STARTUP
    done
    
    print_success "  ✓ Warmup concluído"
}

# -----------------------------------------------------------------------------
# run_benchmark
# -----------------------------------------------------------------------------
# Executa o benchmark principal de startup para um runtime específico.
#
# Parâmetros:
#   $1 - Runtime a usar ("docker" ou "container")
#   $2 - Tipo de teste (ex: "startup_warm")
#   $3 - Número de iterações principais
#
# Retorna:
#   0 se executado com sucesso
#   1 se houver erro
#
# Gera:
#   - Arquivo CSV com resultados: <runtime>_<test_type>_results.csv
#   - Estatísticas básicas (média, desvio padrão, min, max)
#
# Nota: Valida resultados automaticamente (tempo entre 100ms e 30s).
#       Apenas iterações válidas são contabilizadas.
# -----------------------------------------------------------------------------
run_benchmark() {
    local runtime=$1
    local test_type=$2
    local iterations=$3
    
    print_info "  Runtime: ${runtime}"
    print_info "  Cenário: ${test_type}"
    print_info "  Iterações: ${iterations}"
    echo ""
    
    # Warmup iterations (conforme Raj Jain)
    # WARMUP_ITERATIONS pode ser sobrescrito via variável de ambiente (padrão: 5)
    # Se WARMUP_ITERATIONS=0, warmup é pulado
    if [ "$WARMUP_ITERATIONS" -gt 0 ]; then
        run_warmup_iterations "$runtime" "$test_type" $WARMUP_ITERATIONS
        echo ""
    else
        print_info "  ℹ Warmup desabilitado (WARMUP_ITERATIONS=${WARMUP_ITERATIONS})"
        echo ""
    fi
    
    local output_file="${OUTPUT_DIR}/${runtime}_${test_type}_results.csv"
    local valid_count=0
    local total_count=0
    local high_load_count=0
    
    # Cabeçalho do CSV
    echo "iteration,time_ms" > "$output_file"
    
    print_info "  Executando iterações principais..."
    for i in $(seq 1 $iterations); do
        # Monitorar carga do sistema antes da iteração (mitigação da ameaça T4 - apenas documentação)
        if ! "${SCRIPT_DIR}/../utils/monitor_system_load.sh" >> "${OUTPUT_DIR}/system_load_log.csv" 2>/dev/null; then
            print_warning "  ⚠️  Carga do sistema acima dos thresholds na iteração ${i}/${iterations} (documentado, mas continuando)"
            high_load_count=$((high_load_count + 1))
        fi
        
        local start_time=$(date +%s.%N)
        
        if [ "$runtime" = "docker" ]; then
            if [ "$test_type" = "startup_warm" ]; then
                docker run --rm alpine:3.19 echo "test" > /dev/null 2>&1
            fi
        elif [ "$runtime" = "container" ]; then
            if [ "$test_type" = "startup_warm" ]; then
                run_container_with_standard_resources "container" "alpine:3.19" "echo" "test" > /dev/null 2>&1
            fi
        fi
        
        local end_time=$(date +%s.%N)
        # Calcular duração em segundos e converter para milissegundos
        local duration_seconds=$(echo "$end_time - $start_time" | bc -l)
        local duration=$(echo "$duration_seconds * 1000" | bc -l | cut -d'.' -f1)
        
        # Validação básica (tempo razoável entre 100ms e 30s)
        if [ "$duration" -ge 100 ] && [ "$duration" -le 30000 ] 2>/dev/null; then
            echo "${i},${duration}" >> "$output_file"
            valid_count=$((valid_count + 1))
            # Mostrar progresso a cada 5 iterações ou nas últimas 3
            if [ $((i % 5)) -eq 0 ] || [ $i -gt $((iterations - 3)) ]; then
                print_info "    [${i}/${iterations}] ${duration}ms ✓"
            fi
        else
            print_warning "    [${i}/${iterations}] ${duration}ms ✗ (inválido - fora do range esperado)"
        fi
        
        total_count=$((total_count + 1))
        
        # Pausa entre iterações (padronizada conforme desenho experimental)
        sleep $PAUSE_STARTUP
    done
    
    echo ""
    print_info "  Resultado: ${valid_count}/${total_count} iterações válidas (iterações com carga alta documentadas: ${high_load_count})"
    
    if [ $valid_count -lt $MIN_VALID_ITERATIONS ]; then
        print_warning "  ⚠ Insuficientes iterações válidas (${valid_count}/${MIN_VALID_ITERATIONS} mínimo)"
        # No modo de validação, não sair com erro (é esperado ter poucas iterações)
        if [ "${VALIDATION_MODE:-false}" != "true" ]; then
            return 1
        fi
    fi
    
    print_success "  ✓ Benchmark concluído com sucesso"
    return 0
}

# Consolidar resultados
# -----------------------------------------------------------------------------
# consolidate_results
# -----------------------------------------------------------------------------
# Consolida resultados de todos os runtimes em um único arquivo CSV.
#
# Gera:
#   - startup_performance_summary.csv: Resumo consolidado com estatísticas
#
# Nota: Calcula estatísticas descritivas (média, desvio padrão, min, max)
#       para cada combinação de runtime e cenário.
# -----------------------------------------------------------------------------
consolidate_results() {
    local summary_file="${OUTPUT_DIR}/startup_performance_summary.csv"
    
    # Cabeçalho
    echo "runtime,test_type,iterations,valid_iterations,mean_ms,std_ms,min_ms,max_ms" > "$summary_file"
    
    # Processar cada arquivo de resultados
    for file in "${OUTPUT_DIR}"/*_startup_warm_results.csv; do
        if [ -f "$file" ]; then
            local runtime=$(basename "$file" | cut -d'_' -f1)
            local test_type="startup_warm"
            
            # Calcular estatísticas (Welford — desvio padrão amostral, ddof=1)
            local stats=$(tail -n +2 "$file" | compute_stats_welford 2 "%d,%d,%.2f,%.2f,%d,%d")
            
            echo "${runtime},${test_type},${stats}" >> "$summary_file"
        fi
    done

    # Gerar arquivo consolidado compatível com a análise aprimorada
    local main_file="${OUTPUT_DIR}/results_main.csv"
    echo "timestamp,platform,tool,scenario,metric,value,unit,notes" > "$main_file"
    for file in "${OUTPUT_DIR}"/*_startup_warm_results.csv; do
        if [ -f "$file" ]; then
            local tool=$(basename "$file" | cut -d'_' -f1)
            local scenario="startup_warm"
            # CSVs brutos estão em ms; results_main.csv consolida em segundos
            # (compatível com analyze_results_enhanced.py, que assume unit="seconds"
            # para startup). Cap 4 reporta valores em ms (escala mais legível).
            tail -n +2 "$file" | while IFS=',' read -r iteration time_ms; do
                if [ -n "$time_ms" ]; then
                    local timestamp=$(get_iso_timestamp)
                    local value_sec=$(echo "scale=6; $time_ms/1000" | bc -l)
                    echo "${timestamp},macOS,${tool},${scenario},startup_time,${value_sec},s,from_startup_only" >> "$main_file"
                fi
            done
        fi
    done
    
    print_success "  ✓ Resultados consolidados: $(basename "$summary_file")"
}

# Gerar manifest experimental
# -----------------------------------------------------------------------------
# generate_manifest
# -----------------------------------------------------------------------------
# Gera arquivo manifest.txt com metadados do experimento.
#
# Inclui:
#   - Informações do sistema (hardware, software)
#   - Configurações experimentais (iterações, warmup, confiança)
#   - Metodologia utilizada
#   - Lista de arquivos gerados
#
# Nota: O manifest é essencial para reprodutibilidade científica.
# -----------------------------------------------------------------------------
generate_manifest() {
    local manifest_file="${OUTPUT_DIR}/manifest.txt"
    
    cat > "$manifest_file" << EOF
=== MANIFEST EXPERIMENTAL - STARTUP PERFORMANCE ===
Data: $(date)
Experimento: Startup Performance (Docker vs Apple Container)
Iterações: ${ITERATIONS}
Mínimo válido: ${MIN_VALID_ITERATIONS}
Nível de confiança: $(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)%
Nível de significância: ${ALPHA_LEVEL}
Warmup iterations: ${WARMUP_ITERATIONS}
Pausa entre iterações: ${PAUSE_STARTUP}s

=== ARQUIVOS GERADOS ===
$(ls -la "${OUTPUT_DIR}")

=== CONFIGURAÇÕES ===
- Rigor metodológico: ${ITERATIONS} iterações
- Validação estatística: Mínimo ${MIN_VALID_ITERATIONS} iterações válidas
- Teste: startup_warm (container já em cache)
- Runtimes: Docker, Apple Container

=== MONITORAMENTO DE CARGA (T4) ===
- Script: src/utils/monitor_system_load.sh
- Threshold CPU: ${CPU_THRESHOLD:-20.0}%
- Threshold Memória: ${MEM_THRESHOLD:-80.0}%
- Log de carga: system_load_log.csv
- Nota: Monitoramento é apenas informativo/documental. Não impede execução das iterações.

=== METODOLOGIA ===
- Medição de tempo de startup de containers
- Validação de resultados (100ms - 30s)
- Análise estatística robusta
- Transparência total dos dados

=== PADRÕES METODOLÓGICOS ===
- Rigor metodológico adequado para mestrado
- Validação científica com correções múltiplas
- Transparência total dos dados e métodos
- Replicabilidade para outros pesquisadores
- Contribuição inovadora
EOF
    
    print_success "  ✓ Manifest experimental gerado: $(basename "$manifest_file")"
}

# Função run_statistical_analysis() removida - agora usa benchmark_utils.sh

# Função principal
main() {
    echo ""
    echo "╔════════════════════════════════════════════════════════════════════════╗"
    echo "║  🔬 STARTUP PERFORMANCE BENCHMARK                                      ║"
    echo "║  Docker vs Apple Container - Startup Times                             ║"
    echo "╚════════════════════════════════════════════════════════════════════════╝"
    echo ""
    
    # Verificações iniciais
    print_step "📋 Verificando Pré-requisitos do Sistema"
    echo ""
    check_dependencies
    check_rosetta
    check_apple_container auto_start
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    
    # Configurar experimento
    setup_output_directory "startup_performance"
    
    print_step "⚙️  Configuração do Experimento"
    echo ""
    print_info "  Nome: ${EXPERIMENT_NAME}"
    print_info "  Iterações: ${ITERATIONS}"
    print_info "  Mínimo válido: ${MIN_VALID_ITERATIONS}"
    print_info "  Nível de confiança: $(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)%"
    print_info "  Nível de significância: ${ALPHA_LEVEL}"
    print_info "  Tamanho mínimo recomendado (Raj Jain, Cap. 13): ${MIN_SAMPLE_SIZE_RECOMMENDED} observações"
    if [ "$WARMUP_ITERATIONS" -gt 0 ]; then
        print_info "  Warmup iterations: ${WARMUP_ITERATIONS} (descartadas)"
    else
        print_info "  Warmup iterations: Desabilitado"
    fi
    print_info "  Pausa entre iterações: ${PAUSE_STARTUP}s"
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""

    # Opcional: estimar tamanho de amostra recomendado via pré-teste (Raj Jain 13.9)
    if [ "${ENABLE_SAMPLE_SIZE_PRETEST:-false}" = "true" ]; then
        print_step "Estimando tamanho de amostra recomendado (pré-teste, Raj Jain 13.9)..."
        echo ""
        estimate_sample_size_startup_pretest
        echo ""
    fi
    
    # Executar experimento
    print_step "🚀 Executando Benchmark"
    echo ""
    # Randomização para reduzir bias sistemático (opcional)
    # Controlar via variável de ambiente: ENABLE_RANDOMIZATION=true/false
    # Padrão: true (randomização ativada)
    local enable_randomization=${ENABLE_RANDOMIZATION:-true}
    
    # Definir testes: cada combinação de runtime e cenário
    local tests=(
        "docker:startup_warm"
        "container:startup_warm"
    )
    
    if [[ "$enable_randomization" == "true" ]]; then
        print_info "  Aplicando randomização (Fisher-Yates shuffle) para rigor metodológico..."
        tests=($(randomize_array "${tests[@]}"))
        print_info "  Ordem randomizada dos testes:"
        for test in "${tests[@]}"; do
            print_info "    • $test"
        done
    else
        print_info "  Randomização desativada - usando ordem determinística"
        print_info "  Ordem dos testes:"
        for test in "${tests[@]}"; do
            print_info "    • $test"
        done
    fi
    echo ""
    
    # Executar testes na ordem (randomizada ou determinística)
    local total_tests=${#tests[@]}
    local test_num=0
    for test in "${tests[@]}"; do
        test_num=$((test_num + 1))
        local runtime="${test%%:*}"
        local scenario="${test#*:}"
        
        print_step "[${test_num}/${total_tests}] Executando: ${runtime} - ${scenario}"
        echo ""
        run_benchmark "$runtime" "$scenario" $ITERATIONS
        echo ""
    done
    
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    
    print_step "📊 Consolidando Resultados"
    echo ""
    consolidate_results
    echo ""
    
    print_step "📝 Gerando Manifest Experimental"
    echo ""
    generate_manifest
    echo ""
    
    print_step "🔬 Executando Análise Estatística"
    echo ""
    run_statistical_analysis "${OUTPUT_DIR}"
    echo ""
    
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo "╔════════════════════════════════════════════════════════════════════════╗"
    echo "║  ✅ EXPERIMENTO CONCLUÍDO COM SUCESSO                                  ║"
    echo "╚════════════════════════════════════════════════════════════════════════╝"
    echo ""
    print_success "  Resultados salvos em: ${OUTPUT_DIR}"
    echo ""
    print_info "  📁 Arquivos gerados:"
    print_info "     • startup_performance_summary.csv"
    print_info "     • docker_startup_warm_results.csv"
    print_info "     • container_startup_warm_results.csv"
    print_info "     • results_main.csv"
    print_info "     • manifest.txt"
    if [ -d "${OUTPUT_DIR}/enhanced_analysis" ]; then
        print_info "     • enhanced_analysis/ (análise estatística)"
    fi
    echo ""
    print_info "  📖 Para re-executar a análise:"
    print_info "     python src/analysis/analyze_results_enhanced.py ${OUTPUT_DIR} --output ${OUTPUT_DIR}/enhanced_analysis"
    echo ""
}

# Executar se chamado diretamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
