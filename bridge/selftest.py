"""Relays the simulated head unit to linauto with the real bridge code."""
import importlib.machinery
import importlib.util
import os
import sys
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "felix-aa-wireless")
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("bridge", path)
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("bridge", loader))
loader.exec_module(m)
m.relay(m.connect_hu("127.0.0.1", 5000, None), ("127.0.0.1", 5288))
