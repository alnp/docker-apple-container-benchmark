# Ambiente Virtual Python - Propósito e Uso

## ⚠️ Importante: Propósito do Ambiente Python

Este ambiente virtual Python é usado **APENAS para análise dos dados coletados**, **NÃO para execução dos benchmarks**.

### O que este ambiente faz:
- ✅ **Análise estatística** dos resultados dos benchmarks
- ✅ **Geração de gráficos e visualizações**
- ✅ **Processamento de dados** coletados
- ✅ **Cálculos estatísticos** (ANOVA, intervalos de confiança, etc.)

### O que este ambiente NÃO faz:
- ❌ **NÃO executa benchmarks** - Os benchmarks são executados **DENTRO dos containers**
- ❌ **NÃO afeta os resultados** - O ambiente Python não interfere nos resultados dos benchmarks
- ❌ **NÃO roda no HOST durante benchmarks** - Apenas processa dados após a coleta

## Por que isso é importante?

### Separação de Ambientes

1. **HOST (MacBook Pro M2):**
   - Onde Docker Desktop e Apple Container rodam
   - Onde coletamos métricas do sistema (CPU, memória, I/O do host)
   - Sistema operacional: macOS

2. **CONTAINER (dentro das imagens):**
   - **Onde os benchmarks são executados** (dentro dos containers)
   - Imagens base: Alpine Linux, Nginx, etc.
   - Sistema operacional: Linux (dentro do container)
   - **Este é o ambiente que estamos comparando!**

3. **Ambiente Virtual Python:**
   - **Apenas para análise** dos dados coletados
   - Não executa benchmarks
   - Usado para scripts de análise estatística

### Garantia de Validade Científica

- ✅ Os benchmarks rodam em ambientes isolados (containers)
- ✅ O ambiente Python não interfere nos resultados
- ✅ Análise é feita post-facto, sem impacto nos experimentos
- ✅ Reprodutibilidade garantida através de dependências documentadas

## Dependências

As dependências do ambiente virtual Python estão documentadas em:
- `snapshot/python_packages.txt` - Lista completa de pacotes e versões

### Bibliotecas Principais

- **pandas**: Manipulação e análise de dados
- **numpy**: Computação numérica
- **scipy**: Estatística e análise científica
- **statsmodels**: Modelos estatísticos (ANOVA, regressão, etc.)
- **matplotlib**: Visualização de dados
- **seaborn**: Visualizações estatísticas avançadas

## Como Usar

### Ativar o ambiente virtual:
```bash
cd /Users/alessandrapereira/Desktop/Mestrado/mestrado/docker-apple-container-benchmark
source venv/bin/activate
```

### Executar análises:
```bash
# Exemplo: executar script de análise
python3 src/analysis/analyze_results_enhanced.py bench_results/[timestamp]/ --output bench_results/[timestamp]/enhanced_analysis
```

### Desativar o ambiente virtual:
```bash
deactivate
```

## Documentação Relacionada

- **Ambientes do Experimento:** `../AMBIENTES_EXPERIMENTO.md`
- **Status e Análise:** `STATUS_E_ANALISE.md`
- **Dependências Python:** `snapshot/python_packages.txt`

---

**Última atualização:** Gerado automaticamente por `collect_system_info.sh`
