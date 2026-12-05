#!/usr/bin/env bash
# espectro.sh -- o eixo produtividade <-> controle, medido em bytes.
#
#     bash micropython/espectro.sh
#
# ## O que o plano pede, e o que isto responde
#
# O plano do P09 diz que "MicroPython e Arduino mostram o espectro
# produtividade -> controle no mesmo periferico". Esse eixo e facil de
# DESCREVER e quase nunca medido.
#
# O `micropython/alu.py` roda, sem uma alteracao, no CPython e no MicroPython.
# Isso nao e elegancia: e o que torna a comparacao honesta -- se fossem dois
# arquivos, a diferenca de memoria poderia vir do codigo em vez do
# interpretador.
#
# Entao aqui se mede, sobre o MESMO arquivo e o MESMO corpus:
#
#   1. que os dois interpretadores dao o resultado IDENTICO ao da referencia
#      em C, bit a bit, nos 5400 casos -- senao nada do resto interessa;
#   2. o custo de memoria e de tempo de cada um;
#   3. e o achado: o idioma normal do CPython NAO CABE no heap do MicroPython,
#      e a correcao nao e aumentar o heap -- e trocar o idioma.
#
# ## Por que (3) e o que importa
#
# Acumular resultados numa lista e `join` no fim e como se escreve Python. No
# MicroPython com heap padrao, 5400 casos dao:
#
#     MemoryError: memory allocation failed, allocating 48600 bytes
#
# Quarenta e oito mil bytes, numa maquina com gigabytes livres. O heap do
# MicroPython e fixo e pequeno POR PROJETO -- ele existe para rodar onde ha
# dezenas de kilobytes.
#
# O `-X heapsize=` levanta o limite aqui. Num microcontrolador nao existe esse
# `-X`. Entao a licao do eixo nao e "MicroPython usa menos memoria": e que a
# mesma linguagem obriga a um idioma diferente, e o codigo que funciona de um
# lado falha do outro -- com um erro honesto, ao menos.
set -uo pipefail
cd "$(dirname "$0")/.."

RUINS=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

for c in micropython python3; do
    command -v $c >/dev/null 2>&1 || { echo "  $c ausente" >&2; exit 127; }
done
[ -x build/referencia ] || {
    command -v gcc >/dev/null 2>&1 || { echo "  gcc ausente" >&2; exit 127; }
    mkdir -p build
    gcc -O2 -o build/referencia c/referencia.c || exit 1
}

./build/referencia --gera "${P09_CASOS:-4200}" > "$TMP/casos.txt"
./build/referencia --roda "$TMP/casos.txt" > "$TMP/esperado.txt"
N=$(wc -l < "$TMP/casos.txt")

echo
echo "1. o mesmo arquivo, dois interpretadores, contra a referencia em C"
echo "   ($N casos, igualdade EXATA -- a ALU e inteira)"
echo

for par in "CPython:python3 -I" "MicroPython:micropython"; do
    rot="${par%%:*}"; cmd="${par#*:}"
    if $cmd micropython/alu.py --roda "$TMP/casos.txt" \
            > "$TMP/$rot.txt" 2>"$TMP/$rot.err"; then
        if cmp -s "$TMP/esperado.txt" "$TMP/$rot.txt"; then
            printf '  ok      %-12s identico a referencia em C, byte a byte\n' "$rot"
        else
            printf '  FALHA   %-12s divergiu da referencia\n' "$rot"
            diff "$TMP/esperado.txt" "$TMP/$rot.txt" | head -4 | sed 's/^/          /'
            RUINS=$((RUINS + 1))
        fi
    else
        printf '  FALHA   %-12s nao rodou\n' "$rot"
        head -3 "$TMP/$rot.err" | sed 's/^/          /'
        RUINS=$((RUINS + 1))
    fi
done

if [ -s "$TMP/CPython.txt" ] && [ -s "$TMP/MicroPython.txt" ]; then
    if cmp -s "$TMP/CPython.txt" "$TMP/MicroPython.txt"; then
        echo "  ok      e os dois interpretadores concordam entre si"
    else
        echo "  FALHA   os dois interpretadores divergem no mesmo arquivo"
        RUINS=$((RUINS + 1))
    fi
fi

echo
echo "2. o custo de cada um, sobre o mesmo trabalho"
echo
printf '  %-14s %-12s %-10s %s\n' interpretador "pico de RSS" tempo "o binario"
printf '  %-14s %-12s %-10s %s\n' -------------- ------------ ---------- ---------

tam() {  # tamanho instalado do pacote que fornece $1
    local alvo pac
    alvo=$(readlink -f "$(command -v "$1")" 2>/dev/null) || return
    pac=$(dpkg -S "$alvo" 2>/dev/null | cut -d: -f1 | head -1) || return
    [ -n "$pac" ] || return
    dpkg-query -W -f='${Installed-Size}' "$pac" 2>/dev/null \
        | head -1 | awk '{printf "%.1f MB", $1/1024}'
}

for par in "CPython:python3 -I:python3" "MicroPython:micropython:micropython"; do
    rot=$(echo "$par" | cut -d: -f1)
    cmd=$(echo "$par" | cut -d: -f2)
    bin=$(echo "$par" | cut -d: -f3)
    rss=$(/usr/bin/time -f '%M' $cmd micropython/alu.py --roda "$TMP/casos.txt" \
          2>&1 >/dev/null | tail -1)
    seg=$( { /usr/bin/time -f '%e' $cmd micropython/alu.py --roda "$TMP/casos.txt" \
             >/dev/null; } 2>&1 | tail -1)
    printf '  %-14s %-12s %-10s %s\n' "$rot" \
        "$(awk -v k="$rss" 'BEGIN{printf "%.1f MB", k/1024}')" \
        "${seg} s" "$(tam "$bin")"
done

echo
echo "3. o achado: o idioma do CPython NAO CABE no heap do MicroPython"
echo

# (a) acumular no MicroPython com heap padrao TEM de falhar. Se passar, o
#     texto do cabecalho e do README esta errado -- e um texto errado a favor
#     do proprio projeto e o que esta suite existe para recusar.
if micropython micropython/alu.py --acumula "$TMP/casos.txt" \
        > /dev/null 2>"$TMP/ac.err"; then
    echo "  FALHA   acumular PASSOU no heap padrao do MicroPython"
    echo "          o achado publicado no README nao se reproduz"
    RUINS=$((RUINS + 1))
else
    erro=$(grep -oE 'MemoryError.*' "$TMP/ac.err" | head -1)
    if [ -n "$erro" ]; then
        echo "  ok      acumular falha no heap padrao:"
        echo "          $erro"
    else
        echo "  FALHA   acumular falhou, mas nao por memoria:"
        head -3 "$TMP/ac.err" | sed 's/^/          /'
        RUINS=$((RUINS + 1))
    fi
fi

# (b) em FLUXO, no mesmo heap padrao, passa -- e e a versao que o arquivo usa.
if micropython micropython/alu.py --roda "$TMP/casos.txt" \
        > "$TMP/fl.txt" 2>/dev/null && cmp -s "$TMP/esperado.txt" "$TMP/fl.txt"; then
    echo "  ok      e em FLUXO, no MESMO heap, passa com memoria constante"
else
    echo "  FALHA   a versao em fluxo nao passou no heap padrao"
    RUINS=$((RUINS + 1))
fi

# (c) e com heap maior, acumular passa E da o mesmo resultado -- o que prova
#     que a falha era de MEMORIA e nao de logica. Sem (c), (a) poderia estar
#     escondendo um erro de conta.
if micropython -X heapsize=64M micropython/alu.py --acumula "$TMP/casos.txt" \
        > "$TMP/ac.txt" 2>/dev/null; then
    if cmp -s "$TMP/esperado.txt" "$TMP/ac.txt"; then
        echo "  ok      com -X heapsize=64M acumular passa, com o MESMO resultado"
        echo "          (entao a falha era memoria, nao logica)"
    else
        echo "  FALHA   com heap grande acumular passou mas divergiu -- e logica"
        RUINS=$((RUINS + 1))
    fi
else
    echo "  FALHA   nem com -X heapsize=64M acumular passou"
    RUINS=$((RUINS + 1))
fi

echo
echo "  E num microcontrolador nao existe '-X heapsize'. A licao do eixo nao"
echo "  e 'MicroPython usa menos memoria': e que a MESMA linguagem obriga a um"
echo "  idioma diferente, e o codigo que funciona de um lado falha do outro."
echo
if [ $RUINS -eq 0 ]; then
    echo "  o espectro confere"
else
    echo "  $RUINS falha(s)"
fi
exit $((RUINS > 0))
