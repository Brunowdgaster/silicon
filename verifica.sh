#!/usr/bin/env bash
# verifica.sh — simula a ALU nas tres linguagens e compara com a referencia.
#
#     ./verifica.sh            # pula o que nao estiver instalado
#     P09_EXIGE=1 ./verifica.sh   # pular passa a FALHAR (e o que a CI usa)
#
# ## Por que `P09_EXIGE`
#
# Sem ele, uma CI onde o GHDL nao instalou mostraria "VHDL: pulado" num
# relatorio verde -- e o projeto pareceria verificado quando uma das tres
# linguagens nao rodou. E a mesma licao do `p05-datalab` e do `p13`: um
# "pulado" silencioso e um "passou" mentiroso.
set -u -o pipefail

cd "$(dirname "$0")"
mkdir -p build dados build/ghdl

# O Verilator gera um Makefile e chama o GNU Make -- que RECUSA construir em
# diretorio cujo caminho contenha espaco:
#
#     verilated.mk:72: *** Unsupported: GNU Make cannot build in directories
#     containing spaces, build elsewhere: '.../para se gabar/...'.  Stop.
#
# O caminho deste projeto na maquina onde ele foi escrito tem espacos, entao o
# diretorio de objeto vai para fora. Nao e contorno de bug: e a ferramenta
# dizendo o que nao suporta, e a mensagem e exemplar -- diz a causa, o limite
# e o que fazer.
#
# Icarus e GHDL construiram no mesmo caminho sem reclamar. A limitacao e do
# Make, nao das linguagens.
OBJDIR="${P09_OBJDIR:-$(mktemp -d "${TMPDIR:-/tmp}/p09obj.XXXXXX")}"
limpa_obj() { [ -n "${P09_OBJDIR:-}" ] || rm -rf "$OBJDIR"; }
trap limpa_obj EXIT

EXIGE="${P09_EXIGE:-}"
falhas=0
pulados=0

cabecalho() { printf '\n\033[1m=== %s ===\033[0m\n' "$1"; }

pula() {
    if [ -n "$EXIGE" ]; then
        printf '  \033[31mFALHA\033[0m  %s (P09_EXIGE=1: pular e falhar)\n' "$1"
        falhas=$((falhas + 1))
    else
        printf '  \033[33mpulado\033[0m %s\n' "$1"
        pulados=$((pulados + 1))
    fi
}

# ---------------------------------------------------------------- referencia
cabecalho "a referencia em C"
if ! command -v gcc >/dev/null 2>&1; then
    echo "  gcc ausente -- sem referencia nao ha com o que comparar NADA."
    echo "  Isto nao e um 'pulado': e a falha do projeto inteiro."
    exit 1
fi
gcc -O2 -Wall -Wextra -o build/referencia c/referencia.c || exit 1
./build/referencia --gera "${P09_CASOS:-3000}" > dados/casos.txt || exit 1
./build/referencia --roda dados/casos.txt > build/esperado.txt || exit 1
echo "  casos gerados: $(wc -l < dados/casos.txt)"

saidas=()

# ------------------------------------------------------------------- Verilog
cabecalho "Verilog-2001 (Icarus)"
if command -v iverilog >/dev/null 2>&1; then
    if iverilog -g2001 -o build/tb_icarus verilog/alu.v verilog/tb_alu.v; then
        # O `grep -E` filtra as linhas de resultado das mensagens do
        # simulador. O `$?` do iverilog ja foi capturado pelo `if` acima --
        # nunca depois de um cano, que e a licao do `p10-query-lab`.
        ./build/tb_icarus +casos=dados/casos.txt 2>/dev/null \
            | grep -E '^[0-9a-f]{8}$' > build/saida_icarus.txt
        echo "  simulado: $(wc -l < build/saida_icarus.txt) linhas"
        saidas+=("verilog-icarus=build/saida_icarus.txt")
    else
        echo "  FALHA na compilacao"; falhas=$((falhas + 1))
    fi
else
    pula "iverilog ausente"
fi

# --------------------------------------------- o MESMO Verilog, outro simulador
cabecalho "Verilog-2001 (Verilator) -- o mesmo arquivo, outra ferramenta"
# De proposito. Se os dois simuladores concordarem com a referencia, o
# resultado nao depende de um simulador especifico; se discordarem ENTRE SI,
# isso e um achado sobre as ferramentas, nao sobre o codigo.
if command -v verilator >/dev/null 2>&1; then
    if verilator --binary --timing -Wno-fatal --top-module tb_alu \
            -Mdir "$OBJDIR/v" -o tb_v \
            verilog/alu.v verilog/tb_alu.v >/dev/null 2>&1 \
       && [ -x "$OBJDIR/v/tb_v" ]; then
        "$OBJDIR/v/tb_v" +casos=dados/casos.txt 2>/dev/null \
            | grep -E '^[0-9a-f]{8}$' > build/saida_verilator.txt
        echo "  simulado: $(wc -l < build/saida_verilator.txt) linhas"
        saidas+=("verilog-verilator=build/saida_verilator.txt")
    else
        echo "  FALHA na compilacao"; falhas=$((falhas + 1))
    fi
else
    pula "verilator ausente"
fi

# ------------------------------------------------------------- SystemVerilog
cabecalho "SystemVerilog (Verilator)"
if command -v verilator >/dev/null 2>&1; then
    # `--timing` e obrigatorio: sem ela o Verilator IGNORA os `#1` do
    # testbench e a saida sai deslocada em uma linha. Ver systemverilog/tb_alu.sv.
    if verilator --binary --timing -Wno-fatal --top-module tb_alu \
            -Mdir "$OBJDIR/sv" -o tb_sv \
            systemverilog/alu.sv systemverilog/tb_alu.sv >/dev/null 2>&1 \
       && [ -x "$OBJDIR/sv/tb_sv" ]; then
        "$OBJDIR/sv/tb_sv" +casos=dados/casos.txt 2>/dev/null \
            | grep -E '^[0-9a-f]{8}$' > build/saida_sv.txt
        echo "  simulado: $(wc -l < build/saida_sv.txt) linhas"
        saidas+=("systemverilog=build/saida_sv.txt")
    else
        echo "  FALHA na compilacao"; falhas=$((falhas + 1))
    fi
else
    pula "verilator ausente"
fi

# ---------------------------------------------------------------------- VHDL
cabecalho "VHDL-2008 (GHDL)"
if command -v ghdl >/dev/null 2>&1; then
    if ghdl -a --std=08 --workdir=build/ghdl vhdl/alu.vhd vhdl/tb_alu.vhd \
       && ghdl -e --std=08 --workdir=build/ghdl tb_alu; then
        # `ghdl -r` e nao um binario: este e o backend MCODE, onde `-e` apenas
        # prepara e o `-o` e ignorado em SILENCIO -- retorno 0, nenhum arquivo.
        # Com o backend LLVM ou GCC, `-e` produziria um executavel.
        #
        # O sintoma foi "retorno=0 e nenhum binario", que nao menciona backend
        # em lugar nenhum. `ghdl --version` traz a linha "mcode JIT code
        # generator", e e a unica pista.
        #
        # O `hwrite` do VHDL produz MAIUSCULAS; o `tr` normaliza, e o
        # `compara.py` tambem -- redundante de proposito, para que rodar o
        # passo a mao de o mesmo resultado.
        ghdl -r --std=08 --workdir=build/ghdl tb_alu \
            -gCASOS=dados/casos.txt 2>/dev/null \
            | grep -E '^[0-9A-Fa-f]{8}$' | tr 'A-F' 'a-f' > build/saida_vhdl.txt
        echo "  simulado: $(wc -l < build/saida_vhdl.txt) linhas"
        saidas+=("vhdl=build/saida_vhdl.txt")
    else
        echo "  FALHA na analise/elaboracao"; falhas=$((falhas + 1))
    fi
else
    pula "ghdl ausente"
fi

# --------------------------------------------------------------- comparacao
cabecalho "comparacao"
if [ ${#saidas[@]} -eq 0 ]; then
    echo "  nenhum simulador rodou -- nao ha o que comparar."
    falhas=$((falhas + 1))
else
    if python3 python/compara.py dados/casos.txt build/esperado.txt "${saidas[@]}"; then
        :
    else
        falhas=$((falhas + 1))
    fi
fi

# ------------------------------------------- a prova de que a comparacao detecta
cabecalho "a ALU DEFEITUOSA -- esperada FALHAR"
# O README afirma que `$signed()` e necessario e que estes 4200 casos detectam
# sua ausencia. Afirmar nao e provar: um conjunto que nunca viu uma
# implementacao errada nao demonstrou que detecta erro nenhum.
#
# Esta ALU tem duas armadilhas de proposito (SLT sem sinal, SRA sem sinal), e
# o passo PASSA quando a comparacao FALHA. Se ela aprovar, a verificacao
# inteira perdeu o sentido -- e e isso que o ramo de baixo diz, em vez de
# somar um verde silencioso.
if command -v iverilog >/dev/null 2>&1; then
    if iverilog -g2001 -o build/tb_ruim \
            verilog/alu_defeituosa.v verilog/tb_alu_defeituosa.v 2>/dev/null; then
        ./build/tb_ruim +casos=dados/casos.txt 2>/dev/null \
            | grep -E '^[0-9a-f]{8}$' > build/saida_ruim.txt
        difs=$(diff build/esperado.txt build/saida_ruim.txt | grep -c '^<' || true)
        if [ "$difs" -gt 0 ]; then
            printf '  \033[32mOK\033[0m     a defeituosa divergiu em %s de %s casos\n' \
                "$difs" "$(wc -l < build/esperado.txt)"
            echo "         (as duas armadilhas foram DETECTADAS pelo conjunto)"
        else
            printf '  \033[31mFALHA\033[0m  a ALU defeituosa PASSOU no conjunto.\n'
            echo "         As duas armadilhas nao foram detectadas. O placar"
            echo "         verde das outras quatro nao significa nada: o"
            echo "         conjunto de casos deixou de separar certo de errado."
            falhas=$((falhas + 1))
        fi
    else
        echo "  FALHA na compilacao da defeituosa"; falhas=$((falhas + 1))
    fi
else
    pula "iverilog ausente (sem ele a prova de deteccao nao roda)"
fi

# ------------------------------------ o nivel FORMAL, acima da simulacao
cabecalho "prova formal de equivalencia -- Yosys + SAT, dirigido por Tcl"
# Tudo acima deste ponto e SIMULACAO: cobre os vetores que rodaram e nada
# diz sobre os que nao rodaram. E uma evidencia forte com um teto conhecido.
#
# A ALU e combinacional, entao da para subir um andar: o Yosys constroi um
# miter (as duas implementacoes com as mesmas entradas e uma asserção de que
# as saidas coincidem) e entrega a um solver SAT. Sem modelo, nao existe
# entrada que as separe -- as 2^68 combinacoes, nao uma amostra.
#
# O fluxo e dirigido por Tcl porque Tcl e a lingua do ferramental de
# silicio, e porque ele faz trabalho real ali: LE o tamanho do problema SAT
# no log e RECUSA chamar de prova um problema que colapsou. Ver o cabecalho
# de tcl/equivalencia.tcl -- essa defesa existe porque o fluxo ja passou
# verde resolvendo 4 clausulas.
#
# O VHDL NAO entra aqui: exigiria o ghdl-yosys-plugin, que nao existe nesta
# maquina. Ele continua no nivel de simulacao, e o README diz qual
# implementacao esta em qual nivel.
if command -v yosys >/dev/null 2>&1; then
    if saida_tcl=$(yosys -q -c tcl/equivalencia.tcl 2>&1); then
        printf '%s
' "$saida_tcl" | grep -E '^  (ok|FALHA)|^         ' | sed 's/^/  /'
    else
        printf '  [31mFALHA[0m  a prova formal nao passou
'
        printf '%s
' "$saida_tcl" | tail -12 | sed 's/^/        /'
        falhas=$((falhas + 1))
    fi
else
    pula "yosys ausente (sudo apt-get install yosys tcl)"
fi

# ------------------------------------------------------------------- placar
cabecalho "placar"
# "simulacoes" e nao "linguagens": sao TRES linguagens por QUATRO caminhos,
# porque o mesmo Verilog passa por dois simuladores. Chamar quatro de
# "linguagens" seria o rotulo correndo na frente do que foi medido.
printf '  simulacoes: %d, sobre 3 linguagens (Verilog, SystemVerilog, VHDL)\n' \
    "$(printf '%s\n' "${saidas[@]:-}" | grep -c . || true)"
printf '  falhas: %d    pulados: %d\n' "$falhas" "$pulados"

if [ "$falhas" -gt 0 ]; then
    printf '\n\033[31mFALHOU\033[0m\n'
    exit 1
fi
if [ "$pulados" -gt 0 ]; then
    printf '\n\033[33mpassou, com %d pulado(s)\033[0m -- use P09_EXIGE=1 para exigir todos\n' "$pulados"
else
    printf '\n\033[32mPASSOU\033[0m -- tres linguagens identicas a referencia por SIMULACAO,\n'
    printf '         e Verilog == SystemVerilog PROVADO para TODAS as entradas
'
fi
