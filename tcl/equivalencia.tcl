# equivalencia.tcl -- prova formal de equivalencia da ALU, dirigida por Tcl.
#
#     yosys -c tcl/equivalencia.tcl
#
# ## Por que Tcl, e por que ele nao e enfeite aqui
#
# Tcl e a lingua franca do ferramental de silicio. Vivado, Quartus, Design
# Compiler, OpenROAD, Yosys -- todos expoem o fluxo como comandos Tcl, e todo
# projeto de hardware serio tem uma pasta de .tcl que ninguem ousa tocar.
#
# Entao ele entra neste projeto fazendo o que faz na industria: DIRIGINDO A
# FERRAMENTA. Nao um "ola mundo" em Tcl ao lado do hardware; o fluxo de
# verificacao escrito na linguagem em que fluxos de verificacao se escrevem.
#
# ## O que este arquivo acrescenta ao projeto
#
# Ate aqui o p09 provava equivalencia por SIMULACAO: dezenas de milhares de
# vetores, a saida de cada implementacao comparada bit a bit com a referencia
# em C. E uma evidencia forte e tem um teto conhecido -- ela cobre os vetores
# que rodaram, e nada diz sobre os que nao rodaram.
#
# A ALU e COMBINACIONAL: sem estado, sem relogio. Para um circuito desses o
# Yosys constroi um *miter* (as duas implementacoes lado a lado, com as mesmas
# entradas, e uma asserção de que as saidas coincidem) e entrega a um solver
# SAT. Se o solver nao acha modelo, nao existe entrada que as separe.
#
#   | nivel           | o que cobre                        |
#   |-----------------|------------------------------------|
#   | simulacao       | os vetores que rodaram             |
#   | prova SAT       | **todas** as 2^68 entradas         |
#
# 2^68 e `2^32 (a) * 2^32 (b) * 2^4 (sel)`. Nenhuma simulacao chega la.
#
# ## ARMADILHA 1: onze dos doze passes do Yosys somem no modo Tcl
#
# `yosys -c` roda um interpretador Tcl de verdade, e `yosys -import` traz os
# passes para o escopo global. Mas um built-in do Tcl GANHA de um comando
# importado, sem aviso.
#
# Medido neste projeto, perguntando ao proprio Tcl com `info commands`:
#
#     proc rename read eval trace exec history info split select stat
#         -> TODOS sao built-in do Tcl, e ofuscam o passe de mesmo nome
#     write
#         -> o unico da lista que escapa
#
# `proc` e `select` estao entre os passes mais usados do Yosys. E o erro que
# isso produz nao fala de ofuscamento: `rename alu alu_v` devolveu
# `can't rename "alu": command doesn't exist` -- a mensagem do RENAME DO TCL,
# falando de um comando Tcl que de fato nao existe.
#
# Por isso toda chamada aqui usa a forma `yosys <passe>`. Nao e preciosismo:
# e a unica forma que nao depende de o nome do passe nao colidir com o Tcl
# hoje nem em versao nenhuma.
#
# ## ARMADILHA 2: o `prep` transformou a prova numa prova VAZIA
#
# A primeira versao deste fluxo usava `prep -top miter` antes do `sat`, que e
# o que quase todo tutorial mostra. Ele passou, dizendo:
#
#     Import proof for assert: 1'1 when 1'1.
#     Solving problem with 2 variables and 4 clauses..
#     SAT proof finished - no model found: SUCCESS!
#
# Duas variaveis. Uma ALU de 32 bits tem milhares. O que aconteceu e que o
# `opt` dentro do `prep` reduziu os dois circuitos ao mesmo grafo por hashing
# estrutural e dobrou a asserção para a constante 1 -- e o SAT recebeu um
# problema trivial, que resolveu em nada.
#
# Equivalencia por hashing estrutural TAMBEM e prova. O problema nao e o
# resultado: e que o fluxo imprimia `SUCCESS!` com a mesma cara nos dois
# casos, e um miter MAL CONSTRUIDO -- portas que nao se ligam, por exemplo --
# produziria exatamente o mesmo `SUCCESS!` vazio.
#
# Um teste que passa quando nao ha nada para testar nao e um teste.
#
# Daqui saem as duas defesas deste arquivo:
#
#   1. sem `prep`: so `hierarchy -top miter`, para o SAT receber o problema
#      inteiro. Com isso o caso bom passou a resolver 6789 variaveis e 18751
#      clausulas -- em 0,25 s, entao nao havia motivo para a atalho;
#
#   2. o tamanho do problema e LIDO e EXIGIDO. Abaixo de um piso, este script
#      recusa chamar o resultado de prova, mesmo que o Yosys diga SUCCESS.
#
# ## ARMADILHA 3: `catch` nao segura o erro do `sat -verify`
#
# O teste de deteccao precisa que a prova FALHE. Mas `sat -verify` aborta o
# interpretador inteiro, e `catch {yosys sat -verify ...}` nao contem isso.
#
# Entao o fluxo chama o `sat` SEM `-verify`, que termina normalmente, e o Tcl
# le o veredito no log. Da no mesmo para o caso bom, e torna o caso ruim
# possivel.
#
# ## O que fica de fora, dito aqui e nao escondido
#
# O VHDL. Trazer VHDL para o Yosys exige o `ghdl-yosys-plugin`, e nesta
# maquina ele nao existe:
#
#     ERROR: Can't load module `./ghdl': /usr/lib/yosys/plugins/ghdl.so:
#     cannot open shared object file
#
# Entao a prova formal cobre Verilog e SystemVerilog. O VHDL continua no nivel
# de SIMULACAO, com o GHDL, como sempre esteve -- e a tabela do README diz
# qual implementacao esta em qual nivel, porque apresentar um como o outro e
# o unico erro que este projeto nao pode cometer.

yosys -import

# O piso de tamanho do problema SAT.
#
# 18751 clausulas foi o medido para esta ALU. O piso e deliberadamente baixo
# (mil) porque ele nao existe para checar o tamanho exato: existe para pegar o
# colapso para a ordem de DEZENAS, que e o que a armadilha 2 produzia.
set PISO_CLAUSULAS 1000

set LOG_DIR "build"
file mkdir $LOG_DIR

# Constroi o miter de dois modulos e entrega ao SAT.
#
# Devolve um dicionario com: veredito (prova|contraexemplo|indeterminado),
# variaveis, clausulas e, quando ha, o contraexemplo ja formatado.
proc compara_modulos {arq_a mod_a arq_b mod_b rotulo} {
    global PISO_CLAUSULAS LOG_DIR

    yosys design -reset

    # `yosys read_verilog` e nao `read_verilog`: `read` e built-in do Tcl.
    yosys read_verilog -formal $arq_a
    yosys rename $mod_a esquerda
    if {[string match "*.sv" $arq_b]} {
        yosys read_verilog -formal -sv $arq_b
    } else {
        yosys read_verilog -formal $arq_b
    }
    yosys rename $mod_b direita

    # `proc` converte os processos (`always`) em logica. Built-in do Tcl.
    yosys proc

    # O miter: mesmas entradas nos dois, asserção de que as saidas batem.
    yosys miter -equiv -make_assert -flatten esquerda direita miter

    # `hierarchy` e NAO `prep`. Ver a armadilha 2 no cabecalho.
    yosys hierarchy -top miter

    # Sem `-verify`, para que uma falha nao aborte o interpretador.
    set log "$LOG_DIR/sat_$rotulo.log"
    yosys tee -q -o $log sat -prove-asserts -show-inputs -show-outputs miter

    set fh [open $log]
    set txt [read $fh]
    close $fh

    set variaveis 0
    set clausulas 0
    regexp {Solving problem with (\d+) variables and (\d+) clauses} \
        $txt -> variaveis clausulas

    set veredito "indeterminado"
    if {[string match {*no model found: SUCCESS*} $txt]} {
        set veredito "prova"
    } elseif {[string match {*model found: FAIL*} $txt]} {
        set veredito "contraexemplo"
    }

    # O contraexemplo, quando ha. O Yosys imprime uma tabela com Dec/Hex/Bin;
    # aqui interessam os sinais de entrada do miter.
    set contra {}
    foreach linha [split $txt "\n"] {
        if {[regexp {^\s+\\(in_\w+)\s+(-?\d+)\s+([0-9a-fA-F]+)} \
                 $linha -> nome dec hex]} {
            lappend contra [format "%-8s %12s  0x%s" $nome $dec $hex]
        }
    }

    return [dict create veredito $veredito variaveis $variaveis \
                clausulas $clausulas contraexemplo $contra log $log]
}

proc linha {} { puts "  [string repeat - 58]" }

set falhas 0

# ---------------------------------------------------------------------------
puts ""
puts "  prova formal de equivalencia -- Yosys + SAT, dirigido por Tcl"
linha

# 1. A PROVA: Verilog contra SystemVerilog, exaustiva.
set r [compara_modulos verilog/alu.v alu systemverilog/alu.sv alu equivalencia]
set v [dict get $r veredito]
set nc [dict get $r clausulas]
set nv [dict get $r variaveis]

if {$v eq "prova" && $nc >= $PISO_CLAUSULAS} {
    puts "  ok     Verilog == SystemVerilog, PROVADO para todas as entradas"
    puts "         $nv variaveis, $nc clausulas -- cobre 2^68 combinacoes"
} elseif {$v eq "prova"} {
    # A defesa contra a armadilha 2.
    puts "  FALHA  o Yosys disse SUCCESS com so $nc clausulas (piso: $PISO_CLAUSULAS)"
    puts "         um problema desse tamanho foi COLAPSADO antes do SAT."
    puts "         Isso nao e prova: e um teste que passou sem testar."
    incr falhas
} else {
    puts "  FALHA  Verilog e SystemVerilog NAO sao equivalentes ($v)"
    foreach l [dict get $r contraexemplo] { puts "         $l" }
    incr falhas
}

# 2. A DETECCAO: o mesmo fluxo tem de REPROVAR a ALU com defeito.
#
# Sem este passo, o passo 1 nao vale nada: um fluxo que aprova tudo tambem
# aprovaria duas implementacoes corretas. E a mesma logica do
# `alu_defeituosa.v` no nivel de simulacao, subida um andar.
set r [compara_modulos verilog/alu.v alu \
           verilog/alu_defeituosa.v alu_defeituosa deteccao]
set v [dict get $r veredito]
set nc [dict get $r clausulas]

if {$v eq "contraexemplo"} {
    puts "  ok     a ALU defeituosa e REPROVADA -- o fluxo detecta"
    puts "         $nc clausulas, e o solver exibiu a entrada que separa:"
    foreach l [dict get $r contraexemplo] { puts "         $l" }
} else {
    puts "  FALHA  a ALU defeituosa passou ($v) -- o fluxo nao detecta nada"
    incr falhas
}

linha
if {$falhas == 0} {
    puts "  2 passaram, 0 falharam"
    puts ""
    exit 0
} else {
    puts "  $falhas falharam"
    puts ""
    exit 1
}
