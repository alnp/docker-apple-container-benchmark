#!/bin/bash

# =============================================================================
# COMMON OUTPUT FUNCTIONS
# =============================================================================
# Funções comuns de output para scripts do projeto
# Uso: source "$(dirname "${BASH_SOURCE[0]}")/common_output.sh"
# 
# Para usar estilo com emojis (padrão para benchmarks):
#   enable_emoji_output
#   ou definir variável de ambiente: OUTPUT_STYLE=emoji
# =============================================================================

# Cores ANSI para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Estilo de output (pode ser "tag" ou "emoji")
# Controlado via variável de ambiente OUTPUT_STYLE ou função enable_emoji_output()
OUTPUT_STYLE=${OUTPUT_STYLE:-tag}

# Função para habilitar estilo com emojis
enable_emoji_output() {
    OUTPUT_STYLE="emoji"
}

# Função para habilitar estilo com tags (padrão)
enable_tag_output() {
    OUTPUT_STYLE="tag"
}

# Funções de output padronizadas
# Formato: [TAG] mensagem (padrão para scripts técnicos)
# ou com emojis se OUTPUT_STYLE=emoji
# NOTA: As funções já adicionam emojis, então NÃO inclua emojis na mensagem passada

# Função auxiliar para remover emojis duplicados da mensagem
_clean_message() {
    local msg="$1"
    # Remove TODOS os emojis do início da mensagem (incluindo múltiplos emojis consecutivos)
    # Lista de emojis comuns usados no projeto
    local emoji_pattern="(✅|⚠️|ℹ️|❌|🔬|🚀|📊|💻|🧠|🌐|💾|📋|🧪|🧮|✓|⚠|🔍|📝|🎯|⚡|🔧|📦|🔄|⏱️|📈|📉|🎉|💡|🔒|🔓|🛠️|📌|📍|🎨|🌟|⭐|💫|🔥|💯|🎊|🎁|🎈|🎀|🎪|🎭|🎬|🎮|🎲|🎰|🎸|🎺|🎻|🎤|🎧)"
    # Remove emojis repetidos no início (com espaços opcionais entre eles)
    while echo "$msg" | grep -qE "^[[:space:]]*${emoji_pattern}[[:space:]]*"; do
        msg=$(echo "$msg" | sed -E "s/^[[:space:]]*${emoji_pattern}[[:space:]]*//")
    done
    # Remove espaços iniciais restantes
    echo "$msg" | sed -E 's/^[[:space:]]+//'
}

print_info() {
    local msg=$(_clean_message "$1")
    if [ "$OUTPUT_STYLE" = "emoji" ]; then
        echo -e "${BLUE}ℹ️  ${msg}${NC}"
    else
        echo -e "${BLUE}[INFO]${NC} ${msg}"
    fi
}

print_success() {
    local msg=$(_clean_message "$1")
    if [ "$OUTPUT_STYLE" = "emoji" ]; then
        echo -e "${GREEN}✅ ${msg}${NC}"
    else
        echo -e "${GREEN}[SUCCESS]${NC} ${msg}"
    fi
}

print_warning() {
    local msg=$(_clean_message "$1")
    if [ "$OUTPUT_STYLE" = "emoji" ]; then
        echo -e "${YELLOW}⚠️  ${msg}${NC}"
    else
        echo -e "${YELLOW}[WARNING]${NC} ${msg}"
    fi
}

print_error() {
    local msg=$(_clean_message "$1")
    if [ "$OUTPUT_STYLE" = "emoji" ]; then
        echo -e "${RED}❌ ${msg}${NC}"
    else
        echo -e "${RED}[ERROR]${NC} ${msg}"
    fi
}

# Funções para hierarquia visual melhorada
# Nível 1: Crítico - Erros que impedem execução
print_critical() {
    local msg=$(_clean_message "$1")
    echo ""
    if [ "$OUTPUT_STYLE" = "emoji" ]; then
        echo -e "${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
        echo -e "${RED}❌ CRÍTICO: ${msg}${NC}"
        echo -e "${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    else
        echo -e "${RED}[CRITICAL]${NC} ${msg}"
    fi
    echo ""
}

# Nível 2: Importante - Avisos que requerem atenção
print_important() {
    local msg=$(_clean_message "$1")
    if [ "$OUTPUT_STYLE" = "emoji" ]; then
        echo -e "${YELLOW}⚠️  IMPORTANTE: ${msg}${NC}"
    else
        echo -e "${YELLOW}[IMPORTANT]${NC} ${msg}"
    fi
}

# Nível 3: Informativo - Informações gerais (sem emoji, apenas cor)
print_info_plain() {
    local msg=$(_clean_message "$1")
    if [ "$OUTPUT_STYLE" = "emoji" ]; then
        echo -e "${BLUE}   ${msg}${NC}"
    else
        echo -e "${BLUE}[INFO]${NC} ${msg}"
    fi
}

# Nível 4: Sucesso - Confirmações (já existe print_success)
# Nível 5: Detalhes - Informações secundárias com indentação
print_detail() {
    local msg=$(_clean_message "$1")
    if [ "$OUTPUT_STYLE" = "emoji" ]; then
        echo -e "${CYAN}    → ${msg}${NC}"
    else
        echo -e "${CYAN}[DETAIL]${NC} ${msg}"
    fi
}

print_step() {
    local msg=$(_clean_message "$1")
    if [ "$OUTPUT_STYLE" = "emoji" ]; then
        echo -e "${PURPLE}🔹 ${msg}${NC}"
    else
        echo -e "${PURPLE}[STEP]${NC} ${msg}"
    fi
}

# Função para separador visual
print_separator() {
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
}

# Função para header de benchmark
print_benchmark_header() {
    local benchmark_num=$1
    local total=$2
    local benchmark_name=$3
    local mode=${4:-""}  # Opcional: "validação", etc.
    
    print_separator
    if [ -n "$mode" ]; then
        # Construir título sem emoji para cálculo de tamanho
        local title_no_emoji="BENCHMARK ${benchmark_num}/${total}: ${benchmark_name} (${mode})"
        local title_with_emoji="🚀 BENCHMARK ${benchmark_num}/${total}: ${benchmark_name} (${mode})"
        # Calcular tamanho visual (emoji conta como 2 caracteres visuais)
        local title_len=$((${#title_no_emoji} + 2))  # +2 para o emoji 🚀
        local box_width=66
        local padding=$(( (box_width - title_len) / 2 ))
        local spaces=""
        for ((i=0; i<padding; i++)); do
            spaces="${spaces} "
        done
        # Ajustar se necessário para garantir que a linha tenha exatamente box_width caracteres
        local right_padding=$((box_width - title_len - padding))
        local right_spaces=""
        for ((i=0; i<right_padding; i++)); do
            right_spaces="${right_spaces} "
        done
        echo "╔════════════════════════════════════════════════════════════════════════╗"
        echo "║${spaces}${title_with_emoji}${right_spaces}║"
        echo "╚════════════════════════════════════════════════════════════════════════╝"
    else
        # Construir título sem emoji para cálculo de tamanho
        local title_no_emoji="BENCHMARK ${benchmark_num}/${total}: ${benchmark_name}"
        local title_with_emoji="🚀 BENCHMARK ${benchmark_num}/${total}: ${benchmark_name}"
        # Calcular tamanho visual (emoji conta como 2 caracteres visuais)
        local title_len=$((${#title_no_emoji} + 2))  # +2 para o emoji 🚀
        local box_width=66
        local padding=$(( (box_width - title_len) / 2 ))
        local spaces=""
        for ((i=0; i<padding; i++)); do
            spaces="${spaces} "
        done
        # Ajustar se necessário para garantir que a linha tenha exatamente box_width caracteres
        local right_padding=$((box_width - title_len - padding))
        local right_spaces=""
        for ((i=0; i<right_padding; i++)); do
            right_spaces="${right_spaces} "
        done
        echo "╔════════════════════════════════════════════════════════════════════════╗"
        echo "║${spaces}${title_with_emoji}${right_spaces}║"
        echo "╚════════════════════════════════════════════════════════════════════════╝"
    fi
    echo ""
}

# Função para indicador de progresso
print_progress() {
    local current=$1
    local total=$2
    
    # Calcular porcentagem
    local percent=$((current * 100 / total))
    
    # Criar barra de progresso (20 caracteres)
    local filled=$((current * 20 / total))
    local empty=$((20 - filled))
    
    local bar=""
    for ((i=0; i<filled; i++)); do
        bar="${bar}█"
    done
    for ((i=0; i<empty; i++)); do
        bar="${bar}░"
    done
    
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  📊 PROGRESSO: [${bar}] ${current}/${total} benchmarks concluídos (${percent}%)"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
}
