#!/usr/bin/env bash
# Throwaway test PKI for X05. Written to .certs/ (gitignored). No real secrets.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .certs && cd .certs
[ -f upstream-ca.crt ] && exit 0
# Stand-in for the public web PKI: signs the echo server's certificate.
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 2 \
  -subj "/CN=x05 upstream test CA" -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" -keyout upstream-ca.key -out upstream-ca.crt 2>/dev/null
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -subj "/CN=x05 echo" \
  -keyout echo.key -out echo.csr 2>/dev/null
printf 'authorityKeyIdentifier=keyid,issuer\nbasicConstraints=CA:FALSE\nsubjectAltName=DNS:allowed.x05.test,DNS:other.x05.test,DNS:llm.x05.test,DNS:priv.x05.test,DNS:meta.x05.test,DNS:nat64.x05.test,DNS:mapped.x05.test,DNS:loop.x05.test\n' > san.ext
openssl x509 -req -in echo.csr -CA upstream-ca.crt -CAkey upstream-ca.key -CAcreateserial \
  -days 2 -extfile san.ext -out echo.crt 2>/dev/null
# Squid needs a cert on an ssl-bump port even when it only peeks and splices.
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 2 \
  -subj "/CN=x05 squid bump (unused)" -keyout squid-bump.key -out squid-bump.crt 2>/dev/null
cat squid-bump.crt squid-bump.key > squid-bump.pem
# iron-proxy MITM CA, made by iron-proxy itself.
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/out" \
  ironsh/iron-proxy:0.69.0@sha256:d85f50305240089df74e4c8a55026dd235da8c3b034bb9739d07d3771abd2aa3 \
  generate-ca -outdir /out -name "x05 iron-proxy CA" -expiry-hours 48 -alg ed25519 >/dev/null
mv ca.crt iron-ca.crt && mv ca.key iron-ca.key
chmod 644 ./*
