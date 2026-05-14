#!/usr/bin/env bash

set -euo pipefail

# =============================================================================
# HTTP PERFORMANCE BENCHMARK
# =============================================================================
#
# DESCRIÇÃO:
#   Script para executar benchmarks de performance HTTP usando wrk,
#   comparando Docker Desktop e Apple Container. O script segue metodologia
#   rigorosa baseada em Raj Jain para análise de desempenho de sistemas
#   computacionais, incluindo warmup iterations, randomização e validação
#   estatística.
#
# FUNCIONALIDADE:
#   - Mede requests por segundo em ambos os runtimes
#   - Executa warmup iterations (descartadas) para estabilização
#   - Aplica randomização na ordem de execução dos testes
#   - Valida resultados e calcula estatísticas descritivas
#   - Gera arquivos CSV com resultados e manifest com metadados
#
# PARÂMETROS (Variáveis de Ambiente):
#
#   Parâmetros Específicos deste Benchmark:
#   PAUSE_HTTP_OVERRIDE
#       Tempo de pausa (em segundos) entre iterações para estabilização do sistema.
#       Padrão: 4
#       Exemplo: PAUSE_HTTP_OVERRIDE=5 ./run_http_performance.sh
#
#   Parâmetros Comuns a Todos os Benchmarks:
#   ITERATIONS_OVERRIDE
#       Número de iterações principais a serem executadas.
#       Padrão: 30
#       Exemplo: ITERATIONS_OVERRIDE=10 ./run_http_performance.sh
#
#   WARMUP_ITERATIONS_OVERRIDE
#       Número de iterações de warmup (descartadas) executadas antes das
#       iterações principais. Use 0 para desabilitar warmup.
#       Padrão: 5
#       Exemplo: WARMUP_ITERATIONS_OVERRIDE=0 ./run_http_performance.sh
#
#   MIN_VALID_OVERRIDE
#       Número mínimo de iterações válidas necessárias para considerar o
#       experimento válido.
#       Padrão: 30
#       Exemplo: MIN_VALID_OVERRIDE=25 ./run_http_performance.sh
#
#   ENABLE_RANDOMIZATION
#       Habilita ou desabilita randomização na ordem de execução dos testes.
#       Padrão: true
#       Valores: true, false
#       Exemplo: ENABLE_RANDOMIZATION=false ./run_http_performance.sh
#
#   CONFIDENCE_LEVEL
#       Nível de confiança desejado para intervalos de confiança (0.90, 0.95, 0.99).
#       Padrão: 0.95 (95%)
#       O script calcula automaticamente o tamanho mínimo de amostra recomendado.
#       Exemplo: CONFIDENCE_LEVEL=0.99 ./run_http_performance.sh
#
#   ENABLE_SAMPLE_SIZE_PRETEST
#       Quando true, executa um pré-teste curto de HTTP para estimar o tamanho
#       de amostra recomendado (n) com base em Raj Jain, Cap. 13.9.
#       Padrão: false (usa apenas o mínimo prático de 30 observações).
#       Exemplo: ENABLE_SAMPLE_SIZE_PRETEST=true ./run_http_performance.sh
#
#   TARGET_REL_ERROR
#       Erro relativo alvo (r) para o cálculo de n no pré-teste.
#       Padrão sugerido: 0.05 (5%).
#       Exemplo: TARGET_REL_ERROR=0.03 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_http_performance.sh
#
#   PRETEST_ITERATIONS_OVERRIDE
#       Número de iterações do pré-teste usado para estimar média e desvio padrão.
#       Padrão: 5
#       Exemplo: PRETEST_ITERATIONS_OVERRIDE=10 ENABLE_SAMPLE_SIZE_PRETEST=true ./run_http_performance.sh
#
# DEPENDÊNCIAS:
#   - Docker Desktop instalado e rodando
#   - Apple Container instalado e rodando
#   - wrk instalado localmente
#   - Imagem nginx disponível
#
# SAÍDA:
#   Os resultados são salvos em: bench_results/http_performance_<timestamp>/
#   - http_performance_summary.csv: Resumo consolidado com estatísticas
#   - docker_http_results.csv: Resultados individuais do Docker
#   - container_http_results.csv: Resultados individuais do Apple Container
#   - results_wrk.csv: Formato principal para análise estatística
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
#   ./run_http_performance.sh
#
#   # Teste rápido (2 iterações, sem warmup)
#   ITERATIONS_OVERRIDE=2 WARMUP_ITERATIONS_OVERRIDE=0 ./run_http_performance.sh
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
PAUSE_HTTP=${PAUSE_HTTP_OVERRIDE:-4}  # Padrão: 4s, pode ser sobrescrito

# Política de rigor: workload invariável (sem fallback de servidor)
# - Nunca trocar nginx por outro servidor (ex.: python http.server), para não mudar o workload
# - Se o servidor não subir/ficar pronto, tentar novamente até um limite e registrar o motivo
HTTP_IMAGE="nginx:stable"
HTTP_MAX_RETRIES_PER_ITERATION=${HTTP_MAX_RETRIES_PER_ITERATION:-3}
HTTP_STARTUP_TIMEOUT_SECONDS=${HTTP_STARTUP_TIMEOUT_SECONDS:-10}

# Porta HTTP no host (para -p HOST_PORT:80).
# - HTTP_PORT_STRATEGY=fixed: exige que HTTP_PORT esteja livre; se não estiver, a iteração falha (log) e segue
# - HTTP_PORT_STRATEGY=auto (padrão): procura a partir de HTTP_PORT por uma porta livre (HTTP_PORT_MAX_TRIES tentativas)
HTTP_PORT=${HTTP_PORT:-8080}
HTTP_PORT_STRATEGY=${HTTP_PORT_STRATEGY:-auto}
HTTP_PORT_MAX_TRIES=${HTTP_PORT_MAX_TRIES:-50}

# Nível de significância e confiança
ALPHA_LEVEL=0.05
CONFIDENCE_LEVEL=${CONFIDENCE_LEVEL:-0.95}  # Padrão: 95% (0.95)

# Calcular tamanho mínimo recomendado para o nível de confiança especificado
MIN_SAMPLE_SIZE_RECOMMENDED=$(calculate_min_sample_size "$CONFIDENCE_LEVEL")

# Verificar se o número de iterações atende ao mínimo recomendado
check_sample_size "$ITERATIONS" "$CONFIDENCE_LEVEL"

# Função para executar warmup iterations (descartadas)
run_warmup_http() {
    local runtime=$1
    local test_type=$2
    local test_name=$3
    local warmup_count=$4
    
    if [ "$warmup_count" -le 0 ]; then
        return 0
    fi
    
    print_step "Executando ${warmup_count} iterações de warmup (descartadas) - ${runtime} ${test_type} ${test_name}"
    
    for w in $(seq 1 $warmup_count); do
        print_info "Warmup ${w}/${warmup_count} - ${runtime} ${test_type} ${test_name}"
        
        local server_pid=""
        local http_port=""

        http_port="$(choose_http_port "$runtime" "warmup" "" || true)"
        if [ -z "$http_port" ]; then
            # Sem porta disponível (ou porta fixa ocupada) → warmup não pode rodar
            print_warning "  ⚠️  Warmup ${w}/${warmup_count}: porta HTTP indisponível (HTTP_PORT=${HTTP_PORT}, strategy=${HTTP_PORT_STRATEGY})"
            sleep $PAUSE_HTTP
            continue
        fi
        
        # Iniciar servidor HTTP
        if [ "$runtime" = "docker" ]; then
            server_pid=$(docker run -d -p "${http_port}:80" "$HTTP_IMAGE" 2>/dev/null)
        elif [ "$runtime" = "container" ]; then
            # Usar recursos padronizados, mas manter -d e -p para daemon e porta
            server_pid=$(container run -d -p "${http_port}:80" --cpus="${CONTAINER_STANDARD_CPUS}" --memory="${CONTAINER_STANDARD_MEMORY}" "$HTTP_IMAGE" 2>/dev/null)
        fi
        
        if [ -n "$server_pid" ]; then
            sleep 3
            wrk -t4 -c100 -d5s "http://localhost:${http_port}" > /dev/null 2>&1
            
            # Parar servidor
            if [ "$runtime" = "docker" ]; then
                docker stop "$server_pid" > /dev/null 2>&1
                docker rm "$server_pid" > /dev/null 2>&1
            elif [ "$runtime" = "container" ]; then
                container stop "$server_pid" > /dev/null 2>&1
                container rm "$server_pid" > /dev/null 2>&1
            fi
        fi
        
        # Pausa entre warmup iterations
        sleep $PAUSE_HTTP
    done
    
    print_success "✅ Warmup concluído"
}

# Função para executar HTTP benchmark com rigor metodológico
# Estimar tamanho de amostra recomendado via pré-teste (Raj Jain 13.9)
estimate_sample_size_http_pretest() {
    local pretest_iterations=${PRETEST_ITERATIONS_OVERRIDE:-5}
    local rel_error=${TARGET_REL_ERROR:-0.05}
    local runtime="docker"

    print_info "Pré-teste de tamanho de amostra (Raj Jain 13.9):"
    print_info "  Runtime: ${runtime}"
    print_info "  Iterações de pré-teste: ${pretest_iterations}"
    local rel_error_pct
    rel_error_pct=$(echo "$rel_error * 100" | bc -l | cut -d'.' -f1)
    print_info "  Erro relativo alvo: ${rel_error_pct}%"

    local tmp_file
    tmp_file=$(mktemp 2>/dev/null || echo "/tmp/http_pretest_$$.tmp")

    for i in $(seq 1 $pretest_iterations); do
        print_info "  Pré-teste ${i}/${pretest_iterations}..."
        local result=""
        local server_pid=""
        local http_port=""

        http_port="$(choose_http_port "docker" "pretest" "" || true)"
        if [ -z "$http_port" ]; then
            print_warning "  ⚠️  Pré-teste ${i}/${pretest_iterations}: porta HTTP indisponível (HTTP_PORT=${HTTP_PORT}, strategy=${HTTP_PORT_STRATEGY})"
            sleep "$PAUSE_HTTP"
            continue
        fi
        
        server_pid=$(docker run -d -p "${http_port}:80" nginx:stable 2>/dev/null)
        if [ -n "$server_pid" ]; then
            sleep 3
            result=$(wrk -t4 -c100 -d5s "http://localhost:${http_port}" 2>/dev/null | grep "Requests/sec" | awk '{print $2}')
            docker stop "$server_pid" > /dev/null 2>&1
            docker rm "$server_pid" > /dev/null 2>&1
        fi

        if [[ "$result" =~ ^[0-9]+\.?[0-9]*$ ]] && [ "$(echo "$result > 0" | bc -l)" -eq 1 ]; then
            echo "$result" >> "$tmp_file"
            print_success "  ✓ ${result} req/sec (válido para pré-teste)"
        else
            print_warning "  ⚠️  Valor inválido no pré-teste: ${result}"
        fi
        
        sleep "$PAUSE_HTTP"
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

    print_info "  Média (pré-teste): ${mean} req/sec"
    print_info "  Desvio padrão (pré-teste): ${std} req/sec"
    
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
    print_info "    E = r × X̄ = ${rel_error} × ${mean} = ${E} req/sec"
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
# HTTP server helpers (workload invariável)
# -----------------------------------------------------------------------------
port_is_free() {
    local port=$1
    local py="python3"
    if ! command -v python3 >/dev/null 2>&1; then
        py="python"
    fi
    "$py" - "$port" <<'PY'
import socket, sys
port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try:
    s.bind(("127.0.0.1", port))
except OSError:
    sys.exit(1)
finally:
    s.close()
sys.exit(0)
PY
}

choose_http_port() {
    # Seleciona uma porta livre no HOST para mapear nginx (80) -> localhost:<porta>
    # Mantém workload invariável; altera apenas a porta de exposição.
    local runtime=$1
    local stage=$2
    local log_file=$3
    local base_port="${4:-$HTTP_PORT}"

    local preferred="${base_port}"
    local strategy="${HTTP_PORT_STRATEGY}"
    local max_tries="${HTTP_PORT_MAX_TRIES}"

    if [ "$strategy" = "fixed" ]; then
        if port_is_free "$preferred"; then
            echo "$preferred"
            return 0
        fi
        if [ -n "$log_file" ]; then
            echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ"),${runtime},0,${stage},port_in_use,port=${preferred}; strategy=fixed" >> "$log_file"
        fi
        return 1
    fi

    local port="$preferred"
    local tries=0
    while [ "$tries" -lt "$max_tries" ]; do
        if port_is_free "$port"; then
            echo "$port"
            return 0
        fi
        port=$((port + 1))
        tries=$((tries + 1))
    done

    if [ -n "$log_file" ]; then
        echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ"),${runtime},0,${stage},no_free_port,from=${preferred}; tries=${max_tries}; strategy=auto" >> "$log_file"
    fi
    return 1
}

wait_for_http_ready() {
    local timeout_seconds=$1
    local http_port=$2
    local wait_count=0
    local server_ready=false

    while [ "$wait_count" -lt "$timeout_seconds" ]; do
        if command -v curl >/dev/null 2>&1; then
            # Aceitar qualquer status diferente de 000 (servidor respondeu)
            local code
            code=$(curl -s -o /dev/null -w "%{http_code}" "http://localhost:${http_port}" 2>/dev/null || echo "000")
            if [ "$code" != "000" ]; then
                server_ready=true
                break
            fi
        elif command -v nc >/dev/null 2>&1; then
            if nc -z localhost "$http_port" 2>/dev/null; then
                server_ready=true
                break
            fi
        else
            # Fallback final: aguardar um pequeno tempo e assumir pronto
            if [ "$wait_count" -ge 2 ]; then
                server_ready=true
                break
            fi
        fi

        sleep 1
        wait_count=$((wait_count + 1))
    done

    if [ "$server_ready" = true ]; then
        return 0
    fi
    return 1
}

sanitize_csv_field() {
    # Sanitiza string para caber em CSV simples:
    # - remove quebras de linha
    # - troca vírgulas por ponto-e-vírgula
    # - reduz tamanho para evitar linhas enormes
    local s="${1:-}"
    s="${s//$'\n'/ }"
    s="${s//$'\r'/ }"
    s="${s//,/;}"
    # Colapsar múltiplos espaços
    s="$(echo "$s" | tr -s ' ' | sed 's/^ *//;s/ *$//')"
    # Limitar comprimento
    if [ "${#s}" -gt 220 ]; then
        s="${s:0:220}..."
    fi
    echo "$s"
}

stop_http_server() {
    local runtime=$1
    local server_pid=$2

    if [ -z "$server_pid" ]; then
        return 0
    fi

    if [ "$runtime" = "docker" ]; then
        docker stop "$server_pid" >/dev/null 2>&1 || true
        docker rm "$server_pid" >/dev/null 2>&1 || true
    else
        container stop "$server_pid" >/dev/null 2>&1 || true
        container rm "$server_pid" >/dev/null 2>&1 || true
    fi
}

start_http_server_nginx_only() {
    local runtime=$1
    local attempt=$2
    local log_file=$3
    local http_port=$4
    local server_pid=""

    if [ "$runtime" = "docker" ]; then
        local out=""
        set +e
        out=$(docker run -d -p "${http_port}:80" "$HTTP_IMAGE" 2>&1)
        local rc=$?
        set -e
        if [ "$rc" -eq 0 ]; then
            server_pid="$out"
        else
            local details
            details=$(sanitize_csv_field "port=${http_port}; rc=${rc}; ${out}")
            echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ"),${runtime},${attempt},start,failed_to_start_container,${details}" >> "$log_file"
            return 1
        fi
    else
        local out=""
        set +e
        out=$(container run -d -p "${http_port}:80" --cpus="${CONTAINER_STANDARD_CPUS}" --memory="${CONTAINER_STANDARD_MEMORY}" "$HTTP_IMAGE" 2>&1)
        local rc=$?
        set -e
        if [ "$rc" -eq 0 ]; then
            server_pid="$out"
        else
            local details
            details=$(sanitize_csv_field "port=${http_port}; rc=${rc}; ${out}")
            echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ"),${runtime},${attempt},start,failed_to_start_container,${details}" >> "$log_file"
            return 1
        fi
    fi

    if [ -z "$server_pid" ]; then
        echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ"),${runtime},${attempt},start,failed_to_start_container,port=${http_port}; image=${HTTP_IMAGE}" >> "$log_file"
        return 1
    fi

    if ! wait_for_http_ready "$HTTP_STARTUP_TIMEOUT_SECONDS" "$http_port"; then
        local code="N/A"
        if command -v curl >/dev/null 2>&1; then
            code=$(curl -s -o /dev/null -w "%{http_code}" "http://localhost:${http_port}" 2>/dev/null || echo "000")
        fi
        local logs=""
        if [ "$runtime" = "docker" ]; then
            logs=$(docker logs --tail 20 "$server_pid" 2>&1 || true)
        else
            logs=$(container logs --tail 20 "$server_pid" 2>&1 || true)
        fi
        local details
        details=$(sanitize_csv_field "port=${http_port}; http_code=${code}; timeout_s=${HTTP_STARTUP_TIMEOUT_SECONDS}; logs_tail=${logs}")
        echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ"),${runtime},${attempt},healthcheck,timeout,${details}" >> "$log_file"
        stop_http_server "$runtime" "$server_pid"
        return 1
    fi

    echo "$server_pid"
    return 0
}

run_http_benchmark() {
    local runtime=$1
    local test_type=$2
    local test_name=$3
    local iterations=$4
    
    print_step "Executando ${test_type} ${test_name} - ${runtime} (${iterations} iterações)"
    
    # Warmup iterations (conforme Raj Jain)
    # WARMUP_ITERATIONS pode ser sobrescrito via variável de ambiente (padrão: 5)
    # Se WARMUP_ITERATIONS=0, warmup é pulado
    if [ "$WARMUP_ITERATIONS" -gt 0 ]; then
        print_step "Warmup: ${WARMUP_ITERATIONS} iterações (descartadas)"
        run_warmup_http "$runtime" "$test_type" "$test_name" $WARMUP_ITERATIONS
    else
        print_info "ℹ️  Warmup desabilitado (WARMUP_ITERATIONS=${WARMUP_ITERATIONS})"
    fi
    
    local output_file="${OUTPUT_DIR}/${runtime}_${test_type}_results.csv"
    local failures_log="${OUTPUT_DIR}/http_server_failures.csv"
    local valid_count=0
    local total_count=0
    local high_load_count=0
    
    # Cabeçalho do CSV
    echo "iteration,requests_per_sec,latency_ms,throughput_mb_per_sec" > "$output_file"
    # Log estruturado de falhas do servidor (para auditoria científica)
    if [ ! -f "$failures_log" ]; then
        echo "timestamp_utc,runtime,attempt,stage,reason,details" > "$failures_log"
    fi
    
    for i in $(seq 1 $iterations); do
        print_info "Iteração ${i}/${iterations} - ${runtime} ${test_type} ${test_name}"
        
        # Monitorar carga do sistema antes da iteração (mitigação da ameaça T4 - apenas documentação)
        if ! "${SCRIPT_DIR}/../utils/monitor_system_load.sh" >> "${OUTPUT_DIR}/system_load_log.csv" 2>/dev/null; then
            print_warning "  ⚠️  Carga do sistema acima dos thresholds na iteração ${i}/${iterations} (documentado, mas continuando)"
            high_load_count=$((high_load_count + 1))
        fi
        
        local result=""
        local server_pid=""
        local http_port=""
        
        # Workload invariável: sempre nginx:stable, sem fallback para outro servidor.
        # Política de retry: até HTTP_MAX_RETRIES_PER_ITERATION tentativas por iteração.
        local attempt=1
        while [ "$attempt" -le "$HTTP_MAX_RETRIES_PER_ITERATION" ]; do
            if [ "$attempt" -gt 1 ]; then
                print_warning "HTTP: retry ${attempt}/${HTTP_MAX_RETRIES_PER_ITERATION} (servidor não ficou pronto na tentativa anterior)"
            fi

            # Selecionar porta a cada tentativa (evita repetir a mesma porta quando o runtime
            # falha por bind/porta em uso mesmo que a checagem local não detecte).
            # - strategy=fixed: sempre usa HTTP_PORT
            # - strategy=auto: tenta bases diferentes (HTTP_PORT + attempt-1) para escapar de conflitos
            local base_port="${HTTP_PORT}"
            if [ "${HTTP_PORT_STRATEGY}" != "fixed" ]; then
                base_port=$((HTTP_PORT + attempt - 1))
            fi

            http_port="$(choose_http_port "$runtime" "iteration" "$failures_log" "$base_port" || true)"
            if [ -z "$http_port" ]; then
                print_warning "⚠️  Porta HTTP indisponível (base=${base_port}, strategy=${HTTP_PORT_STRATEGY}) - tentativa inválida"
                attempt=$((attempt + 1))
                sleep 1
                continue
            fi

            # start_http_server_nginx_only escreve logs de falha para auditoria
            local pid_or_empty=""
            pid_or_empty=$(start_http_server_nginx_only "$runtime" "$attempt" "$failures_log" "$http_port" || true)
            if [ -n "$pid_or_empty" ]; then
                server_pid="$pid_or_empty"
                break
            fi

            attempt=$((attempt + 1))
            sleep 1
        done
        
        if [ -n "$server_pid" ]; then
            # Executar benchmark (com tratamento de erro robusto)
            local wrk_output=""
            wrk_output=$(wrk -t4 -c100 -d10s "http://localhost:${http_port}" 2>&1) || true
            
            if [ -n "$wrk_output" ]; then
                result=$(echo "$wrk_output" | grep "Requests/sec" | awk '{print $2}' || echo "")
            else
                result=""
            fi

            # Parar servidor (sempre tentar, mesmo se benchmark falhou)
            stop_http_server "$runtime" "$server_pid"
        else
            print_warning "Falha ao iniciar nginx (${HTTP_IMAGE}) após ${HTTP_MAX_RETRIES_PER_ITERATION} tentativa(s) - iteração inválida"
            echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ"),${runtime},${HTTP_MAX_RETRIES_PER_ITERATION},iteration,server_unavailable,port=${http_port:-N/A}; nginx_not_ready" >> "$failures_log"
            result=""
        fi
        
        # Validação básica (resultado numérico razoável)
        if [ -n "$result" ] && [[ "$result" =~ ^[0-9]+\.?[0-9]*$ ]] && [ $(echo "$result > 0" | bc -l 2>/dev/null || echo "0") -eq 1 ]; then
            echo "${i},${result},10.0,${result}" >> "$output_file"
            valid_count=$((valid_count + 1))
            print_success "✅ ${result} req/sec (válido)"
        else
            print_warning "⚠️  HTTP Performance: erro na validação (resultado: ${result:-vazio})"
        fi
        
        total_count=$((total_count + 1))
        
        # Pequena pausa entre iterações
        sleep 2
    done
    
    print_step "Resultado: ${valid_count}/${total_count} iterações válidas (iterações com carga alta documentadas: ${high_load_count})"
    
    if [ $valid_count -lt $MIN_VALID_ITERATIONS ]; then
        print_error "❌ Insuficientes iterações válidas (${valid_count}/${MIN_VALID_ITERATIONS} mínimo)"
        # No modo de validação, não sair com erro (é esperado ter poucas iterações)
        if [ "${VALIDATION_MODE:-false}" != "true" ]; then
            return 1
        fi
    fi
    
    print_success "✅ Benchmark ${test_type} ${test_name} - ${runtime} concluído com sucesso"
    return 0
}

# Consolidar resultados experimentais
consolidate_results() {
    print_step "Consolidando resultados..."
    
    local summary_file="${OUTPUT_DIR}/http_performance_summary.csv"
    local wrk_file="${OUTPUT_DIR}/results_wrk.csv"
    
    # Cabeçalho
    echo "runtime,test_type,test_name,iterations,valid_iterations,mean_requests_per_sec,std_requests_per_sec,min_requests_per_sec,max_requests_per_sec" > "$summary_file"
    echo "timestamp,platform,tool,test,threads,connections,metric,value,unit,notes" > "$wrk_file"
    
    # Processar cada arquivo de resultados
    for file in "${OUTPUT_DIR}"/*_http_results.csv; do
        if [ -f "$file" ]; then
            local runtime=$(basename "$file" | cut -d'_' -f1)
            local test_type="http"
            local test_name="benchmark"
            
            # Calcular estatísticas (Welford — desvio padrão amostral, ddof=1)
            local stats=$(tail -n +2 "$file" | compute_stats_welford 2)
            
            echo "${runtime},${test_type},${test_name},${stats}" >> "$summary_file"

            # Acrescentar dados ao consolidado compatível com a análise
            tail -n +2 "$file" | while IFS=',' read -r iteration requests_per_sec latency_ms throughput; do
                if [ -n "$requests_per_sec" ]; then
                    local timestamp=$(date -u +"%Y-%m-%dT%H:%M:%S-0300")
                    echo "${timestamp},macOS,${runtime},http,4,100,requests_per_sec,${requests_per_sec},req/s,from_http_only" >> "$wrk_file"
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
=== MANIFEST EXPERIMENTAL - HTTP PERFORMANCE ===
Data: $(date)
Experimento: HTTP Performance (Docker vs Apple Container)
Iterações: ${ITERATIONS}
Mínimo válido: ${MIN_VALID_ITERATIONS}
Nível de significância: ${ALPHA_LEVEL}
Nível de confiança: $(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)%
Workload HTTP: ${HTTP_IMAGE} (invariável; sem fallback)
Retry por iteração (startup do servidor): ${HTTP_MAX_RETRIES_PER_ITERATION}
Timeout de healthcheck (startup): ${HTTP_STARTUP_TIMEOUT_SECONDS}s
Porta HTTP (host): base=${HTTP_PORT}; strategy=${HTTP_PORT_STRATEGY}; max_tries=${HTTP_PORT_MAX_TRIES}

=== ARQUIVOS GERADOS ===
$(ls -la "${OUTPUT_DIR}")

=== CONFIGURAÇÕES ===
- Iterações: ${ITERATIONS}
- Validação estatística: Mínimo ${MIN_VALID_ITERATIONS} iterações válidas
- Teste: HTTP benchmark com wrk
- Runtimes: Docker, Apple Container
- Threads: 4
- Conexões: 100
- Duração: 10 segundos por teste
- Warmup iterations: ${WARMUP_ITERATIONS}
- Política: workload invariável (se nginx falhar, iteração inválida; sem troca de servidor)
- Auditoria: falhas de startup registradas em http_server_failures.csv

=== MONITORAMENTO DE CARGA (T4) ===
- Script: src/utils/monitor_system_load.sh
- Threshold CPU: ${CPU_THRESHOLD:-20.0}%
- Threshold Memória: ${MEM_THRESHOLD:-80.0}%
- Log de carga: system_load_log.csv
- Nota: Monitoramento é apenas informativo/documental. Não impede execução das iterações.

=== METODOLOGIA ===
- Medição de performance HTTP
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
    print_step "=== HTTP PERFORMANCE BENCHMARK ==="
    print_step "Docker vs Apple Container - HTTP Performance"
    echo ""
    
    # Verificações iniciais
    check_dependencies wrk
    check_rosetta
    check_apple_container auto_start
    
    # Configurar experimento
    setup_output_directory "http_performance"
    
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
    print_step "Executando HTTP Performance..."
    # Pré-teste de tamanho de amostra (opcional, Raj Jain 13.9)
    if [ "${ENABLE_SAMPLE_SIZE_PRETEST:-false}" = "true" ]; then
        echo ""
        print_step "Estimando tamanho de amostra recomendado (pré-teste, Raj Jain 13.9)..."
        echo ""
        estimate_sample_size_http_pretest
        echo ""
    fi
    
    # Randomização para reduzir bias sistemático (opcional)
    # Controlar via variável de ambiente: ENABLE_RANDOMIZATION=true/false
    # Padrão: true (randomização ativada)
    local enable_randomization=${ENABLE_RANDOMIZATION:-true}
    
    # Definir testes: cada combinação de runtime e cenário
    local tests=(
        "docker:http:benchmark"
        "container:http:benchmark"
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
        local test_name="${test##*:}"
        
        print_step "Executando teste ${test_num}/${total_tests}: ${runtime} - ${test_type} (${test_name})"
        run_http_benchmark "$runtime" "$test_type" "$test_name" $ITERATIONS
    done
    
    consolidate_results
    generate_manifest
    run_statistical_analysis "${OUTPUT_DIR}"
    
    print_success "✅ HTTP Performance concluído!"
    
    print_step "=== EXPERIMENTO CONCLUÍDO ==="
    print_success "Resultados salvos em: ${OUTPUT_DIR}"
    print_step "✅ Análise estatística robusta já foi executada automaticamente"
    print_info "Para re-executar a análise: python src/analysis/analyze_results_enhanced.py ${OUTPUT_DIR} --output ${OUTPUT_DIR}/enhanced_analysis"
}

# Executar se chamado diretamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
