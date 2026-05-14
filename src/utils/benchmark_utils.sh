#!/usr/bin/env bash

# =============================================================================
# BENCHMARK UTILITIES
# =============================================================================
#
# Funções utilitárias comuns para scripts de benchmark.
# Centraliza código duplicado entre os diferentes scripts de benchmark.
#
# Uso:
#   source "$(dirname "${BASH_SOURCE[0]}")/benchmark_utils.sh"
#
# Dependências:
#   - common_output.sh (deve ser carregado antes)
#   - statistical_utils.sh (para algumas funções)
# =============================================================================

# -----------------------------------------------------------------------------
# RECURSOS PADRONIZADOS (Metodologia: Raj Jain - Condições Idênticas)
# -----------------------------------------------------------------------------
# Para garantir comparação justa entre Docker Desktop e Apple Container,
# os recursos devem ser padronizados. Valores baseados nas configurações
# documentadas do Docker Desktop (Settings → Resources).
# -----------------------------------------------------------------------------
CONTAINER_STANDARD_CPUS=${CONTAINER_STANDARD_CPUS:-12}      # 12 CPUs (mesmo que Docker Desktop)
CONTAINER_STANDARD_MEMORY=${CONTAINER_STANDARD_MEMORY:-8G}   # 8 GB (mesmo que Docker Desktop)

# -----------------------------------------------------------------------------
# run_container_with_standard_resources
# -----------------------------------------------------------------------------
# Executa um container com recursos padronizados (CPUs e memória).
# Garante que Apple Container use os mesmos recursos que Docker Desktop,
# eliminando variável confundidora (ameaça T21 à validade interna).
#
# Parâmetros:
#   $1 - Runtime ("docker" ou "container")
#   $2 - Imagem do container
#   $3 - Memória customizada (opcional, formato: "8G", "512M", etc.)
#        Se não fornecido, usa CONTAINER_STANDARD_MEMORY
#   $@ - Resto dos argumentos para container run (flags, comando, etc.)
#
# Exemplo:
#   run_container_with_standard_resources "container" "alpine:3.19" "echo test"
#   run_container_with_standard_resources "container" "alpine:3.19" "2G" "sh -c 'echo test'"
#
# Notas:
#   - Docker Desktop já tem recursos limitados globalmente (Settings → Resources)
#   - Apple Container precisa de limites explícitos por container
#   - Memória customizada é útil para benchmarks específicos (ex: STREAM)
# -----------------------------------------------------------------------------
run_container_with_standard_resources() {
    local runtime=$1
    local image=$2
    shift 2
    
    if [ "$runtime" = "docker" ]; then
        # Docker Desktop já tem recursos limitados globalmente
        # Não precisa passar --cpus ou --memory (já configurado em Settings)
        docker run --rm "$image" "$@"
    elif [ "$runtime" = "container" ]; then
        # Apple Container precisa de limites explícitos
        # Verificar se primeiro argumento é memória customizada (formato: número seguido de G/M)
        local memory_flag="--memory=${CONTAINER_STANDARD_MEMORY}"
        if [ $# -gt 0 ] && [[ "$1" =~ ^[0-9]+[GM]?i?B?$ ]]; then
            memory_flag="--memory=$1"
            shift  # Remover primeiro argumento (memória)
        fi
        container run --rm --cpus="${CONTAINER_STANDARD_CPUS}" ${memory_flag} "$image" "$@"
    else
        echo "Erro: runtime inválido: $runtime" >&2
        return 1
    fi
}

# -----------------------------------------------------------------------------
# check_dependencies
# -----------------------------------------------------------------------------
# Verifica dependências obrigatórias e opcionais do sistema.
#
# Parâmetros:
#   $@ - Lista de dependências opcionais a verificar
#        Exemplos: "sysbench", "wrk", "fio"
#
# Retorna:
#   0 se todas as dependências obrigatórias estão disponíveis
#   1 se alguma dependência obrigatória está faltando (e faz exit)
#
# Dependências obrigatórias (sempre verificadas):
#   - docker
#   - container (Apple Container)
#   - python3
#
# Dependências opcionais (verificadas se fornecidas como argumentos):
#   - Qualquer comando adicional passado como parâmetro
# -----------------------------------------------------------------------------
check_dependencies() {
    local optional_deps=("$@")
    
    print_step "Verificando dependências..."
    
    # Verificar Docker (obrigatório)
    if ! command -v docker &> /dev/null; then
        print_error "Docker não encontrado"
        exit 1
    else
        if docker info &> /dev/null; then
            print_success "Docker Desktop: Rodando"
            check_docker_resources
        else
            print_warning "Docker Desktop: Instalado mas não está rodando"
            print_info "Execute: open -a Docker"
            exit 1
        fi
    fi
    
    # Verificar Apple Container (obrigatório)
    if ! command -v container &> /dev/null; then
        print_error "Apple Container não encontrado"
        exit 1
    fi
    
    # Verificar Python3 (obrigatório)
    if ! command -v python3 &> /dev/null; then
        print_warning "Python3 não encontrado (necessário para análise estatística)"
        # Não faz exit, pois alguns benchmarks podem funcionar sem análise estatística
    fi
    
    # Verificar dependências opcionais (se fornecidas)
    local optional_count=${#optional_deps[@]}
    if [ "$optional_count" -gt 0 ]; then
        for dep in "${optional_deps[@]}"; do
            if ! command -v "$dep" &> /dev/null; then
                print_warning "${dep} não encontrado"
                case "$dep" in
                    sysbench)
                        print_info "Instale com: brew install sysbench"
                        ;;
                    wrk)
                        print_info "Instale com: brew install wrk"
                        ;;
                    fio)
                        print_info "Instale com: brew install fio"
                        ;;
                esac
                # Dependências opcionais não causam exit
            else
                print_success "${dep}: Encontrado"
            fi
        done
    fi
    
    print_success "Todas as dependências encontradas"
}

# -----------------------------------------------------------------------------
# check_rosetta
# -----------------------------------------------------------------------------
# Verifica se o Rosetta está ativo (necessário para emulação x86_64 em ARM64).
#
# Retorna:
#   0 sempre (apenas informa o status)
# -----------------------------------------------------------------------------
check_rosetta() {
    print_step "Verificando Rosetta..."
    
    if [[ $(uname -m) == "arm64" ]]; then
        if ! pgrep -q oahd; then
            print_warning "Rosetta não está rodando"
            print_info "Execute: softwareupdate --install-rosetta"
        else
            print_success "Rosetta está ativo"
        fi
    else
        print_info "Sistema x86_64 - Rosetta não necessário"
    fi
}

# -----------------------------------------------------------------------------
# check_apple_container
# -----------------------------------------------------------------------------
# Verifica se o Apple Container está rodando e, opcionalmente, tenta iniciá-lo.
#
# Parâmetros:
#   $1 - "auto_start" (opcional): Se fornecido, tenta iniciar automaticamente
#                                 Se não fornecido, apenas verifica e sai em erro
#
# Retorna:
#   0 se Apple Container está rodando
#   1 se não está rodando e não foi possível iniciar (e faz exit)
# -----------------------------------------------------------------------------
check_apple_container() {
    local auto_start=${1:-}
    
    print_step "Verificando Apple Container..."
    
    if ! container system status &> /dev/null; then
        print_warning "Apple Container não está rodando"
        
        if [ "$auto_start" = "auto_start" ]; then
            print_info "Tentando iniciar automaticamente..."
            if container system start &> /dev/null; then
                sleep 2
                if container system status &> /dev/null; then
                    print_success "Apple Container: Iniciado automaticamente"
                    return 0
                else
                    print_error "Falha ao iniciar Apple Container"
                    print_info "Execute manualmente: container system start"
                    exit 1
                fi
            else
                print_error "Falha ao iniciar Apple Container automaticamente"
                print_info "Execute manualmente: container system start"
                exit 1
            fi
        else
            print_info "Execute: container system start"
            exit 1
        fi
    else
        print_success "Apple Container está ativo"
        print_info "Apple Container — CPUs: ${CONTAINER_STANDARD_CPUS} (por run, via --cpus) | RAM: ${CONTAINER_STANDARD_MEMORY} (por run, via --memory)"
    fi
}

# -----------------------------------------------------------------------------
# check_docker_resources
# -----------------------------------------------------------------------------
# Lê as configurações reais de CPU e memória do Docker Desktop via `docker info`
# e compara com os valores esperados pelo experimento (CONTAINER_STANDARD_CPUS
# e CONTAINER_STANDARD_MEMORY). Emite aviso se houver divergência significativa.
#
# Contexto metodológico:
#   A comparação Docker Desktop × Apple Container exige condições simétricas.
#   O Apple Container recebe limites explícitos via --cpus/--memory em cada run.
#   O Docker Desktop depende de configuração manual em Settings → Resources.
#   Esta função garante que essa configuração seja registrada e validada
#   programaticamente a cada execução, em vez de assumida implicitamente.
#
# Retorna:
#   0 sempre (aviso não interrompe o experimento; a decisão é do pesquisador)
# -----------------------------------------------------------------------------
check_docker_resources() {
    local expected_cpus=${CONTAINER_STANDARD_CPUS:-12}
    local expected_mem=${CONTAINER_STANDARD_MEMORY:-8G}

    # Ler valores reais do Docker Desktop
    local actual_cpus actual_mem_bytes
    actual_cpus=$(docker info --format '{{.NCPU}}' 2>/dev/null || echo "?")
    actual_mem_bytes=$(docker info --format '{{.MemTotal}}' 2>/dev/null || echo "0")

    # Converter expected_mem (ex: "8G", "4G") para bytes
    local expected_mem_bytes=0
    local mem_num mem_unit
    mem_num=$(echo "$expected_mem" | sed 's/[GgMm].*//')
    mem_unit=$(echo "$expected_mem" | sed 's/[0-9]*//' | tr '[:lower:]' '[:upper:]')
    case "$mem_unit" in
        G) expected_mem_bytes=$((mem_num * 1024 * 1024 * 1024)) ;;
        M) expected_mem_bytes=$((mem_num * 1024 * 1024)) ;;
    esac

    # Formatar memória real em GB para exibição
    local actual_mem_gb="?"
    if [ "$actual_mem_bytes" -gt 0 ] 2>/dev/null; then
        actual_mem_gb=$(echo "scale=1; $actual_mem_bytes / 1073741824" | bc -l)
    fi

    # Verificar CPUs (comparação exata)
    local cpu_ok=true
    if [ "$actual_cpus" != "?" ] && [ "$actual_cpus" != "$expected_cpus" ]; then
        cpu_ok=false
    fi

    # Verificar memória com tolerância de 10% (Docker reserva ~1-2% para overhead)
    local mem_ok=true
    if [ "$expected_mem_bytes" -gt 0 ] && [ "$actual_mem_bytes" -gt 0 ] 2>/dev/null; then
        local diff threshold
        diff=$(echo "$actual_mem_bytes - $expected_mem_bytes" | bc -l | awk '{if($1<0) print -$1; else print $1}')
        threshold=$(echo "$expected_mem_bytes * 0.10" | bc -l)
        if [ "$(echo "$diff > $threshold" | bc -l)" -eq 1 ]; then
            mem_ok=false
        fi
    fi

    # Registrar sempre — mesmo sem divergência (rastreabilidade do ambiente)
    print_info "Docker Desktop — CPUs: ${actual_cpus} (esperado: ${expected_cpus}) | RAM: ${actual_mem_gb}GB (esperado: ${expected_mem})"

    # Avisar se houver divergência
    if [ "$cpu_ok" = false ] || [ "$mem_ok" = false ]; then
        print_warning "Recursos do Docker Desktop divergem dos valores esperados pelo experimento"
        [ "$cpu_ok" = false ] && print_info "  CPUs: configurado=${actual_cpus}, esperado=${expected_cpus}"
        [ "$mem_ok" = false ] && print_info "  RAM:  configurado=${actual_mem_gb}GB, esperado=${expected_mem}"
        print_warning "Ajuste em Docker Desktop → Settings → Resources antes de prosseguir"
    else
        print_success "Recursos do Docker Desktop verificados: ${actual_cpus} CPUs, ${actual_mem_gb}GB RAM"
    fi
}

# -----------------------------------------------------------------------------
# setup_output_directory
# -----------------------------------------------------------------------------
# Cria e configura o diretório de saída para os resultados do benchmark.
#
# Parâmetros:
#   $1 - Nome do benchmark (ex: "startup_performance", "cpu_performance")
#
# Variáveis globais definidas:
#   EXPERIMENT_NAME - Nome do experimento com timestamp
#   OUTPUT_DIR - Caminho completo do diretório de saída
#
# Retorna:
#   0 sempre
# -----------------------------------------------------------------------------
setup_output_directory() {
    local benchmark_name=$1
    
    if [ -z "$benchmark_name" ]; then
        print_error "Nome do benchmark não fornecido para setup_output_directory"
        exit 1
    fi
    
    EXPERIMENT_NAME="${benchmark_name}_$(date +%Y%m%d-%H%M%S)"
    OUTPUT_DIR="bench_results/${EXPERIMENT_NAME}"
    mkdir -p "${OUTPUT_DIR}"
    
    print_info "Diretório de saída: ${OUTPUT_DIR}"
}

# -----------------------------------------------------------------------------
# get_iso_timestamp
# -----------------------------------------------------------------------------
# Gera um timestamp ISO 8601 no formato UTC.
#
# Retorna:
#   Timestamp no formato: YYYY-MM-DDTHH:MM:SS-0300
#
# Nota:
#   O timezone está fixo em -0300 (Brasil). Para timezone dinâmico, use:
#   date -u +"%Y-%m-%dT%H:%M:%S%z"
# -----------------------------------------------------------------------------
get_iso_timestamp() {
    date -u +"%Y-%m-%dT%H:%M:%S%z"
}

# -----------------------------------------------------------------------------
# check_sample_size
# -----------------------------------------------------------------------------
# Verifica se o número de iterações atende ao mínimo recomendado para o
# nível de confiança especificado (baseado em Raj Jain, Cap. 13).
#
# Parâmetros:
#   $1 - Número de iterações
#   $2 - Nível de confiança (ex: 0.95 para 95%)
#
# Retorna:
#   0 sempre (apenas emite warning se necessário)
#
# Dependências:
#   - statistical_utils.sh (calculate_min_sample_size)
# -----------------------------------------------------------------------------
check_sample_size() {
    local iterations=$1
    local confidence_level=${2:-0.95}
    
    if [ -z "$iterations" ] || ! [[ "$iterations" =~ ^[0-9]+$ ]]; then
        print_warning "Número de iterações inválido: ${iterations}"
        return 1
    fi
    
    # Verificar se statistical_utils.sh está carregado
    if ! command -v calculate_min_sample_size &> /dev/null; then
        print_warning "calculate_min_sample_size não encontrado. Carregue statistical_utils.sh"
        return 1
    fi
    
    local min_recommended=$(calculate_min_sample_size "$confidence_level")
    
    if [ "$iterations" -lt "$min_recommended" ]; then
        local conf_pct=$(echo "$confidence_level * 100" | bc -l | cut -d'.' -f1)
        print_warning "Número de iterações (${iterations}) menor que o mínimo recomendado (${min_recommended}) para ${conf_pct}% de confiança (Raj Jain, Cap. 13)"
    fi
}

# -----------------------------------------------------------------------------
# randomize_array
# -----------------------------------------------------------------------------
# Randomiza a ordem dos elementos de um array usando Fisher-Yates shuffle.
#
# ⚠️ CRÍTICO (Rigor metodológico):
# - Implementações via `sort -R` não garantem uniformidade e não suportam seed.
# - `shuf` pode não existir no macOS.
# - Para reprodutibilidade, este projeto suporta seed opcional via:
#   - RANDOMIZATION_SEED=<int>
#   - RANDOMIZATION_CONTEXT=<string> (opcional, para derivar seed por benchmark)
#
# Parâmetros:
#   $@ - Elementos do array a serem randomizados
#
# Retorna:
#   Array randomizado (via echo, deve ser capturado com $())
#
# Exemplo:
#   arr=($(randomize_array "docker" "container"))
#   # Retorna: ("container" "docker") ou ("docker" "container")
# -----------------------------------------------------------------------------
randomize_array() {
    local array=("$@")
    
    if [ ${#array[@]} -eq 0 ]; then
        echo ""
        return 0
    fi

    # Seed opcional para reprodutibilidade
    # - Se RANDOMIZATION_SEED estiver definido, derivar seed por contexto para evitar
    #   que múltiplas chamadas produzam a mesma permutação.
    # - Usamos um contador global por processo para que chamadas sucessivas tenham
    #   permutações diferentes, mas ainda determinísticas quando a seed é fixa.
    local base_seed="${RANDOMIZATION_SEED:-}"
    local ctx="${RANDOMIZATION_CONTEXT:-randomize_array}"
    if [ -z "${__RANDOMIZATION_CALL_INDEX:-}" ]; then
        __RANDOMIZATION_CALL_INDEX=0
    fi
    __RANDOMIZATION_CALL_INDEX=$((__RANDOMIZATION_CALL_INDEX + 1))
    local old_random=""

    if [ -n "$base_seed" ]; then
        # Derivar um seed determinístico (0..32767) a partir de (base_seed + contexto)
        # usando cksum (disponível no macOS).
        local derived
        derived=$(printf '%s' "${base_seed}:${ctx}:${__RANDOMIZATION_CALL_INDEX}" | cksum | awk '{print $1}' 2>/dev/null || echo "")
        if [[ "$derived" =~ ^[0-9]+$ ]]; then
            old_random=$RANDOM
            RANDOM=$((derived % 32768))
        fi
    fi

    # Fisher-Yates shuffle (uniforme)
    local i j tmp
    for ((i=${#array[@]}-1; i>0; i--)); do
        j=$((RANDOM % (i+1)))
        tmp=${array[i]}
        array[i]=${array[j]}
        array[j]=$tmp
    done

    # Restaurar RNG do bash (evitar afetar chamadas externas)
    if [ -n "$base_seed" ] && [ -n "$old_random" ]; then
        RANDOM=$old_random
    fi

    printf '%s\n' "${array[@]}"
}

# -----------------------------------------------------------------------------
# run_statistical_analysis
# -----------------------------------------------------------------------------
# Executa análise estatística robusta usando o script Python de análise.
#
# Parâmetros:
#   $1 - Diretório de saída (OUTPUT_DIR) contendo os resultados
#
# Retorna:
#   0 se a análise foi executada com sucesso
#   1 se houve erro ou o script não foi encontrado
#
# Dependências:
#   - Python 3 (venv preferido)
#   - analyze_results_enhanced.py em src/analysis/
# -----------------------------------------------------------------------------
run_statistical_analysis() {
    local output_dir=$1
    
    if [ -z "$output_dir" ]; then
        print_error "Diretório de saída não fornecido para run_statistical_analysis"
        return 1
    fi
    
    # Construir caminhos relativos ao diretório do script
    # Assumindo que benchmark_utils.sh está em src/utils/
    local utils_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    local script_dir="$(cd "$utils_dir/.." && pwd)"
    local project_root="$(cd "$script_dir/.." && pwd)"
    
    local analysis_script="${script_dir}/analysis/analyze_results_enhanced.py"
    local analysis_script_from_root="${project_root}/src/analysis/analyze_results_enhanced.py"
    
    # Detectar Python: priorizar venv, depois python3, depois python
    local python_cmd=""
    local venv_python="${project_root}/venv/bin/python"
    local venv_python3="${project_root}/venv/bin/python3"
    
    # Verificar se o Python do venv existe (pode ser link simbólico ou arquivo)
    if [ -x "$venv_python" ] && "$venv_python" -c "import pandas" 2>/dev/null; then
        python_cmd="$venv_python"
    elif [ -x "$venv_python3" ] && "$venv_python3" -c "import pandas" 2>/dev/null; then
        python_cmd="$venv_python3"
    elif command -v python3 &> /dev/null && python3 -c "import pandas" 2>/dev/null; then
        python_cmd="python3"
    elif command -v python &> /dev/null && python -c "import pandas" 2>/dev/null; then
        python_cmd="python"
    else
        print_warning "Python com pandas não encontrado."
        print_info "Instale as dependências: cd ${project_root} && source venv/bin/activate && pip install -r requirements.txt"
        print_info "Ou ative o venv: source ${project_root}/venv/bin/activate"
        return 1
    fi
    
    # Tentar diferentes caminhos possíveis para o script de análise
    local script_found=false
    local script_path=""
    
    for path in "$analysis_script" "$analysis_script_from_root" \
                "src/analysis/analyze_results_enhanced.py" \
                "analyze_results_enhanced.py"; do
        if [ -f "$path" ]; then
            script_found=true
            script_path="$path"
            break
        fi
    done
    
    if [ "$script_found" = false ]; then
        print_warning "Script de análise robusta não encontrado"
        print_info "Procurou em:"
        print_info "  • ${analysis_script}"
        print_info "  • ${analysis_script_from_root}"
        print_info "  • src/analysis/analyze_results_enhanced.py (relativo ao diretório atual)"
        print_info "  • analyze_results_enhanced.py (relativo ao diretório atual)"
        print_info ""
        print_info "Execute manualmente:"
        print_info "  ${python_cmd} <path_to_script> ${output_dir} --output ${output_dir}/enhanced_analysis"
        return 1
    fi
    
    # Executar análise em modo quiet (output compacto)
    # Usar variável de ambiente para passar modo quiet ao Python
    ANALYSIS_QUIET=1 $python_cmd "$script_path" "${output_dir}" --output "${output_dir}/enhanced_analysis" --quiet 2>&1
    
    if [ ${PIPESTATUS[0]} -eq 0 ]; then
        # Não imprimir mensagem de sucesso aqui - o script Python já imprime em modo quiet
        return 0
    else
        print_warning "Erro ao executar análise estatística"
        print_info "Verifique se o venv está ativo e as dependências estão instaladas"
        return 1
    fi
}

# -----------------------------------------------------------------------------
# require_command
# -----------------------------------------------------------------------------
# Função auxiliar para verificar se um comando existe e fazer exit se não existir.
#
# Parâmetros:
#   $1 - Nome do comando
#   $2 - Mensagem de erro (opcional)
#
# Retorna:
#   0 se o comando existe
#   1 se não existe (e faz exit)
# -----------------------------------------------------------------------------
require_command() {
    local cmd=$1
    local error_msg=${2:-"Comando ${cmd} não encontrado"}
    
    if ! command -v "$cmd" &> /dev/null; then
        print_error "$error_msg"
        exit 1
    fi
}

# -----------------------------------------------------------------------------
# check_optional_command
# -----------------------------------------------------------------------------
# Função auxiliar para verificar se um comando opcional existe.
#
# Parâmetros:
#   $1 - Nome do comando
#
# Retorna:
#   0 se o comando existe
#   1 se não existe (não faz exit)
# -----------------------------------------------------------------------------
check_optional_command() {
    local cmd=$1
    
    if command -v "$cmd" &> /dev/null; then
        return 0
    else
        return 1
    fi
}

# =============================================================================
# FASE 3: SISTEMA DE VALIDAÇÃO DE PARÂMETROS
# =============================================================================

# -----------------------------------------------------------------------------
# validate_positive_integer
# -----------------------------------------------------------------------------
# Valida se um valor é um inteiro positivo.
#
# Parâmetros:
#   $1 - Valor a validar
#   $2 - Valor padrão (se inválido)
#   $3 - Nome do parâmetro (para mensagens de erro)
#
# Retorna:
#   Imprime o valor validado (ou padrão) e retorna 0
#   Retorna 1 se o valor não pode ser validado
# -----------------------------------------------------------------------------
validate_positive_integer() {
    local value=$1
    local default=$2
    local param_name=${3:-"parâmetro"}
    
    # Se vazio, usar padrão
    if [ -z "$value" ]; then
        echo "$default"
        return 0
    fi
    
    # Verificar se é um número inteiro positivo
    if [[ "$value" =~ ^[0-9]+$ ]] && [ "$value" -gt 0 ]; then
        echo "$value"
        return 0
    else
        print_warning "⚠️  Valor inválido para ${param_name}: '${value}'. Usando padrão: ${default}" >&2
        echo "$default"
        return 1
    fi
}

# -----------------------------------------------------------------------------
# validate_float_in_range
# -----------------------------------------------------------------------------
# Valida se um valor é um float dentro de um intervalo.
#
# Parâmetros:
#   $1 - Valor a validar
#   $2 - Valor padrão (se inválido)
#   $3 - Valor mínimo (inclusive)
#   $4 - Valor máximo (inclusive)
#   $5 - Nome do parâmetro (para mensagens de erro)
#
# Retorna:
#   Imprime o valor validado (ou padrão) e retorna 0
#   Retorna 1 se o valor não pode ser validado
# -----------------------------------------------------------------------------
validate_float_in_range() {
    local value=$1
    local default=$2
    local min=$3
    local max=$4
    local param_name=${5:-"parâmetro"}
    
    # Se vazio, usar padrão
    if [ -z "$value" ]; then
        echo "$default"
        return 0
    fi
    
    # Verificar se é um número (inteiro ou float)
    if [[ "$value" =~ ^[0-9]+\.?[0-9]*$ ]] || [[ "$value" =~ ^\.[0-9]+$ ]]; then
        # Verificar se está no intervalo
        local is_valid
        is_valid=$(echo "$value >= $min && $value <= $max" | bc -l 2>/dev/null || echo "0")
        if [ "$is_valid" = "1" ]; then
            echo "$value"
            return 0
        else
            print_warning "⚠️  Valor fora do intervalo para ${param_name}: '${value}' (deve estar entre ${min} e ${max}). Usando padrão: ${default}" >&2
            echo "$default"
            return 1
        fi
    else
        print_warning "⚠️  Valor inválido para ${param_name}: '${value}' (deve ser um número). Usando padrão: ${default}" >&2
        echo "$default"
        return 1
    fi
}

# -----------------------------------------------------------------------------
# validate_boolean
# -----------------------------------------------------------------------------
# Valida se um valor é um booleano (true/false).
#
# Parâmetros:
#   $1 - Valor a validar
#   $2 - Valor padrão (se inválido)
#   $3 - Nome do parâmetro (para mensagens de erro)
#
# Retorna:
#   Imprime o valor validado (ou padrão) e retorna 0
#   Retorna 1 se o valor não pode ser validado
# -----------------------------------------------------------------------------
validate_boolean() {
    local value=$1
    local default=$2
    local param_name=${3:-"parâmetro"}
    
    # Se vazio, usar padrão
    if [ -z "$value" ]; then
        echo "$default"
        return 0
    fi
    
    # Converter para lowercase
    local value_lower
    value_lower=$(echo "$value" | tr '[:upper:]' '[:lower:]')
    
    # Verificar se é true ou false
    if [ "$value_lower" = "true" ] || [ "$value_lower" = "false" ]; then
        echo "$value_lower"
        return 0
    else
        print_warning "⚠️  Valor inválido para ${param_name}: '${value}' (deve ser 'true' ou 'false'). Usando padrão: ${default}" >&2
        echo "$default"
        return 1
    fi
}

# =============================================================================
# FASE 3: SISTEMA DE LOGGING ESTRUTURADO
# =============================================================================

# Nível de logging (DEBUG, INFO, WARNING, ERROR)
# Controlado via variável de ambiente LOG_LEVEL ou padrão INFO
LOG_LEVEL=${LOG_LEVEL:-INFO}

# Função auxiliar para verificar se um nível de log deve ser exibido
_should_log() {
    local level=$1
    
    case "$LOG_LEVEL" in
        DEBUG)
            return 0  # DEBUG mostra tudo
            ;;
        INFO)
            case "$level" in
                DEBUG) return 1 ;;
                *) return 0 ;;
            esac
            ;;
        WARNING)
            case "$level" in
                DEBUG|INFO) return 1 ;;
                *) return 0 ;;
            esac
            ;;
        ERROR)
            [ "$level" = "ERROR" ] && return 0 || return 1
            ;;
        *)
            return 0  # Padrão: mostrar tudo
            ;;
    esac
}

# -----------------------------------------------------------------------------
# log_debug
# -----------------------------------------------------------------------------
# Registra uma mensagem de debug (apenas se LOG_LEVEL=DEBUG).
#
# Parâmetros:
#   $1 - Mensagem a registrar
#   $@ - Argumentos adicionais (opcional)
# -----------------------------------------------------------------------------
log_debug() {
    if _should_log "DEBUG"; then
        echo -e "${CYAN}[DEBUG]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $*" >&2
    fi
}

# -----------------------------------------------------------------------------
# log_info
# -----------------------------------------------------------------------------
# Registra uma mensagem informativa.
#
# Parâmetros:
#   $1 - Mensagem a registrar
#   $@ - Argumentos adicionais (opcional)
# -----------------------------------------------------------------------------
log_info() {
    if _should_log "INFO"; then
        echo -e "${BLUE}[INFO]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $*" >&2
    fi
}

# -----------------------------------------------------------------------------
# log_warning
# -----------------------------------------------------------------------------
# Registra uma mensagem de aviso.
#
# Parâmetros:
#   $1 - Mensagem a registrar
#   $@ - Argumentos adicionais (opcional)
# -----------------------------------------------------------------------------
log_warning() {
    if _should_log "WARNING"; then
        echo -e "${YELLOW}[WARNING]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $*" >&2
    fi
}

# -----------------------------------------------------------------------------
# log_error
# -----------------------------------------------------------------------------
# Registra uma mensagem de erro.
#
# Parâmetros:
#   $1 - Mensagem a registrar
#   $@ - Argumentos adicionais (opcional)
# -----------------------------------------------------------------------------
log_error() {
    if _should_log "ERROR"; then
        echo -e "${RED}[ERROR]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $*" >&2
    fi
}

# -----------------------------------------------------------------------------
# log_to_file
# -----------------------------------------------------------------------------
# Registra uma mensagem em um arquivo de log.
#
# Parâmetros:
#   $1 - Arquivo de log
#   $2 - Nível de log (DEBUG, INFO, WARNING, ERROR)
#   $3 - Mensagem
#   $@ - Argumentos adicionais (opcional)
# -----------------------------------------------------------------------------
log_to_file() {
    local log_file=$1
    local level=$2
    shift 2
    local message="$*"
    
    # Criar diretório do log se não existir
    local log_dir
    log_dir=$(dirname "$log_file")
    if [ ! -d "$log_dir" ]; then
        mkdir -p "$log_dir"
    fi
    
    # Registrar no arquivo
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [$level] $message" >> "$log_file"
}

