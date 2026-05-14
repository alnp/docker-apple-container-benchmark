#!/usr/bin/env python3
"""
Testes para o benchmark Docker vs Apple Container
Dissertação de Mestrado
"""

import unittest
import os
import sys
import subprocess
from pathlib import Path

# Adicionar src ao path
sys.path.insert(0, str(Path(__file__).parent.parent / "src"))

class TestBenchmarkSetup(unittest.TestCase):
    """Testes de configuração do benchmark"""
    
    def test_venv_exists(self):
        """Testar se o ambiente virtual existe"""
        venv_path = Path(__file__).parent.parent / "venv"
        self.assertTrue(venv_path.exists(), "Ambiente virtual não encontrado")
    
    def test_config_exists(self):
        """Testar se o arquivo de configuração existe"""
        config_path = Path(__file__).parent.parent / "config" / "experiment_config.yaml"
        self.assertTrue(config_path.exists(), "Arquivo de configuração não encontrado")
    
    def test_benchmark_scripts_exist(self):
        """Testar se os scripts de benchmark existem"""
        scripts_dir = Path(__file__).parent.parent / "src" / "benchmarks"
        self.assertTrue(scripts_dir.exists(), "Diretório de scripts não encontrado")
        
        required_scripts = [
            "run_experiment.sh",
            "run_startup_performance.sh",
            "run_cpu_performance.sh",
            "run_memory_performance.sh",
            "run_http_performance.sh",
            "run_disk_performance.sh",
            "run_stream_performance.sh",
            "run_math_performance.sh"
        ]
        
        for script in required_scripts:
            script_path = scripts_dir / script
            self.assertTrue(script_path.exists(), f"Script {script} não encontrado")
    
    def test_analysis_scripts_exist(self):
        """Testar se os scripts de análise existem"""
        analysis_dir = Path(__file__).parent.parent / "src" / "analysis"
        self.assertTrue(analysis_dir.exists(), "Diretório de análise não encontrado")
        
        required_scripts = [
            "analyze_results_enhanced.py"
        ]
        
        for script in required_scripts:
            script_path = analysis_dir / script
            self.assertTrue(script_path.exists(), f"Script {script} não encontrado")
    
    def test_utils_scripts_exist(self):
        """Testar se os scripts utilitários existem"""
        utils_dir = Path(__file__).parent.parent / "src" / "utils"
        self.assertTrue(utils_dir.exists(), "Diretório de utilitários não encontrado")

        required_scripts = [
            "benchmark_utils.sh",
            "check_rosetta.sh",
            "verify_experiment_requirements.sh",
            "collect_system_info.sh",
            "statistical_utils.sh",
        ]

        for script in required_scripts:
            script_path = utils_dir / script
            self.assertTrue(script_path.exists(), f"Script {script} não encontrado")

class TestSystemDependencies(unittest.TestCase):
    """Testes de dependências do sistema"""
    
    def test_docker_available(self):
        """Testar se Docker está disponível"""
        try:
            result = subprocess.run(["docker", "--version"], 
                                  capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, "Docker não está disponível")
        except (subprocess.TimeoutExpired, FileNotFoundError):
            self.fail("Docker não está instalado ou não está no PATH")
    
    def test_apple_container_available(self):
        """Testar se Apple Container está disponível"""
        try:
            result = subprocess.run(["container", "--version"], 
                                  capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, "Apple Container não está disponível")
        except (subprocess.TimeoutExpired, FileNotFoundError):
            self.fail("Apple Container não está instalado ou não está no PATH")
    
    def test_benchmark_tools_available(self):
        """Testar se as ferramentas de benchmark usadas pelos scripts estão disponíveis"""
        # sysbench, wrk, jq, bc são usados pelos run_*.sh; hyperfine não é usado
        tools = ["sysbench", "wrk", "jq", "bc"]

        for tool in tools:
            try:
                result = subprocess.run([tool, "--version"], 
                                      capture_output=True, text=True, timeout=5)
                self.assertEqual(result.returncode, 0, f"Ferramenta {tool} não está disponível")
            except (subprocess.TimeoutExpired, FileNotFoundError):
                self.fail(f"Ferramenta {tool} não está instalada ou não está no PATH")

class TestDataStructure(unittest.TestCase):
    """Testes de estrutura de dados"""
    
    def test_data_directories_exist(self):
        """Testar se os diretórios de dados existem"""
        base_path = Path(__file__).parent.parent

        required_dirs = [
            "bench_results",
        ]

        for dir_path in required_dirs:
            full_path = base_path / dir_path
            self.assertTrue(full_path.exists(),
                          f"Diretório {dir_path} não encontrado")

    def test_docs_directories_exist(self):
        """Testar se os diretórios de documentação existem"""
        base_path = Path(__file__).parent.parent

        required_dirs = [
            "docs/system_info",
        ]

        for dir_path in required_dirs:
            full_path = base_path / dir_path
            self.assertTrue(full_path.exists(), f"Diretório {dir_path} não encontrado")

if __name__ == "__main__":
    # Configurar output detalhado
    unittest.main(verbosity=2)
