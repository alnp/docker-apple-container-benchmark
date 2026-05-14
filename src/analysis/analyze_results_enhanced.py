#!/usr/bin/env python3
"""
Script de análise estatística robusta para benchmark Docker vs Apple Container
Para experimento de mestrado - Análise estatística com rigor metodológico
"""

import pandas as pd
import numpy as np
import matplotlib.pyplot as plt
import seaborn as sns
from scipy import stats
from scipy.stats import mannwhitneyu, kruskal, levene, shapiro, normaltest, anderson
from statsmodels.stats.multitest import multipletests
from statsmodels.stats.power import TTestIndPower, TTestPower
# from statsmodels.stats.contingency import chi2_contingency  # Not needed for this analysis
import argparse
import os
import sys
from pathlib import Path
import warnings
import logging
from typing import Dict, Any, Optional, Tuple, List
warnings.filterwarnings('ignore')

# Importar função de análise de tamanho de amostra (Raj Jain)
# A importação será feita dinamicamente na função validate_methodological_rigor
# para evitar problemas se o módulo não estiver disponível
JAIN_ANALYSIS_AVAILABLE = None  # Será definido na primeira chamada

# Configurar logging básico (será reconfigurado no main com diretório de saída)
# Por padrão, não enviar logs para stdout (apenas para arquivo)
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s',
    handlers=[]  # Sem handlers por padrão - será configurado em setup_logging
)
logger = logging.getLogger(__name__)

def setup_logging(output_dir, quiet=False):
    """Configura logging com arquivo no diretório de saída
    
    Args:
        output_dir: Diretório onde salvar o arquivo de log
        quiet: Se True, não envia logs para stdout (apenas arquivo)
    """
    log_file = os.path.join(output_dir, 'analysis.log')
    file_handler = logging.FileHandler(log_file, encoding='utf-8')
    file_handler.setLevel(logging.DEBUG)
    file_formatter = logging.Formatter('%(asctime)s - %(name)s - %(levelname)s - %(message)s')
    file_handler.setFormatter(file_formatter)
    logger.addHandler(file_handler)
    
    # Apenas adicionar handler para stdout se não estiver em modo quiet
    if not quiet:
        stdout_handler = logging.StreamHandler(sys.stdout)
        stdout_handler.setLevel(logging.WARNING)  # Apenas warnings e erros no stdout
        stdout_handler.setFormatter(logging.Formatter('%(levelname)s: %(message)s'))
        logger.addHandler(stdout_handler)
    
    logger.info(f"Logging configurado. Arquivo de log: {log_file}")

def load_data(base_dir, quiet=False):
    """Carrega todos os CSVs de resultados
    
    Args:
        base_dir: Diretório base onde estão os CSVs
        quiet: Se True, não imprime mensagens de carregamento
    """
    data = {}
    
    csv_files = {
        'main': 'results_main.csv',
        'sysbench': 'results_sysbench.csv', 
        'fs': 'results_fs.csv',
        'wrk': 'results_wrk.csv',
        'fio': 'results_fio.csv',
        'stream': 'results_stream.csv',
        'math': 'results_math.csv'
    }
    
    for key, filename in csv_files.items():
        filepath = os.path.join(base_dir, filename)
        if os.path.exists(filepath):
            try:
                data[key] = pd.read_csv(filepath)
                # Normalizar schemas históricos vs atuais para evitar quebra da análise.
                # run_experiment.sh (histórico) usa colunas diferentes em sysbench e wrk.
                if key == 'sysbench' and 'test' not in data[key].columns and 'test_type' in data[key].columns:
                    data[key] = data[key].rename(columns={'test_type': 'test'})
                if key == 'wrk':
                    if 'test' not in data[key].columns and 'url' in data[key].columns:
                        # Para análise por cenário, tratar a URL como "test".
                        data[key] = data[key].rename(columns={'url': 'test'})
                    # Garantir colunas esperadas por alguns relatórios/plots
                    if 'threads' not in data[key].columns:
                        data[key]['threads'] = np.nan
                    if 'connections' not in data[key].columns:
                        data[key]['connections'] = np.nan
                logger.info(f"Carregado {filename}: {len(data[key])} registros")
                if not quiet:
                    print(f"✓ Carregado {filename}: {len(data[key])} registros")
            except pd.errors.EmptyDataError:
                logger.warning(f"Arquivo {filename} está vazio")
                if not quiet:
                    print(f"⚠ Arquivo vazio: {filename}")
            except pd.errors.ParserError as e:
                logger.error(f"Erro ao fazer parse do arquivo {filename}: {e}")
                if not quiet:
                    print(f"⚠ Erro ao ler {filename}: arquivo corrompido ou formato inválido")
            except PermissionError as e:
                logger.error(f"Sem permissão para ler o arquivo {filename}: {e}")
                if not quiet:
                    print(f"⚠ Sem permissão para ler {filename}")
            except Exception as e:
                logger.error(f"Erro inesperado ao carregar {filename}: {type(e).__name__}: {e}", exc_info=True)
                if not quiet:
                    print(f"⚠ Erro ao carregar {filename}: {e}")
        else:
            logger.debug(f"Arquivo não encontrado: {filename} (esperado em {filepath})")
            if not quiet:
                print(f"⚠ Arquivo não encontrado: {filename}")
    
    return data

def validate_methodological_rigor(data, min_iterations=30, min_valid=25, compact=False, 
                                   desired_precision_percent=5.0, confidence_level=0.95):
    """
    Valida rigor metodológico dos dados coletados
    Verifica tamanho de amostra, qualidade dos dados e poder estatístico
    
    Usa metodologia de Raj Jain (Cap. 13) para calcular dinamicamente o número
    necessário de replicações baseado na variabilidade dos dados.
    
    Args:
        data: Dicionário com DataFrames dos dados
        min_iterations: Número mínimo recomendado de iterações (fallback se Jain não disponível)
        min_valid: Número mínimo aceitável de iterações (fallback se Jain não disponível)
        compact: Se True, mostra apenas resumo compacto
        desired_precision_percent: Precisão relativa desejada em % (padrão: 5.0%)
        confidence_level: Nível de confiança (padrão: 0.95 = 95%)
    """
    global JAIN_ANALYSIS_AVAILABLE
    
    # Tentar importar função de Jain na primeira chamada
    if JAIN_ANALYSIS_AVAILABLE is None:
        try:
            # Tentar importar do mesmo diretório
            import sys
            import os
            current_dir = os.path.dirname(os.path.abspath(__file__))
            if current_dir not in sys.path:
                sys.path.insert(0, current_dir)
            from sample_size_analysis import calculate_required_replications
            JAIN_ANALYSIS_AVAILABLE = True
            # Armazenar função globalmente para reutilização
            validate_methodological_rigor._calculate_required_replications = calculate_required_replications
        except ImportError:
            JAIN_ANALYSIS_AVAILABLE = False
            logger.debug("Módulo sample_size_analysis não disponível. Usando valores padrão para validação.")
    
    if not compact:
        print("\n" + "="*70)
        print("🔬 VALIDAÇÃO DE RIGOR METODOLÓGICO")
        print("="*70)
    
    issues = []
    warnings = []
    
    # Configurações de rigor
    MIN_ITERATIONS_RECOMMENDED = min_iterations  # Fallback se Jain não disponível
    MIN_ITERATIONS_ACCEPTABLE = min_valid  # Fallback se Jain não disponível
    MAX_CV_PERCENT = 10.0  # Coeficiente de variação máximo recomendado
    MAX_OUTLIER_PERCENT = 20.0  # Percentual máximo de outliers (ver Cap. 3, subsec:metodo_outliers)
    
    # Armazenar resultados de análise de Jain para resumo
    jain_results = []
    
    # Validar cada conjunto de dados
    for data_key, df in data.items():
        if df.empty:
            continue
        
        if not compact:
            print(f"\n📊 Analisando: {data_key}")
        
        # Determinar colunas de agrupamento e métrica
        if 'tool' in df.columns and 'scenario' in df.columns:
            group_cols = ['tool', 'scenario']
            metric_col = 'value' if 'value' in df.columns else df.select_dtypes(include=[np.number]).columns[0]
        elif 'tool' in df.columns and 'test' in df.columns:
            group_cols = ['tool', 'test']
            metric_col = 'value' if 'value' in df.columns else df.select_dtypes(include=[np.number]).columns[0]
        else:
            # Tentar identificar colunas de agrupamento
            if 'tool' in df.columns:
                group_cols = ['tool']
                metric_col = 'value' if 'value' in df.columns else df.select_dtypes(include=[np.number]).columns[0]
            else:
                if not compact:
                    print(f"   ⚠️  Estrutura de dados não reconhecida, pulando validação")
                continue

        # Se houver múltiplos níveis de threads, isso define cenários distintos (ex.: sysbench 1t vs 2t, STREAM Copy 1t vs 2t).
        # Agrupar sem threads mistura workloads diferentes e distorce a validação.
        # Da mesma forma, se houver múltiplas métricas (ex.: math tem time_seconds e throughput_digits_per_sec),
        # misturá-las produz grupos com unidades incompatíveis.
        try:
            if 'threads' in df.columns and 'threads' not in group_cols:
                threads_unique = df['threads'].dropna().unique()
                if len(threads_unique) > 1:
                    group_cols = group_cols + ['threads']
            if 'metric' in df.columns and 'metric' not in group_cols:
                metrics_unique = df['metric'].dropna().unique()
                if len(metrics_unique) > 1:
                    group_cols = group_cols + ['metric']
        except Exception:
            pass
        
        # Validar cada grupo
        for group_name, group_df in df.groupby(group_cols):
            values = pd.to_numeric(group_df[metric_col], errors='coerce')
            values = values.dropna()
            
            if len(values) == 0:
                continue
            
            n = len(values)
            runtime = group_name[0] if isinstance(group_name, tuple) else group_name
            scenario = group_name[1] if isinstance(group_name, tuple) and len(group_name) > 1 else "N/A"
            
            if not compact:
                print(f"\n   🔬 {runtime} - {scenario}:")
                print(f"      Iterações: {n}")
            
            # 1. Validar tamanho da amostra usando metodologia de Raj Jain (se disponível)
            required_n = None
            jain_sufficient = None
            
            if JAIN_ANALYSIS_AVAILABLE and n >= 2:
                # Calcular número necessário usando metodologia de Jain
                try:
                    calculate_required_replications = validate_methodological_rigor._calculate_required_replications
                    jain_result = calculate_required_replications(
                        values,
                        desired_precision_percent=desired_precision_percent,
                        confidence_level=confidence_level,
                        use_t_distribution=True
                    )
                    
                    if 'error' not in jain_result:
                        required_n = jain_result['required_replications']
                        jain_sufficient = jain_result['sufficient']
                        
                        # Armazenar para resumo
                        jain_results.append({
                            'data_key': data_key,
                            'runtime': runtime,
                            'scenario': scenario,
                            'current_n': n,
                            'required_n': required_n,
                            'sufficient': jain_sufficient,
                            'cv': jain_result.get('sample_cv', np.nan),
                            'margin_error_percent': jain_result.get('margin_of_error_percent', np.nan)
                        })
                        
                        if not compact:
                            print(f"      📊 Jain (Raj Jain, Cap. 13):")
                            print(f"         Requerido: {required_n} iterações (precisão ±{desired_precision_percent}%, confiança {confidence_level*100:.0f}%)")
                            print(f"         Margem de erro atual: ±{jain_result.get('margin_of_error_percent', np.nan):.2f}%")
                        
                        # Validar usando valor calculado por Jain
                        if not jain_sufficient:
                            issues.append(f"{data_key} - {runtime} {scenario}: {n} iterações (Jain requer ao menos {required_n} para precisão ±{desired_precision_percent}%)")
                            if not compact:
                                print(f"      ⚠️  {n} iterações insuficientes (Jain requer ao menos {required_n})")
                        elif n < MIN_ITERATIONS_RECOMMENDED:
                            warnings.append(f"{data_key} - {runtime} {scenario}: {n} iterações (Jain OK, mas abaixo do recomendado geral: {MIN_ITERATIONS_RECOMMENDED})")
                            if not compact:
                                print(f"      ⚠️  {n} iterações abaixo do recomendado geral ({MIN_ITERATIONS_RECOMMENDED})")
                                print(f"      ✅ Suficiente segundo Jain (≥ {required_n})")
                        else:
                            if not compact:
                                print(f"      ✅ Tamanho de amostra adequado (≥ {required_n} segundo Jain, ≥ {MIN_ITERATIONS_RECOMMENDED} geral)")
                    else:
                        # Erro no cálculo de Jain, usar fallback
                        logger.debug(f"Erro no cálculo de Jain para {data_key} - {runtime} {scenario}: {jain_result.get('error')}")
                        required_n = None
                except Exception as e:
                    logger.warning(f"Erro ao calcular replicações necessárias (Jain) para {data_key} - {runtime} {scenario}: {e}")
                    required_n = None
            
            # Fallback: usar valores fixos se Jain não disponível ou falhou
            if required_n is None:
                if n < MIN_ITERATIONS_ACCEPTABLE:
                    issues.append(f"{data_key} - {runtime} {scenario}: {n} iterações (abaixo do mínimo recomendado: {MIN_ITERATIONS_ACCEPTABLE})")
                    if not compact:
                        print(f"      ⚠️  {n} iterações abaixo do mínimo recomendado (< {MIN_ITERATIONS_ACCEPTABLE})")
                elif n < MIN_ITERATIONS_RECOMMENDED:
                    warnings.append(f"{data_key} - {runtime} {scenario}: {n} iterações (abaixo do ideal: {MIN_ITERATIONS_RECOMMENDED})")
                    if not compact:
                        print(f"      ⚠️  {n} iterações abaixo do ideal ({MIN_ITERATIONS_RECOMMENDED})")
                        print(f"      ✅ Aceitável para análise exploratória (≥ {MIN_ITERATIONS_ACCEPTABLE})")
                else:
                    if not compact:
                        print(f"      ✅ Tamanho de amostra adequado (≥ {MIN_ITERATIONS_RECOMMENDED})")
            
            # 2. Validar qualidade dos dados
            mean = np.mean(values)
            std = np.std(values, ddof=1)
            cv = (std / mean * 100) if mean > 0 else np.inf
            
            # Detectar outliers usando IQR
            q1 = np.percentile(values, 25)
            q3 = np.percentile(values, 75)
            iqr = q3 - q1
            lower_bound = q1 - 1.5 * iqr
            upper_bound = q3 + 1.5 * iqr
            outliers = values[(values < lower_bound) | (values > upper_bound)]
            outlier_percent = (len(outliers) / n) * 100 if n > 0 else 0
            
            if not compact:
                print(f"      CV: {cv:.2f}%")
                print(f"      Outliers: {len(outliers)}/{n} ({outlier_percent:.1f}%)")
            
            if cv > MAX_CV_PERCENT:
                warnings.append(f"{data_key} - {runtime} {scenario}: Alta variabilidade (CV={cv:.2f}%)")
                if not compact:
                    print(f"      ⚠️  Alta variabilidade (CV > {MAX_CV_PERCENT}%)")
            
            if outlier_percent > MAX_OUTLIER_PERCENT:
                warnings.append(f"{data_key} - {runtime} {scenario}: Muitos outliers ({outlier_percent:.1f}%)")
                if not compact:
                    print(f"      ⚠️  Muitos outliers ({outlier_percent:.1f}% > {MAX_OUTLIER_PERCENT}%)")
    
    # Resumo e recomendações (informativo apenas)
    if not compact:
        print("\n" + "="*70)
        print("📋 RESUMO DE AVALIAÇÃO DE RIGOR METODOLÓGICO")
        print("="*70)
        print("(Avaliação informativa - não impede a análise estatística)\n")
    
    if len(issues) == 0 and len(warnings) == 0:
        print("✅ DADOS SEGUEM RIGOR METODOLÓGICO")
        print("   - Tamanho de amostra adequado")
        print("   - Qualidade dos dados aceitável")
    else:
        if len(issues) > 0:
            print(f"\n⚠️  PONTOS DE ATENÇÃO ({len(issues)}):")
            for issue in issues[:5]:  # Mostrar apenas os primeiros 5
                print(f"   - {issue}")
            if len(issues) > 5:
                print(f"   ... e mais {len(issues) - 5} pontos")
            print("   RECOMENDAÇÃO: Para rigor metodológico completo, execute com 30 iterações")
        
        if len(warnings) > 0:
            print(f"\n💡 RECOMENDAÇÕES ({len(warnings)}):")
            for warning in warnings[:5]:  # Mostrar apenas os primeiros 5
                print(f"   - {warning}")
            if len(warnings) > 5:
                print(f"   ... e mais {len(warnings) - 5} recomendações")
            print("   RECOMENDAÇÃO: Para rigor metodológico completo, execute com 30 iterações")
    
    print("\n" + "="*70)
    print("📋 REQUISITOS PARA RIGOR METODOLÓGICO")
    print("="*70)
    
    if JAIN_ANALYSIS_AVAILABLE and jain_results:
        print(f"✅ Metodologia: Raj Jain (Cap. 13) - Cálculo dinâmico baseado em variabilidade")
        print(f"✅ Precisão desejada: ±{desired_precision_percent}% da média")
        print(f"✅ Nível de confiança: {confidence_level*100:.0f}%")
        
        # Resumo de resultados Jain
        insufficient_jain = [r for r in jain_results if not r['sufficient']]
        if insufficient_jain:
            print(f"\n⚠️  {len(insufficient_jain)} cenário(s) com n insuficiente segundo Jain:")
            for r in insufficient_jain[:5]:
                print(f"   - {r['data_key']} - {r['runtime']} {r['scenario']}: n={r['current_n']} (requer {r['required_n']})")
            if len(insufficient_jain) > 5:
                print(f"   ... e mais {len(insufficient_jain) - 5} cenários")
        
        # Estatísticas gerais
        if jain_results:
            avg_required = np.mean([r['required_n'] for r in jain_results])
            max_required = max([r['required_n'] for r in jain_results])
            print(f"\n📊 Estatísticas (Jain):")
            print(f"   - Média de n requerido: {avg_required:.1f}")
            print(f"   - Máximo de n requerido: {max_required}")
    else:
        print(f"✅ Mínimo recomendado: {MIN_ITERATIONS_RECOMMENDED} iterações por cenário")
        print(f"✅ Mínimo aceitável: {MIN_ITERATIONS_ACCEPTABLE} iterações válidas por cenário")
        if not JAIN_ANALYSIS_AVAILABLE:
            print("⚠️  Análise de Jain não disponível - usando valores fixos")
    
    print("✅ Para testes estatísticos robustos: n ≥ 20 por grupo")
    print("✅ Para análise de poder: n ≥ 30 por grupo")
    print(f"✅ Coeficiente de variação: CV < {MAX_CV_PERCENT}% indica boa estabilidade")
    print(f"✅ Outliers: < {MAX_OUTLIER_PERCENT}% da amostra")
    print("="*70 + "\n")
    
    return {
        'issues': issues,
        'warnings': warnings,
        'status': 'PASS' if len(issues) == 0 else 'FAIL',
        'ready_for_analysis': len(issues) == 0,
        'jain_results': jain_results if JAIN_ANALYSIS_AVAILABLE else [],
        'jain_available': JAIN_ANALYSIS_AVAILABLE
    }

def calculate_enhanced_statistics(df, metric_col='value', group_cols=['tool', 'scenario'], alpha=0.05):
    """Calcula estatísticas descritivas robustas"""
    def calc_iqr(x):
        return np.percentile(x, 75) - np.percentile(x, 25)
    
    stats_df = df.groupby(group_cols)[metric_col].agg([
        'count', 'mean', 'median', 'std', 'min', 'max',
        lambda x: np.percentile(x, 25),  # Q1
        lambda x: np.percentile(x, 75),  # Q3
        calc_iqr,                         # IQR (Q3 - Q1)
        lambda x: np.percentile(x, 5),   # P5
        lambda x: np.percentile(x, 95),  # P95
        lambda x: stats.skew(x),         # Skewness
        lambda x: stats.kurtosis(x)      # Kurtosis
    ]).round(4)
    
    stats_df.columns = ['count', 'mean', 'median', 'std', 'min', 'max', 'q25', 'q75', 'iqr', 'p5', 'p95', 'skew', 'kurtosis']
    
    # Calcular intervalos de confiança (coerente com alpha)
    confidence_level = 1.0 - float(alpha)
    if not (0.0 < confidence_level < 1.0):
        confidence_level = 0.95

    def ci_95(x):
        if len(x) > 1:
            return stats.t.interval(confidence_level, len(x)-1, loc=np.mean(x), scale=stats.sem(x))
        return (np.nan, np.nan)
    
    ci_df = df.groupby(group_cols)[metric_col].apply(ci_95).apply(pd.Series)
    ci_df.columns = ['ci_lower', 'ci_upper']
    ci_df = ci_df.round(4)
    
    return stats_df, ci_df

def test_normality_robust(data, alpha=0.05):
    """Testa normalidade com múltiplos testes"""
    results = {}
    
    if len(data) < 3:
        return {'shapiro': 'N/A', 'normaltest': 'N/A', 'anderson': 'N/A', 'conclusion': 'Insufficient data'}
    
    # Teste de Shapiro-Wilk (para n <= 5000)
    if len(data) <= 5000:
        shapiro_stat, shapiro_p = shapiro(data)
        results['shapiro'] = {'statistic': shapiro_stat, 'p_value': shapiro_p, 'normal': shapiro_p > alpha}
    else:
        results['shapiro'] = 'N/A (n > 5000)'
    
    # Teste de D'Agostino (para n >= 8)
    if len(data) >= 8:
        normaltest_stat, normaltest_p = normaltest(data)
        results['normaltest'] = {'statistic': normaltest_stat, 'p_value': normaltest_p, 'normal': normaltest_p > alpha}
    else:
        results['normaltest'] = 'N/A (n < 8)'
    
    # Teste de Anderson-Darling
    try:
        anderson_stat, anderson_critical, anderson_significance = anderson(data, dist='norm')
        # anderson_significance é em % (tipicamente [15, 10, 5, 2.5, 1]).
        target = float(alpha) * 100.0
        # escolher nível mais próximo disponível
        idx = int(np.argmin(np.abs(np.array(anderson_significance) - target)))
        anderson_normal = anderson_stat < anderson_critical[idx]
        results['anderson'] = {
            'statistic': anderson_stat,
            'critical': anderson_critical[idx],
            'significance_level_percent': anderson_significance[idx],
            'normal': anderson_normal
        }
    except ValueError as e:
        logger.warning(f"Erro no teste de Anderson-Darling (dados insuficientes ou inválidos): {e}")
        results['anderson'] = 'N/A'
    except Exception as e:
        logger.error(f"Erro inesperado no teste de Anderson-Darling: {type(e).__name__}: {e}", exc_info=True)
        results['anderson'] = 'N/A'
    
    # Conclusão baseada na maioria dos testes
    normal_tests = [v for v in results.values() if isinstance(v, dict) and 'normal' in v]
    if normal_tests:
        normal_count = sum(1 for test in normal_tests if test['normal'])
        results['conclusion'] = 'Normal' if normal_count > len(normal_tests)/2 else 'Non-normal'
    else:
        results['conclusion'] = 'Inconclusive'
    
    return results

def test_homogeneity_variance(data1, data2, alpha=0.05):
    """Testa homogeneidade de variâncias (Levene's test)"""
    if len(data1) < 2 or len(data2) < 2:
        return {'statistic': np.nan, 'p_value': np.nan, 'homogeneous': 'N/A'}
    
    try:
        levene_stat, levene_p = levene(data1, data2)
        return {
            'statistic': levene_stat,
            'p_value': levene_p,
            'homogeneous': levene_p > alpha
        }
    except ValueError as e:
        logger.warning(f"Erro no teste de Levene (dados insuficientes ou variância zero): {e}")
        return {'statistic': np.nan, 'p_value': np.nan, 'homogeneous': 'N/A'}
    except Exception as e:
        logger.error(f"Erro inesperado no teste de Levene: {type(e).__name__}: {e}", exc_info=True)
        return {'statistic': np.nan, 'p_value': np.nan, 'homogeneous': 'N/A'}

def calculate_effect_size(data1, data2):
    """Calcula tamanho do efeito (Cohen's d)"""
    if len(data1) < 2 or len(data2) < 2:
        return np.nan
    
    # Cohen's d
    pooled_std = np.sqrt(((len(data1) - 1) * np.var(data1, ddof=1) + 
                         (len(data2) - 1) * np.var(data2, ddof=1)) / 
                        (len(data1) + len(data2) - 2))
    
    if pooled_std == 0:
        return np.nan
    
    cohens_d = (np.mean(data1) - np.mean(data2)) / pooled_std
    
    # Interpretação do tamanho do efeito
    if abs(cohens_d) < 0.2:
        effect_interpretation = "Negligible"
    elif abs(cohens_d) < 0.5:
        effect_interpretation = "Small"
    elif abs(cohens_d) < 0.8:
        effect_interpretation = "Medium"
    else:
        effect_interpretation = "Large"
    
    return {
        'cohens_d': cohens_d,
        'interpretation': effect_interpretation
    }

def calculate_statistical_power(data1, data2, alpha=0.05, effect_size=None, test_type='two_sample'):
    """Calcula poder estatístico"""
    if len(data1) < 2 or len(data2) < 2:
        return {'power': np.nan, 'interpretation': 'N/A'}
    
    n1, n2 = len(data1), len(data2)
    
    if effect_size is None:
        effect_size = calculate_effect_size(data1, data2)['cohens_d']
    
    if np.isnan(effect_size):
        return {'power': np.nan, 'interpretation': 'N/A'}
    
    # Poder estatístico: usar classe correta conforme tipo de teste
    if test_type == 'paired':
        power = TTestPower().power(effect_size=abs(effect_size), nobs=min(n1, n2), alpha=alpha, alternative='two-sided')
    else:
        ratio = (n2 / n1) if n1 > 0 else 1.0
        power = TTestIndPower().power(effect_size=abs(effect_size), nobs1=n1, alpha=alpha, ratio=ratio, alternative='two-sided')

    # Robustez numérica: algumas combinações (ex.: effect_size muito alto) podem retornar NaN.
    # Nesses casos, tratar como poder ~1 (muito alto), já que o efeito é enorme.
    if isinstance(power, (float, np.floating)) and np.isnan(power):
        if abs(effect_size) >= 2.0:
            power = 1.0
    
    # Interpretação do poder
    if power < 0.5:
        power_interpretation = "Low"
    elif power < 0.8:
        power_interpretation = "Moderate"
    else:
        power_interpretation = "High"
    
    return {
        'power': power,
        'interpretation': power_interpretation
    }

def perform_robust_statistical_tests(df, metric_col='value', tool_col='tool', scenario_col='scenario', alpha=0.05):
    """Executa testes estatísticos robustos"""
    results = []
    
    scenarios = df[scenario_col].unique()
    
    for scenario in scenarios:
        scenario_data = df[df[scenario_col] == scenario]
        
        docker_data = scenario_data[scenario_data[tool_col] == 'docker'][metric_col].values
        container_data = scenario_data[scenario_data[tool_col] == 'container'][metric_col].values
        
        if len(docker_data) > 1 and len(container_data) > 1:
            # Testes de normalidade
            docker_normality = test_normality_robust(docker_data, alpha=alpha)
            container_normality = test_normality_robust(container_data, alpha=alpha)
            
            # Teste de homogeneidade de variâncias
            homogeneity = test_homogeneity_variance(docker_data, container_data, alpha=alpha)
            
            # Escolher teste apropriado baseado na normalidade
            both_normal = (docker_normality['conclusion'] == 'Normal' and 
                          container_normality['conclusion'] == 'Normal')
            
            if both_normal and homogeneity['homogeneous']:
                # Teste t para amostras independentes
                test_stat, test_p = stats.ttest_ind(docker_data, container_data)
                test_used = "Independent t-test"
            elif both_normal and not homogeneity['homogeneous']:
                # Teste t de Welch
                test_stat, test_p = stats.ttest_ind(docker_data, container_data, equal_var=False)
                test_used = "Welch's t-test"
            else:
                # Teste de Mann-Whitney U (não-paramétrico)
                u_stat, u_p = mannwhitneyu(docker_data, container_data, alternative='two-sided')
                test_stat, test_p = u_stat, u_p
                test_used = "Mann-Whitney U test"
            
            # Tamanho do efeito
            effect_size = calculate_effect_size(docker_data, container_data)
            
            # Poder estatístico
            power = calculate_statistical_power(
                docker_data,
                container_data,
                alpha=alpha,
                effect_size=effect_size['cohens_d'],
                test_type='two_sample'
            )
            
            results.append({
                'scenario': scenario,
                'docker_n': len(docker_data),
                'container_n': len(container_data),
                'docker_mean': np.mean(docker_data),
                'container_mean': np.mean(container_data),
                'docker_std': np.std(docker_data, ddof=1),
                'container_std': np.std(container_data, ddof=1),
                'docker_median': np.median(docker_data),
                'container_median': np.median(container_data),
                'test_used': test_used,
                'test_statistic': test_stat,
                'p_value': test_p,
                'significant_uncorrected': test_p < alpha,
                'docker_normal': docker_normality['conclusion'],
                'container_normal': container_normality['conclusion'],
                'homogeneous_var': homogeneity['homogeneous'],
                'effect_size': effect_size['cohens_d'],
                'effect_interpretation': effect_size['interpretation'],
                'statistical_power': power['power'],
                'power_interpretation': power['interpretation']
            })
    
    return pd.DataFrame(results)

def apply_multiple_comparison_correction(results_df, method='bonferroni', alpha=0.05):
    """Aplica correção para múltiplas comparações"""
    if results_df.empty:
        return results_df
    
    # Extrair p-values
    p_values = results_df['p_value'].values
    
    # Aplicar correção
    if method == 'bonferroni':
        corrected_p = multipletests(p_values, method='bonferroni')[1]
    elif method == 'fdr_bh':
        corrected_p = multipletests(p_values, method='fdr_bh')[1]
    elif method == 'holm':
        corrected_p = multipletests(p_values, method='holm')[1]
    else:
        corrected_p = p_values
    
    # Adicionar colunas corrigidas
    results_df[f'p_value_{method}'] = corrected_p
    results_df[f'significant_{method}'] = corrected_p < alpha
    
    return results_df

def perform_anova_analysis(df, metric_col='value', tool_col='tool', scenario_col='scenario'):
    """Realiza análise de variância (ANOVA)"""
    results = {}
    
    # Preparar dados para ANOVA
    groups = []
    group_names = []
    
    for scenario in df[scenario_col].unique():
        scenario_data = df[df[scenario_col] == scenario]
        
        for tool in scenario_data[tool_col].unique():
            tool_data = scenario_data[scenario_data[tool_col] == tool][metric_col].values
            if len(tool_data) > 0:
                groups.append(tool_data)
                group_names.append(f"{scenario}_{tool}")
    
    if len(groups) < 2:
        return {'anova': 'Insufficient groups', 'posthoc': 'N/A'}
    
    # Teste de normalidade para cada grupo
    normality_results = []
    for i, group in enumerate(groups):
        norm_test = test_normality_robust(group)
        normality_results.append({
            'group': group_names[i],
            'normal': norm_test['conclusion'] == 'Normal'
        })
    
    # Escolher teste apropriado
    all_normal = all(result['normal'] for result in normality_results)
    
    if all_normal:
        # ANOVA paramétrica
        try:
            f_stat, f_p = stats.f_oneway(*groups)
            test_used = "One-way ANOVA"
            logger.debug(f"ANOVA executada com sucesso: F={f_stat:.4f}, p={f_p:.4f}")
        except ValueError as e:
            logger.warning(f"Erro no teste ANOVA (dados insuficientes ou grupos vazios): {e}")
            f_stat, f_p = np.nan, np.nan
            test_used = "ANOVA failed"
        except Exception as e:
            logger.error(f"Erro inesperado no teste ANOVA: {type(e).__name__}: {e}", exc_info=True)
            f_stat, f_p = np.nan, np.nan
            test_used = "ANOVA failed"
    else:
        # Kruskal-Wallis (não-paramétrica)
        try:
            h_stat, h_p = kruskal(*groups)
            f_stat, h_stat = h_stat, h_stat
            f_p = h_p
            test_used = "Kruskal-Wallis test"
            logger.debug(f"Kruskal-Wallis executado com sucesso: H={h_stat:.4f}, p={h_p:.4f}")
        except ValueError as e:
            logger.warning(f"Erro no teste Kruskal-Wallis (dados insuficientes ou grupos vazios): {e}")
            f_stat, f_p = np.nan, np.nan
            test_used = "Kruskal-Wallis failed"
        except Exception as e:
            logger.error(f"Erro inesperado no teste Kruskal-Wallis: {type(e).__name__}: {e}", exc_info=True)
            f_stat, f_p = np.nan, np.nan
            test_used = "Kruskal-Wallis failed"
    
    results['anova'] = {
        'test_used': test_used,
        'statistic': f_stat,
        'p_value': f_p,
        'significant': f_p < 0.05 if not np.isnan(f_p) else False,
        'normality_check': normality_results
    }
    
    return results

def save_figure_safe(fig, filepath, dpi=300, bbox_inches='tight'):
    """
    Salva figura matplotlib com tratamento de erros robusto.
    
    Args:
        fig: Figura matplotlib ou None (usa plt.gcf())
        filepath: Caminho completo do arquivo de saída
        dpi: Resolução da imagem (padrão: 300)
        bbox_inches: Ajuste de bounding box (padrão: 'tight')
    
    Returns:
        bool: True se salvou com sucesso, False caso contrário
    """
    try:
        if fig is None:
            plt.savefig(filepath, dpi=dpi, bbox_inches=bbox_inches)
        else:
            fig.savefig(filepath, dpi=dpi, bbox_inches=bbox_inches)
        logger.debug(f"Figura salva com sucesso: {filepath}")
        return True
    except PermissionError as e:
        logger.error(f"Sem permissão para salvar figura em {filepath}: {e}")
        print(f"⚠️  Erro: Sem permissão para salvar {os.path.basename(filepath)}")
        return False
    except OSError as e:
        logger.error(f"Erro de I/O ao salvar figura em {filepath}: {e}")
        print(f"⚠️  Erro ao salvar {os.path.basename(filepath)}: {e}")
        return False
    except Exception as e:
        logger.error(f"Erro inesperado ao salvar figura em {filepath}: {type(e).__name__}: {e}", exc_info=True)
        print(f"⚠️  Erro inesperado ao salvar {os.path.basename(filepath)}: {e}")
        return False

def create_enhanced_visualizations(data, output_dir):
    """Cria visualizações aprimoradas com análise estatística"""
    plt.style.use('seaborn-v0_8' if 'seaborn-v0_8' in plt.style.available else 'seaborn')
    
    # Cores fixas para consistência entre gráficos
    # Docker: Azul (#1f77b4 - padrão matplotlib)
    # Apple Container: Laranja (#ff7f0e - padrão matplotlib)
    TOOL_COLORS = {
        'docker': '#1f77b4',      # Azul
        'container': '#ff7f0e'     # Laranja
    }
    # Ordem fixa: primeiro docker (azul), depois container (laranja)
    TOOL_HUE_ORDER = ['docker', 'container']
    # Paleta como dicionário (garante mapeamento direto e correto)
    TOOL_PALETTE = TOOL_COLORS
    
    # 1. Gráfico de comparação com intervalos de confiança
    if 'main' in data:
        startup_data = data['main'][data['main']['scenario'].str.contains('startup')]
        if not startup_data.empty:
            plt.figure(figsize=(15, 12))
            
            # Box plot com outliers
            plt.subplot(2, 3, 1)
            sns.boxplot(data=startup_data, x='scenario', y='value', hue='tool', showfliers=True, 
                       palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
            plt.title('Startup Times Distribution (with outliers)')
            plt.xticks(rotation=45)
            plt.ylabel('Time (seconds)')
            
            # Violin plot
            plt.subplot(2, 3, 2)
            sns.violinplot(data=startup_data, x='scenario', y='value', hue='tool', 
                         palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
            plt.title('Startup Times Density Distribution')
            plt.xticks(rotation=45)
            plt.ylabel('Time (seconds)')
            
            # Bar plot com intervalos de confiança
            plt.subplot(2, 3, 3)
            startup_summary = startup_data.groupby(['tool', 'scenario'])['value'].agg(['mean', 'std', 'count']).reset_index()
            startup_summary['ci'] = 1.96 * startup_summary['std'] / np.sqrt(startup_summary['count'])
            
            x_pos = np.arange(len(startup_summary['scenario'].unique()))
            width = 0.35
            
            docker_means = startup_summary[startup_summary['tool'] == 'docker']['mean']
            container_means = startup_summary[startup_summary['tool'] == 'container']['mean']
            docker_cis = startup_summary[startup_summary['tool'] == 'docker']['ci']
            container_cis = startup_summary[startup_summary['tool'] == 'container']['ci']
            
            plt.bar(x_pos - width/2, docker_means, width, yerr=docker_cis, 
                   label='Docker', alpha=0.8, capsize=5, color=TOOL_COLORS['docker'])
            plt.bar(x_pos + width/2, container_means, width, yerr=container_cis, 
                   label='Apple Container', alpha=0.8, capsize=5, color=TOOL_COLORS['container'])
            plt.xlabel('Scenario')
            plt.ylabel('Time (seconds)')
            plt.title('Startup Times with 95% CI')
            plt.xticks(x_pos, startup_summary['scenario'].unique(), rotation=45)
            plt.legend()
            
            # Q-Q plots para verificar normalidade
            plt.subplot(2, 3, 4)
            docker_data = startup_data[startup_data['tool'] == 'docker']['value']
            stats.probplot(docker_data, dist="norm", plot=plt)
            plt.title('Q-Q Plot: Docker (Normal Distribution)')
            
            plt.subplot(2, 3, 5)
            container_data = startup_data[startup_data['tool'] == 'container']['value']
            stats.probplot(container_data, dist="norm", plot=plt)
            plt.title('Q-Q Plot: Apple Container (Normal Distribution)')
            
            # Histogramas
            plt.subplot(2, 3, 6)
            plt.hist(docker_data, alpha=0.7, label='Docker', bins=10, density=True, color=TOOL_COLORS['docker'])
            plt.hist(container_data, alpha=0.7, label='Apple Container', bins=10, density=True, color=TOOL_COLORS['container'])
            plt.xlabel('Time (seconds)')
            plt.ylabel('Density')
            plt.title('Distribution Comparison')
            plt.legend()
            
            plt.tight_layout()
            save_figure_safe(None, os.path.join(output_dir, 'enhanced_startup_analysis.png'))
            plt.close()
            
            # Nova figura com CDFs e Boxen plots
            plt.figure(figsize=(15, 10))
            
            # CDF plots
            plt.subplot(2, 3, 1)
            docker_sorted = np.sort(docker_data)
            container_sorted = np.sort(container_data)
            docker_cdf = np.arange(1, len(docker_sorted) + 1) / len(docker_sorted)
            container_cdf = np.arange(1, len(container_sorted) + 1) / len(container_sorted)
            plt.plot(docker_sorted, docker_cdf, label='Docker', linewidth=2, color=TOOL_COLORS['docker'])
            plt.plot(container_sorted, container_cdf, label='Apple Container', linewidth=2, color=TOOL_COLORS['container'])
            plt.xlabel('Time (seconds)')
            plt.ylabel('Cumulative Probability')
            plt.title('CDF: Startup Times')
            plt.legend()
            plt.grid(True, alpha=0.3)
            
            # Boxen plots (estatísticas mais robustas que boxplot)
            plt.subplot(2, 3, 2)
            startup_data_plot = startup_data.copy()
            startup_data_plot['tool_scenario'] = startup_data_plot['tool'] + '_' + startup_data_plot['scenario']
            sns.boxenplot(data=startup_data_plot, x='tool_scenario', y='value', hue='tool', 
                         palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
            plt.title('Boxen Plot: Startup Times (Robust Statistics)')
            plt.xticks(rotation=45)
            plt.ylabel('Time (seconds)')
            
            # Box plot comparativo (side-by-side)
            plt.subplot(2, 3, 3)
            sns.boxplot(data=startup_data, x='scenario', y='value', hue='tool', showfliers=True, 
                       palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
            plt.title('Box Plot Comparison')
            plt.xticks(rotation=45)
            plt.ylabel('Time (seconds)')
            
            # CDF por tool separado
            plt.subplot(2, 3, 4)
            for tool in startup_data['tool'].unique():
                tool_data = startup_data[startup_data['tool'] == tool]['value']
                sorted_data = np.sort(tool_data)
                cdf = np.arange(1, len(sorted_data) + 1) / len(sorted_data)
                plt.plot(sorted_data, cdf, label=tool, linewidth=2, alpha=0.8, color=TOOL_COLORS[tool])
            plt.xlabel('Time (seconds)')
            plt.ylabel('Cumulative Probability')
            plt.title('CDF by Tool')
            plt.legend()
            plt.grid(True, alpha=0.3)
            
            # Histogramas com KDE
            plt.subplot(2, 3, 5)
            sns.histplot(data=startup_data, x='value', hue='tool', kde=True, alpha=0.6, 
                        palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
            plt.xlabel('Time (seconds)')
            plt.ylabel('Density')
            plt.title('Distribution with KDE')
            
            # Violin plot melhorado
            plt.subplot(2, 3, 6)
            sns.violinplot(data=startup_data, x='scenario', y='value', hue='tool', inner='quart', 
                         palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
            plt.title('Violin Plot: Distribution Shape')
            plt.xticks(rotation=45)
            plt.ylabel('Time (seconds)')
            
            plt.tight_layout()
            save_figure_safe(None, os.path.join(output_dir, 'cdf_boxen_analysis.png'))
            plt.close()
    
    # 2. Gráfico de correlação e análise de variância
    if 'sysbench' in data and 'main' in data:
        plt.figure(figsize=(16, 10))
        
        # Correlação entre métricas
        plt.subplot(2, 3, 1)
        cpu_data = data['sysbench'][data['sysbench']['test'] == 'cpu']
        if not cpu_data.empty:
            correlation_data = cpu_data.pivot_table(values='value', index='threads', columns='tool')
            sns.heatmap(correlation_data.corr(), annot=True, cmap='coolwarm', center=0)
            plt.title('CPU Performance Correlation')
        
        # Análise de variância visual
        plt.subplot(2, 3, 2)
        if 'main' in data:
            all_data = data['main'].copy()
            all_data['group'] = all_data['tool'] + '_' + all_data['scenario']
            sns.boxplot(data=all_data, x='group', y='value')
            plt.title('ANOVA Visualization')
            plt.xticks(rotation=45)
        
        # Resíduos vs valores ajustados
        plt.subplot(2, 3, 3)
        if 'main' in data:
            startup_data = data['main'][data['main']['scenario'].str.contains('startup')]
            if not startup_data.empty:
                # Simular análise de resíduos
                means = startup_data.groupby(['tool', 'scenario'])['value'].mean()
                residuals = []
                fitted = []
                for _, row in startup_data.iterrows():
                    group_mean = means[(row['tool'], row['scenario'])]
                    residual = row['value'] - group_mean
                    residuals.append(residual)
                    fitted.append(group_mean)
                
                plt.scatter(fitted, residuals, alpha=0.6)
                plt.axhline(y=0, color='r', linestyle='--')
                plt.xlabel('Fitted Values')
                plt.ylabel('Residuals')
                plt.title('Residuals vs Fitted Values')
        
        # Poder estatístico
        plt.subplot(2, 3, 4)
        if 'main' in data:
            startup_data = data['main'][data['main']['scenario'].str.contains('startup')]
            if not startup_data.empty:
                scenarios = startup_data['scenario'].unique()
                powers = []
                effect_sizes = []
                
                for scenario in scenarios:
                    scenario_data = startup_data[startup_data['scenario'] == scenario]
                    docker_data = scenario_data[scenario_data['tool'] == 'docker']['value'].values
                    container_data = scenario_data[scenario_data['tool'] == 'container']['value'].values
                    
                    if len(docker_data) > 1 and len(container_data) > 1:
                        effect = calculate_effect_size(docker_data, container_data)
                        power = calculate_statistical_power(docker_data, container_data, effect_size=effect['cohens_d'])
                        powers.append(power['power'])
                        effect_sizes.append(abs(effect['cohens_d']))
                    else:
                        powers.append(np.nan)
                        effect_sizes.append(np.nan)
                
                plt.scatter(effect_sizes, powers, s=100, alpha=0.7)
                plt.axhline(y=0.8, color='r', linestyle='--', label='Power = 0.8')
                plt.xlabel('Effect Size (|Cohen\'s d|)')
                plt.ylabel('Statistical Power')
                plt.title('Statistical Power Analysis')
                plt.legend()
        
        # Distribuição dos tamanhos de efeito
        plt.subplot(2, 3, 5)
        if 'main' in data:
            startup_data = data['main'][data['main']['scenario'].str.contains('startup')]
            if not startup_data.empty:
                effect_sizes = []
                for scenario in scenarios:
                    scenario_data = startup_data[startup_data['scenario'] == scenario]
                    docker_data = scenario_data[scenario_data['tool'] == 'docker']['value'].values
                    container_data = scenario_data[scenario_data['tool'] == 'container']['value'].values
                    
                    if len(docker_data) > 1 and len(container_data) > 1:
                        effect = calculate_effect_size(docker_data, container_data)
                        effect_sizes.append(effect['cohens_d'])
                
                if effect_sizes:
                    plt.hist(effect_sizes, bins=10, alpha=0.7, edgecolor='black')
                    plt.axvline(x=0, color='r', linestyle='--', label='No effect')
                    plt.axvline(x=0.2, color='orange', linestyle='--', label='Small effect')
                    plt.axvline(x=0.5, color='yellow', linestyle='--', label='Medium effect')
                    plt.axvline(x=0.8, color='green', linestyle='--', label='Large effect')
                    plt.xlabel('Effect Size (Cohen\'s d)')
                    plt.ylabel('Frequency')
                    plt.title('Effect Size Distribution')
                    plt.legend()
        
        # Análise de sensibilidade
        plt.subplot(2, 3, 6)
        if 'main' in data:
            startup_data = data['main'][data['main']['scenario'].str.contains('startup')]
            if not startup_data.empty:
                # Simular análise de sensibilidade variando tamanho da amostra
                sample_sizes = range(5, 51, 5)
                powers = []
                
                for n in sample_sizes:
                    # Usar dados existentes para simular
                    docker_data = startup_data[startup_data['tool'] == 'docker']['value'].values
                    container_data = startup_data[startup_data['tool'] == 'container']['value'].values
                    
                    if len(docker_data) > 0 and len(container_data) > 0:
                        effect = calculate_effect_size(docker_data, container_data)
                        power = TTestIndPower().power(
                            effect_size=abs(effect['cohens_d']),
                            nobs1=n,
                            alpha=0.05,
                            ratio=1.0,
                            alternative='two-sided'
                        )
                        powers.append(power)
                    else:
                        powers.append(np.nan)
                
                plt.plot(sample_sizes, powers, 'o-', linewidth=2, markersize=6)
                plt.axhline(y=0.8, color='r', linestyle='--', label='Power = 0.8')
                plt.xlabel('Sample Size')
                plt.ylabel('Statistical Power')
                plt.title('Power Analysis by Sample Size')
                plt.legend()
                plt.grid(True, alpha=0.3)
        
        plt.tight_layout()
        save_figure_safe(None, os.path.join(output_dir, 'statistical_analysis_dashboard.png'))
        plt.close()
    
    # 3. Gráficos específicos para dados de sysbench (CPU/Memory) quando não há dados de main
    if 'sysbench' in data and 'main' not in data:
        sysbench_data = data['sysbench']
        if not sysbench_data.empty:
            plt.figure(figsize=(16, 12))
            
            # Box plot comparando Docker vs Container por teste
            plt.subplot(2, 3, 1)
            if 'test' in sysbench_data.columns and 'threads' in sysbench_data.columns:
                # Criar labels mais descritivos
                def create_label(row):
                    test_name = row['test'].upper()
                    threads = int(row['threads'])
                    if threads == 1:
                        return f"{test_name} ({threads} thread)"
                    else:
                        return f"{test_name} ({threads} threads)"
                sysbench_data['test_label'] = sysbench_data.apply(create_label, axis=1)
                sns.boxplot(data=sysbench_data, x='test_label', y='value', hue='tool', showfliers=True, 
                           palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.title('CPU/Memory Performance Distribution')
                plt.xticks(rotation=45)
                plt.ylabel('Events/sec' if 'cpu' in sysbench_data['test'].values[0] else 'Throughput')
            else:
                sns.boxplot(data=sysbench_data, x='test', y='value', hue='tool', showfliers=True, 
                           palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.title('Performance Distribution')
                plt.xticks(rotation=45)
                plt.ylabel('Value')
            plt.legend()
            
            # Violin plot
            plt.subplot(2, 3, 2)
            if 'test_label' in sysbench_data.columns:
                sns.violinplot(data=sysbench_data, x='test_label', y='value', hue='tool', inner='quart', 
                              palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.xticks(rotation=45)
            else:
                sns.violinplot(data=sysbench_data, x='test', y='value', hue='tool', inner='quart', 
                              palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.xticks(rotation=45)
            plt.title('Performance Density Distribution')
            if len(sysbench_data) > 0 and 'cpu' in str(sysbench_data['test'].values[0]):
                plt.ylabel('Events/sec')
            else:
                plt.ylabel('Value')
            plt.legend()
            
            # Bar plot com intervalos de confiança
            plt.subplot(2, 3, 3)
            if 'test' in sysbench_data.columns:
                group_cols = ['tool', 'test']
                if 'threads' in sysbench_data.columns:
                    group_cols.append('threads')
                sysbench_summary = sysbench_data.groupby(group_cols)['value'].agg(['mean', 'std', 'count']).reset_index()
                sysbench_summary['ci'] = 1.96 * sysbench_summary['std'] / np.sqrt(sysbench_summary['count'])
                
                # Criar labels descritivos para o gráfico de barras
                if 'threads' in sysbench_summary.columns:
                    def create_label_bar(row):
                        test_name = row['test'].upper()
                        threads = int(row['threads'])
                        if threads == 1:
                            return f"{test_name} ({threads} thread)"
                        else:
                            return f"{test_name} ({threads} threads)"
                    sysbench_summary['test_label'] = sysbench_summary.apply(create_label_bar, axis=1)
                    
                    # Agrupar por test_label para garantir ordem correta
                    labels = []
                    docker_means = []
                    docker_cis = []
                    container_means = []
                    container_cis = []
                    
                    for test_val in sysbench_summary['test'].unique():
                        for thread_val in sorted(sysbench_summary[sysbench_summary['test'] == test_val]['threads'].unique()):
                            row = sysbench_summary[(sysbench_summary['test'] == test_val) & (sysbench_summary['threads'] == thread_val)]
                            if not row.empty:
                                label = create_label_bar(row.iloc[0])
                                labels.append(label)
                                
                                docker_row = row[row['tool'] == 'docker']
                                container_row = row[row['tool'] == 'container']
                                
                                if not docker_row.empty:
                                    docker_means.append(docker_row['mean'].values[0])
                                    docker_cis.append(docker_row['ci'].values[0])
                                else:
                                    docker_means.append(0)
                                    docker_cis.append(0)
                                
                                if not container_row.empty:
                                    container_means.append(container_row['mean'].values[0])
                                    container_cis.append(container_row['ci'].values[0])
                                else:
                                    container_means.append(0)
                                    container_cis.append(0)
                    
                    if labels:
                        x_pos = np.arange(len(labels))
                        width = 0.35
                        plt.bar(x_pos - width/2, docker_means, width, yerr=docker_cis, 
                               label='Docker', alpha=0.8, capsize=5, color=TOOL_COLORS['docker'])
                        plt.bar(x_pos + width/2, container_means, width, yerr=container_cis, 
                               label='Apple Container', alpha=0.8, capsize=5, color=TOOL_COLORS['container'])
                        plt.xticks(x_pos, labels, rotation=45)
                else:
                    x_pos = np.arange(len(sysbench_summary['test'].unique()))
                    width = 0.35
                    docker_data = sysbench_summary[sysbench_summary['tool'] == 'docker']
                    container_data = sysbench_summary[sysbench_summary['tool'] == 'container']
                    plt.bar(x_pos - width/2, docker_data['mean'], width, yerr=docker_data['ci'], 
                           label='Docker', alpha=0.8, capsize=5, color=TOOL_COLORS['docker'])
                    plt.bar(x_pos + width/2, container_data['mean'], width, yerr=container_data['ci'], 
                           label='Apple Container', alpha=0.8, capsize=5, color=TOOL_COLORS['container'])
                    plt.xticks(x_pos, sysbench_summary['test'].unique(), rotation=45)
                
                plt.xlabel('Test')
                plt.ylabel('Performance')
                plt.title('Performance with 95% CI')
                plt.legend()
            
            # Q-Q plots para verificar normalidade
            docker_data_qq = sysbench_data[sysbench_data['tool'] == 'docker']['value']
            container_data_qq = sysbench_data[sysbench_data['tool'] == 'container']['value']
            
            plt.subplot(2, 3, 4)
            if len(docker_data_qq) > 0:
                stats.probplot(docker_data_qq, dist="norm", plot=plt)
                plt.title('Q-Q Plot: Docker (Normal Distribution)')
            
            plt.subplot(2, 3, 5)
            if len(container_data_qq) > 0:
                stats.probplot(container_data_qq, dist="norm", plot=plt)
                plt.title('Q-Q Plot: Apple Container (Normal Distribution)')
            
            # Histogramas comparativos
            plt.subplot(2, 3, 6)
            if len(docker_data_qq) > 0:
                plt.hist(docker_data_qq, alpha=0.7, label='Docker', bins=10, density=True, color=TOOL_COLORS['docker'])
            if len(container_data_qq) > 0:
                plt.hist(container_data_qq, alpha=0.7, label='Apple Container', bins=10, density=True, color=TOOL_COLORS['container'])
            plt.xlabel('Value')
            plt.ylabel('Density')
            plt.title('Distribution Comparison')
            plt.legend()
            
            plt.tight_layout()
            # Usar nome de arquivo genérico para dados de sysbench
            save_figure_safe(None, os.path.join(output_dir, 'performance_analysis.png'))
            plt.close()
            
            # Dashboard estatístico para sysbench
            plt.figure(figsize=(16, 10))
            
            # CDF plots
            plt.subplot(2, 3, 1)
            docker_data_cdf = sysbench_data[sysbench_data['tool'] == 'docker']['value']
            container_data_cdf = sysbench_data[sysbench_data['tool'] == 'container']['value']
            if len(docker_data_cdf) > 0 and len(container_data_cdf) > 0:
                docker_sorted = np.sort(docker_data_cdf)
                container_sorted = np.sort(container_data_cdf)
                docker_cdf = np.arange(1, len(docker_sorted) + 1) / len(docker_sorted)
                container_cdf = np.arange(1, len(container_sorted) + 1) / len(container_sorted)
                plt.plot(docker_sorted, docker_cdf, label='Docker', linewidth=2, color=TOOL_COLORS['docker'])
                plt.plot(container_sorted, container_cdf, label='Apple Container', linewidth=2, color=TOOL_COLORS['container'])
                plt.xlabel('Value')
                plt.ylabel('Cumulative Probability')
                plt.title('CDF: Performance Comparison')
                plt.legend()
                plt.grid(True, alpha=0.3)
            
            # Boxen plots
            plt.subplot(2, 3, 2)
            if 'test_label' in sysbench_data.columns:
                sns.boxenplot(data=sysbench_data, x='test_label', y='value', hue='tool', 
                             palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.xticks(rotation=45)
            else:
                sns.boxenplot(data=sysbench_data, x='test', y='value', hue='tool', 
                             palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.xticks(rotation=45)
            plt.title('Boxen Plot (Robust Statistics)')
            plt.ylabel('Value')
            plt.legend()
            
            # Análise de poder estatístico para sysbench
            plt.subplot(2, 3, 3)
            if 'test' in sysbench_data.columns:
                tests = sysbench_data['test'].unique()
                powers = []
                effect_sizes = []
                
                for test_val in tests:
                    test_data = sysbench_data[sysbench_data['test'] == test_val]
                    docker_vals = test_data[test_data['tool'] == 'docker']['value'].values
                    container_vals = test_data[test_data['tool'] == 'container']['value'].values
                    
                    if len(docker_vals) > 1 and len(container_vals) > 1:
                        effect = calculate_effect_size(docker_vals, container_vals)
                        power = calculate_statistical_power(docker_vals, container_vals, effect_size=effect['cohens_d'])
                        powers.append(power['power'])
                        effect_sizes.append(abs(effect['cohens_d']))
                    else:
                        powers.append(np.nan)
                        effect_sizes.append(np.nan)
                
                if powers and not all(np.isnan(powers)):
                    valid_powers = [p for p in powers if not np.isnan(p)]
                    valid_effects = [e for e, p in zip(effect_sizes, powers) if not np.isnan(p)]
                    if valid_powers:
                        plt.scatter(valid_effects, valid_powers, s=100, alpha=0.7)
                        plt.axhline(y=0.8, color='r', linestyle='--', label='Power = 0.8')
                        plt.xlabel('Effect Size (|Cohen\'s d|)')
                        plt.ylabel('Statistical Power')
                        plt.title('Statistical Power Analysis')
                        plt.legend()
            
            plt.tight_layout()
            # Usar nome de arquivo genérico para dados de sysbench
            plt.savefig(os.path.join(output_dir, 'statistical_dashboard.png'), dpi=300, bbox_inches='tight')
            plt.close()
    
    # 4. Gráficos para Disk I/O (fio)
    if 'fio' in data:
        fio_data = data['fio']
        if not fio_data.empty:
            # Filtrar apenas dados de throughput
            fio_throughput = fio_data[fio_data['metric'] == 'throughput_kb_per_sec'].copy()
            if not fio_throughput.empty:
                plt.figure(figsize=(16, 12))
                
                # Box plot
                plt.subplot(2, 3, 1)
                sns.boxplot(data=fio_throughput, x='test', y='value', hue='tool', showfliers=True,
                           palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.title('Disk I/O Throughput Distribution')
                plt.xticks(rotation=45)
                plt.ylabel('Throughput (KB/s)')
                plt.legend()
                
                # Violin plot
                plt.subplot(2, 3, 2)
                sns.violinplot(data=fio_throughput, x='test', y='value', hue='tool', inner='quart',
                             palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.title('Disk I/O Density Distribution')
                plt.xticks(rotation=45)
                plt.ylabel('Throughput (KB/s)')
                plt.legend()
                
                # Bar plot com CI
                plt.subplot(2, 3, 3)
                fio_summary = fio_throughput.groupby(['tool', 'test'])['value'].agg(['mean', 'std', 'count']).reset_index()
                fio_summary['ci'] = 1.96 * fio_summary['std'] / np.sqrt(fio_summary['count'])
                
                x_pos = np.arange(len(fio_summary['test'].unique()))
                width = 0.35
                docker_means = fio_summary[fio_summary['tool'] == 'docker']['mean']
                container_means = fio_summary[fio_summary['tool'] == 'container']['mean']
                docker_cis = fio_summary[fio_summary['tool'] == 'docker']['ci']
                container_cis = fio_summary[fio_summary['tool'] == 'container']['ci']
                
                plt.bar(x_pos - width/2, docker_means, width, yerr=docker_cis,
                       label='Docker', alpha=0.8, capsize=5, color=TOOL_COLORS['docker'])
                plt.bar(x_pos + width/2, container_means, width, yerr=container_cis,
                       label='Apple Container', alpha=0.8, capsize=5, color=TOOL_COLORS['container'])
                plt.xlabel('Test Type')
                plt.ylabel('Throughput (KB/s)')
                plt.title('Disk I/O Performance with 95% CI')
                plt.xticks(x_pos, fio_summary['test'].unique(), rotation=45)
                plt.legend()
                
                # Q-Q plots
                plt.subplot(2, 3, 4)
                docker_data_qq = fio_throughput[fio_throughput['tool'] == 'docker']['value']
                if len(docker_data_qq) > 0:
                    stats.probplot(docker_data_qq, dist="norm", plot=plt)
                    plt.title('Q-Q Plot: Docker')
                
                plt.subplot(2, 3, 5)
                container_data_qq = fio_throughput[fio_throughput['tool'] == 'container']['value']
                if len(container_data_qq) > 0:
                    stats.probplot(container_data_qq, dist="norm", plot=plt)
                    plt.title('Q-Q Plot: Apple Container')
                
                # CDF
                plt.subplot(2, 3, 6)
                docker_sorted = np.sort(docker_data_qq)
                container_sorted = np.sort(container_data_qq)
                docker_cdf = np.arange(1, len(docker_sorted) + 1) / len(docker_sorted)
                container_cdf = np.arange(1, len(container_sorted) + 1) / len(container_sorted)
                plt.plot(docker_sorted, docker_cdf, label='Docker', linewidth=2, color=TOOL_COLORS['docker'])
                plt.plot(container_sorted, container_cdf, label='Apple Container', linewidth=2, color=TOOL_COLORS['container'])
                plt.xlabel('Throughput (KB/s)')
                plt.ylabel('Cumulative Probability')
                plt.title('CDF: Disk I/O Performance')
                plt.legend()
                plt.grid(True, alpha=0.3)
                
                plt.tight_layout()
                _disk_png = os.path.join(output_dir, 'performance_analysis_disk_fio.png')
                plt.savefig(_disk_png, dpi=300, bbox_inches='tight')
                plt.savefig(os.path.join(output_dir, 'performance_analysis.png'), dpi=300, bbox_inches='tight')
                plt.close()
    
    # 5. Gráficos para STREAM (Memory Bandwidth)
    if 'stream' in data:
        stream_data = data['stream']
        if not stream_data.empty:
            # Filtrar apenas bandwidth
            stream_bandwidth = stream_data[stream_data['metric'] == 'bandwidth_mb_per_sec'].copy()
            if not stream_bandwidth.empty:
                plt.figure(figsize=(16, 12))
                
                # Criar labels descritivos se houver threads
                if 'threads' in stream_bandwidth.columns:
                    def create_stream_label(row):
                        test_name = row['test'].upper()
                        threads = int(row['threads'])
                        return f"{test_name} ({threads}t)"
                    stream_bandwidth['test_label'] = stream_bandwidth.apply(create_stream_label, axis=1)
                    x_col = 'test_label'
                else:
                    x_col = 'test'
                
                # Box plot
                plt.subplot(2, 3, 1)
                sns.boxplot(data=stream_bandwidth, x=x_col, y='value', hue='tool', showfliers=True,
                           palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.title('STREAM Memory Bandwidth Distribution')
                plt.xticks(rotation=45)
                plt.ylabel('Bandwidth (MB/s)')
                plt.legend()
                
                # Violin plot
                plt.subplot(2, 3, 2)
                sns.violinplot(data=stream_bandwidth, x=x_col, y='value', hue='tool', inner='quart',
                             palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.title('STREAM Density Distribution')
                plt.xticks(rotation=45)
                plt.ylabel('Bandwidth (MB/s)')
                plt.legend()
                
                # Bar plot com CI
                plt.subplot(2, 3, 3)
                group_cols = ['tool', 'test']
                if 'threads' in stream_bandwidth.columns:
                    group_cols.append('threads')
                stream_summary = stream_bandwidth.groupby(group_cols)['value'].agg(['mean', 'std', 'count']).reset_index()
                stream_summary['ci'] = 1.96 * stream_summary['std'] / np.sqrt(stream_summary['count'])
                
                # Criar labels únicos combinando test e threads (se houver)
                if 'threads' in stream_summary.columns:
                    stream_summary['label'] = stream_summary['test'].str.upper() + ' (' + stream_summary['threads'].astype(str) + 't)'
                else:
                    stream_summary['label'] = stream_summary['test'].str.upper()
                
                # Obter todas as combinações únicas de (test, threads) para garantir ordem consistente
                # Isso garante que mesmo se um tool não tiver todos os cenários, os arrays terão o mesmo tamanho
                if 'threads' in stream_summary.columns:
                    # Criar todas as combinações possíveis de test e threads
                    all_tests = sorted(stream_summary['test'].unique())
                    all_threads = sorted(stream_summary['threads'].unique())
                    unique_labels = []
                    for test in all_tests:
                        for thread in all_threads:
                            label = f"{test.upper()} ({int(thread)}t)"
                            unique_labels.append(label)
                else:
                    unique_labels = sorted(stream_summary['label'].unique())
                
                x_pos = np.arange(len(unique_labels))
                width = 0.35
                
                # Filtrar e ordenar por label para garantir correspondência
                docker_data = stream_summary[stream_summary['tool'] == 'docker'].sort_values('label')
                container_data = stream_summary[stream_summary['tool'] == 'container'].sort_values('label')
                
                # Garantir que ambos têm os mesmos labels na mesma ordem
                docker_means = []
                docker_cis = []
                container_means = []
                container_cis = []
                
                for label in unique_labels:
                    docker_row = docker_data[docker_data['label'] == label]
                    container_row = container_data[container_data['label'] == label]
                    
                    if not docker_row.empty:
                        docker_means.append(docker_row['mean'].iloc[0])
                        docker_cis.append(docker_row['ci'].iloc[0])
                    else:
                        docker_means.append(0)
                        docker_cis.append(0)
                    
                    if not container_row.empty:
                        container_means.append(container_row['mean'].iloc[0])
                        container_cis.append(container_row['ci'].iloc[0])
                    else:
                        container_means.append(0)
                        container_cis.append(0)
                
                docker_means = np.array(docker_means)
                container_means = np.array(container_means)
                docker_cis = np.array(docker_cis)
                container_cis = np.array(container_cis)
                
                # Verificar se os arrays têm o mesmo tamanho antes de plotar
                if len(docker_means) == len(container_means) == len(x_pos):
                    plt.bar(x_pos - width/2, docker_means, width, yerr=docker_cis,
                           label='Docker', alpha=0.8, capsize=5, color=TOOL_COLORS['docker'])
                    plt.bar(x_pos + width/2, container_means, width, yerr=container_cis,
                           label='Apple Container', alpha=0.8, capsize=5, color=TOOL_COLORS['container'])
                    plt.xlabel('Test Type')
                    plt.ylabel('Bandwidth (MB/s)')
                    plt.title('STREAM Performance with 95% CI')
                    plt.xticks(x_pos, unique_labels, rotation=45, ha='right')
                    plt.legend()
                else:
                    logger.warning(f"Shape mismatch in STREAM bar plot: docker_means={len(docker_means)}, container_means={len(container_means)}, x_pos={len(x_pos)}. Skipping bar plot.")
                    plt.text(0.5, 0.5, 'Bar plot skipped due to data shape mismatch', 
                            ha='center', va='center', transform=plt.gca().transAxes)
                    plt.title('STREAM Performance with 95% CI (Error)')
                
                # Q-Q plots
                plt.subplot(2, 3, 4)
                docker_data_qq = stream_bandwidth[stream_bandwidth['tool'] == 'docker']['value']
                if len(docker_data_qq) > 0:
                    stats.probplot(docker_data_qq, dist="norm", plot=plt)
                    plt.title('Q-Q Plot: Docker')
                
                plt.subplot(2, 3, 5)
                container_data_qq = stream_bandwidth[stream_bandwidth['tool'] == 'container']['value']
                if len(container_data_qq) > 0:
                    stats.probplot(container_data_qq, dist="norm", plot=plt)
                    plt.title('Q-Q Plot: Apple Container')
                
                # CDF
                plt.subplot(2, 3, 6)
                docker_sorted = np.sort(docker_data_qq)
                container_sorted = np.sort(container_data_qq)
                docker_cdf = np.arange(1, len(docker_sorted) + 1) / len(docker_sorted)
                container_cdf = np.arange(1, len(container_sorted) + 1) / len(container_sorted)
                plt.plot(docker_sorted, docker_cdf, label='Docker', linewidth=2, color=TOOL_COLORS['docker'])
                plt.plot(container_sorted, container_cdf, label='Apple Container', linewidth=2, color=TOOL_COLORS['container'])
                plt.xlabel('Bandwidth (MB/s)')
                plt.ylabel('Cumulative Probability')
                plt.title('CDF: STREAM Performance')
                plt.legend()
                plt.grid(True, alpha=0.3)
                
                plt.tight_layout()
                plt.savefig(os.path.join(output_dir, 'performance_analysis.png'), dpi=300, bbox_inches='tight')
                plt.close()
    
    # 6. Gráficos para Math (PI calculation)
    if 'math' in data:
        math_data = data['math']
        if not math_data.empty:
            # Filtrar apenas time_seconds (tempo de execução)
            math_time = math_data[math_data['metric'] == 'time_seconds'].copy()
            if not math_time.empty:
                plt.figure(figsize=(16, 12))
                
                # Criar labels descritivos se houver threads
                if 'threads' in math_time.columns:
                    def create_math_label(row):
                        test_name = row['test'].upper()
                        threads = int(row['threads'])
                        return f"{test_name} ({threads}t)"
                    math_time['test_label'] = math_time.apply(create_math_label, axis=1)
                    x_col = 'test_label'
                else:
                    x_col = 'test'
                
                # Box plot
                plt.subplot(2, 3, 1)
                sns.boxplot(data=math_time, x=x_col, y='value', hue='tool', showfliers=True,
                           palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.title('Math Computation Time Distribution')
                plt.xticks(rotation=45)
                plt.ylabel('Execution Time (seconds)')
                plt.legend()
                
                # Violin plot
                plt.subplot(2, 3, 2)
                sns.violinplot(data=math_time, x=x_col, y='value', hue='tool', inner='quart',
                             palette=TOOL_PALETTE, hue_order=TOOL_HUE_ORDER)
                plt.title('Math Computation Density Distribution')
                plt.xticks(rotation=45)
                plt.ylabel('Execution Time (seconds)')
                plt.legend()
                
                # Bar plot com CI
                plt.subplot(2, 3, 3)
                group_cols = ['tool', 'test']
                if 'threads' in math_time.columns:
                    group_cols.append('threads')
                math_summary = math_time.groupby(group_cols)['value'].agg(['mean', 'std', 'count']).reset_index()
                math_summary['ci'] = 1.96 * math_summary['std'] / np.sqrt(math_summary['count'])
                
                x_pos = np.arange(len(math_summary[group_cols[1]].unique()))
                width = 0.35
                docker_means = math_summary[math_summary['tool'] == 'docker']['mean']
                container_means = math_summary[math_summary['tool'] == 'container']['mean']
                docker_cis = math_summary[math_summary['tool'] == 'docker']['ci']
                container_cis = math_summary[math_summary['tool'] == 'container']['ci']
                
                plt.bar(x_pos - width/2, docker_means, width, yerr=docker_cis,
                       label='Docker', alpha=0.8, capsize=5, color=TOOL_COLORS['docker'])
                plt.bar(x_pos + width/2, container_means, width, yerr=container_cis,
                       label='Apple Container', alpha=0.8, capsize=5, color=TOOL_COLORS['container'])
                plt.xlabel('Test Type')
                plt.ylabel('Execution Time (seconds)')
                plt.title('Math Performance with 95% CI')
                plt.xticks(x_pos, math_summary[group_cols[1]].unique(), rotation=45)
                plt.legend()
                
                # Q-Q plots
                plt.subplot(2, 3, 4)
                docker_data_qq = math_time[math_time['tool'] == 'docker']['value']
                if len(docker_data_qq) > 0:
                    stats.probplot(docker_data_qq, dist="norm", plot=plt)
                    plt.title('Q-Q Plot: Docker')
                
                plt.subplot(2, 3, 5)
                container_data_qq = math_time[math_time['tool'] == 'container']['value']
                if len(container_data_qq) > 0:
                    stats.probplot(container_data_qq, dist="norm", plot=plt)
                    plt.title('Q-Q Plot: Apple Container')
                
                # CDF
                plt.subplot(2, 3, 6)
                docker_sorted = np.sort(docker_data_qq)
                container_sorted = np.sort(container_data_qq)
                docker_cdf = np.arange(1, len(docker_sorted) + 1) / len(docker_sorted)
                container_cdf = np.arange(1, len(container_sorted) + 1) / len(container_sorted)
                plt.plot(docker_sorted, docker_cdf, label='Docker', linewidth=2, color=TOOL_COLORS['docker'])
                plt.plot(container_sorted, container_cdf, label='Apple Container', linewidth=2, color=TOOL_COLORS['container'])
                plt.xlabel('Execution Time (seconds)')
                plt.ylabel('Cumulative Probability')
                plt.title('CDF: Math Performance')
                plt.legend()
                plt.grid(True, alpha=0.3)
                
                plt.tight_layout()
                plt.savefig(os.path.join(output_dir, 'performance_analysis.png'), dpi=300, bbox_inches='tight')
                plt.close()

def generate_experimental_table(data, output_dir, quiet=False, alpha=0.05):
    """
    Gera tabela experimental completa consolidando todas as métricas estatísticas
    de todos os benchmarks para uso na dissertação.
    
    Args:
        data: Dicionário com DataFrames dos dados
        output_dir: Diretório de saída
        quiet: Se True, reduz output (modo compacto)
    
    Retorna DataFrame consolidado e exporta para CSV e LaTeX.
    """
    if not quiet:
        print("\n" + "="*70)
        print("📊 GERANDO TABELA EXPERIMENTAL COMPLETA")
        print("="*70)
    
    all_results = []
    
    # Processar cada tipo de benchmark
    benchmark_configs = [
        {
            'key': 'main',
            'name': 'Startup',
            'scenario_col': 'scenario',
            'metric_col': 'value',
            'unit': 'seconds',
            'lower_is_better': True
        },
        {
            'key': 'sysbench',
            'name': 'CPU/Memory',
            'scenario_col': 'test',
            'metric_col': 'value',
            'unit': 'events/sec or MB/s',
            'lower_is_better': False
        },
        {
            'key': 'fio',
            'name': 'Disk I/O',
            'scenario_col': 'test',
            'metric_col': 'value',
            'unit': 'KB/s',
            'lower_is_better': False,
            'metric_filter': lambda df: df[df['metric'] == 'throughput_kb_per_sec']
        },
        {
            'key': 'stream',
            'name': 'STREAM',
            'scenario_col': 'test',
            'metric_col': 'value',
            'unit': 'MB/s',
            'lower_is_better': False,
            'metric_filter': lambda df: df[df['metric'] == 'bandwidth_mb_per_sec']
        },
        {
            'key': 'math',
            'name': 'Math',
            'scenario_col': 'test',
            'metric_col': 'value',
            'unit': 'seconds',
            'lower_is_better': True,
            'metric_filter': lambda df: df[df['metric'] == 'time_seconds']
        },
        {
            'key': 'wrk',
            'name': 'HTTP',
            'scenario_col': 'test',
            'metric_col': 'value',
            'unit': 'req/s or ms',
            'lower_is_better': False,
            # Evitar misturar métricas distintas (ex.: req/s vs latência) no mesmo teste.
            # Se houver múltiplas métricas, priorizar req/s como métrica principal.
            'metric_filter': lambda df: df[df['metric'] == 'requests_per_sec'] if 'metric' in df.columns and (df['metric'] == 'requests_per_sec').any() else df
        }
    ]
    
    for config in benchmark_configs:
        key = config['key']
        if key not in data or data[key].empty:
            continue
        
        if not quiet:
            print(f"\n📋 Processando: {config['name']}")
        
        # Aplicar filtro de métrica se especificado
        df = data[key].copy()
        if 'metric_filter' in config:
            df = config['metric_filter'](df)
            if df.empty:
                continue

        # Para benchmarks com múltiplas configurações de threads, tratar (teste, threads) como "cenário".
        # Caso contrário, a análise mistura distribuições de workloads diferentes.
        scenario_col = config['scenario_col']
        if 'threads' in df.columns:
            threads_unique = df['threads'].dropna().unique()
            if len(threads_unique) > 1:
                df['scenario_with_threads'] = (
                    df[scenario_col].astype(str).str.lower()
                    + "_"
                    + df['threads'].astype(int).astype(str)
                    + "t"
                )
                scenario_col = 'scenario_with_threads'
        
        # Calcular estatísticas descritivas
        group_cols = ['tool', scenario_col]
        stats_df, ci_df = calculate_enhanced_statistics(
            df,
            metric_col=config['metric_col'],
            group_cols=group_cols,
            alpha=alpha
        )
        
        # Calcular testes estatísticos
        robust_tests = perform_robust_statistical_tests(
            df,
            metric_col=config['metric_col'],
            tool_col='tool',
            scenario_col=scenario_col,
            alpha=alpha
        )
        
        # Aplicar correções para múltiplas comparações
        if not robust_tests.empty:
            robust_tests = apply_multiple_comparison_correction(robust_tests, 'bonferroni', alpha=alpha)
            robust_tests = apply_multiple_comparison_correction(robust_tests, 'fdr_bh', alpha=alpha)
        
        # Consolidar resultados
        # Resetar índice para facilitar acesso
        stats_df_reset = stats_df.reset_index()
        ci_df_reset = ci_df.reset_index()
        
        # Obter cenários únicos
        if scenario_col in stats_df_reset.columns:
            scenarios = stats_df_reset[scenario_col].unique()
        else:
            # Se não houver coluna de scenario, usar índice
            scenarios = stats_df.index.get_level_values(scenario_col).unique() if hasattr(stats_df.index, 'get_level_values') else []
        
        for scenario in scenarios:
            for tool in ['docker', 'container']:
                # Filtrar por tool e scenario
                stats_filtered = stats_df_reset[
                    (stats_df_reset['tool'] == tool) & 
                    (stats_df_reset[scenario_col] == scenario)
                ]
                ci_filtered = ci_df_reset[
                    (ci_df_reset['tool'] == tool) & 
                    (ci_df_reset[scenario_col] == scenario)
                ]
                
                if stats_filtered.empty:
                    continue
                
                stats_row = stats_filtered.iloc[0]
                ci_row = ci_filtered.iloc[0] if not ci_filtered.empty else pd.Series({'ci_lower': np.nan, 'ci_upper': np.nan})
                
                # Buscar resultados de teste estatístico
                test_row = robust_tests[robust_tests['scenario'] == scenario] if not robust_tests.empty else None
                
                result = {
                    'benchmark': config['name'],
                    'scenario': scenario,
                    'tool': tool,
                    'unit': config['unit'],
                    'n': int(stats_row['count']),
                    'mean': stats_row['mean'],
                    'std': stats_row['std'],
                    'median': stats_row['median'],
                    'q25': stats_row['q25'],
                    'q75': stats_row['q75'],
                    'iqr': stats_row['iqr'],
                    'min': stats_row['min'],
                    'max': stats_row['max'],
                    'p5': stats_row['p5'],
                    'p95': stats_row['p95'],
                    'ci_lower': ci_row['ci_lower'],
                    'ci_upper': ci_row['ci_upper'],
                    'skewness': stats_row['skew'],
                    'kurtosis': stats_row['kurtosis']
                }

                # Defaults: manter colunas estáveis mesmo quando não há comparação possível
                # (ex.: apenas docker ou apenas container em um cenário devido a falhas de coleta).
                result['test_used'] = np.nan
                result['p_value'] = np.nan
                result['p_value_bonferroni'] = np.nan
                result['p_value_fdr_bh'] = np.nan
                result['significant'] = False
                result['effect_size'] = np.nan
                result['effect_interpretation'] = 'N/A'
                result['statistical_power'] = np.nan
                result['power_interpretation'] = 'N/A'
                
                # Adicionar informações de teste estatístico (apenas para docker, depois comparar)
                if tool == 'docker' and test_row is not None and not test_row.empty:
                    test = test_row.iloc[0]
                    result['test_used'] = test['test_used']
                    result['p_value'] = test['p_value']
                    result['p_value_bonferroni'] = test.get('p_value_bonferroni', np.nan)
                    result['p_value_fdr_bh'] = test.get('p_value_fdr_bh', np.nan)
                    result['significant'] = test.get('significant_fdr_bh', False)
                    result['effect_size'] = test['effect_size']
                    result['effect_interpretation'] = test['effect_interpretation']
                    result['statistical_power'] = test['statistical_power']
                    result['power_interpretation'] = test['power_interpretation']
                elif tool == 'container':
                    # Para container, copiar informações de teste do docker (são as mesmas)
                    if test_row is not None and not test_row.empty:
                        test = test_row.iloc[0]
                        result['test_used'] = test['test_used']
                        result['p_value'] = test['p_value']
                        result['p_value_bonferroni'] = test.get('p_value_bonferroni', np.nan)
                        result['p_value_fdr_bh'] = test.get('p_value_fdr_bh', np.nan)
                        result['significant'] = test.get('significant_fdr_bh', False)
                        result['effect_size'] = test['effect_size']
                        result['effect_interpretation'] = test['effect_interpretation']
                        result['statistical_power'] = test['statistical_power']
                        result['power_interpretation'] = test['power_interpretation']
                
                all_results.append(result)
    
    # Criar DataFrame consolidado
    if not all_results:
        print("⚠️  Nenhum dado encontrado para gerar tabela experimental")
        return None
    
    consolidated_df = pd.DataFrame(all_results)
    
    # Ordenar por benchmark e scenario
    consolidated_df = consolidated_df.sort_values(['benchmark', 'scenario', 'tool'])
    
    # Salvar CSV
    csv_path = os.path.join(output_dir, 'experimental_table_complete.csv')
    try:
        consolidated_df.to_csv(csv_path, index=False, float_format='%.4f')
        logger.info(f"Tabela CSV salva com sucesso: {csv_path}")
        if not quiet:
            print(f"\n✅ Tabela CSV salva em: {csv_path}")
    except PermissionError as e:
        logger.error(f"Sem permissão para escrever arquivo CSV: {e}")
        print(f"⚠️  Erro: Sem permissão para salvar {csv_path}")
    except OSError as e:
        logger.error(f"Erro de I/O ao salvar CSV: {e}")
        print(f"⚠️  Erro ao salvar CSV: {e}")
    except Exception as e:
        logger.error(f"Erro inesperado ao salvar CSV: {type(e).__name__}: {e}", exc_info=True)
        print(f"⚠️  Erro inesperado ao salvar CSV: {e}")
    
    # Gerar tabela LaTeX
    latex_path = os.path.join(output_dir, 'experimental_table_complete.tex')
    try:
        generate_latex_table(consolidated_df, latex_path)
        logger.info(f"Tabela LaTeX salva com sucesso: {latex_path}")
        if not quiet:
            print(f"✅ Tabela LaTeX salva em: {latex_path}")
    except Exception as e:
        logger.error(f"Erro ao gerar tabela LaTeX: {type(e).__name__}: {e}", exc_info=True)
        print(f"⚠️  Erro ao gerar tabela LaTeX: {e}")
    
    # Gerar tabela resumida (apenas métricas principais)
    summary_path = os.path.join(output_dir, 'experimental_table_summary.csv')
    try:
        summary_df = consolidated_df[['benchmark', 'scenario', 'tool', 'n', 'mean', 'std', 
                                      'median', 'iqr', 'ci_lower', 'ci_upper', 'effect_size', 
                                      'p_value_fdr_bh', 'significant', 'statistical_power']].copy()
        summary_df.to_csv(summary_path, index=False, float_format='%.4f')
        logger.info(f"Tabela resumida salva com sucesso: {summary_path}")
        if not quiet:
            print(f"✅ Tabela resumida salva em: {summary_path}")
    except KeyError as e:
        logger.error(f"Coluna não encontrada ao gerar tabela resumida: {e}")
        print(f"⚠️  Erro: Coluna não encontrada ao gerar tabela resumida: {e}")
    except PermissionError as e:
        logger.error(f"Sem permissão para escrever tabela resumida: {e}")
        print(f"⚠️  Erro: Sem permissão para salvar {summary_path}")
    except Exception as e:
        logger.error(f"Erro inesperado ao salvar tabela resumida: {type(e).__name__}: {e}", exc_info=True)
        print(f"⚠️  Erro ao salvar tabela resumida: {e}")
    
    if not quiet:
        print(f"\n📊 Total de registros na tabela: {len(consolidated_df)}")
        print(f"📊 Benchmarks incluídos: {consolidated_df['benchmark'].nunique()}")
    
    return consolidated_df

def escape_latex(text):
    """Escapa caracteres especiais do LaTeX"""
    if pd.isna(text):
        return "N/A"
    text = str(text)
    # Escapar caracteres especiais
    text = text.replace('\\', '\\textbackslash{}')
    text = text.replace('&', '\\&')
    text = text.replace('%', '\\%')
    text = text.replace('$', '\\$')
    text = text.replace('#', '\\#')
    text = text.replace('^', '\\textasciicircum{}')
    text = text.replace('_', '\\_')
    text = text.replace('{', '\\{')
    text = text.replace('}', '\\}')
    text = text.replace('~', '\\textasciitilde{}')
    return text

def generate_latex_table(df, output_path):
    """
    Gera tabela LaTeX formatada para uso na dissertação.
    Cria tabelas separadas por benchmark.
    """
    try:
        with open(output_path, 'w', encoding='utf-8') as f:
            f.write("% Tabela Experimental Completa - Benchmark Docker vs Apple Container\n")
            f.write("% Gerada automaticamente por analyze_results_enhanced.py\n")
            f.write("%\n")
            f.write("% Para usar no LaTeX, copie o conteúdo da seção desejada\n")
            f.write("%\n")
            f.write("\\documentclass{article}\n")
            f.write("\\usepackage{booktabs}\n")
            f.write("\\usepackage{longtable}\n")
            f.write("\\usepackage{multirow}\n")
            f.write("\\usepackage{array}\n")
            f.write("\\begin{document}\n\n")
            
            # Gerar tabela para cada benchmark
            for benchmark in df['benchmark'].unique():
                benchmark_df = df[df['benchmark'] == benchmark]
                
                f.write(f"% ============================================\n")
                f.write(f"% TABELA: {benchmark}\n")
                f.write(f"% ============================================\n\n")
                
                f.write("\\begin{table}[h]\n")
                f.write("\\centering\n")
                f.write("\\small\n")
                f.write("\\caption{Resultados Experimentais: " + benchmark + "}\n")
                f.write("\\label{tab:" + benchmark.lower().replace(' ', '_').replace('/', '_') + "}\n")
                
                # Determinar largura da tabela baseado no número de colunas
                num_cols = 10
                f.write("\\begin{tabular}{" + "l" + "c" * (num_cols - 1) + "}\n")
                f.write("\\toprule\n")
                
                # Cabeçalho
                f.write("Cenário & Tool & N & Média & DP & Mediana & IQR & CI 95\\% & Effect Size & p-value (FDR) \\\\\n")
                f.write(" & & & & & & & [inferior, superior] & (Cohen's d) & \\\\\n")
                f.write("\\midrule\n")
                
                # Dados agrupados por scenario
                for scenario in benchmark_df['scenario'].unique():
                    scenario_df = benchmark_df[benchmark_df['scenario'] == scenario]
                    
                    # Escapar scenario para LaTeX
                    scenario_escaped = escape_latex(scenario)

                    docker_rows = scenario_df[scenario_df['tool'] == 'docker']
                    container_rows = scenario_df[scenario_df['tool'] == 'container']

                    have_docker = not docker_rows.empty
                    have_container = not container_rows.empty
                    row_count = (1 if have_docker else 0) + (1 if have_container else 0)
                    if row_count == 0:
                        continue

                    # Effect size e p-value são métricas de comparação; usar a linha do Docker se existir, senão a do Container.
                    ref_row = docker_rows.iloc[0] if have_docker else container_rows.iloc[0]
                    effect_size = ref_row.get('effect_size', np.nan)
                    p_val = ref_row.get('p_value_fdr_bh', np.nan)
                    if pd.isna(effect_size):
                        effect_str = "N/A"
                    else:
                        effect_str = f"{effect_size:.4f}"
                    if pd.isna(p_val):
                        p_str = "N/A"
                    else:
                        sig = "***" if p_val < 0.001 else "**" if p_val < 0.01 else "*" if p_val < 0.05 else ""
                        p_str = f"{p_val:.4f}{sig}"

                    # Linha 1 (Docker, se existir; senão Container)
                    first_tool = 'docker' if have_docker else 'container'
                    first_row = docker_rows.iloc[0] if first_tool == 'docker' else container_rows.iloc[0]
                    first_label = "Docker" if first_tool == 'docker' else "Container"
                    f.write(f"\\multirow{{{row_count}}}{{*}}{{{scenario_escaped}}} & {first_label} & ")
                    f.write(f"{int(first_row['n'])} & ")
                    f.write(f"{first_row['mean']:.4f} & ")
                    f.write(f"{first_row['std']:.4f} & ")
                    f.write(f"{first_row['median']:.4f} & ")
                    f.write(f"{first_row['iqr']:.4f} & ")
                    f.write(f"[{first_row['ci_lower']:.4f}, {first_row['ci_upper']:.4f}] & ")
                    f.write(f"{effect_str} & {p_str} \\\\\n")

                    # Linha 2 (se ambos existirem)
                    if have_docker and have_container:
                        second_row = container_rows.iloc[0] if first_tool == 'docker' else docker_rows.iloc[0]
                        second_label = "Container" if first_tool == 'docker' else "Docker"
                        f.write(f" & {second_label} & ")
                        f.write(f"{int(second_row['n'])} & ")
                        f.write(f"{second_row['mean']:.4f} & ")
                        f.write(f"{second_row['std']:.4f} & ")
                        f.write(f"{second_row['median']:.4f} & ")
                        f.write(f"{second_row['iqr']:.4f} & ")
                        f.write(f"[{second_row['ci_lower']:.4f}, {second_row['ci_upper']:.4f}] & ")
                        f.write(" & ")  # Effect size e p-value já na linha anterior
                        f.write(" \\\\\n")
                    
                    f.write("\\midrule\n")
                
                f.write("\\bottomrule\n")
                f.write("\\end{tabular}\n")
                f.write("\\begin{tablenotes}\n")
                f.write("\\small\n")
                f.write("\\item N: tamanho da amostra; DP: desvio padrão; IQR: intervalo interquartil; ")
                f.write("CI: intervalo de confiança; Effect Size: tamanho do efeito (Cohen's d); ")
                f.write("p-value corrigido por FDR (Benjamini-Hochberg).\n")
                f.write("\\item Significância: *** p < 0.001, ** p < 0.01, * p < 0.05\n")
                f.write("\\end{tablenotes}\n")
                f.write("\\end{table}\n\n")
            
            f.write("\\end{document}\n")
    except PermissionError as e:
        logger.error(f"Sem permissão para escrever tabela LaTeX: {e}")
        raise
    except OSError as e:
        logger.error(f"Erro de I/O ao escrever tabela LaTeX: {e}")
        raise
    except KeyError as e:
        logger.error(f"Coluna não encontrada ao gerar tabela LaTeX: {e}")
        raise
    except Exception as e:
        logger.error(f"Erro inesperado ao gerar tabela LaTeX: {type(e).__name__}: {e}", exc_info=True)
        raise
    
    # Mensagem removida - não é necessária no output
    logger.debug(f"Tabela LaTeX gerada com {df['benchmark'].nunique()} benchmarks")

def generate_enhanced_report(data, output_dir, validation_result=None, quiet=False):
    """Gera relatório estatístico robusto
    
    Args:
        data: Dicionário com DataFrames dos dados
        output_dir: Diretório de saída
        validation_result: Resultado da validação de rigor metodológico
        quiet: Se True, não imprime mensagens de progresso
    """
    report_path = os.path.join(output_dir, 'enhanced_analysis_report.txt')
    
    try:
        with open(report_path, 'w', encoding='utf-8') as f:
            f.write("=== RELATÓRIO DE ANÁLISE ESTATÍSTICA ROBUSTA ===\n")
            f.write("BENCHMARK DOCKER VS APPLE CONTAINER\n\n")
            f.write(f"Data da análise: {pd.Timestamp.now()}\n")
            f.write(f"Versão do script: Enhanced Statistical Analysis v2.0\n\n")
            
            # Seção de Validação de Rigor Metodológico (informativa apenas)
            if validation_result:
                f.write("=== AVALIAÇÃO DE RIGOR METODOLÓGICO (INFORMATIVA) ===\n")
                f.write("Esta seção avalia se os dados coletados seguem padrões de rigor metodológico.\n")
                f.write("A análise estatística é realizada independentemente deste resultado.\n\n")
                
                if validation_result['status'] == 'PASS':
                    f.write("✅ Status: Dados seguem rigor metodológico\n")
                else:
                    f.write("⚠️  Status: Dados não seguem rigor metodológico completo\n")
                    f.write("   (Análise realizada normalmente, mas resultados devem ser interpretados com cautela)\n\n")
                
                if len(validation_result['issues']) > 0:
                    f.write("❌ Pontos de atenção:\n")
                    for issue in validation_result['issues']:
                        f.write(f"  - {issue}\n")
                    f.write("\n")
                
                if len(validation_result['warnings']) > 0:
                    f.write("⚠️  Recomendações:\n")
                    for warning in validation_result['warnings']:
                        f.write(f"  - {warning}\n")
                    f.write("\n")
                
                if validation_result['status'] != 'PASS':
                    f.write("NOTA: Para rigor metodológico completo, recomenda-se executar com 30 iterações.\n")
                    f.write("Os resultados apresentados abaixo são válidos, mas podem ter limitações estatísticas.\n")
                
                f.write("\n")
            
            # Estatísticas descritivas aprimoradas
            if 'main' in data:
                f.write("=== ESTATÍSTICAS DESCRITIVAS APRIMORADAS ===\n")
                stats_df, ci_df = calculate_enhanced_statistics(data['main'])
                f.write("Estatísticas Básicas (incluindo Mediana e IQR):\n")
                f.write(stats_df.to_string())
                f.write("\n\nIntervalos de Confiança (95%):\n")
                f.write(ci_df.to_string())
                f.write("\n\n")
                
                # Seção destacada com Mediana e IQR
                f.write("=== ESTATÍSTICAS ROBUSTAS (Mediana e IQR) ===\n")
                f.write("Mediana e IQR são estatísticas robustas que não são afetadas por outliers.\n")
                f.write("IQR (Interquartile Range) = Q3 - Q1\n\n")
                robust_stats = stats_df[['median', 'q25', 'q75', 'iqr', 'mean', 'std']].copy()
                f.write(robust_stats.to_string())
                f.write("\n\n")
                
                # Testes estatísticos robustos para main (startup)
                f.write("=== ANÁLISE ESTATÍSTICA ROBUSTA (STARTUP) ===\n")
                robust_tests = perform_robust_statistical_tests(data['main'])
                
                if not robust_tests.empty:
                    # Aplicar correções para múltiplas comparações
                    robust_tests = apply_multiple_comparison_correction(robust_tests, 'bonferroni')
                    robust_tests = apply_multiple_comparison_correction(robust_tests, 'fdr_bh')
                    
                    f.write("Resultados dos Testes Estatísticos:\n")
                    f.write(robust_tests.to_string(index=False))
                    f.write("\n\n")
                    
                    # Interpretação detalhada
                    f.write("=== INTERPRETAÇÃO DETALHADA ===\n")
                    
                    for _, row in robust_tests.iterrows():
                        f.write(f"\n--- {row['scenario']} ---\n")
                        f.write(f"Teste utilizado: {row['test_used']}\n")
                        f.write(f"Tamanho da amostra: Docker={row['docker_n']}, Apple Container={row['container_n']}\n")
                        f.write(f"Normalidade: Docker={row['docker_normal']}, Apple Container={row['container_normal']}\n")
                        f.write(f"Homogeneidade de variâncias: {row['homogeneous_var']}\n")
                        f.write(f"P-value (não corrigido): {row['p_value']:.6f}\n")
                        f.write(f"P-value (Bonferroni): {row['p_value_bonferroni']:.6f}\n")
                        f.write(f"P-value (FDR): {row['p_value_fdr_bh']:.6f}\n")
                        f.write(f"Significativo (FDR): {row['significant_fdr_bh']}\n")
                        f.write(f"Tamanho do efeito (Cohen's d): {row['effect_size']:.4f} ({row['effect_interpretation']})\n")
                        f.write(f"Poder estatístico: {row['statistical_power']:.4f} ({row['power_interpretation']})\n")
                        
                        if row['significant_fdr_bh']:
                            better_tool = "Docker" if row['docker_mean'] < row['container_mean'] else "Apple Container"
                            f.write(f"CONCLUSÃO: {better_tool} é significativamente melhor (p={row['p_value_fdr_bh']:.6f})\n")
                        else:
                            f.write("CONCLUSÃO: Nenhuma diferença significativa encontrada\n")
                    
                    # Análise de variância
                    f.write("\n=== ANÁLISE DE VARIÂNCIA (ANOVA) ===\n")
                    anova_results = perform_anova_analysis(data['main'])
                    if 'anova' in anova_results:
                        anova = anova_results['anova']
                        f.write(f"Teste utilizado: {anova['test_used']}\n")
                        f.write(f"Estatística: {anova['statistic']:.6f}\n")
                        f.write(f"P-value: {anova['p_value']:.6f}\n")
                        f.write(f"Significativo: {anova['significant']}\n")
                        f.write("Verificação de normalidade por grupo:\n")
                        for norm_check in anova['normality_check']:
                            f.write(f"  {norm_check['group']}: {norm_check['normal']}\n")
                    
                    # Resumo executivo
                    f.write("\n=== RESUMO EXECUTIVO ===\n")
                    significant_tests = robust_tests[robust_tests['significant_fdr_bh']]
                    total_tests = len(robust_tests)
                    
                    f.write(f"Total de testes realizados: {total_tests}\n")
                    f.write(f"Testes com diferença significativa (FDR corrigido): {len(significant_tests)}\n")
                    f.write(f"Taxa de significância: {len(significant_tests)/total_tests*100:.1f}%\n\n")
                    
                    # Análise de poder estatístico
                    low_power_tests = robust_tests[robust_tests['power_interpretation'] == 'Low']
                    f.write(f"Testes com baixo poder estatístico: {len(low_power_tests)}\n")
                    if len(low_power_tests) > 0:
                        f.write("AVISO: Alguns testes têm baixo poder estatístico. Considere aumentar o tamanho da amostra.\n\n")
                    
                    # Análise de tamanho do efeito
                    large_effects = robust_tests[robust_tests['effect_interpretation'] == 'Large']
                    medium_effects = robust_tests[robust_tests['effect_interpretation'] == 'Medium']
                    f.write(f"Efeitos grandes encontrados: {len(large_effects)}\n")
                    f.write(f"Efeitos médios encontrados: {len(medium_effects)}\n\n")
                    
                    # Recomendações
                    f.write("=== RECOMENDAÇÕES ===\n")
                    if len(low_power_tests) > 0:
                        f.write("1. Aumentar o tamanho da amostra para melhorar o poder estatístico\n")
                    if len(significant_tests) == 0:
                        f.write("2. Investigar se a ausência de significância é devido ao baixo poder estatístico\n")
                    f.write("3. Considerar análises adicionais para cenários com efeitos grandes\n")
                    f.write("4. Documentar todas as configurações experimentais para replicabilidade\n")
                    f.write("5. Realizar validação cruzada dos resultados\n")
            
            # Testes estatísticos para novos benchmarks (fio, stream, math)
            for benchmark_name, benchmark_key in [('Disk I/O', 'fio'), ('STREAM', 'stream'), ('Math', 'math')]:
                if benchmark_key in data:
                    benchmark_data = data[benchmark_key]
                    if not benchmark_data.empty:
                        # Filtrar métrica apropriada
                        if benchmark_key == 'fio':
                            metric_filter = benchmark_data['metric'] == 'throughput_kb_per_sec'
                            metric_name = 'Throughput (KB/s)'
                        elif benchmark_key == 'stream':
                            metric_filter = benchmark_data['metric'] == 'bandwidth_mb_per_sec'
                            metric_name = 'Bandwidth (MB/s)'
                        elif benchmark_key == 'math':
                            metric_filter = benchmark_data['metric'] == 'time_seconds'
                            metric_name = 'Execution Time (seconds)'
                        else:
                            continue
                        
                        filtered_data = benchmark_data[metric_filter].copy()
                        if not filtered_data.empty:
                            f.write(f"\n=== ANÁLISE ESTATÍSTICA ROBUSTA ({benchmark_name}) ===\n")
                            # Usar 'test' como scenario_col para novos benchmarks
                            robust_tests = perform_robust_statistical_tests(filtered_data, scenario_col='test')
                            
                            if not robust_tests.empty:
                                # Aplicar correções para múltiplas comparações
                                robust_tests = apply_multiple_comparison_correction(robust_tests, 'bonferroni')
                                robust_tests = apply_multiple_comparison_correction(robust_tests, 'fdr_bh')
                                
                                f.write(f"Métrica: {metric_name}\n")
                                f.write("Resultados dos Testes Estatísticos:\n")
                                f.write(robust_tests.to_string(index=False))
                                f.write("\n\n")
                                
                                # Interpretação resumida
                                f.write("=== RESUMO ===\n")
                                significant_tests = robust_tests[robust_tests['significant_fdr_bh']]
                                f.write(f"Testes com diferença significativa: {len(significant_tests)}/{len(robust_tests)}\n")
                                
                                for _, row in significant_tests.iterrows():
                                    better_tool = "Docker" if row['docker_mean'] < row['container_mean'] else "Apple Container"
                                    # Para math, menor tempo é melhor; para outros, maior é melhor
                                    if benchmark_key == 'math':
                                        better_tool = "Docker" if row['docker_mean'] < row['container_mean'] else "Apple Container"
                                    else:
                                        better_tool = "Docker" if row['docker_mean'] > row['container_mean'] else "Apple Container"
                                    f.write(f"  {row['scenario']}: {better_tool} é melhor (p={row['p_value_fdr_bh']:.6f}, d={row['effect_size']:.4f})\n")
                                f.write("\n")
            
            f.write("\n=== LIMITAÇÕES E CONSIDERAÇÕES ===\n")
            f.write("1. Tamanho da amostra limitado pode afetar a robustez dos resultados\n")
            f.write("2. Múltiplas comparações aumentam a chance de falsos positivos\n")
            f.write("3. Testes não-paramétricos podem ter menor poder que testes paramétricos\n")
            f.write("4. Resultados são específicos para o ambiente experimental utilizado\n")
            f.write("5. Interpretação dos tamanhos de efeito deve considerar o contexto prático\n")
            
            logger.info(f"Relatório estatístico gerado com sucesso: {report_path}")
            if not quiet:
                print(f"✅ Relatório estatístico salvo em: {report_path}")
    except PermissionError as e:
        logger.error(f"Sem permissão para escrever relatório: {e}")
        print(f"⚠️  Erro: Sem permissão para salvar relatório em {report_path}")
    except OSError as e:
        logger.error(f"Erro de I/O ao escrever relatório: {e}")
        print(f"⚠️  Erro ao salvar relatório: {e}")
    except Exception as e:
        logger.error(f"Erro inesperado ao gerar relatório: {type(e).__name__}: {e}", exc_info=True)
        print(f"⚠️  Erro inesperado ao gerar relatório: {e}")

def main():
    parser = argparse.ArgumentParser(description='Análise estatística robusta do benchmark Docker vs Apple Container')
    parser.add_argument('results_dir', help='Diretório contendo os resultados do benchmark')
    parser.add_argument('--output', '-o', help='Diretório de saída para gráficos e relatórios', default='enhanced_analysis_output')
    parser.add_argument('--alpha', type=float, default=0.05, help='Nível de significância (padrão: 0.05)')
    parser.add_argument('--sample-size', action='store_true', help='Incluir análise de tamanho de amostra (Raj Jain Cap. 13)')
    parser.add_argument('--precision', type=float, default=5.0, help='Precisão desejada em %% para análise de tamanho de amostra (padrão: 5.0)')
    parser.add_argument('--quiet', '-q', action='store_true', help='Modo quiet: output compacto, sem logs detalhados')
    parser.add_argument('--verbose', '-v', action='store_true', help='Modo verbose: mostrar todas as informações detalhadas')
    
    args = parser.parse_args()
    
    # Detectar modo quiet automaticamente se chamado por script (variável de ambiente)
    if os.environ.get('ANALYSIS_QUIET', '').lower() in ('1', 'true', 'yes'):
        args.quiet = True
    
    # Quiet e verbose são mutuamente exclusivos
    if args.quiet:
        args.verbose = False
    
    if not os.path.exists(args.results_dir):
        print(f"Erro: Diretório {args.results_dir} não encontrado")
        sys.exit(1)
    
    # Criar diretório de saída
    os.makedirs(args.output, exist_ok=True)
    
    # Configurar logging com arquivo no diretório de saída (quiet mode)
    setup_logging(args.output, quiet=args.quiet)
    
    if not args.quiet:
        print("Carregando dados...")
    data = load_data(args.results_dir, quiet=args.quiet)
    
    if not data:
        print("Erro: Nenhum dado encontrado para análise")
        sys.exit(1)
    
    # Validar rigor metodológico antes de analisar (apenas informativo, não impede análise)
    # Usar modo compacto se quiet estiver ativado
    # Usar precisão e confiança dos argumentos (ou padrões)
    confidence_level = 1 - args.alpha
    validation_result = validate_methodological_rigor(
        data, 
        min_iterations=30, 
        min_valid=25, 
        compact=args.quiet,
        desired_precision_percent=args.precision,
        confidence_level=confidence_level
    )
    
    if not args.quiet:
        if not validation_result['ready_for_analysis']:
            print("\n⚠️  INFORMAÇÃO: Dados não seguem rigor metodológico completo.")
            print("   A análise será realizada normalmente, mas os resultados devem ser interpretados com cautela.")
            print("   Para rigor metodológico completo, execute novamente com 30 iterações.\n")
        else:
            print("\n✅ Dados seguem rigor metodológico - análise será realizada normalmente.\n")
    
    if not args.quiet:
        print("Gerando visualizações aprimoradas...")
    create_enhanced_visualizations(data, args.output)
    
    if not args.quiet:
        print("Gerando tabela experimental completa...")
    experimental_table = generate_experimental_table(data, args.output, quiet=args.quiet, alpha=args.alpha)
    
    if not args.quiet:
        print("Gerando relatório estatístico robusto...")
    generate_enhanced_report(data, args.output, validation_result=validation_result, quiet=args.quiet)
    
    # Análise de tamanho de amostra (Raj Jain Cap. 13)
    if args.sample_size:
        print("\n" + "="*70)
        print("📊 ANÁLISE DE TAMANHO DE AMOSTRA (Raj Jain, Cap. 13)")
        print("="*70)
        try:
            import sys as sys_module
            import os as os_module
            sys_module.path.insert(0, os_module.path.dirname(os_module.path.abspath(__file__)))
            from sample_size_analysis import generate_sample_size_report
            sample_size_df, sample_size_report = generate_sample_size_report(
                args.results_dir,
                output_file=os_module.path.join(args.output, 'sample_size_analysis.txt'),
                confidence_level=1 - args.alpha,
                desired_precision_percent=args.precision
            )
            print(f"✅ Análise de tamanho de amostra concluída!")
            print(f"   Relatório salvo em: {os_module.path.join(args.output, 'sample_size_analysis.txt')}")
            
            # Adicionar resumo ao relatório principal
            with open(os_module.path.join(args.output, 'enhanced_analysis_report.txt'), 'a', encoding='utf-8') as f:
                f.write("\n\n" + "="*70 + "\n")
                f.write("ANÁLISE DE TAMANHO DE AMOSTRA (Raj Jain, Cap. 13)\n")
                f.write("="*70 + "\n\n")
                insufficient = sample_size_df[~sample_size_df['sufficient']]
                if len(insufficient) > 0:
                    f.write(f"⚠️  {len(insufficient)} cenários precisam de mais replicações:\n\n")
                    for _, row in insufficient.iterrows():
                        additional = row['required_n'] - row['current_n']
                        f.write(f"  - {row['scenario']} ({row['tool']}): ")
                        f.write(f"Adicionar {additional} replicações ")
                        f.write(f"(atual: {row['current_n']}, necessário: {row['required_n']})\n")
                else:
                    f.write("✅ Todos os cenários têm número suficiente de replicações!\n")
                f.write(f"\nVer detalhes completos em: sample_size_analysis.txt\n")
        except ImportError as e:
            logger.warning(f"Módulo sample_size_analysis não encontrado. Pulando análise de tamanho de amostra: {e}")
            print("⚠️  Módulo sample_size_analysis não encontrado. Pulando análise de tamanho de amostra.")
        except FileNotFoundError as e:
            logger.error(f"Arquivo necessário para análise de tamanho de amostra não encontrado: {e}")
            print(f"⚠️  Erro: Arquivo não encontrado na análise de tamanho de amostra: {e}")
        except ValueError as e:
            logger.error(f"Erro de validação na análise de tamanho de amostra: {e}")
            print(f"⚠️  Erro de validação na análise de tamanho de amostra: {e}")
        except Exception as e:
            logger.error(f"Erro inesperado na análise de tamanho de amostra: {type(e).__name__}: {e}", exc_info=True)
            print(f"⚠️  Erro na análise de tamanho de amostra: {e}")
    
    if args.quiet:
        # Modo compacto: apenas resumo essencial com formatação similar ao Bash
        file_count = 0
        if experimental_table is not None:
            file_count += 3  # CSV, LaTeX, summary
        if 'main' in data:
            file_count += 3  # startup analysis, cdf, dashboard
        elif 'sysbench' in data:
            file_count += 2  # performance, dashboard
        if 'fio' in data or 'stream' in data or 'math' in data:
            file_count += 2  # performance, dashboard
        
        # Contar arquivo de relatório
        file_count += 1  # enhanced_analysis_report.txt
        
        print(f"  ✅ Análise concluída")
        print(f"  📁 Arquivos gerados: {file_count} arquivos (CSV, PNG, TXT, LaTeX)")
        
        # Mostrar apenas avisos importantes
        if validation_result and not validation_result['ready_for_analysis']:
            issues_count = len(validation_result.get('issues', []))
            warnings_count = len(validation_result.get('warnings', []))
            if issues_count > 0 or warnings_count > 0:
                print(f"  ⚠️  Aviso: {issues_count + warnings_count} ponto(s) de atenção (n < 30 em alguns cenários)")
                print(f"     Resultados devem ser interpretados com cautela")
    else:
        # Modo verboso: mostrar tudo
        print(f"\nAnálise estatística robusta concluída! Resultados salvos em: {args.output}")
        print("\nArquivos gerados:")
        
        # Adicionar informações sobre tabela experimental
        if experimental_table is not None:
            print("- experimental_table_complete.csv: Tabela experimental completa (todas as métricas)")
            print("- experimental_table_complete.tex: Tabela LaTeX formatada para dissertação")
            print("- experimental_table_summary.csv: Tabela resumida (métricas principais)")
        
        # Determinar quais arquivos foram gerados baseado nos dados disponíveis
        if 'main' in data:
            print("- enhanced_startup_analysis.png: Análise visual detalhada de startup")
            print("- cdf_boxen_analysis.png: Análise CDF e Boxen plots")
        if 'sysbench' in data and 'main' not in data:
            print("- performance_analysis.png: Análise visual detalhada de performance (CPU/Memory)")
            print("- statistical_dashboard.png: Dashboard estatístico")
        elif 'main' in data:
            print("- statistical_analysis_dashboard.png: Dashboard estatístico")
    
    # Novos benchmarks
    if 'fio' in data:
        print("- performance_analysis.png: Análise visual de Disk I/O (fio)")
    if 'stream' in data:
        print("- performance_analysis.png: Análise visual de STREAM (Memory Bandwidth)")
    if 'math' in data:
        print("- performance_analysis.png: Análise visual de Math (PI calculation)")
    
    print("- enhanced_analysis_report.txt: Relatório estatístico robusto")

if __name__ == "__main__":
    main()
