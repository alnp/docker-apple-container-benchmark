#!/usr/bin/env python3
"""
Análise de Tamanho de Amostra (Número de Replicações Necessárias)
Baseado no Capítulo 13 de Raj Jain: "The Art of Computer Systems Performance Analysis"

Este módulo implementa métodos estatísticos para determinar o número necessário
de replicações (r) para cada teste, garantindo precisão e confiança adequadas.
"""

import numpy as np
import pandas as pd
from scipy import stats
from scipy.stats import t as t_dist
import warnings
warnings.filterwarnings('ignore')


def calculate_required_replications(
    sample_data,
    desired_precision=None,
    desired_precision_percent=None,
    confidence_level=0.95,
    use_t_distribution=True
):
    """
    Calcula o número necessário de replicações baseado na metodologia de Raj Jain (Cap. 13).
    
    Método 1: Precisão Absoluta (E)
    r = (Z_{α/2} × σ / E)²
    
    Método 2: Precisão Relativa (percentual da média)
    r = (Z_{α/2} × CV / (E%))²
    onde CV = σ / μ (coeficiente de variação)
    
    Parâmetros:
    -----------
    sample_data : array-like
        Dados da amostra piloto (pode ser parcial)
    desired_precision : float, optional
        Precisão absoluta desejada (E). Ex: se E=2, a média estará dentro de ±2 unidades
    desired_precision_percent : float, optional
        Precisão relativa desejada em percentual (E%). Ex: se E%=5, a média estará dentro de ±5% da média real
    confidence_level : float, default=0.95
        Nível de confiança (1 - α). Padrão: 0.95 (95%)
    use_t_distribution : bool, default=True
        Se True, usa distribuição t (quando σ é estimado da amostra)
        Se False, usa distribuição normal Z (quando σ é conhecido)
    
    Retorna:
    --------
    dict : Dicionário com:
        - 'required_replications': Número mínimo de replicações necessárias
        - 'current_n': Número atual de observações
        - 'sufficient': True se n atual >= n necessário
        - 'method': Método usado ('absolute' ou 'relative')
        - 'precision': Precisão usada
        - 'confidence_level': Nível de confiança
        - 'sample_mean': Média da amostra
        - 'sample_std': Desvio padrão da amostra
        - 'sample_cv': Coeficiente de variação
        - 'margin_of_error': Margem de erro atual com n observações
    """
    sample_data = np.array(sample_data)
    sample_data = sample_data[~np.isnan(sample_data)]  # Remove NaNs
    
    if len(sample_data) < 2:
        return {
            'required_replications': np.nan,
            'current_n': len(sample_data),
            'sufficient': False,
            'error': 'Amostra muito pequena (n < 2) para estimar variância'
        }
    
    n = len(sample_data)
    mean = np.mean(sample_data)
    std = np.std(sample_data, ddof=1)  # Desvio padrão amostral (n-1)
    cv = (std / mean * 100) if mean != 0 else np.inf  # Coeficiente de variação em %
    
    # Nível de significância
    alpha = 1 - confidence_level
    
    # Determinar qual método usar
    if desired_precision is not None:
        method = 'absolute'
        E = desired_precision
    elif desired_precision_percent is not None:
        method = 'relative'
        E_percent = desired_precision_percent
        E = mean * (E_percent / 100)  # Converter percentual para absoluto
    else:
        # Se nenhuma precisão especificada, usar 5% relativo como padrão
        method = 'relative'
        E_percent = 5.0
        E = mean * (E_percent / 100)
    
    # Escolher distribuição (t ou Z)
    if use_t_distribution:
        # Usar distribuição t (quando σ é estimado da amostra)
        # Inicialmente usar n-1 graus de liberdade
        # Depois iterar se necessário
        df = n - 1
        critical_value = t_dist.ppf(1 - alpha/2, df)
    else:
        # Usar distribuição normal Z (quando σ é conhecido)
        critical_value = stats.norm.ppf(1 - alpha/2)
    
    # Calcular número necessário de replicações
    # r = (Z_{α/2} × σ / E)²
    if std == 0:
        # Se não há variabilidade, 1 replicação é suficiente
        required_r = 1
    else:
        required_r = ((critical_value * std) / E) ** 2
    
    # Arredondar para cima (número inteiro)
    required_r = int(np.ceil(required_r))
    
    # Se usou distribuição t, pode precisar iterar (pois df depende de n)
    if use_t_distribution and required_r > n:
        # Iterar até convergência
        max_iterations = 10
        for _ in range(max_iterations):
            old_r = required_r
            df = max(1, required_r - 1)  # df >= 1 evita t_dist.ppf(p, 0) = NaN
            critical_value = t_dist.ppf(1 - alpha/2, df)
            required_r = int(np.ceil(((critical_value * std) / E) ** 2))
            if required_r == old_r:
                break
    
    # Calcular margem de erro atual com n observações
    if use_t_distribution:
        df_current = n - 1
        critical_current = t_dist.ppf(1 - alpha/2, df_current)
    else:
        critical_current = stats.norm.ppf(1 - alpha/2)
    
    margin_of_error = critical_current * (std / np.sqrt(n))
    
    result = {
        'required_replications': required_r,
        'current_n': n,
        'sufficient': n >= required_r,
        'method': method,
        'precision': E if method == 'absolute' else E_percent,
        'precision_absolute': E,
        'confidence_level': confidence_level,
        'alpha': alpha,
        'sample_mean': mean,
        'sample_std': std,
        'sample_cv': cv,
        'margin_of_error': margin_of_error,
        'margin_of_error_percent': (margin_of_error / mean * 100) if mean != 0 else np.inf,
        'critical_value': critical_value,
        'distribution': 't' if use_t_distribution else 'Z'
    }
    
    return result


def calculate_required_replications_for_comparison(
    data1,
    data2,
    desired_effect_size=None,
    desired_precision=None,
    power=0.8,
    alpha=0.05,
    test_type='two_sample'
):
    """
    Calcula o número necessário de replicações para comparação entre dois grupos.
    
    Baseado em power analysis para detectar diferença de tamanho de efeito específico.
    
    Parâmetros:
    -----------
    data1, data2 : array-like
        Dados das duas amostras
    desired_effect_size : float, optional
        Tamanho do efeito desejado (Cohen's d). Se None, usa diferença observada
    desired_precision : float, optional
        Diferença mínima detectável (em unidades absolutas)
    power : float, default=0.8
        Poder estatístico desejado (1 - β)
    alpha : float, default=0.05
        Nível de significância
    test_type : str, default='two_sample'
        Tipo de teste ('two_sample' ou 'paired')
    
    Retorna:
    --------
    dict : Dicionário com número necessário de replicações por grupo
    """
    from statsmodels.stats.power import TTestIndPower, TTestPower
    
    data1 = np.array(data1)
    data2 = np.array(data2)
    data1 = data1[~np.isnan(data1)]
    data2 = data2[~np.isnan(data2)]
    
    if len(data1) < 2 or len(data2) < 2:
        return {
            'required_n_per_group': np.nan,
            'error': 'Amostras muito pequenas para estimar parâmetros'
        }
    
    mean1 = np.mean(data1)
    mean2 = np.mean(data2)
    std1 = np.std(data1, ddof=1)
    std2 = np.std(data2, ddof=1)
    
    # Calcular tamanho do efeito
    if desired_effect_size is None:
        # Usar Cohen's d observado
        pooled_std = np.sqrt(((len(data1) - 1) * std1**2 + (len(data2) - 1) * std2**2) / 
                            (len(data1) + len(data2) - 2))
        if pooled_std == 0:
            return {'required_n_per_group': np.nan, 'error': 'Variância zero'}
        effect_size = abs(mean1 - mean2) / pooled_std
    else:
        effect_size = abs(desired_effect_size)
    
    # Se precisão absoluta especificada, converter para effect size
    if desired_precision is not None:
        pooled_std = np.sqrt(((len(data1) - 1) * std1**2 + (len(data2) - 1) * std2**2) / 
                            (len(data1) + len(data2) - 2))
        if pooled_std > 0:
            effect_size = desired_precision / pooled_std
    
    # Calcular tamanho de amostra necessário
    if test_type == 'two_sample':
        required_n = TTestIndPower().solve_power(
            effect_size=effect_size,
            power=power,
            alpha=alpha,
            nobs1=None,
            ratio=1.0,  # Mesmo tamanho para ambos grupos
            alternative='two-sided'
        )
    else:  # paired
        required_n = TTestPower().solve_power(
            effect_size=effect_size,
            power=power,
            alpha=alpha,
            nobs=None,
            alternative='two-sided'
        )
    
    required_n = int(np.ceil(required_n))
    
    return {
        'required_n_per_group': required_n,
        'total_required_n': required_n * 2 if test_type == 'two_sample' else required_n,
        'effect_size': effect_size,
        'power': power,
        'alpha': alpha,
        'current_n1': len(data1),
        'current_n2': len(data2),
        'sufficient': min(len(data1), len(data2)) >= required_n
    }


def analyze_sample_size_requirements(
    results_dir,
    confidence_level=0.95,
    desired_precision_percent=5.0,
    power=0.8,
    alpha=0.05
):
    """
    Analisa os requisitos de tamanho de amostra para todos os benchmarks.
    
    Parâmetros:
    -----------
    results_dir : str
        Diretório contendo os resultados CSV
    confidence_level : float
        Nível de confiança desejado
    desired_precision_percent : float
        Precisão relativa desejada (%)
    power : float
        Poder estatístico desejado para comparações
    alpha : float
        Nível de significância
    
    Retorna:
    --------
    pd.DataFrame : Tabela com requisitos de tamanho de amostra por cenário
    """
    import os
    
    results = []
    
    # Carregar dados
    csv_files = {
        'main': 'results_main.csv',
        'sysbench': 'results_sysbench.csv',
        'wrk': 'results_wrk.csv',
        'fio': 'results_fio.csv',
        'stream': 'results_stream.csv',
        'math': 'results_math.csv'
    }
    
    for key, filename in csv_files.items():
        filepath = os.path.join(results_dir, filename)
        if not os.path.exists(filepath):
            continue
        
        df = pd.read_csv(filepath)
        
        # Determinar colunas de agrupamento
        if 'tool' in df.columns and 'scenario' in df.columns:
            group_cols = ['tool', 'scenario']
            if 'metric' in df.columns:
                group_cols.append('metric')
            metric_col = 'value' if 'value' in df.columns else df.select_dtypes(include=[np.number]).columns[0]
        elif 'tool' in df.columns and 'test' in df.columns:
            group_cols = ['tool', 'test']
            if 'threads' in df.columns:
                group_cols.append('threads')
            if 'metric' in df.columns:
                group_cols.append('metric')
            metric_col = 'value' if 'value' in df.columns else df.select_dtypes(include=[np.number]).columns[0]
        else:
            continue
        
        # Analisar cada grupo
        for group_name, group_df in df.groupby(group_cols):
            values = pd.to_numeric(group_df[metric_col], errors='coerce')
            values = values.dropna().values
            
            if len(values) < 2:
                continue
            
            # Calcular requisitos
            sample_size_result = calculate_required_replications(
                values,
                desired_precision_percent=desired_precision_percent,
                confidence_level=confidence_level,
                use_t_distribution=True
            )
            
            if isinstance(group_name, tuple):
                tool = group_name[0]
                # Constrói rótulo de cenário com todos os elementos além de 'tool'
                # (test/scenario, threads se presente, metric se presente)
                scenario = '/'.join(str(v) for v in group_name[1:])
            else:
                tool = group_name
                scenario = "N/A"

            results.append({
                'benchmark': key,
                'tool': tool,
                'scenario': scenario,
                'current_n': sample_size_result['current_n'],
                'required_n': sample_size_result['required_replications'],
                'sufficient': sample_size_result['sufficient'],
                'mean': sample_size_result['sample_mean'],
                'std': sample_size_result['sample_std'],
                'cv': sample_size_result['sample_cv'],
                'margin_of_error': sample_size_result['margin_of_error'],
                'margin_of_error_percent': sample_size_result['margin_of_error_percent'],
                'precision_percent': desired_precision_percent
            })
    
    return pd.DataFrame(results)


def generate_sample_size_report(results_dir, output_file=None, **kwargs):
    """
    Gera relatório completo de análise de tamanho de amostra.
    
    Parâmetros:
    -----------
    results_dir : str
        Diretório com resultados
    output_file : str, optional
        Arquivo de saída. Se None, imprime na tela
    **kwargs : dict
        Parâmetros para analyze_sample_size_requirements
    """
    df = analyze_sample_size_requirements(results_dir, **kwargs)
    
    if df.empty:
        report = "Nenhum dado encontrado para análise de tamanho de amostra.\n"
    else:
        report = "=" * 80 + "\n"
        report += "ANÁLISE DE TAMANHO DE AMOSTRA (NÚMERO DE REPLICAÇÕES NECESSÁRIAS)\n"
        report += "Baseado em Raj Jain, Cap. 13: The Art of Computer Systems Performance Analysis\n"
        report += "=" * 80 + "\n\n"
        
        report += f"Parâmetros da Análise:\n"
        report += f"  - Nível de Confiança: {kwargs.get('confidence_level', 0.95)*100:.1f}%\n"
        report += f"  - Precisão Desejada: ±{kwargs.get('desired_precision_percent', 5.0):.1f}% da média\n"
        report += f"  - Distribuição: t (quando σ é estimado da amostra)\n\n"
        
        report += "=" * 80 + "\n"
        report += "RESUMO POR CENÁRIO\n"
        report += "=" * 80 + "\n\n"
        
        # Resumo por cenário
        for scenario in df['scenario'].unique():
            scenario_df = df[df['scenario'] == scenario]
            report += f"\n{scenario}:\n"
            report += "-" * 80 + "\n"
            
            for _, row in scenario_df.iterrows():
                status = "✅" if row['sufficient'] else "⚠️"
                report += f"  {status} {row['tool']:12s}: "
                report += f"n={row['current_n']:2d} | "
                report += f"Requerido={row['required_n']:2d} | "
                report += f"CV={row['cv']:5.2f}% | "
                report += f"Erro atual=±{row['margin_of_error_percent']:.2f}%\n"
        
        report += "\n" + "=" * 80 + "\n"
        report += "RECOMENDAÇÕES\n"
        report += "=" * 80 + "\n\n"
        
        insufficient = df[~df['sufficient']]
        if len(insufficient) > 0:
            report += f"⚠️  {len(insufficient)} cenários precisam de mais replicações:\n\n"
            for _, row in insufficient.iterrows():
                additional = row['required_n'] - row['current_n']
                report += f"  - {row['scenario']} ({row['tool']}): "
                report += f"Adicionar {additional} replicações "
                report += f"(atual: {row['current_n']}, necessário: {row['required_n']})\n"
        else:
            report += "✅ Todos os cenários têm número suficiente de replicações!\n"
        
        report += "\n" + "=" * 80 + "\n"
        report += "DETALHES ESTATÍSTICOS\n"
        report += "=" * 80 + "\n\n"
        report += df.to_string(index=False)
        report += "\n\n"
        
        report += "=" * 80 + "\n"
        report += "NOTAS METODOLÓGICAS\n"
        report += "=" * 80 + "\n\n"
        report += "1. O número de replicações é calculado usando a fórmula:\n"
        report += "   r = (t_{α/2} × s / E)²\n"
        report += "   onde:\n"
        report += "   - t_{α/2} é o valor crítico da distribuição t\n"
        report += "   - s é o desvio padrão amostral\n"
        report += "   - E é a precisão desejada (em unidades absolutas)\n\n"
        report += "2. A precisão relativa (E%) é convertida para absoluta: E = μ × (E% / 100)\n\n"
        report += "3. A distribuição t é usada porque o desvio padrão é estimado da amostra.\n\n"
        report += "4. O cálculo é iterativo quando necessário para convergência.\n\n"
    
    if output_file:
        with open(output_file, 'w', encoding='utf-8') as f:
            f.write(report)
        print(f"Relatório salvo em: {output_file}")
    else:
        print(report)
    
    return df, report


if __name__ == "__main__":
    import argparse
    
    parser = argparse.ArgumentParser(
        description='Análise de tamanho de amostra (número de replicações necessárias)'
    )
    parser.add_argument('results_dir', help='Diretório contendo resultados CSV')
    parser.add_argument('--output', '-o', help='Arquivo de saída', default=None)
    parser.add_argument('--confidence', type=float, default=0.95, help='Nível de confiança (padrão: 0.95)')
    parser.add_argument('--precision', type=float, default=5.0, help='Precisão desejada em % (padrão: 5.0)')
    
    args = parser.parse_args()
    
    generate_sample_size_report(
        args.results_dir,
        output_file=args.output,
        confidence_level=args.confidence,
        desired_precision_percent=args.precision
    )

