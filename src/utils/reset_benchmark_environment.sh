#!/usr/bin/env bash

set -euo pipefail

# =============================================================================
# RESET BENCHMARK ENVIRONMENT
# =============================================================================
# Objetivo:
#   "Zerar" o ambiente de execução para iniciar uma nova rodada de benchmarks,
#   reduzindo a chance de falhas por:
#   - containers remanescentes (Docker / Apple Container)
#   - mapeamentos de porta presos (ex.: 8080)
#
# Importante:
#   Este script pode parar/remover TODOS os containers do Docker Desktop e do
#   Apple Container no host. Use com cuidado se você estiver rodando outros
#   serviços em containers fora do experimento.
#
# Uso:
#   bash src/utils/reset_benchmark_environment.sh
#
# Flags:
#   --force   Não pede confirmação
#   --prune   (Docker) Executa docker system prune -af (remove caches/artefatos não usados)
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common_output.sh"

enable_tag_output

FORCE=false
PRUNE=false

for arg in "$@"; do
  case "$arg" in
    --force) FORCE=true ;;
    --prune) PRUNE=true ;;
    -h|--help)
      echo "Uso: bash src/utils/reset_benchmark_environment.sh [--force] [--prune]"
      exit 0
      ;;
    *)
      print_warning "Argumento desconhecido ignorado: ${arg}"
      ;;
  esac
done

print_step "Reset do ambiente de benchmark (Docker + Apple Container)"
print_important "Atenção: isso pode parar/remover containers que não são do experimento."

if [ "$FORCE" != "true" ]; then
  echo ""
  read -r -p "Deseja continuar? (y/N): " reply
  if [[ ! "${reply}" =~ ^[Yy]$ ]]; then
    print_info "Reset cancelado."
    exit 0
  fi
fi

echo ""
print_step "1) Docker Desktop: parar e remover containers"

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  running="$(docker ps -q 2>/dev/null || true)"
  if [ -n "$running" ]; then
    print_info "Parando containers em execução (Docker)..."
    docker stop $running >/dev/null 2>&1 || true
  else
    print_info "Nenhum container em execução (Docker)."
  fi

  all_containers="$(docker ps -aq 2>/dev/null || true)"
  if [ -n "$all_containers" ]; then
    print_info "Removendo containers (Docker)..."
    docker rm -f $all_containers >/dev/null 2>&1 || true
  else
    print_info "Nenhum container para remover (Docker)."
  fi

  if [ "$PRUNE" = "true" ]; then
    print_warning "Executando docker system prune -af (remove caches/artefatos não usados)..."
    docker system prune -af >/dev/null 2>&1 || true
  fi

  print_success "Docker: reset concluído."
else
  print_warning "Docker não está disponível/rodando — pulando reset do Docker."
fi

echo ""
print_step "2) Apple Container: parar e remover containers"

if command -v container >/dev/null 2>&1; then
  # Nota: em alguns ambientes o subcomando `container ps` pode não estar disponível.
  # Usamos as opções --all, que são suportadas.
  set +e
  container stop --all >/dev/null 2>&1
  container delete --all --force >/dev/null 2>&1
  set -e
  print_success "Apple Container: reset concluído."
else
  print_warning "Apple Container CLI não encontrado — pulando reset do Apple Container."
fi

echo ""
print_step "3) Checagem rápida de porta HTTP (informativa)"

if command -v lsof >/dev/null 2>&1; then
  if lsof -nP -iTCP:8080 -sTCP:LISTEN >/dev/null 2>&1; then
    print_warning "A porta 8080 ainda está em uso por algum processo:"
    lsof -nP -iTCP:8080 -sTCP:LISTEN || true
    print_detail "Se necessário, encerre o processo acima ou use HTTP_PORT_STRATEGY=auto (padrão)."
  else
    print_success "Porta 8080 livre."
  fi
else
  print_info "lsof não disponível — pulando checagem de porta."
fi

echo ""
print_success "Ambiente pronto para iniciar nova rodada de benchmarks."

