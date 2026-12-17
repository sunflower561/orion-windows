#!/usr/bin/env python3
"""Inspect Orion's actual runtime payload and emit a reproducible manifest."""
from __future__ import annotations
import hashlib, json, struct, sys
from pathlib import Path

REQUIRED = (
 "Orion.exe", "OrionBackend.dll", "orion_net.dll",
 "engines/webkit/OrionEngineWK.dll", "engines/webkit/JavaScriptCore.dll",
 "engines/webkit/WebKit2.dll", "engines/webkit/WebKitWebProcess.exe",
 "engines/webkit/WebKitNetworkProcess.exe", "engines/webkit/WebKitGPUProcess.exe",
 "engines/webkit/MiniBrowserInjectedBundle.dll",
 "engines/blink/OrionEngineB.dll", "engines/blink/libcef.dll",
 "engines/blink/chrome_elf.dll", "engines/blink/d3dcompiler_47.dll",
 "engines/blink/icudtl.dat", "engines/blink/chrome_100_percent.pak",
 "engines/blink/chrome_200_percent.pak", "engines/blink/resources.pak",
)
ROOT_ENGINE_FILES = {
 "WebKit2.dll","JavaScriptCore.dll","WebCore.dll","libcef.dll",
 "WebKitWebProcess.exe","WebKitNetworkProcess.exe","WebKitGPUProcess.exe",
 "OrionBackendWK.dll","OrionBackendB.dll","OrionWK.exe","OrionB.exe",
}

def digest(path):
 h=hashlib.sha256()
 with path.open("rb") as f:
  for chunk in iter(lambda:f.read(1024*1024),b""): h.update(chunk)
 return h.hexdigest()

def pe_machine(path):
 with path.open("rb") as f:
  if f.read(2)!=b"MZ": return None
  f.seek(0x3c); off=struct.unpack("<I",f.read(4))[0]
  f.seek(off)
  if f.read(4)!=b"PE\0\0": raise ValueError("invalid PE signature")
  machine=struct.unpack("<H",f.read(2))[0]
 return {0x8664:"x64",0x14c:"x86",0xaa64:"arm64"}.get(machine,f"unknown-0x{machine:04x}")

def component(rel):
 if rel.startswith("engines/webkit/"): return "webkit"
 if rel.startswith("engines/blink/"): return "blink"
 if rel.startswith("Data/"): return "application-data"
 return "orion"

def remove_empty_directories(root):
 # Remove empty output folders (for example stale lib/ and share/Ladybird/).
 for directory in sorted((p for p in root.rglob("*") if p.is_dir()),
                         key=lambda p: len(p.parts), reverse=True):
  try: directory.rmdir()
  except OSError: pass

def main():
 if len(sys.argv)!=2:
  print(f"usage: {sys.argv[0]} <publish-dir>"); return 2
 root=Path(sys.argv[1]).resolve()
 if not root.is_dir(): print(f"ERROR: missing publish directory: {root}"); return 1
 remove_empty_directories(root)
 errors=[]
 for rel in REQUIRED:
  if not (root/rel).is_file(): errors.append(f"missing required runtime file: {rel}")
 resources=root/"engines/webkit/WebKit.resources"
 if not resources.is_dir() or not any(p.is_file() for p in resources.rglob("*")):
  errors.append("missing or empty WebKit.resources payload")
 locales=root/"engines/blink/locales"
 if not locales.is_dir() or not any(locales.glob("*.pak")):
  errors.append("missing CEF locale .pak files")
 for name in ROOT_ENGINE_FILES:
  if (root/name).exists(): errors.append(f"engine binary leaked into root: {name}")
 metadata_file=root/"BUILD-METADATA.json"
 if not metadata_file.is_file(): errors.append("missing BUILD-METADATA.json")
 if errors:
  for e in errors: print("ERROR: "+e)
  return 1
 try: metadata=json.loads(metadata_file.read_text(encoding="utf-8-sig"))
 except (OSError,json.JSONDecodeError) as exc:
  print(f"ERROR: invalid BUILD-METADATA.json: {exc}"); return 1
 files=[]
 for path in sorted(p for p in root.rglob("*") if p.is_file()):
  rel=path.relative_to(root).as_posix(); machine=None
  if path.suffix.lower() in {".exe",".dll"}:
   try: machine=pe_machine(path)
   except (OSError,ValueError,struct.error) as exc:
    errors.append(f"{rel}: cannot inspect PE: {exc}"); continue
   if machine!="x64": errors.append(f"{rel}: expected x64 PE, found {machine}")
  files.append({"path":rel,"component":component(rel),"size":path.stat().st_size,
   "sha256":digest(path),"pe_machine":machine,"required":rel in REQUIRED})
 if errors:
  for e in errors: print("ERROR: "+e)
  return 1
 manifest={"schema_version":1,"product":"Orion Windows x64",
  "build":{"commit":metadata.get("build_commit"),"run_id":metadata.get("build_run")},
  "upstream":{"orion":metadata.get("orion",metadata.get("build_commit")),
   "webkit":metadata.get("webkit"),"cef":metadata.get("cef"),
   "msvc_toolset":metadata.get("msvc_toolset"),"llvm_clang":metadata.get("llvm_clang")},
  "runtime":{"layout":"single-app-root-with-isolated-engine-directories",
   "engines":["webkit","blink"],"file_count":len(files),"files":files}}
 out=root/"runtime-manifest.json"
 out.write_text(json.dumps(manifest,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
 print(f"Runtime inspection OK: {len(files)} files; x64 PE validation passed.")
 print(f"Generated: {out}")
 return 0

if __name__=="__main__": raise SystemExit(main())
