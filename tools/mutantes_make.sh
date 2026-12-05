#!/usr/bin/env bash
# mutantes_make.sh -- as tres propriedades do grafo podem falhar?
#
#     bash tools/mutantes_make.sh
#
# Quebra o Makefile de tres formas e exige que cada uma derrube a checagem
# correspondente do mede_incremental.sh. Um Makefile que passa na medicao mas
# tambem passaria quebrado nao esta medindo nada.
#
# As copias vao para um diretorio temporario: o Makefile do repositorio nao e
# tocado.
set -uo pipefail
cd "$(dirname "$0")/.."

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
falhas=0

# M1: tira o `|` da dependencia de diretorio -- a armadilha que o cabecalho do
#     Makefile descreve. O mtime de `build` muda a cada arquivo criado, entao
#     os alvos ficam sempre velhos e o build nunca converge.
sed 's@| build$@build@; s@| build/ghdl$@build/ghdl@' Makefile > "$TMP/m1"

# M2: faz a referencia em C depender do fonte de Verilog. O build continua
#     correto -- so deixa de ser seletivo, que e o que a checagem 2 afirma.
#
#     ## A primeira versao deste mutante era INCAPAZ de mutar
#
#     Eu havia escrito o contrario: `build/tb_icarus` passando a depender de
#     c/referencia.c, vhdl/alu.vhd e asm/alu.S. A checagem 2 continuou verde,
#     e estava certa em continuar.
#
#     Acrescentar dependencias a um alvo faz ELE ser refeito quando ELAS
#     mudam. Nao faz as outras serem refeitas quando ele muda. Como os fontes
#     extras eram mais velhos que o alvo, tocar verilog/alu.v seguia propondo
#     so o iverilog -- exatamente o que a checagem exige.
#
#     A checagem afirma "tocar o Verilog nao arrasta as outras linguagens".
#     Para falsificar isso o fonte de Verilog tem de aparecer como
#     dependencia DE OUTRO alvo, e nao o contrario. Eu havia mutado a aresta
#     na direcao oposta a da afirmacao.
sed 's@^build/referencia: c/referencia.c@build/referencia: c/referencia.c verilog/alu.v@' Makefile > "$TMP/m2"

# M3: tira a dependencia do corpus em relacao ao gerador. E justamente a
#     relacao que um script sequencial nao expressa, e o sintoma seria o pior
#     possivel: trocar a referencia e conferi-la contra o corpus ANTIGO.
sed 's@^dados/casos.txt: build/referencia@dados/casos.txt:@' Makefile > "$TMP/m3"

espera() {            # $1=mutante  $2=rotulo  $3=texto que tem de aparecer
    local saida
    saida=$(MK="$TMP/$1" timeout 1200 bash tools/mede_incremental.sh 2>&1)
    if printf '%s' "$saida" | grep -q "FALHA.*$3"; then
        printf '  ok     %s derrubou a checagem certa\n' "$2"
    else
        printf '  FALHA  %s passou, ou quebrou outra coisa\n' "$2"
        printf '%s\n' "$saida" | grep -E 'ok|FALHA' | sed 's/^/           | /'
        falhas=$((falhas + 1))
    fi
}

echo "--- cada mutante tem de derrubar a SUA checagem ---"
espera m1 "M1 sem o \`|\`         " "propoe"
espera m2 "M2 Verilog acoplado  " "nao isolou"
espera m3 "M3 corpus solto      " "transitiva"

echo
if [ "$falhas" -eq 0 ]; then
    echo "  as tres propriedades sao falsificaveis."
else
    echo "  $falhas mutante(s) nao foram detectados."
fi
exit $((falhas > 0 ? 1 : 0))
