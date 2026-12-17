#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
if [[ -e .signing-identity || -e .local-signing ]]; then
  echo "本地身份或证书目录已存在，拒绝覆盖。请保留原来的证书。" >&2
  exit 1
fi
mkdir -p .build
/usr/bin/swiftc Tools/ImportLocalIdentity.swift -o .build/import-local-identity
/usr/bin/python3 - <<'PY'
from pathlib import Path
import os, hashlib, secrets, subprocess
folder=Path(".local-signing")
folder.mkdir(mode=0o700)
cert=folder/"DeskPilot.cer"
archive=folder/"DeskPilot.p12"
openssl="/usr/bin/openssl"
config=b"""[req]
distinguished_name = dn
prompt = no
x509_extensions = sign
[dn]
CN = DeskPilot Local Code Signing
[sign]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
"""
# Feed the signing key directly to the PKCS#12 writer. No plaintext private key file.
key=subprocess.check_output([openssl,"req","-config","/dev/stdin","-x509","-nodes","-batch",
    "-sha256","-newkey","rsa:3072","-days","3650","-keyout","/dev/stdout","-out",str(cert)],input=config)
password=secrets.token_hex(32).encode("ascii")
readfd,writefd=os.pipe()
try:
    os.write(writefd,password+b"\n")
    subprocess.run([openssl,"pkcs12","-export","-inkey","/dev/stdin","-in",str(cert),
        "-out",str(archive),"-name","DeskPilot Local Code Signing","-certpbe","PBE-SHA1-3DES",
        "-keypbe","PBE-SHA1-3DES","-passout",f"fd:{readfd}"],input=key,pass_fds=(readfd,),check=True)
finally:
    os.close(readfd)
    os.close(writefd)
del key
der=subprocess.check_output([openssl,"x509","-in",str(cert),"-outform","der"])
cert.write_bytes(der)
subprocess.run([".build/import-local-identity"],input=password,check=True)
Path(".signing-identity").write_text(hashlib.sha1(der).hexdigest().upper()+"\n")
print("已创建并固定 DeskPilot 的本机签名证书。密码保存在登录钥匙串的 DeskPilot.p12 项中。")
PY
