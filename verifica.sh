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

# ------------------------------------- Assembly RISC-V: a ISA como AUTORIDADE
cabecalho "Assembly RV32I (as + ld + qemu-riscv32) -- a ISA executando a si mesma"

# As tres descricoes de hardware acima sao conferidas contra c/referencia.c,
# que e uma leitura MINHA da especificacao. A referencia em Python confere a em
# C, e as duas concordam -- mas as duas sao minhas. Se eu tivesse lido a
# especificacao errado, as cinco concordariam e estariam erradas juntas.
#
# E o mesmo problema que o Maxima resolveu no p05-datalab: concordancia nao e
# correcao, e comparar implementacoes entre si nao diz qual e o referencial.
#
# Aqui a autoridade muda de natureza: cada operacao e executada pela INSTRUCAO
# correspondente da ISA, num emulador independente escrito por outras pessoas.
# Nao ha emulacao, nao ha aritmetica equivalente, nao ha interpretacao.
if ! command -v riscv64-unknown-elf-as >/dev/null 2>&1; then
    pula "riscv64-unknown-elf-as ausente"
elif ! command -v qemu-riscv32 >/dev/null 2>&1; then
    pula "qemu-riscv32 ausente"
else
    if riscv64-unknown-elf-as -march=rv32i -mabi=ilp32 -o build/alu_asm.o asm/alu.S 2>build/asm.err \
       && riscv64-unknown-elf-ld -m elf32lriscv -o build/alu_asm.elf build/alu_asm.o 2>>build/asm.err; then

        # `qemu-riscv32` e nao `spike`: o spike empacotado nesta distribuicao
        # responde `--help` com saida VAZIA e trava se chamado sem argumento --
        # medido, e teve de ser morto. O qemu-riscv32 ja vem instalado com
        # `qemu-user` e executa o ELF32 estatico direto.
        if timeout 300 qemu-riscv32 build/alu_asm.elf < dados/casos.txt > build/saida_asm.txt 2>>build/asm.err; then
            echo "  executado: $(wc -l < build/saida_asm.txt) linhas"
            saidas+=("assembly-rv32i=build/saida_asm.txt")
        else
            echo "  FALHA na execucao"; falhas=$((falhas + 1))
            head -3 build/asm.err | sed 's/^/      /'
        fi
    else
        echo "  FALHA ao montar ou ligar"; falhas=$((falhas + 1))
        head -4 build/asm.err | sed 's/^/      /'
    fi

    # ---- as mutacoes, de DUAS naturezas -----------------------------------
    if [ -s build/saida_asm.txt ] && python3 asm/gera_mutantes.py 2>build/mut.err; then
        monta_mut() {
            riscv64-unknown-elf-as -march=rv32i -mabi=ilp32 -o "build/$1.o" "build/$1.S" 2>/dev/null \
              && riscv64-unknown-elf-ld -m elf32lriscv -o "build/$1.elf" "build/$1.o" 2>/dev/null \
              && timeout 300 qemu-riscv32 "build/$1.elf" < dados/casos.txt > "build/$1.out" 2>/dev/null
        }

        # NEGATIVAS: trocar uma instrucao pela vizinha de sinal TEM de divergir.
        # Sao as duas armadilhas que a ALU existe para pegar, e o `exaustividade`
        # mais abaixo exige que o corpus as cubra.
        for par in "m1_srl_vira_sra:SRL trocado por SRA" "m2_slt_vira_sltu:SLT trocado por SLTU"; do
            mut="${par%%:*}"; desc="${par#*:}"
            if monta_mut "$mut"; then
                d=$(diff build/esperado.txt "build/$mut.out" 2>/dev/null | grep -c '^<' || true)
                if [ "$d" -gt 0 ]; then
                    printf '  ok      %s diverge em %s de %s casos\n' \
                        "$desc" "$d" "$(wc -l < build/esperado.txt)"
                else
                    printf '  \033[31mFALHA\033[0m  %s NAO mudou a saida -- a armadilha nao e exercida\n' "$desc"
                    falhas=$((falhas + 1))
                fi
            else
                pula "$mut nao montou"
            fi
        done

        # POSITIVA: acrescentar a mascara de 5 bits A MAO nao pode mudar nada,
        # porque `sll`/`srl`/`sra` usam `rs2[4:0]` por definicao da CODIFICACAO.
        #
        # E a unica das quatro implementacoes em que a regra nao precisa ser
        # reafirmada: o C escreve `& 31` (sem isso, `x << 32` e comportamento
        # INDEFINIDO), o Verilog e o VHDL escrevem `b[4:0]`, e o Assembly nao
        # escreve nada -- porque a mascara esta no silicio.
        #
        # Sem esta verificacao, essa frase seria leitura da especificacao. Com
        # ela, e medicao.
        if monta_mut m4_mascara_a_mao; then
            if cmp -s build/esperado.txt build/m4_mascara_a_mao.out; then
                n32=$(awk '{ s=strtonum("0x" $3); b=strtonum("0x" $2);
                             if ((s==1||s==5||s==13) && b>=32) n++ } END { print n+0 }' dados/casos.txt)
                if [ "$n32" -gt 0 ]; then
                    printf '  ok      a mascara de 5 bits esta na ISA: escreve-la a mao nao muda nada,\n'
                    printf '          e o corpus tem %s deslocamentos com b >= 32 para exerce-la\n' "$n32"
                else
                    printf '  \033[31mFALHA\033[0m  nenhum deslocamento com b >= 32 no corpus --\n'
                    printf '          a afirmacao sobre a mascara nao esta sendo exercida\n'
                    falhas=$((falhas + 1))
                fi
            else
                printf '  \033[31mFALHA\033[0m  a mascara a mao MUDOU a saida -- a ISA nao mascara como eu afirmei\n'
                falhas=$((falhas + 1))
            fi
        else
            pula "m4_mascara_a_mao nao montou"
        fi
    elif [ -s build/saida_asm.txt ]; then
        echo "  FALHA ao gerar os mutantes"; falhas=$((falhas + 1))
        head -4 build/mut.err | sed 's/^/      /'
    fi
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

# ------------------------------------------------- o build como grafo (make)
#
# Esta secao nao confere a ALU: ela confere o BUILD. Ate aqui este script
# reconstruia tudo a cada execucao, porque um script e uma sequencia -- e
# "reconstruir tudo sempre" esconde um erro inteiro de classe: a relacao entre
# o gerador de casos e o corpus que ele gera existia so na ORDEM das linhas 59
# e 60, e nao em lugar nenhum que uma ferramenta pudesse conferir.
#
# O Makefile declara essas arestas, e o tools/mede_incremental.sh afirma tres
# propriedades delas com `make -n` -- sem cronometrar nada, entao sem variar
# com a carga da maquina.
cabecalho "o build como grafo de dependencias (make)"
if command -v make >/dev/null 2>&1; then
    saida_make=$(timeout 1200 bash tools/mede_incremental.sh 2>&1)
    if [ $? -eq 0 ]; then
        printf '%s
' "$saida_make" | grep -E '^  (ok|FALHA)|^---' | sed 's/^/  /'
    else
        printf '  [31mFALHA[0m  uma propriedade do grafo de build falhou
'
        printf '%s
' "$saida_make" | tail -10 | sed 's/^/        /'
        falhas=$((falhas + 1))
    fi
else
    pula "make ausente (sudo apt-get install make)"
fi

# ------------------------------------------------------------------- placar
cabecalho "micropython/ -- o eixo produtividade <-> controle, em bytes"
# O plano do P09 diz que "MicroPython e Arduino mostram o espectro
# produtividade -> controle no mesmo periferico". Esse eixo e facil de
# descrever e quase nunca medido.
#
# O micropython/alu.py roda SEM ALTERACAO no CPython e no MicroPython -- e
# isso nao e elegancia, e o que torna a medicao honesta: se fossem dois
# arquivos, a diferenca de memoria poderia vir do codigo.
#
# E o achado nao e "MicroPython usa menos memoria". E que o IDIOMA normal do
# CPython -- acumular numa lista e `join` no fim -- NAO CABE no heap padrao do
# MicroPython: 48.600 bytes, numa maquina com gigabytes livres. A correcao nao
# foi aumentar o heap (num microcontrolador nao ha `-X heapsize`), foi trocar
# o idioma para fluxo, com memoria constante.
if ! command -v micropython >/dev/null 2>&1; then
    pula "micropython ausente (pacote micropython)"
else
    if bash micropython/espectro.sh > build/espectro.txt 2>&1; then
        printf '  ok      CPython e MicroPython identicos a referencia em C
'
        printf '  ok      o idioma de acumular FALHA no heap padrao, e o de fluxo passa
'
        grep -E "^  (CPython|MicroPython) " build/espectro.txt             | sed 's/^  /        /'
        grep -oE "MemoryError.*" build/espectro.txt | head -1             | sed 's/^/        /'
    else
        printf '  [31mFALHA[0m  a medicao do espectro falhou
'
        grep -E "FALHA" build/espectro.txt | head -4 | sed 's/^/        /'
        falhas=$((falhas + 1))
    fi
fi

cabecalho "placar"
# "simulacoes" e nao "linguagens": sao TRES linguagens por QUATRO caminhos,
# porque o mesmo Verilog passa por dois simuladores. Chamar quatro de
# "linguagens" seria o rotulo correndo na frente do que foi medido.
# As duas naturezas sao contadas SEPARADAS, e nao e preciosismo: o Assembly
# nao e uma simulacao da minha descricao de hardware. Ele e a ISA executando
# a propria instrucao num emulador que outras pessoas escreveram.
#
# A primeira versao deste placar dizia `simulacoes: 5, sobre 3 linguagens`
# depois de o Assembly entrar, e as duas metades da frase ficaram falsas de
# uma vez. O comentario logo acima ja avisava do risco -- "chamar quatro de
# linguagens seria o rotulo correndo na frente do que foi medido" -- e o
# rotulo envelheceu de todo jeito, porque ele era FIXO NO CODIGO.
#
# Agora os dois numeros sao contados.
n_isa=$(printf '%s\n' "${saidas[@]:-}" | grep -c '^assembly-' || true)
n_tot=$(printf '%s\n' "${saidas[@]:-}" | grep -c . || true)
printf '  simulacoes de HDL: %d, sobre 3 linguagens (Verilog x2, SystemVerilog, VHDL)\n' \
    "$((n_tot - n_isa))"
printf '  execucao na ISA:   %d (Assembly RV32I, no qemu-riscv32)\n' "$n_isa"
printf '  falhas: %d    pulados: %d\n' "$falhas" "$pulados"

if [ "$falhas" -gt 0 ]; then
    printf '\n\033[31mFALHOU\033[0m\n'
    exit 1
fi
if [ "$pulados" -gt 0 ]; then
    printf '\n\033[33mpassou, com %d pulado(s)\033[0m -- use P09_EXIGE=1 para exigir todos\n' "$pulados"
else
    printf '\n\033[32mPASSOU\033[0m -- tres linguagens de HDL identicas por SIMULACAO,\n'
    printf '         o Assembly RV32I identico por EXECUCAO na propria ISA,\n'
    printf '         e Verilog == SystemVerilog PROVADO para TODAS as entradas
'
    printf '         -- e o eixo produtividade <-> controle MEDIDO em bytes
'
fi
