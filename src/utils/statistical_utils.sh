#!/usr/bin/env bash

# =============================================================================
# STATISTICAL UTILITIES
# =============================================================================
#
# Funções utilitárias relacionadas a tamanho de amostra e parâmetros
# estatísticos para os experimentos de desempenho.
#
# Baseado em Raj Jain - The Art of Computer Systems Performance Analysis
# (Capítulo 13 - Sample Size, Confidence Intervals, and Tests of Hypotheses).
# =============================================================================

# -----------------------------------------------------------------------------
# calculate_min_sample_size
# -----------------------------------------------------------------------------
# Calcula o tamanho mínimo recomendado da amostra (n) para um dado nível de
# confiança, usando a regra prática de Raj Jain.
#
# Conceito:
#   Fórmula geral para tamanho de amostra:
#     n = (z_{α/2} * σ / E)^2
#   Onde:
#     - z_{α/2}: valor crítico da distribuição normal
#     - σ: desvio padrão populacional (desconhecido a priori)
#     - E: margem de erro absoluta desejada
#
# Como σ é desconhecido antes do experimento, Jain recomenda, na prática:
#   - n >= 30 observações para níveis usuais de confiança (90%, 95%, 99%)
#   - Com n >= 30 podemos usar a distribuição t de Student com boa aproximação
#
# Parâmetros:
#   $1 - Nível de confiança em formato decimal (ex: 0.95, 0.90, 0.99)
#        (atualmente não altera o valor retornado, mas é aceito para futura
#         extensão, se necessário).
#
# Retorno:
#   n_min - tamanho mínimo recomendado da amostra (inteiro)
# -----------------------------------------------------------------------------
# -----------------------------------------------------------------------------
# get_z_critical
# -----------------------------------------------------------------------------
# Retorna o valor crítico z_{α/2} para um dado nível de confiança.
#
# Referência: Raj Jain, Cap. 13 — valores críticos para IC bilateral
#   90% CI: z = 1.645  (α=0.10, α/2=0.05)  — Exemplos 13.7, 13.8, 13.9
#   95% CI: z = 1.960  (α=0.05, α/2=0.025) — Exemplos 13.9, 13.11, 13.13
#   99% CI: z = 2.576  (α=0.01, α/2=0.005) — Exemplo 13.10
#
# Parâmetros:
#   $1 - confidence — nível de confiança em formato decimal (ex: 0.95, 0.99)
#
# Retorno:
#   z — valor crítico (impresso no stdout)
# -----------------------------------------------------------------------------
get_z_critical() {
    local confidence=${1:-0.95}
    local z
    if   [ "$(echo "$confidence >= 0.99" | bc -l)" -eq 1 ]; then z=2.576
    elif [ "$(echo "$confidence >= 0.95" | bc -l)" -eq 1 ]; then z=1.96
    elif [ "$(echo "$confidence >= 0.90" | bc -l)" -eq 1 ]; then z=1.645
    else z=1.645
    fi
    echo "$z"
}

calculate_min_sample_size() {
    local confidence=${1:-0.95}

    # Valores z_{α/2} típicos (comentados apenas para referência):
    # 90%: z = 1.645
    # 95%: z = 1.96
    # 99%: z = 2.576

    # Regra prática de Raj Jain: mínimo de 30 observações
    # para permitir uso confiável da distribuição t de Student.
    local n_min=30

    echo "$n_min"
}

# -----------------------------------------------------------------------------
# calculate_required_sample_size
# -----------------------------------------------------------------------------
# Calcula o tamanho de amostra requerido para atingir uma precisão relativa r
# (por exemplo, 5%) com um nível de confiança especificado, usando a fórmula
# apresentada por Jain para a média.
#
# Fórmula (para média):
#   n = (z_{α/2} * s / (r * \bar{X}))^2
#   onde:
#     - z_{α/2}: valor crítico (normal) para o nível de confiança desejado
#     - s: desvio padrão amostral
#     - r: erro relativo permitido (por exemplo, 0.05 para 5%)
#     - \bar{X}: média amostral
#
# Parâmetros:
#   $1 - mean          (média amostral)
#   $2 - std           (desvio padrão amostral)
#   $3 - rel_error     (erro relativo desejado, ex: 0.05 = 5%)
#   $4 - confidence    (nível de confiança, ex: 0.95)
#
# Retorno:
#   n_recommended - tamanho de amostra recomendado (inteiro, já arredondado
#                   para cima e com piso mínimo de 30 observações)
# -----------------------------------------------------------------------------
calculate_required_sample_size() {
    local mean=$1
    local std=$2
    local rel_error=${3:-0.05}
    local confidence=${4:-0.95}

    # Se média ou desvio forem inválidos, retornar piso mínimo
    if [ -z "$mean" ] || [ -z "$std" ] || [ "$(echo "$mean <= 0" | bc -l)" -eq 1 ] || [ "$(echo "$std < 0" | bc -l)" -eq 1 ]; then
        echo "30"
        return
    fi

    # Mapear nível de confiança para z_{α/2}
    # Referência: Raj Jain, Cap. 13 — valores críticos para IC bilateral
    #   90% CI: z = 1.645  (α=0.10, α/2=0.05)  — Exemplos 13.7, 13.8, 13.9
    #   95% CI: z = 1.960  (α=0.05, α/2=0.025) — Exemplos 13.9, 13.11, 13.13
    #   99% CI: z = 2.576  (α=0.01, α/2=0.005) — Exemplo 13.10
    local z
    if [ "$(echo "$confidence >= 0.99" | bc -l)" -eq 1 ]; then
        z=2.576
    elif [ "$(echo "$confidence >= 0.95" | bc -l)" -eq 1 ]; then
        z=1.96
    elif [ "$(echo "$confidence >= 0.90" | bc -l)" -eq 1 ]; then
        z=1.645
    else
        # Confiança muito baixa ou não suportada explicitamente: usar 1.645 (≈ 90%)
        z=1.645
    fi

    # Erro absoluto permitido: E = r * mean
    local E
    E=$(echo "$rel_error * $mean" | bc -l)

    # Evitar divisão por zero ou E muito pequeno
    if [ "$(echo "$E <= 0" | bc -l)" -eq 1 ]; then
        echo "30"
        return
    fi

    # n = (z * s / E)^2
    local n
    n=$(echo "scale=6; ($z * $std / $E)^2" | bc -l)

    # Arredondar para cima (ceil)
    local n_int
    n_int=$(printf '%s\n' "$n" | awk '{ if ($1 <= 0) print 1; else if ($1 == int($1)) print int($1); else print int($1)+1 }')

    # Aplicar piso mínimo de 30 observações
    if [ "$n_int" -lt 30 ]; then
        n_int=30
    fi

    echo "$n_int"
}

# -----------------------------------------------------------------------------
# compute_stats_welford
# -----------------------------------------------------------------------------
# Calcula estatísticas descritivas (média, desvio padrão amostral, min, max)
# de uma coluna numérica de um CSV, usando o algoritmo online de Welford para
# o desvio padrão.
#
# Algoritmo de Welford (1962):
#   Acumula a soma dos desvios ao quadrado incrementalmente, evitando a
#   subtração de termos grandes que causa cancelamento catastrófico na
#   fórmula computacional clássica (sumsq/n - mean²).
#
#   Por iteração:
#     count++
#     delta  = x - M          (desvio em relação à média antes da atualização)
#     M     += delta / count   (média acumulada atualizada)
#     M2    += delta * (x - M) (M já atualizado; acumula Σ(xi - mean)²)
#
#   Ao final: s = sqrt(M2 / (n-1))    ← correção de Bessel (divisor n-1)
#
# Referências:
#   Welford, B.P. (1962). Technometrics, 4(3), 419-420.
#   Knuth, D.E. (1997). TAOCP Vol. 2, 3rd ed., §4.2.2, eq. (15-16).
#   Chan, T.F. et al. (1983). The American Statistician, 37(3), 242-247.
#
# Uso:
#   tail -n +2 arquivo.csv | compute_stats_welford [COLUNA] [FORMATO]
#
# Parâmetros:
#   COLUNA   — índice da coluna a processar (padrão: 2)
#   FORMATO  — string de formato printf para a saída (padrão: "%d,%d,%.2f,%.2f,%.2f,%.2f")
#              campos na ordem: iterations, valid_iterations, mean, std, min, max
#
# Saída (stdout):
#   "iterations,valid_iterations,mean,std,min,max" formatado conforme FORMATO
#   Em caso de ausência de dados: "0,0,0,0,0,0"
#
# Nota: produz desvio padrão amostral (ddof=1), consistente com np.std(ddof=1).
# -----------------------------------------------------------------------------
compute_stats_welford() {
    local col=${1:-2}
    local fmt=${2:-"%d,%d,%.2f,%.2f,%.2f,%.2f"}
    awk -F',' -v col="$col" -v fmt="$fmt" '{
        count++; delta=$col-M; M+=delta/count; M2+=delta*($col-M); sum+=$col
        if (min=="" || $col<min) min=$col
        if (max=="" || $col>max) max=$col
    } END {
        if (count>0) {
            mean=sum/count
            std=(count > 1) ? sqrt(M2/(count-1)) : 0
            printf fmt"\n", count, count, mean, std, min, max
        } else {
            printf "0,0,0,0,0,0\n"
        }
    }'
}

