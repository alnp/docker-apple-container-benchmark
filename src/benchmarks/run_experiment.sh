#!/usr/bin/env bash

# =============================================================================
# EXPERIMENT ORCHESTRATOR
# =============================================================================
#
# DESCRIÇÃO:
#   Script orquestrador para execução de experimentos de benchmark comparando
#   Docker Desktop e Apple Container. Coordena a execução de múltiplos
#   benchmarks individuais seguindo metodologia rigorosa baseada em Raj Jain.
#
# FUNCIONALIDADE:
#   - Coordena execução de benchmarks individuais
#   - Valida configurações experimentais
#   - Garante consistência metodológica
#   - Consolida resultados para análise
#   - Suporta execução de experimentos completos ou individuais
#
# PARÂMETROS (Variáveis de Ambiente):
#
#   Parâmetros Comuns a Todos os Benchmarks:
#   ITERATIONS_OVERRIDE
#       Número de iterações principais por benchmark.
#       Padrão: 30
#       Exemplo: ITERATIONS_OVERRIDE=10 ./run_experiment.sh
#
#   WARMUP_ITERATIONS_OVERRIDE
#       Número de iterações de warmup (descartadas).
#       Padrão: 5
#       Exemplo: WARMUP_ITERATIONS_OVERRIDE=0 ./run_experiment.sh
#
#   MIN_VALID_OVERRIDE
#       Número mínimo de iterações válidas necessárias.
#       Padrão: 30
#       Exemplo: MIN_VALID_OVERRIDE=25 ./run_experiment.sh
#
#   CONFIDENCE_LEVEL
#       Nível de confiança desejado (0.90, 0.95, 0.99).
#       Padrão: 0.95 (95%)
#       Exemplo: CONFIDENCE_LEVEL=0.99 ./run_experiment.sh
#
#   ENABLE_RANDOMIZATION
#       Habilita randomização na ordem de execução dos runtimes.
#       Padrão: true
#       Valores: true, false
#       Exemplo: ENABLE_RANDOMIZATION=false ./run_experiment.sh
#
# DEPENDÊNCIAS:
#   - Docker Desktop instalado e rodando
#   - Apple Container instalado e rodando
#   - Scripts individuais de benchmark em src/benchmarks/
#   - Python 3 com ambiente virtual ativo
#   - Scripts de análise em src/analysis/
#
# SAÍDA:
#   Resultados salvos em: bench_results/<experiment_name>/
#   Cada benchmark gera seu próprio diretório com resultados detalhados.
#
# METODOLOGIA:
#   Baseado em Raj Jain - The Art of Computer Systems Performance Analysis:
#   - Warmup iterations para estabilização
#   - Múltiplas replicações (n >= 30 para 95% confiança)
#   - Randomização para reduzir bias
#   - Validação de dados e estatísticas descritivas
#   - Análise estatística robusta
#
# AUTOR: Alessandra Pereira
# VERSÃO: 4.0
# DATA: 2025-11-29
# =============================================================================

set -euo pipefail

# Diretório do script (src/benchmarks)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# =============================================================================
# REGISTRO DE LOG (saída do terminal gravada em logs/)
# =============================================================================
# Na primeira execução, re-executa o script com tee para gravar toda a saída
# em logs/experimento_YYYYMMDD-HHMMSS.log. Ao encerrar (opção 16 ou Ctrl+C),
# o tee finaliza o arquivo normalmente.
if [ -z "${EXPERIMENT_LOG_ACTIVE:-}" ]; then
    PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
    LOG_DIR="${PROJECT_ROOT}/logs"
    mkdir -p "$LOG_DIR"
    LOG_FILE="${LOG_DIR}/experimento_$(date +%Y%m%d-%H%M%S).log"
    export EXPERIMENT_LOG_FILE="$LOG_FILE"
    export EXPERIMENT_LOG_ACTIVE=1
    exec bash -c '"$0" "$@" 2>&1 | tee "$EXPERIMENT_LOG_FILE"' "$0" "$@"
fi

# Carregar funções comuns de output e utilitários estatísticos
source "${SCRIPT_DIR}/../utils/common_output.sh"
source "${SCRIPT_DIR}/../utils/statistical_utils.sh"

# Habilitar estilo com tags para benchmarks (padrão: [SUCCESS], [INFO], etc.)
enable_tag_output
# Exportar para scripts filhos herdarem o estilo
export OUTPUT_STYLE="tag"

# =============================================================================
# CONFIGURAÇÕES EXPERIMENTAIS
# =============================================================================
# Valores padrão para experimentos completos (para referência)
# NOTA: Estes valores são apenas para referência/exibição. Os scripts individuais
#       usam seus próprios padrões quando não são passados via variáveis de ambiente.
DEFAULT_FIO_SIZE_MB=1024
DEFAULT_STREAM_ARRAY_SIZE_MB=1024
# PI_DIGITS padrão no run_math_performance.sh é 10.000 (10 mil)
# Para validação rápida, usa-se 10 dígitos
# Configurações experimentais (suportam override por ambiente)
ITERATIONS=${ITERATIONS_OVERRIDE:-30}  # Mínimo para rigor estatístico
WARMUP_ITERATIONS=${WARMUP_ITERATIONS_OVERRIDE:-5}  # Iterações de aquecimento (padrão: 5, pode ser sobrescrito incluindo 0)
MIN_VALID_ITERATIONS=${MIN_VALID_OVERRIDE:-30} # Mínimo de iterações válidas para análise (30 principais após warmup)
CONFIDENCE_LEVEL=${CONFIDENCE_LEVEL:-0.95}  # Padrão: 95% (0.95)
ALPHA_LEVEL=0.05       # Nível de significância

# Calcular tamanho mínimo recomendado para o nível de confiança especificado
MIN_SAMPLE_SIZE_RECOMMENDED=$(calculate_min_sample_size "$CONFIDENCE_LEVEL")

# Verificar se o número de iterações atende ao mínimo recomendado
if [ "$ITERATIONS" -lt "$MIN_SAMPLE_SIZE_RECOMMENDED" ]; then
    conf_pct=$(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)
    print_important "Número de iterações (${ITERATIONS}) menor que o mínimo recomendado (${MIN_SAMPLE_SIZE_RECOMMENDED}) para ${conf_pct}% de confiança"
    print_detail "A comunidade estatística tradicionalmente utiliza um tamanho de amostra de n≥30 para garantir uma melhor robustez na análise"
fi

# Exportar variáveis para scripts filhos (para permitir override)
export WARMUP_ITERATIONS_OVERRIDE=${WARMUP_ITERATIONS_OVERRIDE:-5}
export ITERATIONS_OVERRIDE=${ITERATIONS_OVERRIDE:-30}
export MIN_VALID_OVERRIDE=${MIN_VALID_OVERRIDE:-30}
export CONFIDENCE_LEVEL=${CONFIDENCE_LEVEL:-0.95}
export ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true}
export RANDOMIZATION_SEED=${RANDOMIZATION_SEED:-}

# Pausas padronizadas entre iterações (em segundos)
PAUSE_STARTUP=2        # Startup: 1-2s (usando 2s)
PAUSE_CPU_MEMORY=2     # CPU/Memory: 2s padrão
PAUSE_HTTP=4           # HTTP: 3-5s (usando 4s como médio)
PAUSE_DISK=3           # Disk I/O: 3s padrão (I/O de disco requer mais tempo)
PAUSE_STREAM=2         # STREAM: 2s padrão
PAUSE_MATH=2           # Math: 2s padrão

# Verificar dependências experimentais
check_dependencies() {
    print_step "Verificando dependências..."
    
    # Verificar se python está disponível
    if ! command -v python3 >/dev/null 2>&1 && ! command -v python >/dev/null 2>&1; then
        print_error "Python não encontrado. Instale Python primeiro."
        exit 1
    fi
    
    # Usar python3 se disponível, senão python
    local python_cmd="python3"
    if ! command -v python3 >/dev/null 2>&1; then
        python_cmd="python"
    fi
    
    # Verificar se pip está disponível
    if ! command -v pip3 >/dev/null 2>&1 && ! command -v pip >/dev/null 2>&1; then
        print_error "pip não encontrado. Instale pip primeiro."
        exit 1
    fi
    
    # Usar pip3 se disponível, senão pip
    local pip_cmd="pip3"
    if ! command -v pip3 >/dev/null 2>&1; then
        pip_cmd="pip"
    fi
    
    # Verificar ambiente virtual (opcional - apenas informativo)
    # Os scripts individuais de benchmark detectam automaticamente o venv
    if [[ -n "${VIRTUAL_ENV:-}" ]]; then
        print_success "Ambiente virtual detectado: $VIRTUAL_ENV"
        print_detail "Os scripts de benchmark usarão este ambiente para análise estatística"
    else
        print_info "Ambiente virtual não detectado"
        print_detail "Os scripts de benchmark tentarão detectar automaticamente o venv do projeto"
        print_detail "Se necessário, ative manualmente: source venv/bin/activate"
    fi
    
    # Verificar módulos Python necessários para análise estatística
    # Nota: Esta verificação é opcional, pois os scripts individuais também fazem isso
    local required_deps=("matplotlib" "seaborn" "scipy" "pandas" "numpy" "statsmodels")
    local missing=()
    
    # Tentar detectar o Python do venv primeiro
    local venv_python=""
    local project_root="${SCRIPT_DIR}/../.."
    if [ -f "${project_root}/venv/bin/python" ]; then
        venv_python="${project_root}/venv/bin/python"
    elif [ -f "${project_root}/venv/bin/python3" ]; then
        venv_python="${project_root}/venv/bin/python3"
    fi
    
    # Usar venv Python se disponível, senão usar o do sistema
    local check_python="${venv_python:-$python_cmd}"
    
    for dep in "${required_deps[@]}"; do
        if ! $check_python -c "import $dep" 2>/dev/null; then
            missing+=("$dep")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        print_important "Algumas dependências Python podem estar faltando: ${missing[*]}"
        print_detail "Os scripts de benchmark verificarão e instalarão automaticamente se necessário"
        print_detail "Ou instale manualmente: ${pip_cmd} install ${missing[*]}"
    else
        print_success "Dependências Python verificadas"
    fi
    
    print_success "Dependências básicas verificadas"
}

# Verificar contexto Docker (deve ser local para experimentos válidos)
# Usa o script dedicado para evitar duplicação de código
check_docker_context() {
    local check_script="${SCRIPT_DIR}/../utils/check_docker_context.sh"
    
    if [ -f "$check_script" ]; then
        # Executar script em modo automático (muda contexto se necessário)
        if bash "$check_script" --auto; then
            return 0
        else
            exit 1
        fi
    else
        print_critical "Script de verificação de contexto Docker não encontrado: $check_script"
        exit 1
    fi
}

# Verificar Rosetta com rigor metodológico
check_rosetta() {
    print_step "Verificação rigorosa do ambiente experimental..."
    
    # Usar script de verificação se disponível
    local rosetta_script="${SCRIPT_DIR}/../utils/check_rosetta.sh"
    if [[ -f "$rosetta_script" ]]; then
        print_info "Executando verificação detalhada do Rosetta..."
        if bash "$rosetta_script"; then
            print_success "Sistema verificado - Docker funcionando corretamente"
        else
            print_critical "Problema detectado com Docker/Rosetta"
            print_info_plain "Para rigor metodológico, o ambiente deve estar controlado"
            print_detail "Execute '$rosetta_script' para mais detalhes"
            print_detail "Configure Docker Desktop e execute novamente"
            exit 1
        fi
    else
        # Verificação básica se script não estiver disponível
        if ! command -v arch &>/dev/null; then
            print_warning "Comando 'arch' não encontrado — verificação de Rosetta ignorada"
        elif arch -x86_64 /usr/bin/true 2>/dev/null; then
            print_important "Rosetta está ATIVO"
            print_info "Verificando se Docker está usando ARM64 nativo..."

            if docker version >/dev/null 2>&1; then
                local docker_arch=$(docker version --format '{{.Server.Arch}}' 2>/dev/null)
                if [[ "$docker_arch" == "arm64" ]]; then
                    print_success "Docker usando ARM64 nativo (ideal para benchmark)"
                else
                    print_error "Docker usando emulação - compromete resultados"
                    print_info_plain "Para rigor metodológico, Docker deve usar ARM64 nativo"
                    exit 1
                fi
            fi
        else
            print_success "Rosetta inativo - ambiente ideal"
        fi
    fi
}

# Verificar Apple Container
check_apple_container() {
    print_step "Verificando Apple Container..."
    
    if ! command -v container >/dev/null 2>&1; then
        print_critical "Apple Container não encontrado"
        print_detail "Instale Apple Container para comparação válida"
        exit 1
    fi
    
    # Verificar se o serviço está rodando
    if ! container system status >/dev/null 2>&1; then
        print_info "Iniciando serviço do Apple Container..."
        print_detail "Executando: container system start"
        container system start
        sleep 3
    fi
    
    # Teste funcional com timeout para evitar travamento
    print_info "Testando funcionalidade do Apple Container (timeout: 30s)..."
    local test_pid=""
    local test_result=""
    
    # Executar teste em background com timeout (com recursos padronizados)
    (container run --rm --cpus="${CONTAINER_STANDARD_CPUS:-12}" --memory="${CONTAINER_STANDARD_MEMORY:-8G}" alpine:3.19 echo "test" >/tmp/container_test.out 2>&1) &
    test_pid=$!
    
    # Aguardar até 30 segundos
    local count=0
    while [ $count -lt 30 ]; do
        if ! kill -0 $test_pid 2>/dev/null; then
            # Processo terminou
            wait $test_pid 2>/dev/null
            test_result=$(cat /tmp/container_test.out 2>/dev/null || echo "")
            rm -f /tmp/container_test.out 2>/dev/null
            break
        fi
        sleep 1
        count=$((count + 1))
    done
    
    # Se ainda estiver rodando após 30s, matar o processo
    if kill -0 $test_pid 2>/dev/null; then
        kill $test_pid 2>/dev/null
        wait $test_pid 2>/dev/null
        rm -f /tmp/container_test.out 2>/dev/null
        test_result="TIMEOUT"
    fi
    
    if [ "$test_result" = "TIMEOUT" ]; then
        print_warning "Apple Container não respondeu em 30 segundos"
        print_detail "O container pode estar travado ou a imagem alpine:3.19 pode não estar disponível"
        print_detail "Tente: container system stop && container system start"
        print_info "Continuando mesmo assim (pode falhar durante os benchmarks)..."
    elif [ -n "$test_result" ] && echo "$test_result" | grep -q "test"; then
        print_success "Apple Container funcionando corretamente"
    elif [ -z "$test_result" ]; then
        print_success "Apple Container funcionando corretamente"
    else
        print_warning "Apple Container retornou resultado inesperado"
        print_detail "Resultado: ${test_result:0:100}"
        print_info "Continuando mesmo assim..."
    fi
}

# Função para consolidar resultados com rigor metodológico
consolidate_results() {
    print_step "Consolidando resultados para análise estatística..."
    
    # Consolidar resultados principais
    cat > "${OUTPUT_DIR}/results_main.csv" << EOF
timestamp,platform,tool,scenario,metric,value,unit,notes
EOF
    
    for file in "${OUTPUT_DIR}"/*_startup_warm_results.csv "${OUTPUT_DIR}"/*_pull_results.csv; do
        if [ -f "$file" ] && [ -s "$file" ] && [ $(wc -l < "$file") -gt 1 ]; then
            local tool=$(basename "$file" | cut -d'_' -f1)
            local scenario=$(basename "$file" | cut -d'_' -f2)
            
            # Pular cabeçalho e processar cada linha
            tail -n +2 "$file" | while IFS=',' read -r iteration timestamp value unit notes; do
                echo "${timestamp},macOS,${tool},${scenario},mean,${value},${unit},${notes}" >> "${OUTPUT_DIR}/results_main.csv"
            done
        fi
    done
    
    # Consolidar resultados sysbench
    cat > "${OUTPUT_DIR}/results_sysbench.csv" << EOF
timestamp,platform,tool,test,threads,metric,value,unit,notes
EOF
    
    for file in "${OUTPUT_DIR}"/*_sysbench_*.csv; do
        if [ -f "$file" ] && [ -s "$file" ] && [ $(wc -l < "$file") -gt 1 ]; then
            local tool=$(basename "$file" | cut -d'_' -f1)
            local test_type=$(basename "$file" | cut -d'_' -f3)
            local threads=$(basename "$file" | cut -d'_' -f4 | cut -d'.' -f1)
            
            # Pular cabeçalho e processar cada linha
            tail -n +2 "$file" | while IFS=',' read -r iteration timestamp test threads metric value unit notes; do
                echo "${timestamp},macOS,${tool},${test_type},${threads},${metric},${value},${unit},${notes}" >> "${OUTPUT_DIR}/results_sysbench.csv"
            done
        fi
    done
    
    # Consolidar resultados HTTP
    cat > "${OUTPUT_DIR}/results_wrk.csv" << EOF
timestamp,platform,tool,url,metric,value,unit,notes
EOF
    
    for file in "${OUTPUT_DIR}"/*_http_results.csv; do
        if [ -f "$file" ] && [ -s "$file" ] && [ $(wc -l < "$file") -gt 1 ]; then
            local tool=$(basename "$file" | cut -d'_' -f1)
            
            # Pular cabeçalho e processar cada linha
            tail -n +2 "$file" | while IFS=',' read -r iteration timestamp url metric value unit notes; do
                echo "${timestamp},macOS,${tool},${url},${metric},${value},${unit},${notes}" >> "${OUTPUT_DIR}/results_wrk.csv"
            done
        fi
    done
    
    print_success "Resultados consolidados para análise estatística"
}

# Função para capturar digests de imagens
get_image_digest() {
    local tool=$1
    local image=$2
    local digest="N/A"
    
    if [ "$tool" = "docker" ]; then
        digest=$(docker image inspect "$image" --format '{{index .RepoDigests 0}}' 2>/dev/null || echo "N/A")
    else
        digest=$(container image inspect "$image" --format '{{index .RepoDigests 0}}' 2>/dev/null || echo "N/A")
    fi
    
    echo "$digest"
}

# Função para gerar manifest experimental
generate_manifest() {
    # Capturar versões reais
    local docker_ver=$(docker --version 2>/dev/null || echo "N/A")
    local container_ver=$(container --version 2>/dev/null || echo "N/A")
    local python_ver=$(python3 --version 2>/dev/null || python --version 2>/dev/null || echo "N/A")
    local sysbench_ver=$(sysbench --version 2>/dev/null | head -1 || echo "N/A")
    local wrk_ver=$(wrk --version 2>/dev/null || echo "N/A")
    
    # Capturar digests de imagens
    local nginx_digest_docker=$(get_image_digest "docker" "nginx:stable")
    local nginx_digest_container=$(get_image_digest "container" "nginx:stable")
    local alpine_digest_docker=$(get_image_digest "docker" "alpine:3.19")
    local alpine_digest_container=$(get_image_digest "container" "alpine:3.19")
    
    # Capturar informações de hardware
    local cpu_model=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo "N/A")
    local mem_total=$(sysctl -n hw.memsize 2>/dev/null | awk '{printf "%.2f GB", $1/1024/1024/1024}' || echo "N/A")
    local disk_info=$(df -h / | tail -1 | awk '{print $2 " total, " $4 " available"}' || echo "N/A")
    
    local conf_pct=$(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)
    
    cat > "${OUTPUT_DIR}/manifest.txt" << EOF
=== MANIFEST EXPERIMENTAL ===
Nome: ${EXPERIMENT_NAME}
Data: $(date)
Versão: Experiment Orchestrator v4.0
Plataforma: macOS $(sw_vers -productVersion)
Arquitetura: $(uname -m)
Kernel: $(uname -r)

=== HARDWARE ===
CPU: ${cpu_model}
Memória Total: ${mem_total}
Disco: ${disk_info}

=== SOFTWARE - VERSÕES ===
Docker: ${docker_ver}
Apple Container: ${container_ver}
Python: ${python_ver}
sysbench: ${sysbench_ver}
wrk: ${wrk_ver}

=== IMAGENS UTILIZADAS ===
nginx:stable (Docker):
  Digest: ${nginx_digest_docker}
nginx:stable (Apple Container):
  Digest: ${nginx_digest_container}
alpine:3.19 (Docker):
  Digest: ${alpine_digest_docker}
alpine:3.19 (Apple Container):
  Digest: ${alpine_digest_container}

=== CONFIGURAÇÕES ESTATÍSTICAS ===
Iterações por cenário: ${ITERATIONS}
Iterações de warmup: ${WARMUP_ITERATIONS}
Mínimo de iterações válidas: ${MIN_VALID_ITERATIONS}
Nível de confiança: ${conf_pct}% (${CONFIDENCE_LEVEL})
Tamanho mínimo recomendado (Raj Jain, Cap. 13): ${MIN_SAMPLE_SIZE_RECOMMENDED}
Nível de significância (α): ${ALPHA_LEVEL}
Randomização: ${ENABLE_RANDOMIZATION:-true}

=== METODOLOGIA ESTATÍSTICA ===
Correções múltiplas: Bonferroni, FDR
Testes estatísticos: t-student, Welch, Mann-Whitney U
Análise de poder: Sim
Tamanho do efeito: Cohen's d
Intervalos de confiança: ${conf_pct}%

=== OBJETIVO EXPERIMENTAL ===
Executar benchmark Docker vs Apple Container com rigor metodológico
adequado para trabalho de mestrado, garantindo:
- Tamanho de amostra adequado para poder estatístico
- Testes estatísticos apropriados
- Correções para múltiplas comparações
- Análise de tamanho do efeito
- Intervalos de confiança
- Transparência total dos dados
- Randomização para reduzir bias

=== METODOLOGIA ===
- Múltiplas iterações por cenário (${ITERATIONS})
- Warmup iterations para estabilização (${WARMUP_ITERATIONS})
- Randomização da ordem de execução dos runtimes
- Testes estatísticos robustos
- Correções para múltiplas comparações
- Análise de poder estatístico
- Intervalos de confiança
- Documentação completa

=== ARQUIVOS GERADOS ===
- results_main.csv: Resultados principais (startup, pull)
- results_sysbench.csv: Resultados de CPU/Memory
- results_wrk.csv: Resultados HTTP
- *_results.csv: Resultados individuais por ferramenta/cenário
- enhanced_analysis_report.txt: Relatório estatístico robusto
- enhanced_startup_analysis.png: Análise visual detalhada
- statistical_analysis_dashboard.png: Dashboard estatístico

=== PADRÕES METODOLÓGICOS ===
- Rigor metodológico adequado para mestrado
- Validação científica com correções múltiplas
- Transparência total dos dados e métodos
- Replicabilidade para outros pesquisadores
- Baseado em Raj Jain - The Art of Computer Systems Performance Analysis
EOF
}

# Função para executar análise estatística robusta
run_statistical_analysis() {
    # Construir caminhos relativos ao diretório do script
    local analysis_script="${SCRIPT_DIR}/../analysis/analyze_results_enhanced.py"
    local project_root="${SCRIPT_DIR}/../.."
    local analysis_script_from_root="${project_root}/src/analysis/analyze_results_enhanced.py"
    
    # Detectar Python: priorizar venv, depois python3, depois python
    local python_cmd=""
    local venv_python="${project_root}/venv/bin/python"
    local venv_python3="${project_root}/venv/bin/python3"
    
    if [ -f "$venv_python" ]; then
        python_cmd="$venv_python"
    elif [ -f "$venv_python3" ]; then
        python_cmd="$venv_python3"
    elif command -v python3 &> /dev/null; then
        python_cmd="python3"
    elif command -v python &> /dev/null; then
        python_cmd="python"
    else
        print_warning "Python não encontrado. Ative o venv ou instale Python."
        print_detail "Para ativar o venv: source ${project_root}/venv/bin/activate"
        return 1
    fi
    
    # Tentar diferentes caminhos possíveis para o script de análise
    # Usar modo quiet para output compacto
    local script_found=false
    local script_path=""
    
    if [ -f "$analysis_script" ]; then
        script_found=true
        script_path="$analysis_script"
    elif [ -f "$analysis_script_from_root" ]; then
        script_found=true
        script_path="$analysis_script_from_root"
    elif [ -f "src/analysis/analyze_results_enhanced.py" ]; then
        script_found=true
        script_path="src/analysis/analyze_results_enhanced.py"
    fi
    
    if [ "$script_found" = true ]; then
        # Executar em modo quiet (output compacto)
        print_step "Executando análise estatística..."
        ANALYSIS_QUIET=1 $python_cmd "$script_path" "${OUTPUT_DIR}" --output "${OUTPUT_DIR}/enhanced_analysis" --quiet 2>&1
        if [ ${PIPESTATUS[0]} -eq 0 ]; then
            # Sucesso - o script Python já imprime mensagem em modo quiet
            :
        else
            print_warning "Erro ao executar análise estatística"
            print_detail "Verifique se o venv está ativo e as dependências estão instaladas"
        fi
    else
        print_warning "Script de análise robusta não encontrado"
        print_detail "Execute manualmente:"
        print_detail "${python_cmd:-python} src/analysis/analyze_results_enhanced.py ${OUTPUT_DIR} --output ${OUTPUT_DIR}/enhanced_analysis"
    fi
}

# Função para exibir configuração do experimento
print_experiment_config() {
    local conf_pct=$(echo "$CONFIDENCE_LEVEL * 100" | bc -l | cut -d'.' -f1)
    
    echo ""
    print_step "Configuração do experimento:"
    print_info "Nome: ${EXPERIMENT_NAME}"
    print_info "Iterações: ${ITERATIONS}"
    print_info "Warmup iterations: ${WARMUP_ITERATIONS}"
    print_info "Mínimo válido: ${MIN_VALID_ITERATIONS}"
    print_info "Nível de confiança: ${conf_pct}%"
    print_info "Tamanho mínimo recomendado (Raj Jain): ${MIN_SAMPLE_SIZE_RECOMMENDED}"
    print_info "Nível de significância (α): ${ALPHA_LEVEL}"
    print_info "Randomização: ${ENABLE_RANDOMIZATION:-true}"
    echo ""
}

# Função para exibir configuração do teste de validação
# Recebe as constantes de validação como parâmetros
print_validation_config() {
    local val_iterations=$1
    local val_warmup=$2
    local val_fio_size=$3
    local val_stream_size=$4
    local val_pi_digits=$5
    local val_pause=$6
    
    echo ""
    print_step "Configuração do teste de validação:"
    print_info "Iterações: ${val_iterations} (por combinação)"
    print_info "Warmup: ${val_warmup}$([ "${val_warmup}" -eq 0 ] && echo " (desabilitado)" || echo " iterações")"
    print_info "Disk: FIO_SIZE_MB=${val_fio_size} (padrão: ${DEFAULT_FIO_SIZE_MB}MB)"
    print_info "STREAM: STREAM_ARRAY_SIZE_MB=${val_stream_size} (padrão: ${DEFAULT_STREAM_ARRAY_SIZE_MB}MB)"
    print_info "Math: PI_DIGITS=${val_pi_digits} (padrão em experimentos completos: 10.000)"
    print_info "Pausas reduzidas ao mínimo ${val_pause}s"
    print_important "Nota: Análise estatística executada, mas resultados devem ser interpretados com cautela (n=${val_iterations} < 30)"
    echo ""
}

# Menu principal com rigor metodológico
show_menu() {
    echo ""
    print_step "=== MENU DE EXPERIMENTOS ==="
    echo ""
    echo "📊 EXPERIMENTOS COMPLETOS:"
    echo "  1. 🔬 Experimento Completo - TODOS os benchmarks (${ITERATIONS} iterações, warmup: ${WARMUP_ITERATIONS})"
    echo "     └─ Startup, CPU, Memory, HTTP, Disk I/O, STREAM, Math"
    echo ""
    echo "🔬 BENCHMARKS INDIVIDUAIS:"
    echo "  2. 🚀 Startup Performance (${ITERATIONS} iterações, warmup: ${WARMUP_ITERATIONS})"
    echo "  3. 💻 CPU Performance (${ITERATIONS} iterações, 1-2 threads, warmup: ${WARMUP_ITERATIONS})"
    echo "  4. 🧠 Memory Performance (${ITERATIONS} iterações, 1-2 threads, warmup: ${WARMUP_ITERATIONS})"
    echo "  5. 🌐 HTTP Performance (${ITERATIONS} iterações, warmup: ${WARMUP_ITERATIONS})"
    echo "  6. 💾 Disk I/O Performance (${ITERATIONS} iterações, warmup: ${WARMUP_ITERATIONS})"
    echo "  7. 📊 STREAM Memory Bandwidth (${ITERATIONS} iterações, warmup: ${WARMUP_ITERATIONS})"
    echo "  8. 🧮 Math Computation Performance (${ITERATIONS} iterações, warmup: ${WARMUP_ITERATIONS})"
    echo ""
    echo "🛠️  UTILITÁRIOS:"
    echo "  9. 📊 Re-analisar Resultados Existentes"
    echo "  10. 🧪 Teste de Validação Rápida (2 iterações + análise estatística)"
    echo ""
    echo "📋 INFORMAÇÕES DO SISTEMA:"
    echo "  11. ✅ Verificação Completa de Requisitos"
    echo "      └─ Verifica se tudo está pronto para executar experimentos (~5s)"
    echo ""
    echo "  12. 📋 Informações do Sistema (Resumo Rápido)"
    echo "      └─ Exibe informações resumidas no terminal (~2s)"
    echo ""
    echo "  13. 📚 Coletar Informações do Sistema (Documentação Completa)"
    echo "      └─ Salva informações detalhadas em markdown (~30s)"
    echo "      ⚠️  Deixa docker_configuration.md incompleto (use opção 14 depois)"
    echo ""
    echo "  14. 🐳 Documentar Recursos do Docker Desktop"
    echo "      └─ Completa docker_configuration.md com CPUs, Memória, etc. (interativo)"
    echo "      💡 Recomendado após executar opção 13"
    echo ""
    echo "  15. 🧹 Reset do Ambiente (parar/remover containers; preparar nova rodada)"
    echo "      └─ Docker: stop/rm containers; Apple Container: stop/delete --all"
    echo "      ⚠️  Pode afetar containers fora do experimento"
    echo ""
    echo "  16. ❌ Sair"
    echo ""
    echo ""
    print_info "💡 Dica: Para rigor metodológico, recomenda-se a opção 1 (Experimento Completo)"
    echo ""
    print_info "📖 Sobre as opções 11-14 (ordem recomendada):"
    print_detail "• Opção 11: Validação completa (verificar se está tudo pronto)"
    print_detail "• Opção 12: Visualização rápida (debug/verificação rápida - opcional)"
    print_detail "• Opção 13: Documentação completa em markdown (para dissertação)"
    print_detail "  └─ ⚠️  Deixa docker_configuration.md incompleto - execute opção 14 depois"
    print_detail "• Opção 14: Completa docker_configuration.md com recursos do Docker Desktop"
    print_detail "  └─ 💡 Recomendado após executar opção 13"
    echo ""
}

# Função para exibir resumo das verificações
print_verification_summary() {
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    print_step "✅ Verificações Concluídas - Sistema Pronto"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    
    local all_ok=true
    
    # Verificar dependências
    if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
        print_success "Python disponível"
    else
        print_error "Python não encontrado"
        all_ok=false
    fi
    
    # Verificar Docker
    if docker info &> /dev/null; then
        local docker_context=$(docker context show 2>/dev/null || echo "unknown")
        local docker_version=$(docker --version 2>/dev/null | cut -d' ' -f3 | tr -d ',' || echo "N/A")
        if [ "$docker_context" = "desktop-linux" ]; then
            print_success "Docker: rodando (v${docker_version}, contexto: ${docker_context})"
        else
            print_warning "Docker: rodando (v${docker_version}, contexto: ${docker_context})"
            print_detail "Recomendado: contexto 'desktop-linux'"
        fi
    else
        print_error "Docker não está rodando"
        all_ok=false
    fi
    
    # Verificar Apple Container
    if command -v container >/dev/null 2>&1; then
        local container_version=$(container --version 2>&1 | head -1 | grep -oE 'version [0-9.]+' | cut -d' ' -f2 || echo "N/A")
        if container system status >/dev/null 2>&1; then
            print_success "Apple Container: rodando (v${container_version})"
        else
            print_warning "Apple Container: instalado (v${container_version}) mas não está rodando"
            print_detail "Execute: container system start"
        fi
    else
        print_error "Apple Container não encontrado"
        all_ok=false
    fi
    
    echo ""
    if [ "$all_ok" = true ]; then
        print_success "Todos os pré-requisitos estão prontos para executar experimentos"
    else
        print_warning "Alguns pré-requisitos precisam de atenção antes de executar experimentos"
    fi
    echo ""
}

# Função principal
main() {
    # Cabeçalho visual melhorado
    echo ""
    echo "╔════════════════════════════════════════════════════════════════════════╗"
    echo "║                                                                        ║"
    echo "║          🔬 EXPERIMENTO DOCKER VS APPLE CONTAINER                     ║"
    echo "║          Experiment Orchestrator v4.0                                 ║"
    echo "║                                                                        ║"
    echo "╚════════════════════════════════════════════════════════════════════════╝"
    echo ""
    
    # Marcar início do experimento (para calcular janela de tempo ao final)
    local experiment_start_ts
    experiment_start_ts=$(date +%s)
    
    # Verificações iniciais (ordem importante: contexto Docker primeiro)
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    print_step "Verificando Pré-requisitos do Sistema"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    
    echo "📦 1. DEPENDÊNCIAS"
    echo "──────────────────────────────────────────────────────────────────────────"
    check_dependencies
    echo ""
    
    echo "🐳 2. DOCKER"
    echo "──────────────────────────────────────────────────────────────────────────"
    check_docker_context
    echo ""
    
    echo "🔬 3. AMBIENTE EXPERIMENTAL (Rosetta/ARM64)"
    echo "──────────────────────────────────────────────────────────────────────────"
    check_rosetta
    echo ""
    
    echo "🍎 4. APPLE CONTAINER"
    echo "──────────────────────────────────────────────────────────────────────────"
    check_apple_container
    echo ""
    
    # Exibir resumo final antes do menu
    print_verification_summary
    
    # Menu interativo
    while true; do
        show_menu
        read -p "Escolha uma opção (1-16): " choice
        
        case $choice in
            1)
                # Configurar experimento completo (apenas para opção 1)
                EXPERIMENT_NAME="experiment_$(date +%Y%m%d-%H%M%S)"
                OUTPUT_DIR="bench_results/${EXPERIMENT_NAME}"
                
                print_step "Executando experimento completo com rigor metodológico..."
                print_experiment_config
                mkdir -p "${OUTPUT_DIR}"
                # Registrar status por benchmark (para não perder os demais em caso de falha pontual)
                local status_file="${OUTPUT_DIR}/experiment_status.txt"
                {
                    echo "=== STATUS DO EXPERIMENTO COMPLETO ==="
                    echo "Data: $(date)"
                    echo "Diretório: ${OUTPUT_DIR}"
                    echo "Nota: cada benchmark gera seu próprio diretório em bench_results/"
                    echo ""
                } > "$status_file"
                
                # RIGOR METODOLÓGICO: Usar scripts individuais que têm randomização implementada
                # Isso garante que a ordem dos testes dentro de cada benchmark seja randomizada
                
                # Startup Performance
                print_progress 0 7
                print_benchmark_header 1 7 "STARTUP PERFORMANCE"
                if PAUSE_STARTUP_OVERRIDE=$PAUSE_STARTUP \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_startup_performance.sh"; then
                    echo "$(date) - STARTUP: OK" >> "$status_file"
                else
                    print_warning "Startup Performance falhou. Continuando experimento..."
                    echo "$(date) - STARTUP: FAIL" >> "$status_file"
                fi

                # CPU Performance
                print_progress 1 7
                print_benchmark_header 2 7 "CPU PERFORMANCE"
                if PAUSE_CPU_MEMORY_OVERRIDE=$PAUSE_CPU_MEMORY \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_cpu_performance.sh"; then
                    echo "$(date) - CPU: OK" >> "$status_file"
                else
                    print_warning "CPU Performance falhou. Continuando experimento..."
                    echo "$(date) - CPU: FAIL" >> "$status_file"
                fi

                # Memory Performance
                print_progress 2 7
                print_benchmark_header 3 7 "MEMORY PERFORMANCE"
                if PAUSE_CPU_MEMORY_OVERRIDE=$PAUSE_CPU_MEMORY \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_memory_performance.sh"; then
                    echo "$(date) - MEMORY: OK" >> "$status_file"
                else
                    print_warning "Memory Performance falhou. Continuando experimento..."
                    echo "$(date) - MEMORY: FAIL" >> "$status_file"
                fi

                # HTTP Performance
                print_progress 3 7
                print_benchmark_header 4 7 "HTTP PERFORMANCE"
                if PAUSE_HTTP_OVERRIDE=$PAUSE_HTTP \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_http_performance.sh"; then
                    echo "$(date) - HTTP: OK" >> "$status_file"
                else
                    # CRIVO CIENTÍFICO: não substituir workload; se falhou, registrar e seguir com os demais benchmarks
                    print_warning "HTTP Performance falhou (workload invariável; sem fallback)."
                    print_info "Recomenda-se reexecutar apenas o HTTP depois (nova execução) para obter dados válidos."
                    echo "$(date) - HTTP: FAIL (no fallback; rerun recommended)" >> "$status_file"
                fi

                # Disk I/O Performance
                print_progress 4 7
                print_benchmark_header 5 7 "DISK I/O PERFORMANCE"
                if PAUSE_DISK_OVERRIDE=$PAUSE_DISK \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_disk_performance.sh"; then
                    echo "$(date) - DISK: OK" >> "$status_file"
                else
                    print_warning "Disk I/O Performance falhou. Continuando experimento..."
                    echo "$(date) - DISK: FAIL" >> "$status_file"
                fi

                # STREAM Memory Bandwidth
                print_progress 5 7
                print_benchmark_header 6 7 "STREAM MEMORY BANDWIDTH"
                if PAUSE_STREAM_OVERRIDE=$PAUSE_STREAM \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_stream_performance.sh"; then
                    echo "$(date) - STREAM: OK" >> "$status_file"
                else
                    print_warning "STREAM Memory Bandwidth falhou. Continuando experimento..."
                    echo "$(date) - STREAM: FAIL" >> "$status_file"
                fi

                # Math Computation
                print_progress 6 7
                print_benchmark_header 7 7 "MATH COMPUTATION PERFORMANCE"
                if PAUSE_MATH_OVERRIDE=$PAUSE_MATH \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_math_performance.sh"; then
                    echo "$(date) - MATH: OK" >> "$status_file"
                else
                    print_warning "Math Computation Performance falhou. Continuando experimento..."
                    echo "$(date) - MATH: FAIL" >> "$status_file"
                fi
                
                print_progress 7 7
                print_separator
                print_success "Experimento completo concluído!"
                print_step "Todos os benchmarks foram executados: Startup, CPU, Memory, HTTP, Disk I/O, STREAM, Math"
                print_step "Cada benchmark foi executado com randomização ativada (ordem dos testes internos)"
                print_step "Resultados salvos em diretórios individuais dentro de bench_results/"
                print_info "Status resumido salvo em: ${status_file}"
                break
                ;;
            2)
                print_step "Executando Startup Performance com rigor metodológico..."
                # Script individual cria seu próprio diretório, não precisa criar experiment_*

                # Usar script individual que tem randomização e warmup implementados
                if PAUSE_STARTUP_OVERRIDE=$PAUSE_STARTUP \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_startup_performance.sh"; then
                    print_success "Startup Performance concluído com rigor metodológico!"
                else
                    print_warning "Startup Performance falhou."
                fi
                break
                ;;
            3)
                print_step "Executando CPU Performance com rigor metodológico..."
                # Script individual cria seu próprio diretório, não precisa criar experiment_*

                # Usar script individual que tem randomização e warmup implementados
                if PAUSE_CPU_MEMORY_OVERRIDE=$PAUSE_CPU_MEMORY \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_cpu_performance.sh"; then
                    print_success "CPU Performance concluído com rigor metodológico!"
                else
                    print_warning "CPU Performance falhou."
                fi
                break
                ;;
            4)
                print_step "Executando Memory Performance com rigor metodológico..."
                # Script individual cria seu próprio diretório, não precisa criar experiment_*

                # Usar script individual que tem randomização e warmup implementados
                if PAUSE_CPU_MEMORY_OVERRIDE=$PAUSE_CPU_MEMORY \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_memory_performance.sh"; then
                    print_success "Memory Performance concluído com rigor metodológico!"
                else
                    print_warning "Memory Performance falhou."
                fi
                break
                ;;
            5)
                print_step "Executando HTTP Performance com rigor metodológico..."
                # Script individual cria seu próprio diretório, não precisa criar experiment_*

                # Usar script individual que tem randomização e warmup implementados
                if PAUSE_HTTP_OVERRIDE=$PAUSE_HTTP \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_http_performance.sh"; then
                    print_success "HTTP Performance concluído com rigor metodológico!"
                else
                    print_warning "HTTP Performance falhou."
                fi
                break
                ;;
            6)
                print_step "Executando Disk I/O Performance com rigor metodológico..."
                # Script individual cria seu próprio diretório, não precisa criar experiment_*

                # Usar script individual que tem randomização e warmup implementados
                if PAUSE_DISK_OVERRIDE=$PAUSE_DISK \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_disk_performance.sh"; then
                    print_success "Disk I/O Performance concluído com rigor metodológico!"
                else
                    print_warning "Disk I/O Performance falhou."
                fi
                break
                ;;
            7)
                print_step "Executando STREAM Memory Bandwidth com rigor metodológico..."
                # Script individual cria seu próprio diretório, não precisa criar experiment_*

                # Usar script individual que tem randomização e warmup implementados
                if PAUSE_STREAM_OVERRIDE=$PAUSE_STREAM \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_stream_performance.sh"; then
                    print_success "STREAM Memory Bandwidth concluído com rigor metodológico!"
                else
                    print_warning "STREAM Memory Bandwidth falhou."
                fi
                break
                ;;
            8)
                print_step "Executando Math Computation Performance com rigor metodológico..."
                # Script individual cria seu próprio diretório, não precisa criar experiment_*

                # Usar script individual que tem randomização e warmup implementados
                if PAUSE_MATH_OVERRIDE=$PAUSE_MATH \
                    ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                    bash "$(dirname "$0")/run_math_performance.sh"; then
                    print_success "Math Computation Performance concluído com rigor metodológico!"
                else
                    print_warning "Math Computation Performance falhou."
                fi
                break
                ;;
            9)
                print_step "Re-analisando resultados existentes..."
                read -p "Digite o diretório dos resultados: " results_dir
                if [ -d "$results_dir" ]; then
                    OUTPUT_DIR="$results_dir"
                    run_statistical_analysis
                else
                    print_error "Diretório não encontrado: $results_dir"
                fi
                ;;
            10)
                # Configurações para Teste de Validação Rápida
                # Valores reduzidos para execução rápida de validação
                local VALIDATION_ITERATIONS=2
                local VALIDATION_WARMUP=0
                local VALIDATION_FIO_SIZE_MB=10
                local VALIDATION_STREAM_ARRAY_SIZE_MB=10
                local VALIDATION_PI_DIGITS=10
                local VALIDATION_PAUSE_SECONDS=2
                
                print_step "Executando Teste de Validação Rápida (${VALIDATION_ITERATIONS} iterações por benchmark)..."
                print_validation_config \
                    "$VALIDATION_ITERATIONS" \
                    "$VALIDATION_WARMUP" \
                    "$VALIDATION_FIO_SIZE_MB" \
                    "$VALIDATION_STREAM_ARRAY_SIZE_MB" \
                    "$VALIDATION_PI_DIGITS" \
                    "$VALIDATION_PAUSE_SECONDS"
                # Scripts individuais criam seus próprios diretórios, não precisa criar experiment_*
                
                # Startup Performance
                print_progress 0 7
                print_benchmark_header 1 7 "STARTUP PERFORMANCE" "validação"
                ITERATIONS_OVERRIDE=$VALIDATION_ITERATIONS \
                WARMUP_ITERATIONS_OVERRIDE=$VALIDATION_WARMUP \
                MIN_VALID_OVERRIDE=$VALIDATION_ITERATIONS \
                PAUSE_STARTUP_OVERRIDE=$VALIDATION_PAUSE_SECONDS \
                ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                VALIDATION_MODE=true \
                bash "$(dirname "$0")/run_startup_performance.sh" || print_warning "Startup Performance: erro na validação"
                
                # CPU Performance
                print_progress 1 7
                print_benchmark_header 2 7 "CPU PERFORMANCE" "validação"
                ITERATIONS_OVERRIDE=$VALIDATION_ITERATIONS \
                WARMUP_ITERATIONS_OVERRIDE=$VALIDATION_WARMUP \
                MIN_VALID_OVERRIDE=$VALIDATION_ITERATIONS \
                PAUSE_CPU_MEMORY_OVERRIDE=$VALIDATION_PAUSE_SECONDS \
                ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                VALIDATION_MODE=true \
                bash "$(dirname "$0")/run_cpu_performance.sh" || print_warning "CPU Performance: erro na validação"
                
                # Memory Performance
                print_progress 2 7
                print_benchmark_header 3 7 "MEMORY PERFORMANCE" "validação"
                ITERATIONS_OVERRIDE=$VALIDATION_ITERATIONS \
                WARMUP_ITERATIONS_OVERRIDE=$VALIDATION_WARMUP \
                MIN_VALID_OVERRIDE=$VALIDATION_ITERATIONS \
                PAUSE_CPU_MEMORY_OVERRIDE=$VALIDATION_PAUSE_SECONDS \
                ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                VALIDATION_MODE=true \
                bash "$(dirname "$0")/run_memory_performance.sh" || print_warning "Memory Performance: erro na validação"
                
                # HTTP Performance
                print_progress 3 7
                print_benchmark_header 4 7 "HTTP PERFORMANCE" "validação"
                ITERATIONS_OVERRIDE=$VALIDATION_ITERATIONS \
                WARMUP_ITERATIONS_OVERRIDE=$VALIDATION_WARMUP \
                MIN_VALID_OVERRIDE=$VALIDATION_ITERATIONS \
                PAUSE_HTTP_OVERRIDE=$VALIDATION_PAUSE_SECONDS \
                ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                VALIDATION_MODE=true \
                bash "$(dirname "$0")/run_http_performance.sh" || print_warning "HTTP Performance: erro na validação"
                
                # Disk I/O Performance
                print_progress 4 7
                print_benchmark_header 5 7 "DISK I/O PERFORMANCE" "validação"
                ITERATIONS_OVERRIDE=$VALIDATION_ITERATIONS \
                WARMUP_ITERATIONS_OVERRIDE=$VALIDATION_WARMUP \
                MIN_VALID_OVERRIDE=$VALIDATION_ITERATIONS \
                FIO_SIZE_MB=$VALIDATION_FIO_SIZE_MB \
                PAUSE_DISK_OVERRIDE=$VALIDATION_PAUSE_SECONDS \
                ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                VALIDATION_MODE=true \
                bash "$(dirname "$0")/run_disk_performance.sh" || print_warning "Disk I/O Performance: erro na validação"
                
                # STREAM Memory Bandwidth
                print_progress 5 7
                print_benchmark_header 6 7 "STREAM MEMORY BANDWIDTH" "validação"
                ITERATIONS_OVERRIDE=$VALIDATION_ITERATIONS \
                WARMUP_ITERATIONS_OVERRIDE=$VALIDATION_WARMUP \
                MIN_VALID_OVERRIDE=$VALIDATION_ITERATIONS \
                STREAM_ARRAY_SIZE_MB=$VALIDATION_STREAM_ARRAY_SIZE_MB \
                PAUSE_STREAM_OVERRIDE=$VALIDATION_PAUSE_SECONDS \
                ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                VALIDATION_MODE=true \
                bash "$(dirname "$0")/run_stream_performance.sh" || print_warning "STREAM Memory Bandwidth: erro na validação"
                
                # Math Computation Performance
                print_progress 6 7
                print_benchmark_header 7 7 "MATH COMPUTATION PERFORMANCE" "validação"
                ITERATIONS_OVERRIDE=$VALIDATION_ITERATIONS \
                WARMUP_ITERATIONS_OVERRIDE=$VALIDATION_WARMUP \
                MIN_VALID_OVERRIDE=$VALIDATION_ITERATIONS \
                PI_DIGITS=$VALIDATION_PI_DIGITS \
                PAUSE_MATH_OVERRIDE=$VALIDATION_PAUSE_SECONDS \
                ENABLE_RANDOMIZATION=${ENABLE_RANDOMIZATION:-true} \
                VALIDATION_MODE=true \
                bash "$(dirname "$0")/run_math_performance.sh" || print_warning "Math Computation Performance: erro na validação"
                
                print_progress 7 7
                print_separator
                print_success "Teste de validação concluído!"
                print_info "Todos os 7 benchmarks foram validados com parâmetros mínimos"
                print_info "Resultados salvos em diretórios individuais dentro de bench_results/"
                break
                ;;
            11)
                # Executar verificação completa de requisitos
                bash "${SCRIPT_DIR}/../utils/verify_experiment_requirements.sh"
                ;;
            12)
                # Usar script dedicado para mostrar informações do sistema
                bash "${SCRIPT_DIR}/../utils/show_system_info.sh"
                ;;
            13)
                # Coletar informações do sistema (documentação completa)
                print_step "Coletando informações detalhadas do sistema..."
                print_info "Isso pode levar alguns segundos..."
                print_detail "Arquivos serão salvos em: docs/system_info/"
                echo ""
                if bash "${SCRIPT_DIR}/../utils/collect_system_info.sh"; then
                    print_success "Informações do sistema coletadas com sucesso!"
                    print_detail "Arquivos salvos em: docs/system_info/"
                    print_info "💡 Dica: Execute a opção 14 para completar a documentação do Docker Desktop"
                else
                    print_warning "Houve algum problema ao coletar informações do sistema"
                    print_detail "Verifique se Docker e Apple Container estão rodando"
                fi
                ;;
            14)
                # Documentar recursos do Docker Desktop
                print_step "Documentando Recursos do Docker Desktop..."
                print_info "Este script irá coletar informações sobre:"
                print_detail "• CPUs alocados"
                print_detail "• Memória alocada (GB)"
                print_detail "• Disco alocado (GB)"
                print_detail "• Virtual Machine Manager (VMM)"
                print_detail "• Rosetta (habilitado/desabilitado)"
                print_detail "• Containerd (habilitado/desabilitado)"
                echo ""
                if bash "${SCRIPT_DIR}/../utils/document_docker_resources.sh"; then
                    print_success "Recursos do Docker Desktop documentados com sucesso!"
                    print_detail "Arquivo atualizado: docs/system_info/docker_configuration.md"
                else
                    print_warning "Houve algum problema ao documentar os recursos"
                fi
                ;;
            15)
                # Reset do ambiente para nova rodada (containers/porta)
                bash "${SCRIPT_DIR}/../utils/reset_benchmark_environment.sh"
                ;;
            16)
                print_step "Encerrando..."
                exit 0
                ;;
            *)
                print_error "Opção inválida. Escolha 1-16."
                ;;
        esac
    done
    
    print_step "=== EXPERIMENTO CONCLUÍDO ==="
    
    # Listar diretórios criados pelos benchmarks individuais
    # Cada benchmark cria seu próprio diretório dentro de bench_results/
    print_step "Resultados salvos em diretórios individuais:"
    echo ""
    
    # Calcular janela de tempo com base na duração real do experimento
    local experiment_end_ts
    experiment_end_ts=$(date +%s)
    
    local elapsed_seconds=$((experiment_end_ts - experiment_start_ts))
    # Converter para minutos, arredondando para cima para não perder nada
    local elapsed_minutes=$(( (elapsed_seconds + 59) / 60 ))
    
    # Adicionar uma folga de segurança (ex.: +10 minutos) para cobrir variações de tempo
    local safety_margin_minutes=10
    local WINDOW_MINUTES=$((elapsed_minutes + safety_margin_minutes))
    
    # Garantir pelo menos 10 minutos de janela para execuções muito rápidas
    if [ "$WINDOW_MINUTES" -lt 10 ]; then
        WINDOW_MINUTES=10
    fi
    
    # Procurar por diretórios com padrão de timestamp do dia atual dentro da janela calculada
    local today
    today=$(date +%Y%m%d)
    local recent_dirs
    recent_dirs=$(find bench_results -maxdepth 1 -type d -name "*_${today}*" -mmin -${WINDOW_MINUTES} 2>/dev/null | sort -r)
    
    if [ -n "$recent_dirs" ]; then
        local count=0
        for dir in $recent_dirs; do
            count=$((count + 1))
            local dir_name=$(basename "$dir")
            # Verificar se o diretório não está vazio (tem pelo menos 1 arquivo além de . e ..)
            local file_count=$(find "$dir" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l | tr -d ' ')
            if [ "$file_count" -gt 0 ]; then
                print_info "  ${count}. ${dir_name} (${file_count} arquivo(s))"
            else
                print_info "  ${count}. ${dir_name} (vazio)"
            fi
        done
        echo ""
        print_info "Total: ${count} diretório(s) de benchmark encontrado(s)"
    else
        print_warning "Nenhum diretório de benchmark encontrado recentemente"
        print_detail "Verifique manualmente: ls -la bench_results/"
    fi
    
    echo ""
    print_step "Para análise estatística robusta de um benchmark específico:"
    print_info "python src/analysis/analyze_results_enhanced.py <diretório_do_benchmark> --output <diretório_do_benchmark>/enhanced_analysis"
    echo ""
    print_info "Exemplo:"
    print_info "python src/analysis/analyze_results_enhanced.py bench_results/startup_performance_20251130-004540 --output bench_results/startup_performance_20251130-004540/enhanced_analysis"
}

# Executar função principal
main "$@"
