#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/module-cache
swiftc -module-cache-path build/module-cache -parse-as-library tests/DecoderTest.swift PacketDecoder.swift -o build/DecoderTest
build/DecoderTest
clang -O2 -target "${ARCH:-$(uname -m)}-apple-macosx14.0" -I. -Ivendor/liblc3/include -Ivendor/liblc3/src \
  tests/CodecTest.c LC3Shim.c \
  vendor/liblc3/src/{attdet,bits,bwdet,energy,lc3,ltpf,mdct,plc,sns,spec,tables,tns}.c \
  -o build/CodecTest
build/CodecTest
