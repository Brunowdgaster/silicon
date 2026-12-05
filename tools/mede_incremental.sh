#!/usr/bin/env bash
# mede_incremental.sh -- o Makefile e incremental? medido, nao acreditado.
#
#     bash tools/mede_incremental.sh      (ou: make incremental)
#
# ## Por que isto e um script, e nao linhas de receita no Makefile
#
# O cabecalho do Makefile diz que um Makefile e ruim em "afirme isto e diga
# por que", e que misturar build com teste faz um script de shell escrito em
# sintaxe de Makefile. Enfiar estas 60 linhas numa receita contradiria o
# proprio argumento -- e cobraria o preco de verdade: dentro de uma receita
# todo `$` dobra, toda linha precisa de `\` e o shell troca a cada linha.
#
# O Makefile declara o grafo; este script afirma propriedades DO grafo.
#
# ## O que ele mede
#
# Usa `make -n`, que imprime o plano sem executar. A medicao nao cronometra
# nada, entao nao varia com a carga da maquina -- o que se compara e o
# CONJUNTO de comandos que o make considera necessarios.
#
# Tres propriedades, cada uma com uma expectativa que pode falhar:
#
#   1. com tudo em dia, o plano e VAZIO (o build converge);
#   2. tocar um fonte de Verilog propoe iverilog e NADA de VHDL, C ou RISC-V
#      (as linguagens nao se arrastam umas as outras);
#   3. tocar a referencia em C propoe refazer o CORPUS e o esperado -- a
#      dependencia transitiva que o verifica.sh nao podia expressar, porque
#      num script ela existe so na ordem das linhas.
set -uo pipefail
cd "$(dirname "$0")/.."

command -v make >/dev/null 2>&1 || { echo "make ausente" >&2; exit 127; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
falhas=0

# O arquivo e parametrizavel por `MK=` para que as tres propriedades possam
# ser MUTADAS: uma guarda que nao pode falhar nao e guarda. O
# tools/mutantes_make.sh quebra o grafo de tres formas e exige que cada uma
# derrube exatamente a checagem correspondente.
MK=${MK:-Makefile}

plano() { timeout 120 make -f "$MK" -n all 2>/dev/null | grep -vE '^(make|$)' > "$TMP/plano"; }

ok()    { printf '  ok     %s\n' "$1"; }
falha() { printf '  FALHA  %s\n' "$1"; falhas=$((falhas + 1))
          sed 's/^/           | /' "$TMP/plano"; }

# Ponto de partida: tudo construido.
timeout 900 make -f "$MK" all >/dev/null 2>&1 || { echo "o build falhou; nada a medir" >&2; exit 1; }

echo "--- 1. com tudo em dia, o plano tem de ser vazio ---"
plano
if [ ! -s "$TMP/plano" ]; then
    ok "o build converge: nada a refazer"
else
    falha "ainda propoe $(wc -l < "$TMP/plano") comando(s) com tudo em dia"
    echo "         (sintoma classico de dependencia de diretorio sem o \`|\`)"
fi

echo "--- 2. tocar o Verilog nao arrasta as outras linguagens ---"
touch verilog/alu.v
plano
if grep -q iverilog "$TMP/plano" && ! grep -qE 'ghdl|riscv64|gcc ' "$TMP/plano"; then
    ok "so o Verilog foi proposto"
else
    falha "o plano nao isolou o Verilog"
fi

echo "--- 3. trocar o gerador invalida o corpus E o esperado ---"
touch c/referencia.c
plano
if grep -q -- '--gera' "$TMP/plano" && grep -q -- '--roda' "$TMP/plano"; then
    ok "casos.txt e esperado.txt caem junto com a referencia"
else
    falha "a dependencia transitiva do corpus nao foi vista"
fi

# Deixa a arvore construida, para nao surpreender quem rodar o verifica.sh
# depois: os `touch` acima marcaram tres alvos como velhos.
timeout 900 make -f "$MK" all >/dev/null 2>&1 || true

echo
if [ "$falhas" -eq 0 ]; then
    echo "  o grafo e incremental, e isso esta medido."
else
    echo "  $falhas propriedade(s) do grafo falharam."
fi
exit $((falhas > 0 ? 1 : 0))
