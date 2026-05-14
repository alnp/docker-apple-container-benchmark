#!/usr/bin/env bash

set -euo pipefail

# =============================================================================
# MONITOR SYSTEM LOAD
# =============================================================================
# Script para monitorar carga do sistema (CPU/Memória) antes de cada iteração
# dos benchmarks, mitigando a ameaça T4 (carga externa interferindo nos testes).
#
# Uso:
#   src/utils/monitor_system_load.sh >> "${OUTPUT_DIR}/system_load_log.csv"
#   - exit 0: carga dentro dos thresholds (OK)
#   - exit 1: carga acima de pelo menos um threshold (HIGH)
#
# Métricas coletadas:
#   - timestamp (UTC, ISO 8601)
#   - cpu_percent (média por core, 0-100)
#   - mem_percent (RAM usada, 0-100)
#   - status (OK | HIGH_CPU | HIGH_MEM | HIGH_CPU_MEM)
#
# Thresholds (podem ser sobrescritos via variáveis de ambiente):
#   CPU_THRESHOLD (padrão: 20.0)
#   MEM_THRESHOLD (padrão: 80.0)
# =============================================================================

CPU_THRESHOLD=${CPU_THRESHOLD:-20.0}
MEM_THRESHOLD=${MEM_THRESHOLD:-80.0}

# Função auxiliar para obter timestamp em UTC (ISO 8601)
get_iso_timestamp_utc() {
    date -u +"%Y-%m-%dT%H:%M:%S%z"
}

# Função para medir uso de CPU médio por core (%)
get_cpu_usage() {
    # Soma %CPU de todos os processos
    local total_cpu
    total_cpu=$(ps -A -o %cpu= 2>/dev/null | awk '{s+=$1} END {if (NR>0) printf "%.1f", s; else print "0.0"}')
    
    # Número de CPUs lógicos
    local cores
    cores=$(sysctl -n hw.ncpu 2>/dev/null || echo 1)
    
    # Normalizar para 0-100 por core
    # Em macOS, a soma de %cpu pode passar de 100 em sistemas multi-core
    local cpu_per_core
    cpu_per_core=$(echo "$total_cpu / $cores" | bc -l 2>/dev/null | awk '{printf "%.1f", $1}')
    
    echo "$cpu_per_core"
}

# Função para medir uso de memória (%)
get_mem_usage() {
    # Usar vm_stat para obter estatísticas de memória
    local vm_output page_size free_pages active_pages inactive_pages speculative_pages wired_pages
    
    vm_output=$(vm_stat 2>/dev/null || true)
    
    # Se vm_stat falhar, retorna 0.0 para evitar quebra
    if [ -z "$vm_output" ]; then
        echo "0.0"
        return 0
    fi
    
    page_size=$(echo "$vm_output" | head -1 | awk '{print $8}' | tr -d '.')
    free_pages=$(echo "$vm_output" | awk '/Pages free/ {gsub("\\.","",$3); print $3}')
    active_pages=$(echo "$vm_output" | awk '/Pages active/ {gsub("\\.","",$3); print $3}')
    inactive_pages=$(echo "$vm_output" | awk '/Pages inactive/ {gsub("\\.","",$3); print $3}')
    speculative_pages=$(echo "$vm_output" | awk '/Pages speculative/ {gsub("\\.","",$3); print $3}')
    wired_pages=$(echo "$vm_output" | awk '/Pages wired down/ {gsub("\\.","",$4); print $4}')
    # Páginas ocupadas pelo compressor de memória (swap em RAM — Apple Silicon).
    # Omitir essas páginas subestimava a pressão real de memória em ~10 p.p.
    compressed_pages=$(echo "$vm_output" | awk '/Pages occupied by compressor/ {gsub("\\.","",$5); print $5}')
    compressed_pages=${compressed_pages:-0}

    # Total: toda RAM física gerenciada pelo kernel
    # Usado: páginas ativas + wired + comprimidas (todas ocupam RAM real)
    local total_pages used_pages
    total_pages=$((free_pages + active_pages + inactive_pages + speculative_pages + wired_pages + compressed_pages))
    used_pages=$((active_pages + wired_pages + compressed_pages))
    
    if [ "$total_pages" -le 0 ]; then
        echo "0.0"
        return 0
    fi
    
    local mem_pct
    mem_pct=$(echo "$used_pages * 100 / $total_pages" | bc -l 2>/dev/null | awk '{printf "%.1f", $1}')
    
    echo "$mem_pct"
}

main() {
    local timestamp
    timestamp=$(get_iso_timestamp_utc)
    
    local cpu_usage mem_usage
    cpu_usage=$(get_cpu_usage)
    mem_usage=$(get_mem_usage)
    
    # Avaliar thresholds (float comparison via bc)
    local status="OK"
    local cpu_high=0
    local mem_high=0
    
    if [ "$(echo "$cpu_usage > $CPU_THRESHOLD" | bc -l 2>/dev/null)" -eq 1 ]; then
        cpu_high=1
    fi
    
    if [ "$(echo "$mem_usage > $MEM_THRESHOLD" | bc -l 2>/dev/null)" -eq 1 ]; then
        mem_high=1
    fi
    
    if [ "$cpu_high" -eq 1 ] && [ "$mem_high" -eq 1 ]; then
        status="HIGH_CPU_MEM"
    elif [ "$cpu_high" -eq 1 ]; then
        status="HIGH_CPU"
    elif [ "$mem_high" -eq 1 ]; then
        status="HIGH_MEM"
    else
        status="OK"
    fi
    
    # Imprimir linha CSV (stdout)
    # Formato: timestamp,cpu_percent,mem_percent,status
    echo "${timestamp},${cpu_usage},${mem_usage},${status}"
    
    # Código de saída baseado no status
    if [ "$status" = "OK" ]; then
        exit 0
    else
        exit 1
    fi
}

main "$@"


