#!/usr/bin/env bash
# Run in a fresh private directory. Only ca.pem goes to the Android build.
set -euo pipefail
umask 077
ip=$1
python3 -c 'import ipaddress,sys;ipaddress.IPv4Address(sys.argv[1])' "$ip"
mkdir config
openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 365 -subj "/CN=Mpepo test CA" \
  -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' -addext 'keyUsage=critical,keyCertSign,cRLSign' \
  -keyout ca.key -out ca.pem 2>cert.log
openssl req -newkey rsa:2048 -nodes -subj "/CN=$ip" -keyout config/server.key -out server.csr 2>>cert.log
printf 'subjectAltName=IP:%s\nbasicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n' "$ip" > ext
openssl x509 -req -days 365 -sha256 -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -extfile ext -out config/server.crt
openssl verify -verify_ip "$ip" -purpose sslserver -CAfile ca.pem config/server.crt
rm ca.key server.csr ext ca.srl
openssl rand -hex 16 > config/operator
