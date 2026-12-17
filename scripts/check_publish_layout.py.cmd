1>2# : vim: set ft=python: ^
'''
@echo off & cd %~dp0.. & bin\\uv.exe run python "%~dp0package_runtime.py" %* & exit /b ::'''
"""Compatibility entry point for adaptive runtime inspection."""
